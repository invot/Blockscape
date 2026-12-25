extends "res://tests/TestCase.gd"
## RB4.3 lane V: one-way directed edges, reachability of Continue beside and
## Merge into lane, wrong-way entry, short-pocket capacity and legacy routing.

var _net: RoadNetwork
var _host: RoadSegment
var _graph: LaneGraph


func _fixture() -> void:
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	RoadService.set_network(null)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var a := _net.add_node(Vector3(0, 0, 0))
	var b := _net.add_node(Vector3(0, 0, -120))
	_host = _net.add_segment(a.id, b.id, _profile())
	_graph = LaneGraph.new()


func _profile(one_way: int = 1) -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb4_v_oneway" if one_way != 0 else &"rb4_v_twoway"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 0.0
	p.sidewalk_r = 0.0
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.one_way = one_way
	p.sanitise()
	p.recompute_cost()
	return p


func _plan(params: Dictionary) -> Dictionary:
	var base := {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "continue"}
	for key in params.keys():
		base[key] = params[key]
	return RoadLaneEdit.plan(_net, _host.id, base)


func _rebuild() -> void:
	_graph.build(_net.get_nodes(), _net.get_segments())


func test_one_way_has_only_its_travel_direction() -> void:
	_fixture()
	_rebuild()
	var fwd := LaneGraph.edge_key(_host.id, 1)
	var back := LaneGraph.edge_key(_host.id, -1)
	check_true(_graph.has_edge(fwd), "one-way road has a forward edge")
	check_false(_graph.has_edge(back), "one-way road has no reverse edge")
	var start := _host.start_node_id
	var end := _host.end_node_id
	check_eq(_graph.find_route(start, end).size(), 1, "the legal direction routes")
	check_true(_graph.find_route(end, start).is_empty(), "wrong-way routing is refused")
	var twoway := _profile(0)
	_net.add_node(Vector3(80, 0, 0))
	var c := _net.add_node(Vector3(80, 0, -40))
	var d := _net.add_node(Vector3(120, 0, -40))
	var seg := _net.add_segment(c.id, d.id, twoway)
	_rebuild()
	check_true(_graph.has_edge(LaneGraph.edge_key(seg.id, 1)), "two-way road keeps its forward edge")
	check_true(_graph.has_edge(LaneGraph.edge_key(seg.id, -1)), "two-way road keeps its reverse edge")


func test_continue_beside_has_two_independent_downstream_lanes() -> void:
	_fixture()
	var plan := _plan({"arrival": "continue"})
	check_true(bool(plan["ok"]), "continue plan builds")
	check_true(bool(RoadLaneEdit.apply_plan(_net, plan)["ok"]), "continue plan applies")
	_rebuild()
	var branch_id := StringName(str(plan["branch_lane_id"]))
	var continue_id := StringName(str(plan["continue_lane_id"]))
	check_ne(branch_id, continue_id, "Continue beside gives two distinct lane IDs")
	check_true(_graph.get_lane_ids().has(branch_id), "branch lane is in the graph")
	check_true(_graph.get_lane_ids().has(continue_id), "continue lane is in the graph")
	var route := _graph.find_lane_route(branch_id, continue_id)
	check_true(route.size() >= 2, "branch reaches its own continue lane")
	check_eq(route[0], branch_id, "route begins at the branch")
	check_eq(route[route.size() - 1], continue_id, "route ends at the Continue beside lane")
	check_almost(_graph.get_lane_capacity(branch_id), LaneGraph.LANE_CAPACITY_VPH, 0.01, "full branch lane has full capacity")
	check_almost(_graph.get_lane_capacity(continue_id), LaneGraph.LANE_CAPACITY_VPH, 0.01, "continue lane has full capacity")
	var movements := _graph.get_allowed_movements(_host.id, 1)
	check_true(not movements.is_empty(), "aggregate edge movements stay available")
	check_true(_graph.find_route(_host.start_node_id, _host.end_node_id).size() >= 1, "aggregate segment route is unchanged")


func test_merge_has_a_single_target_successor() -> void:
	_fixture()
	var plan := _plan({"arrival": "merge"})
	check_true(bool(plan["ok"]), "merge plan builds")
	check_true(bool(RoadLaneEdit.apply_plan(_net, plan)["ok"]), "merge plan applies")
	_rebuild()
	var branch_id := StringName(str(plan["branch_lane_id"]))
	var successor := StringName(str(plan["target_successor_id"]))
	var target_lane := StringName(str(plan["target_lane_id"]))
	check_eq(successor, target_lane, "merge names the single target successor")
	check_ne(branch_id, successor, "merge does not create a parallel lane ID")
	check_true(_graph.get_lane_ids().has(branch_id), "merge branch is in the graph")
	var links := _graph.get_lane_links(branch_id)
	check_eq(links.size(), 1, "merge branch has exactly one successor")
	if links.size() == 1:
		check_eq(links[0], target_lane, "the only successor is the receiving lane")
	var route := _graph.find_lane_route(branch_id, successor)
	check_eq(route.size(), 2, "branch reaches the target lane in one transition")
	check_eq(_graph.get_lane_movement_count(branch_id), 1, "one allowed merge movement")


func test_short_pocket_changes_only_its_usable_capacity() -> void:
	_fixture()
	var plan := _plan({"arrival": "merge", "end_m": 88.0, "branch_m": 62.0})
	check_true(bool(plan["ok"]), "short merge pocket plans")
	check_true(bool(RoadLaneEdit.apply_plan(_net, plan)["ok"]), "short pocket applies")
	_rebuild()
	var branch_id := StringName(str(plan["branch_lane_id"]))
	var target_lane := StringName(str(plan["target_lane_id"]))
	var lane_id := StringName(str(plan["lane_id"]))
	var pocket := _graph.get_lane_capacity(branch_id)
	check_true(pocket < LaneGraph.LANE_CAPACITY_VPH, "short pocket capacity is reduced")
	check_true(pocket > 0.0, "short pocket still carries traffic")
	check_almost(_graph.get_lane_capacity(target_lane), LaneGraph.LANE_CAPACITY_VPH, 0.01, "through lane keeps full capacity")
	check_almost(_graph.get_lane_capacity(lane_id), LaneGraph.LANE_CAPACITY_VPH, 0.01, "host entry lane keeps full capacity")
	check_eq(_graph.get_lane_links(branch_id).size(), 1, "pocket has one usable movement")
	check_eq(_graph.get_lane_links(branch_id)[0], target_lane, "pocket movement enters the receiving lane")


func test_legacy_uturn_and_routing_unchanged() -> void:
	_fixture()
	var twoway := _profile(0)
	var a := _net.add_node(Vector3(100, 0, 0))
	var b := _net.add_node(Vector3(100, 0, -60))
	var c := _net.add_node(Vector3(100, 0, -120))
	var spur := _net.add_node(Vector3(140, 0, -60))
	var seg_ab := _net.add_segment(a.id, b.id, twoway)
	var seg_bc := _net.add_segment(b.id, c.id, twoway)
	_net.add_segment(b.id, spur.id, twoway)
	_rebuild()
	var into_b := LaneGraph.edge_key(seg_ab.id, 1)
	var back_to_a := LaneGraph.edge_key(seg_ab.id, -1)
	check_false(_graph.is_u_turn_allowed(into_b, back_to_a), "a three-way keeps the no-U-turn rule")
	var into_a := LaneGraph.edge_key(seg_ab.id, -1)
	var out_of_a := LaneGraph.edge_key(seg_ab.id, 1)
	check_true(_graph.is_u_turn_allowed(into_a, out_of_a), "a dead end keeps the legal U-turn")
	check_true(_graph.find_route(a.id, c.id).size() == 2, "ordinary two-way route is unchanged")
	var plan := _plan({"arrival": "merge"})
	RoadLaneEdit.apply_plan(_net, plan)
	_rebuild()
	check_false(_graph.is_u_turn_allowed(into_b, back_to_a), "lane edits do not relax U-turn rules")
	check_eq(_graph.find_route(b.id, c.id).size(), 1, "an adjacent two-way road still routes forward")
	check_eq(_graph.find_route(c.id, b.id).size(), 1, "an adjacent two-way road still routes backward")
