"""Creature assembly: skeleton, sculpt primitives, rigid parts (horns, claws,
teeth, eyes), vertex painting and skin weights, baked to a skinned GLB."""
import numpy as np

import mesher
from glb import GlbWriter
from sdf import Cut


def hex_rgb(s):
    s = s.lstrip("#")
    return np.array([int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def norm(v):
    v = np.asarray(v, float)
    return v / max(np.linalg.norm(v), 1e-9)


def mix(a, b, t):
    t = np.asarray(t)[..., None] if np.ndim(t) else t
    return a * (1 - t) + b * t


JAW_SCULPT = 0.3  # radians the jaw is held open while the head is meshed


class JawWarp:
    """Maps space with the jaw turned open by `angle` back to the closed pose.

    The mouth is a slit about one voxel high, so meshing the closed head joins
    the lips with thin triangles that stretch into sheets when the jaw opens.
    Meshed through this warp, the lips are far enough apart to be separate
    surfaces; the vertices are then mapped back, so the stored model is the
    same closed shape. Above the mouth line nothing moves, below it (in front
    of the hinge) points turn with the jaw, and the wedge between the two maps
    onto the mouth line inside the slit, so it stays empty.
    """

    def __init__(self, mouth, pivot, angle, head_prims):
        self.piv = np.asarray(pivot, float)
        self.n = mouth["n"]
        self.along = mouth["along"]
        self.delta = float((mouth["p"] - self.piv) @ self.n)  # mouth line height at the pivot
        self.hinge = mouth["hinge"]
        self.fwd = mouth["fwd"]
        self.angle = angle
        # Everything below the mouth line out to the snout tip turns fully
        # (an upper snout that hangs below the line is part of the lower lip);
        # the turn fades out beyond the head.
        reach = 0.0
        for pr in head_prims:
            lo, hi = pr.bounds()
            corners = np.array([[x, y, z] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]) - self.piv
            u = corners @ self.along
            if (u > 0).any():
                reach = max(reach, float(np.hypot(u, corners @ self.n)[u > 0].max()))
        self.full = reach + 0.02
        self.fade = reach * 1.5 + 0.05

    def bounds(self):
        return self.piv - self.fade, self.piv + self.fade

    def __call__(self, p):
        """Returns the closed-pose points and how far (0..1) each turns with the jaw."""
        rel = p - self.piv
        u, w = rel @ self.along, rel @ self.n
        r = np.hypot(u, w)
        line = np.arcsin(np.clip(self.delta / np.maximum(r, 1e-6), -1, 1))
        t = np.clip((line - np.arctan2(w, u)) / self.angle, 0, 1)
        front = smoothstep(-0.03, 0.05, (p - self.hinge) @ self.fwd)
        a = t * front * smoothstep(self.fade, self.full, r)
        phi = self.angle * a
        c, s = np.cos(phi), np.sin(phi)
        q = p.copy()
        q[:, 1] = self.piv[1] + rel[:, 1] * c - rel[:, 2] * s
        q[:, 2] = self.piv[2] + rel[:, 1] * s + rel[:, 2] * c
        return q, a


class Creature:
    def __init__(self, palette, h=0.022):
        self.h = h
        self.bones = []
        self.bone_index = {}
        self.prims = []
        self.rigid = []      # dicts: verts, normals, tris, colors, bone, part
        self.spine = []      # (point) list from snout tip to tail tip
        self.mouth = None    # dict(hinge, plane_n, plane_p)
        self.pal = palette
        self.pattern = {}
        self.meta = {}

    # ------------------------------------------------------------ skeleton
    def bone(self, name, parent, pos):
        self.bone_index[name] = len(self.bones)
        self.bones.append((name, self.bone_index[parent] if parent else -1, np.asarray(pos, float)))
        return name

    def pos(self, name):
        return self.bones[self.bone_index[name]][2]

    def add(self, prim, tag="body"):
        prim.tag = prim.tag or tag
        self.prims.append(prim)
        return prim

    # ------------------------------------------------------------ rigid parts
    def horn(self, base, tip, r, bone, col0, col1=None, bend=(0, 0, 0), flat=1.0, flat_axis=(1, 0, 0),
             segs=7, sides=10, profile=None, part="skin", emit=0.0):
        """Tapered, optionally curved and flattened cone. Used for horns, claws,
        teeth, spikes and plates. `flat` < 1 squashes the cross-section along
        `flat_axis` (projected perpendicular to the cone axis)."""
        base = np.asarray(base, float)
        tip = np.asarray(tip, float)
        bend = np.asarray(bend, float)
        col0 = np.asarray(col0, float)
        col1 = col0 if col1 is None else np.asarray(col1, float)
        rings = []
        cols = []
        ts = np.linspace(0, 1, segs + 1)
        pts = [(1 - t) ** 2 * base + 2 * t * (1 - t) * ((base + tip) * 0.5 + bend) + t * t * tip for t in ts]
        for i, t in enumerate(ts):
            if i < segs:
                axis = norm(pts[i + 1] - pts[i])
            fa = np.asarray(flat_axis, float)
            u = norm(fa - axis * (fa @ axis)) if abs(fa @ axis) < 0.99 else norm(np.cross(axis, [0, 1, 0.01]))
            v = np.cross(axis, u)
            rr = r * (profile(t) if profile else (1 - t) ** 0.9)
            ring = []
            for s in range(sides):
                a = 2 * np.pi * s / sides
                ring.append(pts[i] + u * np.cos(a) * rr * flat + v * np.sin(a) * rr)
            rings.append(ring)
            cols.append(mix(col0, col1, t ** 1.4))
        verts = []
        colors = []
        for i, ring in enumerate(rings):
            for p in ring:
                verts.append(p)
                colors.append(cols[i])
        tip_i = len(verts)
        verts.append(pts[-1] + norm(pts[-1] - pts[-2]) * r * 0.02)
        colors.append(cols[-1])
        base_i = len(verts)
        verts.append(pts[0] - norm(pts[1] - pts[0]) * r * 0.3)
        colors.append(cols[0])
        tris = []
        for i in range(segs):
            for s in range(sides):
                a = i * sides + s
                b = i * sides + (s + 1) % sides
                c = (i + 1) * sides + s
                d = (i + 1) * sides + (s + 1) % sides
                tris += [[a, b, d], [a, d, c]]
        last = segs * sides
        for s in range(sides):
            tris.append([last + s, last + (s + 1) % sides, tip_i])
            tris.append([base_i, (s + 1) % sides, s])
        self._rigid(np.array(verts), np.array(tris), np.array(colors), bone, part, emit)

    def eye(self, center, radius, gaze, bone, iris, up=(0, 1, 0)):
        c = np.asarray(center, float)
        g = norm(gaze)
        right = norm(np.cross(np.asarray(up, float), g))
        upv = np.cross(g, right)
        lat, lon = 12, 18
        verts, uvs, tris = [], [], []
        for i in range(lat + 1):
            th = np.pi * i / lat
            for j in range(lon):
                ph = 2 * np.pi * j / lon
                d = g * np.cos(th) + (right * np.cos(ph) + upv * np.sin(ph)) * np.sin(th)
                verts.append(c + d * radius)
                if d @ g > -0.05:
                    uvs.append([d @ right, d @ upv])
                else:
                    uvs.append([2.0, 2.0])
        for i in range(lat):
            for j in range(lon):
                a = i * lon + j
                b = i * lon + (j + 1) % lon
                cc = (i + 1) * lon + j
                dd = (i + 1) * lon + (j + 1) % lon
                tris += [[a, cc, dd], [a, dd, b]]
        verts = np.array(verts)
        colors = np.tile(np.asarray(iris, float), (len(verts), 1))
        self._rigid(verts, np.array(tris), colors, bone, "eye", 0.0, uvs=np.array(uvs))

    def _rigid(self, verts, tris, colors, bone, part, emit, uvs=None):
        normals = np.zeros_like(verts)
        a, b, c = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
        fn = np.cross(b - a, c - a)
        # make winding outward relative to the part's centroid
        cen = verts.mean(0)
        fc = (a + b + c) / 3
        bad = np.einsum("ij,ij->i", fn, fc - cen) < 0
        tris = tris.copy()
        tris[bad] = tris[bad][:, [0, 2, 1]]
        a, b, c = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
        fn = np.cross(b - a, c - a)
        for k in range(3):
            np.add.at(normals, tris[:, k], fn)
        normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
        self.rigid.append({"verts": verts, "tris": tris, "normals": normals, "colors": colors,
                           "bone": bone, "part": part, "emit": emit, "uvs": uvs})

    # ------------------------------------------------------------ bake
    def _spine_coords(self, v):
        """Arc length along the spine and dorsal-ness (-1 belly .. 1 back)."""
        sp = np.asarray(self.spine, float)
        best_d = np.full(len(v), 1e9)
        s_out = np.zeros(len(v))
        dors = np.zeros(len(v))
        side = np.zeros(len(v))
        acc = 0.0
        for i in range(len(sp) - 1):
            a, b = sp[i], sp[i + 1]
            ab = b - a
            L = np.linalg.norm(ab)
            t = np.clip(((v - a) @ ab) / (L * L), 0, 1)
            q = a + t[:, None] * ab
            off = v - q
            d = np.linalg.norm(off, axis=1)
            tan = ab / L
            up = np.array([0, 1.0, 0]) - tan * tan[1]
            up = norm(up) if np.linalg.norm(up) > 1e-3 else np.array([0, 0, 1.0])
            rt = np.cross(tan, up)
            sel = d < best_d
            best_d[sel] = d[sel]
            s_out[sel] = acc + t[sel] * L
            on = off[sel] / np.maximum(d[sel, None], 1e-9)
            dors[sel] = on @ up
            side[sel] = on @ rt
            acc += L
        return s_out, dors, side, best_d

    def bake(self, path):
        if self.mouth:
            # Carve the mouth last, so chin and beak shapes added after it
            # cannot fill the slit back in and fuse the jaws.
            self.prims = [p for p in self.prims if p is not self.mouth["slit"]] + [self.mouth["slit"]]
        unions = [p for p in self.prims if p.kind != "cut"]
        cuts = [p for p in self.prims if p.kind == "cut"]
        warp = None
        if self.mouth:
            head_prims = [p for p in unions if p.bone in (self.mouth["head"], self.mouth["jaw"])]
            warp = JawWarp(self.mouth, self.pos(self.mouth["jaw"]), JAW_SCULPT, head_prims)
        if warp is None:
            verts, normals, tris = mesher.build_mesh(self.prims, self.h)
        else:
            verts, normals, tris, warped = mesher.build_mesh(self.prims, self.h, warp=warp)
        M = len(verts)
        P = len(unions)
        D = np.empty((M, P))
        for i, pr in enumerate(unions):
            D[:, i] = pr.dist(verts)
        dmin = D.min(axis=1, keepdims=True)

        pal = self.pal
        # --- colour: soft winner-takes-all between primitives
        sig_c = self.h * 0.5
        Wc = np.exp(-(D - dmin) / sig_c)
        Wc /= Wc.sum(1, keepdims=True)
        s, dors, side, _ = self._spine_coords(verts)
        painted = self._paint_skin(verts, normals, s, dors, side)
        col = np.zeros((M, 3))
        emit = np.zeros(M)
        for i, pr in enumerate(unions):
            w = Wc[:, i]
            if pr.mat == "skin":
                c = painted["color"] if pr.tag in ("body", "neck", "tail", "head") else painted["limb"]
                e = painted["emit"] if pr.tag in ("body", "neck", "tail", "head") else 0.0
            else:
                c = self._mat_color(pr.mat, verts, pr)
                e = 1.0 if pr.mat == "glow" else 0.0
            col += w[:, None] * c
            emit += w * e
        for cu in cuts:
            dc = np.abs(cu.shape.dist(verts))
            m = smoothstep(self.h * 0.9, self.h * 0.3, dc)
            col = mix(col, pal["mouth"], m)

        # --- bone weights
        nb = len(self.bones)
        W = np.zeros((M, nb))
        for i, pr in enumerate(unions):
            sig = pr.sigma if pr.sigma else 0.035
            w = np.exp(-np.clip(D[:, i] - dmin[:, 0], 0, None) / sig)
            W[:, self.bone_index[pr.bone]] += w
        if self.mouth:
            m = self.mouth
            hb, jb = self.bone_index[m["head"]], self.bone_index[m["jaw"]]
            # The jaw takes its share of every trunk bone, so neck or spine
            # weight on a long lower jaw's underside cannot hold it back.
            # Limbs, eyes and other parts keep theirs.
            chain = [i for i, b in enumerate(self.bones)
                     if b[0] in ("root", "hips", "spine", m["head"], m["jaw"]) or b[0].startswith(("neck", "tail"))]
            W[:, hb] += W[:, jb]
            W[:, jb] = 0
            jw = warp(warped)[1]  # opening the jaw by JAW_SCULPT restores the meshed shape
            tot = W[:, chain].sum(1)
            W[:, chain] *= (1 - jw)[:, None]
            W[:, jb] = tot * jw
        joints, weights = _top4(W)
        parts = {"skin": {"v": [verts], "n": [normals], "c": [_rgba(col, emit)], "j": [joints], "w": [weights], "t": [tris], "uv": None}}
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
            out.append({
                "name": name,
                "positions": np.concatenate(p["v"]),
                "normals": np.concatenate(p["n"]),
                "colors": np.concatenate(p["c"]),
                "joints": np.concatenate(p["j"]),
                "weights": np.concatenate(p["w"]),
                "indices": np.concatenate(p["t"]),
                "uvs": np.concatenate(p["uv"]) if p["uv"] else None,
            })
        GlbWriter().write(path, [(b[0], b[1], b[2]) for b in self.bones], out)
        return {"verts": sum(len(o["positions"]) for o in out), "tris": sum(len(o["indices"]) for o in out)}

    # ------------------------------------------------------------ painting
    def _mat_color(self, mat, v, pr):
        pal = self.pal
        if mat == "accent":
            return np.tile(pal["accent"], (len(v), 1))
        if mat == "accent2":
            return np.tile(pal.get("accent2", pal["accent"]), (len(v), 1))
        if mat == "second":
            return np.tile(pal["belly"], (len(v), 1))
        if mat == "horn":
            return np.tile(pal["horn"], (len(v), 1))
        if mat == "dark":
            return np.tile(pal["claw"], (len(v), 1))
        if mat == "glow":
            return np.tile(pal["glow"], (len(v), 1))
        if mat == "sail":
            # dorsal sail: body colour at the base fading to the sail colour,
            # with dark radiating spines
            t = np.clip((v[:, 1] - pr.c[1]) / pr.r[1], 0, 1)
            col = mix(pal["primary"], pal.get("sail", pal["accent"]), smoothstep(0.05, 0.8, t))
            ph = (v[:, 2] - pr.c[2]) / 0.15
            rib = smoothstep(0.12, 0.04, np.abs(ph - np.round(ph))) * smoothstep(0.02, 0.25, t)
            col = mix(col, pal["accent"] * 0.6, rib * 0.75)
            return mix(col, pal.get("spike_tip", pal["horn"]), smoothstep(0.93, 0.99, t) * 0.7)
        if mat == "frill":
            # display frill: radial gradient, a pale rim and two eyespots
            q = (v - pr.c) @ pr.R
            x, y = q[:, 0] / pr.r[0], q[:, 1] / pr.r[1]
            t = np.sqrt(x * x + y * y)
            col = mix(pal["primary"], pal.get("frill", pal.get("accent2", pal["accent"])), smoothstep(0.3, 0.8, t))
            col = mix(col, pal["belly"], smoothstep(0.86, 0.92, t))
            for sx in (-1, 1):
                d = np.sqrt((x - sx * 0.42) ** 2 + (y - 0.28) ** 2)
                col = mix(col, pal["accent"], smoothstep(0.2, 0.17, d))
                col = mix(col, pal["belly"], smoothstep(0.09, 0.07, d))
            return col
        if mat == "membrane":
            # wing membrane: body colour along the arm bone fading to the
            # membrane colour, with a darker trailing edge
            anchor = getattr(pr, "anchor", pr.c)
            dz = np.abs((v - anchor) @ pr.R[:, 2])
            t = np.clip(dz / (pr.r[2] * 1.65), 0, 1)
            col = mix(pal["primary"], pal.get("membrane", pal["belly"]), smoothstep(0.08, 0.55, t))
            return mix(col, pal["accent"] * 0.8 + pal["primary"] * 0.2, smoothstep(0.86, 0.96, t) * 0.8)
        if mat == "crest":
            q = (v - pr.c) @ pr.R
            t = np.clip(np.sqrt((q[:, 1] / pr.r[1]) ** 2 + (q[:, 2] / pr.r[2]) ** 2), 0, 1)
            return mix(pal["accent"], pal.get("accent2", pal["horn"]), smoothstep(0.55, 0.95, t))
        if mat == "dome":
            t = np.clip((v[:, 1] - pr.c[1]) / pr.r[1], -1, 1)
            col = mix(pal["primary"], pal["belly"], smoothstep(-0.3, 0.45, t))
            ring = smoothstep(0.75, 0.95, np.sin(t * 22.0))
            return mix(col, col * 0.82, ring * smoothstep(0.0, 0.3, t))
        if mat == "gradient":
            # fades from primary at the base to accent at the far end of the primitive
            a = getattr(pr, "a", None)
            b = getattr(pr, "b", None)
            if a is None:
                return np.tile(pal["accent"], (len(v), 1))
            ab = b - a
            t = np.clip(((v - a) @ ab) / (ab @ ab), 0, 1)
            return mix(pal["primary"], pal["accent"], smoothstep(0.2, 0.75, t))
        return np.tile(pal["primary"], (len(v), 1))

    def _paint_skin(self, v, n, s, dors, side):
        pal = self.pal
        pat = self.pattern
        prim = pal["primary"]
        top = prim * 0.82
        col = mix(prim, top, smoothstep(0.35, 0.95, dors))
        belly_line = pat.get("belly_line", -0.3)
        bm = smoothstep(belly_line + 0.06, belly_line - 0.06, dors)
        col = mix(col, pal["belly"], bm)
        emit = np.zeros(len(v))
        kind = pat.get("type", "none")
        pc = pal.get("pattern", pal["accent"])
        mask = np.zeros(len(v))
        dorsal = smoothstep(belly_line + 0.25, belly_line + 0.45, dors)
        if kind == "stripes":
            f = pat.get("freq", 4.0)
            w = pat.get("width", 0.32)
            ph = s * f + np.abs(side) * pat.get("slant", 0.6)
            band = np.abs(((ph + 0.5) % 1.0) - 0.5)
            lo, hi = pat.get("from", 0.0), pat.get("to", 99.0)
            within = smoothstep(lo - 0.05, lo + 0.05, s) * smoothstep(hi + 0.05, hi - 0.05, s)
            mask = smoothstep(w * 0.5 + 0.03, w * 0.5 - 0.03, band) * dorsal * within
        elif kind == "spots":
            f = pat.get("freq", 6.0)
            gx = s * f
            gy = (np.arctan2(side, dors) / np.pi) * pat.get("around", 3.0)
            cx = np.floor(gx)
            cy = np.floor(gy)
            h1 = np.sin(cx * 12.9898 + cy * 78.233) * 43758.5453
            h1 -= np.floor(h1)
            h2 = np.sin(cx * 39.3468 + cy * 11.135) * 24634.6345
            h2 -= np.floor(h2)
            dx = gx - (cx + 0.25 + 0.5 * h1)
            dy = gy - (cy + 0.25 + 0.5 * h2)
            r = pat.get("size", 0.28) * (0.7 + 0.5 * h2)
            mask = smoothstep(r + 0.05, r - 0.05, np.sqrt(dx * dx + dy * dy)) * dorsal * (h1 > 0.25)
        elif kind == "saddle":
            mask = smoothstep(0.25, 0.4, dors)
        elif kind == "dorsal":
            mask = smoothstep(0.78, 0.86, dors)
        elif kind == "cracks":
            f = pat.get("freq", 5.0)
            ph = s * f + np.sin(side * 7.0 + s * 3.0) * 0.35
            band = np.abs(((ph + 0.5) % 1.0) - 0.5)
            mask = smoothstep(0.07, 0.035, band) * smoothstep(-0.2, 0.2, dors)
        col = mix(col, pc, mask)
        if pat.get("glow", False):
            emit = mask
        if pat.get("snout_tip", False):
            col = mix(col, pc, smoothstep(pat.get("snout_tip_len", 0.18), 0.05, s))
        tail_tip = pat.get("tail_tip", 0.0)
        if tail_tip > 0:
            total = s.max()
            col = mix(col, pc, smoothstep(total - tail_tip - 0.05, total - tail_tip + 0.05, s))
        limb = mix(prim, top, 0.35)
        return {"color": col, "emit": emit, "limb": np.broadcast_to(limb, (len(v), 3))}


def _rgba(col, emit):
    c = np.clip(col, 0, 1)
    a = np.clip(emit, 0, 1)
    return np.round(np.concatenate([c, a[:, None]], axis=1) * 255).astype(np.uint8)


def _top4(W):
    idx = np.argsort(-W, axis=1)[:, :4]
    w = np.take_along_axis(W, idx, axis=1)
    w = w / np.maximum(w.sum(1, keepdims=True), 1e-12)
    wb = np.round(w * 255).astype(np.int32)
    wb[:, 0] += 255 - wb.sum(1)
    return idx.astype(np.uint16), np.clip(wb, 0, 255).astype(np.uint8)
