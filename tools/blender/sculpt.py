"""Scripted modelling kit for tools/blender/model_dino.py (and characters).

Shapes are Blender metaballs: ellipsoids and tapered tubes whose fields add
up, so a thigh grows out of the hips and a neck out of the chest instead of
tubes being pushed into a body. The metaball surface is turned into a mesh,
voxel-remeshed to an even density and smoothed, then "sculpted" with
scripted brushes (bumps, dents, creases along curves) and painted point by
point from analytic patterns, so colour edges are as sharp as the mesh is
dense (about 6 mm), not as blurred as a low-poly source.

Everything is in glTF axes: +Y up, -Z forward, metres.
"""
import math

import bmesh
import bpy
import numpy as np
from mathutils import Quaternion, Vector

# A metaball element of `radius` R and stiffness S has its surface at
# R * sqrt(1 - (threshold / S) ** (1/3)) when alone (measured: 0.575 for
# S = 2, threshold 0.6). Radii given to Meta are surface radii.
STIFF = 2.0
THRESH = 0.6
SURF = math.sqrt(1.0 - (THRESH / STIFF) ** (1.0 / 3.0))


def _rot_to(direction, up=None):
    """Quaternion turning local +X onto `direction`; with `up`, local +Y is
    turned as close to `up` as possible (so a flattened section has a known
    orientation)."""
    d = Vector(direction)
    if d.length < 1e-9:
        return Quaternion()
    x = d.normalized()
    if up is None:
        up = (0, 1, 0) if abs(x.y) < 0.95 else (0, 0, -1)
    y = Vector(up) - x * x.dot(Vector(up))
    if y.length < 1e-6:
        return Vector((1, 0, 0)).rotation_difference(x)
    y.normalize()
    z = x.cross(y)
    from mathutils import Matrix
    return Matrix((x, y, z)).transposed().to_quaternion()


class Meta:
    """A metaball object collecting elements. Each Meta is one blend family:
    elements of different Metas never merge (the jaw stays apart from the
    snout)."""

    def __init__(self, name, resolution=0.012):
        self.mb = bpy.data.metaballs.new(name)
        self.mb.resolution = resolution
        self.mb.render_resolution = resolution
        self.mb.threshold = THRESH
        self.ob = bpy.data.objects.new(name, self.mb)
        bpy.context.scene.collection.objects.link(self.ob)

    def ellipsoid(self, centre, radii, direction=None, stiffness=STIFF, negative=False, up=None):
        """Ellipsoid with surface half-axes `radii`. Without `direction` they
        are (x, y, z) in model space. With it, they are (along `direction`,
        towards `up` (default +Y), across)."""
        e = self.mb.elements.new(type="ELLIPSOID")
        e.co = Vector(centre)
        e.radius = 1.0 / SURF
        e.size_x, e.size_y, e.size_z = (float(r) for r in radii)
        e.rotation = _rot_to(direction, up) if direction is not None else Quaternion()
        e.stiffness = stiffness
        e.use_negative = negative
        return e

    def ball(self, centre, r, **kw):
        return self.ellipsoid(centre, (r, r, r), **kw)

    def capsule(self, a, b, r, stiffness=STIFF, negative=False):
        a, b = Vector(a), Vector(b)
        e = self.mb.elements.new(type="CAPSULE")
        e.co = (a + b) * 0.5
        e.radius = r / SURF
        e.size_x = max(1e-4, (b - a).length * 0.5)
        e.rotation = _rot_to(b - a)
        e.stiffness = stiffness
        e.use_negative = negative
        return e

    def tube(self, points, radii, step=0.5, up=None, stiffness=STIFF):
        """A tapered tube through `points`. `radii[i]` is the surface radius
        there: a number, or (side, up) for an oval section. Built from
        overlapping ellipsoids `step` radii apart, so the taper is smooth."""
        pts = [np.array(p, float) for p in points]
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            ra = np.resize(np.atleast_1d(radii[i]).astype(float), 2)
            rb = np.resize(np.atleast_1d(radii[i + 1]).astype(float), 2)
            seg = np.linalg.norm(b - a)
            n = max(1, int(math.ceil(seg / (step * max(1e-3, min(ra.min(), rb.min()))))))
            d = (b - a) / max(seg, 1e-9)
            last = i == len(pts) - 2
            for k in range(n + (1 if last else 0)):
                t = k / n
                c = a * (1 - t) + b * t
                side, upr = ra * (1 - t) + rb * t
                # Overlapping fields add up: each piece is shrunk so the
                # summed surface lands near the requested radius.
                k_overlap = 0.8
                along = max(seg / n * 0.9, 0.6 * min(side, upr))
                self.ellipsoid(c, (along, upr * k_overlap, side * k_overlap), direction=d, up=up,
                               stiffness=stiffness)

    def to_mesh(self, name):
        dg = bpy.context.evaluated_depsgraph_get()
        me = bpy.data.meshes.new_from_object(self.ob.evaluated_get(dg))
        me.name = name
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        bpy.data.objects.remove(self.ob)
        return ob


# ------------------------------------------------------------- mesh ops

def apply_modifiers(ob):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    for m in list(ob.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def remesh(ob, voxel, smooth_iter=6, smooth=0.5):
    """Even voxel remesh, then a gentle smooth (removes metaball ripples)."""
    rm = ob.modifiers.new("remesh", "REMESH")
    rm.mode = "VOXEL"
    rm.voxel_size = voxel
    rm.adaptivity = 0.0
    if smooth_iter:
        sm = ob.modifiers.new("smooth", "LAPLACIANSMOOTH")
        sm.iterations = smooth_iter
        sm.lambda_factor = smooth
        sm.use_volume_preserve = True
    apply_modifiers(ob)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


def verts(ob):
    n = len(ob.data.vertices)
    p = np.empty(n * 3)
    ob.data.vertices.foreach_get("co", p)
    return p.reshape(n, 3)


def set_verts(ob, p):
    ob.data.vertices.foreach_set("co", np.asarray(p, float).ravel())
    ob.data.update()


def normals(ob):
    ob.data.update()
    n = len(ob.data.vertices)
    v = np.empty(n * 3)
    ob.data.vertices.foreach_get("normal", v)
    return v.reshape(n, 3)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def falloff(d, r):
    """1 at d = 0, 0 at d >= r, smooth."""
    return 1.0 - smoothstep(0.0, 1.0, d / max(r, 1e-9))


# --------------------------------------------------------- sculpt brushes
#
# Brushes move vertices along their normals by `amount` (metres; negative
# dents) with a smooth falloff. Shapes are given in model space.

def brush_ellipsoid(ob, centre, radii, amount, direction=None):
    """Displace inside an ellipsoidal region (local x along `direction`)."""
    p = verts(ob)
    n = normals(ob)
    q = p - np.array(centre)
    if direction is not None:
        m = np.array(_rot_to(direction).to_matrix())
        q = q @ m  # into the ellipsoid's frame
    d = np.sqrt(((q / np.array(radii)) ** 2).sum(1))
    w = falloff(d, 1.0)
    set_verts(ob, p + n * (w * amount)[:, None])


def brush_curve(ob, points, radius, amount, taper=True):
    """Displace along a polyline (ridges, creases); `amount` may be a list
    (one per point) to vary the strength along it."""
    p = verts(ob)
    n = normals(ob)
    pts = np.array(points, float)
    amt = np.broadcast_to(np.array(amount, float), (len(pts),))
    rad = np.broadcast_to(np.array(radius, float), (len(pts),))
    best = np.full(len(p), np.inf)
    w_amt = np.zeros(len(p))
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        ab = b - a
        t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-12), 0.0, 1.0)
        c = a + t[:, None] * ab
        r = rad[i] * (1 - t) + rad[i + 1] * t
        d = np.linalg.norm(p - c, axis=1) / r
        s = (i + t) / (len(pts) - 1)
        end = np.sin(np.pi * s) ** 0.5 if taper else 1.0
        am = (amt[i] * (1 - t) + amt[i + 1] * t) * end
        closer = d < best
        best = np.where(closer, d, best)
        w_amt = np.where(closer, am, w_amt)
    w = falloff(best, 1.0)
    set_verts(ob, p + n * (w * w_amt)[:, None])


def relax(ob, iterations=2, factor=0.5, mask=None):
    """Laplacian-style relax, optionally weighted by a per-vertex mask."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    for _ in range(iterations):
        co = np.array([v.co for v in bm.verts])
        avg = co.copy()
        for v in bm.verts:
            if v.link_edges:
                avg[v.index] = np.mean([e.other_vert(v).co for e in v.link_edges], axis=0)
        w = factor if mask is None else factor * mask
        new = co + (avg - co) * np.atleast_1d(w)[:, None] if np.ndim(w) else co + (avg - co) * w
        for v in bm.verts:
            v.co = Vector(new[v.index])
    bm.to_mesh(ob.data)
    bm.free()


# ------------------------------------------------------------- body frame

class Spine:
    """A polyline through the body (tail tip ... snout) giving every vertex
    an arc-length coordinate `s` (0 at the first point), its distance from
    the line and an angle around it: 0 on top, +-pi underneath, positive on
    the left (+X)."""

    def __init__(self, points):
        self.pts = np.array(points, float)
        seg = np.linalg.norm(np.diff(self.pts, axis=0), axis=1)
        self.cum = np.concatenate([[0.0], np.cumsum(seg)])
        self.length = float(self.cum[-1])

    def project(self, p):
        best = np.full(len(p), np.inf)
        s = np.zeros(len(p))
        off = np.zeros_like(p)
        tan = np.zeros_like(p)
        for i in range(len(self.pts) - 1):
            a, b = self.pts[i], self.pts[i + 1]
            ab = b - a
            L = max(np.linalg.norm(ab), 1e-9)
            t = np.clip(((p - a) @ ab) / (L * L), 0.0, 1.0)
            c = a + t[:, None] * ab
            d = np.linalg.norm(p - c, axis=1)
            closer = d < best
            best = np.where(closer, d, best)
            s = np.where(closer, self.cum[i] + t * L, s)
            off = np.where(closer[:, None], p - c, off)
            tan = np.where(closer[:, None], ab / L, tan)
        up = np.array([0.0, 1.0, 0.0])
        upl = up - (tan @ up)[:, None] * tan
        upl /= np.maximum(np.linalg.norm(upl, axis=1), 1e-9)[:, None]
        side = np.cross(upl, tan)  # +X for a creature facing -Z
        ang = np.arctan2(-(off * side).sum(1), (off * upl).sum(1))
        return s, best, ang


# ------------------------------------------------------------- painting

def hex_rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


def srgb_to_linear(c):
    c = np.asarray(c, float)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def value_noise(p, freq, seed=0.0):
    """Cheap smooth 3D value noise in [0, 1] (for wobbly paint edges)."""
    q = np.asarray(p, float) * freq + seed
    i = np.floor(q)
    f = q - i
    u = f * f * (3 - 2 * f)

    def h(o):
        x = i + o
        return np.modf(np.sin(x @ np.array([127.1, 311.7, 74.7]) + seed * 13.0) * 43758.5453)[0] % 1.0

    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (u[:, 0] if dx else 1 - u[:, 0]) * (u[:, 1] if dy else 1 - u[:, 1]) * (u[:, 2] if dz else 1 - u[:, 2])
                out = out + w * h(np.array([dx, dy, dz], float))
    return np.abs(out)


def write_colours(ob, rgb_srgb, glow=None, name="forged"):
    """Store sRGB colours (and the glow mask in alpha) as the linear point
    colour attribute the bake stage reads."""
    if name in ob.data.color_attributes:
        ob.data.color_attributes.remove(ob.data.color_attributes[name])
    col = ob.data.color_attributes.new(name, "FLOAT_COLOR", "POINT")
    a = np.zeros(len(rgb_srgb)) if glow is None else np.asarray(glow, float)
    data = np.concatenate([srgb_to_linear(np.clip(rgb_srgb, 0, 1)), a[:, None]], 1)
    col.data.foreach_set("color", data.ravel())


# ------------------------------------------------------------ hard parts

def horn_shape(name, base, tip, r0, bend=(0, 0, 0), flat=1.0, segs=14, rings=10, power=1.0):
    """A curved, tapering horn/claw/tooth from `base` to `tip`, bowed by
    `bend` (an offset at the tip that grows with t^2). `flat` < 1 squashes
    the cross-section sideways (blade-like claws and teeth). The tip is
    pointed; the base is open (sunk into the body)."""
    base, tip, bend = np.array(base, float), np.array(tip, float), np.array(bend, float)
    axis = tip - base
    L = np.linalg.norm(axis)
    fwd = axis / L
    ref = np.array([0, 1, 0]) if abs(fwd[1]) < 0.9 else np.array([1, 0, 0])
    # The squashed direction is sideways to the bend (claws are narrow
    # across, deep along the curl).
    bdir = bend - (bend @ fwd) * fwd
    if np.linalg.norm(bdir) > 1e-6:
        v = bdir / np.linalg.norm(bdir)
        u = np.cross(fwd, v)
    else:
        u = np.cross(fwd, ref)
        u /= np.linalg.norm(u)
        v = np.cross(u, fwd)
    vs, faces = [], []
    for k in range(rings + 1):
        t = k / rings
        c = base + axis * t + bend * t * t
        r = r0 * (1.0 - t) ** power
        for j in range(segs):
            a = 2 * math.pi * j / segs
            vs.append(c + (u * math.cos(a) * flat + v * math.sin(a)) * max(r, 1e-4))
    for k in range(rings):
        for j in range(segs):
            a, b = k * segs + j, k * segs + (j + 1) % segs
            faces.append((a, b, b + segs, a + segs))
    vs.append(base - fwd * r0 * 0.3)
    faces += [(len(vs) - 1, (j + 1) % segs, j) for j in range(segs)]
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(p) for p in vs], [], faces)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    sub = ob.modifiers.new("s", "SUBSURF")
    sub.levels = 1
    apply_modifiers(ob)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    objs[0].name = name
    return objs[0]


# ------------------------------------------------------------------ eyes

def eye_frame(gaze, up=(0, 1, 0)):
    g = np.asarray(gaze, float)
    g = g / np.linalg.norm(g)
    right = np.cross(np.asarray(up, float), g)
    right /= np.linalg.norm(right)
    return g, right, np.cross(g, right)


def eye_part(centre, radius, gaze, joint, iris_rgb255, up=(0, 1, 0), lat=28, lon=40):
    """A smooth eyeball in the forged eye-part format: UV is the eye-plane
    coordinate (-1..1) on the front, (2, 2) behind, for eye.gdshader."""
    g, right, upv = eye_frame(gaze, up)
    c = np.asarray(centre, float)
    pos, nrm, uvs = [], [], []
    for i in range(lat + 1):
        th = math.pi * i / lat
        for j in range(lon):
            ph = 2 * math.pi * j / lon
            d = g * math.cos(th) + (right * math.cos(ph) + upv * math.sin(ph)) * math.sin(th)
            pos.append(c + d * radius)
            nrm.append(d)
            uvs.append([d @ right, d @ upv] if d @ g > -0.05 else [2.0, 2.0])
    tris = []
    for i in range(lat):
        for j in range(lon):
            a, b = i * lon + j, i * lon + (j + 1) % lon
            cc, dd = (i + 1) * lon + j, (i + 1) * lon + (j + 1) % lon
            tris += [[a, cc, dd], [a, dd, b]]
    n = len(pos)
    return {
        "positions": np.array(pos, np.float32),
        "normals": np.array(nrm, np.float32),
        "colors": np.tile(np.array(list(iris_rgb255) + [0], np.uint8), (n, 1)),
        "joints": np.tile(np.array([joint, 0, 0, 0], np.uint16), (n, 1)),
        "weights": np.tile(np.array([255, 0, 0, 0], np.uint8), (n, 1)),
        "uvs": np.array(uvs, np.float32),
        "indices": np.array(tris, np.uint32),
    }


def merge_parts(a, b, name="eye"):
    off = len(a["positions"])
    out = {"name": name}
    for k in ("positions", "normals", "colors", "joints", "weights", "uvs"):
        out[k] = np.concatenate([a[k], b[k]])
    out["indices"] = np.concatenate([a["indices"], b["indices"] + off])
    return out
