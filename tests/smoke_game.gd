extends SceneTree
## End-to-end smoke test through the real main scene, headless:
## new game -> intro -> starter revival -> every region -> dig -> trainer
## battle -> save -> fresh load -> continue. Uses its own save file.
## Usage: godot --headless --path . -s res://tests/smoke_game.gd

const SmokeExit = preload("res://tests/smoke_exit.gd")

const SAVE := "user://smoke_game_save.json"

const DataDB = preload("res://src/core/data_db.gd")

var main: Node
var game: Node
var failures: Array = []
var _deadline := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		print("  FAIL ", msg)
	else:
		print("  ok   ", msg)


func _initialize() -> void:
	var main_script = load("res://src/main.gd")
	if main_script == null or not main_script.can_instantiate():
		print("FAIL: main.gd does not compile")
		quit(1)
		return
	game = root.get_node("Game")
	game.save_path = SAVE
	load("res://src/core/save_system.gd").delete(SAVE)
	Engine.time_scale = 4.0
	_deadline = Time.get_ticks_msec() + 240000
	main = main_script.new()
	root.add_child(main)
	_run.call_deferred()


func _process(_d: float) -> bool:
	if Time.get_ticks_msec() > _deadline:
		print("FAIL: timed out")
		failures.append("timeout")
		_finish()
		return true
	return false


func _wait(t: float) -> void:
	await create_timer(t, true, false, true).timeout


func _skip_dialogue() -> void:
	for i in 60:
		var d = null
		for c in main.ui_layer.get_children():
			if c.has_method("advance") and c.has_signal("finished"):
				d = c
		if d == null:
			return
		d.advance()
		await _wait(0.02)


func _key(code: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _pad_button(button: JoyButton, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _pad_axis(axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)


func _run() -> void:
	await _wait(0.5)
	check(main.menu != null, "main menu shown")
	main.start_new_game()
	await _wait(2.0)
	await _skip_dialogue()
	await _wait(0.3)
	var picked := false
	for c in main.ui_layer.get_children():
		if c.has_method("_pick"):
			c._pick("rippletooth")
			picked = true
	check(picked, "starter selection shown")
	await _wait(8.0)
	await _skip_dialogue()
	await _wait(0.5)
	var p = game.profile
	check(p.roster.size() == 1 and p.roster[0].species_id == "rippletooth", "starter revived into roster")
	check(p.has_flag("starter_revived"), "starter_revived flag set")
	check(p.quests.is_active("main_basin"), "main quest advanced")
	check(FileAccess.file_exists(SAVE), "game saved after intro")

	for region_id in ["verdant_basin", "hub", "shattered_mesa", "ember_caldera"]:
		if region_id == "shattered_mesa":
			p.set_flag("basin_cleared")
		if region_id == "ember_caldera":
			p.set_flag("mesa_cleared")
		await main.travel(region_id)
		await _wait(1.0)
		check(main.world != null and main.world.region_id == region_id, "travelled to " + region_id)
		var expected := int(load("res://src/core/data_db.gd").region(region_id).get("wild_count", 0))
		check(main.world.wilds.size() == expected, "%s spawned %d wild dinosaurs" % [region_id, expected])
		for i in 30:
			await process_frame

	await main.travel("verdant_basin")
	await _wait(0.5)
	# Real input events through the input map.
	var w = main.world
	var start_pos: Vector3 = w.player.global_position
	_key(KEY_W, true)
	await _wait(0.6)
	_key(KEY_W, false)
	await _wait(0.1)
	check(w.player.global_position.distance_to(start_pos) > 1.0, "W key moves the player (%.1f m)" % w.player.global_position.distance_to(start_pos))
	w.player.global_position = Vector3(14, 0.1, 38.5)
	for i in 10:
		await process_frame
	_key(KEY_E, true)
	await process_frame
	_key(KEY_E, false)
	await _wait(0.2)
	var talking := false
	for c in main.ui_layer.get_children():
		if c.has_method("advance"):
			talking = true
	check(talking, "E key next to Ranger Sol opens dialogue")
	await _skip_dialogue()
	await _wait(0.2)
	check(p.quests.is_active("side_samples"), "talking to Sol starts the Field Samples quest")
	# The same actions from a gamepad (simulated events through the input map).
	start_pos = w.player.global_position
	_pad_axis(JOY_AXIS_LEFT_Y, -1.0)
	await _wait(0.6)
	_pad_axis(JOY_AXIS_LEFT_Y, 0.0)
	await _wait(0.1)
	check(w.player.global_position.distance_to(start_pos) > 1.0, "left stick moves the player (%.1f m)" % w.player.global_position.distance_to(start_pos))
	w.player.global_position = Vector3(14, 0.1, 38.5)
	for i in 10:
		await process_frame
	_pad_button(JOY_BUTTON_A, true)
	await process_frame
	_pad_button(JOY_BUTTON_A, false)
	await _wait(0.2)
	talking = false
	for c in main.ui_layer.get_children():
		if c.has_method("advance"):
			talking = true
	check(talking, "pad A next to Ranger Sol opens dialogue")
	await _skip_dialogue()
	await _wait(0.2)
	var before: int = p.fossils.total()
	main.world.dig("b6")
	check(p.fossils.total() > before, "digging a site adds fragments")
	check(p.dug_sites.has("b6"), "site recorded as dug")
	# Hidden amber relic: walk up to it and press E.
	var relic: Dictionary = DataDB.region("verdant_basin").relics[0]
	w.player.global_position = Vector3(relic.pos[0] + 1.0, 0.1, relic.pos[1])
	for i in 10:
		await process_frame
	check(w._focus != null and String(w._focus.id) == "relic:" + relic.id, "standing next to an amber relic offers to pick it up")
	var xp_before: int = p.lead().xp + p.lead().level * 10000
	_key(KEY_E, true)
	await process_frame
	_key(KEY_E, false)
	await _wait(0.2)
	check(p.relics.has(relic.id) and not w.relic_nodes.has(relic.id), "E picks up the relic and removes it from the world")
	check(p.lead().xp + p.lead().level * 10000 > xp_before, "the relic gives team XP")

	# A wild dinosaur notices the player, charges and starts an encounter.
	w._immune_until = 0
	var wild = w.wilds[0]
	wild.global_position = w.player.global_position + Vector3(5, 0, 0)
	wild.state = "idle"
	wild._timer = 0.0
	for i in 60:
		await _wait(0.1)
		if main.battle != null:
			break
	check(main.battle != null and main.battle.config.kind == "wild", "approaching a wild dinosaur starts a wild battle")
	for i in 80:
		if main.battle and main.battle.model.state == 1 and not main.battle._busy:
			break
		await _wait(0.1)
	_key(KEY_R, true)
	await process_frame
	_key(KEY_R, false)
	for i in 40:
		await _wait(0.1)
		if main.battle == null:
			break
	check(main.battle == null and main.world == w, "R runs from the wild battle back to the field")
	check(is_instance_valid(wild) and wild.state == "stunned", "the escaped wild dinosaur is stunned, not removed")
	check(not w.encounters_allowed(), "brief encounter immunity after running")
	await _wait(1.0)

	# Trainer battle through the real scene.
	main.world._start_trainer_battle("kit")
	await _wait(1.5)
	check(main.battle != null, "trainer battle started")
	for i in 80:
		if main.battle and main.battle.model.state == 1 and not main.battle._busy:
			break
		await _wait(0.1)
	_key(KEY_1, true)
	await process_frame
	_key(KEY_1, false)
	await _wait(0.2)
	check(main.battle and main.battle.model.round_number == 1, "key 1 plays the first attack card")
	_key(KEY_1, true)
	await process_frame
	_key(KEY_1, false)
	check(main.battle and main.battle.model.round_number == 1, "pressing again mid-animation is ignored")
	if main.battle:
		main.battle.auto_play = true
		if main.battle.model.state == 1:
			main.battle._auto_pick()
		for i in 240:
			await _wait(0.25)
			if main.battle == null:
				break
	check(main.battle == null, "battle finished and returned to the world")
	check(main.world != null and main.world.is_inside_tree(), "world restored after battle")
	var kit_done: bool = p.has_flag("trainer:kit")
	print("  info kit battle result recorded: ", kit_done, " battles won ", p.stats.battles_won, " lost ", p.stats.battles_lost)
	check(int(p.stats.battles_won) + int(p.stats.battles_lost) >= 1, "battle result recorded in stats")

	# Revival at the Station's chamber.
	await main.travel("hub", "verdant_basin")
	await _wait(0.5)
	var owned_before: int = p.roster.size()
	var frags_before: int = p.fossils.count("tidecrest")
	p.fossils.add("tidecrest", p.fossils.required("tidecrest"))
	main._on_revive("tidecrest")
	# The cinematic runs about 6 s; poll so a slow first model/shader load
	# on a busy machine doesn't fail the check.
	for i in 64:
		await _wait(0.25)
		if i >= 24 and main.world.player.input_enabled:
			break
	check(p.roster.size() == owned_before + 1, "chamber revival adds a dinosaur")
	check(p.fossils.count("tidecrest") == frags_before, "revival consumed the fragments")
	check(main.world.player.input_enabled, "control returned after revival cinematic")
	main.open_screen("revival")
	await _wait(0.2)
	check(main.screen != null and get_root().get_tree().paused, "revival screen opens and pauses the world")
	main.screen.close()
	await _wait(0.2)
	check(not paused, "closing a screen unpauses")

	# Ending sequence after the final boss.
	load("res://src/core/campaign.gd").set_story_flag(p, "game_complete")
	main._play_ending()
	await _wait(0.5)
	await _skip_dialogue()
	await _wait(0.3)
	check(main.screen != null, "credits shown after the ending dialogue")
	if main.screen:
		main.screen.close()
	await _wait(2.0)
	check(main.world != null and main.world.region_id == "hub", "returned to the Station after the credits")
	await main.travel("ember_caldera")
	await _wait(0.5)
	check(main.world.site_nodes.has("c8") and main.world.site_nodes.has("c9"), "post-game Pyrothrax sites appear")

	# Persistence: save, wipe the in-memory profile, load, continue.
	main.world._pos_timer = 2.0
	await _wait(0.1)
	check(game.save_game(true), "manual save succeeded")
	var snapshot: Dictionary = p.to_dict()
	game.new_game()
	check(game.profile.roster.is_empty(), "profile cleared")
	main.show_main_menu()
	await _wait(0.3)
	main.continue_game()
	await _wait(1.5)
	var q = game.profile
	check(q.roster.size() == snapshot.roster.size(), "roster restored after reload")
	check(q.fossils.total() == int(snapshot.fossils.values().reduce(func(a, b): return a + int(b), 0)), "fragments restored after reload")
	check(q.has_flag("basin_cleared") and q.dug_sites.has("b6"), "flags and dug sites restored")
	check(main.world != null and main.world.region_id == snapshot.region, "continued in saved region (%s)" % snapshot.region)
	_finish()


func _finish() -> void:
	load("res://src/core/save_system.gd").delete(SAVE)
	Engine.time_scale = 1.0
	if failures.is_empty():
		print("SMOKE GAME: PASS")
		SmokeExit.quit(self, 0)
	else:
		print("SMOKE GAME: FAIL (%d)" % failures.size())
		SmokeExit.quit(self, 1)
