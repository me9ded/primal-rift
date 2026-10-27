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
	head.add_child(UI.spacer())
	if closable:
		var x := UI.button("Close (Esc)", close)
		head.add_child(x)
	body = UI.vbox(10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	_opened_ms = Time.get_ticks_msec()
	_build(body)
	UI.fade_in(self, 0.15)


func _build(_body: VBoxContainer) -> void:
	pass


func _unhandled_input(event: InputEvent) -> void:
	if not closable or Time.get_ticks_msec() - _opened_ms < 150:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	Audio.sfx("ui_back", -4.0)
	closed.emit()
	queue_free()


## Scrollable column helper.
func scroll_column(min_size: Vector2 = Vector2.ZERO) -> VBoxContainer:
	var s := ScrollContainer.new()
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
