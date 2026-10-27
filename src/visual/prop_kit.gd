extends RefCounted
## Forged environment props (assets/models/props/<name>.glb, made by
## tools/forge/props.py) with cel and rune materials, placed as
## MultiMeshInstance3D batches so a whole arena costs a few draw calls.

const DIR := "res://assets/models/props/"
const PROP := preload("res://assets/shaders/prop.gdshader")
const GLOW := preload("res://assets/shaders/rune_glow.gdshader")
const CRYSTAL := preload("res://assets/shaders/crystal.gdshader")

## Wind sway (metres at a free leaf tip) per prop family.
const SWAY := {"tree_broad": 0.12, "tree_conifer": 0.08, "cycad": 0.1, "tree_fern": 0.14, "fern": 0.08, "grass": 0.06}

static var _meshes: Dictionary = {}
static var _mats: Dictionary = {}


static func has(prop: String) -> bool:
	return ResourceLoader.exists(DIR + prop + ".glb")


static func mesh(prop: String) -> Mesh:
	if _meshes.has(prop):
		return _meshes[prop]
	var scene: PackedScene = load(DIR + prop + ".glb")
	var inst := scene.instantiate()
	var mi: MeshInstance3D = inst if inst is MeshInstance3D else inst.find_children("*", "MeshInstance3D", true, false)[0]
	var m: Mesh = mi.mesh
	var sway := 0.0
	for key in SWAY:
		if prop.begins_with(key):
			sway = SWAY[key]
	for i in m.get_surface_count():
		m.surface_set_material(i, _material(_surface_name(m, i), sway))
	inst.free()
	_meshes[prop] = m
	return m


static func _material(surface: String, sway: float) -> Material:
	var key := "%s_%.2f" % [surface if surface in ["glow", "crystal"] else "cel", sway]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	if surface == "glow":
		m.shader = GLOW
	elif surface == "crystal":
		m = crystal_material(Color("7fe6ff"))
	else:
		m.shader = PROP
		m.set_shader_parameter("sway", sway)
	_mats[key] = m
	return m


## Tinted glowing material for crystal_cluster (use as material_override).
static func crystal_material(tint: Color, glow: float = 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = CRYSTAL
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("glow", glow)
	return m


static func _surface_name(m: Mesh, i: int) -> String:
	if m is ArrayMesh:
		var n: String = (m as ArrayMesh).surface_get_name(i)
		if n != "":
			return n
	var mat := m.surface_get_material(i)
	return mat.resource_name if mat else ""


## Places `prop` at `xforms`, split into spatial chunks so mesh LODs and
## culling work per area. Returns the batches (empty if not forged).
static func place(parent: Node, prop: String, xforms: Array, shadows: bool = true, chunk: float = 18.0) -> Array:
	if xforms.is_empty() or not has(prop):
		return []
	var cells := {}
	for xf in xforms:
		var o: Vector3 = xf.origin
		var key := Vector2i(floori(o.x / chunk), floori(o.z / chunk))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(xf)
	var out: Array = []
	for key in cells:
		out.append(_batch(parent, prop, cells[key], shadows))
	return out


static func _batch(parent: Node, prop: String, xforms: Array, shadows: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh(prop)
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = prop
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi


static func xform(pos: Vector3, yaw: float, s: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), pos)
