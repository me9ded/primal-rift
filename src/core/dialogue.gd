extends RefCounted
## NPC dialogue selection and dialogue actions. Pure logic over the profile.
##
## data/campaign.json "npc_dialogue": npc_id -> ordered branches. The first
## branch whose "if" flags are all set is used. Branch "actions" run after its
## lines: "start_quest:<id>" and "battle:<trainer_id>".

const DataDB = preload("res://src/core/data_db.gd")
const Campaign = preload("res://src/core/campaign.gd")


static func branch_for(npc_id: String, profile) -> Dictionary:
	var branches: Array = DataDB.campaign.get("npc_dialogue", {}).get(npc_id, [])
	for b in branches:
		var ok := true
		for f in b.get("if", []):
			if not profile.has_flag(String(f)):
				ok = false
				break
		if ok:
			return b
	return {}


## Runs the non-battle actions of a branch. Returns
## {"battle": trainer_id or "", "started": [quest ids], "completed": [quest ids],
## "level_ups": [as Campaign.collect_relic()]}.
static func apply_actions(profile, actions: Array) -> Dictionary:
	var out := {"battle": "", "started": [], "completed": [], "level_ups": []}
	for a in actions:
		var s := String(a)
		var parts := s.split(":", true, 1)
		if parts.size() < 2:
			continue
		match parts[0]:
			"start_quest":
				if profile.quests.start(parts[1], profile.flags):
					out.started.append(parts[1])
			"battle":
				out.battle = parts[1]
	# A quest can be complete the moment it starts (objective already met).
	var done: Array = profile.quests.collect_completed()
	if done.size() > 0:
		out.level_ups = Campaign.apply_quest_rewards(profile, done).level_ups
		out.completed = done
	return out


## Marker shown over an NPC: "!" battle available, "?" new quest, "" none.
static func marker_for(npc_id: String, profile) -> String:
	var b := branch_for(npc_id, profile)
	for a in b.get("actions", []):
		var s := String(a)
		if s.begins_with("start_quest:") and not profile.quests.states.has(s.substr(12)):
			return "?"
	for a in b.get("actions", []):
		var s := String(a)
		if s.begins_with("battle:") and not profile.has_flag("trainer:" + s.substr(7)):
			return "!"
	return ""


## Battle config for a trainer, ready for the battle scene.
static func trainer_battle_config(trainer_id: String, profile = null) -> Dictionary:
	var t := DataDB.trainer(trainer_id)
	return {"kind": "trainer", "trainer_id": trainer_id, "personality": t.get("personality", "tactical"),
		"region": t.get("region", "verdant_basin"), "enemy_team": trainer_team(trainer_id, profile), "enemy_name": t.get("name", trainer_id)}


## The trainer's team. A trainer with "starter_teams" fields a different team
## when the player's starter is of a listed element, so an early rival
## doesn't hard-counter some starters.
static func trainer_team(trainer_id: String, profile = null) -> Array:
	var t := DataDB.trainer(trainer_id)
	var by_element: Dictionary = t.get("starter_teams", {})
	if profile != null and not by_element.is_empty():
		for inst in profile.roster:
			if inst.origin == "starter":
				var el: String = inst.species().get("element", "")
				if by_element.has(el):
					return by_element[el]
				break
	return t.get("team", [])
