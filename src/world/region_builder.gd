extends RefCounted
## Builds the static parts of a region for world_scene.gd: hub buildings,
## gates, the Revival Chamber, field pools, the rift and fossil sites.
## Everything is added to the world node `w`, which also receives the
## obstacle circles and interactables these structures create.

const DataDB = preload("res://src/core/data_db.gd")
const Campaign = preload("res://src/core/campaign.gd")
const EnvKit = preload("res://src/world/env_kit.gd")
const PropKit = preload("res://src/visual/prop_kit.gd")
const ArenaBuilder = preload("res://src/world/arena_builder.gd")
const UI = preload("res://src/ui/ui_kit.gd")

var w: Node3D


func _init(world: Node3D) -> void:
	w = world


func _solid_box(pos: Vector3, size: Vector3, color: Color, rot_y: float = 0.0, collide: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = EnvKit.toon(color)
	mi.position = pos
	mi.rotation.y = rot_y
	w.add_child(mi)
	if collide:
		w.obstacles.append([Vector2(pos.x, pos.z), maxf(size.x, size.z) * 0.5])
	return mi


func _mesh(mesh: Mesh, pos: Vector3, mat: Material, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	w.add_child(mi)
	return mi


func label3d(text: String, pos: Vector3, size: int = 48, color: Color = Color.WHITE) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = UI.display_font()
	l.font_size = size
	l.outline_size = 14
	l.outline_modulate = UI.INK
	l.modulate = color
	l.pixel_size = 0.01
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = pos
	w.add_child(l)
	w.far_labels.append(l)
	return l


## Forged station buildings: [prop, position, yaw, footprint radius].
const STATION := [
	["station_lab", Vector3(-21, 0, -4), PI, 5.6],
	["station_hangar", Vector3(21, 0, 9), 0.0, 5.0],
	["station_dome", Vector3(20, 0, -16), -2.3, 5.4],
]


func build_hub() -> void:
	if not PropKit.has("station_lab"):
		_build_hub_legacy()
		return
	# Plaza: polar flagstones with rift-rune circles (same floor as the arenas)
	ArenaBuilder.platform(w, "station", 17.0, 0.06)
	# Rift monument: carved pedestal crowned with a crystal cluster
	var ped := MeshInstance3D.new()
	ped.mesh = PropKit.mesh("rift_pedestal")
	ped.position = Vector3(0, 0, 4)
	w.add_child(ped)
	var crys := MeshInstance3D.new()
	crys.mesh = PropKit.mesh("crystal_cluster")
	crys.material_override = PropKit.crystal_material(Color("c58cff"), 1.4)
	crys.position = Vector3(0, 0.95, 4)
	crys.scale = Vector3.ONE * 1.5
	w.add_child(crys)
	var tw := crys.create_tween().set_loops()
	tw.tween_property(crys, "rotation:y", TAU, 24.0).from(0.0)
	w.obstacles.append([Vector2(0, 4), 1.9])
	var light := OmniLight3D.new()
	light.light_color = Color("c58cff")
	light.light_energy = 1.4
	light.omni_range = 8.0
	light.position = Vector3(0, 2.6, 4)
	w.add_child(light)
	for b in STATION:
		var mi := MeshInstance3D.new()
		mi.mesh = PropKit.mesh(b[0])
		mi.position = b[1]
		mi.rotation.y = b[2]
		w.add_child(mi)
		w.obstacles.append([Vector2(b[1].x, b[1].z), b[3]])
	for o in w.region.get("objects", []):
		var pos := Vector3(o.pos[0], 0, o.pos[1])
		match String(o.type):
			"revival":
				_build_chamber(pos, o)
			"terminal":
				var t := MeshInstance3D.new()
				t.mesh = PropKit.mesh("terminal")
				t.position = pos
				t.basis = Basis.looking_at(Vector3(-pos.x, 0, -pos.z).normalized(), Vector3.UP)
				w.add_child(t)
				w.obstacles.append([Vector2(pos.x, pos.z), 0.7])
				label3d(String(o.label), pos + Vector3(0, 2.4, 0), 40)
				w.add_interactable(o.id, pos, "E  Use Team Terminal", 0.0, _use_terminal)
			"gate":
				_build_gate(pos, o)


func _build_hub_legacy() -> void:
	# Plaza
	var plaza := CylinderMesh.new()
	plaza.top_radius = 17.0
	plaza.bottom_radius = 17.2
	plaza.height = 0.12
	plaza.radial_segments = 48
	_mesh(plaza, Vector3(0, 0.03, 0), EnvKit.toon(Color("cfc6b0")))
	# Rift monument at the centre
	var ped := CylinderMesh.new()
	ped.top_radius = 1.4
	ped.bottom_radius = 1.8
	ped.height = 1.0
	_mesh(ped, Vector3(0, 0.5, 4), EnvKit.toon(Color("5a6078")))
	w.obstacles.append([Vector2(0, 4), 1.9])
	var crys := EnvKit.crystal_mesh()
	for i in 5:
		var a := i * TAU / 5.0
		var m := _mesh(crys, Vector3(cos(a) * 0.6, 1.6, 4 + sin(a) * 0.6), EnvKit.toon(Color("c58cff"), 1.8), Vector3.ONE * (1.1 if i == 0 else 0.7))
		m.rotation = Vector3(sin(a) * 0.3, 0, cos(a) * 0.3)
	var light := OmniLight3D.new()
	light.light_color = Color("c58cff")
	light.light_energy = 1.6
	light.omni_range = 9.0
	light.position = Vector3(0, 2.5, 4)
	w.add_child(light)
	# Station buildings (decorative, solid)
	_solid_box(Vector3(-21, 2.5, -4), Vector3(7, 5, 10), Color("e6e2d6"))
	_solid_box(Vector3(-21, 5.3, -4), Vector3(7.6, 0.6, 10.6), Color("2f5b8a"), 0.0, false)
	_solid_box(Vector3(21, 2.0, 9), Vector3(6, 4, 8), Color("e6e2d6"))
	_solid_box(Vector3(21, 4.3, 9), Vector3(6.6, 0.6, 8.6), Color("e8892b"), 0.0, false)
	var dome := SphereMesh.new()
	dome.radius = 5.0
	dome.height = 6.0
	dome.radial_segments = 24
	dome.rings = 8
	_mesh(dome, Vector3(0, 0, -11.5), EnvKit.toon(Color("dfe6ee")))
	w.obstacles.append([Vector2(0, -11.5), 5.0])
	for o in w.region.get("objects", []):
		var pos := Vector3(o.pos[0], 0, o.pos[1])
		match String(o.type):
			"revival":
				_build_chamber(pos, o)
			"terminal":
				_solid_box(pos + Vector3(0, 0.8, 0), Vector3(1.2, 1.6, 0.7), Color("3a4258"))
				var scr := _solid_box(pos + Vector3(0, 1.4, -0.36), Vector3(1.0, 0.6, 0.04), Color("6fd0ff"), 0.0, false)
				scr.material_override = EnvKit.toon(Color("6fd0ff"), 1.5)
				label3d(String(o.label), pos + Vector3(0, 2.6, 0), 40)
				w.add_interactable(o.id, pos, "E  Use Team Terminal", 0.0, _use_terminal)
			"gate":
				_build_gate(pos, o)


func _build_chamber(pos: Vector3, o: Dictionary) -> void:
	var forged := PropKit.has("chamber_base")
	if forged:
		var mi := MeshInstance3D.new()
		mi.mesh = PropKit.mesh("chamber_base")
		mi.position = pos
		w.add_child(mi)
	else:
		var base := CylinderMesh.new()
		base.top_radius = 2.4
		base.bottom_radius = 2.6
		base.height = 0.4
		_mesh(base, pos + Vector3(0, 0.2, 0), EnvKit.toon(Color("3a4258")))
	var glass := CylinderMesh.new()
	glass.top_radius = 2.1
	glass.bottom_radius = 2.1
	glass.height = 3.6
	glass.radial_segments = 24
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.6, 0.85, 1.0, 0.18)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.emission_enabled = true
	gm.emission = Color(0.4, 0.6, 1.0)
	gm.emission_energy_multiplier = 0.3
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(glass, pos + Vector3(0, 2.2, 0), gm)
	if not forged:
		var ring := TorusMesh.new()
		ring.inner_radius = 2.0
		ring.outer_radius = 2.3
		for y in [0.5, 4.0]:
			_mesh(ring, pos + Vector3(0, y, 0), EnvKit.toon(UI.RIFT, 1.5))
	label3d(String(o.label), pos + Vector3(0, 5.3, 0), 44, UI.RIFT.lightened(0.3))
	w.obstacles.append([Vector2(pos.x, pos.z), 2.4])
	w.add_interactable(o.id, pos, "E  Open Revival Chamber", 0.0, func(): Game.main.open_screen("revival"), 4.2)


func _build_gate(pos: Vector3, o: Dictionary) -> void:
	var target: String = o.target
	var unlocked := Campaign.region_unlocked(Game.profile, target)
	var col := DataDB.element_color({"verdant_basin": "nature", "shattered_mesa": "stone", "ember_caldera": "flame"}.get(target, "tide"))
	if PropKit.has("gate_arch"):
		var arch := MeshInstance3D.new()
		arch.mesh = PropKit.mesh("gate_arch")
		arch.position = pos
		arch.rotation.y = PI if pos.z < 0.0 else 0.0  # carved face toward the plaza
		w.add_child(arch)
		for side in [-1, 1]:
			w.obstacles.append([Vector2(pos.x + 2.05 * side, pos.z), 0.7])
	else:
		for side in [-1, 1]:
			_solid_box(pos + Vector3(2.0 * side, 2.2, 0), Vector3(0.8, 4.4, 0.8), Color("5a6078"))
		_solid_box(pos + Vector3(0, 4.6, 0), Vector3(5.0, 0.7, 1.0), Color("5a6078"), 0.0, false)
	var q := QuadMesh.new()
	q.size = Vector2(3.2, 4.0)
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/portal.gdshader")
	m.set_shader_parameter("color", col if unlocked else Color(0.35, 0.35, 0.4))
	m.set_shader_parameter("intensity", 1.3 if unlocked else 0.5)
	var portal := _mesh(q, pos + Vector3(0, 2.1, 0), m)
	portal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var name: String = DataDB.region(target).get("name", target)
	label3d(name.to_upper() + ("" if unlocked else "\n(SEALED)"), pos + Vector3(0, 6.0, 0), 40, col.lightened(0.3) if unlocked else UI.MUTED)
	var prompt := "E  Travel to %s" % name if unlocked else "Sealed"
	w.add_interactable(o.id, pos + Vector3(0, 0, 1.2), prompt, 0.0, func(): w.use_gate(target), 3.4)


## Pools per liquid: [centre, size]. Also read by WorldScene to keep props out.
const POOLS := {
	"water": [[Vector3(-28, 0.04, 8), Vector2(14, 10)], [Vector3(30, 0.04, -26), Vector2(12, 14)]],
	"lava": [[Vector3(-26, 0.05, 14), Vector2(12, 8)], [Vector3(26, 0.05, 12), Vector2(10, 12)], [Vector3(-30, 0.05, -22), Vector2(9, 9)]],
}


func build_field() -> void:
	var th := EnvKit.theme(w.theme_id)
	for liquid in POOLS:
		if th.has(liquid):
			for pl in POOLS[liquid]:
				_pool(th[liquid], pl[0], pl[1], 2.2 if liquid == "lava" else 0.0)
	if w.region.has("rift"):
		var rp := Vector3(w.region.rift[0], 0, w.region.rift[1])
		var disc := CylinderMesh.new()
		disc.top_radius = 7.0
		disc.bottom_radius = 7.2
		disc.height = 0.12
		disc.radial_segments = 40
		_mesh(disc, rp + Vector3(0, 0.03, 4), EnvKit.toon(Color(th.path).darkened(0.15)))
		EnvKit.rift(w, rp, 1.6)
		w.obstacles.append([Vector2(rp.x, rp.z), 2.0])
		if w.region_id == "shattered_mesa" and not Game.profile.has_flag("trainer:brask"):
			# The Syndicate drilling rig.
			_solid_box(rp + Vector3(5, 3, 0), Vector3(2.2, 6, 2.2), Color("3a3a3a"))
			_solid_box(rp + Vector3(5, 6.4, 0), Vector3(3.4, 0.6, 3.4), Color("ff7b2e"), 0.0, false)
	if w.region.has("exit"):
		var ep := Vector3(w.region.exit[0], 0, w.region.exit[1])
		for side in [-1, 1]:
			_solid_box(ep + Vector3(1.8 * side, 1.8, 0), Vector3(0.7, 3.6, 0.7), Color("5a6078"))
		var q := QuadMesh.new()
		q.size = Vector2(2.8, 3.4)
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/portal.gdshader")
		m.set_shader_parameter("color", Color("6fd0ff"))
		_mesh(q, ep + Vector3(0, 1.8, 0), m)
		label3d("TO STATION", ep + Vector3(0, 4.4, 0), 40, Color("6fd0ff"))
		w.add_interactable("exit", ep + Vector3(0, 0, -1.2), "E  Return to the Station", 0.0, func():
			Audio.sfx("portal")
			Game.main.travel("hub", w.region_id), 3.4)
	for s in w.region.get("fossil_sites", []):
		_build_site(s)
	for r in w.region.get("relics", []):
		if not Game.profile.relics.has(r.id):
			_build_relic(r)


## Hidden amber relic: a small honey-coloured crystal tucked among the
## scenery, with a faint pulse and no beacon, found by exploring.
func _build_relic(r: Dictionary) -> void:
	var pos := Vector3(r.pos[0], 0, r.pos[1])
	var root := Node3D.new()
	root.position = pos
	w.add_child(root)
	var amber := Color("ffb347")
	var crys := MeshInstance3D.new()
	if PropKit.has("crystal_cluster"):
		crys.mesh = PropKit.mesh("crystal_cluster")
		crys.material_override = PropKit.crystal_material(amber, 2.2)
		crys.scale = Vector3.ONE * 0.7
	else:
		crys.mesh = EnvKit.crystal_mesh()
		crys.material_override = EnvKit.toon(amber, 1.5)
		crys.scale = Vector3.ONE * 0.35
	crys.rotation.y = float(hash(r.id) % 628) * 0.01
	root.add_child(crys)
	var tw := crys.create_tween().set_loops()
	tw.tween_property(crys, "position:y", 0.45, 1.1).set_trans(Tween.TRANS_SINE)
	tw.tween_property(crys, "position:y", 0.25, 1.1).set_trans(Tween.TRANS_SINE)
	crys.position.y = 0.25
	w.relic_nodes[r.id] = root
	w.add_interactable("relic:" + r.id, pos, "E  Pick up amber relic", 0.0, func(): w.collect_relic(r.id), 2.4)


func _pool(colors: Array, pos: Vector3, size: Vector2, emissive: float) -> void:
	EnvKit.pool(w, colors, pos, size, emissive)
	# Pools are impassable: approximate with a few circles.
	var r := minf(size.x, size.y) * 0.5
	var n := int(ceil(maxf(size.x, size.y) / minf(size.x, size.y)))
	for i in n:
		var t := (i + 0.5) / n - 0.5
		var c := Vector2(pos.x + (t * size.x if size.x > size.y else 0.0), pos.z + (t * size.y if size.y >= size.x else 0.0))
		w.obstacles.append([c, r])


func _build_site(s: Dictionary) -> void:
	var visible := Campaign.site_visible(Game.profile, s)
	if not visible:
		return
	var pos := Vector3(s.pos[0], 0, s.pos[1])
	var dug: bool = Game.profile.dug_sites.has(s.id)
	var rare: bool = s.get("rare", false)
	var root := Node3D.new()
	root.position = pos
	w.add_child(root)
	var glow_col := Color("ffd166") if rare else Color("8ff0ff")
	var crys := MeshInstance3D.new()
	if PropKit.has("dig_site"):
		var site := MeshInstance3D.new()
		site.mesh = PropKit.mesh("dig_site")
		site.rotation.y = float(hash(s.id) % 628) * 0.01
		root.add_child(site)
		crys.mesh = PropKit.mesh("crystal_cluster")
		crys.material_override = PropKit.crystal_material(glow_col, 1.6)
		crys.position = Vector3(0.0, 0.12, 0.0)
		crys.scale = Vector3.ONE * 0.55
	else:
		var mound := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.3
		sm.height = 1.2
		sm.radial_segments = 12
		sm.rings = 4
		mound.mesh = sm
		mound.scale = Vector3(1.0, 0.5, 1.0)
		mound.material_override = EnvKit.toon(Color(EnvKit.theme(w.theme_id).path).darkened(0.25))
		root.add_child(mound)
		crys.mesh = EnvKit.crystal_mesh()
		crys.position = Vector3(0.2, 0.55, 0.1)
		crys.scale = Vector3.ONE * 0.45
		crys.rotation = Vector3(0.4, 0, 0.3)
		crys.material_override = EnvKit.toon(glow_col, 2.2)
	root.add_child(crys)
	var light := OmniLight3D.new()
	light.light_color = glow_col
	light.light_energy = 1.5
	light.omni_range = 5.0
	light.position.y = 1.2
	root.add_child(light)
	var label := Label3D.new()
	label.text = "◆" if not rare else "★"
	label.font_size = 64
	label.outline_size = 12
	label.modulate = glow_col
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 2.2
	label.pixel_size = 0.01
	root.add_child(label)
	var tw := label.create_tween().set_loops()
	tw.tween_property(label, "position:y", 2.6, 0.9).set_trans(Tween.TRANS_SINE)
	tw.tween_property(label, "position:y", 2.2, 0.9).set_trans(Tween.TRANS_SINE)
	w.site_nodes[s.id] = {"root": root, "crystal": crys, "light": light, "label": label}
	if dug:
		w.mark_dug(s.id)
	else:
		w.add_interactable("site:" + s.id, pos, "Hold E  Dig %sfossil site" % ("rare " if rare else ""), w.DIG_TIME, func(): w.dig(s.id), 2.8)


## The Team Terminal also rests the team, so the Station is the place to heal.
static func _use_terminal() -> void:
	Game.rest_team()
	Game.main.open_screen("team")
