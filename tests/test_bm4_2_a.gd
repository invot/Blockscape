extends "res://tests/TestCase.gd"
## BM4.2: every plant mesh loads, stands on its root, fits its budget and carries
## wind weights that hold the root still and move limbs and leaves.

const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")
## Most triangles allowed at each level, by group.
const BUDGET := {&"lawn": [170, 70], &"meadow": [850, 290], &"garden": [290, 80], &"shrub": [1010, 320], &"tree": [2650, 600, 200]}
const REQUESTED: Array[StringName] = [&"lawn", &"tuft", &"meadow", &"clover", &"lawn_daisy", &"wildflower",
	&"fern", &"weed", &"ornamental", &"shrub", &"oak", &"fir", &"apple"]


func _each(use: Callable) -> void:
	for id in Plants.ids():
		for variant in Plants.variants(id):
			for lod in Plants.lods(id):
				use.call(id, variant, lod, Plants.mesh(id, variant, lod))


func _triangles(mesh: ArrayMesh) -> int:
	var total := 0
	for s in mesh.get_surface_count():
		total += mesh.surface_get_array_index_len(s) / 3
	return total


## Position and weights of every vertex: [Vector3, stem, branch, leaf, phase].
func _weights(mesh: ArrayMesh, surface := -1) -> Array:
	var rows := []
	for s in mesh.get_surface_count():
		if surface >= 0 and s != surface:
			continue
		var arrays := mesh.surface_get_arrays(s)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var data: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
		for i in points.size():
			rows.append([points[i], data.decode_half(i * 8), data.decode_half(i * 8 + 2), data.decode_half(i * 8 + 4), data.decode_half(i * 8 + 6)])
	return rows


func test_catalogue() -> void:
	for id in REQUESTED:
		check_true(Plants.has(id), "%s is in the library" % id)
	check_true(Plants.ids().size() == 23, "23 species")
	check_true(Plants.mesh(&"nothing") == null and Plants.info(&"nothing").is_empty(), "an unknown plant is refused quietly")
	check_true(Plants.mesh(&"oak", 9, 9) == Plants.mesh(&"oak", 0, 2), "variant and level are clamped")
	for id in Plants.ids():
		var info := Plants.info(id)
		check_true(info.group in Plants.GROUPS and int(info.shadow) < int(info.lods), "%s has a group and a shadow level" % id)
		var ends: Array = info.ends
		for i in range(1, ends.size()):
			check_true(ends[i] > ends[i - 1], "%s levels follow each other" % id)


func test_meshes_origin_bounds_and_budget() -> void:
	_each(func(id: StringName, variant: int, lod: int, mesh: ArrayMesh) -> void:
		var what := "%s %d lod %d" % [id, variant, lod]
		check_true(mesh != null and mesh == Plants.mesh(id, variant, lod), what + " loads once")
		if mesh == null:
			return
		var box := mesh.get_aabb()
		check_true(box.position.y <= 0.005 and box.position.y > -0.3, what + " stands on its root")
		check_true(box.end.y > 0.03 and box.end.y < 11.0, what + " has a plausible height")
		check_true(absf(box.get_center().x) < 0.8 and absf(box.get_center().z) < 0.8, what + " is centred")
		check_true(mesh.custom_aabb.encloses(box), what + " leaves room for the wind")
		check_true(_triangles(mesh) <= int(BUDGET[Plants.info(id).group][lod]), what + " fits its budget")
		if Plants.info(id).group == &"lawn":
			check_true(mesh.get_surface_count() == 1, what + " is one surface")
		for s in mesh.get_surface_count():
			var material := mesh.surface_get_material(s) as ShaderMaterial
			check_true(material != null and material.resource_path.begins_with(Plants.DIR + "materials/"), what + " shares a material")
	)


func test_levels_get_lighter_and_keep_their_outline() -> void:
	for id in Plants.ids():
		for variant in Plants.variants(id):
			var near := Plants.mesh(id, variant, 0)
			for lod in range(1, Plants.lods(id)):
				var mesh := Plants.mesh(id, variant, lod)
				check_true(_triangles(mesh) <= _triangles(Plants.mesh(id, variant, lod - 1)), "%s lod %d is no heavier" % [id, lod])
				var ratio := mesh.get_aabb().size.y / near.get_aabb().size.y
				check_true(ratio > 0.6 and ratio < 1.25, "%s %d lod %d keeps its height (%.2f)" % [id, variant, lod, ratio])


func test_roots_stay_and_tips_move() -> void:
	_each(func(id: StringName, variant: int, lod: int, mesh: ArrayMesh) -> void:
		var what := "%s %d lod %d" % [id, variant, lod]
		var root_moves := 0.0
		var stem := 0.0
		var bad := 0
		for row: Array in _weights(mesh):
			var total: float = row[1] + row[2] + row[3]
			if row[0].y <= 0.0:
				root_moves = maxf(root_moves, total)
			stem = maxf(stem, row[1])
			if row[1] < 0.0 or row[2] < 0.0 or row[3] < 0.0 or row[4] < 0.0 or row[4] > 1.0 or total > 0.7:
				bad += 1
		check_true(root_moves < 0.0001, what + " keeps its root still")
		check_true(stem > 0.005, what + " leans")
		check_true(bad == 0, what + " has weights in range")
	)


## Trees: a still trunk foot, slow limbs, quick leaves, and leaves that stay on their limb.
func test_tree_weights() -> void:
	for id in Plants.ids(&"tree"):
		var mesh := Plants.mesh(id)
		var wood := 0.0
		var limbs := 0.0
		var flutter := 0.0
		var restless := 0
		for s in mesh.get_surface_count():
			var kind := (mesh.surface_get_material(s) as ShaderMaterial).resource_name
			for row: Array in _weights(mesh, s):
				if kind == "bark":
					wood = maxf(wood, row[3])
				if kind.begins_with("leaf"):
					limbs = maxf(limbs, row[2])
					flutter = maxf(flutter, row[3])
				if row[0].y < 0.8 and (row[1] > 0.03 or row[2] > 0.001):
					restless += 1
		check_true(restless == 0, "%s foot of the trunk stands" % id)
		check_true(wood == 0.0, "%s wood does not flutter" % id)
		check_true(limbs > 0.02 and flutter > 0.02, "%s limbs sway and leaves flutter" % id)
	check_true(EnvironmentService.FLUTTER_RATE > 4.0 * EnvironmentService.SWAY_RATE, "leaves are much faster than limbs")
	var bark: ShaderMaterial = load(Plants.DIR + "materials/bark.tres")
	for other: String in ["leaf_broad", "leaf_pine", "crown"]:
		var material: ShaderMaterial = load(Plants.DIR + "materials/%s.tres" % other)
		check_true(material.get_shader_parameter(&"wind_beat") == bark.get_shader_parameter(&"wind_beat"), other + " moves with the trunk")
	var plant: ShaderMaterial = load(Plants.DIR + "materials/plant.tres")
	check_true(plant.get_shader_parameter(&"wind_beat") > bark.get_shader_parameter(&"wind_beat"), "grass answers faster than trees")


func test_shared_wind_reaches_the_materials() -> void:
	var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
	check_true(environment != null, "the environment service exists")
	if environment == null:
		return
	var material := Plants.mesh(&"meadow").surface_get_material(0) as ShaderMaterial
	var before: Variant = material.get_shader_parameter(&"wind_phase")
	environment.advance(0.1)
	check_true(before != null and before != material.get_shader_parameter(&"wind_phase"), "a bound plant follows the shared wind")


func test_district_names_use_the_library() -> void:
	for species: String in NatureMesh.TINTS:
		check_true(NatureMesh.mesh(species) == Plants.mesh(StringName(species)), species + " is the library's mesh")
		check_false(NatureMesh.SCALE.has(species), species + " is already in metres")


func test_variation_mask_tiles() -> void:
	var mask := (load(Plants.MASK) as Texture2D).get_image()
	check_true(mask.get_size() == Vector2i(256, 256) and mask.has_mipmaps(), "mask size and mipmaps")
	var seam := 0.0
	var inside := 0.0
	for i in 256:
		seam = maxf(seam, absf(mask.get_pixel(0, i).r - mask.get_pixel(255, i).r))
		inside = maxf(inside, absf(mask.get_pixel(100, i).r - mask.get_pixel(110, i).r))
	check_true(seam < 0.05 and inside > 0.0, "the mask has no seam (%.3f)" % seam)


## Runs the fade to its end and returns where it stopped.
func _settled(overlay: ZoneOverlayMesh) -> float:
	if overlay._fade_tween != null and overlay._fade_tween.is_valid():
		overlay._fade_tween.custom_step(1.0)
	return float(overlay._fill_material.get(ZoneOverlayMesh.NEAR_FADE))


func test_lot_tools_hold_the_zone_fill() -> void:
	ToolService.deactivate()
	var had := ServiceLocator.get_service(&"environment") as EnvironmentService
	if had != null:
		ServiceLocator.unregister(&"environment", had)
	var overlay := ZoneOverlayMesh.new()
	get_tree_root().add_child(overlay)
	check_almost(_settled(overlay), 1.0, 0.001, "resting lots fade close up")
	var lot_tools: Array[ToolBase] = [ParcelTool.new(), CommunityTool.new(), CommunityPlannerTool.new()]
	var other := ToolBase.new()
	other.tool_id = &"bm4_2_other"
	for tool in lot_tools:
		ToolService.activate_tool(tool)
		check_almost(float(overlay._fill_material.get(ZoneOverlayMesh.NEAR_FADE)), 1.0, 0.001, "the change eases, it does not jump")
		overlay._fade_tween.custom_step(ZoneOverlayMesh.NEAR_FADE_SECONDS * 0.5)
		check_almost(float(overlay._fill_material.get(ZoneOverlayMesh.NEAR_FADE)), 0.5, 0.01, "half way after 0.1 s")
		check_almost(_settled(overlay), 0.0, 0.001, "%s shows every lot" % tool.tool_id)
		ToolService.cancel()
		check_almost(_settled(overlay), 0.0, 0.001, "cancelling a stroke keeps the tool, and the lots")
		ToolService.activate_tool(other)
		check_almost(_settled(overlay), 1.0, 0.001, "another tool lets them fade")
	ToolService.activate_tool(lot_tools[0])
	_settled(overlay)
	ToolService.activate_tool(lot_tools[1])
	check_almost(_settled(overlay), 0.0, 0.001, "from one lot tool straight to another")

	overlay.set_overlay_active(false)
	overlay.set_overlay_active(true)
	check_almost(_settled(overlay), 0.0, 0.001, "turning the overlay off and on keeps it")
	overlay.set_overlay_active(false)
	ToolService.deactivate()
	overlay.set_overlay_active(true)
	check_almost(_settled(overlay), 1.0, 0.001, "a tool dropped while the overlay was off is noticed")

	ToolService.activate_tool(lot_tools[0])
	var late := ZoneOverlayMesh.new()
	get_tree_root().add_child(late)
	check_almost(float(late._fill_material.get(ZoneOverlayMesh.NEAR_FADE)), 0.0, 0.001, "an overlay mounted under an active tool starts right")
	late.free()

	var calm := EnvironmentService.new()
	calm.settings_path = "user://bm4_2_a_calm.cfg"
	calm.set_reduced_motion(true)
	ServiceLocator.register(&"environment", calm)
	ToolService.deactivate()
	check_almost(float(overlay._fill_material.get(ZoneOverlayMesh.NEAR_FADE)), 1.0, 0.001, "reduced motion changes at once")
	ServiceLocator.unregister(&"environment", calm)
	calm.free()
	DirAccess.remove_absolute("user://bm4_2_a_calm.cfg")
	if had != null:
		ServiceLocator.register(&"environment", had)
	overlay.free()
	for tool: Variant in lot_tools + [other]:
		if tool is Node:
			(tool as Node).free()
