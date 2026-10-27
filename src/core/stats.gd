extends RefCounted
## Stat growth, XP curve and level-based move unlocks.

const DataDB = preload("res://src/core/data_db.gd")


static func compute(species_id: String, level: int) -> Dictionary:
	DataDB.ensure_loaded()
	var sp := DataDB.get_species(species_id)
	var base: Dictionary = sp.get("base", {})
	var growth: Dictionary = DataDB.balance.get("growth", {})
	var out := {}
	for key in ["hp", "atk", "def", "spd"]:
		var g := float(growth.get(key, 0.07))
		out[key] = int(round(float(base.get(key, 50)) * (1.0 + g * float(level - 1))))
	out["hp"] = int(out["hp"]) + 20
	return out


static func max_level() -> int:
	return int(DataDB.progression("max_level", 30))


static func xp_to_next(level: int) -> int:
	return int(DataDB.progression("xp_base", 20)) + int(DataDB.progression("xp_per_level", 12)) * level


## Every move a dinosaur of this species knows at `level`, standards first.
static func moves_for_level(species_id: String, level: int) -> Array:
	var sp := DataDB.get_species(species_id)
	var out: Array = []
	for id in sp.get("standard", []):
		out.append(id)
	for ab in sp.get("abilities", []):
		if level >= int(ab.get("level", 1)):
			out.append(ab.get("id"))
	for key in ["signature", "ultimate"]:
		if sp.has(key) and level >= int(sp[key].get("level", 99)):
			out.append(sp[key].get("id"))
	return out


## Moves that become available when levelling from `old_level` to `new_level`.
static func moves_unlocked_between(species_id: String, old_level: int, new_level: int) -> Array:
	var before := moves_for_level(species_id, old_level)
	var out: Array = []
	for id in moves_for_level(species_id, new_level):
		if not id in before:
			out.append(id)
	return out


## Full learnset with unlock levels, for the collection screen.
static func learnset(species_id: String) -> Array:
	var sp := DataDB.get_species(species_id)
	var out: Array = []
	for id in sp.get("standard", []):
		out.append({"id": id, "level": 1, "tier": "standard"})
	for ab in sp.get("abilities", []):
		out.append({"id": ab.get("id"), "level": int(ab.get("level", 1)), "tier": "ability"})
	for key in ["signature", "ultimate"]:
		if sp.has(key):
			out.append({"id": sp[key].get("id"), "level": int(sp[key].get("level", 1)), "tier": key})
	return out
