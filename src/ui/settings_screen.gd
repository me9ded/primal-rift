extends "res://src/ui/screen.gd"
## Audio, display, graphics, controls and battle settings. Every change is
## applied immediately and written to user://settings.cfg.

const Settings = preload("res://src/core/settings.gd")


func _init() -> void:
	title = "SETTINGS"
	panel_size = Vector2(760, 600)


func _build(b: VBoxContainer) -> void:
	var col := scroll_column(Vector2(0, 470))
	b.add_child(scroll_of(col))
	_section(col, "Audio")
	_slider(col, "Master volume", "master_volume", 0.0, 1.0, 0.05, true)
	_slider(col, "Music volume", "music_volume", 0.0, 1.0, 0.05, true)
	_slider(col, "Effects volume", "sfx_volume", 0.0, 1.0, 0.05, true)
	_section(col, "Display")
	if not OS.has_feature("mobile"):
		_toggle(col, "Fullscreen", "fullscreen")
		_toggle(col, "V-Sync", "vsync")
	_toggle(col, "Show frame time", "show_fps")
	_section(col, "Graphics")
	_choice(col, "Shadows & effects", "shadows", ["Off", "Low", "Medium", "High"])
	_slider(col, "Render scale", "render_scale", 0.5, 1.0, 0.05, true)
	_toggle(col, "Cel outlines (new models)", "outlines")
	_toggle(col, "HD dinosaur models", "hd_dinos")
	_toggle(col, "Glow", "glow")
	_section(col, "Controls & battle")
	_slider(col, "Camera sensitivity", "mouse_sensitivity", 0.2, 3.0, 0.1, false)
	_toggle(col, "Invert camera vertical", "invert_y")
	_slider(col, "Battle speed", "battle_speed", 0.75, 2.0, 0.25, false)
	_toggle(col, "Camera shake", "camera_shake")
	_toggle(col, "Reduced effects (fewer flashes and particles)", "reduced_effects")
	_choice(col, "Knockout finishers", "finishers", ["Off", "Short", "Full"])
	_toggle(col, "Heal team after every battle", "heal_after_battle")
	_section(col, "Touch")
	_choice(col, "On-screen touch controls", "touch_controls", ["Auto", "Always", "Never"])
	_section(col, "Controller")
	_choice(col, "Button prompts", "button_prompts", ["Auto", "Xbox controller", "Keyboard"])
	_slider(col, "Stick dead zone", "stick_deadzone", 0.05, 0.5, 0.05, true)
	_slider(col, "Stick camera speed", "stick_camera_speed", 0.3, 2.5, 0.1, false)
	_toggle(col, "Vibration", "vibration")
	var row := UI.hbox(10)
	b.add_child(row)
	row.add_child(UI.label("Settings save automatically. Graphics changes apply on the next area load.", 13, UI.MUTED))
	row.add_child(UI.spacer())
	row.add_child(UI.button("Reset to defaults", _reset))


func _section(col: VBoxContainer, text: String) -> void:
	var l := UI.label(text.to_upper(), 15, UI.MUTED, true)
	col.add_child(l)


func _row(col: VBoxContainer, text: String) -> HBoxContainer:
	var h := UI.hbox(12)
	var l := UI.bold(text, 17)
	l.custom_minimum_size.x = 300
	h.add_child(l)
	col.add_child(h)
	return h


func _slider(col: VBoxContainer, text: String, key: String, lo: float, hi: float, step: float, percent: bool) -> void:
	var h := _row(col, text)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(Game.setting(key))
	s.custom_minimum_size = Vector2(260, 24)
	s.focus_mode = Control.FOCUS_ALL
	h.add_child(s)
	var v := UI.label("", 16, UI.TEXT)
	v.custom_minimum_size.x = 60
	h.add_child(v)
	var fmt := func(x: float) -> String: return ("%d%%" % int(round(x * 100))) if percent else ("%.2f×" % x)
	v.text = fmt.call(s.value)
	s.value_changed.connect(func(x: float):
		v.text = fmt.call(x)
		Game.set_setting(key, x)
		if key.ends_with("volume"):
			Audio.sfx("ui_click"))


func _toggle(col: VBoxContainer, text: String, key: String) -> void:
	var h := _row(col, text)
	var c := CheckButton.new()
	c.button_pressed = bool(Game.setting(key))
	c.focus_mode = Control.FOCUS_ALL
	c.toggled.connect(func(on: bool):
		Audio.sfx("ui_click")
		Game.set_setting(key, on))
	h.add_child(c)


func _choice(col: VBoxContainer, text: String, key: String, names: Array) -> void:
	var h := _row(col, text)
	var o := OptionButton.new()
	for n in names:
		o.add_item(n)
	o.selected = int(Game.setting(key))
	o.focus_mode = Control.FOCUS_ALL
	o.item_selected.connect(func(i: int): Game.set_setting(key, i))
	h.add_child(o)


func _reset() -> void:
	var d := Settings.defaults()
	for k in d:
		Game.settings.values[k] = d[k]
	Game.apply_settings()
	Game.settings.save_file()
	# Rebuild to show the defaults.
	for ch in body.get_children():
		ch.queue_free()
	_build(body)
