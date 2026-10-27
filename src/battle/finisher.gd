extends RefCounted
## Knockout finisher: replays the blow that ends a battle as a short,
## species-specific cinematic. Presentation only. The battle model has
## already applied the damage and decided the knockout; this shows that
## result once and changes no numbers.
##
## Beats: trigger (letterbox, the arena lights in the move's element),
## anticipation (the attacker's wind-up, low camera), action (the strike),
## impact (slow motion, flash, the damage number shown once), follow-through
## (the attacker finishes its motion), reaction (the target is driven down),
## resolution (a beat on the fallen dinosaur), recovery (letterbox out, the
## camera returns home, the attacker back on its mark).
##
## Skippable at any point (tap, click, A, Enter, Esc / Menu): everything jumps
## to the resolved state. "Short" mode (setting `finishers` = 1) drops the
## slow orbit and most of the holds; reduced effects drops the flash and
## slow motion.

const DataDB = preload("res://src/core/data_db.gd")
const Vfx = preload("res://src/visual/vfx.gd")
const UI = preload("res://src/ui/ui_kit.gd")

## Body plan -> [attacker choreography (DinoRig.finisher), target reaction
## (DinoRig.knockdown), "melee" or "ranged" (a wave sent from the mouth)].
const STYLES := {
	"theropod": ["maul", "thrown", "melee"],
	"raptor": ["sickle_leap", "launched", "melee"],
	"spinosaur": ["sail_crash", "crushed", "melee"],
	"stego": ["spike_sweep", "launched", "melee"],
	"ankylo": ["club_spin", "launched", "melee"],
	"ceratops": ["horn_toss", "launched", "melee"],
	"hadrosaur": ["crest_call", "thrown", "ranged"],
	"pachy": ["dome_charge", "launched", "melee"],
	"ptero": ["sky_dive", "crushed", "melee"],
	"sauropod": ["titan_stomp", "crushed", "melee"],
}
const DEFAULT_STYLE := ["maul", "thrown", "melee"]
## Choreographies that rise well above standing height during the wind-up
## (metres, before model scale) get a raised wind-up shot instead of the low
## orbit, so the head stays in frame.
const WINDUP_LIFT := {"sky_dive": 3.2, "titan_stomp": 1.4, "sail_crash": 0.8}

var scene  # battle_scene.gd
var ev: Dictionary
var side := ""
var target := ""
var short := false
var skipped := false
var active := false
var hp_shown := false
var style: Array = DEFAULT_STYLE
var _prev_scale := -1.0  # Engine.time_scale to restore after slow motion


func _init(p_scene, p_ev: Dictionary) -> void:
	scene = p_scene
	ev = p_ev
	side = ev.side
	target = ev.target
	short = int(Game.setting("finishers")) == 1
	var plan: String = scene.rigs[side].plan if scene.rigs[side] else ""
	style = STYLES.get(plan, DEFAULT_STYLE)


## Index of the attack in `events` that should play as a finisher, or -1:
## the first attack that knocks out the losing side's last dinosaur in a
## round that ends the battle. Draws get no finisher (two dinosaurs fall).
static func find(events: Array) -> int:
	var loser := ""
	for e in events:
		if e.get("type", "") == "result":
			match String(e.get("result", "")):
				"victory": loser = "b"
				"defeat": loser = "a"
	if loser == "":
		return -1
	for i in events.size():
		var e: Dictionary = events[i]
		if e.get("type", "") == "attack" and e.get("target", "") == loser and int(e.get("target_hp", 1)) <= 0:
			return i
	return -1


static func style_for(plan: String) -> Array:
	return STYLES.get(plan, DEFAULT_STYLE)


func skip() -> void:
	if active and not skipped:
		skipped = true


func play() -> void:
	active = true
	var att = scene.rigs[side]
	var def = scene.rigs[target]
	var element: String = ev.get("element", "none")
	var move := DataDB.get_move(ev.move_id)
	var reduced: bool = Game.setting("reduced_effects")
	var fast: bool = scene._speed() > 1.5
	# Trigger
	scene.ui.letterbox(true, _skip_hint())
	scene._floor_glow(element)
	Audio.sfx("rift_charge", -3.0)
	scene.ui.add_log("FINISHER: %s" % String(move.get("name", ev.move_id)))
	if not short and String(ev.get("tier", "standard")) in ["signature", "ultimate"]:
		scene.ui.cut_in(side, scene._combatant(side).species_id, String(move.get("name", ev.move_id)), ev.tier, element)
	# Anticipation
	var moves: Dictionary = att.finisher(style[0], scene._reach(side))
	var contact: float = moves.contact
	if short:
		scene._cam_attack_shot(side, 0.25, true)
	elif WINDUP_LIFT.has(style[0]):
		_cam_rise(float(WINDUP_LIFT[style[0]]) * att.model_scale, contact * 0.6)
	else:
		scene._cam_orbit(side, contact * 0.8)
		Vfx.windup(scene, att.global_position, element, maxf(1.3, att.length * 0.45), contact)
	Audio.roar_for(att.height)
	var release: float = moves.get("release", -1.0)
	var cam_at := contact * 0.7 if release < 0.0 else minf(contact * 0.7, release)
	await _step(cam_at)
	# Action: side-on, so both dinosaurs read at the moment of contact
	_cam_profile((contact - cam_at) if not short else 0.2)
	Vfx.trail(scene, att.motion, element, contact * 0.4)
	Audio.sfx("whoosh", -4.0)
	if release >= 0.0:
		await _step(release - cam_at)
		if not skipped:
			Vfx.stream(scene, att.mouth_position(), def.center_position(), element, contact - release + 0.4)
			Audio.element_sfx(element, -3.0)
		await _step(contact - release)
	else:
		await _step(contact - cam_at)
	if skipped:
		_resolve_skip()
		return
	# Impact
	var hold := 0.27 if style[1] == "thrown" else 0.0
	var down: float = def.knockdown(style[1], hold)
	_show_damage(element)
	# Strong enough to read, light enough not to hide the reaction.
	Vfx.element_hit(scene, def.center_position(), element, 1.5)
	Vfx.ring(scene, def.global_position + Vector3.UP * 0.1, element, 2.6)
	Vfx.burst(scene, def.center_position(), element, 1.1)
	scene.shake(1.0)
	Game.rumble(0.8, 1.0, 0.35)
	Audio.element_sfx(element, -2.0)
	Audio.sfx("crit")
	Audio.sfx("hit_heavy")
	if not reduced:
		scene.ui.flash(0.6)
		scene._fov_punch(0.16)
	if not reduced and not fast:
		await _slow_motion(0.22, 0.5 if not short else 0.3)
	# Follow-through and reaction: follow the target to where it lands
	_cam_landing(def, def.knockback_distance(style[1]), 0.5 if not short else 0.35)
	await _step(maxf(down, 0.5) if not short else down)
	if skipped:
		_resolve_skip()
		return
	# Resolution
	Vfx.dust(scene, def.global_position, 2.0)
	Audio.sfx("faint")
	scene.shake(0.5)
	scene.ui.finish_stamp("FINISH!", Vfx.color(element))
	await _step(0.4 if short else 0.9)
	if skipped:
		_resolve_skip()
		return
	_recover()


## Wind-up shot for a rearing or climbing attacker: pulled back from the
## front quarter and looking up to where its head will be.
func _cam_rise(lift: float, dur: float) -> void:
	var me: Vector3 = scene.slots[side]
	var h: float = scene.rigs[side].height
	var front := Vector3(-1 if side == "b" else 1, 0, 0)
	var look := me + Vector3.UP * (h * 0.5 + lift * 0.75)
	var dist := 3.4 + (h + lift) * 1.15
	var pos: Vector3 = me + (front * 0.55 + Vector3(0, 0, 1)).normalized() * dist + Vector3.UP * (0.6 + h * 0.2)
	scene._cam_to(Transform3D(Basis(), pos).looking_at(look, Vector3.UP), dur)


## Side-on fighting-game shot of both dinosaurs, slightly in front of the
## line between them and a little behind the attacker.
func _cam_profile(dur: float) -> void:
	var a: Vector3 = scene.slots[side]
	var b: Vector3 = scene.slots[target]
	var h: float = maxf(scene.rigs[side].height, scene.rigs[target].height)
	var mid := a.lerp(b, 0.55)
	var span: float = a.distance_to(b) + (scene.rigs[side].length + scene.rigs[target].length) * 0.5
	var toward_att := (a - b).normalized()
	var pos: Vector3 = mid + Vector3(0, 0.6 + h * 0.45, 0) + Vector3(0, 0, 1) * (span * 0.78 + 1.2) + toward_att * span * 0.25
	scene._cam_to(Transform3D(Basis(), pos).looking_at(mid + Vector3.UP * h * 0.45, Vector3.UP), dur)


## Low shot of the spot where the knocked-down dinosaur will land, from the
## camera side of the arena so the attacker stays out of the foreground.
func _cam_landing(def: Node3D, back: float, dur: float) -> void:
	var land := def.to_global(Vector3(0, 0, back))
	land.y = scene.slots[target].y
	var away: Vector3 = (land - scene.slots[side]).normalized()
	var h: float = def.height
	var dist: float = 3.2 + h * 1.4 + def.length * 0.35
	var pos: Vector3 = land + (Vector3(0, 0, 1) * 0.85 + away * 0.45).normalized() * dist + Vector3.UP * (0.8 + h * 0.35)
	scene._cam_to(Transform3D(Basis(), pos).looking_at(land + Vector3.UP * h * 0.3, Vector3.UP), dur)


## Waits `t` seconds of battle time, ending early when skipped. Paused time
## doesn't count.
func _step(t: float) -> void:
	var left: float = t / scene._speed()
	while left > 0.0 and not skipped and scene.is_inside_tree():
		await scene.get_tree().process_frame
		if not scene.get_tree().paused:
			left -= scene.get_process_delta_time()


## Slow motion around the impact, measured in real time.
func _slow_motion(scale: float, seconds: float) -> void:
	_prev_scale = Engine.time_scale
	Engine.time_scale = _prev_scale * scale
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end and not skipped and scene.is_inside_tree():
		await scene.get_tree().process_frame
	_restore_time()


func _restore_time() -> void:
	if _prev_scale >= 0.0:
		Engine.time_scale = _prev_scale
		_prev_scale = -1.0


## The battle is going away mid-finisher: don't leave the game slowed down.
func abort() -> void:
	skipped = true
	_restore_time()
	active = false


func _show_damage(element: String) -> void:
	if hp_shown:
		return
	hp_shown = true
	var col := Color("ff6a3a") if ev.get("crit", false) else UI.AMBER
	scene._popup(scene._head_pos(target), str(int(ev.damage)), col, 96)
	scene.ui.animate_hp(target, int(ev.target_hp), scene._combatant(target).max_hp)


## Skipped: put everything where the finisher would have left it.
func _resolve_skip() -> void:
	_restore_time()
	_show_damage(ev.get("element", "none"))
	if scene.rigs[target] and not scene.rigs[target].fainted:
		scene.rigs[target].lie_down()
	if scene.rigs[side]:
		scene.rigs[side].reset_pose()
	_recover()


func _recover() -> void:
	_restore_time()
	scene.ui.letterbox(false)
	scene._floor_glow("")
	scene._cam_home_shot(0.5)
	active = false


func _skip_hint() -> String:
	if Game.using_touch and not UI.pad_prompts():
		return "Tap to skip"
	return "Ⓐ Skip" if UI.pad_prompts() else "Enter / Click: skip"
