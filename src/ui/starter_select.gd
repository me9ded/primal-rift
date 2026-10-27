extends Control
## New-game starter choice: three fossils shown as 3D previews.

const UI = preload("res://src/ui/ui_kit.gd")
const DataDB = preload("res://src/core/data_db.gd")
const DinoPreview = preload("res://src/ui/dino_preview.gd")

signal chosen(species_id: String)

var _done := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UI.theme()
	add_child(UI.backdrop(0.7))
	var v := UI.vbox(18)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(v)
	var t := UI.label("CHOOSE YOUR FIRST FOSSIL", 40, UI.AMBER, true, 10)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var sub := UI.label("Each element beats two others and resists two. You'll find the rest in the field.", 17, UI.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var row := UI.hbox(18)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	var first: Button = null
	for id in DataDB.campaign.get("start", {}).get("starters", []):
		var sp := DataDB.get_species(id)
		var col: Color = DataDB.element_color(sp.get("element", ""))
		var p := UI.panel(UI.PANEL, col.darkened(0.1), 18, 16)
		p.custom_minimum_size = Vector2(340, 0)
		row.add_child(p)
		var pv := UI.vbox(8)
		p.add_child(pv)
		var prev = DinoPreview.new(Vector2i(308, 220))
		pv.add_child(prev)
		prev.show_species(id)
		var head := UI.hbox(8)
		pv.add_child(head)
		head.add_child(UI.label(String(sp.get("name", id)).to_upper(), 26, UI.TEXT, true))
		head.add_child(UI.spacer())
		head.add_child(UI.element_chip(sp.get("element", ""), 12))
		pv.add_child(UI.label(sp.get("role", ""), 15, col.lightened(0.3)))
		var d := UI.wrap(UI.label(sp.get("description", ""), 15))
		d.custom_minimum_size.y = 60
		pv.add_child(d)
		var strong: Array = []
		for e in load("res://src/core/elements.gd").strong_against(sp.get("element", "")):
			strong.append(DataDB.element_name(e))
		pv.add_child(UI.label("Strong vs " + ", ".join(strong), 14, UI.AMBER))
		var b := UI.primary(UI.button("Revive %s" % sp.get("name", id), func(): _pick(id)))
		b.mouse_entered.connect(prev.play_roar)
		pv.add_child(b)
		if first == null:
			first = b
	first.grab_focus.call_deferred()
	UI.fade_in(self, 0.4)


func _pick(id: String) -> void:
	if _done:
		return
	_done = true
	Audio.sfx("ui_confirm")
	chosen.emit(id)
	queue_free()
