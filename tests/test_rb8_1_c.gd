extends "res://tests/TestCase.gd"
## RB8 auto discovery: driveways come from built parcels and community streets
## come from community parcel records without a caller flag.

var _net: RoadNetwork
var _host: RoadSegment


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb8_auto"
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
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var a := _net.add_node(Vector3(0, 0, 20))
	var b := _net.add_node(Vector3(0, 0, -100))
	_host = _net.add_segment(a.id, b.id, _profile())


func _lot(parcels: ParcelManager, id: StringName, x0: float, x1: float, community: bool = false) -> ZoneParcel:
	var lot := ZoneParcel.new()
	lot.id = id
	lot.assign_polygon(PackedVector2Array([Vector2(x0, 20), Vector2(x1, 20), Vector2(x1, -100), Vector2(x0, -100)]))
	lot.assign_building(&"house_rb8")
	if community:
		lot.community_id = &"rb8_community"
	parcels.add_parcel(lot)
	return lot


func test_built_parcel_entrance_is_discovered_automatically() -> void:
	_fixture()
	var root := get_tree_root()
	var parcels := ParcelManager.new()
	root.add_child(parcels)
	_lot(parcels, &"drive_lot", 1.9, 8.0)
	var plan := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	check_true((plan.get("auto_entrances", []) as Array).size() >= 1, "built parcel yields a discovered entrance")
	var found := false
	for raw in plan.get("auto_entrances", []):
		var entry: Dictionary = raw
		if str(entry.get("id", "")) == "drive_lot" and bool(entry.get("auto", false)):
			found = true
			check_true(str(entry.get("kind", "")) == "entrance", "discovery entry is an entrance")
	check_true(found, "discovered driveway is named")
	var opposite := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "side": -1, "arrival": "continue"})
	check_false(str(opposite.get("reason", "")).contains("block the entrance"), "opposite side does not claim the driveway is blocked")
	root.remove_child(parcels)
	parcels.free()


func test_community_street_is_found_from_parcel_record() -> void:
	_fixture()
	var root := get_tree_root()
	var parcels := ParcelManager.new()
	root.add_child(parcels)
	_lot(parcels, &"community_frontage", 1.9, 8.0, true)
	var plan := RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	check_true(bool(plan.get("blocked", false)), "community parcel blocks the lane")
	check_true(str(plan.get("reason", "")).contains("Revise the community"), "automatic lookup names the community route")
	check_true(str(plan.get("reason", "")).contains("protected parcel"), "reason keeps the protected parcel wording")
	var kinds := []
	for raw in plan.get("affected_sites", []):
		kinds.append(str((raw as Dictionary).get("kind", "")))
	check_true(kinds.has("community_parcel"), "community site is disclosed")
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	check_false(ToolService.road_lane_commit(), "community street refuses commit without an explicit flag")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "refusal writes no rows")
	ToolService.road_lane_intent(&"cancel")
	root.remove_child(parcels)
	parcels.free()
