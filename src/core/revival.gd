extends RefCounted
## Revival: turns a complete set of fossil fragments into a new dinosaur.

const DataDB = preload("res://src/core/data_db.gd")


## Level a newly revived dinosaur starts at, so new revivals stay useful.
static func revive_level(profile) -> int:
	var floor_level := int(DataDB.progression("revive_min_level", 5))
	return max(floor_level, profile.average_team_level() - 1)


## {"ok": bool, "reason": String, "instance": DinoInstance or null}
static func revive(profile, species_id: String, level_override: int = -1) -> Dictionary:
	var sp := DataDB.get_species(species_id)
	if sp.is_empty():
		return {"ok": false, "reason": "Unknown species.", "instance": null}
	var unlock: String = sp.get("unlock_flag", "")
	if unlock != "" and not profile.has_flag(unlock):
		return {"ok": false, "reason": "The fossil is unstable. It can't be revived yet.", "instance": null}
	var have: int = profile.fossils.count(species_id)
	var need: int = profile.fossils.required(species_id)
	if have < need:
		return {"ok": false, "reason": "Incomplete fossil: %d of %d fragments." % [have, need], "instance": null}
	if not profile.fossils.consume_for_revival(species_id):
		return {"ok": false, "reason": "Fragments could not be used.", "instance": null}
	var level := level_override if level_override > 0 else revive_level(profile)
	var inst = profile.add_dino(species_id, level, "revival")
	profile.stats.revivals = int(profile.stats.get("revivals", 0)) + 1
	return {"ok": true, "reason": "", "instance": inst}
