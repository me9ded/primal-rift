extends Control
## Exploration HUD: region plate, quest tracker, team strip with portrait
## medallions, interaction prompt with hold-progress, and control prompts
## (Xbox controller or keyboard glyphs). Toasts are handled by main.

const UI = preload("res://src/ui/ui_kit.gd")
const DataDB = preload("res://src/core/data_db.gd")
const Stats = preload("res://src/core/stats.gd")
const Campaign = preload("res://src/core/campaign.gd")
const SafeArea = preload("res://src/ui/safe_area.gd")

var _region: Label
var _region_sub: Label
var _quest_box: VBoxContainer
var _team_box: HBoxContainer
var _prompt: PanelContainer
var _prompt_row: HBoxContainer
var _prompt_label: Label
var _prompt_bar: ProgressBar
var _hint: VBoxContainer
var _title_card: Control
var _prompt_text := ""
var _region_id := ""
var _region_base := ""


func _ready() -> void:
	SafeArea.fit(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UI.theme()
	# Region plate (top-left)
	var rp := PanelContainer.new()
	rp.add_theme_stylebox_override("panel", UI.slanted(Color(UI.PANEL, 0.92), UI.LINE, 0.22, 6, 26, 6))
	rp.position = Vector2(26, 14)
	rp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rp)
	var tl := UI.vbox(-2)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rp.add_child(tl)
	_region = UI.label("", 24, UI.AMBER, true, 8)
	tl.add_child(_region)
	_region_sub = UI.label("", 14, UI.MUTED, false, 4)
	tl.add_child(_region_sub)
	# Quest tracker (top-right)
	var qp := PanelContainer.new()
	qp.add_theme_stylebox_override("panel", UI.shadowed(UI.box(Color(UI.PANEL, 0.9), UI.LINE, 10, 2, 14, 10)))
	qp.anchor_left = 1.0
	qp.anchor_right = 1.0
	qp.offset_left = -360
	qp.offset_right = -18
	qp.offset_top = 16
	qp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(qp)
	_quest_box = UI.vbox(4)
	qp.add_child(_quest_box)
	# Team strip (bottom-left)
	_team_box = UI.hbox(14)
	_team_box.anchor_top = 1.0
	_team_box.anchor_bottom = 1.0
	_team_box.offset_left = 18
	_team_box.offset_top = -96
	_team_box.offset_bottom = -14
	_team_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_team_box)
	# Interaction prompt (bottom-centre)
	_prompt = PanelContainer.new()
	_prompt.add_theme_stylebox_override("panel", UI.slanted(Color(UI.PANEL, 0.95), UI.AMBER, 0.22, 6, 26, 8))
	_prompt.anchor_left = 0.5
	_prompt.anchor_right = 0.5
	_prompt.anchor_top = 1.0
	_prompt.anchor_bottom = 1.0
	_prompt.offset_left = -210
	_prompt.offset_right = 210
	_prompt.offset_top = -178
	_prompt.offset_bottom = -118
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_prompt)
	var pv := UI.vbox(4)
	pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.add_child(pv)
	_prompt_row = UI.hbox(10)
	_prompt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_prompt_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pv.add_child(_prompt_row)
	_prompt_label = UI.bold("", 18)
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_bar = UI.bar(0, 1, UI.AMBER, 8)
	_prompt_bar.add_theme_stylebox_override("background", UI.box(UI.INK, UI.GOLD_DEEP, 4, 1, 0, 0))
	pv.add_child(_prompt_bar)
	_prompt.visible = false
	# Control prompts (bottom-right)
	_hint = UI.vbox(6)
	_hint.anchor_left = 1.0
	_hint.anchor_right = 1.0
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.offset_left = -760
	_hint.offset_right = -18
	_hint.offset_top = -70
	_hint.offset_bottom = -12
	_hint.alignment = BoxContainer.ALIGNMENT_END
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint)
	_build_hints()
	Game.input_device_changed.connect(_on_device_changed)


func _on_device_changed(_using_pad: bool) -> void:
	_build_hints()
	var t := _prompt_text
	_prompt_text = ""
	show_prompt(t, _prompt_bar.value if _prompt_bar.visible else -1.0)


func _build_hints() -> void:
	for ch in _hint.get_children():
		ch.queue_free()
	var rows: Array
	if Game.using_touch and not UI.pad_prompts():
		rows = []  # the on-screen controls explain themselves
	elif UI.pad_prompts():
		rows = [[["LS", "", "Move"], ["RS", "", "Camera"], ["LB", "", "Sprint"], ["A", "", "Interact"]],
			[["Y", "", "Team"], ["View", "", "Collection"], ["RB", "", "Fossils"], ["D-pad ↑", "", "Journal"], ["D-pad ↓", "", "Map"], ["Menu", "", "Pause"]]]
	else:
		rows = [[["", "WASD", "Move"], ["", "J L", "Camera"], ["", "Shift", "Sprint"], ["", "E", "Interact"]],
			[["", "T", "Team"], ["", "C", "Collection"], ["", "F", "Fossils"], ["", "Q", "Journal"], ["", "M", "Map"], ["", "Esc", "Pause"]]]
	for r in rows:
		var row := UI.prompt_row(r, 22, 12)
		row.alignment = BoxContainer.ALIGNMENT_END
		row.modulate.a = 0.92
		_hint.add_child(row)


func set_region(region_id: String) -> void:
	var r := DataDB.region(region_id)
	_region_id = region_id
	_region.text = String(r.get("name", region_id)).to_upper()
	if r.has("level_range"):
		_region_base = "Wild dinosaurs Lv %d–%d" % [int(r.level_range[0]), int(r.level_range[1])]
	else:
		_region_base = "Safe zone · Revival Chamber · Team Terminal"
	_region_sub.text = _region_base
	_show_title_card(String(r.get("name", region_id)))


## Arcade title card: a gold-trimmed slanted ribbon that sweeps in and out.
func _show_title_card(text: String) -> void:
	if _title_card:
		_title_card.queue_free()
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UI.slanted(Color(UI.PANEL, 0.94), UI.AMBER, 0.3, 4, 60, 10))
	card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.offset_top = 150
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UI.label(text.to_upper(), 50, UI.TEXT, true, 12)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.add_child(l)
	add_child(card)
	_title_card = card
	card.modulate.a = 0.0
	card.pivot_offset = Vector2(0, 0)
	var tw := card.create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(card, "offset_left", card.offset_left, 0.35).from(card.offset_left - 260).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(card, "offset_right", card.offset_right, 0.35).from(card.offset_right - 260).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.5)
	tw.tween_property(card, "modulate:a", 0.0, 0.5)
	tw.tween_callback(card.queue_free)


func refresh(profile) -> void:
	var rc := Campaign.relic_count(profile, _region_id)
	_region_sub.text = _region_base + ("  ·  Amber relics %d/%d" % rc if rc[1] > 0 else "")
	for ch in _quest_box.get_children():
		ch.queue_free()
	var ids: Array = profile.quests.active_ids()
	if ids.is_empty():
		_quest_box.add_child(UI.label("No active quests", 14, UI.MUTED))
	for qid in ids.slice(0, 3):
		var q := DataDB.quest(qid)
		var main: bool = q.get("kind", "side") == "main"
		_quest_box.add_child(UI.label(("★ " if main else "◆ ") + String(q.get("title", qid)).to_upper(), 16, UI.AMBER if main else UI.SKY, true, 4))
		for line in profile.quests.objective_lines(qid):
			_quest_box.add_child(UI.wrap(UI.label(("   ✓ " if line.done else "   • ") + String(line.text), 14, UI.GOOD if line.done else UI.TEXT)))
	for ch in _team_box.get_children():
		ch.queue_free()
	for inst in profile.team_instances():
		_team_box.add_child(_team_card(inst))


## Slanted plate with a portrait medallion overlapping its left end.
func _team_card(inst) -> Control:
	var sp: Dictionary = inst.species()
	var el_col := DataDB.element_color(sp.get("element", ""))
	var root := Control.new()
	root.custom_minimum_size = Vector2(212, 78)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override("panel", UI.slanted(Color(UI.PANEL, 0.92), el_col.lightened(0.15), 0.22, 6, 14, 6))
	plate.position = Vector2(40, 16)
	plate.custom_minimum_size = Vector2(168, 58)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(plate)
	var row := UI.hbox(0)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(row)
	var gap := Control.new()
	gap.custom_minimum_size.x = 34
	row.add_child(gap)
	var v := UI.vbox(2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	v.add_child(UI.label(inst.display_name(), 16, UI.TEXT, true, 4))
	var lr := UI.hbox(6)
	v.add_child(lr)
	lr.add_child(UI.label("Lv %d" % inst.level, 13, UI.AMBER, true, 3))
	var xpb := UI.bar(inst.xp, Stats.xp_to_next(inst.level), UI.SKY, 7)
	xpb.add_theme_stylebox_override("background", UI.box(UI.INK, UI.GOLD_DEEP, 4, 1, 0, 0))
	xpb.custom_minimum_size.x = 78
	xpb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lr.add_child(xpb)
	var medal := UI.medallion(inst.species_id, 76, true)
	medal.position = Vector2(0, 2)
	root.add_child(medal)
	return root


## `text` is "E  Action" or "Hold E  Action"; the key is drawn as a glyph
## (Xbox A or keyboard E) and "Hold" as a tag.
func show_prompt(text: String, progress: float = -1.0) -> void:
	_prompt.visible = text != ""
	_prompt_bar.visible = progress >= 0.0
	_prompt_bar.value = clampf(progress, 0.0, 1.0)
	if text == _prompt_text and _prompt_row.get_child_count() > 0:
		return
	_prompt_text = text
	for ch in _prompt_row.get_children():
		if ch != _prompt_label:
			ch.queue_free()
	var hold := text.begins_with("Hold E  ")
	var action := text.trim_prefix("Hold E  ").trim_prefix("E  ")
	if hold:
		_prompt_row.add_child(UI.label("HOLD", 15, UI.AMBER, true, 4))
	if UI.pad_prompts():
		_prompt_row.add_child(UI.pad_glyph("A", 28))
	elif not Game.using_touch:
		_prompt_row.add_child(UI.key_glyph("E", 28))
	if _prompt_label.get_parent():
		_prompt_row.move_child(_prompt_label, -1)
	else:
		_prompt_row.add_child(_prompt_label)
	_prompt_label.text = action
