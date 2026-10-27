extends "res://tests/test_case.gd"

const Progression = preload("res://src/core/progression.gd")
const Stats = preload("res://src/core/stats.gd")
const DinoInstance = preload("res://src/core/dino_instance.gd")


func test_xp_curve_increases() -> void:
	for l in range(1, 29):
		assert_true(Stats.xp_to_next(l + 1) > Stats.xp_to_next(l))


func test_stats_grow_with_level() -> void:
	var lo := Stats.compute("emberfang", 5)
	var hi := Stats.compute("emberfang", 15)
	for k in ["hp", "atk", "def", "spd"]:
		assert_true(int(hi[k]) > int(lo[k]), "%s grows" % k)


func test_add_xp_levels_up_and_carries_remainder() -> void:
	var d = DinoInstance.new("u1", "emberfang", 5, "test")
	var need := Stats.xp_to_next(5)
	var r := Progression.add_xp(d, need + 7)
	assert_eq(d.level, 6)
	assert_eq(d.xp, 7)
	assert_eq(r.levels, 1)


func test_multi_level_gain_reports_unlocked_moves() -> void:
	var d = DinoInstance.new("u1", "voltclaw", 1, "test")
	var r := Progression.add_xp(d, 2000)
	assert_true(d.level >= 6)
	assert_true("arc_feint" in r.new_moves and "storm_talons" in r.new_moves, "unlocks: %s" % str(r.new_moves))


func test_moves_unlock_by_level() -> void:
	assert_false("storm_talons" in Stats.moves_for_level("voltclaw", 5))
	assert_true("storm_talons" in Stats.moves_for_level("voltclaw", 6))
	assert_false("worldroot_crown" in Stats.moves_for_level("thornfrill", 11))
	assert_true("worldroot_crown" in Stats.moves_for_level("thornfrill", 12), "ultimate at level 12")


func test_level_cap() -> void:
	var d = DinoInstance.new("u1", "emberfang", 29, "test")
	Progression.add_xp(d, 999999)
	assert_eq(d.level, Stats.max_level())
	assert_eq(d.xp, 0)
	Progression.add_xp(d, 100)
	assert_eq(d.level, Stats.max_level())


func test_distribute_gives_bench_half() -> void:
	var a = DinoInstance.new("a", "emberfang", 5, "t")
	var b = DinoInstance.new("b", "tidecrest", 5, "t")
	var r := Progression.distribute([a, b], {"a": true}, 40)
	assert_eq(r.a.xp, 40)
	assert_eq(r.b.xp, 20)


func test_trainer_and_boss_xp_multipliers() -> void:
	var wild := Progression.xp_for_defeat("tidecrest", 10, "wild", false)
	var trainer := Progression.xp_for_defeat("tidecrest", 10, "trainer", false)
	var boss := Progression.xp_for_defeat("tidecrest", 10, "trainer", true)
	assert_true(wild < trainer and trainer < boss)
	assert_true(Progression.xp_for_defeat("pyrothrax", 10, "wild", false) > wild, "rarer species give more XP")
