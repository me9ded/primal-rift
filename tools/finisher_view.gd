extends SceneTree
## Captures frames of a knockout finisher for review (needs a window, not
## --headless). Runs a battle at normal pace with automatic card picks, the
## player's `--species` against a weak `--foe`, and once the finisher starts
## saves a frame every `--every` seconds of real time into `--shots`.
## Usage: godot --path . --resolution 1280x720 -s res://tools/finisher_view.gd -- --shots=/abs/dir [--species=emberfang --foe=boulderdome --every=0.15 --mode=2]

const Profile = preload("res://src/core/profile.gd")

var species := "emberfang"
var foe := "boulderdome"
var shots := ""
var every := 0.15
var mode := 2
var _scene: Node
var _n := 0
var _next_shot := 0
var _capturing := false
var _done_at := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--species="):
			species = v
		elif a.begins_with("--foe="):
			foe = v
		elif a.begins_with("--shots="):
			shots = v
		elif a.begins_with("--every="):
			every = float(v)
		elif a.begins_with("--mode="):
			mode = int(v)
	if shots == "":
		print("pass -- --shots=/abs/dir")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(shots)
	var g = root.get_node("Game")
	var p = Profile.new()
	p.add_dino(species, 30, "starter")
	p.set_flag("starter_revived")
	g.profile = p
	g.save_path = "user://finisher_view_save.json"
	g.settings.values.finishers = mode
	g.settings.values.reduced_effects = false
	g.settings.values.camera_shake = true
	_scene = load("res://src/battle/battle_scene.gd").new()
	_scene.setup({"kind": "wild", "region": "shattered_mesa", "enemy_team": [[foe, 2]], "enemy_name": "Wild", "seed": 7})
	_scene.auto_play = true
	_scene.auto_speed = 1.0
	_scene.auto_continue = false
	root.add_child(_scene)


func _process(_d: float) -> bool:
	if _scene == null:
		return false
	var now := Time.get_ticks_msec()
	if not _capturing and _scene.finisher != null:
		_capturing = true
		_next_shot = now
		print("finisher started: %s (%s)" % [species, _scene.finisher.style])
	if _capturing and now >= _next_shot:
		RenderingServer.force_draw(false)
		var img := root.get_texture().get_image()
		img.save_png("%s/%s_%02d.png" % [shots, species, _n])
		_n += 1
		_next_shot = now + int(every * 1000.0)
		if _scene.finisher == null and _done_at == 0:
			_done_at = now + 900
	if _done_at > 0 and now > _done_at:
		print("saved %d frames" % _n)
		quit()
	return false
