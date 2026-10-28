extends Node3D
## Procedural animation for forged dinosaurs (Skeleton3D with identity rest
## rotations, see tools/forge). Bones are found by name, so every body plan
## shares one rig: hips, spine, neck*, head, jaw, eye_L/R, tail*,
## [f]thigh/shin/foot/toes_L/R, arm/forearm/hand_L/R, wing*_L/R.
##
## Idle (breathing, tail sway, glances, blinking) and walking run every frame
## from a few animatable values. One-shot actions are Tweens with anime-style
## anticipation, squash and stretch and overshoot. Every action returns its
## contact time; callers wait on timers, never on these tweens.

var species_id := ""
var plan := ""
var materials: Array = []
var motion: Node3D
var skeleton: Skeleton3D
var flyer := false
var model_scale := 1.0
var height := 1.5
var length := 3.0

## Animatable by tweens.
var walk_amount := 0.0
var walk_rate := 1.0
var jaw_open := 0.0
var head_pitch := 0.0
var crouch := 0.0
var lean := 0.0       # + leans forward (body pitches down at the front)
var squint := 0.0     # narrows the eyes (fierce or hurt)
var tail_lash := 0.0  # extra whip in the tail
var head_yaw := 0.0   # + turns the head to the dinosaur's left (thrashing)
var flash := 0.0:
	set(v):
		flash = v
		for m in materials:
			m.set_shader_parameter("flash", v)

var fainted := false
var _t := 0.0
var _blink := 0.0
var _next_blink := 2.0
var _tween: Tween
var _hips := -1
var _spine := -1
var _head := -1
var _jaw := -1
var _neck: Array = []
var _tail: Array = []
var _eyes: Array = []
var _legs: Array = []
var _arms: Array = []
var _wings: Array = []
var _rest: Dictionary = {}
var _mouth_offset := Vector3(0, 0, -0.4)
var _gait_rate := 1.0
var _stride := 1.0
var _body_sway := 1.0
var _breath_rate := 1.0


func setup(skel: Skeleton3D, aabb: AABB) -> void:
	skeleton = skel
	# Body-plan profiles preserve one shared rig while giving each family a
	# distinct sense of mass and tempo. Values scale the existing gait safely.
	var gait_profiles := {
		"raptor": Vector4(1.35, 0.82, 0.72, 1.18),
		"theropod": Vector4(1.0, 1.0, 1.0, 1.0),
		"spinosaur": Vector4(0.82, 0.9, 1.12, 0.9),
		"stego": Vector4(0.68, 0.72, 1.3, 0.78),
		"ankylo": Vector4(0.62, 0.7, 1.38, 0.78),
		"ceratops": Vector4(0.74, 0.82, 1.28, 0.82),
		"hadrosaur": Vector4(0.92, 0.92, 1.08, 0.92),
		"pachy": Vector4(0.88, 0.88, 1.15, 0.9),
		"sauropod": Vector4(0.48, 0.65, 1.5, 0.68),
		"ptero": Vector4(1.08, 0.78, 0.76, 1.12),
	}
	var profile: Vector4 = gait_profiles.get(plan, Vector4.ONE)
	_gait_rate = profile.x
	_stride = profile.y
	_body_sway = profile.z
	_breath_rate = profile.w
	_t = randf() * 10.0
	_next_blink = randf_range(1.0, 4.0)
	_hips = skel.find_bone("hips")
	_spine = skel.find_bone("spine")
	_head = skel.find_bone("head")
	_jaw = skel.find_bone("jaw")
	for i in skel.get_bone_count():
		var n := skel.get_bone_name(i)
		_rest[i] = skel.get_bone_rest(i).origin
		if n.begins_with("neck"):
			_neck.append(i)
		elif n.begins_with("tail"):
			_tail.append(i)
		elif n.begins_with("eye_"):
			_eyes.append(i)
		elif n.begins_with("wing") and n.ends_with("_L") or n.begins_with("wing") and n.ends_with("_R"):
			_wings.append(i)
	for prefix in ["", "f"]:
		for side in ["_L", "_R"]:
			var th := skel.find_bone(prefix + "thigh" + side)
			if th >= 0:
				_legs.append({"thigh": th, "shin": skel.find_bone(prefix + "shin" + side),
					"foot": skel.find_bone(prefix + "foot" + side), "toes": skel.find_bone(prefix + "toes" + side),
					"side": -1 if side == "_R" else 1, "front": prefix == "f"})
	for side in ["_L", "_R"]:
		var a := skel.find_bone("arm" + side)
		if a >= 0:
			_arms.append({"arm": a, "forearm": skel.find_bone("forearm" + side),
				"hand": skel.find_bone("hand" + side), "side": -1 if side == "_R" else 1})
	if _jaw >= 0:
		var jaw_pos: Vector3 = skel.get_bone_global_rest(_jaw).origin
		_mouth_offset = Vector3(0, -0.02, aabb.position.z - jaw_pos.z + 0.08)


func _process(delta: float) -> void:
	if skeleton == null:
		return
	_t += delta
	if fainted:
		return
	_update_blink(delta)
	var w := walk_amount
	var breathe := sin(_t * 2.1 * _breath_rate)
	var phase := _t * 7.5 * walk_rate * _gait_rate
	var step := absf(sin(phase)) * 0.045 * w * _stride
	var idle := 1.0 - clampf(w, 0.0, 1.0)
	var weight_shift := sin(_t * 0.72) * 0.025 * idle
	var hover := (sin(_t * 2.0) * 0.1 + 0.05) if flyer else 0.0
	if _hips >= 0:
		_pose(_hips, Vector3(lean * 0.18 + sin(phase * 2.0) * 0.02 * w * _body_sway,
			sin(phase) * 0.05 * w, sin(phase) * 0.03 * w * _body_sway + weight_shift),
			Vector3(weight_shift * 0.18, breathe * 0.012 - crouch * 0.16 + step + hover, 0))
	if _spine >= 0:
		_pose(_spine, Vector3(breathe * 0.012 + lean * 0.22 - crouch * 0.05,
			-sin(phase) * 0.04 * w, -weight_shift * 0.42))
	for i in _neck.size():
		_pose(_neck[i], Vector3(breathe * 0.018 + head_pitch * 0.22 - lean * 0.18 - crouch * 0.12, sin(_t * 0.5) * 0.04 * (1.0 - w) + head_yaw * 0.3, 0))
	if _head >= 0:
		_pose(_head, Vector3(head_pitch * 0.45 - lean * 0.12, sin(_t * 0.55) * 0.14 * (1.0 - w) + head_yaw * 0.45, sin(_t * 0.37) * 0.04 + head_yaw * 0.12))
	if _jaw >= 0:
		_pose(_jaw, Vector3(-jaw_open * 0.72, 0, 0))
	for i in _tail.size():
		var sway := sin(_t * 1.7 * (1.0 + w) - i * 0.55) * (0.04 + 0.02 * i) * (1.0 + w * 0.8)
		var lash := sin(_t * 14.0 - i * 0.9) * tail_lash * (0.05 + 0.04 * i)
		_pose(_tail[i], Vector3(sin(_t * 1.3 - i * 0.4) * 0.015 - lean * 0.1 + crouch * 0.03, sway + lash, 0))
	for leg in _legs:
		var off := 0.0 if leg.side < 0 else PI
		if leg.front:
			off += PI
		var gait_turn := fposmod(phase + off, TAU) / TAU
		var toe_push := smoothstep(0.42, 0.62, gait_turn) * (1.0 - smoothstep(0.72, 0.86, gait_turn)) * w
		var swing := sin(phase + off) * 0.42 * w * _stride
		var lift := maxf(0.0, sin(phase + off + PI * 0.5)) * 0.65 * w * _stride
		var c := crouch * (0.6 if not leg.front else 0.35)
		_pose(leg.thigh, Vector3(swing + c - lean * 0.18, 0, 0))
		if leg.shin >= 0:
			_pose(leg.shin, Vector3(-lift - c * 1.7, 0, 0))
		if leg.foot >= 0:
			_pose(leg.foot, Vector3(lift * 0.6 + c * 1.1, 0, 0))
		if leg.toes >= 0:
			_pose(leg.toes, Vector3(toe_push * 0.34, 0, 0))
	for a in _arms:
		_pose(a.arm, Vector3(sin(_t * 1.9) * 0.06 + sin(phase) * 0.25 * w * a.side - lean * 0.3, 0, 0))
		if a.forearm >= 0:
			_pose(a.forearm, Vector3(-lean * 0.4 - crouch * 0.2, 0, 0))
		if a.hand >= 0:
			_pose(a.hand, Vector3(0.08 + 0.12 * w, 0, 0))
	for wg in _wings:
		var side := 1.0 if skeleton.get_bone_name(wg).ends_with("_L") else -1.0
		var flap := sin(_t * (4.5 + 3.0 * w)) * 0.55 + 0.1
		_pose(wg, Vector3(0, 0, side * flap if skeleton.get_bone_name(wg).begins_with("wing0") else side * flap * 0.5))


func _update_blink(delta: float) -> void:
	_next_blink -= delta
	if _next_blink <= 0.0:
		_blink = 1.0
		_next_blink = randf_range(2.0, 5.0)
	_blink = maxf(0.0, _blink - delta * 7.0)
	var open := 1.0 - clampf(maxf(sin(_blink * PI), squint * 0.55), 0.0, 0.92)
	for e in _eyes:
		skeleton.set_bone_pose_scale(e, Vector3(1.0, open, 1.0))


func _pose(bone: int, euler: Vector3, offset: Vector3 = Vector3.ZERO) -> void:
	skeleton.set_bone_pose_rotation(bone, Quaternion.from_euler(euler))
	if offset != Vector3.ZERO:
		skeleton.set_bone_pose_position(bone, _rest[bone] + offset)


func _new_tween() -> Tween:
	if _tween and _tween.is_valid():
		_tween.kill()
	# A killed tween can leave a pose half-finished, so reset everything it animates.
	_reset_values()
	_tween = create_tween()
	return _tween


func _reset_values() -> void:
	motion.position = Vector3.ZERO
	motion.rotation = Vector3.ZERO
	motion.scale = Vector3.ONE
	jaw_open = 0.0
	head_pitch = 0.0
	crouch = 0.0
	lean = 0.0
	squint = 0.0
	tail_lash = 0.0
	head_yaw = 0.0
	flash = 0.0


func reset_pose() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	if motion:
		_reset_values()
	fainted = false


## Squash (s < 1 flattens) while keeping volume roughly constant.
func _squash(s: float) -> Vector3:
	var side := 1.0 / sqrt(s)
	return Vector3(side, s, side)


## Stretch along the attack direction (z).
func _stretch(s: float) -> Vector3:
	var side := 1.0 / sqrt(s)
	return Vector3(side, side, s)


## Plays an attack lunge of `reach` metres toward -Z. Returns the contact time.
func attack(style: String, reach: float) -> float:
	var d := maxf(0.2, reach) / model_scale
	var tw := _new_tween()
	match style:
		"bite":
			# Gather weight through the hips and neck, then drive the skull forward.
			# The tail counter-swings so the lunge reads as a whole-body action.
			tw.tween_property(self, "lean", -0.6, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "jaw_open", 1.0, 0.12)
			tw.parallel().tween_property(self, "squint", 1.0, 0.1)
			tw.parallel().tween_property(self, "crouch", 0.22, 0.12)
			tw.parallel().tween_property(self, "head_pitch", 0.28, 0.12)
			tw.parallel().tween_property(self, "tail_lash", -0.35, 0.12)
			tw.parallel().tween_property(motion, "scale", _squash(0.9), 0.12)
			tw.tween_property(motion, "position:z", -d, 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(self, "lean", 0.7, 0.11)
			tw.parallel().tween_property(self, "head_pitch", -0.2, 0.11)
			tw.parallel().tween_property(self, "crouch", 0.04, 0.11)
			tw.parallel().tween_property(self, "tail_lash", 0.5, 0.11)
			tw.parallel().tween_property(motion, "scale", _stretch(1.14), 0.11)
			tw.tween_property(self, "jaw_open", 0.0, 0.05)
			tw.parallel().tween_property(self, "tail_lash", 0.18, 0.05)
			tw.parallel().tween_property(motion, "scale", _squash(0.92), 0.05)
			tw.tween_interval(0.1)
			tw.tween_property(motion, "position:z", 0.0, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "lean", 0.0, 0.32)
			tw.parallel().tween_property(self, "head_pitch", 0.0, 0.28)
			tw.parallel().tween_property(self, "crouch", 0.0, 0.25)
			tw.parallel().tween_property(self, "tail_lash", 0.0, 0.3)
			tw.parallel().tween_property(self, "squint", 0.0, 0.3)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.25)
			return 0.28
		"ram":
			tw.tween_property(motion, "position:z", d * 0.15, 0.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "head_pitch", -0.7, 0.2)
			tw.parallel().tween_property(self, "crouch", 0.6, 0.2)
			tw.parallel().tween_property(self, "squint", 1.0, 0.15)
			tw.parallel().tween_property(motion, "scale", _squash(0.88), 0.2)
			tw.tween_property(motion, "position:z", -d, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(self, "crouch", 0.1, 0.14)
			tw.parallel().tween_property(self, "lean", 0.5, 0.14)
			tw.parallel().tween_property(motion, "scale", _stretch(1.16), 0.14)
			tw.tween_property(motion, "scale", _squash(0.86), 0.06)
			tw.tween_interval(0.08)
			tw.tween_property(motion, "position:z", 0.0, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "head_pitch", 0.0, 0.36)
			tw.parallel().tween_property(self, "lean", 0.0, 0.36)
			tw.parallel().tween_property(self, "squint", 0.0, 0.3)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.3)
			return 0.34
		"pounce":
			tw.tween_property(self, "crouch", 0.9, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "scale", _squash(0.82), 0.14)
			tw.parallel().tween_property(self, "squint", 1.0, 0.12)
			tw.tween_property(self, "crouch", 0.0, 0.06)
			tw.parallel().tween_property(motion, "scale", _stretch(1.18), 0.1)
			tw.parallel().tween_property(motion, "position:z", -d, 0.32)
			tw.parallel().tween_method(_hop, 0.0, 1.0, 0.32)
			tw.parallel().tween_property(self, "jaw_open", 0.9, 0.2)
			tw.parallel().tween_property(self, "lean", 0.5, 0.2)
			tw.tween_property(self, "jaw_open", 0.0, 0.06)
			tw.parallel().tween_property(motion, "scale", _squash(0.86), 0.06)
			tw.tween_interval(0.06)
			tw.tween_property(motion, "position:z", 0.0, 0.38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.3)
			tw.parallel().tween_property(self, "lean", 0.0, 0.3)
			tw.parallel().tween_property(self, "squint", 0.0, 0.3)
			return 0.5
		"tail":
			tw.tween_property(motion, "position:z", -d * 0.55, 0.16)
			tw.parallel().tween_property(self, "tail_lash", 1.0, 0.16)
			tw.parallel().tween_property(self, "squint", 1.0, 0.12)
			tw.tween_property(motion, "rotation:y", PI, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
			tw.tween_interval(0.12)
			tw.tween_property(motion, "rotation:y", TAU, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "position:z", 0.0, 0.32)
			tw.parallel().tween_property(self, "tail_lash", 0.0, 0.32)
			tw.parallel().tween_property(self, "squint", 0.0, 0.3)
			tw.tween_callback(func(): motion.rotation.y = 0.0)
			return 0.34
		"stomp":
			tw.tween_property(motion, "rotation:x", 0.5, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "position:z", -d * 0.4, 0.3)
			tw.parallel().tween_property(self, "jaw_open", 0.8, 0.3)
			tw.parallel().tween_property(self, "head_pitch", 0.5, 0.3)
			tw.parallel().tween_property(motion, "scale", _stretch(1.08), 0.3)
			tw.tween_property(motion, "rotation:x", -0.1, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(motion, "scale", _squash(0.84), 0.1)
			tw.parallel().tween_property(self, "squint", 1.0, 0.08)
			tw.tween_interval(0.16)
			tw.tween_property(motion, "rotation:x", 0.0, 0.25)
			tw.parallel().tween_property(motion, "position:z", 0.0, 0.34)
			tw.parallel().tween_property(self, "jaw_open", 0.0, 0.25)
			tw.parallel().tween_property(self, "head_pitch", 0.0, 0.25)
			tw.parallel().tween_property(self, "squint", 0.0, 0.3)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.25)
			return 0.4
		"breath":
			tw.tween_property(self, "head_pitch", 0.55, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "lean", -0.5, 0.22)
			tw.parallel().tween_property(self, "jaw_open", 0.35, 0.22)
			tw.parallel().tween_property(motion, "scale", _squash(1.06), 0.22)
			tw.tween_property(self, "head_pitch", -0.2, 0.12)
			tw.parallel().tween_property(self, "lean", 0.45, 0.12)
			tw.parallel().tween_property(self, "jaw_open", 1.0, 0.12)
			tw.parallel().tween_property(self, "squint", 1.0, 0.1)
			tw.parallel().tween_property(motion, "position:z", -d * 0.15, 0.12)
			tw.parallel().tween_property(motion, "scale", _stretch(1.08), 0.12)
			tw.tween_interval(0.65)
			tw.tween_property(self, "jaw_open", 0.0, 0.25)
			tw.parallel().tween_property(self, "head_pitch", 0.0, 0.25)
			tw.parallel().tween_property(self, "lean", 0.0, 0.3)
			tw.parallel().tween_property(self, "squint", 0.0, 0.3)
			tw.parallel().tween_property(motion, "position:z", 0.0, 0.3)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.3)
			return 0.34
		"dive":
			tw.tween_property(motion, "position", Vector3(0, 1.4, d * 0.12), 0.26).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "squint", 1.0, 0.2)
			tw.tween_property(motion, "position", Vector3(0, 0.05, -d), 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(motion, "rotation:x", -0.45, 0.16)
			tw.parallel().tween_property(motion, "scale", _stretch(1.2), 0.16)
			tw.tween_property(motion, "scale", _squash(0.85), 0.06)
			tw.tween_interval(0.06)
			tw.tween_property(motion, "position", Vector3.ZERO, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "rotation:x", 0.0, 0.3)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.3)
			tw.parallel().tween_property(self, "squint", 0.0, 0.3)
			return 0.42
		"roar":
			roar()
			return 0.3
		"brace":
			brace()
			return 0.15
	return attack("bite", reach)


## Finishing-blow choreography for this body plan (the battle's finisher
## picks the style; see src/battle/finisher.gd). One tween covering
## anticipation, strike, follow-through and the return to the start mark.
## Returns {"contact": seconds to impact, "total": seconds until at rest}.
func finisher(style: String, reach: float) -> Dictionary:
	var d := maxf(0.2, reach) / model_scale
	var tw := _new_tween()
	match style:
		"maul":
			# Anticipation: sink low and draw back, jaws parting, tail lashing.
			tw.tween_property(self, "crouch", 0.7, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "lean", -0.55, 0.32)
			tw.parallel().tween_property(self, "head_pitch", -0.35, 0.32)
			tw.parallel().tween_property(self, "jaw_open", 0.45, 0.32)
			tw.parallel().tween_property(self, "squint", 1.0, 0.25)
			tw.parallel().tween_property(self, "tail_lash", 0.9, 0.32)
			tw.parallel().tween_property(motion, "scale", _squash(0.86), 0.32)
			tw.parallel().tween_property(motion, "position:z", d * 0.12, 0.32)
			tw.tween_interval(0.12)
			tw.tween_property(self, "jaw_open", 1.0, 0.08)
			# Strike: spring forward, stretched, jaws wide.
			tw.tween_property(motion, "position:z", -d, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(self, "crouch", 0.0, 0.14)
			tw.parallel().tween_property(self, "lean", 0.75, 0.14)
			tw.parallel().tween_property(self, "head_pitch", 0.0, 0.14)
			tw.parallel().tween_property(motion, "scale", _stretch(1.18), 0.14)
			# Contact: the jaws clamp and the body drives into the bite.
			tw.tween_property(self, "jaw_open", 0.12, 0.05)
			tw.parallel().tween_property(motion, "scale", _squash(0.9), 0.05)
			# Follow-through: three hard shakes of the head, then a toss.
			for i in 3:
				var sgn := 1.0 if i % 2 == 0 else -1.0
				tw.tween_property(self, "head_yaw", 0.65 * sgn, 0.09).set_trans(Tween.TRANS_SINE)
				tw.parallel().tween_property(motion, "rotation:z", -0.06 * sgn, 0.09)
				tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.09)
			tw.tween_property(self, "head_yaw", 0.0, 0.08)
			tw.parallel().tween_property(motion, "rotation:z", 0.0, 0.08)
			tw.tween_property(self, "head_pitch", 0.85, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "jaw_open", 0.9, 0.16)
			tw.parallel().tween_property(self, "lean", -0.3, 0.16)
			tw.tween_interval(0.14)
			_settle(tw, 0.45)
			return {"contact": 0.66, "total": 1.81}
		"sickle_leap":
			# Raptor: coil deep, spring in a high arc, land claws-first, two
			# rapid slashes.
			tw.tween_property(self, "crouch", 0.95, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "scale", _squash(0.8), 0.3)
			tw.parallel().tween_property(self, "lean", -0.3, 0.3)
			tw.parallel().tween_property(self, "squint", 1.0, 0.2)
			tw.parallel().tween_property(self, "tail_lash", 0.8, 0.3)
			tw.tween_interval(0.1)
			tw.tween_property(motion, "position:z", -d * 0.85, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			tw.parallel().tween_method(_arc.bind(1.6), 0.0, 1.0, 0.3)
			tw.parallel().tween_property(motion, "rotation:x", -0.35, 0.3)
			tw.parallel().tween_property(motion, "scale", _stretch(1.2), 0.12)
			tw.parallel().tween_property(self, "crouch", 0.0, 0.12)
			tw.parallel().tween_property(self, "jaw_open", 0.8, 0.2)
			tw.tween_property(motion, "scale", _squash(0.8), 0.06)
			tw.parallel().tween_property(motion, "position:z", -d, 0.06)
			tw.parallel().tween_property(motion, "rotation:x", 0.0, 0.06)
			for i in 2:
				var sgn := 1.0 if i % 2 == 0 else -1.0
				tw.tween_property(self, "lean", 0.8 if i == 0 else -0.2, 0.08)
				tw.parallel().tween_property(motion, "rotation:z", 0.08 * sgn, 0.08)
				tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.08)
			tw.tween_interval(0.12)
			_settle(tw, 0.45)
			return {"contact": 0.7, "total": 1.49}
		"sail_crash":
			# Spinosaur: rear up with the sail flared, then crash down jaws
			# first.
			tw.tween_property(motion, "rotation:x", 0.55, 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "position", Vector3(0, 0.3, d * 0.1), 0.4)
			tw.parallel().tween_property(self, "jaw_open", 1.0, 0.4)
			tw.parallel().tween_property(self, "head_pitch", 0.6, 0.4)
			tw.parallel().tween_property(self, "squint", 1.0, 0.3)
			tw.parallel().tween_property(self, "tail_lash", 0.7, 0.4)
			tw.parallel().tween_property(motion, "scale", Vector3(0.95, 1.12, 0.95), 0.4)
			tw.tween_interval(0.15)
			tw.tween_property(motion, "rotation:x", -0.25, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(motion, "position", Vector3(0, 0, -d), 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(self, "head_pitch", -0.3, 0.16)
			tw.parallel().tween_property(self, "lean", 0.6, 0.16)
			tw.parallel().tween_property(motion, "scale", _stretch(1.15), 0.16)
			tw.tween_property(motion, "scale", _squash(0.82), 0.06)
			tw.parallel().tween_property(self, "jaw_open", 0.1, 0.06)
			tw.tween_interval(0.2)
			tw.tween_property(self, "head_pitch", 0.4, 0.15)
			_settle(tw, 0.5)
			return {"contact": 0.71, "total": 1.62}
		"spike_sweep":
			# Stegosaur: wind the body back, then swing the spiked tail through
			# the target and back again.
			tw.tween_property(motion, "rotation:y", -0.5, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "position:z", -d * 0.55, 0.3)
			tw.parallel().tween_property(self, "crouch", 0.4, 0.3)
			tw.parallel().tween_property(self, "squint", 1.0, 0.2)
			tw.parallel().tween_property(self, "tail_lash", 1.0, 0.3)
			tw.tween_property(motion, "rotation:y", PI, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.tween_property(motion, "rotation:y", PI + 0.7, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.tween_property(motion, "rotation:y", PI - 0.6, 0.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			tw.tween_interval(0.1)
			_settle(tw, 0.5)
			return {"contact": 0.48, "total": 1.4}
		"club_spin":
			# Ankylosaur: brace low and turn away, then a full spin that
			# brings the tail club round into the target.
			tw.tween_property(motion, "rotation:y", -0.6, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "position:z", -d * 0.45, 0.35)
			tw.parallel().tween_property(self, "crouch", 0.5, 0.35)
			tw.parallel().tween_property(motion, "scale", _squash(0.9), 0.35)
			tw.parallel().tween_property(self, "squint", 1.0, 0.25)
			tw.parallel().tween_property(self, "tail_lash", 1.0, 0.35)
			tw.tween_property(motion, "rotation:y", PI, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.2)
			tw.tween_property(motion, "rotation:y", TAU - 0.3, 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_method(_arc.bind(0.25), 0.0, 1.0, 0.25)
			tw.tween_property(motion, "rotation:y", TAU, 0.15)
			tw.tween_callback(func(): motion.rotation.y = 0.0)
			tw.tween_interval(0.1)
			_settle(tw, 0.45)
			return {"contact": 0.55, "total": 1.5}
		"horn_toss":
			# Ceratopsian: horns down, paw the ground twice, charge, and toss
			# the target with a heave of the head.
			tw.tween_property(self, "head_pitch", -0.8, 0.12)
			tw.parallel().tween_property(self, "squint", 1.0, 0.12)
			tw.parallel().tween_property(self, "tail_lash", 0.6, 0.12)
			for i in 2:
				tw.tween_property(self, "crouch", 0.5, 0.12).set_trans(Tween.TRANS_SINE)
				tw.parallel().tween_property(motion, "scale", _squash(0.9), 0.12)
				tw.tween_property(self, "crouch", 0.1, 0.12).set_trans(Tween.TRANS_SINE)
				tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.12)
			tw.tween_property(motion, "position:z", -d, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(self, "lean", 0.5, 0.2)
			tw.parallel().tween_property(motion, "scale", _stretch(1.12), 0.2)
			tw.tween_property(self, "head_pitch", 0.9, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "rotation:x", 0.2, 0.16)
			tw.parallel().tween_property(self, "jaw_open", 0.6, 0.16)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.16)
			tw.tween_interval(0.15)
			_settle(tw, 0.5)
			return {"contact": 0.8, "total": 1.61}
		"crest_call":
			# Hadrosaur: a deep breath that swells the chest, then a resonant
			# blast through the crest; the sound wave does the damage.
			tw.tween_property(self, "lean", -0.6, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "head_pitch", 0.9, 0.45)
			tw.parallel().tween_property(self, "jaw_open", 0.3, 0.45)
			tw.parallel().tween_property(motion, "scale", Vector3(1.08, 1.1, 1.08), 0.45)
			tw.parallel().tween_property(self, "squint", 1.0, 0.3)
			tw.tween_interval(0.17)
			tw.tween_property(self, "head_pitch", -0.15, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(self, "lean", 0.5, 0.1)
			tw.parallel().tween_property(self, "jaw_open", 1.0, 0.1)
			tw.parallel().tween_property(motion, "scale", _stretch(1.1), 0.1)
			tw.parallel().tween_property(motion, "position:z", -d * 0.1, 0.1)
			for i in 6:
				tw.tween_property(motion, "rotation:z", 0.03 if i % 2 == 0 else -0.03, 0.09)
			tw.tween_property(motion, "rotation:z", 0.0, 0.01)
			_settle(tw, 0.45)
			return {"release": 0.62, "contact": 0.82, "total": 1.72}
		"dome_charge":
			# Pachycephalosaur: back off with the dome lowered, then a flat-out
			# charge and a headbutt that bounces it back.
			tw.tween_property(motion, "position:z", d * 0.25, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "crouch", 0.5, 0.35)
			tw.parallel().tween_property(self, "head_pitch", -0.9, 0.35)
			tw.parallel().tween_property(self, "squint", 1.0, 0.25)
			tw.parallel().tween_property(motion, "scale", _squash(0.88), 0.35)
			tw.tween_interval(0.1)
			tw.tween_property(motion, "position:z", -d, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(self, "crouch", 0.1, 0.18)
			tw.parallel().tween_property(self, "lean", 0.6, 0.18)
			tw.parallel().tween_property(motion, "scale", _stretch(1.18), 0.18)
			tw.tween_property(motion, "scale", _squash(0.8), 0.05)
			tw.tween_property(motion, "position:z", -d + 0.4 / model_scale, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.12)
			tw.tween_interval(0.1)
			_settle(tw, 0.45)
			return {"contact": 0.63, "total": 1.35}
		"sky_dive":
			# Pterosaur: climb steeply, hang at the top, then dive talons-first
			# and pull up.
			tw.tween_property(motion, "position", Vector3(0, 3.0, d * 0.2), 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "rotation:x", 0.3, 0.5)
			tw.parallel().tween_property(self, "squint", 1.0, 0.3)
			tw.tween_interval(0.12)
			tw.tween_property(motion, "position", Vector3(0, 0.2, -d), 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(motion, "rotation:x", -0.7, 0.18)
			tw.parallel().tween_property(motion, "scale", _stretch(1.25), 0.18)
			tw.parallel().tween_property(self, "jaw_open", 0.9, 0.18)
			tw.tween_property(motion, "scale", _squash(0.85), 0.06)
			tw.parallel().tween_property(motion, "position:y", 0.05, 0.06)
			tw.tween_property(motion, "position", Vector3(0, 1.2, -d * 0.6), 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "rotation:x", 0.25, 0.25)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.2)
			_settle(tw, 0.5)
			return {"contact": 0.8, "total": 1.61}
		"titan_stomp":
			# Sauropod: rear up on the hind legs, then bring the forelegs down
			# with the whole body's weight; the ground shakes.
			tw.tween_property(motion, "rotation:x", 0.45, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "position", Vector3(0, 0.5, -d * 0.25), 0.55)
			tw.parallel().tween_property(self, "head_pitch", 0.5, 0.55)
			tw.parallel().tween_property(self, "jaw_open", 0.8, 0.55)
			tw.parallel().tween_property(self, "tail_lash", 0.6, 0.55)
			tw.parallel().tween_property(self, "squint", 1.0, 0.4)
			tw.tween_interval(0.2)
			tw.tween_property(motion, "rotation:x", -0.08, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(motion, "position", Vector3(0, 0, -d * 0.6), 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(self, "head_pitch", -0.2, 0.16)
			tw.tween_property(motion, "scale", _squash(0.82), 0.06)
			tw.parallel().tween_property(self, "jaw_open", 0.2, 0.06)
			for i in 3:
				tw.tween_property(motion, "rotation:z", 0.03 if i % 2 == 0 else -0.03, 0.06)
			tw.tween_property(motion, "rotation:z", 0.0, 0.01)
			_settle(tw, 0.55)
			return {"contact": 0.91, "total": 1.7}
	var t := attack("bite", reach)
	return {"contact": t, "total": t + 0.6}


## Eases every finisher value back to rest and the body back to its mark.
func _settle(tw: Tween, dur: float) -> void:
	tw.tween_property(motion, "position", Vector3.ZERO, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(motion, "rotation", Vector3.ZERO, dur)
	tw.parallel().tween_property(motion, "scale", Vector3.ONE, dur * 0.8)
	for v in ["lean", "crouch", "head_pitch", "jaw_open", "squint", "tail_lash", "head_yaw"]:
		tw.parallel().tween_property(self, v, 0.0, dur)


## How far back (local units) a knockdown carries the body; lets a camera
## frame where it will land.
func knockback_distance(kind: String) -> float:
	var back := clampf(1.6 / model_scale, 0.8, 2.2)
	return {"thrown": back, "launched": back * 1.2}.get(kind, back * 0.4)


## Reaction to a finishing blow, ending in the fainted pose. `kind`:
##   "thrown"   gripped and shaken for `hold` seconds, then flung aside
##   "launched" tossed up and back, lands on its side
##   "crushed"  slammed flat, then topples
## Returns the time until it is down.
func knockdown(kind: String, hold: float = 0.0) -> float:
	var tw := _new_tween()
	flash = 1.0
	squint = 1.0
	jaw_open = 0.6
	tw.tween_property(self, "flash", 0.0, 0.3).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var back := knockback_distance("thrown")
	var t := 0.0
	match kind:
		"thrown":
			tw.parallel().tween_property(motion, "scale", _squash(0.86), 0.06)
			var steps := maxi(1, int(round(hold / 0.09)))
			for i in steps:
				var sgn := 1.0 if i % 2 == 0 else -1.0
				tw.tween_property(motion, "rotation:y", 0.22 * sgn, 0.09).set_trans(Tween.TRANS_SINE)
				tw.parallel().tween_property(motion, "rotation:z", 0.1 * sgn, 0.09)
			tw.tween_property(motion, "rotation:y", 0.0, 0.05)
			tw.tween_property(motion, "position:z", back, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_method(func(v: float): motion.position.y = sin(v * PI) * 0.55, 0.0, 1.0, 0.42)
			tw.parallel().tween_property(motion, "rotation:z", 1.45, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.2)
			t = 0.06 + steps * 0.09 + 0.05 + 0.42
		"launched":
			tw.parallel().tween_property(motion, "scale", _squash(0.8), 0.06)
			tw.tween_property(motion, "position:z", back * 1.2, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_method(func(v: float): motion.position.y = sin(v * PI) * 1.4, 0.0, 1.0, 0.6)
			tw.parallel().tween_property(motion, "rotation:x", -0.5, 0.3)
			tw.parallel().tween_property(motion, "rotation:z", 1.45, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(motion, "scale", _stretch(1.1), 0.2)
			tw.tween_property(motion, "rotation:x", 0.0, 0.2)
			tw.parallel().tween_property(motion, "scale", _squash(0.9), 0.08)
			t = 0.06 + 0.6
		_:  # crushed
			tw.parallel().tween_property(motion, "scale", _squash(0.62), 0.07).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "position:y", -0.1 * height, 0.07)
			tw.tween_interval(0.18)
			tw.tween_property(motion, "scale", _squash(0.9), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(motion, "position:z", back * 0.4, 0.3)
			tw.tween_property(motion, "rotation:z", 1.45, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
			t = 0.07 + 0.18 + 0.18 + 0.5
	# Down: the same resting pose as defeat().
	tw.tween_property(motion, "position:y", -0.08 * height, 0.25)
	tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.25)
	tw.parallel().tween_property(self, "jaw_open", 0.5, 0.25)
	tw.parallel().tween_property(self, "squint", 1.8, 0.25)
	tw.parallel().tween_property(self, "head_pitch", -0.3, 0.25)
	tw.tween_callback(func(): fainted = true)
	return t + 0.25


## Jumps straight to the knocked-down pose (a skipped finisher).
func lie_down() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_reset_values()
	motion.position = Vector3(0, -0.08 * height, knockback_distance("thrown") * 0.6)
	motion.rotation.z = 1.45
	jaw_open = 0.5
	squint = 1.8
	head_pitch = -0.3
	fainted = true


## Vertical arc for leaps (tween_method with the height bound).
func _arc(v: float, h: float) -> void:
	motion.position.y = sin(v * PI) * h


func _hop(v: float) -> void:
	motion.position.y = sin(v * PI) * 0.9


func roar() -> float:
	var tw := _new_tween()
	tw.tween_property(self, "lean", -0.35, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "head_pitch", 0.75, 0.22)
	tw.parallel().tween_property(self, "jaw_open", 1.0, 0.22)
	tw.parallel().tween_property(self, "squint", 1.0, 0.2)
	tw.parallel().tween_property(motion, "scale", _stretch(0.94) * Vector3(1, 1.06, 1), 0.22)
	tw.parallel().tween_property(self, "tail_lash", 0.6, 0.22)
	for i in 5:
		tw.tween_property(motion, "rotation:z", 0.035 if i % 2 == 0 else -0.035, 0.06)
	tw.tween_property(motion, "rotation:z", 0.0, 0.06)
	tw.tween_property(self, "head_pitch", 0.0, 0.26)
	tw.parallel().tween_property(self, "lean", 0.0, 0.26)
	tw.parallel().tween_property(self, "jaw_open", 0.0, 0.26)
	tw.parallel().tween_property(self, "squint", 0.0, 0.26)
	tw.parallel().tween_property(self, "tail_lash", 0.0, 0.26)
	tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.26)
	return 0.9


func brace() -> float:
	var tw := _new_tween()
	tw.tween_property(self, "crouch", 0.85, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "head_pitch", -0.45, 0.14)
	tw.parallel().tween_property(self, "squint", 1.0, 0.14)
	tw.parallel().tween_property(motion, "scale", _squash(0.9), 0.14)
	tw.tween_interval(0.5)
	tw.tween_property(self, "crouch", 0.0, 0.25)
	tw.parallel().tween_property(self, "head_pitch", 0.0, 0.25)
	tw.parallel().tween_property(self, "squint", 0.0, 0.25)
	tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.25)
	return 0.9


func hit(strength: float = 1.0) -> float:
	var tw := _new_tween()
	flash = 0.9
	squint = 1.0
	# a two-frame white pop, then the element effects read on the body
	tw.tween_property(self, "flash", 0.0, 0.14).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(motion, "position:z", 0.35 * strength / model_scale, 0.07).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(motion, "rotation:z", 0.12 * strength, 0.07)
	tw.parallel().tween_property(self, "head_pitch", 0.5 * strength, 0.07)
	tw.parallel().tween_property(self, "lean", -0.5 * strength, 0.07)
	tw.parallel().tween_property(self, "jaw_open", 0.5, 0.07)
	tw.parallel().tween_property(motion, "scale", _squash(0.88), 0.07)
	tw.tween_property(motion, "rotation:z", -0.07 * strength, 0.08)
	tw.parallel().tween_property(motion, "scale", _squash(1.06), 0.08)
	tw.tween_property(motion, "rotation:z", 0.0, 0.1)
	tw.parallel().tween_property(motion, "position:z", 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "head_pitch", 0.0, 0.3)
	tw.parallel().tween_property(self, "lean", 0.0, 0.3)
	tw.parallel().tween_property(self, "jaw_open", 0.0, 0.25)
	tw.parallel().tween_property(self, "squint", 0.0, 0.35)
	tw.parallel().tween_property(motion, "scale", Vector3.ONE, 0.2)
	return 0.4


func stagger() -> float:
	var tw := _new_tween()
	squint = 0.7
	tw.tween_property(motion, "position:z", 0.18 / model_scale, 0.1)
	tw.parallel().tween_property(self, "head_pitch", -0.35, 0.1)
	tw.tween_property(motion, "position:z", 0.0, 0.25)
	tw.parallel().tween_property(self, "head_pitch", 0.0, 0.25)
	tw.parallel().tween_property(self, "squint", 0.0, 0.25)
	return 0.35


func defeat() -> float:
	var tw := _new_tween()
	tw.tween_property(self, "jaw_open", 0.5, 0.3)
	tw.parallel().tween_property(self, "squint", 1.8, 0.3)
	tw.parallel().tween_property(self, "head_pitch", 0.4, 0.2)
	tw.tween_property(motion, "rotation:z", 1.45, 0.7).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(motion, "position:y", -0.08 * height, 0.7)
	tw.parallel().tween_property(self, "head_pitch", -0.3, 0.7)
	tw.tween_callback(func(): fainted = true)
	return 0.9


func victory() -> float:
	var tw := _new_tween()
	for i in 2:
		tw.tween_property(motion, "position:y", 0.4, 0.15).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(motion, "scale", _stretch(0.92) * Vector3(1, 1.1, 1), 0.15)
		tw.tween_property(motion, "position:y", 0.0, 0.15).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(motion, "scale", _squash(0.88), 0.15)
	tw.tween_property(motion, "scale", Vector3.ONE, 0.1)
	tw.tween_property(self, "head_pitch", 0.8, 0.22)
	tw.parallel().tween_property(self, "lean", -0.35, 0.22)
	tw.parallel().tween_property(self, "jaw_open", 1.0, 0.22)
	tw.parallel().tween_property(self, "squint", 1.0, 0.2)
	tw.parallel().tween_property(self, "tail_lash", 0.7, 0.22)
	tw.tween_interval(0.5)
	tw.tween_property(self, "head_pitch", 0.0, 0.3)
	tw.parallel().tween_property(self, "lean", 0.0, 0.3)
	tw.parallel().tween_property(self, "jaw_open", 0.0, 0.3)
	tw.parallel().tween_property(self, "squint", 0.0, 0.3)
	tw.parallel().tween_property(self, "tail_lash", 0.0, 0.3)
	return 1.6


func enter() -> float:
	var tw := _new_tween()
	motion.scale = Vector3.ONE * 0.05
	flash = 1.0
	tw.tween_property(motion, "scale", Vector3.ONE, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "flash", 0.0, 0.7)
	return 0.6


func materialize(duration: float = 2.0) -> float:
	var tw := _new_tween()
	motion.scale = Vector3.ONE * 0.02
	flash = 1.0
	tw.tween_property(motion, "scale", Vector3.ONE, duration * 0.6).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "flash", 0.0, duration)
	tw.tween_callback(roar)
	return duration


func _bone_global(bone: int) -> Transform3D:
	return skeleton.global_transform * skeleton.get_bone_global_pose(bone)


func mouth_position() -> Vector3:
	if skeleton and _jaw >= 0:
		return _bone_global(_jaw) * _mouth_offset
	return global_position + Vector3.UP * height


func center_position() -> Vector3:
	if skeleton and _spine >= 0:
		return _bone_global(_spine).origin
	return global_position + Vector3.UP * height * 0.5
