extends Node3D
## A person (player tamer or NPC). Uses the skinned character model with cel
## materials and a procedural skeleton animation: the textured Blender remodel
## assets/models/people_hd/<id>.glb (tools/blender/model_person.py) when the
## HD models setting is on and one exists, else the forged
## assets/models/people/<id>.glb (tools/forge/people.py); falls back to a
## primitive figure when no model exists for the id. `look` = campaign.json
## look (coat, skin, hair, hat hex colours, optional scale).

const EnvKit = preload("res://src/world/env_kit.gd")
const CREATURE := preload("res://assets/shaders/creature.gdshader")
const OUTLINE := preload("res://assets/shaders/creature_outline.gdshader")
const EYE := preload("res://assets/shaders/eye.gdshader")
const MODEL_DIR := "res://assets/models/people/"
const HD_DIR := "res://assets/models/people_hd/"
const DinoBuilder = preload("res://src/visual/dino_builder.gd")

static var _scenes: Dictionary = {}

var walk := 0.0  # 0 idle .. ~1.4 run
var _t := 0.0
var _skel: Skeleton3D
var _b: Dictionary = {}
var _materials: Array = []
# primitive fallback
var _legs: Array = []
var _arms: Array = []
var _torso: Node3D
var _head: Node3D


static func model_path(id: String) -> String:
	if DinoBuilder.use_hd and has_hd(id):
		return HD_DIR + id + ".glb"
	return MODEL_DIR + id + ".glb"


static func has_hd(id: String) -> bool:
	return ResourceLoader.exists(HD_DIR + id + ".glb") \
		and ResourceLoader.exists(HD_DIR + id + "_albedo.png") \
		and ResourceLoader.exists(HD_DIR + id + "_normal.png")


static func create(look: Dictionary, id: String = "") -> Node3D:
	var h = new()
	if id != "" and ResourceLoader.exists(model_path(id)):
		h._build_forged(id)
	else:
		h._build(look)
	h.scale = Vector3.ONE * float(look.get("scale", 1.0))
	h._t = randf() * 10.0
	return h


func _build_forged(id: String) -> void:
	var path := model_path(id)
	if not _scenes.has(path):
		_scenes[path] = load(path)
	var inst: Node3D = (_scenes[path] as PackedScene).instantiate()
	add_child(inst)
	_skel = inst.find_children("*", "Skeleton3D", true, false)[0]
	var mi: MeshInstance3D = inst.find_children("*", "MeshInstance3D", true, false)[0]
	var skin := ShaderMaterial.new()
	skin.shader = CREATURE
	skin.set_shader_parameter("saturation", 1.04)
	skin.set_shader_parameter("spec_strength", 0.03)
	skin.set_shader_parameter("shadow_receive", 0.35)
	skin.set_shader_parameter("band_softness", 0.12)
	if path.begins_with(HD_DIR):
		skin.set_shader_parameter("use_textures", true)
		skin.set_shader_parameter("albedo_tex", load(HD_DIR + id + "_albedo.png"))
		skin.set_shader_parameter("normal_tex", load(HD_DIR + id + "_normal.png"))
		skin.set_shader_parameter("normal_depth", 0.5)
	var o := ShaderMaterial.new()
	o.shader = OUTLINE
	o.set_shader_parameter("thickness", 0.0065)
	skin.next_pass = o
	var eye := ShaderMaterial.new()
	eye.shader = EYE
	eye.set_shader_parameter("round_pupil", true)
	eye.set_shader_parameter("iris_radius", 0.7)
	var mesh := mi.mesh
	for i in mesh.get_surface_count():
		var n := (mesh as ArrayMesh).surface_get_name(i) if mesh is ArrayMesh else ""
		mi.set_surface_override_material(i, eye if n == "eye" else skin)
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_materials = [skin, eye]
	for bn in ["hips", "spine", "chest", "neck", "head", "pony",
			"upperarm_L", "forearm_L", "hand_L", "thigh_L", "shin_L", "foot_L",
			"upperarm_R", "forearm_R", "hand_R", "thigh_R", "shin_R", "foot_R"]:
		_b[bn] = _skel.find_bone(bn)


func _process(delta: float) -> void:
	if _skel:
		_animate(delta)
		return
	_t += delta * (2.0 + walk * 7.0)
	var swing := sin(_t) * 0.65 * walk
	for i in _legs.size():
		_legs[i].rotation.x = swing * (1.0 if i == 0 else -1.0)
		_arms[i].rotation.x = -swing * 0.8 * (1.0 if i == 0 else -1.0)
	_torso.position.y = 0.95 + absf(sin(_t)) * 0.05 * walk + sin(_t * 0.5) * 0.01 * (1.0 - walk)
	_head.rotation.y = sin(_t * 0.23) * 0.15 * (1.0 - walk)


func _rot(bone: String, euler: Vector3) -> void:
	var i: int = _b.get(bone, -1)
	if i >= 0:
		_skel.set_bone_pose_rotation(i, Quaternion.from_euler(euler))


## Walk/run cycle blended with an idle (breathing, weight shift, glances).
## Positive X rotation swings a limb forward (characters face -Z).
func _animate(delta: float) -> void:
	var wk := clampf(walk, 0.0, 1.4)
	var run := clampf(wk - 0.8, 0.0, 0.6) / 0.6
	_t += delta * (1.0 + wk * 7.2)
	var ph := _t
	var idle := 1.0 - clampf(wk * 2.0, 0.0, 1.0)
	var stride := (0.55 + run * 0.25) * minf(wk, 1.0)
	var breathe := sin(_t * 0.9) * idle
	for k in [["_L", 1.0], ["_R", -1.0]]:
		var side: String = k[0]
		var sgn: float = k[1]
		var s := sin(ph) * sgn
		var lift := maxf(0.0, -cos(ph) * sgn)  # knee bends while the leg swings forward
		_rot("thigh" + side, Vector3(s * stride - run * 0.08, 0, 0))
		_rot("shin" + side, Vector3(-(lift * (0.9 + run * 0.6)) * minf(wk, 1.0) - 0.05 * wk, 0, 0))
		_rot("foot" + side, Vector3(-s * 0.25 * minf(wk, 1.0) + lift * 0.25 * wk, 0, 0))
		var arm_side := -1.0 if side == "_L" else 1.0
		_rot("upperarm" + side, Vector3(-s * stride * 0.85, 0, arm_side * (0.09 + 0.03 * breathe + run * 0.12)))
		_rot("forearm" + side, Vector3(0.25 + 0.35 * minf(wk, 1.0) + run * 0.7 + 0.05 * breathe, 0, 0))
	var hips: int = _b.hips
	if hips >= 0:
		var bob := absf(sin(ph)) * 0.035 * minf(wk, 1.0) - run * 0.02
		_skel.set_bone_pose_position(hips, _skel.get_bone_rest(hips).origin + Vector3(0, bob + breathe * 0.004, 0))
	_rot("hips", Vector3(0, sin(ph) * 0.12 * minf(wk, 1.0), sin(_t * 0.31) * 0.025 * idle))
	_rot("spine", Vector3(-run * 0.18 - 0.03 * wk, -sin(ph) * 0.1 * minf(wk, 1.0), 0))
	_rot("chest", Vector3(breathe * 0.025, -sin(ph) * 0.06 * minf(wk, 1.0), 0))
	_rot("neck", Vector3(run * 0.12, 0, 0))
	var glance := sin(_t * 0.21) * 0.35 + sin(_t * 0.53) * 0.12
	_rot("head", Vector3(sin(_t * 0.37) * 0.05 * idle, glance * idle, sin(_t * 0.29) * 0.04 * idle))
	_rot("pony", Vector3(-sin(ph * 2.0) * 0.12 * wk - 0.1 * run + sin(_t * 0.8) * 0.04, sin(ph) * 0.15 * wk, 0))


func _build(look: Dictionary) -> void:
	var coat := Color.from_string(look.get("coat", "#3a6ea5"), Color.STEEL_BLUE)
	var skin := Color.from_string(look.get("skin", "#d8a880"), Color.BISQUE)
	var hair := Color.from_string(look.get("hair", "#2a1a14"), Color.BLACK)
	var hat_s: String = look.get("hat", "")
	var pants := coat.darkened(0.55)
	_torso = Node3D.new()
	_torso.position.y = 0.95
	add_child(_torso)
	_part(_torso, _capsule(0.24, 0.78), coat, Vector3(0, 0.3, 0))
	_part(_torso, _box(Vector3(0.36, 0.34, 0.16)), coat.darkened(0.2), Vector3(0, 0.33, 0.2))  # backpack
	_head = Node3D.new()
	_head.position.y = 0.86
	_torso.add_child(_head)
	_part(_head, _sphere(0.2), skin, Vector3.ZERO)
	_part(_head, _sphere(0.21), hair, Vector3(0, 0.06, 0.04), Vector3(1.0, 0.75, 1.0))
	_part(_head, _sphere(0.035), Color(0.08, 0.06, 0.07), Vector3(-0.07, 0.02, -0.18))
	_part(_head, _sphere(0.035), Color(0.08, 0.06, 0.07), Vector3(0.07, 0.02, -0.18))
	if hat_s != "":
		var hat := Color.from_string(hat_s, Color.DARK_SLATE_BLUE)
		_part(_head, _cyl(0.22, 0.22, 0.12), hat, Vector3(0, 0.15, 0))
		_part(_head, _box(Vector3(0.3, 0.03, 0.2)), hat, Vector3(0, 0.1, -0.2))
	for side in [-1, 1]:
		var leg := Node3D.new()
		leg.position = Vector3(0.11 * side, 0.92, 0)
		add_child(leg)
		_part(leg, _capsule(0.09, 0.85), pants, Vector3(0, -0.45, 0))
		_part(leg, _box(Vector3(0.14, 0.09, 0.26)), Color(0.15, 0.12, 0.1), Vector3(0, -0.88, -0.04))
		_legs.append(leg)
		var arm := Node3D.new()
		arm.position = Vector3(0.3 * side, 0.6, 0)
		_torso.add_child(arm)
		_part(arm, _capsule(0.075, 0.62), coat, Vector3(0, -0.28, 0))
		_part(arm, _sphere(0.07), skin, Vector3(0, -0.6, 0))
		_arms.append(arm)


func _part(parent: Node3D, mesh: Mesh, color: Color, pos: Vector3, scl: Vector3 = Vector3.ONE) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = EnvKit.toon(color)
	mi.position = pos
	mi.scale = scl
	parent.add_child(mi)


static func _capsule(r: float, h: float) -> Mesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 10
	m.rings = 3
	return m


static func _sphere(r: float) -> Mesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 10
	m.rings = 5
	return m


static func _box(s: Vector3) -> Mesh:
	var m := BoxMesh.new()
	m.size = s
	return m


static func _cyl(top: float, bottom: float, h: float) -> Mesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 10
	return m
