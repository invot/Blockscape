extends "res://tests/TestCase.gd"
## RB5.2 R: side-specific parking conversion, bay counts, shortening, no-parking sides.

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
	p.profile_id = &"rb5_2"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = RoadProfile.Parking.PARALLEL
	p.parking_r = RoadProfile.Parking.NONE
	p.median_type = RoadProfile.Median.NONE
	p.one_way = 1
	p.sanitise()
	p.recompute_cost()
	var a := _net.add_node(Vector3(0, 0, 0))
	var b := _net.add_node(Vector3(0, 0, -120))
	_host = _net.add_segment(a.id, b.id, p)


func _plan(params: Dictionary) -> Dictionary:
	var base := {"start_m": 20.0, "end_m": 96.0, "side": -1, "arrival": "continue"}
	for key in params.keys():
		base[key] = params[key]
	return RoadLaneEdit.plan(_net, _host.id, base)


func test_side_specific_parking_loss_and_approval() -> void:
	_fixture()
	var left := _plan({"side": -1})
	check_eq(int(left["parking_loss"]), 12, "left side has 12 bays in 76 m")
	check_true(bool(left["parking_approval_required"]), "left parking needs approval")
	check_true(bool(left["blocked"]), "unapproved parking blocks")
	check_eq(str(left["reason"]), "Use 12 parking spaces", "reason names the space count")
	var right := _plan({"side": 1})
	check_eq(int(right["parking_loss"]), 0, "the right side has no parking to lose")
	check_false(bool(right["blocked"]), "right side is free to widen")
	check_true(bool(right["ok"]), "right plan is valid")
	var approved := _plan({"side": -1, "accept_parking_loss": true})
	check_false(bool(approved["blocked"]), "explicit approval clears the block")
	check_true(bool(approved["parking_conversion"]), "approved plan is marked as a conversion")
	check_false(bool(approved["parking_approval_required"]), "approval is not asked twice")
	var parking_sites := 0
	for raw in approved["affected_sites"]:
		if str((raw as Dictionary).get("kind", "")) == "parking":
			parking_sites += 1
	check_eq(parking_sites, 12, "every displaced bay is disclosed")


func test_shorten_and_taper_align_bay_count() -> void:
	_fixture()
	var full := _plan({"side": -1})
	var short := _plan({"side": -1, "end_m": 90.0})
	check_eq(int(full["parking_loss"]), 12, "76 m gives 12 bays")
	check_eq(int(short["parking_loss"]), 11, "70 m gives 11 bays, saving one")
	var tiny := _plan({"side": -1, "start_m": 20.0, "end_m": 42.0})
	check_eq(int(tiny["parking_loss"]), 3, "22 m gives three bays")
	check_almost(float(short["entry_end_m"]), 37.0, 0.001, "entry taper station is unchanged by parking")
	check_almost(float(short["taper_in_m"]), 17.0, 0.001, "taper length is unchanged")


func test_approved_conversion_applies_saves_and_undoes() -> void:
	_fixture()
	var plan := _plan({"side": -1, "accept_parking_loss": true})
	var before := _net.capture_state()
	check_true(bool(RoadLaneEdit.apply_plan(_net, plan)["ok"]), "approved conversion applies")
	check_true(_host.lane_edits.size() >= 3, "conversion writes lane rows")
	var saved := _net.save_state()
	var loaded := RoadNetwork.new()
	check_eq(loaded.load_state(saved), OK, "conversion reloads")
	check_eq(loaded.get_segment(_host.id).lane_edits.size(), _host.lane_edits.size(), "reloaded conversion keeps rows")
	loaded.free()
	_net.apply_state(before)
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "snapshot rollback clears the conversion")


func test_locked_parcel_rejects_even_with_parking_approval() -> void:
	_fixture()
	var root := get_tree_root()
	var parcels := ParcelManager.new()
	root.add_child(parcels)
	var lot := ZoneParcel.new()
	lot.id = &"rb5_2_lot"
	lot.assign_polygon(PackedVector2Array([Vector2(-8, 0), Vector2(-1.2, 0), Vector2(-1.2, -120), Vector2(-8, -120)]))
	lot.set_locked(true)
	parcels.add_parcel(lot)
	var plan := _plan({"side": -1, "accept_parking_loss": true})
	check_true(bool(plan["blocked"]), "locked parcel still blocks")
	check_true(str(plan["reason"]).contains("protected parcel"), "parcel reason wins")
	root.remove_child(parcels)
	parcels.free()


func test_traffic_sim_consumes_lane_links_and_pocket_capacity() -> void:
	_fixture()
	var plan := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1, "arrival": "merge"})
	check_true(bool(plan["ok"]), "merge plan exists for traffic")
	check_true(bool(RoadLaneEdit.apply_plan(_net, plan)["ok"]), "merge plan applies")
	var graph := LaneGraph.new()
	graph.build(_net.get_nodes(), _net.get_segments())
	var sim := TrafficSim.new()
	sim.setup(graph)
	var branch_id := StringName(str(plan["branch_lane_id"]))
	var target_id := StringName(str(plan["target_successor_id"]))
	check_eq(sim.get_lane_links(branch_id).size(), 1, "TrafficSim reads the single merge link")
	check_eq(sim.get_lane_links(branch_id)[0], target_id, "TrafficSim link is the receiving lane")
	check_true(sim.add_lane_trip(branch_id, target_id, 720.0), "lane demand trip uses the lane route")
	check_eq(sim.get_lane_trip_count(), 1, "one lane trip recorded")
	check_almost(sim.get_lane_flow(branch_id), 720.0, 0.01, "flow crosses the merge branch")
	check_true(sim.get_lane_saturation(branch_id) > sim.get_lane_saturation(target_id), "short pocket is more saturated than the through lane")
	check_true(sim.get_lane_delay_s(branch_id) > sim.get_lane_delay_s(target_id), "short pocket adds delay")
	check_false(sim.add_lane_trip(target_id, branch_id, 300.0), "wrong-way lane trip is refused")
	sim.clear_load()
	check_eq(sim.get_lane_trip_count(), 0, "clear_load clears lane demand")
