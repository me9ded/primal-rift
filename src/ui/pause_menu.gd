extends "res://src/ui/screen.gd"
## Pause menu. Emits `chosen` with the name of the picked entry; main.gd
## opens the matching screen.

signal chosen(action: String)


var in_battle := false


func _init(p_in_battle: bool = false) -> void:
	title = "PAUSED"
	panel_size = Vector2(420, 0)
	in_battle = p_in_battle


func _build(b: VBoxContainer) -> void:
	var entries := [
		["Resume", "resume"], ["Team", "team"], ["Collection", "collection"], ["Fossils", "fossils"],
		["Journal", "journal"], ["Save Game", "save"], ["Settings", "settings"], ["Quit to Title", "title"],
	]
	if in_battle:
		# Team changes and saving wait until the battle is over.
		entries = [["Resume", "resume"], ["Settings", "settings"], ["Quit to Title", "title"]]
	var first: Button = null
	for e in entries:
		var btn := UI.button(e[0], func(): _pick(e[1]), 360)
		b.add_child(btn)
		if first == null:
			first = UI.primary(btn)
	first.grab_focus.call_deferred()
	b.add_child(UI.label("Play time %s · %s" % [Game.format_time(Game.profile.play_time), DataDB.region(Game.profile.region).get("name", "")], 13, UI.MUTED))


func _pick(action: String) -> void:
	if action == "resume":
		close()
		return
	chosen.emit(action)
