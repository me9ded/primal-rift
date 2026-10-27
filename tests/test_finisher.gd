extends "res://tests/test_case.gd"
## Finisher trigger rules (src/battle/finisher.gd). The presentation itself
## is exercised by tests/smoke_battle.gd.

const BattleModel = preload("res://src/core/combat/battle_model.gd")
const Finisher = preload("res://src/battle/finisher.gd")
const DataDB = preload("res://src/core/data_db.gd")
const S = BattleModel.State


func _atk(side: String, target: String, hp: int) -> Dictionary:
	return {"type": "attack", "side": side, "target": target, "target_hp": hp, "damage": 10, "move_id": "crunch"}


func test_find_picks_the_blow_that_ends_the_battle() -> void:
	var ev := [_atk("a", "b", 12), _atk("b", "a", 30), {"type": "faint", "side": "b"},
		{"type": "result", "result": "victory"}]
	assert_eq(Finisher.find(ev), -1, "no attack brought the loser to 0 HP")
	ev = [_atk("a", "b", 0), {"type": "faint", "side": "b"}, {"type": "result", "result": "victory"}]
	assert_eq(Finisher.find(ev), 0, "victory: the player's knockout blow")
	ev = [_atk("a", "b", 4), _atk("b", "a", 0), {"type": "faint", "side": "a"}, {"type": "result", "result": "defeat"}]
	assert_eq(Finisher.find(ev), 1, "defeat: the foe's knockout blow")


func test_find_ignores_rounds_that_do_not_end_the_battle() -> void:
	var ev := [_atk("a", "b", 0), {"type": "faint", "side": "b"}, {"type": "switch_in", "side": "b"}]
	assert_eq(Finisher.find(ev), -1, "a knockout with dinosaurs left is not a finisher")
	ev = [_atk("a", "b", 0), {"type": "faint", "side": "b"}, {"type": "recoil", "side": "a"},
		{"type": "faint", "side": "a"}, {"type": "result", "result": "draw"}]
	assert_eq(Finisher.find(ev), -1, "draws have no finisher")
	ev = [{"type": "tick", "side": "b", "amount": -5}, {"type": "faint", "side": "b"}, {"type": "result", "result": "victory"}]
	assert_eq(Finisher.find(ev), -1, "a status tick knockout has no blow to replay")


func test_every_species_has_a_finisher_style() -> void:
	var rig_src: String = FileAccess.get_file_as_string("res://src/visual/dino_rig.gd")
	for sp in DataDB.species_ids():
		var plan := String(DataDB.get_species(sp).get("model", {}).get("plan", ""))
		var style := Finisher.style_for(plan)
		assert_eq(style.size(), 3, "%s style" % sp)
		assert_true(rig_src.contains('"%s":' % style[0]), "%s: rig has the '%s' choreography" % [sp, style[0]])
		assert_true(style[1] in ["thrown", "launched", "crushed"], "%s: known reaction" % sp)


## Real battles: only the deciding round offers a finisher, the chosen event
## is a knockout of the losing side, and finding it changes nothing.
func test_find_on_real_battles() -> void:
	var total := 0
	for seed_value in 12:
		var p := BattleModel.build_enemy_team([["emberfang", 14], ["voltclaw", 12]])
		for i in p.size():
			p[i].instance_uid = "p%d" % i
		var e := BattleModel.build_enemy_team([["tidecrest", 9], ["boulderdome", 9]])
		var m = BattleModel.new(p, e, {"kind": "wild", "personality": "wild", "seed": 100 + seed_value})
		m.begin()
		m.intro_finished()
		var found := 0
		for r in 60:
			if m.state != S.PLAYER_SELECT:
				break
			var opts: Array = m.player_options()
			var pick := "brace"
			for o in opts:
				if o.usable and o.id != "brace":
					pick = o.id
					break
			var ev: Array = m.submit_player_action(pick)
			var snapshot := str(ev)
			var i := Finisher.find(ev)
			assert_eq(str(ev), snapshot, "find() does not modify the events")
			m.animation_finished()
			if i >= 0:
				found += 1
				assert_true(m.state in [S.VICTORY, S.DEFEAT], "a finisher only in the round that ends the battle")
				assert_eq(int(ev[i].target_hp), 0, "the finisher event is a knockout")
				var loser := "b" if m.result == "victory" else "a"
				assert_eq(ev[i].target, loser, "it knocks out the losing side")
		assert_true(found <= 1, "at most one finisher per battle (seed %d)" % seed_value)
		assert_true(m.state in [S.VICTORY, S.DEFEAT], "battle %d finished" % seed_value)
		total += found
	assert_true(total >= 6, "most decided battles end on a blow (%d/12)" % total)
