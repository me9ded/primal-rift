# Primal Rift: Assets and Licences

Primal Rift has original characters, creatures, names, story, dialogue, UI and audio. It contains **no** assets from any existing game or franchise: no ripped, extracted or sampled audio, no third-party 3D models, and no copied artwork, logos or card designs.

## Third-party files in the repository

| File | Source | Licence |
|---|---|---|
| `assets/fonts/Bungee-Regular.ttf` | github.com/google/fonts (`ofl/bungee`). © 2023 The Bungee Project Authors | SIL Open Font License 1.1 (`assets/fonts/OFL-Bungee.txt`) |
| `assets/fonts/Nunito.ttf` (variable weight) | github.com/google/fonts (`ofl/nunito`). © 2014 The Nunito Project Authors | SIL Open Font License 1.1 (`assets/fonts/OFL-Nunito.txt`) |

The engine is Godot (MIT licence) and is not bundled in the repository.

## Supplied concept art

| Files | Source | Use |
|---|---|---|
| `docs/concept/dino_pack_01/` (six PNG sprites, their SVG sources, `PACK_README.md`, `pack_dinos.json`) | "Primal Rift: Dino Pack 01", supplied by the project owner as `primal_rift_dino_pack_01.zip` (29 Oct 2026). Its README states the designs, names and element wheel are original to Primal Rift and do not reuse Dinosaur King characters | Reference only, for the 3D models of Scorchcrest, Tidecleaver, Voltdome, Bouldermaul, Fernback and Galewing. The folder has a `.gdignore`, so Godot does not import it and nothing in it ships with the game |

The pack's own battle data (stats on a 400-point scale, moves, passives, a fire/water/grass/earth/lightning/wind wheel) belongs to a different battle system and is kept for reference only. The six species in `data/species.json` keep each design's role and stat shape, at this game's stat scale, with moves from this game's move list. Their elements map fire→flame, water→tide, grass→nature, earth→stone and lightning→thunder. The game has no wind element, so Galewing is frost. The pack's 2D sprite scripts are not used. The origin of the pack's art has not been verified beyond what its README says.

## Generated in this project

| Asset | How it is made | Where |
|---|---|---|
| 20 dinosaur models | Sculpted from signed-distance shapes (ellipsoids, round cones, boxes, cut-outs) in 10 body plans: theropod, spinosaur, raptor, hadrosaur, stego, ankylo, ceratops, pachy, ptero and sauropod. Meshed with surface nets, painted per vertex (patterns, sail, frill, dome and membrane gradients, glowing stripes and cracks), skinned to a skeleton and written as GLB. Colours, patterns and features come from `data/species.json` | `tools/forge/forge.py`, `plans.py`, `creature.py` → `assets/models/dinos/` |
| HD models (all 20 species and 11 characters) | Blender 5.2.3 scripts: each design rebuilt at a finer resolution, smoothed, given smooth eyes and eyelids (dinosaurs), decimated (18k triangles per dinosaur, 24k per character), UV-unwrapped, and baked to albedo and normal maps. Same skeletons. On by default; Settings → Graphics → HD models switches back to the forged models | `tools/blender/model_forged.py`, `model_person.py` → `assets/models/dinos_hd/`, `assets/models/people_hd/`; see [CREATURE_PIPELINE.md](CREATURE_PIPELINE.md) |
| Dinosaur animation | Code-driven skeleton poses: idle breathing, tail sway, blinking, walk, attack styles, hit, defeat, victory, wing flaps | `src/visual/dino_rig.gd` |
| 11 people (player and 10 NPCs) | Same pipeline: anime proportions, tall cel eyes, clumped hair, 8 outfit styles with accessories, skinned skeleton | `tools/forge/people.py` → `assets/models/people/` |
| People animation | Procedural walk/run cycle with an idle (breathing, glances, ponytail sway) | `src/world/humanoid.gd` |
| Environment props (57) | Same pipeline plus ribbon geometry for fronds and grass. Sets for Verdant Basin (broadleaf trees, conifers, cycads, tree ferns, ruins, cliffs), the Station (lab, hangar, dome, Revival Chamber, terminal, gate, rift pedestal), Shattered Mesa (araucarias, banded buttes, hoodoos, sandstone ruins) and Ember Caldera (charred snags, basalt columns, magma vents, basalt ruins). Shared crystal clusters and dig sites | `tools/forge/props.py` → `assets/models/props/` |
| Sky, ground, pools | Shaders: anime gradient sky with clouds, painted ground with a path, organic water and lava pools with shores | `assets/shaders/`, `src/world/env_kit.gd` |
| Shaders | Written for this project: cel creature with outline, eye, prop, crystal, rune glow, ground, liquid, arena floor, portal | `assets/shaders/` |
| Portraits and card art | Rendered at runtime from the 3D models in an off-screen viewport | `src/visual/portrait.gd` |
| Visual effects | CPUParticles3D, light flashes, procedural lightning | `src/visual/vfx.gd` |
| Sound effects (36) | Synthesised from oscillators, filtered noise and envelopes | `tools/make_audio.py` → `assets/audio/sfx/` |
| Music loops (6: menu, hub, field, field_dark, battle, boss) | Step-sequenced chords, bass, lead and drums synthesised in the same script | `tools/make_audio.py` → `assets/audio/music/` |
| Icon | Hand-written SVG | `icon.svg` |
| UI | Godot controls styled in code; no image assets. Xbox-style and keyboard button glyphs are drawn in code | `src/ui/ui_kit.gd` |

Regenerate everything (deterministic output, needs Python 3 + numpy):

```bash
scripts/forge.sh            # dinosaurs, people and props, then re-import (about 1 minute)
scripts/forge.sh dinos      # or just one part: dinos, people, props
python3 tools/forge/forge.py emberfang tidecrest   # individual species
python3 tools/make_audio.py
```

The current dinosaur source, skeleton contract, review renders and Emberfang benchmark feature controls are documented in [CREATURE_PIPELINE.md](CREATURE_PIPELINE.md).

The generated GLBs are checked in (about 93 MB), so the game runs without Python. `tests/test_data.gd` fails if any species, the player or an NPC has no forged model.

## Licensed asset search

The art direction asked for available licensed assets to be investigated. Openly licensed sources (OpenGameArt and CC0 collections) had very few rigged, stylised dinosaurs; the closest was a CC0 dragon, not a dinosaur. Paid marketplace packs (CGTrader, Superhive) would need to be bought and their licences checked before they could be redistributed in this repository. They would also not share one consistent style or rig. No third-party models were adopted. All models come from the project's own forge, which gives every creature, character and prop one consistent style and one rig contract.

## A note on quality

The models are deliberate stylised sculpts, each with an anime head and eyes, rigged limbs and family features (sails, plates, frills, domes, wings, clubs, feathers), but they are **generated, not hand-sculpted or hand-animated by an artist**. Compared with production art:

- Topology is a dense uniform mesh (16k–70k vertices per dinosaur) instead of artist retopology.
- Skin detail is vertex colour, not textures (the HD remakes add baked albedo and normal maps, still generated, not hand-painted).
- Animation is procedural, not keyframed.

A production release could replace any GLB with an authored model that keeps the same bone names (see `src/visual/dino_rig.gd`) without code changes. The synthesised audio is original and functional, not studio-produced.
