extends RefCounted
## Fossil fragments per species. A species can be revived once the player holds
## the number of fragments its rarity requires; revival consumes them.

const DataDB = preload("res://src/core/data_db.gd")
const SaveValues = preload("res://src/core/save_values.gd")

var fragments: Dictionary = {}  # species_id -> int


func count(species_id: String) -> int:
	return int(fragments.get(species_id, 0))


func required(species_id: String) -> int:
	return DataDB.fragments_required(species_id)


func add(species_id: String, amount: int) -> bool:
	if amount <= 0 or DataDB.get_species(species_id).is_empty():
		return false
	fragments[species_id] = count(species_id) + amount
	return true


func can_revive(species_id: String) -> bool:
	return count(species_id) >= required(species_id) and required(species_id) > 0


func consume_for_revival(species_id: String) -> bool:
	if not can_revive(species_id):
		return false
	fragments[species_id] = count(species_id) - required(species_id)
	if int(fragments[species_id]) <= 0:
		fragments.erase(species_id)
	return true


func total() -> int:
	var t := 0
	for k in fragments:
		t += int(fragments[k])
	return t


func to_dict() -> Dictionary:
	return fragments.duplicate()


func load_dict(d) -> void:
	fragments = {}
	if typeof(d) != TYPE_DICTIONARY:
		return
	for k in d:
		var n := SaveValues.to_int(d[k])
		if typeof(k) == TYPE_STRING and not DataDB.get_species(k).is_empty() and n > 0:
			fragments[k] = n
