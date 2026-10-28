# Creature forge and rig workflow

## Current asset path

The roster uses the in-repository Python SDF forge, not artist-authored Blender files. This keeps the game self-contained and gives every generated dinosaur a predictable GLB/skeleton contract. The forge uses Python 3 and NumPy; no paid tools, add-ons, subscriptions, or external assets are required. Blender and AccuRIG are not part of the validated pipeline.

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

## Emberfang benchmark additions

The theropod plan accepts optional `head_width`, `head_length` and `jaw_depth` multipliers (all default to 1.0), plus `glow_gland`. Emberfang uses these to broaden and slightly lengthen its skull, deepen its lower jaw, and place a small emissive gland on the articulated jaw, matching its existing lore. Its normal `glow` color controls the mark. Other species retain their existing shapes unless they explicitly opt in. The forge's existing `head_scale` remains independent.

The head is fused into the main SDF skin and follows the same head/jaw bones. Rigid teeth and eyes retain their existing parts and bindings. New deformation checks should include jaw open, head pitch, bite, hit and defeat at full articulation; watch the glowing gland at the jaw hinge and teeth at mouth closure for intersections.

## Animation contract

`DinoRig` remains a presentation component, not a combat state machine. Battle event playback calls its current methods and owns the wait/contact flow. Bite anticipation now recruits the hips and neck and counters with the tail before the forward snap; toe-off and subtle idle weight shift are procedural, with no animation clips or per-frame allocations added. Keep damage resolution and finisher selection in gameplay code. A visual motion change must not change returned contact times or public method signatures without coordination.

## Collection viewport profiling

The M2 Forward Mobile tour measured 44 FPS on Collection before the live turntable change. The preview now refreshes its off-screen viewport at 30 Hz while the menu remains at the normal frame rate; its displayed dimensions and 2× MSAA remain unchanged. Follow-up tours measured 45 and 44 FPS, so there is no demonstrated overall FPS gain. The lower refresh rate halves turntable render requests by configuration, but Collection remains a measured performance bottleneck requiring deeper profiling (especially the world continuing to render beneath the modal). No iPhone measurements are available.
