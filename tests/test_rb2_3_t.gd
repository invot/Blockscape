extends "res://tests/TestCase.gd"
## Road map contours and cursor share the same bed, including saddle diagonals.

const Map := preload("res://systems/terrain/RoadPlanMap.gd")


func _terrain(meshes := false) -> TerrainCanvas:
	var config := TerrainConfig.new()
	config.resolution = 41
	config.mesh_grid = 20
	config.chunk_count = 2
	var terrain := TerrainCanvas.new()
	terrain.configure(config, meshes)
	return terrain


func test_ramp_and_shore() -> void:
	var terrain := _terrain()
	check_eq(terrain.plan_sample(Vector2.ZERO, 0).grade_percent, 0.0, "level plane")
	check_true(Map.crossings(terrain, Vector2.ZERO, Vector2.ONE * 200, 5.0).is_empty(), "flat has no isolines")
	var values := PackedFloat32Array()
	for row in 41:
		for col in 41:
			values.append(float(col - 20))
	terrain.set_height_region(Rect2i(0, 0, 41, 41), values)
	for x: float in [-20.0, 0.0, 20.0, 200.0]:
		var sample := terrain.plan_sample(Vector2(x, 0), 1)
		check_almost(sample.height_m - sample.water_level_m, x * 0.1, 0.0001, "shore crosses x=0")
		check_almost(sample.grade_percent, 10.0, 0.001, "10 percent even at edge")
	var crossings := Map.crossings(terrain, Vector2.ZERO, Vector2.ONE * 180, 5.0)
	check_false(crossings.is_empty(), "major contour is labelled")
	for anchor in crossings:
		check_almost(anchor.x, 50.0, 0.001, "5m line crosses ramp at 50m")
		check_eq(anchor.y, 5.0, "actual labelled height")
	check_lt(Map.minor_interval(50), Map.minor_interval(300), "zoom changes density")
	terrain.free()


func test_diagonal_and_revisions() -> void:
	var terrain := _terrain()
	var service := preload("res://systems/terrain/TerrainService.gd").new()
	service.register_canvas(terrain)
	terrain.set_height_at(20, 0, 4)
	terrain.set_height_at(0, 20, 2)
	var p := Vector2(15, 5)
	var row := service.road_plan_sample(p)
	check_almost(row.height_m, 2.0, 0.0001, "saddle right")
	check_almost(row.grade_percent, sqrt(2.0) * 20, 0.001, "right face gradient")
	var left := service.road_plan_sample(Vector2(5, 15))
	check_almost(left.grade_percent, sqrt(2.0) * 10, 0.001, "left face gradient")
	check_almost(service.road_plan_sample(Vector2(10, 10)).height_m, 0, 0.0001, "diagonal valley")
	terrain.set_plan_material(ShaderMaterial.new())
	var hit := service.raycast_ground(Vector3(15, 70, 5), Vector3.DOWN)
	check_almost(hit.position.y, row.height_m, 0.0001, "plan ray uses visible triangle")
	terrain.paint_changed(Rect2i(20, 20, 2, 2))
	var painted := service.road_plan_sample(p)
	check_ne(row.cover_revision, painted.cover_revision, "paint invalidates readout")
	check_eq(row.revision, painted.revision, "paint preserves height revision")
	check_eq(row.label, painted.label, "paint preserves readout")
	painted.label = "mutated"
	check_eq(service.road_plan_sample(p).label, row.label, "cache isolated")
	terrain.set_height_at(20, 0, 6)
	var edited := service.road_plan_sample(p)
	check_ne(edited.revision, row.revision, "terrain invalidates")
	check_eq(edited.cover_revision, painted.cover_revision, "terrain leaves paint")
	check_almost(edited.height_m, 3.0, 0.0001, "updated height")
	check_true(service.road_plan_sample(Vector2(201, 0)).is_empty(), "outside")
	service.unregister_canvas(terrain)
	check_true(service.road_plan_sample(p).is_empty(), "no canvas")
	service.free()
	terrain.free()


func test_plan_material_round_trip() -> void:
	var terrain := _terrain(true)
	var plants := Node3D.new()
	var water := Node3D.new()
	water.hide()
	var map := Map.new()
	map.setup(terrain, plants, water)
	var chunk := terrain.get_chunk_node(0, 0)
	var original := chunk.material_override
	map.set_mode(true, false)
	check_eq(chunk.material_override, map.surface, "same mesh carries depth-tested contours")
	check_false(plants.visible, "plants hidden")
	map.set_mode(true, true)
	check_true(map.surface.get_shader_parameter("grade_enabled"), "grade independent")
	map.set_mode(false, true)
	check_eq(chunk.material_override, original, "inspect returns original surface")
	check_true(plants.visible, "plants restored")
	check_false(water.visible, "previously hidden layer stays hidden")
	terrain.set_height_at(-100, -100, 6)
	terrain.flush_all()
	map.set_mode(true, true)
	check_eq(chunk.material_override, map.surface, "rebuilt terrain in map")
	check_almost(terrain.plan_sample(Vector2(-100, -100), 1).height_m, 6, 0.001, "fresh sample after inspect")
	map.free()
	water.free()
	plants.free()
	terrain.free()
