extends "res://src/ui/screen.gd"
## Fossil inventory. Opened from the Revival Chamber with revive_mode = true,
## it also lets the player revive species whose fragment set is complete.

const Revival = preload("res://src/core/revival.gd")

signal revive_requested(species_id: String)

var revive_mode := false


func _init(p_revive_mode: bool = false) -> void:
	revive_mode = p_revive_mode
	title = "REVIVAL CHAMBER" if revive_mode else "FOSSILS"
	panel_size = Vector2(900, 600)


func _build(b: VBoxContainer) -> void:
	var p = Game.profile
	if revive_mode:
		b.add_child(UI.wrap(UI.label("Complete fragment sets can be revived here. New dinosaurs wake at Lv %d (your team's average minus one, minimum 5)." % Revival.revive_level(p), 15, UI.MUTED)))
	else:
		b.add_child(UI.wrap(UI.label("Dig glowing fossil sites and defeat wild dinosaurs to collect fragments. Revive complete sets at the Station's Revival Chamber.", 15, UI.MUTED)))
	var col := scroll_column(Vector2(0, 440))
	b.add_child(scroll_of(col))
	var shown := 0
	for id in DataDB.species_ids():
		var have: int = p.fossils.count(id)
		if have <= 0:
			continue
		shown += 1
		col.add_child(_row(id, have, p.fossils.required(id)))
	if shown == 0:
		col.add_child(UI.label("No fragments yet. Look for glowing mounds in the field.", 17, UI.MUTED))
	b.add_child(UI.label("Total fragments: %d" % p.fossils.total(), 14, UI.MUTED))


func _row(id: String, have: int, need: int) -> PanelContainer:
	var sp := DataDB.get_species(id)
	var col: Color = DataDB.element_color(sp.get("element", ""))
	var ready := have >= need
	var panel := UI.panel(UI.PANEL_2 if ready else UI.INK, col.darkened(0.2) if ready else UI.LINE, 12, 12)
	var h := UI.hbox(12)
	panel.add_child(h)
	var e := UI.element_chip(sp.get("element", ""), 11)
	e.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(e)
	var v := UI.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	v.add_child(UI.bold("%s fossil" % sp.get("name", id), 18))
	var bar := UI.bar(mini(have, need), need, UI.AMBER if not ready else UI.GOOD, 10)
	v.add_child(bar)
	var owned := int(Game.profile.owned_species().get(id, 0))
	v.add_child(UI.label("%d / %d fragments · %s · owned ×%d" % [have, need, String(sp.get("rarity", "")).capitalize(), owned], 13, UI.MUTED))
	if revive_mode:
		var unlock: String = sp.get("unlock_flag", "")
		var locked := unlock != "" and not Game.profile.has_flag(unlock)
		var btn := UI.button("Revive", func(): _revive(id), 120)
		btn.disabled = not ready or locked
		if locked:
			btn.text = "Unstable"
			btn.tooltip_text = "This fossil's rift energy is unstable. Finish the story first."
		elif ready:
			UI.primary(btn)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(btn)
	elif ready:
		var r := UI.chip("Ready to revive", UI.GOOD, 11)
		r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(r)
	return panel


func _revive(id: String) -> void:
	revive_requested.emit(id)
	closed.emit()
	queue_free()
