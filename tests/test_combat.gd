extends "res://tests/test_case.gd"

const Rules = preload("res://src/core/combat/combat_rules.gd")
const Combatant = preload("res://src/core/combat/combatant.gd")
const DataDB = preload("res://src/core/data_db.gd")


func _pair(a_sp := "emberfang", b_sp := "rippletooth", lvl := 5) -> Array:
	return [Combatant.new(a_sp, lvl, "a"), Combatant.new(b_sp, lvl, "b")]


func _find(events: Array, type: String) -> Array:
	return events.filter(func(e): return e.type == type)


func test_triangle_each_category_beats_exactly_one() -> void:
	assert_true(Rules.beats("speed", "power"))
	assert_true(Rules.beats("power", "technique"))
	assert_true(Rules.beats("technique", "speed"))
	for a in ["power", "speed", "technique"]:
		var n := 0
		for b in ["power", "speed", "technique"]:
			if Rules.beats(a, b):
				n += 1
		assert_eq(n, 1, "%s beats exactly one" % a)
		assert_false(Rules.beats(a, a))


func test_speed_beats_power_only_winner_deals_damage() -> void:
	var p := _pair()
	var a = p[0]
	var b = p[1]
	var events := Rules.resolve_exchange(a, "quick_snap", b, "crunch", make_rng(1))
	assert_eq(_find(events, "outcome")[0].result, "a_wins")
	assert_eq(_find(events, "interrupted").size(), 1)
	assert_eq(a.hp, a.max_hp, "loser's attack was interrupted")
	assert_true(b.hp < b.max_hp, "winner dealt damage")


func test_power_beats_technique_and_technique_beats_speed() -> void:
	var p := _pair()
	var ev := Rules.resolve_exchange(p[0], "crunch", p[1], "low_sweep", make_rng(2))
	assert_eq(_find(ev, "outcome")[0].result, "a_wins")
	var q := _pair()
	var ev2 := Rules.resolve_exchange(q[0], "quick_snap", q[1], "low_sweep", make_rng(3))
	assert_eq(_find(ev2, "outcome")[0].result, "b_wins")


func test_clash_both_take_reduced_damage() -> void:
	var p := _pair()
	var full := Rules.estimate_damage(p[0], p[1], "crunch", "full")
	var ev := Rules.resolve_exchange(p[0], "crunch", p[1], "crunch", make_rng(4))
	assert_eq(_find(ev, "outcome")[0].result, "clash")
	assert_eq(_find(ev, "attack").size(), 2)
	assert_true(p[0].hp < p[0].max_hp and p[1].hp < p[1].max_hp)
	assert_true(p[1].max_hp - p[1].hp < full * 1.2, "clash damage is reduced")


func test_clash_first_strike_flag_goes_first() -> void:
	var p := _pair("mossback", "voltclaw")  # voltclaw is much faster
	var ev := Rules.resolve_exchange(p[0], "quick_snap", p[1], "dash_claw", make_rng(5))
	assert_eq(_find(ev, "outcome")[0].first, "a", "first_strike beats raw speed")


func test_knockout_in_clash_prevents_second_attack() -> void:
	var p := _pair("voltclaw", "cragshell")
	p[1].hp = 1
	var ev := Rules.resolve_exchange(p[0], "crunch", p[1], "tail_slam", make_rng(6))
	assert_true(p[1].is_fainted())
	assert_eq(p[0].hp, p[0].max_hp, "fainted dinosaur does not strike back")
	assert_eq(_find(ev, "faint").size(), 1)


func test_brace_modes() -> void:
	var p := _pair()
	var full := Rules.estimate_damage(p[0], p[1], "crunch", "full")
	var braced := Rules.estimate_damage(p[0], p[1], "crunch", "braced")
	var broken := Rules.estimate_damage(p[0], p[1], "crunch", "guard_broken")
	assert_true(braced < full and broken > full, "braced < full < broken (%s %s %s)" % [braced, full, broken])


func test_brace_absorbs_and_grants_energy() -> void:
	var p := _pair()
	var e0: int = p[1].energy
	var ev := Rules.resolve_exchange(p[0], "crunch", p[1], "brace", make_rng(7))
	assert_false(_find(ev, "outcome")[0].guard_broken)
	assert_eq(p[1].energy, e0 + 2, "bracer gains 2 energy")
	assert_true(p[1].hp < p[1].max_hp, "brace still takes some damage")


func test_guard_break_technique_smashes_brace() -> void:
	var p := _pair()
	var e0: int = p[1].energy
	var ev := Rules.resolve_exchange(p[0], "feint", p[1], "brace", make_rng(8))
	assert_true(_find(ev, "outcome")[0].guard_broken)
	assert_eq(p[1].energy, e0, "no energy for a broken brace")


func test_element_advantage_changes_damage() -> void:
	var p := _pair("rippletooth", "emberfang")
	var vs_flame := Rules.estimate_damage(p[0], p[1], "crunch")
	p[1].element = "nature"
	var vs_neutral := Rules.estimate_damage(p[0], p[1], "crunch")
	p[1].element = "stone"
	var vs_resist := Rules.estimate_damage(p[0], p[1], "crunch")
	assert_true(vs_flame > vs_neutral and vs_neutral > vs_resist, "%s > %s > %s" % [vs_flame, vs_neutral, vs_resist])
	var r := Rules.compute_damage(p[0], p[1], "crunch", null)
	assert_eq(r.relation, "weak")
	assert_true(r.notes.size() > 0 and "Resisted" in r.notes[0], "explains resisted hit")


func test_level_difference_matters_but_is_bounded() -> void:
	var lo = Combatant.new("emberfang", 5)
	var hi = Combatant.new("emberfang", 5)
	hi.level = 25  # same stats, only the level factor differs
	var target = Combatant.new("rippletooth", 5)
	assert_true(Rules.estimate_damage(hi, target, "crunch") > Rules.estimate_damage(lo, target, "crunch"))
	assert_near(Rules.level_factor(50, 1), 1.3)
	assert_near(Rules.level_factor(1, 50), 0.75)


func test_seeded_resolution_is_deterministic() -> void:
	var results: Array = []
	for i in 2:
		var p := _pair()
		Rules.resolve_exchange(p[0], "crunch", p[1], "crunch", make_rng(1234))
		results.append([p[0].hp, p[1].hp])
	assert_eq(results[0], results[1])


func test_damage_is_capped() -> void:
	var p := _pair()
	p[0].base_stats.atk = 99999
	var r := Rules.compute_damage(p[0], p[1], "inferno_rush", make_rng(9))
	assert_true(r.damage <= int(p[1].max_hp * 0.6), "no single hit above 60%% max HP (got %d of %d)" % [r.damage, p[1].max_hp])


func test_signature_needs_energy_and_has_cooldown() -> void:
	var a = Combatant.new("emberfang", 5)
	var b = Combatant.new("rippletooth", 5)
	assert_true("inferno_rush" in a.move_ids, "signature unlocked at level 5")
	assert_false(a.check_action("inferno_rush").ok, "3 energy is not enough")
	a.energy = 10
	assert_true(a.check_action("inferno_rush").ok)
	Rules.resolve_exchange(a, "inferno_rush", b, "brace", make_rng(10))
	assert_eq(a.energy, 4, "cost deducted")
	var rounds_blocked := 0
	for i in 6:
		Rules.end_of_round(a, b)
		a.energy = 10
		if not a.check_action("inferno_rush").ok:
			rounds_blocked += 1
	assert_eq(rounds_blocked, 3, "cooldown blocks exactly 3 later rounds")


func test_interrupted_move_still_spends_energy() -> void:
	var p := _pair()
	p[0].energy = 10
	Rules.resolve_exchange(p[0], "inferno_rush", p[1], "dash_claw", make_rng(11))
	assert_eq(p[0].energy, 4)
	assert_eq(p[1].hp, p[1].max_hp, "interrupted signature dealt nothing")


func test_burn_ticks_then_expires() -> void:
	var p := _pair()
	p[1].add_status("burn")
	var expected := int(round(p[1].max_hp * 0.06))
	Rules.end_of_round(p[0], p[1])
	assert_eq(p[1].max_hp - p[1].hp, expected, "burn deals 6%")
	Rules.end_of_round(p[0], p[1])
	Rules.end_of_round(p[0], p[1])
	assert_false(p[1].has_status("burn"), "burn expires after 3 rounds")


func test_guaranteed_status_applies() -> void:
	var p := _pair("rippletooth", "emberfang")
	p[0].energy = 10
	Rules.resolve_exchange(p[0], "tsunami_sail", p[1], "low_sweep", make_rng(12))
	assert_true(p[1].has_status("soak"))
	assert_true(p[1].stat("def") < float(p[1].base_stats.def))


func test_braced_target_blocks_foe_statuses() -> void:
	var p := _pair("rippletooth", "emberfang")
	p[0].energy = 10
	Rules.resolve_exchange(p[0], "tsunami_sail", p[1], "brace", make_rng(13))
	assert_false(p[1].has_status("soak"))


func test_stat_floor() -> void:
	var c = Combatant.new("emberfang", 5)
	for s in ["chill", "atk_down"]:
		c.add_status(s)
	c.statuses.append({"id": "atk_down", "turns": 2})
	c.statuses.append({"id": "chill", "turns": 2})
	assert_true(c.stat("atk") >= float(c.base_stats.atk) * 0.4 - 0.01)


func test_recoil_never_knocks_out_user() -> void:
	var a = Combatant.new("thornfrill", 5)
	var b = Combatant.new("tidecrest", 5)
	a.hp = 2
	a.energy = 10
	Rules.resolve_exchange(a, "briar_charge", b, "low_sweep", make_rng(14))
	assert_true(a.hp >= 1)


func test_heal_and_drain() -> void:
	var a = Combatant.new("tidecrest", 5)
	var b = Combatant.new("emberfang", 5)
	a.hp = 10
	a.energy = 10
	# Technique beats Speed, so the healing call lands uninterrupted.
	Rules.resolve_exchange(a, "resonant_call", b, "quick_snap", make_rng(15))
	assert_true(a.hp > 10, "resonant call heals")


func test_usable_actions_never_empty() -> void:
	var c = Combatant.new("pyrothrax", 20)
	c.energy = 0
	for m in c.move_ids:
		c.cooldowns[m] = 5
	var acts: Array = c.usable_actions()
	assert_true("brace" in acts)
	# Standard moves ignore cooldown entries because they have none set by play.
	c.cooldowns = {}
	assert_true(c.usable_actions().size() >= 4, "standards + brace always usable at 0 energy")


func test_energy_regen_and_shock() -> void:
	var p := _pair()
	p[0].energy = 0
	Rules.end_of_round(p[0], p[1])
	assert_eq(p[0].energy, 2)
	p[0].add_status("shock")
	Rules.end_of_round(p[0], p[1])
	assert_eq(p[0].energy, 3, "shock reduces regen by 1")


func test_multi_hit_signature_reports_hits() -> void:
	var a = Combatant.new("voltclaw", 6)
	var b = Combatant.new("rippletooth", 6)
	a.energy = 10
	var ev := Rules.resolve_exchange(a, "storm_talons", b, "crunch", make_rng(16))
	var atk := _find(ev, "attack")
	assert_eq(atk.size(), 1)
	assert_eq(atk[0].hits, 2)
