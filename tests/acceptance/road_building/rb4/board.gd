extends Node
## Wave 4 windowed acceptance board. Runs the 120 m example through the real
## ToolService lane session, RoadLaneOverlay, RoadLaneEdit, LaneEditCommand,
## LaneGraph and save/load providers. Captures evidence into
## agent-runs/road-building/wave-4/RB4.1.evidence/ and prints one summary line.

const OUT_DIR := "agent-runs/road-building/wave-4/RB4.1.evidence"
const HOST_LENGTH := 120.0

var _failures: Array[String] = []
var _overlay: RoadLaneOverlay = null
var _net: RoadNetwork = null
var _host: RoadSegment = null


func _ready() -> void:
	_run.call_deferred()


func _check(condition: bool, what: String) -> void:
	if not condition:
		_failures.append(what)


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb4_board"
	p.display_name = "One-way"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.one_way = 1
	p.sanitise()
	p.recompute_cost()
	return p


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image != null:
		image.save_png(ProjectSettings.globalize_path("res://%s/%s.png" % [OUT_DIR, name]))


func _apply_plan_and_check(arrival: String, shot_name: String) -> void:
	ToolService.road_lane_begin(_host.id, {
		"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": arrival,
	})
	_overlay.refresh()
	await _shot(shot_name)
	var snap := ToolService.road_lane_snapshot()
	_check(bool(snap.get("can_apply", false)), "%s plan can apply" % arrival)
	var balance := EconomyManager.get_balance_cents()
	var price := int(snap.get("price_cents", 0))
	var closed_count := [0]
	_overlay.closed.connect(func() -> void: closed_count[0] += 1)
	var accept_button := _overlay.find_child("LaneButton_accept", true, false) as Button
	_check(accept_button != null, "%s accept button exists" % arrival)
	if accept_button != null:
		accept_button.pressed.emit()
	_check(not ToolService.road_lane_active(), "%s commits through the overlay" % arrival)
	_check(EconomyManager.get_balance_cents() == balance - price, "%s charges exact cents" % arrival)
	_check(closed_count[0] == 1, "%s closes the local editor" % arrival)
	_check(not _net.get_segment(_host.id).lane_edits.is_empty(), "%s writes lane rows" % arrival)
	var graph := LaneGraph.new()
	graph.build(_net.get_nodes(), _net.get_segments())
	var branch_id := StringName(str(snap.get("branch_lane_id", "")))
	if arrival == "continue":
		var cont_id := StringName(str(snap.get("continue_lane_id", "")))
		_check(branch_id != cont_id, "Continue beside has two lane IDs")
		_check(graph.find_lane_route(branch_id, cont_id).size() >= 2, "Continue beside reaches its second lane")
	else:
		var successor := StringName(str(snap.get("target_successor_id", "")))
		_check(graph.get_lane_links(branch_id).size() == 1, "merge has one successor")
		_check(graph.get_lane_links(branch_id)[0] == successor, "merge enters one receiving lane")
	await _shot(shot_name.replace(".png", "-applied.png") if shot_name.ends_with(".png") else shot_name + "-applied")
	_check(CommandStack.undo(), "%s undo" % arrival)
	_check(_net.get_segment(_host.id).lane_edits.is_empty(), "%s undo clears rows" % arrival)
	_check(EconomyManager.get_balance_cents() == balance, "%s undo refunds exact cents" % arrival)
	_check(CommandStack.redo(), "%s redo" % arrival)
	_check(EconomyManager.get_balance_cents() == balance - price, "%s redo charges again" % arrival)
	var saved := _net.save_state()
	var loaded := RoadNetwork.new()
	_check(loaded.load_state(saved) == OK, "%s reload" % arrival)
	_check(loaded.get_segment(_host.id) != null and not loaded.get_segment(_host.id).lane_edits.is_empty(), "%s reload keeps lane rows" % arrival)
	loaded.free()
	_check(CommandStack.undo(), "%s restore baseline after redo" % arrival)
	if arrival == "merge":
		# Restore balance after the final undo for the next scenario.
		pass


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + OUT_DIR))
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var p := _profile()
	var a := _net.add_node(Vector3(0, 0, 0))
	var b := _net.add_node(Vector3(0, 0, -HOST_LENGTH))
	_host = _net.add_segment(a.id, b.id, p)
	# A curved host for the bent click-only station.
	var c := _net.add_node(Vector3(45, 0, 0))
	var d := _net.add_node(Vector3(60, 0, -90))
	var pts := PackedVector3Array()
	for i in 19:
		var t := float(i) / 18.0
		pts.append(Vector3(45.0 + 15.0 * t * t, 0.0, -90.0 * t))
	var curved := _net.add_segment(c.id, d.id, p, pts)
	curved.is_curve = true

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
	await _shot("00-inspector")

	# Shorten and widen a lane before branching at 62 m.
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	_overlay.refresh()
	await _shot("01-widen-continue")
	ToolService.road_lane_update({"start_m": 28.0, "end_m": 88.0})
	_overlay.refresh()
	_check(int(ToolService.road_lane_snapshot().get("start_m", 0)) == 28, "shortened plan keeps 28 m start")
	await _shot("02-shortened")
	ToolService.road_lane_intent(&"cancel")
	_overlay.refresh()
	# Branch at 62 m: Continue beside, then Merge into lane in both sides.
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "continue"})
	_overlay.refresh()
	_check(str(ToolService.road_lane_snapshot().get("arrival_label", "")) == "Continue beside", "Continue beside is default")
	await _shot("03-branch-continue")
	ToolService.road_lane_intent(&"merge")
	_overlay.refresh()
	_check(str(ToolService.road_lane_snapshot().get("arrival_label", "")) == "Merge into lane", "Merge into lane is explicit")
	await _shot("04-branch-merge")
	ToolService.road_lane_intent(&"flip")
	_overlay.refresh()
	_check(int(ToolService.road_lane_snapshot().get("side", 0)) == -1, "flip moves to the left side")
	await _shot("05-branch-left")
	ToolService.road_lane_intent(&"cancel")
	_overlay.refresh()

	await _apply_plan_and_check("continue", "06-continue-preview")
	await _apply_plan_and_check("merge", "07-merge-preview")

	# Clicks on a bend use the same preview and cost path.
	_overlay.set_selected(curved.id)
	_overlay.refresh()
	_check(_overlay.trigger_add_lane(), "Add lane starts on a curve")
	_overlay.refresh()
	await _shot("08-bend-preview")
	var bend_snap := ToolService.road_lane_snapshot()
	_check(bool(bend_snap.get("ok", false)), "bent host plans a lane")
	_check(float(bend_snap.get("split_m", -1.0)) >= 0.0, "bend plan keeps a split marker")
	ToolService.road_lane_intent(&"cancel")
	_overlay.refresh()
	# Blocked reason is text, not colour only.
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "continue", "protected": true})
	_overlay.refresh()
	_check(str(ToolService.road_lane_snapshot().get("reason", "")).contains("protected"), "blocked reason is text")
	await _shot("09-blocked")
	ToolService.road_lane_intent(&"cancel")
	_overlay.refresh()
	await _shot("10-final-inspector")

	print("RB4 window failures ", _failures)
	for item in _failures:
		print("  FAIL ", item)
	get_tree().quit(0 if _failures.is_empty() else 1)
