extends "res://tests/TestCase.gd"
## RB4.2 lane R: one-way profiles, entry tapers, Continue beside, Merge into lane,
## pinned split samples, curved hosts, insufficient room and split remapping.

var _net: RoadNetwork
var _host: RoadSegment
var _oneway: RoadProfile


func _fixture() -> void:
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	RoadService.set_network(null)
	_oneway = _one_way()
	_net = RoadNetwork.new()
	var a := _net.add_node(Vector3(0, 0, 0))
	var b := _net.add_node(Vector3(0, 0, -120))
	_host = _net.add_segment(a.id, b.id, _oneway)
	RoadService.set_network(_net)


func _one_way() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb4_oneway"
	p.display_name = "One-way test"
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


func _proxy() -> void:
	if RoadService.get_network() != _net:
		RoadService.set_network(_net)


func _samples_in(samples: Array, part: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in samples:
		if str((raw as Dictionary).get("part", "")) == part:
			out.append(raw)
	return out


func test_legacy_profile_keeps_two_way_defaults() -> void:
	_fixture()
	var street := RoadProfile.new()
	street.profile_id = &"legacy"
	street.sanitise()
	check_eq(street.one_way, 0, "a new profile is two-way")
	check_eq(street.lane_fwd, 1, "legacy forward lane stays")
	check_eq(street.lane_back, 1, "legacy backward lane stays")
	check_eq(street.to_dict().has("one_way"), false, "legacy rows do not write one_way")
	var loaded := RoadProfile.from_dict(street.to_dict())
	check_eq(loaded.one_way, 0, "legacy rows load as two-way")
	check_eq(loaded.signature(), street.signature(), "legacy signature is stable")


func test_one_way_profile_round_trip_and_direction() -> void:
	_fixture()
	check_eq(_oneway.one_way, 1, "forward-only flag survives sanitise")
	check_eq(_oneway.lane_fwd, 1, "forward lane remains")
	check_eq(_oneway.lane_back, 0, "backward count is zero")
	check_almost(_oneway.get_total_width(), 3.4, 0.001, "only one carriageway remains")
	var dict := _oneway.to_dict()
	check_eq(int(dict.get("one_way", 0)), 1, "one_way is saved")
	var loaded := RoadProfile.from_dict(dict)
	check_eq(loaded.one_way, 1, "one_way reloads")
	check_eq(loaded.lane_back, 0, "zero backward lane survives reload")
	check_true(loaded.signature() != RoadProfile.new().signature(), "one-way signature differs from a two-way street")
	var back := _one_way()
	back.one_way = -1
	back.lane_fwd = 1
	back.lane_back = 1
	back.sanitise()
	check_eq(back.lane_fwd, 0, "backward-only clears forward lanes")
	check_eq(back.lane_back, 1, "backward-only keeps its lane")


func test_entry_taper_and_end_fill_fixture() -> void:
	_fixture()
	_proxy()
	var plan := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	check_true(bool(plan["ok"]), "the 20..96 fixture plans")
	check_almost(float(plan["entry_end_m"]), 37.0, 0.001, "17 m entry taper ends at 37 m")
	check_almost(float(plan["taper_in_m"]), 17.0, 0.001, "default taper length is 17 m")
	check_eq(int(plan["side"]), 1, "right side")
	check_almost(float(plan["offset_m"]), 3.4, 0.001, "two 3.4 m lane centres are 3.4 m apart")
	var roles := {}
	for raw in plan["lanes"]:
		roles[str((raw as Dictionary)["role"])] = true
	check_true(roles.has("entry"), "entry interval exists")
	check_true(roles.has("full"), "full interval exists")
	check_true(roles.has("end_fill"), "end fill interval exists")
	var entry: Array[Dictionary] = []
	for raw in plan["lanes"]:
		if str((raw as Dictionary)["role"]) == "entry":
			entry.append(raw)
	check_almost(float(entry[0]["width_from"]), 0.0, 0.001, "entry starts at zero width")
	check_almost(float(entry[0]["width_to"]), 3.4, 0.001, "entry reaches the lane width")
	check_true(int(plan["price_cents"]) > 0, "cost is positive integer cents")
	check_eq(int(plan["price_cents"]), int(round(float(plan["price_cents"]))), "price is exact cents")
	var samples: Array = plan["samples"]
	var mid: Dictionary = {}
	for raw in samples:
		var sample: Dictionary = raw
		if float(sample["station_m"]) >= 40.0 and float(sample["station_m"]) <= 50.0:
			mid = sample
			break
	check_false(mid.is_empty(), "a sample exists in the full lane")
	if not mid.is_empty():
		var right: Vector2 = mid["right"]
		var center: Vector2 = mid["center"]
		check_almost(center.x, right.x * 3.4, 0.01, "centre follows the host offset")
		check_almost(float(mid["width"]), 3.4, 0.001, "full width is exact")
		check_almost(center.distance_to((center - right * 1.7)), 1.7, 0.001, "inner edge sits on the lane boundary")


func test_branch_at_62_continue_beside_keeps_parallel_approach() -> void:
	_fixture()
	_proxy()
	var plan := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "continue"})
	check_true(bool(plan["ok"]), "branch at 62 plans")
	check_almost(float(plan["split_m"]), 62.0, 0.001, "split marker is at 62 m")
	check_true(bool(plan["has_branch"]), "branch flag is set")
	var split_xz := Vector2(3.4, -62.0)
	check_almost((plan["split_point"] as Vector2).distance_to(split_xz), 0.0, 0.01, "split point is the exact offset point at 62 m")
	check_almost((plan["split_tangent"] as Vector2).dot(Vector2(0, -1)), 1.0, 0.001, "split tangent matches the host")
	check_ne(plan["branch_lane_id"], plan["continue_lane_id"], "Continue beside has two distinct lane IDs")
	var approach: Array[Dictionary] = _samples_in(plan["samples"], "approach")
	check_true(approach.size() >= 10, "approach has samples through the marker")
	for sample in approach:
		check_almost((sample["center"] as Vector2).x, 3.4, 0.01, "parallel approach keeps the lateral offset")
		check_almost((sample["tangent"] as Vector2).dot(Vector2(0, -1)), 1.0, 0.001, "approach stays parallel to the host")
		var station := float(sample["station_m"])
		if station >= 37.0:
			check_almost(float(sample["width"]), 3.4, 0.001, "full parallel width after the entry taper")
	var outgoing: Array[Dictionary] = _samples_in(plan["samples"], "outgoing")
	check_true(outgoing.size() >= 3, "outgoing branch has samples")
	if not outgoing.is_empty():
		var first := outgoing[0]
		check_almost((first["center"] as Vector2).distance_to(plan["split_point"]), 0.0, 0.05, "first outgoing sample equals the split point")
		check_almost((first["tangent"] as Vector2).dot(plan["split_tangent"]), 1.0, 0.01, "outgoing starts tangent to the host")
		check_almost(float(first["width"]), 3.4, 0.001, "branch starts at full width")
	var roles := {}
	for raw in plan["lanes"]:
		roles[str((raw as Dictionary)["role"])] = true
	check_true(roles.has("branch"), "branch lane strip exists")
	check_true(roles.has("continue"), "Continue beside downstream strip exists")


func test_pin_earlier_samples_when_destination_changes() -> void:
	_fixture()
	_proxy()
	var a := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "merge"})
	var b := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 84.0, "branch_m": 62.0, "side": 1, "arrival": "merge"})
	check_true(bool(a["ok"]) and bool(b["ok"]), "both destinations plan")
	var before_a := _samples_in(a["samples"], "approach")
	var before_b := _samples_in(b["samples"], "approach")
	check_true(before_a.size() >= before_b.size(), "shorter destination keeps at least the approach samples")
	for i in mini(before_a.size(), before_b.size()):
		check_almost((before_a[i]["center"] as Vector2).distance_to(before_b[i]["center"]), 0.0, 0.001, "sample %d position is pinned" % i)
		check_almost((before_a[i]["tangent"] as Vector2).dot(before_b[i]["tangent"]), 1.0, 0.0001, "sample %d tangent is pinned" % i)
		check_almost(float(before_a[i]["width"]), float(before_b[i]["width"]), 0.001, "sample %d width is pinned" % i)


func test_merge_into_lane_narrows_only_the_added_strip() -> void:
	_fixture()
	_proxy()
	var plan := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "merge"})
	check_true(bool(plan["ok"]), "merge at 62 plans")
	check_eq(str(plan["arrival"]), "merge", "arrival is an explicit merge")
	check_almost(float(plan["parallel_end_m"]), 79.0, 0.001, "parallel run ends 17 m before the tip")
	check_eq(plan["target_successor_id"], plan["target_lane_id"], "single target successor past the merge")
	var merges: Array[Dictionary] = []
	for raw in plan["lanes"]:
		if str((raw as Dictionary)["role"]) == "merge":
			merges.append(raw)
	check_eq(merges.size(), 1, "one merge taper strip")
	if not merges.is_empty():
		var row := merges[0]
		check_almost(float(row["width_from"]), 3.4, 0.001, "merge starts at full added width")
		check_almost(float(row["width_to"]), 0.0, 0.001, "merge narrows the added strip to zero")
		check_eq(row["successor_lane_id"], plan["target_lane_id"], "merge returns to the target lane ID")
		check_true(float(row["offset_to_m"]) < float(row["offset_from_m"]), "outer edge moves inward to the receiving lane edge")
	var outgoing: Array[Dictionary] = _samples_in(plan["samples"], "outgoing")
	var widths: Array[float] = []
	for sample in outgoing:
		widths.append(float(sample["width"]))
	check_true(widths.size() >= 2, "outgoing taper has samples")
	if widths.size() >= 2:
		check_true(widths[widths.size() - 1] <= widths[0] + 0.001, "width does not grow through the merge")
		check_true(widths[widths.size() - 1] <= 0.01, "width reaches zero at the taper tip")


func test_both_sides_and_zero_interior_overlap() -> void:
	_fixture()
	_proxy()
	for side in [1, -1]:
		var plan := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "side": side, "arrival": "continue"})
		check_true(bool(plan["ok"]), "side %d plans" % side)
		check_eq(int(plan["side"]), side, "side is recorded")
		check_almost(float(plan["offset_m"]), float(side) * 3.4, 0.001, "side %d centre offset" % side)
	var existing_center := RoadLaneEdit.existing_lane_center(_oneway, 1)
	check_almost(existing_center, 0.0, 0.001, "one-way lane centre is the host centre")
	var sum_half := (RoadLaneEdit.existing_lane_width(_oneway) + RoadLaneEdit.lane_width_for(_host)) * 0.5
	check_almost(float(RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1})["offset_m"]) - existing_center, sum_half, 0.001, "centres are half the sum of widths apart")


func test_reject_insufficient_room_without_moving_split_or_mode() -> void:
	_fixture()
	_proxy()
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "continue"})
	var before := ToolService.road_lane_snapshot()
	check_true(ToolService.road_lane_intent(&"merge"), "merge intent is accepted")
	ToolService.road_lane_update({"end_m": 75.0})
	var snap := ToolService.road_lane_snapshot()
	check_true(str(snap["reason"]).contains("Needs 9 m more"), "reason names the missing 9 m")
	check_almost(float(snap["split_m"]), 62.0, 0.001, "rejected target does not move the split")
	check_eq(str(snap["arrival"]), "merge", "rejected target does not change the mode")
	check_eq(int(snap["side"]), int(before["side"]), "rejected target keeps the side")
	check_false(bool(snap["can_apply"]), "blocked plan cannot be accepted")
	ToolService.road_lane_intent(&"cancel")


func test_curved_host_keeps_split_tangent_and_offset() -> void:
	_fixture()
	var curvy := RoadNetwork.new()
	RoadService.set_network(curvy)
	var a := curvy.add_node(Vector3(0, 0, 0))
	var b := curvy.add_node(Vector3(30, 0, -118))
	var pts := PackedVector3Array()
	for i in 25:
		var t := float(i) / 24.0
		pts.append(Vector3(30.0 * t * t, 0, -118.0 * t))
	var seg := curvy.add_segment(a.id, b.id, _oneway, pts)
	seg.is_curve = true
	check_true(seg.is_curve, "fixture is curved")
	var plan := RoadLaneEdit.plan(curvy, seg.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": -1, "arrival": "continue"})
	check_true(bool(plan["ok"]), "curved host branch plans")
	var frame := RoadLaneEdit.frame_at(seg, 62.0)
	check_almost((plan["split_point"] as Vector2).distance_to(RoadLaneEdit._offset_point(frame, float(plan["offset_m"]))), 0.0, 0.05, "split sits on the curved offset")
	var tangent_dot := (plan["split_tangent"] as Vector2).dot(frame["tangent"] as Vector2)
	check_almost(tangent_dot, 1.0, 0.001, "split tangent follows the curved host")
	var approach := _samples_in(plan["samples"], "approach")
	var moved := false
	for sample in approach:
		if float(sample["station_m"]) <= 61.0:
			var expected := RoadLaneEdit.frame_at(seg, float(sample["station_m"]))
			var want := RoadLaneEdit._offset_point(expected, float(plan["offset_m"]))
			check_almost((sample["center"] as Vector2).distance_to(want), 0.0, 0.05, "approach stays on the curved offset")
			if absf(want.x) > 0.1:
				moved = true
	check_true(moved, "fixture actually bends")
	var outgoing := _samples_in(plan["samples"], "outgoing")
	if not outgoing.is_empty():
		check_almost((outgoing[0]["tangent"] as Vector2).dot(frame["tangent"] as Vector2), 1.0, 0.02, "outgoing starts tangent on the curve")


func test_apply_split_and_reload_preserve_intervals() -> void:
	_fixture()
	_proxy()
	var plan := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "continue"})
	var applied := RoadLaneEdit.apply_plan(_net, plan)
	check_true(bool(applied["ok"]), "plan applies")
	check_true(int(applied["applied"]) >= 3, "all lane intervals applied")
	check_true(_host.lane_edits.size() >= 3, "host carries interval rows")
	var saved := _net.save_state()
	var loaded := RoadNetwork.new()
	check_eq(loaded.load_state(saved), OK, "saved graph loads")
	var loaded_host := loaded.get_segment(_host.id)
	check_true(loaded_host != null, "host reloads")
	check_eq(loaded_host.lane_edits.size(), _host.lane_edits.size(), "lane edits survive save/load")
	var split := _net.split_segment(_host.id, Vector2(0, -40))
	check_true(bool(split["ok"]), "host splits at 40 m")
	var first: RoadSegment = _net.get_segment(split["segment_a"])
	var second: RoadSegment = _net.get_segment(split["segment_b"])
	check_true(first.lane_edits.size() > 0, "first piece keeps intervals")
	check_true(second.lane_edits.size() > 0, "second piece keeps intervals")
	for raw in second.lane_edits:
		var row: Dictionary = raw
		check_true(float(row["from_m"]) >= -0.001, "second piece interval starts inside the piece")
		check_true(float(row["to_m"]) <= second.get_length() + 0.01, "second piece interval ends inside the piece")
	var found_shifted := false
	for raw in second.lane_edits:
		if str((raw as Dictionary).get("role", "")) == "full":
			found_shifted = true
			check_almost(float((raw as Dictionary)["from_m"]), 0.0, 0.51, "full interval starts at the split")
	check_true(found_shifted, "full interval remapped onto the second piece")
	loaded.free()
