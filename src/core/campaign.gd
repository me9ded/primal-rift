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


static func find_relic(region_id: String, relic_id: String) -> Dictionary:
	for r in DataDB.region(region_id).get("relics", []):
		if r.id == relic_id:
			return r
	return {}


## [found, total] amber relics in a region.
static func relic_count(profile, region_id: String) -> Array:
	var all: Array = DataDB.region(region_id).get("relics", [])
	var found := 0
	for r in all:
		if profile.relics.has(r.id):
			found += 1
	return [found, all.size()]


## Picks up a hidden amber relic: its fragments and team XP, plus the
## region's set bonus when it is the last one there. `level_ups` lists team
## members that levelled: {uid, old_level, new_level, new_moves}, with the
## relic and set-bonus XP merged into one entry per dinosaur.
static func collect_relic(profile, region_id: String, relic_id: String) -> Dictionary:
	var relic := find_relic(region_id, relic_id)
	if relic.is_empty():
		return {"ok": false, "reason": "Nothing here."}
	if profile.relics.has(relic_id):
		return {"ok": false, "reason": "Already collected."}
	profile.relics[relic_id] = true
	var out := {"ok": true, "reason": "", "fragments": {}, "xp": int(relic.get("xp", 0)), "set_complete": false, "bonus": {}, "level_ups": []}
	var ups := {}
	_grant(profile, relic.get("fragments", {}), out.xp, out.fragments, ups)
	var c := relic_count(profile, region_id)
	if c[0] == c[1]:
		var bonus: Dictionary = DataDB.region(region_id).get("relic_bonus", {})
		out.set_complete = true
		out.bonus = {"fragments": {}, "xp": int(bonus.get("xp", 0))}
		_grant(profile, bonus.get("fragments", {}), out.bonus.xp, out.bonus.fragments, ups)
		profile.set_flag("relics_complete:" + region_id)
	out.level_ups = _ups_in_team_order(profile, ups)
	return out


static func _grant(profile, fragments: Dictionary, xp: int, into: Dictionary, ups: Dictionary) -> void:
	for sp in fragments:
		profile.fossils.add(sp, int(fragments[sp]))
		profile.seen_species[sp] = true
		into[sp] = int(into.get(sp, 0)) + int(fragments[sp])
	_team_xp(profile, xp, ups)


## Gives every team member `xp` and records level-ups in `ups` (uid ->
## {uid, old_level, new_level, new_moves}), merging repeated grants.
static func _team_xp(profile, xp: int, ups: Dictionary) -> void:
	if xp <= 0:
		return
	for inst in profile.team_instances():
		var r := Progression.add_xp(inst, xp)
		if int(r.levels) <= 0:
			continue
		if ups.has(inst.uid):
			ups[inst.uid].new_level = r.new_level
			ups[inst.uid].new_moves.append_array(r.new_moves)
		else:
			ups[inst.uid] = {"uid": inst.uid, "old_level": r.old_level, "new_level": r.new_level, "new_moves": r.new_moves.duplicate()}


static func _ups_in_team_order(profile, ups: Dictionary) -> Array:
	var out: Array = []
	for inst in profile.team_instances():
		if ups.has(inst.uid):
			out.append(ups[inst.uid])
	return out


## Carries the battle's HP back to the team. A loss or draw sends the team
## home to be patched up (full HP), so the player is never left without a
## dinosaur that can fight. After a win, every dinosaur still standing gets
## back a share of its max HP; fainted ones wait for the Station. Config
## "full_heal" (the "Heal after every battle" setting) restores everyone.
static func record_team_hp(model, team: Array) -> void:
	var full: bool = model.result in ["defeat", "draw"] or bool(model.config.get("full_heal", false))
	var share := float(DataDB.balance.get("recovery", {}).get("victory_heal", 0.0)) if model.result == "victory" else 0.0
	for inst in team:
		if full:
			inst.heal_full()
			continue
		for c in model.player_team:
			if c.instance_uid == inst.uid:
				var hp: int = c.hp
				if hp > 0:
					hp += ceili(c.max_hp * share)
				inst.set_hp(hp)
				break


## Full HP for the whole roster. Returns true if anyone was hurt.
static func heal_roster(profile) -> bool:
	var any := false
	for inst in profile.roster:
		if inst.is_hurt():
			any = true
		inst.heal_full()
	return any


## Applies everything a finished battle gives the player. `model` is the
## finished BattleModel; `team` the player's DinoInstances that took part.
## Applies once per model: calling it again returns the first summary and
## grants nothing more.
static func apply_battle_result(profile, model, team: Array, rng: RandomNumberGenerator) -> Dictionary:
	if model.rewards_applied:
		return model.reward_summary
	record_team_hp(model, team)
	var cfg: Dictionary = model.config
	var kind: String = cfg.get("kind", "wild")
	var trainer_id: String = cfg.get("trainer_id", "")
	var tdata := DataDB.trainer(trainer_id)
	var summary := {"result": model.result, "xp": {}, "fragments": {}, "flags": [], "quests": [],
		"quest_rewards": {"fragments": {}, "xp": 0, "level_ups": []}, "total_xp": 0}
	for e in model.enemy_team:
		profile.seen_species[e.species_id] = true
	if model.result != "victory":
		if model.result in ["defeat", "draw"]:
			profile.stats.battles_lost = int(profile.stats.battles_lost) + 1
			model.rewards_applied = true
			model.reward_summary = summary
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
	# Quest XP lands after the battle XP: fold its level-ups into the same
	# per-dinosaur entries so the results screen shows the final levels.
	for up in summary.quest_rewards.level_ups:
		var entry: Dictionary = summary.xp.get(up.uid, {})
		if entry.is_empty():
			entry = {"xp": 0, "levels": 0, "old_level": up.old_level, "new_level": up.old_level, "new_moves": []}
			summary.xp[up.uid] = entry
		entry.new_level = up.new_level
		entry.levels = int(up.new_level) - int(entry.old_level)
		entry.new_moves = entry.new_moves + up.new_moves
	model.rewards_applied = true
	model.reward_summary = summary
	return summary


## Grants rewards for completed quests and marks them in flags. Returns
## {fragments, xp, level_ups}; level_ups as in collect_relic().
static func apply_quest_rewards(profile, quest_ids: Array) -> Dictionary:
	var out := {"fragments": {}, "xp": 0, "level_ups": []}
	var ups := {}
	for qid in quest_ids:
		profile.set_flag("quest_done:" + String(qid))
		var r: Dictionary = DataDB.quest(qid).get("rewards", {})
		for sp in r.get("fragments", {}):
			profile.fossils.add(sp, int(r.fragments[sp]))
			out.fragments[sp] = int(out.fragments.get(sp, 0)) + int(r.fragments[sp])
		var xp := int(r.get("xp", 0))
		if xp > 0:
			out.xp += xp
			_team_xp(profile, xp, ups)
	out.level_ups = _ups_in_team_order(profile, ups)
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


## Sets a story flag and processes quests that depend on it. Returns the
## completed quest ids; `rewards` (optional) receives apply_quest_rewards().
static func set_story_flag(profile, flag: String, rewards: Dictionary = {}) -> Array:
	profile.set_flag(flag)
	var done: Array = profile.quests.notify("flag", {"flag": flag}, profile.flags)
	done.append_array(profile.quests.collect_completed())
	rewards.merge(apply_quest_rewards(profile, done), true)
	profile.quests.refresh_auto(profile.flags)
	return done
