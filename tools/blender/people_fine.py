#!/usr/bin/env python3
"""The character forge at Blender-remake resolution.

Builds a character exactly as tools/forge/people.py does (same look, style,
skeleton, paint rules and weights), but meshes it finer and gives the
rigid parts more resolution: hair clumps, brows, mouth and beard (horns),
glasses and goggle rims (rings) and the eyes. The result is the source
tools/blender/model_person.py remodels in Blender; it is not a game asset.

Usage: python3 tools/blender/people_fine.py <id> <out.glb>   (player id: "player")
"""
import os
import sys
import time

import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "forge"))

import creature  # noqa: E402
import people  # noqa: E402
from creature import norm  # noqa: E402

H = 0.005          # forged: 0.0075
HORN_SIDES = 14    # forged hair clumps: 9 sides, 6 segments
HORN_SEGS = 12
RING_SEGS, RING_SIDES = 48, 12   # forged: 28 x 8
EYE_LAT, EYE_LON = 24, 36        # forged: 12 x 18

_horn = creature.Creature.horn
_ring = people.Person.ring


def _fine_horn(self, base, tip, r, bone, col0, col1=None, bend=(0, 0, 0), flat=1.0, flat_axis=(1, 0, 0),
               segs=7, sides=10, profile=None, part="skin", emit=0.0):
    return _horn(self, base, tip, r, bone, col0, col1, bend, flat, flat_axis, max(segs, HORN_SEGS),
                 max(sides, HORN_SIDES), profile, part, emit)


def _fine_ring(self, center, normal, radius, tube, bone, rgb, segs=28, sides=8, part="skin"):
    return _ring(self, center, normal, radius, tube, bone, rgb, max(segs, RING_SEGS), max(sides, RING_SIDES), part)


def _fine_eye(self, center, radius, gaze, bone, iris, up=(0, 1, 0)):
    """Creature.eye with more rings and segments (same UV convention)."""
    c = np.asarray(center, float)
    g = norm(gaze)
    right = norm(np.cross(np.asarray(up, float), g))
    upv = np.cross(g, right)
    verts, uvs, tris = [], [], []
    for i in range(EYE_LAT + 1):
        th = np.pi * i / EYE_LAT
        for j in range(EYE_LON):
            ph = 2 * np.pi * j / EYE_LON
            d = g * np.cos(th) + (right * np.cos(ph) + upv * np.sin(ph)) * np.sin(th)
            verts.append(c + d * radius)
            uvs.append([d @ right, d @ upv] if d @ g > -0.05 else [2.0, 2.0])
    for i in range(EYE_LAT):
        for j in range(EYE_LON):
            a, b = i * EYE_LON + j, i * EYE_LON + (j + 1) % EYE_LON
            cc, dd = (i + 1) * EYE_LON + j, (i + 1) * EYE_LON + (j + 1) % EYE_LON
            tris += [[a, cc, dd], [a, dd, b]]
    verts = np.array(verts)
    self._rigid(verts, np.array(tris), np.tile(np.asarray(iris, float), (len(verts), 1)), bone, "eye", 0.0,
                uvs=np.array(uvs))


def main(pid, out):
    creature.Creature.horn = _fine_horn
    creature.Creature.eye = _fine_eye
    people.Person.ring = _fine_ring
    look = people.load_looks()[pid]
    t = time.time()
    c = people.Person(people.palette(look), h=H)
    people.build(c, look)
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    st = c.bake(out)
    print("%s: %d verts, %d tris, %.1fs -> %s" % (pid, st["verts"], st["tris"], time.time() - t, out))


if __name__ == "__main__":
    np.seterr(all="ignore")
    main(sys.argv[1], sys.argv[2])
