extends SceneTree
## Loads every script, scene and JSON file in the project and reports anything
## that fails to parse. Usage: godot --headless --path . -s res://tests/validate_project.gd


var failures: Array = []
var checked := 0


func _initialize() -> void:
	_walk("res://src")
	_walk("res://scenes")
	_walk("res://tests")
	_walk("res://data")
	_walk("res://tools")
	print("\nValidated %d files, %d problems" % [checked, failures.size()])
	for f in failures:
		print("PROBLEM: ", f)
	quit(0 if failures.is_empty() else 1)


func _walk(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for sub in dir.get_directories():
		_walk(path.path_join(sub))
	for f in dir.get_files():
		var full := path.path_join(f)
		if f.ends_with(".gd") or f.ends_with(".tscn") or f.ends_with(".gdshader"):
			checked += 1
			var res = load(full)
			if res == null:
				failures.append(full)
			elif res is GDScript and not res.can_instantiate():
				failures.append(full + " (cannot instantiate)")
		elif f.ends_with(".json"):
			checked += 1
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(full))
			if parsed == null:
				failures.append(full + " (invalid JSON)")
