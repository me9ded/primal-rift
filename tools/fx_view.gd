extends SceneTree
## Captures battle effects in the arena for visual review (needs a display):
## the signature wind-up with its cut-in, then every element's hit.
## Usage: godot --path . -s res://tools/fx_view.gd -- <out_dir>

const EnvKit = preload("res://src/world/env_kit.gd")
const ArenaBuilder = preload("res://src/world/arena_builder.gd")
const Builder = preload("res://src/visual/dino_builder.gd")
const Vfx = preload("res://src/visual/vfx.gd")


var _out := ""
var _world: Node3D
var _cam: Camera3D
var _ui
var _a: Node3D
var _b: Node3D
var _steps: Array = []
var _i := 0
var _frames := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_out = args[0] if args.size() > 0 else ProjectSettings.globalize_path("user://fx_view")
	DirAccess.make_dir_recursive_absolute(_out)
	_world = Node3D.new()
	root.add_child(_world)
	EnvKit.make_environment(_world, "basin")
	EnvKit.ground(_world, "basin", 40.0, 0.0)
	ArenaBuilder.build(_world, "basin")
	_a = Builder.build("emberfang")
	_b = Builder.build("tidecrest")
	for r in [_a, _b]:
		_world.add_child(r)
	_a.position = Vector3(-2.9, 0.15, 0)
	_a.rotation.y = -PI / 2
	_b.position = Vector3(2.9, 0.15, 0)
	_b.rotation.y = PI / 2
	_cam = Camera3D.new()
	_cam.fov = 50
	_world.add_child(_cam)
	_cam.look_at_from_position(Vector3(0, 4.0, 9.2), Vector3(0, 1.1, 0))
	_ui = load("res://src/battle/battle_ui.gd").new()  # runtime load: it uses autoloads
	root.add_child(_ui)
	# [frames to wait before the action, action, frames after it, shot name]
	_steps = [[60, "windup", 14, "windup_cutin"], [50, "windup", 40, "windup_pillar"]]
	for el in ["flame", "tide", "nature", "thunder", "stone", "frost"]:
		_steps.append([40, el, 10, "hit_" + el])


func _process(_d: float) -> bool:
	_frames += 1
	var st: Array = _steps[_i]
	if _frames == st[0]:
		if st[1] == "windup":
			_ui.cut_in("a", "emberfang", "Inferno Rush", "signature", "flame")
			Vfx.windup(_world, _a.global_position, "flame", 1.4, 1.0)
			_a.roar()
		else:
			Vfx.element_hit(_world, _b.center_position(), st[1], 1.3)
			_b.hit(1.0)
	if _frames == st[0] + st[2]:
		root.get_viewport().get_texture().get_image().save_png(_out.path_join("%02d_%s.png" % [_i, st[3]]))
		_i += 1
		_frames = 0
		if _i >= _steps.size():
			return true
	return false
