# Primal Rift: Architecture

## Layers

```
data/*.json ──► src/core (pure rules, RefCounted, no nodes, no autoloads)
                   ▲                     ▲
                   │ calls               │ calls
src/autoload/game.gd (session)    src/battle, src/world, src/ui (presentation)
src/autoload/audio.gd                    ▲
                   ▲                     │ screen changes
                   └──── src/main.gd (flow controller) ◄──┘
```

- **`src/core`** holds every gameplay rule. It is testable headless with no scene tree, which is what `tests/run_tests.gd` does.
- **Presentation** scripts read state from core objects and call core functions to change it. They never compute damage, XP, drops or quest progress themselves.
- **`src/main.gd`** owns what is on screen: the title menu, the current region, battles, modal screens, dialogue and the ending. World and battle scripts reach it through `Game.main`.
- **Two autoloads only:**
  - `Game`: profile, settings, saving, input map, toasts.
  - `Audio`: buses, SFX voices, music crossfade.

Scripts reference each other with `preload` constants instead of `class_name`, so headless runs don't depend on the editor's class cache.

## Core modules (src/core)

| File | Responsibility |
|---|---|
| `data_db.gd` | Loads and serves the JSON tables (static, cached) |
| `elements.gd` | Element relations and multipliers from `elements.json` |
| `stats.gd` | Stat growth, XP curve, learnsets |
| `combat/combatant.gd` | In-battle state of one dinosaur: HP, Energy, cooldowns, statuses, action legality |
| `combat/combat_rules.gd` | **The** damage formula, the category triangle and exchange resolution into an ordered event list, plus end-of-round ticks |
| `combat/enemy_ai.gd` | Utility AI with personalities and boss phase 2 |
| `combat/battle_model.gd` | Battle state machine, team switching, simultaneous KO handling, flee rules |
| `dino_instance.gd` | An owned dinosaur (separate from species data) |
| `progression.gd` | XP rewards, level-ups, XP sharing |
| `fossil_inventory.gd` | Fragment counts and revival requirements |
| `revival.gd` | Revival rules (unlock flags, fragment cost, starting level) |
| `quest_log.gd` | Quest states and objective progress from game events |
| `campaign.gd` | Region unlocks, wild rolls, digging, applying battle results and quest rewards |
| `dialogue.gd` | NPC dialogue branch selection, dialogue actions, NPC markers, trainer battle configs |
| `profile.gd` | The whole save state; versioned `to_dict` and validating, repairing `load_dict` |
| `save_system.gd` | Atomic JSON save (tmp → verify → rotate .bak → rename) and fallback to the backup |
| `settings.gd` | Settings file with defaults and clamping |

### How a battle round flows

1. `BattleScene._on_card(id)` calls `BattleModel.submit_player_action(id)`. This is rejected unless the state is `PLAYER_SELECT`.
2. The model asks `EnemyAI.choose()`, which sees only public state and past reveals. It then calls `CombatRules.resolve_exchange()` and `end_of_round()`, and its own round-end logic for faints, switch-ins and results.
3. The model returns a list of **events** (`reveal`, `outcome`, `interrupted`, `attack`, `support`, `status`, `heal`, `recoil`, `energy`, `tick`, `status_end`, `faint`, `switch_in`, `result`). By this point the state is already final.
4. `BattleScene` plays each event with the rig animations, VFX, sounds, camera moves and HUD updates. Waits are timer-based, so a missing animation can't stall the flow. Afterwards it calls `model.animation_finished()`.
5. On victory or defeat, `Campaign.apply_battle_result()` grants XP, fragments, trainer rewards, flags and quest progress exactly once. Then the game saves.

## Presentation

| Folder | Contents |
|---|---|
| `src/visual/dino_builder.gd` | Instances a species' forged, skinned GLB (`assets/models/dinos/`) with per-instance cel, outline and eye materials and attaches the rig |
| `tools/forge/` | Offline Python model forge: `sdf.py` primitives, `mesher.py` surface nets, `creature.py` painting and skinning, `plans.py` 10 body plans, `forge.py` species, `people.py` characters, `props.py` environment props, `glb.py` writer |
| `src/visual/prop_kit.gd` | Loads forged props and places them as chunked MultiMesh batches with cel, sway, crystal and rune materials |
| `src/visual/portrait.gd` | Off-screen viewport renders of dinosaurs and people for medallions, cards and dialogue, cached |
| `src/visual/dino_rig.gd` | Procedural animation: idle breathing, tail sway, walk cycle, attack styles (bite, ram, pounce, tail, stomp, breath, dive, roar, brace), hit, stagger, defeat, victory, entry, materialise |
| `src/visual/vfx.gd` | Element-styled CPUParticles3D bursts, streams, rings, lightning, auras and light flashes |
| `src/battle/battle_scene.gd` | Arena, camera work (intro sweep, over-the-shoulder, special-move close-ups, shake), event playback, rewards, rematch/retry |
| `src/battle/battle_ui.gd` | HP and Energy plates, status chips, card hand, reveal, banners, log, foe-reads panel, results |
| `src/world/world_scene.gd` | Region runtime: player, companion, NPCs and dialogue, interactables (talk / dig / gates / chamber / terminal), wild spawning and encounters, guidance beacon, revival cinematic |
| `src/world/region_builder.gd` | Static region structures: hub buildings, gates, Revival Chamber, pools, rift, fossil sites |
| `src/world/env_kit.gd` | Per-theme sky, lighting and fog. Ground shader. Forged prop scattering (each theme picks its own prop variants by prefix, e.g. `mesa_`), boundaries, pools, rifts |
| `src/world/arena_builder.gd` | Battle arenas: carved rune platform plus the theme's standing stones, ruins, cliffs, plants and landmarks (hoodoos, basalt, vents, lava) |
| `src/world/player.gd` | CharacterBody3D controller with a SpringArm3D camera (no clipping through walls), mouse / keys / pad orbit |
| `src/world/wild_dino.gd`, `companion.gd`, `humanoid.gd` | Roaming wild AI, follower, forged people with a procedural walk cycle |
| `src/ui/*` | `ui_kit.gd` design system (palette, fonts, theme, widgets), `screen.gd` modal base, and every menu and screen |

### Collision and camera

Each region has a floor plane, four boundary walls, and one static body holding a cylinder shape for every prop, building and pool. Wild dinosaurs and the companion are kinematic: they push themselves out of the same obstacle circles. The player camera is on a `SpringArm3D` with a sphere probe, so it slides in front of obstacles instead of passing through them.

## Saving

`Profile.to_dict()` → `SaveSystem.save()` writes `savegame.json.tmp`, reads it back and parses it, moves the old save to `.bak`, then renames the temp file into place.

On load, `SaveSystem.read_save()` tries the main file and then the backup, running `Profile.load_dict` as a validator. Unknown species, duplicate uids and bad team entries are repaired or dropped. An unsupported version is rejected and never loaded half-way. Fields added later (for example `relics`) are optional: a save written before they existed loads with them empty, so no version bump or migration is needed for additive fields.

`SAVE_VERSION` is 1. A future format change bumps it and adds a migration in `Profile.load_dict`.

## Performance choices (8 GB Apple Silicon target)

- Mobile renderer (Metal), MSAA 4× on medium/high quality (off on low), 2048 directional shadow atlas, fog instead of long draw distances.
- Props are MultiMesh batches, so one region is a handful of draw calls. Dinosaur meshes are cached and shared.
- CPU particles with small counts, scaled by the graphics setting.
- Audio is 22 kHz mono WAV, about 10 MB in total.
- Forged meshes are 16k–70k vertices per dinosaur and 10k–50k per person, shared between instances. Props are batched per 18 m chunk.
- Measured on the development M2 MacBook Air (8 GB): 40–60 FPS steady in the regions (vsync capped at 60) and about 306 MB peak static memory. See TESTING.md.

## Adding content

- **New species:** add an entry to `data/species.json` (stats, moves, model plan, colours, features), add its moves to `data/moves.json`, and run `python3 tools/forge/forge.py <id>`. Add it to a region's `wild_table` or a fossil site's `drops`. No code changes are needed. `tests/test_data.gd` validates references.
- **New region:** add it to `data/campaign.json` (theme, spawn, sites, NPCs, wild table, unlock flag) and a gate object in the hub. Add a theme in `env_kit.gd` if it needs a new look.
- **New quest or NPC dialogue:** `data/campaign.json` (`quests`, `npc_dialogue` with `if` flags and `actions`).
