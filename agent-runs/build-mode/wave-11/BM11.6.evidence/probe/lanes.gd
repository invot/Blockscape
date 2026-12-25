extends "plan.gd"
## Part 2: the lane plus of the road plan, by real input, and the other two road overlays.

func run() -> void:
	await begin()
	RoadTool.lanes_are_drawn = true
	var profile := road.library.get_profile(&"street")
	for pair: Array in [[Vector3(-60, 0, 0), Vector3.ZERO], [Vector3.ZERO, Vector3(70, 0, 0)], [Vector3.ZERO, Vector3(0, 0, -50)]]:
		var a := net.find_node_within(Vector2(pair[0].x, pair[0].z), 0.1)
		var b := net.find_node_within(Vector2(pair[1].x, pair[1].z), 0.1)
		net.apply_plan(net.plan_placement(a.id if a != null else &"", pair[0], pair[1], profile, false, 0.0, b.id if b != null else &""))
	await aim(Vector2(22, 0), 0.0, 60.0, 190.0)
	await open_roads()
	await tap_road_type()
	await panel("Got it")
	var lanes: Control = hud.get_road_lane_overlay()
	await go(Vector2(35, 40))
	check(RoadLaneInput.shown.is_empty(), "no plus on open ground")
	await go(Vector2(35, 3))
	check(RoadLaneInput.shown.size() == 6 and lanes._handles.size() == 6, "a road under the pointer shows its handles: %d" % lanes._handles.size())
	await picture("3_plus")
	await over_menu()
	await frames(6)
	check(RoadLaneInput.shown.is_empty(), "none while the pointer is over a panel")
	await go(Vector2(35, 3))
	var spot := Vector2.INF
	for handle in RoadLaneInput.shown:
		if handle["kind"] == "node" and Vector2(handle["world"].x, handle["world"].z).distance_to(Vector2(70, 0)) < 12.0 and handle["side"] == 1:
			spot = Vector2(handle["world"].x, handle["world"].z)
	print("INFO node handle ", spot)
	await tap("Move")
	await go(spot)
	check(RoadLaneInput.shown.is_empty(), "none in Move")
	await go(Vector2(35, 3))
	check(RoadLaneInput.shown.is_empty(), "nor on a road there")
	var toward := spot.lerp(Vector2(70, 0), 0.2)
	await tick(toward)
	check(road.is_armed() and not ToolService.road_lane_active(), "beside the road end Move takes the node")
	await key(KEY_ESCAPE)
	await picture("3_after_move")
	await mode(GameState.Mode.LANDSCAPE)
	print("INFO planning ", ToolService.road_plan_active(), " mode ", road.mode, " tiles ", tiles().size())
	if tiles().is_empty():
		await mode(GameState.Mode.LANDSCAPE)
	await tap("Roads")
	await tap_road_type()
	await go(toward)
	var before := net.capture_state()
	var money := EconomyManager.get_balance_cents()
	check(not road.preview.view().is_start_shown(), "no start marker where the plus takes the click")
	await tick(toward)
	check(ToolService.road_lane_active() and not road.is_armed(), "in Straight the same place opens the lane panel")
	await picture("3_lane")
	print("INFO lane ", ToolService.road_lane_snapshot().get("reason"), " ", ToolService.road_lane_snapshot().get("samples", []).size(), " cost ", ToolService.road_lane_snapshot().get("price_cents"))
	await lane_button("Cancel")
	check(not ToolService.road_lane_active() and net.capture_state() == before, "Cancel leaves no trace")
	# The middle one, pulled along the road.
	await go(Vector2(35, 3))
	for handle in RoadLaneInput.shown:
		if handle["kind"] == "mid" and handle["side"] == 1:
			spot = Vector2(handle["world"].x, handle["world"].z)
	await go(spot)
	press(spot, true)
	await frames(2)
	await go(spot + Vector2(6, signf(spot.y) * 3.0), true)
	await picture("3_drag")
	press(spot + Vector2(6, signf(spot.y) * 3.0), false)
	await frames(4)
	var snap := ToolService.road_lane_snapshot()
	print("INFO lane ", snap.get("reason"), " split ", snap.get("split_m"), " bays ", snap.get("parking_loss"), " can ", snap.get("can_apply"))
	if snap.get("parking_approval_required", false):
		await lane_button("Use ")
	await picture("3_ready")
	snap = ToolService.road_lane_snapshot()
	var price := int(snap.get("price_cents", 0))
	check(await lane_button("Accept"), "Accept by click: %s" % [snap.get("reason")])
	await frames(10)
	await go(Vector2(35, 40))
	await picture("3_built")
	print("INFO rows ", net.get_segments().map(func(s: RoadSegment) -> int: return s.lane_edits.size()))
	check(net.capture_state() != before and money - EconomyManager.get_balance_cents() == price, "the lane is built for its price: %d" % price)
	check(ToolService.road_plan_snapshot().get("reason", "x") == "", "the empty plan goes on")
	await panel("Exit")
	CommandStack.undo()
	await frames(6)
	check(net.capture_state() == before and EconomyManager.get_balance_cents() == money, "Undo is exact")
	# The two overlays nothing in the game opens yet.
	var middle := net.find_node_within(Vector2.ZERO, 0.5)
	ToolService.road_junction_begin(middle.id, {"preset": "auto"})
	await frames(6)
	await picture("3_junction")
	print("INFO junction arms ", hud._junction_overlay.get_diagram().get("arms", []).size())
	ToolService.road_junction_intent(&"cancel")
	ToolService.road_trial_begin({"ticks": 40, "seed": 12})
	await frames(20)
	await picture("3_trial")
	print("INFO trial cars ", hud._traffic_trial_overlay._samples.size())


func lane_button(text: String) -> bool:
	for button: Button in hud.get_road_lane_overlay().find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text.begins_with(text) and not button.disabled:
			await click(button.get_global_rect().get_center())
			await frames(6)
			return true
	print("INFO no lane button ", text)
	return false
