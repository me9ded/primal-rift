extends SceneTree
## Touch-only smoke test through the real main scene, headless. Every step
## uses simulated InputEventScreenTouch / ScreenDrag events (taps reach
## buttons through Godot's touch-to-mouse emulation, as on a phone): title
## menu -> new game -> dialogue -> starter -> on-screen stick and camera
## drag at the same time -> double-tap camera reset -> context action button
## -> Map / Menu buttons -> a battle (tap a card, battle menu button, run) ->
## safe-area insets -> a key press hides the touch controls. This checks
## input wiring and layout logic; it is not a substitute for playing on a
## real touchscreen.
## Needs a window: headless Godot ignores pointer input to the GUI.
## Usage: godot --path . --resolution 1280x720 -s res://tests/smoke_touch.gd

const SmokeExit = preload("res://tests/smoke_exit.gd")

const SAVE := "user://smoke_touch_save.json"
const SafeArea = preload("res://src/ui/safe_area.gd")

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


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = pos
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _drag(index: int, pos: Vector2, rel: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = pos
	ev.relative = rel
	Input.parse_input_event(ev)


func _tap(pos: Vector2) -> void:
	_touch(0, pos, true)
	await process_frame
	_touch(0, pos, false)
	await process_frame
	await _wait(0.05)


func _tap_control(c: Control) -> void:
	await _tap(c.get_global_rect().get_center())


func _screen() -> Control:
	return main.screen if main.screen != null and is_instance_valid(main.screen) else null


func _dialogue():
	for c in main.ui_layer.get_children():
		if c.has_method("advance") and c.has_signal("finished"):
			return c
	return null


func _find_button(node: Node, text: String) -> Button:
	for c in node.find_children("*", "Button", true, false):
		if (c as Button).text.begins_with(text) and (c as Button).is_visible_in_tree():
			return c
	return null


func _run() -> void:
	# A real window drops input until it has been shown for a moment.
	for i in 10:
		await process_frame
	await _wait(1.0)
	game.using_touch = false
	# Title menu: tap New Game
	var new_b := _find_button(main.menu, "New")
	check(new_b != null, "title menu has a New Game button")
	if new_b == null:
		_finish()
		return
	await _tap_control(new_b)
	check(game.using_touch, "a touch switches the game to touch controls")
	for i in 100:
		await _wait(0.1)
		if main.in_game and _dialogue() != null:
			break
	check(main.in_game, "tapping New Game starts a new game")
	var advanced := 0
	for i in 60:
		if _dialogue() == null:
			break
		await _tap(Vector2(640, 360))
		await _wait(0.05)
		advanced += 1
	check(advanced > 0 and _dialogue() == null, "taps advance and finish the intro dialogue (%d taps)" % advanced)
	# Starter select
	var starter: Button = null
	for i in 100:
		await _wait(0.1)
		for c in main.ui_layer.get_children():
			if c != main.menu and c.has_signal("chosen"):
				starter = _first_enabled_button(c)
		if starter:
			await _wait(0.4)  # let the cards finish sliding in
			break
	check(starter != null, "starter select shows a tappable starter")
	if starter:
		await _tap_control(starter)
	for i in 300:
		await _wait(0.1)
		if _dialogue() != null:
			await _tap(Vector2(640, 360))
			continue
		if main.world != null and not main.world._busy and main.world.player.input_enabled and not paused:
			break
	check(game.profile.roster.size() == 1, "tapping a starter revives it")
	var w = main.world
	check(w != null and w.touch != null and w.touch.visible, "on-screen touch controls are shown in the field")
	if w == null:
		_finish()
		return
	await _wait(0.3)
	# Stick (finger 0, left half) and camera drag (finger 1, right half) together
	var p0: Vector3 = w.player.global_position
	var yaw0: float = w.player._yaw
	var base := Vector2(260, 480)
	_touch(0, base, true)
	await process_frame
	_drag(0, base + Vector2(0, -60), Vector2(0, -60))
	_touch(1, Vector2(1000, 360), true)
	await process_frame
	for i in 8:
		_drag(1, Vector2(1000 + 20 * (i + 1), 360), Vector2(20, 0))
		await _wait(0.06)
	check(absf(w.touch.stick_vector.y + 0.7) < 0.05, "the stick reads a partial push (%.2f)" % w.touch.stick_vector.y)
	check(not Input.is_action_pressed("sprint"), "a partial push walks")
	check(absf(w.player._yaw - yaw0) > 0.3, "dragging on the right turns the camera while the stick is held")
	_drag(0, base + Vector2(0, -120), Vector2(0, -60))
	await _wait(0.1)
	check(Input.is_action_pressed("sprint"), "pushing the stick to the rim sprints")
	await _wait(0.4)
	_touch(1, Vector2(1160, 360), false)
	_touch(0, base + Vector2(0, -120), false)
	await _wait(0.1)
	check(w.player.global_position.distance_to(p0) > 1.0, "the stick moves the tamer")
	check(not Input.is_action_pressed("move_forward") and not Input.is_action_pressed("sprint"), "lifting the finger releases movement")
	# Double-tap on the right recentres the camera
	await _tap(Vector2(1000, 300))
	await _tap(Vector2(1000, 300))
	await _wait(0.4)
	check(absf(wrapf(w.player._yaw - w.player.model.rotation.y, -PI, PI)) < 0.05, "double-tap recentres the camera")
	# Context action button: walk up to someone
	var target = null
	for it in w.interactables:
		if float(it.hold) <= 0.0:
			target = it
			break
	if target:
		w.player.global_position = Vector3(target.pos.x + 0.5, w.player.global_position.y, target.pos.z + 0.5)
		await _wait(0.3)
		check(w.touch._action_btn.visible, "the action button appears next to %s" % target.id)
		var dialogs_before := _dialogue() != null
		await _tap_control(w.touch._action_btn)
		await _wait(0.3)
		var opened := _dialogue() != null or _screen() != null or paused
		check(not dialogs_before and opened, "tapping the action button interacts")
		for i in 60:
			if _dialogue() == null and _screen() == null and not paused:
				break
			if _screen():
				_screen().close()
			else:
				await _tap(Vector2(640, 360))
			await _wait(0.1)
		w.player.global_position = p0
		await _wait(0.3)
		check(not w.touch._action_btn.visible, "the action button hides when nothing is in reach")
	# Map and Menu buttons, closed by tapping their Close buttons
	for label in ["MAP", "MENU"]:
		var pill := _pill(w.touch, label)
		check(pill != null, "%s button exists" % label)
		if pill == null:
			continue
		await _tap_control(pill)
		await _wait(0.3)
		var s := _screen()
		check(s != null and paused, "%s button opens its screen" % label)
		if s:
			var close := _find_button(s, "Close") if label == "MAP" else _find_button(s, "Resume")
			check(close != null, "%s screen has a tappable close button" % label)
			if close:
				await _tap_control(close)
				await _wait(0.3)
			check(_screen() == null and not paused, "tapping close returns to the field")
	# Battle with phone-like safe-area insets
	SafeArea.override = [100.0, 0.0, 100.0, 34.0]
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
		check(is_equal_approx(b.ui.root.offset_left, 100.0) and is_equal_approx(b.ui.root.offset_bottom, -34.0) and is_equal_approx(b.ui.full.offset_left, 0.0),
			"battle HUD sits inside the safe area; full-screen layers do not")
		check(b.ui.pause_button.visible, "battle shows a MENU button for touch")
		await _wait(0.4)
		await _tap_control(b.ui.pause_button)
		await _wait(0.3)
		check(_screen() != null and paused, "MENU button pauses the battle")
		if _screen():
			var resume := _find_button(_screen(), "Resume")
			if resume:
				await _tap_control(resume)
			await _wait(0.3)
		check(_screen() == null and not paused, "tapping Resume returns to the battle")
		var round0: int = b.model.round_number
		var card: Button = null
		for c in b.ui._cards:
			if not c.disabled:
				card = c
				break
		check(card != null, "a playable card is shown")
		if card:
			await _wait(0.3)
			await _tap_control(card)
			for i in 200:
				await _wait(0.1)
				if b.model.state >= 7 or (b.model.round_number > round0 and b.model.state == 1 and not b._busy):
					break
			check(b.model.round_number > round0 or b.model.state >= 7, "tapping a card plays it and the round resolves")
		if b.model.state == 1 and b.ui.run_button.visible:
			await _tap_control(b.ui.run_button)
			for i in 60:
				await _wait(0.1)
				if main.battle == null:
					break
			check(main.battle == null, "tapping RUN escapes the wild battle")
	SafeArea.override = []
	await _wait(0.5)
	# A key press hands control back to the keyboard and hides the touch UI
	var key := InputEventKey.new()
	key.physical_keycode = KEY_SHIFT
	key.pressed = true
	Input.parse_input_event(key)
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	await _wait(0.1)
	check(not game.using_touch and main.world and not main.world.touch.visible, "a key press hides the touch controls")
	_finish()


func _first_enabled_button(node: Node) -> Button:
	for c in node.find_children("*", "Button", true, false):
		if not (c as Button).disabled and (c as Button).is_visible_in_tree():
			return c
	return null


func _pill(tc: Control, text: String) -> Control:
	for b in tc._buttons:
		var l = b.node.get_child(0) if b.node.get_child_count() > 0 else null
		if l is Label and (l as Label).text == text:
			return b.node
	return null


func _finish() -> void:
	load("res://src/core/save_system.gd").delete(SAVE)
	Engine.time_scale = 1.0
	paused = false
	if failures.is_empty():
		print("SMOKE TOUCH: PASS")
		SmokeExit.quit(self, 0)
	else:
		print("SMOKE TOUCH: FAIL (%d)" % failures.size())
		SmokeExit.quit(self, 1)
