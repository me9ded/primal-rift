extends Control
## Bottom-of-screen dialogue with a typewriter effect. play(lines) where each
## line is [speaker, text]. Advance with Interact, Space, Enter or a click; a
## press while text is still typing completes the line instead.

const UI = preload("res://src/ui/ui_kit.gd")
const DataDB = preload("res://src/core/data_db.gd")
const Portrait = preload("res://src/visual/portrait.gd")
const SafeArea = preload("res://src/ui/safe_area.gd")

signal finished

var _lines: Array = []
var _index := 0
var _speaker: Label
var _text: Label
var _hint: Control
var _hint_row: HBoxContainer
var _frame: Control
var _face: Control
var _face_gap: Control
var _tag: PanelContainer
var _face_id := ""
var _typing := false
var _visible_chars := 0.0
var _open_time := 0
var _looks: Dictionary = {}
var _names: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UI.theme()
	_frame = Control.new()
	_frame.anchor_left = 0.5
	_frame.anchor_right = 0.5
	_frame.anchor_top = 1.0
	_frame.anchor_bottom = 1.0
	_frame.offset_left = -500
	_frame.offset_right = 500
	var bottom: float = SafeArea.insets(get_viewport()).bottom
	_frame.offset_top = -214 - bottom
	_frame.offset_bottom = -24 - bottom
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.shadowed(UI.box(Color(UI.PANEL, 0.96), UI.LINE, 16, 3, 24, 18), 8))
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	p.offset_top = 18
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(p)
	var row := UI.hbox(18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)
	_face_gap = Control.new()
	_face_gap.custom_minimum_size.x = 150
	row.add_child(_face_gap)
	var v := UI.vbox(6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	var top_gap := Control.new()
	top_gap.custom_minimum_size.y = 10
	v.add_child(top_gap)
	_text = UI.wrap(UI.label("", 22, UI.TEXT))
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_text)
	_hint_row = UI.hbox(0)
	_hint_row.alignment = BoxContainer.ALIGNMENT_END
	_hint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_hint_row)
	_hint = UI.prompt("A", "E", "Next", 24)
	_hint_row.add_child(_hint)
	# speaker portrait medallion, overlapping the panel's left edge
	_face = Control.new()
	_face.position = Vector2(-26, -36)
	_face.custom_minimum_size = Vector2(176, 176)
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_face)
	# slanted name tag on the top edge
	_tag = PanelContainer.new()
	_tag.add_theme_stylebox_override("panel", UI.slanted(UI.PANEL_2, UI.AMBER, 0.3, 4, 22, 4))
	_tag.position = Vector2(168, 0)
	_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_tag)
	_speaker = UI.label("", 22, UI.AMBER, true, 6)
	_tag.add_child(_speaker)


func play(lines: Array) -> void:
	_lines = lines
	_index = 0
	_open_time = Time.get_ticks_msec()
	_show_line()


func _show_line() -> void:
	if _index >= _lines.size():
		finished.emit()
		queue_free()
		return
	var line: Array = _lines[_index]
	_speaker.text = String(line[0]).to_upper()
	_set_face(String(line[0]))
	_text.text = String(line[1])
	_text.visible_characters = 0
	_visible_chars = 0.0
	_typing = true
	Audio.sfx("ui_hover", -10.0)


func _process(delta: float) -> void:
	if _typing:
		_visible_chars += delta * 55.0
		_text.visible_characters = int(_visible_chars)
		if _text.visible_characters >= _text.get_total_character_count():
			_text.visible_characters = -1
			_typing = false
	_hint.modulate.a = 0.4 if _typing else (0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.006))


func _input(event: InputEvent) -> void:
	var pressed: bool = event.is_action_pressed("interact") or event.is_action_pressed("ui_accept") \
		or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT)
	if not pressed:
		return
	get_viewport().set_input_as_handled()
	if Time.get_ticks_msec() - _open_time < 200:
		return  # ignore the press that opened the dialogue
	advance()


func advance() -> void:
	if _typing:
		_text.visible_characters = -1
		_typing = false
		return
	_index += 1
	_show_line()


## Shows the speaker's portrait when the speaker is a forged character.
func _set_face(speaker: String) -> void:
	var id := _speaker_id(speaker)
	if id == _face_id:
		return
	_face_id = id
	for ch in _face.get_children():
		ch.queue_free()
	var tex: Texture2D = Portrait.person(id, _looks.get(id, {})) if id != "" else null
	_face.visible = tex != null
	_face_gap.custom_minimum_size.x = 150 if tex else 0
	_tag.position.x = 168 if tex else 20
	if tex == null:
		return
	var shade := UI.disc_shadow(88, 6, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_face.add_child(shade)
	var medal := Panel.new()
	medal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	medal.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	medal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	medal.add_theme_stylebox_override("panel", UI.box(UI.PANEL_2, UI.PANEL_2, 88, 0, 0, 0))
	_face.add_child(medal)
	var tr := TextureRect.new()
	tr.texture = tex
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	medal.add_child(tr)
	var rim := Panel.new()
	rim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rim.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0), UI.AMBER, 88, 5, 0, 0))
	_face.add_child(rim)


## Matches a dialogue speaker ("Prof. Okoye", "Pip") to an NPC id by the
## last word of the speaker's name.
func _speaker_id(speaker: String) -> String:
	if _looks.is_empty():
		for r in DataDB.campaign.get("regions", {}).values():
			for n in r.get("npcs", []):
				_looks[String(n.id)] = n.get("look", {})
				_names[String(n.id)] = String(n.get("name", ""))
	var parts := speaker.replace(",", " ").split(" ", false)
	if parts.is_empty():
		return ""
	var last: String = parts[parts.size() - 1]
	for id in _names:
		if (" " + String(_names[id]).replace(",", " ") + " ").contains(" " + last + " "):
			return id
	return ""
