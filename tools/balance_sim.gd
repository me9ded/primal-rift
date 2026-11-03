extends SceneTree
## Balance report: simulates each trainer battle with a "thoughtful player"
## (tactical AI) at the team levels a player is expected to have.
## Usage: godot --headless --path . -s res://tools/balance_sim.gd

const BattleModel = preload("res://src/core/combat/battle_model.gd")
const EnemyAI = preload("res://src/core/combat/enemy_ai.gd")
const DataDB = preload("res://src/core/data_db.gd")

## Single-dinosaur scenarios stand for a starter, so they face the trainer's
## "starter_teams" entry for that element when it has one.
const SCENARIOS := [
	["kit", [["emberfang", 6]]],
	["kit", [["rippletooth", 6]]],
	["kit", [["mossback", 6]]],
	["kit", [["scorchcrest", 6]]],
	["kit", [["tidecleaver", 6]]],
	["kit", [["fernback", 6]]],
	["kit", [["voltdome", 6]]],
	["kit", [["bouldermaul", 6]]],
	["kit", [["galewing", 6]]],
	["juno", [["emberfang", 8], ["tidecrest", 7], ["voltclaw", 7]]],
	["juno", [["rippletooth", 8], ["tidecrest", 7], ["voltclaw", 7]]],
	["juno", [["mossback", 8], ["tidecrest", 7], ["voltclaw", 7]]],
	["moss", [["emberfang", 11], ["voltclaw", 10], ["boulderdome", 10]]],
	["brask", [["emberfang", 13], ["voltclaw", 12], ["rimehorn", 12]]],
	["vex", [["rippletooth", 16], ["boulderdome", 15], ["skyrend", 15]]],
	["hale", [["rippletooth", 19], ["skyrend", 18], ["verdantitan", 18]]],
]


func _initialize() -> void:
	var player_ai = EnemyAI.new("tactical")
	for sc in SCENARIOS:
		var t := DataDB.trainer(sc[0])
		var wins := 0
		var rounds_total := 0
		var n := 200
		for s in n:
			var p := BattleModel.build_enemy_team(sc[1])
			var team: Array = t.team
			var lead_el: String = DataDB.get_species(sc[1][0][0]).get("element", "")
			if sc[1].size() == 1 and t.get("starter_teams", {}).has(lead_el):
				team = t.starter_teams[lead_el]  # solo scenarios stand for a starter
			var e := BattleModel.build_enemy_team(team)
			var m = BattleModel.new(p, e, {"kind": "trainer", "personality": t.personality, "seed": s})
			m.begin()
			m.intro_finished()
			var rng := RandomNumberGenerator.new()
			rng.seed = s * 7 + 1
			var guard := 0
			var hist: Array = []
			while not m.is_over() and guard < 300:
				# The stand-in player reads the enemy's revealed history, like a real player.
				var act: String = player_ai.choose(m.player(), m.enemy(), hist, rng)
				m.submit_player_action(act)
				hist.append(preload("res://src/core/combat/combat_rules.gd").category(m.last_enemy_action))
				m.animation_finished()
				guard += 1
			rounds_total += m.round_number
			if m.result == "victory":
				wins += 1
		print("%-6s %-30s win rate %3d%%   avg rounds %.1f" % [sc[0], str(sc[1].map(func(x): return x[0])), int(100.0 * wins / n), float(rounds_total) / n])
	quit(0)
