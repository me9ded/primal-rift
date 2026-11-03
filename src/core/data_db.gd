extends RefCounted
## Static access to every JSON data table. Logic scripts and tests read game data
## through this script, so nothing in src/core depends on autoloads or nodes.

const PATHS := {
	"species": "res://data/species.json",
	"moves": "res://data/moves.json",
	"elements": "res://data/elements.json",
	"balance": "res://data/balance.json",
	"campaign": "res://data/campaign.json",
}

static var _loaded := false
static var species: Dictionary = {}
static var moves: Dictionary = {}
static var elements: Dictionary = {}
static var balance: Dictionary = {}
static var campaign: Dictionary = {}
static var load_errors: Array = []


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	species = _read(PATHS.species).get("species", {})
	moves = _read(PATHS.moves).get("moves", {})
	elements = _read(PATHS.elements)
	balance = _read(PATHS.balance)
	campaign = _read(PATHS.campaign)


static func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		load_errors.append("Cannot open %s" % path)
		push_error("DataDB: cannot open %s" % path)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		load_errors.append("Invalid JSON in %s" % path)
		push_error("DataDB: invalid JSON in %s" % path)
		return {}
	return parsed


static func get_species(id: String) -> Dictionary:
	ensure_loaded()
	return species.get(id, {})


static func get_move(id: String) -> Dictionary:
	ensure_loaded()
	return moves.get(id, {})


static func combat(key: String, fallback = null):
	ensure_loaded()
	return balance.get("combat", {}).get(key, fallback)


static func progression(key: String, fallback = null):
	ensure_loaded()
	return balance.get("progression", {}).get(key, fallback)


static func status_def(id: String) -> Dictionary:
	ensure_loaded()
	return balance.get("statuses", {}).get(id, {})


## Plain-language effect of a status, built from its numbers so it stays
## true when balance.json is tuned. "" for an unknown status.
static func status_description(id: String) -> String:
	var def := status_def(id)
	if def.is_empty():
		return ""
	var bits: Array = []
	if def.has("dot_pct"):
		bits.append("Loses %d%% of max HP at the end of each round" % roundi(float(def.dot_pct) * 100.0))
	if def.has("hot_pct"):
		bits.append("Recovers %d%% of max HP at the end of each round" % roundi(float(def.hot_pct) * 100.0))
	var names := {"atk": "ATK", "def": "DEF", "spd": "SPD"}
	var mods: Dictionary = def.get("mods", {})
	for k in ["atk", "def", "spd"]:
		if mods.has(k):
			var pct := roundi(float(mods[k]) * 100.0)
			bits.append("%s %s%d%%" % [names[k], "+" if pct > 0 else "", pct])
	if def.has("energy_regen"):
		var n := int(def.energy_regen)
		bits.append("%s%d Energy per round" % ["+" if n > 0 else "", n])
	if def.has("crit"):
		bits.append("+%d%% critical hit chance" % roundi(float(def.crit) * 100.0))
	return "%s: %s." % [def.get("name", id), ", ".join(bits)]


static func element_name(id: String) -> String:
	ensure_loaded()
	return elements.get("names", {}).get(id, id.capitalize())


static func element_color(id: String) -> Color:
	ensure_loaded()
	var hex: String = elements.get("colors", {}).get(id, "#cccccc")
	return Color.from_string(hex, Color.GRAY)


static func region(id: String) -> Dictionary:
	ensure_loaded()
	return campaign.get("regions", {}).get(id, {})


static func trainer(id: String) -> Dictionary:
	ensure_loaded()
	return campaign.get("trainers", {}).get(id, {})


static func quest(id: String) -> Dictionary:
	ensure_loaded()
	return campaign.get("quests", {}).get(id, {})


static func species_ids() -> Array:
	ensure_loaded()
	return species.keys()


static func fragments_required(species_id: String) -> int:
	ensure_loaded()
	var rarity: String = get_species(species_id).get("rarity", "common")
	return int(balance.get("fossils", {}).get("fragments_required", {}).get(rarity, 3))
