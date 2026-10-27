extends RefCounted
## Atomic JSON save files with a rolling backup.
##
## save(): write <name>.tmp, read it back and parse it, move the old file to
## <name>.bak, then rename the temp file into place. A crash at any point
## leaves either the old save or the backup intact.
## read_save(): try the main file, then the backup. Corrupt files are reported,
## never fatal.

const DEFAULT_PATH := "user://savegame.json"


static func save(data: Dictionary, path: String = DEFAULT_PATH) -> Dictionary:
	var dir_path := path.get_base_dir()
	var file_name := path.get_file()
	DirAccess.make_dir_recursive_absolute(dir_path)
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return {"ok": false, "error": "Cannot open save folder"}
	var text := JSON.stringify(data, "\t")
	var tmp := file_name + ".tmp"
	var f := FileAccess.open(dir_path.path_join(tmp), FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Cannot write save (%s)" % error_string(FileAccess.get_open_error())}
	f.store_string(text)
	f.flush()
	f = null  # close
	# Verify the temp file before replacing anything.
	var check := _read_json(dir_path.path_join(tmp))
	if not check.ok:
		dir.remove(tmp)
		return {"ok": false, "error": "Save verification failed"}
	if dir.file_exists(file_name):
		if dir.file_exists(file_name + ".bak"):
			dir.remove(file_name + ".bak")
		dir.rename(file_name, file_name + ".bak")
	var err := dir.rename(tmp, file_name)
	if err != OK:
		return {"ok": false, "error": "Could not finalise save (%s)" % error_string(err)}
	return {"ok": true, "error": ""}


## {"ok", "data", "source": "main"|"backup"|"", "error"}
static func read_save(path: String = DEFAULT_PATH, validator: Callable = Callable()) -> Dictionary:
	var errors: Array = []
	for candidate in [[path, "main"], [path + ".bak", "backup"]]:
		if not FileAccess.file_exists(candidate[0]):
			continue
		var r := _read_json(candidate[0])
		if not r.ok:
			errors.append("%s: %s" % [candidate[1], r.error])
			continue
		if validator.is_valid():
			var verr: String = validator.call(r.data)
			if verr != "":
				errors.append("%s: %s" % [candidate[1], verr])
				continue
		return {"ok": true, "data": r.data, "source": candidate[1], "error": "; ".join(errors)}
	return {"ok": false, "data": {}, "source": "", "error": "; ".join(errors) if errors.size() > 0 else "No save file"}


static func exists(path: String = DEFAULT_PATH) -> bool:
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")


static func delete(path: String = DEFAULT_PATH) -> void:
	for p in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


static func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "unreadable"}
	var text := f.get_as_text()
	if text.strip_edges() == "":
		return {"ok": false, "error": "empty file"}
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"ok": false, "error": "corrupt JSON at line %d" % json.get_error_line()}
	if typeof(json.data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "unexpected data"}
	return {"ok": true, "data": json.data}
