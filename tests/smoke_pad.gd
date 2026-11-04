extends SceneTree
## Controller-only smoke test through the real main scene, headless. Every
## step uses simulated Xbox controller events through the InputMap (no
## mouse, no keyboard): title menu -> new game -> dialogue -> starter ->
## field shortcuts and every modal screen (including the map) -> settings -> a battle (card
## focus, play, in-battle pause, run) -> device switching -> controller
## disconnect pauses the game. Uses its own save file.
## Usage: godot --headless --path . -s res://tests/smoke_pad.gd

const SmokeExit = preload("res://tests/smoke_exit.gd")

const SAVE := "user://smoke_pad_save.json"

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
	game = root.get_node("Game")
	game.save_path = SAVE
	load("res://src/core/save_system.gd").delete(SAVE)
	Engine.time_scale = 3.0
	_deadline = Time.get_ticks_msec() + 180000
	main = load("res://src/main.gd").new()
	root.add_child(main)
	_run.call_deferred()


func _process(_d: float) -> bool:
	if Time.get_ticks_msec() > _deadline:
		failures.append("timeout")
		print("FAIL: timed out")
		_finish()
		return true
	return false


func _wait(t: float) -> void:
	await create_timer(t, true, false, true).timeout


func _button(b: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = b
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await process_frame
	await _wait(0.05)


func _axis(axis: JoyAxis, value: float, hold: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	await _wait(hold)
	var rel := InputEventJoypadMotion.new()
	rel.axis = axis
	rel.axis_value = 0.0
	Input.parse_input_event(rel)
	await _wait(0.05)


func _focus() -> Control:
	return root.get_viewport().gui_get_focus_owner()


func _screen() -> Control:
	return main.screen if main.screen != null and is_instance_valid(main.screen) else null


func _dialogue():
	for c in main.ui_layer.get_children():
		if c.has_method("advance") and c.has_signal("finished"):
			return c
	return null


## Opens a screen with `b`, checks it has keyboard/pad focus, moves focus
## with the D-pad and closes it with B.
func _screen_round_trip(b: JoyButton, label: String) -> void:
	await _button(b)
	await _wait(0.3)
	var s := _screen()
	check(s != null, "%s opens from the controller" % label)
	if s == null:
		return
	var f := _focus()
	check(f != null and s.is_ancestor_of(f), "%s has focus for the D-pad" % label)
	var sc: ScrollContainer = s._active_scroll() if s.has_method("_active_scroll") else null
	var scroll0: int = sc.scroll_vertical if sc else 0
	await _button(JOY_BUTTON_DPAD_DOWN)
	check(_focus() != null and s.is_ancestor_of(_focus()), "%s keeps focus while navigating" % label)
	if sc and sc.get_v_scroll_bar().max_value > sc.size.y + 1.0:
		await _axis(JOY_AXIS_RIGHT_Y, 1.0, 0.3)
		check(sc.scroll_vertical > scroll0, "%s scrolls with the controller" % label)
	await _button(JOY_BUTTON_B)
	await _wait(0.3)
	check(_screen() == null, "%s closes with B" % label)
	check(not paused, "game unpaused after closing %s" % label)


func _run() -> void:
	await _wait(0.6)
	# Title menu
	var f := _focus()
	check(f is Button, "title menu has a focused button")
	game.using_pad = false
	await _button(JOY_BUTTON_A)
	check(game.using_pad, "pressing a pad button switches prompts to the controller")
	# Rumble is stopped explicitly when its time is up (some drivers ignore
	# the duration), by real time even while hit-stop slows the game.
	var vib = game.settings.values.get("vibration", true)
	game.settings.values["vibration"] = true
	game.rumble(0.3, 0.3, 0.2)
	check(game._rumble_pad >= 0, "rumble starts on the controller")
	await _wait(0.4)
	check(game._rumble_pad == -1, "rumble is stopped when its time is up")
	game.rumble(0.3, 0.3, 5.0)
	game.settings.values["vibration"] = false
	game.apply_settings()
	check(game._rumble_pad == -1, "turning vibration off stops rumble at once")
	game.rumble(0.3, 0.3, 5.0)
	check(game._rumble_pad == -1, "no rumble while vibration is off")
	game.settings.values["vibration"] = vib
	game.apply_settings()
	await _wait(1.5)
	check(main.in_game, "A on the title menu starts a new game")
	# Intro dialogue with A
	var advanced := 0
	for i in 60:
		if _dialogue() == null:
			break
		await _button(JOY_BUTTON_A)
		advanced += 1
	check(advanced > 0 and _dialogue() == null, "A advances and finishes the intro dialogue (%d presses)" % advanced)
	await _wait(0.5)
	# Starter select: focus, D-pad right, A
	f = _focus()
	check(f is Button, "starter select has a focused button")
	await _button(JOY_BUTTON_DPAD_RIGHT)
	check(_focus() != f, "D-pad right moves to the next starter")
	await _button(JOY_BUTTON_A)
	for i in 300:
		await _wait(0.1)
		if _dialogue() != null:
			await _button(JOY_BUTTON_A)
			continue
		if main.world != null and not main.world._busy and main.world.player.input_enabled and not paused:
			break
	check(game.profile.roster.size() == 1, "A on a starter revives it")
	check(main.world != null and main.world.player.input_enabled, "control returns after the revival (dialogue advanced with A)")
	await _wait(0.3)
	# Field: stick movement and camera
	var w = main.world
	var p0: Vector3 = w.player.global_position
	await _axis(JOY_AXIS_LEFT_Y, -1.0, 0.6)
	check(w.player.global_position.distance_to(p0) > 1.0, "left stick moves the player")
	var yaw0: float = w.player._yaw
	await _axis(JOY_AXIS_RIGHT_X, 1.0, 0.4)
	check(absf(w.player._yaw - yaw0) > 0.2, "right stick turns the camera")
	yaw0 = w.player._yaw
	await _axis(JOY_AXIS_RIGHT_X, 0.15, 0.4)
	check(absf(w.player._yaw - yaw0) < 0.001, "stick input inside the dead zone is ignored")
	await _button(JOY_BUTTON_RIGHT_STICK)
	await _wait(0.4)
	check(absf(wrapf(w.player._yaw - w.player.model.rotation.y, -PI, PI)) < 0.05, "R3 recentres the camera behind the player")
	# Every modal screen from its shortcut
	await _screen_round_trip(JOY_BUTTON_Y, "Team")
	await _screen_round_trip(JOY_BUTTON_BACK, "Collection")
	await _screen_round_trip(JOY_BUTTON_RIGHT_SHOULDER, "Fossils")
	await _screen_round_trip(JOY_BUTTON_DPAD_UP, "Journal")
	await _screen_round_trip(JOY_BUTTON_DPAD_DOWN, "Map")
	await _screen_round_trip(JOY_BUTTON_START, "Pause menu")
	# Settings through the pause menu: Menu, D-pad down to Settings, A
	await _button(JOY_BUTTON_START)
	await _wait(0.3)
	for i in 6:
		await _button(JOY_BUTTON_DPAD_DOWN)
	check(_focus() is Button and (_focus() as Button).text == "Settings", "D-pad reaches Settings in the pause menu")
	await _button(JOY_BUTTON_A)
	await _wait(0.4)
	var s := _screen()
	check(s != null and s.title == "SETTINGS", "A opens Settings")
	f = _focus()
	check(f != null and s != null and s.is_ancestor_of(f), "Settings has focus")
	if f is Range:
		var before: float = (f as Range).value
		await _button(JOY_BUTTON_DPAD_RIGHT)
		check((f as Range).value != before, "D-pad right adjusts the focused slider")
		await _button(JOY_BUTTON_DPAD_LEFT)
	await _button(JOY_BUTTON_B)
	await _wait(0.3)
	check(_screen() == null and not paused, "B leaves Settings back to the game")
	# Battle
	main.start_battle({"kind": "wild", "personality": "wild", "region": "verdant_basin",
		"enemy_team": [["tidecrest", 3]], "enemy_name": "Wild Tidecrest", "seed": 5}, w)
	var b = null
	for i in 200:
		await _wait(0.1)
		b = main.battle
		if b and b.model and b.model.state == 1 and not b._busy:
			break
	check(b != null and b.model.state == 1, "battle reaches card selection")
	if b:
		await _wait(0.4)
		f = _focus()
		check(f != null and b.ui.is_ancestor_of(f), "a card has focus at the start of the turn")
		await _button(JOY_BUTTON_DPAD_RIGHT)
		check(_focus() != f, "D-pad right moves to the next card")
		# Pause inside the battle
		await _button(JOY_BUTTON_START)
		await _wait(0.3)
		s = _screen()
		check(s != null and s.get("in_battle") == true, "Menu opens the battle pause menu")
		check(paused, "battle is paused")
		await _button(JOY_BUTTON_B)
		await _wait(0.3)
		check(_screen() == null and not paused, "B resumes the battle")
		var round0: int = b.model.round_number
		await _wait(0.2)
		if _focus() == null:
			b.ui._cards[0].grab_focus()
		await _button(JOY_BUTTON_A)
		for i in 200:
			await _wait(0.1)
			if b.model.state >= 7 or (b.model.round_number > round0 and b.model.state == 1 and not b._busy):
				break
		check(b.model.round_number > round0 or b.model.state >= 7, "A plays the focused card and the round resolves")
		await _button(JOY_BUTTON_X)
		for i in 60:
			await _wait(0.1)
			if main.battle == null:
				break
		check(main.battle == null, "X runs from the wild battle")
	await _wait(0.5)
	# Device switching back to keyboard
	var key := InputEventKey.new()
	key.physical_keycode = KEY_SHIFT
	key.pressed = true
	Input.parse_input_event(key)
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	await _wait(0.1)
	check(not game.using_pad, "a key press switches prompts back to the keyboard")
	await _button(JOY_BUTTON_A)
	# Controller disconnect pauses play
	game.pad_connection_changed.emit(false)
	await _wait(0.3)
	s = _screen()
	check(s != null and paused, "controller disconnect opens the pause menu")
	if s:
		await _button(JOY_BUTTON_B)
	_finish()


func _finish() -> void:
	load("res://src/core/save_system.gd").delete(SAVE)
	Engine.time_scale = 1.0
	paused = false
	if failures.is_empty():
		print("SMOKE PAD: PASS")
		SmokeExit.quit(self, 0)
	else:
		print("SMOKE PAD: FAIL (%d)" % failures.size())
		SmokeExit.quit(self, 1)
