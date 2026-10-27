extends SceneTree
## Renders a battle arena with two dinosaurs from the battle camera angles
## for visual review (needs a display).
## Usage: godot --path . -s res://tools/arena_view.gd -- <theme> <species_a> <species_b> <out_dir>

const EnvKit = preload("res://src/world/env_kit.gd")
const ArenaBuilder = preload("res://src/world/arena_builder.gd")
const Builder = preload("res://src/visual/dino_builder.gd")

var _out := ""
var _cam: Camera3D
var _shots: Array = []
var _i := 0
var _wait := 0
var _rigs: Array = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var theme: String = args[0] if args.size() > 0 else "basin"
	_out = args[3] if args.size() > 3 else ProjectSettings.globalize_path("user://arena_view")
	DirAccess.make_dir_recursive_absolute(_out)
	var world := Node3D.new()
	root.add_child(world)
	EnvKit.make_environment(world, theme)
	EnvKit.ground(world, theme, 40.0, 0.0)
	if ArenaBuilder.supports(theme):
		ArenaBuilder.build(world, theme)
	for i in 2:
		var r = Builder.build(args[1 + i] if args.size() > 1 + i else "emberfang")
		world.add_child(r)
		r.position = Vector3(-2.9 if i == 0 else 2.9, 0.15, 0)
		r.rotation.y = -PI / 2 if i == 0 else PI / 2
		_rigs.append(r)
	_cam = Camera3D.new()
	_cam.fov = 50
	world.add_child(_cam)
	_shots = [
		["home", Vector3(0, 4.0, 9.2), Vector3(0, 1.1, 0)],
		["attack_a", Vector3(-6.5, 2.4, 3.2), Vector3(1.0, 1.1, 0)],
		["focus_b", Vector3(-0.6, 2.0, 4.6), Vector3(2.9, 1.2, 0)],
		["wide_back", Vector3(4, 6.5, 16), Vector3(0, 1.5, -6)],
		["intro_b", Vector3(6.4, 1.75, 4.5), Vector3(2.9, 1.35, 0)],
	]
	_setup()


func _setup() -> void:
	_cam.look_at_from_position(_shots[_i][1], _shots[_i][2])
	_wait = 40 if _i == 0 else 8


func _process(_d: float) -> bool:
	_wait -= 1
	if _wait > 0:
		return false
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(_out.path_join("%02d_%s.png" % [_i, _shots[_i][0]]))
	print("ARENA fps %d" % Engine.get_frames_per_second())
	_i += 1
	if _i >= _shots.size():
		return true
	_setup()
	return false
