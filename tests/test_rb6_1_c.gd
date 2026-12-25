extends "res://tests/TestCase.gd"
## RB6.1 C: junction upgrades are one reversible transaction; conflicts, stale
## plans and protected sites refuse before funds change; legacy junctions load.

var _net: RoadNetwork
var _center: RoadNode
var _center_id: StringName
var _south_id: StringName
var _old_net: RoadNetwork
var _ids: Dictionary
var _funds: Dictionary


func _profile(sidewalk: float = 1.5) -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb6_street"
	p.display_name = "Street"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = sidewalk
	p.sidewalk_r = sidewalk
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
	_old_net = RoadService.get_network()
	_ids = Ids.snapshot()
	_funds = EconomyManager.save_state()
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	_center = _net.add_node(Vector3.ZERO)
	_center_id = _center.id
	var w := _net.add_node(Vector3(-60, 0, 0))
	var e := _net.add_node(Vector3(60, 0, 0))
	var s := _net.add_node(Vector3(0, 0, 60))
	_south_id = s.id
	_net.add_segment(_center_id, w.id, _profile())
	_net.add_segment(_center_id, e.id, _profile())
	_net.add_segment(_center_id, s.id, _profile())


func _teardown() -> void:
	ToolService.road_junction_intent(&"cancel")
	if RoadService.get_network() == _net:
		RoadService.set_network(_old_net)
	Ids.restore(_ids)
	EconomyManager.load_state(_funds)
	CommandStack.clear()


func test_priority_upgrade_commits_undoes_redoes_and_reloads() -> void:
	_fixture()
	var plan := RoadJunctionEdit.plan(_net, _center_id, {"preset": "priority", "priority_arm": String(_center.segment_ids[1])})
	check_true(bool(plan["ok"]), "priority plan is valid")
	check_false(bool(plan["blocked"]), "priority plan is not blocked")
	var price := int(plan["price_cents"])
	check_true(price > 0, "priority upgrade costs cents")
	var before := _net.capture_state()
	var balance := EconomyManager.get_balance_cents()
	var command := JunctionEditCommand.new(_net, plan)
	check_eq(command.validate(), "", "fresh plan validates")
	check_true(CommandStack.commit(command), "priority upgrade commits")
	check_eq(EconomyManager.get_balance_cents(), balance - price, "exact cents charged")
	var record: Dictionary = _net.get_road_node(_center_id).junction
	check_eq(str(record.get("preset", "")), "priority", "preset is saved on the junction")
	check_eq(str(record.get("priority_arm", "")), str(_center.segment_ids[1]), "priority arm is stored")
	var saved := _net.capture_state()
	var loaded := RoadNetwork.new()
	loaded.apply_state(saved)
	check_eq(str(loaded.get_road_node(_center_id).junction.get("preset", "")), "priority", "junction reloads")
	loaded.free()
	check_true(CommandStack.undo(), "upgrade undoes")
	check_true(_net.get_road_node(_center_id).junction.is_empty(), "undo clears junction record")
	check_eq(EconomyManager.get_balance_cents(), balance, "undo refunds exact cents")
	check_eq(_net.capture_state(), before, "undo restores full graph")
	check_true(CommandStack.redo(), "upgrade redoes")
	check_eq(str(_net.get_road_node(_center_id).junction.get("preset", "")), "priority", "redo restores record")
	check_eq(_net.capture_state(), saved, "redo restores full graph")
	_teardown()


func test_stale_plan_and_conflicting_green_refuse_before_funds() -> void:
	_fixture()
	var plan := RoadJunctionEdit.plan(_net, _center_id, {"preset": "signal"})
	check_true(bool(plan["ok"]) and not bool(plan["blocked"]), "default signal plan is valid")
	var balance := EconomyManager.get_balance_cents()
	_net.add_node(Vector3(200, 0, 200))
	var stale := JunctionEditCommand.new(_net, plan)
	check_true(stale.validate().contains("Junction changed"), "stale revision is refused")
	check_false(stale.execute(), "stale command does not write")
	check_eq(EconomyManager.get_balance_cents(), balance, "stale command leaves funds")
	check_true(_net.get_road_node(_center_id).junction.is_empty(), "stale command leaves no record")
	var arms: Array = plan["arm_ids"]
	var bad_phase := [{"id": "phase_bad", "green": ["%s>%s" % [str(arms[0]), str(arms[1])], "%s>%s" % [str(arms[0]), str(arms[2])]]}]
	var conflict := RoadJunctionEdit.plan(_net, _center_id, {"preset": "signal", "phases": bad_phase})
	check_true(bool(conflict["blocked"]), "conflicting green blocks")
	check_true(str(conflict["reason"]).contains("Conflicting green"), "conflict reason is named")
	check_true(not (conflict["conflicts"] as Array).is_empty(), "conflict list is populated")
	ToolService.road_junction_begin(_center_id, {"preset": "signal", "phases": bad_phase})
	check_false(ToolService.road_junction_commit(), "conflicting green refuses commit")
	check_eq(EconomyManager.get_balance_cents(), balance, "conflict leaves funds")
	check_true(_net.get_road_node(_center_id).junction.is_empty(), "conflict leaves no record")
	_teardown()


func test_occupied_site_protected_parcel_and_community_refuse() -> void:
	_fixture()
	var root := get_tree_root()
	var parcels := ParcelManager.new()
	root.add_child(parcels)
	var lot := ZoneParcel.new()
	lot.id = &"rb6_lot"
	lot.assign_polygon(PackedVector2Array([Vector2(2, 2), Vector2(6, 2), Vector2(6, 6), Vector2(2, 6)]))
	lot.set_locked(true)
	parcels.add_parcel(lot)
	var protected_plan := RoadJunctionEdit.plan(_net, _center_id, {"preset": "roundabout"})
	check_true(bool(protected_plan["blocked"]), "locked parcel blocks roundabout footprint")
	check_true(str(protected_plan["reason"]).contains("protected parcel"), "parcel reason is named")
	lot.set_locked(false)
	lot.assign_building(&"corner_house")
	var occupied_plan := RoadJunctionEdit.plan(_net, _center_id, {"preset": "roundabout"})
	check_true(bool(occupied_plan["blocked"]), "occupied parcel blocks roundabout footprint")
	check_true(str(occupied_plan["reason"]).contains("displace a building"), "occupied reason is named")
	root.remove_child(parcels)
	parcels.free()
	var community := RoadJunctionEdit.plan(_net, _center_id, {"preset": "signal", "community_owned": true})
	check_true(bool(community["blocked"]), "community-owned street blocks")
	check_true(str(community["reason"]).contains("Revise the community"), "community reason is named")
	_teardown()


func test_cancellation_restores_settings_and_topology_keeps_manual() -> void:
	_fixture()
	var arms: Array = RoadJunctionEdit.plan(_net, _center_id, {"preset": "signal"})["arm_ids"]
	var manual := {}
	manual["%s>%s" % [str(arms[0]), str(arms[2])]] = false
	var first := ToolService.road_junction_begin(_center_id, {"preset": "priority", "manual_turns": manual})
	check_true(bool(first.get("can_apply", false)), "manual turn plan can apply")
	check_true(ToolService.road_junction_commit(), "manual override commits")
	check_true(_net.get_road_node(_center_id).junction["manual_turns"].has("%s>%s" % [str(arms[0]), str(arms[2])]), "manual turn stored")
	ToolService.road_junction_begin(_center_id, {"preset": "roundabout", "ring_radius_m": 11.0})
	ToolService.road_junction_intent(&"cancel")
	check_true(not ToolService.road_junction_active(), "cancel leaves the edit")
	check_eq(str(_net.get_road_node(_center_id).junction.get("preset", "")), "priority", "cancel keeps stored preset")
	check_eq(int(RoadJunctionEdit.plan(_net, _center_id, {})["preserved_manual"].size()), 1, "stored manual still applies")
	var state := _net.capture_state()
	var row: Dictionary = (state["nodes"] as Array)[0]
	# Resize keeps unrelated manual turns when the west arm remains.
	var saved_row: Dictionary = {}
	for raw in state["nodes"]:
		if str((raw as Dictionary).get("id", "")) == str(_center_id):
			saved_row = raw
	check_true(not saved_row.is_empty() and saved_row.has("junction"), "node row carries junction")
	_net.get_road_node(_center_id).remove_segment(_south_id)
	RoadJunctionEdit.remap_for_topology(_net.get_road_node(_center_id))
	var kept: Dictionary = _net.get_road_node(_center_id).junction["manual_turns"]
	check_true(kept.has("%s>%s" % [str(arms[0]), str(arms[2])]), "manual turn between remaining arms survives")
	var legacy := RoadNetwork.new()
	legacy.add_node(Vector3.ZERO, &"legacy_center")
	var w2 := legacy.add_node(Vector3(-40, 0, 0))
	var e2 := legacy.add_node(Vector3(40, 0, 0))
	legacy.add_segment(&"legacy_center", w2.id, _profile())
	legacy.add_segment(&"legacy_center", e2.id, _profile())
	check_true(legacy.get_road_node(&"legacy_center").junction.is_empty(), "legacy junction has no record")
	var migrated := RoadJunctionEdit.plan(legacy, &"legacy_center", {"preset": "auto"})
	check_true(bool(migrated["ok"]) and not bool(migrated["blocked"]), "legacy automatic junction plans cleanly")
	legacy.free()
	_teardown()
