extends CanvasLayer
## Battle HUD in the blue-and-gold arcade style: portrait plates, the
## attack-card hand with painted card art and an animated selection frame,
## banners, the reveal, controller/keyboard prompts, the log, the enemy-read
## panel and the results screen. Purely presentational: it emits signals and
## the battle scene decides what they mean.

const UI = preload("res://src/ui/ui_kit.gd")
const DataDB = preload("res://src/core/data_db.gd")
const Stats = preload("res://src/core/stats.gd")
const Portrait = preload("res://src/visual/portrait.gd")
const SafeArea = preload("res://src/ui/safe_area.gd")
const CARD_ART := preload("res://assets/shaders/ui/card_art.gdshader")
const CARD_FRAME := preload("res://assets/shaders/ui/card_frame.gdshader")
const WIPE := preload("res://assets/shaders/ui/wipe.gdshader")
const RAYS := preload("res://assets/shaders/ui/rays.gdshader")

const CARD_SIZE := Vector2(150, 216)
const ELEMENT_INDEX := {"none": 0, "flame": 1, "tide": 2, "nature": 3, "thunder": 4, "stone": 5, "frost": 6}
const CATEGORY_INDEX := {"power": 0, "speed": 1, "technique": 2, "guard": 3}

signal card_chosen(action_id: String)
signal run_requested
signal pause_requested  # touch: the on-screen menu button
signal result_action(action: String)  # "continue", "rematch", "retry", "retreat"

var full: Control  # whole screen: wipes, cut-ins, the results screen
var root: Control  # inside the safe area: plates, hand, panels
var plates := {}  # side -> {panel, name, element, level, hp_bar, ghost, hp_label, pips, statuses, team, portrait}
var hand: HBoxContainer
var hand_wrap: Control
var info_label: Label
var prompt_row: HBoxContainer
var banner_box: Control
var banner_title: Label
var banner_sub: Label
var log_box: VBoxContainer
var log_panel: PanelContainer
var reads_box: HBoxContainer
var reads_panel: PanelContainer
var _panels_tween: Tween
var round_label: Label
var round_pill: PanelContainer
var run_button: Button
var pause_button: Button  # touch only: phones have no Esc or Start
var reveal_box: HBoxContainer
var result_layer: Control
var _cards: Array = []
var _banner_tween: Tween
var _species := {"a": "", "b": ""}
var _bars: Array = []  # finisher letterbox
var _skip_label: Label


func _ready() -> void:
	layer = 5
	full = Control.new()
	full.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full.theme = UI.theme()
	add_child(full)
	root = Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full.add_child(root)
	SafeArea.fit(root)
	_build_plates()
	_build_center()
	_build_hand()
	_build_side_panels()
	_wipe_in()


## Diagonal blue/gold bands sweep off the screen as the battle opens.
func _wipe_in() -> void:
	var w := ColorRect.new()
	w.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	w.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = WIPE
	m.set_shader_parameter("color_a", UI.PANEL)
	m.set_shader_parameter("color_b", UI.AMBER)
	w.material = m
	full.add_child(w)
	var tw := w.create_tween()
	tw.tween_interval(0.15)
	tw.tween_method(func(v: float): m.set_shader_parameter("progress", v), 0.0, 1.0, 0.65).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(w.queue_free)


# ------------------------------------------------------------------ plates

func _build_plates() -> void:
	for side in ["a", "b"]:
		var left: bool = side == "a"
		var plate := Control.new()
		plate.custom_minimum_size = Vector2(450, 128)
		plate.size = plate.custom_minimum_size
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if left:
			plate.position = Vector2(14, 12)
		else:
			plate.anchor_left = 1.0
			plate.anchor_right = 1.0
			plate.offset_left = -464
			plate.offset_right = -14
			plate.offset_top = 12
			plate.offset_bottom = 140
		root.add_child(plate)
		# name/HP plate (behind the portrait)
		var body := PanelContainer.new()
		body.add_theme_stylebox_override("panel", UI.slanted(Color(UI.PANEL, 0.94), UI.LINE, -0.18 if left else 0.18, 10, 18, 8))
		body.position = Vector2(84, 10) if left else Vector2(0, 10)
		body.custom_minimum_size = Vector2(362, 0)
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.add_child(body)
		var v := UI.vbox(4)
		body.add_child(v)
		var top := UI.hbox(8)
		v.add_child(top)
		if left:
			top.add_child(_spacer_w(36))
		var name := UI.label("", 22, UI.TEXT, true, 6)
		top.add_child(name)
		var el_slot := HBoxContainer.new()
		top.add_child(el_slot)
		top.add_child(UI.spacer())
		var lvl := UI.label("Lv 1", 18, UI.AMBER, true, 5)
		top.add_child(lvl)
		if not left:
			top.add_child(_spacer_w(36))
		# HP bar with a trailing "ghost" bar for recent damage
		var hp_row := UI.hbox(8)
		v.add_child(hp_row)
		if left:
			hp_row.add_child(_spacer_w(36))
		var hp_stack := Control.new()
		hp_stack.custom_minimum_size = Vector2(0, 20)
		hp_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hp_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hp_row.add_child(hp_stack)
		var ghost := UI.bar(1, 1, Color("ff6a4a"), 20)
		ghost.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ghost.add_theme_stylebox_override("background", UI.box(UI.INK, UI.LINE, 6, 2, 0, 0))
		hp_stack.add_child(ghost)
		var hp_bar := UI.bar(1, 1, UI.GOOD, 20)
		hp_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hp_bar.add_theme_stylebox_override("background", StyleBoxEmpty.new())
		hp_stack.add_child(hp_bar)
		var hp_label := UI.label("0/0", 16, UI.TEXT, true, 5)
		hp_label.custom_minimum_size.x = 84
		hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hp_row.add_child(hp_label)
		if not left:
			hp_row.add_child(_spacer_w(36))
		var en_row := UI.hbox(5)
		v.add_child(en_row)
		if left:
			en_row.add_child(_spacer_w(36))
		en_row.add_child(UI.label("EN", 13, UI.AMBER, true))
		var pips := HBoxContainer.new()
		pips.add_theme_constant_override("separation", 3)
		en_row.add_child(pips)
		en_row.add_child(UI.spacer())
		var team := HBoxContainer.new()
		team.add_theme_constant_override("separation", 4)
		en_row.add_child(team)
		if not left:
			en_row.add_child(_spacer_w(36))
		var statuses := HFlowContainer.new()
		statuses.add_theme_constant_override("h_separation", 4)
		statuses.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(statuses)
		# round portrait medallion, clipped to its gold ring
		var medal := Panel.new()
		medal.custom_minimum_size = Vector2(124, 124)
		medal.size = medal.custom_minimum_size
		medal.position = Vector2(0, 2) if left else Vector2(326, 2)
		var shade := UI.disc_shadow(62, 6, 0.55)
		shade.size = medal.size
		shade.position = medal.position
		plate.add_child(shade)
		medal.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
		medal.mouse_filter = Control.MOUSE_FILTER_IGNORE
		medal.add_theme_stylebox_override("panel", UI.box(UI.PANEL_2, UI.LINE, 62, 0, 0, 0))
		plate.add_child(medal)
		var tex := TextureRect.new()
		tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.flip_h = left  # portraits face left; the player's faces the foe
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		medal.add_child(tex)
		var ring := Panel.new()
		ring.custom_minimum_size = medal.custom_minimum_size
		ring.size = medal.size
		ring.position = medal.position
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0), UI.AMBER, 62, 5, 0, 0))
		plate.add_child(ring)
		plates[side] = {"panel": plate, "name": name, "element": el_slot, "level": lvl, "hp_bar": hp_bar, "ghost": ghost,
			"hp_label": hp_label, "pips": pips, "statuses": statuses, "team": team, "shown_hp": -1, "portrait": tex, "medal": medal}


func _spacer_w(w: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.x = w
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func set_plate(side: String, c, team: Array, owner_label: String = "") -> void:
	var pl: Dictionary = plates[side]
	pl.name.text = c.display_name.to_upper()
	pl.level.text = "Lv %d" % c.level
	for ch in pl.element.get_children():
		ch.queue_free()
	pl.element.add_child(UI.element_chip(c.element, 12))
	if _species[side] != c.species_id:
		_species[side] = c.species_id
		pl.portrait.texture = Portrait.texture(c.species_id)
		var ec := DataDB.element_color(c.element)
		pl.medal.add_theme_stylebox_override("panel", UI.box(ec.darkened(0.45), UI.LINE, 62, 0, 0, 0))
	pl.hp_bar.max_value = c.max_hp
	pl.hp_bar.value = c.hp
	pl.ghost.max_value = c.max_hp
	pl.ghost.value = c.hp
	pl.shown_hp = c.hp
	_hp_text(side, c.hp, c.max_hp)
	set_energy(side, c.energy)
	set_statuses(side, c)
	for ch in pl.team.get_children():
		ch.queue_free()
	for member in team:
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(14, 14)
		var col: Color = UI.BAD.darkened(0.45) if member.is_fainted() else DataDB.element_color(member.element)
		dot.add_theme_stylebox_override("panel", UI.box(col, UI.LINE, 7, 2, 0, 0))
		dot.tooltip_text = "%s Lv %d" % [member.display_name, member.level]
		pl.team.add_child(dot)


func _hp_text(side: String, hp: int, max_hp: int) -> void:
	var pl: Dictionary = plates[side]
	pl.hp_label.text = "%d/%d" % [hp, max_hp]
	var frac := float(hp) / maxf(1.0, float(max_hp))
	pl.hp_bar.add_theme_stylebox_override("fill", UI.box(UI.hp_color(frac), UI.hp_color(frac).lightened(0.35), 6, 0, 0, 0))


func animate_hp(side: String, hp: int, max_hp: int) -> void:
	var pl: Dictionary = plates[side]
	var bar: ProgressBar = pl.hp_bar
	var ghost: ProgressBar = pl.ghost
	bar.max_value = max_hp
	ghost.max_value = max_hp
	var hurt := hp < int(bar.value)
	var tw := bar.create_tween()
	tw.tween_property(bar, "value", float(hp), 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var gt := ghost.create_tween()
	if hurt:
		gt.tween_interval(0.45)
	gt.tween_property(ghost, "value", float(hp), 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	pl.shown_hp = hp
	_hp_text(side, hp, max_hp)
	if hurt:
		var panel: Control = pl.panel
		var base_x: float = panel.position.x
		var sh := panel.create_tween()
		for i in 4:
			sh.tween_property(panel, "position:x", base_x + (7.0 if i % 2 == 0 else -7.0), 0.035)
		sh.tween_property(panel, "position:x", base_x, 0.04)
		var medal: Control = pl.medal
		medal.modulate = Color(2.2, 1.4, 1.4)
		medal.create_tween().tween_property(medal, "modulate", Color.WHITE, 0.35)


func set_energy(side: String, energy: int) -> void:
	var pips: HBoxContainer = plates[side].pips
	var max_e := int(DataDB.combat("energy_max", 10))
	if pips.get_child_count() != max_e:
		for ch in pips.get_children():
			ch.queue_free()
		for i in max_e:
			var r := Panel.new()
			r.custom_minimum_size = Vector2(15, 14)
			pips.add_child(r)
	for i in max_e:
		var r: Panel = pips.get_child(i)
		var on := i < energy
		var s := UI.box(UI.AMBER if on else UI.INK, UI.AMBER.lightened(0.45) if on else UI.GOLD_DEEP, 3, 1, 0, 0)
		s.skew = Vector2(-0.35, 0)
		r.add_theme_stylebox_override("panel", s)


func set_statuses(side: String, c) -> void:
	var box: HFlowContainer = plates[side].statuses
	for ch in box.get_children():
		ch.queue_free()
	for s in c.statuses:
		var def := DataDB.status_def(s.id)
		var buff: bool = def.get("kind", "debuff") == "buff"
		var chip := UI.chip("%s %d" % [def.get("name", s.id), int(s.turns)], UI.GOOD if buff else UI.BAD, 11)
		var turns := int(s.turns)
		chip.tooltip_text = "%s\n%d round%s left." % [DataDB.status_description(s.id), turns, "" if turns == 1 else "s"]
		chip.mouse_filter = Control.MOUSE_FILTER_STOP
		box.add_child(chip)


# ----------------------------------------------------------- center pieces

func _build_center() -> void:
	round_pill = PanelContainer.new()
	round_pill.add_theme_stylebox_override("panel", UI.slanted(Color(UI.INK, 0.85), UI.LINE, 0.3, 6, 18, 3))
	round_pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	round_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	round_pill.position.y = 18
	round_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(round_pill)
	round_label = UI.label("", 18, UI.AMBER, true)
	round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	round_pill.add_child(round_label)
	round_pill.visible = false

	reveal_box = UI.hbox(26)
	reveal_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	reveal_box.position.y = 150
	reveal_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	reveal_box.alignment = BoxContainer.ALIGNMENT_CENTER
	reveal_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(reveal_box)

	# full-width slanted ribbon that slides through the screen
	banner_box = Control.new()
	banner_box.set_anchors_preset(Control.PRESET_CENTER)
	banner_box.offset_left = -760
	banner_box.offset_right = 760
	banner_box.offset_top = 50
	banner_box.offset_bottom = 150
	banner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(banner_box)
	var ribbon := Panel.new()
	ribbon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rs := UI.slanted(Color(UI.PANEL, 0.92), UI.AMBER, -0.35, 0, 0, 0)
	rs.border_width_left = 0
	rs.border_width_right = 0
	rs.border_width_top = 4
	rs.border_width_bottom = 4
	ribbon.add_theme_stylebox_override("panel", rs)
	ribbon.name = "Ribbon"
	banner_box.add_child(ribbon)
	var bv := UI.vbox(0)
	bv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_box.add_child(bv)
	banner_title = UI.label("", 46, UI.TEXT, true, 12)
	banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(banner_title)
	banner_sub = UI.wrap(UI.bold("", 20, UI.TEXT))
	banner_sub.add_theme_constant_override("outline_size", 8)
	banner_sub.add_theme_color_override("font_outline_color", UI.INK)
	banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(banner_sub)
	banner_box.modulate.a = 0.0


## `compact` banners report what happened mid-exchange (relation, outcome,
## knock-outs). They use a narrower ribbon in the empty foreground under the
## dinosaurs so the hit itself stays visible; full banners (intro, results)
## sweep across the middle of the screen.
func banner(title: String, sub: String = "", color: Color = UI.TEXT, hold: float = 1.1, compact := false) -> void:
	var half := 500.0 if compact else 760.0
	banner_box.anchor_top = 1.0 if compact else 0.5
	banner_box.anchor_bottom = banner_box.anchor_top
	banner_box.offset_top = -196.0 if compact else 50.0
	banner_box.offset_bottom = -116.0 if compact else 150.0
	banner_box.offset_left = -half
	banner_box.offset_right = half
	banner_title.add_theme_font_size_override("font_size", 32 if compact else 46)
	banner_sub.add_theme_font_size_override("font_size", 16 if compact else 20)
	banner_title.text = title
	banner_title.add_theme_color_override("font_color", color)
	banner_sub.text = sub
	banner_sub.visible = sub != ""
	var ribbon: Panel = banner_box.get_node("Ribbon")
	var rs: StyleBoxFlat = ribbon.get_theme_stylebox("panel").duplicate()
	rs.border_color = color if color != UI.TEXT else UI.AMBER
	ribbon.add_theme_stylebox_override("panel", rs)
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	var w := root.size.x if root.size.x > 0 else 1280.0
	banner_box.modulate.a = 1.0
	var home := w * 0.5 - half
	banner_box.position.x = home - w
	_banner_tween = banner_box.create_tween()
	_banner_tween.tween_property(banner_box, "position:x", home, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_interval(hold)
	_banner_tween.tween_property(banner_box, "position:x", home + w * 0.6, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_banner_tween.parallel().tween_property(banner_box, "modulate:a", 0.0, 0.2)


## Anime cut-in for signature and ultimate moves: a slanted band of speed
## lines in the element's colours sweeps across with the attacker's portrait
## and the move name, then clears in under a second.
func cut_in(side: String, species_id: String, move_name: String, tier: String, element: String) -> void:
	var left := side == "a"
	var tier_col: Color = UI.TIER_COLORS.get(tier, UI.AMBER)
	var layer := Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full.add_child(layer)
	var band := Panel.new()
	band.anchor_right = 1.0
	band.anchor_top = 0.5
	band.anchor_bottom = 0.5
	band.offset_top = -120
	band.offset_bottom = 90
	band.offset_left = -200
	band.offset_right = 200
	band.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bs := UI.box(UI.INK, tier_col, 0, 0, 0, 0)
	bs.skew = Vector2(0.45 if left else -0.45, 0)
	bs.border_width_top = 6
	bs.border_width_bottom = 6
	band.add_theme_stylebox_override("panel", bs)
	layer.add_child(band)
	var lines := ColorRect.new()
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lm := ShaderMaterial.new()
	lm.shader = CARD_ART
	var ec := DataDB.element_color(element) if element != "none" else UI.AMBER
	lm.set_shader_parameter("element", ELEMENT_INDEX.get(element, 0))
	lm.set_shader_parameter("category", 1)
	lm.set_shader_parameter("color_a", ec.lightened(0.55))
	lm.set_shader_parameter("color_b", ec)
	lm.set_shader_parameter("accent", Color.WHITE)
	lm.set_shader_parameter("aspect", 2.2)
	lines.material = lm
	band.add_child(lines)
	var face := TextureRect.new()
	face.texture = Portrait.texture(species_id)
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	face.flip_h = left
	face.size = Vector2(420, 420)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(face)  # clipped to the band
	var trim := Panel.new()
	trim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	trim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ts := UI.box(Color(0, 0, 0, 0), tier_col, 0, 0, 0, 0)
	ts.border_width_top = 6
	ts.border_width_bottom = 6
	ts.skew = bs.skew
	trim.add_theme_stylebox_override("panel", ts)
	band.add_child(trim)
	var title := UI.label(move_name.to_upper(), 54, Color.WHITE, true, 14)
	title.add_theme_color_override("font_outline_color", tier_col.darkened(0.6))
	var sub := UI.label("%s MOVE" % tier.to_upper(), 22, tier_col, true, 8)
	var tv := UI.vbox(0)
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(sub)
	tv.add_child(title)
	layer.add_child(tv)
	var w := full.size.x if full.size.x > 0 else 1280.0
	var h := full.size.y if full.size.y > 0 else 720.0
	# face is positioned inside the band (which starts 200 px off-screen)
	var face_x := 300.0 if left else w - 120.0
	face.position = Vector2(face_x + (-500 if left else 500), -60)
	tv.position = Vector2(w * (0.42 if left else 0.08) + (300 if left else -300), h * 0.5 - 70)
	layer.modulate.a = 0.0
	var tw := layer.create_tween()
	tw.tween_property(layer, "modulate:a", 1.0, 0.08)
	tw.parallel().tween_property(face, "position:x", face_x, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(tv, "position:x", tv.position.x + (-300 if left else 300), 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(face, "position:x", face_x + (24 if left else -24), 0.5)
	tw.parallel().tween_property(tv, "position:x", tv.position.x + (-320 if left else 320), 0.5)
	tw.tween_property(layer, "modulate:a", 0.0, 0.14)
	tw.tween_callback(layer.queue_free)


func set_round(n: int) -> void:
	round_label.text = "ROUND %d" % n if n > 0 else ""
	round_pill.visible = n > 0
	if n > 0:
		round_pill.pivot_offset = round_pill.size * 0.5
		round_pill.scale = Vector2(1.3, 1.3)
		round_pill.create_tween().tween_property(round_pill, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Shows both chosen cards face-up, flipping in on either side of a VS badge.
func show_reveal(a_action: String, b_action: String, a_name: String, b_name: String) -> void:
	clear_reveal()
	var i := 0
	for pair in [[a_action, a_name, "a"], [b_action, b_name, "b"]]:
		var v := UI.vbox(4)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var who := UI.label(String(pair[1]).to_upper(), 14, UI.AMBER, true, 5)
		who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(who)
		var card := _mini_card(pair[0], pair[2])
		v.add_child(card)
		reveal_box.add_child(v)
		card.pivot_offset = Vector2(100, 60)
		card.scale = Vector2(0.0, 1.0)
		var tw := card.create_tween()
		tw.tween_interval(0.08 * i)
		tw.tween_property(card, "scale", Vector2(1.1, 1.1), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(card, "scale", Vector2.ONE, 0.08)
		i += 1
	var vs := UI.label("VS", 40, UI.AMBER, true, 10)
	vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reveal_box.add_child(vs)
	reveal_box.move_child(vs, 1)
	vs.pivot_offset = Vector2(30, 25)
	vs.scale = Vector2(2.2, 2.2)
	vs.create_tween().tween_property(vs, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func clear_reveal() -> void:
	for ch in reveal_box.get_children():
		reveal_box.remove_child(ch)
		ch.queue_free()


func _mini_card(action_id: String, side: String) -> PanelContainer:
	var move := DataDB.get_move(action_id)
	var cat: String = "guard" if action_id == "brace" else move.get("category", "power")
	var col: Color = UI.CATEGORY_COLORS.get(cat, UI.MUTED)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.shadowed(UI.box(UI.PANEL, col, 12, 4, 6, 6)))
	p.custom_minimum_size = Vector2(200, 0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UI.vbox(3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(v)
	v.add_child(_category_band(cat, ""))
	var element: String = "none" if action_id == "brace" else move.get("element", "none")
	v.add_child(_art(element, cat, action_id, _species.get(side, ""), Vector2(188, 70), side == "b"))
	var n := UI.wrap(UI.bold(move.get("name", action_id), 18))
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(n)
	return p


# --------------------------------------------------------------------- hand

func _build_hand() -> void:
	hand_wrap = UI.vbox(8)
	hand_wrap.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hand_wrap.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hand_wrap.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hand_wrap.offset_bottom = -10
	hand_wrap.alignment = BoxContainer.ALIGNMENT_END
	hand_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hand_wrap)
	var info_panel := PanelContainer.new()
	info_panel.add_theme_stylebox_override("panel", UI.slanted(Color(UI.PANEL, 0.9), UI.LINE, -0.12, 8, 24, 6))
	info_panel.custom_minimum_size = Vector2(700, 0)
	info_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hand_wrap.add_child(info_panel)
	info_label = UI.wrap(UI.bold("", 16, UI.TEXT))
	info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info_panel.add_child(info_label)
	hand = UI.hbox(8)
	hand.alignment = BoxContainer.ALIGNMENT_CENTER
	hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hand_wrap.add_child(hand)
	hand_wrap.visible = false
	prompt_row = UI.hbox(18)
	prompt_row.anchor_left = 1.0
	prompt_row.anchor_right = 1.0
	prompt_row.anchor_top = 1.0
	prompt_row.anchor_bottom = 1.0
	prompt_row.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	prompt_row.offset_right = -18
	prompt_row.offset_top = -CARD_SIZE.y - 66
	prompt_row.offset_bottom = -CARD_SIZE.y - 36
	prompt_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(prompt_row)
	prompt_row.visible = false


func _refresh_prompts(wild: bool) -> void:
	for ch in prompt_row.get_children():
		ch.queue_free()
	if Game.using_touch and not UI.pad_prompts():
		prompt_row.add_child(UI.bold("Tap a card to play it", 18, UI.TEXT))
	elif UI.pad_prompts():
		prompt_row.add_child(UI.prompt("D-pad", "", "Select", 24))
		prompt_row.add_child(UI.prompt("A", "", "Play", 24))
		if wild:
			prompt_row.add_child(UI.prompt("X", "", "Run", 24))
	else:
		prompt_row.add_child(UI.prompt("", "1-%d" % _cards.size(), "Play", 24))
		if wild:
			prompt_row.add_child(UI.prompt("", "R", "Run", 24))


func show_hand(options: Array, wild: bool) -> void:
	for ch in hand.get_children():
		ch.queue_free()
	_cards.clear()
	var first_usable: Button = null
	var pad := UI.pad_prompts()
	for i in options.size():
		var slot := Control.new()
		slot.custom_minimum_size = CARD_SIZE + Vector2(0, 18)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var b := _card(options[i], i + 1, pad)
		slot.add_child(b)
		b.position = Vector2(0, 18)
		hand.add_child(slot)
		_cards.append(b)
		if first_usable == null and not b.disabled:
			first_usable = b
		# deal the cards in from below, one after another
		b.modulate.a = 0.0
		var tw := b.create_tween()
		tw.tween_interval(0.035 * i)
		tw.tween_property(b, "modulate:a", 1.0 if not b.disabled else 0.62, 0.12)
		tw.parallel().tween_property(b, "position:y", 18.0, 0.18).from(70.0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for i in _cards.size():
		var b: Button = _cards[i]
		b.focus_neighbor_left = _cards[(i - 1 + _cards.size()) % _cards.size()].get_path()
		b.focus_neighbor_right = _cards[(i + 1) % _cards.size()].get_path()
	hand_wrap.visible = true
	show_side_panels(true)
	run_button.visible = wild
	_refresh_prompts(wild)
	prompt_row.visible = true
	info_label.text = "Choose an attack card. Brace blocks most damage, but Guard Break moves smash through it."
	if first_usable:
		first_usable.grab_focus.call_deferred()


func hide_hand() -> void:
	hand_wrap.visible = false
	show_side_panels(false)
	run_button.visible = false
	prompt_row.visible = false
	for b in _cards:
		b.disabled = true


func card_count() -> int:
	return _cards.size()


func press_card(index: int) -> void:
	if index >= 0 and index < _cards.size():
		var b: Button = _cards[index]
		if not b.disabled and hand_wrap.visible:
			b.emit_signal("pressed")


## Coloured category strip across the top of a card.
func _category_band(cat: String, hotkey: String) -> PanelContainer:
	var col: Color = UI.CATEGORY_COLORS.get(cat, UI.MUTED)
	var band := PanelContainer.new()
	var s := UI.box(col.darkened(0.1), col.lightened(0.3), 6, 1, 8, 1)
	band.add_theme_stylebox_override("panel", s)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := UI.hbox(4)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(h)
	if hotkey != "":
		h.add_child(UI.label(hotkey, 13, UI.INK, true))
	h.add_child(UI.spacer())
	var l := UI.label(UI.CATEGORY_NAMES.get(cat, cat), 13, Color.WHITE, true, 4)
	h.add_child(l)
	return band


## Card illustration: painted elemental motif plus the attacker's portrait.
func _art(element: String, cat: String, move_id: String, species_id: String, size: Vector2, flip: bool) -> Control:
	var frame := Panel.new()
	frame.custom_minimum_size = size
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", UI.box(UI.INK, UI.LINE, 8, 0, 0, 0))
	var art := ColorRect.new()
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = CARD_ART
	var ec := DataDB.element_color(element) if element != "none" else Color("8fa8cc")
	m.set_shader_parameter("element", ELEMENT_INDEX.get(element, 0))
	m.set_shader_parameter("category", CATEGORY_INDEX.get(cat, 0))
	m.set_shader_parameter("color_a", ec.lightened(0.45))
	m.set_shader_parameter("color_b", ec.darkened(0.15))
	m.set_shader_parameter("accent", UI.CATEGORY_COLORS.get(cat, UI.AMBER).lightened(0.2))
	m.set_shader_parameter("seed", float(hash(move_id) % 1000) / 1000.0)
	m.set_shader_parameter("aspect", size.x / size.y)
	art.material = m
	frame.add_child(art)
	if species_id != "":
		var t := TextureRect.new()
		t.texture = Portrait.texture(species_id)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
		t.flip_h = not flip
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ps := size.y * 1.2
		t.size = Vector2(ps, ps)
		t.position = Vector2(size.x - ps * 0.82, size.y - ps * 0.86) if not flip else Vector2(-ps * 0.18, size.y - ps * 0.86)
		frame.add_child(t)
	var rim := Panel.new()
	rim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rim.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0), Color(UI.LINE, 0.9), 8, 2, 0, 0))
	frame.add_child(rim)
	return frame


func _card(opt: Dictionary, hotkey: int, pad: bool) -> Button:
	var id: String = opt.id
	var move: Dictionary = opt.move
	var cat: String = "guard" if id == "brace" else move.get("category", "power")
	var col: Color = UI.CATEGORY_COLORS.get(cat, UI.MUTED)
	var tier: String = move.get("tier", "standard")
	var tier_col: Color = UI.TIER_COLORS.get(tier, UI.LINE)
	var b := Button.new()
	b.custom_minimum_size = CARD_SIZE
	b.size = CARD_SIZE
	b.focus_mode = Control.FOCUS_ALL
	b.disabled = not opt.usable
	var border := col if tier == "standard" else tier_col
	var face := UI.PANEL if tier == "standard" else UI.PANEL.lerp(tier_col, 0.18)
	b.add_theme_stylebox_override("normal", UI.shadowed(UI.box(face, border, 12, 3, 6, 6), 5))
	b.add_theme_stylebox_override("hover", UI.shadowed(UI.box(face.lightened(0.08), Color.WHITE, 12, 3, 6, 6), 8))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("pressed", UI.box(col.darkened(0.3), Color.WHITE, 12, 3, 6, 6))
	b.add_theme_stylebox_override("disabled", UI.box(UI.INK, UI.LINE.darkened(0.5), 12, 3, 6, 6))
	var v := UI.vbox(3)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 7
	v.offset_right = -7
	v.offset_top = 7
	v.offset_bottom = -6
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	v.add_child(_category_band(cat, "" if pad else str(hotkey)))
	var element: String = opt.element
	var art := _art(element, cat, id, _species.a, Vector2(CARD_SIZE.x - 14, 64), false)
	v.add_child(art)
	var chips := UI.vbox(2)
	chips.position = Vector2(4, 4)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chips.add_child(UI.element_chip(element, 9))
	if tier != "standard":
		chips.add_child(UI.chip(tier, tier_col, 9))
	art.add_child(chips)
	var name := UI.wrap(UI.bold(move.get("name", id), 16))
	name.custom_minimum_size.y = 36
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	v.add_child(name)
	var power := int(move.get("power", 0))
	var line := ""
	if id == "brace":
		line = "Blocks 60%%  +%d EN" % int(DataDB.combat("brace_energy", 2))
	elif power > 0:
		line = "PWR %d" % power
		if int(opt.estimate) > 0:
			line += "  ≈%d dmg" % int(opt.estimate)
	else:
		line = _effect_summary(move)
	var pl := UI.wrap(UI.bold(line, 13, UI.TEXT))
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(pl)
	var props: Array = []
	var flags: Dictionary = move.get("flags", {})
	if flags.get("guard_break", false):
		props.append("Guard Break")
	if flags.get("first_strike", false):
		props.append("First Strike")
	if int(flags.get("hits", 1)) > 1:
		props.append("%d hits" % int(flags.hits))
	if float(flags.get("crit_bonus", 0.0)) > 0.0:
		props.append("High crit")
	if power > 0 and move.get("effects", []).size() > 0:
		props.append(_effect_summary(move))
	if props.size() > 0:
		var pr := UI.wrap(UI.label(" · ".join(props), 11, UI.AMBER))
		pr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pr.max_lines_visible = 2
		v.add_child(pr)
	v.add_child(UI.spacer(false))
	var foot := UI.hbox(4)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(foot)
	if not opt.usable:
		# The reason replaces the footer so the card never overflows.
		var reason := UI.wrap(UI.bold(String(opt.reason), 12, UI.BAD))
		reason.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot.add_child(reason)
	else:
		var cost := int(move.get("cost", 0))
		foot.add_child(UI.bold("⚡%d" % cost if cost > 0 else "FREE", 13, UI.AMBER if cost > 0 else UI.MUTED))
		foot.add_child(UI.spacer())
		var cd := int(move.get("cooldown", 0))
		if cd > 0:
			foot.add_child(UI.label("CD %d" % cd, 12, UI.MUTED))
	# animated gold frame, shown while the card is selected
	var frame := ColorRect.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = -4
	frame.offset_top = -4
	frame.offset_right = 4
	frame.offset_bottom = 4
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fm := ShaderMaterial.new()
	fm.shader = CARD_FRAME
	fm.set_shader_parameter("rect_size", CARD_SIZE + Vector2(8, 8))
	fm.set_shader_parameter("frame_color", UI.AMBER if tier == "standard" else tier_col.lightened(0.2))
	frame.material = fm
	frame.visible = false
	b.add_child(frame)
	var desc: String = move.get("description", "")
	var hover_text := "%s (%s) — %s  %s" % [move.get("name", id), UI.CATEGORY_NAMES.get(cat, cat), UI.CATEGORY_BEATS.get(cat, ""), desc]
	var lift := func(up: bool):
		frame.visible = up and not b.disabled
		var tw := b.create_tween()
		tw.tween_property(b, "position:y", 0.0 if up else 18.0, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		b.z_index = 1 if up else 0
	b.mouse_entered.connect(func():
		info_label.text = hover_text
		if not b.has_focus():
			b.grab_focus())
	b.focus_entered.connect(func():
		info_label.text = hover_text
		Audio.sfx("ui_hover", -10.0)
		lift.call(true))
	b.focus_exited.connect(func(): lift.call(false))
	b.pressed.connect(func():
		if hand_wrap.visible:
			Audio.sfx("card_flip")
			card_chosen.emit(id))
	return b


static func _effect_summary(move: Dictionary) -> String:
	var bits: Array = []
	for e in move.get("effects", []):
		match String(e.get("type", "")):
			"status":
				var sd := DataDB.status_def(e.get("status", ""))
				var pct := int(round(float(e.get("chance", 1.0)) * 100.0))
				var who := "Self" if e.get("target", "foe") == "self" else "Foe"
				bits.append("%s: %s%s" % [who, sd.get("name", e.status), "" if pct >= 100 else " %d%%" % pct])
			"heal":
				bits.append("Heal %d%%" % int(round(float(e.pct) * 100)))
			"drain":
				bits.append("Drain %d%%" % int(round(float(e.pct) * 100)))
			"recoil":
				bits.append("Recoil %d%%" % int(round(float(e.pct) * 100)))
			"energy":
				var amt := int(e.get("amount", 0))
				bits.append("%s %+d Energy" % ["Self" if e.get("target", "foe") == "self" else "Foe", amt])
	return ", ".join(bits)


# -------------------------------------------------------------- side panels

func _build_side_panels() -> void:
	# Battle log (right, middle)
	var lp := PanelContainer.new()
	lp.add_theme_stylebox_override("panel", UI.box(Color(UI.PANEL, 0.78), Color(UI.LINE, 0.7), 10, 2, 10, 8))
	lp.anchor_left = 1.0
	lp.anchor_right = 1.0
	lp.offset_left = -330
	lp.offset_right = -16
	lp.offset_top = 182
	lp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(lp)
	lp.visible = false
	log_panel = lp
	log_box = UI.vbox(2)
	log_box.custom_minimum_size = Vector2(290, 0)
	# Both side panels only show while a card is being chosen: during
	# playback the banner already says what the newest log line says, and
	# the dinosaurs get the whole arena.
	lp.add_child(log_box)
	# Opponent reads (left, middle): what the foe revealed recently.
	var rp := PanelContainer.new()
	rp.add_theme_stylebox_override("panel", UI.box(Color(UI.PANEL, 0.78), Color(UI.LINE, 0.7), 10, 2, 10, 8))
	rp.position = Vector2(16, 182)
	rp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(rp)
	rp.visible = false
	reads_panel = rp
	var rv := UI.vbox(4)
	rp.add_child(rv)
	rv.add_child(UI.label("FOE'S RECENT PICKS", 12, UI.AMBER, true))
	reads_box = UI.hbox(4)
	rv.add_child(reads_box)
	reads_box.add_child(UI.label("none yet", 13, UI.MUTED))
	rv.add_child(UI.label("Power ▶ Technique ▶ Speed ▶ Power", 12, UI.MUTED))
	run_button = UI.button("RUN", func(): run_requested.emit(), 110)
	run_button.anchor_left = 1.0
	run_button.anchor_right = 1.0
	run_button.anchor_top = 1.0
	run_button.anchor_bottom = 1.0
	run_button.offset_left = -136
	run_button.offset_right = -18
	run_button.offset_top = -CARD_SIZE.y - 118
	run_button.offset_bottom = -CARD_SIZE.y - 76
	run_button.add_theme_font_override("font", UI.display_font())
	run_button.visible = false
	root.add_child(run_button)
	pause_button = UI.button("MENU", func(): pause_requested.emit(), 120)
	pause_button.custom_minimum_size.y = 72
	pause_button.anchor_left = 0.5
	pause_button.anchor_right = 0.5
	pause_button.offset_left = 120
	pause_button.offset_right = 240
	pause_button.offset_top = 10
	pause_button.focus_mode = Control.FOCUS_NONE
	pause_button.add_theme_font_override("font", UI.display_font())
	root.add_child(pause_button)
	var sync := func(): pause_button.visible = Game.using_touch and result_layer == null
	UI.follow_device(pause_button, sync)
	sync.call()


func add_log(text: String) -> void:
	if text == "":
		return
	var l := UI.wrap(UI.label(text, 13, UI.TEXT))
	log_box.add_child(l)
	while log_box.get_child_count() > 5:
		var old := log_box.get_child(0)
		log_box.remove_child(old)
		old.queue_free()


## Fades the log and the foe's-picks panel in for card selection and out
## for playback.
func show_side_panels(on: bool) -> void:
	if _panels_tween:
		_panels_tween.kill()
	var panels: Array = [reads_panel]
	if log_box.get_child_count() > 0:
		panels.append(log_panel)
	if not on:
		for p in [reads_panel, log_panel]:
			p.visible = false
		return
	_panels_tween = create_tween().set_parallel()
	for p in panels:
		p.visible = true
		p.modulate.a = 0.0
		_panels_tween.tween_property(p, "modulate:a", 1.0, 0.2)


func set_reads(categories: Array) -> void:
	for ch in reads_box.get_children():
		ch.queue_free()
	if categories.is_empty():
		reads_box.add_child(UI.label("none yet", 13, UI.MUTED))
		return
	for c in categories.slice(maxi(0, categories.size() - 5)):
		reads_box.add_child(UI.chip(UI.CATEGORY_NAMES.get(c, c), UI.CATEGORY_COLORS.get(c, UI.MUTED), 10))


# --------------------------------------------------------------- finisher

## Cinema bars for the knockout finisher, with a small skip hint.
func letterbox(on: bool, hint: String = "") -> void:
	if _bars.is_empty():
		for top in [true, false]:
			var bar := ColorRect.new()
			bar.color = Color(0, 0, 0, 0.92)
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar.anchor_right = 1.0
			if top:
				bar.anchor_bottom = 0.0
			else:
				bar.anchor_top = 1.0
				bar.anchor_bottom = 1.0
			full.add_child(bar)
			_bars.append(bar)
		_skip_label = UI.label("", 14, UI.MUTED, true, 4)
		_skip_label.anchor_left = 1.0
		_skip_label.anchor_right = 1.0
		_skip_label.anchor_top = 1.0
		_skip_label.anchor_bottom = 1.0
		_skip_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_skip_label.offset_top = -38
		_skip_label.offset_right = -24 - SafeArea.insets(get_viewport()).right
		_skip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		full.add_child(_skip_label)
	if hint != "":
		_skip_label.text = hint
	var h := 64.0 if on else 0.0
	var tw := create_tween().set_parallel()
	tw.tween_property(_bars[0], "offset_bottom", h, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_bars[1], "offset_top", -h, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_skip_label, "modulate:a", 1.0 if on else 0.0, 0.2)
	# The plates and hand step back while the bars are in.
	tw.tween_property(root, "modulate:a", 0.0 if on else 1.0, 0.2)


## Full-screen white pop on a finishing impact.
func flash(strength: float = 0.6) -> void:
	var f := ColorRect.new()
	f.color = Color(1, 1, 1, strength)
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	f.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	full.add_child(f)
	var tw := f.create_tween()
	tw.tween_property(f, "color:a", 0.0, 0.25).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_callback(f.queue_free)


## Big slanted title stamped over the fallen dinosaur.
func finish_stamp(text: String, color: Color) -> void:
	var l := UI.label(text, 96, color.lightened(0.25), true, 18)
	l.add_theme_color_override("font_outline_color", UI.INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	l.offset_top = -200  # upper third, clear of the fallen dinosaur
	l.offset_bottom = -200
	full.add_child(l)
	l.pivot_offset = (full.size if full.size.x > 0 else Vector2(1280, 720)) * 0.5
	l.rotation = -0.08
	l.scale = Vector2.ONE * 1.8
	l.modulate.a = 0.0
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 1.0, 0.08)
	tw.tween_interval(0.55)
	tw.tween_property(l, "modulate:a", 0.0, 0.25)
	tw.tween_callback(l.queue_free)


# ------------------------------------------------------------------ results

func show_results(title: String, color: Color, lines: Array, buttons: Array) -> void:
	hide_hand()
	clear_reveal()
	if result_layer:
		result_layer.queue_free()
	pause_button.visible = false
	result_layer = Control.new()
	result_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	full.add_child(result_layer)
	result_layer.add_child(UI.backdrop(0.5))
	# sunburst behind the player's dinosaur
	var rays := ColorRect.new()
	rays.set_anchors_preset(Control.PRESET_CENTER)
	rays.offset_left = -900
	rays.offset_right = 100
	rays.offset_top = -500
	rays.offset_bottom = 500
	rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rm := ShaderMaterial.new()
	rm.shader = RAYS
	rm.set_shader_parameter("color_a", Color(color.lightened(0.2), 0.5))
	rm.set_shader_parameter("color_b", Color(UI.PANEL, 0.0))
	rays.material = rm
	result_layer.add_child(rays)
	var row := UI.hbox(10)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result_layer.add_child(row)
	if _species.a != "":
		var hero := Panel.new()
		hero.custom_minimum_size = Vector2(340, 340)
		hero.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
		hero.add_theme_stylebox_override("panel", UI.box(color.darkened(0.55), UI.LINE, 170, 0, 0, 0))
		hero.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hero.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tex := TextureRect.new()
		tex.texture = Portrait.texture(_species.a)
		tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.flip_h = true
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hero.add_child(tex)
		var ring := Panel.new()
		ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0), UI.AMBER, 170, 8, 0, 0))
		hero.add_child(ring)
		row.add_child(hero)
		hero.pivot_offset = Vector2(170, 170)
		hero.scale = Vector2(0.6, 0.6)
		hero.create_tween().tween_property(hero, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.shadowed(UI.box(Color(UI.PANEL, 0.96), color, 18, 4, 26, 22), 10))
	p.custom_minimum_size = Vector2(580, 0)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(p)
	var v := UI.vbox(10)
	p.add_child(v)
	var t := UI.label(title, 56, color, true, 12)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	t.pivot_offset = Vector2(260, 34)
	t.scale = Vector2(1.6, 1.6)
	t.create_tween().tween_property(t, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for line in lines:
		if line is Control:
			v.add_child(line)
		else:
			var l := UI.wrap(UI.label(String(line), 18))
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(l)
	var brow := UI.hbox(12)
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(brow)
	var first: Button = null
	for b in buttons:
		var btn := UI.button(b[0], func(): result_action.emit(b[1]), 170)
		if first == null:
			UI.primary(btn)
			first = btn
		brow.add_child(btn)
	if UI.pad_prompts():
		var pr := UI.prompt("A", "", "Confirm", 22)
		pr.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_child(pr)
	UI.fade_in(result_layer, 0.25)
	if first:
		first.grab_focus.call_deferred()


func hide_results() -> void:
	if result_layer:
		result_layer.queue_free()
		result_layer = null
	pause_button.visible = Game.using_touch
