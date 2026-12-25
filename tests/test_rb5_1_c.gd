extends "res://tests/TestCase.gd"
## RB5.1 C: parking approval, occupied/protected site blocking, rollback, and the
## live controller lane-plus gesture plus live overlay handles through ToolService.

const VIEW := Vector2i(1280, 720)


class PlanTool extends ToolBase:
	func _init() -> void:
		tool_id = &"road"
		display_name = "Roads"

	func begin_road_plan() -> void:
		pass

	func road_plan_snapshot() -> Dictionary:
		return {"dirty": false, "can_undo": false, "can_redo": false, "cost_cents": 0, "reason": "", "revision": 0, "length_m": 0.0, "worst_grade_pct": 0.0, "affected_owners": [], "pending_nodes": [], "items": [], "grid": false, "magnets": true, "guides": true, "free": false, "snap_source": &"free", "curve": false, "can_straighten": false, "can_finish": false, "bend_grip": {}, "grips": []}

	func road_plan_history(_redo: bool) -> bool:
		return true

	func road_plan_command() -> EditorCommand:
		return null


var _net: RoadNetwork
var _host: RoadSegment
var _old_net: RoadNetwork
var _ids: Dictionary
var _funds: Dictionary


func _fixture(with_parking: bool = false) -> void:
	ToolService.road_lane_intent(&"cancel")
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_old_net = RoadService.get_network()
	_ids = Ids.snapshot()
	_funds = EconomyManager.save_state()
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var p := RoadProfile.new()
	p.profile_id = &"rb5_oneway"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 0.0
	p.sidewalk_r = 0.0
	p.parking_l = RoadProfile.Parking.PARALLEL if with_parking else RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.PARALLEL if with_parking else RoadProfile.Parking.NONE
	p.one_way = 1
	p.sanitise()
	p.recompute_cost()
	var a := _net.add_node(Vector3(0, 0, 20))
	var b := _net.add_node(Vector3(0, 0, -100))
	_host = _net.add_segment(a.id, b.id, p)


func _teardown() -> void:
	ToolService.road_lane_intent(&"cancel")
	if RoadService.get_network() == _net:
		RoadService.set_network(_old_net)
	Ids.restore(_ids)
	EconomyManager.load_state(_funds)
	CommandStack.clear()


func test_parking_loss_requires_explicit_decision_and_saves_a_bay() -> void:
	_fixture(true)
	var plan := ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	check_true(int(plan.get("parking_loss", 0)) == 12, "76 m of parking is 12 bays")
	check_true(bool(plan.get("parking_approval_required", false)), "parking loss needs a decision")
	check_false(bool(plan.get("can_apply", false)), "unapproved parking loss cannot apply")
	check_true(str(plan.get("reason", "")).contains("Use 12 parking spaces"), "reason names the loss")
	check_false(ToolService.road_lane_commit(), "unapproved plan refuses to commit")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "refusal leaves no rows")
	var shortened := ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 90.0, "side": 1, "arrival": "continue"})
	check_true(int(shortened.get("parking_loss", 0)) == 11, "shortening by 6 m saves one bay")
	check_true(ToolService.road_lane_intent(&"approve_parking"), "parking decision is recorded")
	var approved := ToolService.road_lane_snapshot()
	check_true(bool(approved.get("parking_conversion", false)), "plan becomes a legal conversion")
	check_true(bool(approved.get("can_apply", false)), "approved conversion can apply")
	check_eq(int(approved.get("parking_loss", 0)), 11, "approved plan keeps its bay count")
	var balance := EconomyManager.get_balance_cents()
	var price := int(approved.get("price_cents", 0))
	check_true(ToolService.road_lane_commit(), "approved conversion commits")
	check_eq(EconomyManager.get_balance_cents(), balance - price, "approved conversion charges exact cents")
	check_true(CommandStack.undo(), "conversion undoes")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "undo removes the lane")
	check_eq(EconomyManager.get_balance_cents(), balance, "undo refunds exact cents")
	_teardown()


func test_locked_and_occupied_parcels_block_and_roll_back() -> void:
	_fixture(false)
	var root := get_tree_root()
	var parcels := ParcelManager.new()
	root.add_child(parcels)
	var lot := ZoneParcel.new()
	lot.id = &"rb5_lot"
	lot.assign_polygon(PackedVector2Array([Vector2(1.2, 20), Vector2(8, 20), Vector2(8, -100), Vector2(1.2, -100)]))
	lot.set_locked(true)
	parcels.add_parcel(lot)
	var blocked := ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	check_false(bool(blocked.get("can_apply", false)), "locked parcel blocks the lane")
	check_true(str(blocked.get("reason", "")).contains("protected parcel"), "locked parcel reason is named")
	check_false(ToolService.road_lane_commit(), "locked parcel refuses commit")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "no partial rows after parcel refusal")
	lot.set_locked(false)
	lot.assign_building(&"house_1")
	var occupied := ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue"})
	check_false(bool(occupied.get("can_apply", false)), "occupied parcel blocks the lane")
	check_true(str(occupied.get("reason", "")).contains("displace a building"), "occupied reason is named")
	var left := ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": -1, "arrival": "continue"})
	check_true(bool(left.get("can_apply", false)), "the opposite side avoids the occupied parcel")
	ToolService.road_lane_intent(&"cancel")
	root.remove_child(parcels)
	parcels.free()
	_teardown()


func test_stale_revision_and_funds_roll_back_parking_conversion() -> void:
	_fixture(true)
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue", "accept_parking_loss": true})
	var balance := EconomyManager.get_balance_cents()
	_net.add_node(Vector3(200, 0, 200))
	check_false(ToolService.road_lane_commit(), "stale plan cannot commit")
	check_eq(EconomyManager.get_balance_cents(), balance, "stale plan leaves funds")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "stale plan leaves no rows")
	ToolService.road_lane_begin(_host.id, {"start_m": 20.0, "end_m": 96.0, "side": 1, "arrival": "continue", "accept_parking_loss": true})
	EconomyManager.reset(10)
	check_false(ToolService.road_lane_commit(), "insufficient funds refuse conversion")
	check_eq(EconomyManager.get_balance_cents(), 10, "balance untouched")
	check_eq(_net.get_segment(_host.id).lane_edits.size(), 0, "poor conversion leaves no rows")
	_teardown()


func test_live_controller_plus_gesture_and_overlay_handles() -> void:
	_fixture(false)
	var root := get_tree_root()
	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.size = Vector2(VIEW)
	root.add_child(holder)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	holder.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 180.0
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0, 100, 0), Vector3.ZERO, Vector3(0, 0, -1))
	camera.current = true
	var controller := InteractionController.new()
	viewport.add_child(controller)
	controller.ground_hit_provider = func(_screen: Vector2) -> Dictionary:
		return {"hit": true, "position": Vector3(0, 0, -40), "normal": Vector3.UP}
	var tool := PlanTool.new()
	root.add_child(tool)
	check_true(ToolService.activate_tool(tool), "road plan tool activates")
	check_true(controller.is_road_plan_view(), "controller sees the road plan view")
	var project := controller._lane_project()
	check_true(project.is_valid(), "live projection exists")
	var handles := ToolService.road_lane_handles(project, _host.id)
	check_eq(handles.size(), 6, "live handles come through ToolService and I")
	var target: Dictionary = {}
	for raw in handles:
		var h: Dictionary = raw
		var screen: Vector2 = h["screen"]
		if str(h["kind"]) == "mid" and int(h["side"]) == 1 and Rect2(Vector2.ZERO, Vector2(VIEW)).has_point(screen):
			target = h
			break
	check_false(target.is_empty(), "a mid-right plus projects inside the viewport")
	if not target.is_empty():
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = target["screen"]
		press.global_position = target["screen"]
		controller._unhandled_input(press)
		check_true(ToolService.road_lane_active(), "clicking the plus starts a lane session")
		check_true(bool(controller.get_lane_gesture().get("active", true)), "controller holds the live gesture")
		check_eq(int(ToolService.road_lane_snapshot().get("side", 0)), 1, "live plus picks its side")
		var release := InputEventMouseButton.new()
		release.button_index = MOUSE_BUTTON_LEFT
		release.pressed = false
		release.position = target["screen"]
		release.global_position = target["screen"]
		controller._unhandled_input(release)
		check_true(ToolService.road_lane_active(), "release stages the plan and keeps the overlay")
		var motion := InputEventMouseMotion.new()
		motion.position = target["screen"] + Vector2(0, 80)
		controller._unhandled_input(motion)
		check_true(ToolService.road_lane_active(), "motion keeps the session")
		var esc := InputEventKey.new()
		esc.keycode = KEY_ESCAPE
		esc.physical_keycode = KEY_ESCAPE
		esc.pressed = true
		controller._unhandled_input(esc)
		check_false(ToolService.road_lane_active(), "Escape cancels the live lane session")
		check_true(controller.get_lane_gesture().is_empty(), "Escape clears the held gesture")
	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	ToolService.road_lane_intent(&"cancel")
	holder.free()
	root.remove_child(tool)
	tool.free()
	_teardown()
