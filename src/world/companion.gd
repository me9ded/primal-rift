extends Node3D
## The team's lead dinosaur, following the player through the field.

const DinoBuilder = preload("res://src/visual/dino_builder.gd")

var species_id := ""
var player: Node3D
var obstacles: Array = []
var rig: Node3D
var _speed := 0.0


func set_species(id: String) -> void:
	if id == species_id and rig:
		return
	species_id = id
	if rig:
		rig.queue_free()
		rig = null
	if id != "":
		rig = DinoBuilder.build(id)
		add_child(rig)


func place_near(p: Vector3) -> void:
	global_position = p + Vector3(2.0, 0, 2.0)


func _process(delta: float) -> void:
	if rig == null or player == null:
		return
	var follow: float = 2.2 + rig.length * 0.6
	var to := player.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	if dist > 25.0:
		place_near(player.global_position)
		return
	var want := 0.0
	if dist > follow:
		want = clampf((dist - follow) * 2.5, 0.0, 10.0)
	_speed = lerpf(_speed, want, clampf(delta * 6.0, 0.0, 1.0))
	if dist > 0.1 and _speed > 0.05:
		var dir := to / dist
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(delta * 6.0, 0.0, 1.0))
		var p := global_position + dir * _speed * delta
		var q := Vector2(p.x, p.z)
		var r: float = 0.5 + rig.length * 0.2
		for o in obstacles:
			var c: Vector2 = o[0]
			var min_d: float = float(o[1]) + r
			var off := q - c
			var d := off.length()
			if d < min_d and d > 0.001:
				q = c + off / d * min_d
		global_position = Vector3(q.x, 0.0, q.y)
	rig.walk_amount = clampf(_speed / 3.0, 0.0, 1.0)
	rig.walk_rate = 1.0 + _speed * 0.12
