extends "res://tests/TestCase.gd"
## RB6.4 I: pick and move junction details through the shared ToolService facade.

var _net: RoadNetwork
var _center: StringName


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb6_4"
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


func _fixture() -> void:
	ToolService.road_junction_intent(&"cancel")
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var c := _net.add_node(Vector3.ZERO)
	_center = c.id
	for offset in [Vector3(-60, 0, 0), Vector3(60, 0, 0), Vector3(0, 0, 60), Vector3(0, 0, -60)]:
		var other := _net.add_node(offset)
		_net.add_segment(c.id, other.id, _profile())


func test_presets_priority_stop_line_and_ring_controls() -> void:
	_fixture()
	var snap := ToolService.road_junction_begin(_center, {"preset": "auto"})
	check_true(bool(snap.get("active", false)), "session opens")
	var arms: Array = snap.get("arm_ids", [])
	check_eq(arms.size(), 4, "four arms are exposed")
	var first_priority := str(snap.get("priority_arm", ""))
	check_true(ToolService.road_junction_intent(&"reverse_priority"), "priority reverses")
	var reversed := ToolService.road_junction_snapshot()
	check_true(str(reversed.get("priority_arm", "")) != first_priority, "a new main road is chosen")
	check_true(ToolService.road_junction_intent(&"priority"), "priority preset selects")
	check_eq(str(ToolService.road_junction_snapshot().get("preset", "")), "priority", "priority is active")
	check_true(ToolService.road_junction_intent(&"signal"), "signal preset selects")
	check_eq(str(ToolService.road_junction_snapshot().get("preset", "")), "signal", "signal is active")
	check_true(not (ToolService.road_junction_snapshot()["phases"] as Array).is_empty(), "signal creates ordered phases")
	ToolService.road_junction_update({"stop_line_m": 8.0})
	check_almost(float(ToolService.road_junction_snapshot().get("stop_line_m", 0.0)), 8.0, 0.001, "stop line moves")
	check_true(ToolService.road_junction_intent(&"roundabout"), "roundabout preset selects")
	var ring := ToolService.road_junction_snapshot()
	check_true(bool(ring.get("roundabout", false)), "roundabout is active")
	check_true((ring.get("phases") as Array).is_empty(), "ring clears phases")
	check_almost(float(ring.get("ring_radius_m", 0.0)), 9.0, 0.001, "ring has a compact default radius")
	var price_before := int(ring.get("price_cents", 0))
	ToolService.road_junction_update({"ring_radius_m": 12.0})
	check_true(int(ToolService.road_junction_snapshot().get("price_cents", 0)) == price_before, "radius does not inflate the quoted price")
	ToolService.road_junction_update({"stop_line_m": 200.0})
	check_almost(float(ToolService.road_junction_snapshot().get("stop_line_m", 0.0)), 12.0, 0.001, "stop line clamps")
	ToolService.road_junction_intent(&"cancel")
	check_true(not ToolService.road_junction_active(), "cancel closes the session")


func test_crossing_toggle_and_preview_has_no_live_writes() -> void:
	_fixture()
	var before := _net.capture_state()
	var balance := EconomyManager.get_balance_cents()
	ToolService.road_junction_begin(_center, {"preset": "signal"})
	var crossing := str((ToolService.road_junction_snapshot()["crossings"] as Array)[0]["id"])
	check_true(bool((ToolService.road_junction_snapshot()["crossings"] as Array)[0]["enabled"]), "crossing starts enabled")
	check_true(ToolService.road_junction_intent(&"toggle_crossing", crossing), "crossing toggle accepted")
	check_false(bool((ToolService.road_junction_snapshot()["crossings"] as Array)[0]["enabled"]), "crossing turns off")
	check_eq(_net.capture_state(), before, "preview writes nothing")
	check_eq(EconomyManager.get_balance_cents(), balance, "preview spends nothing")
	var serial_before := ToolService.road_junction_changed_serial()
	check_true(ToolService.road_junction_intent(&"reverse_priority"), "another intent applies")
	check_true(ToolService.road_junction_changed_serial() > serial_before, "serial advances on changes")
	ToolService.road_junction_intent(&"cancel")
	check_eq(_net.capture_state(), before, "cancel keeps the graph untouched")


func test_cancel_before_accept_and_insufficient_funds_keep_state() -> void:
	_fixture()
	var before := _net.capture_state()
	ToolService.road_junction_begin(_center, {"preset": "roundabout"})
	EconomyManager.reset(10)
	check_false(ToolService.road_junction_commit(), "poor upgrade refuses")
	check_eq(EconomyManager.get_balance_cents(), 10, "balance is untouched")
	check_true(_net.get_road_node(_center).junction.is_empty(), "no junction record written")
	check_eq(_net.capture_state(), before, "refused upgrade leaves the graph")
	ToolService.road_junction_intent(&"cancel")
