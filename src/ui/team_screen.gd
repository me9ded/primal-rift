extends "res://src/ui/screen.gd"
## Choose up to three dinosaurs to battle with; the first slot is the lead
## (it follows you in the field and fights first).

const Stats = preload("res://src/core/stats.gd")
const DinoPreview = preload("res://src/ui/dino_preview.gd")

signal team_changed

var _roster_col: VBoxContainer
var _slots_box: VBoxContainer
var _preview
var _glow: GradientTexture2D
var _detail: Label
var _stats: GridContainer


func _init() -> void:
	title = "TEAM"
	panel_size = Vector2(1080, 620)


func _build(b: VBoxContainer) -> void:
	b.add_child(UI.label("Click a dinosaur to add or remove it. Your team has up to 3; the first one leads.", 15, UI.MUTED))
	var row := UI.hbox(16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.add_child(row)
	var left := UI.vbox(6)
	left.custom_minimum_size.x = 560
	row.add_child(left)
	left.add_child(UI.label("COLLECTION (%d)" % Game.profile.roster.size(), 15, UI.MUTED, true))
	_roster_col = scroll_column(Vector2(560, 470))
	left.add_child(scroll_of(_roster_col))
	var right := UI.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	right.add_child(UI.label("ACTIVE TEAM", 15, UI.MUTED, true))
	_slots_box = UI.vbox(6)
	right.add_child(_slots_box)
	right.add_child(UI.wrap(UI.label("Damage carries over between battles. Your team heals at the Station.", 13, UI.MUTED)))
	var stage := Control.new()
	stage.custom_minimum_size = Vector2(400, 200)
	var g := Gradient.new()
	g.set_color(0, Color(UI.SKY, 0.5))
	g.set_color(1, Color(UI.PANEL, 0.0))
	_glow = GradientTexture2D.new()
	_glow.gradient = g
	_glow.fill = GradientTexture2D.FILL_RADIAL
	_glow.fill_from = Vector2(0.5, 0.6)
	_glow.fill_to = Vector2(0.5, 1.1)
	var glow := TextureRect.new()
	glow.texture = _glow
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	stage.add_child(glow)
	_preview = DinoPreview.new(Vector2i(400, 200))
	_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(_preview)
	right.add_child(stage)
	_stats = GridContainer.new()
	_stats.columns = 4
	_stats.add_theme_constant_override("h_separation", 10)
	_stats.add_theme_constant_override("v_separation", 4)
	right.add_child(_stats)
	_detail = UI.wrap(UI.label("", 14, UI.MUTED))
	right.add_child(_detail)
	_refresh()


func _refresh() -> void:
	var p = Game.profile
	for ch in _roster_col.get_children():
		ch.queue_free()
	var sorted: Array = p.roster.duplicate()
	sorted.sort_custom(func(x, y): return x.level > y.level if x.level != y.level else x.uid < y.uid)
	for inst in sorted:
		_roster_col.add_child(_roster_row(inst))
	for ch in _slots_box.get_children():
		ch.queue_free()
	var team: Array = p.team_instances()
	for i in 3:
		if i < team.size():
			_slots_box.add_child(_slot_row(team[i], i))
		else:
			var empty := UI.panel(UI.INK, UI.LINE, 10, 10)
			empty.add_child(UI.label("Slot %d · empty" % (i + 1), 16, UI.MUTED))
			_slots_box.add_child(empty)
	if team.size() > 0:
		_show(team[0])


func _roster_row(inst) -> Button:
	var sp: Dictionary = inst.species()
	var in_team: bool = inst.uid in Game.profile.team
	var b := Button.new()
	b.custom_minimum_size = Vector2(540, 64)
	b.focus_mode = Control.FOCUS_ALL
	var col: Color = DataDB.element_color(sp.get("element", ""))
	b.add_theme_stylebox_override("normal", UI.box(UI.PANEL_2 if in_team else UI.INK, col.darkened(0.2) if in_team else UI.LINE, 10, 2, 10, 6))
	b.add_theme_stylebox_override("hover", UI.box(UI.PANEL_2.lightened(0.06), UI.AMBER, 10, 2, 10, 6))
	b.add_theme_stylebox_override("focus", UI.box(Color(0, 0, 0, 0), UI.AMBER, 10, 2, 10, 6))
	var h := UI.hbox(10)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 12
	h.offset_right = -12
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	var medal := UI.medallion(inst.species_id, 52, true, col)
	medal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(medal)
	var nv := UI.vbox(2)
	nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(nv)
	nv.add_child(UI.bold(inst.display_name(), 18))
	var e := UI.element_chip(sp.get("element", ""), 10)
	e.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	nv.add_child(e)
	h.add_child(UI.spacer())
	if inst.is_hurt():
		var hp := _hp_label(inst, 14)
		hp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(hp)
	var lv := UI.bold("Lv %d" % inst.level, 16, UI.AMBER)
	lv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(lv)
	var xpb := UI.bar(inst.xp, Stats.xp_to_next(inst.level), Color("7fb2ff"), 8)
	xpb.custom_minimum_size.x = 90
	xpb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(xpb)
	if in_team:
		var badge := UI.chip("Team %d" % (Game.profile.team.find(inst.uid) + 1), UI.GOOD, 11)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(badge)
	b.pressed.connect(func(): _toggle(inst))
	b.mouse_entered.connect(func(): _show(inst))
	b.focus_entered.connect(func(): _show(inst))
	return b


func _slot_row(inst, index: int) -> PanelContainer:
	var sp: Dictionary = inst.species()
	var p := UI.panel(UI.PANEL_2, DataDB.element_color(sp.get("element", "")).darkened(0.1), 10, 10)
	var h := UI.hbox(8)
	p.add_child(h)
	h.add_child(UI.label("%d" % (index + 1), 22, UI.AMBER, true))
	var medal := UI.medallion(inst.species_id, 44, true, DataDB.element_color(sp.get("element", "")))
	medal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(medal)
	var nv := UI.vbox(3)
	nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(nv)
	nv.add_child(UI.bold("%s  Lv %d" % [inst.display_name(), inst.level], 17))
	var hp_row := UI.hbox(8)
	nv.add_child(hp_row)
	var mx: int = inst.max_hp()
	var bar := UI.bar(inst.current_hp(), mx, _hp_color(inst), 8)
	bar.custom_minimum_size.x = 120
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(bar)
	hp_row.add_child(_hp_label(inst, 13))
	if index > 0:
		h.add_child(UI.button("Make lead", func(): _make_lead(inst)))
	return p


func _hp_color(inst) -> Color:
	if inst.is_fainted():
		return UI.BAD
	return UI.GOOD if inst.current_hp() * 2 >= inst.max_hp() else UI.AMBER


func _hp_label(inst, size: int) -> Label:
	var text: String = "Fainted" if inst.is_fainted() else "HP %d/%d" % [inst.current_hp(), inst.max_hp()]
	return UI.label(text, size, _hp_color(inst), true)


func _toggle(inst) -> void:
	var team: Array = Game.profile.team.duplicate()
	if inst.uid in team:
		if team.size() == 1:
			Audio.sfx("ui_deny")
			Game.notify("Your team needs at least one dinosaur.", "warn")
			return
		team.erase(inst.uid)
	else:
		if team.size() >= 3:
			Audio.sfx("ui_deny")
			Game.notify("Team is full. Remove a dinosaur first.", "warn")
			return
		team.append(inst.uid)
	if Game.profile.set_team(team):
		Audio.sfx("ui_confirm", -4.0)
		team_changed.emit()
	_refresh()


func _make_lead(inst) -> void:
	var team: Array = Game.profile.team.duplicate()
	team.erase(inst.uid)
	team.insert(0, inst.uid)
	if Game.profile.set_team(team):
		Audio.sfx("ui_confirm", -4.0)
		team_changed.emit()
	_refresh()


func _show(inst) -> void:
	_preview.show_species(inst.species_id)
	var st: Dictionary = inst.stats()
	var moves: Array = Stats.moves_for_level(inst.species_id, inst.level)
	var names: Array = []
	for m in moves:
		names.append(DataDB.get_move(m).get("name", m))
	_glow.gradient.set_color(0, Color(DataDB.element_color(inst.species().get("element", "")), 0.5))
	for ch in _stats.get_children():
		ch.queue_free()
	for k in [["HP", "hp", 260.0], ["ATK", "atk", 180.0], ["DEF", "def", 180.0], ["SPD", "spd", 180.0]]:
		_stats.add_child(UI.label("%s %d" % [k[0], int(st[k[1]])], 14, UI.TEXT, true, 3))
		var bar := UI.bar(float(st[k[1]]), float(k[2]), UI.AMBER if k[1] == "hp" else UI.SKY, 8)
		bar.custom_minimum_size.x = 120
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_stats.add_child(bar)
	_detail.text = "Moves: %s" % ", ".join(names)
