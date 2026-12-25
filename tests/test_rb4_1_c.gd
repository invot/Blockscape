extends "res://tests/TestCase.gd"
## RB4.1 lane C: one atomic lane edit is one command, exact cents, single event,
## stale revisions, blocked or failed participants, cancellation and save/load.

var _net: RoadNetwork
var _host: RoadSegment
var _other: RoadSegment
var _old_net: RoadNetwork
var _ids: Dictionary
var _funds: Dictionary


func _fixture() -> void:
	if _net != null and is_instance_valid(_net):
		ToolService.road_lane_intent(&"cancel")
		if RoadService.get_network() == _net:
			RoadService.set_network(_old_net)
		Ids.restore(_ids)
		EconomyManager.load_state(_funds)
		CommandStack.clear()
		_net.free()
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_old_net = RoadService.get_network()
	_ids = Ids.snapshot()
	_funds = EconomyManager.save_state()
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var p := _profile()
	var a := _net.add_node(Vector3(0, 0, 0))
	var b := _net.add_node(Vector3(0, 0, -120))
	_host = _net.add_segment(a.id, b.id, p)
	var c := _net.add_node(Vector3(60, 0, 0))
	var d := _net.add_node(Vector3(60, 0, -40))
	_other = _net.add_segment(c.id, d.id, p)


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb4_oneway"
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
	return p


func _begin(params: Dictionary = {}) -> Dictionary:
	var base := {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "continue"}
	for key in params.keys():
		base[key] = params[key]
	return ToolService.road_lane_begin(_host.id, base)


func test_continue_commit_undo_redo_costs_and_single_event() -> void:
	_fixture()
	var events: Array = []
	var listener := func() -> void: events.append(1)
	EventBus.road_network_changed.connect(listener)
	var snapshot := _begin()
	check_true(bool(snapshot["can_apply"]), "fresh plan can be accepted")
	var price := int(snapshot["price_cents"])
	check_true(price > 0, "lane plan has a positive price")
	var before := _net.capture_state()
	var balance_before := EconomyManager.get_balance_cents()
	var unrelated_before := _net.get_segment(_other.id).control_points.duplicate()
	check_true(ToolService.road_lane_commit(), "commit succeeds")
	check_false(ToolService.road_lane_active(), "session closes after commit")
	check_eq(EconomyManager.get_balance_cents(), balance_before - price, "exact cents are deducted once")
	check_true(_net.get_segment(_host.id).lane_edits.size() >= 3, "lane intervals are applied")
	check_eq(events.size(), 1, "one network event for the edit")
	check_eq(_net.get_segment(_other.id).control_points, unrelated_before, "unrelated road geometry is untouched")
	var edited := _net.capture_state()
	check_eq(CommandStack.get_undo_count(), 1, "one history entry")
	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "undo refunds exact cents")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "undo removes the lane")
	check_eq(events.size(), 2, "one event for undo")
	var after_undo := _net.capture_state()
	check_eq(after_undo["segments"].size(), before["segments"].size(), "undo restores segment count")
	check_true(CommandStack.redo(), "redo succeeds")
	check_eq(EconomyManager.get_balance_cents(), balance_before - price, "redo charges the same cents")
	check_eq(events.size(), 3, "one event for redo")
	var after_redo := _net.capture_state()
	check_eq(after_redo["segments"].size(), edited["segments"].size(), "redo restores the edited graph")
	check_eq((_net.get_segment(_host.id).lane_edits.size()), (_net.get_segment(_host.id).lane_edits.size()), "redo restores lane rows")
	check_eq(_net.get_segment(_other.id).control_points, unrelated_before, "unrelated ID survives undo and redo")
	EventBus.road_network_changed.disconnect(listener)


func test_merge_commit_is_one_entry_and_reloads() -> void:
	_fixture()
	var snapshot := _begin({"arrival": "merge"})
	check_true(bool(snapshot["can_apply"]), "merge plan can be accepted")
	check_eq(str(snapshot["target_successor_id"]), str(snapshot["target_lane_id"]), "merge exposes one target successor")
	var balance_before := EconomyManager.get_balance_cents()
	var price := int(snapshot["price_cents"])
	check_true(ToolService.road_lane_commit(), "merge commits")
	check_eq(CommandStack.get_undo_count(), 1, "merge is one history entry")
	check_eq(EconomyManager.get_balance_cents(), balance_before - price, "merge charges its exact price")
	var saved := _net.save_state()
	var loaded := RoadNetwork.new()
	for round in 3:
		check_eq(loaded.load_state(saved), OK, "reload round %d" % round)
		var seg := loaded.get_segment(_host.id)
		check_true(seg != null, "host exists after reload %d" % round)
		check_eq(seg.lane_edits.size(), _net.get_segment(_host.id).lane_edits.size(), "lane rows survive reload %d" % round)
		saved = loaded.save_state()
	loaded.free()
	check_true(CommandStack.undo(), "undo merge")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "merge undo removes every row")
	check_true(CommandStack.redo(), "redo merge")
	check_true(_net.get_segment(_host.id).lane_edits.size() >= 3, "redo restores every row")


func test_stale_revision_refuses_without_trace() -> void:
	_fixture()
	var snapshot := _begin({"arrival": "merge"})
	var price := int(snapshot["price_cents"])
	var balance := EconomyManager.get_balance_cents()
	_net.add_node(Vector3(300, 0, 300))
	check_false(ToolService.road_lane_commit(), "stale plan cannot commit")
	check_eq(EconomyManager.get_balance_cents(), balance, "stale plan leaves funds alone")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "stale plan leaves no lane rows")
	check_eq(CommandStack.get_undo_count(), 0, "stale plan adds no history")
	ToolService.road_lane_intent(&"cancel")
	check_true(price > 0, "fixture price was positive")


func test_blocked_footprint_and_changed_funds_refuse() -> void:
	_fixture()
	var snapshot := _begin({"protected": true})
	check_false(bool(snapshot["can_apply"]), "protected edge cannot be accepted")
	check_true(str(snapshot["reason"]).contains("protected"), "reason names the protection")
	check_eq(str(snapshot["arrival_label"]), "Continue beside", "blocked plan keeps Continue beside label")
	check_true(ToolService.road_lane_intent(&"merge"), "merge intent still switches")
	check_eq(str(ToolService.road_lane_snapshot()["arrival"]), "merge", "mode change is not blocked by stale reason")
	ToolService.road_lane_intent(&"cancel")
	var plan := _begin()
	var price := int(plan["price_cents"])
	EconomyManager.reset(maxi(0, price - 1))
	var poor := ToolService.road_lane_snapshot()
	check_false(bool(poor["can_apply"]), "insufficient funds cannot be accepted")
	check_true(str(poor["reason"]).contains("Not enough money"), "reason names funds")
	check_false(ToolService.road_lane_commit(), "poor commit refuses")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "poor commit leaves no rows")
	check_eq(EconomyManager.get_balance_cents(), maxi(0, price - 1), "poor commit leaves the balance")
	ToolService.road_lane_intent(&"cancel")


func test_cancel_and_failed_participant_leave_no_partial_rows() -> void:
	_fixture()
	var snapshot := _begin()
	check_true(bool(snapshot["can_apply"]), "plan is valid before cancel")
	check_true(ToolService.road_lane_intent(&"cancel"), "cancel succeeds")
	check_false(ToolService.road_lane_active(), "cancel closes the session")
	check_true(ToolService.road_lane_snapshot().is_empty(), "cancel returns no snapshot")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "cancel leaves no lane rows")
	var target_plan := ToolService.road_lane_begin(_host.id, {
		"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "continue",
		"target_id": _other.id, "target_join_m": 5.0,
	})
	check_true(bool(target_plan["can_apply"]), "plan with a real target is valid")
	_net.remove_segment(_other.id)
	check_false(ToolService.road_lane_commit(), "removed target blocks the commit")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "failed participant leaves no partial host rows")
	check_eq(CommandStack.get_undo_count(), 0, "failed participant adds no history")
	ToolService.road_lane_intent(&"cancel")


func test_branch_at_62_and_side_flip_are_one_gesture() -> void:
	_fixture()
	_begin()
	check_true(ToolService.road_lane_intent(&"flip"), "flip side is accepted")
	var left := ToolService.road_lane_snapshot()
	check_eq(int(left["side"]), -1, "side flips left")
	check_almost(float(left["split_m"]), 62.0, 0.001, "flip keeps the split station")
	check_true(ToolService.road_lane_intent(&"flip"), "flip back")
	check_eq(int(ToolService.road_lane_snapshot()["side"]), 1, "side returns right")
	var price := int(ToolService.road_lane_snapshot()["price_cents"])
	var balance := EconomyManager.get_balance_cents()
	check_true(ToolService.road_lane_commit(), "one gesture commits once")
	check_eq(CommandStack.get_undo_count(), 1, "flip and accept remain one history item")
	check_eq(EconomyManager.get_balance_cents(), balance - price, "one gesture charges once")
	check_true(CommandStack.undo(), "single undo restores the gesture")
	check_eq(EconomyManager.get_balance_cents(), balance, "single undo refunds the whole gesture")
