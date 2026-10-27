extends RefCounted
## Quest progress. Quest definitions live in data/campaign.json; this tracks
## which are active or complete and counts objective progress from game events.

const DataDB = preload("res://src/core/data_db.gd")
const SaveValues = preload("res://src/core/save_values.gd")

## quest_id -> {"state": "active"|"done", "progress": Array[int]}
var states: Dictionary = {}


func is_active(id: String) -> bool:
	return states.get(id, {}).get("state", "") == "active"


func is_done(id: String) -> bool:
	return states.get(id, {}).get("state", "") == "done"


## Starts a quest and immediately credits objectives that are already met
## (for example a rival beaten before the quest was offered).
func start(id: String, flags: Dictionary) -> bool:
	var q := DataDB.quest(id)
	if q.is_empty() or states.has(id):
		return false
	var progress: Array = []
	for o in q.get("objectives", []):
		progress.append(0)
	states[id] = {"state": "active", "progress": progress}
	_sync_flags(id, flags)
	return true


## Starts quests whose auto_start or start_flag condition is now satisfied.
func refresh_auto(flags: Dictionary) -> Array:
	var started: Array = []
	for id in DataDB.campaign.get("quests", {}):
		var q: Dictionary = DataDB.quest(id)
		if states.has(id):
			continue
		var sf: String = q.get("start_flag", "")
		if q.get("auto_start", false) or (sf != "" and flags.has(sf)):
			if start(id, flags):
				started.append(id)
	return started


## Feed a game event. Returns ids of quests completed by it.
## Events: "flag" {flag}, "trainer_defeated" {trainer}, "dig" {region},
## "wild_defeated" {region}, "revive" {species, element}.
func notify(event: String, data: Dictionary, flags: Dictionary) -> Array:
	var completed: Array = []
	for id in states.keys():
		if not is_active(id):
			continue
		var q := DataDB.quest(id)
		var objs: Array = q.get("objectives", [])
		var prog: Array = states[id].progress
		for i in objs.size():
			var o: Dictionary = objs[i]
			var need := int(o.get("count", 1))
			if int(prog[i]) >= need:
				continue
			match o.get("type", ""):
				"defeat_trainer":
					if event == "trainer_defeated" and data.get("trainer", "") == o.get("target", ""):
						prog[i] = need
				"dig":
					if event == "dig" and data.get("region", "") == o.get("region", ""):
						prog[i] = int(prog[i]) + 1
				"defeat_wild":
					if event == "wild_defeated" and data.get("region", "") == o.get("region", ""):
						prog[i] = int(prog[i]) + 1
				"revive":
					var el: String = o.get("element", "")
					var sp: String = o.get("species", "")
					if event == "revive" and (el == "" or data.get("element", "") == el) and (sp == "" or data.get("species", "") == sp):
						prog[i] = int(prog[i]) + 1
		_sync_flags(id, flags)
		if _all_met(id):
			states[id].state = "done"
			completed.append(id)
	return completed


func _sync_flags(id: String, flags: Dictionary) -> void:
	var objs: Array = DataDB.quest(id).get("objectives", [])
	var prog: Array = states[id].progress
	for i in objs.size():
		var o: Dictionary = objs[i]
		match o.get("type", ""):
			"flag":
				if flags.has(o.get("flag", "")):
					prog[i] = 1
			"defeat_trainer":
				if flags.has("trainer:" + String(o.get("target", ""))):
					prog[i] = 1


func _all_met(id: String) -> bool:
	var objs: Array = DataDB.quest(id).get("objectives", [])
	var prog: Array = states[id].progress
	for i in objs.size():
		if int(prog[i]) < int(objs[i].get("count", 1)):
			return false
	return true


## Completes quests whose objectives became true outside notify (e.g. on start).
func collect_completed() -> Array:
	var out: Array = []
	for id in states:
		if is_active(id) and _all_met(id):
			states[id].state = "done"
			out.append(id)
	return out


func objective_lines(id: String) -> Array:
	var q := DataDB.quest(id)
	var out: Array = []
	var prog: Array = states.get(id, {}).get("progress", [])
	var objs: Array = q.get("objectives", [])
	for i in objs.size():
		var need := int(objs[i].get("count", 1))
		var have := int(prog[i]) if i < prog.size() else 0
		var text: String = objs[i].get("text", "")
		if need > 1:
			text += " (%d/%d)" % [min(have, need), need]
		out.append({"text": text, "done": have >= need})
	return out


func active_ids() -> Array:
	var main: Array = []
	var side: Array = []
	for id in states:
		if is_active(id):
			if DataDB.quest(id).get("kind", "side") == "main":
				main.append(id)
			else:
				side.append(id)
	return main + side


func to_dict() -> Dictionary:
	return states.duplicate(true)


func load_dict(d) -> void:
	states = {}
	if typeof(d) != TYPE_DICTIONARY:
		return
	for id in d:
		var entry = d[id]
		if typeof(id) != TYPE_STRING or typeof(entry) != TYPE_DICTIONARY:
			continue
		var q := DataDB.quest(id)
		if q.is_empty():
			continue
		var st := SaveValues.to_str(entry.get("state"), "active")
		if not st in ["active", "done"]:
			st = "active"
		var prog: Array = []
		var saved := SaveValues.to_array(entry.get("progress"))
		for i in q.get("objectives", []).size():
			prog.append(max(0, SaveValues.to_int(saved[i])) if i < saved.size() else 0)
		states[id] = {"state": st, "progress": prog}
