extends RefCounted
## Everything that persists for one save: roster, team, fossils, quests, flags
## and world progress. Pure data with validation on load.

const DataDB = preload("res://src/core/data_db.gd")
const DinoInstance = preload("res://src/core/dino_instance.gd")
const FossilInventory = preload("res://src/core/fossil_inventory.gd")
const QuestLog = preload("res://src/core/quest_log.gd")
const SaveValues = preload("res://src/core/save_values.gd")
const Stats = preload("res://src/core/stats.gd")

const SAVE_VERSION := 1
const MAX_TEAM := 3

var roster: Array = []  # DinoInstance
var team: Array = []  # uids, lead first
var fossils := FossilInventory.new()
var quests := QuestLog.new()
var flags: Dictionary = {}
var dug_sites: Dictionary = {}  # site id -> true
var relics: Dictionary = {}  # amber relic id -> true
var seen_species: Dictionary = {}
var region := "hub"
var position := Vector3.ZERO
var has_position := false
var stats := {"battles_won": 0, "battles_lost": 0, "wilds_defeated": 0, "revivals": 0}
var next_uid := 1
var play_time := 0.0


func new_uid() -> String:
	var id := "d%04d" % next_uid
	next_uid += 1
	return id


func get_instance(uid: String):
	for d in roster:
		if d.uid == uid:
			return d
	return null


func team_instances() -> Array:
	var out: Array = []
	for uid in team:
		var d = get_instance(uid)
		if d:
			out.append(d)
	return out


func lead():
	var t := team_instances()
	return t[0] if t.size() > 0 else null


func add_dino(species_id: String, level: int, origin: String):
	var d = DinoInstance.new(new_uid(), species_id, clampi(level, 1, Stats.max_level()), origin)
	roster.append(d)
	seen_species[species_id] = true
	if team.size() < MAX_TEAM:
		team.append(d.uid)
	return d


## Replaces the team. 1-3 unique, owned uids. Returns false and leaves the
## team unchanged if invalid.
func set_team(uids: Array) -> bool:
	if uids.is_empty() or uids.size() > MAX_TEAM:
		return false
	var seen := {}
	for u in uids:
		if seen.has(u) or get_instance(u) == null:
			return false
		seen[u] = true
	team = uids.duplicate()
	return true


func owned_species() -> Dictionary:
	var out := {}
	for d in roster:
		out[d.species_id] = int(out.get(d.species_id, 0)) + 1
	return out


func has_flag(f: String) -> bool:
	return flags.has(f)


func set_flag(f: String) -> void:
	flags[f] = true


func average_team_level() -> int:
	var t := team_instances()
	if t.is_empty():
		return 1
	var s := 0
	for d in t:
		s += d.level
	return int(floor(float(s) / t.size()))


func to_dict() -> Dictionary:
	var r: Array = []
	for d in roster:
		r.append(d.to_dict())
	return {
		"version": SAVE_VERSION,
		"roster": r, "team": team.duplicate(), "fossils": fossils.to_dict(), "quests": quests.to_dict(),
		"flags": flags.keys(), "dug_sites": dug_sites.keys(), "relics": relics.keys(), "seen": seen_species.keys(),
		"region": region, "position": [position.x, position.y, position.z], "has_position": has_position,
		"stats": stats.duplicate(), "next_uid": next_uid, "play_time": play_time,
	}


## Validates and loads. Repairs what it can (unknown species dropped, team
## rebuilt if empty, wrongly typed values replaced by defaults). Returns ""
## on success or an error message; on error the profile is left unchanged.
func load_dict(d) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "Save is not a dictionary"
	var version := SaveValues.to_int(d.get("version"))
	if version <= 0 or version > SAVE_VERSION:
		return "Unsupported save version %d" % version
	if typeof(d.get("roster")) != TYPE_ARRAY:
		return "Save has no roster"
	var new_roster: Array = []
	var uids := {}
	for entry in d.roster:
		var inst = DinoInstance.new()
		if inst.load_dict(entry) and not uids.has(inst.uid):
			new_roster.append(inst)
			uids[inst.uid] = true
	var flag_list := _strings(d.get("flags"))
	if new_roster.is_empty() and flag_list.has("starter_revived"):
		return "Save roster is empty"
	# Nothing below can fail, so the profile only changes on success.
	roster = new_roster
	team = []
	for u in _strings(d.get("team")):
		if uids.has(u) and not u in team and team.size() < MAX_TEAM:
			team.append(u)
	if team.is_empty():
		for inst in roster.slice(0, MAX_TEAM):
			team.append(inst.uid)
	fossils = FossilInventory.new()
	fossils.load_dict(d.get("fossils", {}))
	quests = QuestLog.new()
	quests.load_dict(d.get("quests", {}))
	flags = {}
	for f in flag_list:
		flags[f] = true
	dug_sites = {}
	for s in _strings(d.get("dug_sites")):
		dug_sites[s] = true
	relics = {}
	for s in _strings(d.get("relics")):
		relics[s] = true
	seen_species = {}
	for s in _strings(d.get("seen")):
		seen_species[s] = true
	for inst in roster:
		seen_species[inst.species_id] = true
	region = SaveValues.to_str(d.get("region"), "hub")
	if DataDB.region(region).is_empty():
		region = "hub"
	position = Vector3.ZERO
	var p := SaveValues.to_array(d.get("position"))
	if p.size() == 3:
		position = Vector3(SaveValues.to_float(p[0]), SaveValues.to_float(p[1]), SaveValues.to_float(p[2]))
	has_position = SaveValues.to_bool(d.get("has_position"))
	var st := SaveValues.to_dict(d.get("stats"))
	for k in stats:
		stats[k] = max(0, SaveValues.to_int(st.get(k)))
	next_uid = max(SaveValues.to_int(d.get("next_uid"), 1), roster.size() + 1)
	# Make sure new uids never collide with loaded ones.
	while uids.has("d%04d" % next_uid):
		next_uid += 1
	play_time = max(0.0, SaveValues.to_float(d.get("play_time")))
	return ""


## The string entries of a saved list; anything else is dropped.
static func _strings(v) -> Array:
	var out: Array = []
	for x in SaveValues.to_array(v):
		if typeof(x) == TYPE_STRING:
			out.append(x)
	return out
