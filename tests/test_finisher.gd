extends "res://tests/test_case.gd"
## Finisher rules (src/core/combat/finisher_rules.gd) and how the battle
## model reports them. The presentation itself is exercised by
## tests/smoke_battle.gd.

const BattleModel = preload("res://src/core/combat/battle_model.gd")
const Finisher = preload("res://src/battle/finisher.gd")
const FinisherRules = preload("res://src/core/combat/finisher_rules.gd")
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
		var id := FinisherRules.id_for(sp)
		assert_true(id in FinisherRules.ids(), "%s: known finisher id %s" % [sp, id])
		assert_true(Finisher.PRESENTATION.has(id), "%s: %s has a presentation" % [sp, id])
		var style := Finisher.style_for_id(id)
		assert_eq(style.size(), 3, "%s style" % sp)
		assert_eq(style[0], id, "%s: the id is the choreography" % sp)
		assert_true(rig_src.contains('"%s":' % style[0]), "%s: rig has the '%s' choreography" % [sp, style[0]])
		assert_true(style[1] in ["thrown", "launched", "crushed"], "%s: known reaction" % sp)
		var plan := String(DataDB.get_species(sp).get("model", {}).get("plan", ""))
		assert_eq(Finisher.style_for(plan), style, "%s: plan lookup agrees" % sp)
	for id in FinisherRules.ids():
		assert_true(Finisher.PRESENTATION.has(id), "every finisher id has a presentation: %s" % id)


func test_species_can_name_its_own_finisher() -> void:
	var sp: Dictionary = DataDB.get_species("emberfang")
	assert_eq(FinisherRules.id_for("emberfang"), FinisherRules.id_for_plan(sp.model.plan))
	sp["finisher"] = "titan_stomp"
	assert_eq(FinisherRules.id_for("emberfang"), "titan_stomp", "species.json 'finisher' overrides the plan")
	sp.erase("finisher")
	assert_eq(FinisherRules.id_for("not_a_species"), FinisherRules.DEFAULT_ID)
	assert_eq(Finisher.style_for_id("not_an_id"), Finisher.DEFAULT_STYLE)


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


## The model marks the finisher on the event, records it, and signals it
## once, in the deciding round only. Signals fire in a fixed order.
func test_model_marks_and_signals_the_finisher() -> void:
	var with_finisher := 0
	for seed_value in 16:
		var p := BattleModel.build_enemy_team([["emberfang", 14], ["skyrend", 12]])
		for i in p.size():
			p[i].instance_uid = "p%d" % i
		var e := BattleModel.build_enemy_team([["tidecrest", 10], ["verdantitan", 9]])
		var m = BattleModel.new(p, e, {"kind": "wild", "personality": "wild", "seed": 300 + seed_value})
		var log: Array = []
		m.round_resolved.connect(func(n: int, ev: Array): log.append(["round", n, ev.size()]))
		m.battle_decided.connect(func(r: String): log.append(["decided", r]))
		m.finisher_triggered.connect(func(a: String, t: String, id: String): log.append(["finisher", a, t, id]))
		m.begin()
		m.intro_finished()
		var rounds := 0
		var last_events: Array = []
		var attackers := {}
		while m.state == S.PLAYER_SELECT and rounds < 80:
			attackers = {"a": m.player().species_id, "b": m.enemy().species_id}
			last_events = m.submit_player_action(m.player().usable_actions()[0])
			rounds += 1
			var marked := FinisherRules.marked(last_events)
			if m.state != S.ANIMATE or m.result == "":
				assert_eq(marked, -1, "no finisher before the deciding round")
				assert_true(m.finisher.is_empty())
			m.animation_finished()
		assert_true(m.is_over(), "battle %d finished" % seed_value)
		var rounds_logged := 0
		for entry in log:
			if entry[0] == "round":
				rounds_logged += 1
		assert_eq(rounds_logged, rounds, "one round_resolved per round")
		var decided := log.filter(func(x): return x[0] == "decided")
		assert_eq(decided.size(), 1, "battle_decided once")
		assert_eq(decided[0][1], m.result)
		var fins := log.filter(func(x): return x[0] == "finisher")
		var i := FinisherRules.marked(last_events)
		if m.result == "draw":
			assert_eq(fins.size(), 0, "no finisher in a draw")
			continue
		if i < 0:
			assert_eq(fins.size(), 0, "no signal without a marked blow (status knockout)")
			continue
		with_finisher += 1
		var ev: Dictionary = last_events[i]
		assert_eq(fins.size(), 1, "finisher_triggered once")
		assert_eq(fins[0], ["finisher", ev.side, ev.target, ev.finisher_id], "signal matches the event")
		assert_eq(ev.finisher_id, FinisherRules.id_for(attackers[ev.side]), "the attacker's finisher")
		assert_eq(m.finisher.index, i)
		assert_eq(ev.target, "b" if m.result == "victory" else "a", "the loser is the target")
		assert_eq(int(ev.target_hp), 0)
		assert_eq(log[-1][0], "finisher", "order: round_resolved, battle_decided, finisher_triggered")
		assert_eq(log[-2][0], "decided")
	assert_true(with_finisher >= 8, "most battles end on a finisher (%d/16)" % with_finisher)


## mark() only adds "finisher_id" to one event; it changes no numbers.
func test_mark_only_tags_the_deciding_attack() -> void:
	var ev := [_atk("a", "b", 4), _atk("b", "a", 20), _atk("a", "b", 0), {"type": "faint", "side": "b"},
		{"type": "result", "result": "victory"}]
	var before := str(ev)
	var f := FinisherRules.mark(ev, {"a": "skyrend", "b": "tidecrest"})
	assert_eq(f.index, 2)
	assert_eq(f.attacker, "a")
	assert_eq(f.target, "b")
	assert_eq(f.species, "skyrend")
	assert_eq(f.id, FinisherRules.id_for("skyrend"))
	assert_eq(ev[2].finisher_id, f.id)
	ev[2].erase("finisher_id")
	assert_eq(str(ev), before, "nothing else changed")
	var draw := [_atk("a", "b", 0), {"type": "result", "result": "draw"}]
	assert_eq(FinisherRules.mark(draw, {"a": "skyrend", "b": "tidecrest"}), {})
	assert_false(draw[0].has("finisher_id"))
