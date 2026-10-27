# Primal Rift: Game Design

## Premise

Three weeks ago, glowing tears called **rifts** opened across Ridgeback Valley. Wherever a rift opens, fossils begin to hum, and with the right energy a humming fossil can be *revived*. Professor Amara Okoye's **Rift Research Station** studies this carefully. Dr. Corvin Hale's **Cinder Syndicate** pumps rift energy out of the ground, trying to force the Caldera rift open and revive an apex predator. The player is the Station's new field tamer.

Theme: the past is a memory that should be woken gently, not forced open. All names, characters, creatures and story are original.

## Core loop

Explore → dig fossil sites and win wild battles for fragments → revive dinosaurs at the Station → build a team of three → beat rivals and bosses to open new regions → reach the ending → post-game collection.

## Battle system

Every round, both sides secretly choose one card from their hand. The cards are revealed together, then the exchange resolves. All randomness comes from one seeded `RandomNumberGenerator`, so a battle seed plus the inputs fully reproduce a fight.

### Card categories (the triangle)

| Matchup | Result |
|---|---|
| **Power** vs Technique | Power wins: "it smashed straight through the trick" |
| **Technique** vs Speed | Technique wins: "it turned the rush into an opening" |
| **Speed** vs Power | Speed wins: "it struck before the heavy blow landed" |
| Same category | **Clash**: both attacks land at ×0.6, the faster one first (First Strike, then SPD, then a coin flip) |
| Attack vs **Brace** | The bracer takes ×0.4 damage, gains 2 Energy and ignores the attack's status effects |
| Guard Break move vs Brace | The brace is smashed: ×1.15 damage and no Energy gain |
| Brace vs Brace | Standoff: both gain 2 Energy |

The winner of a category exchange strikes at full force. The loser's card is **interrupted**: it is still paid for, but it has no effect.

### Card properties

Every card shows its name, category, element, power or effect summary, Energy cost, cooldown, tier (standard / ability / signature / ultimate) and special properties: Guard Break, First Strike, multi-hit, high crit, and status, heal, drain, recoil or Energy effects. Hovering or focusing a card shows the full description and what its category beats. Unusable cards show why ("Needs 6 Energy", "Cooldown 2").

- **Energy:** start 3, max 10, +2 regenerated per round (Shocked: +1). Brace gives +2.
- **Cooldowns** start after use. Standard moves and Brace are free and never on cooldown, so a legal choice always exists.

### Damage formula (src/core/combat/combat_rules.gd, the only place it exists)

```
damage = power × (ATK / DEF) × damage_scale × level_factor × element_mult
              × mode_mult × crit_mult × variance
clamped to [min_damage, max_hit_fraction × defender max HP]
```

| Term | Value (data/balance.json) |
|---|---|
| damage_scale | 0.68 |
| level_factor | 1 + 0.03 × (attacker level − defender level), clamped 0.75–1.3 |
| element_mult | strong 1.4, weak 0.7, same element 0.9, neutral or elementless 1.0 |
| mode_mult | full 1.0, clash 0.6, braced 0.4, guard broken 1.15 |
| crit | 6% base (+ move crit bonus, + Focus 25%), ×1.5. Never on a braced hit |
| variance | ×0.92–1.08 |
| stats | ATK/DEF/SPD include status modifiers, floored at 40% of base |
| cap | one hit can't exceed 60% of the defender's max HP |

After every hit, the battle explains it: "SUPER EFFECTIVE · Tide douses Flame (×1.4) · Clash: reduced force", critical hits, level advantage, and so on.

### Elements

Six elements, each **strong against two**, **weak to two** and **neutral to one**. It is not a single cycle:

| Attacker ↓ beats → | |
|---|---|
| Tide | Flame, Frost |
| Flame | Frost, Nature |
| Frost | Nature, Stone |
| Nature | Stone, Thunder |
| Stone | Thunder, Tide |
| Thunder | Tide, Flame |

Neutral pairs: Tide–Nature, Flame–Stone, Frost–Thunder. The matrix, multipliers and flavour reasons all live in `data/elements.json`.

### Status effects (data/balance.json)

| Status | Effect |
|---|---|
| Burn | 6% max HP damage per round, 3 rounds |
| Soaked | DEF −20%, SPD −10%, 2 rounds |
| Shocked | SPD −30%, Energy regen −1, 2 rounds |
| Chilled | ATK −20%, 2 rounds |
| Regrowth | heal 5% max HP per round, 3 rounds |
| ATK/DEF/SPD Up | +25% / +30% / +30%, 3 rounds |
| Focus | crit chance +25%, 2 rounds |
| ATK/DEF/SPD Down | −20% / −25% / −30%, 2 rounds |

### Battle state machine (src/core/combat/battle_model.gd)

`INTRO → PLAYER_SELECT → ENEMY_SELECT → RESOLVE → STATUS → ROUND_END → ANIMATE → (PLAYER_SELECT | VICTORY | DEFEAT) → REWARDS → EXIT`

- Input is accepted only in `PLAYER_SELECT`. A second click, key press or mid-animation press returns no events and does nothing.
- The AI chooses **before** the player's card is recorded anywhere it can read.
- **Simultaneous knockout:** if both sides lose their last dinosaur in the same round, the result is a draw, treated as a loss for rewards.
- When a dinosaur faints, the next healthy one is sent in automatically.
- Trainer battles can't be fled. Wild battles can (Run).
- Results screen: XP per dinosaur, level-ups, newly learned moves, fragments, quests and story unlocks. Buttons: Continue and Rematch (rematch-able rivals) after a win, Retry and Retreat after a loss.
- Teams are fully healed between battles. This is an arcade-style design choice that keeps runs short.

### Enemy AI (src/core/combat/enemy_ai.gd)

Utility scoring over every legal action, using **only information the player can also see**: HP, Energy, statuses, stats, cooldowns and the player's *previously revealed* categories. The AI predicts the player's next category from a recency-weighted history and scores each option on expected damage dealt and taken, Energy cost, healing value and status value. It then picks with a softmax, or with argmax when no RNG is supplied, for tests.

| Personality | Behaviour |
|---|---|
| Wild | Loosely random, weak prediction |
| Aggressive | Values damage dealt, cares less about damage taken (Kit, Vex) |
| Tactical | Strong pattern reading, balanced (Juno) |
| Defensive | Values damage avoided and healing (Moss, Brask) |
| Boss | Strong prediction. **Phase 2** when its last dinosaur drops below 50% HP: more aggressive and more decisive (Hale) |

The AI does not cheat. Unit tests check that its choice is identical whatever the player picks this round, and that it never selects an unaffordable card.

## Species (data/species.json)

Fourteen original species. Each has an element, a rarity, base stats, three standard moves, two species abilities (unlocked by level), a signature move, an ultimate (rare and legendary only), lore, a discovery hint and a procedural model description (body plan, colours, features).

| Species | Element | Rarity | Role | Abilities | Signature | Ultimate |
|---|---|---|---|---|---|---|
| Emberfang | Flame | common | Fast predator | Cinder Pounce (Lv1), Smolder Roar (Lv3) | Inferno Rush (Lv5) | – |
| Rippletooth | Tide | common | Balanced fighter | Riptide Snap (Lv1), Undertow (Lv3) | Tsunami Sail (Lv5) | – |
| Mossback | Nature | common | Defensive tank | Bramble Lash (Lv1), Thorn Plates (Lv3) | Overgrowth (Lv5) | – |
| Voltclaw | Thunder | uncommon | Agile ambush hunter | Static Leap (Lv1), Arc Feint (Lv4) | Storm Talons (Lv6) | – |
| Cragshell | Stone | uncommon | Armoured wall | Club Crash (Lv1), Bastion (Lv4) | Rockslide Club (Lv6) | – |
| Rimehorn | Frost | uncommon | Heavy bruiser | Frost Charge (Lv1), Glacial Wall (Lv4) | Avalanche Horn (Lv6) | – |
| Thornfrill | Nature | rare | High-damage specialist | Briar Charge (Lv1), Spore Burst (Lv4) | Verdant Impaler (Lv7) | Worldroot Crown (Lv12) |
| Tidecrest | Tide | common | Support healer | Spray Burst (Lv1), Resonant Call (Lv3) | Harmonic Wave (Lv5) | – |
| Boulderdome | Stone | uncommon | High-damage specialist | Dome Dash (Lv1), Steel Skull (Lv4) | Meteor Headbutt (Lv6) | – |
| Skyrend | Thunder | rare | Fast striker | Thunder Dive (Lv1), Gale Feint (Lv4) | Skybreaker (Lv7) | Tempest Crown (Lv12) |
| Frostlurker | Frost | uncommon | Agile ambush hunter | Ice Ambush (Lv1), Whiteout (Lv4) | Shatter Fang (Lv6) | – |
| Verdantitan | Nature | rare | Colossal tank | Trunk Stomp (Lv1), Canopy Shelter (Lv4) | Earthquake Stride (Lv7) | Ancient Bloom (Lv12) |
| Ashmaw | Flame | uncommon | Defensive bruiser | Ember Club (Lv1), Magma Shell (Lv4) | Caldera Crash (Lv6) | – |
| Pyrothrax | Flame | legendary | Apex legend | Molten Jaws (Lv1), Apex Roar (Lv4) | Rift Inferno (Lv7) | Extinction Flare (Lv12) |

57 moves in total (`data/moves.json`): Brace, ten shared standard moves and the species moves above.

**Species vs instances.** Species data is read-only. The player owns *instances* (`src/core/dino_instance.gd`), each with a uid, species, nickname, level, XP, origin and wins. Duplicates of a species are separate instances.

## Progression

- **Stats:** `base × (1 + growth × (level − 1))` (HP +20). Growth per level: HP 8.5%, ATK 7%, DEF 7%, SPD 5%.
- **XP to next level:** 20 + 12 × level, max level 30.
- **XP reward per defeated enemy:** rarity base (18/22/28/40) × level × 0.6, ×1.5 for trainers, ×2 for bosses. Dinosaurs that fought get the full amount. Benched team members get 50%.
- **Moves unlock by level** (see table). The results screen announces each new move.
- **Fossils:** fragments required to revive are 3 (common), 4 (uncommon), 5 (rare) and 6 (legendary). Sources:
  - each fossil site can be dug once;
  - each defeated wild dinosaur gives 1 fragment of its species, with a 30% chance of a second;
  - first wins against trainers give fixed fragment rewards;
  - quest rewards.
- **Revival:** only at the Station's Revival Chamber. It consumes a complete set and plays a cinematic. The new dinosaur's level is max(5, team average − 1), so late revivals stay useful. Pyrothrax can only be revived after the ending (`unlock_flag`).
- **Team:** 1–3 dinosaurs. The lead follows you in the field and fights first.

## Campaign (data/campaign.json)

| Area | Levels | Content |
|---|---|---|
| Rift Research Station (hub) | – | Prof. Okoye, Pip, Revival Chamber, Team Terminal, three region gates |
| Verdant Basin | 3–6 | 8 fossil sites (1 rare), Ranger Sol, rival Kit, **boss Juno** |
| Shattered Mesa | 8–12 | Opens after Juno. 8 sites (1 rare), Old Moss (rival), **boss Foreman Brask** at the drilling rig |
| Ember Caldera | 14–18 | Opens after Brask. 7 sites (1 rare) + 2 post-game Pyrothrax sites, Scout Rae, rival Vex, **final boss Dr. Corvin Hale** |

**Main quests:** Wake the Past (revive your starter) → Basin Readings (beat Juno) → Shattered Signals (beat Brask) → Heart of the Caldera (beat Hale) → ending dialogue and credits.

**Side quests:**

| Quest | Given by | Objective |
|---|---|---|
| Field Samples | Sol | Dig 3 Basin sites |
| Prospector's Bet | Moss | Defeat 3 wild Mesa dinosaurs |
| Cold Case | Pip | Revive any Frost dinosaur |
| Rival Circuit | Okoye | Beat Kit, Moss and Vex |
| Vent Survey | Rae | Dig 3 Caldera sites |

Every side quest rewards fragments and team XP.

**Amber relics (exploration rewards):** each field region hides four amber relics off the main paths, near its edges. They have no beacon and are not shown on the map until found. Each relic gives one fossil fragment of a regional species and team XP (Basin 40, Mesa 70, Caldera 110). Finding all four in a region adds a set bonus: Basin a Verdantitan fragment + 150 XP, Mesa a Skyrend fragment + 250 XP, Caldera a Thornfrill fragment + 400 XP. Progress shows on the HUD region plate and in the Journal.

**Map (M / D-pad down):** a top-down plan of the current area showing your position and heading, people, fossil sites (open, rare, excavated), gates, wild dinosaurs, the main objective and the relics already found.

**Guidance:** NPC markers show "?" for a new quest and "!" for an available challenge. A golden light pillar marks the current main objective (the boss in its region, or the right gate at the Station). The HUD tracker lists active quests and objective progress.

**Bosses:** Juno (tactical, 2 dinosaurs), Brask (defensive, 3), Hale (boss AI with phase 2, 3 including Pyrothrax). The final victory sets `game_complete`, plays the ending and credits, then returns you to the Station for the post-game.

## Balance

`tools/balance_sim.gd` plays thousands of headless battles with a tactical stand-in player. Last tuning results with level-appropriate teams: Kit 34–98% depending on starter, Juno 74–100%, Moss ~30%, Brask ~46%, Vex ~40%, Hale ~26%. Later fights are meant to need good reads and a team suited to their elements. All balance values live in `data/balance.json`.
