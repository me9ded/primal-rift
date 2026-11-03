extends Node
## Session state: the player profile, settings, saving and the input map.
## Screen flow lives in src/main.gd; gameplay rules live in src/core.

const DataDB = preload("res://src/core/data_db.gd")
const Profile = preload("res://src/core/profile.gd")
const Settings = preload("res://src/core/settings.gd")
const SaveSystem = preload("res://src/core/save_system.gd")
const Campaign = preload("res://src/core/campaign.gd")
const DinoBuilder = preload("res://src/visual/dino_builder.gd")
const Portrait = preload("res://src/visual/portrait.gd")
const Vfx = preload("res://src/visual/vfx.gd")

signal toast(text: String, kind: String)
signal profile_changed
signal settings_changed

var profile = Profile.new()
var settings = Settings.new()
var save_path := SaveSystem.DEFAULT_PATH
var main: Node  # set by main.gd
var rng := RandomNumberGenerator.new()
var last_save_error := ""
var _time_accum := 0.0

const ACTIONS := {
	"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
	"sprint": [KEY_SHIFT], "interact": [KEY_E, KEY_ENTER], "pause": [KEY_ESCAPE, KEY_P],
	"menu_team": [KEY_T], "menu_collection": [KEY_C], "menu_fossils": [KEY_F], "menu_quests": [KEY_Q], "menu_map": [KEY_M],
	"card_1": [KEY_1], "card_2": [KEY_2], "card_3": [KEY_3], "card_4": [KEY_4],
	"card_5": [KEY_5], "card_6": [KEY_6], "card_7": [KEY_7], "card_8": [KEY_8],
	"camera_left": [KEY_J], "camera_right": [KEY_L], "camera_up": [KEY_I], "camera_down": [KEY_K],
	"battle_run": [KEY_R], "camera_reset": [KEY_V],
}
## Xbox layout. B is ui_cancel (back / close) everywhere; X is the
## contextual secondary action (Run in wild battles).
const PAD_BUTTONS := {
	"interact": [JOY_BUTTON_A], "pause": [JOY_BUTTON_START], "sprint": [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_LEFT_STICK],
	"menu_team": [JOY_BUTTON_Y], "menu_collection": [JOY_BUTTON_BACK], "menu_fossils": [JOY_BUTTON_RIGHT_SHOULDER],
	"menu_quests": [JOY_BUTTON_DPAD_UP], "menu_map": [JOY_BUTTON_DPAD_DOWN], "battle_run": [JOY_BUTTON_X], "camera_reset": [JOY_BUTTON_RIGHT_STICK],
}
const PAD_AXES := {
	"move_left": [JOY_AXIS_LEFT_X, -1.0], "move_right": [JOY_AXIS_LEFT_X, 1.0],
	"move_forward": [JOY_AXIS_LEFT_Y, -1.0], "move_back": [JOY_AXIS_LEFT_Y, 1.0],
	"camera_left": [JOY_AXIS_RIGHT_X, -1.0], "camera_right": [JOY_AXIS_RIGHT_X, 1.0],
	"camera_up": [JOY_AXIS_RIGHT_Y, -1.0], "camera_down": [JOY_AXIS_RIGHT_Y, 1.0],
}

## Emitted when the player switches between keyboard/mouse and a controller
## (by actually using it), so prompts can follow the active device.
signal input_device_changed(using_pad: bool)
signal pad_connection_changed(connected: bool)

var using_pad := false
## True while the touchscreen is the device in use (phones and tablets, or
## the "touch_controls" setting forcing it on). Touch-emulated mouse events
## don't count as mouse use, so tapping never flips this off.
var using_touch := false
var last_pad := 0
var _rumble_end_ms := 0  # wall clock: hit-stop and slow motion scale delta
var _rumble_pad := -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	rng.randomize()
	DataDB.ensure_loaded()
	_register_input()
	settings.load_file()
	apply_settings.call_deferred()
	using_pad = Input.get_connected_joypads().size() > 0
	if using_pad:
		last_pad = Input.get_connected_joypads()[0]
	using_touch = _touch_default() and not using_pad
	Input.joy_connection_changed.connect(_on_joy_connection_changed)


func _touch_default() -> bool:
	match int(setting("touch_controls")):
		1: return true
		2: return false
	return DisplayServer.is_touchscreen_available()


func _input(event: InputEvent) -> void:
	var pad := false
	var other := false
	var touch := false
	if event is InputEventJoypadButton and event.pressed:
		pad = true
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.5:
		pad = true
	elif event is InputEventScreenTouch and event.pressed:
		touch = int(setting("touch_controls")) != 2
	elif event.device == InputEvent.DEVICE_ID_EMULATION:
		return  # mouse events synthesised from touch
	elif event is InputEventKey and event.pressed:
		other = true
	elif event is InputEventMouseButton and event.pressed:
		other = true
	elif event is InputEventMouseMotion and event.relative.length() > 6.0:
		other = true
	if pad:
		last_pad = event.device
	if not (pad or other or touch):
		return
	# Forced touch controls stay up whatever else is used.
	var want_touch := touch or (using_touch and int(setting("touch_controls")) == 1)
	if pad != using_pad or want_touch != using_touch:
		using_pad = pad
		using_touch = want_touch
		input_device_changed.emit(using_pad)


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		last_pad = device
		notify("Controller connected: " + Input.get_joy_name(device), "info")
	else:
		notify("Controller disconnected", "warn")
		if device == _rumble_pad:
			stop_rumble()
		if using_pad and Input.get_connected_joypads().is_empty():
			using_pad = false
			input_device_changed.emit(false)
	pad_connection_changed.emit(connected)


## Controller rumble, scaled by the vibration setting. On a phone being used
## by touch it plays a short haptic instead; otherwise a no-op without a pad.
func rumble(weak: float, strong: float, duration: float) -> void:
	if not bool(setting("vibration")):
		return
	if using_touch and not using_pad:
		Input.vibrate_handheld(int(duration * 1000.0), clampf(maxf(weak, strong), 0.0, 1.0))
		return
	if not using_pad:
		return
	if _rumble_pad >= 0 and _rumble_pad != last_pad:
		Input.stop_joy_vibration(_rumble_pad)
	Input.start_joy_vibration(last_pad, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), duration)
	_rumble_pad = last_pad
	_rumble_end_ms = Time.get_ticks_msec() + int(duration * 1000.0)


## Stops any controller rumble now. Rumble is also stopped explicitly when
## its time is up: some platforms' drivers do not honour the duration given
## to start_joy_vibration and keep the motors running.
func stop_rumble() -> void:
	if _rumble_pad >= 0:
		Input.stop_joy_vibration(_rumble_pad)
	_rumble_pad = -1


func _process(delta: float) -> void:
	if not get_tree().paused:
		profile.play_time += delta
	if _rumble_pad >= 0 and (Time.get_ticks_msec() >= _rumble_end_ms or get_tree().paused):
		stop_rumble()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_FOCUS_OUT,
			NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_EXIT_TREE]:
		stop_rumble()


func _register_input() -> void:
	for action in ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		for key in ACTIONS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for action in PAD_BUTTONS:
		for b in PAD_BUTTONS[action]:
			var jb := InputEventJoypadButton.new()
			jb.button_index = b
			InputMap.action_add_event(action, jb)
	# Godot's built-in UI actions have D-pad / stick navigation but no
	# confirm or back buttons: A confirms and B goes back in every menu.
	for pair in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var ub := InputEventJoypadButton.new()
		ub.button_index = pair[1]
		if not InputMap.action_has_event(pair[0], ub):
			InputMap.action_add_event(pair[0], ub)
	for action in PAD_AXES:
		var jm := InputEventJoypadMotion.new()
		jm.axis = PAD_AXES[action][0]
		jm.axis_value = PAD_AXES[action][1]
		InputMap.action_add_event(action, jm)


# ----------------------------------------------------------------- settings

func setting(key: String):
	return settings.values.get(key, Settings.DEFAULTS.get(key))


func set_setting(key: String, value) -> void:
	settings.values[key] = value
	apply_settings()
	settings.save_file()


func apply_settings() -> void:
	var v: Dictionary = settings.values
	Audio.set_volume("Master", float(v.master_volume))
	Audio.set_volume("Music", float(v.music_volume))
	Audio.set_volume("SFX", float(v.sfx_volume))
	if not DisplayServer.get_name() == "headless":
		var want_fs: bool = v.fullscreen
		var mode := DisplayServer.window_get_mode()
		var is_fs := mode in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
		if want_fs != is_fs:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if want_fs else DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if v.vsync else DisplayServer.VSYNC_DISABLED)
	var vp := get_viewport()
	vp.scaling_3d_scale = float(v.render_scale)
	# Medium and high quality smooth 3D edges with 4x MSAA; low keeps it off.
	vp.msaa_3d = Viewport.MSAA_4X if int(v.shadows) >= 2 else Viewport.MSAA_DISABLED
	var shadow_sizes := [0, 1024, 2048, 4096]
	RenderingServer.directional_shadow_atlas_set_size(maxi(512, shadow_sizes[int(v.shadows)]), true)
	DinoBuilder.outlines_enabled = bool(v.outlines)
	var hd := DinoBuilder.hd_from_args(bool(v.hd_dinos))
	if hd != DinoBuilder.use_hd:
		DinoBuilder.use_hd = hd
		Portrait.forget_species()
	if not bool(v.vibration):
		stop_rumble()
	Vfx.quality = (0.6 if int(v.shadows) <= 1 else 1.0) * (0.5 if bool(v.reduced_effects) else 1.0)
	Vfx.reduced = bool(v.reduced_effects)
	for action in PAD_AXES:
		InputMap.action_set_deadzone(action, float(v.stick_deadzone))
	var touch_mode := int(v.touch_controls)
	if (touch_mode == 1 and not using_touch) or (touch_mode == 2 and using_touch):
		using_touch = touch_mode == 1
		input_device_changed.emit(using_pad)
	settings_changed.emit()


## Shadow toggle and glow helper for scenes that build lights/environments.
func configure_sun(sun: DirectionalLight3D) -> void:
	var q := int(setting("shadows"))
	sun.shadow_enabled = q > 0
	sun.directional_shadow_max_distance = [0.0, 30.0, 45.0, 70.0][q]
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if q <= 1 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	# A wider filter on medium/high hides shadow-map stair steps along the
	# cel shadow edge; low keeps the cheaper default.
	sun.shadow_blur = 1.0 if q <= 1 else 1.5
	# The default first split only reaches ~4.5 m, short of the follow camera
	# distance, so the player, companion and nearby props fell into the
	# coarse far split. Give the near split the first third of the range.
	sun.directional_shadow_split_1 = 0.3


func configure_environment(env: Environment) -> void:
	env.glow_enabled = bool(setting("glow"))


# -------------------------------------------------------------------- saves

func has_save() -> bool:
	return SaveSystem.exists(save_path)


func new_game() -> void:
	profile = Profile.new()
	profile.region = DataDB.campaign.get("start", {}).get("region", "hub")
	profile.quests.refresh_auto(profile.flags)
	profile_changed.emit()


## Returns "" on success or an error message.
func load_game() -> String:
	var r := SaveSystem.read_save(save_path, _save_validator)
	if not r.ok:
		last_save_error = r.error
		return r.error
	var p = Profile.new()
	var err: String = p.load_dict(r.data)
	if err != "":
		return err
	profile = p
	profile.quests.refresh_auto(profile.flags)
	if r.source == "backup":
		notify("Main save was damaged. Loaded the backup save.", "warn")
	profile_changed.emit()
	return ""


func save_game(silent: bool = false) -> bool:
	if not profile.has_flag("starter_revived"):
		return false  # nothing worth saving before the first revival
	var r := SaveSystem.save(profile.to_dict(), save_path, _save_validator)
	for kept in r.get("kept", []):
		notify("An unreadable save was kept as %s" % String(kept).get_file(), "warn")
	if r.ok:
		last_save_error = ""
		if not silent:
			notify("Progress saved", "save")
		return true
	last_save_error = r.error
	notify("Save failed: " + r.error, "error")
	return false


## "" when `d` is a save this version of the game can load.
static func _save_validator(d) -> String:
	return Profile.new().load_dict(d)


func save_summary() -> Dictionary:
	var r := SaveSystem.read_save(save_path, _save_validator)
	if not r.ok:
		return {}
	var d: Dictionary = r.data
	var roster: Array = d.get("roster", [])
	var region_id := String(d.get("region", "hub"))
	return {"region": DataDB.region(region_id).get("name", region_id), "dinos": roster.size(),
		"play_time": float(d.get("play_time", 0.0)), "complete": "game_complete" in d.get("flags", [])}


func notify(text: String, kind: String = "info") -> void:
	toast.emit(text, kind)
	if kind == "save":
		Audio.sfx("save", -6.0)
	elif kind == "quest":
		Audio.sfx("quest", -2.0)


## Announce quests that just completed and their rewards.
func announce_quests(done: Array) -> void:
	for qid in done:
		var q := DataDB.quest(qid)
		notify("Quest complete: %s" % q.get("title", qid), "quest")
		var r: Dictionary = q.get("rewards", {})
		var bits: Array = []
		for sp in r.get("fragments", {}):
			bits.append("%d %s fragment%s" % [r.fragments[sp], DataDB.get_species(sp).get("name", sp), "s" if int(r.fragments[sp]) > 1 else ""])
		if int(r.get("xp", 0)) > 0:
			bits.append("%d team XP" % int(r.xp))
		if bits.size() > 0:
			notify("Reward: " + ", ".join(bits), "reward")


## Announce dinosaurs that levelled outside a battle (relics, quest XP).
## `level_ups`: [{uid, old_level, new_level, new_moves}].
func announce_level_ups(level_ups: Array) -> void:
	for up in level_ups:
		var inst = profile.get_instance(String(up.uid))
		var who: String = inst.display_name() if inst else "Your dinosaur"
		notify("▲ %s level up! Lv %d → %d" % [who, int(up.old_level), int(up.new_level)], "reward")
		for mid in up.new_moves:
			notify("★ %s learned %s" % [who, DataDB.get_move(mid).get("name", mid)], "reward")
	if not level_ups.is_empty():
		Audio.sfx("level_up", -4.0)


static func format_time(seconds: float) -> String:
	var s := int(seconds)
	return "%d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]
