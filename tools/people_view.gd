extends SceneTree
## Renders characters for visual review (needs a display): a lineup (with
## more than one id), then front / face / side / back shots of the first id,
## idle and walking. Shots keep their numbers whether or not there is a
## lineup (02_face is always the face), and repeat runs match: the idle
## motion starts from a fixed seed and waits are in seconds, not frames.
## Arguments starting with "--" are options, not ids: --forged-dinos renders
## the forged models, --hd-dinos the HD ones (default: HD when they exist).
## Usage: godot --path . -s res://tools/people_view.gd -- <out_dir> [id ...] [--forged-dinos]

var _out := ""
var _cam: Camera3D
var _shots: Array = []
var _people: Array = []
var _i := 0
var _wait := 0.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_out = args[0] if args.size() > 0 else ProjectSettings.globalize_path("user://people_view")
	var ids: Array = []
	for a in args.slice(1):
		if not a.begins_with("--"):
			ids.append(a)
	if ids.is_empty():
		ids = ["player"]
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
	seed(1)  # each person starts its idle motion at a random phase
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
	# [number, name, camera, target, walk]; the number is fixed per shot.
	if n > 1:
		_shots.append([0, "lineup", Vector3(0, 1.3, 1.6 + n * 0.75), Vector3(0, 0.9, 0), 0.0])
	_shots += [
		[1, "front", Vector3(x0 + 0.9, 1.25, 3.2), Vector3(x0, 0.9, 0), 0.0],
		[2, "face", Vector3(x0 + 0.25, 1.55, 0.95), Vector3(x0, 1.47, 0), 0.0],
		[3, "side", Vector3(x0 + 3.4, 1.1, 0.0), Vector3(x0, 0.9, 0), 0.0],
		[4, "back", Vector3(x0 - 1.2, 1.5, -3.0), Vector3(x0, 0.95, 0), 0.0],
		[5, "walk", Vector3(x0 + 3.2, 1.1, 0.6), Vector3(x0, 0.9, 0), 1.0],
		[6, "run", Vector3(x0 + 3.2, 1.1, 0.6), Vector3(x0, 0.9, 0), 1.4],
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
	_cam.look_at_from_position(s[2], s[3])
	for p in _people:
		p.walk = s[4]
	_wait = 0.35


func _process(delta: float) -> bool:
	_wait -= delta
	if _wait > 0.0:
		return false
	# macOS stops drawing a window it considers hidden (behind others, or the
	# display asleep) while the script keeps running, so without this the
	# capture can be a stale frame from an earlier shot.
	RenderingServer.force_draw(false)
	var img := root.get_viewport().get_texture().get_image()
	var path := _out.path_join("%02d_%s.png" % [_shots[_i][0], _shots[_i][1]])
	img.save_png(path)
	_i += 1
	if _i >= _shots.size():
		return true
	_setup()
	return false
