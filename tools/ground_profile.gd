extends SceneTree
## Ground shader cost probe (needs a visible window, not --headless).
## Renders a ground plane that fills the view from a gameplay-height camera
## and times frames with the real ground shader against a flat shader with
## the same uniforms and light() function; the difference is the cost of the
## procedural noise / Voronoi work.
## Frames are rendered with RenderingServer.force_draw(false) (no present),
## so neither vsync nor macOS skipping a covered window affects the timing,
## and force_sync() at the end makes the total include the GPU work. The
## ground is drawn into the window plus `views` offscreen 1280x720
## viewports per frame; the cost is reported per 1280x720 view.
## --shots=<abs dir> also saves the window's frame for each biome (real
## shader, fixed TIME-independent view) for before/after comparisons.
## Usage: godot --path . -s res://tools/ground_profile.gd [-- --frames=200 --views=8 --shots=/abs/dir]

const EnvKit = preload("res://src/world/env_kit.gd")
const THEMES := ["basin", "mesa", "caldera"]

const FLAT := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform vec4 color_a : source_color;
uniform vec4 color_b : source_color;
uniform vec4 color_path : source_color;
uniform vec4 speck_a : source_color;
uniform vec4 speck_b : source_color;
uniform vec4 ember : source_color;
uniform int surface = 0;
uniform float scale = 0.08;
uniform float path_width = 3.0;
uniform float speck_density = 0.6;
uniform vec3 shadow_tint : source_color = vec3(0.6, 0.62, 0.92);
uniform float shadow_floor = 0.6;
void fragment() { ALBEDO = color_a.rgb; ROUGHNESS = 0.95; }
void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * smoothstep(0.0, 0.08, ndl) / PI;
	} else {
		float lit = smoothstep(0.0, 0.08, ndl) * smoothstep(0.3, 0.6, ATTENUATION);
		DIFFUSE_LIGHT += LIGHT_COLOR * mix(shadow_tint * shadow_floor, vec3(1.0), lit) / PI;
	}
}
"""

var frames := 200
var views := 8
var shots := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--frames="):
			frames = int(a.get_slice("=", 1))
		elif a.begins_with("--views="):
			views = int(a.get_slice("=", 1))
		elif a.begins_with("--shots="):
			shots = a.get_slice("=", 1)
	_run.call_deferred()


func _frame_ms(n: int) -> float:
	for i in 30:
		RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	var t0 := Time.get_ticks_usec()
	for i in n:
		RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	return float(Time.get_ticks_usec() - t0) / 1000.0 / n


func _run() -> void:
	var size := DisplayServer.window_get_size()
	print("PROFILE window %dx%d, %s, %s" % [size.x, size.y, RenderingServer.get_video_adapter_name(), ProjectSettings.get_setting("rendering/renderer/rendering_method")])
	var scene := Node3D.new()
	root.add_child(scene)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -30, 0)
	sun.shadow_enabled = true
	scene.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.position = Vector3(0, 3.2, 8.0)
	cam.rotation_degrees = Vector3(-24, 0, 0)
	scene.add_child(cam)
	cam.current = true
	for i in views:
		var vp := SubViewport.new()
		vp.size = Vector2i(1280, 720)
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var c := Camera3D.new()
		c.fov = cam.fov
		c.transform = cam.transform
		vp.add_child(c)
		scene.add_child(vp)
		c.current = true
	var per := float(views + 1)
	print("PROFILE %d views of 1280x720 per frame (window + %d offscreen)" % [views + 1, views])
	var flat := Shader.new()
	flat.code = FLAT
	for th in THEMES:
		var g: MeshInstance3D = EnvKit.ground(scene, th, 400.0)
		var real: ShaderMaterial = g.material_override
		var base: ShaderMaterial = real.duplicate()
		base.shader = flat
		await process_frame
		# Alternate A/B passes so thermal or background drift hits both.
		var flat_ms := 0.0
		var real_ms := 0.0
		for rep in 3:
			g.material_override = base
			flat_ms += _frame_ms(frames)
			g.material_override = real
			real_ms += _frame_ms(frames)
		flat_ms /= 3.0
		real_ms /= 3.0
		print("PROFILE %-8s flat %.2f ms  ground %.2f ms  ->  shader cost %.3f ms per 1280x720 view" % [th, flat_ms, real_ms, (real_ms - flat_ms) / per])
		if shots != "":
			DirAccess.make_dir_recursive_absolute(shots)
			RenderingServer.force_draw(false)
			RenderingServer.force_sync()
			root.get_texture().get_image().save_png(shots.path_join("ground_%s.png" % th))
		g.queue_free()
		await process_frame
	print("PROFILE done")
	quit(0)
