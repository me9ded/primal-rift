extends RefCounted
## Campaign rules that change the profile: region unlocks, wild encounters,
## digging, battle rewards and quest rewards. Pure logic, no nodes.

const DataDB = preload("res://src/core/data_db.gd")
const Progression = preload("res://src/core/progression.gd")
const Revival = preload("res://src/core/revival.gd")


static func region_unlocked(profile, region_id: String) -> bool:
	var r := DataDB.region(region_id)
	if r.is_empty():
		return false
	var f: String = r.get("unlock_flag", "")
	return f == "" or profile.has_flag(f)


## Weighted pick from a region's wild table. Returns [species_id, level].
static func roll_wild(region_id: String, rng: RandomNumberGenerator) -> Array:
	var r := DataDB.region(region_id)
	var table: Array = r.get("wild_table", [])
	if table.is_empty():
		return ["tidecrest", 3]
	var total := 0.0
	for e in table:
		total += float(e[1])
	var pick := rng.randf() * total
	var species_id: String = table[0][0]
	for e in table:
		pick -= float(e[1])
		if pick <= 0.0:
			species_id = e[0]
			break
	var lr: Array = r.get("level_range", [3, 6])
	return [species_id, rng.randi_range(int(lr[0]), int(lr[1]))]


static func site_visible(profile, site: Dictionary) -> bool:
	var f: String = site.get("requires_flag", "")
	return f == "" or profile.has_flag(f)


static func find_site(region_id: String, site_id: String) -> Dictionary:
	for s in DataDB.region(region_id).get("fossil_sites", []):
		if s.get("id", "") == site_id:
			return s
	return {}


## Digs a fossil site once. Returns {"ok", "reason", "drops": {species: n}, "events": [...]}
static func dig_site(profile, region_id: String, site_id: String) -> Dictionary:
	var site := find_site(region_id, site_id)
	if site.is_empty():
		return {"ok": false, "reason": "Nothing to dig here.", "drops": {}, "quests": []}
	if profile.dug_sites.has(site_id):
		return {"ok": false, "reason": "This site has already been excavated.", "drops": {}, "quests": []}
	if not site_visible(profile, site):
		return {"ok": false, "reason": "The ground here is unstable.", "drops": {}, "quests": []}
	profile.dug_sites[site_id] = true
	var drops: Dictionary = site.get("drops", {})
	for sp in drops:
		profile.fossils.add(sp, int(drops[sp]))
		profile.seen_species[sp] = true
	var done: Array = profile.quests.notify("dig", {"region": region_id}, profile.flags)
	var rewards := apply_quest_rewards(profile, done)
	return {"ok": true, "reason": "", "drops": drops.duplicate(), "rare": site.get("rare", false), "quests": done, "quest_rewards": rewards}


## Applies everything a finished battle gives the player. `model` is the
## finished BattleModel; `team` the player's DinoInstances that took part.
static func apply_battle_result(profile, model, team: Array, rng: RandomNumberGenerator) -> Dictionary:
	var cfg: Dictionary = model.config
	var kind: String = cfg.get("kind", "wild")
	var trainer_id: String = cfg.get("trainer_id", "")
	var tdata := DataDB.trainer(trainer_id)
	var summary := {"result": model.result, "xp": {}, "fragments": {}, "flags": [], "quests": [], "quest_rewards": {}, "total_xp": 0}
	for e in model.enemy_team:
		profile.seen_species[e.species_id] = true
	if model.result != "victory":
		if model.result in ["defeat", "draw"]:
			profile.stats.battles_lost = int(profile.stats.battles_lost) + 1
		return summary
	profile.stats.battles_won = int(profile.stats.battles_won) + 1
	var total_xp := 0
	for e in model.defeated_enemies:
		total_xp += Progression.xp_for_defeat(e.species_id, e.level, kind, tdata.get("boss", false))
	summary.total_xp = total_xp
	summary.xp = Progression.distribute(team, model.participants, total_xp)
	for inst in team:
		if model.participants.has(inst.uid):
			inst.battles_won += 1
	var frags := {}
	if kind == "wild":
		var extra := float(DataDB.balance.get("fossils", {}).get("wild_drop_chance_extra", 0.3))
		for e in model.defeated_enemies:
			var n := 1 + (1 if rng.randf() < extra else 0)
			frags[e.species_id] = int(frags.get(e.species_id, 0)) + n
		profile.stats.wilds_defeated = int(profile.stats.wilds_defeated) + model.defeated_enemies.size()
	else:
		var tr: Dictionary = tdata.get("rewards", {})
		var first_win: bool = not profile.has_flag("trainer:" + trainer_id)
		if first_win:
			for sp in tr.get("fragments", {}):
				frags[sp] = int(tr.fragments[sp])
			for f in tr.get("flags", []):
				profile.set_flag(f)
				summary.flags.append(f)
		profile.set_flag("trainer:" + trainer_id)
	for sp in frags:
		profile.fossils.add(sp, int(frags[sp]))
	summary.fragments = frags
	var done: Array = []
	if kind == "wild":
		for i in model.defeated_enemies.size():
			done.append_array(profile.quests.notify("wild_defeated", {"region": cfg.get("region", "")}, profile.flags))
	else:
		done.append_array(profile.quests.notify("trainer_defeated", {"trainer": trainer_id}, profile.flags))
	profile.quests.refresh_auto(profile.flags)  # story flags may unlock new quests
	done.append_array(profile.quests.collect_completed())
	summary.quests = done
	summary.quest_rewards = apply_quest_rewards(profile, done)
	return summary


## Grants rewards for completed quests and marks them in flags.
static func apply_quest_rewards(profile, quest_ids: Array) -> Dictionary:
	var out := {"fragments": {}, "xp": 0}
	for qid in quest_ids:
		profile.set_flag("quest_done:" + String(qid))
		var r: Dictionary = DataDB.quest(qid).get("rewards", {})
		for sp in r.get("fragments", {}):
			profile.fossils.add(sp, int(r.fragments[sp]))
			out.fragments[sp] = int(out.fragments.get(sp, 0)) + int(r.fragments[sp])
		var xp := int(r.get("xp", 0))
		if xp > 0:
			out.xp += xp
			for inst in profile.team_instances():
				Progression.add_xp(inst, xp)
	# Completing quests can set flags that start new ones.
	profile.quests.refresh_auto(profile.flags)
	return out


## Revival plus the quest bookkeeping that goes with it.
static func revive(profile, species_id: String, level_override: int = -1) -> Dictionary:
	var r := Revival.revive(profile, species_id, level_override)
	if not r.ok:
		return r
	var sp := DataDB.get_species(species_id)
	var done: Array = profile.quests.notify("revive", {"species": species_id, "element": sp.get("element", "")}, profile.flags)
	r["quests"] = done
	r["quest_rewards"] = apply_quest_rewards(profile, done)
	return r


## Sets a story flag and processes quests that depend on it.
static func set_story_flag(profile, flag: String) -> Array:
	profile.set_flag(flag)
	var done: Array = profile.quests.notify("flag", {"flag": flag}, profile.flags)
	done.append_array(profile.quests.collect_completed())
	apply_quest_rewards(profile, done)
	profile.quests.refresh_auto(profile.flags)
	return done
