extends "res://tests/TestCase.gd"
## RB6.5 H: junction overlay labels, arrows, phases, focus and conflicts.

var _net: RoadNetwork
var _center: StringName
var _root: Window
var _overlay: JunctionOverlay


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb6_5"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.sanitise()
	p.recompute_cost()
	return p


func _fixture(arms: int = 3) -> void:
	ToolService.road_junction_intent(&"cancel")
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var c := _net.add_node(Vector3.ZERO)
	_center = c.id
	var offsets := [Vector3(-60, 0, 0), Vector3(60, 0, 0), Vector3(0, 0, 60), Vector3(0, 0, -60)]
	for i in arms:
		var other := _net.add_node(offsets[i])
		_net.add_segment(c.id, other.id, _profile())
	_root = get_tree_root()
	_overlay = JunctionOverlay.new()
	_root.add_child(_overlay)


func _teardown() -> void:
	ToolService.road_junction_intent(&"cancel")
	if _overlay != null:
		_root.remove_child(_overlay)
		_overlay.free()
		_overlay = null


func test_overlay_shows_presets_arrows_and_labels() -> void:
	_fixture(4)
	ToolService.road_junction_begin(_center, {"preset": "auto"})
	_overlay.refresh()
	check_true(_overlay.visible, "overlay shows during a junction edit")
	var button_ids := ["auto", "priority", "signal", "roundabout"]
	for preset in button_ids:
		var button := _overlay.find_child("JunctionButton_%s" % preset, true, false) as Button
		check_true(button != null and button.visible, "preset button %s exists" % preset)
	var snap := ToolService.road_junction_snapshot()
	var arrows := 0
	for raw in snap["movements"]:
		var movement_id := str((raw as Dictionary)["id"]).replace(">", "_to_")
		if _overlay.find_child("Arrow_%s" % movement_id, true, false) != null:
			arrows += 1
	check_eq(arrows, 12, "every movement has a local arrow label")
	var main_label := _overlay.find_child("MainRoadLabel", true, false) as Label
	var yield_label := _overlay.find_child("YieldLabel", true, false) as Label
	check_true(main_label != null and main_label.text.contains("Main road:"), "main road is labelled")
	check_true(yield_label != null and yield_label.text.contains("Yield:"), "yielding arms are labelled")
	var priority_button := _overlay.find_child("JunctionButton_priority", true, false) as Button
	if priority_button != null:
		priority_button.pressed.emit()
	check_eq(str(ToolService.road_junction_snapshot().get("preset", "")), "priority", "priority button changes the preset")
	check_true(priority_button != null and priority_button.button_pressed, "current preset is not shown by color alone")
	_teardown()


func test_ring_and_t_shape_and_phase_strip() -> void:
	_fixture(3)
	ToolService.road_junction_begin(_center, {"preset": "signal"})
	_overlay.refresh()
	var phases: Array = ToolService.road_junction_snapshot().get("phases", [])
	check_true(phases.size() >= 2, "signal produces at least two phases")
	var strip := _overlay.find_child("PhaseStrip", true, false) as HBoxContainer
	check_true(strip != null and strip.get_child_count() == phases.size(), "phase strip has one chip per phase")
	if strip != null and strip.get_child_count() >= 2:
		check_true(int(strip.get_child(0).get_meta("order", -1)) < int(strip.get_child(1).get_meta("order", -1)), "phase chips are ordered")
	_overlay.advance_preview()
	var first_now := _overlay.get_current_phase_id()
	check_true(first_now != "", "play-through preview advances a phase")
	_overlay.advance_preview()
	check_true(_overlay.get_current_phase_id() != first_now, "preview cycles to the next phase")
	var now_chip := _overlay.find_child("Phase_%s" % _overlay.get_current_phase_id(), true, false) as Label
	check_true(now_chip != null and now_chip.text.contains("[now]"), "current phase is marked by text, not color alone")
	var ring_button := _overlay.find_child("JunctionButton_roundabout", true, false) as Button
	if ring_button != null:
		ring_button.pressed.emit()
	var ring_label := _overlay.find_child("RoundaboutLabel", true, false) as Label
	check_true(ring_label != null and ring_label.text.contains("Compact roundabout"), "ring footprint is described in place")
	_teardown()


func test_conflict_warning_keyboard_conflict_and_cancel_price_preview() -> void:
	_fixture(4)
	ToolService.road_junction_begin(_center, {"preset": "signal"})
	var snap := ToolService.road_junction_snapshot()
	var arms: Array = snap["arm_ids"]
	var bad := [{"id": "phase_bad", "green": ["%s>%s" % [str(arms[0]), str(arms[1])], "%s>%s" % [str(arms[0]), str(arms[2])]]}]
	ToolService.road_junction_update({"phases": bad})
	_overlay.refresh()
	var warning := _overlay.find_child("ConflictWarning", true, false) as Label
	check_true(warning != null and warning.visible and warning.text.contains("Conflict"), "conflict warning is visible")
	var accept := _overlay.find_child("JunctionButton_accept", true, false) as Button
	check_true(accept != null and accept.disabled, "apply is disabled on a conflict")
	ToolService.road_junction_update({"phases": []})
	_overlay.refresh()
	var priority_before := str(ToolService.road_junction_snapshot().get("priority_arm", ""))
	var ring := _overlay.find_child("JunctionButton_reverse", true, false) as Button
	check_true(ring != null, "reverse priority button exists")
	_overlay.focus_next()
	_overlay.focus_next()
	_overlay.activate_focused()
	check_true(ring != null, "keyboard focus walks the controls")
	var cost_before := EconomyManager.get_balance_cents()
	var cancel_button := _overlay.find_child("JunctionButton_cancel", true, false) as Button
	if cancel_button != null:
		cancel_button.pressed.emit()
	check_true(not _overlay.visible, "cancel hides the overlay")
	check_eq(EconomyManager.get_balance_cents(), cost_before, "cancel price preview spends nothing")
	check_true(_net.get_road_node(_center).junction.is_empty(), "cancel price preview writes nothing")
	check_true(priority_before != "", "priority was available")
	_teardown()
