extends Node
## Screen flow: title menu, new game intro, region travel, battles, modal
## screens, dialogue, revival and the ending. Gameplay rules stay in
## src/core; this script only decides what is on screen.

const DataDB = preload("res://src/core/data_db.gd")
const Campaign = preload("res://src/core/campaign.gd")
const UI = preload("res://src/ui/ui_kit.gd")
const EnvKit = preload("res://src/world/env_kit.gd")
const DinoBuilder = preload("res://src/visual/dino_builder.gd")
const ArenaBuilder = preload("res://src/world/arena_builder.gd")
const Humanoid = preload("res://src/world/humanoid.gd")
const WorldScene = preload("res://src/world/world_scene.gd")
const BattleScene = preload("res://src/battle/battle_scene.gd")
const MainMenu = preload("res://src/ui/main_menu.gd")
const DialogueBox = preload("res://src/ui/dialogue_box.gd")
const StarterSelect = preload("res://src/ui/starter_select.gd")
const ConfirmDialog = preload("res://src/ui/confirm_dialog.gd")
const PerfOverlay = preload("res://src/ui/perf_overlay.gd")
const SCREENS := {
	"pause": preload("res://src/ui/pause_menu.gd"),
	"team": preload("res://src/ui/team_screen.gd"),
	"collection": preload("res://src/ui/collection_screen.gd"),
	"fossils": preload("res://src/ui/fossil_screen.gd"),
	"journal": preload("res://src/ui/journal_screen.gd"),
	"map": preload("res://src/ui/map_screen.gd"),
	"settings": preload("res://src/ui/settings_screen.gd"),
	"credits": preload("res://src/ui/credits_screen.gd"),
}

var stage: Node  # holds the current 3D scene (menu backdrop, world or battle)
var ui_layer: CanvasLayer
var toast_layer: CanvasLayer
var toast_box: VBoxContainer
var fade: ColorRect
var world: Node3D
var battle: Node3D
var menu: Control
var screen: Control
var in_game := false
var _transitioning := false


func _ready() -> void:
	Game.main = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().set_auto_accept_quit(false)
	stage = Node.new()
	stage.name = "Stage"
	stage.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(stage)
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)
	toast_layer = CanvasLayer.new()
	toast_layer.layer = 20
	add_child(toast_layer)
	toast_box = UI.vbox(6)
	toast_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_box.position.y = 74
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_layer.add_child(toast_box)
	fade = ColorRect.new()
	fade.color = Color(UI.INK, 0.0)
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_layer.add_child(fade)
	toast_layer.add_child(PerfOverlay.new())
	Game.toast.connect(_on_toast)
	Game.pad_connection_changed.connect(_on_pad_connection)
	var tour := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tour="):
			tour = a.substr(7)
	if tour != "":
		var Tour = load("res://src/dev/tour.gd")
		var t = Tour.new()
		t.out_dir = tour
		add_child(t)
	else:
		show_main_menu()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if in_game:
			Game.save_game(true)
		get_tree().quit()


# ---------------------------------------------------------------- helpers

func _clear_stage() -> void:
	for c in stage.get_children():
		stage.remove_child(c)
		c.queue_free()
	world = null
	battle = null


func _clear_ui() -> void:
	for c in ui_layer.get_children():
		ui_layer.remove_child(c)
		c.queue_free()
	menu = null
	screen = null
	toast_box.visible = true
	get_tree().paused = false


func _fade(to: float, dur: float) -> void:
	var tw := create_tween()
	tw.tween_property(fade, "color:a", to, dur)
	await tw.finished


## At most this many toasts are on screen; the rest wait their turn so a
## burst (quest complete + new quest + saved) doesn't wall off the view.
const TOAST_VISIBLE := 2
const TOAST_QUEUE_MAX := 6
var _toast_queue: Array = []


func _on_toast(text: String, kind: String) -> void:
	# While a screen is open its header shows the notice straight away.
	var screen_open := screen != null and is_instance_valid(screen) and screen.has_method("show_notice")
	if not screen_open and toast_box.get_child_count() >= TOAST_VISIBLE:
		_toast_queue.append([text, kind])
		while _toast_queue.size() > TOAST_QUEUE_MAX:
			_toast_queue.pop_front()
		return
	_show_toast(text, kind)


func _next_toast() -> void:
	if not _toast_queue.is_empty() and toast_box.get_child_count() < TOAST_VISIBLE:
		var t: Array = _toast_queue.pop_front()
		_show_toast(t[0], t[1])


func _show_toast(text: String, kind: String) -> void:
	var col := {"save": UI.GOOD, "error": UI.BAD, "warn": UI.AMBER, "quest": UI.AMBER, "reward": Color("8ff0ff")}.get(kind, UI.TEXT) as Color
	if screen != null and is_instance_valid(screen) and screen.has_method("show_notice"):
		screen.show_notice(text, col.lightened(0.15), 3.2 if kind != "error" else 6.0)
		return
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.slanted(Color(UI.PANEL, 0.95), col, 0.22, 5, 22, 6))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UI.label(text, 16, col.lightened(0.15), true, 5)
	p.add_child(l)
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	toast_box.add_child(p)
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.2)
	# Shorter holds while others are waiting, so the queue drains quickly.
	var hold := 6.0 if kind == "error" else (2.2 if not _toast_queue.is_empty() else 3.2)
	tw.tween_interval(hold)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(func():
		toast_box.remove_child(p)
		p.queue_free()
		_next_toast())


# ------------------------------------------------------------------- menu

func show_main_menu() -> void:
	in_game = false
	_clear_ui()
	_clear_stage()
	_build_menu_backdrop()
	menu = MainMenu.new()
	menu.chosen.connect(_on_menu)
	ui_layer.add_child(menu)
	Audio.music("menu", 1.0)
	fade.color.a = 0.0


## Title backdrop: the Verdant Basin arena at golden hour, the player's
## tamer and two forged dinosaurs squaring off in front of the rift.
func _build_menu_backdrop() -> void:
	var root := Node3D.new()
	stage.add_child(root)
	EnvKit.make_environment(root, "basin", Game)
	EnvKit.ground(root, "basin", 40.0, 0.0)
	ArenaBuilder.build(root, "basin")
	EnvKit.rift(root, Vector3(1.5, 0, -17), 2.0)
	var rigs: Array = []
	for e in [["emberfang", Vector3(1.0, 0.15, 0.8), deg_to_rad(-108.0)], ["tidecrest", Vector3(7.2, 0.15, -1.4), deg_to_rad(104.0)]]:
		var d := DinoBuilder.build(e[0])
		d.position = e[1]
		d.rotation.y = e[2]
		root.add_child(d)
		rigs.append(d)
	var tamer = Humanoid.create(DataDB.campaign.get("start", {}).get("player_look", {}), "player")
	tamer.position = Vector3(-0.8, 0.15, 3.6)
	tamer.rotation.y = deg_to_rad(-135.0)
	root.add_child(tamer)
	# the two rivals take turns roaring
	var roar := Timer.new()
	roar.wait_time = 5.5
	roar.autostart = true
	root.add_child(roar)
	var turn := [0]
	roar.timeout.connect(func():
		var r = rigs[turn[0] % rigs.size()]
		if is_instance_valid(r) and r.has_method("roar"):
			r.roar()
		turn[0] += 1)
	var cam := Camera3D.new()
	cam.fov = 50.0
	root.add_child(cam)
	cam.position = Vector3(-7.5, 2.6, 9.5)
	cam.look_at_from_position(cam.position, Vector3(2.0, 1.5, -1.5), Vector3.UP)
	cam.current = true
	var tw := cam.create_tween().set_loops()
	tw.tween_property(cam, "position:x", -5.5, 10.0).set_trans(Tween.TRANS_SINE)
	tw.tween_property(cam, "position:x", -7.5, 10.0).set_trans(Tween.TRANS_SINE)


func _on_menu(action: String) -> void:
	match action:
		"continue":
			continue_game()
		"new":
			if Game.has_save():
				var c := ConfirmDialog.new("NEW GAME", "Start a new game? Your current save will be overwritten when the new game first saves.", "Start new game", "Cancel")
				c.answered.connect(func(yes: bool):
					if yes:
						start_new_game())
				ui_layer.add_child(c)
			else:
				start_new_game()
		"settings", "credits":
			open_screen(action)
		"quit":
			get_tree().quit()


# ------------------------------------------------------------------- game

func continue_game() -> void:
	var err: String = Game.load_game()
	if err != "":
		Game.notify("Could not load save: " + err, "error")
		return
	in_game = true
	var p = Game.profile
	if p.lead() == null:
		_run_intro()
		return
	var pos = p.position if p.has_position else null
	travel(p.region, "", pos)


func start_new_game() -> void:
	Game.new_game()
	in_game = true
	_run_intro()


func _run_intro() -> void:
	await travel("hub")
	world.player.input_enabled = false
	world._busy = true
	await get_tree().create_timer(0.8).timeout
	show_dialogue(DataDB.campaign.dialogue.intro, func():
		var sel := StarterSelect.new()
		sel.chosen.connect(_on_starter)
		ui_layer.add_child(sel))


func _on_starter(species_id: String) -> void:
	var p = Game.profile
	var lvl := int(DataDB.campaign.start.get("starter_level", 5))
	var inst = p.add_dino(species_id, lvl, "starter")
	world.play_revival(inst, func():
		var rewards := {}
		var done := Campaign.set_story_flag(p, "starter_revived", rewards)
		world.refresh()
		world.player.input_enabled = false
		world._busy = true
		show_dialogue(DataDB.campaign.dialogue.intro_after, func():
			world._busy = false
			world.player.input_enabled = true
			Game.announce_quests(done)
			Game.announce_level_ups(rewards.get("level_ups", []))
			for qid in p.quests.active_ids():
				Game.notify("New quest: %s" % DataDB.quest(qid).get("title", qid), "quest")
			world.refresh()
			Game.save_game()))


## Loads a region. `from_region` places the player at that region's gate
## when returning to the hub; `pos` restores a saved position.
func travel(region_id: String, from_region: String = "", pos = null) -> void:
	if _transitioning:
		return
	_transitioning = true
	if world:
		await _fade(1.0, 0.35)
	_clear_ui()
	_clear_stage()
	var spawn = pos
	var yaw := 0.0
	if spawn == null and region_id == "hub" and from_region != "":
		for o in DataDB.region("hub").get("objects", []):
			if o.get("target", "") == from_region:
				spawn = Vector3(o.pos[0], 0, o.pos[1] + 4.5)
				yaw = 0.0
	world = WorldScene.new()
	world.setup(region_id, spawn, yaw)
	stage.add_child(world)
	Game.profile.region = region_id
	if spawn == null:
		Game.profile.has_position = false
	await _fade(0.0, 0.45)
	_transitioning = false
	if Game.profile.has_flag("starter_revived"):
		Game.save_game()


# ----------------------------------------------------------------- battle

func start_battle(cfg: Dictionary, from_world: Node3D, wild = null) -> void:
	if battle or _transitioning:
		return
	_transitioning = true
	Audio.sfx("encounter", -2.0)
	await _fade(1.0, 0.3)
	stage.remove_child(from_world)
	battle = BattleScene.new()
	battle.setup(cfg)
	battle.finished.connect(func(outcome: Dictionary): _end_battle(outcome, from_world, wild))
	stage.add_child(battle)
	await _fade(0.0, 0.3)
	_transitioning = false


func _end_battle(outcome: Dictionary, from_world: Node3D, wild) -> void:
	_transitioning = true
	await _fade(1.0, 0.3)
	stage.remove_child(battle)
	battle.queue_free()
	battle = null
	stage.add_child(from_world)
	world = from_world
	world.on_battle_finished(outcome, wild)
	await _fade(0.0, 0.3)
	_transitioning = false
	var flags: Array = outcome.get("summary", {}).get("flags", [])
	if "game_complete" in flags:
		_play_ending()
	elif "basin_cleared" in flags or "mesa_cleared" in flags:
		Game.notify("Report back to Prof. Okoye at the Station.", "quest")


func _play_ending() -> void:
	world.player.input_enabled = false
	world._busy = true
	show_dialogue(DataDB.campaign.dialogue.ending, func():
		var c = SCREENS.credits.new()
		c.closed.connect(func():
			Game.notify("Post-game: two Pyrothrax fossil beds have appeared in the Caldera.", "quest")
			Game.save_game()
			travel("hub", "ember_caldera"))
		ui_layer.add_child(c)
		screen = c)


# ------------------------------------------------------------- dialogue/UI

func show_dialogue(lines: Array, done: Callable) -> void:
	var box := DialogueBox.new()
	ui_layer.add_child(box)
	get_tree().paused = true
	box.finished.connect(func():
		get_tree().paused = false
		done.call())
	box.play(lines)


func open_screen(screen_name: String) -> void:
	if screen != null and is_instance_valid(screen):
		return
	var s: Control
	if screen_name == "pause":
		s = SCREENS.pause.new(battle != null)
	elif screen_name == "revival":
		s = SCREENS.fossils.new(true)
		s.revive_requested.connect(_on_revive)
	elif SCREENS.has(screen_name):
		s = SCREENS[screen_name].new()
	else:
		return
	if screen_name == "pause":
		s.chosen.connect(_on_pause_choice)
	if screen_name == "team":
		s.team_changed.connect(func():
			if world:
				world.refresh())
	screen = s
	toast_box.visible = false  # toasts move into the screen's header while it is open
	ui_layer.add_child(s)
	Audio.sfx("ui_confirm", -6.0)
	if in_game:
		get_tree().paused = true
	s.closed.connect(func():
		screen = null
		toast_box.visible = true
		get_tree().paused = false
		if world and is_instance_valid(world):
			world.refresh()
		if menu and is_instance_valid(menu):
			menu.grab_focus.call_deferred())


## Losing the controller mid-play pauses the game so nothing happens
## while the player reconnects it.
func _on_pad_connection(connected: bool) -> void:
	if connected or not in_game or _transitioning or get_tree().paused:
		return
	if screen != null and is_instance_valid(screen):
		return
	open_screen("pause")


func _on_pause_choice(action: String) -> void:
	match action:
		"save":
			Game.save_game()
		"title":
			var msg := "Return to the title screen? Your progress will be saved first."
			if battle:
				msg = "Leave this battle and return to the title screen? Progress is saved as it was before the battle."
			var c := ConfirmDialog.new("QUIT TO TITLE", msg, "Save & quit", "Cancel")
			c.answered.connect(func(yes: bool):
				if yes:
					Game.save_game(true)
					show_main_menu())
			ui_layer.add_child(c)
		_:
			if screen:
				screen.queue_free()
				screen = null
				toast_box.visible = true
			get_tree().paused = false
			open_screen(action)


func _on_revive(species_id: String) -> void:
	var r := Campaign.revive(Game.profile, species_id)
	if not r.ok:
		Game.notify(r.reason, "warn")
		return
	world.play_revival(r.instance, func():
		Game.announce_quests(r.get("quests", []))
		Game.announce_level_ups(r.get("quest_rewards", {}).get("level_ups", []))
		world.refresh()
		Game.save_game())
