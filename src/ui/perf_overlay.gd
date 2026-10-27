extends Label
## Frame-time readout (Settings > Show frame time): FPS, CPU and GPU time per
## frame, and the 3D render resolution, so performance can be read on a
## device instead of guessed. GPU time comes from the renderer's own
## measurement of the main viewport.

const UI = preload("res://src/ui/ui_kit.gd")
const SafeArea = preload("res://src/ui/safe_area.gd")

var _acc := 0.0
var _frames := 0
var _cpu := 0.0
var _gpu := 0.0
var _measuring := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_font_size_override("font_size", 14)
	add_theme_color_override("font_color", UI.TEXT)
	add_theme_color_override("font_outline_color", UI.INK)
	add_theme_constant_override("outline_size", 6)
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.settings_changed.connect(_sync)
	_sync()


func _sync() -> void:
	visible = bool(Game.setting("show_fps"))
	var rid := get_viewport().get_viewport_rid()
	if visible != _measuring:
		_measuring = visible
		RenderingServer.viewport_set_measure_render_time(rid, visible)
	var i := SafeArea.insets(get_viewport())
	position = Vector2(8 + i.left, 4 + i.top)


func _process(delta: float) -> void:
	if not visible:
		return
	var rid := get_viewport().get_viewport_rid()
	_acc += delta
	_frames += 1
	_cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu()
	_gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	if _acc < 0.5:
		return
	var px := Vector2(DisplayServer.window_get_size()) * get_viewport().scaling_3d_scale
	text = "%d FPS · frame %.1f ms · render CPU %.1f ms · GPU %.1f ms · 3D %d×%d" % [
		roundi(_frames / _acc), _acc / _frames * 1000.0, _cpu / _frames, _gpu / _frames, int(px.x), int(px.y)]
	_acc = 0.0
	_frames = 0
	_cpu = 0.0
	_gpu = 0.0
