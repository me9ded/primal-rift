extends "res://tests/test_case.gd"

const Profile = preload("res://src/core/profile.gd")
const Campaign = preload("res://src/core/campaign.gd")
const BattleModel = preload("res://src/core/combat/battle_model.gd")
const DataDB = preload("res://src/core/data_db.gd")


func _new_game() -> Profile:
	var p := Profile.new()
	p.quests.refresh_auto(p.flags)
	p.add_dino("emberfang", 5, "starter")
	Campaign.set_story_flag(p, "starter_revived")
	return p


## A finished battle won against the given enemies.
func _won(kind: String, trainer_id: String, region: String, enemies: Array, team: Array):
	var e := BattleModel.build_enemy_team(enemies)
	var p := BattleModel.build_team_from_instances(team)
	var m = BattleModel.new(p, e, {"kind": kind, "trainer_id": trainer_id, "region": region, "seed": 1})
	for c in e:
		c.hp = 0
	m.defeated_enemies = e
	m.result = "victory"
	for inst in team:
		m.participants[inst.uid] = true
	return m


func test_new_game_quest_chain_starts() -> void:
	var p := _new_game()
	assert_true(p.quests.is_done("main_wake"))
	assert_true(p.quests.is_active("main_basin"))
	assert_false(p.quests.states.has("main_mesa"))


func test_region_unlocks() -> void:
	var p := _new_game()
	assert_true(Campaign.region_unlocked(p, "verdant_basin"))
	assert_false(Campaign.region_unlocked(p, "shattered_mesa"))
	assert_false(Campaign.region_unlocked(p, "ember_caldera"))
	p.set_flag("basin_cleared")
	assert_true(Campaign.region_unlocked(p, "shattered_mesa"))
	assert_false(Campaign.region_unlocked(p, "nowhere"))


func test_wild_roll_deterministic_and_in_range() -> void:
	var a := Campaign.roll_wild("shattered_mesa", make_rng(5))
	var b := Campaign.roll_wild("shattered_mesa", make_rng(5))
	assert_eq(a, b)
	var table: Array = DataDB.region("shattered_mesa").wild_table.map(func(e): return e[0])
	var rng := make_rng(9)
	for i in 200:
		var w := Campaign.roll_wild("shattered_mesa", rng)
		assert_true(w[0] in table)
		assert_true(int(w[1]) >= 8 and int(w[1]) <= 12)


func test_boss_victory_sets_flags_and_advances_story() -> void:
	var p := _new_game()
	var m = _won("trainer", "juno", "verdant_basin", [["voltclaw", 7], ["rippletooth", 8]], p.team_instances())
	var s := Campaign.apply_battle_result(p, m, p.team_instances(), make_rng(1))
	assert_true(p.has_flag("basin_cleared"))
	assert_true(p.has_flag("trainer:juno"))
	assert_true(p.quests.is_done("main_basin"))
	assert_true(p.quests.is_active("main_mesa"), "next main quest starts")
	assert_eq(p.fossils.count("boulderdome"), 2)
	assert_true(int(s.total_xp) > 0)
	assert_true(p.lead().level > 5, "boss XP levels the lead")
	# Rewards are first-win only.
	var m2 = _won("trainer", "juno", "verdant_basin", [["voltclaw", 7]], p.team_instances())
	Campaign.apply_battle_result(p, m2, p.team_instances(), make_rng(2))
	assert_eq(p.fossils.count("boulderdome"), 2)


func test_wild_victory_drops_fragments_and_counts_for_quests() -> void:
	var p := _new_game()
	p.quests.start("side_bet", p.flags)
	for i in 3:
		var m = _won("wild", "", "shattered_mesa", [["cragshell", 9]], p.team_instances())
		Campaign.apply_battle_result(p, m, p.team_instances(), make_rng(i))
	assert_true(p.fossils.count("cragshell") >= 3)
	assert_true(p.quests.is_done("side_bet"))
	assert_true(p.fossils.count("boulderdome") >= 2, "quest reward granted")
	assert_eq(int(p.stats.wilds_defeated), 3)


func test_defeat_gives_nothing() -> void:
	var p := _new_game()
	var m = _won("trainer", "juno", "verdant_basin", [["voltclaw", 7]], p.team_instances())
	m.result = "defeat"
	Campaign.apply_battle_result(p, m, p.team_instances(), make_rng(1))
	assert_false(p.has_flag("basin_cleared"))
	assert_eq(int(p.stats.battles_lost), 1)


func test_dig_quest_completes_with_rewards() -> void:
	var p := _new_game()
	p.quests.start("side_samples", p.flags)
	for site in ["b1", "b2", "b3"]:
		Campaign.dig_site(p, "verdant_basin", site)
	assert_true(p.quests.is_done("side_samples"))
	assert_true(p.has_flag("quest_done:side_samples"))
	assert_eq(p.fossils.count("tidecrest"), 3, "two from sites, one from the reward")


func test_rival_quest_credits_earlier_wins() -> void:
	var p := _new_game()
	p.set_flag("trainer:kit")
	p.quests.start("side_rivals", p.flags)
	var lines: Array = p.quests.objective_lines("side_rivals")
	assert_true(lines[0].done, "Kit already beaten")
	assert_false(lines[1].done)


func test_revive_quest() -> void:
	var p := _new_game()
	p.quests.start("side_cold", p.flags)
	p.fossils.add("rimehorn", 4)
	var r := Campaign.revive(p, "rimehorn")
	assert_true(r.ok)
	assert_true(p.quests.is_done("side_cold"))
	assert_eq(p.fossils.count("skyrend"), 2)


func test_full_main_story_path() -> void:
	var p := _new_game()
	for step in [["juno", "verdant_basin"], ["brask", "shattered_mesa"], ["hale", "ember_caldera"]]:
		var t := DataDB.trainer(step[0])
		assert_true(Campaign.region_unlocked(p, step[1]), "%s reachable" % step[1])
		var m = _won("trainer", step[0], step[1], t.team, p.team_instances())
		Campaign.apply_battle_result(p, m, p.team_instances(), make_rng(3))
	assert_true(p.has_flag("game_complete"))
	for q in ["main_wake", "main_basin", "main_mesa", "main_caldera"]:
		assert_true(p.quests.is_done(q), "%s complete" % q)


func test_amber_relics_reward_and_set_bonus() -> void:
	var p := _new_game()
	var lead = p.lead()
	var xp0: int = lead.xp + lead.level * 10000
	var relics: Array = DataDB.region("verdant_basin").relics
	assert_eq(Campaign.relic_count(p, "verdant_basin"), [0, relics.size()])
	var r := Campaign.collect_relic(p, "verdant_basin", relics[0].id)
	assert_true(r.ok)
	assert_false(r.set_complete)
	for sp in relics[0].fragments:
		assert_eq(p.fossils.count(sp), int(relics[0].fragments[sp]))
	assert_true(lead.xp + lead.level * 10000 > xp0, "team gains XP")
	assert_false(Campaign.collect_relic(p, "verdant_basin", relics[0].id).ok, "a relic is collected once")
	assert_false(Campaign.collect_relic(p, "verdant_basin", "nope").ok)
	for i in range(1, relics.size()):
		r = Campaign.collect_relic(p, "verdant_basin", relics[i].id)
	assert_true(r.set_complete, "last relic completes the set")
	assert_true(p.has_flag("relics_complete:verdant_basin"))
	for sp in DataDB.region("verdant_basin").relic_bonus.fragments:
		assert_true(p.fossils.count(sp) >= 1, "set bonus fragment %s" % sp)
	assert_eq(Campaign.relic_count(p, "verdant_basin"), [relics.size(), relics.size()])
	# Relics survive a save round trip; older saves without the key load empty.
	var q := Profile.new()
	assert_eq(q.load_dict(p.to_dict()), "")
	assert_eq(q.relics.size(), relics.size())
	var old := p.to_dict()
	old.erase("relics")
	assert_eq(q.load_dict(old), "")
	assert_eq(q.relics.size(), 0)


func test_relic_xp_reports_level_ups_and_new_moves() -> void:
	var Stats = load("res://src/core/stats.gd")
	var p := _new_game()
	# A young Emberfang alone on the team, so levels unlock moves
	# (Smolder Roar at Lv 3, Inferno Rush at Lv 5).
	var d = p.add_dino("emberfang", 2, "test")
	p.set_team([d.uid])
	var relics: Array = DataDB.region("verdant_basin").relics
	d.xp = Stats.xp_to_next(2) - 1
	var r := Campaign.collect_relic(p, "verdant_basin", relics[0].id)
	assert_eq(r.level_ups.size(), 1, "the levelled dinosaur is reported")
	assert_eq(r.level_ups[0].uid, d.uid)
	assert_eq(r.level_ups[0].old_level, 2)
	assert_eq(r.level_ups[0].new_level, 3)
	assert_eq(r.level_ups[0].new_moves, ["smolder_roar"])
	# A relic that levels nobody reports nothing.
	d.xp = 0
	r = Campaign.collect_relic(p, "verdant_basin", relics[1].id)
	assert_eq(r.level_ups.size(), 0)
	Campaign.collect_relic(p, "verdant_basin", relics[2].id)
	# Last relic: its XP takes Lv 3 -> 4 (no move), then the set bonus takes
	# it past Lv 5 (Inferno Rush). One merged entry spans both grants.
	d.level = 3
	d.xp = Stats.xp_to_next(3) - 1
	r = Campaign.collect_relic(p, "verdant_basin", relics[3].id)
	assert_true(r.set_complete)
	assert_eq(r.level_ups.size(), 1)
	assert_eq(r.level_ups[0].old_level, 3)
	assert_eq(r.level_ups[0].new_level, d.level)
	assert_true(d.level >= 5)
	assert_eq(r.level_ups[0].new_moves, ["inferno_rush"])
	assert_eq(r.level_ups[0].new_moves, Stats.moves_unlocked_between("emberfang", 3, d.level))


## A young Emberfang alone on the team, one XP short of a level.
func _young_team(p: Profile, level: int):
	var Stats = load("res://src/core/stats.gd")
	var d = p.add_dino("emberfang", level, "test")
	p.set_team([d.uid])
	d.xp = Stats.xp_to_next(level) - 1
	return d


func test_quest_xp_reports_level_ups() -> void:
	var p := _new_game()
	var d = _young_team(p, 2)
	p.quests.start("side_samples", p.flags)  # 60 XP on completion
	var r: Dictionary = {}
	for site in ["b1", "b2", "b3"]:
		r = Campaign.dig_site(p, "verdant_basin", site)
	assert_eq(r.quests, ["side_samples"])
	var ups: Array = r.quest_rewards.level_ups
	assert_eq(ups.size(), 1, "the quest XP level-up is reported")
	assert_eq(ups[0].uid, d.uid)
	assert_eq(ups[0].old_level, 2)
	assert_eq(ups[0].new_level, d.level)
	assert_true("smolder_roar" in ups[0].new_moves, "with the move it unlocked")


func test_story_flag_rewards_are_reported() -> void:
	var p := Profile.new()
	p.quests.refresh_auto(p.flags)
	p.add_dino("emberfang", 5, "starter")
	var rewards := {}
	var done := Campaign.set_story_flag(p, "starter_revived", rewards)
	assert_true("main_wake" in done)
	assert_true(rewards.has("level_ups"), "the caller sees the quest rewards")
	assert_eq(Campaign.set_story_flag(p, "some_flag"), [], "the extra argument stays optional")


func test_battle_summary_includes_quest_level_ups() -> void:
	var p := _new_game()
	var d = _young_team(p, 2)
	p.quests.start("side_bet", p.flags)  # 3 wild wins in the Mesa, 120 XP
	var s: Dictionary = {}
	var level_before: int = d.level
	for i in 3:
		level_before = d.level
		var m = _won("wild", "", "shattered_mesa", [["cragshell", 1]], p.team_instances())
		s = Campaign.apply_battle_result(p, m, p.team_instances(), make_rng(i))
	assert_eq(s.quests, ["side_bet"])
	var info: Dictionary = s.xp[d.uid]
	assert_eq(int(info.old_level), level_before, "starts from the level before this battle")
	assert_eq(int(info.new_level), d.level, "ends at the level after the quest XP too")
	assert_eq(int(info.levels), d.level - level_before)
	assert_true(d.level > level_before, "quest XP levelled it")


func test_battle_rewards_apply_once_per_battle() -> void:
	var p := _new_game()
	var m = _won("wild", "", "shattered_mesa", [["cragshell", 9]], p.team_instances())
	var s1 := Campaign.apply_battle_result(p, m, p.team_instances(), make_rng(1))
	var xp_after: int = p.lead().xp
	var level_after: int = p.lead().level
	var frags: int = p.fossils.count("cragshell")
	var s2 := Campaign.apply_battle_result(p, m, p.team_instances(), make_rng(2))
	assert_eq(s2, s1, "same summary")
	assert_eq(p.lead().xp, xp_after, "no extra XP")
	assert_eq(p.lead().level, level_after)
	assert_eq(p.fossils.count("cragshell"), frags, "no extra fragments")
	assert_eq(int(p.stats.battles_won), 1)
	var lost = _won("wild", "", "shattered_mesa", [["cragshell", 9]], p.team_instances())
	lost.result = "defeat"
	Campaign.apply_battle_result(p, lost, p.team_instances(), make_rng(3))
	Campaign.apply_battle_result(p, lost, p.team_instances(), make_rng(3))
	assert_eq(int(p.stats.battles_lost), 1, "a loss is counted once")


func test_new_dinosaurs_start_within_the_level_range() -> void:
	var Stats = load("res://src/core/stats.gd")
	var p := _new_game()
	p.fossils.add("tidecrest", 10)
	var r := Campaign.revive(p, "tidecrest", 999)
	assert_true(r.ok)
	assert_eq(r.instance.level, Stats.max_level(), "a level override can't exceed the cap")
	assert_eq(p.add_dino("tidecrest", -4, "test").level, 1)


## A finished battle with `result`, where the player's dinosaurs ended on `hps`.
func _ended(p: Profile, result: String, hps: Array, cfg: Dictionary = {}):
	var team: Array = p.team_instances()
	var m = BattleModel.new(BattleModel.build_team_from_instances(team), BattleModel.build_enemy_team([["tidecrest", 3]]), cfg)
	for i in hps.size():
		m.player_team[i].hp = hps[i]
	m.result = result
	return m


func test_hp_carries_over_after_a_win() -> void:
	var p := _new_game()
	p.add_dino("mossback", 5, "revival")
	p.set_team([p.roster[0].uid, p.roster[1].uid])
	var a = p.roster[0]
	var b = p.roster[1]
	var share := float(DataDB.balance.recovery.victory_heal)
	Campaign.apply_battle_result(p, _ended(p, "victory", [10, 0]), p.team_instances(), make_rng(1))
	assert_eq(a.current_hp(), 10 + ceili(a.max_hp() * share), "standing dinosaurs recover a share")
	assert_true(b.is_fainted(), "fainted ones stay down")
	# The next battle starts from the carried HP, with the fainted lead benched.
	p.set_team([b.uid, a.uid])
	var m = BattleModel.new(BattleModel.build_team_from_instances(p.team_instances()), BattleModel.build_enemy_team([["tidecrest", 3]]))
	assert_eq(m.player().instance_uid, a.uid)
	assert_eq(m.player().hp, a.current_hp())


func test_loss_or_heal_setting_restores_full_hp() -> void:
	for case in [["defeat", {}], ["draw", {}], ["victory", {"full_heal": true}]]:
		var p := _new_game()
		Campaign.apply_battle_result(p, _ended(p, case[0], [0], case[1]), p.team_instances(), make_rng(1))
		assert_false(p.lead().is_hurt(), case[0])


func test_fleeing_keeps_damage_and_the_station_heals() -> void:
	var p := _new_game()
	Campaign.record_team_hp(_ended(p, "fled", [7]), p.team_instances())
	assert_eq(p.lead().current_hp(), 7)
	assert_true(Campaign.heal_roster(p))
	assert_eq(p.lead().current_hp(), p.lead().max_hp())
	assert_false(Campaign.heal_roster(p), "nothing to heal the second time")


func test_level_up_keeps_damage_taken() -> void:
	var d = _new_game().lead()
	d.set_hp(d.max_hp() - 5)
	var old_max: int = d.max_hp()
	d.level += 3
	assert_true(d.max_hp() > old_max)
	assert_eq(d.current_hp(), old_max - 5, "the new max HP is added on top of the damage")
	assert_true(d.is_hurt())
