extends RefCounted
## Per-theme lighting, sky, ground and procedural props shared by the
## overworld regions and the battle arenas. Props are batched with
## MultiMeshInstance3D so a region costs a handful of draw calls. Themes
## with "forged": true use the sculpted props from tools/forge/props.py.

const THEMES := {
	"station": {
		"sky_top": Color("4a78b8"), "sky_horizon": Color("bcd6ea"), "ground_horizon": Color("6f8a6a"),
		"sun": Color("fff1d8"), "sun_energy": 1.2, "sun_rot": Vector3(-52, -38, 0), "ambient": Color("a8b8d0"), "ambient_energy": 0.38,
		"ground_a": Color("5aa64a"), "ground_b": Color("2f7340"), "path": Color("b08f63"), "fog": Color("b7d2df"), "fog_density": 0.0045,
		"trees": 0.6, "rocks": 0.4, "crystals": 0.0, "tree_leaf": Color("4f8f3a"), "tree_trunk": Color("6a4a32"), "rock": Color("8a8a84"),
		"anime_sky": true, "sky_zenith": Color("3474d8"), "sky_bright": Color("c6e8fb"), "forged": true,
	},
	"basin": {
		"sky_top": Color("3f7ec4"), "sky_horizon": Color("cfe6e6"), "ground_horizon": Color("5c7a46"),
		"sun": Color("fff3d6"), "sun_energy": 1.24, "sun_rot": Vector3(-48, -30, 0), "ambient": Color("a8c0b8"), "ambient_energy": 0.37,
		"ground_a": Color("5aa64a"), "ground_b": Color("2f7340"), "path": Color("b08f63"), "fog": Color("b7d2df"), "fog_density": 0.0058,
		"trees": 1.0, "rocks": 0.5, "crystals": 0.2, "tree_leaf": Color("3f8a34"), "tree_trunk": Color("5f422c"), "rock": Color("8c8c7a"),
		"water": [Color("5cc6d8"), Color("2a74a8")],
		"anime_sky": true, "sky_zenith": Color("2f6fd6"), "sky_bright": Color("bfe6fb"), "forged": true,
	},
	"mesa": {
		"sky_top": Color("4e86c6"), "sky_horizon": Color("e8c49a"), "ground_horizon": Color("a86a42"),
		"sun": Color("ffe2b8"), "sun_energy": 1.04, "sun_rot": Vector3(-40, -60, 0), "ambient": Color("c0a08a"), "ambient_energy": 0.31,
		"ground_a": Color("ae6139"), "ground_b": Color("82442b"), "path": Color("b88e64"), "fog": Color("e2c49e"), "fog_density": 0.0058,
		"trees": 0.15, "rocks": 1.4, "crystals": 0.35, "tree_leaf": Color("8a9a4a"), "tree_trunk": Color("6a4a32"), "rock": Color("b86a44"),
		"anime_sky": true, "sky_zenith": Color("2f78d8"), "sky_bright": Color("f8dcae"), "forged": true, "prefix": "mesa_",
		"flora": 0.45, "crystal": Color("ffcf4a"), "surface": 1,
		"specks": [Color("f2d8a8"), Color("8a4a32")], "speck_density": 0.8,
		# [prop, per-100m² density, spacing, scale range, obstacle radius per unit scale]
		"extras": [["mesa_hoodoo", 0.16, 7.0, Vector2(0.8, 1.35), 1.3]],
	},
	"caldera": {
		"sky_top": Color("2a1830"), "sky_horizon": Color("c4583a"), "ground_horizon": Color("3a2420"),
		"sun": Color("ffb080"), "sun_energy": 0.94, "sun_rot": Vector3(-35, -20, 0), "ambient": Color("a06a6a"), "ambient_energy": 0.42,
		"ground_a": Color("3e3434"), "ground_b": Color("4a3a36"), "path": Color("6a4a3e"), "fog": Color("6a3a32"), "fog_density": 0.011,
		"trees": 0.1, "rocks": 1.2, "crystals": 0.6, "tree_leaf": Color("5a4a3a"), "tree_trunk": Color("2a2020"), "rock": Color("2e2a2c"),
		"lava": [Color("ffb02e"), Color("d8340e")],
		"anime_sky": true, "sky_zenith": Color("2a1642"), "sky_bright": Color("ff7a3a"), "forged": true, "prefix": "caldera_",
		"flora": 0.35, "crystal": Color("ff8a2a"), "surface": 2,
		"specks": [Color("6a6060"), Color("ff9a3a")], "speck_density": 0.5,
		"extras": [["caldera_basalt", 0.28, 3.5, Vector2(0.8, 1.4), 1.1], ["caldera_vent", 0.1, 5.0, Vector2(0.8, 1.15), 1.1]],
	},
	"menu": {
		"sky_top": Color("1c1638"), "sky_horizon": Color("b45cff"), "ground_horizon": Color("2a2040"),
		"sun": Color("ffd9b0"), "sun_energy": 1.1, "sun_rot": Vector3(-30, -140, 0), "ambient": Color("8070b0"), "ambient_energy": 0.6,
		"ground_a": Color("3a4a3a"), "ground_b": Color("2e3e30"), "path": Color("4a4458"), "fog": Color("4a3070"), "fog_density": 0.015,
		"trees": 0.5, "rocks": 0.8, "crystals": 1.0, "tree_leaf": Color("2f5a3a"), "tree_trunk": Color("3a2a22"), "rock": Color("4a4458"),
	},
}

const PropKit = preload("res://src/visual/prop_kit.gd")

const REGION_THEME := {"hub": "station", "verdant_basin": "basin", "shattered_mesa": "mesa", "ember_caldera": "caldera"}

static var _mesh_cache: Dictionary = {}


static func theme(id: String) -> Dictionary:
	return THEMES.get(id, THEMES.basin)


static func theme_for_region(region_id: String) -> String:
	return REGION_THEME.get(region_id, "basin")


static func make_environment(parent: Node, theme_id: String, game = null) -> DirectionalLight3D:
	var th := theme(theme_id)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	if th.get("anime_sky", false):
		var sm := ShaderMaterial.new()
		sm.shader = preload("res://assets/shaders/sky_anime.gdshader")
		sm.set_shader_parameter("top_color", th.sky_zenith)
		sm.set_shader_parameter("horizon_color", th.sky_bright)
		sm.set_shader_parameter("ground_color", th.ground_horizon)
		sm.set_shader_parameter("sun_color", th.sun)
		sky.sky_material = sm
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	else:
		var mat := ProceduralSkyMaterial.new()
		mat.sky_top_color = th.sky_top
		mat.sky_horizon_color = th.sky_horizon
		mat.ground_horizon_color = th.ground_horizon
		mat.ground_bottom_color = Color(th.ground_horizon).darkened(0.5)
		mat.sun_angle_max = 20.0
		sky.sky_material = mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = th.ambient
	env.ambient_light_energy = th.ambient_energy
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.93
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.1
	env.adjustment_saturation = 0.98
	env.fog_enabled = true
	env.fog_light_color = th.fog
	env.fog_density = th.fog_density
	env.fog_sky_affect = 0.15
	# Distant fog takes on the sky's colour, so far hills and trees recede
	# into the horizon instead of greying out.
	env.fog_aerial_perspective = 0.4
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.3
	if game:
		game.configure_environment(env)
	we.environment = env
	parent.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = th.sun_rot
	sun.light_color = th.sun
	sun.light_energy = th.sun_energy
	sun.shadow_enabled = true
	sun.shadow_bias = 0.05
	sun.directional_shadow_max_distance = 45.0
	if game:
		game.configure_sun(sun)
	parent.add_child(sun)
	return sun


static func ground(parent: Node, theme_id: String, half_size: float, path_width: float = 3.0) -> MeshInstance3D:
	var th := theme(theme_id)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(half_size * 2.0 + 60.0, half_size * 2.0 + 60.0)
	mi.mesh = pm
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://assets/shaders/ground.gdshader")
	sm.set_shader_parameter("color_a", th.ground_a)
	sm.set_shader_parameter("color_b", th.ground_b)
	sm.set_shader_parameter("color_path", th.path)
	sm.set_shader_parameter("path_width", path_width)
	sm.set_shader_parameter("surface", int(th.get("surface", 0)))
	if th.has("specks"):
		sm.set_shader_parameter("speck_a", th.specks[0])
		sm.set_shader_parameter("speck_b", th.specks[1])
	sm.set_shader_parameter("speck_density", float(th.get("speck_density", 0.6)))
	mi.material_override = sm
	parent.add_child(mi)
	return mi


static func toon(color: Color, glow: float = 0.0) -> ShaderMaterial:
	var key := "toon_%s_%.2f" % [color.to_html(), glow]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/toon.gdshader")
	m.set_shader_parameter("albedo", color)
	m.set_shader_parameter("belly_amount", 0.0)
	m.set_shader_parameter("rim_strength", 0.2)
	if glow > 0.0:
		m.set_shader_parameter("glow_color", color)
		m.set_shader_parameter("glow_strength", glow)
	_mesh_cache[key] = m
	return m


static func liquid(colors: Array, emissive: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/liquid.gdshader")
	m.set_shader_parameter("shallow", colors[0])
	m.set_shader_parameter("deep", colors[1])
	m.set_shader_parameter("emissive", emissive)
	return m


static func _cached(key: String, maker: Callable) -> Mesh:
	if not _mesh_cache.has(key):
		_mesh_cache[key] = maker.call()
	return _mesh_cache[key]


static func tree_meshes() -> Array:
	var trunk := _cached("tree_trunk", func():
		var c := CylinderMesh.new()
		c.top_radius = 0.18
		c.bottom_radius = 0.28
		c.height = 2.2
		c.radial_segments = 6
		return c)
	var crown := _cached("tree_crown", func():
		var s := SphereMesh.new()
		s.radius = 1.3
		s.height = 2.2
		s.radial_segments = 7
		s.rings = 4
		return s)
	var fern := _cached("tree_fern", func():
		var c := CylinderMesh.new()
		c.top_radius = 0.0
		c.bottom_radius = 1.4
		c.height = 3.2
		c.radial_segments = 6
		c.rings = 1
		return c)
	return [trunk, crown, fern]


static func rock_mesh() -> Mesh:
	return _cached("rock", func():
		var s := SphereMesh.new()
		s.radius = 1.0
		s.height = 1.4
		s.radial_segments = 6
		s.rings = 3
		return s)


static func crystal_mesh() -> Mesh:
	return _cached("crystal", func():
		var c := CylinderMesh.new()
		c.top_radius = 0.0
		c.bottom_radius = 0.35
		c.height = 1.8
		c.radial_segments = 5
		c.rings = 1
		return c)


static func multimesh(parent: Node, mesh: Mesh, mat: Material, xforms: Array, shadows: bool = true) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi


## Scatter trees, rocks and crystals inside a square area, avoiding the
## `keep_clear` list of [Vector2 centre, radius]. Returns obstacle circles
## [Vector2, radius] so the caller can add collision.
static func scatter(parent: Node, theme_id: String, half_size: float, density: float, keep_clear: Array, rng: RandomNumberGenerator, inner_ring: float = 0.0) -> Array:
	var th := theme(theme_id)
	if _forged(th):
		return _scatter_forged(parent, th, half_size, density, keep_clear, rng)
	var obstacles: Array = []
	var area := (half_size * 2.0) * (half_size * 2.0)
	var counts := {
		"trees": int(area / 120.0 * float(th.trees) * density),
		"rocks": int(area / 160.0 * float(th.rocks) * density),
		"crystals": int(area / 300.0 * float(th.crystals) * density),
	}
	var trunk_x: Array = []
	var crown_x: Array = []
	var fern_x: Array = []
	var rock_x: Array = []
	var crystal_x: Array = []
	for kind in counts:
		var placed := 0
		var tries := 0
		while placed < counts[kind] and tries < counts[kind] * 8:
			tries += 1
			var p := Vector2(rng.randf_range(-half_size, half_size), rng.randf_range(-half_size, half_size))
			if inner_ring > 0.0 and p.length() < inner_ring:
				continue
			if absf(p.x - _path_offset(p.y)) < 4.5:
				continue  # keep the main path open
			var ok := true
			for k in keep_clear:
				if p.distance_to(k[0]) < float(k[1]):
					ok = false
					break
			if not ok:
				continue
			placed += 1
			var s := rng.randf_range(0.75, 1.45)
			var yaw := rng.randf() * TAU
			var basis := Basis(Vector3.UP, yaw)
			match kind:
				"trees":
					if rng.randf() < 0.6:
						trunk_x.append(Transform3D(basis.scaled(Vector3.ONE * s), Vector3(p.x, 1.1 * s, p.y)))
						crown_x.append(Transform3D(basis.scaled(Vector3(s, s * rng.randf_range(0.9, 1.3), s)), Vector3(p.x, 2.9 * s, p.y)))
					else:
						fern_x.append(Transform3D(basis.scaled(Vector3(s, s * 1.2, s)), Vector3(p.x, 1.6 * s * 1.2, p.y)))
						trunk_x.append(Transform3D(basis.scaled(Vector3(s * 0.8, s * 0.5, s * 0.8)), Vector3(p.x, 0.5 * s, p.y)))
					obstacles.append([p, 0.6 * s])
				"rocks":
					var sc := Vector3(s * rng.randf_range(0.8, 1.6), s * rng.randf_range(0.5, 1.1), s * rng.randf_range(0.8, 1.5))
					var tilt := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, rng.randf_range(-0.2, 0.2))
					rock_x.append(Transform3D(tilt.scaled(sc), Vector3(p.x, sc.y * 0.3, p.y)))
					obstacles.append([p, maxf(sc.x, sc.z) * 0.85])
				"crystals":
					for j in rng.randi_range(2, 4):
						var off := Vector2(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6))
						var cs := s * rng.randf_range(0.5, 1.1)
						var tb := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.35, 0.35))
						crystal_x.append(Transform3D(tb.scaled(Vector3.ONE * cs), Vector3(p.x + off.x, 0.8 * cs, p.y + off.y)))
					obstacles.append([p, 0.9 * s])
	var meshes := tree_meshes()
	if trunk_x.size() > 0:
		multimesh(parent, meshes[0], toon(th.tree_trunk), trunk_x)
	if crown_x.size() > 0:
		multimesh(parent, meshes[1], toon(th.tree_leaf), crown_x)
	if fern_x.size() > 0:
		multimesh(parent, meshes[2], toon(Color(th.tree_leaf).darkened(0.12)), fern_x)
	if rock_x.size() > 0:
		multimesh(parent, rock_mesh(), toon(th.rock), rock_x)
	if crystal_x.size() > 0:
		multimesh(parent, crystal_mesh(), toon(Color("c58cff"), 1.6), crystal_x, false)
	return obstacles


static func _forged(th: Dictionary) -> bool:
	return th.get("forged", false) and PropKit.has(prop_name(th, "tree_broad_a"))


## The theme's variant of a forged prop ("mesa_boulder_a"), or the shared
## Verdant Basin prop when the theme has no variant of its own.
static func prop_name(th: Dictionary, prop: String) -> String:
	var n: String = String(th.get("prefix", "")) + prop
	return n if PropKit.has(n) else prop


## Sculpted vegetation, boulders and undergrowth. Big plants and rocks block
## movement; ferns and grass don't.
static func _scatter_forged(parent: Node, th: Dictionary, half_size: float, density: float, keep_clear: Array, rng: RandomNumberGenerator) -> Array:
	var area := (half_size * 2.0) * (half_size * 2.0)
	var trees := area / 120.0 * float(th.trees) * density
	var flora: float = float(th.get("flora", 1.0)) * density
	# [prop, count, min spacing, scale range, obstacle radius per unit scale (0 = walk-through), shadows]
	var plan := [
		["tree_broad_a", trees * 0.22, 4.0, Vector2(0.85, 1.25), 0.7, true],
		["tree_broad_b", trees * 0.22, 4.0, Vector2(0.85, 1.25), 0.7, true],
		["tree_conifer", trees * 0.22, 3.0, Vector2(0.8, 1.3), 0.5, true],
		["tree_fern", trees * 0.2, 2.0, Vector2(0.85, 1.2), 0.3, true],
		["cycad", trees * 0.3, 1.8, Vector2(0.8, 1.2), 0.45, true],
		["boulder_a", area / 260.0 * float(th.rocks) * density, 2.4, Vector2(0.7, 1.5), 1.0, true],
		["boulder_b", area / 200.0 * float(th.rocks) * density, 1.2, Vector2(0.6, 1.2), 0.6, true],
		["pillar", area / 900.0 * density, 3.0, Vector2(0.9, 1.2), 0.5, true],
		["ruin_block", area / 700.0 * density, 2.0, Vector2(0.9, 1.3), 0.9, true],
		["fern", area / 45.0 * flora, 1.0, Vector2(0.8, 1.4), 0.0, false],
		["grass", area / 9.0 * flora, 0.0, Vector2(0.8, 1.5), 0.0, false],
		["grass_flowers", area / 40.0 * flora, 0.0, Vector2(0.8, 1.3), 0.0, false],
	]
	for e in th.get("extras", []):
		plan.append([e[0], area / 100.0 * float(e[1]) * density, e[2], e[3], e[4], true])
	var obstacles: Array = []
	var taken: Array = []  # [Vector2, radius] of solid props placed so far
	for item in plan:
		var count := int(item[1])
		var xs: Array = []
		var tries := 0
		while xs.size() < count and tries < count * 6:
			tries += 1
			var p := Vector2(rng.randf_range(-half_size, half_size), rng.randf_range(-half_size, half_size))
			var solid: bool = float(item[4]) > 0.0
			if absf(p.x - _path_offset(p.y)) < (4.5 if solid else 2.2):
				continue
			var ok := true
			for k in keep_clear:
				if p.distance_to(k[0]) < float(k[1]) * (1.0 if solid else 0.6):
					ok = false
					break
			if ok and float(item[2]) > 0.0:
				for t in taken:
					if p.distance_to(t[0]) < float(t[1]) + float(item[2]) * 0.5:
						ok = false
						break
			if not ok:
				continue
			var s := rng.randf_range(item[3].x, item[3].y)
			xs.append(PropKit.xform(Vector3(p.x, 0, p.y), rng.randf() * TAU, s))
			if solid:
				obstacles.append([p, float(item[4]) * s])
				taken.append([p, float(item[2]) * 0.5])
		PropKit.place(parent, prop_name(th, item[0]), xs, item[5])
	# rift crystals stay as glowing landmarks
	var crystal_x: Array = []
	for i in int(area / 300.0 * float(th.crystals) * density):
		var p := Vector2(rng.randf_range(-half_size, half_size), rng.randf_range(-half_size, half_size))
		if absf(p.x) < 4.5:
			continue
		var tilt := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.15, 0.15))
		crystal_x.append(Transform3D(tilt.scaled(Vector3.ONE * rng.randf_range(0.8, 1.5)), Vector3(p.x, 0, p.y)))
		obstacles.append([p, 0.9])
	for b in PropKit.place(parent, "crystal_cluster", crystal_x, false):
		b.material_override = PropKit.crystal_material(th.get("crystal", Color("c58cff")), 1.2)
	return obstacles


## Matches the wobble in ground.gdshader so props avoid the drawn path.
static func _path_offset(z: float) -> float:
	# The shader uses value noise; this approximation keeps a wide berth.
	return 0.0


## Ring of large boulders or cliffs that visually closes off an area.
static func boundary(parent: Node, theme_id: String, half_size: float, rng: RandomNumberGenerator, gap_center: Vector2 = Vector2.INF, gap_width: float = 0.0) -> void:
	var th := theme(theme_id)
	if _forged(th):
		_boundary_forged(parent, th, half_size, rng, gap_center, gap_width)
		return
	var xs: Array = []
	var step := 5.5
	var edge := half_size + 3.0
	var pts: Array = []
	var n := int(edge * 2.0 / step)
	for i in n + 1:
		var a := -edge + i * step
		pts.append(Vector2(a, -edge))
		pts.append(Vector2(a, edge))
		pts.append(Vector2(-edge, a))
		pts.append(Vector2(edge, a))
	for p in pts:
		if gap_center != Vector2.INF and p.distance_to(gap_center) < gap_width:
			continue
		var s := rng.randf_range(2.6, 4.2)
		var sc := Vector3(s * rng.randf_range(1.0, 1.4), s * rng.randf_range(1.0, 1.8), s * rng.randf_range(1.0, 1.4))
		xs.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(sc), Vector3(p.x, sc.y * 0.35, p.y)))
	multimesh(parent, rock_mesh(), toon(Color(th.rock).darkened(0.1)), xs)
	if th.has("trees") and float(th.trees) > 0.5:
		var crowns: Array = []
		for p in pts:
			var q: Vector2 = p * 1.12
			var s2 := rng.randf_range(1.4, 2.0)
			crowns.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s2, s2 * 1.4, s2)), Vector3(q.x, 3.5 * s2, q.y)))
		multimesh(parent, tree_meshes()[1], toon(Color(th.tree_leaf).darkened(0.2)), crowns, false)


## A ring of sculpted cliffs with conifers behind them.
static func _boundary_forged(parent: Node, th: Dictionary, half_size: float, rng: RandomNumberGenerator, gap_center: Vector2, gap_width: float) -> void:
	var edge := half_size + 4.0
	var step := 9.0
	var n := int(edge * 2.0 / step)
	var cliffs := [[], []]
	var pines: Array = []
	for i in n + 1:
		var a := -edge + i * step
		for p in [Vector2(a, -edge), Vector2(a, edge), Vector2(-edge, a), Vector2(edge, a)]:
			if gap_center != Vector2.INF and p.distance_to(gap_center) < gap_width:
				continue
			var inward := -Vector3(p.x, 0, p.y).normalized()
			var b := Basis.looking_at(inward, Vector3.UP).rotated(Vector3.UP, rng.randf_range(-0.4, 0.4))
			var sc := Vector3(rng.randf_range(1.4, 1.9), rng.randf_range(1.2, 2.0), rng.randf_range(1.2, 1.6))
			cliffs[rng.randi() % 2].append(Transform3D(b.scaled(sc), Vector3(p.x, -0.3, p.y)))
			var q: Vector2 = p * 1.16 + Vector2(rng.randf_range(-2, 2), rng.randf_range(-2, 2))
			pines.append(PropKit.xform(Vector3(q.x, 0, q.y), rng.randf() * TAU, rng.randf_range(1.2, 1.7)))
	PropKit.place(parent, prop_name(th, "cliff_a"), cliffs[0])
	PropKit.place(parent, prop_name(th, "cliff_b"), cliffs[1])
	PropKit.place(parent, prop_name(th, "tree_conifer"), pines, false)


## A flat pool (water or lava). `emissive` makes lava glow.
## Organic pool: a wobbly elliptical disc (water/lava) with a sand or
## basalt shore band. `size` is the water's extent.
static func pool(parent: Node, colors: Array, center: Vector3, size: Vector2, emissive: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var shore_w := 1.4
	var r_mean := (size.x + size.y) * 0.25
	var t_end := 1.0 + shore_w / r_mean
	var rings := [0.0, 0.3, 0.6, 0.8, 0.9, 0.96, 1.0, 1.0 + (t_end - 1.0) * 0.35, t_end]
	var seg := 72
	var ph := Vector3(center.x * 0.37, center.z * 0.53, center.x * 0.11 + center.z * 0.2)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for ri in rings.size():
		var t: float = rings[ri]
		for k in seg:
			var a := TAU * k / seg
			var wob := 1.0 + 0.1 * sin(3.0 * a + ph.x) + 0.06 * sin(5.0 * a + ph.y) + 0.03 * sin(9.0 * a + ph.z)
			var p := Vector3(cos(a) * size.x * 0.5, 0, sin(a) * size.y * 0.5) * wob
			if t <= 1.0:
				p *= t
			else:
				p += p.normalized() * (t - 1.0) * r_mean
			verts.append(p + Vector3(0, 0.03 * clampf(t - 1.0, 0.0, 1.0), 0))
			uvs.append(Vector2(t, float(k) / seg))
			norms.append(Vector3.UP)
	for ri in rings.size() - 1:
		for k in seg:
			var a := ri * seg + k
			var b := ri * seg + (k + 1) % seg
			var c := (ri + 1) * seg + k
			var d := (ri + 1) * seg + (k + 1) % seg
			idx.append_array([a, d, b, a, c, d])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.mesh = am
	var m := liquid(colors, emissive)
	m.set_shader_parameter("shore_end", t_end)
	if emissive > 0.0:
		m.set_shader_parameter("shore", Color("3a2c2a"))
		m.set_shader_parameter("foam", Color("ffd36a"))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.position = center
	return mi


## Glowing rift tear: a tall additive quad pair with a slow spin.
static func rift(parent: Node, pos: Vector3, scale: float = 1.0, color: Color = Color("b45cff")) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	root.position = pos
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/portal.gdshader")
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("intensity", 1.4)
	for i in 2:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(2.6, 5.2) * scale
		q.mesh = qm
		q.material_override = m
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.position.y = 2.7 * scale
		q.rotation.y = i * PI * 0.5
		root.add_child(q)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 2.0
	light.omni_range = 9.0 * scale
	light.position.y = 2.5 * scale
	root.add_child(light)
	var tw := root.create_tween().set_loops()
	tw.tween_property(root, "rotation:y", TAU, 9.0).from(0.0)
	return root
