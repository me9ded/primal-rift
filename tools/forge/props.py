#!/usr/bin/env python3
"""Primal Rift prop forge.

Environment props (trees, cycads, ferns, grass, boulders, cliffs, ruins)
sculpted with the same signed-distance pipeline as the creatures, plus
ribbon geometry for fronds and blades, baked to static vertex-coloured
GLBs in assets/models/props/. Vertex alpha is the wind-sway weight
(0 = rigid, 1 = free leaf tip). Surfaces: "main" (cel shaded), "leaf"
(cel shaded, sways), "glow" (emissive runes).

Every prop takes a palette, so one sculpt serves several regions.
Usage: python3 tools/forge/props.py [prop_name ...]
"""
import os
import sys
import time

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import mesher  # noqa: E402
from creature import hex_rgb, mix, norm, smoothstep  # noqa: E402
from glb import GlbWriter  # noqa: E402
from sdf import Box, Cut, Cylinder, Ellipsoid, HexPrism, RoundCone, rot_x, rot_y  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "models", "props")
V = lambda *a: np.array(a, float)
UP = V(0, 1, 0)


def C(*hexes):
    return [hex_rgb(h) for h in hexes]


def frame_for(n):
    """Rotation whose third column is the unit vector n."""
    n = norm(n)
    a = V(1, 0, 0) if abs(n[0]) < 0.9 else V(0, 1, 0)
    u = norm(np.cross(a, n))
    v = np.cross(n, u)
    return np.stack([u, v, n], axis=1)


class Prop:
    def __init__(self, h, seed=1):
        self.h = h
        self.prims = []
        self.paints = []
        self.rigid = []
        self.rng = np.random.default_rng(seed)

    def add(self, prim, paint):
        self.prims.append(prim)
        self.paints.append(paint)

    def cut(self, shape, k=0.05):
        self.prims.append(Cut(shape, k=k))
        self.paints.append(None)

    def facet(self, center, normal, dist, k=0.08):
        """Slice the sculpt with a plane `dist` from `center` along `normal`."""
        n = norm(normal)
        self.cut(Box(np.asarray(center, float) + n * (dist + 4.0), V(4, 4, 4), "root", rot=frame_for(n)), k=k)

    def tris(self, part, verts, tris, rgb, sway, double=False):
        verts = np.asarray(verts, float)
        tris = np.asarray(tris, np.int64)
        rgb = np.asarray(rgb, float)
        sway = np.asarray(sway, float)
        n = np.zeros_like(verts)
        a, b, c = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
        fn = np.cross(b - a, c - a)
        for k in range(3):
            np.add.at(n, tris[:, k], fn)
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        self.rigid.append((part, verts, n, tris, rgb, sway))
        if double:
            self.rigid.append((part, verts - n * 0.002, -n, tris[:, ::-1], rgb * 0.82, sway))

    def bake(self, path):
        parts = {}
        if self.prims:
            verts, normals, tris = mesher.build_mesh(self.prims, self.h)
            idx = [i for i, p in enumerate(self.prims) if p.kind != "cut"]
            D = np.stack([self.prims[i].dist(verts) for i in idx], axis=1)
            W = np.exp(-(D - D.min(1, keepdims=True)) / (self.h * 0.6))
            W /= W.sum(1, keepdims=True)
            col = np.zeros((len(verts), 3))
            sway = np.zeros(len(verts))
            for j, i in enumerate(idx):
                c, s = self.paints[i](verts, normals)
                col += W[:, j:j + 1] * np.broadcast_to(c, (len(verts), 3))
                sway += W[:, j] * s
            parts.setdefault("main", []).append((verts, normals, tris, col, sway))
        for part, v, n, t, c, s in self.rigid:
            parts.setdefault(part, []).append((v, n, t, np.broadcast_to(c, (len(v), 3)), np.broadcast_to(s, (len(v),))))
        out = []
        nv = nt = 0
        for name, items in parts.items():
            pos, nor, col, idx = [], [], [], []
            off = 0
            for v, n, t, c, s in items:
                # ground contact: a touch of occlusion near y = 0
                c = c * (0.72 + 0.28 * smoothstep(0.0, 0.5, v[:, 1]))[:, None]
                pos.append(v)
                nor.append(n)
                rgba = np.concatenate([np.clip(c, 0, 1), np.clip(s, 0, 1)[:, None]], axis=1)
                col.append(np.round(rgba * 255).astype(np.uint8))
                idx.append(t + off)
                off += len(v)
            out.append({"name": name, "positions": np.concatenate(pos), "normals": np.concatenate(nor),
                        "colors": np.concatenate(col), "indices": np.concatenate(idx)})
            nv += off
            nt += sum(len(t) for t in idx)
        GlbWriter().write_static(path, out, name=os.path.splitext(os.path.basename(path))[0])
        return nv, nt


# ------------------------------------------------------------------ painters

def solid(c, sway=0.0):
    return lambda v, n: (c, sway)


def bark(c0, c1, root_dark=0.7):
    def f(v, n):
        ang = np.arctan2(v[:, 2], v[:, 0])
        streak = smoothstep(0.35, 0.75, 0.5 + 0.5 * np.sin(ang * 9 + v[:, 1] * 1.3 + np.sin(v[:, 1] * 3.0)))
        col = mix(c0, c1, streak * 0.6)
        return col * (root_dark + (1 - root_dark) * smoothstep(0.0, 0.8, v[:, 1]))[:, None], 0.0
    return f


def foliage(dark, light, tip, y0, y1, sway=0.25):
    """Canopy gradient: shaded underside, bright crown, warm sunlit tips."""
    def f(v, n):
        t = np.clip(0.55 * (v[:, 1] - y0) / (y1 - y0) + 0.45 * (n[:, 1] * 0.5 + 0.5), 0, 1)
        col = mix(dark, light, smoothstep(0.25, 0.8, t))
        col = mix(col, tip, smoothstep(0.82, 0.95, t) * 0.8)
        return col, sway * smoothstep(y0, y1, v[:, 1])
    return f


def stone(c0, c1, moss, moss_amount=1.0, band=7.0, top=1.0):
    def f(v, n):
        strata = 0.5 + 0.5 * np.sin(v[:, 1] * band + np.sin(v[:, 0] * 1.7 + v[:, 2] * 1.3) * 1.2)
        col = mix(c0, c1, smoothstep(0.3, 0.7, strata))
        m = smoothstep(0.5, 0.72, n[:, 1]) * smoothstep(top * 0.15, top * 0.45, v[:, 1]) * moss_amount
        return mix(col, moss, m), 0.0
    return f


# ------------------------------------------------------------------ ribbons

def blade(p, base, tip_dir, length, width, c0, c1, bend=0.25, segs=4, part="leaf"):
    """One grass blade / strap leaf: tapered, curving ribbon."""
    d = norm(tip_dir)
    side = norm(np.cross(d, UP)) if abs(d[1]) < 0.98 else V(1, 0, 0)
    out = norm(np.array([d[0], 0, d[2]])) if abs(d[1]) < 0.98 else side
    verts, cols, sway = [], [], []
    for i in range(segs + 1):
        t = i / segs
        q = base + d * length * t + out * bend * length * t * t - UP * bend * 0.4 * length * t * t
        w = width * (1 - t) ** 0.8
        verts += [q + side * w, q - side * w]
        c = mix(c0, c1, t)
        cols += [c, c]
        sway += [t, t]
    tris = []
    for i in range(segs):
        a = i * 2
        tris += [[a, a + 1, a + 3], [a, a + 3, a + 2]]
    p.tris(part, verts, tris, cols, sway, double=True)


def frond(p, base, direction, length, droop, n_leaf, leaf_len, leaf_w, c0, c1, part="leaf", rachis=0.02):
    """Feather-like frond: an arching rachis lined with paired leaflets."""
    d = norm(direction)
    hz = norm(np.array([d[0], 0, d[2]]))
    side = norm(np.cross(hz, UP))
    pts = lambda t: base + d * length * t - UP * droop * length * t * t
    verts, cols, sway, tris = [], [], [], []

    def quad(a, b, c_, d_, col_a, col_b, sa, sb):
        k = len(verts)
        verts.extend([a, b, c_, d_])
        cols.extend([col_a, col_a, col_b, col_b])
        sway.extend([sa, sa, sb, sb])
        tris.extend([[k, k + 1, k + 3], [k, k + 3, k + 2]])

    # rachis
    for i in range(6):
        t0, t1 = i / 6, (i + 1) / 6
        a, b = pts(t0), pts(t1)
        w0, w1 = rachis * (1 - t0 * 0.7), rachis * (1 - t1 * 0.7)
        quad(a + side * w0, a - side * w0, b + side * w1, b - side * w1, c0 * 0.8, c0 * 0.8, t0, t1)
    for i in range(n_leaf):
        t = 0.1 + 0.88 * i / max(n_leaf - 1, 1)
        q = pts(t)
        tan = norm(pts(min(t + 0.02, 1)) - pts(max(t - 0.02, 0)))
        nrm = norm(np.cross(side, tan))
        L = leaf_len * (np.sin(np.pi * (0.12 + 0.8 * t)) ** 0.7)
        col = mix(c0, c1, t)
        for s in (1, -1):
            ld = norm(side * s * 0.85 + tan * 0.55 - nrm * 0.18)
            perp = norm(np.cross(nrm, ld))
            mid = q + ld * L * 0.45 + nrm * L * 0.06
            w = leaf_w * L
            k = len(verts)
            verts.extend([q, mid + perp * w, q + ld * L, mid - perp * w])
            cols.extend([col * 0.85, col, mix(col, c1, 0.5), col])
            sway.extend([t, t, min(1, t + 0.2), t])
            tris.extend([[k, k + 1, k + 2], [k, k + 2, k + 3]])
    p.tris(part, verts, tris, cols, sway, double=True)


def flower(p, base, height, petal, c_petal, c_center, c_stem, n=5):
    tip = base + V(0, height, 0)
    blade(p, base, V(0.05, 1, 0.02), height, 0.012, c_stem * 0.8, c_stem, bend=0.05, segs=2)
    verts, cols, tris = [tip + V(0, 0.01, 0)], [c_center], []
    for i in range(n):
        a = 2 * np.pi * i / n
        a2 = a + np.pi / n
        d = V(np.cos(a), 0.25, np.sin(a))
        e = V(np.cos(a2), 0.25, np.sin(a2))
        k = len(verts)
        verts += [tip + d * petal * 0.35 + norm(np.cross(d, UP)) * petal * 0.28, tip + d * petal, tip + d * petal * 0.35 - norm(np.cross(d, UP)) * petal * 0.28]
        cols += [c_petal, mix(c_petal, V(1, 1, 1), 0.35), c_petal]
        tris += [[0, k, k + 1], [0, k + 1, k + 2]]
    p.tris("leaf", verts, tris, cols, np.full(len(verts), 0.6), double=True)
    p.tris("main", [tip + V(0, 0.02, 0) + V(np.cos(a), 0, np.sin(a)) * petal * 0.18 for a in np.linspace(0, 2 * np.pi, 7)[:-1]] + [tip + V(0, 0.05, 0)],
           [[i, (i + 1) % 6, 6] for i in range(6)], c_center, 0.6)


def ring(p, center, radius, y, height, c, part="glow", segs=32, thick=0.01):
    verts, tris = [], []
    for i in range(segs):
        a = 2 * np.pi * i / segs
        d = V(np.cos(a), 0, np.sin(a))
        verts += [center + d * (radius + thick) + V(0, y, 0), center + d * (radius + thick) + V(0, y + height, 0)]
    for i in range(segs):
        a, b = 2 * i, 2 * ((i + 1) % segs)
        tris += [[a, b + 1, b], [a, a + 1, b + 1]]
    p.tris(part, verts, tris, c, 0.0, double=True)


def glyph(p, origin, right, up, size, c, strokes):
    """Flat rune made of strokes [(x0, y0, x1, y1)] in a unit square."""
    nrm = norm(np.cross(right, up))
    verts, tris = [], []
    for x0, y0, x1, y1 in strokes:
        a = origin + right * x0 * size + up * y0 * size
        b = origin + right * x1 * size + up * y1 * size
        d = norm(b - a)
        w = norm(np.cross(nrm, d)) * size * 0.06
        k = len(verts)
        verts += [a + w, a - w, b + w, b - w]
        tris += [[k, k + 1, k + 3], [k, k + 3, k + 2]]
    p.tris("glow", verts, tris, c, 0.0, double=True)


# ------------------------------------------------------------------ props

def tree_broad(pal, seed):
    p = Prop(0.075, seed)
    r = p.rng
    trunk_pts = [V(0, -0.2, 0), V(0.12, 1.2, 0.05), V(-0.05, 2.4, -0.1), V(0.12, 3.3, 0.05)]
    radii = [0.46, 0.32, 0.26, 0.2]
    bk = bark(pal["bark"], pal["bark_light"])
    for i in range(3):
        p.add(RoundCone(trunk_pts[i], trunk_pts[i + 1], radii[i], radii[i + 1], "root", k=0.15), bk)
    for a in np.linspace(0, 2 * np.pi, 5)[:-1] + r.uniform(0, 1):
        p.add(RoundCone(V(0, 0.7, 0), V(np.cos(a) * 0.85, -0.05, np.sin(a) * 0.85), 0.2, 0.07, "root", k=0.18), bk)
    top = trunk_pts[-1]
    cy = 4.5
    lobes = [(V(0, cy, 0), V(2.1, 1.45, 2.0))]
    for i, a in enumerate(np.linspace(0, 2 * np.pi, 7)[:-1] + r.uniform(0, 1)):
        rr = r.uniform(1.4, 1.9)
        cen = V(np.cos(a) * rr, cy + r.uniform(-0.55, 0.65), np.sin(a) * rr)
        lobes.append((cen, V(1.0, 0.85, 1.0) * r.uniform(1.0, 1.35)))
        if i % 2 == 0:
            p.add(RoundCone(top, (top + cen) * 0.5 + V(0, 0.2, 0), 0.14, 0.07, "root", k=0.1), bk)
    lobes.append((V(r.uniform(-0.4, 0.4), cy + 1.25, r.uniform(-0.4, 0.4)), V(1.2, 0.9, 1.2)))
    fol = foliage(pal["leaf_dark"], pal["leaf"], pal["leaf_tip"], cy - 1.6, cy + 2.1, sway=0.18)
    for cen, rad in lobes:
        p.add(Ellipsoid(cen, rad * 0.9, "root", k=0.5), fol)
    # clumps of leaves bulging from the canopy give it the painted, lobed look
    for cen, rad in lobes:
        for j in range(6):
            u = norm(V(r.normal(), abs(r.normal()) * 0.9 + 0.2, r.normal()))
            sub = cen + u * rad * 0.82
            p.add(Ellipsoid(sub, V(1, 0.8, 1) * rad[0] * r.uniform(0.32, 0.45), "root", k=0.22), fol)
    return p


def tree_conifer(pal, seed):
    p = Prop(0.07, seed)
    r = p.rng
    p.add(RoundCone(V(0, -0.2, 0), V(0, 6.6, 0), 0.32, 0.07, "root", k=0.1), bark(pal["bark"], pal["bark_light"]))
    fol = foliage(pal["needle_dark"], pal["needle"], pal["leaf_tip"], 1.2, 7.2, sway=0.12)
    tiers = 5
    for i in range(tiers):
        y = 1.9 + i * 1.08
        R = 2.1 - i * 0.37
        p.add(Ellipsoid(V(0, y, 0), V(R * 0.75, 0.5, R * 0.75), "root", k=0.3), fol)
        n = 7 - i
        for a in np.linspace(0, 2 * np.pi, n + 1)[:-1] + r.uniform(0, 1):
            p.add(Ellipsoid(V(np.cos(a) * R * 0.72, y - 0.22, np.sin(a) * R * 0.72), V(R * 0.38, 0.36, R * 0.38), "root", k=0.3), fol)
    p.add(Ellipsoid(V(0, 7.1, 0), V(0.4, 0.75, 0.4), "root", k=0.3), fol)
    return p


def cycad(pal, seed):
    p = Prop(0.03, seed)
    r = p.rng

    def scales(v, n):
        ang = np.arctan2(v[:, 2], v[:, 0])
        d = np.sin(ang * 7 + v[:, 1] * 13) * np.sin(ang * 7 - v[:, 1] * 13)
        return mix(pal["bark"], pal["bark_light"], smoothstep(-0.2, 0.4, d)), 0.0
    p.add(RoundCone(V(0, -0.1, 0), V(0, 1.15, 0), 0.34, 0.26, "root", k=0.05), scales)
    p.add(Ellipsoid(V(0, 1.22, 0), V(0.24, 0.16, 0.24), "root", k=0.08), solid(pal["cone"]))
    n = 15
    for i in range(n):
        a = 2 * np.pi * i / n + r.uniform(-0.12, 0.12)
        el = np.radians(r.uniform(22, 52))
        d = V(np.cos(a) * np.cos(el), np.sin(el), np.sin(a) * np.cos(el))
        frond(p, V(0, 1.18, 0) + d * 0.12, d, r.uniform(1.45, 1.9), 0.45, 18, 0.42, 0.13, pal["frond_dark"], pal["frond"])
    return p


def tree_fern(pal, seed):
    p = Prop(0.03, seed)
    r = p.rng
    pts = [V(0, -0.1, 0), V(0.1, 1.2, 0.05), V(0.05, 2.3, -0.08), V(0.18, 3.3, 0)]
    shaggy = lambda v, n: (mix(pal["bark"], pal["bark_light"], smoothstep(0.4, 0.8, 0.5 + 0.5 * np.sin(v[:, 1] * 22 + np.arctan2(v[:, 2], v[:, 0]) * 5))), 0.0)
    for i in range(3):
        p.add(RoundCone(pts[i], pts[i + 1], [0.24, 0.17, 0.15, 0.16][i], [0.24, 0.17, 0.15, 0.16][i + 1], "root", k=0.06), shaggy)
    top = pts[-1] + V(0, 0.05, 0)
    for i in range(13):
        a = 2 * np.pi * i / 13 + r.uniform(-0.15, 0.15)
        el = np.radians(r.uniform(8, 40))
        d = V(np.cos(a) * np.cos(el), np.sin(el), np.sin(a) * np.cos(el))
        frond(p, top, d, r.uniform(1.9, 2.4), 0.55, 20, 0.36, 0.14, pal["frond_dark"], pal["frond"])
    return p


def fern(pal, seed):
    p = Prop(0.03, seed)
    r = p.rng
    for i in range(10):
        a = 2 * np.pi * i / 10 + r.uniform(-0.2, 0.2)
        el = np.radians(r.uniform(35, 65))
        d = V(np.cos(a) * np.cos(el), np.sin(el), np.sin(a) * np.cos(el))
        frond(p, V(0, 0, 0), d, r.uniform(0.9, 1.3), 0.6, 14, 0.26, 0.16, pal["frond_dark"], pal["frond"])
    return p


def grass(pal, seed, flowers=0):
    p = Prop(0.03, seed)
    r = p.rng
    for i in range(16):
        a = r.uniform(0, 2 * np.pi)
        base = V(np.cos(a), 0, np.sin(a)) * r.uniform(0, 0.22)
        d = norm(V(np.cos(a) * 0.35, 1, np.sin(a) * 0.35))
        blade(p, base, d, r.uniform(0.32, 0.62), r.uniform(0.025, 0.04), pal["grass_dark"], pal["grass"], bend=r.uniform(0.15, 0.4))
    for i in range(flowers):
        a = r.uniform(0, 2 * np.pi)
        base = V(np.cos(a), 0, np.sin(a)) * r.uniform(0.05, 0.25)
        petal = pal["flowers"][i % len(pal["flowers"])]
        flower(p, base, r.uniform(0.38, 0.6), 0.09, petal, pal["flower_center"], pal["grass_dark"])
    return p


def boulder(pal, seed, size=1.0):
    p = Prop(0.05 * size, seed)
    r = p.rng
    st = stone(pal["stone"], pal["stone_light"], pal["moss"], 1.0, band=6.0 / size, top=1.5 * size)
    c = V(0, 0.55, 0) * size
    p.add(Ellipsoid(c, V(1.1, 0.8, 0.95) * size, "root", rot=rot_y(r.uniform(0, 180)), k=0.3 * size), st)
    p.add(Ellipsoid(c + V(r.uniform(-0.6, 0.6), 0.35, r.uniform(-0.5, 0.5)) * size, V(0.7, 0.6, 0.65) * size, "root", k=0.35 * size), st)
    for i in range(6):
        a = r.uniform(0, 2 * np.pi)
        n = V(np.cos(a), r.uniform(-0.1, 0.9), np.sin(a))
        p.facet(c, n, r.uniform(0.55, 0.8) * size, k=0.12 * size)
    return p


def cliff(pal, seed):
    p = Prop(0.085, seed)
    r = p.rng
    cols = [pal["rock_a"], pal["rock_b"]]
    moss = pal["moss"]
    for i in range(5):
        y = 0.4 + i * 1.05
        cen = V(r.uniform(-0.4, 0.4), y, r.uniform(-0.3, 0.3))
        half = V(3.0 - i * 0.25 + r.uniform(-0.3, 0.3), 0.62, 1.7 - i * 0.12 + r.uniform(-0.2, 0.2))
        base = cols[i % 2]
        st = stone(base * (0.86 + 0.05 * i), base * (0.94 + 0.05 * i), moss, 1.0, band=2.5, top=5.0)
        p.add(Box(cen, half, "root", rot=rot_y(r.uniform(-14, 14)), round_r=0.45, k=0.18), st)
    for i in range(10):
        a = r.uniform(0, 2 * np.pi)
        n = V(np.cos(a), r.uniform(-0.25, 0.5), np.sin(a))
        p.facet(V(0, r.uniform(0.5, 4.8), 0), n, r.uniform(1.2, 2.4), k=0.18)
    return p


def pillar(pal, seed, broken=True):
    p = Prop(0.032, seed)
    r = p.rng
    st = stone(pal["ruin"], pal["ruin_light"], pal["moss"], 0.9, band=3.0, top=3.2)

    def base_moss(v, n):
        c, _ = st(v, n)
        return mix(c, pal["moss"], smoothstep(0.55, 0.15, v[:, 1]) * 0.85), 0.0
    p.add(Box(V(0, 0.2, 0), V(0.58, 0.22, 0.58), "root", round_r=0.06, k=0.03), base_moss)
    p.add(Box(V(0, 0.5, 0), V(0.47, 0.1, 0.47), "root", round_r=0.04, k=0.03), base_moss)
    h = 3.2
    p.add(RoundCone(V(0, 0.55, 0), V(0, h, 0), 0.38, 0.34, "root", k=0.04), st)
    p.add(Box(V(0, h + 0.1, 0), V(0.5, 0.12, 0.5), "root", round_r=0.04, k=0.04), st)
    for i in range(10):
        a = 2 * np.pi * i / 10
        d = V(np.cos(a), 0, np.sin(a))
        p.cut(RoundCone(d * 0.405 + V(0, 0.8, 0), d * 0.37 + V(0, h - 0.25, 0), 0.055, 0.05, "root"), k=0.02)
    if broken:
        n = norm(V(r.uniform(-0.5, 0.5), 1, r.uniform(-0.5, 0.5)))
        p.facet(V(0, h * r.uniform(0.62, 0.8), 0), n, 0.0, k=0.04)
        for i in range(3):
            a = r.uniform(0, 2 * np.pi)
            p.cut(Ellipsoid(V(np.cos(a) * 0.4, h * 0.7 + r.uniform(-0.2, 0.2), np.sin(a) * 0.4), V(0.18, 0.25, 0.18), "root"), k=0.04)
    ring(p, V(0, 0, 0), 0.47, 0.42, 0.05, pal["rune"], thick=0.008)
    return p


def standing_stone(pal, seed):
    p = Prop(0.03, seed)
    r = p.rng
    st = stone(pal["ruin"], pal["ruin_light"], pal["moss"], 0.8, band=4.0, top=2.4)
    p.add(Box(V(0, 1.0, 0), V(0.5, 1.15, 0.28), "root", round_r=0.14, k=0.05), st)
    p.facet(V(0, 2.0, 0), V(0.45, 1, 0), 0.0, k=0.06)
    p.facet(V(0, 1.0, 0), V(-1, 0.15, 0.2), 0.42, k=0.06)
    p.add(Box(V(0, 0.08, 0), V(0.66, 0.12, 0.42), "root", round_r=0.06, k=0.05), st)
    strokes = [(0.5, 0.05, 0.5, 0.95), (0.5, 0.65, 0.15, 0.9), (0.5, 0.65, 0.85, 0.9), (0.2, 0.3, 0.5, 0.05), (0.8, 0.3, 0.5, 0.05)]
    glyph(p, V(-0.25, 0.7, -0.285), V(1, 0, 0), UP, 0.5, pal["rune"], strokes)
    return p


def ruin_block(pal, seed):
    p = Prop(0.035, seed)
    r = p.rng
    st = stone(pal["ruin"], pal["ruin_light"], pal["moss"], 1.0, band=3.0, top=1.0)
    p.add(Box(V(0, 0.35, 0), V(0.9, 0.38, 0.55), "root", rot=rot_y(r.uniform(-10, 10)), round_r=0.08, k=0.04), st)
    p.add(Box(V(0.6, 0.2, 0.75), V(0.4, 0.22, 0.32), "root", rot=rot_y(r.uniform(15, 40)), round_r=0.06, k=0.04), st)
    for i in range(3):
        a = r.uniform(0, 2 * np.pi)
        p.facet(V(0, 0.4, 0), V(np.cos(a), r.uniform(0.3, 1.0), np.sin(a)), r.uniform(0.3, 0.45), k=0.05)
    return p


def crystal_cluster(pal, seed, n=6):
    """Faceted rift crystals (flat-shaded hexagonal points). Surface
    "crystal": white-to-tint value gradient; the game's crystal shader adds
    the hue and glow."""
    p = Prop(0.05, seed)
    r = p.rng
    for i in range(n):
        if i == 0:
            base, d, L, rad = V(0, -0.1, 0), V(0, 1, 0), 1.25, 0.2
        else:
            a = 2 * np.pi * i / (n - 1) + r.uniform(-0.3, 0.3)
            d = norm(V(np.cos(a) * r.uniform(0.35, 0.7), 1, np.sin(a) * r.uniform(0.35, 0.7)))
            base = V(np.cos(a), 0, np.sin(a)) * r.uniform(0.12, 0.26) - V(0, 0.1, 0)
            L, rad = r.uniform(0.55, 0.95), r.uniform(0.09, 0.15)
        side = norm(np.cross(d, V(0.3, 0.1, 1.0)))
        up2 = np.cross(d, side)
        sides = 6
        ring0 = [base + (side * np.cos(2 * np.pi * k / sides) + up2 * np.sin(2 * np.pi * k / sides)) * rad for k in range(sides)]
        ring1 = [q + d * L * 0.72 for q in ring0]
        tip = base + d * L
        verts, tris, cols = [], [], []
        def face(pts, cs):
            k = len(verts)
            verts.extend(pts)
            cols.extend(cs)
            tris.append([k, k + 1, k + 2])
        lo, mid, hi = V(0.55, 0.55, 0.6), V(0.85, 0.85, 0.9), V(1, 1, 1)
        for k in range(sides):
            a0, a1, b0, b1 = ring0[k], ring0[(k + 1) % sides], ring1[k], ring1[(k + 1) % sides]
            face([a0, b1, a1], [lo, mid, lo])
            face([a0, b0, b1], [lo, mid, mid])
            face([b0, tip, b1], [mid, hi, mid])
        p.tris("crystal", verts, tris, cols, 0.0)
    return p


def dig_site(pal, seed):
    """Excavation mound: a dirt ring around a shallow pit with exposed
    fossil bones, marker stakes and a rope line."""
    p = Prop(0.035, seed)
    r = p.rng
    dirt = lambda v, n: (mix(pal["dirt_dark"], pal["dirt"], smoothstep(-0.1, 0.35, v[:, 1]) * smoothstep(0.2, 0.9, n[:, 1] * 0.5 + 0.5)), 0.0)
    p.add(Ellipsoid(V(0, -0.05, 0), V(1.5, 0.38, 1.3), "root", k=0.2), dirt)
    for i in range(5):
        a = 2 * np.pi * i / 5 + r.uniform(-0.3, 0.3)
        p.add(Ellipsoid(V(np.cos(a) * 1.25, 0.05, np.sin(a) * 1.1), V(0.55, 0.28, 0.45), "root", k=0.25), dirt)
    p.cut(Ellipsoid(V(0, 0.32, 0), V(1.0, 0.3, 0.85), "root"), k=0.12)
    bone = solid(pal["bone"])
    # rib cage arcs and a vertebra chain half-buried in the pit floor
    for i in range(4):
        z = -0.35 + i * 0.24
        for sx in (-1, 1):
            pts = [V(0.05 * sx, 0.06, z), V(0.35 * sx, 0.16, z + 0.04), V(0.58 * sx, 0.1, z + 0.08)]
            p.add(RoundCone(pts[0], pts[1], 0.045, 0.04, "root", k=0.03), bone)
            p.add(RoundCone(pts[1], pts[2], 0.04, 0.025, "root", k=0.03), bone)
    for i in range(7):
        z = -0.6 + i * 0.18
        p.add(Ellipsoid(V(0, 0.07, z), V(0.07, 0.06, 0.06), "root", k=0.03), bone)
        p.add(Ellipsoid(V(0, 0.13, z), V(0.02, 0.06, 0.02), "root", k=0.02), bone)
    # skull fragment with an eye socket
    p.add(Ellipsoid(V(0.15, 0.1, 0.72), V(0.26, 0.15, 0.2), "root", rot=rot_y(25), k=0.05), bone)
    p.add(RoundCone(V(0.15, 0.08, 0.72), V(-0.2, 0.05, 0.98), 0.12, 0.06, "root", k=0.06), bone)
    p.cut(Ellipsoid(V(0.22, 0.16, 0.62), V(0.07, 0.06, 0.06), "root"), k=0.02)
    # stakes with a rope line
    wood = solid(pal["bark_light"])
    posts = []
    for i in range(4):
        a = np.pi * 0.25 + i * np.pi * 0.5
        q = V(np.cos(a) * 1.55, 0, np.sin(a) * 1.35)
        p.add(RoundCone(q + V(0, -0.1, 0), q + V(0, 0.75, 0), 0.04, 0.035, "root", k=0.01), wood)
        posts.append(q + V(0, 0.62, 0))
    for i in range(4):
        a, b = posts[i], posts[(i + 1) % 4]
        verts, tris = [], []
        for j in range(9):
            t = j / 8
            q = a + (b - a) * t - V(0, 0.14 * np.sin(np.pi * t), 0)
            verts += [q + V(0, 0.012, 0), q - V(0, 0.012, 0)]
        for j in range(8):
            k = 2 * j
            tris += [[k, k + 1, k + 3], [k, k + 3, k + 2]]
        p.tris("main", verts, tris, pal["rope"], 0.0, double=True)
        # little marker flag on each post
        top = posts[i] + V(0, 0.1, 0)
        p.tris("main", [top, top + V(0, 0.08, 0), top + V(0.16, 0.04, 0.03)], [[0, 1, 2]], pal["flag"], 0.0, double=True)
    return p


def _panels(base, line, every=0.9, width=0.025, axis=1):
    """Painter: smooth hull with thin panel seams every `every` metres."""
    def f(v, n):
        x = v[:, axis] / every
        seam = smoothstep(width * 1.6, width * 0.4, np.abs(x - np.round(x)) * every)
        return mix(base, line, seam * 0.8), 0.0
    return f


def station_lab(pal, seed, roof="roof"):
    """Research building: rounded white hull, curved roof, porthole windows,
    a canopy over the door and a dish on the roof. Footprint ~7 x 10 m,
    door on the -X wall. Windows are surface "glow"."""
    p = Prop(0.11, seed)
    hull = _panels(pal["hull"], pal["hull_line"], every=1.1)
    p.add(Box(V(0, 2.2, 0), V(3.4, 2.2, 4.9), "root", round_r=0.6, k=0.1), hull)
    p.add(Box(V(0, 0.18, 0), V(3.7, 0.2, 5.2), "root", round_r=0.12, k=0.05), solid(pal["trim"]))
    rf = solid(pal[roof])
    p.add(RoundCone(V(0, 4.3, -4.9), V(0, 4.3, 4.9), 2.6, 2.6, "root", k=0.15, squash=V(1.35, 0.42, 1), pivot=V(0, 4.3, 0)), rf)
    p.add(Box(V(0, 4.45, 0), V(3.6, 0.12, 5.1), "root", round_r=0.08, k=0.1), solid(pal[roof] * 0.75))
    # door canopy and frame on the -X side
    p.add(Box(V(-3.55, 2.9, 0), V(0.5, 0.1, 1.5), "root", round_r=0.06, k=0.05), rf)
    p.add(Box(V(-3.42, 1.25, 0), V(0.12, 1.25, 1.0), "root", round_r=0.08, k=0.03), solid(pal["trim"]))
    p.cut(Box(V(-3.5, 1.15, 0), V(0.2, 1.1, 0.75), "root", round_r=0.08), k=0.03)
    # roof dish
    p.add(RoundCone(V(1.4, 5.2, 2.6), V(1.4, 6.0, 2.6), 0.12, 0.08, "root", k=0.05), solid(pal["trim"]))
    p.add(Ellipsoid(V(1.4, 6.35, 2.6), V(0.85, 0.22, 0.85), "root", k=0.05), solid(pal["hull"]))
    p.cut(Ellipsoid(V(1.4, 6.6, 2.6), V(0.75, 0.25, 0.75), "root"), k=0.03)
    # porthole windows (emissive discs) along both long walls
    for sx in (-1, 1):
        for z in (-3.2, -1.6, 1.6, 3.2):
            c = V(sx * 3.42, 2.6, z)
            pts = [c + V(0, np.sin(a), np.cos(a)) * 0.42 for a in np.linspace(0, 2 * np.pi, 17)[:-1]]
            p.tris("glow", [c] + pts, [[0, i + 1, (i + 1) % 16 + 1] for i in range(16)], pal["window"], 0.0, double=True)
    # door panel glow
    p.tris("glow", [V(-3.36, 0.1, -0.7), V(-3.36, 2.2, -0.7), V(-3.36, 2.2, 0.7), V(-3.36, 0.1, 0.7)], [[0, 1, 2], [0, 2, 3]], pal["window"] * 0.85, 0.0, double=True)
    return p


def station_dome(pal, seed):
    """Observatory dome on a ringed plinth with a glowing slit and a lens."""
    p = Prop(0.12, seed)
    p.add(Cylinder(V(0, 0.5, 0), 5.25, 0.5, "root", round_r=0.12, k=0.1), solid(pal["trim"]))
    shell = _panels(pal["hull"], pal["hull_line"], every=0.75, axis=1)
    p.add(Ellipsoid(V(0, 1.0, 0), V(4.8, 4.2, 4.8), "root", k=0.1), shell)
    p.cut(Box(V(0, 3.4, -3.0), V(0.55, 2.6, 2.4), "root", rot=rot_x(-35), round_r=0.2), k=0.05)
    p.add(Ellipsoid(V(0, 5.1, 0), V(1.3, 0.35, 1.3), "root", k=0.15), solid(pal["roof"]))
    p.add(RoundCone(V(0, 3.0, -2.2), V(0, 4.4, -3.6), 0.38, 0.32, "root", k=0.05), solid(pal["trim"]))
    c = V(0, 4.45, -3.67)
    n = norm(V(0, 1.4, -1.4))
    u = V(1, 0, 0)
    w = np.cross(n, u)
    pts = [c + (u * np.cos(a) + w * np.sin(a)) * 0.3 for a in np.linspace(0, 2 * np.pi, 17)[:-1]]
    p.tris("glow", [c] + pts, [[0, i + 1, (i + 1) % 16 + 1] for i in range(16)], pal["window"], 0.0, double=True)
    ring(p, V(0, 0, 0), 5.0, 1.0, 0.08, pal["window"], thick=0.02)
    return p


def chamber_base(pal, seed):
    """Revival chamber machinery: stepped plinth, conduits, a top cap and
    two glowing rings (the glass tube itself is a transparent mesh in game)."""
    p = Prop(0.07, seed)
    tr = solid(pal["trim"])
    p.add(Cylinder(V(0, 0.15, 0), 2.7, 0.15, "root", round_r=0.06, k=0.04), tr)
    p.add(Cylinder(V(0, 0.42, 0), 2.35, 0.14, "root", round_r=0.06, k=0.04), solid(pal["hull"]))
    p.add(Cylinder(V(0, 4.17, 0), 2.3, 0.18, "root", round_r=0.08, k=0.04), solid(pal["hull"]))
    p.add(Ellipsoid(V(0, 4.45, 0), V(1.2, 0.35, 1.2), "root", k=0.08), tr)
    for i in range(4):
        a = np.pi / 4 + i * np.pi / 2
        d = V(np.cos(a), 0, np.sin(a))
        p.add(RoundCone(d * 2.35 + V(0, 0.4, 0), d * 2.35 + V(0, 4.1, 0), 0.16, 0.14, "root", k=0.04), tr)
        p.add(RoundCone(d * 2.7 + V(0, 0.05, 0), d * 3.3 + V(0, 0.05, 0), 0.14, 0.11, "root", k=0.03), solid(pal["roof"]))
    for y in (0.62, 3.95):
        ring(p, V(0, 0, 0), 2.18, y, 0.12, pal["rift"], thick=0.04)
    return p


def terminal(pal, seed):
    p = Prop(0.03, seed)
    p.add(Box(V(0, 0.08, 0), V(0.6, 0.08, 0.45), "root", round_r=0.04, k=0.02), solid(pal["trim"]))
    p.add(RoundCone(V(0, 0.1, 0.05), V(0, 0.95, 0.12), 0.22, 0.16, "root", k=0.04, squash=V(1.6, 1, 0.8), pivot=V(0, 0.5, 0.08)), solid(pal["hull"]))
    p.add(Box(V(0, 1.25, 0.0), V(0.62, 0.38, 0.06), "root", rot=rot_x(-18), round_r=0.05, k=0.03), solid(pal["roof"]))
    p.add(Box(V(0, 0.98, -0.22), V(0.5, 0.05, 0.16), "root", rot=rot_x(12), round_r=0.03, k=0.02), solid(pal["trim"]))
    R = rot_x(-18)
    q = lambda x, y: V(0, 1.25, 0) + R @ V(x, y, -0.065)
    p.tris("glow", [q(-0.52, -0.3), q(-0.52, 0.3), q(0.52, 0.3), q(0.52, -0.3)], [[0, 1, 2], [0, 2, 3]], pal["window"], 0.0, double=True)
    for i in range(5):
        k = q(-0.42 + i * 0.2, -0.45)
        p.tris("glow", [k + V(-0.06, 0, -0.02), k + V(0.06, 0, -0.02), k + V(0.06, -0.04, -0.02), k + V(-0.06, -0.04, -0.02)],
               [[0, 1, 2], [0, 2, 3]], [pal["window"], pal["rift"], pal["window"]][i % 3], 0.0, double=True)
    return p


def gate_arch(pal, seed):
    """Stone portal arch: two carved posts, a lintel with a keystone and
    rune bands. The portal surface itself is a shader quad in game."""
    p = Prop(0.05, seed)
    r = p.rng
    st = stone(pal["ruin"], pal["ruin_light"], pal["moss"], 0.6, band=3.0, top=4.6)
    for sx in (-1, 1):
        p.add(Box(V(sx * 2.05, 0.25, 0), V(0.62, 0.25, 0.62), "root", round_r=0.06, k=0.03), st)
        p.add(Box(V(sx * 2.05, 2.4, 0), V(0.42, 2.0, 0.42), "root", round_r=0.08, k=0.03), st)
        for y in (1.2, 2.4, 3.6):
            glyph(p, V(sx * 2.05 - 0.18, y - 0.2, -0.43), V(1, 0, 0), UP, 0.36, pal["rune"],
                  [(0.5, 0.0, 0.5, 1.0), (0.15, 0.5, 0.85, 0.5)] if y != 2.4 else [(0.2, 0.0, 0.5, 1.0), (0.8, 0.0, 0.5, 1.0)])
    p.add(Box(V(0, 4.75, 0), V(2.9, 0.38, 0.55), "root", round_r=0.1, k=0.04), st)
    p.add(Box(V(0, 5.25, 0), V(2.5, 0.14, 0.45), "root", round_r=0.05, k=0.04), st)
    p.add(Box(V(0, 4.85, -0.05), V(0.45, 0.55, 0.62), "root", round_r=0.08, k=0.03), solid(pal["ruin_light"]))
    p.tris("glow", [V(-0.22, 4.6, -0.68), V(0, 5.15, -0.68), V(0.22, 4.6, -0.68)], [[0, 1, 2]], pal["rune"], 0.0, double=True)
    for i in range(5):  # chipped corners
        sx = 1 if i % 2 else -1
        p.cut(Ellipsoid(V(sx * 2.05 + r.choice([-0.42, 0.42]), r.uniform(0.9, 4.1), r.choice([-0.42, 0.42])), V(0.16, 0.24, 0.16), "root"), k=0.04)
    return p


def rift_pedestal(pal, seed):
    p = Prop(0.05, seed)
    st = stone(pal["ruin"], pal["ruin_light"], pal["moss"], 0.3, band=4.0, top=1.2)
    p.add(Cylinder(V(0, 0.15, 0), 1.85, 0.15, "root", round_r=0.05, k=0.04), st)
    p.add(Cylinder(V(0, 0.65, 0), 1.3, 0.35, "root", round_r=0.08, k=0.06), st)
    p.add(Cylinder(V(0, 0.98, 0), 1.42, 0.06, "root", round_r=0.03, k=0.03), st)
    for i in range(8):
        a = 2 * np.pi * i / 8
        d = V(np.cos(a), 0, np.sin(a))
        p.cut(RoundCone(d * 1.32 + V(0, 0.4, 0), d * 1.32 + V(0, 0.88, 0), 0.06, 0.06, "root"), k=0.02)
    ring(p, V(0, 0, 0), 1.76, 0.32, 0.05, pal["rift"], thick=0.01)
    ring(p, V(0, 0, 0), 1.31, 0.62, 0.05, pal["rift"], thick=0.01)
    return p


# ------------------------------------------------------------------ mesa / caldera

def strata(c0, c1, c2, top, cap, band=3.2, cap_amount=1.0):
    """Banded sedimentary rock: three alternating layers with a pale cap on
    up-facing surfaces (sand on the mesa, ash in the caldera)."""
    def f(v, n):
        y = v[:, 1] + np.sin(v[:, 0] * 0.9 + v[:, 2] * 0.7) * 0.12
        ph = (y * band) % 3.0
        col = mix(c0, c1, smoothstep(0.85, 1.05, ph))
        col = mix(col, c2, smoothstep(1.9, 2.1, ph))
        col = col * (0.9 + 0.1 * smoothstep(0.0, top, v[:, 1]))[:, None]
        return mix(col, cap, smoothstep(0.6, 0.82, n[:, 1]) * cap_amount), 0.0
    return f


def disc(p, center, radius, c, part="glow", segs=24, wobble=0.12, seed=0):
    r = np.random.default_rng(seed)
    w = r.uniform(-wobble, wobble, segs)
    verts = [center]
    for i in range(segs):
        a = 2 * np.pi * i / segs
        verts.append(center + V(np.cos(a), 0, np.sin(a)) * radius * (1 + w[i]))
    tris = [[0, 1 + (i + 1) % segs, 1 + i] for i in range(segs)]
    cols = [c] + [c * 0.75] * segs
    p.tris(part, verts, tris, cols, 0.0)


def hoodoo(pal, seed):
    """Wind-carved sandstone spire: a broad talus base tapering through
    weathered, necked layers to a hard dark cap rock."""
    p = Prop(0.06, seed)
    r = p.rng
    st = strata(mix(pal["rock_a"], pal["rock_b"], 0.35), pal["rock_b"], pal["rock_c"], 6.0, pal["sand"], band=1.7, cap_amount=0.5)
    pts = [V(0, -0.2, 0), V(0.12, 1.4, 0.06), V(-0.06, 2.8, -0.04), V(0.08, 4.0, 0.06)]
    radii = [1.55, 1.05, 0.82, 0.7]
    for i in range(3):
        p.add(RoundCone(pts[i], pts[i + 1], radii[i], radii[i + 1], "root", k=0.45), st)
    # weathering: alternate bulges and necks
    for i, (y, w) in enumerate(((0.7, 1.45), (1.9, 1.08), (3.15, 0.88))):
        p.add(Ellipsoid(V(r.uniform(-0.08, 0.08), y, r.uniform(-0.08, 0.08)), V(w, 0.38, w * 0.92), "root", rot=rot_y(r.uniform(0, 180)), k=0.3), st)
    cap = stone(pal["cap"], pal["cap"] * 1.25, pal["sand"], 0.6, band=5.0, top=4.5)
    p.add(Ellipsoid(V(0.06, 4.45, 0.0), V(1.15, 0.45, 1.0), "root", rot=rot_y(r.uniform(0, 180)), k=0.15), cap)
    for i in range(8):
        a = r.uniform(0, 2 * np.pi)
        p.facet(V(0, r.uniform(0.8, 4.3), 0), V(np.cos(a), r.uniform(-0.2, 0.35), np.sin(a)), r.uniform(0.75, 1.1), k=0.18)
    # talus: fallen blocks around the foot
    for i in range(5):
        a = r.uniform(0, 2 * np.pi)
        d = r.uniform(1.5, 2.1)
        p.add(Ellipsoid(V(np.cos(a) * d, 0.15, np.sin(a) * d), V(0.45, 0.3, 0.4) * r.uniform(0.7, 1.2), "root", rot=rot_y(r.uniform(0, 180)), k=0.2), st)
    return p


def mesa_cliff(pal, seed):
    """Banded red butte wall: stepped flat-topped tiers."""
    p = Prop(0.09, seed)
    r = p.rng
    st = strata(pal["rock_a"], pal["rock_b"], pal["rock_c"], 6.0, pal["sand"], band=1.6, cap_amount=0.9)
    for i in range(4):
        y = 0.7 + i * 1.35
        half = V(3.2 - i * 0.45 + r.uniform(-0.2, 0.2), 0.75, 1.8 - i * 0.18)
        p.add(Box(V(r.uniform(-0.3, 0.3), y, r.uniform(-0.25, 0.25)), half, "root", rot=rot_y(r.uniform(-10, 10)), round_r=0.3, k=0.22), st)
    for i in range(9):
        a = r.uniform(0, 2 * np.pi)
        p.facet(V(0, r.uniform(0.6, 5.0), 0), V(np.cos(a), r.uniform(-0.15, 0.2), np.sin(a)), r.uniform(1.3, 2.4), k=0.2)
    return p


def araucaria(pal, seed):
    """Monkey-puzzle style conifer: tall bare trunk, tufted umbrella crown."""
    p = Prop(0.07, seed)
    r = p.rng
    bk = bark(pal["bark"], pal["bark_light"])
    p.add(RoundCone(V(0, -0.2, 0), V(0.1, 5.4, 0.05), 0.34, 0.14, "root", k=0.1), bk)
    fol = foliage(pal["needle_dark"], pal["needle"], pal["leaf_tip"], 4.0, 6.6, sway=0.12)
    top = V(0.1, 5.4, 0.05)
    p.add(Ellipsoid(top + V(0, 0.55, 0), V(0.8, 0.5, 0.8), "root", k=0.3), fol)
    for i in range(9):
        a = 2 * np.pi * i / 9 + r.uniform(-0.2, 0.2)
        d = V(np.cos(a), 0, np.sin(a))
        L = r.uniform(1.4, 2.0)
        end = top + d * L + V(0, r.uniform(-0.35, 0.1), 0)
        p.add(RoundCone(top - V(0, 0.2, 0), end, 0.09, 0.05, "root", k=0.08), bk)
        p.add(Ellipsoid(end + V(0, 0.18, 0), V(0.75, 0.32, 0.75) * r.uniform(0.85, 1.15), "root", k=0.25), fol)
    return p


def dead_tree(pal, seed):
    """Charred snag: twisted trunk with bare forked branches."""
    p = Prop(0.045, seed)
    r = p.rng
    bk = bark(pal["bark"], pal["bark_light"], root_dark=0.5)

    def branch(a, d, length, rad, depth):
        b = a + norm(d) * length
        p.add(RoundCone(a, b, rad, rad * 0.62, "root", k=0.06), bk)
        if depth == 0:
            return
        for k in range(2):
            nd = norm(norm(d) + V(r.uniform(-0.8, 0.8), r.uniform(0.0, 0.6), r.uniform(-0.8, 0.8)))
            branch(b, nd, length * r.uniform(0.55, 0.75), rad * 0.62, depth - 1)
    pts = [V(0, -0.2, 0), V(0.15, 1.2, 0.05), V(-0.1, 2.3, 0.1), V(0.1, 3.0, -0.05)]
    for i in range(3):
        p.add(RoundCone(pts[i], pts[i + 1], [0.36, 0.26, 0.2, 0.15][i], [0.36, 0.26, 0.2, 0.15][i + 1], "root", k=0.1), bk)
    for a in np.linspace(0, 2 * np.pi, 5)[:-1] + r.uniform(0, 1):
        p.add(RoundCone(V(0, 0.5, 0), V(np.cos(a) * 0.7, -0.05, np.sin(a) * 0.7), 0.15, 0.05, "root", k=0.14), bk)
    branch(pts[2], V(0.8, 0.9, 0.1), 1.0, 0.13, 2)
    branch(pts[2] + V(0, 0.2, 0), V(-0.7, 1.0, 0.3), 0.9, 0.12, 2)
    branch(pts[3], V(0.1, 1.0, -0.4), 0.8, 0.11, 1)
    return p


def basalt_columns(pal, seed, n=9):
    """Cluster of hexagonal basalt columns of stepped heights."""
    p = Prop(0.045, seed)
    r = p.rng
    st = stone(pal["stone"], pal["stone_light"], pal["moss"], 1.0, band=5.0, top=0.8)
    for i in range(n):
        a = r.uniform(0, 2 * np.pi)
        rr = 0 if i == 0 else r.uniform(0.45, 1.25)
        c = V(np.cos(a) * rr, 0, np.sin(a) * rr)
        h = r.uniform(0.9, 2.8) * (1.15 - rr * 0.35)
        p.add(HexPrism(c + V(0, h / 2 - 0.2, 0), 0.3, h / 2 + 0.2, "root", yaw=r.uniform(0, 60), round_r=0.035, k=0.02), st)
    return p


def vent(pal, seed):
    """Fumarole: a cracked basalt cone around a glowing magma throat."""
    p = Prop(0.04, seed)
    r = p.rng
    st = stone(pal["stone"], pal["stone_light"], pal["moss"], 1.0, band=6.0, top=0.9)
    p.add(Cylinder(V(0, 0.15, 0), 1.25, 0.35, "root", round_r=0.3, k=0.1), st)
    p.add(RoundCone(V(0, 0.2, 0), V(0, 0.8, 0), 1.0, 0.55, "root", k=0.25), st)
    p.cut(RoundCone(V(0, 0.55, 0), V(0, 1.4, 0), 0.32, 0.5, "root"), k=0.12)
    for i in range(5):
        a = r.uniform(0, 2 * np.pi)
        p.add(Ellipsoid(V(np.cos(a) * 1.2, 0.15, np.sin(a) * 1.2), V(0.4, 0.28, 0.35) * r.uniform(0.7, 1.2), "root", k=0.15), st)
    disc(p, V(0, 0.62, 0), 0.4, pal["magma"], seed=seed)
    ring(p, V(0, 0, 0), 0.42, 0.62, 0.05, pal["magma"] * 0.9, thick=0.0)
    return p


# ------------------------------------------------------------------ palettes

BASIN = {
    "bark": hex_rgb("#6b4630"), "bark_light": hex_rgb("#93653f"),
    "leaf_dark": hex_rgb("#1f6a4a"), "leaf": hex_rgb("#4cb648"), "leaf_tip": hex_rgb("#c8ec5a"),
    "needle_dark": hex_rgb("#174f4a"), "needle": hex_rgb("#2f8f5c"),
    "frond_dark": hex_rgb("#1d6b3c"), "frond": hex_rgb("#7ccf3e"), "cone": hex_rgb("#e0892c"),
    "grass_dark": hex_rgb("#2f7d36"), "grass": hex_rgb("#9be05a"),
    "flowers": C("#ff7eb6", "#fff4d6", "#ffcf3a", "#b38cff"), "flower_center": hex_rgb("#ffb12b"),
    "stone": hex_rgb("#8b8676"), "stone_light": hex_rgb("#b9b19a"), "moss": hex_rgb("#5aa83c"),
    "rock_a": hex_rgb("#c2814f"), "rock_b": hex_rgb("#d9a46c"),
    "ruin": hex_rgb("#a7a089"), "ruin_light": hex_rgb("#cfc6a8"), "rune": hex_rgb("#7fe6ff"),
    "dirt": hex_rgb("#c79a62"), "dirt_dark": hex_rgb("#7d5634"), "bone": hex_rgb("#f3e6c4"),
    "rope": hex_rgb("#f2d48a"), "flag": hex_rgb("#ff5a3c"),
}

STATION = dict(BASIN, **{
    "hull": hex_rgb("#f1f0ea"), "hull_line": hex_rgb("#b9c2d6"), "trim": hex_rgb("#4a5876"),
    "roof": hex_rgb("#2f6fd0"), "roof_orange": hex_rgb("#f08a2a"), "window": hex_rgb("#7fe6ff"), "rift": hex_rgb("#c58cff"),
})

MESA = dict(BASIN, **{
    "bark": hex_rgb("#6a4a36"), "bark_light": hex_rgb("#a07854"),
    "leaf_dark": hex_rgb("#4f6a2e"), "leaf": hex_rgb("#93ab4a"), "leaf_tip": hex_rgb("#e3d27a"),
    "needle_dark": hex_rgb("#2f5a3a"), "needle": hex_rgb("#6f9a48"),
    "frond_dark": hex_rgb("#5a7030"), "frond": hex_rgb("#b4c25a"), "cone": hex_rgb("#d8682c"),
    "grass_dark": hex_rgb("#a8823a"), "grass": hex_rgb("#f0d278"),
    "flowers": C("#ff8a3a", "#ffe066", "#ff5a7a"), "flower_center": hex_rgb("#c2441e"),
    "stone": hex_rgb("#b8643c"), "stone_light": hex_rgb("#e09a62"), "moss": hex_rgb("#e8c48a"),
    "rock_a": hex_rgb("#b4542e"), "rock_b": hex_rgb("#d98a52"), "rock_c": hex_rgb("#eab884"),
    "sand": hex_rgb("#f2cf98"), "cap": hex_rgb("#8a4a32"),
    "ruin": hex_rgb("#d4a070"), "ruin_light": hex_rgb("#efcb98"), "rune": hex_rgb("#ffd24a"),
})

CALDERA = dict(BASIN, **{
    "bark": hex_rgb("#2a2224"), "bark_light": hex_rgb("#4e3e3a"),
    "leaf_dark": hex_rgb("#3a2a26"), "leaf": hex_rgb("#6a4a3a"), "leaf_tip": hex_rgb("#ff8a3a"),
    "needle_dark": hex_rgb("#26302e"), "needle": hex_rgb("#4a5a4a"),
    "frond_dark": hex_rgb("#5a2a1e"), "frond": hex_rgb("#c0582a"), "cone": hex_rgb("#ffb03a"),
    "grass_dark": hex_rgb("#3a2e2c"), "grass": hex_rgb("#d8642a"),
    "flowers": C("#ffb02e", "#ff6a2a", "#ffe07a"), "flower_center": hex_rgb("#fff0b0"),
    "stone": hex_rgb("#35302f"), "stone_light": hex_rgb("#55494a"), "moss": hex_rgb("#8e8580"),
    "rock_a": hex_rgb("#3a3234"), "rock_b": hex_rgb("#4e4244"),
    "ruin": hex_rgb("#4a3e3e"), "ruin_light": hex_rgb("#6e5a56"), "rune": hex_rgb("#ff8a2a"),
    "magma": hex_rgb("#ffb03a"),
})

PROPS = {
    "tree_broad_a": lambda: tree_broad(BASIN, 3),
    "tree_broad_b": lambda: tree_broad(BASIN, 11),
    "tree_conifer": lambda: tree_conifer(BASIN, 5),
    "cycad": lambda: cycad(BASIN, 7),
    "tree_fern": lambda: tree_fern(BASIN, 9),
    "fern": lambda: fern(BASIN, 13),
    "grass": lambda: grass(BASIN, 17),
    "grass_flowers": lambda: grass(BASIN, 19, flowers=3),
    "boulder_a": lambda: boulder(BASIN, 21),
    "boulder_b": lambda: boulder(BASIN, 23, size=0.6),
    "cliff_a": lambda: cliff(BASIN, 29),
    "cliff_b": lambda: cliff(BASIN, 31),
    "pillar": lambda: pillar(BASIN, 37),
    "standing_stone": lambda: standing_stone(BASIN, 41),
    "ruin_block": lambda: ruin_block(BASIN, 43),
    "crystal_cluster": lambda: crystal_cluster(BASIN, 47),
    "dig_site": lambda: dig_site(BASIN, 53),
    "station_lab": lambda: station_lab(STATION, 59),
    "station_hangar": lambda: station_lab(STATION, 61, roof="roof_orange"),
    "station_dome": lambda: station_dome(STATION, 67),
    "chamber_base": lambda: chamber_base(STATION, 71),
    "terminal": lambda: terminal(STATION, 73),
    "gate_arch": lambda: gate_arch(STATION, 79),
    "rift_pedestal": lambda: rift_pedestal(STATION, 83),
    # Shattered Mesa
    "mesa_tree_broad_a": lambda: araucaria(MESA, 101),
    "mesa_tree_broad_b": lambda: araucaria(MESA, 103),
    "mesa_tree_conifer": lambda: tree_conifer(MESA, 105),
    "mesa_cycad": lambda: cycad(MESA, 107),
    "mesa_tree_fern": lambda: cycad(MESA, 109),
    "mesa_fern": lambda: fern(MESA, 111),
    "mesa_grass": lambda: grass(MESA, 113),
    "mesa_grass_flowers": lambda: grass(MESA, 115, flowers=2),
    "mesa_boulder_a": lambda: boulder(MESA, 117),
    "mesa_boulder_b": lambda: boulder(MESA, 119, size=0.6),
    "mesa_cliff_a": lambda: mesa_cliff(MESA, 121),
    "mesa_cliff_b": lambda: mesa_cliff(MESA, 123),
    "mesa_pillar": lambda: pillar(MESA, 125),
    "mesa_standing_stone": lambda: standing_stone(MESA, 127),
    "mesa_ruin_block": lambda: ruin_block(MESA, 129),
    "mesa_hoodoo": lambda: hoodoo(MESA, 131),
    # Ember Caldera
    "caldera_tree_broad_a": lambda: dead_tree(CALDERA, 201),
    "caldera_tree_broad_b": lambda: dead_tree(CALDERA, 203),
    "caldera_tree_conifer": lambda: tree_conifer(CALDERA, 205),
    "caldera_cycad": lambda: cycad(CALDERA, 207),
    "caldera_tree_fern": lambda: tree_fern(CALDERA, 209),
    "caldera_fern": lambda: fern(CALDERA, 211),
    "caldera_grass": lambda: grass(CALDERA, 213),
    "caldera_grass_flowers": lambda: grass(CALDERA, 215, flowers=2),
    "caldera_boulder_a": lambda: boulder(CALDERA, 217),
    "caldera_boulder_b": lambda: boulder(CALDERA, 219, size=0.6),
    "caldera_cliff_a": lambda: cliff(CALDERA, 221),
    "caldera_cliff_b": lambda: cliff(CALDERA, 223),
    "caldera_pillar": lambda: pillar(CALDERA, 225),
    "caldera_standing_stone": lambda: standing_stone(CALDERA, 227),
    "caldera_ruin_block": lambda: ruin_block(CALDERA, 229),
    "caldera_basalt": lambda: basalt_columns(CALDERA, 231),
    "caldera_vent": lambda: vent(CALDERA, 233),
}


def main():
    os.makedirs(OUT, exist_ok=True)
    for name in sys.argv[1:] or list(PROPS):
        t = time.time()
        nv, nt = PROPS[name]().bake(os.path.join(OUT, name + ".glb"))
        print("%-16s %6d verts %6d tris  %.1fs" % (name, nv, nt, time.time() - t))


if __name__ == "__main__":
    np.seterr(all="ignore")
    main()
