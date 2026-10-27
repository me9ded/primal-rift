# Primal Rift

An original 3D dinosaur-collecting arcade battle adventure built with Godot 4.

Explore three regions and dig glowing fossil sites. Revive dinosaurs at the Rift Research Station, then battle wild dinosaurs and rival tamers. Every round is a card-based Power / Speed / Technique exchange with elemental matchups. Finally, stop Dr. Corvin Hale from forcing the Caldera rift open.

All characters, creatures, story, models, music and sound effects are original to this project. The look is colourful, anime-inspired 3D with cel shading. Every dinosaur, character and prop is sculpted, rigged and painted by the project's own model forge (`tools/forge/`), and the audio is synthesised by a script. See [docs/ASSETS.md](docs/ASSETS.md).

## Requirements

- **Godot 4.7** (developed and tested with 4.7.2 stable). On macOS: `brew install --cask godot`.
- Python 3 with the packages in `requirements.txt`, only if you want to regenerate the models (`scripts/forge.sh`) or the audio. Install them with `python3 -m pip install -r requirements.txt`. The generated files are already in the repo.

## Launch

```bash
scripts/run.sh            # imports assets on first run, then starts the game
# or
godot --path .
```

You can also open `project.godot` in the Godot editor and press **Play** (F5).

## How to play

| Action | Keyboard / mouse | Gamepad |
|---|---|---|
| Move | WASD / arrow keys | Left stick |
| Sprint | Shift | LB |
| Camera | Drag with mouse, scroll to zoom, J / L (I / K tilt), trackpad pan | Right stick |
| Recentre camera | V | R3 (click right stick) |
| Interact / talk / advance dialogue | E or Enter (Space also advances dialogue) | A |
| Dig a fossil site | Hold E | Hold A |
| Back / close a menu | Esc | B |
| Pause menu (also inside battles) | Esc or P | Menu |
| Team / Collection / Fossils / Journal | T / C / F / Q | Y / View / RB / D-pad up |
| Region map | M | D-pad down |
| Play attack card in battle | 1–8, or click, or arrows + Enter | D-pad + A |
| Run from a wild battle | R or the Run button | X |

Button prompts follow the device you last touched. Settings has a Controller section (prompt style, stick dead zone, stick camera speed, vibration) and a **Reduced effects** toggle that removes hit-stop, FOV punches and dims flashes. Unplugging the controller during play opens the pause menu.

1. **Start a new game.** Professor Okoye asks you to choose one of three fossils (Emberfang, Rippletooth or Mossback). It is revived in the Revival Chamber.
2. **Explore.** Gates at the back of the Station lead to Verdant Basin. The Shattered Mesa and Ember Caldera gates open as the story advances. A golden light pillar marks your current main objective.
3. **Battle.** Every round, both sides secretly pick a card:
   - **Power beats Technique, Technique beats Speed, Speed beats Power.** The winner strikes at full force and the loser is interrupted.
   - The same category is a **Clash**: both hit at reduced force, faster first.
   - **Brace** blocks 60% of the damage and gains Energy, but **Guard Break** moves smash through it.
   - Special cards cost Energy and have cooldowns. Elements matter: each element is strong against two others and weak to two.
   - The "Foe's recent picks" panel shows what the opponent revealed, which is the same information the AI uses about you.
4. **Collect.** Dig sites (hold E) and beat wild dinosaurs for fossil fragments. Each region also hides four amber relics off the beaten path; they give fragments and XP, and a full set adds a rare fragment. Bring complete sets to the Revival Chamber at the Station. Duplicates are allowed. Manage up to three battlers at the Team Terminal or with T.
5. **Progress.** Dinosaurs gain XP, level up and learn their abilities, signature move and, for rare species, an ultimate. Defeat Juno (Basin), Foreman Brask (Mesa) and Dr. Hale (Caldera) to reach the ending. Side quests and rival rematches give extra fragments and XP. After the ending, a post-game fossil appears.

**Saving.** The game saves automatically when you travel, finish a battle, dig or revive. You can also save from the pause menu. Choose **Continue** on the title screen to resume where you left off. Saves are written atomically, with a backup copy, to `user://savegame.json`:
- macOS: `~/Library/Application Support/Godot/app_userdata/Primal Rift/`
- Windows: `%APPDATA%\Godot\app_userdata\Primal Rift\`
- Linux: `~/.local/share/godot/app_userdata/Primal Rift/`

## Tests

```bash
scripts/test.sh             # import + validation + unit tests + headless scene smoke tests
scripts/test.sh --unit-only # skip the slower scene smoke tests
scripts/test.sh combat      # only unit tests whose file or name contains "combat"
scripts/validate.sh         # just check that every script/scene/shader/JSON loads
scripts/tour.sh build/tour  # windowed: plays an automated tour and saves screenshots
```

See [docs/TESTING.md](docs/TESTING.md) for what each suite covers and what was actually run.

## Export

Exporting needs the Godot **export templates** for the exact engine version (Editor → Manage Export Templates, about 1 GB). They were **not** installed on the development machine, so no exported build has been produced or tested. Presets for macOS, Windows and Linux are in `export_presets.cfg`.

```bash
scripts/export.sh macos     # build/macos/PrimalRift.zip
scripts/export.sh windows   # build/windows/PrimalRift.exe
scripts/export.sh linux     # build/linux/PrimalRift.x86_64
scripts/export.sh all
```

The macOS preset uses ad-hoc signing and is not notarised. Gatekeeper will ask for confirmation on other machines.

## Project layout

```
data/        JSON game data: species, moves, elements, balance, campaign
src/core/    pure rules (no nodes): combat, AI, progression, fossils, quests, saves
src/battle/  3D battle scene and battle HUD
src/world/   regions, player, companion, wild dinosaurs, NPC humanoids, environment kit
src/visual/  dinosaur builder, animation rig, portraits, props, VFX
src/ui/      UI kit (theme), menus and screens
src/autoload/ Game (profile, settings, saving, input map) and Audio
src/main.gd  screen flow controller
tests/       unit tests, smoke tests, project validator
tools/       model forge (tools/forge/), audio generator, balance simulator, review renderers
docs/        design, architecture, assets, testing, development plan
```

## Documentation

- [docs/GAME_DESIGN.md](docs/GAME_DESIGN.md): rules, formula, elements, species, campaign
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): code structure and data flow
- [docs/ASSETS.md](docs/ASSETS.md): every asset and its origin and licence
- [docs/TESTING.md](docs/TESTING.md): test suites, results and verification limits
- [docs/DEVELOPMENT_PLAN.md](docs/DEVELOPMENT_PLAN.md): phases, status and known issues
