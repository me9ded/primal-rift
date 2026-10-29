extends "res://tests/test_case.gd"
## Opening a dinosaur's jaw as wide as src/visual/dino_rig.gd does must not
## stretch skin between the lips. The forge used to mesh the closed mouth
## slit (about one voxel high) with triangles joining the upper and lower
## jaw, which pulled into long sheets across the open mouth.

const DataDB = preload("res://src/core/data_db.gd")
const DinoBuilder = preload("res://src/visual/dino_builder.gd")
const WIDE_OPEN := 0.72  # dino_rig: jaw angle at jaw_open = 1


## Triangles of the skin surface whose longest edge grows by more than
## 2.5 times (and to over 5 cm) when the jaw opens.
func _stretched(path: String) -> Array:
	var inst: Node = (load(path) as PackedScene).instantiate()
	var skel: Skeleton3D = inst.find_children("*", "Skeleton3D", true, false)[0]
	var mi: MeshInstance3D = inst.find_children("*", "MeshInstance3D", true, false)[0]
	var jaw := skel.find_bone("jaw")
	var bad := 0
	var tris := 0
	if jaw >= 0:
		skel.set_bone_pose_rotation(jaw, Quaternion.from_euler(Vector3(-WIDE_OPEN, 0, 0)))
		var skin: Skin = mi.skin
		var xf: Array[Transform3D] = []
		var rest_xf: Array[Transform3D] = []
		for b in skin.get_bind_count():
			var bone := skin.get_bind_bone(b)
			if bone < 0:
				bone = skel.find_bone(skin.get_bind_name(b))
			xf.append(skel.get_bone_global_pose(bone) * skin.get_bind_pose(b))
			rest_xf.append(skel.get_bone_global_rest(bone) * skin.get_bind_pose(b))
		for s in mi.mesh.get_surface_count():
			if DinoBuilder._surface_name(mi.mesh, s) != "skin":
				continue
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			var per := bones.size() / v.size()
			var rest := PackedVector3Array()
			var open := PackedVector3Array()
			rest.resize(v.size())
			open.resize(v.size())
			for i in v.size():
				var p := Vector3.ZERO
				var q := Vector3.ZERO
				for k in per:
					var w := weights[i * per + k]
					if w > 0.0:
						p += w * (rest_xf[bones[i * per + k]] * v[i])
						q += w * (xf[bones[i * per + k]] * v[i])
				rest[i] = p
				open[i] = q
			for t in range(0, idx.size(), 3):
				var l0 := 0.0
				var l1 := 0.0
				for e in 3:
					var a := idx[t + e]
					var b := idx[t + (e + 1) % 3]
					l0 = maxf(l0, rest[a].distance_to(rest[b]))
					l1 = maxf(l1, open[a].distance_to(open[b]))
				tris += 1
				if l1 > 2.5 * maxf(l0, 0.01) and l1 > 0.05:
					bad += 1
	inst.free()
	return [jaw >= 0, bad, tris]


func test_open_jaw_does_not_stretch_skin() -> void:
	for sp in DataDB.species_ids():
		var paths := [DinoBuilder.MODEL_DIR + sp + ".glb"]
		if DinoBuilder.has_hd(sp):
			paths.append(DinoBuilder.HD_DIR + sp + ".glb")
		for path in paths:
			var r := _stretched(path)
			assert_true(r[0], "%s has a jaw bone" % path)
			assert_true(r[2] > 0, "%s has skin triangles" % path)
			assert_eq(r[1], 0, "%s: triangles stretched by an open jaw" % path)
