extends "res://tests/TestCase.gd"
## RB5.4 B: entrances and site parking are preserved or blocked with a named reason.

var _net: RoadNetwork
var _host: RoadSegment


func _fixture() -> void:
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	RoadService.set_network(null)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var p := RoadProfile.new()
	p.profile_id = &"rb5_4"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 0.0
	p.sidewalk_r = 0.0
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.PARALLEL
	p.one_way = 1
	p.sanitise()
	p.recompute_cost()
	var a := _net.add_node(Vector3(0, 0, 0))
	var b := _net.add_node(Vector3(0, 0, -120))
	_host = _net.add_segment(a.id, b.id, p)


func _plan(params: Dictionary) -> Dictionary:
	var base := {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"}
	for key in params.keys():
		base[key] = params[key]
	return RoadLaneEdit.plan(_net, _host.id, base)


func test_entrance_inside_interval_blocks_with_station() -> void:
	_fixture()
	var plan := _plan({"entrances": [{"id": "driveway_1", "station_m": 50.0, "side": 1}], "accept_parking_loss": true})
	check_true(bool(plan["blocked"]), "driveway in the lane interval blocks")
	check_eq(str(plan["reason"]), "This lane would block the entrance at 50 m.", "reason names the station")
	var kinds := []
	for raw in plan["affected_sites"]:
		kinds.append(str((raw as Dictionary).get("kind", "")))
	check_true(kinds.has("entrance"), "entrance is disclosed")
	check_false(bool(plan["ok"] and not bool(plan["blocked"])), "plan cannot apply")


func test_entrance_outside_interval_or_other_side_does_not_block() -> void:
	_fixture()
	var outside := _plan({"entrances": [{"id": "driveway_2", "station_m": 10.0, "side": 1}], "accept_parking_loss": true})
	check_false(bool(outside["blocked"]), "an entrance before the lane start does not block")
	var other_side := _plan({"side": -1, "accept_parking_loss": true, "entrances": [{"id": "driveway_3", "station_m": 50.0, "side": 1}]})
	check_false(bool(other_side["blocked"]), "an entrance on the opposite side does not block")


func test_shortening_avoids_entrance_and_keeps_left_parking() -> void:
	_fixture()
	var blocked := _plan({"entrances": [{"id": "driveway_4", "station_m": 90.0, "side": 1}], "accept_parking_loss": true})
	check_true(bool(blocked["blocked"]), "entrance at 90 m blocks the long proposal")
	var short := _plan({"end_m": 84.0, "entrances": [{"id": "driveway_4", "station_m": 90.0, "side": 1}], "accept_parking_loss": true})
	check_false(bool(short["blocked"]), "shortening before the entrance frees the lane")
	check_eq(int(short["parking_loss"]), 10, "64 m of right parking is 10 bays")


func test_blocked_plan_commits_nothing() -> void:
	_fixture()
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue", "entrances": [{"id": "gate", "station_m": 55.0, "side": 1}], "accept_parking_loss": true})
	var balance := EconomyManager.get_balance_cents()
	check_false(ToolService.road_lane_commit(), "blocked entrance plan refuses")
	check_eq(EconomyManager.get_balance_cents(), balance, "blocked plan spends nothing")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "blocked plan writes no rows")
	ToolService.road_lane_intent(&"cancel")
