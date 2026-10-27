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
