extends RefCounted
## One dinosaur's live battle state: HP, energy, cooldowns and statuses.
## Built from species data plus a level; never touches nodes.

const DataDB = preload("res://src/core/data_db.gd")
const Stats = preload("res://src/core/stats.gd")

var species_id := ""
var species: Dictionary = {}
var display_name := ""
var element := ""
var level := 1
var max_hp := 1
var hp := 1
var base_stats: Dictionary = {}
var energy := 0
var cooldowns: Dictionary = {}
## Array of {"id": String, "turns": int}
var statuses: Array = []
var move_ids: Array = []
var instance_uid := ""


func _init(p_species_id: String = "", p_level: int = 1, p_uid: String = "") -> void:
	if p_species_id == "":
		return
	species_id = p_species_id
	species = DataDB.get_species(p_species_id)
	display_name = species.get("name", p_species_id)
	element = species.get("element", "none")
	level = clampi(p_level, 1, Stats.max_level())
	base_stats = Stats.compute(species_id, level)
	max_hp = int(base_stats.hp)
	hp = max_hp
	energy = int(DataDB.combat("energy_start", 3))
	move_ids = Stats.moves_for_level(species_id, level)
	instance_uid = p_uid


func is_fainted() -> bool:
	return hp <= 0


func hp_fraction() -> float:
	return float(hp) / float(max(1, max_hp))


## Stat value after status modifiers. Never drops below stat_floor of the base.
func stat(key: String) -> float:
	var value := float(base_stats.get(key, 1))
	var mod := 0.0
	for s in statuses:
		var def := DataDB.status_def(s.id)
		mod += float(def.get("mods", {}).get(key, 0.0))
	var floor_frac := float(DataDB.combat("stat_floor", 0.4))
	return max(value * floor_frac, value * (1.0 + mod))


func crit_bonus() -> float:
	var bonus := 0.0
	for s in statuses:
		bonus += float(DataDB.status_def(s.id).get("crit", 0.0))
	return bonus


func energy_regen() -> int:
	var regen := int(DataDB.combat("energy_regen", 2))
	for s in statuses:
		regen += int(DataDB.status_def(s.id).get("energy_regen", 0))
	return max(0, regen)


func has_status(id: String) -> bool:
	for s in statuses:
		if s.id == id:
			return true
	return false


## Adds or refreshes a status. Returns true if it is newly applied.
func add_status(id: String, turns: int = -1) -> bool:
	var def := DataDB.status_def(id)
	if def.is_empty():
		return false
	var t := turns if turns > 0 else int(def.get("turns", 2))
	for s in statuses:
		if s.id == id:
			s.turns = max(int(s.turns), t)
			return false
	statuses.append({"id": id, "turns": t})
	return true


func change_energy(amount: int) -> int:
	var before := energy
	energy = clampi(energy + amount, 0, int(DataDB.combat("energy_max", 10)))
	return energy - before


func heal(amount: int) -> int:
	var before := hp
	hp = clampi(hp + amount, 0, max_hp)
	return hp - before


func take_damage(amount: int) -> int:
	var before := hp
	hp = clampi(hp - amount, 0, max_hp)
	return before - hp


## {"ok": bool, "reason": String} for a move id or "brace".
func check_action(move_id: String) -> Dictionary:
	if move_id == "brace":
		return {"ok": true, "reason": ""}
	if not move_id in move_ids:
		return {"ok": false, "reason": "Not learned"}
	var move := DataDB.get_move(move_id)
	if move.is_empty():
		return {"ok": false, "reason": "Unknown move"}
	if int(cooldowns.get(move_id, 0)) > 0:
		return {"ok": false, "reason": "Cooldown %d" % int(cooldowns[move_id])}
	if energy < int(move.get("cost", 0)):
		return {"ok": false, "reason": "Needs %d Energy" % int(move.get("cost", 0))}
	return {"ok": true, "reason": ""}


## Every action id the combatant could choose this round. Standard moves
## cost nothing and have no cooldown, so this is never empty.
func usable_actions() -> Array:
	var out: Array = []
	for id in move_ids:
		if check_action(id).ok:
			out.append(id)
	out.append("brace")
	return out


func move_element(move_id: String) -> String:
	var el: String = DataDB.get_move(move_id).get("element", "self")
	return element if el == "self" else el
