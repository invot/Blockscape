extends "res://tests/TestCase.gd"


func test_sandbox_scales_and_terrain() -> void:
	var original := GridManager.district_settings()
	for factor in range(1, 5):
		var settings := {"scale": factor, "border": "water", "biome": "prairie", "lot": Vector2(26, 36)}
		GridManager.configure_district(settings)
		var edge := Vector2.ONE * factor * 200
		check_eq(GridManager.get_bounds(), Rect2(-edge, edge * 2), "district centered")
		check_true(GridManager.is_in_bounds(edge), "inclusive outer corner")
		check_eq(GridManager.clamp_to_bounds(edge * 2), edge, "camera and tools share bounds")
		var config := TerrainConfig.new()
		config.district_size = GridManager.district_size
		config.resolution = 17
		var canvas := TerrainCanvas.new()
		canvas.configure(config, false)
		check_eq(canvas.world_to_pixel(edge.x, edge.y), Vector2(16,16), "far corner maps to last pixel")
		check_eq(canvas.pixel_to_world(0,0), -edge, "near corner maps to first pixel")
		check_eq(canvas.save_state()["district"], settings, "terrain persists setup choices")
		canvas.free()
	GridManager.configure_district({})
	check_eq(GridManager.get_bounds(), GridManager.DISTRICT_BOUNDS, "legacy district")
	check_eq(GridManager.lot_size, Vector2.ZERO, "legacy lot tools")
	GridManager.configure_district({"gardens": false})
	check_false(GridManager.district_settings()["gardens"], "manual planting preference saved")
	GridManager.configure_district(original)


func test_manual_planting_uses_shared_garden_geometry() -> void:
	var ids := {}
	for row in FlyoutContent.terrain_tree({}):
		if row["id"] == &"plants":
			for tile in row["items"]:
				ids[tile["action"]] = true
	for id in [&"tree", &"oak", &"fir", &"blossom", &"copper", &"hedge", &"rose", &"daisy"]:
		check_true(ids.has(StringName("prop_pick:" + String(id))), "plant available " + String(id))
		var mesh := PropMeshBuilder.build(id)
		check_eq(mesh.get_surface_count(), 1, "one batched surface")
		check_true(mesh.get_aabb().size.y > 0.4, "plant has volume")
		check_true(PropMeshBuilder.build(id) == mesh, "shared geometry")


func test_gardens_follow_parcels() -> void:
	var previous := GridManager.district_settings()
	GridManager.configure_district({})
	var manager := ParcelManager.new()
	var parcel := ZoneParcel.new()
	parcel.id = &"garden_probe"
	var outline := PackedVector2Array([Vector2(80, 80), Vector2(98, 80), Vector2(98, 108), Vector2(80, 108)])
	check_true(parcel.assign_polygon(outline), "garden site")
	check_true(manager.add_parcel(parcel), "register site")
	var gardens := preload("res://systems/zoning/LotGardens.gd").new()
	gardens.manager = manager
	gardens._process(0.0)
	check_true(_live_batches(gardens) > 0, "batches published")
	var placements := _garden_transforms(gardens, parcel)
	check_true(placements.size() > 10, "fences and plantings on the lot")
	for pose in placements:
		check_true(Geometry2D.is_point_in_polygon(Vector2(pose.origin.x, pose.origin.z), outline), "planting inside lot")
	check_true(manager.remove_parcel(parcel.id), "delete lot")
	gardens._process(0.0)
	check_true(_live_batches(gardens) == 0, "lot removal clears gardens")
	manager.add_parcel(parcel)
	gardens._process(0.0)
	check_eq(_garden_transforms(gardens, parcel), placements, "same parcel restores same planting")
	GridManager.configure_district({"gardens": false})
	gardens._process(0.0)
	check_true(_live_batches(gardens) == 0, "manual planting mode")
	gardens.free()
	manager.free()
	GridManager.configure_district(previous)


## The headless renderer has no GPU instance buffer. Inspect the world
## transforms that were submitted to MultiMesh, before the batch is cleared.
func _garden_transforms(gardens: Node, parcel: ZoneParcel) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	gardens._layout(parcel)
	for batch in gardens._batches.values():
		for pose in batch.transforms:
			result.append(pose)
	gardens._batches.clear()
	return result


func _live_batches(gardens: Node) -> int:
	var count := 0
	for child in gardens.get_children():
		if not child.is_queued_for_deletion():
			count += 1
	return count
