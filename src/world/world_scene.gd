extends Node3D
## One explorable region built from data/campaign.json: terrain, props,
## collision, NPCs, fossil sites, wild dinosaurs, gates/portals and the
## player. Gameplay effects go through src/core; screen changes go through
## Game.main (src/main.gd).

const DataDB = preload("res://src/core/data_db.gd")
const Campaign = preload("res://src/core/campaign.gd")
const Dialogue = preload("res://src/core/dialogue.gd")
const EnvKit = preload("res://src/world/env_kit.gd")
const Humanoid = preload("res://src/world/humanoid.gd")
const Player = preload("res://src/world/player.gd")
const Companion = preload("res://src/world/companion.gd")
const WildDino = preload("res://src/world/wild_dino.gd")
const DinoBuilder = preload("res://src/visual/dino_builder.gd")
const Vfx = preload("res://src/visual/vfx.gd")
const HUD = preload("res://src/ui/hud.gd")
const TouchControls = preload("res://src/ui/touch_controls.gd")
const RegionBuilder = preload("res://src/world/region_builder.gd")
const UI = preload("res://src/ui/ui_kit.gd")

const INTERACT_RADIUS := 3.2
const DIG_TIME := 1.4
const WILD_RESPAWN := 25.0

var region_id := "hub"
var region: Dictionary = {}
var theme_id := "station"
var half := 26.0
var spawn_override = null  # Vector3 or null
var spawn_yaw := 0.0

var player
var companion
var hud
var touch  # on-screen controls, shown while the touchscreen is in use
var hud_layer: CanvasLayer
var rng := RandomNumberGenerator.new()
var obstacles: Array = []  # [Vector2 centre, radius]
var interactables: Array = []  # dicts: pos, radius, prompt, hold, action, id
var npc_nodes := {}
var site_nodes := {}
var relic_nodes := {}
var far_labels: Array = []  # world signs and name tags, scaled with distance
var wild_root: Node3D
var wilds: Array = []
var beacon: Node3D
var cinematic_camera: Camera3D
var _focus = null
var _hold := 0.0
var _immune_until := 0
var _busy := false  # cinematic, dialogue or battle in progress
var _respawns: Array = []  # times (msec) at which to spawn a replacement wild
var _pos_timer := 0.0


func setup(p_region_id: String, p_spawn = null, p_yaw: float = 0.0) -> void:
	region_id = p_region_id
	spawn_override = p_spawn
	spawn_yaw = p_yaw


func _ready() -> void:
	region = DataDB.region(region_id)
	theme_id = EnvKit.theme_for_region(region_id)
	half = float(region.get("half_size", 40))
	rng.seed = hash(region_id)
	EnvKit.make_environment(self, theme_id, Game)
	EnvKit.ground(self, theme_id, half, 2.6 if region_id != "hub" else 0.0)
	_build_collision_bounds()
	var keep := _keep_clear()
	var builder = RegionBuilder.new(self)
	if region_id == "hub":
		builder.build_hub()
	else:
		builder.build_field()
	obstacles.append_array(EnvKit.scatter(self, theme_id, half - 2.0, 0.55 if region_id == "hub" else 1.0, keep, rng))
	EnvKit.boundary(self, theme_id, half, rng)
	_build_obstacle_collision()
	_build_npcs()
	_spawn_player()
	wild_root = Node3D.new()
	add_child(wild_root)
	for i in int(region.get("wild_count", 0)):
		_spawn_wild(true)
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 2
	add_child(hud_layer)
	hud = HUD.new()
	hud_layer.add_child(hud)
	hud.set_region(region_id)
	touch = TouchControls.new()
	touch.world = self
	hud_layer.add_child(touch)
	refresh()
	Audio.music(String(region.get("music", "field")), 1.2)


# --------------------------------------------------------------- building

func _keep_clear() -> Array:
	var keep: Array = []
	var sp: Array = region.get("spawn", [0, 0])
	keep.append([Vector2(sp[0], sp[1]), 7.0])
	for k in ["exit", "rift"]:
		if region.has(k):
			keep.append([Vector2(region[k][0], region[k][1]), 9.0])
	for n in region.get("npcs", []):
		keep.append([Vector2(n.pos[0], n.pos[1]), 6.0])
	for s in region.get("fossil_sites", []):
		keep.append([Vector2(s.pos[0], s.pos[1]), 4.0])
	for r in region.get("relics", []):
		keep.append([Vector2(r.pos[0], r.pos[1]), 3.0])
	for o in region.get("objects", []):
		keep.append([Vector2(o.pos[0], o.pos[1]), 7.0])
	if region_id == "hub":
		keep.append([Vector2(0, 0), 18.5])  # plaza
		for b in RegionBuilder.STATION:
			keep.append([Vector2(b[1].x, b[1].z), b[3] + 1.5])
	else:
		var th := EnvKit.theme(theme_id)
		for liquid in RegionBuilder.POOLS:
			if th.has(liquid):
				for pl in RegionBuilder.POOLS[liquid]:
					keep.append([Vector2(pl[0].x, pl[0].z), pl[1].length() * 0.5 + 1.0])
	return keep


func _build_collision_bounds() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	add_child(body)
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	body.add_child(floor_shape)
	for i in 4:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(half * 2.0 + 4.0, 8.0, 2.0)
		cs.shape = box
		var horizontal := i < 2
		var sign := -1.0 if i % 2 == 0 else 1.0
		if horizontal:
			cs.position = Vector3(0, 4, sign * (half + 1.0))
		else:
			cs.position = Vector3(sign * (half + 1.0), 4, 0)
			cs.rotation.y = PI / 2
		body.add_child(cs)


func _build_obstacle_collision() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	add_child(body)
	for o in obstacles:
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = float(o[1])
		cyl.height = 4.0
		cs.shape = cyl
		cs.position = Vector3(o[0].x, 2.0, o[0].y)
		body.add_child(cs)


func use_gate(target: String) -> void:
	if not Campaign.region_unlocked(Game.profile, target):
		Audio.sfx("ui_deny")
		Game.notify(String(DataDB.region(target).get("locked_text", "Sealed.")), "warn")
		return
	Audio.sfx("portal")
	Game.main.travel(target)


func mark_dug(site_id: String) -> void:
	var n: Dictionary = site_nodes.get(site_id, {})
	if n.is_empty():
		return
	n.crystal.visible = false
	n.light.visible = false
	n.label.visible = false


func dig(site_id: String) -> void:
	var r := Campaign.dig_site(Game.profile, region_id, site_id)
	if not r.ok:
		Game.notify(r.reason, "warn")
		return
	_remove_interactable("site:" + site_id)
	Game.rumble(0.4, 0.2, 0.25)
	var n: Dictionary = site_nodes.get(site_id, {})
	var pos: Vector3 = n.root.global_position if n else player.global_position
	Audio.sfx("fossil_found")
	Vfx.burst(self, pos + Vector3.UP * 0.6, "rift", 1.2)
	Vfx.dust(self, pos, 1.5)
	mark_dug(site_id)
	for sp in r.drops:
		var have: int = Game.profile.fossils.count(sp)
		var need: int = Game.profile.fossils.required(sp)
		Game.notify("Found %d %s fragment%s  (%d/%d)%s" % [int(r.drops[sp]), DataDB.get_species(sp).get("name", sp), "s" if int(r.drops[sp]) > 1 else "", have, need,
			" · Ready to revive!" if have >= need else ""], "reward")
	Game.announce_quests(r.get("quests", []))
	Game.announce_level_ups(r.get("quest_rewards", {}).get("level_ups", []))
	Game.save_game(true)
	refresh()


func collect_relic(relic_id: String) -> void:
	var r := Campaign.collect_relic(Game.profile, region_id, relic_id)
	if not r.ok:
		Game.notify(r.reason, "warn")
		return
	_remove_interactable("relic:" + relic_id)
	var node: Node3D = relic_nodes.get(relic_id)
	var pos: Vector3 = node.global_position if node else player.global_position
	if node:
		node.queue_free()
		relic_nodes.erase(relic_id)
	Game.rumble(0.3, 0.1, 0.2)
	Audio.sfx("fossil_found")
	Vfx.burst(self, pos + Vector3.UP * 0.5, "flame", 0.8)
	var c := Campaign.relic_count(Game.profile, region_id)
	Game.notify("Amber relic %d/%d  ·  %s  ·  +%d XP to the team" % [c[0], c[1], _fragment_text(r.fragments), r.xp], "reward")
	if r.set_complete:
		Game.notify("All relics in %s found!  %s  ·  +%d XP" % [region.get("name", region_id), _fragment_text(r.bonus.fragments), r.bonus.xp], "reward")
	Game.announce_level_ups(r.level_ups)
	Game.save_game(true)
	refresh()


func _fragment_text(frags: Dictionary) -> String:
	var parts: Array = []
	for sp in frags:
		parts.append("%d %s fragment%s" % [int(frags[sp]), DataDB.get_species(sp).get("name", sp), "s" if int(frags[sp]) > 1 else ""])
	return ", ".join(parts)


func _label3d(text: String, pos: Vector3, size: int = 48, color: Color = Color.WHITE) -> Label3D:
	return RegionBuilder.new(self).label3d(text, pos, size, color)


func _build_npcs() -> void:
	for n in region.get("npcs", []):
		var pos := Vector3(n.pos[0], 0, n.pos[1])
		var h = Humanoid.create(n.get("look", {}), String(n.get("id", "")))
		h.position = pos
		add_child(h)
		var sp: Array = region.get("spawn", [0, 0])
		var face := Vector3(sp[0], 0, sp[1]) - pos
		h.rotation.y = atan2(-face.x, -face.z)
		obstacles.append([Vector2(pos.x, pos.z), 0.6])
		var name := _label3d(String(n.name), pos + Vector3(0, 2.5, 0), 40, UI.TEXT)
		name.set_meta("fade_far", true)
		var marker := _label3d("", pos + Vector3(0, 3.2, 0), 72, UI.AMBER)
		var trainer_id: String = n.get("trainer", "")
		if trainer_id != "":
			var t := DataDB.trainer(trainer_id)
			name.text = "%s\n%s" % [n.name, t.get("title", "")]
			if t.get("boss", false):
				# Boss trainers stand with their lead dinosaur.
				var lead_sp: String = t.team[0][0]
				var d := DinoBuilder.build(lead_sp)
				var side := Basis(Vector3.UP, h.rotation.y) * Vector3(2.6, 0, 0.4)
				d.position = pos + side
				d.rotation.y = h.rotation.y
				add_child(d)
				obstacles.append([Vector2(d.position.x, d.position.z), 1.2])
		npc_nodes[n.id] = {"node": h, "marker": marker, "label": name, "data": n}
		add_interactable("npc:" + n.id, pos, "E  Talk to %s" % String(n.name).split(",")[0], 0.0, func(): _talk(n.id), 3.0)


## World-space signs and name tags shrink to unreadable specks at range;
## grow them with camera distance (up to 1.6x) so they stay legible across a
## region. Quest markers stay above their (scaled) name tag. Name tags and
## object captions (but not landmark signs or quest markers) fade out with
## distance so far-off text doesn't pile up over the view. When two labels
## overlap on screen the farther one fades out (landmark signs win over name
## tags), and labels behind the top-corner HUD plates fade too.
const LABEL_FADE_NEAR := 20.0
const LABEL_FADE_FAR := 32.0
const LABEL_FADE_STEP := 0.12  # alpha change per frame when a label is hidden/revealed
## Top-corner HUD plates (region title, objective) in 1280x720 UI units:
## [left edge from the left side, width, bottom]; the right plate is measured
## from the right side.
const HUD_LEFT_PLATE := Vector3(0.0, 405.0, 84.0)
const HUD_RIGHT_PLATE := Vector3(0.0, 365.0, 84.0)

func _scale_npc_labels() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var from := cam.global_position
	var vp := get_viewport().get_visible_rect().size
	var ui_k := vp.y / 720.0
	var px_per_m := vp.y / (2.0 * tan(deg_to_rad(cam.fov) * 0.5))
	var hud_left := Rect2(HUD_LEFT_PLATE.x * ui_k, 0.0, HUD_LEFT_PLATE.y * ui_k, HUD_LEFT_PLATE.z * ui_k)
	var hud_right := Rect2(vp.x - HUD_RIGHT_PLATE.y * ui_k, 0.0, HUD_RIGHT_PLATE.y * ui_k, HUD_RIGHT_PLATE.z * ui_k)
	var on_screen: Array = []
	for l in far_labels:
		if not is_instance_valid(l):
			continue
		var dist := from.distance_to(l.global_position)
		l.scale = Vector3.ONE * clampf(dist / 12.0, 1.0, 1.6)
		var a := 1.0
		if l.has_meta("fade_far"):
			a = 1.0 - smoothstep(LABEL_FADE_NEAR, LABEL_FADE_FAR, dist)
		# Quest markers ("!", "?") are single glyphs and always stay.
		if a <= 0.01 or l.text.length() <= 1 or cam.is_position_behind(l.global_position):
			_set_label_alpha(l, a, true)
			continue
		var lines: PackedStringArray = l.text.split("\n")
		var longest := 0
		for s in lines:
			longest = maxi(longest, s.length())
		var h: float = l.font_size * l.pixel_size * l.scale.y * px_per_m / maxf(dist, 0.1)
		var size := Vector2(longest * 0.75 * h, lines.size() * 1.0 * h)
		# The estimate is shrunk a little so labels that only graze each other
		# (or a HUD plate) stay up.
		size *= 0.85
		var rect := Rect2(cam.unproject_position(l.global_position) - size * 0.5, size)
		on_screen.append({"l": l, "r": rect, "d": dist + (0.0 if not l.has_meta("fade_far") else 1000.0), "a": a})
	# Landmarks first, then nearest first: each label is hidden if it overlaps
	# one already kept or sits behind a HUD plate.
	on_screen.sort_custom(func(x, y): return x.d < y.d)
	var kept: Array = []
	for e in on_screen:
		var r: Rect2 = e.r
		var clear := not (r.intersects(hud_left) or r.intersects(hud_right))
		if clear:
			for k in kept:
				if r.intersects(k):
					clear = false
					break
		if clear:
			kept.append(r)
		_set_label_alpha(e.l, e.a if clear else 0.0, false)
	for id in npc_nodes:
		var e: Dictionary = npc_nodes[id]
		var label: Label3D = e.label
		e.marker.position.y = 2.5 + 0.7 * label.scale.y * (1.5 if "\n" in label.text else 1.0)


## Moves a label's visibility towards `target` (times its own base alpha);
## `instant` skips the easing (distance fades are already gradual).
func _set_label_alpha(l: Label3D, target: float, instant: bool) -> void:
	if not l.has_meta("base_alpha"):
		l.set_meta("base_alpha", l.modulate.a)
	var cur: float = target if instant else move_toward(float(l.get_meta("vis", target)), target, LABEL_FADE_STEP)
	l.set_meta("vis", cur)
	var base: float = l.get_meta("base_alpha")
	l.modulate.a = base * cur
	l.outline_modulate.a = cur
	l.visible = cur > 0.01


func _talk(npc_id: String) -> void:
	var b := Dialogue.branch_for(npc_id, Game.profile)
	if b.is_empty():
		return
	var node: Dictionary = npc_nodes.get(npc_id, {})
	if node:
		var h: Node3D = node.node
		var to: Vector3 = player.global_position - h.global_position
		h.rotation.y = atan2(-to.x, -to.z)
	_busy = true
	player.input_enabled = false
	Game.main.show_dialogue(b.get("lines", []), func():
		_busy = false
		player.input_enabled = true
		var r := Dialogue.apply_actions(Game.profile, b.get("actions", []))
		for qid in r.started:
			Game.notify("New quest: %s" % DataDB.quest(qid).get("title", qid), "quest")
		Game.announce_quests(r.completed)
		Game.announce_level_ups(r.level_ups)
		refresh()
		if r.battle != "":
			_start_trainer_battle(r.battle))


func _start_trainer_battle(trainer_id: String) -> void:
	_busy = true
	Game.main.start_battle(Dialogue.trainer_battle_config(trainer_id, Game.profile), self)


# ---------------------------------------------------------------- player

func _spawn_player() -> void:
	player = Player.new()
	add_child(player)
	var pos: Vector3
	if spawn_override != null:
		pos = spawn_override
	else:
		var sp: Array = region.get("spawn", [0, 0])
		pos = Vector3(sp[0], 0, sp[1])
	player.global_position = pos + Vector3(0, 0.1, 0)
	player.set_view_yaw(spawn_yaw)
	player.model.rotation.y = spawn_yaw
	companion = Companion.new()
	companion.player = player
	companion.obstacles = obstacles
	add_child(companion)
	_refresh_companion()
	companion.place_near(pos)


func _refresh_companion() -> void:
	var lead = Game.profile.lead()
	companion.set_species(lead.species_id if lead else "")


# ----------------------------------------------------------------- wilds

func _spawn_wild(initial: bool) -> void:
	if not region.has("wild_table"):
		return
	var pick := Campaign.roll_wild(region_id, rng)
	var pos := Vector3.ZERO
	for attempt in 30:
		pos = Vector3(rng.randf_range(-half + 6, half - 6), 0, rng.randf_range(-half + 6, half - 6))
		var ok := pos.distance_to(player.global_position) > (18.0 if initial else 28.0)
		for o in obstacles:
			if Vector2(pos.x, pos.z).distance_to(o[0]) < float(o[1]) + 2.5:
				ok = false
				break
		for n in region.get("npcs", []):
			if Vector2(pos.x, pos.z).distance_to(Vector2(n.pos[0], n.pos[1])) < 10.0:
				ok = false
		if ok:
			break
	var w = WildDino.new()
	w.setup(pick[0], int(pick[1]), pos, player, obstacles, half, rng.randi())
	w.world = self
	w.encounter.connect(_on_wild_encounter)
	wild_root.add_child(w)
	wilds.append(w)


func encounters_allowed() -> bool:
	return not _busy and Time.get_ticks_msec() > _immune_until and Game.profile.team.size() > 0


func _on_wild_encounter(w) -> void:
	if not encounters_allowed():
		w.stun(2.0)
		return
	_busy = true
	player.input_enabled = false
	var name: String = DataDB.get_species(w.species_id).get("name", w.species_id)
	var cfg := {"kind": "wild", "personality": "wild", "region": region_id,
		"enemy_team": [[w.species_id, w.level]], "enemy_name": "Wild " + name}
	Game.main.start_battle(cfg, self, w)


## Called by main.gd when a battle launched from this world ends.
func on_battle_finished(outcome: Dictionary, wild) -> void:
	_busy = false
	player.input_enabled = true
	player.camera.current = true
	_immune_until = Time.get_ticks_msec() + 3500
	var res: String = outcome.get("result", "")
	if wild and is_instance_valid(wild):
		if res == "victory":
			wild.state = "gone"
			Vfx.burst(self, wild.global_position + Vector3.UP, "rift", 1.0)
			wilds.erase(wild)
			wild.queue_free()
			_respawns.append(Time.get_ticks_msec() + int(WILD_RESPAWN * 1000.0))
		else:
			wild.stun(5.0)
	if outcome.get("action", "") == "retreat":
		var sp: Array = region.get("spawn", [0, 0])
		player.global_position = Vector3(sp[0], 0.1, sp[1])
		companion.place_near(player.global_position)
		Game.notify("You retreat to safety to let your team recover.", "info")
	var summary: Dictionary = outcome.get("summary", {})
	Game.announce_quests(summary.get("quests", []))
	refresh()
	_refresh_companion()
	Audio.music(String(region.get("music", "field")), 1.0)


# ------------------------------------------------------------ interaction

func add_interactable(id: String, pos: Vector3, prompt: String, hold: float, action: Callable, radius: float = INTERACT_RADIUS) -> void:
	interactables.append({"id": id, "pos": pos, "prompt": prompt, "hold": hold, "action": action, "radius": radius})


func _remove_interactable(id: String) -> void:
	for i in range(interactables.size() - 1, -1, -1):
		if interactables[i].id == id:
			interactables.remove_at(i)


func _process(delta: float) -> void:
	if player == null:
		return
	_pos_timer += delta
	if _pos_timer > 1.0:
		_pos_timer = 0.0
		Game.profile.region = region_id
		Game.profile.position = player.global_position
		Game.profile.has_position = true
	if beacon and beacon.visible:
		# The additive pillar must never fill the camera's view.
		var near := Vector2(player.global_position.x - beacon.global_position.x, player.global_position.z - beacon.global_position.z).length() < 12.0
		beacon.get_child(0).visible = not near
	_scale_npc_labels()
	for t in _respawns.duplicate():
		if Time.get_ticks_msec() > t:
			_respawns.erase(t)
			_spawn_wild(false)
	if _busy or not player.input_enabled:
		hud.show_prompt("")
		return
	var best = null
	var best_d := 1e9
	for it in interactables:
		var d: float = Vector2(player.global_position.x - it.pos.x, player.global_position.z - it.pos.z).length()
		if d < float(it.radius) and d < best_d:
			best = it
			best_d = d
	if best != _focus:
		_focus = best
		_hold = 0.0
	if _focus == null:
		hud.show_prompt("")
		return
	if float(_focus.hold) > 0.0:
		if Input.is_action_pressed("interact"):
			_hold += delta
			if int(_hold * 6.0) != int((_hold - delta) * 6.0):
				Audio.sfx("dig", -8.0)
			if _hold >= float(_focus.hold):
				var it = _focus
				_focus = null
				_hold = 0.0
				it.action.call()
				return
		else:
			_hold = maxf(0.0, _hold - delta * 2.0)
		hud.show_prompt(_focus.prompt, _hold / float(_focus.hold))
	else:
		hud.show_prompt(_focus.prompt)


func _unhandled_input(event: InputEvent) -> void:
	if _busy or player == null or not player.input_enabled:
		return
	if event.is_action_pressed("interact") and _focus != null and float(_focus.hold) <= 0.0:
		get_viewport().set_input_as_handled()
		Audio.sfx("ui_confirm", -6.0)
		_focus.action.call()
	elif event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		Game.main.open_screen("pause")
	elif event.is_action_pressed("menu_team"):
		Game.main.open_screen("team")
	elif event.is_action_pressed("menu_collection"):
		Game.main.open_screen("collection")
	elif event.is_action_pressed("menu_fossils"):
		Game.main.open_screen("fossils")
	elif event.is_action_pressed("menu_quests"):
		Game.main.open_screen("journal")
	elif event.is_action_pressed("menu_map"):
		Game.main.open_screen("map")


## Re-read the profile: HUD, NPC markers, guidance beacon, companion.
func refresh() -> void:
	hud.refresh(Game.profile)
	for id in npc_nodes:
		npc_nodes[id].marker.text = Dialogue.marker_for(id, Game.profile)
	_update_beacon()
	_refresh_companion()


## A light pillar over the current main-story objective in this region.
func _update_beacon() -> void:
	var target = null
	for qid in Game.profile.quests.active_ids():
		var q := DataDB.quest(qid)
		if q.get("kind", "") != "main":
			continue
		for o in q.get("objectives", []):
			if o.get("type", "") == "defeat_trainer":
				var tid: String = o.target
				var tregion: String = DataDB.trainer(tid).get("region", "")
				if tregion == region_id and npc_nodes.has(tid):
					# local positions: refresh() can run while the world is
					# detached from the tree during a battle
					target = npc_nodes[tid].node.position
				elif region_id == "hub":
					for ob in region.get("objects", []):
						if ob.get("target", "") == tregion:
							target = Vector3(ob.pos[0], 0, ob.pos[1])
	if target == null:
		if beacon:
			beacon.visible = false
		return
	if beacon == null:
		beacon = Node3D.new()
		add_child(beacon)
		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.35
		cyl.bottom_radius = 0.6
		cyl.height = 40.0
		mi.mesh = cyl
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/portal.gdshader")
		m.set_shader_parameter("color", UI.AMBER)
		m.set_shader_parameter("intensity", 0.6)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position.y = 20.0
		beacon.add_child(mi)
	beacon.visible = true
	beacon.position = target


# ------------------------------------------------------------- cinematics

## Revival sequence at the chamber. Calls `done` when finished.
func play_revival(inst, done: Callable) -> void:
	_busy = true
	player.input_enabled = false
	var chamber := Vector3.ZERO
	for o in region.get("objects", []):
		if o.type == "revival":
			chamber = Vector3(o.pos[0], 0, o.pos[1])
	if cinematic_camera == null:
		cinematic_camera = Camera3D.new()
		cinematic_camera.fov = 50.0
		add_child(cinematic_camera)
	var rig := DinoBuilder.build(inst.species_id)
	add_child(rig)
	rig.position = chamber + Vector3(0, 0.4, 0)
	rig.rotation.y = PI * 0.25
	rig.visible = false
	var h: float = rig.height
	var cam_pos := chamber + Vector3(4.0 + h, 2.0 + h * 0.6, 5.0 + h)
	cinematic_camera.global_transform = Transform3D(Basis(), cam_pos + Vector3(2, 1, 2)).looking_at(chamber + Vector3.UP * 1.5, Vector3.UP)
	cinematic_camera.current = true
	var tw := create_tween()
	tw.tween_property(cinematic_camera, "global_transform", Transform3D(Basis(), cam_pos).looking_at(chamber + Vector3.UP * h * 0.6, Vector3.UP), 3.0).set_trans(Tween.TRANS_SINE)
	Audio.sfx("revive")
	Game.rumble(0.2, 0.0, 1.2)
	get_tree().create_timer(2.6).timeout.connect(func(): Game.rumble(0.6, 0.8, 0.35))
	for i in 6:
		get_tree().create_timer(i * 0.42).timeout.connect(func(): Vfx.aura(self, chamber, "rift", 1.6 - i * 0.15))
	await get_tree().create_timer(2.4).timeout
	Vfx.burst(self, chamber + Vector3.UP * 1.2, "rift", 2.0)
	Vfx.element_hit(self, chamber + Vector3.UP * 1.0, DataDB.get_species(inst.species_id).get("element", "none"), 1.2)
	rig.visible = true
	rig.materialize(1.6)
	Audio.roar_for(h)
	await get_tree().create_timer(2.2).timeout
	var sp := DataDB.get_species(inst.species_id)
	Game.notify("%s revived at Lv %d!" % [sp.get("name", inst.species_id), inst.level], "reward")
	await get_tree().create_timer(1.2).timeout
	rig.queue_free()
	player.camera.current = true
	_busy = false
	player.input_enabled = true
	refresh()
	done.call()
