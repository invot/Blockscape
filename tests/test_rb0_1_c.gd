extends "res://tests/TestCase.gd"

const Fixture := preload("res://tests/acceptance/road_building/rb0/district.gd")


func test_reopen_cancel_and_undo() -> void:
	var prior_money := EconomyManager.save_state()
	var prior_ids := Ids.snapshot()
	CommandStack.clear()
	var path := "user://" + String(session_slot("mill")) + ".res"
	var game := Fixture.district()
	check_eq(ResourceSaver.save(game, path), OK, "save synthetic district")
	var network := RoadNetwork.new()
	network.set_emissions_enabled(false)
	var original: Dictionary
	var route: Array[StringName]
	for attempt in 2:
		var saved := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
		check_true(saved != null, "fresh Resource read")
		if saved == null:
			break
		check_eq(network.load_state(saved.get_section(&"roads")), OK, "legacy road rows")
		check_eq(EconomyManager.load_state(saved.get_section(&"economy")), OK, "legacy budget")
		check_eq(EconomyManager.get_balance_cents(), Fixture.BALANCE, "exact balance")
		check_eq(network.get_segment_count(), 5, "four streets and a walk")
		check_true(network.get_segment(&"deck").is_bridge, "raised deck persists")
		check_true(network.get_road_node(&"junction").segment_ids.size() == 3, "skew T")
		check_true(network.get_segment(&"slope").get_end_position().y == 2.0, "grade")
		if attempt == 0:
			original = network.capture_state()
			route = Fixture.route(network)
			check_eq(route.size(), 2, "main street has a route through the junction")
			network.clear()
			EconomyManager.reset(1)
		else:
			check_eq(network.capture_state(), original, "stable node and segment identities")
			check_eq(Fixture.route(network), route, "same path on re-open")
	var lot := Fixture.occupied_lot()
	check_true(lot.is_locked() and lot.has_building(&"cottage"), "occupied frontage")
	var tool := RoadTool.new()
	get_tree_root().add_child(tool)
	tool.setup(network, null, RoadProfileLibrary.new(false))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	var a := {"hit": true, "position": Vector3(-50, 0, 48), "normal": Vector3.UP}
	var b := {"hit": true, "position": Vector3(50, 0, 48), "normal": Vector3.UP}
	check_true(tool.handle_pointer(press, a) and tool.is_armed(), "start beside path")
	tool.handle_pointer(InputEventMouseMotion.new(), b)
	tool.cancel()
	check_false(tool.is_armed(), "cancel stroke")
	check_eq(network.capture_state(), original, "cancel preserved the graph")
	check_eq(CommandStack.get_undo_count(), 0, "cancel had no history")
	check_eq(EconomyManager.get_balance_cents(), Fixture.BALANCE, "no charge on cancel")
	var profile := RoadProfileLibrary.new(false).get_profile(&"street")
	var plan := network.plan_placement(&"", a.position, b.position, profile)
	check_true(CommandStack.commit(RoadCommand.new(network, plan)), "place beside path")
	check_eq(network.get_segment_count(), 6, "street placed")
	check_true(EconomyManager.get_balance_cents() < Fixture.BALANCE, "charged once")
	check_eq(EconomyManager.get_balance_cents(), Fixture.BALANCE - int(plan.charge_cents), "quote")
	check_true(CommandStack.undo(), "one undo")
	check_eq(network.capture_state(), original, "undo restored entire graph")
	check_eq(Fixture.route(network), route, "route unchanged")
	check_eq(EconomyManager.get_balance_cents(), Fixture.BALANCE, "refund exact")
	check_eq(CommandStack.get_undo_count(), 0, "no extra history")
	CommandStack.clear()
	tool.free()
	network.free()
	Ids.restore(prior_ids)
	EconomyManager.load_state(prior_money)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_district_scale_routing() -> void:
	var saved_ids := Ids.snapshot()
	var result := Fixture.benchmark()
	Ids.restore(saved_ids)
	check_eq(result.segments, 400, "district size")
	check_eq(result.edges, 800, "one lane graph edge per direction")
	check_eq(result.routes, 20, "all requests served")
	check_eq(result.surfaces, 400, "every strip produced visible surfaces")
	print("RB0 district · 400 streets · graph %d us · 20 routes %d us · strip meshes %d us" % [
		result.build_us, result.route_us, result.mesh_us,
	])
