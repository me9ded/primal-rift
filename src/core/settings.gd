extends RefCounted
## Player settings stored in a ConfigFile. Applying them to the engine is done
## by the Game autoload; this script only loads, validates and saves values.

const DEFAULT_PATH := "user://settings.cfg"

const DEFAULTS := {
	"master_volume": 0.8,
	"music_volume": 0.6,
	"sfx_volume": 0.8,
	"fullscreen": false,
	"vsync": true,
	"shadows": 2,  # 0 off, 1 low, 2 medium, 3 high
	"outlines": true,
	"hd_dinos": true,  # textured Blender remakes instead of the forged vertex-colour models
	"glow": true,
	"render_scale": 1.0,
	"mouse_sensitivity": 1.0,
	"invert_y": false,
	"battle_speed": 1.0,
	"camera_shake": true,
	"button_prompts": 0,  # 0 auto (follows the device last used), 1 Xbox, 2 keyboard
	"stick_deadzone": 0.2,
	"stick_camera_speed": 1.0,
	"vibration": true,
	"reduced_effects": false,  # fewer particles, no screen flashes, no FOV punches or hit-stop
	"touch_controls": 0,  # 0 auto (shown while the touchscreen is in use), 1 always, 2 never
	"finishers": 2,  # knockout finisher cinematics: 0 off, 1 short, 2 full
	"show_fps": false,  # frame-time overlay, for checking performance on a device
	"heal_after_battle": false,  # restore full HP after every battle instead of carrying damage over
}

const RANGES := {
	"master_volume": [0.0, 1.0], "music_volume": [0.0, 1.0], "sfx_volume": [0.0, 1.0],
	"shadows": [0, 3], "render_scale": [0.5, 1.0], "mouse_sensitivity": [0.2, 3.0], "battle_speed": [0.75, 2.0],
	"button_prompts": [0, 2], "touch_controls": [0, 2], "finishers": [0, 2], "stick_deadzone": [0.05, 0.5], "stick_camera_speed": [0.3, 2.5],
}

## Phones and tablets start from these instead (see docs/IOS.md for the
## measurements behind them). A saved settings file always wins.
const MOBILE_DEFAULTS := {
	# 0.75 cut whole-scene frame cost by 30-36% at 2868x1320 in
	# tools/scene_profile.gd; shadow quality and glow changed it by under 5%.
	# Low shadows still save memory (smaller shadow atlas, no MSAA).
	"render_scale": 0.75,
	"shadows": 1,
}

var values: Dictionary = defaults()


static func defaults() -> Dictionary:
	var d := DEFAULTS.duplicate()
	if OS.has_feature("mobile"):
		d.merge(MOBILE_DEFAULTS, true)
	return d


func load_file(path: String = DEFAULT_PATH) -> void:
	values = defaults()
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	for k in DEFAULTS:
		var v = cfg.get_value("settings", k, values[k])
		if typeof(v) == typeof(DEFAULTS[k]) or (typeof(v) in [TYPE_INT, TYPE_FLOAT] and typeof(DEFAULTS[k]) in [TYPE_INT, TYPE_FLOAT]):
			values[k] = v
	_clamp()


func save_file(path: String = DEFAULT_PATH) -> int:
	_clamp()
	var cfg := ConfigFile.new()
	for k in values:
		cfg.set_value("settings", k, values[k])
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return cfg.save(path)


func _clamp() -> void:
	for k in RANGES:
		var r: Array = RANGES[k]
		if typeof(DEFAULTS[k]) == TYPE_INT:
			values[k] = clampi(int(values[k]), int(r[0]), int(r[1]))
		else:
			values[k] = clampf(float(values[k]), float(r[0]), float(r[1]))
