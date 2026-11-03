extends RefCounted
## Battle state machine. Owns both teams and drives rounds:
##
##   INTRO -> PLAYER_SELECT -> ENEMY_SELECT -> RESOLVE -> STATUS -> ROUND_END
##         -> ANIMATE -> (PLAYER_SELECT | VICTORY | DEFEAT) -> REWARDS -> EXIT
##
## The presentation layer calls submit_player_action(), plays back the returned
## events, then calls animation_finished(). Inputs outside PLAYER_SELECT are
## rejected, so double clicks and mid-animation presses do nothing.
##
## Every number is final when submit_player_action() returns: playback only
## shows it. The signals below fire at that moment, before playback, so a
## listener can prepare presentation without waiting on it.

const DataDB = preload("res://src/core/data_db.gd")
const Rules = preload("res://src/core/combat/combat_rules.gd")
const EnemyAI = preload("res://src/core/combat/enemy_ai.gd")
const Combatant = preload("res://src/core/combat/combatant.gd")
const FinisherRules = preload("res://src/core/combat/finisher_rules.gd")

signal state_changed(new_state: int)
## A round was resolved; `events` is what submit_player_action() returns.
signal round_resolved(round_number: int, events: Array)
## The battle's result is final: "victory", "defeat", "draw" or "fled".
signal battle_decided(result: String)
## The round's deciding blow is a finisher (see finisher_rules.gd).
## Sides are "a" (player) / "b" (foe).
signal finisher_triggered(attacker_side: String, target_side: String, finisher_id: String)

enum State { INTRO, PLAYER_SELECT, ENEMY_SELECT, RESOLVE, ANIMATE, STATUS, ROUND_END, VICTORY, DEFEAT, REWARDS, EXIT }

var state: int = State.INTRO
var player_team: Array = []
var enemy_team: Array = []
var p_index := 0
var e_index := 0
var rng := RandomNumberGenerator.new()
var ai
var config: Dictionary = {}
var round_number := 0
var history: Array = []  # player categories, oldest first
var result := ""  # "victory", "defeat", "draw", "fled"
var defeated_enemies: Array = []  # Combatants knocked out, for rewards
var participants: Dictionary = {}  # player instance uid -> true
var _pending_state: int = State.PLAYER_SELECT
var last_enemy_action := ""
var finisher: Dictionary = {}  # FinisherRules.mark() of the deciding round, or {}
var rewards_applied := false  # set by Campaign.apply_battle_result
var reward_summary: Dictionary = {}


## config keys: kind ("wild"|"trainer"), personality, trainer_id, region, seed
func _init(p_team: Array = [], e_team: Array = [], p_config: Dictionary = {}) -> void:
	player_team = p_team
	enemy_team = e_team
	config = p_config
	rng.seed = int(config.get("seed", Time.get_ticks_usec()))
	ai = EnemyAI.new(config.get("personality", "wild"))
	p_index = maxi(0, _next_alive(player_team, 0))  # a fainted lead sits out


func set_state(s: int) -> void:
	state = s
	state_changed.emit(s)


func player():
	return player_team[p_index] if p_index < player_team.size() else null


func enemy():
	return enemy_team[e_index] if e_index < enemy_team.size() else null


func begin() -> Array:
	set_state(State.INTRO)
	var p = player()
	if p:
		participants[p.instance_uid] = true
	return [{"type": "intro", "player": p.display_name if p else "", "enemy": enemy().display_name if enemy() else ""}]


## Called once the intro presentation has finished.
func intro_finished() -> void:
	if state == State.INTRO:
		set_state(State.PLAYER_SELECT)


## Card data for the UI: every learned move plus Brace, with availability.
func player_options() -> Array:
	var p = player()
	var out: Array = []
	if p == null:
		return out
	for id in p.move_ids + ["brace"]:
		var check: Dictionary = p.check_action(id)
		out.append({"id": id, "usable": check.ok, "reason": check.reason, "move": DataDB.get_move(id),
			"estimate": 0.0 if id == "brace" else Rules.estimate_damage(p, enemy(), id),
			"element": "none" if id == "brace" else p.move_element(id)})
	return out


## Returns the round's events, or [] if the action was rejected.
func submit_player_action(action_id: String) -> Array:
	if state != State.PLAYER_SELECT:
		return []
	var p = player()
	var e = enemy()
	if p == null or e == null or not p.check_action(action_id).ok:
		return []
	round_number += 1
	set_state(State.ENEMY_SELECT)
	# The AI chooses before the player's pick is recorded anywhere it can see.
	var enemy_action: String = ai.choose(e, p, history.duplicate(), rng, e_index == enemy_team.size() - 1)
	if not e.check_action(enemy_action).ok:
		enemy_action = "brace"
	last_enemy_action = enemy_action
	set_state(State.RESOLVE)
	var events: Array = Rules.resolve_exchange(p, action_id, e, enemy_action, rng)
	history.append(Rules.category(action_id))
	set_state(State.STATUS)
	events.append_array(Rules.end_of_round(p, e))
	set_state(State.ROUND_END)
	events.append_array(_round_end())
	finisher = FinisherRules.mark(events, {"a": p.species_id, "b": e.species_id})
	set_state(State.ANIMATE)
	round_resolved.emit(round_number, events)
	if result != "":
		battle_decided.emit(result)
	if not finisher.is_empty():
		finisher_triggered.emit(finisher.attacker, finisher.target, finisher.id)
	return events


func _round_end() -> Array:
	var events: Array = []
	var e = enemy()
	if e and e.is_fainted() and not e in defeated_enemies:
		defeated_enemies.append(e)
	var p_alive := _next_alive(player_team, p_index)
	var e_alive := _next_alive(enemy_team, e_index)
	var p_down: bool = player().is_fainted()
	var e_down: bool = enemy().is_fainted()
	if p_down and p_alive < 0 and e_down and e_alive < 0:
		result = "draw"
		_pending_state = State.DEFEAT
		events.append({"type": "result", "result": "draw", "text": "Double knockout! Neither side is left standing."})
		return events
	if e_down and e_alive < 0:
		result = "victory"
		_pending_state = State.VICTORY
		events.append({"type": "result", "result": "victory", "text": "Victory!"})
		return events
	if p_down and p_alive < 0:
		result = "defeat"
		_pending_state = State.DEFEAT
		events.append({"type": "result", "result": "defeat", "text": "Your team is out of the fight."})
		return events
	if e_down:
		e_index = e_alive
		events.append({"type": "switch_in", "side": "b", "index": e_index, "name": enemy().display_name,
			"text": "%s sends out %s!" % [config.get("enemy_name", "The foe"), enemy().display_name]})
	if p_down:
		p_index = p_alive
		participants[player().instance_uid] = true
		events.append({"type": "switch_in", "side": "a", "index": p_index, "name": player().display_name,
			"text": "Go, %s!" % player().display_name})
	_pending_state = State.PLAYER_SELECT
	return events


func _next_alive(team: Array, current: int) -> int:
	for i in range(current, team.size()):
		if not team[i].is_fainted():
			return i
	for i in range(0, current):
		if not team[i].is_fainted():
			return i
	return -1


func animation_finished() -> void:
	if state == State.ANIMATE:
		set_state(_pending_state)


func is_over() -> bool:
	return state in [State.VICTORY, State.DEFEAT, State.REWARDS, State.EXIT]


## Running from a wild battle. Trainer battles cannot be fled.
func flee() -> bool:
	if state != State.PLAYER_SELECT or config.get("kind", "wild") != "wild":
		return false
	result = "fled"
	set_state(State.EXIT)
	battle_decided.emit(result)
	return true


func enter_rewards() -> void:
	if state in [State.VICTORY, State.DEFEAT]:
		set_state(State.REWARDS)


func exit() -> void:
	set_state(State.EXIT)


## Convenience constructor from saved instances and enemy [species, level] pairs.
static func build_team_from_instances(instances: Array) -> Array:
	var out: Array = []
	for inst in instances:
		var c = Combatant.new(inst.species_id, inst.level, inst.uid)
		if inst.nickname != "":
			c.display_name = inst.nickname
		c.hp = mini(inst.current_hp(), c.max_hp)
		out.append(c)
	return out


static func build_enemy_team(pairs: Array) -> Array:
	var out: Array = []
	for pair in pairs:
		out.append(Combatant.new(String(pair[0]), int(pair[1]), ""))
	return out
