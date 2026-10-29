extends "res://tests/test_case.gd"
## Blender HD remakes (assets/models/dinos_hd, made by
## tools/blender/remake_dino.py) must be drop-in replacements: the same
## skeleton as the forged model, so src/visual/dino_rig.gd animates them
## unchanged, plus UVs and both textures.

const DataDB = preload("res://src/core/data_db.gd")
const DinoBuilder = preload("res://src/visual/dino_builder.gd")
const Settings = preload("res://src/core/settings.gd")


func _skeleton(inst: Node) -> Skeleton3D:
	var found := inst.find_children("*", "Skeleton3D", true, false)
	return found[0] if found.size() > 0 else null


func _remade() -> Array:
	var out: Array = []
	for sp in DataDB.species_ids():
		if DinoBuilder.has_hd(sp):
			out.append(sp)
	return out


func test_hd_skeleton_matches_the_forged_one() -> void:
	var remade := _remade()
	assert_true(remade.size() >= 1, "at least one HD remake is checked in")
	for sp in remade:
		var orig: Node = (load(DinoBuilder.MODEL_DIR + sp + ".glb") as PackedScene).instantiate()
		var hd: Node = (load(DinoBuilder.HD_DIR + sp + ".glb") as PackedScene).instantiate()
		var a := _skeleton(orig)
		var b := _skeleton(hd)
		assert_true(a != null and b != null, "%s: both models have a skeleton" % sp)
		if a == null or b == null:
			orig.free()
			hd.free()
			continue
		assert_eq(b.get_bone_count(), a.get_bone_count(), "%s: bone count" % sp)
		for i in a.get_bone_count():
			assert_eq(b.get_bone_name(i), a.get_bone_name(i), "%s: bone %d name" % [sp, i])
			assert_eq(b.get_bone_parent(i), a.get_bone_parent(i), "%s: %s parent" % [sp, a.get_bone_name(i)])
			var ra := a.get_bone_rest(i)
			var rb := b.get_bone_rest(i)
			assert_true(ra.origin.is_equal_approx(rb.origin) and ra.basis.is_equal_approx(rb.basis),
				"%s: %s rest pose" % [sp, a.get_bone_name(i)])
		orig.free()
		hd.free()


func test_hd_model_is_textured_and_lighter() -> void:
	for sp in _remade():
		var inst: Node = (load(DinoBuilder.HD_DIR + sp + ".glb") as PackedScene).instantiate()
		var mi: MeshInstance3D = inst.find_children("*", "MeshInstance3D", true, false)[0]
		var mesh := mi.mesh
		var skin := -1
		for s in mesh.get_surface_count():
			if DinoBuilder._surface_name(mesh, s) != "eye":
				skin = s
		assert_true(skin >= 0, "%s: has a skin surface" % sp)
		var arrays := mesh.surface_get_arrays(skin)
		assert_true(arrays[Mesh.ARRAY_TEX_UV] != null and (arrays[Mesh.ARRAY_TEX_UV] as PackedVector2Array).size() > 0, "%s: skin has UVs" % sp)
		var orig: Node = (load(DinoBuilder.MODEL_DIR + sp + ".glb") as PackedScene).instantiate()
		var omesh: Mesh = (orig.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		var tris := 0
		var otris := 0
		for s in mesh.get_surface_count():
			tris += mesh.surface_get_array_index_len(s) / 3
		for s in omesh.get_surface_count():
			otris += omesh.surface_get_array_index_len(s) / 3
		assert_true(tris < otris, "%s: HD mesh is lighter (%d vs %d triangles)" % [sp, tris, otris])
		for t in ["_albedo.png", "_normal.png"]:
			assert_true(load(DinoBuilder.HD_DIR + sp + t) is Texture2D, "%s%s loads" % [sp, t])
		inst.free()
		orig.free()


## Godot imports a new PNG lossless and without mipmaps: four times the
## video memory, and the scale pattern shimmers at battle distance.
func test_hd_textures_import_compressed_with_mipmaps() -> void:
	for sp in _remade():
		for t in ["_albedo.png", "_normal.png"]:
			var cfg := ConfigFile.new()
			var path: String = DinoBuilder.HD_DIR + sp + t + ".import"
			assert_eq(cfg.load(path), OK, "%s loads" % path)
			assert_eq(int(cfg.get_value("params", "compress/mode", -1)), 2, "%s%s is VRAM-compressed" % [sp, t])
			assert_true(bool(cfg.get_value("params", "mipmaps/generate", false)), "%s%s has mipmaps" % [sp, t])
			assert_eq(int(cfg.get_value("params", "compress/normal_map", -1)), 1 if t == "_normal.png" else 0,
				"%s%s normal-map compression flag" % [sp, t])


func test_hd_is_the_default_setting() -> void:
	assert_true(Settings.DEFAULTS.hd_dinos, "HD remakes are on in fresh settings")
	assert_true(Settings.defaults().hd_dinos, "and on mobile defaults")
	if not ("--hd-dinos" in OS.get_cmdline_user_args() or "--forged-dinos" in OS.get_cmdline_user_args()):
		assert_true(DinoBuilder.hd_from_args(true), "the setting decides without an override argument")
		assert_false(DinoBuilder.hd_from_args(false), "and can turn them off")


func test_builder_uses_hd_only_when_asked() -> void:
	var sp: String = _remade()[0]
	var was: bool = DinoBuilder.use_hd
	DinoBuilder.use_hd = false
	var rig = DinoBuilder.build(sp)
	assert_false(rig.materials[0].get_shader_parameter("use_textures") == true, "forged when HD is off")
	rig.free()
	DinoBuilder.use_hd = true
	rig = DinoBuilder.build(sp)
	assert_true(rig.materials[0].get_shader_parameter("use_textures") == true, "HD model is textured")
	assert_true(rig.materials[0].get_shader_parameter("albedo_tex") is Texture2D)
	assert_true(rig.materials[0].get_shader_parameter("normal_tex") is Texture2D)
	rig.free()
	for other in DataDB.species_ids():
		if not DinoBuilder.has_hd(other):
			var plain = DinoBuilder.build(other)
			assert_false(plain.materials[0].get_shader_parameter("use_textures") == true,
				"%s has no remake, so it keeps the forged model" % other)
			plain.free()
			break
	DinoBuilder.use_hd = was
