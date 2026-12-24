extends "res://tests/TestCase.gd"

var events := 0
var charges := 0


func _road() -> void:
	events += 1


func _funds(_balance: int, _delta: int) -> void:
	charges += 1


func _stroke(tool: RoadTool, a: Vector3, b: Vector3) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	tool.handle_pointer(button, {"hit": true, "position": a})
	tool.handle_pointer(InputEventMouseMotion.new(), {"hit": true, "position": b})
	button.pressed = false
	tool.handle_pointer(button, {"hit": true, "position": b})


func _trims(net: RoadNetwork) -> Dictionary:
	var aprons := {}
	for node in net.get_nodes():
		var arms := StreetZones.arms(net, node)
		if RoadIntersectionBuilder.needs_slab(node, arms):
			aprons[node.id] = RoadIntersectionBuilder.apron_reach(node, arms)
	var trims := {}
	for seg in net.get_segments():
		trims[seg.id] = Vector2(RoadRoot.trim_at(seg, seg.start_node_id, aprons),
			RoadRoot.trim_at(seg, seg.end_node_id, aprons))
	return trims


func test_pending_crossing_transaction() -> void:
	var ids := Ids.snapshot()
	var old := RoadService.get_network()
	var funds := EconomyManager.save_state()
	var live := RoadNetwork.new()
	RoadService.set_network(live)
	var tool := RoadTool.new()
	tool.setup(live, null)
	tool.begin_road_plan()
	tool.set_option(&"snap", false)
	tool.set_option(&"angle_step", 2)
	EconomyManager.reset(100000000)
	var balance := EconomyManager.get_balance_cents()
	CommandStack.clear()
	EventBus.road_network_changed.connect(_road)
	EventBus.funds_changed.connect(_funds)
	_stroke(tool, Vector3(-45, 0, 0), Vector3(45, 0, 0))
	check_true(not tool.snap_to_road(Vector2(12, 1)).is_empty(), "pending segment magnet")
	var snap := tool.road_plan_snapshot()
	check_true(not snap.grid and snap.magnets, "magnets without grid")
	_stroke(tool, Vector3(0, 0, -45), Vector3(0, 0, 45))
	var state := tool.road_plan_snapshot()
	check_eq(state.items.size(), 2, "two strokes")
	check_eq(state.pending_nodes.size(), 5, "single shared node")
	check_eq(state.pending_nodes.filter(func(n: Dictionary) -> bool: return n.degree == 4).size(), 1, "four arms")
	check_eq(state.cost_cents, tool.draft.get_cost_cents(90.0) * 2, "price")
	check_almost(state.length_m, 180.0, 0.01, "length")
	check_true(tool.road_plan_history(false), "undo stroke")
	check_eq(tool.road_plan_snapshot().cost_cents, snap.cost_cents, "undo quote")
	check_true(tool.road_plan_history(true), "redo stroke")
	var staged := tool._graph.capture_state()
	var trims := _trims(tool._graph)
	check_eq(trims.size(), 4, "split roads trimmed")
	for trim in trims.values():
		check_true(trim.length() > 0, "trim is positive")
	var cmd := tool.road_plan_command()
	check_true(cmd != null, "command exists")
	check_eq(Ids.snapshot(), ids, "no ID consumption")
	check_eq(live.get_segment_count(), 0, "no roads")
	check_eq(events, 0, "no graph events")
	check_eq(charges, 0, "no charges")
	tool.deactivate()
	if cmd != null:
		check_eq(cmd.cost_cents, -state.cost_cents, "command signed quote")
		check_true(CommandStack.commit(cmd), "apply")
		check_eq(live.save_state(), staged, "IDs, profiles, curves match")
		check_eq(_trims(live), trims, "trims match")
		check_eq(EconomyManager.get_balance_cents(), balance - state.cost_cents, "exact charge")
		check_eq([events, charges], [1, 1], "single publication")
		check_true(CommandStack.undo(), "undo")
		check_true(live.is_empty(), "empty again")
		check_eq(EconomyManager.get_balance_cents(), balance, "refund")
		check_true(CommandStack.redo(), "redo")
		check_eq(live.capture_state(), staged, "redo stable IDs")
		check_eq([events, charges], [3, 3], "each direction once")
	EventBus.road_network_changed.disconnect(_road)
	EventBus.funds_changed.disconnect(_funds)
	CommandStack.clear()
	EconomyManager.load_state(funds)
	RoadService.set_network(old)
	tool.free()
	live.free()
	Ids.restore(ids)


func test_refuse_stale_or_missing_source() -> void:
	var ids := Ids.snapshot()
	var old := RoadService.get_network()
	var live := RoadNetwork.new()
	RoadService.set_network(live)
	var tool := RoadTool.new()
	tool.setup(live, null)
	tool.begin_road_plan()
	_stroke(tool, Vector3(-40, 0, 0), Vector3(40, 0, 0))
	var cmd := tool.road_plan_command()
	check_true(cmd != null, "fresh")
	RoadService.set_network(null)
	check_true(not tool.road_plan_snapshot().reason.is_empty(), "missing network")
	check_eq(tool.road_plan_command(), null, "no command")
	RoadService.set_network(live)
	live.add_node(Vector3(80, 0, 0))
	check_true(not tool.road_plan_snapshot().reason.is_empty(), "changed network")
	check_eq(tool.road_plan_command(), null, "stale")
	if cmd != null:
		check_true(not cmd.execute(), "rechecked inside execute")
	check_eq(live.get_node_count(), 1, "preserve outside changes")
	tool.deactivate()
	tool.free()
	RoadService.set_network(old)
	live.free()
	Ids.restore(ids)


func test_slope_and_terrain_version() -> void:
	var old := TerrainService.get_canvas()
	var previous := RoadService.get_network()
	var ids := Ids.snapshot()
	var funds := EconomyManager.save_state()
	var canvas := TerrainCanvas.new()
	canvas.configure(null, false)
	TerrainService.register_canvas(canvas)
	var live := RoadNetwork.new()
	RoadService.set_network(live)
	var tool := RoadTool.new()
	tool.setup(live, null)
	var rect := Rect2i(Vector2i(canvas.world_to_pixel(0, 0)) - Vector2i(20, 18), Vector2i(41, 37))
	var heights := PackedFloat32Array()
	for y in rect.size.y:
		for x in rect.size.x:
			heights.append(0.8 * sin(PI * x / 40.0))
	canvas.set_height_region(rect, heights)
	var before := canvas.get_height_bytes()
	tool.begin_road_plan()
	_stroke(tool, Vector3(-48, 0, 0), Vector3(48, 0, 0))
	var state := tool.road_plan_snapshot()
	check_true(state.worst_grade_pct > 0, "peak grade of graded deck")
	check_eq(canvas.get_height_bytes(), before, "earthworks preview read-only")
	var command := tool.road_plan_command()
	tool.deactivate()
	check_true(command != null, "graded plan available")
	EconomyManager.reset(100000000)
	if command != null:
		check_true(command.execute(), "apply on slope")
		check_true(canvas.get_height_bytes() != before, "changes ground")
		check_true(command.undo(), "grade undo")
		check_eq(canvas.get_height_bytes(), before, "exact heights")
	tool.begin_road_plan()
	_stroke(tool, Vector3(-48, 0, 0), Vector3(48, 0, 0))
	check_true(tool.road_plan_command() != null, "before terrain edit")
	heights.fill(1.0)
	canvas.set_height_region(rect, heights)
	check_eq(tool.road_plan_command(), null, "stale terrain")
	tool.deactivate()
	tool.free()
	RoadService.set_network(previous)
	TerrainService.unregister_canvas(canvas)
	if old != null:
		TerrainService.register_canvas(old)
	canvas.free()
	live.free()
	EconomyManager.load_state(funds)
	Ids.restore(ids)


func test_high_bridge_has_no_junction() -> void:
	var ids := Ids.snapshot()
	var previous := RoadService.get_network()
	var live := RoadNetwork.new()
	RoadService.set_network(live)
	var tool := RoadTool.new()
	tool.setup(live, null)
	tool.begin_road_plan()
	_stroke(tool, Vector3(-48, 0, 0), Vector3(48, 0, 0))
	tool.set_option(&"mode", RoadTool.BRIDGE)
	tool.set_option(&"bridge_style", BridgeStructure.Style.STONE)
	_stroke(tool, Vector3(0, 0, -60), Vector3(0, 0, 60))
	check_eq(tool.road_plan_snapshot().items.size(), 2, "bridge crosses street")
	check_eq(tool._graph.get_node_count(), 4, "no crossing dot")
	check_eq(tool._graph.get_segment_count(), 2, "no split")
	check_true(tool.road_plan_snapshot().worst_grade_pct > 0.0, "arch measured")
	tool.deactivate()
	tool.free()
	RoadService.set_network(previous)
	live.free()
	Ids.restore(ids)
