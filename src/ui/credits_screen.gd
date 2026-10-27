extends "res://src/ui/screen.gd"
## Credits and asset attributions (see docs/ASSETS.md for the full list).


func _init() -> void:
	title = "CREDITS"
	panel_size = Vector2(760, 560)


func _build(b: VBoxContainer) -> void:
	var col := scroll_column(Vector2(0, 460))
	b.add_child(scroll_of(col))
	var entries := [
		["PRIMAL RIFT", "An original dinosaur-collecting arcade battle adventure."],
		["Design, code, models, audio", "Built in Godot 4 by the project's developer with Claude (Anthropic) as a coding assistant."],
		["Dinosaurs, characters and scenery", "Original models sculpted from signed-distance shapes, rigged and painted by the project's own forge tools (tools/forge/: forge.py, people.py, props.py). No external or licensed 3D models."],
		["Music and sound effects", "Synthesised from oscillators and noise by tools/make_audio.py. No recordings or samples."],
		["Fonts", "Bungee © 2023 The Bungee Project Authors; Nunito © 2014 The Nunito Project Authors. Both under the SIL Open Font License 1.1 (assets/fonts/OFL-*.txt)."],
		["Engine", "Godot Engine, MIT licence. © 2014-present Godot Engine contributors; © 2007-2014 Juan Linietsky, Ariel Manzur."],
		["Original work", "All characters, creatures, story and names are original to this project and not affiliated with any existing franchise."],
		["Thanks for playing!", "The rifts are closed, but the valley still has fossils to find."],
	]
	for e in entries:
		col.add_child(UI.label(String(e[0]).to_upper(), 18, UI.AMBER, true))
		col.add_child(UI.wrap(UI.label(String(e[1]), 16, UI.TEXT)))
		var gap := Control.new()
		gap.custom_minimum_size.y = 6
		col.add_child(gap)
