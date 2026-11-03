extends "res://tests/test_case.gd"

const Profile = preload("res://src/core/profile.gd")
const Campaign = preload("res://src/core/campaign.gd")
const Dialogue = preload("res://src/core/dialogue.gd")
const DataDB = preload("res://src/core/data_db.gd")


func _new_game() -> Profile:
	var p := Profile.new()
	p.quests.refresh_auto(p.flags)
	p.add_dino("emberfang", 5, "starter")
	Campaign.set_story_flag(p, "starter_revived")
	return p


func test_every_npc_has_a_fallback_branch() -> void:
	var p := Profile.new()
	for npc in DataDB.campaign.npc_dialogue:
		var b := Dialogue.branch_for(npc, p)
		assert_false(b.is_empty(), "%s has no unconditional branch" % npc)
		assert_true(b.get("lines", []).size() > 0, "%s fallback has no lines" % npc)


func test_branch_follows_flags() -> void:
	var p := _new_game()
	var before := Dialogue.branch_for("juno", p)
	assert_true("battle:juno" in before.get("actions", []))
	p.set_flag("trainer:juno")
	var after := Dialogue.branch_for("juno", p)
	assert_false("battle:juno" in after.get("actions", []), "beaten boss should not battle again")


func test_actions_start_quest_and_battle() -> void:
	var p := _new_game()
	var r := Dialogue.apply_actions(p, ["start_quest:side_samples", "battle:kit"])
	assert_eq(r.battle, "kit")
	assert_true("side_samples" in r.started)
	assert_true(p.quests.is_active("side_samples"))
	# Starting again does nothing.
	var r2 := Dialogue.apply_actions(p, ["start_quest:side_samples"])
	assert_eq(r2.started.size(), 0)


func test_quest_already_met_completes_on_start() -> void:
	var p := _new_game()
	for t in ["kit", "moss", "vex"]:
		p.set_flag("trainer:" + t)
	var r := Dialogue.apply_actions(p, ["start_quest:side_rivals"])
	assert_true("side_rivals" in r.completed, "rivals already beaten should complete the quest")
	assert_true(p.has_flag("quest_done:side_rivals"))
	assert_true(p.fossils.count("verdantitan") >= 3, "quest reward granted")


func test_markers() -> void:
	var p := _new_game()
	assert_eq(Dialogue.marker_for("sol", p), "?")
	assert_eq(Dialogue.marker_for("kit", p), "!")
	Dialogue.apply_actions(p, ["start_quest:side_samples"])
	assert_eq(Dialogue.marker_for("sol", p), "")
	p.set_flag("trainer:kit")
	assert_eq(Dialogue.marker_for("kit", p), "", "rematch is available but not marked")


func test_trainer_battle_config() -> void:
	for tid in DataDB.campaign.trainers:
		var c := Dialogue.trainer_battle_config(tid)
		assert_eq(c.kind, "trainer")
		assert_true(c.enemy_team.size() >= 1, tid)
		assert_false(DataDB.region(c.region).is_empty(), tid + " region")


func test_rival_team_follows_starter_element() -> void:
	var default_team: Array = DataDB.trainer("kit").team
	var p := _new_game()  # Flame starter: Kit's usual team
	assert_eq(Dialogue.trainer_battle_config("kit", p).enemy_team, default_team)
	assert_eq(Dialogue.trainer_battle_config("kit").enemy_team, default_team, "no profile")
	for starter in ["rippletooth", "voltdome"]:
		var q := Profile.new()
		q.add_dino(starter, 5, "starter")
		var team: Array = Dialogue.trainer_battle_config("kit", q).enemy_team
		assert_true(team != default_team, starter)
		var lead_el: String = DataDB.get_species(String(team[0][0])).get("element", "")
		var mine: String = DataDB.get_species(starter).get("element", "")
		assert_false(mine in DataDB.elements.strong_against.get(lead_el, []), "%s should not face a counter" % starter)
