extends "res://src/ui/screen.gd"
## Quest journal: active and completed quests, amber relics found per
## region, and career statistics.

const Campaign = preload("res://src/core/campaign.gd")


func _init() -> void:
	title = "JOURNAL"
	panel_size = Vector2(900, 600)


func _build(b: VBoxContainer) -> void:
	var p = Game.profile
	var col := scroll_column(Vector2(0, 470))
	b.add_child(scroll_of(col))
	col.add_child(UI.label("ACTIVE", 15, UI.MUTED, true))
	var active: Array = p.quests.active_ids()
	if active.is_empty():
		col.add_child(UI.label("No active quests. Talk to people around the valley.", 16, UI.MUTED))
	for qid in active:
		col.add_child(_quest_panel(qid, false))
	col.add_child(UI.label("COMPLETED", 15, UI.MUTED, true))
	var any := false
	for qid in DataDB.campaign.get("quests", {}):
		if p.quests.is_done(qid):
			any = true
			col.add_child(_quest_panel(qid, true))
	if not any:
		col.add_child(UI.label("Nothing yet.", 15, UI.MUTED))
	col.add_child(UI.label("AMBER RELICS", 15, UI.MUTED, true))
	for rid in DataDB.campaign.regions:
		var c := Campaign.relic_count(p, rid)
		if c[1] == 0:
			continue
		var name: String = DataDB.region(rid).get("name", rid)
		var line := "%s   %d/%d" % [name, c[0], c[1]]
		if c[0] == c[1]:
			line += "   ✓ set bonus claimed"
		elif not Campaign.region_unlocked(p, rid):
			line += "   (region not yet open)"
		col.add_child(UI.label(line, 15, UI.GOOD if c[0] == c[1] else UI.TEXT))
	col.add_child(UI.wrap(UI.label("Relics are hidden off the beaten path. Each one gives fossil fragments and team XP; finding every relic in a region adds a rare fragment.", 13, UI.MUTED)))
	var s: Dictionary = p.stats
	b.add_child(UI.label("Battles won %d · lost %d · wild dinosaurs defeated %d · revivals %d · play time %s" % [
		int(s.battles_won), int(s.battles_lost), int(s.wilds_defeated), int(s.revivals), Game.format_time(p.play_time)], 14, UI.MUTED))


func _quest_panel(qid: String, done: bool) -> PanelContainer:
	var q := DataDB.quest(qid)
	var main: bool = q.get("kind", "side") == "main"
	var panel := UI.panel(UI.INK if done else UI.PANEL_2, UI.AMBER.darkened(0.3) if main and not done else UI.LINE, 12, 12)
	var v := UI.vbox(4)
	panel.add_child(v)
	var head := UI.hbox(8)
	v.add_child(head)
	head.add_child(UI.label(("★ " if main else "◆ ") + String(q.get("title", qid)), 18, UI.AMBER if main else UI.TEXT, true))
	head.add_child(UI.spacer())
	head.add_child(UI.chip("Main story" if main else "Side quest", UI.AMBER if main else UI.MUTED, 11))
	if done:
		head.add_child(UI.chip("Done", UI.GOOD, 11))
	v.add_child(UI.wrap(UI.label(q.get("description", ""), 15, UI.MUTED if done else UI.TEXT)))
	if not done:
		for line in Game.profile.quests.objective_lines(qid):
			v.add_child(UI.label(("  ✓ " if line.done else "  • ") + String(line.text), 15, UI.GOOD if line.done else UI.TEXT))
	var r: Dictionary = q.get("rewards", {})
	var bits: Array = []
	for sp in r.get("fragments", {}):
		bits.append("%d %s fragments" % [int(r.fragments[sp]), DataDB.get_species(sp).get("name", sp)])
	if int(r.get("xp", 0)) > 0:
		bits.append("%d team XP" % int(r.xp))
	if bits.size() > 0:
		v.add_child(UI.label("Reward: " + ", ".join(bits), 13, UI.AMBER.darkened(0.1)))
	return panel
