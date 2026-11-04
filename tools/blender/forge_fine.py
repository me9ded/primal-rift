#!/usr/bin/env python3
"""The forge at Blender-remake resolution.

Runs a species' forge body plan (tools/forge/plans.py) exactly as
tools/forge/forge.py does, so the shape, paint layout, skeleton and skin
weights are the original design, but meshes it finer (FINE times the forged
voxel), gives the rigid parts (horns, spikes, claws, teeth) more sides and
segments, and makes the teeth bigger. The result is the source
tools/blender/model_forged.py remodels in Blender; it is not a game asset.

Usage: python3 tools/blender/forge_fine.py <species> <out.glb>
"""
import json
import os
import sys
import time

import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "forge"))

import creature  # noqa: E402
import plans  # noqa: E402
from forge import palette  # noqa: E402
from plans import PLANS  # noqa: E402

FINE = 0.5        # voxel relative to the forged one (0.022 -> 0.011)
HORN_SIDES = 16   # forged: 7-10
HORN_SEGS = 12    # forged: 4-8
TOOTH_SCALE = 1.35  # forged teeth are specks at battle distance

_horn = creature.Creature.horn


def _fine_horn(self, base, tip, r, bone, col0, col1=None, bend=(0, 0, 0), flat=1.0, flat_axis=(1, 0, 0),
               segs=7, sides=10, profile=None, part="skin", emit=0.0):
    return _horn(self, base, tip, r, bone, col0, col1, bend, flat, flat_axis, max(segs, HORN_SEGS),
                 max(sides, HORN_SIDES), profile, part, emit)


_teeth = plans.teeth


def _big_teeth(c, row, bone, up, size, color):
    return _teeth(c, [(p, sz * TOOTH_SCALE) for p, sz in row], bone, up, size, color)


def main(sid, out):
    creature.Creature.horn = _fine_horn
    plans.teeth = _big_teeth
    with open(os.path.join(ROOT, "data", "species.json")) as fh:
        model = json.load(fh)["species"][sid]["model"]
    t = time.time()
    c = creature.Creature(palette(model), h=float(model.get("voxel", 0.022)) * FINE)
    c.pattern = model.get("pattern", {})
    PLANS[model.get("plan", "theropod")](c, model.get("features", {}))
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    st = c.bake(out)
    print("%s: %d verts, %d tris, %.1fs -> %s" % (sid, st["verts"], st["tris"], time.time() - t, out))


if __name__ == "__main__":
    np.seterr(all="ignore")
    main(sys.argv[1], sys.argv[2])
