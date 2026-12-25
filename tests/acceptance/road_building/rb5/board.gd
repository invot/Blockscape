extends Node
## Wave 5 windowed acceptance board: parking disclosure/approval, shortening to save
## a bay, entrance blocking, legal conversion, undo, redo, reload and lane route.

const OUT_DIR := "agent-runs/road-building/wave-5/RB5.1.evidence"

var _failures: Array[String] = []
var _overlay: RoadLaneOverlay = null
var _net: RoadNetwork = null
var _host: RoadSegment = null


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image != null:
		image.save_png(ProjectSettings.globalize_path("res://%s/%s.png" % [OUT_DIR, name]))


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + OUT_DIR))
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var p := RoadProfile.new()
	p.profile_id = &"rb5_board"
	p.display_name = "Street with parking"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = RoadProfile.Parking.PARALLEL
	p.parking_r = RoadProfile.Parking.PARALLEL
	p.one_way = 1
	p.sanitise()
	p.recompute_cost()
	var a := _net.add_node(Vector3(0, 0, 0))
	var b := _net.add_node(Vector3(0, 0, -120))
	_host = _net.add_segment(a.id, b.id, p)
	var layer := CanvasLayer.new()
	add_child(layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color("1c2724")
	backdrop.size = Vector2(1280, 720)
	layer.add_child(backdrop)
	_overlay = RoadLaneOverlay.new()
	layer.add_child(_overlay)
	_overlay.size = Vector2(1280, 720)
	_overlay.set_selected(_host.id)
	_overlay.set_view_transform(Vector2(700, 140), 4.2)
	_overlay.set_handles(RoadLaneInput.collect_handles(_net, func(world: Vector3) -> Vector2: return _overlay.project_xz(Vector2(world.x, world.z)), _host.id))
	_overlay.refresh()
	await get_tree().process_frame

	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	_overlay.refresh()
	var blocked := ToolService.road_lane_snapshot()
	_check(int(blocked.get("parking_loss", 0)) == 12, "12 bays disclosed")
	_check(not bool(blocked.get("can_apply", true)), "unapproved parking blocks apply")
	_check(str(blocked.get("reason", "")) == "Use 12 parking spaces", "reason names 12 spaces")
	await _shot("01-parking-blocked")
	var parking_button := _overlay.find_child("LaneButton_approve_parking", true, false) as Button
	_check(parking_button != null and parking_button.visible, "parking decision button is visible")
	if parking_button != null:
		_check(parking_button.text == "Use 12 parking spaces", "button is labelled with the count")
		parking_button.pressed.emit()
	var approved := ToolService.road_lane_snapshot()
	_check(bool(approved.get("parking_conversion", false)), "approval makes a legal conversion")
	_check(bool(approved.get("can_apply", false)), "approved conversion can apply")
	await _shot("02-parking-approved")
	ToolService.road_lane_update({"end_m": 90.0, "arrival": "merge", "branch_m": 62.0})
	_overlay.refresh()
	var short := ToolService.road_lane_snapshot()
	_check(int(short.get("parking_loss", 0)) == 11, "shortening to 90 m saves one bay")
	_check(bool(short.get("can_apply", false)), "short approved conversion stays valid")
	await _shot("03-shortened-saves-bay")
	var balance := EconomyManager.get_balance_cents()
	var price := int(short.get("price_cents", 0))
	var accept_button := _overlay.find_child("LaneButton_accept", true, false) as Button
	_check(accept_button != null, "accept button exists")
	if accept_button != null:
		accept_button.pressed.emit()
	_check(not ToolService.road_lane_active(), "accept closes the session")
	_check(EconomyManager.get_balance_cents() == balance - price, "conversion charges exact cents")
	_check(not _net.get_segment(_host.id).lane_edits.is_empty(), "conversion writes lane rows")
	var graph := LaneGraph.new()
	graph.build(_net.get_nodes(), _net.get_segments())
	var branch_id := StringName(str(short.get("branch_lane_id", "")))
	var target_id := StringName(str(short.get("target_successor_id", "")))
	var sim := TrafficSim.new()
	sim.setup(graph)
	var route_ok := branch_id != &"" and target_id != &"" and sim.add_lane_trip(branch_id, target_id, 600.0)
	_check(route_ok, "lane route links branch to its downstream lane")
	_check(sim.get_lane_flow(branch_id) > 0.0, "TrafficSim consumes the lane link flow")
	await _shot("04-applied-conversion")
	_check(CommandStack.undo(), "conversion undo")
	_check(_net.get_segment(_host.id).lane_edits.is_empty(), "undo clears conversion rows")
	_check(EconomyManager.get_balance_cents() == balance, "undo refunds")
	_check(CommandStack.redo(), "conversion redo")
	var saved := _net.save_state()
	var loaded := RoadNetwork.new()
	_check(loaded.load_state(saved) == OK, "conversion reloads")
	_check(loaded.get_segment(_host.id) != null and not loaded.get_segment(_host.id).lane_edits.is_empty(), "reload keeps conversion rows")
	loaded.free()
	_check(CommandStack.undo(), "restore baseline for the blocked case")
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue", "accept_parking_loss": true, "entrances": [{"id": "driveway", "station_m": 50.0, "side": 1}]})
	_overlay.refresh()
	var entrance := ToolService.road_lane_snapshot()
	_check(str(entrance.get("reason", "")).contains("entrance at 50 m"), "entrance block names its station")
	_check(not bool(entrance.get("can_apply", true)), "entrance block disables apply")
	await _shot("05-entrance-blocked")
	ToolService.road_lane_intent(&"cancel")
	_overlay.refresh()
	print("RB5 window failures ", _failures)
	for item in _failures:
		print("  FAIL ", item)
	get_tree().quit(0 if _failures.is_empty() else 1)
