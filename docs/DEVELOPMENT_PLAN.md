# Primal Rift: Development Plan

## Environment (inspected 2026-10-26)

| Item | Finding |
|---|---|
| OS / hardware | macOS 27.0.1, Apple Silicon (arm64), 8 GB RAM |
| Disk | ~13 GB free (94% used), so no export templates downloaded by default |
| Engine | Godot 4.7.2 stable, installed with `brew install --cask godot` (`/opt/homebrew/bin/godot`) |
| Tooling | git, Python 3 + numpy (used offline to synthesise original audio), Node |
| Repository | Empty. The project lives in `~/primal-rift` because the working directory was the home folder. |
| Export templates | Not installed (they are ~1 GB). Presets are provided; see README. |

## Architecture decisions

- **Engine:** Godot 4.7, GDScript, Mobile renderer (Metal on macOS). It's lighter than Forward+ on an 8 GB MacBook Air and still supports fog, glow and shadows.
- **Pure logic in `src/core`.** Combat rules, the battle state machine, AI, progression, fossils, revival, quests and saves are `RefCounted` scripts. They don't use autoloads or nodes, so the headless test runner can test them without a 3D world.
- **Data-driven.** Species, moves, elements, statuses, balance constants, regions, trainers, quests and dialogue are JSON files in `data/`. Battle logic is never duplicated per species.
- **Scenes built in code.** Scenes are assembled from reusable builder scripts (dinosaur builder, region builder, UI kit) rather than large hand-written `.tscn` files. The few `.tscn` files are entry points. This keeps scene construction diffable and testable.
- **Forged art (anime 3D direction).** The project's own Python forge (`tools/forge/`) generates all 3D models: dinosaurs, people and props. It sculpts signed-distance shapes, meshes them, paints vertex colours, skins them to a skeleton and writes GLB files. Cel shaders with controlled outlines, expressive eyes and an anime sky give one consistent look. Animation is procedural on the skeletons: idle, walk, attack styles, hit, defeat, victory and revival.
- **Original audio** is synthesised by `tools/make_audio.py`. Nothing is sampled or downloaded.
- **Preloads, not `class_name`.** Scripts reference each other with `preload` constants, so headless runs don't depend on the editor's global class cache.

## Phases and status

| Phase | Scope | Status |
|---|---|---|
| 1. Foundation | Project, input map, folders, main scene, menu shell | Done |
| 2. Combat slice | Rules, state machine, AI, arena, cards, animation, victory and defeat, rematch | Done |
| 3. Collection | Instances, roster and team, fossils, revival, XP, save/load | Done |
| 4. Campaign | Hub, 3 regions, NPCs, rivals, 3 bosses, quests, unlocks, ending | Done |
| 5. Presentation | Toon shading, VFX, camera work, audio, settings, credits | Done |
| 5b. Art direction (anime 3D) | Vertical slice first (Emberfang, Tidecrest, Verdant Basin, one battle), then all 14 species, 11 people, Station, Mesa and Caldera prop sets, blue-and-gold UI with portraits and Xbox prompts | Done; visual acceptance check below |
| 6. Verification | Automated tests, scene smoke tests, screenshot tour, docs | Done on macOS / Apple Silicon only. Exports not built (no templates) |

"Done" means implemented and exercised by the automated tests or the screenshot tour described in [TESTING.md](TESTING.md). It does not mean the game has had a full human playtest.

## Known issues and limitations

- **Generated, not artist-made, art.** Every model is a stylised sculpt from the forge, not hand-modelled, textured or keyframed by an artist (see ASSETS.md). The audio is synthesised and functional, not studio quality.
- **Controller feel is only partly hand-tested.** Every screen is reachable and usable with an Xbox controller (simulated end-to-end in `tests/smoke_pad.gd`), and a physical Xbox Series X controller was read correctly (RB, LB and stick rest drift checked by pressing buttons). A full play session on the physical controller has not been done. Controls cannot be rebound yet.
- **Not profiled on lower-end hardware.** The only test machine is an M2. The procedural ground shader costs 1.0–2.3 ms per 1280×720 view there, after optimisation (see TESTING.md). A GPU several times slower would spend proportionally more, and nothing in-game lowers that cost yet (no low-quality terrain mode).
- **No exported build.** Export templates were not installed, so the export presets have never been run. Windows, Linux and gamepad are untested.
- **Full heal between battles.** Dinosaurs recover fully after every battle. That keeps encounters simple but removes attrition as a resource.
- **Battles cannot be saved mid-fight.** The in-battle pause menu offers Resume, Settings and Quit to Title. Quitting (or closing the window) mid-battle keeps progress up to the start of that battle; the unfinished battle is discarded.
- **Status chips have no tooltips.** Status effects are explained in the battle log and GAME_DESIGN.md, but hovering a chip shows nothing.
- **Toasts can overlap modal screens.** A toast such as "Progress saved" may briefly draw over an open menu.
- **Exit-time warnings.** Quitting while a battle or region is loaded prints Godot's "ObjectDB instances leaked" / "resources still in use" warnings on shutdown. They don't affect saves.
- **Balance.** In the balance simulator, Rippletooth wins only about 34% of its battles against the Basin rival Kit's team. A Rippletooth starter may need to train or switch before that fight.
- **Frame rate dips.** The Collection screen drops to about 44 FPS on an M2 while its 3D preview is shown. The first visit to a region can hitch briefly while shaders compile.

## Visual acceptance check (art direction)

The art direction set six criteria to check in the running game before scaling up. They were checked first on the vertical slice and again on screenshots of the full game (tour and model renders, 2026-10-27):

| Criterion | Result |
|---|---|
| Anime-inspired, not photorealistic | Met: cel bands, outlines, large expressive eyes, gradient anime skies |
| Vivid colours and readable silhouettes | Met: each of the 14 species has its own palette and family silhouette (sail, plates, frill, dome, wings, club) |
| Polished prehistoric environments | Met for all four areas, each with its own prop set. Ground surfaces use a painted terrain shader per biome (grass strokes, cracked earth and sand ripples, ash with ember-lit fissures) |
| Cards and effects carry the arcade identity | Met: element-framed cards with rendered art, wind-ups, impact flashes, signature-move cameras |
| No doodle or placeholder look | Met: the primitive dinosaur builder was removed. The primitive person fallback is never reached, because a test requires a forged model for every character |
| Consistent across gameplay, menus and collection | Met: the same models render the portraits, card art, menus and world |

This is a judgment from inspecting screenshots, not a user study.
