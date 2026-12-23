extends "res://tests/TestCase.gd"
## Terrain brush, catalog, approach and crossing regressions.

func _button(pressed: bool) -> InputEventMouseButton:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = pressed
	return button


func _hit(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0, z)}


func test_nature_library() -> void:
	for species: String in NatureMesh.MODELS:
		var mesh := NatureMesh.mesh(species)
		check_true(mesh != null and mesh.get_surface_count() > 0, "imported " + species)
		check_true(mesh == NatureMesh.mesh(species), "shared mesh for " + species)
		var tinted := false
		for i in mesh.get_surface_count():
			var material := mesh.surface_get_material(i)
			if material is ShaderMaterial:
				tinted = true
				check_true(material.get_shader_parameter(&"leaves") != null, "leaf silhouette for " + species)
			else:
				check_true(material is StandardMaterial3D and material.albedo_texture != null, "surface texture for " + species)
		if NatureMesh.TINTS.has(species):
			check_true(tinted, "canopy shader on " + species)


func test_catalog_and_stamps() -> void:
	var actions := []
	for group in FlyoutContent.terrain_tree({}):
		for item in group.items:
			actions.append(str(item.get("action", "")))
	var canvas := TerrainCanvas.new()
	canvas.configure(null, false)
	var tool := TerrainTool.new()
	tool.set_canvas(canvas)
	var funds := EconomyManager.is_infinite_funds
	EconomyManager.is_infinite_funds = true
	CommandStack.clear()
	var original := canvas.get_height_bytes()
	var paint := canvas.cover.get_data()
	for label in TerrainBrush.MODE_LABELS.slice(TerrainBrush.Mode.CLIFF):
		check_true(actions.has("brush:" + label), label + " is in the catalog")
		tool.set_option(&"mode", label)
		check_true(tool.begin_stroke(Vector2.ZERO), label + " begins")
		if label == "Clearing":
			tool.cancel()
			continue
		var saved := canvas.cover.get_data()
		var heights := canvas.get_height_bytes()
		tool.tick_stroke(1.0 / 30.0)
		check_true(heights == canvas.get_height_bytes() and saved == canvas.cover.get_data(), "dwell is stable for " + label)
		check_true(tool.commit(), label + " applies")
		check_true(heights != original or saved != paint, label + " changes the district")
		check_true(CommandStack.undo(), label + " undoes")
		check_true(canvas.get_height_bytes() == original and canvas.cover.get_data() == paint, label + " restores both layers")
		check_true(CommandStack.redo(), label + " redoes")
		check_true(canvas.get_height_bytes() == heights and canvas.cover.get_data() == saved, label + " replays byte exactly")
		CommandStack.undo()
	check_false(tool.begin_stroke(Vector2(212, 0)), "outside brush starts refused")
	for action in ["road_entry", "path_entry", "road_bridge", "path_bridge"]:
		check_true(actions.has("launch:" + action), action + " in catalog")
	CommandStack.clear()
	EconomyManager.is_infinite_funds = funds
	tool.free()
	canvas.free()


func test_fast_river_and_paint_persistence() -> void:
	var canvas := TerrainCanvas.new()
	canvas.configure(null, false)
	var tool := TerrainTool.new()
	tool.set_canvas(canvas)
	var funds := EconomyManager.is_infinite_funds
	EconomyManager.is_infinite_funds = true
	CommandStack.clear()
	tool.set_option(&"mode", "Woodland")
	tool.begin_stroke(Vector2.ZERO)
	check_true(tool.commit(), "woodland commits")
	var forest := canvas.cover.get_data()
	var plants := LandscapePlants.new()
	plants.canvas = canvas
	var first := plants._scatter(Vector2i.ZERO)
	check_false(first.is_empty(), "mixed trees generated")
	check_eq(plants._scatter(Vector2i.ZERO), first, "scatter stable")
	plants._tiles.clear()
	plants._mask.resize(canvas.get_resolution() ** 2)
	plants._mask.fill(1)
	check_true(plants._scatter(Vector2i.ZERO).is_empty(), "construction hides a whole tile")
	plants._construction_changed([Rect2(20, 20, 8, 8)]) # areas since BM4.1, not whole roads
	check_true(plants._dirty.has(Vector2i.ZERO), "removing construction revisits a hidden tile")
	plants._mask.clear()
	check_eq(plants._scatter(Vector2i.ZERO), first, "the same trees return")
	tool.set_option(&"mode", "Clearing")
	tool.set_option(&"radius", 35)
	tool.begin_stroke(Vector2.ZERO)
	check_true(tool.commit(), "clearing commits")
	check_true(plants._scatter(Vector2i.ZERO).is_empty(), "clearing removes planted trees")
	CommandStack.undo()
	check_true(canvas.cover.get_data() == forest, "undo restores forest")
	tool.set_option(&"mode", "River")
	tool.handle_pointer(_button(true), _hit(-55, 0))
	tool.handle_pointer(_button(false), _hit(55, 0))
	for x in range(-55, 56):
		check_lt(canvas.get_height_at(x, 0), -0.5, "unbroken water across a single fast drag")
	check_eq(CommandStack.get_undo_count(), 2, "one entry for each complete gesture")
	check_eq(canvas.cover.get_pixel(256, 256).a8, 0, "channel clears forest")
	var snapshot := canvas.save_state()
	var copy := TerrainCanvas.new()
	check_eq(copy.load_state(snapshot), OK, "loads")
	check_true(copy.cover.get_data() == canvas.cover.get_data(), "landscape paint persists")
	snapshot.erase("landscape_cover")
	check_eq(copy.load_state(snapshot), OK, "legacy terrain loads")
	check_eq(copy.cover.get_pixel(256, 256), Color(0, 0, 0, 0), "legacy ground remains untouched")
	CommandStack.undo()
	check_true(canvas.cover.get_data() == forest, "river undo restores painted forest")
	tool.begin_stroke(Vector2(-45, -45))
	tool.handle_pointer(InputEventMouseMotion.new(), _hit(50, 50))
	tool.cancel()
	check_true(canvas.cover.get_data() == forest, "cancel restores paint over expanded snapshot")
	check_almost(canvas.get_height_at(0, 0), 0, 0.001, "cancel restores grade")
	CommandStack.clear()
	EconomyManager.is_infinite_funds = funds
	plants.free()
	tool.free()
	canvas.free()
	copy.free()


func test_entries_and_bridges() -> void:
	var network := RoadNetwork.new()
	var tool := RoadTool.new()
	tool.setup(network, null)
	var funds := EconomyManager.is_infinite_funds
	EconomyManager.is_infinite_funds = true
	CommandStack.clear()
	for id in [&"street", &"walkway"]:
		tool.use_profile(tool.library.get_profile(id))
		tool.set_option(&"mode", "Map entry")
		tool.handle_pointer(_button(true), _hit(0, 0))
		tool.handle_pointer(_button(true), {"hit":false, "beyond": Vector3(420, 0, 0)})
		check_true(network.is_empty(), "interior and distant entrance refused")
		tool.handle_pointer(_button(true), _hit(195, 40))
		check_eq(network.get_segment_count(), 1, "one editable stub")
		if not network.is_empty():
			var stub := network.get_segments()[0]
			check_eq(stub.get_start_position().x, 200.0, "starts on border")
			check_eq(stub.get_end_position().x, 176.0, "finishes inside")
			check_eq(RoadRoot.approach_direction(stub, stub.get_start_position()), Vector3.RIGHT, "outbound direction")
			check_eq(RoadRoot.approach_direction(stub, stub.get_end_position()), Vector3.ZERO, "no inside extension")
			check_true(CommandStack.undo() and network.is_empty(), "one entrance undo")
		tool.set_option(&"mode", "Bridge")
		tool.handle_pointer(_button(true), _hit(-20, 0))
		tool.handle_pointer(InputEventMouseMotion.new(), _hit(20, 0))
		tool.handle_pointer(_button(false), _hit(20, 0))
		var state := network.save_state()
		network.load_state(state)
		check_eq(network.get_segment_count(), 1, "one span")
		if network.is_empty():
			continue
		var bridge := network.get_segments()[0]
		check_true(bridge.is_bridge, "bridge survives save")
		var previous := RoadService.get_network()
		RoadService.set_network(network)
		var surface := TerrainCanvas.new()
		surface.configure(null, false)
		var water_mask := TerrainProtection.water_mask(surface)
		check_false(TerrainProtection.covers(water_mask, surface, Vector2.ZERO), "river can run under a span")
		check_true(TerrainProtection.covers(water_mask, surface, Vector2(-20, 0)), "bridgehead protected")
		check_true(TerrainProtection.covers(TerrainProtection.build_mask(surface), surface, Vector2.ZERO), "planting stays off deck")
		RoadService.set_network(previous)
		surface.free()
		check_true(bridge.sample_point(bridge.get_length() * 0.5).y > 1.0, "deck lifts traffic clear")
		var mesh := RoadMeshBuilder.build(bridge)
		check_true(RoadMeshBuilder.surface_index(mesh, "bridge") >= 0, "supports and rails")
		check_false(network.split_segment(bridge.id, Vector2.ZERO).ok, "no pier junction")
		check_true(CommandStack.undo() and network.is_empty(), "one bridge undo")
	CommandStack.clear()
	EconomyManager.is_infinite_funds = funds
	tool.free()
	network.free()
