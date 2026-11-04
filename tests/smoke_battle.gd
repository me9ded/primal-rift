extends SceneTree
## Scene-level smoke test: runs complete battles through the real 3D battle
## scene (models, VFX, UI) with automatic card picks, and checks that every
## battle reaches an outcome and applies rewards. Also checks the knockout
## finisher: at most one per battle, the battle finishes exactly once, the
## time scale is restored, and (last case) skipping it with the controller
## leaves the knocked-out dinosaur down.
## Usage: godot --headless --path . -s res://tests/smoke_battle.gd

const SmokeExit = preload("res://tests/smoke_exit.gd")

const Profile = preload("res://src/core/profile.gd")

const CASES := [
	{"kind": "wild", "region": "verdant_basin", "enemy_team": [["tidecrest", 4]], "enemy_name": "Wild Tidecrest", "personality": "wild"},
	{"kind": "trainer", "trainer_id": "juno", "region": "verdant_basin", "personality": "tactical", "enemy_name": "Juno Vale"},
	{"kind": "trainer", "trainer_id": "hale", "region": "ember_caldera", "personality": "boss", "enemy_name": "Dr. Corvin Hale"},
	{"kind": "wild", "region": "shattered_mesa", "enemy_team": [["boulderdome", 2]], "enemy_name": "Wild Boulderdome", "personality": "wild", "skip_finisher": true},
	{"kind": "wild", "region": "verdant_basin", "enemy_team": [["voltclaw", 2]], "enemy_name": "Wild Voltclaw", "personality": "wild", "abort_finisher": true},
]

var _case := 0
var _scene: Node
var _frames := 0
var _failures: Array = []
var _deadline := 0
var BattleScene: GDScript
var _finished_count := 0
var _finishers_total := 0
var _skip_sent = null  # the finisher we skipped
var _scale_after_skip := -1.0
var _scale_before_slowmo := -1.0
var _aborting := false
var _sig_started: Array = []  # finisher_started args, this case
var _sig_finished: Array = []  # finisher_finished args, this case
var _sig_triggered: Array = []  # model finisher_triggered args, this case


func _initialize() -> void:
	# Loaded at runtime so a compile error fails the test instead of hanging it.
	BattleScene = load("res://src/battle/battle_scene.gd")
	if BattleScene == null or not BattleScene.can_instantiate():
		print("FAIL: battle scene script does not compile")
		quit(1)
		return
	Engine.time_scale = 4.0
	_next.call_deferred()


func _next() -> void:
	if _case >= CASES.size():
		_report()
		return
	var g = root.get_node("Game")
	var p = Profile.new()
	for sp in ["emberfang", "rippletooth", "mossback"]:
		p.add_dino(sp, 12 if _case < 2 else 18, "starter")
	p.set_flag("starter_revived")
	g.profile = p
	g.save_path = "user://smoke_test_save.json"
	g.settings.values.finishers = 2  # whatever the local settings file says
	var cfg: Dictionary = CASES[_case].duplicate(true)
	if cfg.kind == "trainer":
		var t = load("res://src/core/data_db.gd").trainer(cfg.trainer_id)
		cfg["enemy_team"] = t.team
	cfg["seed"] = 1000 + _case
	_scene = BattleScene.new()
	_scene.setup(cfg)
	_scene.auto_play = true
	if cfg.get("skip_finisher", false) or cfg.get("abort_finisher", false):
		_scene.auto_speed = 1.0  # real pacing, so the finisher reaches its slow motion
	g.settings.values.reduced_effects = false
	Engine.time_scale = 4.0
	_finished_count = 0
	_skip_sent = null
	_scale_after_skip = -1.0
	_sig_started = []
	_sig_finished = []
	_sig_triggered = []
	_scene.finisher_started.connect(func(a: String, t: String, id: String): _sig_started.append([a, t, id]))
	_scene.finisher_finished.connect(func(id: String, skipped: bool): _sig_finished.append([id, skipped]))
	_scene.finished.connect(func(o: Dictionary):
		_finished_count += 1
		if _finished_count == 1:
			_on_finished.call_deferred(o))
	root.add_child(_scene)
	_deadline = Time.get_ticks_msec() + 120000
	print("case %d: %s" % [_case, cfg.get("trainer_id", cfg.enemy_name)])


## The visual hooks: each finisher_started has one finisher_finished with the
## same id, both match the model's finisher, and a skip is reported.
func _check_finisher_signals(cfg: Dictionary) -> void:
	var m = _scene.model
	if _sig_started.size() != _scene.finishers_played or _sig_finished.size() != _sig_started.size():
		_failures.append("case %d: %d finisher_started / %d finisher_finished for %d finishers" % [_case, _sig_started.size(), _sig_finished.size(), _scene.finishers_played])
		return
	if _sig_started.is_empty():
		return
	var f: Dictionary = m.finisher
	if f.is_empty() or _sig_started[0] != [f.attacker, f.target, f.id]:
		_failures.append("case %d: finisher_started %s does not match the model's finisher %s" % [_case, str(_sig_started[0]), str(f)])
	if _sig_finished[0][0] != _sig_started[0][2]:
		_failures.append("case %d: finisher_finished id %s" % [_case, _sig_finished[0][0]])
	if cfg.get("skip_finisher", false) and not _sig_finished[0][1]:
		_failures.append("case %d: finisher_finished did not report the skip" % _case)


func _on_finished(outcome: Dictionary) -> void:
	var cfg: Dictionary = CASES[_case]
	if _finished_count != 1:
		_failures.append("case %d finished %d times" % [_case, _finished_count])
	if _scene.finishers_played > 1:
		_failures.append("case %d played %d finishers" % [_case, _scene.finishers_played])
	_finishers_total += _scene.finishers_played
	_check_finisher_signals(cfg)
	if _scene.finisher != null:
		_failures.append("case %d: finisher still running at the end" % _case)
	if cfg.get("skip_finisher", false):
		if _skip_sent == null:
			_failures.append("case %d: no finisher to skip" % _case)
		else:
			if not _skip_sent.skipped:
				_failures.append("case %d: the controller press did not skip the finisher" % _case)
			if not _scene.rigs[_skip_sent.target].fainted:
				_failures.append("case %d: skipped finisher left the target standing" % _case)
			if not _skip_sent.hp_shown:
				_failures.append("case %d: skipped finisher never updated the HP bar" % _case)
			if not is_equal_approx(_scale_after_skip, _scale_before_slowmo):
				_failures.append("case %d: skipping during slow motion left time_scale at %.2f, not %.2f" % [_case, _scale_after_skip, _scale_before_slowmo])
			print("  -> finisher skipped cleanly")
	print("  -> result=%s action=%s rounds=%d xp=%s" % [outcome.result, outcome.action, _scene.model.round_number, outcome.summary.get("total_xp", 0)])
	if not outcome.result in ["victory", "defeat", "draw"]:
		_failures.append("case %d ended with %s" % [_case, outcome.result])
	if outcome.result == "victory" and int(outcome.summary.get("total_xp", 0)) <= 0:
		_failures.append("case %d victory gave no XP" % _case)
	if cfg.kind == "trainer" and outcome.result == "victory":
		var g = root.get_node("Game")
		if not g.profile.has_flag("trainer:" + cfg.trainer_id):
			_failures.append("case %d trainer flag not set" % _case)
	_scene.queue_free()
	_case += 1
	_next.call_deferred()


## Frees the battle in the middle of the finisher's slow motion (leaving the
## scene mid-cinematic) and checks the game isn't left slowed down.
func _abort_check() -> bool:
	if not CASES[_case].get("abort_finisher", false) or _scene == null or not is_instance_valid(_scene):
		return false
	if _scene.finisher and _scene.finisher._prev_scale >= 0.0:
		var before: float = _scene.finisher._prev_scale
		_scene.queue_free()
		await process_frame
		await process_frame
		if not is_equal_approx(Engine.time_scale, before):
			_failures.append("case %d: freeing the battle mid-finisher left time_scale at %.2f" % [_case, Engine.time_scale])
		else:
			print("  -> battle freed mid-finisher; time scale restored to %.2f" % before)
		if _sig_started.size() != 1 or _sig_finished.size() != 1 or not _sig_finished[0][1]:
			_failures.append("case %d: freeing mid-finisher sent %d finisher_started / %s finisher_finished (want 1 / one skipped)" % [_case, _sig_started.size(), str(_sig_finished)])
		_scene = null
		_case += 1
		_next.call_deferred()
		return true
	return false


func _process(_delta: float) -> bool:
	if not _aborting and _case < CASES.size() and _scene and is_instance_valid(_scene) and CASES[_case].get("abort_finisher", false) \
			and _scene.finisher and _scene.finisher._prev_scale >= 0.0:
		_aborting = true
		_abort_check()
		return false
	if _skip_sent and _scale_after_skip < 0.0 and not _skip_sent.active:
		_scale_after_skip = Engine.time_scale
	if _scene and is_instance_valid(_scene) and _scene.finisher and _scene.finisher._prev_scale >= 0.0 \
			and _skip_sent == null and CASES[_case].get("skip_finisher", false):
		_skip_sent = _scene.finisher  # skipped in the middle of the slow motion
		_scale_before_slowmo = _skip_sent._prev_scale
		if Engine.time_scale >= _scale_before_slowmo:
			_failures.append("case %d: no slow motion during the finisher" % _case)
		for pressed in [true, false]:
			var ev := InputEventJoypadButton.new()
			ev.button_index = JOY_BUTTON_A
			ev.pressed = pressed
			Input.parse_input_event(ev)
	if _deadline > 0 and Time.get_ticks_msec() > _deadline:
		_failures.append("case %d timed out (state %s)" % [_case, _scene.model.state if _scene and _scene.model else -1])
		_report()
		return true
	return false


func _report() -> void:
	var g = root.get_node("Game")
	load("res://src/core/save_system.gd").delete(g.save_path)
	Engine.time_scale = 1.0
	if _finishers_total == 0:
		_failures.append("no battle ended on a finisher")
	if _failures.is_empty():
		print("SMOKE BATTLE: PASS (%d battles, %d finishers)" % [CASES.size(), _finishers_total])
		SmokeExit.quit(self, 0)
	else:
		for f in _failures:
			print("FAIL: ", f)
		SmokeExit.quit(self, 1)
