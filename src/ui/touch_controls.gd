extends Control
## On-screen touch controls for exploring the field. A floating move stick on
## the left half (pushing it to the rim sprints), camera drag on the right
## half (double-tap to swing it behind the tamer), a context action button
## that only appears when the HUD offers an interaction (it presses and
## holds the real `interact` action, so hold-to-dig works), and Map / Team /
## Menu buttons. Everything drives the existing InputMap actions, so the
## world and player code treat touch like any other device.
##
## Fingers are tracked by touch index, so the stick, the camera and a button
## work at the same time. The widgets ignore the mouse; taps on them are
## read from the touch events themselves.

const UI = preload("res://src/ui/ui_kit.gd")
const SafeArea = preload("res://src/ui/safe_area.gd")

const STICK_RADIUS := 86.0
const SPRINT_AT := 0.92
const LOOK_SCALE := 1.0
const DOUBLE_TAP_MS := 300
const MOVE_ACTIONS := ["move_left", "move_right", "move_forward", "move_back"]

var world  # world_scene; used for the interaction prompt and the player
var stick_vector := Vector2.ZERO  # read by tests

var _stick_finger := -1
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _look_finger := -1
var _look_last := Vector2.ZERO
var _last_look_tap := 0
var _buttons: Array = []  # [{node, action, finger, kind}]
var _action_btn: Control
var _action_label: Label
var _action_hold := false
var _rest := Vector2.ZERO  # where the stick sits when idle


func _ready() -> void:
	SafeArea.fit(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UI.theme()
	_action_btn = _round_button("interact", 132.0, UI.AMBER)
	_action_btn.anchor_left = 1.0
	_action_btn.anchor_right = 1.0
	_action_btn.anchor_top = 1.0
	_action_btn.anchor_bottom = 1.0
	_action_btn.offset_left = -190
	_action_btn.offset_top = -270
	_action_btn.offset_right = _action_btn.offset_left + 132
	_action_btn.offset_bottom = _action_btn.offset_top + 132
	_action_label = UI.label("", 15, UI.TEXT, true, 6)
	_action_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_action_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_action_label.position = Vector2(-34, 136)
	_action_label.size = Vector2(200, 40)
	_action_btn.add_child(_action_label)
	var menus := HBoxContainer.new()
	menus.add_theme_constant_override("separation", 10)
	menus.anchor_left = 0.5
	menus.anchor_right = 0.5
	menus.offset_left = -170
	menus.offset_right = 170
	menus.offset_top = 10
	menus.grow_horizontal = Control.GROW_DIRECTION_BOTH
	menus.alignment = BoxContainer.ALIGNMENT_CENTER
	menus.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(menus)
	for m in [["menu_map", "MAP"], ["menu_team", "TEAM"], ["menu_quests", "JOURNAL"], ["pause", "MENU"]]:
		menus.add_child(_pill_button(m[0], m[1]))
	Game.input_device_changed.connect(_on_device_changed)
	_on_device_changed(Game.using_pad)


func _on_device_changed(_pad: bool) -> void:
	visible = Game.using_touch
	if not visible:
		release_all()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_EXIT_TREE:
		release_all()
	elif what == NOTIFICATION_RESIZED:
		_rest = Vector2(200, size.y - 230)
		if _stick_finger < 0:
			_stick_origin = _rest
			_stick_pos = _rest
		queue_redraw()


## Lets go of every action held by touch (pause, losing focus, leaving).
## Only touch's own presses: a pad or keyboard taking over keeps its input.
func release_all() -> void:
	_look_finger = -1
	if _stick_finger >= 0 or stick_vector != Vector2.ZERO:
		_stick_finger = -1
		_set_stick(Vector2.ZERO)
	_stick_origin = _rest
	_stick_pos = _rest
	for b in _buttons:
		if b.finger >= 0:
			b.finger = -1
			if b.kind == "hold":
				_send(b.action, false)
			b.node.queue_redraw()
	queue_redraw()


func _process(_delta: float) -> void:
	if not visible:
		return
	var prompt := ""
	var hold := false
	if world and world.hud and world.hud._prompt.visible:
		prompt = String(world.hud._prompt_label.text)
		hold = world.hud._prompt_bar.visible
	_action_btn.visible = prompt != ""
	_action_label.text = prompt
	if hold != _action_hold:
		_action_hold = hold
		_action_btn.queue_redraw()
	if not _action_btn.visible:
		for b in _buttons:
			if b.node == _action_btn and b.finger >= 0:
				b.finger = -1
				_send(b.action, false)


func _input(event: InputEvent) -> void:
	if not visible or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touch_down(event.index, event.position)
		else:
			_touch_up(event.index)
	elif event is InputEventScreenDrag:
		if event.index == _stick_finger:
			_stick_pos = event.position
			_update_stick()
		elif event.index == _look_finger:
			var rel: Vector2 = event.position - _look_last
			_look_last = event.position
			if world and world.player:
				world.player.look_by(rel * LOOK_SCALE)


func _touch_down(finger: int, pos: Vector2) -> void:
	for b in _buttons:
		var n: Control = b.node
		if n.is_visible_in_tree() and _hit(n, pos):
			b.finger = finger
			n.queue_redraw()
			if b.kind == "hold":
				_send(b.action, true)
			else:
				_tap_action(b.action)
			get_viewport().set_input_as_handled()
			return
	var local := pos - global_position
	if local.x < size.x * 0.45 and _stick_finger < 0:
		_stick_finger = finger
		_stick_origin = pos.clamp(global_position + Vector2(STICK_RADIUS, STICK_RADIUS), global_position + size - Vector2(STICK_RADIUS, STICK_RADIUS))
		_stick_pos = pos
		_update_stick()
	elif local.x >= size.x * 0.45 and _look_finger < 0:
		_look_finger = finger
		_look_last = pos
		var now := Time.get_ticks_msec()
		if now - _last_look_tap < DOUBLE_TAP_MS:
			_tap_action("camera_reset")
		_last_look_tap = now


func _touch_up(finger: int) -> void:
	if finger == _stick_finger:
		_stick_finger = -1
		_stick_origin = _rest
		_stick_pos = _rest
		_set_stick(Vector2.ZERO)
		queue_redraw()
	elif finger == _look_finger:
		_look_finger = -1
	for b in _buttons:
		if b.finger == finger:
			b.finger = -1
			if b.kind == "hold":
				_send(b.action, false)
			b.node.queue_redraw()


func _hit(n: Control, pos: Vector2) -> bool:
	# A little slack around each button: thumbs are wider than the art.
	return n.get_global_rect().grow(14.0).has_point(pos)


## Presses or releases `action` as an input event, like a key, so handlers
## that wait for the press and code that polls the held state both see it.
func _send(action: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	Input.parse_input_event(ev)


## A one-shot press and release of `action`.
func _tap_action(action: String) -> void:
	_send(action, true)
	_send(action, false)


func _update_stick() -> void:
	var d := (_stick_pos - _stick_origin) / STICK_RADIUS
	if d.length() > 1.0:
		d = d.normalized()
	_set_stick(d)
	queue_redraw()


func _set_stick(v: Vector2) -> void:
	stick_vector = v
	_axis("move_left", maxf(0.0, -v.x))
	_axis("move_right", maxf(0.0, v.x))
	_axis("move_forward", maxf(0.0, -v.y))
	_axis("move_back", maxf(0.0, v.y))
	if v.length() >= SPRINT_AT:
		Input.action_press("sprint")
	else:
		Input.action_release("sprint")


func _axis(action: String, strength: float) -> void:
	if strength > 0.01:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _draw() -> void:
	var o := _stick_origin - global_position
	var k := _stick_pos - global_position
	var active := _stick_finger >= 0
	draw_circle(o, STICK_RADIUS, Color(UI.INK, 0.35 if active else 0.22))
	draw_arc(o, STICK_RADIUS, 0, TAU, 48, Color(UI.LINE, 0.8 if active else 0.45), 3.0, true)
	if stick_vector.length() >= SPRINT_AT:
		draw_arc(o, STICK_RADIUS + 8.0, 0, TAU, 48, Color(UI.SKY, 0.85), 4.0, true)
	var knob := o + (k - o).limit_length(STICK_RADIUS)
	draw_circle(knob, 38.0, Color(UI.AMBER, 0.85 if active else 0.5))
	draw_arc(knob, 38.0, 0, TAU, 32, Color(UI.INK, 0.6), 2.0, true)


# ------------------------------------------------------------------ widgets

func _round_button(action: String, diameter: float, color: Color) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.custom_minimum_size = Vector2(diameter, diameter)
	add_child(c)
	var entry := {"node": c, "action": action, "finger": -1, "kind": "hold"}
	_buttons.append(entry)
	c.draw.connect(func():
		var r := diameter * 0.5
		var down: bool = entry.finger >= 0
		c.draw_circle(Vector2(r, r), r, Color(color.darkened(0.25) if down else color, 0.9))
		c.draw_arc(Vector2(r, r), r - 2.0, 0, TAU, 48, UI.INK, 4.0, true)
		c.draw_arc(Vector2(r, r), r - 9.0, 0, TAU, 48, Color(1, 1, 1, 0.5), 2.0, true)
		c.draw_string(UI.display_font(), Vector2(0, r + 12), "HOLD" if _action_hold else "TAP", HORIZONTAL_ALIGNMENT_CENTER, diameter, 34, UI.INK))
	return c


func _pill_button(action: String, text: String) -> Control:
	var c := PanelContainer.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.custom_minimum_size = Vector2(0, 72)  # 72 canvas units is about 44 pt on a phone
	c.add_theme_stylebox_override("panel", UI.box(Color(UI.PANEL, 0.88), UI.LINE, 12, 2, 16, 8))
	var l := UI.label(text, 16, UI.TEXT, true, 4)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	c.add_child(l)
	_buttons.append({"node": c, "action": action, "finger": -1, "kind": "tap"})
	return c
