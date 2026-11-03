extends RefCounted
## Battle arenas built from forged props: a carved stone platform with rune
## inlays, standing stones, ruins, a cliff backdrop and layered vegetation.
## Themes without a forged set return false so the caller can fall back.

const PropKit = preload("res://src/visual/prop_kit.gd")
const EnvKit = preload("res://src/world/env_kit.gd")
const FLOOR := preload("res://assets/shaders/arena_floor.gdshader")

const RADIUS := 8.6
const SETS := {
	"basin": {
		"stone_a": Color("b09b78"), "stone_b": Color("8f7c5e"), "grout": Color("4a4436"), "moss": Color("4f9a36"),
		"rune": Color("7fe6ff"), "cliff_arc": [200.0, 340.0], "water": Vector3(-17, 0.05, -6),
	},
	"mesa": {
		"stone_a": Color("e0b484"), "stone_b": Color("c89464"), "grout": Color("6a3e26"), "moss": Color("d9b06a"),
		"rune": Color("ffd24a"), "cliff_arc": [190.0, 350.0], "flora": 0.45,
		"extras": [["mesa_hoodoo", 5, 15.0, 26.0, 5.0, 0.8, 1.3]],
	},
	"caldera": {
		"stone_a": Color("5a4c4a"), "stone_b": Color("463a3a"), "grout": Color("ff7a2a"), "moss": Color("8e8580"),
		"rune": Color("ff8a2a"), "cliff_arc": [190.0, 350.0], "flora": 0.3, "lava": Vector3(17, 0.05, -7),
		"extras": [["caldera_basalt", 9, 11.0, 24.0, 2.6, 0.8, 1.4], ["caldera_vent", 3, 12.0, 20.0, 4.0, 0.85, 1.1]],
	},
	"station": {
		"stone_a": Color("cbc2ab"), "stone_b": Color("aea58b"), "grout": Color("6b6555"), "moss": Color("5aa83c"),
		"rune": Color("c58cff"), "cliff_arc": [200.0, 340.0],
	},
}


static func supports(theme_id: String) -> bool:
	return SETS.has(theme_id) and PropKit.has(EnvKit.prop_name(EnvKit.theme(theme_id), "tree_broad_a"))


## Builds the platform and set dressing under `parent`. Returns the floor
## material so battles can light the rune circle in an element colour.
static func build(parent: Node3D, theme_id: String) -> ShaderMaterial:
	var S: Dictionary = SETS[theme_id]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(theme_id + "_arena")
	var th := EnvKit.theme(theme_id)
	var P := func(prop: String) -> String: return EnvKit.prop_name(th, prop)
	var flora: float = S.get("flora", 1.0)
	var tf := 0.5 + 0.5 * flora
	var floor_mat := _platform(parent, S)
	var clear: Array = [[Vector2.ZERO, RADIUS + 0.8]]
	if S.has("water"):
		clear.append([Vector2(S.water.x, S.water.z), 7.5])
		EnvKit.pool(parent, th.water, S.water, Vector2(12, 9), 0.0)
	if S.has("lava"):
		clear.append([Vector2(S.lava.x, S.lava.z), 7.0])
		EnvKit.pool(parent, th.lava, S.lava, Vector2(11, 8), 2.0)
	clear.append([Vector2(0, -19), 3.5])  # rift
	# standing stones ring the platform, runes facing the centre
	var stones: Array = []
	for i in 8:
		var a := TAU * (i + 0.5) / 8.0
		var p := Vector3(cos(a), 0, sin(a)) * (RADIUS + 1.7)
		if p.z > 4.0:
			continue  # keep the camera side open
		stones.append(Transform3D(Basis.looking_at(-p.normalized(), Vector3.UP).scaled(Vector3.ONE * rng.randf_range(0.9, 1.15)), p))
	PropKit.place(parent, P.call("standing_stone"), stones)
	# ruins
	var pillars: Array = []
	for a_deg in [-150.0, -118.0, -62.0, -30.0, 160.0]:
		var a := deg_to_rad(a_deg + rng.randf_range(-6, 6))
		var p := Vector3(cos(a), 0, sin(a)) * rng.randf_range(12.5, 15.0)
		pillars.append(PropKit.xform(p, rng.randf() * TAU, rng.randf_range(0.95, 1.25)))
		clear.append([Vector2(p.x, p.z), 1.6])
	PropKit.place(parent, P.call("pillar"), pillars)
	PropKit.place(parent, P.call("ruin_block"), _ring(rng, 5, 11.5, 16.0, clear, 1.6, 0.9, 1.3))
	# cliff backdrop behind the arena
	var cliffs_a: Array = []
	var cliffs_b: Array = []
	var arc: Array = S.cliff_arc
	var n := 9
	for i in n:
		var a := deg_to_rad(lerpf(arc[0], arc[1], (i + 0.5) / n) + rng.randf_range(-5, 5))
		var p := Vector3(cos(a), -0.3, sin(a)) * rng.randf_range(24.0, 29.0)
		p.y = -0.3
		var xf := Transform3D(Basis.looking_at(-Vector3(p.x, 0, p.z).normalized(), Vector3.UP).rotated(Vector3.UP, rng.randf_range(-0.3, 0.3)).scaled(Vector3(rng.randf_range(1.3, 1.8), rng.randf_range(1.3, 2.0), rng.randf_range(1.2, 1.6))), p)
		(cliffs_a if i % 2 == 0 else cliffs_b).append(xf)
		clear.append([Vector2(p.x, p.z), 7.0])
	PropKit.place(parent, P.call("cliff_a"), cliffs_a)
	PropKit.place(parent, P.call("cliff_b"), cliffs_b)
	# biome landmarks: [prop, count, r0, r1, spacing, scale range]
	for e in S.get("extras", []):
		PropKit.place(parent, e[0], _ring(rng, e[1], e[2], e[3], clear, e[4], e[5], e[6]))
	# trees and big plants
	PropKit.place(parent, P.call("tree_broad_a"), _ring(rng, int(7 * tf), 16.0, 30.0, clear, 3.2, 0.95, 1.35))
	PropKit.place(parent, P.call("tree_broad_b"), _ring(rng, int(7 * tf), 16.0, 30.0, clear, 3.2, 0.9, 1.3))
	PropKit.place(parent, P.call("tree_conifer"), _ring(rng, 8, 18.0, 34.0, clear, 2.5, 0.9, 1.4))
	PropKit.place(parent, P.call("tree_fern"), _ring(rng, int(10 * flora), 11.5, 22.0, clear, 1.6, 0.85, 1.25))
	PropKit.place(parent, P.call("cycad"), _ring(rng, int(12 * tf), 10.5, 20.0, clear, 1.5, 0.8, 1.2))
	PropKit.place(parent, P.call("boulder_a"), _ring(rng, 8, 11.0, 24.0, clear, 1.6, 0.7, 1.5))
	PropKit.place(parent, P.call("boulder_b"), _ring(rng, 12, 9.8, 24.0, clear, 0.9, 0.6, 1.3))
	# undergrowth (no shadows: too small to matter, costly to render)
	PropKit.place(parent, P.call("fern"), _ring(rng, int(40 * flora), 9.6, 22.0, clear, 0.8, 0.8, 1.4), false)
	PropKit.place(parent, P.call("grass"), _ring(rng, int(420 * flora), 9.3, 30.0, clear, 0.0, 0.8, 1.5), false)
	PropKit.place(parent, P.call("grass_flowers"), _ring(rng, int(110 * flora), 9.4, 24.0, clear, 0.0, 0.8, 1.3), false)
	return floor_mat


static func _platform(parent: Node3D, S: Dictionary, radius: float = RADIUS, top: float = 0.15) -> ShaderMaterial:
	var mi := MeshInstance3D.new()
	mi.name = "ArenaPlatform"
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius + 0.35
	cyl.height = 0.55
	cyl.radial_segments = 96 if radius > 12.0 else 72
	cyl.rings = 1
	mi.mesh = cyl
	mi.position.y = top - 0.275
	var m := ShaderMaterial.new()
	m.shader = FLOOR
	m.set_shader_parameter("stone_a", S.stone_a)
	m.set_shader_parameter("stone_b", S.stone_b)
	m.set_shader_parameter("grout", S.grout)
	m.set_shader_parameter("moss", S.moss)
	m.set_shader_parameter("rune_color", S.rune)
	m.set_shader_parameter("radius", radius)
	mi.material_override = m
	parent.add_child(mi)
	return m


## A flagstone floor disc using set `set_id`'s colours (the hub plaza).
static func platform(parent: Node3D, set_id: String, radius: float, top: float) -> ShaderMaterial:
	return _platform(parent, SETS[set_id], radius, top)


## `count` random placements in an annulus, avoiding `clear` circles and
## each other (spacing `gap`).
static func _ring(rng: RandomNumberGenerator, count: int, r0: float, r1: float, clear: Array, gap: float, s0: float, s1: float) -> Array:
	var out: Array = []
	var placed: Array = []
	var tries := 0
	while out.size() < count and tries < count * 12:
		tries += 1
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf_range(r0 * r0, r1 * r1))
		var p := Vector2(cos(a), sin(a)) * r
		var ok := true
		for c in clear:
			if p.distance_to(c[0]) < float(c[1]):
				ok = false
				break
		if ok and gap > 0.0:
			for q in placed:
				if p.distance_to(q) < gap:
					ok = false
					break
		if not ok:
			continue
		placed.append(p)
		out.append(PropKit.xform(Vector3(p.x, 0, p.y), rng.randf() * TAU, rng.randf_range(s0, s1)))
	if gap > 0.0:
		for p in placed:
			clear.append([p, gap * 0.6])
	return out
