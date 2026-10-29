"""Body plans. Each plan sculpts one creature family from shared helpers;
species parameters (features, palette, pattern) customise it.

Coordinates: metres, +Y up, the creature faces -Z and stands on y = 0.
Bones have identity rest rotations; the game's rig rotates them in place.
"""
import numpy as np

import mesher
from creature import norm
from sdf import Box, Cut, Ellipsoid, RoundCone, rot_x, rot_y, rot_z

V = lambda *a: np.array(a, float)


# ---------------------------------------------------------------- helpers

def chain(c, names, parent, pts, radii, tag, k=0.06, sigma=None, mat="skin", squash=None):
    """Bones at pts[0..n-1]; round cones between consecutive points."""
    prev = parent
    for i, nm in enumerate(names):
        c.bone(nm, prev, pts[i])
        prev = nm
    for i in range(len(pts) - 1):
        bone = names[min(i, len(names) - 1)]
        sq = None
        kw = {}
        if squash is not None:
            kw = {"squash": squash, "pivot": (pts[i] + pts[i + 1]) / 2}
        c.add(RoundCone(pts[i], pts[i + 1], radii[i], radii[i + 1], bone, k=k, sigma=sigma, mat=mat, **kw), tag)


def mirror(p):
    return np.array([-p[0], p[1], p[2]])


def surface(c, origin, direction, max_dist=1.5):
    """First point where the sculpt surface is crossed going from inside out."""
    o = np.asarray(origin, float)
    d = norm(direction)
    ts = np.linspace(0, max_dist, 300)
    pts = o + ts[:, None] * d
    f = mesher.eval_points(c.prims, pts)
    out = np.where(f > 0)[0]
    if len(out) == 0:
        return pts[-1]
    i = out[0]
    if i == 0:
        return o
    a, b = ts[i - 1], ts[i]
    for _ in range(20):
        m = (a + b) / 2
        if mesher.eval_points(c.prims, (o + m * d)[None])[0] > 0:
            b = m
        else:
            a = m
    return o + a * d


def leg(c, side, hip, knee, ankle, ball, toe_dirs, radii, parent, digitigrade=True, claw=0.06, thigh_bulk=None, toe_r=0.045, prefix=""):
    s = "_L" if side > 0 else "_R"
    names = [prefix + "thigh" + s, prefix + "shin" + s, prefix + "foot" + s, prefix + "toes" + s]
    pts = [hip, knee, ankle, ball]
    for i, nm in enumerate(names):
        c.bone(nm, parent if i == 0 else names[i - 1], pts[i])
    r = radii
    c.add(RoundCone(hip, knee, r[0], r[1], names[0], k=0.07, sigma=0.03), "limb")
    c.add(RoundCone(knee, ankle, r[1] * 0.92, r[2], names[1], k=0.05, sigma=0.03), "limb")
    c.add(RoundCone(ankle, ball, r[2], r[3], names[2], k=0.04, sigma=0.03), "limb")
    if thigh_bulk is not None:
        cen, rad, pitch = thigh_bulk
        c.add(Ellipsoid(cen, rad, names[0], rot=rot_x(pitch), k=0.1, sigma=0.03), "limb")
    for d in toe_dirs:
        tip = ball + np.asarray(d, float)
        c.add(RoundCone(ball, tip, toe_r, toe_r * 0.72, names[3], k=0.035, sigma=0.02), "limb")
        if claw > 0:
            dd = norm(d)
            c.horn(tip + dd * toe_r * 0.2 + V(0, 0.005, 0), tip + dd * claw + V(0, -toe_r * 0.6, 0), toe_r * 0.78,
                   names[3], c.pal["claw"], c.pal["claw"] * 1.6, bend=V(0, toe_r * 0.5, 0), flat=0.75)


def arm(c, side, shoulder, elbow, wrist, fingers, radii, parent, claw=0.06):
    s = "_L" if side > 0 else "_R"
    names = ["arm" + s, "forearm" + s, "hand" + s]
    pts = [shoulder, elbow, wrist]
    for i, nm in enumerate(names):
        c.bone(nm, parent if i == 0 else names[i - 1], pts[i])
    c.add(RoundCone(shoulder, elbow, radii[0], radii[1], names[0], k=0.05, sigma=0.025), "limb")
    c.add(RoundCone(elbow, wrist, radii[1], radii[2], names[1], k=0.04, sigma=0.02), "limb")
    for d in fingers:
        tip = wrist + np.asarray(d, float)
        c.add(RoundCone(wrist, tip, radii[2] * 0.8, radii[2] * 0.6, names[2], k=0.02, sigma=0.02), "limb")
        if claw > 0:
            dd = norm(d)
            c.horn(tip, tip + dd * claw + V(0, -claw * 0.3, 0), radii[2] * 0.55, names[2],
                   c.pal["claw"], c.pal["claw"] * 1.6, bend=V(0, -claw * 0.15, 0), flat=0.7)


def eyes(c, center, radius, gaze, bone="head", brow=None):
    """Big anime eyes with optional angled brow ridges (fierce look)."""
    for side in (1, -1):
        cen = V(center[0] * side, center[1], center[2])
        g = V(gaze[0] * side, gaze[1], gaze[2])
        nm = "eye" + ("_L" if side > 0 else "_R")
        c.bone(nm, bone, cen)
        c.eye(cen, radius, g, nm, c.pal["eye"])
        if brow is not None:
            a, b, r0, r1 = brow
            c.add(RoundCone(V(a[0] * side, a[1], a[2]), V(b[0] * side, b[1], b[2]), r0, r1, bone, k=0.035), "head")


def jaws(c, hinge, tip_z, cut_y0, cut_y1, half_width, upper, lower, slope_deg=None):
    """Upper snout + lower jaw separated by a carved mouth line."""
    c.bone("jaw", "head", hinge)
    for a, b, r0, r1, sq in upper:
        c.add(RoundCone(a, b, r0, r1, "head", k=0.08, sigma=0.03,
                        **({"squash": sq, "pivot": (np.asarray(a) + np.asarray(b)) / 2} if sq is not None else {})), "head")
    for a, b, r0, r1, sq in lower:
        c.add(RoundCone(a, b, r0, r1, "jaw", k=0.06, sigma=0.03,
                        **({"squash": sq, "pivot": (np.asarray(a) + np.asarray(b)) / 2} if sq is not None else {})), "head")
    z0 = hinge[2] - 0.02
    z1 = tip_z - 0.12
    ang = np.degrees(np.arctan2(cut_y0 - cut_y1, z0 - z1))  # mouth line slope
    R = rot_x(-ang)
    cen = V(0, (cut_y0 + cut_y1) / 2 - 0.004, (z0 + z1) / 2)
    half = V(half_width, 0.011, abs(z1 - z0) / 2)
    slit = c.add(Cut(Box(cen, half, "head", rot=R, round_r=0.008), k=0.012))
    n = R @ V(0, 1, 0)
    c.mouth = {"head": "head", "jaw": "jaw", "hinge": V(0, cut_y0, z0), "p": cen, "n": n, "fwd": V(0, 0, -1),
               "along": R @ V(0, 0, -1), "slit": slit}
    return cen, n


def teeth(c, row, bone, up, size, color):
    """row: list of (x, y, z). Teeth point down (up=False) or up."""
    for (x, y, z), sz in row:
        for side in (1, -1):
            base = V(x * side, y + (0.012 if not up else -0.012), z)
            tip = V(x * side * 0.98, y + (-sz if not up else sz), z - sz * 0.15)
            c.horn(base, tip, sz * 0.38, bone, color, color, flat=0.8, flat_axis=(0, 0, 1), segs=4, sides=7)


def back_spikes(c, pts_bone, color0, color1, flat=0.35):
    for p, tip_off, r, bone in pts_bone:
        c.horn(p - V(0, r * 0.6, 0), p + np.asarray(tip_off, float), r, bone, color0, color1,
               bend=V(0, 0, np.linalg.norm(tip_off) * 0.18), flat=flat, flat_axis=(1, 0, 0))


def dorsal_points(c, zs, x=0.0, y_start=None, bone_for=None):
    out = []
    for z in zs:
        y0 = y_start(z) if callable(y_start) else 1.0
        p = surface(c, V(x, y0, z), V(0, 1, 0), 2.5)
        out.append((p, bone_for(z) if bone_for else "spine"))
    return out


# ---------------------------------------------------------------- theropod

def theropod(c, F):
    """Large bipedal predator: deep chest, powerful thighs, big head."""
    c.bone("root", None, V(0, 0, 0))
    c.bone("hips", "root", V(0, 1.12, 0.22))
    c.bone("spine", "hips", V(0, 1.2, -0.36))
    # torso
    c.add(Ellipsoid(V(0, 1.15, 0.2), V(0.35, 0.37, 0.42), "hips", k=0.16, sigma=0.06), "body")
    c.add(Ellipsoid(V(0, 1.18, -0.36), V(0.37, 0.43, 0.42), "spine", rot=rot_x(-12), k=0.16, sigma=0.06), "body")
    c.add(Ellipsoid(V(0, 0.99, -0.14), V(0.29, 0.28, 0.42), "spine", k=0.16, sigma=0.08), "body")
    # neck (thick, S-curved)
    npts = [V(0, 1.3, -0.56), V(0, 1.52, -0.8), V(0, 1.73, -0.95)]
    chain(c, ["neck0", "neck1"], "spine", npts[:2], [0.27, 0.215], "neck", k=0.1, sigma=0.05)
    c.add(RoundCone(npts[1], npts[2], 0.215, 0.19, "neck1", k=0.1, sigma=0.05), "neck")
    # head: sculpted at unit size, then scaled about the neck joint so a
    # bigger anime head stays attached
    hs = F.get("head_scale", 1.18)
    head_width = float(F.get("head_width", 1.0))
    head_length = float(F.get("head_length", 1.0))
    jaw_depth = float(F.get("jaw_depth", 1.0))
    piv = npts[2]
    head_axes = V(head_width, 1.0, head_length) * hs
    H = lambda *a: piv + (V(*a) - piv) * head_axes
    HR = lambda x, y, z: V(x * head_width, y, z) * hs
    c.bone("head", "neck1", piv)
    c.add(Ellipsoid(H(0, 1.84, -1.03), HR(0.215, 0.205, 0.25), "head", k=0.08 * hs, sigma=0.03), "head")
    for side in (1, -1):
        c.add(Ellipsoid(H(0.15 * side, 1.76, -1.0), HR(0.1, 0.1, 0.13), "head", k=0.07 * hs, sigma=0.03), "head")
    snout_tip = float(H(0, 0, -1.62)[2])
    jaws(c, hinge=H(0, 1.72, -1.04), tip_z=snout_tip, cut_y0=float(H(0, 1.728, 0)[1]), cut_y1=float(H(0, 1.688, 0)[1]),
         half_width=0.32 * hs * head_width,
         upper=[(H(0, 1.84, -1.1), H(0, 1.76, -1.51), 0.175 * hs * head_width, 0.118 * hs * head_width, None)],
         lower=[(H(0, 1.68, -1.0), H(0, 1.655, -1.49), 0.13 * hs * head_width * jaw_depth, 0.088 * hs * head_width * jaw_depth, None)])
    if F.get("glow_gland", False):
        c.add(Ellipsoid(H(0, 1.55, -1.2), HR(0.07, 0.04, 0.08), "jaw", k=0.025, mat="glow", sigma=0.018), "head")
    for side in (1, -1):
        c.add(Ellipsoid(H(0.055 * side, 1.86, -1.49), HR(0.045, 0.035, 0.05), "head", k=0.04), "head")
    eyes(c, H(0.162, 1.888, -1.125), 0.086 * hs, V(0.6, 0.14, -0.79),
         brow=(H(0.14, 1.99, -1.0), H(0.125, 1.95, -1.22), 0.05 * hs, 0.032 * hs))
    if F.get("teeth", True):
        # few, bold fangs read better at game distance than a full row
        up_row = [((0.135, 1.716, -1.2), 0.042), ((0.118, 1.71, -1.3), 0.066),
                  ((0.098, 1.702, -1.4), 0.044), ((0.075, 1.695, -1.48), 0.036)]
        lo_row = [((0.1, 1.698, -1.26), 0.04), ((0.07, 1.69, -1.42), 0.034)]
        up_row = [(tuple(H(*p)), sz * hs) for p, sz in up_row]
        lo_row = [(tuple(H(*p)), sz * hs) for p, sz in lo_row]
        teeth(c, up_row, "head", False, 1.0, c.pal["teeth"])
        teeth(c, lo_row, "jaw", True, 1.0, c.pal["teeth"])
    # tail
    tpts = [V(0, 1.16, 0.5), V(0, 1.13, 0.86), V(0, 1.07, 1.22), V(0, 0.99, 1.57), V(0, 0.92, 1.9), V(0, 0.88, 2.2), V(0, 0.87, 2.48)]
    tl = F.get("tail_len", 1.0)
    tpts = [tpts[0] + (p - tpts[0]) * tl for p in tpts]
    chain(c, ["tail0", "tail1", "tail2", "tail3", "tail4", "tail5"], "hips", tpts[:6], [0.3, 0.255, 0.205, 0.155, 0.11, 0.07, 0.035], "tail", k=0.08, sigma=0.06)
    c.add(RoundCone(tpts[5], tpts[6], 0.07, 0.03, "tail5", k=0.04), "tail")
    # legs
    for side in (1, -1):
        sx = side
        leg(c, side, V(0.25 * sx, 1.02, 0.2), V(0.29 * sx, 0.58, -0.04), V(0.28 * sx, 0.2, 0.22), V(0.28 * sx, 0.055, 0.06),
            [V(0.0, -0.02, -0.24), V(0.08 * sx, -0.02, -0.2), V(-0.07 * sx, -0.02, -0.19)],
            [0.18, 0.12, 0.07, 0.058], "hips", thigh_bulk=(V(0.28 * sx, 0.86, 0.1), V(0.19, 0.32, 0.29), -18), claw=0.075)
        arm(c, side, V(0.24 * sx, 1.08, -0.6), V(0.3 * sx, 0.88, -0.66), V(0.29 * sx, 0.8, -0.85),
            [V(0.025 * sx, -0.02, -0.1), V(-0.02 * sx, -0.03, -0.09)], [0.075, 0.055, 0.045], "spine", claw=0.06)
    c.spine = [H(0, 1.76, -1.62), H(0, 1.86, -1.04), npts[2], npts[1], npts[0], V(0, 1.2, -0.36), V(0, 1.14, 0.22)] + tpts
    _brow_horns(c, F, H)
    _flame_crest(c, F, H, hs)
    _back_spikes(c, F, list(np.linspace(-0.82, 1.6, int(F.get("back_spikes", 0)))), npts, tpts)
    c.meta.update({"mouth": [0, float(H(0, 1.69, 0)[1]), snout_tip], "height": float(H(0, 2.05, 0)[1]), "length": 2.48 - snout_tip})


def _brow_horns(c, F, H):
    if int(F.get("horns", 0)) <= 0:
        return
    for side in (1, -1):
        base = V(0.12 * side, 1.99, -0.99)
        tip = V(0.21 * side, 2.2, -0.84)
        c.horn(base, tip, 0.055, "head", c.pal["horn"], c.pal["accent"], bend=V(0.02 * side, 0.03, 0.05), flat=0.8)


def _flame_crest(c, F, H, hs):
    """A crown of flame-shaped blades along the top of the skull, thin from
    side to side, tallest in the middle, glowing at the tips."""
    n = int(F.get("flame_crest", 0))
    if n <= 0:
        return
    col0 = c.pal.get("accent2", c.pal["accent"])
    col1 = c.pal.get("spike_tip", c.pal["horn"])
    for i, t in enumerate(np.linspace(0.0, 1.0, n)):
        z = -1.12 + 0.3 * t
        x = 0.03 * (1 if i % 2 else -1) * (0.0 if n == 1 else 1.0)
        base = surface(c, H(x, 1.8, z), V(0, 1, 0.15), 0.8)
        h = (0.24 + 0.24 * np.sin(np.pi * (0.15 + 0.7 * t))) * hs
        c.horn(base - V(0, 0.03, 0), base + V(x * 0.8, h, h * (0.25 + 0.3 * t)), 0.1 * hs, "head", col0, col1,
               bend=V(0, 0.0, -h * 0.22), flat=0.28, flat_axis=(1, 0, 0), segs=8, sides=10, emit=0.22,
               profile=lambda u: np.sin(np.pi * min(0.25 + u * 0.8, 1.0)) ** 0.7)


def _back_spikes(c, F, zs, npts, tpts):
    if not zs:
        return
    items = []
    for z in zs:
        if z < -0.62:
            # along the neck: interpolate the neck curve
            t = np.clip((z - npts[0][2]) / (npts[1][2] - npts[0][2]), 0, 1)
            base = npts[0] + (npts[1] - npts[0]) * t
            bone = "neck0"
        elif z > 0.5:
            idx = int(np.clip(np.searchsorted([p[2] for p in tpts], z) - 1, 0, 5))
            base = tpts[idx]
            bone = "tail%d" % idx
        else:
            base = V(0, 1.15, z)
            bone = "spine" if z < 0 else "hips"
        top = surface(c, base, V(0, 1, 0.12), 1.2)
        size = 0.09 * (1.2 - 0.6 * abs(np.clip((z - 0.0) / 1.8, -1, 1)))
        items.append((top - V(0, 0.02, 0), V(0, size * 2.0, size * 0.9), size, bone))
    back_spikes(c, items, c.pal["accent"], c.pal.get("spike_tip", c.pal["horn"]))


# ---------------------------------------------------------------- hadrosaur

def hadrosaur(c, F):
    """Duck-billed grazer: semi-quadrupedal, deep tail, swept tube crest."""
    c.bone("root", None, V(0, 0, 0))
    c.bone("hips", "root", V(0, 1.2, 0.3))
    c.bone("spine", "hips", V(0, 1.1, -0.35))
    c.add(Ellipsoid(V(0, 1.2, 0.25), V(0.37, 0.41, 0.52), "hips", k=0.16, sigma=0.06), "body")
    c.add(Ellipsoid(V(0, 1.06, -0.36), V(0.33, 0.37, 0.44), "spine", rot=rot_x(10), k=0.16, sigma=0.06), "body")
    c.add(Ellipsoid(V(0, 0.95, -0.05), V(0.3, 0.3, 0.5), "spine", k=0.16, sigma=0.08), "body")
    npts = [V(0, 1.16, -0.68), V(0, 1.42, -0.94), V(0, 1.66, -1.08)]
    chain(c, ["neck0", "neck1"], "spine", npts[:2], [0.23, 0.165], "neck", k=0.1, sigma=0.05)
    c.add(RoundCone(npts[1], npts[2], 0.165, 0.14, "neck1", k=0.1, sigma=0.05), "neck")
    hs = F.get("head_scale", 1.25)
    piv = npts[2]
    H = lambda *a: piv + (V(*a) - piv) * hs
    c.bone("head", "neck1", piv)
    c.add(Ellipsoid(H(0, 1.77, -1.18), V(0.16, 0.16, 0.2) * hs, "head", k=0.07 * hs, sigma=0.03), "head")
    for side in (1, -1):
        c.add(Ellipsoid(H(0.1 * side, 1.7, -1.2), V(0.08, 0.08, 0.11) * hs, "head", k=0.06 * hs, sigma=0.03), "head")
    tip = float(H(0, 0, -1.66)[2])
    jaws(c, hinge=H(0, 1.66, -1.18), tip_z=tip, cut_y0=float(H(0, 1.672, 0)[1]), cut_y1=float(H(0, 1.645, 0)[1]),
         half_width=0.26 * hs,
         upper=[(H(0, 1.76, -1.24), H(0, 1.69, -1.5), 0.12 * hs, 0.085 * hs, None)],
         lower=[(H(0, 1.62, -1.16), H(0, 1.62, -1.48), 0.09 * hs, 0.07 * hs, None)])
    # the duck bill: wide, flat, cream
    c.add(Ellipsoid(H(0, 1.69, -1.57), V(0.125, 0.05, 0.11) * hs, "head", k=0.05 * hs, sigma=0.02, mat="second"), "head")
    c.add(Ellipsoid(H(0, 1.625, -1.55), V(0.11, 0.035, 0.1) * hs, "jaw", k=0.04 * hs, sigma=0.02, mat="second"), "head")
    for side in (1, -1):
        c.add(Ellipsoid(H(0.045 * side, 1.735, -1.52), V(0.03, 0.022, 0.035) * hs, "head", k=0.02, mat="second"), "head")
    eyes(c, H(0.118, 1.81, -1.27), 0.078 * hs, V(0.7, 0.16, -0.7),
         brow=(H(0.11, 1.9, -1.18), H(0.1, 1.885, -1.33), 0.032 * hs, 0.026 * hs))
    # hollow tube crest sweeping back over the neck
    if F.get("crest", "tube") == "tube":
        cpts = [H(0, 1.86, -1.26), H(0, 2.0, -1.12), H(0, 2.06, -0.94), H(0, 2.02, -0.76)]
        crad = [0.06, 0.07, 0.062, 0.04]
        for i in range(3):
            c.add(RoundCone(cpts[i], cpts[i + 1], crad[i] * hs, crad[i + 1] * hs, "head", k=0.05 * hs, sigma=0.03, mat="accent2"), "head")
    tpts = [V(0, 1.22, 0.72), V(0, 1.18, 1.1), V(0, 1.1, 1.48), V(0, 1.0, 1.85), V(0, 0.92, 2.2), V(0, 0.86, 2.5), V(0, 0.83, 2.78)]
    chain(c, ["tail0", "tail1", "tail2", "tail3", "tail4", "tail5"], "hips", tpts[:6], [0.31, 0.26, 0.21, 0.16, 0.115, 0.075, 0.04], "tail",
          k=0.08, sigma=0.06)
    c.add(RoundCone(tpts[5], tpts[6], 0.075, 0.035, "tail5", k=0.04), "tail")
    for side in (1, -1):
        sx = side
        leg(c, side, V(0.27 * sx, 1.08, 0.3), V(0.31 * sx, 0.64, 0.06), V(0.3 * sx, 0.22, 0.32), V(0.3 * sx, 0.06, 0.15),
            [V(0.0, -0.02, -0.17), V(0.07 * sx, -0.02, -0.14), V(-0.06 * sx, -0.02, -0.14)],
            [0.19, 0.13, 0.08, 0.07], "hips", thigh_bulk=(V(0.29 * sx, 0.88, 0.2), V(0.2, 0.32, 0.3), -15), claw=0.035, toe_r=0.05)
        leg(c, side, V(0.21 * sx, 0.96, -0.52), V(0.25 * sx, 0.58, -0.44), V(0.24 * sx, 0.2, -0.5), V(0.24 * sx, 0.05, -0.58),
            [V(0.0, -0.01, -0.09), V(0.05 * sx, -0.01, -0.08)],
            [0.1, 0.075, 0.058, 0.052], "spine", claw=0.02, toe_r=0.036, prefix="f")
    c.spine = [H(0, 1.69, -1.66), H(0, 1.78, -1.18), npts[2], npts[1], npts[0], V(0, 1.1, -0.35), V(0, 1.2, 0.3)] + tpts
    c.meta.update({"mouth": [0, float(H(0, 1.65, 0)[1]), tip], "height": float(H(0, 2.08, 0)[1]), "length": 2.78 - tip})


# ---------------------------------------------------------------- shared

def _tail(c, pts, radii, parent="hips", k=0.08, sigma=0.06):
    n = len(pts) - 1
    names = ["tail%d" % i for i in range(n)]
    chain(c, names, parent, pts[:n], radii, "tail", k=k, sigma=sigma)
    c.add(RoundCone(pts[n - 1], pts[n], radii[n - 1], radii[n], names[-1], k=k * 0.6), "tail")
    return names


def _along(path, bones, ts):
    """Points (and the bone owning each) at fractions `ts` of a polyline."""
    path = [np.asarray(p, float) for p in path]
    seg = [np.linalg.norm(path[i + 1] - path[i]) for i in range(len(path) - 1)]
    total = sum(seg)
    out = []
    for t in ts:
        d = t * total
        for i, L in enumerate(seg):
            if d <= L or i == len(seg) - 1:
                f = np.clip(d / L, 0, 1)
                out.append((path[i] + (path[i + 1] - path[i]) * f, bones[min(i, len(bones) - 1)]))
                break
            d -= L
    return out


def _dorsal(c, path, bones, ts, sizes, color0, color1, flat=0.35, height=2.0, lean=0.9):
    items = []
    for (p, bone), size in zip(_along(path, bones, ts), sizes):
        top = surface(c, p, V(0, 1, 0.1), 2.5)
        items.append((top - V(0, size * 0.25, 0), V(0, size * height, size * lean), size, bone))
    back_spikes(c, items, color0, color1, flat)


def _herbivore_head(c, H, hs, cran, cran_r, snout, snout_r, jaw_lo, jaw_r, hinge, cut, beak=True, half_width=0.2):
    """Cranium, snout and lower jaw with a horn-coloured beak tip."""
    c.add(Ellipsoid(H(*cran), V(*cran_r) * hs, "head", k=0.07 * hs, sigma=0.03), "head")
    tip = float(H(*snout[1])[2])
    jaws(c, hinge=H(*hinge), tip_z=tip, cut_y0=float(H(0, cut[0], 0)[1]), cut_y1=float(H(0, cut[1], 0)[1]),
         half_width=half_width * hs,
         upper=[(H(*snout[0]), H(*snout[1]), snout_r[0] * hs, snout_r[1] * hs, None)],
         lower=[(H(*jaw_lo[0]), H(*jaw_lo[1]), jaw_r[0] * hs, jaw_r[1] * hs, None)])
    if beak:
        b = H(*snout[1])
        c.add(Ellipsoid(b + V(0, -0.005, -0.015) * hs, V(snout_r[1] * 0.95, snout_r[1] * 1.05, snout_r[1] * 0.9) * hs, "head", k=0.03, mat="horn"), "head")
        lb = H(*jaw_lo[1])
        c.add(Ellipsoid(lb + V(0, 0, -0.01) * hs, V(jaw_r[1] * 0.95, jaw_r[1] * 0.9, jaw_r[1] * 0.9) * hs, "jaw", k=0.025, mat="horn"), "head")
    return tip


# ---------------------------------------------------------------- spinosaur

def spinosaur(c, F):
    """River hunter: long crocodile snout, tall ribbed sail, paddle tail,
    big hooked hand claws, short powerful legs."""
    c.bone("root", None, V(0, 0, 0))
    c.bone("hips", "root", V(0, 1.02, 0.3))
    c.bone("spine", "hips", V(0, 1.12, -0.42))
    c.add(Ellipsoid(V(0, 1.05, 0.28), V(0.32, 0.34, 0.44), "hips", k=0.16, sigma=0.06), "body")
    c.add(Ellipsoid(V(0, 1.1, -0.4), V(0.33, 0.38, 0.48), "spine", rot=rot_x(-10), k=0.16, sigma=0.06), "body")
    c.add(Ellipsoid(V(0, 0.92, -0.1), V(0.27, 0.26, 0.46), "spine", k=0.16, sigma=0.08), "body")
    npts = [V(0, 1.22, -0.7), V(0, 1.42, -0.96), V(0, 1.56, -1.16)]
    chain(c, ["neck0", "neck1"], "spine", npts[:2], [0.23, 0.175], "neck", k=0.1, sigma=0.05)
    c.add(RoundCone(npts[1], npts[2], 0.175, 0.15, "neck1", k=0.1, sigma=0.05), "neck")
    hs = F.get("head_scale", 1.15)
    piv = npts[2]
    H = lambda *a: piv + (V(*a) - piv) * hs
    c.bone("head", "neck1", piv)
    c.add(Ellipsoid(H(0, 1.66, -1.25), V(0.165, 0.155, 0.2) * hs, "head", k=0.07 * hs, sigma=0.03), "head")
    for side in (1, -1):
        c.add(Ellipsoid(H(0.11 * side, 1.6, -1.24), V(0.08, 0.08, 0.11) * hs, "head", k=0.06 * hs, sigma=0.03), "head")
    tz = -1.3 - 0.52 * F.get("head_len", 1.35)
    tip = float(H(0, 0, tz)[2])
    jaws(c, hinge=H(0, 1.585, -1.24), tip_z=tip, cut_y0=float(H(0, 1.592, 0)[1]), cut_y1=float(H(0, 1.57, 0)[1]),
         half_width=0.24 * hs,
         upper=[(H(0, 1.68, -1.3), H(0, 1.625, tz + 0.08), 0.115 * hs, 0.055 * hs, None)],
         lower=[(H(0, 1.55, -1.22), H(0, 1.548, tz + 0.08), 0.09 * hs, 0.045 * hs, None)])
    c.add(Ellipsoid(H(0, 1.615, tz + 0.07), V(0.075, 0.055, 0.085) * hs, "head", k=0.04 * hs), "head")
    c.add(Ellipsoid(H(0, 1.548, tz + 0.08), V(0.065, 0.04, 0.075) * hs, "jaw", k=0.04 * hs), "head")
    eyes(c, H(0.118, 1.74, -1.33), 0.07 * hs, V(0.62, 0.18, -0.76),
         brow=(H(0.108, 1.82, -1.22), H(0.095, 1.8, -1.42), 0.04 * hs, 0.026 * hs))
    if F.get("teeth", True):
        zs = np.linspace(-1.42, tz + 0.12, 5)
        up_row = [((0.062 - 0.012 * i, 1.585, z), 0.036 if i != 4 else 0.05) for i, z in enumerate(zs)]
        lo_row = [((0.052 - 0.01 * i, 1.575, z + 0.06), 0.03) for i, z in enumerate(zs[:4])]
        teeth(c, [(tuple(H(*p)), sz * hs) for p, sz in up_row], "head", False, 1.0, c.pal["teeth"])
        teeth(c, [(tuple(H(*p)), sz * hs) for p, sz in lo_row], "jaw", True, 1.0, c.pal["teeth"])
    tpts = [V(0, 1.06, 0.62), V(0, 1.02, 1.0), V(0, 0.95, 1.38), V(0, 0.86, 1.74), V(0, 0.78, 2.08), V(0, 0.72, 2.38), V(0, 0.7, 2.64)]
    tails = _tail(c, tpts, [0.28, 0.23, 0.18, 0.14, 0.1, 0.065, 0.03])
    # paddle fin along the tail (one blade per bone so it bends with it)
    for i, bn in enumerate(tails[1:5]):
        a, b = tpts[i + 1], tpts[i + 2]
        h = [0.2, 0.26, 0.24, 0.16][i]
        c.add(Ellipsoid((a + b) / 2 + V(0, 0.08, 0), V(0.035, h, np.linalg.norm(b - a) * 0.62), bn, k=0.05, sigma=0.04), "tail")
    if F.get("sail", True):
        c.add(Ellipsoid(V(0, 1.42, -0.08), V(0.04, 0.68, 0.8), "spine", k=0.07, sigma=0.12, mat="sail"), "body")
    if int(F.get("back_spikes", 0)) > 0:
        n = int(F["back_spikes"])
        _dorsal(c, [npts[1], npts[0], V(0, 1.12, -0.42), V(0, 1.06, 0.3), tpts[1], tpts[3], tpts[5]],
                ["neck0", "spine", "spine", "hips", "tail1", "tail3", "tail5"], np.linspace(0.04, 0.92, n),
                [0.075 * (1.15 - 0.6 * abs(t - 0.3)) for t in np.linspace(0, 1, n)],
                c.pal["accent"], c.pal.get("spike_tip", c.pal["horn"]), height=2.2, lean=1.1)
    for side in (1, -1):
        sx = side
        leg(c, side, V(0.23 * sx, 0.92, 0.28), V(0.27 * sx, 0.55, 0.08), V(0.27 * sx, 0.2, 0.3), V(0.27 * sx, 0.055, 0.15),
            [V(0.0, -0.02, -0.22), V(0.08 * sx, -0.02, -0.19), V(-0.07 * sx, -0.02, -0.18)],
            [0.17, 0.115, 0.07, 0.058], "hips", thigh_bulk=(V(0.26 * sx, 0.78, 0.2), V(0.17, 0.28, 0.27), -16), claw=0.06)
        arm(c, side, V(0.22 * sx, 0.98, -0.66), V(0.3 * sx, 0.78, -0.72), V(0.3 * sx, 0.66, -0.92),
            [V(0.03 * sx, -0.03, -0.11), V(-0.02 * sx, -0.04, -0.1), V(0.0, -0.05, -0.12)], [0.085, 0.065, 0.05], "spine", claw=0.1)
        thumb = float(F.get("thumb_claw", 0.0))
        if thumb > 0:
            # one oversized hooked claw on the inside of each hand
            w = V(0.3 * sx, 0.66, -0.92)
            c.horn(w + V(-0.03 * sx, 0.02, -0.02), w + V(-0.05 * sx, -thumb * 0.35, -thumb), 0.045, "hand" + ("_L" if side > 0 else "_R"),
                   c.pal["claw"], c.pal["claw"] * 0.85 + 0.15, bend=V(0, thumb * 0.45, -thumb * 0.1), flat=0.55)
    c.spine = [H(0, 1.6, tz), H(0, 1.7, -1.25), npts[2], npts[1], npts[0], V(0, 1.12, -0.42), V(0, 1.06, 0.3)] + tpts
    c.meta.update({"mouth": [0, float(H(0, 1.58, 0)[1]), tip], "height": 2.1, "length": 2.64 - tip})


# ---------------------------------------------------------------- raptor

def raptor(c, F):
    """Sleek pack hunter: long legs with a raised sickle claw, feathered
    crest, arms and tail fan, narrow toothy snout."""
    c.bone("root", None, V(0, 0, 0))
    c.bone("hips", "root", V(0, 0.95, 0.16))
    c.bone("spine", "hips", V(0, 1.02, -0.26))
    c.add(Ellipsoid(V(0, 0.95, 0.14), V(0.2, 0.23, 0.3), "hips", k=0.12, sigma=0.05), "body")
    c.add(Ellipsoid(V(0, 1.0, -0.26), V(0.21, 0.26, 0.3), "spine", rot=rot_x(-15), k=0.12, sigma=0.05), "body")
    c.add(Ellipsoid(V(0, 0.86, -0.06), V(0.16, 0.16, 0.3), "spine", k=0.12, sigma=0.06), "body")
    npts = [V(0, 1.12, -0.46), V(0, 1.32, -0.58), V(0, 1.5, -0.66)]
    chain(c, ["neck0", "neck1"], "spine", npts[:2], [0.14, 0.11], "neck", k=0.08, sigma=0.04)
    c.add(RoundCone(npts[1], npts[2], 0.11, 0.1, "neck1", k=0.08, sigma=0.04), "neck")
    hs = F.get("head_scale", 1.3)
    piv = npts[2]
    H = lambda *a: piv + (V(*a) - piv) * hs
    c.bone("head", "neck1", piv)
    c.add(Ellipsoid(H(0, 1.58, -0.74), V(0.115, 0.11, 0.14) * hs, "head", k=0.06 * hs, sigma=0.03), "head")
    tip = float(H(0, 0, -1.12)[2])
    jaws(c, hinge=H(0, 1.505, -0.74), tip_z=tip, cut_y0=float(H(0, 1.51, 0)[1]), cut_y1=float(H(0, 1.49, 0)[1]),
         half_width=0.18 * hs,
         upper=[(H(0, 1.585, -0.8), H(0, 1.525, -1.08), 0.09 * hs, 0.048 * hs, None)],
         lower=[(H(0, 1.475, -0.75), H(0, 1.472, -1.06), 0.068 * hs, 0.038 * hs, None)])
    eyes(c, H(0.085, 1.625, -0.82), 0.058 * hs, V(0.62, 0.15, -0.77),
         brow=(H(0.08, 1.69, -0.74), H(0.068, 1.675, -0.9), 0.034 * hs, 0.022 * hs))
    if F.get("teeth", True):
        up = [((0.06, 1.506, -0.9), 0.03), ((0.05, 1.5, -0.97), 0.04), ((0.038, 1.495, -1.04), 0.026)]
        lo = [((0.045, 1.49, -0.94), 0.026)]
        teeth(c, [(tuple(H(*p)), sz * hs) for p, sz in up], "head", False, 1.0, c.pal["teeth"])
        teeth(c, [(tuple(H(*p)), sz * hs) for p, sz in lo], "jaw", True, 1.0, c.pal["teeth"])
    tpts = [V(0, 1.0, 0.4), V(0, 1.01, 0.68), V(0, 1.0, 0.96), V(0, 0.98, 1.24), V(0, 0.96, 1.52), V(0, 0.94, 1.78), V(0, 0.93, 2.0)]
    tails = _tail(c, tpts, [0.16, 0.13, 0.1, 0.075, 0.055, 0.04, 0.02], k=0.06, sigma=0.05)
    fc0, fc1 = c.pal["accent"], c.pal.get("accent2", c.pal["belly"])
    if F.get("feathers", True):
        for i in range(4):  # crest
            b = H(0, 1.66 - i * 0.012, -0.72 + i * 0.05)
            c.horn(b, b + V(0, 0.1 + 0.02 * (3 - i), 0.13) * hs, 0.028 * hs, "head", fc0, fc1, bend=V(0, 0.03, 0.0), flat=0.4, flat_axis=(1, 0, 0))
        for i, bn in enumerate(tails[3:6]):  # tail fan
            b = tpts[i + 4]
            for sx in (-1, 1):
                c.horn(b + V(sx * 0.03, 0, 0), b + V(sx * (0.1 + 0.04 * i), 0.02, 0.18 + 0.03 * i), 0.035, bn, fc0, fc1, flat=0.3, flat_axis=(0, 1, 0))
    for side in (1, -1):
        sx = side
        s = "_L" if side > 0 else "_R"
        leg(c, side, V(0.15 * sx, 0.86, 0.15), V(0.18 * sx, 0.52, -0.08), V(0.17 * sx, 0.2, 0.2), V(0.17 * sx, 0.045, 0.06),
            [V(0.02 * sx, -0.01, -0.17), V(0.07 * sx, -0.01, -0.14)],
            [0.12, 0.075, 0.045, 0.04], "hips", thigh_bulk=(V(0.17 * sx, 0.72, 0.08), V(0.12, 0.2, 0.18), -18), claw=0.05, toe_r=0.035)
        ball = V(0.17 * sx, 0.045, 0.06)
        c.horn(ball + V(-0.035 * sx, 0.03, -0.02), ball + V(-0.04 * sx, 0.19, -0.13), 0.034, "toes" + s, c.pal["claw"], c.pal["claw"] * 1.7,
               bend=V(0, 0.07, -0.03), flat=0.55)
        arm(c, side, V(0.15 * sx, 0.98, -0.42), V(0.21 * sx, 0.82, -0.4), V(0.21 * sx, 0.7, -0.57),
            [V(0.02 * sx, -0.02, -0.1), V(-0.01 * sx, -0.03, -0.1), V(0.0, -0.04, -0.09)], [0.055, 0.042, 0.032], "spine", claw=0.06)
        if F.get("wings", False):
            # a raised fan of long flight feathers, back-horizontal to upright
            elbow, wrist = V(0.21 * sx, 0.82, -0.4), V(0.21 * sx, 0.7, -0.57)
            nf = 9
            for j in range(nf):
                t = j / (nf - 1)
                b = elbow + (wrist - elbow) * (0.15 + 0.85 * t)
                a = np.radians(20 + 70 * (1 - t))
                L = 0.5 + 0.32 * np.sin(np.pi * (0.2 + 0.7 * t))
                c.horn(b + V(0.03 * sx, 0.01, 0.0), b + V(0.08 * sx, np.sin(a) * L, np.cos(a) * L), 0.065,
                       "hand" + s if t > 0.6 else "forearm" + s, fc0, fc1, bend=V(0, -0.03, 0.04), flat=0.22, flat_axis=(1, 0, 0),
                       profile=lambda u: np.sin(np.pi * min(0.15 + u * 0.85, 1.0)) ** 0.6)
            knee, ankle = V(0.18 * sx, 0.52, -0.08), V(0.17 * sx, 0.2, 0.2)
            for j in range(4):
                b = knee + (ankle - knee) * (0.15 + 0.22 * j)
                c.horn(b + V(0.04 * sx, 0, 0.02), b + V(0.07 * sx, -0.06, 0.2 + 0.03 * j), 0.04, "shin" + s, fc0, fc1,
                       flat=0.25, flat_axis=(1, 0, 0), profile=lambda u: np.sin(np.pi * min(0.15 + u * 0.85, 1.0)) ** 0.6)
        elif F.get("feathers", True):
            for j in range(4):
                t = j / 3.0
                b = V(0.21 * sx, 0.82, -0.4) + (V(0.21 * sx, 0.7, -0.57) - V(0.21 * sx, 0.82, -0.4)) * t
                c.horn(b + V(0.02 * sx, 0, 0.02), b + V(0.06 * sx, -0.1, 0.12), 0.03, "forearm" + s, fc0, fc1, flat=0.3, flat_axis=(1, 0, 0))
    c.spine = [H(0, 1.52, -1.12), H(0, 1.6, -0.74), npts[2], npts[1], npts[0], V(0, 1.02, -0.26), V(0, 0.98, 0.16)] + tpts
    if int(F.get("back_spikes", 0)) > 0:
        n = int(F["back_spikes"])
        _dorsal(c, [npts[1], npts[0], V(0, 1.0, -0.26), V(0, 0.98, 0.16), tpts[1], tpts[3]], ["neck0", "spine", "spine", "hips", "tail1", "tail3"],
                np.linspace(0.05, 0.95, n), [0.05 * (1.2 - 0.5 * abs(t - 0.4)) for t in np.linspace(0, 1, n)],
                c.pal.get("spike_tip", c.pal["accent"]), c.pal.get("spike_tip", c.pal["horn"]) * 0.6 + 0.4, height=2.4)
    c.meta.update({"mouth": [0, float(H(0, 1.49, 0)[1]), tip], "height": float(H(0, 1.8, 0)[1]), "length": 2.0 - tip})


# ---------------------------------------------------------------- stego

def stego(c, F):
    """Plated grazer: high arched back with alternating plates, small low
    head, spiked tail."""
    c.bone("root", None, V(0, 0, 0))
    c.bone("hips", "root", V(0, 1.15, 0.35))
    c.bone("spine", "hips", V(0, 1.02, -0.4))
    c.add(Ellipsoid(V(0, 1.22, 0.25), V(0.42, 0.5, 0.62), "hips", k=0.16, sigma=0.07), "body")
    c.add(Ellipsoid(V(0, 1.02, -0.42), V(0.37, 0.42, 0.5), "spine", rot=rot_x(14), k=0.16, sigma=0.07), "body")
    c.add(Ellipsoid(V(0, 0.84, -0.02), V(0.34, 0.3, 0.62), "spine", k=0.16, sigma=0.08), "body")
    npts = [V(0, 0.92, -0.84), V(0, 0.82, -1.08), V(0, 0.76, -1.26)]
    chain(c, ["neck0", "neck1"], "spine", npts[:2], [0.24, 0.17], "neck", k=0.1, sigma=0.05)
    c.add(RoundCone(npts[1], npts[2], 0.17, 0.14, "neck1", k=0.1, sigma=0.05), "neck")
    hs = F.get("head_scale", 1.4)
    piv = npts[2]
    H = lambda *a: piv + (V(*a) - piv) * hs
    c.bone("head", "neck1", piv)
    tip = _herbivore_head(c, H, hs, (0, 0.8, -1.37), (0.12, 0.11, 0.14), ((0, 0.79, -1.42), (0, 0.71, -1.64)), (0.09, 0.05),
                          ((0, 0.68, -1.36), (0, 0.665, -1.6)), (0.065, 0.04), (0, 0.7, -1.36), (0.705, 0.685), half_width=0.15)
    eyes(c, H(0.085, 0.84, -1.42), 0.056 * hs, V(0.72, 0.2, -0.66), brow=(H(0.08, 0.9, -1.36), H(0.07, 0.885, -1.5), 0.03 * hs, 0.022 * hs))
    tpts = [V(0, 1.28, 0.8), V(0, 1.2, 1.18), V(0, 1.08, 1.55), V(0, 0.95, 1.88), V(0, 0.85, 2.16), V(0, 0.79, 2.4)]
    tails = _tail(c, tpts, [0.3, 0.24, 0.18, 0.13, 0.085, 0.045])
    # thagomizer
    for i, (bn, fwd) in enumerate([("tail3", 0.0), ("tail4", 0.12)]):
        b = tpts[3 + i] + V(0, 0.05, 0.05)
        for sx in (-1, 1):
            c.horn(b + V(sx * 0.06, 0.02, 0), b + V(sx * 0.36, 0.2, 0.12 + fwd), 0.055, bn, c.pal["horn"], c.pal.get("spike_tip", c.pal["accent"]),
                   bend=V(0, 0.05, 0.03), flat=0.85)
    # alternating plates
    n = int(F.get("plates", 7))
    path = [npts[1], npts[0], V(0, 1.15, -0.4), V(0, 1.3, 0.25), tpts[1], tpts[2], tpts[3]]
    bones = ["neck0", "spine", "spine", "hips", "tail1", "tail2", "tail3"]
    leaf = F.get("plate_shape", "plate") == "leaf"
    flowers = int(F.get("flowers", 0))
    flower_spots = []
    for j, ((p, bone), t) in enumerate(zip(_along(path, bones, np.linspace(0.06, 0.9, n)), np.linspace(0, 1, n))):
        size = 0.16 + 0.17 * np.sin(np.pi * np.clip(t * 1.1, 0, 1))
        for sx in (-1, 1):
            if (j % 2 == 0) == (sx > 0):
                continue
            top = surface(c, p + V(sx * 0.07, 0, 0), V(sx * 0.18, 1, 0), 2.0)
            if leaf:
                # a leaf: pointed at both ends, widest at the middle, with a
                # darker midrib from stem to tip
                tip = top + V(sx * 0.1, size * 1.65, 0.08)
                c.horn(top - V(0, 0.04, 0), tip, size * 0.7, bone, c.pal["accent"], c.pal.get("spike_tip", c.pal["horn"]),
                       bend=V(0, 0.0, size * 0.3), flat=0.12, flat_axis=(1, 0, 0), segs=8, sides=12,
                       profile=lambda u: np.sin(np.pi * min(0.06 + u * 0.94, 1.0)) ** 0.62)
                c.horn(top - V(0, 0.02, 0), tip - (tip - top) * 0.12, size * 0.06, bone, c.pal["accent"] * 0.6, c.pal["accent"] * 0.7,
                       bend=V(0, 0.0, size * 0.3), flat=0.9, segs=6, sides=6)
                flower_spots.append((top + V(sx * 0.03, 0.01, size * 0.35), bone))
            else:
                c.horn(top - V(0, 0.04, 0), top + V(sx * 0.07, size * 1.5, 0.04), size * 0.62, bone, c.pal["accent"], c.pal.get("spike_tip", c.pal["horn"]),
                       bend=V(0, 0.0, size * 0.25), flat=0.16, flat_axis=(1, 0, 0), segs=6, sides=12,
                       profile=lambda t: np.sin(np.pi * min(0.18 + t * 0.95, 1.0)) ** 0.8)
    if flowers > 0:
        spots = flower_spots[1::max(1, len(flower_spots) // flowers)][:flowers - 1] if flower_spots else []
        spots.append((H(0.07, 0.9, -1.3), "head"))  # one tucked behind the eye
        for q, bone in spots:
            _flower(c, q, 0.065 * (1.0 if bone != "head" else hs * 0.75), bone)
    for side in (1, -1):
        sx = side
        leg(c, side, V(0.27 * sx, 1.0, 0.4), V(0.3 * sx, 0.6, 0.32), V(0.3 * sx, 0.2, 0.42), V(0.3 * sx, 0.05, 0.3),
            [V(0.0, -0.01, -0.12), V(0.07 * sx, -0.01, -0.1), V(-0.06 * sx, -0.01, -0.1)],
            [0.2, 0.14, 0.11, 0.1], "hips", thigh_bulk=(V(0.29 * sx, 0.85, 0.36), V(0.19, 0.3, 0.27), -8), claw=0.03, toe_r=0.06)
        leg(c, side, V(0.25 * sx, 0.82, -0.66), V(0.27 * sx, 0.5, -0.6), V(0.27 * sx, 0.18, -0.64), V(0.27 * sx, 0.05, -0.72),
            [V(0.0, -0.01, -0.08), V(0.05 * sx, -0.01, -0.07)],
            [0.15, 0.11, 0.09, 0.085], "spine", claw=0.025, toe_r=0.05, prefix="f")
    c.spine = [H(0, 0.72, -1.64), H(0, 0.8, -1.37), npts[2], npts[1], npts[0], V(0, 1.02, -0.4), V(0, 1.15, 0.35)] + tpts
    c.meta.update({"mouth": [0, float(H(0, 0.69, 0)[1]), tip], "height": 2.0, "length": 2.4 - tip})


def _flower(c, q, r, bone):
    """Five petals round a small centre."""
    for a in np.linspace(0, 2 * np.pi, 6)[:-1]:
        d = V(np.cos(a), np.sin(a) * 0.6, np.sin(a) * 0.8) * r
        c.add(Ellipsoid(q + d, V(r * 0.62, r * 0.62, r * 0.62), bone, k=0.004, sigma=0.008, mat="accent2"), "head")
    c.add(Ellipsoid(q + V(0.0, r * 0.15, 0), V(r * 0.45, r * 0.45, r * 0.45), bone, k=0.004, sigma=0.008, mat="horn"), "head")


# ---------------------------------------------------------------- ankylo

def ankylo(c, F):
    """Living tank: low wide armoured body, side spikes, head horns and a
    heavy tail club."""
    c.bone("root", None, V(0, 0, 0))
    c.bone("hips", "root", V(0, 0.82, 0.35))
    c.bone("spine", "hips", V(0, 0.8, -0.35))
    c.add(Ellipsoid(V(0, 0.84, 0.3), V(0.6, 0.38, 0.58), "hips", k=0.18, sigma=0.08), "body")
    c.add(Ellipsoid(V(0, 0.82, -0.35), V(0.57, 0.37, 0.56), "spine", k=0.18, sigma=0.08), "body")
    c.add(Ellipsoid(V(0, 0.62, 0.0), V(0.48, 0.24, 0.75), "spine", k=0.15, sigma=0.08), "body")
    npts = [V(0, 0.76, -0.86), V(0, 0.72, -1.02)]
    chain(c, ["neck0"], "spine", npts[:1], [0.28], "neck", k=0.1, sigma=0.05)
    c.add(RoundCone(npts[0], npts[1], 0.28, 0.24, "neck0", k=0.1, sigma=0.05), "neck")
    hs = F.get("head_scale", 1.2)
    piv = npts[1]
    H = lambda *a: piv + (V(*a) - piv) * hs
    c.bone("head", "neck0", piv)
    tip = _herbivore_head(c, H, hs, (0, 0.77, -1.14), (0.21, 0.15, 0.19), ((0, 0.74, -1.2), (0, 0.66, -1.4)), (0.13, 0.085),
                          ((0, 0.62, -1.12), (0, 0.6, -1.36)), (0.09, 0.06), (0, 0.635, -1.12), (0.645, 0.625), half_width=0.22)
    for sx in (-1, 1):
        c.horn(H(0.19 * sx, 0.84, -1.03), H(0.33 * sx, 0.9, -0.9), 0.05 * hs, "head", c.pal["horn"], c.pal["accent"], bend=V(0, 0.03, 0.02), flat=0.8)
        c.horn(H(0.2 * sx, 0.68, -1.06), H(0.32 * sx, 0.6, -0.98), 0.04 * hs, "head", c.pal["horn"], c.pal["accent"], flat=0.8)
    eyes(c, H(0.15, 0.8, -1.24), 0.05 * hs, V(0.78, 0.12, -0.62), brow=(H(0.14, 0.87, -1.15), H(0.13, 0.86, -1.3), 0.045 * hs, 0.03 * hs))
    tpts = [V(0, 0.86, 0.82), V(0, 0.82, 1.16), V(0, 0.76, 1.5), V(0, 0.69, 1.82), V(0, 0.63, 2.1), V(0, 0.6, 2.32)]
    tails = _tail(c, tpts, [0.24, 0.19, 0.14, 0.1, 0.08, 0.07], k=0.07)
    if F.get("club", True):
        c.add(Ellipsoid(V(0, 0.62, 2.36), V(0.17, 0.15, 0.19), tails[-1], k=0.07, mat="accent2"), "tail")
        for sx in (-1, 1):
            c.add(Ellipsoid(V(sx * 0.15, 0.61, 2.38), V(0.14, 0.13, 0.15), tails[-1], k=0.06, mat="accent2"), "tail")
        for sx, sy in ((-1, 1), (1, 1), (-1, -1), (1, -1)):
            q = V(sx * 0.2, 0.62 + sy * 0.08, 2.38)
            c.horn(q - V(sx * 0.03, 0, 0), q + V(sx * 0.13, sy * 0.07, 0.03), 0.065, tails[-1], c.pal["horn"], c.pal.get("spike_tip", c.pal["accent"]), flat=0.9)
    # osteoderms: rows of low scutes over the back, side spikes along the flanks
    scute_c0, scute_c1 = c.pal["accent"], c.pal["horn"]
    for row, x in enumerate((0.0, 0.2, 0.38)):
        for z in np.linspace(-0.75, 0.75, 6 - row):
            for sx in ((1,) if x == 0 else (1, -1)):
                base = surface(c, V(sx * x, 0.75, z), V(sx * x * 0.8, 1, 0), 1.5)
                nrm = norm(V(sx * x * 1.6, 1, 0))
                bone = "spine" if z < 0 else "hips"
                c.horn(base - nrm * 0.03, base + nrm * 0.1, 0.075, bone, scute_c0, scute_c1, flat=0.7, flat_axis=(0, 0, 1), segs=3, sides=8,
                       profile=lambda t: (1 - t) ** 0.6)
    if F.get("side_spikes", True):
        for z in np.linspace(-0.7, 0.9, 6):
            for sx in (-1, 1):
                base = surface(c, V(0, 0.72, z), V(sx, 0.15, 0), 1.5)
                bone = "spine" if z < 0 else "hips"
                c.horn(base - V(sx * 0.04, 0, 0), base + V(sx * 0.2, 0.02, 0.04), 0.06, bone, c.pal["horn"], c.pal.get("spike_tip", c.pal["accent"]),
                       flat=0.5, flat_axis=(0, 1, 0))
    for side in (1, -1):
        sx = side
        leg(c, side, V(0.38 * sx, 0.66, 0.46), V(0.42 * sx, 0.4, 0.38), V(0.42 * sx, 0.15, 0.46), V(0.42 * sx, 0.04, 0.36),
            [V(0.0, -0.01, -0.1), V(0.06 * sx, -0.01, -0.08), V(-0.05 * sx, -0.01, -0.08)],
            [0.17, 0.13, 0.1, 0.095], "hips", claw=0.025, toe_r=0.05)
        leg(c, side, V(0.36 * sx, 0.62, -0.62), V(0.4 * sx, 0.37, -0.62), V(0.4 * sx, 0.14, -0.6), V(0.4 * sx, 0.04, -0.68),
            [V(0.0, -0.01, -0.08), V(0.05 * sx, -0.01, -0.07)],
            [0.15, 0.12, 0.095, 0.09], "spine", claw=0.025, toe_r=0.048, prefix="f")
    n = int(F.get("crystals", 0))
    for i, z in enumerate(np.linspace(-0.62, 0.62, n)):
        # hexagonal prisms with a pointed tip, leaning out from the shell
        x = 0.16 * (1 if i % 2 else -1) * (0.4 if i in (0, n - 1) else 1.0)
        base = surface(c, V(x, 0.75, z), V(x * 1.4, 1, 0), 1.5)
        up = norm(V(x * 1.6, 1, -0.05 * z))
        h = 0.28 + 0.14 * np.sin(np.pi * (i + 0.5) / n)
        c.horn(base - up * 0.06, base + up * h, 0.075, "spine" if z < 0 else "hips", c.pal["glow"] * 0.85, c.pal["glow"] * 0.6 + 0.4,
               flat=1.0, segs=5, sides=6, emit=0.35, profile=lambda u: 1.0 if u < 0.7 else max(0.0, (1.0 - u) / 0.3))
    c.spine = [H(0, 0.66, -1.4), H(0, 0.77, -1.14), npts[1], npts[0], V(0, 0.8, -0.35), V(0, 0.82, 0.35)] + tpts
    c.meta.update({"mouth": [0, float(H(0, 0.63, 0)[1]), tip], "height": 1.35, "length": 2.56 - tip})


# ---------------------------------------------------------------- ceratops

def ceratops(c, F):
    """Horned charger: massive head with a display frill, brow and nose
    horns, parrot beak, sturdy quadruped body."""
    c.bone("root", None, V(0, 0, 0))
    c.bone("hips", "root", V(0, 1.05, 0.4))
    c.bone("spine", "hips", V(0, 1.0, -0.35))
    c.add(Ellipsoid(V(0, 1.06, 0.3), V(0.45, 0.48, 0.6), "hips", k=0.16, sigma=0.07), "body")
    c.add(Ellipsoid(V(0, 1.0, -0.36), V(0.47, 0.5, 0.55), "spine", k=0.16, sigma=0.07), "body")
    c.add(Ellipsoid(V(0, 0.8, 0.0), V(0.38, 0.32, 0.62), "spine", k=0.16, sigma=0.08), "body")
    npts = [V(0, 1.02, -0.8), V(0, 1.0, -0.96)]
    chain(c, ["neck0"], "spine", npts[:1], [0.33], "neck", k=0.1, sigma=0.05)
    c.add(RoundCone(npts[0], npts[1], 0.33, 0.3, "neck0", k=0.1, sigma=0.05), "neck")
    hs = F.get("head_scale", 1.12)
    piv = npts[1]
    H = lambda *a: piv + (V(*a) - piv) * hs
    c.bone("head", "neck0", piv)
    tip = _herbivore_head(c, H, hs, (0, 1.06, -1.12), (0.25, 0.24, 0.29), ((0, 1.0, -1.2), (0, 0.86, -1.62)), (0.19, 0.1),
                          ((0, 0.82, -1.14), (0, 0.79, -1.55)), (0.13, 0.07), (0, 0.84, -1.14), (0.855, 0.82), half_width=0.26)
    # hooked beak tip
    c.horn(H(0, 0.9, -1.6), H(0, 0.8, -1.72), 0.07 * hs, "head", c.pal["horn"], c.pal["horn"] * 0.8, bend=V(0, 0.02, -0.03), flat=0.6, flat_axis=(1, 0, 0))
    # frill
    spiked = F.get("frill", "plain") == "spiked"
    fc = H(0, 1.38, -0.88)
    R = rot_x(-38)
    c.add(Ellipsoid(fc, V(0.62, 0.56, 0.07) * hs, "head", rot=R, k=0.08 * hs, sigma=0.04, mat="frill"), "head")
    rim_pts = [fc + R @ (V(np.cos(a) * 0.6, np.sin(a) * 0.54, 0.0) * hs) for a in np.linspace(-0.2, np.pi + 0.2, 9)]
    nrm = R @ V(0, 0, 1)
    for i, q in enumerate(rim_pts):
        out = norm(q - fc)
        if spiked:
            L = 0.24 if i % 2 == 0 else 0.15
            c.horn(q - out * 0.04, q + out * L * hs, 0.055 * hs, "head", c.pal["horn"], c.pal.get("spike_tip", c.pal["accent"]), flat=0.45, flat_axis=tuple(nrm))
        else:
            c.horn(q - out * 0.03, q + out * 0.07 * hs, 0.05 * hs, "head", c.pal["belly"], c.pal["horn"], flat=0.5, flat_axis=tuple(nrm),
                   profile=lambda t: (1 - t) ** 0.4)
    if int(F.get("horns", 2)) > 0:
        for sx in (-1, 1):
            c.horn(H(0.13 * sx, 1.2, -1.1), H(0.26 * sx, 1.5, -1.5), 0.075 * hs, "head", c.pal["horn"], c.pal.get("spike_tip", c.pal["accent"]),
                   bend=V(0.02 * sx, 0.1, 0.02), flat=0.85)
    if F.get("nose_horn", True):
        c.horn(H(0, 1.03, -1.48), H(0, 1.26 if not spiked else 1.36, -1.56), 0.075 * hs, "head", c.pal["horn"], c.pal.get("spike_tip", c.pal["accent"]),
               bend=V(0, 0.02, 0.04), flat=0.75)
    eyes(c, H(0.17, 1.12, -1.26), 0.062 * hs, V(0.76, 0.16, -0.63), brow=(H(0.16, 1.2, -1.17), H(0.14, 1.19, -1.35), 0.045 * hs, 0.03 * hs))
    tpts = [V(0, 1.08, 0.86), V(0, 1.0, 1.2), V(0, 0.9, 1.5), V(0, 0.8, 1.76), V(0, 0.72, 1.96)]
    _tail(c, tpts, [0.3, 0.22, 0.15, 0.09, 0.04])
    for side in (1, -1):
        sx = side
        leg(c, side, V(0.3 * sx, 0.9, 0.42), V(0.33 * sx, 0.52, 0.36), V(0.33 * sx, 0.18, 0.44), V(0.33 * sx, 0.05, 0.34),
            [V(0.0, -0.01, -0.12), V(0.07 * sx, -0.01, -0.1), V(-0.06 * sx, -0.01, -0.1)],
            [0.22, 0.15, 0.11, 0.1], "hips", thigh_bulk=(V(0.32 * sx, 0.76, 0.38), V(0.2, 0.28, 0.27), -8), claw=0.03, toe_r=0.06)
        leg(c, side, V(0.3 * sx, 0.82, -0.55), V(0.36 * sx, 0.48, -0.52), V(0.35 * sx, 0.17, -0.56), V(0.35 * sx, 0.05, -0.65),
            [V(0.0, -0.01, -0.09), V(0.05 * sx, -0.01, -0.08), V(-0.05 * sx, -0.01, -0.08)],
            [0.17, 0.12, 0.1, 0.09], "spine", claw=0.03, toe_r=0.05, prefix="f")
    c.spine = [H(0, 0.86, -1.62), H(0, 1.06, -1.12), npts[1], npts[0], V(0, 1.0, -0.35), V(0, 1.05, 0.4)] + tpts
    c.meta.update({"mouth": [0, float(H(0, 0.83, 0)[1]), tip], "height": float(H(0, 1.9, 0)[1]), "length": 1.96 - tip})


# ---------------------------------------------------------------- pachy

def pachy(c, F):
    """Head-butter: biped with a thick knobbed dome skull."""
    c.bone("root", None, V(0, 0, 0))
    c.bone("hips", "root", V(0, 0.98, 0.15))
    c.bone("spine", "hips", V(0, 1.04, -0.3))
    c.add(Ellipsoid(V(0, 0.98, 0.12), V(0.27, 0.3, 0.36), "hips", k=0.14, sigma=0.05), "body")
    c.add(Ellipsoid(V(0, 1.03, -0.3), V(0.27, 0.32, 0.34), "spine", rot=rot_x(-12), k=0.14, sigma=0.05), "body")
    c.add(Ellipsoid(V(0, 0.86, -0.08), V(0.22, 0.21, 0.34), "spine", k=0.14, sigma=0.06), "body")
    npts = [V(0, 1.15, -0.52), V(0, 1.32, -0.65), V(0, 1.46, -0.73)]
    chain(c, ["neck0", "neck1"], "spine", npts[:2], [0.17, 0.14], "neck", k=0.08, sigma=0.04)
    c.add(RoundCone(npts[1], npts[2], 0.14, 0.13, "neck1", k=0.08, sigma=0.04), "neck")
    hs = F.get("head_scale", 1.3)
    piv = npts[2]
    H = lambda *a: piv + (V(*a) - piv) * hs
    c.bone("head", "neck1", piv)
    tip = _herbivore_head(c, H, hs, (0, 1.52, -0.86), (0.125, 0.115, 0.14), ((0, 1.5, -0.9), (0, 1.43, -1.06)), (0.085, 0.05),
                          ((0, 1.41, -0.86), (0, 1.4, -1.03)), (0.062, 0.04), (0, 1.425, -0.86), (1.43, 1.415), half_width=0.15)
    dc = H(0, 1.62, -0.8)
    bolts = int(F.get("dome_bolts", 0))
    c.add(Ellipsoid(dc, V(0.155, 0.15, 0.17) * hs, "head", k=0.05 * hs, sigma=0.03, mat="plain" if bolts else "dome"), "head")
    for b in range(bolts):
        # zigzag lightning marks running up over the dome
        sx = (1 if b % 2 else -1) * (0.35 + 0.25 * (b // 2))
        pts = []
        for j, (u, w) in enumerate(((0.15, 0.0), (0.42, 0.22), (0.62, -0.12), (0.9, 0.12))):
            a = np.radians(-30 + 100 * u)
            d = V(sx * 0.6 + w * 0.5, np.sin(a), np.cos(a) * -0.5)
            pts.append(surface(c, dc, d, 0.6) - norm(d) * 0.006)
        for q0, q1 in zip(pts[:-1], pts[1:]):
            c.horn(q0, q1, 0.016 * hs, "head", c.pal["accent"], c.pal["accent"], flat=0.45, flat_axis=norm(q0 + q1 - 2 * dc),
                   segs=2, sides=6, emit=1.0, profile=lambda u: 1.0)
    for a in np.linspace(0, 2 * np.pi, 11)[:-1]:
        d = V(np.cos(a) * 0.15, -0.05, np.sin(a) * 0.16) * hs
        if np.sin(a) < -0.6:
            continue  # keep the face clear
        q = dc + d
        c.horn(q - norm(d) * 0.02, q + norm(d) * 0.05 * hs + V(0, -0.01, 0), 0.03 * hs, "head", c.pal["horn"], c.pal["accent"], flat=0.9,
               profile=lambda t: (1 - t) ** 0.5)
    for sx in (-1, 1):
        q = H(0.03 * sx, 1.49, -1.0)
        c.horn(q, q + V(0.02 * sx, 0.04, -0.03) * hs, 0.02 * hs, "head", c.pal["horn"], c.pal["accent"], profile=lambda t: (1 - t) ** 0.5)
    eyes(c, H(0.088, 1.535, -0.93), 0.056 * hs, V(0.7, 0.12, -0.7), brow=(H(0.085, 1.6, -0.86), H(0.07, 1.59, -1.0), 0.04 * hs, 0.026 * hs))
    tpts = [V(0, 1.0, 0.4), V(0, 0.99, 0.68), V(0, 0.96, 0.96), V(0, 0.93, 1.22), V(0, 0.9, 1.48), V(0, 0.88, 1.72)]
    _tail(c, tpts, [0.2, 0.16, 0.12, 0.085, 0.055, 0.025])
    for side in (1, -1):
        sx = side
        leg(c, side, V(0.17 * sx, 0.9, 0.14), V(0.2 * sx, 0.55, -0.06), V(0.2 * sx, 0.2, 0.18), V(0.2 * sx, 0.05, 0.05),
            [V(0.0, -0.01, -0.17), V(0.07 * sx, -0.01, -0.14), V(-0.06 * sx, -0.01, -0.13)],
            [0.14, 0.09, 0.06, 0.05], "hips", thigh_bulk=(V(0.19 * sx, 0.75, 0.06), V(0.14, 0.22, 0.2), -16), claw=0.04, toe_r=0.04)
        arm(c, side, V(0.17 * sx, 0.98, -0.46), V(0.22 * sx, 0.84, -0.48), V(0.21 * sx, 0.76, -0.62),
            [V(0.02 * sx, -0.02, -0.07), V(-0.01 * sx, -0.03, -0.07)], [0.05, 0.04, 0.032], "spine", claw=0.035)
    c.spine = [H(0, 1.43, -1.06), H(0, 1.55, -0.86), npts[2], npts[1], npts[0], V(0, 1.04, -0.3), V(0, 0.98, 0.15)] + tpts
    c.meta.update({"mouth": [0, float(H(0, 1.42, 0)[1]), tip], "height": float(H(0, 1.8, 0)[1]), "length": 1.72 - tip})


# ---------------------------------------------------------------- ptero

def ptero(c, F):
    """Flyer: membrane wings on two-bone arms, long beak, fan crest."""
    c.bone("root", None, V(0, 0, 0))
    c.bone("hips", "root", V(0, 1.0, 0.16))
    c.bone("spine", "hips", V(0, 1.08, -0.14))
    c.add(Ellipsoid(V(0, 1.04, 0.02), V(0.17, 0.2, 0.32), "spine", k=0.1, sigma=0.05), "body")
    c.add(Ellipsoid(V(0, 1.12, -0.16), V(0.19, 0.2, 0.2), "spine", k=0.1, sigma=0.05), "body")
    npts = [V(0, 1.22, -0.27), V(0, 1.38, -0.38), V(0, 1.52, -0.45)]
    chain(c, ["neck0", "neck1"], "spine", npts[:2], [0.1, 0.085], "neck", k=0.06, sigma=0.04)
    c.add(RoundCone(npts[1], npts[2], 0.085, 0.08, "neck1", k=0.06, sigma=0.04), "neck")
    hs = F.get("head_scale", 1.25)
    piv = npts[2]
    H = lambda *a: piv + (V(*a) - piv) * hs
    c.bone("head", "neck1", piv)
    c.add(Ellipsoid(H(0, 1.6, -0.52), V(0.1, 0.1, 0.13) * hs, "head", k=0.05 * hs, sigma=0.03), "head")
    tip = float(H(0, 0, -1.04)[2])
    jaws(c, hinge=H(0, 1.545, -0.52), tip_z=tip, cut_y0=float(H(0, 1.55, 0)[1]), cut_y1=float(H(0, 1.52, 0)[1]),
         half_width=0.14 * hs,
         upper=[(H(0, 1.6, -0.58), H(0, 1.53, -1.03), 0.075 * hs, 0.014 * hs, None)],
         lower=[(H(0, 1.52, -0.55), H(0, 1.505, -0.98), 0.055 * hs, 0.012 * hs, None)])
    if F.get("crest", "fan") == "fan":
        c.add(Ellipsoid(H(0, 1.7, -0.36), V(0.03, 0.09, 0.22) * hs, "head", rot=rot_x(-28), k=0.05, sigma=0.03, mat="crest"), "head")
    eyes(c, H(0.075, 1.64, -0.6), 0.052 * hs, V(0.65, 0.15, -0.74), brow=(H(0.07, 1.7, -0.54), H(0.06, 1.69, -0.68), 0.028 * hs, 0.02 * hs))
    tpts = [V(0, 1.0, 0.3), V(0, 0.97, 0.46), V(0, 0.95, 0.6)]
    _tail(c, tpts, [0.07, 0.04, 0.015], k=0.04, sigma=0.04)
    for side in (1, -1):
        sx = side
        s = "_L" if side > 0 else "_R"
        sh, wr, tp = V(0.14 * sx, 1.16, -0.14), V(0.95 * sx, 1.32, 0.0), V(1.85 * sx, 1.12, 0.3)
        c.bone("wing0" + s, "spine", sh)
        c.bone("wing1" + s, "wing0" + s, wr)
        c.add(RoundCone(sh, wr, 0.065, 0.04, "wing0" + s, k=0.04, sigma=0.03), "limb")
        c.add(RoundCone(wr, tp, 0.04, 0.012, "wing1" + s, k=0.03, sigma=0.03), "limb")
        for a, b, bn, ch in ((sh, wr, "wing0" + s, 0.36), (wr, tp, "wing1" + s, 0.3)):
            d = b - a
            L = np.linalg.norm(d)
            xa = norm(d)
            za = norm(np.cross(xa, V(0, 1, 0)) * -sx)
            ya = np.cross(za, xa)
            Rm = np.stack([xa, ya, za], axis=1)
            mem = Ellipsoid((a + b) / 2 + V(0, -0.03, ch * 0.7), V(L * 0.55, 0.03, ch), bn, rot=Rm, k=0.05, sigma=0.05, mat="membrane")
            mem.anchor = (a + b) / 2
            c.add(mem, "limb")
        c.horn(wr + V(0, 0.02, -0.02), wr + V(0.05 * sx, 0.0, -0.12), 0.022, "wing1" + s, c.pal["claw"], c.pal["claw"] * 1.6, flat=0.7)
        leg(c, side, V(0.1 * sx, 0.93, 0.18), V(0.12 * sx, 0.64, 0.06), V(0.12 * sx, 0.32, 0.16), V(0.12 * sx, 0.24, 0.08),
            [V(0.0, -0.01, -0.08), V(0.04 * sx, -0.01, -0.07)], [0.07, 0.05, 0.035, 0.03], "hips", claw=0.03, toe_r=0.022)
    c.spine = [H(0, 1.53, -1.03), H(0, 1.6, -0.52), npts[2], npts[1], npts[0], V(0, 1.08, -0.14), V(0, 1.0, 0.16)] + tpts
    c.meta.update({"mouth": [0, float(H(0, 1.53, 0)[1]), tip], "height": float(H(0, 1.95, 0)[1]), "length": 0.6 - tip})


# ---------------------------------------------------------------- sauropod

def sauropod(c, F):
    """Gentle giant: pillar legs, a long rising neck with a small head and
    a whip tail, with a row of soft dorsal spines."""
    c.bone("root", None, V(0, 0, 0))
    c.bone("hips", "root", V(0, 1.72, 0.45))
    c.bone("spine", "hips", V(0, 1.7, -0.45))
    c.add(Ellipsoid(V(0, 1.72, 0.3), V(0.6, 0.66, 0.85), "hips", k=0.2, sigma=0.08), "body")
    c.add(Ellipsoid(V(0, 1.76, -0.45), V(0.58, 0.68, 0.7), "spine", k=0.2, sigma=0.08), "body")
    c.add(Ellipsoid(V(0, 1.36, 0.0), V(0.5, 0.45, 0.8), "spine", k=0.18, sigma=0.08), "body")
    npts = [V(0, 2.08, -0.98), V(0, 2.48, -1.32), V(0, 2.92, -1.58), V(0, 3.36, -1.74), V(0, 3.74, -1.8)]
    chain(c, ["neck0", "neck1", "neck2", "neck3"], "spine", npts[:4], [0.38, 0.3, 0.24, 0.2], "neck", k=0.12, sigma=0.08)
    c.add(RoundCone(npts[3], npts[4], 0.2, 0.17, "neck3", k=0.1, sigma=0.06), "neck")
    hs = F.get("head_scale", 1.45)
    piv = npts[4]
    H = lambda *a: piv + (V(*a) - piv) * hs
    c.bone("head", "neck3", piv)
    tip = _herbivore_head(c, H, hs, (0, 3.86, -1.88), (0.13, 0.13, 0.16), ((0, 3.83, -1.94), (0, 3.75, -2.16)), (0.1, 0.075),
                          ((0, 3.72, -1.88), (0, 3.71, -2.12)), (0.07, 0.055), (0, 3.74, -1.88), (3.745, 3.73), beak=False, half_width=0.15)
    eyes(c, H(0.09, 3.92, -1.96), 0.052 * hs, V(0.72, 0.15, -0.68), brow=(H(0.085, 3.98, -1.88), H(0.075, 3.97, -2.02), 0.03 * hs, 0.022 * hs))
    tpts = [V(0, 1.86, 1.05), V(0, 1.75, 1.6), V(0, 1.55, 2.12), V(0, 1.3, 2.6), V(0, 1.05, 3.02), V(0, 0.86, 3.38), V(0, 0.74, 3.7)]
    tails = _tail(c, tpts, [0.42, 0.33, 0.25, 0.18, 0.12, 0.07, 0.03], k=0.1, sigma=0.08)
    for side in (1, -1):
        sx = side
        leg(c, side, V(0.42 * sx, 1.5, 0.5), V(0.44 * sx, 0.9, 0.44), V(0.44 * sx, 0.22, 0.48), V(0.44 * sx, 0.06, 0.4),
            [V(0.0, -0.01, -0.14), V(0.08 * sx, -0.01, -0.12), V(-0.07 * sx, -0.01, -0.12)],
            [0.3, 0.23, 0.19, 0.18], "hips", thigh_bulk=(V(0.43 * sx, 1.25, 0.46), V(0.27, 0.42, 0.36), -4), claw=0.03, toe_r=0.08)
        leg(c, side, V(0.4 * sx, 1.45, -0.66), V(0.42 * sx, 0.85, -0.62), V(0.42 * sx, 0.22, -0.62), V(0.42 * sx, 0.06, -0.7),
            [V(0.0, -0.01, -0.12), V(0.07 * sx, -0.01, -0.1)],
            [0.27, 0.21, 0.18, 0.17], "spine", claw=0.025, toe_r=0.075, prefix="f")
    c.spine = [H(0, 3.75, -2.16), H(0, 3.86, -1.88)] + npts[::-1] + [V(0, 1.7, -0.45), V(0, 1.72, 0.45)] + tpts
    n = int(F.get("back_spikes", 8))
    if n > 0:
        _dorsal(c, [npts[2], npts[1], npts[0], V(0, 1.9, -0.45), V(0, 1.9, 0.45), tpts[1], tpts[3]],
                ["neck2", "neck1", "neck0", "spine", "hips", "tail1", "tail3"], np.linspace(0.05, 0.95, n),
                [0.06 + 0.04 * np.sin(np.pi * t) for t in np.linspace(0, 1, n)], c.pal["accent"], c.pal.get("spike_tip", c.pal["horn"]),
                height=1.6, lean=0.6)
    c.meta.update({"mouth": [0, float(H(0, 3.73, 0)[1]), tip], "height": float(H(0, 4.1, 0)[1]), "length": 3.7 - tip})


PLANS = {"theropod": theropod, "hadrosaur": hadrosaur, "spinosaur": spinosaur, "raptor": raptor, "stego": stego,
         "ankylo": ankylo, "ceratops": ceratops, "pachy": pachy, "ptero": ptero, "sauropod": sauropod}
