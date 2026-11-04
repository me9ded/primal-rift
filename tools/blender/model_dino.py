"""A dinosaur modelled in Blender, on the forged skeleton.

remake_dino.py keeps the forged (SDF) shape and only re-meshes and textures
it. This script replaces the shape and the paint:

  shape  Metaball forms (tools/blender/sculpt.py) placed on the forged
         bones: ellipsoid muscle masses and tapered tubes whose fields add
         up, so thighs grow out of the hips and the neck out of the chest.
         The upper head and the lower jaw are separate blend families, so
         the mouth is two surfaces and opening it can't stretch a lip.
  detail Scripted sculpt brushes: brow ridges, eyelids round the forged
         eyes, nostrils, cheek and jaw muscles, knees, ankles.
  paint  Colours computed per vertex of the 6 mm remeshed surface from the
         species palette and pattern (stripes, belly, mouth), so edges are
         crisp instead of carried over from the low-resolution forged skin.
  parts  Curved, blade-like teeth, hooked claws, horns and back spikes.

Weights come from Blender's automatic (bone heat) weights on an armature
built from the forged joints; the jaw is bound to the jaw bone alone. The
low mesh, bakes and GLB are remake_dino.finish(), so the output has the
same contract as an HD remake: same bones, same files.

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
import sculpt as S  # noqa: E402

VOXEL = 0.006
WHITE = "#fffaf0"
MOUTH = "#7a2232"
CLAW = "#2a1c1c"

# The bake stage's scales, toned down for the modelled look: shallow, and
# barely darker in the grooves, so the cel shading reads clean forms.
# The modelled head is a large share of the mesh, so it isn't protected
# from decimation (that starved the body); quadric decimation keeps detail
# where the curvature is anyway. A slightly bigger budget than a remake.
STYLE = {"scale_depth": 0.0018, "groove_dark": 0.93, "scale_vary": 0.04, "protect_head": False, "low_tris": 18000}


class Skeleton:
    def __init__(self, bones):
        self.bones = bones
        self.index = {b[0]: i for i, b in enumerate(bones)}
        self.pos = {b[0]: np.array(b[2], float) for b in bones}

    def __getitem__(self, name):
        return self.pos[name]

    def lerp(self, a, b, t):
        return self.pos[a] * (1.0 - t) + self.pos[b] * t


def V(*a):
    return np.array(a, float)


# ------------------------------------------------------------- theropod

def theropod(sk, f):
    """Big bipedal predator built like a tyrannosaur: barrel chest, thick
    neck, drumstick thighs, a deep boxy head and small arms. Returns
    the body and jaw Metas and the landmarks the detail, paint and parts
    stages need."""
    hw = float(f.get("head_width", 1.0))
    hl = float(f.get("head_length", 1.0))
    jd = float(f.get("jaw_depth", 1.0))
    body = S.Meta("body")
    jaw = S.Meta("jaw")
    H, J = sk["head"], sk["jaw"]
    eye = sk["eye_L"]

    # Torso: hips, a deep belly and a chest that narrows into the neck.
    body.ellipsoid(sk["hips"] + V(0, 0.05, 0.0), (0.31, 0.34, 0.47))
    body.ellipsoid(sk.lerp("hips", "spine", 0.55) + V(0, 0.0, 0), (0.34, 0.345, 0.54))
    body.ellipsoid(sk["spine"] + V(0, -0.03, -0.05), (0.31, 0.36, 0.34))
    # Neck, rising and thinning into the back of the skull.
    neck = [sk["spine"] + V(0, 0.05, -0.12), sk["neck0"] + V(0, 0.04, -0.02), sk["neck1"] + V(0, 0.03, 0),
            H + V(0, 0.08, -0.06)]
    body.tube(neck, [(0.26, 0.3), (0.23, 0.27), (0.19, 0.22), (0.17, 0.19)])
    # Throat under the jaw hinge, so the neck meets the jaw in a soft dewlap.
    body.ellipsoid(H + V(0, -0.11, -0.04), (0.19, 0.12, 0.16), direction=(0, -0.3, -1))
    # Tail: oval (taller than wide), long taper.
    tail = [sk["hips"] + V(0, 0.04, 0.15), sk["tail0"], sk["tail1"], sk["tail2"], sk["tail3"], sk["tail4"],
            sk["tail5"], sk["tail5"] + V(0, -0.02, 0.3)]
    body.tube(tail, [(0.31, 0.35), (0.29, 0.33), (0.23, 0.27), (0.175, 0.205), (0.125, 0.15), (0.085, 0.1),
                     (0.05, 0.06), (0.016, 0.018)])

    # Skull: a broad cranium the eyes sit in, cheek (jaw muscle) bulges
    # behind the eyes and a long snout that tapers in width and depth.
    tip_z = H[2] - 0.86 * hl
    body.ellipsoid(V(0, eye[1] - 0.01, eye[2] + 0.07), (0.24 * hw, 0.24, 0.32))
    for s in (1, -1):
        body.ellipsoid(V(s * 0.15 * hw, H[1] + 0.04, H[2] - 0.04), (0.15, 0.18, 0.18))
    snout = [V(0, eye[1] - 0.05, eye[2] - 0.08), V(0, H[1] + 0.1, H[2] - 0.55 * hl),
             V(0, H[1] + 0.08, tip_z + 0.1), V(0, H[1] + 0.07, tip_z + 0.035)]
    body.tube(snout, [(0.22 * hw, 0.23), (0.225 * hw, 0.21), (0.205 * hw, 0.18), (0.17 * hw, 0.14)],
              up=(0, 1, 0))
    # Lower jaw: narrower than the snout and tucked under it, so with the
    # mouth shut the two meet in a line.
    jaw.ellipsoid(J + V(0, -0.06, 0.02), (0.18 * hw, 0.12 * jd, 0.15))
    jpts = [J + V(0, -0.055, -0.08), V(0, J[1] - 0.055, H[2] - 0.5 * hl), V(0, J[1] - 0.035, tip_z + 0.09)]
    jaw.tube(jpts, [(0.165 * hw, 0.095 * jd), (0.15 * hw, 0.085 * jd), (0.11 * hw, 0.068 * jd)], up=(0, 1, 0))

    marks = {"tip_z": tip_z, "lip_y": J[1] - 0.005, "legs": {}, "arms": {}}
    for s, side in ((1, "_L"), (-1, "_R")):
        hip, knee, ankle, ball = sk["thigh" + side], sk["shin" + side], sk["foot" + side], sk["toes" + side]
        # Thigh: a big muscle mass hanging from the hip, forward of the bone.
        tdir = knee - hip
        body.ellipsoid(hip + V(s * 0.03, 0.05, 0.02), (0.33, 0.35, 0.37))
        body.ellipsoid(hip + tdir * 0.42 + V(s * 0.05, 0.0, -0.02), (0.42, 0.27, 0.3), direction=tdir,
                       up=(0, 0, -1))
        # Shin with a calf bulge behind it, thin ankle, metatarsus, toes.
        body.tube([knee + V(0, 0.02, 0.0), knee + (ankle - knee) * 0.45, ankle],
                  [0.16, 0.12, 0.09])
        body.ellipsoid(knee + (ankle - knee) * 0.3 + V(0, 0, 0.06), (0.19, 0.11, 0.11), direction=ankle - knee)
        body.tube([ankle, ball + V(0, 0.01, 0.0)], [0.09, 0.08])
        toes = []
        for dx, dz in ((-0.3, -1.0), (0.0, -1.0), (0.32, -0.95)):
            d = V(dx * s, -0.1, dz)
            d /= np.linalg.norm(d)
            tip = ball + d * (0.2 if dx == 0 else 0.16) + V(0, -0.005, 0)
            body.tube([ball, tip], [0.072, 0.045])
            toes.append((tip, d))
        marks["legs"][side] = {"knee": knee, "ankle": ankle, "ball": ball, "toes": toes}
        # Arm: small, from the chest, with two clawed fingers.
        sh, el, wr = sk["arm" + side], sk["forearm" + side], sk["hand" + side]
        body.tube([sh + V(-s * 0.05, 0.04, 0.02), sh, el, wr], [0.075, 0.062, 0.042, 0.034])
        fingers = []
        for dx in (-0.025, 0.03):
            d = V(dx * s * 4, -0.6, -1.0)
            d /= np.linalg.norm(d)
            tip = wr + V(dx * s, 0, 0) + d * 0.07
            body.tube([wr + V(dx * s, 0, 0), tip], [0.03, 0.022])
            fingers.append((tip, d))
        marks["arms"][side] = {"hand": wr, "fingers": fingers}
    return body, jaw, marks


PLANS = {"theropod": theropod}


# ------------------------------------------------------------- details

def detail_theropod(body, jaw, sk, f, marks):
    """Sculpted face and limb detail."""
    hl = float(f.get("head_length", 1.0))
    H = sk["head"]
    for s, side in ((1, "_L"), (-1, "_R")):
        e = sk["eye" + side]
        # Eye socket: the skull is pushed back around the forged eyeball so
        # the whole iris shows, framed by the lids below and brow above.
        S.brush_ellipsoid(body, e + V(s * 0.04, 0.0, -0.01), (0.16, 0.14, 0.16), -0.06)
        # Brow ridge: a heavy ledge over the eye, angled down to the snout.
        S.brush_curve(body, [e + V(-s * 0.02, 0.09, 0.1), e + V(s * 0.02, 0.1, 0.0), e + V(s * 0.0, 0.085, -0.1),
                             e + V(-s * 0.03, 0.06, -0.18)], [0.05, 0.06, 0.055, 0.045], [0.015, 0.026, 0.022, 0.01])
        # Lower lid and the cheek ridge running back from it.
        S.brush_curve(body, [e + V(s * 0.0, -0.08, -0.07), e + V(s * 0.01, -0.095, 0.03), e + V(-s * 0.02, -0.08, 0.13)],
                      0.04, 0.018)
        # Nostril: a raised rim with a dent in it near the snout tip.
        n = V(s * 0.06, H[1] + 0.13, marks["tip_z"] + 0.09)
        S.brush_ellipsoid(body, n, (0.05, 0.04, 0.06), 0.012)
        S.brush_ellipsoid(body, n + V(s * 0.012, 0.0, -0.005), (0.022, 0.016, 0.03), -0.018)
        # Lip crease along the side of the snout.
        S.brush_curve(body, [V(s * 0.17, marks["lip_y"] + 0.02, H[2] - 0.15), V(s * 0.13, marks["lip_y"] + 0.02, H[2] - 0.55 * hl),
                             V(s * 0.09, marks["lip_y"] + 0.02, marks["tip_z"] + 0.08)], 0.03, -0.01)
        leg = marks["legs"][side]
        # Kneecap and the tendon down the back of the ankle.
        S.brush_ellipsoid(body, leg["knee"] + V(0, 0.0, -0.08), (0.07, 0.07, 0.06), 0.02)
        S.brush_ellipsoid(body, leg["ankle"] + V(0, 0.02, 0.05), (0.05, 0.08, 0.04), 0.012)
    # A shallow groove along the top of the snout between the nostrils.
    S.brush_curve(body, [V(0, H[1] + 0.2, H[2] - 0.35), V(0, H[1] + 0.16, marks["tip_z"] + 0.12)], 0.035, -0.008)
    # Chin and jaw muscle.
    for s in (1, -1):
        S.brush_ellipsoid(jaw, sk["jaw"] + V(s * 0.12, -0.06, 0.0), (0.08, 0.07, 0.12), 0.015)


# --------------------------------------------------------------- paint

def seg_dist(p, pts):
    """Distance from each point to a polyline."""
    best = np.full(len(p), np.inf)
    for a, b in zip(pts[:-1], pts[1:]):
        ab = b - a
        t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-12), 0.0, 1.0)
        best = np.minimum(best, np.linalg.norm(p - (a + t[:, None] * ab), axis=1))
    return best


def paint_theropod(body, jaw, sk, model, marks):
    """Primary back, flanks and limbs; a pale belly strip and throat with a
    clean wavy edge; slanted dark stripes over the back that taper to
    points on the flanks; a darker brow saddle; a mouth-coloured inside to
    the lips; dark soles."""
    c = model.get("colors", {})
    prim, sec, acc = (S.hex_rgb(c.get(k, d)) for k, d in
                      (("primary", "#e8502a"), ("secondary", "#ffd690"), ("accent", "#5c1717")))
    pat = model.get("pattern", {})
    stripe = prim * 0.22 + acc * 0.78
    spine_pts = [sk["tail5"] + V(0, -0.02, 0.3), sk["tail5"], sk["tail4"], sk["tail3"], sk["tail2"], sk["tail1"],
                 sk["tail0"], sk["hips"], sk["spine"], sk["neck0"], sk["neck1"], sk["head"],
                 V(0, sk["head"][1] + 0.07, marks["tip_z"])]
    spine = S.Spine(spine_pts)
    head_s = spine.cum[-2]
    J = sk["jaw"]
    hw = 0.2

    for ob, is_jaw in ((body, False), (jaw, True)):
        p = S.verts(ob)
        nrm = S.normals(ob)
        s, dist, ang = spine.project(p)
        rgb = np.tile(prim, (len(p), 1))
        wob = (S.value_noise(p, 9.0) - 0.5) * 0.22
        # Limbs: points nearer a leg or arm chain than the spine.
        limb = np.zeros(len(p))
        if not is_jaw:
            for side in ("_L", "_R"):
                for chain in (["thigh", "shin", "foot", "toes"], ["arm", "forearm", "hand"]):
                    pts = [sk[b + side] for b in chain]
                    if chain[0] == "thigh":
                        pts[0] = pts[0] + V(0, -0.12, 0)
                    d = seg_dist(p, pts)
                    m = S.smoothstep(0.0, 0.05, dist - d - 0.04)
                    if chain[0] == "thigh":
                        # Not the belly between the thighs: only the leg itself.
                        m *= S.smoothstep(0.12, 0.17, np.abs(p[:, 0])) * (d < 0.3)
                    else:
                        m *= d < 0.11  # the arm, not the chest it hangs from
                    limb = np.maximum(limb, m)
        if is_jaw:
            # Lower jaw: pale all over outside (the mouth is painted below).
            belly = np.ones(len(p))
        else:
            # A belly strip under the torso and tail, wider under the throat
            # and neck where the pale jaw continues.
            neck = S.smoothstep(head_s - 0.62, head_s - 0.3, s)
            edge = 2.06 - 0.36 * neck
            belly = S.smoothstep(edge - 0.03, edge + 0.03, np.abs(ang) + wob)
            # The upper lip: a thin pale rim along the bottom of the snout.
            lip = (np.abs(p[:, 1] - (marks["lip_y"] + 0.025)) < 0.022 + wob * 0.03) & (p[:, 2] < J[2] - 0.05)
            belly = np.maximum(belly, lip.astype(float))
            belly *= limb < 0.5
        rgb = rgb * (1 - belly[:, None]) + sec * belly[:, None]
        if pat.get("type") == "stripes" and not is_jaw:
            freq = float(pat.get("freq", 3.0)) * 1.4
            width = float(pat.get("width", 0.34)) * 1.15
            slant = float(pat.get("slant", 0.7))
            u = s * freq + np.abs(ang) * slant * 0.25 + wob * 0.6
            band = np.abs((u % 1.0) - 0.5) * 2.0  # 0 at a stripe centre
            reach = 1.0 - np.abs(ang) / 1.85  # 1 on the spine, 0 low on the flank
            w = width * np.clip(reach, 0, 1) ** 0.7
            sm = 1.0 - S.smoothstep(w - 0.04, w + 0.02, band)  # an edge about 1 cm wide
            sm *= (s > 0.08) * (s < head_s + 0.22) * (1 - belly) * (1 - limb)
            rgb = rgb * (1 - sm[:, None]) + stripe * sm[:, None]
            # A darker saddle over the brows ties the face into the stripes.
            brow = (s > head_s - 0.2) * (np.abs(ang) < 0.75) * (p[:, 1] > sk["eye_L"][1] + 0.045)
            rgb = np.where(brow[:, None], rgb * 0.5 + stripe * 0.5, rgb)
        # Inside of the mouth, under the snout and on top of the jaw, within
        # the jaw's footprint, forward of the hinge.
        inside = ((np.abs(p[:, 0]) < (0.11 if is_jaw else 0.125)) & (p[:, 2] < J[2] + 0.02)
                  & (p[:, 2] > marks["tip_z"] + (0.05 if is_jaw else 0.07)) & (np.abs(p[:, 1] - marks["lip_y"]) < 0.06))
        mouth = inside & ((nrm[:, 1] > 0.3) if is_jaw else (nrm[:, 1] < -0.3))
        rgb[mouth] = S.hex_rgb(MOUTH)
        # A dark grin line along the outside of the mouth seam.
        seam_y = marks["lip_y"] + (-0.004 if is_jaw else 0.004)
        near_seam = np.abs(p[:, 1] - seam_y) < (0.022 if is_jaw else 0.018)
        span = (p[:, 2] < J[2] + 0.04) & (p[:, 2] > marks["tip_z"] - 0.05)
        outside = (np.abs(nrm[:, 0]) > 0.25) | (nrm[:, 2] < -0.5)
        grin = near_seam & span & outside & ~mouth
        rgb[grin] = S.hex_rgb(MOUTH) * 0.75
        if not is_jaw:
            sole = p[:, 1] < 0.035
            rgb[sole] = rgb[sole] * 0.6 + acc * 0.4
        S.write_colours(ob, rgb, np.zeros(len(p)))


# --------------------------------------------------------------- parts

def eyelids(body, model, marks, open_x=0.74, open_top=0.44, open_bottom=0.6, slant=0.3, back=1.5):
    """A thick lid shell round each eyeball: from the almond-shaped opening
    edge (a rolled rim just off the ball, with a dark lid line) back over
    the ball to well inside the head. Coloured from the skin behind it."""
    from mathutils.kdtree import KDTree
    pv = S.verts(body)
    col = body.data.color_attributes["forged"]
    lin = np.zeros(len(col.data) * 4)
    col.data.foreach_get("color", lin)
    lin = lin.reshape(-1, 4)[:, :3]
    kd = KDTree(len(pv))
    for i, q in enumerate(pv):
        kd.insert(q, i)
    kd.balance()
    line = S.srgb_to_linear(S.hex_rgb(model.get("colors", {}).get("accent", "#3a2020"))) * 0.45
    out = []
    nphi, nu = 72, 16
    for centre, radius, gaze, _j in marks["eyes"].values():
        g, right, upv = S.eye_frame(gaze)
        if right[2] > 0:  # +x towards the snout on both sides
            right = -right
        rings = []  # (u, radius factor) from the inner back to the outer back
        for k in range(nu + 1):
            rings.append((1.0 - k / nu, 1.006))
        for k in range(1, nu + 1):
            u = k / nu
            rings.append((u, 1.006 + 0.11 * math.sin(math.pi * min(1.0, u * 1.4)) ** 0.6 * (1 - 0.6 * u)))
        vs, cs = [], []
        for u, rf in rings:
            for j in range(nphi):
                ph = 2 * math.pi * j / nphi
                cx, cy = math.cos(ph), math.sin(ph)
                top = open_top * (1.0 - slant * cx * open_x)
                oy = top if cy > 0 else open_bottom
                edge = 1.0 / math.sqrt((cx / open_x) ** 2 + (cy / oy) ** 2)
                th = (edge + (back - edge) * u ** 1.3) * math.pi / 2
                d = g * math.cos(th) + (right * cx + upv * cy) * math.sin(th)
                pt = centre + d * radius * rf
                vs.append(pt)
                _c, i, _d = kd.find(centre + d * radius * 1.6)
                c = lin[i]
                k = math.exp(-(u / 0.14) ** 2)
                cs.append(c * (1 - k) + line * k)
        faces = []
        for r in range(len(rings) - 1):
            for j in range(nphi):
                a0, b0 = r * nphi + j, r * nphi + (j + 1) % nphi
                faces.append((a0, b0, b0 + nphi, a0 + nphi))
        me = bpy.data.meshes.new("lid")
        me.from_pydata([tuple(v) for v in vs], [], faces)
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()
        ob = bpy.data.objects.new("lid", me)
        bpy.context.scene.collection.objects.link(ob)
        a = ob.data.color_attributes.new("forged", "FLOAT_COLOR", "POINT")
        data = np.concatenate([np.array(cs), np.zeros((len(cs), 1))], 1)
        a.data.foreach_set("color", data.ravel())
        for poly in me.polygons:
            poly.use_smooth = True
        out.append((ob, "head"))
    return out


def rgb_of(c):
    return S.hex_rgb(c) if isinstance(c, str) else np.asarray(c, float)


def mix(a, b, t):
    return rgb_of(a) * (1 - t) + rgb_of(b) * t


def gradient(ob, base_hex, tip_hex, glow=0.0, mid_hex=None, glow_from=0.0):
    """Base-to-tip colour ramp (through `mid_hex` at half way when given),
    glowing only beyond `glow_from` along the length."""
    p = S.verts(ob)
    lo = p[np.argmin(np.linalg.norm(p - p.mean(0), axis=1))]
    far = p[np.argmax(np.linalg.norm(p - lo, axis=1))]
    base = p[np.argmax(np.linalg.norm(p - far, axis=1))]
    t = np.clip(((p - base) @ (far - base)) / max(1e-9, (far - base) @ (far - base)), 0, 1)
    a, b = rgb_of(base_hex), rgb_of(tip_hex)
    if mid_hex is not None:
        m = rgb_of(mid_hex)
        u = np.clip(t * 2, 0, 1)[:, None]
        v = np.clip(t * 2 - 1, 0, 1)[:, None]
        rgb = np.where(t[:, None] < 0.5, a * (1 - u) + m * u, m * (1 - v) + b * v)
    else:
        rgb = a * (1 - t[:, None]) + b * t[:, None]
    S.write_colours(ob, rgb, glow * S.smoothstep(glow_from, min(1.0, glow_from + 0.3), t))


def flat(ob, hexc, glow=0.0):
    S.write_colours(ob, np.tile(S.hex_rgb(hexc), (len(ob.data.vertices), 1)), np.full(len(ob.data.vertices), glow))


def surface_hit(ob, origin, direction):
    """Where a ray cast back toward `origin` from outside along
    `direction` first meets `ob` (the outer surface in that direction)."""
    d = Vector(direction).normalized()
    o = Vector(origin) + d * 3.0
    hit, loc, _n, _i = ob.ray_cast(o, -d)
    return np.array(loc) if hit else np.array(origin)


def parts_theropod(body, jaw, sk, f, model, marks):
    """[(object, bone or None)]: None takes its weights from the body."""
    c = model.get("colors", {})
    horn, tip = c.get("horn", "#ffd34d"), c.get("spike_tip", c.get("horn", "#ffd34d"))
    out = []
    H = sk["head"]
    hl = float(f.get("head_length", 1.0))
    if f.get("teeth", False):
        # Upper teeth hang from the lip over the jaw (a cartoon overbite);
        # smaller lower teeth stand up inside them at the front.
        n = 5
        for s in (1, -1):
            for k in range(n):
                t = (k + 0.5) / n
                z = H[2] - 0.22 - t * (0.56 * hl)
                lip = surface_hit(body, V(s * 0.05, marks["lip_y"] + 0.03, z), (s, -0.25, 0))
                size = 0.09 - 0.03 * abs(t - 0.4)
                root = lip - V(s * 0.016, -0.008, 0)
                tipp = root + V(s * 0.004, -size, -0.014)
                ob = S.horn_shape("tooth", root, tipp, 0.026, bend=(0, 0, -0.014), flat=0.6, segs=10, rings=6)
                flat(ob, WHITE)
                out.append((ob, "head"))
            for k in range(2):
                z = marks["tip_z"] + 0.13 + k * 0.09
                lip = surface_hit(jaw, V(s * 0.03, marks["lip_y"] - 0.04, z), (s * 0.35, 1, 0))
                ob = S.horn_shape("tooth", lip - V(0, 0.01, 0), lip + V(s * 0.004, 0.045, -0.008), 0.014, flat=0.6, segs=10, rings=6)
                flat(ob, WHITE)
                out.append((ob, "jaw"))
    for side, leg in marks["legs"].items():
        for tipp, d in leg["toes"]:
            ob = S.horn_shape("claw", tipp - d * 0.03 + V(0, 0.012, 0), tipp + d * 0.085 + V(0, -0.01, 0), 0.03,
                              bend=(0, -0.045, 0), flat=0.6, power=0.85)
            flat(ob, CLAW)
            out.append((ob, "toes" + side))
    for side, arm in marks["arms"].items():
        for tipp, d in arm["fingers"]:
            ob = S.horn_shape("claw", tipp - d * 0.015, tipp + d * 0.06, 0.02, bend=(0, -0.025, 0.01), flat=0.6, power=0.85)
            flat(ob, CLAW)
            out.append((ob, "hand" + side))
    # Hard parts start dark where they grow out of the skin and brighten to
    # the tip, so they read against the body instead of as flat cut-outs.
    root_dark = mix(c.get("accent", "#3a2020"), c.get("primary", "#808080"), 0.25)
    glows = bool(model.get("features", {}).get("glow"))
    for k in range(int(f.get("horns", 0))):
        s = 1 if k % 2 == 0 else -1
        e = sk["eye_L" if s > 0 else "eye_R"]
        base = surface_hit(body, e + V(-s * 0.06, 0.1, 0.07), (s * 0.35, 1, 0.25))
        ob = S.horn_shape("horn", base - V(0, 0.025, 0), base + V(s * 0.06, 0.15, 0.12), 0.05, bend=(0, -0.02, 0.05),
                          flat=0.8, power=1.1)
        gradient(ob, root_dark, mix(horn, "#ffffff", 0.35), mid_hex=horn)
        out.append((ob, "head"))
    n = int(f.get("back_spikes", 0))
    for k in range(n):
        t = k / max(1, n - 1)
        z = float(sk["neck0"][2]) * (1.0 - t) + float(sk["tail2"][2]) * t
        top = surface_hit(body, V(0, 0, z), (0, 1, 0.15))
        h = 0.26 * (1.0 - abs(t - 0.35) * 0.8)
        # A raised ridge of skin for the spike to grow from.
        S.brush_ellipsoid(body, top + V(0, -0.01, 0.015), (0.045, 0.05, 0.1), 0.025)
        top = surface_hit(body, V(0, 0, z), (0, 1, 0.15))
        # Thin swept-back blades: deep along the spine, narrow across it.
        ob = S.horn_shape("spike", top - V(0, 0.045, -0.01), top + V(0, h, h * 0.62), 0.085 * (0.6 + 0.4 * h / 0.26),
                          bend=(0, -0.012, 0.05), flat=0.3, segs=16, power=1.25)
        gradient(ob, root_dark, tip, 0.8 if glows else 0.0, mid_hex=c.get("glow", horn) if glows else horn,
                 glow_from=0.5)
        out.append((ob, None))
    return out


DETAILS = {"theropod": detail_theropod}
PAINT = {"theropod": paint_theropod}
PARTS = {"theropod": parts_theropod}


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
        # The root, the eyes and the jaw never deform the body: the jaw is
        # weighted on its own.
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
    """Weights copied from the nearest body surface (spikes)."""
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
    S.apply_modifiers(ob)


# ----------------------------------------------------------------- main

EYE_SCALE = 1.15   # the eyeballs, a little bigger than the forged ones
EYE_FORWARD = 0.2  # how far the gaze turns from the forged one toward the snout


def eye_layout(src, sk):
    """{side: (centre, radius, gaze, joint)} from the forged eye part."""
    p = np.array(src["positions"], float)
    uv = np.array(src["uvs"], float)
    joints = np.array(src["joints"])[:, 0]
    out = {}
    for side in ("_L", "_R"):
        c = np.array(sk["eye" + side], float)
        m = np.sign(p[:, 0]) == np.sign(c[0])
        centre = (p[m].max(0) + p[m].min(0)) / 2
        radius = float(np.mean(np.linalg.norm(p[m] - centre, axis=1)))
        front = m & (uv[:, 0] < 1.5)
        g = (p[front] - centre).mean(0)
        g /= np.linalg.norm(g)
        g = g * (1 - EYE_FORWARD) + np.array([0.0, 0.0, -1.0]) * EYE_FORWARD
        out[side] = (centre, radius * EYE_SCALE, g / np.linalg.norm(g), int(np.bincount(joints[m]).argmax()))
    return out


def make_eyes(src, layout):
    """Smooth eyeballs (the forged ones are 12x18 spheres whose facets show
    once they are framed by lids) in the forged eye-part format."""
    iris = tuple(int(v) for v in np.array(src["colors"])[0][:3])
    parts = [S.eye_part(c, r, g, j, iris) for c, r, g, j in layout.values()]
    return S.merge_parts(parts[0], parts[1])


def build_base(species):
    src = os.path.join(R.SRC_DIR, species + ".glb")
    doc, binary = R.read_glb(src)
    with open(os.path.join(R.ROOT, "data", "species.json")) as fh:
        model = json.load(fh)["species"][species]["model"]
    feats = model.get("features", {})
    plan = model.get("plan", "theropod")
    bones = R.source_bones(doc)
    sk = Skeleton(bones)
    src_eye = R.source_part(doc, binary, "eye")
    layout = eye_layout(src_eye, sk)
    eye = make_eyes(src_eye, layout)
    R.reset()
    body_meta, jaw_meta, marks = PLANS[plan](sk, feats)
    marks["eyes"] = layout
    body = S.remesh(body_meta.to_mesh("body"), VOXEL)
    jaw = S.remesh(jaw_meta.to_mesh("jaw"), VOXEL)
    R.log("shape: body %d verts, jaw %d verts" % (len(body.data.vertices), len(jaw.data.vertices)))
    DETAILS[plan](body, jaw, sk, feats, marks)
    PAINT[plan](body, jaw, sk, model, marks)
    pieces = PARTS[plan](body, jaw, sk, feats, model, marks)
    pieces += eyelids(body, model, marks)
    R.log("detail, paint, %d parts" % len(pieces))

    rig = make_armature(sk)
    auto_weights(body, rig)
    bind_all(jaw, sk.index["jaw"])
    out = [body, jaw]
    for ob, bone in pieces:
        if bone is None:
            nearest_weights(ob, body)
        else:
            bind_all(ob, sk.index[bone])
        out.append(ob)
    base = S.join(out, "base")
    bpy.data.objects.remove(rig)
    tri = base.modifiers.new("tri", "TRIANGULATE")
    S.apply_modifiers(base)
    R.log("base: %d tris, %d groups" % (len(base.data.polygons), len(base.vertex_groups)))
    head_joints = {i for i, b in enumerate(bones) if b[0] in ("head", "jaw")}
    return doc, bones, eye, model.get("colors", {}), base, head_joints


def preview(base, eye, out_dir, species):
    """Workbench renders of the modelled base in its vertex colours."""
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"
    sc.display.shading.color_type = "VERTEX"
    sc.display.shading.show_cavity = True
    sc.render.resolution_x, sc.render.resolution_y = 1100, 760
    sc.world = bpy.data.worlds.new("w")
    sc.world.color = (0.45, 0.6, 0.75)
    if eye:
        e = R.mesh_from_part("eye", eye)
        e.data.color_attributes.new("forged", "FLOAT_COLOR", "POINT").data.foreach_set(
            "color", np.tile([1.0, 0.45, 0.02, 1.0], len(e.data.vertices)))
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.lens = 50
    centre = Vector((0, 1.1, 0.2))
    shots = {"side": ((8.5, 1.4, 0.3), centre + Vector((0, 0, 0.1))),
             "three_quarter": ((4.6, 2.2, -4.4), centre),
             "head": ((1.5, 2.1, -2.6), Vector((0, 1.8, -1.35))),
             "front": ((0.0, 1.9, -5.5), Vector((0, 1.3, -0.5))),
             "rear": ((-4.0, 2.4, 4.5), centre)}
    for name, (loc, target) in shots.items():
        cam.location = Vector(loc)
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
    doc, bones, eye, colors, base, head_joints = build_base(species)
    if preview_dir:
        os.makedirs(preview_dir, exist_ok=True)
        preview(base, eye, preview_dir, species)
        return
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 4
    R.finish(species, doc, bones, eye, colors, base, head_joints, style=STYLE)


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
