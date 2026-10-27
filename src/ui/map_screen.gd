extends "res://src/ui/screen.gd"
## Region map: a top-down plan of the current area with the player's
## position and heading, people, fossil sites, gates, the main objective
## and the amber relics already found (hidden ones stay hidden).

const EnvKit = preload("res://src/world/env_kit.gd")
const Campaign = preload("res://src/core/campaign.gd")
const RegionBuilder = preload("res://src/world/region_builder.gd")

const MAP_SIZE := 540.0


func _init() -> void:
	title = "MAP"
	panel_size = Vector2(960, 640)


func _build(b: VBoxContainer) -> void:
	var w = Game.main.world if Game.main else null
	var row := UI.hbox(24)
	b.add_child(row)
	var view := MapView.new()
	view.world = w
	view.custom_minimum_size = Vector2(MAP_SIZE, MAP_SIZE)
	view.focus_mode = Control.FOCUS_ALL  # gives the pad somewhere to rest
	row.add_child(view)
	var side := UI.vbox(8)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(side)
	var rid: String = w.region_id if w else Game.profile.region
	side.add_child(UI.label(String(DataDB.region(rid).get("name", rid)).to_upper(), 22, UI.AMBER, true, 6))
	var rc := Campaign.relic_count(Game.profile, rid)
	if rc[1] > 0:
		side.add_child(UI.label("Amber relics found %d/%d" % rc, 15, UI.GOOD if rc[0] == rc[1] else UI.TEXT))
	var undug := 0
	for s in DataDB.region(rid).get("fossil_sites", []):
		if Campaign.site_visible(Game.profile, s) and not Game.profile.dug_sites.has(s.id):
			undug += 1
	if DataDB.region(rid).has("fossil_sites"):
		side.add_child(UI.label("Fossil sites left %d" % undug, 15, UI.TEXT))
	side.add_child(_gap())
	for item in [["You", UI.AMBER], ["Main objective", UI.RIFT], ["Person", UI.TEXT], ["Fossil site", Color("8ff0ff")],
			["Rare fossil site", Color("ffd166")], ["Excavated site", Color("6a7690")], ["Amber relic (found)", Color("ffb347")],
			["Gate / exit", UI.SKY], ["Wild dinosaur", UI.BAD]]:
		var r := UI.hbox(10)
		var dot := ColorRect.new()
		dot.color = item[1]
		dot.custom_minimum_size = Vector2(14, 14)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(dot)
		r.add_child(UI.label(item[0], 15, UI.MUTED))
		side.add_child(r)
	side.add_child(_gap())
	side.add_child(UI.wrap(UI.label("North is up. Relics you have not found yet are not shown: look off the paths, near the edges of each region.", 13, UI.MUTED)))


func _gap() -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = 8
	return c


func _unhandled_input(event: InputEvent) -> void:
	# M toggles the map from the keyboard. On a pad D-pad down opens it and B
	# closes it, so the D-pad stays free for navigation.
	if event is InputEventKey and event.is_action_pressed("menu_map") and Time.get_ticks_msec() - _opened_ms > 150:
		get_viewport().set_input_as_handled()
		close()
		return
	super(event)


class MapView extends Control:
	const UI = preload("res://src/ui/ui_kit.gd")
	const DataDB = preload("res://src/core/data_db.gd")
	const EnvKit = preload("res://src/world/env_kit.gd")
	const Campaign = preload("res://src/core/campaign.gd")
	const RegionBuilder = preload("res://src/world/region_builder.gd")

	var world
	var _t := 0.0

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _region() -> Dictionary:
		return DataDB.region(world.region_id) if world else DataDB.region(Game.profile.region)

	func _to_map(x: float, z: float) -> Vector2:
		var half := float(_region().get("half_size", 30)) + 6.0
		return Vector2((x / half * 0.5 + 0.5) * size.x, (z / half * 0.5 + 0.5) * size.y)

	func _scale() -> float:
		return size.x / ((float(_region().get("half_size", 30)) + 6.0) * 2.0)

	func _draw() -> void:
		var reg := _region()
		var th := EnvKit.theme(world.theme_id if world else "station")
		var half := float(reg.get("half_size", 30))
		var k := _scale()
		draw_rect(Rect2(Vector2.ZERO, size), Color(UI.INK, 0.9))
		var tl := _to_map(-half, -half)
		var ground := Rect2(tl, Vector2(half * 2.0 * k, half * 2.0 * k))
		draw_rect(ground, Color(th.get("ground_b", Color("3f9440"))).darkened(0.2))
		draw_rect(ground, UI.LINE, false, 2.0)
		# Liquids
		var rid: String = world.region_id if world else ""
		for liquid in RegionBuilder.POOLS:
			if th.has(liquid) and rid != "hub":
				for pl in RegionBuilder.POOLS[liquid]:
					var c: Vector2 = _to_map(pl[0].x, pl[0].z)
					var s: Vector2 = pl[1] * k
					draw_rect(Rect2(c - s * 0.5, s), Color(th[liquid][0], 0.85))
		if rid == "hub":
			draw_circle(_to_map(0, 0), 17.0 * k, Color(1, 1, 1, 0.12))
			for bld in RegionBuilder.STATION:
				var p: Vector3 = bld[1]
				draw_circle(_to_map(p.x, p.z), bld[3] * k, Color("8a96b4"))
		# Gates, exits, rift
		var font := UI.display_font()
		if reg.has("exit"):
			_marker(_to_map(reg.exit[0], reg.exit[1]), UI.SKY, "TO STATION", font)
		if reg.has("rift"):
			draw_circle(_to_map(reg.rift[0], reg.rift[1]), 2.4 * k, Color(UI.RIFT, 0.7))
		for o in reg.get("objects", []):
			var col := UI.SKY
			if o.get("type", "") == "gate" and not Campaign.region_unlocked(Game.profile, String(o.get("target", ""))):
				col = Color("6a7690")
			elif o.get("type", "") != "gate":
				col = UI.TEXT
			_marker(_to_map(o.pos[0], o.pos[1]), col, String(o.get("label", "")), font)
		# Fossil sites
		for s in reg.get("fossil_sites", []):
			if not Campaign.site_visible(Game.profile, s):
				continue
			var col := Color("6a7690") if Game.profile.dug_sites.has(s.id) else (Color("ffd166") if s.get("rare", false) else Color("8ff0ff"))
			var c := _to_map(s.pos[0], s.pos[1])
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -7), c + Vector2(6, 0), c + Vector2(0, 7), c + Vector2(-6, 0)]), col)
		# Found relics only
		for r in reg.get("relics", []):
			if Game.profile.relics.has(r.id):
				draw_circle(_to_map(r.pos[0], r.pos[1]), 4.5, Color("ffb347"))
		# Wild dinosaurs and people
		if world:
			for wd in world.wilds:
				if is_instance_valid(wd):
					draw_circle(_to_map(wd.global_position.x, wd.global_position.z), 4.0, Color(UI.BAD, 0.85))
		for n in reg.get("npcs", []):
			var c := _to_map(n.pos[0], n.pos[1])
			draw_circle(c, 5.0, UI.TEXT)
			draw_string(font, c + Vector2(8, 5), String(n.name).split(",")[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.MUTED)
		# Objective
		if world and world.beacon and world.beacon.visible:
			var c := _to_map(world.beacon.global_position.x, world.beacon.global_position.z)
			var pulse := 9.0 + 3.0 * sin(_t * 4.0)
			draw_arc(c, pulse, 0, TAU, 24, UI.RIFT, 3.0)
		# Player arrow
		if world and world.player:
			var pp: Vector3 = world.player.global_position
			var c := _to_map(pp.x, pp.z)
			var r: float = world.player.model.rotation.y
			var f := Vector2(-sin(r), -cos(r))
			var sd := Vector2(-f.y, f.x)
			var pts := PackedVector2Array([c + f * 12.0, c - f * 7.0 + sd * 7.0, c - f * 3.0, c - f * 7.0 - sd * 7.0])
			draw_colored_polygon(pts, UI.AMBER)
			draw_polyline(pts + PackedVector2Array([pts[0]]), UI.INK, 2.0)
		draw_string(font, Vector2(10, 22), "N ↑", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UI.MUTED)

	func _marker(c: Vector2, col: Color, text: String, font: Font) -> void:
		draw_rect(Rect2(c - Vector2(6, 6), Vector2(12, 12)), col)
		if text != "":
			draw_string(font, c + Vector2(-60, 22), text, HORIZONTAL_ALIGNMENT_CENTER, 120, 12, col)
