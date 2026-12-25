extends "res://tests/TestCase.gd"
## RB7.2 V: deterministic queue, spillback and cause measurement.

var _state: Dictionary = {}


func _profile(lanes: int = 1) -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb7_v"
	p.lane_fwd = lanes
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.sanitise()
	p.recompute_cost()
	return p


func _fixture() -> void:
	var net := RoadNetwork.new()
	var a := net.add_node(Vector3(-60, 0, 0))
	var b := net.add_node(Vector3.ZERO)
	var c := net.add_node(Vector3(60, 0, 0))
	net.add_segment(a.id, b.id, _profile())
	net.add_segment(b.id, c.id, _profile())
	_state = net.capture_state()
	net.free()


func _schedule(vph: float) -> Dictionary:
	return {"version": 1, "seed": 5, "demand_id": "rb7_v", "pairs": [{"id": "p", "from": &"seg_1_start", "to": &"seg_2_end", "vph": vph, "vehicle_class": "car", "release_tick": 0, "free_flow_s": 0.0}]}


func test_high_demand_creates_queue_and_spillback_with_cause() -> void:
	_fixture()
	# Use the actual node ids from the state so the route resolves.
	var a := StringName(str((_state["nodes"] as Array)[0]["id"]))
	var c := StringName(str((_state["nodes"] as Array)[2]["id"]))
	var schedule := {"version": 1, "seed": 5, "demand_id": "rb7_v", "pairs": [{"id": "p", "from": a, "to": c, "vph": 6000.0, "vehicle_class": "car", "release_tick": 0, "free_flow_s": 0.0}]}
	var run := TrafficTrial.simulate(_state, schedule, 20)
	var summary: Dictionary = run["summary"]
	check_eq(int(summary.get("trips_added", 0)), 1, "trip route resolves")
	var worst: Dictionary = summary.get("worst_queue", {})
	check_true(float(worst.get("queue_m", 0.0)) > 0.0, "high demand creates a queue")
	check_true(float(worst.get("spillback_m", 0.0)) > 0.0, "high demand spills back")
	check_true(str(worst.get("cause", "")) != "", "queue names its cause")
	var queues: Array = run["queues"]
	check_true(queues.size() == 2, "both segments report queue rows")
	if queues.size() == 2:
		check_true(float((queues[0] as Dictionary)["queue_m"]) >= float((queues[1] as Dictionary)["queue_m"]), "queues are sorted worst first")


func test_low_demand_is_cheaper_and_repeats_exactly() -> void:
	_fixture()
	var a := StringName(str((_state["nodes"] as Array)[0]["id"]))
	var c := StringName(str((_state["nodes"] as Array)[2]["id"]))
	var low := {"version": 1, "seed": 5, "demand_id": "low", "pairs": [{"id": "p", "from": a, "to": c, "vph": 100.0}]}
	var high := {"version": 1, "seed": 5, "demand_id": "high", "pairs": [{"id": "p", "from": a, "to": c, "vph": 5000.0}]}
	var low_a: Dictionary = TrafficTrial.simulate(_state, low, 20)["summary"]
	var low_b: Dictionary = TrafficTrial.simulate(_state, low, 20)["summary"]
	check_eq(low_a, low_b, "same inputs give identical summaries")
	var high_summary: Dictionary = TrafficTrial.simulate(_state, high, 20)["summary"]
	check_true(int(low_a["score_cents"]) < int(high_summary["score_cents"]), "lower demand has a lower score")
	check_true(float(low_a["total_delay_s"]) <= float(high_summary["total_delay_s"]), "lower demand has no more delay")


func test_junction_record_changes_delay_factor_in_simulation() -> void:
	_fixture()
	var a := StringName(str((_state["nodes"] as Array)[0]["id"]))
	var c := StringName(str((_state["nodes"] as Array)[2]["id"]))
	var schedule := {"version": 1, "seed": 5, "demand_id": "j", "pairs": [{"id": "p", "from": a, "to": c, "vph": 3000.0}]}
	var auto_run := TrafficTrial.simulate(_state, schedule, 20)
	var ring_state := _state.duplicate(true)
	var mid := StringName(str((_state["nodes"] as Array)[1]["id"]))
	for raw in ring_state["nodes"]:
		var row: Dictionary = raw
		if StringName(str(row["id"])) == mid:
			row["junction"] = {"preset": "roundabout", "roundabout": true, "ring_radius_m": 9.0, "stop_line_m": 4.0, "phases": [], "manual_turns": {}}
	var ring_run := TrafficTrial.simulate(ring_state, schedule, 20)
	check_true(float(ring_run["summary"]["total_delay_s"]) < float(auto_run["summary"]["total_delay_s"]), "roundabout record cuts measured crossing delay")
	check_true(str(ring_run["summary"]["worst_queue"]["cause"]).contains("roundabout") or str(ring_run["summary"]["worst_queue"]["cause"]) == "capacity", "roundabout cause is visible")
	var signal_state := _state.duplicate(true)
	for raw in signal_state["nodes"]:
		var row2: Dictionary = raw
		if StringName(str(row2["id"])) == mid:
			row2["junction"] = {"preset": "signal", "phases": [{"id": "main", "green": ["x"], "duration_s": 30.0}, {"id": "minor", "green": ["y"], "duration_s": 10.0}], "stop_line_m": 4.0, "manual_turns": {}}
	var signal_run := TrafficTrial.simulate(signal_state, schedule, 20)
	check_true(float(signal_run["summary"]["total_delay_s"]) > float(auto_run["summary"]["total_delay_s"]), "short signal green share increases measured delay")


func test_deleted_endpoint_is_reported_missing() -> void:
	_fixture()
	var schedule := {"version": 1, "seed": 5, "demand_id": "gone", "pairs": [{"id": "p", "from": &"gone_a", "to": &"gone_c", "vph": 400.0}]}
	var validation := TrafficTrial.validate_schedule(_state, schedule)
	check_false(bool(validation["ok"]), "deleted endpoint schedule is invalid")
	check_true((validation["missing"] as Array).has("p"), "missing pair is named")
	check_eq((schedule["pairs"] as Array).size(), 1, "schedule trip total stays constant")
