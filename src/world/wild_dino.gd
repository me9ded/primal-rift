extends Node3D
## A roaming wild dinosaur. Wanders near its home point; when the player comes
## close it notices them, roars and charges. Touching the player starts an
## encounter (handled by the world through the `encounter` signal).

const DinoBuilder = preload("res://src/visual/dino_builder.gd")
const DataDB = preload("res://src/core/data_db.gd")

signal encounter(wild)

const NOTICE_RADIUS := 8.0
const GIVE_UP_RADIUS := 18.0
const WANDER_SPEED := 1.8
const CHASE_SPEED := 6.2

var species_id := ""
var level := 1
var home := Vector3.ZERO
var rig: Node3D
var state := "wander"  # wander, idle, notice, chase, stunned, gone
var target := Vector3.ZERO
var player: Node3D
var world: Node  # must provide encounters_allowed()
var obstacles: Array = []
var bounds := 50.0
var rng := RandomNumberGenerator.new()
var _timer := 0.0
var _label: Label3D
var _speed := 0.0


func setup(p_species: String, p_level: int, p_home: Vector3, p_player: Node3D, p_obstacles: Array, p_bounds: float, seed_value: int) -> void:
	species_id = p_species
	level = p_level
	home = p_home
	player = p_player
	obstacles = p_obstacles
	bounds = p_bounds
	rng.seed = seed_value


func _ready() -> void:
	rig = DinoBuilder.build(species_id)
	add_child(rig)
	position = home
	_label = Label3D.new()
	_label.text = "%s  Lv %d" % [DataDB.get_species(species_id).get("name", species_id), level]
	_label.font_size = 40
	_label.outline_size = 12
	_label.pixel_size = 0.008
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.modulate = DataDB.element_color(DataDB.get_species(species_id).get("element", "")).lightened(0.35)
	_label.position.y = rig.height + 0.9
	# Fade far-off name tags so a herd across the map doesn't clutter the view.
	_label.visibility_range_end = 30.0
	_label.visibility_range_end_margin = 8.0
	_label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(_label)
	_pick_target()


func _pick_target() -> void:
	var a := rng.randf() * TAU
	var d := rng.randf_range(3.0, 11.0)
	target = home + Vector3(cos(a) * d, 0, sin(a) * d)
	target.x = clampf(target.x, -bounds + 3, bounds - 3)
	target.z = clampf(target.z, -bounds + 3, bounds - 3)
	state = "wander"


func stun(seconds: float) -> void:
	state = "stunned"
	_timer = seconds
	_label.text = "%s  Lv %d" % [DataDB.get_species(species_id).get("name", species_id), level]
	_label.modulate.a = 0.5


func _process(delta: float) -> void:
	if state == "gone" or player == null:
		return
	var to_player := player.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()
	var want_speed := 0.0
	var dir := Vector3.ZERO
	match state:
		"wander":
			var to_t := target - global_position
			to_t.y = 0.0
			if to_t.length() < 0.8:
				state = "idle"
				_timer = rng.randf_range(1.5, 4.0)
			else:
				dir = to_t.normalized()
				want_speed = WANDER_SPEED
			if dist < NOTICE_RADIUS and _can_engage():
				_notice()
		"idle":
			_timer -= delta
			if _timer <= 0.0:
				_pick_target()
			if dist < NOTICE_RADIUS and _can_engage():
				_notice()
		"notice":
			_timer -= delta
			dir = to_player.normalized() * 0.001
			if _timer <= 0.0:
				state = "chase"
		"chase":
			if dist > GIVE_UP_RADIUS or not _can_engage():
				_label.text = "%s  Lv %d" % [DataDB.get_species(species_id).get("name", species_id), level]
				_pick_target()
			else:
				dir = to_player.normalized()
				want_speed = CHASE_SPEED
				if dist < 1.6 + rig.length * 0.45:
					state = "idle"
					_timer = 999.0
					encounter.emit(self)
		"stunned":
			_timer -= delta
			if _timer <= 0.0:
				_label.modulate.a = 1.0
				_pick_target()
	_speed = lerpf(_speed, want_speed, clampf(delta * 5.0, 0.0, 1.0))
	if dir.length() > 0.0005:
		var yaw := atan2(-dir.x, -dir.z)
		rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 6.0, 0.0, 1.0))
	if _speed > 0.05:
		var fwd := Basis(Vector3.UP, rotation.y) * Vector3.FORWARD
		var p := global_position + fwd * _speed * delta
		p = _push_out(p)
		p.x = clampf(p.x, -bounds + 1.5, bounds - 1.5)
		p.z = clampf(p.z, -bounds + 1.5, bounds - 1.5)
		global_position = Vector3(p.x, 0.0, p.z)
	rig.walk_amount = clampf(_speed / 3.0, 0.0, 1.0)
	rig.walk_rate = 1.0 + _speed * 0.12


func _can_engage() -> bool:
	return world != null and world.encounters_allowed()


func _notice() -> void:
	state = "notice"
	_timer = 0.7
	_label.text = "!"
	_label.modulate = Color(1.0, 0.35, 0.3)
	rig.roar()
	Audio.roar_for(rig.height)


func _push_out(p: Vector3) -> Vector3:
	var r: float = 0.6 + rig.length * 0.25
	var q := Vector2(p.x, p.z)
	for o in obstacles:
		var c: Vector2 = o[0]
		var min_d: float = float(o[1]) + r
		var off := q - c
		var d := off.length()
		if d < min_d and d > 0.001:
			q = c + off / d * min_d
	return Vector3(q.x, p.y, q.y)
