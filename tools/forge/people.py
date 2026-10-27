#!/usr/bin/env python3
"""Primal Rift character forge.

Sculpts the player and every NPC in data/campaign.json as an anime-styled,
skinned character: large head with tall cel eyes, spiky clumped hair,
layered outfits and accessories. Each `look` names a style (outfit, hair
and accessories) plus its colours; output is assets/models/people/<id>.glb.
Same signed-distance pipeline and GLB writer as the creatures.

Coordinates: metres, +Y up, characters face -Z and stand on y = 0.
Bones (identity rest rotations): hips, spine, chest, neck, head, [pony],
upperarm/forearm/hand_L/R, thigh/shin/foot_L/R. _L is the character's left (-X).

Usage: python3 tools/forge/people.py [id ...]     (player id: "player")
"""
import json
import os
import sys
import time

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import mesher  # noqa: E402
from creature import Creature, _rgba, _top4, hex_rgb, mix, norm, smoothstep  # noqa: E402
from glb import GlbWriter  # noqa: E402
from plans import surface  # noqa: E402
from sdf import Box, Ellipsoid, RoundCone  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "models", "people")
V = lambda *a: np.array(a, float)

STYLES = {
    # hair, hat, outfit, extras
    "tamer": {"hair": "spiky", "hat": "cap", "outfit": "jacket", "backpack": True, "gloves": True},
    "scholar": {"hair": "neat", "hat": "", "outfit": "labcoat", "glasses": True},
    "mechanic": {"hair": "messy", "hat": "cap", "outfit": "overalls", "goggles": True, "gloves": True},
    "foreman": {"hair": "short", "hat": "hardhat", "outfit": "vest", "stripes": True, "gloves": True},
    "ranger": {"hair": "short", "hat": "brim", "outfit": "vest", "scarf": True},
    "elder": {"hair": "short", "hat": "brim", "outfit": "longcoat", "beard": True},
    "ponytail": {"hair": "ponytail", "hat": "", "outfit": "jacket", "gloves": True},
    "villain": {"hair": "swept", "hat": "", "outfit": "longcoat", "collar": True, "gloves": True},
}


def shade(rgb, f):
    return np.clip(np.asarray(rgb) * f, 0, 1)


def lighten(rgb, t):
    return mix(np.asarray(rgb), np.ones(3), t)


def palette(look):
    g = lambda k, d: hex_rgb(look.get(k) or d)
    coat = g("coat", "#3a6ea5")
    hat = g("hat", "") if look.get("hat") else shade(coat, 0.6)
    lum = float(coat @ [0.3, 0.59, 0.11])
    pal = {
        "skin": g("skin", "#e0b090"),
        "hair": g("hair", "#2a1a14"),
        "top": coat,
        "lining": shade(coat, 0.55),
        "shirt": hex_rgb("#f4f1ea") if lum < 0.75 else hex_rgb("#3d4a66"),
        "pants": hex_rgb("#33405e") if lum > 0.3 else hex_rgb("#5b4a3c"),
        "boots": hex_rgb("#5a3b28"),
        "sole": hex_rgb("#efe6d2"),
        "hat": hat,
        "accent": g("accent", "#d9a82a"),
        "metal": hex_rgb("#c9d3dc"),
        "dark": hex_rgb("#2a2430"),
        "glove": hex_rgb("#3a3440"),
        "mouth": hex_rgb("#7a3040"),
        "blush": hex_rgb("#ff8e8e"),
        "eyes": g("eyes", "#5a3a24"),
        "white": hex_rgb("#fbf7ee"),
    }
    pal["brow"] = shade(pal["hair"], 0.75)
    return pal


class Person(Creature):
    """A Creature whose surface colour comes from named materials plus paint
    rules, instead of the dinosaur skin painter."""

    def __init__(self, pal, h=0.0075):
        super().__init__(pal, h)
        self.rules = []   # (fn(ctx) -> mask, rgb)

    def paint(self, fn, rgb):
        self.rules.append((fn, np.asarray(rgb, float)))

    def ring(self, center, normal, radius, tube, bone, rgb, segs=28, sides=8, part="skin"):
        """Torus (glasses rims, goggles, hair ties). Built with correct
        winding directly, since _rigid's centroid fix would flip it."""
        c, n = np.asarray(center, float), norm(normal)
        a = V(1, 0, 0) if abs(n[0]) < 0.9 else V(0, 1, 0)
        u = norm(np.cross(a, n))
        w = np.cross(n, u)
        verts, nrm = [], []
        for i in range(segs):
            t = 2 * np.pi * i / segs
            d = u * np.cos(t) + w * np.sin(t)
            for j in range(sides):
                s = 2 * np.pi * j / sides
                nn = d * np.cos(s) + n * np.sin(s)
                verts.append(c + d * radius + nn * tube)
                nrm.append(nn)
        tris = []
        for i in range(segs):
            for j in range(sides):
                p0 = i * sides + j
                p1 = ((i + 1) % segs) * sides + j
                p2 = ((i + 1) % segs) * sides + (j + 1) % sides
                p3 = i * sides + (j + 1) % sides
                tris += [[p0, p2, p1], [p0, p3, p2]]
        verts, tris = np.array(verts), np.array(tris)
        fn = np.cross(verts[tris[:, 1]] - verts[tris[:, 0]], verts[tris[:, 2]] - verts[tris[:, 0]])
        if np.einsum("ij,ij->i", fn, np.array(nrm)[tris[:, 0]]).mean() < 0:
            tris = tris[:, [0, 2, 1]]
        self.rigid.append({"verts": verts, "tris": tris, "normals": np.array(nrm),
                           "colors": np.tile(np.asarray(rgb, float), (len(verts), 1)),
                           "bone": bone, "part": part, "emit": 0.0, "uvs": None})

    def bake(self, path):
        unions = [p for p in self.prims if p.kind != "cut"]
        verts, normals, tris = mesher.build_mesh(self.prims, self.h)
        M, P = len(verts), len(unions)
        D = np.empty((M, P))
        for i, pr in enumerate(unions):
            D[:, i] = pr.dist(verts)
        dmin = D.min(axis=1, keepdims=True)
        Wc = np.exp(-(D - dmin) / (self.h * 0.45))
        Wc /= Wc.sum(1, keepdims=True)
        col = np.zeros((M, 3))
        for i, pr in enumerate(unions):
            col += Wc[:, i:i + 1] * self.pal[pr.mat]
        names = {}
        for i, pr in enumerate(unions):
            nm = getattr(pr, "name", "")
            if nm:
                names.setdefault(nm, []).append(i)
        near = lambda nm: Wc[:, names[nm]].sum(1) if nm in names else np.zeros(M)
        mats = {}
        for i, pr in enumerate(unions):
            mats.setdefault(pr.mat, []).append(i)
        is_mat = lambda m: Wc[:, mats[m]].sum(1) if m in mats else np.zeros(M)
        ctx = {"v": verts, "n": normals, "near": near, "mat": is_mat}
        for fn, rgb in self.rules:
            col = mix(col, rgb, np.clip(fn(ctx), 0, 1))
        # soft contact shading where clothing layers meet (reads as folds)
        occl = smoothstep(self.h * 2.5, 0.0, np.sort(D, axis=1)[:, 1] - dmin[:, 0]) if P > 1 else 0
        col *= (1 - 0.12 * occl)[:, None]

        hw = np.clip(near("cranium") + near("face"), 0, 1)
        if hw.any():
            sph = verts - HEAD_C
            sph /= np.linalg.norm(sph, axis=1, keepdims=True)
            normals = normals + (sph - normals) * (0.65 * hw)[:, None]
            normals /= np.linalg.norm(normals, axis=1, keepdims=True)

        nb = len(self.bones)
        W = np.zeros((M, nb))
        for i, pr in enumerate(unions):
            sig = pr.sigma if pr.sigma else 0.02
            W[:, self.bone_index[pr.bone]] += np.exp(-np.clip(D[:, i] - dmin[:, 0], 0, None) / sig)
        joints, weights = _top4(W)
        parts = {"skin": {"v": [verts], "n": [normals], "c": [_rgba(col, np.zeros(M))], "j": [joints],
                          "w": [weights], "t": [tris], "uv": None}}
        for r in self.rigid:
            p = parts.setdefault(r["part"], {"v": [], "n": [], "c": [], "j": [], "w": [], "t": [], "uv": []})
            off = sum(len(x) for x in p["v"])
            n = len(r["verts"])
            p["v"].append(r["verts"])
            p["n"].append(r["normals"])
            p["c"].append(_rgba(r["colors"], np.full(n, r["emit"])))
            j = np.zeros((n, 4), np.uint16)
            j[:, 0] = self.bone_index[r["bone"]]
            w = np.zeros((n, 4), np.uint8)
            w[:, 0] = 255
            p["j"].append(j)
            p["w"].append(w)
            p["t"].append(r["tris"] + off)
            if p["uv"] is not None:
                p["uv"].append(r["uvs"] if r["uvs"] is not None else np.zeros((n, 2)))
        out = []
        for name, p in parts.items():
            out.append({"name": name, "positions": np.concatenate(p["v"]), "normals": np.concatenate(p["n"]),
                        "colors": np.concatenate(p["c"]), "joints": np.concatenate(p["j"]),
                        "weights": np.concatenate(p["w"]), "indices": np.concatenate(p["t"]),
                        "uvs": np.concatenate(p["uv"]) if p["uv"] else None})
        GlbWriter().write(path, [(b[0], b[1], b[2]) for b in self.bones], out)
        return {"verts": sum(len(o["positions"]) for o in out), "tris": sum(len(o["indices"]) for o in out)}


def named(prim, name):
    prim.name = name
    return prim


# ---------------------------------------------------------------- sculpt

HEAD_C = V(0, 1.535, 0.008)


def build(c, look):
    st = dict(STYLES[look.get("style", "tamer")])
    for k in ("glasses", "beard", "backpack", "gloves", "scarf"):
        if k in look:
            st[k] = look[k]
    pal = c.pal
    w = float(look.get("build", 1.0))      # shoulder / hip width
    ox = st["outfit"]

    # ---- skeleton
    c.bone("hips", None, V(0, 0.92, 0))
    c.bone("spine", "hips", V(0, 1.04, 0))
    c.bone("chest", "spine", V(0, 1.18, 0))
    c.bone("neck", "chest", V(0, 1.33, 0))
    c.bone("head", "neck", V(0, 1.41, 0))
    J = {}
    for side, sx in (("_L", -1), ("_R", 1)):
        J["sh" + side] = V(sx * 0.178 * w, 1.275, 0.0)
        J["el" + side] = V(sx * 0.222 * w, 1.03, 0.012)
        J["wr" + side] = V(sx * 0.248 * w, 0.80, -0.004)
        J["hip" + side] = V(sx * 0.086 * w, 0.90, 0.0)
        J["kn" + side] = V(sx * 0.09 * w, 0.49, -0.008)
        J["an" + side] = V(sx * 0.092 * w, 0.088, 0.012)
        c.bone("upperarm" + side, "chest", J["sh" + side])
        c.bone("forearm" + side, "upperarm" + side, J["el" + side])
        c.bone("hand" + side, "forearm" + side, J["wr" + side])
        c.bone("thigh" + side, "hips", J["hip" + side])
        c.bone("shin" + side, "thigh" + side, J["kn" + side])
        c.bone("foot" + side, "shin" + side, J["an" + side])

    long_sleeve = ox in ("labcoat", "longcoat") or st.get("outfit_sleeves") == "long" or ox == "vest"
    torso_mat = "shirt" if ox in ("vest", "overalls") else "top"

    # ---- torso (body layer)
    c.add(Ellipsoid(V(0, 0.905, 0.004), V(0.148 * w, 0.1, 0.094), "hips", mat="pants", k=0.05, sigma=0.03), "body")
    c.add(Ellipsoid(V(0, 1.02, 0.0), V(0.128 * w, 0.115, 0.084), "spine", mat=torso_mat, k=0.06, sigma=0.03), "body")
    c.add(named(Ellipsoid(V(0, 1.17, -0.004), V(0.158 * w, 0.15, 0.096), "chest", mat=torso_mat, k=0.06, sigma=0.03), "chest"), "body")
    c.add(RoundCone(J["sh_L"] + V(0.02, -0.005, 0), J["sh_R"] + V(-0.02, -0.005, 0), 0.058, 0.058, "chest", mat=torso_mat, k=0.05, sigma=0.03), "body")
    c.add(named(RoundCone(V(0, 1.27, 0.01), V(0, 1.43, 0.004), 0.047, 0.043, "neck", mat="skin", k=0.03, sigma=0.03), "neck"), "body")

    # ---- head: round cranium, soft cheeks, small pointed chin
    c.add(named(Ellipsoid(HEAD_C, V(0.121, 0.127, 0.128), "head", mat="skin", k=0.04, sigma=0.05), "cranium"), "head")
    c.add(named(Ellipsoid(V(0, 1.462, -0.024), V(0.096, 0.082, 0.098), "head", mat="skin", k=0.05, sigma=0.05), "face"), "head")
    c.add(named(RoundCone(V(0, 1.455, -0.035), V(0, 1.383, -0.067), 0.064, 0.021, "head", mat="skin", k=0.045, sigma=0.05), "face"), "head")
    for sx in (-1, 1):
        c.add(named(Ellipsoid(V(sx * 0.117, 1.475, 0.012), V(0.017, 0.032, 0.022), "head", mat="skin", k=0.012, sigma=0.05), "ear"), "head")
    nose_at = surface(c, V(0, 1.448, 0), V(0, 0, -1))
    c.add(Ellipsoid(nose_at + V(0, 0.002, 0.002), V(0.009, 0.014, 0.011), "head", mat="skin", k=0.008, sigma=0.05), "head")

    # ---- arms
    for side, sx in (("_L", -1), ("_R", 1)):
        sh, el, wr = J["sh" + side], J["el" + side], J["wr" + side]
        arm_mat = "top" if long_sleeve and ox != "vest" else ("shirt" if ox == "vest" else "skin")
        c.add(named(RoundCone(sh, el, 0.047, 0.039, "upperarm" + side, mat=arm_mat, k=0.03, sigma=0.03), "arm"), "limb")
        c.add(named(RoundCone(el, wr, 0.039, 0.031, "forearm" + side, mat=arm_mat if long_sleeve else "skin", k=0.025, sigma=0.03), "arm"), "limb")
        if not long_sleeve:
            # short sleeve: a looser tube over the top half of the upper arm
            c.add(RoundCone(sh + V(0, 0.01, 0), sh + (el - sh) * 0.52, 0.06, 0.053, "upperarm" + side, mat="top", k=0.012, sigma=0.03), "limb")
        else:
            cuff = el + (wr - el) * 0.8
            c.add(RoundCone(cuff, el + (wr - el) * 0.97, 0.039, 0.037, "forearm" + side,
                            mat="lining" if ox in ("labcoat", "longcoat") else arm_mat, k=0.01, sigma=0.03), "limb")
        hm = "glove" if st.get("gloves") else "skin"
        palm = wr + V(sx * 0.004, -0.058, -0.006)
        c.add(Ellipsoid(palm, V(0.022, 0.05, 0.04), "hand" + side, mat=hm, k=0.016, sigma=0.02), "limb")
        c.add(RoundCone(palm + V(0, -0.02, 0), palm + V(sx * -0.004, -0.07, -0.006), 0.026, 0.02, "hand" + side, mat="skin", k=0.014, sigma=0.02), "limb")
        c.add(RoundCone(palm + V(sx * -0.012, 0.012, -0.03), palm + V(sx * -0.014, -0.028, -0.048), 0.012, 0.01, "hand" + side, mat="skin", k=0.01, sigma=0.02), "limb")
        if st.get("gloves"):
            c.add(RoundCone(wr + V(0, 0.01, 0), wr + V(0, -0.03, 0), 0.036, 0.034, "hand" + side, mat="glove", k=0.01, sigma=0.02), "limb")

    # ---- legs and boots
    for side, sx in (("_L", -1), ("_R", 1)):
        hp, kn, an = J["hip" + side], J["kn" + side], J["an" + side]
        c.add(named(RoundCone(hp, kn, 0.078 * min(w, 1.1), 0.057, "thigh" + side, mat="pants", k=0.04, sigma=0.03), "leg"), "limb")
        c.add(named(RoundCone(kn, an + V(0, 0.04, 0), 0.056, 0.043, "shin" + side, mat="pants", k=0.03, sigma=0.03), "leg"), "limb")
        x = an[0]
        c.add(RoundCone(V(x, 0.16, 0.012), V(x, 0.07, 0.01), 0.05, 0.054, "foot" + side, mat="boots", k=0.012, sigma=0.02), "limb")
        c.add(RoundCone(V(x, 0.06, 0.03), V(x, 0.055, -0.1), 0.05, 0.047, "foot" + side, mat="boots", k=0.02, sigma=0.02), "limb")
        c.add(Box(V(x, 0.017, -0.03), V(0.055, 0.017, 0.105), "foot" + side, round_r=0.014, mat="sole", k=0.008, sigma=0.02), "limb")

    _outfit(c, st, w, J)
    _face(c, look, st)
    _hair(c, st, look)
    _hat(c, st)
    _extras(c, st, w, J)
    # cheek blush
    for sx in (-1, 1):
        p = V(sx * 0.063, 1.43, -0.098)
        c.paint(lambda ctx, p=p: 0.32 * smoothstep(0.026, 0.006, np.linalg.norm(ctx["v"] - p, axis=1)), pal["blush"])


def _outfit(c, st, w, J):
    pal = c.pal
    ox = st["outfit"]
    front = lambda v: smoothstep(0.0, -0.03, v[:, 2])
    # belt
    c.paint(lambda ctx: ctx["mat"]("pants") * smoothstep(0.012, 0.004, np.abs(ctx["v"][:, 1] - 0.975)), pal["dark"])
    c.paint(lambda ctx: smoothstep(0.016, 0.01, np.abs(ctx["v"][:, 1] - 0.975)) * smoothstep(0.022, 0.016, np.abs(ctx["v"][:, 0])) * front(ctx["v"]) * ctx["mat"]("pants"), pal["metal"])
    if ox in ("jacket", "vest", "labcoat", "longcoat"):
        # open front showing the shirt; lapel lines in the lining colour
        c.add(named(Ellipsoid(V(0, 1.16, -0.004), V(0.168 * w, 0.158, 0.106), "chest", mat="top", k=0.02, sigma=0.03), "coat"), "body")
        c.add(Ellipsoid(V(0, 1.02, 0.0), V(0.138 * w, 0.118, 0.093), "spine", mat="top", k=0.02, sigma=0.03), "body")
        hem = 0.93 if ox != "vest" else 0.96
        def opening(ctx, top_w=0.03, bot_w=0.075, hem=hem):
            v = ctx["v"]
            t = smoothstep(1.3, hem, v[:, 1])
            half = top_w + (bot_w - top_w) * t
            torso = np.clip(ctx["mat"]("top") + ctx["mat"]("shirt"), 0, 1) * smoothstep(1.32, 1.3, v[:, 1])
            return front(v) * smoothstep(half + 0.004, half - 0.004, np.abs(v[:, 0])) * smoothstep(hem - 0.01, hem + 0.01, v[:, 1]) * torso
        c.paint(opening, pal["shirt"] if ox != "vest" else pal["shirt"])
        c.paint(lambda ctx: np.clip(opening(ctx, 0.042, 0.087) - opening(ctx), 0, 1) * (ctx["v"][:, 1] > 1.06), pal["lining"])
        # collar
        cm = "top"
        for sx in (-1, 1):
            c.add(RoundCone(V(sx * 0.03, 1.315, -0.05), V(sx * 0.075, 1.305, 0.035), 0.022, 0.026, "chest", mat=cm, k=0.012, sigma=0.03,
                            squash=V(1, 1.3, 1), pivot=V(sx * 0.05, 1.31, 0)), "body")
        if ox == "vest":
            # pockets
            for sx in (-1, 1):
                pc = V(sx * 0.085 * w, 1.04, -0.11)
                c.paint(lambda ctx, pc=pc: smoothstep(0.004, 0.0, np.maximum(np.abs(ctx["v"][:, 0] - pc[0]) - 0.034, np.abs(ctx["v"][:, 1] - pc[1]) - 0.03)) * front(ctx["v"])
                        * (1 - smoothstep(0.0, 0.004, np.maximum(np.abs(ctx["v"][:, 0] - pc[0]) - 0.03, np.abs(ctx["v"][:, 1] - pc[1]) - 0.026))) * ctx["mat"]("top"), pal["lining"])
            if st.get("stripes"):
                for y in (1.02, 1.14):
                    c.paint(lambda ctx, y=y: ctx["mat"]("top") * smoothstep(0.009, 0.005, np.abs(ctx["v"][:, 1] - y)), lighten(pal["metal"], 0.4))
    if ox in ("labcoat", "longcoat"):
        L = 0.56 if ox == "labcoat" else 0.4
        for sx in (-1, 1):
            # two coat-tail panels (front split) hanging from the hips
            c.add(named(RoundCone(V(sx * 0.06 * w, 1.0, 0.0), V(sx * 0.095 * w, L, 0.012), 0.11 * w, 0.125 * w, "hips", mat="top", k=0.03, sigma=0.04,
                                  squash=V(0.85, 1, 0.97), pivot=V(sx * 0.08, 0.8, 0)), "tail"), "body")
        c.paint(lambda ctx: ctx["near"]("tail") * front(ctx["v"]) * smoothstep(0.016, 0.008, np.abs(ctx["v"][:, 0])), pal["lining"])
        c.paint(lambda ctx: ctx["near"]("tail") * smoothstep(L + 0.03, L + 0.018, ctx["v"][:, 1]), pal["lining"])
    if ox == "overalls":
        top = pal["top"]
        # overalls in the coat colour: legs, pelvis and a bib with straps
        c.pal["pants"] = top
        bib = lambda ctx: front(ctx["v"]) * smoothstep(0.075, 0.068, np.abs(ctx["v"][:, 0])) * smoothstep(1.2, 1.19, ctx["v"][:, 1])
        strap = lambda ctx: smoothstep(0.016, 0.01, np.abs(np.abs(ctx["v"][:, 0]) - 0.07 * w)) * smoothstep(1.17, 1.19, ctx["v"][:, 1]) * ctx["near"]("chest")
        c.paint(lambda ctx: np.maximum(bib(ctx), strap(ctx)) * smoothstep(0.95, 0.97, ctx["v"][:, 1]), top)
        c.paint(lambda ctx: smoothstep(0.03, 0.022, np.abs(ctx["v"][:, 1] - 1.12)) * smoothstep(0.035, 0.028, np.abs(ctx["v"][:, 0])) * front(ctx["v"]), shade(top, 0.75))
    # trouser hems over the boots
    c.paint(lambda ctx: ctx["mat"]("pants") * smoothstep(0.2, 0.185, ctx["v"][:, 1]), shade(pal["pants"], 0.78))


def _face(c, look, st):
    pal = c.pal
    # big tall cel eyes set low on the face
    for sx in (-1, 1):
        base = surface(c, V(sx * 0.047, 1.468, 0), V(sx * 0.14, 0.0, -1))
        ctr = base + V(sx * 0.0045, 0, 0.0105)
        gaze = norm(V(sx * 0.16, 0.02, -1))
        c.eye(ctr, 0.0245, gaze, "head", pal["eyes"])
        e = c.rigid[-1]
        # flatten into the face and stretch tall (UVs stay circular -> oval eye)
        up = V(0, 1, 0)
        rgt = norm(np.cross(up, gaze))
        rel = e["verts"] - ctr
        a, b, g = rel @ rgt, rel @ up, rel @ gaze
        e["verts"] = ctr + np.outer(a * 1.08, rgt) + np.outer(b * 1.38, up) + np.outer(g * 0.55, gaze)
        nrm = e["normals"]
        na, nb, ng = nrm @ rgt, nrm @ up, nrm @ gaze
        nn = np.outer(na / 1.08, rgt) + np.outer(nb / 1.38, up) + np.outer(ng / 0.55, gaze)
        e["normals"] = nn / np.linalg.norm(nn, axis=1, keepdims=True)
        # eyebrow: thin tapered stroke following the brow ridge
        b0 = surface(c, V(sx * 0.024, 1.525, 0), V(0, 0.05, -1)) + V(0, 0, -0.003)
        b1 = surface(c, V(sx * 0.078, 1.53, 0), V(sx * 0.3, 0.05, -1)) + V(0, -0.004, -0.002)
        c.horn(b0, b1, 0.0075, "head", pal["brow"], bend=V(0, 0.006, -0.006), flat=0.45, flat_axis=(0, 0, 1), segs=6, sides=6,
               profile=lambda t: 0.75 + 0.45 * np.sin(np.pi * min(t * 1.4, 1.0)) - 0.5 * t)
    # small smile
    m0 = surface(c, V(-0.021, 1.403, 0), V(-0.1, 0, -1))
    m1 = surface(c, V(0.021, 1.403, 0), V(0.1, 0, -1))
    c.horn(m0 + V(0, 0, -0.002), m1 + V(0, 0, -0.002), 0.0034, "head", pal["mouth"], bend=V(0, -0.006, -0.007), flat=0.6, flat_axis=(0, 0, 1),
           segs=6, sides=6, profile=lambda t: 0.55 + 0.45 * np.sin(np.pi * t))
    if st.get("beard"):
        hair = pal["hair"]
        c.add(Ellipsoid(V(0, 1.4, -0.06), V(0.075, 0.055, 0.055), "head", mat="hair", k=0.02, sigma=0.05), "head")
        c.add(RoundCone(V(0, 1.38, -0.075), V(0, 1.3, -0.07), 0.045, 0.012, "head", mat="hair", k=0.02, sigma=0.05), "head")
        for sx in (-1, 1):
            c.horn(V(sx * 0.006, 1.418, -0.118), V(sx * 0.05, 1.4, -0.098), 0.011, "head", hair, lighten(hair, 0.2), bend=V(0, 0.004, -0.008),
                   flat=0.5, flat_axis=(0, 0, 1), segs=5, sides=7)


def _clumps(c, rng, n, region, length, radius, flow, colour, jitter=0.25, flat=0.55):
    """Spiky anime hair: tapered, slightly curved clumps rooted on the scalp.
    `region(theta, phi)` -> bool selects scalp area; `flow(d)` bends the
    outward direction d (unit vector from the head centre)."""
    tip_col = lighten(colour, 0.22)
    placed = 0
    tries = 0
    while placed < n and tries < n * 40:
        tries += 1
        th = np.arccos(rng.uniform(-0.6, 1.0))       # polar angle from +Y
        ph = rng.uniform(-np.pi, np.pi)              # 0 = back (+Z)
        if not region(th, ph):
            continue
        d = V(np.sin(th) * np.sin(ph), np.cos(th), np.sin(th) * np.cos(ph))
        root = surface(c, HEAD_C, d) - d * 0.012
        L = length * rng.uniform(1 - jitter, 1 + jitter)
        dirn = norm(flow(d) + rng.normal(0, 0.12, 3))
        tip = root + dirn * L
        bend = d * L * 0.18
        c.horn(root, tip, radius * rng.uniform(0.85, 1.15), "head", colour, tip_col, bend=bend, flat=flat,
               flat_axis=tuple(d), segs=6, sides=9, profile=lambda t: (1 - t) ** 0.75)
        placed += 1


def _hair(c, st, look):
    pal = c.pal
    hair = pal["hair"]
    rng = np.random.default_rng(sum(map(ord, look.get("style", ""))) + 7)
    kind = st["hair"]
    hat = st.get("hat", "")
    # painted scalp under the clumps: hairline high on the forehead, low at the back
    def scalp(ctx):
        v = ctx["v"] - HEAD_C
        z = v[:, 2]
        line = -0.012 - 0.07 * smoothstep(-0.12, 0.03, z) - 0.05 * smoothstep(0.03, 0.12, z)
        line = line + 0.035 * smoothstep(0.05, 0.11, np.abs(v[:, 0])) * smoothstep(0.0, -0.1, z)
        m = smoothstep(line - 0.004, line + 0.004, v[:, 1]) * (ctx["near"]("cranium") + ctx["near"]("face") * 0.6)
        return m * (1 - ctx["near"]("ear"))
    c.paint(scalp, shade(hair, 0.9))
    # glossy anime highlight ring
    c.paint(lambda ctx: scalp(ctx) * 0.5 * smoothstep(0.012, 0.0, np.abs(ctx["v"][:, 1] - HEAD_C[1] - 0.075)) * smoothstep(0.0, 0.06, ctx["v"][:, 2] - HEAD_C[2] + 0.06), lighten(hair, 0.45))
    behind = lambda th, ph: abs(ph) < 2.2
    top = lambda th, ph: th < 1.25
    hat_ok = (lambda th, ph: th > (1.0 if hat == "cap" else 1.6)) if hat else (lambda th, ph: True)
    bangs = not hat
    if kind == "spiky":
        if hat:
            _clumps(c, rng, 30, lambda th, ph: th > 1.15 and th < 2.0 and abs(ph) < 2.3,
                    0.1, 0.04, lambda d: d * 0.75 + V(0, -0.25, 0.6), hair)
        else:
            _clumps(c, rng, 26, lambda th, ph: th < 1.5 and abs(ph) < 2.4,
                    0.11, 0.042, lambda d: d * 0.8 + V(0, 0.35, 0.55), hair)
            _clumps(c, rng, 16, lambda th, ph: th > 1.2 and abs(ph) < 1.8,
                    0.09, 0.04, lambda d: d * 0.6 + V(0, -0.5, 0.5), hair)
            _bangs(c, hair, 5, 0.085, spread=0.075)
    elif kind == "messy":
        _clumps(c, rng, 22, lambda th, ph: hat_ok(th, ph) and th < 1.6 and abs(ph) < 2.5,
                0.075, 0.04, lambda d: d + V(rng.uniform(-.4, .4), 0.1, 0.2), hair, jitter=0.4)
        if bangs:
            _bangs(c, hair, 4, 0.065, spread=0.07, skew=0.4)
    elif kind in ("short", "neat"):
        _clumps(c, rng, 18 if kind == "short" else 22, lambda th, ph: hat_ok(th, ph) and th < 1.75 and abs(ph) < 2.3,
                0.05, 0.042, lambda d: d * 0.35 + V(0, -0.55, 0.5), hair, flat=0.4)
        if bangs:
            _bangs(c, hair, 4 if kind == "neat" else 3, 0.055, spread=0.07, skew=0.9 if kind == "neat" else 0.2)
    elif kind == "ponytail":
        _clumps(c, rng, 20, lambda th, ph: th < 1.6 and abs(ph) < 2.3, 0.05, 0.042, lambda d: d * 0.3 + V(0, -0.2, 0.75), hair, flat=0.4)
        _bangs(c, hair, 5, 0.075, spread=0.08, skew=-0.3)
        for sx in (-1, 1):   # side locks framing the face
            c.horn(V(sx * 0.1, 1.53, -0.07), V(sx * 0.118, 1.36, -0.07), 0.026, "head", hair, lighten(hair, 0.22),
                   bend=V(sx * 0.02, 0, -0.01), flat=0.45, flat_axis=(1, 0, 0), segs=7, sides=9)
        c.bone("pony", "head", V(0, 1.575, 0.125))
        root = V(0, 1.575, 0.125)
        c.ring(root + V(0, -0.002, 0.012), V(0, 0.4, 1), 0.022, 0.009, "pony", pal["accent"])
        for i, (dx, dz, L) in enumerate(((0, 0, 0.3), (-0.025, 0.012, 0.26), (0.025, 0.01, 0.27), (0, 0.03, 0.22))):
            c.horn(root + V(dx * 0.4, 0, 0.01), root + V(dx, -L, 0.11 + dz), 0.04 - i * 0.004, "pony", hair, lighten(hair, 0.25),
                   bend=V(0, 0.06, 0.07), flat=0.65, flat_axis=(1, 0, 0), segs=8, sides=10, profile=lambda t: (1 - t) ** 0.6 * (0.7 + 0.3 * np.sin(np.pi * min(t * 2, 1))))
    elif kind == "swept":
        _clumps(c, rng, 26, lambda th, ph: th < 1.7 and abs(ph) < 2.6, 0.17, 0.045, lambda d: d * 0.3 + V(0, -0.45, 0.85), hair, flat=0.45, jitter=0.3)
        _bangs(c, hair, 3, 0.12, spread=0.055, skew=1.4)


def _bangs(c, hair, n, length, spread=0.07, skew=0.0):
    """Clumps over the forehead, falling forward and down."""
    for i in range(n):
        t = (i / max(n - 1, 1)) * 2 - 1
        x = t * spread + skew * 0.02
        root = surface(c, HEAD_C, V(x * 4.0, 0.75, -0.6)) + V(0, 0.004, 0.012)
        tip = root + V(x * 0.35 + skew * 0.03, -length, -0.035)
        c.horn(root, tip, 0.032, "head", hair, lighten(hair, 0.2), bend=V(0, 0.01, -0.03), flat=0.45, flat_axis=(0, 0, 1),
               segs=7, sides=9, profile=lambda t: (1 - t) ** 0.8)


def _hat(c, st):
    pal = c.pal
    hat = st.get("hat", "")
    if hat == "cap":
        c.add(Ellipsoid(HEAD_C + V(0, 0.035, 0.0), V(0.13, 0.11, 0.138), "head", mat="hat", k=0.008, sigma=0.05), "head")
        c.add(Ellipsoid(HEAD_C + V(0, 0.022, -0.15), V(0.105, 0.012, 0.075), "head", mat="hat", k=0.01, sigma=0.05,
                        squash=V(1, 1, 1), pivot=HEAD_C), "head")
        c.add(Ellipsoid(HEAD_C + V(0, 0.14, 0.0), V(0.016, 0.01, 0.016), "head", mat="accent", k=0.004, sigma=0.05), "head")
        c.paint(lambda ctx: ctx["mat"]("hat") * smoothstep(0.03, 0.022, np.abs(ctx["v"][:, 0])) * smoothstep(-0.05, -0.1, ctx["v"][:, 2] - HEAD_C[2])
                * (ctx["v"][:, 1] > HEAD_C[1] + 0.05), pal["accent"])
    elif hat == "hardhat":
        c.add(Ellipsoid(HEAD_C + V(0, 0.04, 0.0), V(0.138, 0.115, 0.146), "head", mat="hat", k=0.008, sigma=0.05), "head")
        c.add(Ellipsoid(HEAD_C + V(0, 0.03, -0.01), V(0.16, 0.019, 0.18), "head", mat="hat", k=0.01, sigma=0.05), "head")
        c.add(RoundCone(HEAD_C + V(0, 0.15, -0.12), HEAD_C + V(0, 0.15, 0.11), 0.016, 0.016, "head", mat="hat", k=0.02, sigma=0.05), "head")
    elif hat == "brim":
        c.add(RoundCone(HEAD_C + V(0, 0.02, 0.0), HEAD_C + V(0, 0.12, 0.0), 0.128, 0.11, "head", mat="hat", k=0.01, sigma=0.05,
                        squash=V(1, 1, 1.08), pivot=HEAD_C), "head")
        c.add(Ellipsoid(HEAD_C + V(0, 0.035, 0.0), V(0.24, 0.011, 0.25), "head", mat="hat", k=0.012, sigma=0.05), "head")
        c.paint(lambda ctx: ctx["mat"]("hat") * smoothstep(0.012, 0.007, np.abs(ctx["v"][:, 1] - HEAD_C[1] - 0.06)) * (np.linalg.norm((ctx["v"] - HEAD_C)[:, [0, 2]], axis=1) < 0.16), pal["accent"])


def _extras(c, st, w, J):
    pal = c.pal
    if st.get("backpack"):
        c.add(Box(V(0, 1.12, 0.15), V(0.12 * w, 0.14, 0.06), "chest", round_r=0.045, mat="accent", k=0.02, sigma=0.03), "body")
        c.add(Box(V(0, 1.02, 0.2), V(0.09 * w, 0.05, 0.035), "chest", round_r=0.025, mat="accent", k=0.01, sigma=0.03), "body")
        c.paint(lambda ctx: smoothstep(0.01, 0.006, np.abs(ctx["v"][:, 1] - 1.2)) * (ctx["v"][:, 2] > 0.17), shade(pal["accent"], 0.6))
        for sx in (-1, 1):
            c.paint(lambda ctx, sx=sx: smoothstep(0.016, 0.01, np.abs(ctx["v"][:, 0] - sx * 0.085 * w)) * smoothstep(0.0, -0.03, ctx["v"][:, 2])
                    * smoothstep(1.02, 1.05, ctx["v"][:, 1]) * ctx["near"]("coat" if st["outfit"] != "vest" else "chest"), shade(pal["accent"], 0.7))
    if st.get("glasses"):
        for sx in (-1, 1):
            ctr = surface(c, V(sx * 0.047, 1.468, 0), V(sx * 0.14, 0, -1)) + V(0, 0, -0.012)
            c.ring(ctr, V(sx * 0.12, 0, -1), 0.032, 0.0035, "head", pal["dark"])
        c.horn(V(-0.014, 1.472, -0.134), V(0.014, 1.472, -0.134), 0.0035, "head", pal["dark"], bend=V(0, 0.006, 0), segs=4, sides=5, profile=lambda t: 1.0)
    if st.get("goggles"):
        for sx in (-1, 1):
            ctr = HEAD_C + V(sx * 0.045, 0.06, -0.115)
            c.ring(ctr, V(sx * 0.2, 0.5, -1), 0.026, 0.009, "head", pal["metal"])
            c.add(Ellipsoid(ctr + V(0, -0.002, 0.002), V(0.024, 0.024, 0.012), "head", mat="dark", k=0.004, sigma=0.05), "head")
    if st.get("scarf"):
        c.add(RoundCone(V(0, 1.31, 0.0), V(0, 1.29, 0.0), 0.075, 0.08, "chest", mat="accent", k=0.02, sigma=0.03), "body")
        c.add(RoundCone(V(0.03, 1.28, -0.07), V(0.05, 1.18, -0.1), 0.028, 0.02, "chest", mat="accent", k=0.01, sigma=0.03), "body")
    if st.get("collar"):
        c.add(RoundCone(V(0, 1.27, 0.03), V(0, 1.42, 0.06), 0.1, 0.11, "chest", mat="top", k=0.01, sigma=0.03, squash=V(1, 1, 0.8), pivot=V(0, 1.33, 0.04)), "body")
        c.add(named(Ellipsoid(V(0, 1.27, 0.03), V(0.09, 0.2, 0.08), "chest", mat="lining", k=0.0, sigma=0.03), "collar_in"), "body")
        for sx in (-1, 1):
            c.add(Ellipsoid(J["sh" + ("_L" if sx < 0 else "_R")] + V(sx * 0.01, 0.03, 0), V(0.075, 0.035, 0.07), "chest", mat="top", k=0.015, sigma=0.03), "body")


def load_looks():
    with open(os.path.join(ROOT, "data", "campaign.json")) as f:
        camp = json.load(f)
    looks = {"player": camp["start"]["player_look"]}
    for r in camp["regions"].values():
        for n in r.get("npcs", []):
            if "look" in n:
                looks[n["id"]] = n["look"]
    return looks


def forge(pid, look):
    c = Person(palette(look))
    build(c, look)
    os.makedirs(OUT, exist_ok=True)
    return c.bake(os.path.join(OUT, pid + ".glb"))


def main():
    looks = load_looks()
    for pid in sys.argv[1:] or list(looks):
        t = time.time()
        st = forge(pid, looks[pid])
        print("%-8s %6d verts %6d tris  %.1fs" % (pid, st["verts"], st["tris"], time.time() - t))


if __name__ == "__main__":
    np.seterr(all="ignore")
    main()
