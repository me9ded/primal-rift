"""Blender remodel of a forged character (the player and every NPC).

tools/blender/people_fine.py builds the character's original design at a
finer voxel with smooth hair clumps, brows, mouth, glasses and eyes. Blender
then decimates it to a game budget (the forged characters are 87-108k
triangles each), unwraps it and bakes its colours (outfit layers, contact
shading, blush) into an albedo map and the smooth high-resolution surface
into a normal map, through remake_dino.finish() without the dinosaur
scales. The written mesh keeps the forged characters' hand-bent face
normals (copied from the nearest source vertex), which give the anime head
its soft, round shading, and the skeleton, so src/world/humanoid.gd animates
it unchanged.

Usage (Blender 5.x):
  blender -b --factory-startup -P tools/blender/model_person.py -- <id>   (player id: "player")
Output: assets/models/people_hd/<id>.glb, _albedo.png, _normal.png
"""
import os
import subprocess
import sys
import tempfile
import time

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import remake_dino as R  # noqa: E402

OUT_DIR = os.path.join(R.ROOT, "assets", "models", "people_hd")
FINE_DIR = os.path.join(tempfile.gettempdir(), "primal_rift_people_fine")
STYLE = {
    "scale_depth": 0.0, "groove_dark": 1.0, "scale_vary": 0.0,  # cloth and skin: no scales
    # Not protected: the head and hair are half of a character's vertices,
    # and sparing them starved the body into a few slab-like triangles.
    "protect_head": False,
    "low_tris": 24000,
    # The mouth stroke, eyebrows and glasses rims stay as forged (fine):
    # decimated they smear. Hair clumps are thicker than 12 mm.
    "keep_small": (0.012, 0.08),
    "tex": 1024,            # a character is small on screen next to a dinosaur
    "cage": 0.004,          # layered clothes are millimetres apart
    "remesh": False,
    "out_dir": OUT_DIR,
}


def fine_source(pid):
    out = os.path.join(FINE_DIR, pid + ".glb")
    py = os.environ.get("PYTHON", "python3")
    subprocess.run([py, os.path.join(os.path.dirname(os.path.abspath(__file__)), "people_fine.py"), pid, out],
                   check=True)
    return out


def main(pid):
    R.T0 = time.time()
    doc, binary = R.read_glb(fine_source(pid))
    bones = R.source_bones(doc)
    skin = R.source_part(doc, binary, "skin")
    eye = R.source_part(doc, binary, "eye")
    R.log("fine source: %d skin verts, %d tris" % (len(skin["positions"]), len(skin["indices"])))
    R.reset()
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 4
    base = R.mesh_from_part("base", skin)
    head_joints = {i for i, b in enumerate(bones) if b[0] in ("head", "pony")}
    style = dict(STYLE, normal_source=(np.array(skin["positions"], float), np.array(skin["normals"], float)))
    R.finish(pid, doc, bones, eye, {}, base, head_joints, style=style)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    main(argv[0] if argv else "player")
