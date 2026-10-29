"""Field sampling and naive surface nets, vectorised with numpy.

The field is negative inside. Vertices are placed at the mean of the edge
crossings in each surface cell, then projected onto the exact surface with
a few Newton steps on the analytic field, which keeps the result smooth.

An optional warp meshes the field in a deformed space: the field at p is the
original field at warp(p). Creatures use it to mesh the head with the jaw
held open, so the lips come out as separate surfaces, and then map the
vertices back to the closed shape (see Creature._jaw_warp).
"""
import numpy as np

from sdf import smin, smax


def sample(prims, lo, hi, h, warp=None):
    nx, ny, nz = (np.ceil((hi - lo) / h).astype(int) + 1)
    xs = lo[0] + np.arange(nx) * h
    ys = lo[1] + np.arange(ny) * h
    zs = lo[2] + np.arange(nz) * h
    field = np.full((nx, ny, nz), 1.0, dtype=np.float64)
    for pr in prims:
        plo, phi = pr.bounds()
        m = pr.k + 3 * h
        i0 = np.clip(np.floor((plo - m - lo) / h).astype(int), 0, [nx, ny, nz])
        i1 = np.clip(np.ceil((phi + m - lo) / h).astype(int) + 1, 0, [nx, ny, nz])
        if np.any(i1 <= i0):
            continue
        gx, gy, gz = np.meshgrid(xs[i0[0]:i1[0]], ys[i0[1]:i1[1]], zs[i0[2]:i1[2]], indexing="ij")
        pts = np.stack([gx.ravel(), gy.ravel(), gz.ravel()], axis=1)
        d = pr.dist(pts).reshape(gx.shape)
        sub = field[i0[0]:i1[0], i0[1]:i1[1], i0[2]:i1[2]]
        if pr.kind == "cut":
            field[i0[0]:i1[0], i0[1]:i1[1], i0[2]:i1[2]] = smax(sub, -d, pr.k)
        else:
            field[i0[0]:i1[0], i0[1]:i1[1], i0[2]:i1[2]] = smin(sub, d, pr.k)
    if warp is not None:
        wlo, whi = warp.bounds()
        i0 = np.clip(np.floor((wlo - lo) / h).astype(int), 0, [nx, ny, nz])
        i1 = np.clip(np.ceil((whi - lo) / h).astype(int) + 1, 0, [nx, ny, nz])
        if np.all(i1 > i0):
            gx, gy, gz = np.meshgrid(xs[i0[0]:i1[0]], ys[i0[1]:i1[1]], zs[i0[2]:i1[2]], indexing="ij")
            pts = np.stack([gx.ravel(), gy.ravel(), gz.ravel()], axis=1)
            q, a = warp(pts)
            sel = a > 0
            sub = field[i0[0]:i1[0], i0[1]:i1[1], i0[2]:i1[2]].ravel()
            sub[sel] = eval_points(prims, q[sel])
            field[i0[0]:i1[0], i0[1]:i1[1], i0[2]:i1[2]] = sub.reshape(gx.shape)
    return field


def eval_points(prims, p, warp=None):
    if warp is not None:
        p = warp(p)[0]
    d = np.full(len(p), 1.0)
    for pr in prims:
        lo, hi = pr.bounds()
        m = pr.k + 0.05
        sel = np.all((p >= lo - m) & (p <= hi + m), axis=1)
        if not sel.any():
            continue
        di = pr.dist(p[sel])
        if pr.kind == "cut":
            d[sel] = smax(d[sel], -di, pr.k)
        else:
            d[sel] = smin(d[sel], di, pr.k)
    return d


def gradient(prims, p, e=1e-3, warp=None):
    g = np.zeros_like(p)
    for ax in range(3):
        o = np.zeros(3)
        o[ax] = e
        g[:, ax] = eval_points(prims, p + o, warp) - eval_points(prims, p - o, warp)
    n = np.linalg.norm(g, axis=1, keepdims=True)
    return g / np.maximum(n, 1e-9)


_CORNERS = np.array([[x, y, z] for z in (0, 1) for y in (0, 1) for x in (0, 1)])
_EDGES = [(a, b) for a in range(8) for b in range(a + 1, 8) if np.abs(_CORNERS[a] - _CORNERS[b]).sum() == 1]


def surface_nets(field, lo, h):
    nx, ny, nz = field.shape
    inside = field < 0
    cx, cy, cz = nx - 1, ny - 1, nz - 1
    corner_vals = [field[c[0]:c[0] + cx, c[1]:c[1] + cy, c[2]:c[2] + cz] for c in _CORNERS]
    corner_in = [v < 0 for v in corner_vals]
    any_in = np.zeros((cx, cy, cz), bool)
    all_in = np.ones((cx, cy, cz), bool)
    for ci in corner_in:
        any_in |= ci
        all_in &= ci
    active = any_in & ~all_in
    idx = np.argwhere(active)
    vid = -np.ones((cx, cy, cz), dtype=np.int64)
    vid[active] = np.arange(len(idx))
    acc = np.zeros((len(idx), 3))
    cnt = np.zeros(len(idx))
    for a, b in _EDGES:
        va = corner_vals[a][active]
        vb = corner_vals[b][active]
        cross = (va < 0) != (vb < 0)
        t = np.where(cross, va / np.where(cross, va - vb, 1.0), 0.0)
        pa = _CORNERS[a]
        pb = _CORNERS[b]
        pos = pa[None, :] + t[:, None] * (pb - pa)[None, :]
        acc[cross] += pos[cross]
        cnt[cross] += 1
    verts = lo + (idx + acc / cnt[:, None]) * h

    quads = []
    # For each grid edge with a sign change, connect the four cells around it.
    for axis in range(3):
        a1, a2 = [x for x in range(3) if x != axis]
        sl0 = [slice(None)] * 3
        sl1 = [slice(None)] * 3
        sl0[axis] = slice(0, -1)
        sl1[axis] = slice(1, None)
        s0 = inside[tuple(sl0)]
        s1 = inside[tuple(sl1)]
        flip = s0 != s1
        e = np.argwhere(flip)
        # need neighbours at -1 along a1 and a2
        ok = (e[:, a1] > 0) & (e[:, a2] > 0) & (e[:, a1] < [cx, cy, cz][a1] + 0) & (e[:, a2] < [cx, cy, cz][a2] + 0)
        e = e[ok]
        outward = s0[tuple(e.T)]  # inside -> outside along +axis
        def cell(da1, da2):
            c = e.copy()
            c[:, a1] -= da1
            c[:, a2] -= da2
            return vid[c[:, 0], c[:, 1], c[:, 2]]
        q = np.stack([cell(1, 1), cell(0, 1), cell(0, 0), cell(1, 0)], axis=1)
        good = np.all(q >= 0, axis=1)
        q = q[good]
        outward = outward[good]
        # orientation depends on axis parity and crossing direction
        flipq = outward if axis != 1 else ~outward
        q[flipq] = q[flipq][:, ::-1]
        quads.append(q)
    quads = np.concatenate(quads)
    return verts, quads


def triangulate(verts, quads):
    a, b, c, d = quads.T
    d1 = np.linalg.norm(verts[a] - verts[c], axis=1)
    d2 = np.linalg.norm(verts[b] - verts[d], axis=1)
    use_ac = d1 <= d2
    t1 = np.where(use_ac[:, None], np.stack([a, b, c], 1), np.stack([a, b, d], 1))
    t2 = np.where(use_ac[:, None], np.stack([a, c, d], 1), np.stack([b, c, d], 1))
    return np.concatenate([t1, t2])


def project(prims, verts, steps=3, warp=None):
    v = verts.copy()
    for _ in range(steps):
        d = eval_points(prims, v, warp)
        n = gradient(prims, v, warp=warp)
        v = v - n * d[:, None]
    return v


def build_mesh(prims, h, pad=0.05, warp=None):
    """Returns verts, normals, tris. With a warp, the verts and normals are
    mapped back through it and the warped verts are returned fourth."""
    los, his = zip(*[p.bounds() for p in prims if p.kind != "cut"])
    lo = np.min(los, axis=0) - pad
    hi = np.max(his, axis=0) + pad
    field = sample(prims, lo, hi, h, warp)
    verts, quads = surface_nets(field, lo, h)
    tris = triangulate(verts, quads)
    verts = project(prims, verts, warp=warp)
    if warp is None:
        normals = gradient(prims, verts)
        return verts, normals, orient(verts, normals, tris)
    warped = verts
    verts = warp(warped)[0]
    normals = gradient(prims, verts)
    return verts, normals, orient(verts, normals, tris), warped


def orient(verts, normals, tris):
    """Winds every triangle counter-clockwise when seen from outside."""
    a, b, c = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
    fn = np.cross(b - a, c - a)
    vn = normals[tris[:, 0]] + normals[tris[:, 1]] + normals[tris[:, 2]]
    bad = np.einsum("ij,ij->i", fn, vn) < 0
    tris = tris.copy()
    tris[bad] = tris[bad][:, [0, 2, 1]]
    return tris
