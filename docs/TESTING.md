# Primal Rift: Testing

## Suites

| Suite | Command | What it covers |
|---|---|---|
| Project validation | `scripts/validate.sh` (`tests/validate_project.gd`) | Every `.gd`, `.tscn`, `.gdshader` and `data/*.json` file in the project loads and compiles |
| Unit tests | `scripts/test.sh --unit-only` (`tests/run_tests.gd`) | Pure rules in `src/core`, headless, no scene tree (see below) |
| Battle scene smoke test | `godot --headless --path . -s res://tests/smoke_battle.gd` | The real 3D battle scene and HUD playing three full battles: a wild battle, the rival Juno and the final boss Hale. It checks the results screen, rewards and the `finished` signal |
| Full game smoke test | `godot --headless --path . -s res://tests/smoke_game.gd` | The real main scene from the title menu to the ending and back (see below). Uses its own save file |
| Screenshot tour | `scripts/tour.sh [dir]` (needs a display) | Windowed run of the real game that drives every major screen, saves 21 screenshots, prints FPS and memory for each and a steady-state FPS for each region |
| Model review renders | `godot --path . -s res://tools/model_view.gd -- <species> <dir>`, `tools/dino_lineup.gd`, `tools/people_view.gd`, `tools/arena_view.gd` (need a display) | Turnaround, pose and arena renders of the forged models for visual inspection |
| Balance simulator | `godot --headless --path . -s res://tools/balance_sim.gd` | Thousands of AI-vs-AI battles per species pairing; prints win rates (results in GAME_DESIGN.md) |

`scripts/test.sh` runs import, validation, unit tests and both smoke tests, and exits non-zero if any of them fail.

### Unit tests (102)

| File | Tests | Focus |
|---|---|---|
| `test_combat.gd` | 24 | The category triangle, clashes and first strike, Brace and Guard Break, element advantage, bounded level difference, seeded determinism, damage cap, Energy and cooldowns, statuses (burn, shock, guaranteed, blocked by Brace), stat floor, recoil, heal and drain, multi-hit |
| `test_battle_model.gd` | 10 | State flow and the duplicate-input guard, invalid actions rejected, every card plus Brace offered, random battles always finish, enemy switch-in after a KO, simultaneous KO is a draw, flee only from wild battles, XP participants |
| `test_ai.gd` | 8 | Always-legal choices, prediction from revealed history, tactical / wild / defensive personalities, boss phase change, taking lethal opportunities, and that the AI's choice is unaffected by the player's pending pick |
| `test_campaign.gd` | 10 | Quest chain start, region unlocks, deterministic wild rolls, boss victories advancing the story, wild drops, defeat gives nothing, dig/rival/revive quests, the full main story path |
| `test_data.gd` | 11 | Data loads; every species, the player and every NPC has a forged model; at least 12 species with valid fields; standard moves cover all three categories; move, campaign and dialogue references resolve; signatures cost Energy and have cooldowns; no two species share an identical model; every species is obtainable |
| `test_dialogue.gd` | 6 | Branch selection by flags, dialogue actions, NPC markers, trainer configs |
| `test_elements.gd` | 6 | Six elements, each with two strengths, two weaknesses and one neutral; antisymmetric matchups; multipliers; every strong pair has a written reason |
| `test_fossils.gd` | 10 | Fragment requirements by rarity, incomplete fossils can't be revived, revival consumes fragments, duplicates get unique uids, revive level, legendary lock, dig sites once, gated rare sites, team validation |
| `test_progression.gd` | 8 | XP curve, level-ups, move unlocks, XP sharing |
| `test_save.gd` | 9 | Round trip, backup on second save, corrupt main file falls back to backup, both corrupt reports an error without crashing, missing file, bad version rejected, repair of bad entries, non-dictionary rejected, settings round trip |

### Full game smoke test (45 checks)

The test starts from the title menu and covers:

- **New game and intro:** starts a new game, picks a starter and checks that the starter is revived and the game saves after the intro.
- **Regions:** travels to every region and checks the number of wild dinosaurs spawned in each.
- **Real key presses through the input map:**
  - **W** moves the player.
  - **E** next to Ranger Sol opens dialogue, which starts a side quest.
  - A wild dinosaur notices the player and charges, starting a wild battle.
  - **R** runs from that battle; the escaped wild dinosaur is stunned rather than removed, and encounter immunity applies briefly.
  - **1** plays the first card in a trainer battle, and a second press during the animation is ignored.
- **Gamepad events through the input map** (simulated, not from hardware): the left stick moves the player and **A** next to Ranger Sol opens dialogue.
- **Digging:** digging a site adds fragments.
- **Trainer battle:** plays to the end and the result is recorded.
- **Revival:** revival at the chamber consumes the fragments and returns control afterwards; modal screens pause and unpause the game.
- **Ending:** the ending dialogue leads to the credits, then back to the Station, and the post-game fossil sites appear.
- **Persistence:** saves, clears the in-memory profile, then uses **Continue** and checks that the roster, fragments, flags, dug sites and region are restored.

## Last run (2026-10-27, macOS 27, Apple M2 MacBook Air 8 GB, Godot 4.7.2 stable)

Everything below was actually executed on this machine. Output is from `scripts/test.sh`:

```
== Validate project
Validated 78 files, 0 problems
== Unit tests
102 tests, 6646 assertions, 0 failed (0.96s)
== Battle scene smoke test
case 0: Wild Tidecrest  -> result=victory action=continue rounds=4 xp=43
case 1: juno            -> result=victory action=continue rounds=15 xp=536
case 2: hale            -> result=defeat action=retreat rounds=36 xp=0
SMOKE BATTLE: PASS (3 battles)
== Full game smoke test
SMOKE GAME: PASS            (45 checks, 0 failed)
ALL CHECKS PASSED
```

**Screenshot tour (windowed, Metal, Mobile renderer, 1280×720, vsync on).** All 21 screens rendered and were inspected visually:

- Main menu, intro dialogue, starter select, revival cinematic and the Station hub
- Collection, team and pause screens
- Basin, a fossil site and the dig toast
- Basin battle: hand, reveal, attack and results
- Return to the field after a battle
- Mesa and a Mesa battle
- Caldera, the Caldera boss and the boss battle

All 14 species were also rendered from 8 angles and poses with `tools/model_view.gd` and inspected.

| Measurement | Result |
|---|---|
| Steady-state frame rate | 60 FPS (vsync cap) in Basin, Mesa and Caldera: the lowest of three one-second readings, taken after the scene settled |
| Per-screen frame rate | 53–60 FPS on most screens. Single-second dips to about 16 FPS can happen on the first frame of a new area while shaders compile |
| Static memory | Peak 305 MB |
| Video memory | Peak 345 MB |

**Measurement noise.** An earlier tour on the same day ran while other apps left only 66 MB of RAM free (2.7 GB compressed). That run showed erratic readings: a steady 9 FPS in the Caldera, 145 FPS on screens where vsync didn't hold, and a one-off 742 MB video-memory spike. None of these repeated once memory was freed. Expect lower frame rates on an 8 GB machine with heavy apps open.

## Not verified

- **Exported builds.** Export templates are not installed, so `scripts/export.sh` has never produced a build. Only `godot --path .` (the editor binary running the project) was launched.
- **Windows and Linux.** Not run at all.
- **Gamepad, partly.** An Xbox Series X controller was connected during the final tour, and the HUD switched to Xbox glyphs automatically (seen in the screenshots). The smoke test drives stick and A-button events through the input map. Nobody played with the physical controller, so feel, dead zones and the D-pad card selection in battle were not checked by hand.
- **Forward+ / Compatibility renderers, other resolutions, fullscreen toggling and HiDPI scaling:** not systematically tested.
- **A full human playthrough.** The campaign was exercised by the smoke test (which sets story flags directly to reach later regions) and by the scripted tour. Nobody played it start to finish by hand, so difficulty pacing between bosses is based on the balance simulator, not on play.
- **Audio output.** The audio files load and play without errors, but nobody listened to them during automated runs.

## Known noise in test output

Headless `-s` runs print `ObjectDB instances were leaked at exit` and `resources still in use at exit` when the script quits while the battle scene or world is still alive. These happen during engine shutdown after the test result is printed, and don't affect the result. The same warning can appear when the game is quit mid-battle.
