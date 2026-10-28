extends SubViewportContainer
## Small turntable showing one procedural dinosaur, for menus. Uses its own
## World3D so it never interferes with the scene behind the menu.

const DinoBuilder = preload("res://src/visual/dino_builder.gd")

var viewport: SubViewport
var pivot: Node3D
var camera: Camera3D
var rig: Node3D
var spin := true
var silhouette := false
var _render_accum := 0.0
const PREVIEW_RENDER_INTERVAL := 1.0 / 30.0


func _init(size_px: Vector2i = Vector2i(360, 260)) -> void:
	stretch = true
	custom_minimum_size = Vector2(size_px)
	viewport = SubViewport.new()
	viewport.size = size_px
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_2X
	# The live turntable is a small secondary view, so render it at 30 Hz while
	# the surrounding menu remains at the game's full frame rate.
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.72, 0.85)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	viewport.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -35, 0)
	sun.light_energy = 1.2
	viewport.add_child(sun)
	var back := DirectionalLight3D.new()
	back.rotation_degrees = Vector3(-20, 150, 0)
	back.light_energy = 0.5
	back.light_color = Color(0.7, 0.6, 1.0)
	viewport.add_child(back)
	pivot = Node3D.new()
	viewport.add_child(pivot)
	camera = Camera3D.new()
	camera.fov = 35.0
	viewport.add_child(camera)


func show_species(species_id: String, hidden: bool = false) -> void:
	if rig:
		rig.queue_free()
		rig = null
	if species_id == "":
		return
	rig = DinoBuilder.build(species_id)
	pivot.add_child(rig)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	silhouette = hidden
	if hidden:
		for m in rig.materials:
			m.set_shader_parameter("flash", 1.0)
			m.set_shader_parameter("flash_color", Color(0.08, 0.09, 0.14))
	var h: float = maxf(rig.height, 1.0)
	var l: float = maxf(rig.length, 2.0)
	# Fit the height vertically and the full length (the turntable swings it
	# across) horizontally, with room for the near end as it turns.
	var t := tan(deg_to_rad(camera.fov * 0.5))
	var aspect := float(viewport.size.x) / float(maxi(viewport.size.y, 1))
	var dist := maxf(h * 0.55 / t, l * 0.5 / (t * aspect)) * 1.12 + l * 0.22
	camera.position = Vector3(0, h * 0.7, dist)
	camera.look_at_from_position(camera.position, Vector3(0, h * 0.5, 0), Vector3.UP)
	pivot.rotation.y = deg_to_rad(-55)


func play_roar() -> void:
	if rig and not silhouette:
		rig.roar()
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _process(delta: float) -> void:
	if spin and pivot and is_visible_in_tree():
		pivot.rotation.y += delta * 0.5
	if is_visible_in_tree():
		_render_accum += delta
		if _render_accum >= PREVIEW_RENDER_INTERVAL:
			_render_accum = fmod(_render_accum, PREVIEW_RENDER_INTERVAL)
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
