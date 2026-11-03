extends "res://tests/test_case.gd"
## Validates every data table and cross-reference.

const DataDB = preload("res://src/core/data_db.gd")
const Elements = preload("res://src/core/elements.gd")
const Stats = preload("res://src/core/stats.gd")

const PLANS := ["theropod", "raptor", "spinosaur", "ceratops", "sauropod", "stego", "ankylo", "hadrosaur", "pachy", "ptero"]
const RARITIES := ["common", "uncommon", "rare", "legendary"]
const CATEGORIES := ["power", "speed", "technique", "guard"]


func test_data_loads_without_errors() -> void:
	DataDB.ensure_loaded()
	assert_eq(DataDB.load_errors.size(), 0, "data load errors: %s" % str(DataDB.load_errors))


func test_at_least_twelve_species() -> void:
	assert_true(DataDB.species_ids().size() >= 12, "need 12+ species, have %d" % DataDB.species_ids().size())


func test_every_species_and_person_has_a_forged_model() -> void:
	for id in DataDB.species_ids():
		assert_true(FileAccess.file_exists("res://assets/models/dinos/%s.glb" % id), "%s has a forged model" % id)
	assert_true(FileAccess.file_exists("res://assets/models/people/player.glb"), "player has a forged model")
	var regions: Dictionary = DataDB.campaign.get("regions", {})
	for r in regions.values():
		for n in r.get("npcs", []):
			var nid := String(n.get("id", ""))
			assert_true(FileAccess.file_exists("res://assets/models/people/%s.glb" % nid), "NPC %s has a forged model" % nid)


func test_species_fields_valid() -> void:
	for id in DataDB.species_ids():
		var sp := DataDB.get_species(id)
		assert_true(sp.get("name", "") != "", "%s has a name" % id)
		assert_true(sp.get("element", "") in Elements.all(), "%s element valid" % id)
		assert_true(sp.get("rarity", "") in RARITIES, "%s rarity valid" % id)
		assert_true(sp.get("description", "") != "" and sp.get("lore", "") != "", "%s has description and lore" % id)
		for k in ["hp", "atk", "def", "spd"]:
			assert_true(float(sp.base.get(k, 0)) > 0, "%s base %s positive" % [id, k])
		assert_eq(sp.get("standard", []).size(), 3, "%s has 3 standard moves" % id)
		assert_true(sp.get("abilities", []).size() >= 2, "%s has 2+ abilities" % id)
		assert_true(sp.has("signature"), "%s has a signature" % id)
		assert_true(sp.get("model", {}).get("plan", "") in PLANS, "%s model plan valid" % id)


func test_standard_moves_cover_all_three_categories() -> void:
	for id in DataDB.species_ids():
		var cats := {}
		for m in DataDB.get_species(id).standard:
			cats[DataDB.get_move(m).get("category", "")] = true
		assert_true(cats.has("power") and cats.has("speed") and cats.has("technique"), "%s standards cover Power/Speed/Technique" % id)


func test_move_references_and_fields() -> void:
	var statuses: Dictionary = DataDB.balance.get("statuses", {})
	for id in DataDB.species_ids():
		for entry in Stats.learnset(id):
			assert_false(DataDB.get_move(entry.id).is_empty(), "%s references missing move %s" % [id, entry.id])
	for mid in DataDB.moves:
		var m: Dictionary = DataDB.moves[mid]
		assert_true(m.get("category", "") in CATEGORIES, "%s category" % mid)
		assert_true(int(m.get("cost", -1)) >= 0 and int(m.get("cost", 0)) <= int(DataDB.combat("energy_max", 10)), "%s cost in range" % mid)
		var el: String = m.get("element", "")
		assert_true(el in ["self", "none"] or el in Elements.all(), "%s element valid" % mid)
		for eff in m.get("effects", []):
			if eff.get("type", "") == "status":
				assert_true(statuses.has(eff.get("status", "")), "%s references unknown status" % mid)


func test_signatures_cost_energy_and_have_cooldowns() -> void:
	for id in DataDB.species_ids():
		var sig := DataDB.get_move(DataDB.get_species(id).signature.id)
		assert_true(int(sig.get("cost", 0)) >= 5, "%s signature costs 5+" % id)
		assert_true(int(sig.get("cooldown", 0)) >= 2, "%s signature has cooldown" % id)
		assert_true(int(sig.get("power", 0)) > 0, "%s signature deals damage" % id)


func test_species_do_not_share_identical_models() -> void:
	var seen := {}
	var plans := {}
	for id in DataDB.species_ids():
		var m: Dictionary = DataDB.get_species(id).model
		var key := JSON.stringify([m.plan, m.get("features", {}), m.get("scale", 1.0)])
		assert_false(seen.has(key), "%s shares an identical model with %s" % [id, seen.get(key, "")])
		seen[key] = id
		plans[m.plan] = true
	assert_true(plans.size() >= 8, "at least 8 distinct body plans (have %d)" % plans.size())


func test_campaign_references_valid() -> void:
	var regions: Dictionary = DataDB.campaign.get("regions", {})
	assert_true(regions.size() >= 4, "hub plus three regions")
	for rid in regions:
		var r: Dictionary = regions[rid]
		for e in r.get("wild_table", []):
			assert_false(DataDB.get_species(e[0]).is_empty(), "%s wild species %s" % [rid, e[0]])
		for s in r.get("fossil_sites", []):
			for sp in s.get("drops", {}):
				assert_false(DataDB.get_species(sp).is_empty(), "%s site drops %s" % [rid, sp])
		for n in r.get("npcs", []):
			if n.has("trainer"):
				assert_false(DataDB.trainer(n.trainer).is_empty(), "%s npc trainer %s" % [rid, n.trainer])
	for tid in DataDB.campaign.get("trainers", {}):
		var t := DataDB.trainer(tid)
		assert_true(t.team.size() >= 1 and t.team.size() <= 3, "%s team size" % tid)
		for pair in t.team:
			assert_false(DataDB.get_species(pair[0]).is_empty(), "%s team species %s" % [tid, pair[0]])
		var alt: Dictionary = t.get("starter_teams", {})
		for el in alt:
			assert_true(el in DataDB.elements.order, "%s starter_teams element %s" % [tid, el])
			assert_true(alt[el].size() >= 1 and alt[el].size() <= 3, "%s %s team size" % [tid, el])
			for pair in alt[el]:
				assert_false(DataDB.get_species(pair[0]).is_empty(), "%s %s team species %s" % [tid, el, pair[0]])
	var bosses := 0
	for tid in DataDB.campaign.trainers:
		if DataDB.trainer(tid).get("boss", false):
			bosses += 1
	assert_true(bosses >= 3, "at least three bosses")


func test_every_species_is_obtainable() -> void:
	var sources := {}
	for sp in DataDB.campaign.start.starters:
		sources[sp] = true
	for rid in DataDB.campaign.regions:
		for s in DataDB.region(rid).get("fossil_sites", []):
			for sp in s.drops:
				sources[sp] = true
		for e in DataDB.region(rid).get("wild_table", []):
			sources[e[0]] = true
	for id in DataDB.species_ids():
		assert_true(sources.has(id), "%s has a fossil source" % id)


func test_dialogue_actions_reference_valid_targets() -> void:
	for npc in DataDB.campaign.get("npc_dialogue", {}):
		for branch in DataDB.campaign.npc_dialogue[npc]:
			for a in branch.get("actions", []):
				var parts: PackedStringArray = String(a).split(":")
				match parts[0]:
					"battle":
						assert_false(DataDB.trainer(parts[1]).is_empty(), "%s battle target %s" % [npc, parts[1]])
					"start_quest":
						assert_false(DataDB.quest(parts[1]).is_empty(), "%s quest %s" % [npc, parts[1]])


func test_amber_relics_are_reachable_and_valid() -> void:
	var ids := {}
	for rid in DataDB.campaign.regions:
		var reg: Dictionary = DataDB.region(rid)
		var relics: Array = reg.get("relics", [])
		if relics.is_empty():
			continue
		assert_true(reg.has("relic_bonus"), "%s has a relic set bonus" % rid)
		for sp in reg.get("relic_bonus", {}).get("fragments", {}):
			assert_false(DataDB.get_species(sp).is_empty(), "bonus species %s" % sp)
		var blockers: Array = []
		for s in reg.get("fossil_sites", []):
			blockers.append([Vector2(s.pos[0], s.pos[1]), 4.0])
		for n in reg.get("npcs", []):
			blockers.append([Vector2(n.pos[0], n.pos[1]), 4.0])
		for k in ["spawn", "exit", "rift"]:
			if reg.has(k):
				blockers.append([Vector2(reg[k][0], reg[k][1]), 8.0])
		for r in relics:
			assert_false(ids.has(r.id), "relic id %s is unique" % r.id)
			ids[r.id] = true
			var p := Vector2(r.pos[0], r.pos[1])
			assert_true(absf(p.x) <= float(reg.half_size) - 6.0 and absf(p.y) <= float(reg.half_size) - 6.0, "relic %s is inside the playable area" % r.id)
			for b in blockers:
				assert_true(p.distance_to(b[0]) > b[1], "relic %s is clear of %s" % [r.id, b[0]])
			for sp in r.get("fragments", {}):
				assert_false(DataDB.get_species(sp).is_empty(), "relic %s species %s" % [r.id, sp])


func test_every_status_has_a_description() -> void:
	for id in DataDB.balance.statuses:
		var d := DataDB.status_description(id)
		assert_true(d.begins_with(DataDB.status_def(id).name + ": "), id)
		assert_true(d.length() > DataDB.status_def(id).name.length() + 4, "%s describes an effect" % id)
	assert_eq(DataDB.status_description("burn"), "Burn: Loses 6% of max HP at the end of each round.")
	assert_eq(DataDB.status_description("nope"), "")

