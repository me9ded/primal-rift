"""Blender remodel of a forged dinosaur, for every body plan.

The shape is the species' original design: tools/blender/forge_fine.py runs
its forge body plan at twice the forged resolution (smooth skin, thin lips,
sails, frills and membranes that survive, many-sided horns and claws). In
Blender this then:

  - replaces the forged eyes (12 x 18 spheres whose facets show) with smooth
    eyeballs and gives them eyelid shells, as tools/blender/model_dino.py
    does for Emberfang: an almond opening, a frowning upper lid, a dark lid
    line, coloured from the skin round the eye
  - smooths the skin, then hands over to remake_dino.finish(): decimation to
    the game budget, sculpted scales, Cycles bake of the normal and albedo
    maps, and the GLB with the forged skeleton

Usage (Blender 5.x):
  blender -b --factory-startup -P tools/blender/model_forged.py -- <species> [--preview=/abs/dir]
Output: assets/models/dinos_hd/<species>.glb, _albedo.png, _normal.png
"""
import json
import os
import subprocess
import sys
import tempfile
import time

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import model_dino as M  # noqa: E402
import remake_dino as R  # noqa: E402

SMOOTH_ITER = 3  # the fine mesh has smaller surface-nets steps than the forged one
FINE_DIR = os.path.join(tempfile.gettempdir(), "primal_rift_forge_fine")


def fine_source(species):
    """Runs the fine forge (system Python + numpy) and returns its GLB."""
    out = os.path.join(FINE_DIR, species + ".glb")
    py = os.environ.get("PYTHON", "python3")
    subprocess.run([py, os.path.join(os.path.dirname(os.path.abspath(__file__)), "forge_fine.py"), species, out],
                   check=True)
    return out


def build_base(species):
    doc, binary = R.read_glb(fine_source(species))
    with open(os.path.join(R.ROOT, "data", "species.json")) as fh:
        model = json.load(fh)["species"][species]["model"]
    bones = R.source_bones(doc)
    sk = M.Skeleton(bones)
    skin = R.source_part(doc, binary, "skin")
    src_eye = R.source_part(doc, binary, "eye")
    R.log("fine source: %d skin verts, %d tris" % (len(skin["positions"]), len(skin["indices"])))

    R.reset()
    base = R.mesh_from_part("base", skin)
    sm = base.modifiers.new("smooth", "LAPLACIANSMOOTH")
    sm.iterations = SMOOTH_ITER
    sm.lambda_factor = 0.5
    sm.use_volume_preserve = True
    R.apply_modifiers(base)

    layout = M.eye_layout(src_eye, sk)
    eye = M.make_eyes(src_eye, layout)
    parts = [base]
    for ob, bone in M.eyelids(base, model, {"eyes": layout}):
        M.bind_all(ob, sk.index[bone])
        parts.append(ob)
    base = M.S.join(parts, "base")
    base.modifiers.new("tri", "TRIANGULATE")
    R.apply_modifiers(base)
    R.log("base: %d tris, %d groups" % (len(base.data.polygons), len(base.vertex_groups)))
    head_joints = {i for i, b in enumerate(bones) if b[0] in ("head", "jaw")}
    return doc, bones, eye, model.get("colors", {}), base, head_joints


def main(species, preview_dir=None):
    R.T0 = time.time()
    doc, bones, eye, colors, base, head_joints = build_base(species)
    if preview_dir:
        os.makedirs(preview_dir, exist_ok=True)
        M.preview(base, eye, preview_dir, species)
        return
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 4
    R.finish(species, doc, bones, eye, colors, base, head_joints, style=M.STYLE)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    prev = None
    names = []
    for a in argv:
        if a.startswith("--preview="):
            prev = a.split("=", 1)[1]
        else:
            names.append(a)
    main(names[0], prev)
