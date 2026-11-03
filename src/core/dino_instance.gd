extends RefCounted
## One owned dinosaur. Species data stays in DataDB; this holds only what is
## unique to the individual, so many instances of one species never collide.

const DataDB = preload("res://src/core/data_db.gd")
const Stats = preload("res://src/core/stats.gd")
const SaveValues = preload("res://src/core/save_values.gd")

var uid := ""
var species_id := ""
var nickname := ""
var level := 1
var xp := 0
var origin := ""  # "starter", "revival", ...
var battles_won := 0


func _init(p_uid: String = "", p_species: String = "", p_level: int = 1, p_origin: String = "") -> void:
	uid = p_uid
	species_id = p_species
	level = p_level
	origin = p_origin


func species() -> Dictionary:
	return DataDB.get_species(species_id)


func display_name() -> String:
	return nickname if nickname != "" else species().get("name", species_id)


func stats() -> Dictionary:
	return Stats.compute(species_id, level)


func to_dict() -> Dictionary:
	return {"uid": uid, "species": species_id, "nickname": nickname, "level": level, "xp": xp,
		"origin": origin, "battles_won": battles_won}


## Loads from a save dictionary. Returns false if the data is unusable.
func load_dict(d) -> bool:
	if typeof(d) != TYPE_DICTIONARY:
		return false
	var sp := SaveValues.to_str(d.get("species"))
	if sp == "" or DataDB.get_species(sp).is_empty():
		return false
	var id := SaveValues.to_str(d.get("uid"))
	if id == "":
		return false
	uid = id
	species_id = sp
	nickname = SaveValues.to_str(d.get("nickname"))
	level = clampi(SaveValues.to_int(d.get("level"), 1), 1, Stats.max_level())
	xp = max(0, SaveValues.to_int(d.get("xp")))
	origin = SaveValues.to_str(d.get("origin"))
	battles_won = max(0, SaveValues.to_int(d.get("battles_won")))
	return true
