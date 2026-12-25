extends "res://tests/TestCase.gd"
## RB5.5 P: community-owned streets stay protected and revisable; public sections stay editable.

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
	p.profile_id = &"rb5_5"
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


func test_community_owned_street_blocks_direct_lane_edit() -> void:
	_fixture()
	var plan := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue", "community_owned": true})
	check_true(bool(plan["blocked"]), "community-owned interior blocks a direct lane edit")
	check_true(str(plan["reason"]).contains("Revise the community"), "reason offers the revision route")
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue", "community_owned": true})
	check_false(ToolService.road_lane_commit(), "community conflict refuses commit")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "community refusal leaves no rows")
	ToolService.road_lane_intent(&"cancel")


func test_public_section_remains_editable_and_reloads() -> void:
	_fixture()
	var plan := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	check_true(bool(plan["ok"]) and not bool(plan["blocked"]), "public section is editable")
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	check_true(ToolService.road_lane_commit(), "public lane commits")
	var before := _net.capture_state()
	var reloaded := RoadNetwork.new()
	reloaded.apply_state(before)
	check_eq(reloaded.get_segment(_host.id).lane_edits.size(), _net.get_segment(_host.id).lane_edits.size(), "revised state reloads")
	check_true(CommandStack.undo(), "public edit undoes")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "undo restores the public baseline")
	reloaded.free()


func test_externally_owned_pieces_survive_state_round_trip() -> void:
	_fixture()
	var other_a := _net.add_node(Vector3(50, 0, 0))
	var other_b := _net.add_node(Vector3(50, 0, -30))
	var external := _net.add_segment(other_a.id, other_b.id, _host.profile, PackedVector3Array(), &"external_piece")
	var saved := _net.capture_state()
	check_true(ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"}).get("ok", false), "public plan starts")
	ToolService.road_lane_intent(&"cancel")
	var reduced := _net.capture_state()
	reduced.segments = (reduced.segments as Array).filter(func(row: Dictionary) -> bool: return String(row.id) != String(_host.id))
	_net.apply_state(reduced)
	check_true(_net.get_segment(&"external_piece") != null, "externally owned piece survives removing another road")
	_net.apply_state(saved)
	check_eq(_net.get_segment(&"external_piece").id, external.id, "external piece ID is stable after restore")
