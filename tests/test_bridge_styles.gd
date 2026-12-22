extends "res://tests/TestCase.gd"

func test_all_profiles_and_styles() -> void:
	var network := RoadNetwork.new()
	var tool := RoadTool.new()
	var preview := RoadPreview.new()
	tool.setup(network, preview, RoadProfileLibrary.new(false))
	var funds := EconomyManager.is_infinite_funds
	EconomyManager.is_infinite_funds = true
	CommandStack.clear()
	tool.set_option(&"mode", "Bridge")
	var specs := tool.get_option_specs()
	var variants := RoadProfileLibrary.picker_variants()
	check_eq(specs[1].id, &"bridge_profile", "crossing picker")
	check_eq(specs[1].options.size(), variants.size(), "all widths available")
	check_eq(specs[2].options.size(), BridgeStructure.LABELS.size(), "all styles available")
	for i in variants.size():
		tool.set_option(&"bridge_profile", i)
		var expected := RoadProfile.from_dict(variants[i].profile)
		check_eq(tool.draft.profile_id, expected.profile_id, "crossing picker applies the width")
		var shapes := {}
		for style in BridgeStructure.LABELS.size():
			var label := str(variants[i].id) + " " + str(BridgeStructure.LABELS[style])
			tool.set_option(&"bridge_style", style)
			var button := InputEventMouseButton.new()
			button.button_index = MOUSE_BUTTON_LEFT
			button.pressed = true
			tool.handle_pointer(button, {"hit": true, "position": Vector3(-18,0,0)})
			var end := {"hit": true, "position": Vector3(18,0,0)}
			tool.handle_pointer(InputEventMouseMotion.new(), end)
			check_true(preview._frame != null and preview._frame.visible, label + " live frame")
			button.pressed = false
			tool.handle_pointer(button, end)
			check_eq(network.get_segment_count(), 1, label + " placed")
			if network.is_empty():
				tool.cancel()
				continue
			check_true(CommandStack.undo() and network.is_empty(), label + " undo")
			check_true(CommandStack.redo(), label + " redo")
			var state := network.save_state()
			network.load_state(state)
			var segment := network.get_segments()[0]
			check_eq(segment.bridge_style, style, label + " persists")
			check_eq(segment.profile.profile_id, expected.profile_id, label + " keeps road type")
			check_almost(segment.get_total_width(), expected.get_total_width(), 0.001, label + " width")
			var mesh := RoadMeshBuilder.build(segment)
			var arrays := mesh.surface_get_arrays(RoadMeshBuilder.surface_index(mesh, "bridge"))
			check_eq(arrays[Mesh.ARRAY_COLOR].size(), arrays[Mesh.ARRAY_VERTEX].size(), label + " trim colours")
			shapes[hash(arrays[Mesh.ARRAY_VERTEX])] = true
			CommandStack.undo()
		check_eq(shapes.size(), BridgeStructure.LABELS.size(), "each design has distinct geometry")
	check_eq(BridgeStructure.style_index(999), 0, "unknown style falls back to steel")
	CommandStack.clear()
	EconomyManager.is_infinite_funds = funds
	preview.free()
	tool.free()
	network.free()
