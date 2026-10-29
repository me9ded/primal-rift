extends RefCounted
## The game's UI design system: palette, fonts, theme and small widget
## builders. Every screen builds its controls through these helpers so the
## blue-and-gold arcade look stays consistent.

const DataDB = preload("res://src/core/data_db.gd")
const Portrait = preload("res://src/visual/portrait.gd")

const INK := Color("06102b")
const PANEL := Color("0c2763")
const PANEL_2 := Color("1743a6")
const LINE := Color("d9a82a")  # gold trim
const TEXT := Color("ffffff")
const MUTED := Color("a9c3f5")
const AMBER := Color("ffc93a")  # gold
const GOLD_DEEP := Color("9a6a0c")
const SKY := Color("3cc4ff")
const RIFT := Color("b45cff")
const GOOD := Color("5ee08a")
const BAD := Color("ff5a5a")

const CATEGORY_COLORS := {
	"power": Color("ff5a3c"), "speed": Color("2fd0ff"), "technique": Color("c070ff"), "guard": Color("8fa8cc"),
}
const CATEGORY_NAMES := {"power": "POWER", "speed": "SPEED", "technique": "TECHNIQUE", "guard": "BRACE"}
const CATEGORY_BEATS := {"power": "Beats Technique", "speed": "Beats Power", "technique": "Beats Speed", "guard": "Halves damage, +2 Energy"}
const TIER_COLORS := {"standard": Color("6d86c4"), "ability": SKY, "signature": AMBER, "ultimate": RIFT}
## Xbox face-button colours for on-screen prompts.
const PAD_COLORS := {"A": Color("3fb54a"), "B": Color("e8443a"), "X": Color("2f7cf6"), "Y": Color("f2c21b")}

static var _theme: Theme
static var _display: Font
static var _body: Font
static var _body_bold: Font


static func display_font() -> Font:
	if _display == null:
		_display = _load_font("res://assets/fonts/Bungee-Regular.ttf", -1)
	return _display


static func body_font() -> Font:
	if _body == null:
		_body = _load_font("res://assets/fonts/Nunito.ttf", 600)
	return _body


static func bold_font() -> Font:
	if _body_bold == null:
		_body_bold = _load_font("res://assets/fonts/Nunito.ttf", 850)
	return _body_bold


static func _load_font(path: String, weight: int) -> Font:
	var base: Font = load(path) if ResourceLoader.exists(path) else null
	if base == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["Avenir Next", "Helvetica Neue", "Arial"])
		return sf
	if weight < 0:
		return base
	var fv := FontVariation.new()
	fv.base_font = base
	fv.variation_opentype = {"weight": weight}
	return fv


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = body_font()
	t.default_font_size = 18
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", INK)

	t.set_stylebox("panel", "PanelContainer", shadowed(box(PANEL, LINE, 14, 2)))
	t.set_stylebox("panel", "Panel", box(PANEL, LINE, 14, 2))

	t.set_stylebox("normal", "Button", shadowed(box(PANEL_2, LINE, 10, 2, 14, 8), 3))
	t.set_stylebox("hover", "Button", shadowed(box(PANEL_2.lightened(0.12), AMBER.lightened(0.3), 10, 3, 14, 8), 3))
	t.set_stylebox("pressed", "Button", box(AMBER, AMBER.lightened(0.4), 10, 3, 14, 8))
	t.set_stylebox("disabled", "Button", box(PANEL.darkened(0.25), LINE.darkened(0.5), 10, 2, 14, 8))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), AMBER.lightened(0.3), 10, 3, 14, 8))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", INK)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", MUTED.darkened(0.3))
	t.set_font("font", "Button", bold_font())
	t.set_font_size("font_size", "Button", 18)

	var bar_bg := box(INK, LINE, 6, 1, 0, 0)
	var bar_fg := box(GOOD, Color(0, 0, 0, 0), 6, 0, 0, 0)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fg)
	t.set_color("font_color", "ProgressBar", TEXT)

	t.set_stylebox("slider", "HSlider", box(INK, LINE, 4, 1, 0, 3))
	t.set_stylebox("grabber_area", "HSlider", box(AMBER.darkened(0.15), Color(0, 0, 0, 0), 4, 0, 0, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(AMBER, Color(0, 0, 0, 0), 4, 0, 0, 3))

	t.set_stylebox("panel", "TooltipPanel", box(INK, AMBER, 8, 1, 10, 6))
	t.set_color("font_color", "TooltipLabel", TEXT)

	t.set_stylebox("normal", "LineEdit", box(INK, LINE, 8, 2, 10, 6))
	t.set_stylebox("panel", "ItemList", box(INK, LINE, 8, 1, 6, 6))
	t.set_stylebox("normal", "OptionButton", box(PANEL_2, LINE, 10, 2, 14, 8))
	t.set_stylebox("hover", "OptionButton", box(PANEL_2.lightened(0.08), AMBER, 10, 2, 14, 8))
	t.set_stylebox("focus", "OptionButton", box(Color(0, 0, 0, 0), AMBER, 10, 3, 14, 8))
	t.set_stylebox("panel", "PopupMenu", box(INK, LINE, 8, 2, 8, 8))
	_theme = t
	return t


static func box(bg: Color, border: Color, radius: int = 12, border_w: int = 2, pad_x: int = 16, pad_y: int = 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	s.anti_aliasing = true
	return s


static func shadowed(s: StyleBoxFlat, size: int = 6) -> StyleBoxFlat:
	s.shadow_color = Color(INK, 0.5)
	s.shadow_size = size
	s.shadow_offset = Vector2(0, size * 0.6)
	return s


## Slanted arcade plate (banners, name plates).
static func slanted(bg: Color, border: Color, skew: float = 0.25, radius: int = 6, pad_x: int = 22, pad_y: int = 8) -> StyleBoxFlat:
	var s := shadowed(box(bg, border, radius, 3, pad_x, pad_y))
	s.skew = Vector2(skew, 0)
	return s


# ----------------------------------------------------------------- prompts

## True when on-screen prompts should show Xbox controller buttons.
static func pad_prompts() -> bool:
	var game = Engine.get_main_loop().root.get_node_or_null("Game")
	var mode := int(game.setting("button_prompts")) if game else 0
	if mode == 1:
		return true
	if mode == 2:
		return false
	return game.using_pad if game else Input.get_connected_joypads().size() > 0


## A round Xbox face button (A, B, X, Y) or a pill (LB, RB, D-pad, Menu).
static func pad_glyph(button: String, size: int = 30) -> PanelContainer:
	var p := PanelContainer.new()
	var col: Color = PAD_COLORS.get(button, Color("3a4258"))
	var round_btn := PAD_COLORS.has(button)
	var s := box(col.darkened(0.15), col.lightened(0.35), size / 2 if round_btn else 8, 2, 0, 0)
	s.shadow_color = Color(INK, 0.6)
	s.shadow_size = 2
	s.shadow_offset = Vector2(0, 2)
	p.add_theme_stylebox_override("panel", s)
	p.custom_minimum_size = Vector2(size if round_btn else size * 1.5, size)
	var l := label(button, int(size * 0.55), Color.WHITE, true)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(l)
	return p


## A keyboard key cap.
static func key_glyph(key: String, size: int = 30) -> PanelContainer:
	var p := PanelContainer.new()
	var s := box(Color("e9eefc"), Color("8fa3d6"), 6, 2, 6, 0)
	s.border_width_bottom = 4
	p.add_theme_stylebox_override("panel", s)
	p.custom_minimum_size = Vector2(size, size)
	var l := label(key, int(size * 0.5), INK, true)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(l)
	return p


## "[glyph] text" prompt that follows the prompt setting.
## The glyph swaps itself when the player switches device.
static func prompt(pad_button: String, key: String, text: String, size: int = 28) -> HBoxContainer:
	var h := hbox(6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(pad_glyph(pad_button, size) if pad_prompts() else key_glyph(key, size))
	if pad_button != "" and key != "":
		follow_device(h, func():
			var old := h.get_child(0)
			var g := pad_glyph(pad_button, size) if pad_prompts() else key_glyph(key, size)
			h.add_child(g)
			h.move_child(g, 0)
			old.queue_free())
	var l := bold(text, int(size * 0.62), TEXT)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", INK)
	h.add_child(l)
	return h


static func label(text: String, size: int = 18, color: Color = TEXT, display: bool = false, outline: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if display:
		l.add_theme_font_override("font", display_font())
	if outline > 0:
		l.add_theme_constant_override("outline_size", outline)
		l.add_theme_color_override("font_outline_color", INK)
	return l


static func bold(text: String, size: int = 18, color: Color = TEXT) -> Label:
	var l := label(text, size, color)
	l.add_theme_font_override("font", bold_font())
	return l


static func wrap(l: Label) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, cb: Callable, min_w: int = 0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	if min_w > 0:
		b.custom_minimum_size.x = min_w
	b.pressed.connect(cb)
	b.pressed.connect(_click)
	b.mouse_entered.connect(_hover)
	return b


static func primary(b: Button) -> Button:
	b.add_theme_stylebox_override("normal", box(AMBER, AMBER.lightened(0.2), 10, 2, 18, 10))
	b.add_theme_stylebox_override("hover", box(AMBER.lightened(0.12), Color.WHITE, 10, 2, 18, 10))
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", INK)
	b.add_theme_color_override("font_focus_color", INK)
	return b


static func _click() -> void:
	var audio = Engine.get_main_loop().root.get_node_or_null("Audio")
	if audio:
		audio.sfx("ui_click")


static func _hover() -> void:
	var audio = Engine.get_main_loop().root.get_node_or_null("Audio")
	if audio:
		audio.sfx("ui_hover", -8.0)


static func chip(text: String, color: Color, size: int = 13) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(color.darkened(0.55), color, 8, 2, 8, 2))
	var l := label(text.to_upper(), size, color.lightened(0.35))
	l.add_theme_font_override("font", bold_font())
	p.add_child(l)
	return p


static func element_chip(element: String, size: int = 13) -> PanelContainer:
	if element == "none" or element == "":
		return chip("Neutral", MUTED, size)
	return chip(DataDB.element_name(element), DataDB.element_color(element), size)


static func panel(bg: Color = PANEL, border: Color = LINE, radius: int = 14, pad: int = 16) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(bg, border, radius, 2, pad, pad))
	return p


static func vbox(sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func hbox(sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func bar(value: float, max_value: float, color: Color, height: int = 14) -> ProgressBar:
	var b := ProgressBar.new()
	b.max_value = max_value
	b.value = value
	b.show_percentage = false
	b.custom_minimum_size.y = height
	b.add_theme_stylebox_override("fill", box(color, Color(0, 0, 0, 0), 6, 0, 0, 0))
	return b


## A disc that only casts a drop shadow, placed under a round medallion.
## The shadow cannot go on the ring drawn over the portrait: StyleBoxFlat
## fills a shadow under the whole shape even when its centre is
## transparent, which veiled the portrait in dark blue.
static func disc_shadow(radius: int, shadow: int, alpha: float) -> Panel:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := box(INK, INK, radius, 0, 0, 0)
	s.shadow_color = Color(INK, alpha)
	s.shadow_size = shadow
	p.add_theme_stylebox_override("panel", s)
	return p


## Round portrait of a species clipped to a gold ring (element-tinted fill).
## `size` is the diameter; `flip` mirrors the portrait to face right.
static func medallion(species_id: String, size: int, flip: bool = false, ring: Color = AMBER) -> Control:
	var root := Control.new()
	root.custom_minimum_size = Vector2(size, size)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var el := String(DataDB.get_species(species_id).get("element", ""))
	var fill := DataDB.element_color(el).darkened(0.45) if el != "" else PANEL_2
	var shade := disc_shadow(size / 2, 4, 0.5)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(shade)
	var medal := Panel.new()
	medal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	medal.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	medal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	medal.add_theme_stylebox_override("panel", box(fill, fill, size / 2, 0, 0, 0))
	root.add_child(medal)
	var tex := TextureRect.new()
	tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex.flip_h = flip
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex.texture = Portrait.texture(species_id)
	medal.add_child(tex)
	var rim := Panel.new()
	rim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rim.add_theme_stylebox_override("panel", box(Color(0, 0, 0, 0), ring, size / 2, maxi(2, size / 22), 0, 0))
	root.add_child(rim)
	return root


## A row of control prompts: [[pad_button, key, text], ...].
static func prompt_row(items: Array, size: int = 24, sep: int = 14) -> HBoxContainer:
	var h := hbox(sep)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for it in items:
		h.add_child(prompt(it[0], it[1], it[2], size))
	return h


static func spacer(h: bool = true) -> Control:
	var c := Control.new()
	if h:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


## Full-screen dimmed backdrop used behind modal menus.
static func backdrop(alpha: float = 0.65) -> ColorRect:
	var c := ColorRect.new()
	c.color = Color(INK, alpha)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	return c


static func hp_color(frac: float) -> Color:
	if frac > 0.5:
		return GOOD
	if frac > 0.25:
		return AMBER
	return BAD


static func fade_in(c: CanvasItem, duration: float = 0.25) -> void:
	c.modulate.a = 0.0
	var tw := c.create_tween()
	tw.tween_property(c, "modulate:a", 1.0, duration)


## Calls `refresh` whenever the active input device changes, for as long as
## `node` is in the tree.
static func follow_device(node: Node, refresh: Callable) -> void:
	var game = Engine.get_main_loop().root.get_node_or_null("Game")
	if game == null:
		return
	var cb := func(_pad: bool): refresh.call()
	node.tree_entered.connect(func():
		if not game.input_device_changed.is_connected(cb):
			game.input_device_changed.connect(cb))
	node.tree_exiting.connect(func():
		if game.input_device_changed.is_connected(cb):
			game.input_device_changed.disconnect(cb))
	if node.is_inside_tree():
		game.input_device_changed.connect(cb)
