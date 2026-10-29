extends SceneTree
## Renders a forged dinosaur (left) next to its Blender HD remake (right) in
## a battle arena's lighting, from a few angles, and saves the frames.
## Needs a window (not --headless).
## Usage: godot --path . --resolution 1280x720 -s res://tools/hd_compare.gd -- --shots=/abs/dir [--species=emberfang --theme=verdant_basin]

var species := "emberfang"
var theme := "verdant_basin"
var shots := ""
var _cam: Camera3D
var _rigs: Array = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--species="):
			species = v
		elif a.begins_with("--theme="):
			theme = v
		elif a.begins_with("--shots="):
			shots = v
	if shots == "":
		print("pass -- --shots=/abs/dir")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(shots)
	_run.call_deferred()


func _run() -> void:
	var DinoBuilder = load("res://src/visual/dino_builder.gd")
	var EnvKit = load("res://src/world/env_kit.gd")
	var ArenaBuilder = load("res://src/world/arena_builder.gd")
	if not DinoBuilder.has_hd(species):
		print("no HD remake for %s (run tools/blender/remake_dino.py)" % species)
		quit(1)
		return
	var stage := Node3D.new()
	root.add_child(stage)
	EnvKit.make_environment(stage, theme, root.get_node("Game"))
	EnvKit.ground(stage, theme, 40.0, 0.0)
	if ArenaBuilder.supports(theme):
		ArenaBuilder.build(stage, theme)
	for hd in [false, true]:
		DinoBuilder.use_hd = hd
		var rig: Node3D = DinoBuilder.build(species)
		rig.position = Vector3(2.4 if hd else -2.4, 0, 0)
		rig.rotation.y = -PI / 2  # face +X (screen right) for a side view
		stage.add_child(rig)
		_rigs.append(rig)
	DinoBuilder.use_hd = false
	_cam = Camera3D.new()
	_cam.fov = 40.0
	stage.add_child(_cam)
	_cam.current = true
	var h: float = _rigs[0].height
	var shots_list := [
		["side", Vector3(0, h * 0.55, 11.5), Vector3(0, h * 0.45, 0), 0.0],
		["three_quarter", Vector3(0, h * 0.8, 9.0), Vector3(0, h * 0.5, 0), -PI / 4],
		["head_left", Vector3(-2.4 + 1.9, h * 0.95, 2.6), Vector3(-2.4 + 1.1, h * 0.85, 0), 0.0],
		["head_right", Vector3(2.4 + 1.9, h * 0.95, 2.6), Vector3(2.4 + 1.1, h * 0.85, 0), 0.0],
	]
	for i in 30:
		await process_frame  # let the import and shaders settle
	for s in shots_list:
		for r in _rigs:
			r.rotation.y = -PI / 2 + float(s[3])
		_cam.look_at_from_position(s[1], s[2], Vector3.UP)
		for i in 6:
			await process_frame
		RenderingServer.force_draw(false)
		var img := root.get_texture().get_image()
		img.save_png("%s/%s_%s.png" % [shots, species, s[0]])
		print("saved %s" % s[0])
	quit()
