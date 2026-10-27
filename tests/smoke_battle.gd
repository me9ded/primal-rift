extends SceneTree
## Scene-level smoke test: runs complete battles through the real 3D battle
## scene (models, VFX, UI) with automatic card picks, and checks that every
## battle reaches an outcome and applies rewards.
## Usage: godot --headless --path . -s res://tests/smoke_battle.gd

const Profile = preload("res://src/core/profile.gd")

const CASES := [
	{"kind": "wild", "region": "verdant_basin", "enemy_team": [["tidecrest", 4]], "enemy_name": "Wild Tidecrest", "personality": "wild"},
	{"kind": "trainer", "trainer_id": "juno", "region": "verdant_basin", "personality": "tactical", "enemy_name": "Juno Vale"},
	{"kind": "trainer", "trainer_id": "hale", "region": "ember_caldera", "personality": "boss", "enemy_name": "Dr. Corvin Hale"},
]

var _case := 0
var _scene: Node
var _frames := 0
var _failures: Array = []
var _deadline := 0
var BattleScene: GDScript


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
	var cfg: Dictionary = CASES[_case].duplicate(true)
	if cfg.kind == "trainer":
		var t = load("res://src/core/data_db.gd").trainer(cfg.trainer_id)
		cfg["enemy_team"] = t.team
	cfg["seed"] = 1000 + _case
	_scene = BattleScene.new()
	_scene.setup(cfg)
	_scene.auto_play = true
	_scene.finished.connect(_on_finished)
	root.add_child(_scene)
	_deadline = Time.get_ticks_msec() + 120000
	print("case %d: %s" % [_case, cfg.get("trainer_id", cfg.enemy_name)])


func _on_finished(outcome: Dictionary) -> void:
	var cfg: Dictionary = CASES[_case]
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


func _process(_delta: float) -> bool:
	if _deadline > 0 and Time.get_ticks_msec() > _deadline:
		_failures.append("case %d timed out (state %s)" % [_case, _scene.model.state if _scene and _scene.model else -1])
		_report()
		return true
	return false


func _report() -> void:
	var g = root.get_node("Game")
	load("res://src/core/save_system.gd").delete(g.save_path)
	Engine.time_scale = 1.0
	if _failures.is_empty():
		print("SMOKE BATTLE: PASS (%d battles)" % CASES.size())
		quit(0)
	else:
		for f in _failures:
			print("FAIL: ", f)
		quit(1)
