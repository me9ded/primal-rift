extends "res://tests/test_case.gd"

const EnemyAI = preload("res://src/core/combat/enemy_ai.gd")
const Combatant = preload("res://src/core/combat/combatant.gd")
const Rules = preload("res://src/core/combat/combat_rules.gd")
const DataDB = preload("res://src/core/data_db.gd")

const PERSONALITIES := ["wild", "aggressive", "tactical", "defensive", "boss"]


func test_choices_are_always_valid() -> void:
	var ids := DataDB.species_ids()
	var rng := make_rng(42)
	for i in 400:
		var me = Combatant.new(ids[rng.randi() % ids.size()], rng.randi_range(1, 25))
		var foe = Combatant.new(ids[rng.randi() % ids.size()], rng.randi_range(1, 25))
		me.energy = rng.randi_range(0, 10)
		me.hp = rng.randi_range(1, me.max_hp)
		for m in me.move_ids:
			if rng.randf() < 0.3:
				me.cooldowns[m] = rng.randi_range(0, 3)
		var history: Array = []
		for h in rng.randi_range(0, 8):
			history.append(["power", "speed", "technique", "guard"][rng.randi() % 4])
		var ai = EnemyAI.new(PERSONALITIES[i % PERSONALITIES.size()])
		var pick: String = ai.choose(me, foe, history, rng, rng.randf() < 0.5)
		assert_true(me.check_action(pick).ok, "%s picked unusable %s" % [ai.personality, pick])


func test_prediction_follows_history() -> void:
	var ai = EnemyAI.new("tactical")
	var p: Dictionary = ai.predict_player(["power", "power", "power", "power", "power"], 0.9)
	assert_true(p.power > p.speed and p.power > p.technique and p.power > p.guard)
	var total := 0.0
	for k in p:
		total += p[k]
	assert_near(total, 1.0, 0.001, "probabilities sum to 1")
	var flat: Dictionary = ai.predict_player([], 0.9)
	assert_near(flat.power, flat.speed, 0.001, "no history means no bias between attacks")


func test_tactical_ai_counters_a_power_spammer() -> void:
	var rng := make_rng(7)
	var history: Array = []
	for i in 8:
		history.append("power")
	var counters := 0
	var n := 300
	for i in n:
		var me = Combatant.new("voltclaw", 10)
		var foe = Combatant.new("cragshell", 10)
		var ai = EnemyAI.new("tactical")
		var pick: String = ai.choose(me, foe, history, rng)
		if Rules.category(pick) == "speed":
			counters += 1
	assert_true(counters > n * 0.45, "tactical AI picks Speed against Power spam (%d/%d)" % [counters, n])


func test_wild_ai_is_less_predictable_than_tactical() -> void:
	var history: Array = ["power", "power", "power", "power", "power", "power"]
	var spread := {}
	for pers in ["wild", "tactical"]:
		var rng := make_rng(11)
		var cats := {}
		for i in 200:
			var me = Combatant.new("emberfang", 8)
			var foe = Combatant.new("rippletooth", 8)
			var pick: String = EnemyAI.new(pers).choose(me, foe, history, rng)
			cats[Rules.category(pick)] = true
		spread[pers] = cats.size()
	assert_true(spread.wild >= spread.tactical, "wild AI explores at least as many categories")


func test_defensive_ai_values_healing_when_hurt() -> void:
	var me = Combatant.new("tidecrest", 6)
	var foe = Combatant.new("emberfang", 6)
	me.hp = int(me.max_hp * 0.25)
	me.energy = 6
	var d = EnemyAI.new("defensive")
	var a = EnemyAI.new("aggressive")
	d.choose(me, foe, [], make_rng(1))
	a.choose(me, foe, [], make_rng(1))
	assert_true(d.last_scores.has("resonant_call"))
	var d_gap: float = d.last_scores.resonant_call - d.last_scores.crunch if d.last_scores.has("crunch") else d.last_scores.resonant_call - d.last_scores.tail_slam
	var a_gap: float = a.last_scores.resonant_call - a.last_scores.tail_slam
	assert_true(d_gap > a_gap, "defensive prefers healing more than aggressive (%.1f vs %.1f)" % [d_gap, a_gap])


func test_boss_phase_change() -> void:
	var me = Combatant.new("pyrothrax", 20)
	var ai = EnemyAI.new("boss")
	assert_false(ai.profile_for(me, true).get("phase2", false))
	me.hp = int(me.max_hp * 0.3)
	assert_true(ai.profile_for(me, true).get("phase2", false), "phase 2 below half HP on last dinosaur")
	assert_false(ai.profile_for(me, false).get("phase2", false), "only the final dinosaur triggers phase 2")


func test_ai_takes_lethal_opportunity() -> void:
	var rng := make_rng(3)
	var lethal := 0
	for i in 100:
		var me = Combatant.new("boulderdome", 12)
		var foe = Combatant.new("tidecrest", 12)
		foe.hp = 5
		var pick: String = EnemyAI.new("aggressive").choose(me, foe, [], rng)
		if pick != "brace" and Rules.estimate_damage(me, foe, pick) >= 5:
			lethal += 1
	assert_true(lethal > 80, "aggressive AI goes for the knockout (%d/100)" % lethal)


## Fairness: with the same seed and history, the enemy's choice for a round
## is identical whatever card the player submits that round.
func test_enemy_choice_ignores_current_player_pick() -> void:
	const BattleModel = preload("res://src/core/combat/battle_model.gd")
	for personality in PERSONALITIES:
		for seed_value in [1, 7, 99]:
			var picks := {}
			for player_action in ["crunch", "quick_snap", "feint", "brace"]:
				var p_team := BattleModel.build_enemy_team([["emberfang", 10]])
				var e_team := BattleModel.build_enemy_team([["voltclaw", 10]])
				var m = BattleModel.new(p_team, e_team, {"kind": "trainer", "personality": personality, "seed": seed_value})
				m.begin()
				m.intro_finished()
				assert_true(m.submit_player_action(player_action).size() > 0, "player action %s accepted" % player_action)
				picks[m.last_enemy_action] = true
			assert_eq(picks.size(), 1, "%s seed %d changed its pick with the player's card: %s" % [personality, seed_value, str(picks.keys())])
