# Primal Rift: Testing

## GitHub automation

`.github/workflows/ci.yml` runs `scripts/test.sh` on pushes and pull requests targeting `main`. This runs the asset import, project validation, unit tests, battle smoke test, full game smoke test and controller smoke test using Godot 4.7.2.

`.github/workflows/security.yml` runs OpenGrep on pushes, pull requests and weekly. It scans supported source and workflow files, saves a SARIF report as a workflow artifact, and fails the job when findings are reported. OpenGrep does not parse GDScript, so `.opengrep/rules/godot.yml` adds narrow text-pattern checks for OS command execution and dynamic expression evaluation; these checks are a baseline, not full GDScript security analysis.

GitHub Dependabot alerts and security updates are enabled for this repository. `.github/dependabot.yml` also requests weekly version updates for GitHub Actions and the Python tools dependency in `requirements.txt`. GitHub's dependency graph does not currently cover Godot/GDScript or the Godot engine version, so those still need manual review. Because this repository is private and does not have GitHub Code Security enabled, the OpenGrep SARIF is retained as a workflow artifact rather than uploaded to the Security tab.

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

### Unit tests (122)

| File | Tests | Focus |
|---|---|---|
| `test_combat.gd` | 24 | The category triangle, clashes and first strike, Brace and Guard Break, element advantage, bounded level difference, seeded determinism, damage cap, Energy and cooldowns, statuses (burn, shock, guaranteed, blocked by Brace), stat floor, recoil, heal and drain, multi-hit |
| `test_battle_model.gd` | 10 | State flow and the duplicate-input guard, invalid actions rejected, every card plus Brace offered, random battles always finish, enemy switch-in after a KO, simultaneous KO is a draw, flee only from wild battles, XP participants |
| `test_ai.gd` | 8 | Always-legal choices, prediction from revealed history, tactical / wild / defensive personalities, boss phase change, taking lethal opportunities, and that the AI's choice is unaffected by the player's pending pick |
| `test_campaign.gd` | 17 | Quest chain start, region unlocks, deterministic wild rolls, boss victories advancing the story, wild drops, defeat gives nothing, dig/rival/revive quests, the full main story path, relic rewards and level-ups, quest XP level-ups (digs, story flags, and folded into battle results), battle rewards applied once, new dinosaurs within the level range |
| `test_data.gd` | 11 | Data loads; every species, the player and every NPC has a forged model; at least 12 species with valid fields; standard moves cover all three categories; move, campaign and dialogue references resolve; signatures cost Energy and have cooldowns; no two species share an identical model; every species is obtainable |
| `test_dialogue.gd` | 6 | Branch selection by flags, dialogue actions, NPC markers, trainer configs |
| `test_elements.gd` | 6 | Six elements, each with two strengths, two weaknesses and one neutral; antisymmetric matchups; multipliers; every strong pair has a written reason |
| `test_fossils.gd` | 10 | Fragment requirements by rarity, incomplete fossils can't be revived, revival consumes fragments, duplicates get unique uids, revive level, legendary lock, dig sites once, gated rare sites, team validation |
| `test_progression.gd` | 8 | XP curve, level-ups, move unlocks, XP sharing |
| `test_save.gd` | 14 | Round trip, backup on second save, corrupt main file falls back to backup, both corrupt reports an error without crashing, missing file, bad version rejected, repair of bad entries, non-dictionary rejected, settings round trip, every field set to 12 wrongly typed values never aborts a load, wrong types fall back to defaults, a rejected save changes nothing, a corrupt main is kept aside without replacing a good backup, a newer-version save is never deleted by saving |

### Full game smoke test (48 checks)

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
- **Amber relic:** standing next to a relic offers the pickup. **E** collects it, removes it from the world and gives team XP.
- **Trainer battle:** plays to the end and the result is recorded.
- **Revival:** revival at the chamber consumes the fragments and returns control afterwards; modal screens pause and unpause the game.
- **Ending:** the ending dialogue leads to the credits, then back to the Station, and the post-game fossil sites appear.
- **Persistence:** saves, clears the in-memory profile, then uses **Continue** and checks that the roster, fragments, flags, dug sites and region are restored.

### Controller smoke test (`tests/smoke_pad.gd`)

Plays through the real main scene using only simulated Xbox controller events (no keyboard or mouse):

- Title menu has focus; **A** starts a new game; **A** advances dialogue; **D-pad** and **A** pick a starter; control returns after the revival.
- Left stick moves the player, right stick turns the camera, input inside the dead zone is ignored, **R3** recentres.
- **Y**, **View**, **RB**, **D-pad up** and **Menu** open Team, Collection, Fossils, Journal and Pause. Each has focus, keeps it while navigating, scrolls with the right stick where it overflows, and closes with **B** and unpauses.
- Settings through the pause menu: the D-pad reaches it, adjusts a slider, and **B** leaves.
- Battle: a card has focus, the D-pad changes card, **Menu** opens the battle pause and **B** resumes, **A** plays a card and the round resolves, **X** runs.
- A key press switches prompts back to the keyboard; a controller disconnect opens the pause menu.

### Touch smoke test (`tests/smoke_touch.gd`, needs a window)

Plays the real main scene with simulated `InputEventScreenTouch` / `ScreenDrag` events only (34 checks): taps through the title menu, dialogue and starter; the move stick and a camera drag with two fingers at once; partial push walks, rim push sprints, lifting releases; double-tap recentres the camera; the context action button appears next to an interactable and interacts; Map and Menu buttons open their screens and their Close / Resume buttons close them; in a battle with phone-like safe-area insets, the HUD sits inside them, MENU pauses, a tapped card plays and RUN escapes; a key press hides the touch controls. Headless Godot drops all pointer input to the GUI (even `push_input`), so `scripts/test.sh` runs this one in a window and reports it as skipped where there is no display (CI).

### Knockout finishers

`tests/test_finisher.gd` (7 tests) checks the rules in `src/core/combat/finisher_rules.gd`, that the battle model tags the deciding blow and emits `round_resolved`, `battle_decided` and `finisher_triggered` once each in that order (16 simulated battles), species `finisher` overrides, and that marking changes nothing but the tag. `tests/smoke_battle.gd` also checks the scene's `finisher_started` / `finisher_finished` signals: one of each per finisher, matching the model, reporting the skip and the mid-finisher teardown. Earlier checks: the trigger rules (only the blow that ends a battle, none for draws or status knockouts), that every species maps to an existing choreography, and replays 12 simulated battles to confirm at most one finisher each and that finding it changes no events. `tests/smoke_battle.gd` (now 5 battles) checks in the real scene that each battle finishes exactly once with at most one finisher, skips one with a controller press during its slow motion (target ends down, HP bar updated, time scale restored), and frees a battle mid slow motion (time scale restored). Every body plan's finisher was also captured frame by frame with `tools/finisher_view.gd` and inspected.

## Run with the gameplay systems work (2026-10-27, branch `claude/gameplay-systems`)

```
== Validate project
Validated 91 files, 0 problems
== Unit tests
122 tests, 8395 assertions, 0 failed (1.19s)
== Battle scene smoke test
SMOKE BATTLE: PASS (5 battles, 4 finishers)
== Full game smoke test
SMOKE GAME: PASS
== Controller smoke test
SMOKE PAD: PASS
== Touch smoke test (windowed)
SMOKE TOUCH: PASS
ALL CHECKS PASSED
```

In the two runs before this one, the touch test failed at its first tap ("a
touch switches the game to touch controls"), and failed the same way on
commit `6053c09`. The window wasn't receiving the simulated input; the run
above passed with no code change in between.

## Run with the iOS and finisher work (2026-10-27, branch `claude/ios-finishers`)

```
== Validate project
Validated 89 files, 0 problems
== Unit tests
109 tests, 7200 assertions, 0 failed (1.12s)
== Battle scene smoke test
SMOKE BATTLE: PASS (5 battles, 4 finishers)
== Full game smoke test
SMOKE GAME: PASS
== Controller smoke test
SMOKE PAD: PASS
== Touch smoke test (windowed)
SMOKE TOUCH: PASS
ALL CHECKS PASSED
```

## Last run (2026-10-27, macOS 27, Apple M2 MacBook Air 8 GB, Godot 4.7.2 stable)

Everything below was actually executed on this machine. Output is from `scripts/test.sh`:

```
== Validate project
Validated 80 files, 0 problems
== Unit tests
104 tests, 6871 assertions, 0 failed (0.91s)
== Battle scene smoke test
case 0: Wild Tidecrest  -> result=victory action=continue rounds=4 xp=43
case 1: juno            -> result=victory action=continue rounds=15 xp=536
case 2: hale            -> result=defeat action=retreat rounds=36 xp=0
SMOKE BATTLE: PASS (3 battles)
== Full game smoke test
SMOKE GAME: PASS            (48 checks, 0 failed)
== Controller smoke test
SMOKE PAD: PASS
ALL CHECKS PASSED
```

**Screenshot tour (windowed, Metal, Mobile renderer, 1280×720, vsync on).** The latest tour (25 shots, which adds the amber relic, relic toast and region map) rendered everything through the Mesa battle. Those shots were inspected, including the compact battle banners, which no longer cover the dinosaurs at the reveal or on impact. The window then stopped drawing (the screen was likely locked), so the last Caldera boss shots were skipped with a warning. The tour now reports that instead of hanging. The Caldera and boss screens come from the previous full run on the same day. The full run covered all 21 screens of the earlier tour list:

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

**Ground shader cost** (`tools/ground_profile.gd`, M2, Mobile renderer). The probe renders a full ground view with the real shader and with a flat shader that uses the same lighting, and reports the difference per 1280×720 view. Frames are drawn with `RenderingServer.force_draw(false)` plus 8 offscreen views, so vsync and macOS skipping a covered window can't hide the cost. Original shader against the optimised one, measured back to back:

| Biome | Before | After |
|---|---|---|
| Basin | 1.97 ms | 1.00 ms |
| Mesa | 2.29 ms | 1.42 ms |
| Caldera | 3.35 ms | 2.32 ms |

The cost scales with pixels: a full-screen window on a 2560×1664 display renders about 4× the pixels of 1280×720. Most of the saving needed no visual change: 2×2 instead of 3×3 cells for brush strokes (exact), and skipping the path and crack work where its contribution is zero. The rest came from fewer noise octaves in the large patch warp and in the Mesa masks, which shifts those patches slightly. Before and after renders of each biome were compared side by side. A first attempt also trimmed the Caldera hot-zone octaves, but that removed most of the glowing fissures, so the Caldera fields were kept at full detail.

**Tour reliability.** macOS skips rendering for a window that is fully covered, minimised or behind a locked screen. The tour keeps its window on top, and if no frame is drawn for 10 s it prints `TOUR warning: no frame drawn` and skips that shot. Frame-rate readings of about 145 FPS mean the window isn't presenting, and should be ignored.

**Measurement noise.** An earlier tour on the same day ran while other apps left only 66 MB of RAM free (2.7 GB compressed). That run showed erratic readings: a steady 9 FPS in the Caldera, 145 FPS on screens where vsync didn't hold, and a one-off 742 MB video-memory spike. None of these repeated once memory was freed. Expect lower frame rates on an 8 GB machine with heavy apps open.

## Not verified

- **Exported builds.** Export templates are not installed, so `scripts/export.sh` has never produced a build. Only `godot --path .` (the editor binary running the project) was launched.
- **Windows and Linux.** Not run at all.
- **iOS.** No iOS export, Xcode build or iPhone run has happened (no Xcode, export templates or signing identity on the development Mac). Touch was tested with simulated events on macOS, safe areas with simulated insets. Mobile performance was measured on the M2 at the iPhone's resolution, not on a phone. See `docs/IOS.md`.
- **Gamepad, partly.** `tests/smoke_pad.gd` drives the whole game with simulated Xbox events (see above). With a physical Xbox Series X controller (vendor 1118, product 2835) connected, a probe confirmed that real RB and LB presses reached the `menu_fossils` and `sprint` actions and that stick drift at rest stays under 0.04, inside the 0.2 default dead zone. Nobody has played a full session on the physical controller, so stick feel and vibration strength were not judged by hand.
- **Forward+ / Compatibility renderers, other resolutions, fullscreen toggling and HiDPI scaling:** not systematically tested.
- **A full human playthrough.** The campaign was exercised by the smoke test (which sets story flags directly to reach later regions) and by the scripted tour. Nobody played it start to finish by hand, so difficulty pacing between bosses is based on the balance simulator, not on play.
- **Audio output.** The audio files load and play without errors, but nobody listened to them during automated runs.

## Known noise in test output

Headless `-s` runs print `ObjectDB instances were leaked at exit` and `resources still in use at exit` when the script quits while the battle scene or world is still alive. These happen during engine shutdown after the test result is printed, and don't affect the result. The same warning can appear when the game is quit mid-battle.

## Creature benchmark check (2026-10-28)

Emberfang was regenerated through the SDF forge and reviewed through Godot's glTF importer. `scripts/test.sh` passed: 80 project files validated, 104 unit tests / 6,871 assertions, battle smoke (3 battles), full-game smoke (48 checks), and controller smoke. `tools/model_view.gd` rendered all eight review views, including head, bite, roar, walk and hit; the articulation and jaw close-up were inspected.

The 24-shot windowed tour ran on macOS, Apple M2, Godot 4.7.2, Metal Forward Mobile at 1280×720. Regions held 60 FPS after settling; Collection read 44 FPS in the first run. The 30 Hz preview refresh variant measured 45 FPS and then 44 FPS in follow-up tours, so no overall FPS gain is established. Peak reported static/video memory was 305/332 MB. The tour emits renderer RID/resource leak warnings at shutdown, as documented above. This is Mac/editor-renderer evidence only; no iPhone 16 Pro Max build or device test was performed. Captures were inspected from `/private/tmp/primal-rift-visual-after` and `/private/tmp/primal-rift-creature-after` and are not checked into the repository.
