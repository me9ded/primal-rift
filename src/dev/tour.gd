extends Node
## Automated visual tour for development. Drives the real game flow through
## main.gd and saves screenshots. Needs a display (not --headless):
##   godot --path . -- --tour=/absolute/output/dir
## Uses a separate save file so it never touches the player's save.
## macOS skips drawing for a fully covered window, so the tour keeps its
## window on top and warns (instead of hanging) if frames stop arriving.

var out_dir := ""
var main: Node
var _n := 0


func _ready() -> void:
	main = get_parent()
	Game.save_path = "user://tour_save.json"
	load("res://src/core/save_system.gd").delete(Game.save_path)
	DirAccess.make_dir_recursive_absolute(out_dir)
	get_window().always_on_top = true
	_run.call_deferred()


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true).timeout


func _shot(name: String) -> void:
	print("TOUR fps %s: %d (static memory %.0f MB, video %.0f MB)" % [name, Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	var drawn := [false]
	var on_draw := func(): drawn[0] = true
	RenderingServer.frame_post_draw.connect(on_draw, CONNECT_ONE_SHOT)
	var t0 := Time.get_ticks_msec()
	while not drawn[0]:
		await get_tree().process_frame
		if Time.get_ticks_msec() - t0 > 10000:
			RenderingServer.frame_post_draw.disconnect(on_draw)
			print("TOUR warning: no frame drawn for 10 s (window covered or screen locked?); %s skipped" % name)
			return
	var img := get_viewport().get_texture().get_image()
	_n += 1
	var path := out_dir.path_join("%02d_%s.png" % [_n, name])
	img.save_png(path)
	print("TOUR shot ", path)


## Steady-state frame rate: lowest of three one-second readings taken after
## the scene has settled (first-use shader compiles excluded).
func _perf(name: String) -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	await _wait(2.0)
	var lo := 1000.0
	var gpu := 0.0
	var n := 0
	for i in 3:
		for f in 20:
			await get_tree().process_frame
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
			n += 1
		await _wait(0.7)
		lo = minf(lo, Engine.get_frames_per_second())
	# The GPU timer reads 0 on some renderers/drivers; only print it when real.
	var g := gpu / maxf(1.0, n)
	print("TOUR steady fps %s: %d%s" % [name, int(lo), (" (GPU %.2f ms/frame)" % g) if g > 0.0 else ""])


func _dialogue():
	for c in main.ui_layer.get_children():
		if c.has_method("advance") and c.has_signal("finished"):
			return c
	return null


func _skip_dialogue() -> void:
	for i in 40:
		var d = _dialogue()
		if d == null:
			return
		d.advance()
		await _wait(0.05)


func _run() -> void:
	main.show_main_menu()
	await _wait(2.0)
	await _shot("main_menu")
	main.start_new_game()
	await _wait(3.0)
	await _shot("intro_dialogue")
	await _skip_dialogue()
	await _wait(1.0)
	await _shot("starter_select")
	for c in main.ui_layer.get_children():
		if c.has_method("_pick"):
			c._pick("emberfang")
	await _wait(2.6)
	await _shot("revival_cinematic")
	await _wait(4.0)
	await _skip_dialogue()
	await _wait(1.5)
	await _shot("hub")
	main.open_screen("collection")
	await _wait(1.0)
	await _shot("collection")
	main.screen.close()
	await _wait(0.4)
	main.open_screen("team")
	await _wait(0.8)
	await _shot("team")
	main.screen.close()
	await _wait(0.4)
	main.open_screen("pause")
	await _wait(0.5)
	await _shot("pause")
	main.screen.close()
	await _wait(0.3)
	# Field: Verdant Basin
	await main.travel("verdant_basin")
	await _wait(2.5)
	await _shot("basin")
	await _perf("basin")
	var w = main.world
	w.player.global_position = Vector3(-28, 0.1, 27)
	w.companion.place_near(w.player.global_position)
	await _wait(1.0)
	await _shot("basin_fossil_site")
	w.dig("b1")
	await _wait(1.0)
	await _shot("basin_dig_toast")
	w.player.global_position = Vector3(-50, 0.1, 16.5)
	w.player.model.rotation.y = 0.0
	w.player._yaw = 0.0
	w.companion.place_near(w.player.global_position + Vector3(3, 0, 2))
	await _wait(1.0)
	await _shot("basin_relic")
	w.collect_relic("rb1")
	await _wait(0.8)
	await _shot("basin_relic_toast")
	main.open_screen("map")
	await _wait(0.6)
	await _shot("basin_map")
	main.screen.close()
	await _wait(0.3)
	# Battle
	main.start_battle({"kind": "wild", "personality": "wild", "region": "verdant_basin",
		"enemy_team": [["tidecrest", 5]], "enemy_name": "Wild Tidecrest", "seed": 42}, w)
	await _wait(6.5)
	await _shot("battle_hand")
	var b = main.battle
	if b and b.model.state == 1:
		b._on_card(b.model.player().move_ids[b.model.player().move_ids.size() - 1] if b.model.player().check_action(b.model.player().move_ids[-1]).ok else "crunch")
	await _wait(1.2)
	await _shot("battle_reveal")
	await _wait(1.6)
	await _shot("battle_attack")
	if main.battle:
		main.battle.auto_play = true
		main.battle.auto_continue = false
		if main.battle.model.state == 1:
			main.battle._auto_pick()
	for i in 60:
		await _wait(0.5)
		if main.battle == null or main.battle.ui.result_layer != null:
			break
	await _wait(1.0)
	await _shot("battle_results")
	if main.battle:
		main.battle._on_result_action("continue" if main.battle.model.result == "victory" else "retreat")
	await _wait(1.5)
	await _shot("basin_after_battle")
	# Other regions
	Game.profile.set_flag("basin_cleared")
	Game.profile.set_flag("mesa_cleared")
	await main.travel("shattered_mesa")
	await _wait(2.5)
	await _shot("mesa")
	await _perf("mesa")
	main.start_battle({"kind": "wild", "personality": "wild", "region": "shattered_mesa",
		"enemy_team": [["cragshell", 8]], "enemy_name": "Wild Cragshell", "seed": 7}, main.world)
	await _wait(6.5)
	await _shot("mesa_battle")
	if main.battle:
		main.battle._finish({"result": "fled", "action": "continue", "summary": {}})
		await _wait(1.5)
	await main.travel("ember_caldera")
	await _wait(2.5)
	await _shot("caldera")
	await _perf("caldera")
	main.world.player.global_position = Vector3(0, 0.1, -26)
	await _wait(1.5)
	await _shot("caldera_boss")
	# Boss battle presentation
	main.start_battle(load("res://src/core/dialogue.gd").trainer_battle_config("hale"), main.world)
	await _wait(7.0)
	await _shot("boss_battle")
	load("res://src/core/save_system.gd").delete(Game.save_path)
	print("TOUR done")
	get_tree().quit()
