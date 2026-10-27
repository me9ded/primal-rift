extends RefCounted
## Anime-arcade battle effects. Every element has its own finisher (fire
## tongues, a water crown, swirling leaves, branching lightning, erupting
## rock or ice spikes), shared by impact starbursts, shockwave rings, cel
## dust puffs, wind-up energy pillars and motion trails. Each spawn frees
## itself. CPUParticles3D keeps the cost predictable on integrated GPUs.

const DataDB = preload("res://src/core/data_db.gd")
const FX := preload("res://assets/shaders/vfx.gdshader")
const PUFF := preload("res://assets/shaders/vfx_puff.gdshader")

static var quality := 1.0  # scales particle counts (graphics setting)
static var reduced := false  # reduced-effects setting: dimmer flashes
static var _mats: Dictionary = {}
static var _meshes: Dictionary = {}

## core, main and fade colours per element.
const STYLE := {
	"flame":   {"colors": [Color(1.0, 0.96, 0.6), Color(1.0, 0.5, 0.12), Color(0.9, 0.15, 0.05, 0.0)], "gravity": Vector3(0, 3.5, 0), "speed": 3.5, "size": 0.32},
	"tide":    {"colors": [Color(0.9, 1.0, 1.0), Color(0.3, 0.75, 1.0), Color(0.1, 0.35, 0.9, 0.0)], "gravity": Vector3(0, -9.0, 0), "speed": 5.0, "size": 0.24},
	"thunder": {"colors": [Color(1.0, 1.0, 0.9), Color(1.0, 0.88, 0.25), Color(0.45, 0.55, 1.0, 0.0)], "gravity": Vector3.ZERO, "speed": 7.0, "size": 0.22},
	"stone":   {"colors": [Color(1.0, 0.9, 0.7), Color(0.85, 0.6, 0.3), Color(0.5, 0.35, 0.2, 0.0)], "gravity": Vector3(0, -12.0, 0), "speed": 5.5, "size": 0.26},
	"nature":  {"colors": [Color(0.9, 1.0, 0.6), Color(0.4, 0.9, 0.3), Color(0.1, 0.5, 0.2, 0.0)], "gravity": Vector3(0, -1.2, 0), "speed": 3.0, "size": 0.26},
	"frost":   {"colors": [Color(1.0, 1.0, 1.0), Color(0.6, 0.9, 1.0), Color(0.4, 0.6, 1.0, 0.0)], "gravity": Vector3(0, -2.0, 0), "speed": 4.0, "size": 0.22},
	"none":    {"colors": [Color(1, 1, 1), Color(1.0, 0.92, 0.7), Color(0.8, 0.7, 0.5, 0.0)], "gravity": Vector3(0, -4.0, 0), "speed": 3.5, "size": 0.2},
	"rift":    {"colors": [Color(1.0, 0.9, 1.0), Color(0.75, 0.45, 1.0), Color(0.35, 0.15, 0.8, 0.0)], "gravity": Vector3(0, 1.5, 0), "speed": 3.0, "size": 0.22},
	"heal":    {"colors": [Color(0.95, 1.0, 0.9), Color(0.5, 1.0, 0.6), Color(0.2, 0.8, 0.4, 0.0)], "gravity": Vector3(0, 2.5, 0), "speed": 1.2, "size": 0.2},
	"dust":    {"colors": [Color(0.96, 0.9, 0.78, 0.9), Color(0.86, 0.78, 0.64, 0.7), Color(0.8, 0.72, 0.6, 0.0)], "gravity": Vector3(0, 0.6, 0), "speed": 2.0, "size": 0.5},
}


static func _style(element: String) -> Dictionary:
	return STYLE.get(element, STYLE.none)


static func color(element: String) -> Color:
	return _style(element).colors[1]


# ------------------------------------------------------------- resources

static func _quad() -> Mesh:
	if not _meshes.has("quad"):
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		_meshes["quad"] = q
	return _meshes["quad"]


static func _mesh(kind: String) -> Mesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var m: Mesh
	match kind:
		"shard":
			var p := PrismMesh.new()
			p.size = Vector3(0.35, 1.0, 0.3)
			m = p
		"spike":
			var c := CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 5
			c.rings = 1
			m = c
		"leaf":
			var q := QuadMesh.new()
			q.size = Vector2(0.55, 1.0)
			m = q
		"pillar":
			var cy := CylinderMesh.new()
			cy.top_radius = 1.0
			cy.bottom_radius = 1.0
			cy.height = 1.0
			cy.radial_segments = 24
			cy.rings = 1
			cy.cap_top = false
			cy.cap_bottom = false
			m = cy
		"disc":
			var pl := PlaneMesh.new()
			pl.size = Vector2(2, 2)
			m = pl
	_meshes[kind] = m
	return m


## Additive sprite material for `shape` (see vfx.gdshader).
static func _fx(shape: int, billboard: bool = true, keep_y: bool = false, energy: float = 1.6) -> ShaderMaterial:
	var key := "fx_%d_%s_%s_%.1f" % [shape, billboard, keep_y, energy]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = FX
	m.set_shader_parameter("shape", shape)
	m.set_shader_parameter("billboard", billboard)
	m.set_shader_parameter("keep_y", keep_y)
	m.set_shader_parameter("energy", energy)
	_mats[key] = m
	return m


static func _solid(kind: String) -> Material:
	var key := "solid_" + kind
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if kind == "leaf":
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_mats[key] = m
	return m


static func _puff_mat() -> Material:
	if not _mats.has("puff"):
		var m := ShaderMaterial.new()
		m.shader = PUFF
		_mats["puff"] = m
	return _mats["puff"]


static func _gradient(colors: Array) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	g.colors = PackedColorArray(colors)
	return g


static func _scale_curve(pop: bool) -> Curve:
	var c := Curve.new()
	if pop:
		c.add_point(Vector2(0.0, 0.3))
		c.add_point(Vector2(0.15, 1.0))
		c.add_point(Vector2(1.0, 0.0))
	else:
		c.add_point(Vector2(0.0, 1.0))
		c.add_point(Vector2(1.0, 0.2))
	return c


static func _particles(parent: Node, pos: Vector3, element: String, amount: int, lifetime: float, mesh: Mesh = null, mat: Material = null) -> CPUParticles3D:
	var st := _style(element)
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = maxi(4, int(amount * quality))
	p.lifetime = lifetime
	p.explosiveness = 0.9
	p.mesh = mesh if mesh else _quad()
	p.material_override = mat if mat else _fx(0)
	p.color_ramp = _gradient(st.colors)
	p.gravity = st.gravity
	p.scale_amount_min = st.size * 0.6
	p.scale_amount_max = st.size * 1.4
	p.scale_amount_curve = _scale_curve(false)
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	parent.get_tree().create_timer(lifetime + 0.4).timeout.connect(p.queue_free)
	return p


## One-shot sprite that pops in and fades (impact stars, flashes, rings).
static func _sprite(parent: Node, pos: Vector3, shape: int, col: Color, size: float, life: float, billboard: bool = true, rot: Vector3 = Vector3.ZERO, grow: float = 1.4) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _quad() if billboard else _mesh("disc")
	var m: ShaderMaterial = _fx(shape, billboard).duplicate()
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("seed", randf() * 6.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos
	mi.rotation = rot
	var s0 := size * 0.35
	mi.scale = Vector3.ONE * s0
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * size, life * 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(mi, "scale", Vector3.ONE * size * grow, life * 0.7)
	tw.parallel().tween_method(func(a: float): m.set_shader_parameter("tint", Color(col, a)), 1.0, 0.0, life * 0.7)
	tw.tween_callback(mi.queue_free)
	return mi


# ------------------------------------------------------------- building blocks

## Radial burst at an impact point: starburst flash, sparks, shockwave.
static func burst(parent: Node, pos: Vector3, element: String, intensity: float = 1.0) -> void:
	var st := _style(element)
	_sprite(parent, pos, 1, Color(st.colors[1]).lerp(Color.WHITE, 0.25), 2.2 * intensity, 0.3)
	_sprite(parent, pos, 0, Color(st.colors[1]) * 0.7, 2.0 * intensity, 0.35)
	var p := _particles(parent, pos, element, int(30 * intensity), 0.6, _quad(), _fx(5))
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = st.speed * 0.6 * intensity
	p.initial_velocity_max = st.speed * 1.4 * intensity
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.2
	p.scale_amount_curve = _scale_curve(true)
	_flash_light(parent, pos, Color(st.colors[1]), 1.4 * intensity, 0.25)
	ring(parent, Vector3(pos.x, 0.18, pos.z), element, 1.8 * intensity)


## Speed lines radiating from an impact, drawn as velocity-aligned streaks.
static func streaks(parent: Node, pos: Vector3, element: String, intensity: float = 1.0) -> void:
	var st := _style(element)
	var p := _particles(parent, pos, element, int(16 * intensity), 0.28, _quad(), _fx(3, false))
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 9.0
	p.initial_velocity_max = 14.0
	p.gravity = Vector3.ZERO
	p.particle_flag_align_y = true
	p.scale_amount_min = 0.5
	p.scale_amount_max = 0.9
	p.color_ramp = _gradient([Color.WHITE, st.colors[0], Color(st.colors[1], 0.0)])


## A stream of particles from `from` toward `to`, used for breath attacks.
static func stream(parent: Node, from: Vector3, to: Vector3, element: String, duration: float = 0.6) -> void:
	var st := _style(element)
	var shape := 5 if element in ["thunder", "frost"] else 0
	var p := _particles(parent, from, element, 90, 0.45, _quad(), _fx(shape))
	p.one_shot = false
	p.explosiveness = 0.0
	var dir := (to - from)
	var dist := dir.length()
	p.direction = dir.normalized()
	p.spread = 8.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = dist / 0.42
	p.initial_velocity_max = dist / 0.32
	p.scale_amount_min = st.size * 1.2
	p.scale_amount_max = st.size * 3.0
	p.scale_amount_curve = _scale_curve(true)
	# _particles frees the node after lifetime + 0.4 s, which is after this stop call.
	parent.get_tree().create_timer(minf(duration, 0.85)).timeout.connect(p.set.bind("emitting", false))
	_sprite(parent, from, 0, st.colors[0], 1.4, 0.5)


## Expanding flat shockwave ring on the ground.
static func ring(parent: Node, pos: Vector3, element: String, radius: float = 2.0) -> void:
	var st := _style(element)
	var mi := _sprite(parent, pos, 2, st.colors[1], radius, 0.45, false, Vector3.ZERO, 1.6)
	mi.material_override.set_shader_parameter("ring_width", 0.08)


## Branching lightning from the sky onto `pos`.
static func bolt(parent: Node, pos: Vector3) -> void:
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = pos
	var core := _fx(3, false, false, 3.0).duplicate()
	core.set_shader_parameter("tint", Color(1.0, 0.98, 0.75))
	var glow := _fx(3, false, false, 1.5).duplicate()
	glow.set_shader_parameter("tint", Color(1.0, 0.8, 0.25))
	var pts := [Vector3(randf_range(-0.6, 0.6), 8.0, randf_range(-0.6, 0.6))]
	while pts[-1].y > 0.1:
		var last: Vector3 = pts[-1]
		pts.append(Vector3(last.x * 0.5 + randf_range(-0.55, 0.55), maxf(0.0, last.y - randf_range(0.7, 1.4)), last.z * 0.5 + randf_range(-0.4, 0.4)))
	for i in pts.size() - 1:
		_bolt_segment(root, pts[i], pts[i + 1], 0.16, core, glow)
		if i > 1 and randf() < 0.45:
			var b: Vector3 = pts[i] + Vector3(randf_range(-1.2, 1.2), -randf_range(0.6, 1.4), randf_range(-0.6, 0.6))
			_bolt_segment(root, pts[i], b, 0.09, core, glow)
	_sprite(parent, pos + Vector3.UP * 0.2, 1, Color(1, 0.9, 0.4), 2.6, 0.3)
	_flash_light(parent, pos + Vector3.UP, Color(1.0, 0.95, 0.6), 3.0, 0.2)
	var tw := root.create_tween()
	tw.tween_property(root, "visible", false, 0.0).set_delay(0.08)
	tw.tween_property(root, "visible", true, 0.0).set_delay(0.05)
	tw.tween_interval(0.12)
	tw.tween_callback(root.queue_free)


static func _bolt_segment(root: Node3D, a: Vector3, b: Vector3, width: float, core: Material, glow: Material) -> void:
	for layer in [[glow, width * 3.0], [core, width]]:
		var mi := MeshInstance3D.new()
		mi.mesh = _quad()
		mi.material_override = layer[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		var mid := (a + b) * 0.5
		var up := (b - a).normalized()
		var side := up.cross(Vector3(0, 0, 1)).normalized()
		if side.length() < 0.1:
			side = Vector3.RIGHT
		mi.transform = Transform3D(Basis(side * float(layer[1]), up * a.distance_to(b), side.cross(up)), mid)


## Soft aura rising around a dinosaur (buffs, heals, charging).
static func aura(parent: Node, pos: Vector3, element: String, radius: float = 1.0) -> void:
	var p := _particles(parent, pos, element, 46, 1.0, _quad(), _fx(5))
	p.explosiveness = 0.15
	p.direction = Vector3.UP
	p.spread = 12.0
	p.gravity = Vector3(0, 2.5, 0)
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.8
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = radius
	p.emission_ring_inner_radius = radius * 0.7
	p.emission_ring_height = 0.1
	p.scale_amount_curve = _scale_curve(true)
	_sprite(parent, Vector3(pos.x, 0.18, pos.z), 2, color(element), radius * 1.6, 0.8, false, Vector3.ZERO, 1.2)


## Signature wind-up: a spinning ground glyph and a pillar of element light
## around the attacker, plus rising sparks. Lasts about `dur` seconds.
static func windup(parent: Node, pos: Vector3, element: String, radius: float = 1.6, dur: float = 0.9) -> void:
	var st := _style(element)
	var ground := Vector3(pos.x, 0.17, pos.z)
	var glyph := _sprite(parent, ground, 2, st.colors[1], radius * 1.3, dur, false, Vector3.ZERO, 1.05)
	glyph.material_override.set_shader_parameter("ring_width", 0.05)
	var inner := _sprite(parent, ground, 1, st.colors[0], radius * 1.1, dur, false, Vector3.ZERO, 1.1)
	inner.create_tween().tween_property(inner, "rotation:y", TAU, dur)
	var pil := MeshInstance3D.new()
	pil.mesh = _mesh("pillar")
	var pm: ShaderMaterial = _fx(3, false, false, 1.2).duplicate()
	pm.set_shader_parameter("tint", Color(st.colors[1], 0.8))
	pil.material_override = pm
	pil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(pil)
	pil.global_position = ground + Vector3.UP * 2.0
	pil.scale = Vector3(radius * 0.2, 4.0, radius * 0.2)
	var tw := pil.create_tween()
	tw.tween_property(pil, "scale", Vector3(radius, 4.0, radius), dur * 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(dur * 0.35)
	tw.tween_property(pil, "scale", Vector3(radius * 0.05, 6.0, radius * 0.05), dur * 0.3).set_ease(Tween.EASE_IN)
	tw.tween_callback(pil.queue_free)
	var p := _particles(parent, ground, element, 60, dur, _quad(), _fx(3, false))
	p.explosiveness = 0.0
	p.direction = Vector3.UP
	p.spread = 4.0
	p.gravity = Vector3(0, 6.0, 0)
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 6.0
	p.particle_flag_align_y = true
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = radius
	p.emission_ring_inner_radius = radius * 0.5
	p.emission_ring_height = 0.1
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.6
	_flash_light(parent, ground + Vector3.UP * 1.5, st.colors[1], 3.0, dur)


## Element-coloured streaks left behind a lunging dinosaur.
static func trail(parent: Node, follow: Node3D, element: String, dur: float = 0.35) -> void:
	var st := _style(element)
	var p := CPUParticles3D.new()
	p.amount = maxi(8, int(36 * quality))
	p.lifetime = 0.3
	p.local_coords = false
	p.mesh = _quad()
	p.material_override = _fx(0)
	p.color_ramp = _gradient([Color(st.colors[0], 0.8), Color(st.colors[1], 0.5), Color(st.colors[2], 0.0)])
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.0
	p.initial_velocity_max = 0.3
	p.scale_amount_min = 0.5
	p.scale_amount_max = 0.9
	p.scale_amount_curve = _scale_curve(false)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.35
	follow.add_child(p)
	p.position = Vector3(0, 1.0, 0)
	p.emitting = true
	follow.get_tree().create_timer(dur).timeout.connect(p.set.bind("emitting", false))
	follow.get_tree().create_timer(dur + 0.5).timeout.connect(p.queue_free)


## Cel-shaded dust puffs rolling out along the ground.
static func dust(parent: Node, pos: Vector3, amount: float = 1.0) -> void:
	var p := _particles(parent, Vector3(pos.x, 0.25, pos.z), "dust", int(14 * amount), 0.9, _quad(), _puff_mat())
	p.direction = Vector3.UP
	p.spread = 85.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 2.6
	p.gravity = Vector3(0, -0.5, 0)
	p.damping_min = 2.0
	p.damping_max = 3.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.4
	p.scale_amount_min = 0.5 * amount
	p.scale_amount_max = 1.0 * amount
	p.scale_amount_curve = _scale_curve(true)


static func _flash_light(parent: Node, pos: Vector3, col: Color, energy: float, duration: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy * (0.35 if reduced else 1.0)
	l.omni_range = 5.5
	l.shadow_enabled = false
	parent.add_child(l)
	l.global_position = pos
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, duration)
	tw.tween_callback(l.queue_free)


# ------------------------------------------------------------- finishers

static func _flames(parent: Node, pos: Vector3, intensity: float) -> void:
	var p := _particles(parent, pos, "flame", int(22 * intensity), 0.55, _quad(), _fx(4, true, true, 2.0))
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 4.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.45
	p.scale_amount_min = 0.7 * intensity
	p.scale_amount_max = 1.4 * intensity
	p.scale_amount_curve = _scale_curve(true)
	var embers := _particles(parent, pos, "flame", int(26 * intensity), 1.0, _quad(), _fx(5))
	embers.direction = Vector3.UP
	embers.spread = 60.0
	embers.initial_velocity_min = 2.0
	embers.initial_velocity_max = 5.0
	embers.scale_amount_min = 0.08
	embers.scale_amount_max = 0.18


static func _splash(parent: Node, pos: Vector3, intensity: float) -> void:
	var crown := _particles(parent, Vector3(pos.x, 0.3, pos.z), "tide", int(40 * intensity), 0.8, _quad(), _fx(0))
	crown.direction = Vector3.UP
	crown.spread = 28.0
	crown.initial_velocity_min = 4.5
	crown.initial_velocity_max = 7.5
	crown.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	crown.emission_ring_axis = Vector3.UP
	crown.emission_ring_radius = 0.9
	crown.emission_ring_inner_radius = 0.6
	crown.emission_ring_height = 0.05
	_sprite(parent, Vector3(pos.x, 0.2, pos.z), 2, Color(0.85, 0.97, 1.0), 2.4 * intensity, 0.6, false)
	_sprite(parent, pos, 0, Color(0.6, 0.9, 1.0), 2.2 * intensity, 0.4)


static func _leaves(parent: Node, pos: Vector3, intensity: float) -> void:
	var p := _particles(parent, pos, "nature", int(26 * intensity), 1.1, _mesh("leaf"), _solid("leaf"))
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 2.5
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0, -2.0, 0)
	p.orbit_velocity_min = 0.6
	p.orbit_velocity_max = 1.2
	p.angular_velocity_min = -540.0
	p.angular_velocity_max = 540.0
	p.scale_amount_min = 0.2
	p.scale_amount_max = 0.36
	p.color_ramp = _gradient([Color(0.75, 1.0, 0.45), Color(0.3, 0.8, 0.25), Color(0.2, 0.6, 0.2, 0.0)])


static func _spikes(parent: Node, pos: Vector3, element: String, intensity: float) -> void:
	var st := _style(element)
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = Vector3(pos.x, 0.0, pos.z)
	var m := StandardMaterial3D.new()
	m.albedo_color = st.colors[1] if element == "frost" else Color(0.72, 0.56, 0.38)
	m.emission_enabled = element == "frost"
	m.emission = Color(0.4, 0.75, 1.0)
	m.emission_energy_multiplier = 0.6
	m.roughness = 0.3 if element == "frost" else 1.0
	if element == "frost":
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = 0.85
	var n := int(7 * intensity) + 2
	for i in n:
		var a := TAU * i / n + randf_range(-0.2, 0.2)
		var r := randf_range(0.5, 1.3)
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh("spike")
		mi.material_override = m
		root.add_child(mi)
		var h := randf_range(0.8, 1.6) * intensity
		mi.position = Vector3(cos(a) * r, -h, sin(a) * r)
		mi.rotation = Vector3(randf_range(-0.35, 0.35), randf() * TAU, randf_range(-0.35, 0.35))
		mi.scale = Vector3(0.45, h, 0.45)
		var tw := mi.create_tween()
		tw.tween_interval(randf_range(0.0, 0.08))
		tw.tween_property(mi, "position:y", h * 0.45, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_interval(0.45)
		tw.tween_property(mi, "position:y", -h, 0.25).set_ease(Tween.EASE_IN)
	parent.get_tree().create_timer(1.0).timeout.connect(root.queue_free)
	if element == "stone":
		dust(parent, pos, 1.2 * intensity)
	else:
		var p := _particles(parent, pos, "frost", int(30 * intensity), 1.0, _quad(), _fx(5))
		p.direction = Vector3.UP
		p.spread = 180.0
		p.initial_velocity_min = 1.0
		p.initial_velocity_max = 3.0
		p.scale_amount_min = 0.12
		p.scale_amount_max = 0.28


## Full elemental hit: burst, speed lines and the element's own finisher.
static func element_hit(parent: Node, pos: Vector3, element: String, intensity: float = 1.0) -> void:
	burst(parent, pos, element, intensity)
	streaks(parent, pos, element, intensity)
	match element:
		"flame":
			_flames(parent, pos, intensity)
		"tide":
			_splash(parent, pos, intensity)
		"nature":
			_leaves(parent, pos, intensity)
		"thunder":
			bolt(parent, pos)
		"stone", "frost":
			_spikes(parent, pos, element, intensity)
