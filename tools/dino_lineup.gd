extends SceneTree
## Renders every species in a lineup and saves screenshots for visual review.
## Usage (needs a display): godot --path . -s res://tools/dino_lineup.gd

const DataDB = preload("res://src/core/data_db.gd")
const Builder = preload("res://src/visual/dino_builder.gd")

var _frames := 0
var _cam: Camera3D
var _shots := 0
var _out := ""


func _initialize() -> void:
	_out = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ProjectSettings.globalize_path("user://lineup")
	DirAccess.make_dir_recursive_absolute(_out)
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.7, 0.85)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.65, 0.75)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(80, 40)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.42, 0.55, 0.32)
	ground.material_override = gm
	world.add_child(ground)
	var ids := DataDB.species_ids()
	for i in ids.size():
		var d := Builder.build(ids[i])
		d.position = Vector3((i % 7) * 4.2 - 12.6, 0, (i / 7) * 5.0)
		d.rotation.y = deg_to_rad(-70)
		world.add_child(d)
		var lbl := Label3D.new()
		lbl.text = DataDB.get_species(ids[i]).name
		lbl.position = d.position + Vector3(0, 3.6, 0)
		lbl.font_size = 64
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		world.add_child(lbl)
	_cam = Camera3D.new()
	world.add_child(_cam)
	_cam.position = Vector3(0, 7, 17)
	_cam.look_at(Vector3(0, 1.0, 2.5))


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 30:
		_save("lineup_wide.png")
		_cam.position = Vector3(-8.5, 2.6, 6.5)
		_cam.look_at(Vector3(-8.5, 1.0, 0))
	elif _frames == 45:
		_save("lineup_close_a.png")
		_cam.position = Vector3(4.2, 2.6, 6.5)
		_cam.look_at(Vector3(4.2, 1.0, 0))
	elif _frames == 60:
		_save("lineup_close_b.png")
		_cam.position = Vector3(-6.3, 2.8, 11.5)
		_cam.look_at(Vector3(-6.3, 1.0, 5))
	elif _frames == 75:
		_save("lineup_close_c.png")
		_cam.position = Vector3(6.3, 2.8, 11.5)
		_cam.look_at(Vector3(6.3, 1.0, 5))
	elif _frames == 90:
		_save("lineup_close_d.png")
		return true
	return false


func _save(name: String) -> void:
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(_out.path_join(name))
	print("saved ", _out.path_join(name))
