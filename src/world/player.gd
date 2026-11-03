extends CharacterBody3D
## Third-person tamer controller. Movement is camera-relative; the camera
## sits on a SpringArm3D so it slides in front of obstacles instead of
## clipping through them. Orbit with mouse drag, J/L or the right stick.

const Humanoid = preload("res://src/world/humanoid.gd")
const DataDB = preload("res://src/core/data_db.gd")

const WALK_SPEED := 5.5
const SPRINT_SPEED := 9.0
const ACCEL := 14.0
const GRAVITY := 22.0

var input_enabled := true
var model: Node3D
var yaw_pivot: Node3D
var pitch_pivot: Node3D
var arm: SpringArm3D
var camera: Camera3D
var _dragging := false
var _yaw := 0.0
var _pitch := -0.32  # lower, closer default framing: more horizon, bigger characters
var _zoom := 7.6
var _step_t := 0.0


func _ready() -> void:
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	add_child(shape)
	collision_layer = 2
	collision_mask = 1
	model = Humanoid.create(DataDB.campaign.get("start", {}).get("player_look", {}), "player")
	add_child(model)
	yaw_pivot = Node3D.new()
	yaw_pivot.position.y = 1.7
	add_child(yaw_pivot)
	yaw_pivot.top_level = true
	pitch_pivot = Node3D.new()
	yaw_pivot.add_child(pitch_pivot)
	arm = SpringArm3D.new()
	arm.spring_length = _zoom
	arm.margin = 0.3
	arm.collision_mask = 1
	var probe := SphereShape3D.new()
	probe.radius = 0.35
	arm.shape = probe
	pitch_pivot.add_child(arm)
	camera = Camera3D.new()
	camera.fov = 56.0
	camera.far = 260.0
	arm.add_child(camera)
	camera.current = true
	_apply_camera()


func set_view_yaw(y: float) -> void:
	_yaw = y
	_apply_camera()


func _apply_camera() -> void:
	yaw_pivot.rotation.y = _yaw
	pitch_pivot.rotation.x = _pitch
	arm.spring_length = _zoom


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event.is_action_pressed("camera_reset"):
		# Swing the camera round behind the way the player is facing.
		var target := _yaw + wrapf(model.rotation.y - _yaw, -PI, PI)
		var tw := create_tween()
		tw.tween_property(self, "_yaw", target, 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(self, "_pitch", -0.32, 0.25)
		return
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return  # touch: the on-screen controls steer the camera
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_LEFT]:
			_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom = clampf(_zoom - 0.6, 4.0, 14.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom = clampf(_zoom + 0.6, 4.0, 14.0)
	elif event is InputEventMouseMotion and _dragging:
		var sens := 0.005 * float(Game.setting("mouse_sensitivity"))
		_yaw -= event.relative.x * sens
		var inv := -1.0 if Game.setting("invert_y") else 1.0
		_pitch = clampf(_pitch - event.relative.y * sens * inv, -1.2, -0.08)
	elif event is InputEventPanGesture:
		_yaw -= event.delta.x * 0.03
		_pitch = clampf(_pitch - event.delta.y * 0.02, -1.2, -0.08)


## Camera orbit from a touch drag, in canvas units.
func look_by(rel: Vector2) -> void:
	if not input_enabled:
		return
	var sens := 0.006 * float(Game.setting("mouse_sensitivity"))
	_yaw -= rel.x * sens
	var inv := -1.0 if Game.setting("invert_y") else 1.0
	_pitch = clampf(_pitch - rel.y * sens * inv, -1.2, -0.08)


func _physics_process(delta: float) -> void:
	var dir := Vector3.ZERO
	var sprint := false
	if input_enabled:
		# Dead zone comes from the InputMap (stick_deadzone setting); a squared
		# response gives fine control near the centre and speed at the edge.
		var look := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
		look = look * look.length()
		var speed_k: float = float(Game.setting("stick_camera_speed"))
		var inv := -1.0 if Game.setting("invert_y") else 1.0
		_yaw -= look.x * delta * 2.6 * speed_k
		_pitch = clampf(_pitch - look.y * delta * 1.6 * speed_k * inv, -1.2, -0.08)
		var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		dir = (Basis(Vector3.UP, _yaw) * Vector3(iv.x, 0, iv.y))
		if dir.length() > 1.0:
			dir = dir.normalized()
		sprint = Input.is_action_pressed("sprint")
	var speed := SPRINT_SPEED if sprint else WALK_SPEED
	var target := dir * speed
	var hv := Vector3(velocity.x, 0, velocity.z).lerp(target, clampf(ACCEL * delta, 0.0, 1.0))
	velocity.x = hv.x
	velocity.z = hv.z
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	var flat := Vector3(velocity.x, 0, velocity.z)
	var moving := flat.length()
	if moving > 0.3:
		var want := atan2(-flat.x, -flat.z)
		model.rotation.y = lerp_angle(model.rotation.y, want, clampf(delta * 12.0, 0.0, 1.0))
		_step_t += delta * moving * 0.45
		if _step_t > 1.0:
			_step_t = 0.0
			Audio.sfx("step", -16.0, 1.0 + randf() * 0.2)
	model.walk = clampf(moving / WALK_SPEED, 0.0, 1.4)
	_apply_camera()
	yaw_pivot.global_position = global_position + Vector3(0, 1.7, 0)


func facing() -> Vector3:
	return Basis(Vector3.UP, model.rotation.y) * Vector3.FORWARD
