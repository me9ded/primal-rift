extends RefCounted
## XP rewards and levelling.

const DataDB = preload("res://src/core/data_db.gd")
const Stats = preload("res://src/core/stats.gd")


## XP earned for knocking out one enemy combatant.
static func xp_for_defeat(species_id: String, level: int, kind: String, is_boss: bool) -> int:
	var rarity: String = DataDB.get_species(species_id).get("rarity", "common")
	var base := float(DataDB.progression("rarity_xp", {}).get(rarity, 18))
	var xp := base * float(level) * float(DataDB.progression("xp_reward_factor", 0.6))
	if kind == "trainer":
		xp *= float(DataDB.progression("trainer_xp_multiplier", 1.5))
	if is_boss:
		xp *= float(DataDB.progression("boss_xp_multiplier", 2.0))
	return max(1, int(round(xp)))


## Adds XP to an instance. Returns {"levels": int, "old_level": int,
## "new_level": int, "new_moves": Array}.
static func add_xp(inst, amount: int) -> Dictionary:
	var old_level: int = inst.level
	var cap := Stats.max_level()
	if inst.level >= cap:
		inst.xp = 0
		return {"levels": 0, "old_level": old_level, "new_level": inst.level, "new_moves": []}
	inst.xp += max(0, amount)
	while inst.level < cap and inst.xp >= Stats.xp_to_next(inst.level):
		inst.xp -= Stats.xp_to_next(inst.level)
		inst.level += 1
	if inst.level >= cap:
		inst.xp = 0
	return {"levels": inst.level - old_level, "old_level": old_level, "new_level": inst.level,
		"new_moves": Stats.moves_unlocked_between(inst.species_id, old_level, inst.level)}


## Splits battle XP: dinosaurs that fought get the full amount, the rest of
## the team gets bench_xp_share of it. Returns per-uid results.
static func distribute(team: Array, participant_uids: Dictionary, total_xp: int) -> Dictionary:
	var share := float(DataDB.progression("bench_xp_share", 0.5))
	var out := {}
	for inst in team:
		var amount := total_xp if participant_uids.has(inst.uid) else int(round(total_xp * share))
		var r := add_xp(inst, amount)
		r["xp"] = amount
		out[inst.uid] = r
	return out
