extends "res://tests/TestCase.gd"
## RB6.3 V: turn legality, phase conflicts and crossing access have real consequences.

var _net: RoadNetwork
var _center: StringName


func _profile(sidewalk: float = 1.5) -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb6_3"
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


func _fixture(sidewalk: float = 1.5) -> void:
	ToolService.road_junction_intent(&"cancel")
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var c := _net.add_node(Vector3.ZERO)
	_center = c.id
	for offset in [Vector3(-60, 0, 0), Vector3(60, 0, 0), Vector3(0, 0, 60)]:
		var other := _net.add_node(offset)
		_net.add_segment(c.id, other.id, _profile(sidewalk))


func test_turn_toggle_changes_consequence_and_reset_arm_clears() -> void:
	_fixture()
	var arms: Array = RoadJunctionEdit.plan(_net, _center, {})["arm_ids"]
	var target := "%s>%s" % [str(arms[0]), str(arms[2])]
	ToolService.road_junction_begin(_center, {"preset": "auto"})
	check_true(bool(ToolService.road_junction_snapshot()["allowed_turns"].get(target, true)), "turn starts allowed")
	check_true(ToolService.road_junction_intent(&"toggle_turn", target), "turn toggle accepted")
	check_false(bool(ToolService.road_junction_snapshot()["allowed_turns"].get(target, true)), "turn becomes forbidden")
	var manual_now: Dictionary = ToolService.road_junction_snapshot()["manual_turns"]
	check_true(manual_now.has(target) and not bool(manual_now[target]), "manual override is recorded")
	check_true(ToolService.road_junction_commit(), "manual turn commits")
	var stored: Dictionary = _net.get_road_node(_center).junction
	check_false(bool((stored["manual_turns"] as Dictionary).get(target, true)), "forbidden turn is stored")
	ToolService.road_junction_begin(_center, {})
	check_false(bool(ToolService.road_junction_snapshot()["allowed_turns"].get(target, true)), "stored manual turn applies to next plan")
	check_true(ToolService.road_junction_intent(&"reset_arm", str(arms[0])), "arm reset accepted")
	check_true(bool(ToolService.road_junction_snapshot()["allowed_turns"].get(target, true)), "arm reset restores the turn")
	ToolService.road_junction_intent(&"cancel")


func test_signal_conflicts_and_valid_phases() -> void:
	_fixture()
	var arms: Array = RoadJunctionEdit.plan(_net, _center, {})["arm_ids"]
	var a := str(arms[0])
	var b := str(arms[1])
	var c := str(arms[2])
	var bad := [{"id": "phase_bad", "green": ["%s>%s" % [a, b], "%s>%s" % [a, c]], "duration_s": 20.0}]
	var blocked := RoadJunctionEdit.plan(_net, _center, {"preset": "signal", "phases": bad})
	check_true(bool(blocked["blocked"]), "same-approach green is rejected")
	check_true(str(blocked["reason"]).contains("Conflicting green"), "conflict is named in the reason")
	var same_exit := [{"id": "phase_exit", "green": ["%s>%s" % [a, c], "%s>%s" % [b, c]]}]
	check_true(bool(RoadJunctionEdit.plan(_net, _center, {"preset": "signal", "phases": same_exit})["blocked"]), "same-exit green is rejected")
	var head_on := [{"id": "phase_swap", "green": ["%s>%s" % [a, c], "%s>%s" % [c, a]]}]
	check_true(bool(RoadJunctionEdit.plan(_net, _center, {"preset": "signal", "phases": head_on})["blocked"]), "head-on green is rejected")
	var good := [
		{"id": "phase_a", "green": ["%s>%s" % [a, c]], "duration_s": 22.0},
		{"id": "phase_b", "green": ["%s>%s" % [b, c]], "duration_s": 18.0},
	]
	var valid := RoadJunctionEdit.plan(_net, _center, {"preset": "signal", "phases": good})
	check_false(bool(valid["blocked"]), "non-conflicting phases pass")
	check_eq((valid["phases"] as Array).size(), 2, "both phases are kept")
	check_almost(float((valid["phases"][0] as Dictionary)["duration_s"]), 22.0, 0.001, "phase duration is kept")
	ToolService.road_junction_begin(_center, {"preset": "signal", "phases": good})
	check_true(bool(ToolService.road_junction_snapshot()["can_apply"]), "valid signal plan can apply")
	ToolService.road_junction_intent(&"cancel")


func test_inaccessible_crossing_blocks_until_toggled_off() -> void:
	_fixture(0.0)
	var plan := RoadJunctionEdit.plan(_net, _center, {"preset": "auto"})
	check_true(bool(plan["blocked"]), "crossing without sidewalk access blocks")
	check_true(str(plan["reason"]).contains("no sidewalk access"), "crossing reason is named")
	var overrides := {}
	for raw_cross in plan["crossings"]:
		overrides[str((raw_cross as Dictionary)["id"])] = false
	var toggled := RoadJunctionEdit.plan(_net, _center, {"preset": "auto", "crossings": overrides})
	check_false(bool(toggled["blocked"]), "turning the crossings off clears the block")
	var plan_again := RoadJunctionEdit.plan(_net, _center, {})
	check_true(bool(plan_again["blocked"]), "crossing still blocks by default")
	_fixture(1.5)
	var ok := RoadJunctionEdit.plan(_net, _center, {"preset": "auto"})
	check_false(bool(ok["blocked"]), "sidewalk access makes crossings valid")
