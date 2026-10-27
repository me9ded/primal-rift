# Gameplay systems

How the gameplay rules are organised, what the 2026-10-27 audit found, and
the interfaces the presentation (visual overhaul) should use. Godot 4.7.2,
GDScript, Mobile renderer; nothing here depends on a renderer or a scene.

## Layers

| Layer | Files | Depends on |
|---|---|---|
| Data | `data/*.json` read through `src/core/data_db.gd` | nothing |
| Rules (pure, no nodes) | `src/core/**` | DataDB only |
| Session | `src/autoload/game.gd` (profile, settings, saving, notifications) | rules |
| Presentation | `src/battle/*`, `src/world/*`, `src/ui/*`, `src/visual/*` | rules, session |

Rules never call presentation. Every rule in `src/core` runs headless in
`tests/run_tests.gd` without a scene, animation or effect.

### Battle

- `combat/battle_model.gd`: the state machine
  `INTRO → PLAYER_SELECT → ENEMY_SELECT → RESOLVE → STATUS → ROUND_END →
  ANIMATE → (PLAYER_SELECT | VICTORY | DEFEAT) → REWARDS → EXIT`.
  `submit_player_action(id)` resolves a whole round and returns its events;
  every number is final at that point. Input outside `PLAYER_SELECT` returns
  `[]` (no double submits, no input during playback). `animation_finished()`
  moves on; a second call does nothing.
- `combat/combat_rules.gd`: the Power > Technique > Speed > Power triangle,
  Brace and Guard Break, clashes, the one damage formula, effects, status
  ticks, cooldowns and energy. All randomness comes from the model's seeded
  RNG, so a seed replays a battle exactly. Damage is applied in one place
  (`_strike` → `take_damage`), once per strike. A knocked-out dinosaur takes
  no further strikes or foe effects that round.
- `combat/enemy_ai.gd`: chooses before the player's pick is recorded, using
  only what the player can see.
- `combat/finisher_rules.gd`: which blow is a finisher, and which finisher a
  species performs (see below).

### Collection, progression, campaign

- `profile.gd`: roster, team (1–3 unique owned uids, through `set_team`),
  fossils, quests, flags. New dinosaurs start at level 1 to the level cap.
- `progression.gd`: XP, levels and the moves each level unlocks.
- `revival.gd`, `fossil_inventory.gd`: fragments, rarity requirements,
  species unlock flags.
- `campaign.gd`: region unlocks, wild rolls, digs, relics, battle rewards,
  quest rewards.

### Saves

`save_system.gd` writes atomically (temp file, verified, then renamed) and
keeps a backup. `profile.gd` validates and repairs on load.

## Audit findings (2026-10-27) and what was done

In priority order:

1. **Fixed: a malformed save half-loaded as a success.** A value of the
   wrong JSON type, such as `"level": [3]`, raised a script error inside
   `Profile.load_dict`. That aborted the load, which then returned `""`, so
   the half-loaded profile counted as valid. Values are now read through
   `save_values.gd`, and a rejected save leaves the profile unchanged.
   `test_save.gd` sets every top-level and nested field to 12 junk values.
2. **Fixed: saving could delete save data.** A corrupt main file was rotated
   over a good backup. A save from a newer game version, which parses but
   doesn't validate, was gone after two saves. Unloadable files are now
   moved to `<name>.unreadable-<unix time>`, and the player is told.
3. **Fixed: quest XP level-ups were never reported.** `apply_quest_rewards`
   discarded the results of `Progression.add_xp`, the same bug relic XP had.
   They are now reported after digs, revivals, dialogue and story flags, and
   battle results show the final level.
4. **Fixed: battle rewards could be applied twice.** `apply_battle_result` is
   now idempotent per model.
5. **Moved: finisher eligibility was in the presentation script.** It is now
   a core rule, plus model and scene signals.
6. **Fixed: levels outside the range.** A revival level override above the
   cap created an over-cap dinosaur. It is now clamped.

Checked and left as is (working, and covered by tests):

- The battle's state guards, clash knockouts and recoil.
- Status ticks: only Burn deals damage, so there is no double-tick case.
- The AI's information limits, draws, switch-ins and XP sharing.
- Team edits, which all go through `set_team`.

Two deliberate rules stay unchanged: an interrupted move still pays its cost
(`test_interrupted_move_still_spends_energy`), and Burn ticks in the round
it is applied.

## Finishers

A finisher is the battle's deciding blow: the first attack, in the round
that decides the battle, that knocks out the loser's last dinosaur. There is
none in a draw or after a status-tick knockout.

- It deals no extra damage and changes no result or reward. It can't be
  interrupted or countered, because the outcome was decided before playback
  starts.
- The id comes from the attacker's body plan (`FinisherRules.BY_PLAN`). A
  species can set its own with a top-level `"finisher"` field in
  `species.json`.
- Settings > Finishers (`finishers`: 0 off, 1 short, 2 full) only changes
  whether and how it is shown. The model marks it either way.

## Interfaces for presentation

Please keep these stable. They are covered by `tests/test_finisher.gd`,
`tests/smoke_battle.gd` and `tests/test_campaign.gd`.

### BattleModel (`battle_scene.model`)

| Signal / field | When | Arguments |
|---|---|---|
| `state_changed(new_state: int)` | every state change | `BattleModel.State` |
| `round_resolved(round_number: int, events: Array)` | a round resolved, before playback | the round's events |
| `battle_decided(result: String)` | the result is final (once per battle) | `"victory"`, `"defeat"`, `"draw"`, `"fled"` |
| `finisher_triggered(attacker_side, target_side, finisher_id)` | the deciding round has a finisher, after `battle_decided` | sides `"a"` (player) / `"b"` (foe) |
| `model.finisher` | after that round | `{id, attacker, target, move_id, species, index}` or `{}` |

The event that is the finisher carries `"finisher_id"`. The event types
and fields are listed in `combat_rules.gd`. Presentation reads them and
must not change HP, energy or statuses.

### Battle scene (`src/battle/battle_scene.gd`)

| Signal | Arguments | Notes |
|---|---|---|
| `finisher_started(attacker_side, target_side, finisher_id)` | as above | only when the setting shows finishers |
| `finisher_finished(finisher_id, skipped)` | `skipped`: player skipped, or the battle was freed mid-finisher | exactly once per `finisher_started` |
| `finished(outcome)` | `{result, action, summary}` | once per battle |

Use `scene.rigs`, `scene.slots`, `scene.ui` and `scene.camera` for
placement. The cinematic itself is `src/battle/finisher.gd`.
`Finisher.PRESENTATION` maps each finisher id to a reaction and to melee or
ranged. The id is also the `DinoRig.finisher()` choreography name. A new
choreography needs an id in `FinisherRules.BY_PLAN` or `species.json`, an
entry in `PRESENTATION`, and a `DinoRig.finisher()` case.
`test_every_species_has_a_finisher_style` checks all three.

### Rewards and level-ups

- `Campaign.apply_battle_result(...)` returns a summary. In
  `summary.xp[uid]`, `{xp, levels, old_level, new_level, new_moves}` covers
  battle and quest XP together.
- `collect_relic` returns `level_ups`; `apply_quest_rewards` returns
  `level_ups`, as do `dig_site(...).quest_rewards` and
  `revive(...).quest_rewards`. `Dialogue.apply_actions` returns `level_ups`,
  and `set_story_flag(profile, flag, rewards)` fills its optional
  `rewards` argument. Every list is `[{uid, old_level, new_level,
  new_moves}]`.
- `Game.announce_level_ups(level_ups)` shows them as toasts and plays the
  level-up sound.

### Saves

- `SaveSystem.save(data, path, validator)` returns `{ok, error, kept}`.
  `kept` lists unreadable files that were moved aside.
- `Game.save_game()` passes the profile validator and warns about kept
  files.

## Remaining issues

- `tests/smoke_touch.gd` is sensitive to window focus. On 2026-10-27 it
  failed at its first tap in two runs, the same way on the previous commit
  `6053c09`, then passed in the next full run with no code change. If it
  fails at "a touch switches the game to touch controls", rerun it with the
  window visible and in front before investigating.
- The visual branch `visual/art-direction-overhaul` and this branch both
  edit `assets/shaders/ground.gdshader`. This branch includes the earlier
  smoothstep fix (68f225d); the visual branch doesn't, and still has one
  reversed `smoothstep(0.3, 0.0, ...)`. Expect a merge conflict there.
- No physical-device or controller test was run for this work. The changes
  are rules and data, checked by automated tests.
