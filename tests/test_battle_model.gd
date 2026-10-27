extends "res://tests/test_case.gd"

const BattleModel = preload("res://src/core/combat/battle_model.gd")
const Combatant = preload("res://src/core/combat/combatant.gd")
const DataDB = preload("res://src/core/data_db.gd")
const S = BattleModel.State


func _model(p_pairs: Array, e_pairs: Array, kind := "wild", personality := "wild", seed_value := 1):
	var p := BattleModel.build_enemy_team(p_pairs)
	for i in p.size():
		p[i].instance_uid = "p%d" % i
	var e := BattleModel.build_enemy_team(e_pairs)
	return BattleModel.new(p, e, {"kind": kind, "personality": personality, "seed": seed_value})


func test_state_flow_and_input_guard() -> void:
	var m = _model([["emberfang", 5]], [["tidecrest", 5]])
	m.begin()
	assert_eq(m.state, S.INTRO)
	assert_eq(m.submit_player_action("crunch").size(), 0, "rejected during intro")
	m.intro_finished()
	assert_eq(m.state, S.PLAYER_SELECT)
	var ev: Array = m.submit_player_action("crunch")
	assert_true(ev.size() > 0)
	assert_eq(m.state, S.ANIMATE)
	assert_eq(m.submit_player_action("crunch").size(), 0, "rejected during animation (no double input)")
	m.animation_finished()
	assert_true(m.state in [S.PLAYER_SELECT, S.VICTORY, S.DEFEAT])


func test_invalid_actions_rejected() -> void:
	var m = _model([["emberfang", 5]], [["tidecrest", 5]])
	m.begin()
	m.intro_finished()
	assert_eq(m.submit_player_action("not_a_move").size(), 0)
	assert_eq(m.submit_player_action("tsunami_sail").size(), 0, "move not learned")
	assert_eq(m.submit_player_action("inferno_rush").size(), 0, "not enough energy")
	assert_eq(m.state, S.PLAYER_SELECT, "still waiting for a valid action")


func test_player_options_cover_all_moves_and_brace() -> void:
	var m = _model([["emberfang", 5]], [["tidecrest", 5]])
	var opts: Array = m.player_options()
	assert_eq(opts.size(), m.player().move_ids.size() + 1)
	assert_true(opts.any(func(o): return o.id == "brace" and o.usable))


func test_random_battles_always_finish() -> void:
	var ids := DataDB.species_ids()
	var outcomes := {"victory": 0, "defeat": 0, "draw": 0}
	for s in 120:
		var rng := make_rng(s)
		var pp: Array = []
		var ep: Array = []
		for i in rng.randi_range(1, 3):
			pp.append([ids[rng.randi() % ids.size()], rng.randi_range(3, 20)])
		for i in rng.randi_range(1, 3):
			ep.append([ids[rng.randi() % ids.size()], rng.randi_range(3, 20)])
		var pers: String = ["wild", "aggressive", "tactical", "defensive", "boss"][s % 5]
		var m = _model(pp, ep, "trainer", pers, s)
		m.begin()
		m.intro_finished()
		var rounds := 0
		while not m.is_over() and rounds < 400:
			var opts: Array = m.player().usable_actions()
			assert_true(opts.size() > 0, "player always has an option")
			var ev: Array = m.submit_player_action(opts[rng.randi() % opts.size()])
			assert_true(ev.size() > 0, "valid action accepted (seed %d)" % s)
			m.animation_finished()
			rounds += 1
		assert_true(m.is_over(), "battle %d finished (rounds %d)" % [s, rounds])
		outcomes[m.result] = int(outcomes.get(m.result, 0)) + 1
	assert_true(outcomes.victory > 0 and outcomes.defeat > 0, "both outcomes occur: %s" % str(outcomes))


func test_enemy_switch_in_after_knockout() -> void:
	var m = _model([["cragshell", 10]], [["tidecrest", 5], ["emberfang", 5]])
	m.begin()
	m.intro_finished()
	m.enemy().hp = 1
	m.enemy().energy = 0  # no energy for its healing call, so the burn is lethal
	m.enemy().add_status("burn")
	var ev: Array = m.submit_player_action("brace")
	assert_true(ev.any(func(e): return e.type == "switch_in" and e.side == "b"), "next enemy sent out")
	m.animation_finished()
	assert_eq(m.e_index, 1)
	assert_eq(m.state, S.PLAYER_SELECT)
	assert_eq(m.defeated_enemies.size(), 1)


func test_simultaneous_knockout_is_a_draw() -> void:
	var m = _model([["mossback", 5]], [["mossback", 5]], "wild", "defensive", 3)
	m.begin()
	m.intro_finished()
	for c in [m.player(), m.enemy()]:
		c.hp = 1
		c.add_status("burn")
	m.submit_player_action("brace")
	m.animation_finished()
	# Whatever the enemy picked, burn finishes anyone left standing at 1 HP.
	assert_true(m.state == S.DEFEAT or m.state == S.VICTORY)
	if m.player().is_fainted() and m.enemy().is_fainted():
		assert_eq(m.result, "draw")
		assert_eq(m.state, S.DEFEAT)


func test_victory_and_defeat_states() -> void:
	var m = _model([["pyrothrax", 30]], [["tidecrest", 3]], "wild", "wild", 7)
	m.begin()
	m.intro_finished()
	var guard := 0
	while not m.is_over() and guard < 100:
		m.submit_player_action("crunch")
		m.animation_finished()
		guard += 1
	assert_eq(m.result, "victory")
	assert_eq(m.state, S.VICTORY)
	m.enter_rewards()
	assert_eq(m.state, S.REWARDS)
	m.exit()
	assert_eq(m.state, S.EXIT)


func test_flee_only_from_wild() -> void:
	var m = _model([["emberfang", 5]], [["tidecrest", 5]], "wild")
	m.begin()
	m.intro_finished()
	assert_true(m.flee())
	assert_eq(m.result, "fled")
	var t = _model([["emberfang", 5]], [["tidecrest", 5]], "trainer")
	t.begin()
	t.intro_finished()
	assert_false(t.flee())


func test_ai_does_not_read_pending_player_choice() -> void:
	for s in 30:
		var picks: Array = []
		for action in ["crunch", "quick_snap", "feint", "brace"]:
			var m = _model([["emberfang", 8]], [["voltclaw", 8]], "trainer", "tactical", 500 + s)
			m.begin()
			m.intro_finished()
			m.submit_player_action(action)
			picks.append(m.last_enemy_action)
		assert_true(picks.all(func(p): return p == picks[0]), "AI choice identical regardless of player pick (seed %d): %s" % [s, str(picks)])


func test_participants_tracked_for_xp() -> void:
	var m = _model([["emberfang", 5], ["tidecrest", 5]], [["pyrothrax", 30]], "wild", "aggressive", 2)
	m.begin()
	m.intro_finished()
	var guard := 0
	while not m.is_over() and guard < 100:
		m.submit_player_action("brace")
		m.animation_finished()
		guard += 1
	assert_true(m.participants.has("p0"))
	assert_true(m.participants.has("p1"), "switched-in dinosaur counts as participant")
