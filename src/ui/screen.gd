extends Control
## Base for modal menu screens: dimmed backdrop, centred titled panel, a
## close button and Esc-to-close. Subclasses override _build(body).

const UI = preload("res://src/ui/ui_kit.gd")
const DataDB = preload("res://src/core/data_db.gd")

signal closed

var title := ""
var panel_size := Vector2(980, 600)
var closable := true
var body: VBoxContainer
var _opened_ms := 0
var _notice: Label
var _notice_tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UI.theme()
	add_child(UI.backdrop(0.6))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var p := UI.panel(UI.PANEL, UI.LINE, 18, 22)
	p.custom_minimum_size = panel_size
	center.add_child(p)
	var v := UI.vbox(12)
	p.add_child(v)
	var head := UI.hbox(10)
	v.add_child(head)
	head.add_child(UI.label(title, 30, UI.AMBER, true))
	_notice = UI.label("", 15, UI.TEXT, true, 4)
	_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_notice.clip_text = true
	_notice.custom_minimum_size.x = 1  # lets long notices trim instead of widening the panel
	head.add_child(_notice)
	if closable:
		var x := UI.button(_close_text(), close)
		x.focus_mode = Control.FOCUS_CLICK
		UI.follow_device(x, func(): x.text = _close_text())
		head.add_child(x)
	body = UI.vbox(10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	_opened_ms = Time.get_ticks_msec()
	_build(body)
	UI.fade_in(self, 0.15)
	_focus_first.call_deferred()


## Shows a toast in this screen's header, where it can't cover the panel.
## The newest message replaces the previous one.
func show_notice(text: String, color: Color, hold: float = 3.2) -> void:
	if _notice == null:
		return
	_notice.text = text
	_notice.tooltip_text = text
	_notice.add_theme_color_override("font_color", color)
	if _notice_tween:
		_notice_tween.kill()
	_notice.modulate.a = 0.0
	_notice_tween = _notice.create_tween()
	_notice_tween.tween_property(_notice, "modulate:a", 1.0, 0.15)
	_notice_tween.tween_interval(hold)
	_notice_tween.tween_property(_notice, "modulate:a", 0.0, 0.5)


func _close_text() -> String:
	return "Close (B)" if UI.pad_prompts() else "Close (Esc)"


## Gives the first focusable control focus so the D-pad / stick works
## immediately (subclasses that grab focus themselves keep theirs).
func _focus_first() -> void:
	if not is_inside_tree():
		return
	var owner_ctl := get_viewport().gui_get_focus_owner()
	if owner_ctl and is_ancestor_of(owner_ctl):
		return
	var c := first_focusable(body)
	if c == null:
		# Read-only screens: focus the list itself so the D-pad scrolls it.
		c = _first_scroll(body)
		if c:
			c.focus_mode = Control.FOCUS_ALL
	if c:
		c.grab_focus()


func _first_scroll(root: Node) -> ScrollContainer:
	for ch in root.get_children():
		if ch is ScrollContainer and (ch as Control).is_visible_in_tree():
			return ch
		var inner := _first_scroll(ch)
		if inner:
			return inner
	return null


## Right stick scrolls the list under focus (or the first list) on every
## screen; the D-pad scrolls a focused list.
func _process(delta: float) -> void:
	var y := Input.get_axis("camera_up", "camera_down")
	if absf(y) < 0.01:
		return
	var sc := _active_scroll()
	if sc:
		sc.scroll_vertical += int(y * 900.0 * delta)


func _active_scroll() -> ScrollContainer:
	var f := get_viewport().gui_get_focus_owner()
	var n: Node = f
	while n != null and n != self:
		if n is ScrollContainer:
			return n
		n = n.get_parent()
	return _first_scroll(body)


static func first_focusable(root: Node) -> Control:
	for ch in root.get_children():
		if ch is Control and (ch as Control).is_visible_in_tree():
			var ctl := ch as Control
			if ctl.focus_mode == Control.FOCUS_ALL and not (ctl is ScrollContainer):
				if not (ctl is BaseButton and (ctl as BaseButton).disabled):
					return ctl
			var inner := first_focusable(ch)
			if inner:
				return inner
	return null


func _build(_body: VBoxContainer) -> void:
	pass


func _unhandled_input(event: InputEvent) -> void:
	if not closable or Time.get_ticks_msec() - _opened_ms < 150:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()
		return
	var f := get_viewport().gui_get_focus_owner()
	if f is ScrollContainer and (event.is_action_pressed("ui_down", true) or event.is_action_pressed("ui_up", true)):
		get_viewport().set_input_as_handled()
		(f as ScrollContainer).scroll_vertical += 70 if event.is_action_pressed("ui_down", true) else -70


func close() -> void:
	Audio.sfx("ui_back", -4.0)
	closed.emit()
	queue_free()


## Scrollable column helper.
func scroll_column(min_size: Vector2 = Vector2.ZERO) -> VBoxContainer:
	var s := ScrollContainer.new()
	s.follow_focus = true
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = min_size
	var v := UI.vbox(6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(v)
	s.set_meta("column", v)
	return v


func scroll_of(column: VBoxContainer) -> ScrollContainer:
	return column.get_parent() as ScrollContainer
