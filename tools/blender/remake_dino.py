"""Textured "HD" remake of a forged dinosaur, made in Blender.

Takes the forged model (assets/models/dinos/<species>.glb) as the shape and
skin weights, and produces a lighter, UV-mapped mesh with baked textures:

  low:  the forged skin, smoothed and decimated to a game budget; keeps the
        bone weights (vertex groups survive decimation)
  high: sculpted scales (cellular noise) and ventral belly plates displaced
        onto a subdivided copy of the low mesh (so the maps hold only the
        scale detail, not decimation error), which takes the forged
        colours from the nearest point on the full forged skin
  bake: high -> low in Cycles: a tangent-space normal map, and an albedo
        with the forged colours, darkened scale borders and a little
        per-scale variation; alpha carries the forged glow mask

The result is written with tools/forge/glb.py and the forged skeleton read
straight from the source GLB, so bone names, hierarchy and the identity rest
rotations src/visual/dino_rig.gd relies on are byte-for-byte the same. The
eye surface is copied unchanged.

Usage (Blender 5.x):
  blender -b --factory-startup -P tools/blender/remake_dino.py -- emberfang
Output: assets/models/dinos_hd/<species>.glb, _albedo.png, _normal.png
For a new species, after Godot first imports the PNGs, set compress/mode=2
and mipmaps/generate=true in both .import files (and compress/normal_map=1
for the normal map); tests/test_hd_models.gd checks this.
"""
import json
import math
import os
import struct
import sys
import time

import bpy
import bmesh
import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "forge"))
from glb import GlbWriter  # noqa: E402

SRC_DIR = os.path.join(ROOT, "assets", "models", "dinos")
OUT_DIR = os.path.join(ROOT, "assets", "models", "dinos_hd")

# Budget and look. Units are model units (Emberfang is ~4.3 long).
LOW_TRIS = 14000
TEX = 2048
SUBDIV = 2
SCALE_CELL = 0.042        # scale size on the flanks and back
SCALE_DEPTH = 0.0045      # groove depth between scales
BELLY_PLATE = 0.075       # spacing of the belly plates along the body
HEAD_KEEP = 4.0           # how strongly decimation spares the head
HEAD_CELL = 0.55          # head and jaw scales, relative to SCALE_CELL
HEAD_DEPTH = 0.35         # and their depth
SMOOTH_ITER = 4           # removes surface-nets stair steps before anything else
CAGE = 0.012             # bake cage: the sculpted source hugs the low mesh
VOXEL = 0.005            # remesh size of the sculpted source (scales are 0.042)
GROOVE_DARK = 0.74       # albedo value in a scale groove
SCALE_VARY = 0.09        # +- per-scale albedo variation

ACC_TYPES = {5126: np.float32, 5123: np.uint16, 5121: np.uint8, 5125: np.uint32}
ACC_SIZES = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


# ------------------------------------------------------------ source GLB

def read_glb(path):
    data = open(path, "rb").read()
    jl = struct.unpack("<I", data[12:16])[0]
    doc = json.loads(data[20:20 + jl])
    bin_start = 20 + jl + 8
    return doc, data[bin_start:]


def accessor(doc, binary, idx):
    acc = doc["accessors"][idx]
    view = doc["bufferViews"][acc["bufferView"]]
    dt = ACC_TYPES[acc["componentType"]]
    n = acc["count"] * ACC_SIZES[acc["type"]]
    off = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    arr = np.frombuffer(binary, dt, n, off)
    return arr.reshape(acc["count"], -1) if ACC_SIZES[acc["type"]] > 1 else arr.copy()


def source_bones(doc):
    """[(name, parent, world_pos)] in joint order, as glb.GlbWriter wants."""
    joints = doc["skins"][0]["joints"]
    parent = {}
    for i, node in enumerate(doc["nodes"]):
        for c in node.get("children", []):
            parent[c] = i
    world = {}

    def wpos(i):
        if i not in world:
            t = np.array(doc["nodes"][i].get("translation", [0, 0, 0]), float)
            p = parent.get(i)
            world[i] = t + (wpos(p) if p is not None and p in joints else 0.0)
        return world[i]

    index = {j: k for k, j in enumerate(joints)}
    out = []
    for j in joints:
        p = parent.get(j)
        out.append((doc["nodes"][j]["name"], index.get(p, -1), wpos(j)))
    return out


def source_part(doc, binary, name):
    for prim in doc["meshes"][0]["primitives"]:
        if doc["materials"][prim["material"]]["name"] == name:
            a = prim["attributes"]
            return {
                "name": name,
                "positions": accessor(doc, binary, a["POSITION"]),
                "normals": accessor(doc, binary, a["NORMAL"]),
                "colors": accessor(doc, binary, a["COLOR_0"]),
                "joints": accessor(doc, binary, a["JOINTS_0"]),
                "weights": accessor(doc, binary, a["WEIGHTS_0"]),
                "uvs": accessor(doc, binary, a["TEXCOORD_0"]) if "TEXCOORD_0" in a else None,
                "indices": accessor(doc, binary, prim["indices"]).reshape(-1, 3),
            }
    return None


# --------------------------------------------------------------- helpers

def log(msg):
    print("[remake %6.1fs] %s" % (time.time() - T0, msg), flush=True)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def srgb_to_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(c):
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1.0 / 2.4) - 0.055)


def hex_rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


def worley(p, cell):
    """F1, F2 distances and the id hash of the nearest cell for points p (N,3)."""
    q = p / cell
    base = np.floor(q).astype(np.int64)
    f1 = np.full(len(p), 1e9)
    f2 = np.full(len(p), 1e9)
    nid = np.zeros(len(p))
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                c = base + np.array([dx, dy, dz])
                h = (c[:, 0] * 73856093) ^ (c[:, 1] * 19349663) ^ (c[:, 2] * 83492791)
                h = (h * 2654435761) & 0xFFFFFFFF
                jit = np.stack([((h >> s) & 1023) / 1023.0 for s in (0, 10, 20)], 1)
                d = np.linalg.norm(q - (c + 0.15 + 0.7 * jit), axis=1)
                closer = d < f1
                f2 = np.where(closer, f1, np.minimum(f2, d))
                nid = np.where(closer, (h & 4095) / 4095.0, nid)
                f1 = np.minimum(f1, d)
    return f1, f2, nid


# -------------------------------------------------------------- Blender

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mesh_from_part(name, part):
    """A Blender mesh in glTF space (we stay in glTF axes throughout)."""
    me = bpy.data.meshes.new(name)
    me.from_pydata(part["positions"].astype(float).tolist(), [], part["indices"].tolist())
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    # Skin weights as vertex groups, by joint index.
    joints, weights = part["joints"], part["weights"].astype(float) / 255.0
    groups = {}
    for v in range(len(joints)):
        for k in range(4):
            w = weights[v, k]
            if w <= 0.0:
                continue
            j = int(joints[v, k])
            if j not in groups:
                groups[j] = ob.vertex_groups.new(name="j%d" % j)
            groups[j].add([v], float(w), "REPLACE")
    # Forged colour (rgb) and glow mask (a) as a point colour attribute.
    # The forged bytes are sRGB; Blender colour attributes are linear, and
    # the sRGB albedo image re-encodes on save, so the PNG gets the same
    # colours the vertex-colour shader shows.
    col = me.color_attributes.new("forged", "FLOAT_COLOR", "POINT")
    rgba = part["colors"].astype(float) / 255.0
    rgba[:, :3] = srgb_to_linear(rgba[:, :3])
    col.data.foreach_set("color", rgba.ravel())
    for p in me.polygons:
        p.use_smooth = True
    return ob


def select_only(ob):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


def apply_modifiers(ob):
    select_only(ob)
    for m in list(ob.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def verts_np(me):
    co = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", co)
    return co.reshape(-1, 3)


def normals_np(me):
    n = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("normal", n)
    return n.reshape(-1, 3)


def group_weight(ob, joint_indices):
    """Summed vertex-group weight per vertex for the given joints."""
    want = {g.index for g in ob.vertex_groups if g.name[1:].isdigit() and int(g.name[1:]) in joint_indices}
    w = np.zeros(len(ob.data.vertices))
    for v in ob.data.vertices:
        for g in v.groups:
            if g.group in want:
                w[v.index] += g.weight
    return np.clip(w, 0.0, 1.0)


def sculpt_scales(ob, colors, head_joints):
    """Displaces the high mesh into scales and belly plates, and stores a
    cavity/variation attribute for the albedo bake. The head gets finer,
    shallower scales so the face stays readable at anime proportions."""
    me = ob.data
    p = verts_np(me)
    n = normals_np(me)
    head = smoothstep(0.3, 0.8, group_weight(ob, head_joints))
    f1, f2, cid = worley(p, SCALE_CELL)
    h1, h2, hid = worley(p, SCALE_CELL * HEAD_CELL)
    border = (f2 - f1) * (1.0 - head) + (h2 - h1) * head  # 0 between two scales
    cid = cid * (1.0 - head) + hid * head
    groove = 1.0 - smoothstep(0.0, 0.16, border)
    dome = smoothstep(0.0, 0.55, border)  # scales are slightly domed
    # Belly: glTF +Y is up, the body runs along Z. Plates instead of scales.
    belly = 1.0 - smoothstep(-0.65, -0.25, n[:, 1])
    band = np.abs(((p[:, 2] / BELLY_PLATE) % 1.0) - 0.5) * 2.0  # 1 at a seam
    plate_groove = smoothstep(0.82, 0.97, band)
    # Horns, spikes, claws and teeth stay smooth: their forged colours.
    rgb = np.empty(len(me.vertices) * 4)
    me.color_attributes["forged"].data.foreach_get("color", rgb)
    rgb = rgb.reshape(-1, 4)[:, :3]
    smooth_mask = np.zeros(len(p))
    for key in ("horn", "spike_tip"):
        if key in colors:
            d = np.linalg.norm(rgb - srgb_to_linear(hex_rgb(colors[key])), axis=1)
            smooth_mask = np.maximum(smooth_mask, 1.0 - smoothstep(0.03, 0.12, d))
    teeth = 1.0 - smoothstep(0.05, 0.15, np.linalg.norm(rgb - srgb_to_linear(np.array([0.95, 0.93, 0.85])), axis=1))
    smooth_mask = np.maximum(smooth_mask, teeth)
    keep = (1.0 - smooth_mask) * (1.0 - head * (1.0 - HEAD_DEPTH))
    disp = (dome * 0.4 - groove) * (1.0 - belly) + (-plate_groove * 1.2) * belly
    p2 = p + n * (disp * SCALE_DEPTH * keep)[:, None]
    me.vertices.foreach_set("co", p2.ravel())
    me.update()
    # Albedo modulation: darker grooves, a little per-scale value variation.
    cav = 1.0 - (groove * (1.0 - belly) + plate_groove * belly) * keep
    var = (cid - 0.5) * keep * (1.0 - belly)
    attr = me.color_attributes.new("cavity", "FLOAT_COLOR", "POINT")
    attr.data.foreach_set("color", np.stack([cav, var * 0.5 + 0.5, np.zeros_like(cav), np.ones_like(cav)], 1).ravel())


def split_small_islands(ob, max_thin, max_size):
    """Moves the loose parts of `ob` that are thin (smallest bounding-box
    side under `max_thin`) and small (diagonal under `max_size`) into a new
    object, returned (or None). Decimation collapses parts that size into a
    smear: a character's mouth stroke, eyebrows and glasses rims."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    seen = set()
    small = []
    for v in bm.verts:
        if v.index in seen:
            continue
        island, stack = [], [v]
        seen.add(v.index)
        while stack:
            q = stack.pop()
            island.append(q)
            for e in q.link_edges:
                o = e.other_vert(q)
                if o.index not in seen:
                    seen.add(o.index)
                    stack.append(o)
        co = np.array([q.co for q in island])
        ext = co.max(0) - co.min(0)
        if ext.min() < max_thin and np.linalg.norm(ext) < max_size:
            small.extend(q.index for q in island)
    bm.free()
    if not small:
        return None
    keep = ob.copy()
    keep.data = ob.data.copy()
    keep.name = "keep"
    bpy.context.scene.collection.objects.link(keep)
    mark = np.zeros(len(ob.data.vertices), bool)
    mark[small] = True
    for target, drop in ((ob, mark), (keep, ~mark)):
        bm = bmesh.new()
        bm.from_mesh(target.data)
        bm.verts.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.verts[i] for i in np.nonzero(drop)[0]], context="VERTS")
        bm.to_mesh(target.data)
        bm.free()
    return keep


def make_low(src, head_joints, protect_head=True, low_tris=LOW_TRIS, keep_small=None):
    low = src.copy()
    low.data = src.data.copy()
    low.name = "low"
    bpy.context.scene.collection.objects.link(low)
    keep = split_small_islands(low, *keep_small) if keep_small else None
    if keep is not None:
        low_tris = max(1000, low_tris - len(keep.data.polygons))
    tris = len(low.data.polygons)
    # The head (eyes, teeth, horns) keeps more of its detail; the budget
    # comes out of the body and tail instead.
    mod = low.modifiers.new("decimate", "DECIMATE")
    mod.ratio = min(1.0, low_tris / tris)
    mod.use_collapse_triangulate = True
    if protect_head:
        protect = low.vertex_groups.new(name="protect")
        w = group_weight(low, head_joints)
        for i in np.nonzero(w > 0.0)[0]:
            protect.add([int(i)], float(w[i]), "REPLACE")
        mod.vertex_group = "protect"
        mod.invert_vertex_group = True
        mod.vertex_group_factor = HEAD_KEEP
    apply_modifiers(low)
    if keep is not None:
        bpy.ops.object.select_all(action="DESELECT")
        keep.select_set(True)
        low.select_set(True)
        bpy.context.view_layer.objects.active = low
        bpy.ops.object.join()
    log("low: %d tris" % len(low.data.polygons))
    select_only(low)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.004, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(margin=0.003, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    return low


def bake_material(ob, image):
    mat = bpy.data.materials.new(ob.name + "_bake")
    mat.use_nodes = True
    nt = mat.node_tree
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image
    nt.nodes.active = tex
    ob.data.materials.clear()
    ob.data.materials.append(mat)
    return tex


def high_material(ob, mode, image=None):
    """Emission material: 'albedo' or 'glow' from the colour attributes,
    'flat' (the forged colour alone) or 'cover' (white where a bake ray
    hits). With `image`, also the bake target (for baking onto itself)."""
    mat = bpy.data.materials.new("high_" + mode)
    mat.use_nodes = True
    nt = mat.node_tree
    for nd in list(nt.nodes):
        nt.nodes.remove(nd)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emit = nt.nodes.new("ShaderNodeEmission")
    forged = nt.nodes.new("ShaderNodeVertexColor")
    forged.layer_name = "forged"
    if image is not None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = image
        nt.nodes.active = tex
    if mode == "glow":
        nt.links.new(forged.outputs["Alpha"], emit.inputs["Color"])
    elif mode == "flat":
        nt.links.new(forged.outputs["Color"], emit.inputs["Color"])
    elif mode == "cover":
        emit.inputs["Color"].default_value = (1.0, 1.0, 1.0, 1.0)
    else:
        cav = nt.nodes.new("ShaderNodeVertexColor")
        cav.layer_name = "cavity"
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(cav.outputs["Color"], sep.inputs["Color"])
        # value = mix(0.62, 1.0, cavity) * (1 + (var - 0.5) * 0.18)
        groove = nt.nodes.new("ShaderNodeMapRange")
        groove.inputs["To Min"].default_value = GROOVE_DARK
        groove.inputs["To Max"].default_value = 1.0
        nt.links.new(sep.outputs["Red"], groove.inputs["Value"])
        vary = nt.nodes.new("ShaderNodeMapRange")
        vary.inputs["To Min"].default_value = 1.0 - SCALE_VARY
        vary.inputs["To Max"].default_value = 1.0 + SCALE_VARY
        nt.links.new(sep.outputs["Green"], vary.inputs["Value"])
        mul = nt.nodes.new("ShaderNodeMath")
        mul.operation = "MULTIPLY"
        nt.links.new(groove.outputs["Result"], mul.inputs[0])
        nt.links.new(vary.outputs["Result"], mul.inputs[1])
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs["Factor"].default_value = 1.0
        nt.links.new(forged.outputs["Color"], mix.inputs["A"])
        nt.links.new(mul.outputs["Value"], mix.inputs["B"])
        nt.links.new(mix.outputs["Result"], emit.inputs["Color"])
    nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
    ob.data.materials.clear()
    ob.data.materials.append(mat)


def bake_self(ob, image, mode):
    """Bakes an object's own colour attribute into its UV layout."""
    high_material(ob, mode, image)
    sc = bpy.context.scene
    sc.render.bake.use_selected_to_active = False
    sc.render.bake.margin = 16
    sc.render.bake.margin_type = "EXTEND"
    select_only(ob)
    bpy.ops.object.bake(type="EMIT")
    log("baked %s (self)" % mode)


def bake(high, low, kind, image, high_mode=None, cage=None):
    cage = CAGE if cage is None else cage
    if high_mode:
        high_material(high, high_mode)
    bake_material(low, image)
    sc = bpy.context.scene
    sc.render.bake.use_selected_to_active = True
    sc.render.bake.cage_extrusion = cage
    sc.render.bake.max_ray_distance = cage * 2.0
    sc.render.bake.margin = 16
    sc.render.bake.margin_type = "EXTEND"
    bpy.ops.object.select_all(action="DESELECT")
    high.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = low
    if kind == "NORMAL":
        sc.render.bake.normal_space = "TANGENT"
        bpy.ops.object.bake(type="NORMAL")
    else:
        bpy.ops.object.bake(type="EMIT")
    log("baked %s%s" % (kind, " (%s)" % high_mode if high_mode else ""))


def new_image(name, non_color):
    img = bpy.data.images.new(name, TEX, TEX, alpha=False, float_buffer=False)
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    return img


def clean_normals(px):
    """Flattens bake outliers. Scale bumps tilt the normal by well under 30
    degrees; on tiny pointed parts (claw and spike tips, teeth) subdivision
    rounds the tip and the bake tilts far more, which shows as speckles."""
    n = px[..., :3] * 2.0 - 1.0
    fade = smoothstep(math.cos(math.radians(50)), math.cos(math.radians(30)), n[..., 2])
    n = n * fade[..., None] + np.array([0.0, 0.0, 1.0]) * (1.0 - fade[..., None])
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    out = px.copy()
    out[..., :3] = n * 0.5 + 0.5
    return out


def image_np(img):
    px = np.empty(TEX * TEX * 4, np.float32)
    img.pixels.foreach_get(px)
    return px.reshape(TEX, TEX, 4)


def save_png(img, path, pixels=None):
    if pixels is not None:
        img.pixels.foreach_set(pixels.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()


def low_arrays(low, n_joints):
    """Per-corner unique (vertex, uv) arrays for the GLB writer."""
    me = low.data
    me.calc_loop_triangles()
    uv_layer = me.uv_layers.active.data
    pos = verts_np(me)
    nrm = normals_np(me)
    group_joint = {g.index: int(g.name[1:]) for g in low.vertex_groups if g.name[1:].isdigit()}
    vw = []
    for v in me.vertices:
        ws = sorted(((g.weight, group_joint[g.group]) for g in v.groups if g.weight > 0.0 and g.group in group_joint), reverse=True)[:4]
        vw.append(ws)
    key_index = {}
    out_v, out_uv, idx = [], [], []
    for tri in me.loop_triangles:
        for li, vi in zip(tri.loops, tri.vertices):
            uv = uv_layer[li].uv
            key = (vi, round(uv[0], 6), round(uv[1], 6))
            k = key_index.get(key)
            if k is None:
                k = len(out_v)
                key_index[key] = k
                out_v.append(vi)
                out_uv.append((uv[0], 1.0 - uv[1]))  # glTF v points down
            idx.append(k)
    out_v = np.array(out_v)
    joints = np.zeros((len(out_v), 4), np.uint16)
    weights = np.zeros((len(out_v), 4), np.float64)
    for r, vi in enumerate(out_v):
        for k, (w, j) in enumerate(vw[vi]):
            joints[r, k] = min(j, n_joints - 1)
            weights[r, k] = w
    s = weights.sum(1, keepdims=True)
    s[s == 0] = 1.0
    w8 = np.round(weights / s * 255.0).astype(np.int32)
    w8[:, 0] += 255 - w8.sum(1)  # exact 255 per vertex
    # Albedo comes from the texture; the forged colours stay in the vertex
    # colours because the outline pass tints itself from them. Alpha 0: the
    # glow mask is in the texture.
    lin = np.empty(len(me.vertices) * 4)
    me.color_attributes["forged"].data.foreach_get("color", lin)
    rgb = linear_to_srgb(np.clip(lin.reshape(-1, 4)[:, :3], 0.0, 1.0))
    colors = np.zeros((len(out_v), 4), np.uint8)
    colors[:, :3] = np.round(rgb[out_v] * 255.0).astype(np.uint8)
    return {
        "name": "skin",
        "positions": pos[out_v],
        "normals": nrm[out_v],
        "colors": colors,
        "joints": joints,
        "weights": np.clip(w8, 0, 255).astype(np.uint8),
        "uvs": np.array(out_uv, np.float32),
        "indices": np.array(idx, np.uint32).reshape(-1, 3),
    }


def main(species):
    global T0
    T0 = time.time()
    src = os.path.join(SRC_DIR, species + ".glb")
    doc, binary = read_glb(src)
    with open(os.path.join(ROOT, "data", "species.json")) as f:
        colors = json.load(f)["species"][species]["model"].get("colors", {})
    bones = source_bones(doc)
    head_joints = {i for i, b in enumerate(bones) if b[0] in ("head", "jaw")}
    skin = source_part(doc, binary, "skin")
    eye = source_part(doc, binary, "eye")
    log("source: %d skin verts, %d tris, %d bones" % (len(skin["positions"]), len(skin["indices"]), len(bones)))

    reset()
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 4

    base = mesh_from_part("base", skin)
    sm = base.modifiers.new("smooth", "LAPLACIANSMOOTH")
    sm.iterations = SMOOTH_ITER
    sm.lambda_factor = 0.5
    sm.use_volume_preserve = True
    apply_modifiers(base)

    finish(species, doc, bones, eye, colors, base, head_joints)


def finish(species, doc, bones, eye, colors, base, head_joints, style=None):
    """Everything after the base shape: decimated low mesh, sculpted bake
    source, baked maps and the GLB. `base` needs one vertex group per joint
    ("j<index>") and the "forged" point colour; tools/blender/model_dino.py
    passes a Blender-modelled base instead of the forged skin. `style`
    overrides the scale look (scale_depth, groove_dark, scale_vary), the
    decimation (protect_head, low_tris; keep_small = (thin, size) leaves
    small thin loose parts undecimated), the texture size (tex) and output
    folder (out_dir), the bake cage (cage), whether the bake source is voxel
    remeshed (remesh); normal_source = (positions, normals) gives the written
    mesh the normals of the nearest source vertex instead of its own (the
    characters' faces are shaded with hand-bent normals)."""
    global SCALE_DEPTH, GROOVE_DARK, SCALE_VARY, TEX, CAGE
    if style:
        SCALE_DEPTH = style.get("scale_depth", SCALE_DEPTH)
        GROOVE_DARK = style.get("groove_dark", GROOVE_DARK)
        SCALE_VARY = style.get("scale_vary", SCALE_VARY)
        TEX = style.get("tex", TEX)
        CAGE = style.get("cage", CAGE)
    style = style or {}
    out_dir = style.get("out_dir", OUT_DIR)
    low = make_low(base, head_joints, style.get("protect_head", True), style.get("low_tris", LOW_TRIS),
                   style.get("keep_small"))

    # Bake source: the game mesh itself, subdivided and sculpted, so the
    # maps carry only the scale detail and the bake rays only have to bridge
    # a few millimetres. Ray-casting from the full forged shape instead puts
    # garbage on thin parts (teeth, claws, spikes, frills, wing membranes)
    # where decimation moved the surface by more than a frill is thick: the
    # rays start behind it and pick up its back or the body behind it.
    high = low.copy()
    high.data = low.data.copy()
    high.name = "high"
    bpy.context.scene.collection.objects.link(high)
    high.vertex_groups.clear()
    sub = high.modifiers.new("subdiv", "SUBSURF")
    sub.levels = SUBDIV
    sub.render_levels = SUBDIV
    # Decimation leaves long thin triangles, and noise sampled on their
    # subdivided vertices smears into streaks. A voxel remesh gives the
    # scales evenly spaced vertices to be sculpted on.
    # (style remesh=False skips it: no scales to sculpt, and the voxels would
    # fuse thin layers such as a character's collar, lapels and glasses.)
    if style.get("remesh", True):
        rm = high.modifiers.new("remesh", "REMESH")
        rm.mode = "VOXEL"
        rm.voxel_size = VOXEL
        rm.adaptivity = 0.0
    apply_modifiers(high)
    # Bone weights (for the finer head scales) from the low mesh, and sharp
    # forged colours from the nearest point on the smoothed forged mesh (the
    # decimated low mesh only holds a blurred copy of them).
    for g in low.vertex_groups:
        high.vertex_groups.new(name=g.name)
    high.data.color_attributes.new("forged", "FLOAT_COLOR", "POINT")
    for src, kind in ((low, "VGROUP_WEIGHTS"), (base, "COLOR_VERTEX")):
        dt = high.modifiers.new(kind, "DATA_TRANSFER")
        dt.object = src
        dt.use_vert_data = True
        dt.data_types_verts = {kind}
        dt.vert_mapping = "POLYINTERP_NEAREST"
        if kind == "VGROUP_WEIGHTS":
            dt.layers_vgroup_select_src = "ALL"
            dt.layers_vgroup_select_dst = "NAME"
        else:
            dt.layers_vcol_vert_select_src = "ALL"
            dt.layers_vcol_vert_select_dst = "NAME"
    apply_modifiers(high)
    log("high: %d verts" % len(high.data.vertices))
    sculpt_scales(high, colors, head_joints)
    log("sculpted scales")

    os.makedirs(out_dir, exist_ok=True)
    base.hide_render = True
    # Where a bake ray misses (the smoothed high surface pulls away from the
    # low one on sharp tips), fall back to a flat normal and to the low
    # mesh's own forged colour instead of black.
    img_c = new_image("cover", True)
    bake(high, low, "EMIT", img_c, "cover")
    hit = image_np(img_c)[..., :1] > 0.5
    missed = int((~hit).sum())
    img_f = new_image("fallback", False)
    bake_self(low, img_f, "flat")
    fallback = image_np(img_f).copy()
    img_fg = new_image("fallback_glow", True)
    bake_self(low, img_fg, "glow")
    fallback_glow = image_np(img_fg)[..., 0].copy()

    img_n = new_image("normal", True)
    bake(high, low, "NORMAL", img_n)
    normal = np.where(hit, image_np(img_n), np.array([0.5, 0.5, 1.0, 1.0], np.float32))
    save_png(img_n, os.path.join(out_dir, species + "_normal.png"), clean_normals(normal))

    img_a = new_image("albedo", False)
    bake(high, low, "EMIT", img_a, "albedo")
    albedo = np.where(hit, image_np(img_a), fallback)
    img_g = new_image("glow", True)
    bake(high, low, "EMIT", img_g, "glow")
    albedo[..., 3] = np.where(hit[..., 0], image_np(img_g)[..., 0], fallback_glow)
    out_img = bpy.data.images.new("albedo_out", TEX, TEX, alpha=True, float_buffer=False)
    save_png(out_img, os.path.join(out_dir, species + "_albedo.png"), albedo)
    log("ray misses filled: %d texels" % missed)

    part = low_arrays(low, len(bones))
    if "normal_source" in style:
        from mathutils.kdtree import KDTree
        sp, sn = style["normal_source"]
        kd = KDTree(len(sp))
        for i, q in enumerate(sp):
            kd.insert(q, i)
        kd.balance()
        part["normals"] = np.array([sn[kd.find(q)[1]] for q in part["positions"]], np.float32)
    parts = [part] + ([eye] if eye else [])
    out = os.path.join(out_dir, species + ".glb")
    GlbWriter().write(out, bones, parts, name=doc["nodes"][doc["scenes"][0]["nodes"][0]]["name"])
    log("wrote %s: %d verts, %d tris (base %d tris)" % (out, len(part["positions"]), len(part["indices"]), len(base.data.polygons)))


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    main(argv[0] if argv else "emberfang")
