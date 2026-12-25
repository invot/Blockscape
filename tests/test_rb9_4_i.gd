extends "res://tests/TestCase.gd"
## RB9.4 I: input and accessible action routes. Default Continue beside, explicit
## Merge into lane only, fresh branch no leak, ring upgrade and exact undo.

var _net: RoadNetwork
var _host: RoadSegment
var _center: RoadNode
var _old_net: RoadNetwork
var _ids: Dictionary
var _funds: Dictionary


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb9_input"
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
	ToolService.road_lane_intent(&"cancel")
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
	var w := _net.add_node(Vector3(-120, 0, 0))
	var e := _net.add_node(Vector3(0, 0, -120))
	var s := _net.add_node(Vector3(120, 0, 0))
	_host = _net.add_segment(_center.id, e.id, _profile())
	_net.add_segment(_center.id, w.id, _profile())
	_net.add_segment(_center.id, s.id, _profile())


func _teardown() -> void:
	ToolService.road_lane_intent(&"cancel")
	ToolService.road_junction_intent(&"cancel")
	RoadService.set_network(_old_net)
	Ids.restore(_ids)
	EconomyManager.load_state(_funds)
	CommandStack.clear()
	_net.free()


func test_branching_defaults_to_continue_beside_and_merge_only_on_request() -> void:
	_fixture()
	var snap := ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1})
	check_eq(str(snap.get("arrival", "")), "continue", "fresh branch starts in Continue beside")
	check_eq(str(snap.get("arrival_label", "")), "Continue beside", "the default is readable in words")
	check_true(bool(snap.get("can_apply", false)), "default branch can apply")
	check_eq(float(snap.get("branch_m", 0.0)), 62.0, "split sits at the chosen branch onset")
	check_true(ToolService.road_lane_intent(&"merge"), "Merge into lane is an accessible action")
	check_eq(str(ToolService.road_lane_snapshot().get("arrival", "")), "merge", "merge is selected only by explicit action")
	check_eq(str(ToolService.road_lane_snapshot().get("arrival_label", "")), "Merge into lane", "merge label is readable")
	ToolService.road_lane_intent(&"cancel")
	check_true(not ToolService.road_lane_active(), "cancel leaves no active draft")
	var fresh := ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1})
	check_eq(str(fresh.get("arrival", "")), "continue", "merge choice does not leak into a fresh branch")
	ToolService.road_lane_intent(&"cancel")
	_teardown()


func test_continue_branch_commit_and_exact_undo() -> void:
	_fixture()
	var before := _net.capture_state()
	var balance := EconomyManager.get_balance_cents()
	var snap := ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "branch_m": 62.0, "side": 1})
	check_true(bool(snap.get("can_apply", false)), "branch plan is applicable")
	var price := int(snap.get("price_cents", 0))
	check_true(price > 0, "branch has a positive cost in cents")
	check_true(ToolService.road_lane_commit(), "branch commits")
	check_false(ToolService.road_lane_active(), "commit closes the draft")
	check_eq(EconomyManager.get_balance_cents(), balance - price, "branch charges exact cents once")
	check_true(CommandStack.undo(), "one undo restores the branch")
	check_eq(EconomyManager.get_balance_cents(), balance, "undo refunds exact cents")
	check_eq(_net.capture_state(), before, "undo restores the full graph exactly")
	_teardown()


func test_ring_upgrade_action_path_and_exact_undo() -> void:
	_fixture()
	var before := _net.capture_state()
	var balance := EconomyManager.get_balance_cents()
	var snap := ToolService.road_junction_begin(_center.id, {"preset": "auto"})
	check_true(not snap.is_empty(), "junction draft opens")
	check_true(ToolService.road_junction_intent(&"roundabout"), "ring preset is an accessible action")
	check_eq(str(ToolService.road_junction_snapshot().get("preset", "")), "roundabout", "ring preset is selected")
	check_true(ToolService.road_junction_commit(), "ring upgrade commits")
	check_false(ToolService.road_junction_active(), "commit closes the junction surface")
	var record: Dictionary = _net.get_road_node(_center.id).junction
	check_eq(str(record.get("preset", "")), "roundabout", "ring preset is saved on the junction")
	check_true(CommandStack.undo(), "ring upgrade undoes in one step")
	check_eq(EconomyManager.get_balance_cents(), balance, "ring undo refunds exact cents")
	check_eq(_net.capture_state(), before, "ring undo restores the full graph")
	_teardown()
