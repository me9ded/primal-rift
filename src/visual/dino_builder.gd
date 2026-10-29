extends RefCounted
## Instantiates a dinosaur from its forged, skinned model
## (assets/models/dinos/<species>.glb, made by tools/forge/forge.py) and
## attaches the skeleton-driven DinoRig with per-instance cel materials.
## Dinosaurs face -Z and stand on y = 0.

const DataDB = preload("res://src/core/data_db.gd")
const DinoRig = preload("res://src/visual/dino_rig.gd")
const CREATURE := preload("res://assets/shaders/creature.gdshader")
const OUTLINE := preload("res://assets/shaders/creature_outline.gdshader")
const EYE := preload("res://assets/shaders/eye.gdshader")
const MODEL_DIR := "res://assets/models/dinos/"
## Textured remakes made in Blender (tools/blender/remake_dino.py): the same
## skeleton, a lighter mesh, an albedo (glow mask in alpha) and a normal map.
const HD_DIR := "res://assets/models/dinos_hd/"

static var outlines_enabled := true
## Use an HD remake where one exists. Game sets it from the "hd_dinos"
## setting; the --hd-dinos and --forged-dinos user arguments override that.
static var use_hd := hd_from_args(true)
static var _scenes: Dictionary = {}


static func hd_from_args(setting: bool) -> bool:
	var args := OS.get_cmdline_user_args()
	if "--hd-dinos" in args:
		return true
	if "--forged-dinos" in args:
		return false
	return setting


static func model_path(species_id: String) -> String:
	if use_hd and has_hd(species_id):
		return HD_DIR + species_id + ".glb"
	return MODEL_DIR + species_id + ".glb"


static func has_hd(species_id: String) -> bool:
	return ResourceLoader.exists(HD_DIR + species_id + ".glb") \
		and ResourceLoader.exists(HD_DIR + species_id + "_albedo.png") \
		and ResourceLoader.exists(HD_DIR + species_id + "_normal.png")


static func has_model(species_id: String) -> bool:
	return ResourceLoader.exists(model_path(species_id))


## Returns a Node3D with the DinoRig script attached.
static func build(species_id: String) -> Node3D:
	var sp := DataDB.get_species(species_id)
	if not has_model(species_id):
		# Every shipped species has a forged model (checked by test_data);
		# a new species must be forged with tools/forge/forge.py first.
		push_error("no forged model for species '%s' (run tools/forge/forge.py)" % species_id)
		species_id = "emberfang"
	var model: Dictionary = sp.get("model", {})
	var features: Dictionary = model.get("features", {})
	var colors: Dictionary = model.get("colors", {})
	var path := model_path(species_id)
	if not _scenes.has(path):
		_scenes[path] = load(path)
	var inst: Node3D = (_scenes[path] as PackedScene).instantiate()

	var root := Node3D.new()
	root.name = sp.get("name", species_id)
	root.set_script(DinoRig)
	var rig = root
	rig.species_id = species_id
	rig.plan = model.get("plan", "theropod")
	var motion := Node3D.new()
	motion.name = "Motion"
	root.add_child(motion)
	motion.add_child(inst)
	rig.motion = motion

	var skel: Skeleton3D = inst.find_children("*", "Skeleton3D", true, false)[0]
	var mesh_inst: MeshInstance3D = inst.find_children("*", "MeshInstance3D", true, false)[0]
	var s := float(model.get("scale", 1.0))

	var skin := ShaderMaterial.new()
	skin.shader = CREATURE
	if path.begins_with(HD_DIR):
		skin.set_shader_parameter("use_textures", true)
		skin.set_shader_parameter("albedo_tex", load(HD_DIR + species_id + "_albedo.png"))
		skin.set_shader_parameter("normal_tex", load(HD_DIR + species_id + "_normal.png"))
		skin.set_shader_parameter("normal_depth", 0.7)
	if features.get("glow", false):
		skin.set_shader_parameter("glow_strength", 2.4)
		skin.set_shader_parameter("glow_color", Color.from_string(colors.get("glow", colors.get("accent", "#ff8a2a")), Color.ORANGE))
	if outlines_enabled:
		var o := ShaderMaterial.new()
		o.shader = OUTLINE
		o.set_shader_parameter("thickness", 0.011 / s)
		skin.next_pass = o
	var eye := ShaderMaterial.new()
	eye.shader = EYE
	eye.set_shader_parameter("round_pupil", model.get("pupil", "slit") == "round")
	var mesh := mesh_inst.mesh
	for i in mesh.get_surface_count():
		mesh_inst.set_surface_override_material(i, eye if _surface_name(mesh, i) == "eye" else skin)
	mesh_inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	rig.materials = [skin, eye]

	root.scale = Vector3.ONE * s
	rig.model_scale = s
	var aabb := mesh_inst.get_aabb()
	rig.height = aabb.end.y * s
	rig.length = aabb.size.z * s
	rig.flyer = features.get("flyer", rig.plan == "ptero")
	rig.setup(skel, aabb)
	return root


static func _surface_name(mesh: Mesh, i: int) -> String:
	if mesh is ArrayMesh:
		var n: String = (mesh as ArrayMesh).surface_get_name(i)
		if n != "":
			return n
	var m := mesh.surface_get_material(i)
	return m.resource_name if m else ""
