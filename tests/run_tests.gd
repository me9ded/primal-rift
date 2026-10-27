extends SceneTree
## Headless test runner. Usage:
##   godot --headless --path . -s res://tests/run_tests.gd [-- --filter=name]
## Runs every method starting with test_ in tests/test_*.gd and exits with
## code 0 when all pass, 1 otherwise.


func _initialize() -> void:
	var filter := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--filter="):
			filter = arg.substr(9)
	var files: Array = []
	var dir := DirAccess.open("res://tests")
	for f in dir.get_files():
		if f.begins_with("test_") and f.ends_with(".gd") and f != "test_case.gd":
			files.append(f)
	files.sort()
	var total := 0
	var failed := 0
	var asserts := 0
	var all_failures: Array = []
	var started := Time.get_ticks_msec()
	for f in files:
		var script = load("res://tests/" + f)
		if script == null:
			all_failures.append("%s: failed to load (parse error?)" % f)
			failed += 1
			continue
		var inst = script.new()
		var methods: Array = []
		for m in inst.get_method_list():
			var n: String = m.name
			if n.begins_with("test_") and (filter == "" or filter in n or filter in f):
				methods.append(n)
		methods.sort()
		for n in methods:
			total += 1
			inst.current = "%s::%s" % [f.get_basename(), n]
			var before: int = inst.failures.size()
			var ret = inst.call(n)
			if ret is Object and ret.has_method("is_valid"):
				pass
			if inst.failures.size() > before:
				failed += 1
				print("  FAIL  ", inst.current)
			else:
				print("  pass  ", inst.current)
		asserts += inst.asserts
		all_failures.append_array(inst.failures)
	print("")
	for msg in all_failures:
		print("FAILURE: ", msg)
	print("\n%d tests, %d assertions, %d failed (%.2fs)" % [total, asserts, failed, (Time.get_ticks_msec() - started) / 1000.0])
	quit(0 if failed == 0 and all_failures.is_empty() else 1)
