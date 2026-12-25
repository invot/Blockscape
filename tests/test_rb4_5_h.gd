extends "res://tests/TestCase.gd"
## RB4.5 lane H: overlay labels, Continue beside vs Merge previews, side flip,
## blocked warning without colour, displaced-bay count, 32 px hit area through I,
## high UI scale, small window, keyboard focus and click-only accept/cancel.

var _net: RoadNetwork
var _host: RoadSegment
var _old_net: RoadNetwork
var _rig: Control = null
var _overlay: RoadLaneOverlay = null


func _setup_rig() -> void:
	var root := get_tree_root()
	check_true(root != null, "tree root exists")
	if root == null:
		return
	_rig = Control.new()
	_rig.name = "Rb4HudRig"
	_rig.size = Vector2(1280, 720)
	root.add_child(_rig)
	_overlay = RoadLaneOverlay.new()
	_overlay.name = "LaneOverlay"
	_rig.add_child(_overlay)
	_overlay.size = Vector2(1280, 720)
	_overlay.set_view_transform(Vector2(500, 500), 4.0)


func _fixture() -> void:
	_teardown()
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_old_net = RoadService.get_network()
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var p := RoadProfile.new()
	p.profile_id = &"rb4_h"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 0.0
	p.sidewalk_r = 0.0
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.one_way = 1
	p.sanitise()
	p.recompute_cost()
	var a := _net.add_node(Vector3(0, 0, 0))
	var b := _net.add_node(Vector3(0, 0, -120))
	_host = _net.add_segment(a.id, b.id, p)
	_setup_rig()
	if _overlay != null:
		_overlay.set_selected(_host.id)
		_overlay.set_view_transform(Vector2(500, 500), 4.0)
		_overlay.refresh()


func _teardown() -> void:
	ToolService.road_lane_intent(&"cancel")
	if _rig != null and is_instance_valid(_rig):
		_rig.free()
	_rig = null
	_overlay = null
	if _net != null and is_instance_valid(_net):
		if RoadService.get_network() == _net:
			RoadService.set_network(_old_net)
		_net.free()
	_net = null


func _button(action: String) -> Button:
	if _overlay == null:
		return null
	return _overlay.find_child("LaneButton_%s" % action, true, false) as Button


func _label_named(prefix: String) -> Label:
	if _overlay == null:
		return null
	for node in _overlay.find_children("*", "Label", true, false):
		var label := node as Label
		if label != null and label.text.begins_with(prefix):
			return label
	return null


func test_overlay_exposes_labels_mode_buttons_and_cost() -> void:
	_fixture()
	if _overlay == null:
		return
	check_true(_overlay.trigger_add_lane(), "Add lane starts a plan")
	var snap := ToolService.road_lane_snapshot()
	check_true(bool(snap.get("active", false)), "lane session is active after Add lane")
	check_true(_button("add") != null and _button("continue") != null and _button("merge") != null, "arrival buttons exist")
	check_true(_button("flip") != null and _button("remove") != null and _button("accept") != null and _button("cancel") != null, "local action buttons exist")
	check_eq(_button("continue").text, "Continue beside", "Continue beside is labelled plainly")
	check_eq(_button("merge").text, "Merge into lane", "Merge into lane is labelled plainly")
	check_eq(_button("add").text, "Add lane", "inspector button is Add lane")
	check_false(_button("add").visible, "Add lane hides while a plan is open")
	check_true(_button("continue").visible and _button("merge").visible and _button("accept").visible, "plan buttons show")
	var arrival := _label_named("Arrival:")
	check_true(arrival != null and arrival.text.contains("Continue beside"), "snapshot defaults to Continue beside")
	var side := _label_named("Side:")
	check_true(side != null and side.text.contains("Right side"), "snapshot starts on the right side")
	var cost := _label_named("Cost:")
	var want_cost := "Cost: %s" % EconomyManager.format_cents(int(snap["price_cents"]))
	check_true(cost != null and cost.text == want_cost, "cost is shown in the district currency")
	check_true(int(snap["price_cents"]) > 0, "cost has a nonzero amount")
	var detail := _label_named("From ")
	check_true(detail != null and detail.text.contains("split 62 m"), "detail names the split station")
	check_true(detail != null and detail.text.contains("taper 17 m"), "detail names the taper")
	check_false(_button("accept").disabled, "valid plan is acceptable")
	check_eq(_button("continue").focus_mode, Control.FOCUS_ALL, "Continue beside is keyboard focusable")
	check_eq(_button("merge").focus_mode, Control.FOCUS_ALL, "Merge into lane is keyboard focusable")
	check_eq(_button("accept").focus_mode, Control.FOCUS_ALL, "Accept is keyboard focusable")


func test_continue_merge_preview_choice_and_flip() -> void:
	_fixture()
	if _overlay == null:
		return
	_overlay.trigger_add_lane()
	_button("merge").pressed.emit()
	var merge_snap := ToolService.road_lane_snapshot()
	check_eq(str(merge_snap["arrival"]), "merge", "Merge button switches arrival")
	check_eq(str(merge_snap["arrival_label"]), "Merge into lane", "merge label wins")
	var arrival := _label_named("Arrival:")
	check_true(arrival != null and arrival.text == "Arrival: Merge into lane", "overlay says Merge into lane")
	var detail := _label_named("From ")
	check_true(detail != null and detail.text.contains("into "), "merge detail names the join target")
	check_false(detail != null and detail.text.contains(str(merge_snap["target_successor_id"])), "merge detail uses a readable name, never a raw id")
	check_true(detail != null and detail.text.contains("lane") or detail.text.contains("street"), "merge detail says where the lane joins")
	_button("continue").pressed.emit()
	check_eq(str(ToolService.road_lane_snapshot()["arrival"]), "continue", "Continue button switches back")
	var cont_detail := _label_named("From ")
	check_true(cont_detail != null and cont_detail.text.contains("joins "), "continue detail names its join target")
	_button("flip").pressed.emit()
	var left := ToolService.road_lane_snapshot()
	check_eq(int(left["side"]), -1, "Flip side moves the lane left")
	var side := _label_named("Side:")
	check_true(side != null and side.text.contains("Left side"), "overlay says Left side")
	check_almost(float(left["split_m"]), 62.0, 0.001, "flip keeps the split station")


func test_blocked_warning_is_not_colour_only_and_disables_accept() -> void:
	_fixture()
	if _overlay == null:
		return
	ToolService.road_lane_begin(_host.id, {
		"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "continue", "protected": true,
	})
	_overlay.refresh()
	var warning := _label_named("!")
	check_true(warning != null, "blocked warning has a text prefix, not colour alone")
	check_true(warning != null and warning.text.contains("protected"), "warning explains why")
	check_true(_button("accept").disabled, "Accept is disabled for a blocked plan")
	# An unavailable plus is drawn with a cross and text reason in the handle data.
	var handles := RoadLaneInput.collect_handles(_net, func(world: Vector3) -> Vector2: return _overlay.project_xz(Vector2(world.x, world.z)), _host.id)
	handles[0]["available"] = false
	handles[0]["reason"] = "Driveway needs 4 m more"
	_overlay.set_handles(handles)
	var only_subdued: Array[Dictionary] = [handles[0]]
	check_false(bool(RoadLaneInput.hit_test(only_subdued, handles[0]["screen"])["hit"]), "subdued unavailable handle cannot be grabbed")
	ToolService.road_lane_intent(&"cancel")
	_overlay.refresh()


func test_displaced_bays_and_high_scale_small_window() -> void:
	_fixture()
	if _overlay == null:
		return
	ToolService.road_lane_begin(_host.id, {
		"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "continue",
		"affected_sites": [{"kind": "bay", "id": "A"}, {"kind": "bay", "id": "B"}],
	})
	_overlay.refresh()
	var bays := _label_named("Displaced bays:")
	check_true(bays != null and bays.text.contains("2"), "displaced bays are counted")
	check_true(bays != null and bays.text.contains("hatched"), "displaced bays are marked for hatching")
	_overlay.set_ui_scale(2.0)
	check_true(_button("accept").custom_minimum_size.y >= 68.0, "high UI scale grows the hit height")
	var title: Label = _overlay.find_children("*", "Label", true, false).filter(func(node: Node) -> bool: return node is Label and (node as Label).text.begins_with("Branch"))[0]
	check_true(title != null and title.get_theme_font_size("font_size") >= 34, "high UI scale grows the title font")
	_overlay.set_ui_scale(1.0)
	_overlay.size = Vector2(420, 300)
	_overlay.set_view_transform(Vector2(210, 180), 1.2)
	_overlay.refresh()
	var panel := _overlay.get_node_or_null("LanePanel") as PanelContainer
	check_true(panel != null, "panel exists in the small window")
	if panel != null:
		check_true(panel.position.x + panel.custom_minimum_size.x <= 420.0, "panel fits a 420 px wide window at normal scale")
		check_true(panel.position.y < 300.0, "panel starts inside a 300 px tall window")
	_overlay.size = Vector2(1280, 720)
	ToolService.road_lane_intent(&"cancel")
	_overlay.refresh()
	check_true(_button("add").visible, "Add lane returns to the inspector after cancel")


func test_hit_area_with_input_module_and_click_only_accept() -> void:
	_fixture()
	if _overlay == null:
		return
	_overlay.trigger_add_lane()
	var project := func(world: Vector3) -> Vector2: return _overlay.project_xz(Vector2(world.x, world.z))
	var handles := RoadLaneInput.collect_handles(_net, project, _host.id)
	check_eq(handles.size(), 6, "six handles come from I for the selected road")
	var h: Dictionary = handles[0]
	var center: Vector2 = h["screen"]
	check_true(bool(RoadLaneInput.hit_test(handles, center + Vector2(31.0, 0.0))["hit"]), "31 px from a plus hits through I")
	check_eq(int(h["screen_radius_px"]), 32, "handles advertise a 32 logical pixel radius")
	_overlay.set_handles(handles)
	_overlay.set_focus_handle(h["id"])
	var balance := EconomyManager.get_balance_cents()
	var closed_count := [0]
	_overlay.closed.connect(func() -> void: closed_count[0] += 1)
	_button("merge").pressed.emit()
	var snap := ToolService.road_lane_snapshot()
	var price := int(snap["price_cents"])
	_button("accept").pressed.emit()
	check_false(ToolService.road_lane_active(), "Accept closes the lane session")
	check_eq(EconomyManager.get_balance_cents(), balance - price, "Accept charges the displayed amount once")
	check_true(_net.get_segment(_host.id).lane_edits.size() >= 3, "Accept applies the lane rows")
	check_eq(closed_count[0], 1, "Accept closes the local editor")
	check_eq(_button("add").visible, true, "Add lane returns after accept")
	_teardown()
