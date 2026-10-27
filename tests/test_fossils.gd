extends "res://tests/test_case.gd"

const Profile = preload("res://src/core/profile.gd")
const Revival = preload("res://src/core/revival.gd")
const Campaign = preload("res://src/core/campaign.gd")
const DataDB = preload("res://src/core/data_db.gd")


func _profile() -> Profile:
	var p := Profile.new()
	p.add_dino("emberfang", 8, "starter")
	return p


func test_required_fragments_by_rarity() -> void:
	var p := _profile()
	assert_eq(p.fossils.required("tidecrest"), 3)
	assert_eq(p.fossils.required("voltclaw"), 4)
	assert_eq(p.fossils.required("skyrend"), 5)
	assert_eq(p.fossils.required("pyrothrax"), 6)


func test_incomplete_fossil_cannot_be_revived() -> void:
	var p := _profile()
	p.fossils.add("tidecrest", 2)
	var r := Revival.revive(p, "tidecrest")
	assert_false(r.ok)
	assert_true("2 of 3" in r.reason, "explains what is missing: %s" % r.reason)
	assert_eq(p.roster.size(), 1)
	assert_eq(p.fossils.count("tidecrest"), 2, "failed revival keeps fragments")


func test_revival_consumes_fragments_and_adds_dino() -> void:
	var p := _profile()
	p.fossils.add("tidecrest", 4)
	var r := Revival.revive(p, "tidecrest")
	assert_true(r.ok)
	assert_eq(p.fossils.count("tidecrest"), 1)
	assert_eq(p.roster.size(), 2)
	assert_eq(r.instance.species_id, "tidecrest")
	assert_true(r.instance.uid in p.team, "joins the team when there is space")


func test_duplicates_get_unique_uids() -> void:
	var p := _profile()
	p.fossils.add("tidecrest", 9)
	var uids := {}
	for i in 3:
		var r := Revival.revive(p, "tidecrest")
		assert_true(r.ok)
		assert_false(uids.has(r.instance.uid))
		uids[r.instance.uid] = true
	assert_eq(p.owned_species().tidecrest, 3)
	assert_eq(p.team.size(), 3, "team caps at three")


func test_revive_level_tracks_team() -> void:
	var p := _profile()
	p.fossils.add("tidecrest", 3)
	var r := Revival.revive(p, "tidecrest")
	assert_eq(r.instance.level, 7, "average team level minus one")


func test_legendary_locked_until_flag() -> void:
	var p := _profile()
	p.fossils.add("pyrothrax", 6)
	assert_false(Revival.revive(p, "pyrothrax").ok)
	p.set_flag("game_complete")
	assert_true(Revival.revive(p, "pyrothrax").ok)


func test_unknown_species_and_bad_amounts() -> void:
	var p := _profile()
	assert_false(p.fossils.add("not_a_dino", 3))
	assert_false(p.fossils.add("tidecrest", 0))
	assert_false(Revival.revive(p, "not_a_dino").ok)


func test_dig_site_once() -> void:
	var p := _profile()
	var r := Campaign.dig_site(p, "verdant_basin", "b1")
	assert_true(r.ok)
	assert_eq(p.fossils.count("tidecrest"), 1)
	var again := Campaign.dig_site(p, "verdant_basin", "b1")
	assert_false(again.ok, "a site can only be excavated once")
	assert_eq(p.fossils.count("tidecrest"), 1)


func test_gated_rare_site() -> void:
	var p := _profile()
	assert_false(Campaign.dig_site(p, "ember_caldera", "c8").ok)
	p.set_flag("game_complete")
	assert_true(Campaign.dig_site(p, "ember_caldera", "c8").ok)
	assert_eq(p.fossils.count("pyrothrax"), 3)


func test_team_selection_validation() -> void:
	var p := _profile()
	var b = p.add_dino("tidecrest", 5, "t")
	var c = p.add_dino("voltclaw", 5, "t")
	var d = p.add_dino("mossback", 5, "t")
	assert_eq(p.team.size(), 3)
	assert_true(p.set_team([d.uid, b.uid]))
	assert_eq(p.lead().uid, d.uid)
	assert_false(p.set_team([]), "empty team rejected")
	assert_false(p.set_team([b.uid, b.uid]), "duplicates rejected")
	assert_false(p.set_team([b.uid, c.uid, d.uid, p.roster[0].uid]), "more than three rejected")
	assert_false(p.set_team(["missing"]), "unknown uid rejected")
	assert_eq(p.team, [d.uid, b.uid], "team unchanged after a rejected change")
