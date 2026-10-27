"""Signed distance primitives, vectorised over (N, 3) point arrays.

Every primitive can carry an optional affine squash (scale along its own
axes) so the same few shapes make plates, sails, frills and paddle tails.
"""
import numpy as np


def _len(v):
    return np.sqrt(np.einsum("...i,...i->...", v, v))


def smin(a, b, k):
    if k <= 0:
        return np.minimum(a, b)
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.minimum(a, b) - h * h * k * 0.25


def smax(a, b, k):
    return -smin(-a, -b, k)


def rot_x(deg):
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def rot_y(deg):
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rot_z(deg):
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


class Prim:
    """Base primitive. Subclasses implement _local(p) -> distance."""

    kind = "union"

    def __init__(self, bone, mat="skin", k=0.04, sigma=None, squash=None, pivot=None, frame=None, tag=""):
        self.bone = bone
        self.mat = mat
        self.k = k
        self.sigma = sigma
        self.tag = tag
        # squash: per-axis scale in `frame` (rows = axes) around `pivot`
        self.squash = None if squash is None else np.asarray(squash, float)
        self.pivot = None if pivot is None else np.asarray(pivot, float)
        self.frame = np.eye(3) if frame is None else np.asarray(frame, float)

    def dist(self, p):
        if self.squash is None:
            return self._local(p)
        q = (p - self.pivot) @ self.frame.T          # into frame
        q = q / self.squash                          # undo squash
        q = q @ self.frame + self.pivot              # back to world
        return self._local(q) * float(self.squash.min())

    def bounds(self):
        lo, hi = self._bounds()
        if self.squash is not None:
            corners = np.array([[x, y, z] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])])
            q = (corners - self.pivot) @ self.frame.T
            q = q * self.squash
            q = q @ self.frame + self.pivot
            lo, hi = q.min(0), q.max(0)
        return lo, hi


class Ellipsoid(Prim):
    def __init__(self, center, radii, bone, rot=None, **kw):
        super().__init__(bone, **kw)
        self.c = np.asarray(center, float)
        self.r = np.maximum(np.asarray(radii, float), 1e-4)
        self.R = np.eye(3) if rot is None else np.asarray(rot, float)

    def _local(self, p):
        q = (p - self.c) @ self.R  # world -> local
        k0 = _len(q / self.r)
        k1 = _len(q / (self.r * self.r))
        return k0 * (k0 - 1.0) / np.maximum(k1, 1e-9)

    def _bounds(self):
        ext = np.abs(self.R) @ self.r
        return self.c - ext, self.c + ext


class RoundCone(Prim):
    """Capsule with different radii at each end (iq's exact round cone)."""

    def __init__(self, a, b, ra, rb, bone, **kw):
        super().__init__(bone, **kw)
        self.a = np.asarray(a, float)
        self.b = np.asarray(b, float)
        self.ra = float(ra)
        self.rb = float(rb)

    def _local(self, p):
        a, b, r1, r2 = self.a, self.b, self.ra, self.rb
        ba = b - a
        l2 = float(ba @ ba)
        rr = r1 - r2
        a2 = l2 - rr * rr
        il2 = 1.0 / l2
        pa = p - a
        y = pa @ ba
        z = y - l2
        xv = pa * l2 - np.outer(y, ba)
        x2 = np.einsum("ij,ij->i", xv, xv)
        y2 = y * y * l2
        z2 = z * z * l2
        k = np.sign(rr) * rr * rr * x2
        out = (np.sqrt(x2 * a2 * il2) + y * rr) * il2 - r1
        m1 = np.sign(z) * a2 * z2 > k
        m2 = np.sign(y) * a2 * y2 < k
        out = np.where(m1, np.sqrt(x2 + z2) * il2 - r2, out)
        out = np.where(~m1 & m2, np.sqrt(x2 + y2) * il2 - r1, out)
        return out

    def _bounds(self):
        r = max(self.ra, self.rb)
        return np.minimum(self.a, self.b) - r, np.maximum(self.a, self.b) + r


class Box(Prim):
    """Rounded box; mostly used as a carving tool (mouth line, nostrils)."""

    def __init__(self, center, half, bone, rot=None, round_r=0.0, **kw):
        super().__init__(bone, **kw)
        self.c = np.asarray(center, float)
        self.h = np.asarray(half, float)
        self.R = np.eye(3) if rot is None else np.asarray(rot, float)
        self.rr = round_r

    def _local(self, p):
        q = np.abs((p - self.c) @ self.R) - (self.h - self.rr)
        return _len(np.maximum(q, 0.0)) + np.minimum(q.max(axis=1), 0.0) - self.rr

    def _bounds(self):
        ext = np.abs(self.R) @ self.h
        return self.c - ext, self.c + ext


class Cut(Prim):
    """Smooth subtraction of another primitive."""

    kind = "cut"

    def __init__(self, shape, k=0.006, mat="mouth"):
        super().__init__(shape.bone, mat=mat, k=k)
        self.shape = shape

    def dist(self, p):
        return self.shape.dist(p)

    def bounds(self):
        return self.shape.bounds()


class Cylinder(Prim):
    """Vertical capped cylinder with rounded edges (plinths, discs, pads)."""

    def __init__(self, center, radius, half_height, bone, round_r=0.0, **kw):
        super().__init__(bone, **kw)
        self.c = np.asarray(center, float)
        self.r = float(radius)
        self.hh = float(half_height)
        self.rr = float(round_r)

    def _local(self, p):
        q = p - self.c
        d = np.stack([np.sqrt(q[:, 0] ** 2 + q[:, 2] ** 2) - (self.r - self.rr), np.abs(q[:, 1]) - (self.hh - self.rr)], axis=1)
        return np.minimum(np.maximum(d[:, 0], d[:, 1]), 0.0) + _len(np.maximum(d, 0.0)) - self.rr

    def _bounds(self):
        e = np.array([self.r, self.hh, self.r])
        return self.c - e, self.c + e


class HexPrism(Prim):
    """Vertical hexagonal prism (basalt columns); `radius` is the inradius."""

    def __init__(self, center, radius, half_height, bone, yaw=0.0, round_r=0.0, **kw):
        super().__init__(bone, **kw)
        self.c = np.asarray(center, float)
        self.r = float(radius)
        self.hh = float(half_height)
        self.rr = float(round_r)
        self.R = rot_y(yaw)

    def _local(self, p):
        q = (p - self.c) @ self.R
        kx, ky, kz = -0.8660254, 0.5, 0.57735
        r = self.r - self.rr
        x, y = np.abs(q[:, 0]), np.abs(q[:, 2])
        d = np.minimum(kx * x + ky * y, 0.0)
        x, y = x - 2.0 * d * kx, y - 2.0 * d * ky
        dx = np.sqrt((x - np.clip(x, -kz * r, kz * r)) ** 2 + (y - r) ** 2) * np.sign(y - r)
        dy = np.abs(q[:, 1]) - (self.hh - self.rr)
        return np.minimum(np.maximum(dx, dy), 0.0) + np.sqrt(np.maximum(dx, 0) ** 2 + np.maximum(dy, 0) ** 2) - self.rr

    def _bounds(self):
        e = np.array([self.r * 1.16, self.hh, self.r * 1.16])
        return self.c - e, self.c + e
