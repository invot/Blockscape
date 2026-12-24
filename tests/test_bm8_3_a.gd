extends "res://tests/TestCase.gd"
## BM8.3: every climber piece builds, stays in its frame and budget, stems hold
## still and foliage is anchored; materials, seasons, colours and lattice finishes.

const Climbers := preload("res://assets/build-mode/climbers/climber_library.gd")
const Lattice := preload("res://assets/build-mode/climbers/lattice_finishes.gd")
## Most triangles per instance at each level.
const BUDGET := {&"stem": [40, 12], &"leaf": [170, 48], &"flower": [170, 69], &"hang": [300, 90]}


func _each(use: Callable) -> void:
	for id in Climbers.ids():
		for part in Climbers.PARTS:
			for stage in Climbers.stages(id, part):
				for variant in Climbers.variants(id, part):
					for level in Climbers.LEVELS:
						use.call(id, part, stage, variant, level, Climbers.mesh(id, part, stage, variant, level))


func _triangles(mesh: ArrayMesh) -> int:
	return mesh.surface_get_array_index_len(0) / 3


func test_catalogue() -> void:
	check_eq(Climbers.ids(), [&"ivy", &"clematis", &"rose", &"wisteria", &"honeysuckle", &"grape"] as Array[StringName], "six species")
	for id in Climbers.ids():
		var info := Climbers.info(id)
		check_true(info.habit in [&"cling", &"twine", &"tie", &"tendril"] and info.max_height_m > 1.0, "%s has metadata" % id)
		check_true(Climbers.mesh(id, &"leaf") != null and Climbers.mesh(id, &"stem") != null and Climbers.mesh(id, &"hang") != null, "%s has its parts" % id)
		for season: StringName in info.bloom_seasons:
			check_true(season in Climbers.SEASONS, "%s blooms in a real season" % id)
		check_eq(Climbers.colours(id).is_empty(), id == &"ivy", "%s colour choices" % id)
	check_eq(Climbers.variants(&"ivy", &"flower"), 0, "ivy has no flowers")
	check_true(Climbers.mesh(&"ivy", &"flower") == null and Climbers.mesh(&"nothing", &"leaf") == null, "missing pieces are null")
	check_true(Climbers.info(&"nothing").is_empty() and Climbers.material(&"nothing") == null, "unknown species is refused")
	check_true(Climbers.mesh(&"rose", &"leaf", 9, 9, 9) == Climbers.mesh(&"rose", &"leaf", 2, 1, 1), "indices are clamped")


func test_seasons_and_stages() -> void:
	check_false(Climbers.shows(&"wisteria", &"leaf", &"winter"), "a bare winter vine")
	check_true(Climbers.shows(&"ivy", &"leaf", &"winter") and Climbers.shows(&"wisteria", &"stem", &"winter"), "evergreens and stems stay")
	check_true(Climbers.shows(&"wisteria", &"hang", &"spring") and not Climbers.shows(&"wisteria", &"hang", &"autumn"), "racemes follow bloom")
	check_true(Climbers.shows(&"rose", &"flower", &"summer") and not Climbers.shows(&"rose", &"flower", &"winter"), "roses bloom in season")
	check_eq([Climbers.stage_of(&"leaf", 0.0), Climbers.stage_of(&"leaf", 0.5), Climbers.stage_of(&"leaf", 1.0)], [0, 1, 2], "leaf stages")
	check_eq([Climbers.stage_of(&"flower", 0.2), Climbers.stage_of(&"flower", 0.9)], [0, 1], "bud then bloom")


func test_meshes() -> void:
	_each(func(id: StringName, part: StringName, stage: int, variant: int, level: int, mesh: ArrayMesh) -> void:
		var what := "%s %s %d/%d lod %d" % [id, part, stage, variant, level]
		check_true(mesh != null and mesh.get_surface_count() == 1, what + " is one surface")
		if mesh == null:
			return
		check_true(mesh == Climbers.mesh(id, part, stage, variant, level), what + " is shared")
		check_true(_triangles(mesh) > 0 and _triangles(mesh) <= int(BUDGET[part][level]), "%s fits its budget (%d)" % [what, _triangles(mesh)])
		var box := mesh.get_aabb()
		check_true(mesh.custom_aabb.encloses(box), what + " leaves room for the wind")
		var arrays := mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var data: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
		var lean := 0.0
		var moving := 0.0
		var rooted := 0.0
		var back := 0
		for i in points.size():
			lean = maxf(lean, data.decode_half(i * 8))
			var move := data.decode_half(i * 8 + 2) + data.decode_half(i * 8 + 4)
			moving = maxf(moving, move)
			if points[i].length() < 0.001:
				rooted = maxf(rooted, move)
			if normals[i].z < 0.0:
				back += 1
		check_eq(lean, 0.0, what + " never leans off its support")
		check_eq(rooted, 0.0, what + " is anchored at its origin")
		if part == &"stem":
			check_eq(moving, 0.0, what + " holds still")
			check_true(absf(box.position.y) < 0.01 and absf(box.end.y - 1.0) < 0.01, what + " is one metre from its end")
			return
		check_true(moving > 0.0, what + " moves in the wind")
		check_true(box.position.z >= -0.021, what + " stays out of the support")
		if part == &"leaf":
			check_true(back == 0, what + " faces outward")
		if part == &"hang":
			check_true(box.position.y < -0.15 and box.end.y < 0.08, what + " hangs below its origin")
	)


func test_growth_and_levels() -> void:
	for id in Climbers.ids():
		for variant in 2:
			var young := Climbers.mesh(id, &"leaf", 0, variant)
			var grown := Climbers.mesh(id, &"leaf", 2, variant)
			check_true(_triangles(young) < _triangles(grown) and young.get_aabb().size.x < grown.get_aabb().size.x, "%s grows" % id)
			var far := Climbers.mesh(id, &"leaf", 2, variant, 1)
			check_true(_triangles(far) * 3 < _triangles(grown), "%s far level is much lighter" % id)
			check_true(far.get_aabb().size.x > grown.get_aabb().size.x * 0.7, "%s far level keeps its outline" % id)


func test_materials() -> void:
	var first := Climbers.material(&"rose")
	check_true(first == Climbers.material(&"rose", &"summer", &"crimson"), "the first colour is the default, shared")
	check_true(first != Climbers.material(&"rose", &"summer", &"white"), "a colour has its own material")
	check_true(Climbers.material(&"rose", &"nonsense", &"nonsense") == first, "unknown choices fall back")
	var autumn := Climbers.material(&"grape", &"autumn")
	check_true(float(autumn.get_shader_parameter(&"season_mix")) > 0.5, "autumn turns the vine")


func test_lattice_finishes() -> void:
	check_eq(Lattice.ids().size(), 10, "ten finishes")
	for family in Lattice.FAMILIES:
		check_true(Lattice.ids(family).size() >= 3, "%s offers choices" % family)
	for id in Lattice.ids():
		var made := Lattice.material(id) as StandardMaterial3D
		check_true(made != null and Lattice.is_key(id) and not Lattice.label(id).is_empty(), "%s has a material" % id)
		if Lattice.family(id) == &"timber":
			check_true(made.albedo_texture != null and made.albedo_texture.get_image().has_mipmaps(), "%s grain has mipmaps" % id)
	var tinted := Lattice.key(&"cl_paint_white", Color("336699"))
	check_eq(Lattice.swatch(tinted), Color("336699"), "a tint is kept")
	check_true(Lattice.material(&"cl_unknown") != null, "never null")
	check_eq(Lattice.materials_for([&"cl_metal_zinc", &"bx_brick"]).keys(), [&"cl_metal_zinc"], "other ids are skipped")
