# Creature forge and rig workflow

## Current asset path

The roster uses the in-repository Python SDF forge, not artist-authored Blender files. This keeps the game self-contained and gives every generated dinosaur a predictable GLB/skeleton contract. The forge uses Python 3 and NumPy; no paid tools, add-ons, subscriptions, or external assets are required. AccuRIG is not used. Blender is used only for the optional, experimental HD remakes described below; the game and the forged models never need it.

```text
data/species.json
    -> tools/forge/plans.py (body plan and anatomy)
    -> tools/forge/creature.py (mesh, paint, weights)
    -> tools/forge/glb.py (GLB and skin export)
    -> assets/models/dinos/<species_id>.glb
    -> Godot glTF importer
    -> src/visual/dino_builder.gd + src/visual/dino_rig.gd
```

Coordinates are metres, +Y is up, and creatures face -Z. Bones use the stable names consumed by `DinoRig`: `hips`, `spine`, `neck*`, `head`, `jaw`, `tail*`, limb names (`thigh`, `shin`, `foot`, `toes`, `arm`, `forearm`, `hand`) and `eye_L/R`. The importer creates the skeleton and skin from the GLB; visual animation layers poses over identity rest rotations. Changing those names or bone ancestry requires coordinated rig work.

## Regenerating and reviewing

Regenerate one dinosaur after changing its body plan or species model data:

```bash
python3 tools/forge/forge.py emberfang
godot --headless --path . --import
godot --path . -s res://tools/model_view.gd -- emberfang /tmp/emberfang-review
```

The model review renders front three-quarter, side, rear three-quarter, head close-up, bite, roar, walk and hit poses from the actual Godot-loaded model. Inspect all images; a successful Python export or headless resource import alone does not validate shape, weight deformation or framing. `scripts/forge.sh dinos` regenerates the full roster and reimports it. Do not run the all-roster command to review one species.

The existing generator is the authoritative editable source. Do not hand-edit generated GLBs. If a future authored model is justified, keep its `.blend` outside generated output, export runtime `.glb` under `assets/models/dinos/`, match the units/axis/bone contract above (or add a deliberate adapter), then verify the imported asset in battle and Collection before replacing the generated model. There is no authored-model export pipeline validated yet.

## Blender HD remakes (experimental)

`tools/blender/remake_dino.py` turns a forged model into a lighter, UV-mapped, textured one. The forged GLB stays the shape and weight source, so a remake follows the same species data and can be regenerated at any time. Only Emberfang has a remake so far. It is off by default and is evaluated side by side with the forged model.

```bash
# Blender 5.2.3 (brew install --cask blender); about 20 s and 3 GB RAM for Emberfang
blender -b --factory-startup -P tools/blender/remake_dino.py -- emberfang
godot --headless --path . --import
scripts/run.sh -- --hd-dinos          # play with HD remakes where they exist
godot --path . --resolution 1280x720 -s res://tools/hd_compare.gd -- --shots=/tmp/hd   # forged (left) vs HD (right)
```

What the script does, all in glTF axes (the GLB is read with NumPy, never through Blender's glTF importer):

1. Builds the forged skin in Blender with one vertex group per joint, smooths it, and decimates it to 14,000 triangles. Head and jaw vertices are protected from decimation, so the face and teeth keep their shape. Then it unwraps UVs.
2. Sculpts scales (cellular noise: finer and shallower on the head), plus ventral belly plates, onto subdivided copies. One copy is of the forged skin and is used for colour; the other is of the low mesh and is used for normals, so the normal map holds scale detail and not decimation error. Horns, spikes and teeth stay smooth.
3. Bakes in Cycles from those copies onto the low mesh:
   - a 2048² tangent-space normal map, with outlier texels on thin tips flattened;
   - an albedo of the forged colours, with darkened scale borders and slight per-scale variation; the forged glow mask goes in alpha.
4. Writes `assets/models/dinos_hd/<id>.glb` with `tools/forge/glb.py`, using the skeleton read straight from the source GLB. The output keeps:
   - the forged bone names, hierarchy and identity rests;
   - the top four weights per vertex;
   - the forged colours as vertex colour (the outline shader tints from it);
   - the unchanged eye surface.

At runtime `DinoBuilder` loads the remake only when `DinoBuilder.use_hd` is set (the `--hd-dinos` user argument) and all three files exist. It turns on `use_textures` in `creature.gdshader`; that is the only difference, and `DinoRig` is unchanged. `tests/test_hd_models.gd` checks that each remake's skeleton matches the forged one bone for bone, that it has UVs, fewer triangles and both textures, and that the builder only uses it when asked.

Emberfang results:

| Model | Triangles | Files |
|---|---|---|
| Forged | 60,212 | 2.0 MB GLB |
| HD remake | 14,000 | 0.7 MB GLB + two 2048² PNGs (about 6 MB, VRAM-compressed with mipmaps on import) |

The scales and belly plates read clearly in close-ups and finishers, but only subtly at normal battle-camera distance. Silhouette, proportions and procedural animation are the same as the forged model, because they come from it. The remake still shows the original paint's pale flank patches and the stretched mouth corner when the jaw opens wide. It has not been profiled on an iPhone, and the extra texture memory per remade species has not been measured on device.

## Emberfang benchmark additions

The theropod plan accepts optional `head_width`, `head_length` and `jaw_depth` multipliers (all default to 1.0), plus `glow_gland`. Emberfang uses these to broaden and slightly lengthen its skull, deepen its lower jaw, and place a small emissive gland on the articulated jaw, matching its existing lore. Its normal `glow` color controls the mark. Other species retain their existing shapes unless they explicitly opt in. The forge's existing `head_scale` remains independent.

The head is fused into the main SDF skin and follows the same head/jaw bones. Rigid teeth and eyes retain their existing parts and bindings. New deformation checks should include jaw open, head pitch, bite, hit and defeat at full articulation; watch the glowing gland at the jaw hinge and teeth at mouth closure for intersections.

## Animation contract

`DinoRig` remains a presentation component, not a combat state machine. Battle event playback calls its current methods and owns the wait/contact flow. Bite anticipation now recruits the hips and neck and counters with the tail before the forward snap; toe-off and subtle idle weight shift are procedural, with no animation clips or per-frame allocations added. Keep damage resolution and finisher selection in gameplay code. A visual motion change must not change returned contact times or public method signatures without coordination.

## Collection viewport profiling

The M2 Forward Mobile tour measured 44 FPS on Collection before the live turntable change. The preview now refreshes its off-screen viewport at 30 Hz while the menu remains at the normal frame rate; its displayed dimensions and 2× MSAA remain unchanged. Follow-up tours measured 45 and 44 FPS, so there is no demonstrated overall FPS gain. The lower refresh rate halves turntable render requests by configuration, but Collection remains a measured performance bottleneck requiring deeper profiling (especially the world continuing to render beneath the modal). No iPhone measurements are available.
