extends "res://tests/TestCase.gd"


func test_empty_district_offers_editable_designs() -> void:
	var registry := BuildingRegistry.new()
	var ids := registry.get_catalog_types()
	check_true(ids.size() >= 17, "menu includes stock and creator designs from day one")
	var signatures := {}
	for id in StockBlueprints.DESIGNS:
		check_true(ids.has(id), "catalog lists " + str(id))
		var design := StockBlueprints.find(id)
		check_true(design.validate(), "valid design " + str(id))
		check_true(design.calculate_base_cost() > 0, "priced " + str(id))
		signatures[design.get_signature()] = true
		var mesh := registry.get_mesh_for(design)
		check_true(mesh.get_surface_count() >= 4, "finished shell " + str(id))
	check_eq(signatures.size(), StockBlueprints.DESIGNS.size(), "distinct designs")
	registry.free()


func test_exact_lot_and_open_land() -> void:
	var original := GridManager.district_settings()
	GridManager.configure_district({"scale": 4, "lot": Vector2(18, 28)})
	var registry := ParcelManager.new()
	var tool := ParcelTool.new()
	tool.manager = registry
	tool.handle_pointer(InputEventMouseMotion.new(), {"hit": true, "position": Vector3(650, 0, 600)})
	check_eq(tool.mode, ParcelTool.Mode.STAMP, "new sandbox starts with a lot stamp")
	var outline := tool.get_preview_polygon()
	check_eq(ZoneGeom.bounds(outline).size, Vector2(18, 28), "preset lot is exact")
	check_true(tool.is_preview_valid(), "can place beyond original bounds")
	var placer := BuildingPlacer.new(null, null, null, registry)
	var house := StockBlueprints.default_blueprint()
	var gate := placer.gate_footprint(house, outline, &"", [], {"roads": []})
	check_false(gate["can_apply"], "a site without a lot is never buildable")
	var edge := {"a": Vector2(610, 600), "b": Vector2(690, 600), "side": 1, "half_width": 6.0}
	gate = placer.gate_footprint(house, outline, &"", [], {"roads": [edge]})
	check_false(gate["can_apply"], "open land still excludes asphalt")
	CommandStack.clear()
	EconomyManager.reset()
	check_true(tool.commit(), "commit the lot with one click")
	check_eq(registry.get_count(), 1, "one parcel created")
	check_false(tool.is_preview_valid(), "cannot stamp over an existing lot")
	check_true(CommandStack.undo(), "one undo removes the stamp")
	check_eq(registry.get_count(), 0, "land is free again")
	CommandStack.clear()
	tool.handle_pointer(InputEventMouseMotion.new(), {"hit": true, "position": Vector3(799, 0, 600)})
	check_false(tool.is_preview_valid(), "the map edge cannot silently resize a lot")
	tool.free()
	registry.free()
	GridManager.configure_district(original)
