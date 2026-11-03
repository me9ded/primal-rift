"""A dinosaur modelled in Blender, on the forged skeleton.

remake_dino.py keeps the forged (SDF) shape and only re-meshes and textures
it. This script replaces the shape itself: the body is grown in Blender with
the Skin modifier from a graph of nodes placed around the forged bones, then
subdivided into smooth, even quads. Each node has an elliptical radius, so
thighs, chest, skull and tail get real volume and taper instead of the
forge's blended primitives. Horns, back spikes, teeth and claws are separate
modelled pieces.

  body:  spine, tail, neck, skull, legs and arms in one skin graph
  jaw:   its own skin graph hinged under the skull, so the mouth is two
         separate surfaces and opening it can't stretch the upper lip
  parts: cones for teeth, claws, horns and spikes, coloured from the species

Weights come from Blender's automatic (bone heat) weights on an armature
built from the forged joints; the jaw piece is bound to the jaw bone alone.
Colours (stripes, belly, glow mask) are transferred from the nearest point of
the forged skin, so species patterns carry over. Everything after that, the
low mesh, scale sculpt, bakes and GLB, is remake_dino.finish(), so the
output contract is the same as an HD remake: same bones, same files.

Usage (Blender 5.x):
  blender -b --factory-startup -P tools/blender/model_dino.py -- emberfang
  blender -b --factory-startup -P tools/blender/model_dino.py -- emberfang --preview=/abs/dir
--preview renders the modelled base (vertex colours) instead of exporting.
"""
import json
import math
import os
import sys
import time

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import remake_dino as R  # noqa: E402

SUBDIV = 2
# Subdivision pulls a skin hull in towards its nodes; node radii are scaled
# up by this so the radii in the plans read as the finished thickness.
RADIUS_GAIN = 1.22
WHITE = "#fffaf0"


# ------------------------------------------------------------ body plans
#
# A plan is a list of chains. Each node is (anchor, offset, radius):
#   anchor  a bone name, or "a>b@t" for the point t of the way from bone a
#           to bone b; "~L" in a name is mirrored to "_R" for the other side
#   offset  added to the anchor (model units, glTF axes: +Y up, -Z forward)
#   radius  (side-to-side, up-down) half-thickness of the body there, or
#           (side, up-down, False) for a radius used as is, without
#           RADIUS_GAIN (the skull, tuned so the forged eyes sit in it)
# Consecutive nodes in a chain are joined; a chain may start at a node of
# an earlier chain of the same island by naming it ("@name") to branch.
# A plan returns islands, each a list of chains made into one skin hull.
# Legs and arms are islands of their own, sunk into the body: one hull
# branching four ways at the hips folds into boxes.

def theropod(f):
    hw = float(f.get("head_width", 1.0))
    hl = float(f.get("head_length", 1.0))
    jd = float(f.get("jaw_depth", 1.0))
    body = [
        ("tail5", (0, -0.01, 0.28), (0.018, 0.018), "tail_tip"),
        ("tail5", (0, 0, 0), (0.05, 0.055), None),
        ("tail4", (0, 0, 0), (0.085, 0.095), None),
        ("tail3", (0, 0, 0), (0.12, 0.14), None),
        ("tail2", (0, 0.01, 0), (0.16, 0.19), None),
        ("tail1", (0, 0.02, 0), (0.21, 0.25), None),
        ("tail0", (0, 0.02, 0), (0.26, 0.31), None),
        ("hips", (0, 0.02, 0), (0.30, 0.36), "hips"),
        ("hips>spine@0.5", (0, -0.06, 0), (0.33, 0.40), "belly"),
        ("spine", (0, 0.0, 0), (0.30, 0.37), "chest"),
        ("neck0", (0, 0.03, 0), (0.21, 0.25), None),
        ("neck1", (0, 0.03, 0), (0.165, 0.2), None),
        # Skull: wide where the eyes sit (they are set into it, not on
        # it), then a snout tapering in width and depth. Its underside runs
        # level along the mouth line just above the jaw.
        ("head", (0, 0.13, 0.03), (0.23 * hw, 0.25, False), "skull_back"),
        ("head", (0, 0.14, -0.18), (0.27 * hw, 0.25, False), "skull"),
        ("head", (0, 0.09, -0.42 * hl), (0.22 * hw, 0.19, False), None),
        ("head", (0, 0.07, -0.62 * hl), (0.18 * hw, 0.15, False), None),
        ("head", (0, 0.07, -0.74 * hl), (0.11 * hw, 0.11, False), "snout_tip"),
    ]
    # Lower jaw: slightly narrower than the snout and tucked up under it, so
    # the closed mouth is a line, not a gap.
    jaw = [
        ("jaw", (0, -0.05, 0.06), (0.15 * hw, 0.12 * jd, False), "jaw_root"),
        ("jaw", (0, -0.07, -0.25 * hl), (0.13 * hw, 0.1 * jd, False), None),
        ("jaw", (0, -0.07, -0.45 * hl), (0.1 * hw, 0.085 * jd, False), None),
        ("jaw", (0, -0.055, -0.62 * hl), (0.07 * hw, 0.065 * jd, False), "chin"),
    ]
    islands = [[body]]
    for s in ("_L", "_R"):
        leg = [[
            ("thigh" + s, (-0.12 if s == "_L" else 0.12, 0.16, 0.0), (0.17, 0.22), None),
            ("thigh" + s, (0, 0.0, 0.02), (0.19, 0.25), None),
            ("thigh%s>shin%s@0.55" % (s, s), (0, 0, 0.03), (0.15, 0.19), None),
            ("shin" + s, (0, 0, 0), (0.095, 0.1), None),
            ("shin%s>foot%s@0.5" % (s, s), (0, 0, 0.02), (0.07, 0.075), None),
            ("foot" + s, (0, 0.0, 0), (0.06, 0.06), "ankle" + s),
            ("toes" + s, (0, 0.0, 0.04), (0.08, 0.05), "ball" + s),
        ]]
        sx = 1.0 if s == "_L" else -1.0
        for dx, dz in ((-0.07, -0.17), (0.0, -0.2), (0.07, -0.16)):
            leg.append([
                ("@ball" + s, None, None, None),
                ("toes" + s, (dx * sx, -0.015, dz * 0.6), (0.04, 0.035), None),
                ("toes" + s, (dx * sx * 1.3, -0.02, dz), (0.028, 0.026), "toe%s%d" % (s, int(dx * 100))),
            ])
        islands.append(leg)
        arm = [[
            ("arm" + s, (-0.15 if s == "_L" else 0.15, 0.06, 0.02), (0.08, 0.09), None),
            ("arm" + s, (0, 0.02, 0), (0.1, 0.11), None),
            ("forearm" + s, (0, 0, 0), (0.06, 0.065), None),
            ("hand" + s, (0, 0, 0), (0.04, 0.035), "hand" + s),
        ]]
        for dx in (-0.025, 0.03):
            arm.append([
                ("@hand" + s, None, None, None),
                ("hand" + s, (dx * sx, -0.03, -0.08), (0.022, 0.02), "finger%s%d" % (s, int(dx * 1000))),
            ])
        islands.append(arm)
    return islands, jaw


PLANS = {"theropod": theropod}


# --------------------------------------------------------------- geometry

class Skeleton:
    def __init__(self, bones):
        self.bones = bones
        self.index = {b[0]: i for i, b in enumerate(bones)}
        self.pos = {b[0]: np.array(b[2], float) for b in bones}

    def anchor(self, a):
        if ">" in a:
            ab, t = a.split("@")
            a0, b0 = ab.split(">")
            return self.pos[a0] * (1.0 - float(t)) + self.pos[b0] * float(t)
        return self.pos[a]


def skin_object(name, sk, chains):
    """One Skin-modifier object from node chains. Returns the object and the
    named node positions."""
    verts, radii, edges, named = [], [], [], {}
    for chain in chains:
        prev = None
        for anchor, offset, radius, label in chain:
            if anchor.startswith("@"):
                prev = named[anchor[1:]][0]
                continue
            p = sk.anchor(anchor) + np.array(offset, float)
            verts.append(p)
            radii.append(radius)
            i = len(verts) - 1
            if label:
                named[label] = (i, p)
            if prev is not None:
                edges.append((prev, i))
            prev = i
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], edges, [])
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.modifiers.new("skin", "SKIN")
    sv = me.skin_vertices[0].data
    for i, r in enumerate(radii):
        g = RADIUS_GAIN if len(r) < 3 or r[2] else 1.0
        sv[i].radius = (r[0] * g, r[1] * g)
    sv[0].use_root = True
    sub = ob.modifiers.new("subdiv", "SUBSURF")
    sub.levels = SUBDIV
    sub.render_levels = SUBDIV
    R.apply_modifiers(ob)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob, {k: v[1] for k, v in named.items()}


def cone(name, base, tip, r0, r1=0.0, segs=10, bend=None):
    """A tapered cone from `base` to `tip`, optionally bent toward `bend`
    at the tip (claws, horns)."""
    base, tip = Vector(base), Vector(tip)
    axis = tip - base
    up = Vector((0, 1, 0)) if abs(axis.normalized().y) < 0.9 else Vector((1, 0, 0))
    u = axis.cross(up).normalized()
    v = axis.cross(u).normalized()
    rings = 5
    verts, faces = [], []
    for k in range(rings + 1):
        t = k / rings
        c = base + axis * t
        if bend is not None:
            c += Vector(bend) * (t * t)
        r = r0 * (1.0 - t) + r1 * t
        for j in range(segs):
            a = 2 * math.pi * j / segs
            verts.append(c + (u * math.cos(a) + v * math.sin(a)) * max(r, 1e-4))
    for k in range(rings):
        for j in range(segs):
            a, b = k * segs + j, k * segs + (j + 1) % segs
            faces.append((a, b, b + segs, a + segs))
    verts.append(base)
    faces += [(len(verts) - 1, (j + 1) % segs, j) for j in range(segs)]
    if r1 > 0:
        verts.append(base + axis + (Vector(bend) if bend else Vector()))
        top = rings * segs
        faces += [(len(verts) - 1, top + j, top + (j + 1) % segs) for j in range(segs)]
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(p) for p in verts], [], faces)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)  # outward, whatever the winding
    bm.to_mesh(me)
    bm.free()
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    for p in me.polygons:
        p.use_smooth = True
    return ob


def mouth_line(body, head, hl):
    """y of the skull's underside along the snout, as a function of z."""
    zs = [head[2] - (0.25 + 0.5 * hl) * t for t in np.linspace(0, 1, 9)]
    ys = [float(surface_point(body, (0, head[1] - 0.25, z), (0, -1, 0), inside=(0, head[1] + 0.05, z))[1]) for z in zs]
    return lambda z: float(np.interp(-z, [-v for v in zs], ys))


def surface_point(ob, origin, direction, inside=None):
    """Where a ray from `origin` along `direction` leaves `ob` (or origin)."""
    if inside is not None:
        # Cast from inside the body outward instead (the underside of the
        # skull, which a ray from below would meet the jaw first for).
        hit, loc, _n, _i = ob.ray_cast(Vector(inside), Vector(direction))
        return np.array(loc) if hit else np.array(origin)
    o = Vector(origin) + Vector(direction) * 2.0
    hit, loc, _n, _i = ob.ray_cast(o, -Vector(direction))
    return np.array(loc) if hit else np.array(origin)


def parts(sk, f, colors, body, jaw, named):
    """Teeth, claws, horns and back spikes as separate pieces. Returns
    [(object, colour hex or None, bone)]."""
    out = []
    horn = colors.get("horn", "#ffd34d")
    if f.get("teeth", False):
        # Upper teeth along the outside of the upper lip, hanging over the
        # jaw the way cartoon theropods show them with the mouth shut.
        head = sk.pos["head"]
        hl = float(f.get("head_length", 1.0))
        lip_y = mouth_line(body, head, hl)
        n = 6
        for side in (1, -1):
            for k in range(n):
                t = (k + 0.5) / n
                z = head[2] - (0.3 + t * 0.4) * hl
                y = lip_y(z) + 0.03
                edge = surface_point(body, (0, y, z), (side, 0, 0))
                root = edge - np.array((side * 0.01, 0, 0))
                size = 0.08 - t * 0.025
                # The tip clears the side of the jaw it hangs over.
                cheek = surface_point(jaw, (0, y - size, z), (side, 0, 0))
                tip = np.array((side * max(abs(root[0]) - 0.005, abs(cheek[0]) + 0.01), y - size, z - 0.008))
                out.append((cone("tooth", root + (0, 0.015, 0), tip, 0.02 - t * 0.005), WHITE, "head"))
    for name, p in named.items():
        if name.startswith("toe"):
            s = "_L" if "_L" in name else "_R"
            d = p - named["ball" + s]
            d = d / np.linalg.norm(d)
            out.append((cone("claw", p - d * 0.01, p + d * 0.075, 0.026, 0.0, bend=(0, -0.04, 0)), "#2a1a1a", "toes" + s))
        elif name.startswith("finger"):
            s = "_L" if "_L" in name else "_R"
            out.append((cone("claw", p, p + np.array((0, -0.05, -0.035)), 0.018, 0.0, bend=(0, -0.02, 0)), "#2a1a1a", "hand" + s))
    for k in range(int(f.get("horns", 0))):
        side = 1 if k % 2 == 0 else -1
        e = sk.pos["eye_L" if side > 0 else "eye_R"]
        base = surface_point(body, e + (side * -0.06, 0.04, 0.09), (side * 0.3, 1, 0.2))
        out.append((cone("horn", base - (0, 0.02, 0), base + (side * 0.05, 0.16, 0.1), 0.045, 0.0, bend=(0, 0.0, 0.05)), horn, "head"))
    n = int(f.get("back_spikes", 0))
    for k in range(n):
        t = k / max(1, n - 1)
        z = float(sk.pos["neck0"][2]) * (1.0 - t) + float(sk.pos["tail3"][2]) * t
        top = surface_point(body, (0, 1.2, z), (0, 1, 0))
        h = 0.17 * (1.0 - abs(t - 0.35) * 0.9)
        out.append((cone("spike", top - (0, 0.03, 0), top + (0, h, 0.05), 0.05, 0.0), horn, None))
    return out


# ------------------------------------------------------------ weighting

def make_armature(sk):
    arm = bpy.data.armatures.new("rig")
    ob = bpy.data.objects.new("rig", arm)
    bpy.context.scene.collection.objects.link(ob)
    R.select_only(ob)
    bpy.ops.object.mode_set(mode="EDIT")
    children = {}
    for i, (_n, parent, _p) in enumerate(sk.bones):
        children.setdefault(parent, []).append(i)
    eb = {}
    for i, (name, parent, p) in enumerate(sk.bones):
        b = arm.edit_bones.new("j%d" % i)
        b.head = Vector(p)
        kids = [c for c in children.get(i, []) if not sk.bones[c][0].startswith("eye")]
        if kids:
            tail = np.mean([sk.bones[c][2] for c in kids], axis=0)
        elif parent >= 0:
            tail = np.array(p) + (np.array(p) - np.array(sk.bones[parent][2])) * 0.5
        else:
            tail = np.array(p) + (0, 0.1, 0)
        if np.linalg.norm(tail - np.array(p)) < 1e-3:
            tail = np.array(p) + (0, 0.05, 0)
        b.tail = Vector(tail)
        # The root, the eyes and the jaw never deform the body: the jaw
        # piece is weighted on its own.
        b.use_deform = not (name == "root" or name.startswith("eye") or name == "jaw")
        eb[i] = b
    for i, (_n, parent, _p) in enumerate(sk.bones):
        if parent >= 0:
            eb[i].parent = eb[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


def auto_weights(ob, rig):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    for m in list(ob.modifiers):
        ob.modifiers.remove(m)
    ob.parent = None


def bind_all(ob, joint):
    g = ob.vertex_groups.get("j%d" % joint) or ob.vertex_groups.new(name="j%d" % joint)
    g.add(list(range(len(ob.data.vertices))), 1.0, "REPLACE")


def nearest_weights(ob, body):
    """Weights copied from the nearest body surface (spikes, horns)."""
    for g in body.vertex_groups:
        if ob.vertex_groups.get(g.name) is None:
            ob.vertex_groups.new(name=g.name)
    dt = ob.modifiers.new("w", "DATA_TRANSFER")
    dt.object = body
    dt.use_vert_data = True
    dt.data_types_verts = {"VGROUP_WEIGHTS"}
    dt.vert_mapping = "POLYINTERP_NEAREST"
    dt.layers_vgroup_select_src = "ALL"
    dt.layers_vgroup_select_dst = "NAME"
    R.apply_modifiers(ob)


# --------------------------------------------------------------- colour

def colour_source(forged):
    """A copy of the forged skin without its teeth and gums, so the new
    lips take the surrounding skin colour instead of white smears (the
    new model has its own teeth)."""
    ob = forged.copy()
    ob.data = forged.data.copy()
    ob.name = "paint"
    bpy.context.scene.collection.objects.link(ob)
    col = np.empty(len(ob.data.vertices) * 4)
    ob.data.color_attributes["forged"].data.foreach_get("color", col)
    rgb = R.linear_to_srgb(np.clip(col.reshape(-1, 4)[:, :3], 0, 1))
    mouth = np.zeros(len(rgb), bool)
    for hexc in (WHITE, "#8e2a3c"):
        mouth |= np.linalg.norm(rgb - R.hex_rgb(hexc), axis=1) < 0.08
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.verts[i] for i in np.nonzero(mouth)[0]], context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()
    ob.hide_render = True
    return ob


def forged_colours(ob, forged):
    ob.data.color_attributes.new("forged", "FLOAT_COLOR", "POINT")
    dt = ob.modifiers.new("c", "DATA_TRANSFER")
    dt.object = forged
    dt.use_vert_data = True
    dt.data_types_verts = {"COLOR_VERTEX"}
    dt.vert_mapping = "POLYINTERP_NEAREST"
    dt.layers_vcol_vert_select_src = "ALL"
    dt.layers_vcol_vert_select_dst = "NAME"
    R.apply_modifiers(ob)


def flat_colour(ob, hex_colour, glow=0.0):
    col = ob.data.color_attributes.new("forged", "FLOAT_COLOR", "POINT")
    rgb = R.srgb_to_linear(R.hex_rgb(hex_colour))
    col.data.foreach_set("color", np.tile(np.append(rgb, glow), len(ob.data.vertices)))


def gradient_colour(ob, base_hex, tip_hex, base, tip):
    """Horns and spikes: base colour fading to the tip colour."""
    col = ob.data.color_attributes.new("forged", "FLOAT_COLOR", "POINT")
    p = R.verts_np(ob.data)
    axis = np.array(tip) - np.array(base)
    t = np.clip(((p - np.array(base)) @ axis) / max(1e-6, axis @ axis), 0.0, 1.0)
    a = R.srgb_to_linear(R.hex_rgb(base_hex))
    b = R.srgb_to_linear(R.hex_rgb(tip_hex))
    rgb = a[None, :] * (1.0 - t[:, None]) + b[None, :] * t[:, None]
    col.data.foreach_set("color", np.concatenate([rgb, np.zeros((len(p), 1))], 1).ravel())


# ----------------------------------------------------------------- main

def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    objs[0].name = name
    return objs[0]


def build_base(species):
    src = os.path.join(R.SRC_DIR, species + ".glb")
    doc, binary = R.read_glb(src)
    with open(os.path.join(R.ROOT, "data", "species.json")) as fh:
        model = json.load(fh)["species"][species]["model"]
    colors = model.get("colors", {})
    feats = model.get("features", {})
    bones = R.source_bones(doc)
    sk = Skeleton(bones)
    skin = R.source_part(doc, binary, "skin")
    eye = R.source_part(doc, binary, "eye")
    R.reset()
    forged = R.mesh_from_part("forged", skin)
    forged.hide_render = True
    paint = colour_source(forged)
    islands, jaw_chain = PLANS[model.get("plan", "theropod")](feats)
    hulls, named = [], {}
    for k, chains in enumerate(islands):
        ob, nm = skin_object("body%d" % k, sk, chains)
        hulls.append(ob)
        named.update(nm)
    body = join(hulls, "body")
    jaw, _ = skin_object("jaw", sk, [jaw_chain])
    R.log("body %d tris, jaw %d tris" % (len(body.data.polygons), len(jaw.data.polygons)))
    pieces = parts(sk, feats, colors, body, jaw, named)

    rig = make_armature(sk)
    auto_weights(body, rig)
    forged_colours(body, paint)
    forged_colours(jaw, paint)
    bind_all(jaw, sk.index["jaw"])
    out = [body, jaw]
    for ob, hexc, bone in pieces:
        if ob.name.startswith(("horn", "spike")):
            p = R.verts_np(ob.data)
            lo = p[np.argmin(p[:, 1])]
            hi = p[np.argmax(np.linalg.norm(p - lo, axis=1))]
            gradient_colour(ob, colors.get("horn", hexc), colors.get("spike_tip", hexc), lo, hi)
        else:
            flat_colour(ob, hexc)
        if bone is None:
            nearest_weights(ob, body)
        else:
            bind_all(ob, sk.index[bone])
        out.append(ob)
    base = join(out, "base")
    bpy.data.objects.remove(rig)
    R.log("base: %d tris, %d groups" % (len(base.data.polygons), len(base.vertex_groups)))
    head_joints = {i for i, b in enumerate(bones) if b[0] in ("head", "jaw")}
    return doc, bones, eye, colors, base, head_joints, forged


def preview(base, eye, out_dir, species):
    """Workbench renders of the modelled base in its vertex colours."""
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"
    sc.display.shading.color_type = "VERTEX"
    sc.render.resolution_x, sc.render.resolution_y = 1100, 700
    sc.render.film_transparent = False
    sc.world = bpy.data.worlds.new("w")
    sc.world.color = (0.45, 0.6, 0.75)
    if eye:
        e = R.mesh_from_part("eye", eye)
        flat_colour(e, "#ffb31a")
    # The forged model alongside (behind, in the side view) for comparison.
    forged = bpy.data.objects.get("forged")
    if forged:
        forged.hide_render = False
        forged.location.z = 4.6
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.lens = 50
    # glTF axes in Blender: +Y up, -Z forward. Look at the model's centre.
    centre = Vector((0, 1.1, 0.2))
    shots = {"side": ((9.5, 1.4, 2.5), centre + Vector((0, 0, 2.3))), "three_quarter": ((4.2, 2.0, -4.2), centre),
             "head": ((1.6, 2.0, -2.4), Vector((0, 1.8, -1.3)))}
    for name, (loc, target) in shots.items():
        cam.location = Vector(loc)
        # Look-at with +Y as up (to_track_quat would assume Blender's +Z).
        fwd = (target - cam.location).normalized()
        right = fwd.cross(Vector((0, 1, 0))).normalized()
        up = right.cross(fwd)
        cam.rotation_mode = "QUATERNION"
        cam.rotation_quaternion = Matrix((right, up, -fwd)).transposed().to_quaternion()
        sc.render.filepath = os.path.join(out_dir, "%s_%s.png" % (species, name))
        bpy.ops.render.render(write_still=True)
    R.log("previews in %s" % out_dir)


def main(species, preview_dir=None):
    R.T0 = time.time()
    doc, bones, eye, colors, base, head_joints, forged = build_base(species)
    if preview_dir:
        os.makedirs(preview_dir, exist_ok=True)
        preview(base, eye, preview_dir, species)
        return
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 4
    R.finish(species, doc, bones, eye, colors, base, head_joints)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    prev = None
    names = []
    for a in argv:
        if a.startswith("--preview="):
            prev = a.split("=", 1)[1]
        else:
            names.append(a)
    main(names[0] if names else "emberfang", prev)
