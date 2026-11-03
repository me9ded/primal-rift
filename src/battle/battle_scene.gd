extends Node3D
## 3D battle presentation. Owns a BattleModel, builds the arena, plays back
## the model's events with the dinosaur rigs, VFX and the BattleUI, and
## applies rewards through Campaign when the fight ends.
##
## setup(config) keys: kind ("wild"|"trainer"), trainer_id, personality,
## region, enemy_team [[species, level]...], enemy_name, seed.
## Emits `finished(outcome)`; outcome = {"result", "action", "summary"}.

const DataDB = preload("res://src/core/data_db.gd")
const BattleModel = preload("res://src/core/combat/battle_model.gd")
const Rules = preload("res://src/core/combat/combat_rules.gd")
const Campaign = preload("res://src/core/campaign.gd")
const Stats = preload("res://src/core/stats.gd")
const DinoBuilder = preload("res://src/visual/dino_builder.gd")
const Vfx = preload("res://src/visual/vfx.gd")
const EnvKit = preload("res://src/world/env_kit.gd")
const ArenaBuilder = preload("res://src/world/arena_builder.gd")
const BattleUI = preload("res://src/battle/battle_ui.gd")
const Finisher = preload("res://src/battle/finisher.gd")
const FinisherRules = preload("res://src/core/combat/finisher_rules.gd")
const UI = preload("res://src/ui/ui_kit.gd")

signal finished(outcome: Dictionary)
## A finisher cinematic starts / ends (only when the Finishers setting
## shows it). `skipped`: the player skipped it, or the battle was torn down.
signal finisher_started(attacker_side: String, target_side: String, finisher_id: String)
signal finisher_finished(finisher_id: String, skipped: bool)

const SPACING_MIN := 5.4

var config: Dictionary = {}
var model
var ui
var camera: Camera3D
var rigs := {"a": null, "b": null}
var slots := {"a": Vector3(-2.7, 0, 0), "b": Vector3(2.7, 0, 0)}
var enemy_reads: Array = []
var auto_play := false  # tests: pick cards automatically
var auto_continue := true  # with auto_play: also dismiss the results screen
var auto_speed := 8.0  # with auto_play: battle speed
var summary: Dictionary = {}
var _busy := false
var _shake := 0.0
var _cam_home := Transform3D()
var _cam_tween: Tween
var _ended := false
var _team_instances: Array = []
var _floor: ShaderMaterial  # forged arenas: rune circle tinted per element
var _floor_rune := Color(0, 0, 0, 0)
var finisher  # the knockout finisher while it plays (finisher.gd)
var finishers_played := 0  # per battle; read by tests
var _finisher_ko := ""  # side the finisher knocked down
var _finisher_open := false  # finisher_started sent, finisher_finished not yet


func setup(p_config: Dictionary) -> void:
	config = p_config


func _ready() -> void:
	var theme_id := EnvKit.theme_for_region(String(config.get("region", "verdant_basin")))
	_build_arena(theme_id)
	camera = Camera3D.new()
	camera.fov = 50.0
	camera.current = true
	add_child(camera)
	ui = BattleUI.new()
	add_child(ui)
	ui.card_chosen.connect(_on_card)
	ui.run_requested.connect(_on_run)
	ui.pause_requested.connect(func():
		if not _ended and Game.main and not auto_play:
			Game.main.open_screen("pause"))
	ui.result_action.connect(_on_result_action)
	var boss: bool = DataDB.trainer(String(config.get("trainer_id", ""))).get("boss", false)
	Audio.music("boss" if boss else "battle", 0.6)
	_start()


func _start() -> void:
	_ended = false
	_busy = true
	finisher = null
	_finisher_open = false
	finishers_played = 0
	_finisher_ko = ""
	enemy_reads.clear()
	summary = {}
	_team_instances = Game.profile.team_instances()
	if _team_instances.all(func(inst): return inst.is_fainted()):
		for inst in _team_instances:
			inst.heal_full()  # only reachable by benching every healthy dinosaur
	var p_team: Array = BattleModel.build_team_from_instances(_team_instances)
	var e_team: Array = BattleModel.build_enemy_team(config.get("enemy_team", []))
	var cfg := config.duplicate()
	if not cfg.has("seed"):
		cfg["seed"] = Game.rng.randi()
	cfg["full_heal"] = bool(Game.setting("heal_after_battle"))
	model = BattleModel.new(p_team, e_team, cfg)
	ui.hide_results()
	ui.set_reads(enemy_reads)
	ui.set_round(0)
	for side in ["a", "b"]:
		_spawn(side)
	_refresh_plates()
	model.begin()
	_play_intro()


# ------------------------------------------------------------------- arena

func _build_arena(theme_id: String) -> void:
	var th := EnvKit.theme(theme_id)
	EnvKit.make_environment(self, theme_id, Game)
	EnvKit.ground(self, theme_id, 40.0, 0.0)
	if ArenaBuilder.supports(theme_id):
		_floor = ArenaBuilder.build(self, theme_id)
		EnvKit.rift(self, Vector3(0, 0, -19), 1.8)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(theme_id)
	# Arena disc with a glowing rim.
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 8.5
	cyl.bottom_radius = 8.8
	cyl.height = 0.3
	cyl.radial_segments = 48
	disc.mesh = cyl
	disc.material_override = EnvKit.toon(Color(th.path).darkened(0.05))
	disc.position.y = 0.0
	add_child(disc)
	var rim := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 8.35
	tor.outer_radius = 8.7
	tor.rings = 48
	tor.ring_segments = 6
	rim.mesh = tor
	rim.material_override = EnvKit.toon(UI.RIFT, 2.0)
	rim.position.y = 0.16
	rim.scale.y = 0.4
	add_child(rim)
	# Centre line and starting marks.
	for side in [-1, 1]:
		var mark := MeshInstance3D.new()
		var mc := CylinderMesh.new()
		mc.top_radius = 1.6
		mc.bottom_radius = 1.6
		mc.height = 0.02
		mc.radial_segments = 24
		mark.mesh = mc
		mark.material_override = EnvKit.toon((UI.AMBER if side < 0 else UI.BAD).darkened(0.35))
		mark.position = Vector3(2.7 * side, 0.16, 0)
		add_child(mark)
	EnvKit.scatter(self, theme_id, 34.0, 0.9, [[Vector2.ZERO, 13.0]], rng, 13.0)
	EnvKit.rift(self, Vector3(0, 0, -19), 1.8)
	if th.has("lava"):
		EnvKit.pool(self, th.lava, Vector3(-16, 0.05, -8), Vector2(12, 8), 2.2)
		EnvKit.pool(self, th.lava, Vector3(17, 0.05, 6), Vector2(9, 12), 2.2)
	elif th.has("water"):
		EnvKit.pool(self, th.water, Vector3(-17, 0.05, -6), Vector2(12, 9), 0.0)


func _spawn(side: String) -> void:
	if rigs[side]:
		rigs[side].queue_free()
	var c = model.player() if side == "a" else model.enemy()
	var rig = DinoBuilder.build(c.species_id)
	add_child(rig)
	rigs[side] = rig
	_layout()


## Positions both dinosaurs so large species never overlap.
func _layout() -> void:
	var la: float = rigs.a.length if rigs.a else 3.0
	var lb: float = rigs.b.length if rigs.b else 3.0
	var half := maxf(SPACING_MIN, (la + lb) * 0.5 + 1.4) * 0.5
	slots.a = Vector3(-half, 0.15, 0)
	slots.b = Vector3(half, 0.15, 0)
	for side in ["a", "b"]:
		if rigs[side]:
			rigs[side].position = slots[side]
			rigs[side].rotation.y = -PI / 2 if side == "a" else PI / 2
	var dist := half * 2.0
	_cam_home = Transform3D().looking_at(Vector3(0, -0.28, -1).normalized(), Vector3.UP)
	_cam_home.origin = Vector3(0, 3.3 + dist * 0.12, 6.0 + dist * 0.55)
	_cam_home = _cam_home.looking_at(Vector3(0, 1.1, 0), Vector3.UP)


func _reach(att_side: String) -> float:
	var other := "b" if att_side == "a" else "a"
	var dist: float = slots.a.distance_to(slots.b)
	return maxf(0.4, dist - rigs[att_side].length * 0.42 - rigs[other].length * 0.32)


# ------------------------------------------------------------------ camera

func _process(delta: float) -> void:
	if camera == null:
		return
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 2.2)
		var s := _shake * _shake * 0.35
		camera.h_offset = randf_range(-s, s)
		camera.v_offset = randf_range(-s, s)
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0


func shake(amount: float) -> void:
	if Game.setting("camera_shake"):
		_shake = maxf(_shake, amount)


func _cam_to(xf: Transform3D, dur: float) -> void:
	if _cam_tween and _cam_tween.is_valid():
		_cam_tween.kill()
	_cam_tween = create_tween()
	_cam_tween.tween_property(camera, "global_transform", xf, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _cam_home_shot(dur: float = 0.5) -> void:
	_cam_to(_cam_home, dur)


## Over-the-shoulder shot from behind `side` looking at the other dinosaur.
func _cam_attack_shot(side: String, dur: float = 0.35, close: bool = false) -> void:
	var me: Vector3 = slots[side]
	var other: Vector3 = slots["b" if side == "a" else "a"]
	var dir := (other - me).normalized()
	# Pull back for bigger attackers so the near dinosaur frames the shot
	# from a corner instead of filling it.
	var r = rigs.get(side)
	var h: float = r.height if r else 1.5
	var k := 0.75 if close else 1.0
	var back := (2.4 + h * 0.9) * k
	var pos := me - dir * back + Vector3(0, (1.6 + h * 0.5) * k, (2.2 + h * 0.9) * k)
	var look := other.lerp(me, 0.35) + Vector3.UP * (0.6 + h * 0.3)
	var xf := Transform3D(Basis(), pos).looking_at(look, Vector3.UP)
	_cam_to(xf, dur)


func _cam_focus(side: String, dur: float = 0.5) -> void:
	var me: Vector3 = slots[side]
	var r = rigs[side]
	var h: float = r.height if r else 1.5
	var front := Vector3(-1 if side == "b" else 1, 0, 0)
	var pos := me + front * (2.2 + h) + Vector3(0, 1.0 + h * 0.4, 2.6 + h * 0.6)
	_cam_to(Transform3D(Basis(), pos).looking_at(me + Vector3.UP * h * 0.6, Vector3.UP), dur)


# ----------------------------------------------------------------- helpers

func _wait(t: float) -> void:
	await get_tree().create_timer(t / _speed()).timeout


func _speed() -> float:
	return auto_speed if auto_play else float(Game.setting("battle_speed"))


func _refresh_plates() -> void:
	ui.set_plate("a", model.player(), model.player_team)
	ui.set_plate("b", model.enemy(), model.enemy_team)


func _combatant(side: String):
	return model.player() if side == "a" else model.enemy()


func _popup(pos: Vector3, text: String, color: Color, size: int = 72) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = UI.display_font()
	l.font_size = size
	l.outline_size = 18
	l.outline_modulate = UI.INK
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.006
	add_child(l)
	l.global_position = pos + Vector3(randf_range(-0.3, 0.3), 0, 0)
	l.scale = Vector3.ONE * 0.4
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector3.ONE * 1.1, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector3.ONE, 0.08)
	tw.parallel().tween_property(l, "global_position:y", l.global_position.y + 1.2, 0.9).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.3)
	tw.tween_callback(l.queue_free)


func _head_pos(side: String) -> Vector3:
	var r = rigs[side]
	return r.global_position + Vector3.UP * (r.height + 0.5) if r else slots[side] + Vector3.UP * 2.0


# ------------------------------------------------------------------- flow

func _play_intro() -> void:
	_busy = true
	ui.hide_hand()
	var enemy_name: String = config.get("enemy_name", "")
	var kind: String = config.get("kind", "wild")
	camera.global_transform = Transform3D(Basis(), slots.b + Vector3(3.5, 1.6, 4.5)).looking_at(slots.b + Vector3.UP * 1.2, Vector3.UP)
	rigs.a.visible = false
	Audio.sfx("encounter", -4.0)
	var e = model.enemy()
	if kind == "trainer":
		var t := DataDB.trainer(config.get("trainer_id", ""))
		ui.banner("%s" % t.get("name", enemy_name), "%s wants to battle!" % t.get("title", "Tamer"), UI.AMBER, 1.3)
	else:
		ui.banner("WILD %s!" % e.display_name.to_upper(), "A wild dinosaur blocks the way.", DataDB.element_color(e.element), 1.3)
	rigs.b.enter()
	Vfx.burst(self, slots.b + Vector3.UP, "rift", 1.2)
	await _wait(0.6)
	rigs.b.roar()
	Audio.roar_for(rigs.b.height)
	shake(0.5)
	await _wait(1.1)
	_cam_focus("a", 0.6)
	rigs.a.visible = true
	rigs.a.enter()
	Vfx.burst(self, slots.a + Vector3.UP, "rift", 1.2)
	ui.banner("GO, %s!" % model.player().display_name.to_upper(), "", UI.TEXT, 0.8)
	await _wait(0.7)
	rigs.a.roar()
	Audio.roar_for(rigs.a.height)
	await _wait(0.8)
	_cam_home_shot(0.7)
	await _wait(0.7)
	model.intro_finished()
	_begin_select()


func _begin_select() -> void:
	if model.state != BattleModel.State.PLAYER_SELECT:
		return
	_busy = false
	ui.set_round(model.round_number + 1)
	_refresh_plates()
	ui.show_hand(model.player_options(), config.get("kind", "wild") == "wild")
	if auto_play:
		_auto_pick.call_deferred()


func _auto_pick() -> void:
	var opts: Array = model.player_options()
	var best := "brace"
	var best_v := -1.0
	for o in opts:
		if o.usable and float(o.estimate) > best_v:
			best_v = float(o.estimate)
			best = o.id
	_on_card(best)


func _unhandled_input(event: InputEvent) -> void:
	if finisher and finisher.active:
		if _is_skip(event):
			get_viewport().set_input_as_handled()
			finisher.skip()
		return
	if event.is_action_pressed("pause") and not _ended and Game.main and not auto_play:
		get_viewport().set_input_as_handled()
		Game.main.open_screen("pause")
		return
	if _busy or model == null or model.state != BattleModel.State.PLAYER_SELECT:
		return
	for i in 8:
		if event.is_action_pressed("card_%d" % (i + 1)):
			ui.press_card(i)
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("battle_run") and ui.run_button.visible:
		get_viewport().set_input_as_handled()
		_on_run()


## Any deliberate press skips a finisher: tap, click, A / Enter, B / Esc,
## Menu.
func _is_skip(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		return event.pressed
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	for a in ["ui_accept", "interact", "ui_cancel", "pause"]:
		if event.is_action_pressed(a):
			return true
	return false


func _exit_tree() -> void:
	if finisher:
		finisher.abort()  # its slow motion never outlives the battle
		_report_finisher_end()


func _on_card(action_id: String) -> void:
	if _busy:
		return
	var events: Array = model.submit_player_action(action_id)
	if events.is_empty():
		Audio.sfx("ui_deny")
		return
	_busy = true
	ui.hide_hand()
	await _play_events(events)
	model.animation_finished()
	_after_round()


func _on_run() -> void:
	if _busy:
		return
	if model.flee():
		_busy = true
		ui.hide_hand()
		Audio.sfx("whoosh")
		ui.banner("GOT AWAY SAFELY", "", UI.TEXT, 0.8)
		await _wait(1.0)
		Campaign.record_team_hp(model, _team_instances)
		Game.save_game(true)
		_finish({"result": "fled", "action": "continue", "summary": {}})


func _after_round() -> void:
	match model.state:
		BattleModel.State.PLAYER_SELECT:
			_begin_select()
		BattleModel.State.VICTORY, BattleModel.State.DEFEAT:
			_end_battle()


# --------------------------------------------------------------- playback

func _play_events(events: Array) -> void:
	var fin := -1
	if finishers_played == 0 and int(Game.setting("finishers")) > 0:
		fin = FinisherRules.marked(events)
	for i in events.size():
		if not is_inside_tree():
			return
		if i == fin:
			await _play_finisher(events[i])
		else:
			await _play_event(events[i])
	_refresh_plates()


## The battle-ending blow as a cinematic (see finisher.gd). Runs at most
## once per battle; the model's result is already final.
func _play_finisher(ev: Dictionary) -> void:
	ui.add_log(String(ev.get("text", "")))
	finishers_played += 1
	_finisher_ko = ev.target
	finisher = Finisher.new(self, ev)
	_finisher_open = true
	finisher_started.emit(ev.side, ev.target, finisher.style[0])
	await finisher.play()
	_report_finisher_end()
	finisher = null


## finisher_finished, exactly once per finisher_started.
func _report_finisher_end() -> void:
	if finisher and _finisher_open:
		_finisher_open = false
		finisher_finished.emit(finisher.style[0], finisher.skipped)


func _play_event(ev: Dictionary) -> void:
	ui.add_log(String(ev.get("text", "")))
	match String(ev.type):
		"reveal":
			ui.show_reveal(ev.a_action, ev.b_action, model.player().display_name, model.enemy().display_name)
			enemy_reads.append(ev.b_category)
			ui.set_reads(enemy_reads)
			Audio.sfx("card_flip")
			await _wait(0.85)
		"outcome":
			var res: String = ev.result
			var color := UI.TEXT
			var title := ""
			if res.ends_with("_wins"):
				var mine: bool = ev.winner == "a"
				title = "YOU WIN THE EXCHANGE" if mine else "FOE WINS THE EXCHANGE"
				color = UI.GOOD if mine else UI.BAD
			elif res == "clash":
				title = "CLASH!"
				color = UI.AMBER
				Audio.sfx("hit_light", -4.0)
			elif res == "both_brace":
				title = "STANDOFF"
				color = UI.MUTED
			else:
				title = "GUARD BREAK!" if ev.get("guard_broken", false) else "BRACED"
				color = UI.RIFT if ev.get("guard_broken", false) else Color("8fa8cc")
				var bracer := res.substr(0, 1)
				rigs[bracer].brace()
				Audio.sfx("brace", -3.0)
			ui.banner(title, String(ev.text), color, 0.9, true)
			await _wait(0.9)
			ui.clear_reveal()
		"interrupted":
			rigs[ev.side].stagger()
			_popup(_head_pos(ev.side), "INTERRUPTED", UI.MUTED, 48)
			await _wait(0.35)
		"attack":
			await _play_attack(ev)
		"support":
			await _play_support(ev)
		"status":
			var buff: bool = ev.get("kind", "debuff") == "buff"
			Audio.sfx("buff" if buff else "debuff", -4.0)
			var sdef := DataDB.status_def(ev.status)
			_popup(_head_pos(ev.side), String(sdef.get("name", ev.status)).to_upper(), UI.GOOD if buff else UI.BAD, 46)
			Vfx.aura(self, rigs[ev.side].global_position, "heal" if buff else _status_vfx(ev.status), 1.2)
			ui.set_statuses(ev.side, _combatant(ev.side))
			await _wait(0.55)
		"heal":
			Vfx.aura(self, rigs[ev.side].global_position, "heal", 1.1)
			Audio.sfx("heal", -4.0)
			_popup(_head_pos(ev.side), "+%d" % int(ev.amount), UI.GOOD, 64)
			ui.animate_hp(ev.side, int(ev.hp), _combatant(ev.side).max_hp)
			await _wait(0.5)
		"recoil":
			rigs[ev.side].hit(0.4)
			_popup(_head_pos(ev.side), "-%d" % int(ev.amount), Color("ffb0a0"), 48)
			ui.animate_hp(ev.side, int(ev.hp), _combatant(ev.side).max_hp)
			await _wait(0.4)
		"energy":
			ui.set_energy(ev.side, _combatant(ev.side).energy)
			if not ev.get("silent", false):
				_popup(_head_pos(ev.side) + Vector3.UP * 0.4, "%+d ⚡" % int(ev.amount), Color("ffd84a"), 40)
				await _wait(0.3)
		"tick":
			var amt := int(ev.amount)
			if amt < 0:
				rigs[ev.side].hit(0.3)
				Vfx.burst(self, rigs[ev.side].center_position(), _status_vfx(ev.status), 0.5)
				_popup(_head_pos(ev.side), "%d" % amt, UI.BAD, 52)
			else:
				Vfx.aura(self, rigs[ev.side].global_position, "heal", 1.0)
				_popup(_head_pos(ev.side), "+%d" % amt, UI.GOOD, 52)
			ui.animate_hp(ev.side, int(ev.hp), _combatant(ev.side).max_hp)
			await _wait(0.45)
		"status_end":
			ui.set_statuses(ev.side, _combatant(ev.side))
		"faint":
			if ev.side == _finisher_ko:
				# already down: the finisher played the fall
				ui.banner("KNOCKED OUT", String(ev.text), UI.BAD, 0.7, true)
				await _wait(0.6)
				return
			Audio.sfx("faint")
			rigs[ev.side].defeat()
			shake(0.6)
			Vfx.dust(self, rigs[ev.side].global_position, 1.5)
			ui.banner("KNOCKED OUT", String(ev.text), UI.BAD, 0.9, true)
			await _wait(1.3)
		"switch_in":
			ui.add_log("")
			await _wait(0.3)
			_spawn(ev.side)
			_cam_focus(ev.side, 0.5)
			rigs[ev.side].enter()
			Vfx.burst(self, slots[ev.side] + Vector3.UP, "rift", 1.2)
			ui.banner(String(ev.text).to_upper(), "", UI.TEXT, 0.8, true)
			_refresh_plates()
			await _wait(0.6)
			rigs[ev.side].roar()
			Audio.roar_for(rigs[ev.side].height)
			await _wait(0.9)
			_cam_home_shot(0.5)
			await _wait(0.5)
		"result":
			pass


func _status_vfx(status: String) -> String:
	match status:
		"burn": return "flame"
		"soak": return "tide"
		"shock": return "thunder"
		"chill": return "frost"
		"regrowth": return "nature"
	return "none"


func _play_attack(ev: Dictionary) -> void:
	var side: String = ev.side
	var target: String = ev.target
	var att = rigs[side]
	var def = rigs[target]
	var tier: String = ev.get("tier", "standard")
	var element: String = ev.get("element", "none")
	var move := DataDB.get_move(ev.move_id)
	var special := tier in ["signature", "ultimate"]
	if special:
		await _special_windup(side, String(move.get("name", ev.move_id)), tier, element)
	_cam_attack_shot(side, 0.3, tier == "ultimate")
	var anim: String = ev.get("anim", "bite")
	var contact: float = att.attack(anim, _reach(side))
	Vfx.trail(self, att.motion, element, contact + 0.1)
	Audio.sfx("whoosh", -8.0)
	if anim == "breath":
		await _wait(contact)
		Vfx.stream(self, att.mouth_position(), def.center_position(), element, 0.6)
		Audio.element_sfx(element, -4.0)
		await _wait(0.3)
	else:
		await _wait(contact)
	var hits := maxi(1, int(ev.get("hits", 1)))
	var dmg := int(ev.damage)
	var per := [dmg]
	if hits > 1:
		per = []
		var left := dmg
		for i in hits:
			var part := dmg / hits if i < hits - 1 else left
			per.append(part)
			left -= part
	var intensity := 1.0 + (0.5 if special else 0.0) + (0.4 if ev.get("crit", false) else 0.0)
	for i in per.size():
		var strength := clampf(float(per[i]) / maxf(1.0, float(_combatant(target).max_hp)) * 4.0, 0.4, 1.6)
		def.hit(strength)
		Vfx.element_hit(self, def.center_position(), element, intensity)
		_fov_punch(0.08 + strength * 0.05)
		Game.rumble(0.25 + strength * 0.3, strength * 0.55 + (0.3 if ev.get("crit", false) else 0.0), 0.1 + strength * 0.08)
		Audio.element_sfx(element, -5.0)
		if ev.get("crit", false):
			Audio.sfx("crit")
		else:
			Audio.sfx("hit_heavy" if strength > 0.9 else "hit_light")
		shake(0.25 + strength * 0.35 + (0.3 if special else 0.0))
		if strength > 0.8 or special or ev.get("crit", false):
			await _hit_stop(0.05 + 0.025 * strength + (0.03 if special else 0.0))
		var col := UI.TEXT
		var rel: String = ev.get("relation", "neutral")
		if rel == "strong":
			col = UI.AMBER
		elif rel in ["weak", "same"]:
			col = Color("a8b4cc")
		if ev.get("crit", false):
			col = Color("ff6a3a")
		_popup(_head_pos(target), str(per[i]), col, 84 if ev.get("crit", false) else 70)
		if i < per.size() - 1:
			await _wait(0.22)
	ui.animate_hp(target, int(ev.target_hp), _combatant(target).max_hp)
	var notes: Array = ev.get("notes", [])
	var sub := ""
	var rel2: String = ev.get("relation", "neutral")
	if rel2 == "strong":
		sub = "SUPER EFFECTIVE"
	elif rel2 == "weak":
		sub = "RESISTED"
	if sub != "" or notes.size() > 0:
		var mode: String = ev.get("mode", "full")
		var mode_note: String = {"clash": "Clash: reduced force", "braced": "Braced: damage blocked", "guard_broken": "Guard Break bonus"}.get(mode, "")
		var detail := " · ".join(notes + ([mode_note] if mode_note != "" else []))
		ui.banner(sub, detail, UI.AMBER if rel2 == "strong" else Color("a8b4cc"), 0.8, true)
	await _wait(0.55)
	_floor_glow("")
	_cam_home_shot(0.45)
	await _wait(0.25)


## Signature/ultimate wind-up: a portrait cut-in, an energy pillar and a
## ground glyph while the camera circles the attacker; the arena runes take
## the move's element colour. Returns control in about one second.
func _special_windup(side: String, move_name: String, tier: String, element: String) -> void:
	var att = rigs[side]
	ui.cut_in(side, _combatant(side).species_id, move_name, tier, element)
	Audio.sfx("rift_charge", -3.0)
	_floor_glow(element)
	_cam_orbit(side, 1.0)
	Vfx.windup(self, att.global_position, element, maxf(1.3, att.length * 0.45), 1.0)
	await _wait(0.25)
	att.roar()
	Audio.roar_for(att.height)
	shake(0.35)
	await _wait(0.75)


## Lights the arena's rune circle in an element colour ("" restores it).
func _floor_glow(element: String) -> void:
	if _floor == null:
		return
	var lit := element != ""
	if _floor_rune == Color(0, 0, 0, 0):
		if not lit:
			return
		_floor_rune = _floor.get_shader_parameter("rune_color")
	_floor.set_shader_parameter("rune_color", Vfx.color(element) if lit else _floor_rune)
	var tw := create_tween()
	tw.tween_method(func(e: float): _floor.set_shader_parameter("rune_energy", e), 4.0 if lit else 1.6, 2.4 if lit else 1.6, 0.4)


## Freeze-frame on heavy contact so the hit reads. Real-time timer, so the
## near-zero time scale doesn't stretch it.
func _hit_stop(seconds: float) -> void:
	if Game.setting("reduced_effects") or _speed() > 1.5:
		return
	Engine.time_scale = 0.05
	await get_tree().create_timer(seconds, true, false, true).timeout
	Engine.time_scale = 1.0


## Quick zoom kick on impact.
func _fov_punch(amount: float) -> void:
	if Game.setting("reduced_effects"):
		return
	var tw := create_tween()
	tw.tween_property(camera, "fov", 50.0 * (1.0 - amount), 0.05).set_ease(Tween.EASE_OUT)
	tw.tween_property(camera, "fov", 50.0, 0.18).set_trans(Tween.TRANS_SINE)


## Low sweep around `side` for wind-ups.
func _cam_orbit(side: String, dur: float) -> void:
	var me: Vector3 = slots[side]
	var r = rigs[side]
	var h: float = r.height if r else 1.5
	var front := Vector3(-1 if side == "b" else 1, 0, 0)
	var look := me + Vector3.UP * h * 0.55
	var dist := 2.6 + h * 1.1
	var a0 := Transform3D(Basis(), me + (front * 0.6 + Vector3(0, 0, 1)).normalized() * dist + Vector3.UP * h * 0.35).looking_at(look, Vector3.UP)
	var a1 := Transform3D(Basis(), me + (front + Vector3(0, 0, 0.35)).normalized() * dist * 0.85 + Vector3.UP * h * 0.2).looking_at(look, Vector3.UP)
	if _cam_tween and _cam_tween.is_valid():
		_cam_tween.kill()
	_cam_tween = create_tween()
	_cam_tween.tween_property(camera, "global_transform", a0, dur * 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_cam_tween.tween_property(camera, "global_transform", a1, dur * 0.7).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _play_support(ev: Dictionary) -> void:
	var side: String = ev.side
	var att = rigs[side]
	var move := DataDB.get_move(ev.move_id)
	var tier: String = ev.get("tier", "standard")
	if tier in ["signature", "ultimate"]:
		await _special_windup(side, String(move.get("name", ev.move_id)), tier, ev.get("element", "none"))
		_floor_glow("")
	else:
		_cam_focus(side, 0.35)
		att.roar()
		Audio.roar_for(att.height)
	Vfx.aura(self, att.global_position, ev.get("element", "none"), 1.3)
	await _wait(0.8)
	_cam_home_shot(0.4)


# ------------------------------------------------------------------ ending

func _end_battle() -> void:
	_busy = true
	var res: String = model.result
	var win := res == "victory"
	model.enter_rewards()
	summary = Campaign.apply_battle_result(Game.profile, model, _team_instances, Game.rng)
	var winner_side := "a" if win else "b"
	if rigs[winner_side] and not rigs[winner_side].fainted:
		_cam_focus(winner_side, 0.7)
		rigs[winner_side].victory()
	Audio.music("", 0.4)
	Audio.sfx("victory_sting" if win else "defeat_sting")
	await _wait(1.6)
	Game.save_game(true)
	var lines: Array = []
	var trainer_id: String = config.get("trainer_id", "")
	if trainer_id != "":
		var tl: Dictionary = DataDB.campaign.get("trainer_lines", {}).get(trainer_id, {})
		var said: String = tl.get("win" if win else "lose", "")
		if said != "":
			var q := UI.wrap(UI.label("“%s”\n— %s" % [said, DataDB.trainer(trainer_id).get("name", "")], 17, UI.MUTED))
			q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lines.append(q)
	if win:
		lines.append_array(_reward_lines())
	else:
		lines.append("Your team was patched up and is back to full HP. Study the foe's patterns, try a different element, then try again.")
	var buttons: Array = []
	if win:
		buttons.append(["Continue", "continue"])
		if trainer_id != "" and DataDB.trainer(trainer_id).get("rematch", false):
			buttons.append(["Rematch", "rematch"])
	else:
		buttons.append(["Retry", "retry"])
		buttons.append(["Retreat", "retreat"])
	var title := "VICTORY!" if win else ("DRAW" if res == "draw" else "DEFEAT")
	ui.show_results(title, UI.AMBER if win else UI.BAD, lines, buttons)
	if auto_play and auto_continue:
		_on_result_action.call_deferred("continue" if win else "retreat")


func _reward_lines() -> Array:
	var out: Array = []
	var box := UI.vbox(4)
	for inst in _team_instances:
		var info: Dictionary = summary.get("xp", {}).get(inst.uid, {})
		if info.is_empty():
			continue
		var row := UI.hbox(8)
		row.add_child(UI.element_chip(DataDB.get_species(inst.species_id).get("element", ""), 11))
		row.add_child(UI.bold(inst.display_name(), 17))
		row.add_child(UI.spacer())
		row.add_child(_hp_status(inst))
		row.add_child(UI.label("+%d XP" % int(info.get("xp", 0)), 16, UI.MUTED))
		var lv := UI.bold("Lv %d" % inst.level, 16, UI.AMBER)
		row.add_child(lv)
		box.add_child(row)
		var levels: int = int(info.get("levels", 0))
		if levels > 0:
			box.add_child(UI.bold("  ▲ Level up! Lv %d → %d" % [int(info.old_level), int(info.new_level)], 15, UI.GOOD))
			Audio.sfx("level_up", -4.0)
		for mid in info.get("new_moves", []):
			box.add_child(UI.bold("  ★ Learned %s" % DataDB.get_move(mid).get("name", mid), 15, UI.AMBER))
	out.append(box)
	var frags: Dictionary = summary.get("fragments", {})
	for sp in frags:
		var have: int = Game.profile.fossils.count(sp)
		var need: int = Game.profile.fossils.required(sp)
		var s := "Fossil fragments: %s ×%d  (%d/%d%s)" % [DataDB.get_species(sp).get("name", sp), int(frags[sp]), have, need, " · ready to revive!" if have >= need else ""]
		out.append(s)
	for qid in summary.get("quests", []):
		out.append("Quest complete: %s" % DataDB.quest(qid).get("title", qid))
	for f in summary.get("flags", []):
		match String(f):
			"basin_cleared": out.append("The Shattered Mesa gate can now be opened at the Station.")
			"mesa_cleared": out.append("The Ember Caldera gate can now be opened at the Station.")
			"game_complete": out.append("The Caldera rift is sealing...")
	return out


## The HP a dinosaur carries out of the battle, so damage taken here is
## visible before the next fight.
func _hp_status(inst) -> Label:
	if inst.is_fainted():
		return UI.label("Fainted", 15, UI.BAD)
	var hp: int = inst.current_hp()
	var mx: int = inst.max_hp()
	return UI.label("HP %d/%d" % [hp, mx], 15, UI.GOOD if hp * 2 >= mx else UI.AMBER)


func _on_result_action(action: String) -> void:
	match action:
		"rematch", "retry":
			config.erase("seed")
			for side in ["a", "b"]:
				if rigs[side]:
					rigs[side].queue_free()
					rigs[side] = null
			var boss: bool = DataDB.trainer(String(config.get("trainer_id", ""))).get("boss", false)
			Audio.music("boss" if boss else "battle", 0.4)
			_start()
		_:
			_finish({"result": model.result, "action": action, "summary": summary})


func _finish(outcome: Dictionary) -> void:
	if _ended:
		return
	_ended = true
	Engine.time_scale = 1.0
	if model.state != BattleModel.State.EXIT:
		model.exit()
	finished.emit(outcome)
