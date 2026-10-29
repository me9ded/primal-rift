extends RefCounted
## Dinosaur portraits for the UI, rendered from the same forged 3D models
## as the battles: each species gets a small SubViewport (own world,
## transparent background) that renders a head-and-chest shot a few times
## and then stops updating. The textures are shared and cached.

const DinoBuilder = preload("res://src/visual/dino_builder.gd")

# Portraits are cached once per species. 256px with 2x MSAA keeps silhouettes
# crisp at their on-screen size while halving viewport pixels and sample count.
const SIZE := 256

static var _holder: Node
static var _cache: Dictionary = {}


static func texture(species_id: String) -> Texture2D:
	if _cache.has(species_id):
		return _cache[species_id]
	var tree := Engine.get_main_loop() as SceneTree
	if _holder == null or not is_instance_valid(_holder):
		_holder = Node.new()
		_holder.name = "Portraits"
		_holder.process_mode = Node.PROCESS_MODE_ALWAYS
		tree.root.add_child.call_deferred(_holder)
	var vp := _StopAfter.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.74, 0.95)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	vp.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35, -150, 0)
	key.light_energy = 1.15
	vp.add_child(key)
	var rig: Node3D = DinoBuilder.build(species_id)
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	vp.add_child(rig)
	var cam := Camera3D.new()
	cam.fov = 30.0
	vp.add_child(cam)
	var target := _head_position(rig)
	var h: float = rig.height
	# capped so a long-necked species is framed on its head, not its height
	var dist := clampf(h * 1.15, 1.6, 3.25)
	var dir := Vector3(-0.62, 0.18, -1.0).normalized()
	# not in the tree yet, so build the transform directly (a viewport child's
	# local transform is its world transform)
	var pos := target + dir * dist
	cam.transform = Transform3D(Basis.looking_at(target - Vector3(0, h * 0.08, 0) - pos, Vector3.UP), pos)
	_holder.add_child.call_deferred(vp)
	var tex := vp.get_texture()
	_cache[species_id] = tex
	return tex


## Head-and-shoulders portrait of a forged character (player or NPC id),
## or null when the character has no forged model.
static func person(id: String, look: Dictionary) -> Texture2D:
	var key := "person:" + id
	if _cache.has(key):
		return _cache[key]
	var Humanoid = load("res://src/world/humanoid.gd")
	if not ResourceLoader.exists(Humanoid.model_path(id)):
		return null
	var tree := Engine.get_main_loop() as SceneTree
	if _holder == null or not is_instance_valid(_holder):
		_holder = Node.new()
		_holder.name = "Portraits"
		_holder.process_mode = Node.PROCESS_MODE_ALWAYS
		tree.root.add_child.call_deferred(_holder)
	var vp := _StopAfter.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.8, 0.82, 0.95)
	e.ambient_light_energy = 1.05
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	vp.add_child(env)
	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-20, -165, 0)
	key_light.light_energy = 1.6
	vp.add_child(key_light)
	var h: Node3D = Humanoid.create(look, id)
	h.process_mode = Node.PROCESS_MODE_DISABLED
	vp.add_child(h)
	var s := float(look.get("scale", 1.0))
	var target := Vector3(0, 1.47, 0) * s
	var pos := target + Vector3(-0.3, 0.04, -1.0).normalized() * 1.05 * s
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.transform = Transform3D(Basis.looking_at(target - Vector3(0, 0.06 * s, 0) - pos, Vector3.UP), pos)
	vp.add_child(cam)
	_holder.add_child.call_deferred(vp)
	var tex := vp.get_texture()
	_cache[key] = tex
	return tex


## Drops the cached species portraits so the next request renders the model
## now in use (after the HD setting changes). Textures already on screen
## keep their viewport until the UI showing them is rebuilt.
static func forget_species() -> void:
	for k in _cache.keys():
		if not String(k).begins_with("person:"):
			_cache.erase(k)


static func _head_position(rig: Node3D) -> Vector3:
	var skel: Skeleton3D = rig.get("skeleton")
	if skel:
		var i := skel.find_bone("head")
		if i >= 0:
			var xf := rig.transform * _local_to_rig(rig, skel)
			return xf * skel.get_bone_global_rest(i).origin
	return Vector3(0, rig.get("height") * 0.8, -rig.get("length") * 0.35)


static func _local_to_rig(rig: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D()
	var cur: Node = n
	while cur and cur != rig:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## Renders a few frames (so materials and shadows settle) and then freezes.
class _StopAfter extends SubViewport:
	var _frames := 0

	func _process(_d: float) -> void:
		_frames += 1
		if _frames > 4:
			render_target_update_mode = SubViewport.UPDATE_DISABLED
			set_process(false)
