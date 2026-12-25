extends "res://tests/TestCase.gd"
## RB6.2 R: candidate arms, movement IDs, crossings and ring conversion without redrawing arms.

var _net: RoadNetwork


func _profile(sidewalk: float = 1.5) -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb6_2"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = sidewalk
	p.sidewalk_r = sidewalk
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.sanitise()
	p.recompute_cost()
	return p


func _four_way() -> StringName:
	_net = RoadNetwork.new()
	var c := _net.add_node(Vector3.ZERO)
	for raw_offset in [Vector3(-60, 0, 0), Vector3(60, 0, 0), Vector3(0, 0, 60), Vector3(0, 0, -60)]:
		var offset: Vector3 = raw_offset
		var other := _net.add_node(offset)
		_net.add_segment(c.id, other.id, _profile())
	return c.id


func _t_junction() -> StringName:
	_net = RoadNetwork.new()
	var c := _net.add_node(Vector3.ZERO)
	for raw_offset in [Vector3(-60, 0, 0), Vector3(60, 0, 0), Vector3(0, 0, 60)]:
		var offset: Vector3 = raw_offset
		var other := _net.add_node(offset)
		_net.add_segment(c.id, other.id, _profile())
	return c.id


func test_arms_and_movements_for_t_and_four_way() -> void:
	var t_id := _t_junction()
	var t_plan := RoadJunctionEdit.plan(_net, t_id, {})
	check_eq((t_plan["arms"] as Array).size(), 3, "T has three candidate arms")
	check_eq((t_plan["movements"] as Array).size(), 6, "T has six non-U-turn movements")
	check_eq((t_plan["crossings"] as Array).size(), 2, "T has two pedestrian crossings")
	for raw in t_plan["movements"]:
		var m: Dictionary = raw
		check_true(str(m["id"]).contains(">"), "movement ID joins two arm IDs")
		check_true(["straight", "left", "right"].has(str(m["turn"])), "turn class is known")
	var four_id := _four_way()
	var four_plan := RoadJunctionEdit.plan(_net, four_id, {})
	check_eq((four_plan["movements"] as Array).size(), 12, "four-way has twelve movements")
	check_eq((four_plan["crossings"] as Array).size(), 4, "four-way has four crossings")
	check_eq((four_plan["movement_ids"] as Array).size(), 12, "movement IDs are published")
	check_eq((four_plan["crossing_ids"] as Array).size(), 4, "crossing IDs are published")
	check_true(not (four_plan["arms"] as Array).is_empty() and (four_plan["arms"][0] as Dictionary).has("bearing_deg"), "arms expose bearings")


func test_moved_arm_keeps_automatic_plan_and_manual_key() -> void:
	_net = RoadNetwork.new()
	var c := _net.add_node(Vector3.ZERO)
	var west := _net.add_node(Vector3(-50, 0, 0))
	var east := _net.add_node(Vector3(50, 0, 0))
	var south := _net.add_node(Vector3(0, 0, 50))
	var s1 := _net.add_segment(c.id, west.id, _profile())
	_net.add_segment(c.id, east.id, _profile())
	var s3 := _net.add_segment(c.id, south.id, _profile())
	var before := RoadJunctionEdit.plan(_net, c.id, {})
	var manual := {"%s>%s" % [str(s1.id), str(s3.id)]: true}
	var seeded := RoadJunctionEdit.plan(_net, c.id, {"manual_turns": manual})
	check_true(bool(RoadJunctionEdit.apply_plan(_net, seeded)["ok"]), "manual seed applies")
	_capture(c.id, s3.id, Vector3(35, 0, 42))
	var moved := RoadJunctionEdit.plan(_net, c.id, {})
	check_true(bool(moved["ok"]) and not bool(moved["blocked"]), "moved arm still plans automatically")
	check_true((moved["preserved_manual"] as Array).has("%s>%s" % [str(s1.id), str(s3.id)]), "manual key survives arm move")
	var arm_before: Dictionary = {}
	for raw in before["arms"]:
		if str((raw as Dictionary)["id"]) == str(s3.id):
			arm_before = raw
	var arm_after: Dictionary = {}
	for raw in moved["arms"]:
		if str((raw as Dictionary)["id"]) == str(s3.id):
			arm_after = raw
	check_true(absf(float(arm_before["bearing_deg"]) - float(arm_after["bearing_deg"])) > 5.0, "arm bearing follows the moved endpoint")


func _capture(center_id: StringName, segment_id: StringName, position: Vector3) -> void:
	var seg := _net.get_segment(segment_id)
	if seg == null:
		return
	var other: StringName = seg.get_other_node_id(center_id)
	var state := _net.capture_state()
	for raw in state["nodes"]:
		var row: Dictionary = raw
		if str(row["id"]) == str(other):
			row["pos"] = [position.x, position.y, position.z]
	for raw in state["segments"]:
		var srow: Dictionary = raw
		if str(srow["id"]) == str(segment_id):
			var points: PackedVector3Array = srow["points"]
			if points.size() >= 2:
				points[points.size() - 1] = position
				srow["points"] = points
	_net.apply_state(state)


func test_ring_conversion_costs_more_and_stays_compact() -> void:
	var c_id := _four_way()
	var auto_plan := RoadJunctionEdit.plan(_net, c_id, {"preset": "auto"})
	var ring_plan := RoadJunctionEdit.plan(_net, c_id, {"preset": "roundabout", "ring_radius_m": 11.0})
	check_true(bool(ring_plan["ok"]) and not bool(ring_plan["blocked"]), "ring conversion plans")
	check_true(bool(ring_plan["roundabout"]), "ring flag is set")
	check_almost(float(ring_plan["ring_radius_m"]), 11.0, 0.001, "ring radius is kept")
	check_true(int(ring_plan["price_cents"]) > int(auto_plan["price_cents"]), "ring costs more than automatic")
	check_true((ring_plan["phases"] as Array).is_empty(), "ring has no signal phases")
	check_eq((ring_plan["movements"] as Array).size(), (auto_plan["movements"] as Array).size(), "ring keeps the same arms and turns")
	check_almost(float(RoadJunctionEdit.plan(_net, c_id, {"preset": "roundabout", "ring_radius_m": 100.0})["ring_radius_m"]), 18.0, 0.001, "ring radius clamps to the compact limit")
