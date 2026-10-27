extends Control
## Title screen. Emits `chosen` with "continue", "new", "settings", "credits"
## or "quit". The 3D backdrop behind it is built by main.gd.

const UI = preload("res://src/ui/ui_kit.gd")
const SafeArea = preload("res://src/ui/safe_area.gd")

signal chosen(action: String)

var _buttons: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UI.theme()
	# deep-blue wash behind the menu column so it reads over the bright scene
	var grad := Gradient.new()
	grad.set_color(0, Color(UI.INK, 0.86))
	grad.set_color(1, Color(UI.INK, 0.0))
	grad.add_point(0.45, Color(UI.INK, 0.6))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var shade := TextureRect.new()
	shade.texture = gt
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.anchor_right = 0.62
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var inset := SafeArea.insets(get_viewport())
	var left := UI.vbox(14)
	left.anchor_top = 0.0
	left.anchor_bottom = 1.0
	left.offset_left = 80 + inset.left
	left.offset_right = 600 + inset.left
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(left)
	var logo := UI.vbox(-42)
	left.add_child(logo)
	var l1 := UI.label("PRIMAL", 96, UI.AMBER, true, 20)
	l1.add_theme_color_override("font_outline_color", UI.GOLD_DEEP.darkened(0.55))
	l1.add_theme_color_override("font_shadow_color", Color(UI.INK, 0.8))
	l1.add_theme_constant_override("shadow_offset_y", 6)
	logo.add_child(l1)
	var l2 := UI.label("RIFT", 96, UI.SKY.lightened(0.15), true, 20)
	l2.add_theme_color_override("font_outline_color", UI.PANEL.darkened(0.3))
	l2.add_theme_color_override("font_shadow_color", Color(UI.INK, 0.8))
	l2.add_theme_constant_override("shadow_offset_y", 6)
	logo.add_child(l2)
	var ribbon := PanelContainer.new()
	ribbon.add_theme_stylebox_override("panel", UI.slanted(UI.PANEL, UI.LINE, 0.3, 4, 22, 4))
	ribbon.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	ribbon.add_child(UI.label("DIG · REVIVE · BATTLE THE PAST", 18, UI.TEXT, true, 4))
	left.add_child(ribbon)
	var gap := Control.new()
	gap.custom_minimum_size.y = 16
	left.add_child(gap)
	var has_save: bool = Game.has_save()
	var summary: Dictionary = Game.save_summary() if has_save else {}
	var cont := UI.button("Continue", func(): chosen.emit("continue"), 320)
	cont.disabled = not has_save or summary.is_empty()
	left.add_child(cont)
	if not summary.is_empty():
		var s := UI.label("   %s · %d dinosaur%s · %s%s" % [summary.region, int(summary.dinos), "" if int(summary.dinos) == 1 else "s",
			Game.format_time(float(summary.play_time)), " · ★ Complete" if summary.complete else ""], 14, UI.MUTED, false, 6)
		left.add_child(s)
	elif has_save:
		left.add_child(UI.label("   Save file could not be read.", 14, UI.BAD, false, 6))
	var new_b := UI.button("New Game", func(): chosen.emit("new"), 320)
	left.add_child(new_b)
	left.add_child(UI.button("Settings", func(): chosen.emit("settings"), 320))
	left.add_child(UI.button("Credits", func(): chosen.emit("credits"), 320))
	if OS.get_name() != "Web":
		left.add_child(UI.button("Quit", func(): chosen.emit("quit"), 320))
	UI.primary(cont if not cont.disabled else new_b)
	for c in left.get_children():
		if c is Button:
			_buttons.append(c)
	(cont if not cont.disabled else new_b).grab_focus.call_deferred()
	var ver := UI.label("v%s · original game · all audio & models procedurally generated" % ProjectSettings.get_setting("application/config/version", "1.0"), 12, UI.MUTED, false, 6)
	ver.anchor_top = 1.0
	ver.anchor_bottom = 1.0
	ver.offset_left = 20 + inset.left
	ver.offset_top = -30 - inset.bottom
	add_child(ver)
	UI.fade_in(self, 0.6)
