extends "res://tests/test_case.gd"

const Profile = preload("res://src/core/profile.gd")
const SaveSystem = preload("res://src/core/save_system.gd")
const Settings = preload("res://src/core/settings.gd")

const PATH := "user://tests/save_test.json"


func _filled() -> Profile:
	var p := Profile.new()
	var a = p.add_dino("emberfang", 9, "starter")
	a.xp = 33
	a.nickname = "Sparky"
	a.hp = 12
	p.add_dino("tidecrest", 6, "revival")
	p.add_dino("tidecrest", 7, "revival")
	p.fossils.add("voltclaw", 3)
	p.set_flag("starter_revived")
	p.set_flag("trainer:kit")
	p.dug_sites["b1"] = true
	p.quests.start("side_samples", p.flags)
	p.quests.notify("dig", {"region": "verdant_basin"}, p.flags)
	p.region = "verdant_basin"
	p.position = Vector3(3, 0, -4)
	p.has_position = true
	p.stats.battles_won = 4
	p.play_time = 123.5
	return p


func _write_raw(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f = null


func test_round_trip() -> void:
	SaveSystem.delete(PATH)
	var p := _filled()
	var w := SaveSystem.save(p.to_dict(), PATH)
	assert_true(w.ok, "save ok: %s" % w.error)
	var r := SaveSystem.read_save(PATH)
	assert_true(r.ok)
	assert_eq(r.source, "main")
	var q := Profile.new()
	assert_eq(q.load_dict(r.data), "")
	assert_eq(q.roster.size(), 3)
	assert_eq(q.roster[0].nickname, "Sparky")
	assert_eq(q.roster[0].xp, 33)
	assert_eq(q.roster[0].level, 9)
	assert_eq(q.roster[0].current_hp(), 12, "carried HP is saved")
	assert_false(q.roster[1].is_hurt(), "full HP stays full")
	assert_eq(q.team, p.team)
	assert_eq(q.fossils.count("voltclaw"), 3)
	assert_true(q.has_flag("trainer:kit"))
	assert_true(q.dug_sites.has("b1"))
	assert_eq(q.quests.states.side_samples.progress[0], 1)
	assert_eq(q.region, "verdant_basin")
	assert_eq(q.position, Vector3(3, 0, -4))
	assert_eq(int(q.stats.battles_won), 4)
	# New uids never collide with loaded ones.
	var fresh = q.add_dino("mossback", 5, "t")
	for d in p.roster:
		assert_true(d.uid != fresh.uid)


func test_second_save_creates_backup() -> void:
	SaveSystem.delete(PATH)
	var p := _filled()
	SaveSystem.save(p.to_dict(), PATH)
	p.stats.battles_won = 9
	SaveSystem.save(p.to_dict(), PATH)
	assert_true(FileAccess.file_exists(PATH + ".bak"))
	assert_false(FileAccess.file_exists(PATH + ".tmp"), "temp file cleaned up")
	assert_eq(int(SaveSystem.read_save(PATH).data.stats.battles_won), 9)


func test_corrupt_main_falls_back_to_backup() -> void:
	SaveSystem.delete(PATH)
	var p := _filled()
	SaveSystem.save(p.to_dict(), PATH)
	SaveSystem.save(p.to_dict(), PATH)
	_write_raw(PATH, "{ this is not json")
	var r := SaveSystem.read_save(PATH)
	assert_true(r.ok, "backup used")
	assert_eq(r.source, "backup")
	assert_true("corrupt" in r.error)


func test_both_corrupt_reports_error_without_crash() -> void:
	SaveSystem.delete(PATH)
	_write_raw(PATH, "garbage")
	_write_raw(PATH + ".bak", "")
	var r := SaveSystem.read_save(PATH)
	assert_false(r.ok)
	assert_true(r.error != "")


func test_missing_file() -> void:
	SaveSystem.delete(PATH)
	var r := SaveSystem.read_save(PATH)
	assert_false(r.ok)
	assert_false(SaveSystem.exists(PATH))


func test_validator_rejects_bad_version_and_uses_backup() -> void:
	SaveSystem.delete(PATH)
	var p := _filled()
	SaveSystem.save(p.to_dict(), PATH)
	SaveSystem.save(p.to_dict(), PATH)
	_write_raw(PATH, JSON.stringify({"version": 99, "roster": []}))
	var validator := func(d): return Profile.new().load_dict(d)
	var r := SaveSystem.read_save(PATH, validator)
	assert_true(r.ok)
	assert_eq(r.source, "backup")


func test_load_repairs_bad_entries() -> void:
	var p := _filled()
	var d := p.to_dict()
	d.roster.append({"uid": "x1", "species": "not_real", "level": 5})
	d.roster.append("nonsense")
	d.roster.append({"uid": "d0001", "species": "emberfang", "level": 3})  # duplicate uid
	d.team = ["missing", "missing"]
	d.fossils["fakeosaurus"] = 3
	d.quests["fake_quest"] = {"state": "active"}
	d.region = "nowhere"
	var q := Profile.new()
	assert_eq(q.load_dict(d), "")
	assert_eq(q.roster.size(), 3, "invalid and duplicate entries dropped")
	assert_true(q.team.size() >= 1, "team rebuilt")
	assert_eq(q.fossils.count("fakeosaurus"), 0)
	assert_false(q.quests.states.has("fake_quest"))
	assert_eq(q.region, "hub")


func test_load_rejects_non_dictionary() -> void:
	var q := Profile.new()
	assert_true(q.load_dict("hello") != "")
	assert_true(q.load_dict({"version": 1}) != "", "no roster")


func test_settings_round_trip() -> void:
	var s := Settings.new()
	s.values.master_volume = 0.3
	s.values.fullscreen = true
	s.save_file("user://tests/settings_test.cfg")
	var t := Settings.new()
	t.load_file("user://tests/settings_test.cfg")
	assert_near(t.values.master_volume, 0.3)
	assert_true(t.values.fullscreen)
	var u := Settings.new()
	u.load_file("user://tests/does_not_exist.cfg")
	assert_near(u.values.master_volume, 0.8, 0.001, "defaults when missing")


## Any JSON type where a number, string or list is expected: the load
## finishes (no script error halfway) and either repairs or rejects.
func test_wrongly_typed_values_never_abort_a_load() -> void:
	var base := _filled().to_dict()
	var junk := [null, true, -3, 2.5, "x", "7", [], [1, "a"], {}, {"a": 1}, NAN, INF]
	var keys := base.keys()
	for k in keys:
		for j in junk:
			var d: Dictionary = base.duplicate(true)
			d[k] = j
			var r = Profile.new().load_dict(d)
			assert_eq(typeof(r), TYPE_STRING, "load finished with %s = %s" % [k, str(j)])
	# Inside nested entries too.
	for field in ["uid", "species", "level", "xp", "nickname", "battles_won"]:
		for j in junk:
			var d: Dictionary = base.duplicate(true)
			d.roster[0][field] = j
			var r = Profile.new().load_dict(d)
			assert_eq(typeof(r), TYPE_STRING, "roster[0].%s = %s" % [field, str(j)])
	for j in junk:
		var d: Dictionary = base.duplicate(true)
		d.fossils["voltclaw"] = j
		d.quests["side_samples"] = {"state": j, "progress": [j, j]}
		d.stats["battles_won"] = j
		d.position = [j, j, j]
		var r = Profile.new().load_dict(d)
		assert_eq(r, "", "nested junk %s is repaired" % str(j))


func test_wrong_types_fall_back_to_defaults() -> void:
	var d := _filled().to_dict()
	d.roster[0].level = [9]
	d.roster[0].xp = {"a": 1}
	d.stats.battles_won = "lots"
	d.position = ["a", {}, 3]
	d.play_time = [1]
	d.next_uid = "zz"
	d.fossils["voltclaw"] = [2]
	var q := Profile.new()
	assert_eq(q.load_dict(d), "")
	assert_eq(q.roster[0].level, 1, "unreadable level -> 1")
	assert_eq(q.roster[0].xp, 0)
	assert_eq(q.stats.battles_won, 0)
	assert_eq(q.position, Vector3(0, 0, 3))
	assert_eq(q.play_time, 0.0)
	assert_eq(q.fossils.count("voltclaw"), 0)
	var fresh = q.new_uid()
	assert_true(q.get_instance(fresh) == null, "new uids don't collide after a bad next_uid")


func test_failed_load_leaves_profile_unchanged() -> void:
	var p := _filled()
	var before := JSON.stringify(p.to_dict())
	assert_true(p.load_dict({"version": 99, "roster": []}) != "")
	assert_true(p.load_dict({"version": 1, "roster": [], "flags": ["starter_revived"]}) != "")
	assert_eq(JSON.stringify(p.to_dict()), before, "a rejected save changes nothing")


func _files_with(prefix: String) -> Array:
	var out: Array = []
	for f in DirAccess.get_files_at(PATH.get_base_dir()):
		if f.begins_with(prefix):
			out.append(f)
	return out


func _clear_unreadable() -> void:
	for f in _files_with(PATH.get_file() + ".unreadable"):
		DirAccess.remove_absolute(PATH.get_base_dir().path_join(f))


func test_corrupt_main_is_kept_and_does_not_replace_a_good_backup() -> void:
	SaveSystem.delete(PATH)
	_clear_unreadable()
	var p := _filled()
	SaveSystem.save(p.to_dict(), PATH)
	SaveSystem.save(p.to_dict(), PATH)  # main + good backup
	_write_raw(PATH, "{ broken")
	p.play_time = 999.0
	var r := SaveSystem.save(p.to_dict(), PATH)
	assert_true(r.ok)
	assert_eq(r.kept.size(), 1, "the damaged file is kept aside")
	assert_eq(FileAccess.get_file_as_string(r.kept[0]), "{ broken")
	var bak := SaveSystem._read_json(PATH + ".bak")
	assert_true(bak.ok, "the good backup survived")
	_write_raw(PATH, "{ broken again")
	var back := SaveSystem.read_save(PATH)
	assert_eq(back.source, "backup", "and is still there to fall back on")
	SaveSystem.delete(PATH)
	_clear_unreadable()


## A save from a newer build parses but doesn't validate. Saving over it
## (new game) moves it aside instead of rotating it out of existence.
func test_newer_version_save_is_never_deleted_by_saving() -> void:
	SaveSystem.delete(PATH)
	_clear_unreadable()
	var validator := func(d): return Profile.new().load_dict(d)
	var future := JSON.stringify({"version": 99, "roster": [], "secret": "keep me"})
	_write_raw(PATH, future)
	_write_raw(PATH + ".bak", future)
	var p := _filled()
	var r := SaveSystem.save(p.to_dict(), PATH, validator)
	assert_true(r.ok)
	assert_eq(r.kept.size(), 1, "main moved aside")
	r = SaveSystem.save(p.to_dict(), PATH, validator)
	assert_true(r.ok)
	assert_eq(r.kept.size(), 1, "old backup moved aside, not deleted")
	r = SaveSystem.save(p.to_dict(), PATH, validator)
	assert_eq(r.kept.size(), 0, "normal rotation once both are good")
	var found := 0
	for f in _files_with(PATH.get_file() + ".unreadable"):
		if FileAccess.get_file_as_string(PATH.get_base_dir().path_join(f)) == future:
			found += 1
	assert_eq(found, 2, "both copies of the newer save still exist")
	SaveSystem.delete(PATH)
	_clear_unreadable()
