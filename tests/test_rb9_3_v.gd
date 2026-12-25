extends "res://tests/TestCase.gd"
## RB9.3 V: traffic accuracy and replay cost. Exact movement conservation,
## deterministic repeat scores, dynamic re-routing, unserved demand visibility,
## playback independence and exact exit restoration.

func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb9_traffic"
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


func _line() -> Dictionary:
	var net := RoadNetwork.new()
	var a := net.add_node(Vector3(-60, 0, 0))
	var b := net.add_node(Vector3.ZERO)
	var c := net.add_node(Vector3(60, 0, 0))
	var s1 := net.add_segment(a.id, b.id, _profile())
	var s2 := net.add_segment(b.id, c.id, _profile())
	return {"net": net, "a": a.id, "b": b.id, "c": c.id, "s1": s1.id, "s2": s2.id}


func _graph(net: RoadNetwork) -> LaneGraph:
	var graph := LaneGraph.new()
	graph.build(net.get_nodes(), net.get_segments())
	return graph


func test_movement_volume_conserves_every_assigned_trip() -> void:
	var fixture := _line()
	var net: RoadNetwork = fixture["net"]
	var graph := _graph(net)
	var sim := TrafficSim.new()
	sim.setup(graph)
	check_true(sim.add_trip(fixture["a"], fixture["c"], 900.0), "a connected trip is assigned")
	sim.settle()
	check_eq(sim.get_trip_count(), 1, "one trip is stored")
	var route := graph.find_route(fixture["a"], fixture["c"])
	check_true(route.size() >= 2, "route follows both named road segments")
	var conservation_ok := true
	for key in route:
		var edge := graph.get_edge(key)
		var seg_id := StringName(str(edge.get("segment_id", "")))
		var direction := int(edge.get("direction", 0))
		if absf(sim.get_volume(seg_id, direction) - 900.0) > 0.01:
			conservation_ok = false
	check_true(conservation_ok, "every traversed movement carries exactly the trip's 900 vph")
	for seg_id in [fixture["s1"], fixture["s2"]]:
		var total := float(sim.get_volume(seg_id, LaneGraph.DIR_FORWARD)) + float(sim.get_volume(seg_id, LaneGraph.DIR_BACKWARD))
		check_almost(total, 900.0, 0.01, "segment %s carries no phantom capacity or lost demand" % str(seg_id))
	# Repeated settlement does not drift volume or score.
	var vol_before := float(sim.get_volume(fixture["s1"], LaneGraph.DIR_FORWARD))
	sim.settle()
	sim.step()
	sim.settle()
	check_almost(float(sim.get_volume(fixture["s1"], LaneGraph.DIR_FORWARD)), vol_before, 0.01, "volume target is stable across ticks")
	net.free()


func test_repeat_scores_and_playback_speeds_are_identical() -> void:
	var fixture := _line()
	var net: RoadNetwork = fixture["net"]
	var schedule := {"version": 1, "seed": 7, "demand_id": "rb9_repeat", "pairs": [
		{"id": "peak", "from": fixture["a"], "to": fixture["c"], "vph": 1400.0, "vehicle_class": "car", "release_tick": 0, "free_flow_s": 0.0},
		{"id": "return", "from": fixture["c"], "to": fixture["a"], "vph": 700.0, "vehicle_class": "van", "release_tick": 3, "free_flow_s": 0.0},
	]}
	var state := net.capture_state()
	var a := TrafficTrial.simulate(state, schedule, 20)
	var b := TrafficTrial.simulate(state, schedule, 20)
	check_eq(a.get("summary", {}), b.get("summary", {}), "two runs give the exact same summary")
	check_eq(a.get("queues", []), b.get("queues", []), "queue rows repeat exactly")
	var samples_1x := TrafficTrial.display_samples(state, schedule, 1.5, 1.0)
	var samples_8x := TrafficTrial.display_samples(state, schedule, 1.5, 8.0)
	check_true(samples_1x.size() == samples_8x.size() and samples_1x.size() > 0, "playback speed keeps the same vehicle count")
	var count_1x := samples_1x.size()
	var count_8x := samples_8x.size()
	check_eq(count_1x, count_8x, "alternate playback speed shows the same number of vehicles")
	var ids_first: Array = []
	for raw in samples_1x:
		ids_first.append(str((raw as Dictionary).get("id", "")))
	var samples_again := TrafficTrial.display_samples(state, schedule, 1.5, 1.0)
	var ids_again: Array = []
	for raw in samples_again:
		ids_again.append(str((raw as Dictionary).get("id", "")))
	check_eq(ids_first, ids_again, "vehicle ids and counts repeat across replay")
	net.free()


func test_dynamic_reroute_drops_unserved_trip_and_names_it() -> void:
	var net := RoadNetwork.new()
	var a := net.add_node(Vector3(-80, 0, 0))
	var b := net.add_node(Vector3(-20, 0, 30))
	var c := net.add_node(Vector3(20, 0, 30))
	var d := net.add_node(Vector3(-20, 0, -30))
	var e := net.add_node(Vector3(20, 0, -30))
	var end_node := net.add_node(Vector3(80, 0, 0))
	net.add_segment(a.id, b.id, _profile())
	var upper := net.add_segment(b.id, c.id, _profile())
	net.add_segment(c.id, end_node.id, _profile())
	net.add_segment(a.id, d.id, _profile())
	var lower := net.add_segment(d.id, e.id, _profile())
	net.add_segment(e.id, end_node.id, _profile())
	var graph := _graph(net)
	var sim := TrafficSim.new()
	sim.setup(graph)
	check_true(sim.add_trip(a.id, end_node.id, 1100.0), "trip routes through one branch")
	var first_route := graph.find_route(a.id, end_node.id)
	var used_segment := &""
	for key in first_route:
		var edge := graph.get_edge(key)
		var seg_id := StringName(str(edge.get("segment_id", "")))
		if seg_id == upper.id or seg_id == lower.id:
			used_segment = seg_id
			break
	check_true(used_segment == upper.id or used_segment == lower.id, "trip uses one of the two middle branches")
	net.remove_segment(used_segment)
	var rerouted_graph := _graph(net)
	sim.setup(rerouted_graph)
	check_eq(sim.get_trip_count(), 1, "trip survives when the other branch is open")
	var new_route := rerouted_graph.find_route(a.id, end_node.id)
	var uses_other := false
	for key in new_route:
		var edge := rerouted_graph.get_edge(key)
		var seg_id := StringName(str(edge.get("segment_id", "")))
		if seg_id == upper.id or seg_id == lower.id:
			uses_other = (seg_id != used_segment)
	check_true(uses_other, "rerouted trip moves onto the open branch")
	# Block both branches: the trip is unserved, stays visible in validation, and is
	# never silently resurrected with phantom volume.
	net.remove_segment(upper.id if used_segment == lower.id else lower.id)
	var blocked_graph := _graph(net)
	sim.setup(blocked_graph)
	check_eq(sim.get_trip_count(), 0, "blocked trip is dropped instead of ghosting")
	var schedule := {"version": 1, "seed": 1, "demand_id": "rb9_blocked", "pairs": [{"id": "blocked_pair", "from": a.id, "to": end_node.id, "vph": 1100.0}]}
	var validation := TrafficTrial.validate_schedule(net.capture_state(), schedule)
	check_false(bool(validation.get("ok", true)), "blocked route does not validate as served")
	check_true((validation.get("missing", []) as Array).has("blocked_pair"), "the unserved pair is named in the report")
	net.free()


func test_trial_playback_and_exit_leave_live_traffic_unchanged() -> void:
	var old_network := RoadService.get_network()
	ToolService.road_trial_intent(&"cancel")
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	var fixture := _line()
	var net: RoadNetwork = fixture["net"]
	RoadService.set_network(net)
	var before := net.capture_state()
	var schedule := {"pairs": [{"id": "peak", "from": fixture["a"], "to": fixture["c"], "vph": 1800.0, "vehicle_class": "car", "release_tick": 0}]}
	var snap := ToolService.road_trial_begin({"ticks": 16, "seed": 3, "schedule": schedule})
	check_true(bool(snap.get("active", false)), "trial opens")
	var baseline: Dictionary = snap.get("baseline_summary", {})
	var candidate: Dictionary = snap.get("candidate_summary", {})
	check_true(ToolService.road_trial_intent(&"fast"), "fast playback is accepted")
	check_eq(ToolService.road_trial_snapshot().get("baseline_summary", {}), baseline, "fast playback keeps measured baseline")
	check_eq(ToolService.road_trial_snapshot().get("candidate_summary", {}), candidate, "fast playback keeps measured candidate")
	check_eq(net.capture_state(), before, "trial leaves the live network unchanged")
	check_true(ToolService.road_trial_intent(&"cancel"), "trial exits")
	check_eq(net.capture_state(), before, "exit restores the exact live graph")
	check_eq(EconomyManager.get_balance_cents(), 50000000, "trial spends no money")
	ToolService.road_trial_intent(&"cancel")
	RoadService.set_network(old_network)
	net.free()
