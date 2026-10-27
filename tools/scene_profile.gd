extends SceneTree
## Whole-scene frame cost at a phone's native resolution (needs a visible
## window, not --headless). Builds the real field and battle scenes inside an
## offscreen SubViewport of the target size (default: iPhone 16 Pro Max in
## landscape, 2868x1320) and times rendered frames for each graphics
## configuration. Frames use RenderingServer.force_draw(false) plus
## force_sync(), so vsync and macOS skipping a covered window don't distort
## the numbers, and each frame's time includes its GPU work.
## The numbers are for the machine running the tool. They rank the settings
## against each other; they do not predict a phone's frame rate.
## Usage: godot --path . --resolution 320x180 -s res://tools/scene_profile.gd [-- --size=2868x1320 --frames=90]

const Profile = preload("res://src/core/profile.gd")

## [label, render_scale, shadows (0-3), glow, outlines]
const CONFIGS := [
	["desktop default (1.0, shadows med)", 1.0, 2, true, true],
	["0.75 scale, shadows med", 0.75, 2, true, true],
	["0.75 scale, shadows low", 0.75, 1, true, true],
	["0.67 scale, shadows low", 0.67, 1, true, true],
	["0.67 scale, shadows low, no glow", 0.67, 1, false, true],
]
const SCENES := [["field: Verdant Basin", "world", "verdant_basin"], ["field: Ember Caldera", "world", "ember_caldera"],
	["battle: Shattered Mesa", "battle", "shattered_mesa"]]

var size := Vector2i(2868, 1320)
var frames := 90


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--size="):
			var p := a.get_slice("=", 1).split("x")
			size = Vector2i(int(p[0]), int(p[1]))
		elif a.begins_with("--frames="):
			frames = int(a.get_slice("=", 1))
	_run.call_deferred()


func _run() -> void:
	var game = root.get_node("Game")
	var p = Profile.new()
	for sp in ["emberfang", "rippletooth", "mossback"]:
		p.add_dino(sp, 12, "starter")
	p.set_flag("starter_revived")
	game.profile = p
	game.save_path = "user://scene_profile_save.json"
	print("Scene cost at %dx%d, %d frames each, on %s" % [size.x, size.y, frames, RenderingServer.get_video_adapter_name()])
	var results := {}
	for sc in SCENES:
		for cfg in CONFIGS:
			var ms: float = await _measure(sc, cfg)
			results[[sc[0], cfg[0]]] = ms
			print("  %-24s %-36s %6.2f ms/frame" % [sc[0], cfg[0], ms])
	quit()


func _measure(sc: Array, cfg: Array) -> float:
	var game = root.get_node("Game")
	game.settings.values.render_scale = cfg[1]
	game.settings.values.shadows = cfg[2]
	game.settings.values.glow = cfg[3]
	game.settings.values.outlines = cfg[4]
	game.settings.values.reduced_effects = false
	game.apply_settings()
	var vp := SubViewport.new()
	vp.size = size
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.scaling_3d_scale = cfg[1]
	vp.msaa_3d = Viewport.MSAA_2X if int(cfg[2]) >= 2 else Viewport.MSAA_DISABLED
	root.add_child(vp)
	var scene: Node
	if sc[1] == "world":
		scene = load("res://src/world/world_scene.gd").new()
		scene.setup(sc[2], null, 0.0)
	else:
		scene = load("res://src/battle/battle_scene.gd").new()
		scene.setup({"kind": "wild", "region": sc[2], "enemy_team": [["boulderdome", 10]], "enemy_name": "Wild", "seed": 3})
	vp.add_child(scene)
	# let the intro / title cards settle, then time steady frames
	for i in 40:
		RenderingServer.force_draw(false)
		await process_frame
	RenderingServer.force_sync()
	var t0 := Time.get_ticks_usec()
	for i in frames:
		RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / frames
	vp.queue_free()
	await process_frame
	await process_frame
	return ms
