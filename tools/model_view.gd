extends SceneTree
## Renders one species from several angles and in several poses for visual
## review (needs a display).
## Usage: godot --path . -s res://tools/model_view.gd -- <species_id> <out_dir>

const Builder = preload("res://src/visual/dino_builder.gd")

var _out := ""
var _rig: Node3D
var _cam: Camera3D
var _shots: Array = []
var _i := 0
var _wait := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var sid: String = args[0] if args.size() > 0 else "emberfang"
	_out = args[1] if args.size() > 1 else ProjectSettings.globalize_path("user://model_view")
	DirAccess.make_dir_recursive_absolute(_out)
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.48, 0.72, 0.95)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.62, 0.66, 0.9)
	e.ambient_light_energy = 0.75
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -40, 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.5, 0.72, 0.36)
	ground.material_override = gm
	world.add_child(ground)
	_rig = Builder.build(sid)
	world.add_child(_rig)
	_cam = Camera3D.new()
	_cam.fov = 40
	world.add_child(_cam)
	var h: float = _rig.height
	var l: float = _rig.length
	var d := maxf(h * 2.0, l * 1.3) + 1.0
	_shots = [
		["front34", Vector3(-d * 0.55, h * 0.6, -d * 0.75), Vector3(0, h * 0.45, 0), ""],
		["side", Vector3(-d, h * 0.5, 0.2), Vector3(0, h * 0.45, 0.2), ""],
		["back34", Vector3(d * 0.6, h * 0.8, d * 0.7), Vector3(0, h * 0.45, 0), ""],
		["head", Vector3(-1.4, h * 0.9, -l * 0.5 - 1.2), Vector3(0, h * 0.8, -l * 0.35), ""],
		["bite", Vector3(-d * 0.55, h * 0.6, -d * 0.75), Vector3(0, h * 0.45, 0), "bite"],
		["roar", Vector3(-d * 0.55, h * 0.6, -d * 0.75), Vector3(0, h * 0.45, 0), "roar"],
		["walk", Vector3(-d, h * 0.5, 0.2), Vector3(0, h * 0.45, 0.2), "walk"],
		["hit", Vector3(-d * 0.55, h * 0.6, -d * 0.75), Vector3(0, h * 0.45, 0), "hit"],
	]
	_setup_shot()


func _setup_shot() -> void:
	var s: Array = _shots[_i]
	_cam.look_at_from_position(s[1], s[2])
	_rig.reset_pose()
	_rig.walk_amount = 0.0
	_wait = 30
	match s[3]:
		"bite":
			_rig.attack("bite", 1.0)
			_wait = 9
		"roar":
			_rig.roar()
			_wait = 22
		"walk":
			_rig.walk_amount = 1.0
			_wait = 25
		"hit":
			_rig.hit(1.0)
			_wait = 4


func _process(_d: float) -> bool:
	_wait -= 1
	if _wait > 0:
		return false
	var img := root.get_viewport().get_texture().get_image()
	var path := _out.path_join("%02d_%s.png" % [_i, _shots[_i][0]])
	img.save_png(path)
	print("saved ", path, " frames ", Engine.get_frames_drawn(), " cam ", _cam.global_position)
	_i += 1
	if _i >= _shots.size():
		return true
	_setup_shot()
	return false
