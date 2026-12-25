extends "res://tests/TestCase.gd"
## Exercise real drape and gravel providers over a scratch terrain.
const Fixture := preload("res://tests/acceptance/road_building/rb1/fixtures.gd")


func test_supported_streets() -> void:
	var ids := Ids.snapshot()
	var old := TerrainService.get_canvas()
	var previous := RoadService.get_network()
	var service := ServiceLocator.get_service(&"path_surfaces")
	ServiceLocator.unregister(&"path_surfaces")
	var canvas := TerrainCanvas.new()
	canvas.configure(null, false)
	TerrainService.register_canvas(canvas)
	var network := RoadNetwork.new()
	network.set_emissions_enabled(false)
	network.apply_state(Fixture.rows())
	RoadService.set_network(network)
	var ribbons := PathRibbons.new()
	ribbons.setup(network)
	ServiceLocator.register(&"path_surfaces", ribbons)
	canvas.relief.follow()
	var raw := canvas.get_height_bytes()
	check_almost(canvas.get_drawn_height_at(-34, 7.8), 0.074, 0.004, "flat driveway bed")
	check_almost(canvas.get_drawn_height_at(-34, 12), 0, 0.001, "shoulder ends")
	check_almost(canvas.get_drawn_height_at(34, -50), 0, 0.001, "open bridge")
	check_almost(canvas.get_drawn_height_at(-18, 7.8), 0.24, 0.02, "gravel meets sidewalk")
	check_almost(canvas.get_drawn_height_at(-18, 16), 0.012, 0.001, "gravel on grade")
	check_eq(raw, canvas.get_height_bytes(), "bed does not grade land")
	var rect := Rect2i(Vector2i(canvas.world_to_pixel(-34, 0)) - Vector2i(12, 16), Vector2i(25, 33))
	var before := canvas.get_region_bytes(rect)
	var saved := canvas.save_state()
	var under := canvas.cover.get_region(rect).get_data()
	canvas.cover.fill_rect(rect, Color.RED)
	canvas.paint_changed(rect)
	check_eq(canvas.get_height_bytes(), raw, "paint preserves field")
	canvas.restore_cover(rect, under)
	check_eq(canvas.cover.get_data(), saved.landscape_cover, "paint restored")
	for shape: String in ["bank", "convex", "concave", "water"]:
		var heights := PackedFloat32Array()
		for y in rect.size.y:
			var z := canvas.pixel_to_world(0, rect.position.y + y).y
			var h := 2.0 + 0.08 * z
			if shape == "convex":
				h = 2.0 - 0.01 * z * z
			elif shape == "concave":
				h = 2.0 + 0.01 * z * z
			elif shape == "water":
				h = -1.0
			for x in rect.size.x:
				heights.append(h)
		var cmd := TerrainCommand.new(canvas, rect, before, heights.to_byte_array(), 0)
		check_true(cmd.execute(), "terraform " + shape)
		ribbons.ground_changed(canvas.get_pixel_world_rect(rect))
		var top := canvas.get_surface_height_at(-34, 0)
		for z: float in [-7.8, -3.0, 0.0, 4.0, 7.8]:
			var drawn := canvas.get_drawn_height_at(-34, z)
			if shape == "water":
				check_almost(drawn, -1.0, 0.001, "submerged")
			else:
				check_true(is_finite(top) and top > 2.0, "real grade")
				# From BM11.8 on earth is raised only to a street that stands low; beside a high one
				# the ground keeps its grade and the kerb wall goes down to it, as in the earlier look.
				var grade := canvas.get_height_at(-34, z)
				if top - 0.016 - grade < 0.25:
					check_almost(top - drawn, 0.016, 0.02, "%s at %.2f" % [shape, z])
				else:
					check_true(drawn <= top - 0.012 and drawn >= grade - 0.03, "%s at %.2f: %.3f between %.3f and %.3f" % [shape, z, drawn, grade, top])
		check_eq(canvas.get_region_bytes(rect), heights.to_byte_array(), "no phantom grading")
		check_true(cmd.undo(), "undo " + shape)
		ribbons.ground_changed(canvas.get_pixel_world_rect(rect))
		check_eq(canvas.get_height_bytes(), raw, "exact grade restored")
		check_almost(canvas.get_drawn_height_at(-34, 7.8), 0.074, 0.004, "bed restored")
	check_eq(canvas.load_state(saved), OK, "reload")
	check_eq(canvas.get_height_bytes(), raw, "reload raw grade")
	check_almost(canvas.get_drawn_height_at(-34, 7.8), 0.074, 0.004, "reload bed")
	var chunk := canvas.get_chunk_node(3, 4)
	var vertices: PackedVector3Array = chunk.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var found := false
	for local in vertices:
		var p := local + chunk.position
		if absf(p.x + 34.375) < 0.001 and absf(p.z - 7.8125) < 0.001 and p.y > 0.0:
			check_almost(p.y, canvas.get_drawn_height_at(p.x, p.z), 0.0001, "visible mesh matches sampling")
			found = true
	check_true(found, "raised roadside lattice vertex")
	check_almost(canvas.get_drawn_height_at(30, 30), 0.074, 0.004, "legacy path bed")
	network.clear()
	ribbons.refresh()
	canvas.relief.follow()
	check_almost(canvas.get_drawn_height_at(-34, 7.8), 0.0, 0.0001, "street cleared")
	check_almost(canvas.get_drawn_height_at(-18, 16), 0.0, 0.0001, "gravel cleared")
	ribbons.close()
	ServiceLocator.unregister(&"path_surfaces", ribbons)
	if service:
		ServiceLocator.register(&"path_surfaces", service)
	RoadService.set_network(previous)
	TerrainService.unregister_canvas(canvas)
	if old:
		TerrainService.register_canvas(old)
	canvas.free()
	network.free()
	Ids.restore(ids)
