extends Node
## Audio buses, a small SFX voice pool and crossfading music.
## All sounds are synthesised by tools/make_audio.py (see docs/ASSETS.md).

const SFX_DIR := "res://assets/audio/sfx/"
const MUSIC_DIR := "res://assets/audio/music/"
const VOICES := 12

var _cache: Dictionary = {}
var _voices: Array = []
var _next_voice := 0
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _current_music := ""
var _music_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus("Music")
	_ensure_bus("SFX")
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_voices.append(p)
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for m in [_music_a, _music_b]:
		m.bus = "Music"
		m.volume_db = -80.0
		add_child(m)


## Stops every player and drops the cached streams. The mixer releases a
## stopped playback on its next step, so quitting right after this still
## reports it as leaked: wait a moment first (tests/smoke_exit.gd does).
func stop_all() -> void:
	if _music_tween and _music_tween.is_valid():
		_music_tween.kill()
	for p in _voices + [_music_a, _music_b]:
		if p:
			p.stop()
			p.stream = null
	_cache.clear()
	_current_music = ""


func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) >= 0:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")


## Linear 0..1 volume per bus.
func set_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(idx, linear <= 0.001)


func _stream(path: String) -> AudioStream:
	if _cache.has(path):
		return _cache[path]
	var s: AudioStream = load(path) if ResourceLoader.exists(path) else null
	_cache[path] = s
	return s


func sfx(sfx_name: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var s := _stream(SFX_DIR + sfx_name + ".wav")
	if s == null or _voices.is_empty():
		return
	var p: AudioStreamPlayer = _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.97, 1.03)
	p.play()


## Element impact sound, falling back to a generic hit.
func element_sfx(element: String, volume_db: float = -3.0) -> void:
	if element in ["flame", "tide", "thunder", "stone", "nature", "frost"]:
		sfx(element, volume_db)


func roar_for(height: float) -> void:
	if height > 2.4:
		sfx("roar_big", -2.0)
	elif height > 1.5:
		sfx("roar_mid", -2.0)
	else:
		sfx("roar_small", -2.0)


func music(track: String, fade: float = 1.0) -> void:
	if track == _current_music or _music_a == null:
		return
	_current_music = track
	var s := _stream(MUSIC_DIR + track + ".wav") if track != "" else null
	if s is AudioStreamWAV:
		var w: AudioStreamWAV = s
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
	var old := _music_a
	var new := _music_b
	_music_a = new
	_music_b = old
	if _music_tween and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = create_tween()
	if s:
		new.stream = s
		new.volume_db = -40.0
		new.play()
		_music_tween.tween_property(new, "volume_db", -6.0, fade)
	_music_tween.parallel().tween_property(old, "volume_db", -80.0, fade)
	_music_tween.tween_callback(old.stop)


func current_music() -> String:
	return _current_music
