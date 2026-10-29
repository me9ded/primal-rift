extends Control
## New-game starter choice: a grid of fossils beside a 3D preview of the one
## selected. Focus (D-pad, keys) or a tap/click selects a fossil; A, or
## tapping the selected fossil again, or the Revive button revives it.

const UI = preload("res://src/ui/ui_kit.gd")
const DataDB = preload("res://src/core/data_db.gd")
const DinoPreview = preload("res://src/ui/dino_preview.gd")
const Elements = preload("res://src/core/elements.gd")

signal chosen(species_id: String)

const COLUMNS := 3

var _done := false
var _selected := ""
var _tiles := {}  # species id -> Button
var _preview: DinoPreview
var _name: Label
var _chip_slot: HBoxContainer
var _role: Label
var _desc: Label
var _strong: Label
var _revive: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UI.theme()
	add_child(UI.backdrop(0.7))
	var v := UI.vbox(16)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(v)
	var t := UI.label("CHOOSE YOUR FIRST FOSSIL", 40, UI.AMBER, true, 10)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var sub := UI.label("Each element beats two others and resists two. You'll find the rest in the field.", 17, UI.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var row := UI.hbox(24)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)

	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(grid)
	var ids: Array = DataDB.campaign.get("start", {}).get("starters", [])
	for id in ids:
		var b := _tile(id)
		grid.add_child(b)
		_tiles[id] = b

	var p := UI.panel(UI.PANEL, UI.LINE, 18, 16)
	p.custom_minimum_size = Vector2(420, 0)
	row.add_child(p)
	var pv := UI.vbox(8)
	p.add_child(pv)
	_preview = DinoPreview.new(Vector2i(388, 220))
	pv.add_child(_preview)
	var head := UI.hbox(8)
	pv.add_child(head)
	_name = UI.label("", 26, UI.TEXT, true)
	head.add_child(_name)
	head.add_child(UI.spacer())
	_chip_slot = UI.hbox(0)
	head.add_child(_chip_slot)
	_role = UI.label("", 15)
	pv.add_child(_role)
	_desc = UI.wrap(UI.label("", 15))
	_desc.custom_minimum_size.y = 62
	pv.add_child(_desc)
	_strong = UI.label("", 14, UI.AMBER)
	pv.add_child(_strong)
	_revive = UI.primary(UI.button("", func(): _pick(_selected)))
	_revive.mouse_entered.connect(_preview.play_roar)
	pv.add_child(_revive)

	_wire_focus(ids)
	if not ids.is_empty():
		_select(ids[0])
		(_tiles[ids[0]] as Button).grab_focus.call_deferred()
	UI.fade_in(self, 0.4)


func _tile(id: String) -> Button:
	var sp := DataDB.get_species(id)
	var b := UI.button("", func(): _tile_pressed(id))
	b.custom_minimum_size = Vector2(172, 118)
	b.focus_entered.connect(func(): _tile_focused(id))
	var inner := UI.vbox(4)
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(inner)
	var m := UI.medallion(id, 64, false, DataDB.element_color(sp.get("element", "")))
	m.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	inner.add_child(m)
	var n := UI.label(String(sp.get("name", id)).to_upper(), 15, UI.TEXT, true)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(n)
	_style_tile(b, id, false)
	return b


func _style_tile(b: Button, id: String, selected: bool) -> void:
	var col: Color = DataDB.element_color(DataDB.get_species(id).get("element", ""))
	var normal := UI.box(col.darkened(0.6), UI.AMBER, 12, 3, 8, 8) if selected else UI.box(UI.PANEL, col.darkened(0.25), 12, 2, 8, 8)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", UI.box(col.darkened(0.5), UI.AMBER if selected else col, 12, 3 if selected else 2, 8, 8))
	b.add_theme_stylebox_override("pressed", normal)
	b.add_theme_stylebox_override("focus", UI.box(Color(0, 0, 0, 0), Color.WHITE, 12, 2, 8, 8))


## Grid order is row-major, so the default focus neighbours already move
## by row and column; this wraps the left and right ends of each row.
func _wire_focus(ids: Array) -> void:
	for i in ids.size():
		var b: Button = _tiles[ids[i]]
		var row_start := i - i % COLUMNS
		var row_end := mini(row_start + COLUMNS, ids.size()) - 1
		b.focus_neighbor_bottom = _revive.get_path() if i + COLUMNS >= ids.size() else NodePath()
		if i == row_start:
			b.focus_neighbor_left = (_tiles[ids[row_end]] as Button).get_path()
		if i == row_end:
			b.focus_neighbor_right = _revive.get_path() if i == ids.size() - 1 else NodePath()
	_revive.focus_neighbor_left = (_tiles[ids[-1]] as Button).get_path() if not ids.is_empty() else NodePath()


func _tile_focused(id: String) -> void:
	# A click or tap also focuses the tile; leave that press to select it, so
	# browsing by touch does not revive the first fossil tapped.
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	_select(id)


func _tile_pressed(id: String) -> void:
	if id == _selected:
		_pick(id)
	else:
		_select(id)


func _select(id: String) -> void:
	if id == _selected:
		return
	if _tiles.has(_selected):
		_style_tile(_tiles[_selected], _selected, false)
	_selected = id
	_style_tile(_tiles[id], id, true)
	var sp := DataDB.get_species(id)
	var col: Color = DataDB.element_color(sp.get("element", ""))
	_preview.show_species(id)
	_name.text = String(sp.get("name", id)).to_upper()
	for c in _chip_slot.get_children():
		c.queue_free()
	_chip_slot.add_child(UI.element_chip(sp.get("element", ""), 12))
	_role.text = sp.get("role", "")
	_role.add_theme_color_override("font_color", col.lightened(0.3))
	_desc.text = sp.get("description", "")
	var strong: Array = []
	for e in Elements.strong_against(sp.get("element", "")):
		strong.append(DataDB.element_name(e))
	_strong.text = "Strong vs " + ", ".join(strong)
	_revive.text = "Revive %s" % sp.get("name", id)


func _pick(id: String) -> void:
	if _done or id == "":
		return
	_done = true
	Audio.sfx("ui_confirm")
	chosen.emit(id)
	queue_free()
