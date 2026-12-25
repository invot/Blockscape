extends "res://tests/TestCase.gd"
## RB5.3 Z: parcel, community lot and frontage protection from the real parcel manager.

var _net: RoadNetwork
var _host: RoadSegment
var _root: Window


func _fixture() -> void:
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	RoadService.set_network(null)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var p := RoadProfile.new()
	p.profile_id = &"rb5_3"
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
	_root = get_tree_root()


func _plan(side: int = 1) -> Dictionary:
	return RoadLaneEdit.plan(_net, _host.id, {"start_m": 20.0, "end_m": 96.0, "side": side, "arrival": "continue"})


func _add_lot(parcels: ParcelManager, id: StringName, x0: float, x1: float, locked: bool, built: bool, provenance: StringName = &"") -> ZoneParcel:
	var lot := ZoneParcel.new()
	lot.id = id
	lot.assign_polygon(PackedVector2Array([Vector2(x0, 10), Vector2(x1, 10), Vector2(x1, -110), Vector2(x0, -110)]))
	if locked:
		lot.set_locked(true)
	if built:
		lot.assign_building(&"rb5_house")
	if not provenance.is_empty():
		lot.set_provenance(provenance)
	if provenance == &"community":
		lot.community_id = &"rb5_community"
	parcels.add_parcel(lot)
	return lot


func test_clear_frontage_is_not_blocked() -> void:
	_fixture()
	var parcels := ParcelManager.new()
	_root.add_child(parcels)
	var lot := _add_lot(parcels, &"clear", 6.0, 12.0, false, false)
	check_true(lot != null and not lot.is_locked(), "clear parcel exists")
	var plan := _plan(1)
	check_true(bool(plan["ok"]) and not bool(plan["blocked"]), "clear frontage does not block")
	var left := _plan(-1)
	check_true(not bool(left["blocked"]), "left side is also clear")
	_root.remove_child(parcels)
	parcels.free()


func test_locked_parcel_blocks_and_names_the_lot() -> void:
	_fixture()
	var parcels := ParcelManager.new()
	_root.add_child(parcels)
	_add_lot(parcels, &"locked_lot", 1.2, 8.0, true, false)
	var plan := _plan(1)
	check_true(bool(plan["blocked"]), "locked parcel blocks")
	check_true(str(plan["reason"]).contains("protected parcel"), "reason names protection")
	check_true(str(plan["reason"]).contains("locked_lot"), "reason names the parcel ID")
	var ids: Array = []
	for raw in plan["affected_sites"]:
		ids.append(str((raw as Dictionary).get("id", "")))
	check_true(ids.has("locked_lot"), "affected sites list the parcel")
	_root.remove_child(parcels)
	parcels.free()


func test_community_and_occupied_parcels_block() -> void:
	_fixture()
	var parcels := ParcelManager.new()
	_root.add_child(parcels)
	_add_lot(parcels, &"community_lot", 1.2, 8.0, false, false, &"community")
	var community := _plan(1)
	check_true(bool(community["blocked"]), "community lot blocks")
	check_true(str(community["reason"]).contains("protected parcel"), "community lot reason")
	_root.remove_child(parcels)
	parcels.free()
	_fixture()
	var parcels2 := ParcelManager.new()
	_root.add_child(parcels2)
	_add_lot(parcels2, &"built_lot", 1.2, 8.0, false, true)
	var occupied := _plan(1)
	check_true(bool(occupied["blocked"]), "occupied parcel blocks")
	check_true(str(occupied["reason"]).contains("displace a building"), "occupied reason names building loss")
	_root.remove_child(parcels2)
	parcels2.free()


func test_footprint_matches_side_of_host() -> void:
	_fixture()
	var parcels := ParcelManager.new()
	_root.add_child(parcels)
	_add_lot(parcels, &"right_lot", 1.2, 8.0, true, false)
	check_true(bool(_plan(1)["blocked"]), "right footprint hits the right lot")
	check_false(bool(_plan(-1)["blocked"]), "left footprint does not hit the right lot")
	_root.remove_child(parcels)
	parcels.free()
