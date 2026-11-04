# Creature forge and rig workflow

## Current asset path

The roster uses the in-repository Python SDF forge, not artist-authored Blender files. This keeps the game self-contained and gives every generated dinosaur a predictable GLB/skeleton contract. The forge uses Python 3 and NumPy; no paid tools, add-ons, subscriptions, or external assets are required. AccuRIG is not used. Blender is used only for the HD remakes described below; the game and the forged models never need it.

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

### Mouths

`jaws()` in `plans.py` carves the mouth as a slit about one voxel high, carved after every other shape so chin and beak shapes cannot fill it back in. A slit that thin would be meshed with triangles joining the upper and lower lip, which stretch into sheets across the mouth when the jaw opens. So `Creature.bake` meshes the head through `JawWarp`: the field is sampled as if the jaw were turned 0.3 rad open (`JAW_SCULPT`), which puts the lips far enough apart to be separate surfaces, and every vertex is then mapped back to the closed pose. The stored model is the same closed shape. The same warp gives each vertex its jaw weight, so opening the jaw by the sculpt angle reproduces the meshed shape and only the mouth corner, at the hinge, bends. `tests/test_dino_jaws.gd` opens every jaw (forged and HD) as wide as `DinoRig` does and fails if any skin triangle stretches.

## Regenerating and reviewing

Regenerate one dinosaur after changing its body plan or species model data:

```bash
python3 tools/forge/forge.py emberfang
godot --headless --path . --import
godot --path . -s res://tools/model_view.gd -- emberfang /tmp/emberfang-review
```

The model review renders front three-quarter, side, rear three-quarter, head close-up, bite, roar, walk and hit poses from the actual Godot-loaded model. Both review tools give the same shots on every run: the idle motion starts from a fixed seed, `model_view` turns blinking off and aims the head close-up at the head bone, waits are in seconds, and each capture forces a draw. macOS stops drawing a window it considers hidden, and before that fix later shots could repeat an earlier frame. Inspect all images; a successful Python export or headless resource import alone does not validate shape, weight deformation or framing. `scripts/forge.sh dinos` regenerates the full roster and reimports it. Do not run the all-roster command to review one species.

The existing generator is the authoritative editable source. Do not hand-edit generated GLBs. If a future authored model is justified, keep its `.blend` outside generated output, export runtime `.glb` under `assets/models/dinos/`, match the units/axis/bone contract above (or add a deliberate adapter), then verify the imported asset in battle and Collection before replacing the generated model. There is no authored-model export pipeline validated yet.

## Blender HD remakes

`tools/blender/remake_dino.py` turns a forged model into a lighter, UV-mapped, textured one. The forged GLB stays the shape and weight source, so a remake follows the same species data and can be regenerated at any time. All 20 species have a remake, and the game uses them by default. Settings → Graphics → HD models switches back to the forged models.

```bash
# Blender 5.2.3 (brew install --cask blender); 15-40 s and up to about 3 GB RAM per species
blender -b --factory-startup -P tools/blender/remake_dino.py -- emberfang
godot --headless --path . --import
scripts/run.sh -- --forged-dinos      # play with the forged models, whatever the setting says
godot --path . --resolution 1280x720 -s res://tools/hd_compare.gd -- --shots=/tmp/hd   # forged (left) vs HD (right)
```

What the script does, all in glTF axes (the GLB is read with NumPy, never through Blender's glTF importer):

1. Builds the forged skin in Blender with one vertex group per joint, smooths it, and decimates it to 14,000 triangles. Head and jaw vertices are protected from decimation, so the face and teeth keep their shape. Then it unwraps UVs.
2. Builds the bake source: the low mesh, subdivided and then voxel-remeshed at 5 mm, so it hugs the low mesh and has evenly spaced vertices. The subdivided decimated triangles alone smear the scale noise into streaks. The source takes:
   - bone weights from the low mesh;
   - sharp forged colours from the nearest point on the full forged skin.
3. Sculpts scales (cellular noise: finer and shallower on the head), plus ventral belly plates, onto that source. Horns, spikes and teeth stay smooth.
4. Bakes in Cycles from the source onto the low mesh with a 12 mm cage:
   - a 2048² tangent-space normal map, with outlier texels on thin tips flattened;
   - an albedo of the forged colours, with darkened scale borders and slight per-scale variation; the forged glow mask goes in alpha.

   The source stays within millimetres of the low mesh, so rays never have to cross a thin frill, sail or wing. An earlier version ray-cast the colour from the full forged skin with a 35 mm cage, which baked the head through Thornfrill's frill. Texels where a ray misses get a flat normal and the low mesh's own colour instead of black.
5. Writes `assets/models/dinos_hd/<id>.glb` with `tools/forge/glb.py`, using the skeleton read straight from the source GLB. The output keeps:
   - the forged bone names, hierarchy and identity rests;
   - the top four weights per vertex;
   - the forged colours as vertex colour (the outline shader tints from it);
   - the unchanged eye surface.

Godot imports a new PNG lossless and without mipmaps. For a new species, set `compress/mode=2` and `mipmaps/generate=true` in both `.import` files, plus `compress/normal_map=1` for the normal map. `tests/test_hd_models.gd` fails until this is done.

At runtime `DinoBuilder` loads the remake when `DinoBuilder.use_hd` is set and all three files exist. `Game.apply_settings()` sets it from the `hd_dinos` setting (default on); the `--hd-dinos` and `--forged-dinos` user arguments override the setting. Changing the setting affects dinosaurs built afterwards and clears the cached portraits. Loading a remake turns on `use_textures` in `creature.gdshader`; that is the only difference, and `DinoRig` is unchanged. `tests/test_hd_models.gd` checks that each remake's skeleton matches the forged one bone for bone, that it has UVs, fewer triangles and both textures, and that the builder only uses it when asked.

Results for all 14 species:

| | Forged | HD remake |
|---|---|---|
| Skin triangles | 31,176–140,152 (Verdantitan) | 14,000 each |
| Files | 2.0 MB GLB (Emberfang) | about 0.7 MB GLB + two 2048² PNGs per species; 132 MB for all 14 in the repository |
| Video memory | vertex data only | two VRAM-compressed 2048² textures with mipmaps per species on screen |

`tools/scene_profile.gd` was run at 2868×1320 on the M2, once as is and once with `--hd-dinos`. The HD models changed frame times by between −4% and +1% in every scene and setting, which is within run-to-run noise. Battle at desktop defaults was 4.86 ms forged and 4.77 ms HD; Ember Caldera field was 11.11 and 10.93 ms. Fewer triangles balances out the two texture samples. Repeated on 29 Oct 2026 with all 20 remakes, the HD frame times were again within ±0.6 ms of the forged ones in every scene and setting. With six different species on screen, the HD models used 64 MB more texture memory and 15 MB less vertex memory than the forged ones (about 10.7 MB of textures per species, measured with `Performance.RENDER_TEXTURE_MEM_USED` on the Mac). These numbers are for the Mac. No iPhone run has been made.

The scales and belly plates read clearly in close-ups and finishers, but only subtly at normal battle-camera distance. Silhouette, proportions and procedural animation are the same as the forged models, because they come from them. The remakes keep the original paint's quirks, such as Emberfang's pale flank patches.

### Blender remodels (current HD models)

The HD files are now made by three scripts that build a new high-resolution source in Blender and then finish it with `remake_dino.finish()`. That last step decimates, unwraps, bakes and writes the GLB, as described above. `remake_dino.py` on its own still works, but no shipped model comes from it any more.

```bash
blender -b --factory-startup -P tools/blender/model_forged.py -- <species>    # every dinosaur
blender -b --factory-startup -P tools/blender/model_person.py -- <id>         # characters ("player" or an NPC id)
```

Run them one at a time. A build uses up to about 3 GB of RAM, and on an 8 GB machine two builds at once go into swap.

- **Dinosaurs** (`model_forged.py`, all 20): `tools/blender/forge_fine.py` runs the species' forge plan unchanged, at half the forged voxel size. Horns, spikes and claws get 16 sides and 12 segments, and teeth are 1.35× larger. Blender then smooths the skin and replaces the faceted forged eyes with smooth eyeballs and eyelid shells (from `model_dino.py`). 18,000 skin triangles and 2048² maps.
- `model_dino.py` also builds a hand-sculpted Emberfang (metaball forms on the forged bones, `tools/blender/sculpt.py`). It is not shipped, because it looked out of place next to the rest of the roster.
- **Characters** (`model_person.py`): `tools/blender/people_fine.py` builds the character's look at a 5 mm voxel (forged: 7.5 mm), with finer hair clumps, brows, mouth, glasses rims and eyes. Blender decimates it to 24,000 triangles (forged: 87,000–108,000) without the head protection the dinosaurs use, because the head and hair are half the vertices. Small thin loose parts (under 12 mm thick and 8 cm across: the mouth stroke, eyebrows, glasses rims) are left undecimated. Without that they smear. There are no scales. The maps are 1024², with a 4 mm cage because clothing layers are millimetres apart. The forged face normals are copied onto the low mesh, so the head keeps its soft anime shading. Output goes to `assets/models/people_hd/<id>.glb`, `_albedo.png` and `_normal.png`. The `.import` flags are the same as for the dinosaurs.

The HD models setting (Settings → Graphics → HD models, stored as `hd_dinos`) now covers characters too. `Humanoid.model_path()` returns the `people_hd` model when `DinoBuilder.use_hd` is set and all three files exist, otherwise the forged one. `tests/test_hd_models.gd` checks the characters as it checks the dinosaurs.

Review a character with `godot --path . -s res://tools/people_view.gd -- <out-dir> <id>`. Add `--forged-dinos` for the forged model. The shot numbers are fixed, so `02_face.png` is always the face.

## Emberfang benchmark additions

The theropod plan accepts optional `head_width`, `head_length` and `jaw_depth` multipliers (all default to 1.0), plus `glow_gland`. Emberfang uses these to broaden and slightly lengthen its skull, deepen its lower jaw, and place a small emissive gland on the articulated jaw, matching its existing lore. Its normal `glow` color controls the mark. Other species retain their existing shapes unless they explicitly opt in. The forge's existing `head_scale` remains independent.

The head is fused into the main SDF skin and follows the same head/jaw bones. Rigid teeth and eyes retain their existing parts and bindings. New deformation checks should include jaw open, head pitch, bite, hit and defeat at full articulation; watch the glowing gland at the jaw hinge and teeth at mouth closure for intersections.

## Animation contract

`DinoRig` remains a presentation component, not a combat state machine. Battle event playback calls its current methods and owns the wait/contact flow. Bite anticipation now recruits the hips and neck and counters with the tail before the forward snap; toe-off and subtle idle weight shift are procedural, with no animation clips or per-frame allocations added. Keep damage resolution and finisher selection in gameplay code. A visual motion change must not change returned contact times or public method signatures without coordination.

## Collection viewport profiling

The M2 Forward Mobile tour measured 44 FPS on Collection before the live turntable change. The preview now refreshes its off-screen viewport at 30 Hz while the menu remains at the normal frame rate; its displayed dimensions and 2× MSAA remain unchanged. Follow-up tours measured 45 and 44 FPS, so there is no demonstrated overall FPS gain. The lower refresh rate halves turntable render requests by configuration, but Collection remains a measured performance bottleneck requiring deeper profiling (especially the world continuing to render beneath the modal). No iPhone measurements are available.

## Dino Pack 01 features

The six species from the supplied concept sheets (`docs/concept/dino_pack_01/`) use existing body plans, with opt-in features added for their designs. Species without these features forge byte-identically to before.

| Feature | Plan | Used by | What it adds |
|---|---|---|---|
| `flame_crest: n` | theropod | Scorchcrest | n flame-shaped blades along the skull, orange to yellow (`accent2` to `spike_tip`), faintly glowing |
| `back_spikes: n`, `thumb_claw: length` | spinosaur | Tidecleaver | a dorsal spike row in place of the sail (`sail: false`), and one oversized hooked claw per hand |
| `dome_bolts: n` | pachy | Voltdome | a dome in the body colour with n glowing zigzag marks in `accent` |
| `crystals: n` | ankylo | Bouldermaul | n glowing hexagonal crystals (`glow` colour) rising from the shell |
| `plate_shape: "leaf"`, `flowers: n` | stego | Fernback | leaf-shaped plates with a midrib, and n five-petal flowers (`accent2`), one behind the eye |
| `wings: true` | raptor | Galewing | four-winged glider: a raised fan of nine flight feathers per arm, and feathers on each shin |

The sketches are 2D side views in a chibi style, so the 3D models are interpretations: proportions follow the existing body plans, not the sketches' oversized heads and stubby legs. The sketches' VFX (sparkles, water splashes, the tail-club's glowing crack) are not modelled.
