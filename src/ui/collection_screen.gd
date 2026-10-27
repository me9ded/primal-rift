extends "res://src/ui/screen.gd"
## Dinosaur encyclopedia: every species with owned/seen state, a 3D preview,
## stats, elemental matchups, learnset and fossil progress.

const Stats = preload("res://src/core/stats.gd")
const Elements = preload("res://src/core/elements.gd")
const DinoPreview = preload("res://src/ui/dino_preview.gd")

var _grid: GridContainer
var _preview
var _glow: GradientTexture2D
var _info: VBoxContainer
var _selected := ""


func _init() -> void:
	title = "COLLECTION"
	panel_size = Vector2(1180, 650)


func _build(b: VBoxContainer) -> void:
	var p = Game.profile
	var ids: Array = DataDB.species_ids()
	var owned: Dictionary = p.owned_species()
	b.add_child(UI.label("Species revived: %d / %d  ·  Seen: %d  ·  Dinosaurs owned: %d" % [owned.size(), ids.size(), p.seen_species.size(), p.roster.size()], 15, UI.MUTED))
	var row := UI.hbox(16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.add_child(row)
	var left := scroll_column(Vector2(486, 520))
	row.add_child(scroll_of(left))
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	left.add_child(_grid)
	for id in ids:
		_grid.add_child(_tile(id, int(owned.get(id, 0)), p.seen_species.has(id)))
	var right := UI.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	var top := UI.hbox(12)
	right.add_child(top)
	top.add_child(_stage())
	_info = UI.vbox(6)
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_info)
	var detail_scroll := scroll_column(Vector2(0, 280))
	detail_scroll.name = "Detail"
	right.add_child(scroll_of(detail_scroll))
	_info.set_meta("detail", detail_scroll)
	var first := ""
	for id in ids:
		if owned.has(id):
			first = id
			break
	_select(first if first != "" else ids[0])


func _state(id: String) -> String:
	if Game.profile.owned_species().has(id):
		return "owned"
	if Game.profile.seen_species.has(id) or Game.profile.fossils.count(id) > 0:
		return "seen"
	return "unknown"


## Preview stage: an element-tinted radial glow behind the turntable.
func _stage() -> Control:
	var stage := Control.new()
	stage.custom_minimum_size = Vector2(340, 270)
	var g := Gradient.new()
	g.set_color(0, Color(UI.SKY, 0.55))
	g.set_color(1, Color(UI.PANEL, 0.0))
	_glow = GradientTexture2D.new()
	_glow.gradient = g
	_glow.fill = GradientTexture2D.FILL_RADIAL
	_glow.fill_from = Vector2(0.5, 0.55)
	_glow.fill_to = Vector2(0.5, 1.05)
	var glow := TextureRect.new()
	glow.texture = _glow
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	stage.add_child(glow)
	_preview = DinoPreview.new(Vector2i(340, 270))
	_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(_preview)
	return stage


func _tile(id: String, count: int, _seen: bool) -> Button:
	var sp := DataDB.get_species(id)
	var st := _state(id)
	var b := Button.new()
	b.custom_minimum_size = Vector2(150, 70)
	b.focus_mode = Control.FOCUS_ALL
	var col: Color = DataDB.element_color(sp.get("element", "")) if st != "unknown" else UI.LINE.darkened(0.3)
	b.add_theme_stylebox_override("normal", UI.box(UI.PANEL_2 if st == "owned" else UI.INK, col.darkened(0.1), 10, 2, 8, 6))
	b.add_theme_stylebox_override("hover", UI.box(UI.PANEL_2.lightened(0.06), UI.AMBER, 10, 2, 8, 6))
	b.add_theme_stylebox_override("focus", UI.box(Color(0, 0, 0, 0), UI.AMBER, 10, 3, 8, 6))
	var h := UI.hbox(6)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 6
	h.offset_right = -4
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	if st == "unknown":
		var q := PanelContainer.new()
		q.custom_minimum_size = Vector2(50, 50)
		q.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		q.add_theme_stylebox_override("panel", UI.box(UI.INK, UI.GOLD_DEEP, 25, 2, 0, 0))
		var ql := UI.label("?", 26, UI.MUTED, true)
		ql.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ql.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		q.add_child(ql)
		q.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(q)
	else:
		var m := UI.medallion(id, 50, true, UI.AMBER if st == "owned" else UI.GOLD_DEEP)
		m.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if st == "seen":
			m.modulate = Color(0.35, 0.38, 0.5)  # glimpsed, not yet revived
		h.add_child(m)
	var v := UI.vbox(0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var nm := UI.bold(sp.get("name", id) if st != "unknown" else "???", 14, UI.TEXT if st != "unknown" else UI.MUTED)
	nm.clip_text = true
	v.add_child(nm)
	var sub := ""
	match st:
		"owned": sub = "Owned ×%d" % count
		"seen": sub = "Fossils %d/%d" % [Game.profile.fossils.count(id), Game.profile.fossils.required(id)]
		_: sub = "Undiscovered"
	v.add_child(UI.label(sub, 12, UI.GOOD if st == "owned" else UI.MUTED))
	b.pressed.connect(func(): _select(id))
	return b


func _select(id: String) -> void:
	_selected = id
	var sp := DataDB.get_species(id)
	var st := _state(id)
	_preview.show_species(id, st == "unknown")
	var ec: Color = DataDB.element_color(sp.get("element", "")) if st != "unknown" else UI.MUTED
	_glow.gradient.set_color(0, Color(ec, 0.5))
	for ch in _info.get_children():
		ch.queue_free()
	var detail: VBoxContainer = _info.get_meta("detail")
	for ch in detail.get_children():
		ch.queue_free()
	if st == "unknown":
		_info.add_child(UI.label("???", 30, UI.MUTED, true))
		_info.add_child(UI.wrap(UI.label("Not yet discovered. Hint: %s" % sp.get("discovery", "somewhere in the valley"), 15, UI.MUTED)))
		return
	_info.add_child(UI.label(String(sp.get("name", id)).to_upper(), 30, UI.TEXT, true))
	var tags := UI.hbox(6)
	_info.add_child(tags)
	tags.add_child(UI.element_chip(sp.get("element", ""), 12))
	tags.add_child(UI.chip(sp.get("rarity", "common"), UI.TIER_COLORS.get("signature") if sp.get("rarity") in ["rare", "legendary"] else UI.MUTED, 12))
	tags.add_child(UI.chip(sp.get("role", ""), UI.LINE.lightened(0.4), 12))
	_info.add_child(UI.wrap(UI.label(sp.get("description", ""), 15)))
	# Show the strongest owned instance's level, or Lv 10 as a reference.
	var best := 0
	for inst in Game.profile.roster:
		if inst.species_id == id:
			best = maxi(best, inst.level)
	var lvl := best if best > 0 else 10
	var stats := Stats.compute(id, lvl)
	var max_ref := {"hp": 260.0, "atk": 160.0, "def": 160.0, "spd": 160.0}
	_info.add_child(UI.label("STATS AT LV %d" % lvl, 12, UI.MUTED, true))
	for k in ["hp", "atk", "def", "spd"]:
		var r := UI.hbox(6)
		var kl := UI.bold(k.to_upper(), 13, UI.MUTED)
		kl.custom_minimum_size.x = 40
		r.add_child(kl)
		var bar := UI.bar(float(stats[k]), max_ref[k], DataDB.element_color(sp.get("element", "")), 10)
		bar.custom_minimum_size.x = 200
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(bar)
		r.add_child(UI.label(str(stats[k]), 13))
		_info.add_child(r)
	# Matchups
	var el: String = sp.get("element", "")
	var strong: Array = []
	var weak: Array = []
	for e in Elements.all():
		if Elements.relation(el, e) == "strong":
			strong.append(DataDB.element_name(e))
		if Elements.relation(e, el) == "strong":
			weak.append(DataDB.element_name(e))
	detail.add_child(UI.wrap(UI.bold("Strong against: %s    ·    Weak to: %s" % [", ".join(strong), ", ".join(weak)], 15, UI.AMBER)))
	detail.add_child(UI.wrap(UI.label(sp.get("lore", ""), 14, UI.MUTED)))
	detail.add_child(UI.label("LEARNSET", 12, UI.MUTED, true))
	for entry in Stats.learnset(id):
		var m := DataDB.get_move(entry.id)
		var cat: String = m.get("category", "power")
		var r2 := UI.hbox(8)
		var lv_l := UI.label("Lv %d" % int(entry.level), 13, UI.MUTED)
		lv_l.custom_minimum_size.x = 44
		r2.add_child(lv_l)
		var cat_l := UI.label(UI.CATEGORY_NAMES.get(cat, cat), 11, UI.CATEGORY_COLORS.get(cat, UI.MUTED), true)
		cat_l.custom_minimum_size.x = 92
		r2.add_child(cat_l)
		var nm := UI.bold(m.get("name", entry.id), 14, UI.TIER_COLORS.get(entry.tier, UI.TEXT) if entry.tier != "standard" else UI.TEXT)
		nm.custom_minimum_size.x = 150
		r2.add_child(nm)
		var pw := int(m.get("power", 0))
		r2.add_child(UI.label(("Pow %d" % pw if pw > 0 else "Support") + "  ⚡%d  CD %d" % [int(m.get("cost", 0)), int(m.get("cooldown", 0))], 12, UI.MUTED))
		detail.add_child(r2)
		var d := UI.wrap(UI.label("        " + String(m.get("description", "")), 12, UI.MUTED))
		detail.add_child(d)
	var have: int = Game.profile.fossils.count(id)
	var need: int = Game.profile.fossils.required(id)
	detail.add_child(UI.bold("Fossil fragments: %d / %d   ·   Found in: %s" % [have, need, sp.get("discovery", "?")], 14))
