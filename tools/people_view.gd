extends SceneTree
## Renders forged characters for visual review (needs a display): a lineup,
## then front / side / back / face shots of the first id, idle and walking.
## Usage: godot --path . -s res://tools/people_view.gd -- <out_dir> [id ...]

var _out := ""
var _cam: Camera3D
var _shots: Array = []
var _people: Array = []
var _i := 0
var _wait := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_out = args[0] if args.size() > 0 else ProjectSettings.globalize_path("user://people_view")
	var ids: Array = args.slice(1) if args.size() > 1 else ["player"]
	DirAccess.make_dir_recursive_absolute(_out)
	var Humanoid = load("res://src/world/humanoid.gd")
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.78, 0.97)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.66, 0.7, 0.92)
	e.ambient_light_energy = 0.8
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -35, 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.52, 0.74, 0.38)
	ground.material_override = gm
	world.add_child(ground)
	var looks := _looks()
	for k in ids.size():
		var id: String = ids[k]
		var p: Node3D = Humanoid.create(looks.get(id, {}), id)
		p.position = Vector3((k - (ids.size() - 1) * 0.5) * 0.9, 0, 0)
		p.rotation.y = PI
		world.add_child(p)
		_people.append(p)
	_cam = Camera3D.new()
	_cam.fov = 35
	world.add_child(_cam)
	var n := ids.size()
	var x0: float = _people[0].position.x
	if n > 1:
		_shots.append(["lineup", Vector3(0, 1.3, 1.6 + n * 0.75), Vector3(0, 0.9, 0), 0.0])
	_shots += [
		["front", Vector3(x0 + 0.9, 1.25, 3.2), Vector3(x0, 0.9, 0), 0.0],
		["face", Vector3(x0 + 0.25, 1.55, 0.95), Vector3(x0, 1.47, 0), 0.0],
		["side", Vector3(x0 + 3.4, 1.1, 0.0), Vector3(x0, 0.9, 0), 0.0],
		["back", Vector3(x0 - 1.2, 1.5, -3.0), Vector3(x0, 0.95, 0), 0.0],
		["walk", Vector3(x0 + 3.2, 1.1, 0.6), Vector3(x0, 0.9, 0), 1.0],
		["run", Vector3(x0 + 3.2, 1.1, 0.6), Vector3(x0, 0.9, 0), 1.4],
	]
	_setup()


func _looks() -> Dictionary:
	var camp: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/campaign.json"))
	var out := {"player": camp.start.player_look}
	for r in camp.regions.values():
		for npc in r.get("npcs", []):
			out[npc.id] = npc.get("look", {})
	return out


func _setup() -> void:
	var s: Array = _shots[_i]
	_cam.look_at_from_position(s[1], s[2])
	for p in _people:
		p.walk = s[3]
	_wait = 20


func _process(_d: float) -> bool:
	_wait -= 1
	if _wait > 0:
		return false
	var img := root.get_viewport().get_texture().get_image()
	var path := _out.path_join("%02d_%s.png" % [_i, _shots[_i][0]])
	img.save_png(path)
	_i += 1
	if _i >= _shots.size():
		return true
	_setup()
	return false
