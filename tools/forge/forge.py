#!/usr/bin/env python3
"""Primal Rift creature forge.

Sculpts every species in data/species.json from signed-distance primitives,
meshes it, paints it, skins it to a skeleton and writes
assets/models/dinos/<species>.glb. Deterministic; needs Python 3 + numpy.

Usage: python3 tools/forge/forge.py [species_id ...]
"""
import json
import os
import sys
import time

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from creature import Creature, hex_rgb  # noqa: E402
from plans import PLANS  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "models", "dinos")

DEFAULTS = {
    "horn": "#f6e7c1", "claw": "#2b2328", "teeth": "#fffaf0", "mouth": "#8e2a3c",
    "eye": "#ffc21a", "glow": "#ff8a2a",
}


def palette(model):
    col = model.get("colors", {})
    pal = {
        "primary": hex_rgb(col.get("primary", "#888888")),
        "belly": hex_rgb(col.get("secondary", "#dddddd")),
        "accent": hex_rgb(col.get("accent", "#333333")),
    }
    for k, v in DEFAULTS.items():
        pal[k] = hex_rgb(col.get(k, v))
    for k in ("pattern", "accent2", "spike_tip", "sail", "frill", "membrane"):
        if k in col:
            pal[k] = hex_rgb(col[k])
    return pal


def forge(sid, sp):
    model = sp["model"]
    plan = model.get("plan", "theropod")
    if plan not in PLANS:
        print("  skip %s: plan %s not implemented" % (sid, plan))
        return None
    c = Creature(palette(model), h=float(model.get("voxel", 0.022)))
    c.pattern = model.get("pattern", {})
    PLANS[plan](c, model.get("features", {}))
    os.makedirs(OUT, exist_ok=True)
    stats = c.bake(os.path.join(OUT, sid + ".glb"))
    return stats


def main():
    with open(os.path.join(ROOT, "data", "species.json")) as f:
        data = json.load(f)
    species = data["species"] if "species" in data else data
    if isinstance(species, list):
        species = {s["id"]: s for s in species}
    wanted = sys.argv[1:] or list(species.keys())
    for sid in wanted:
        t = time.time()
        st = forge(sid, species[sid])
        if st:
            print("%-12s %6d verts %6d tris  %.1fs" % (sid, st["verts"], st["tris"], time.time() - t))


if __name__ == "__main__":
    np.seterr(all="ignore")
    main()
