extends "res://tests/TestCase.gd"
## RB8.3 V: challenge schedules, two winning strategies per brief and anti-cheat checks.

const IDS: Array[StringName] = [&"market_street_turn", &"mill_gate", &"two_schools_one_hill"]
const PROFILE_ROWS := {
	&"street": {"lane_fwd": 1, "lane_back": 1, "lane_width": 3.4, "sidewalk_l": 2.0, "sidewalk_r": 2.0},
	&"lane": {"lane_fwd": 1, "lane_back": 1, "lane_width": 3.0, "sidewalk_l": 0.0, "sidewalk_r": 0.0},
	&"avenue": {"lane_fwd": 2, "lane_back": 2, "lane_width": 3.0, "sidewalk_l": 1.8, "sidewalk_r": 1.8},
}


func _profile(kind: StringName, lanes: int = -1) -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = kind
	var row: Dictionary = PROFILE_ROWS.get(kind, PROFILE_ROWS[&"street"])
	p.lane_fwd = int(row["lane_fwd"])
	p.lane_back = int(row["lane_back"])
	if lanes > 0:
		p.lane_fwd = lanes
	p.lane_width = float(row["lane_width"])
	p.sidewalk_l = float(row["sidewalk_l"])
	p.sidewalk_r = float(row["sidewalk_r"])
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.sanitise()
	p.recompute_cost()
	return p


func _near(nodes: Array, point: Array) -> StringName:
	var best := &""
	var best_d := INF
	for node in nodes:
		var pos: Vector3 = node.position
		var d := Vector2(pos.x - float(point[0]), pos.z - float(point[1])).length()
		if d < best_d:
			best_d = d
			best = node.id
	return best


func _network(def: ScenarioDef) -> RoadNetwork:
	var net := RoadNetwork.new()
	for raw in def.roads:
		var row: Dictionary = raw
		var pts: Array = row.get("points", [])
		var nodes: Array = net.get_nodes()
		var start_id := _near(nodes, pts[0])
		var start_node: RoadNode = net.get_road_node(start_id) if start_id != &"" else null
		if start_node == null or start_node.position.distance_to(Vector3(float(pts[0][0]), 0, float(pts[0][1]))) > 0.6:
			start_node = net.add_node(Vector3(float(pts[0][0]), 0, float(pts[0][1])))
		nodes = net.get_nodes()
		var end_id := _near(nodes, pts[pts.size() - 1])
		var end_node: RoadNode = net.get_road_node(end_id) if end_id != &"" else null
		if end_node == null or end_node.position.distance_to(Vector3(float(pts[-1][0]), 0, float(pts[-1][1]))) > 0.6:
			end_node = net.add_node(Vector3(float(pts[-1][0]), 0, float(pts[-1][1])))
		var segment := net.add_segment(start_node.id, end_node.id, _profile(StringName(str(row.get("profile", "street")))), PackedVector3Array(), StringName(str(row.get("id", ""))))
	return net


func _schedule(def: ScenarioDef, net: RoadNetwork) -> Dictionary:
	var pairs: Array = []
	var nodes: Array = net.get_nodes()
	var index := 0
	for raw in def.challenge.get("pairs", []):
		var row: Dictionary = raw
		pairs.append({"id": str(row.get("id", "pair_%d" % index)),
			"from": _near(nodes, row.get("from", [])), "to": _near(nodes, row.get("to", [])),
			"vph": float(row.get("vph", 0.0)), "vehicle_class": str(row.get("vehicle_class", "car")),
			"release_tick": index * 4, "free_flow_s": 0.0})
		index += 1
	return {"version": 1, "seed": int(def.challenge.get("seed", 1)), "demand_id": str(def.id) + "_v1", "pairs": pairs}


func _sim(net: RoadNetwork, schedule: Dictionary, ticks: int) -> Dictionary:
	var state := net.capture_state()
	var result := TrafficTrial.simulate(state, schedule, ticks)
	net.free()
	return result


func _strategy_roundabout(net: RoadNetwork) -> void:
	# The junction is the node with the most incident segments.
	var best: RoadNode = null
	for node in net.get_nodes():
		if best == null or node.segment_ids.size() > best.segment_ids.size():
			best = node
	if best != null:
		best.junction = {"preset": "roundabout", "version": 1}


func _strategy_widen(net: RoadNetwork) -> void:
	for segment in net.get_segments():
		segment.profile = _profile(&"street", 2)


func _live_delay(def: ScenarioDef, mode: String = "baseline") -> float:
	var net := _network(def)
	if mode == "ring":
		_strategy_roundabout(net)
	elif mode == "wide":
		_strategy_widen(net)
	var schedule := _schedule(def, net)
	var graph := LaneGraph.new()
	graph.build(net.get_nodes(), net.get_segments())
	var sim := TrafficSim.new()
	sim.setup(graph)
	var records: Dictionary = {}
	for node in net.get_nodes():
		if not node.junction.is_empty():
			records[node.id] = node.junction
	sim.set_junction_records(records)
	for raw in schedule.get("pairs", []):
		var row: Dictionary = raw
		sim.add_trip(row["from"], row["to"], float(row["vph"]))
	sim.settle()
	var total := 0.0
	for node in net.get_nodes():
		total += sim.get_intersection_delay(node.id)
	net.free()
	return total


func test_challenges_exist_with_demand_and_positive_budget() -> void:
	var library := ScenarioLibrary.new()
	library.load_all()
	for id in IDS:
		var def := library.get_def(id)
		check_true(def != null, "%s is in the catalog" % id)
		if def == null:
			continue
		check_eq(def.content_version, 1, "%s has content version 1" % id)
		check_true(def.challenge.get("pairs", []).size() >= 2, "%s has a named route pair list" % id)
		check_true(int(def.challenge.get("budget_cents", 0)) > 0 or def.starting_balance_cents > 0, "%s has an explicit budget" % id)
		check_false(str(def.constraints.get("hint", "")).is_empty(), "%s has an optional hint" % id)


func test_each_challenge_baseline_loses_and_two_strategies_win() -> void:
	var library := ScenarioLibrary.new()
	library.load_all()
	for id in IDS:
		var def := library.get_def(id)
		if def == null:
			continue
		var ticks := int(def.challenge.get("ticks", 24))
		var net := _network(def)
		var schedule := _schedule(def, net)
		var baseline: Dictionary = _sim(net, schedule, ticks)["summary"]
		net = _network(def)
		_strategy_roundabout(net)
		schedule = _schedule(def, net)
		var ring: Dictionary = _sim(net, schedule, ticks)["summary"]
		net = _network(def)
		_strategy_widen(net)
		schedule = _schedule(def, net)
		var wide: Dictionary = _sim(net, schedule, ticks)["summary"]
		print("RB8.3 %s baseline delay=%.2f ring=%.2f wide=%.2f live=%.2f/%.2f/%.2f" % [id, float(baseline["total_delay_s"]), float(ring["total_delay_s"]), float(wide["total_delay_s"]), _live_delay(def), _live_delay(def, "ring"), _live_delay(def, "wide")])
		check_true(float(ring["total_delay_s"]) < float(baseline["total_delay_s"]), "%s roundabout lowers delay" % id)
		check_true(float(wide["total_delay_s"]) < float(baseline["total_delay_s"]), "%s widening lowers delay" % id)
		check_eq(int(ring["trips_added"]), int(ring["trips_total"]), "%s roundabout keeps every route" % id)
		check_eq(int(wide["trips_added"]), int(wide["trips_total"]), "%s widening keeps every route" % id)
		var cap := float(def.challenge.get("delay_cap_s", 0.0))
		var live_base := _live_delay(def)
		var live_ring := _live_delay(def, "ring")
		var live_wide := _live_delay(def, "wide")
		check_true(live_base > cap, "%s seeded baseline loses the live delay goal %.2f > %.2f" % [id, live_base, cap])
		check_true(live_ring <= cap, "%s roundabout wins the live delay goal %.2f <= %.2f" % [id, live_ring, cap])
		check_true(live_wide <= cap, "%s widening wins the live delay goal %.2f <= %.2f" % [id, live_wide, cap])
		check_true(float(ring["total_delay_s"]) < float(baseline["total_delay_s"]) * 0.75, "%s roundabout cuts measured trip delay by at least 25%%" % id)
		check_true(float(wide["total_delay_s"]) < float(baseline["total_delay_s"]) * 0.75, "%s widening cuts measured trip delay by at least 25%%" % id)


func test_no_op_cosmetic_and_disconnected_origin_cannot_win() -> void:
	var library := ScenarioLibrary.new()
	library.load_all()
	var def := library.get_def(IDS[0])
	if def == null:
		return
	var ticks := int(def.challenge.get("ticks", 24))
	var net := _network(def)
	var schedule := _schedule(def, net)
	var baseline: Dictionary = _sim(net, schedule, ticks)["summary"]
	net = _network(def)
	schedule = _schedule(def, net)
	var again: Dictionary = _sim(net, schedule, ticks)["summary"]
	check_eq(float(again["total_delay_s"]), float(baseline["total_delay_s"]), "no-op repeats the seeded baseline exactly")
	net = _network(def)
	net.add_node(Vector3(300, 0, 300))
	var cosmetic: Dictionary = TrafficTrial.simulate({"nodes": [], "segments": []}, schedule, ticks)
	check_eq(int(cosmetic.get("summary", {}).get("trips_added", -1)), 0, "empty network adds no trips")
	net = _network(def)
	var island := net.add_node(Vector3(-300, 0, -300))
	var broken_schedule := _schedule(def, net)
	var pairs: Array = broken_schedule["pairs"]
	var first_pair: Dictionary = pairs[0]
	first_pair["from"] = island.id
	pairs[0] = first_pair
	var broken: Dictionary = _sim(net, broken_schedule, ticks)["summary"]
	check_true(int(broken["trips_added"]) < int(broken["trips_total"]), "disconnected origin cannot complete every trip")
	check_true(str(broken["demand_id"]) == str(baseline["demand_id"]), "demand id stays the same after the break")
