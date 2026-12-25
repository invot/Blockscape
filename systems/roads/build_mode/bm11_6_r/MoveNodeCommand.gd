class_name MoveNodeCommand
extends RoadCommand
## One move of a shared road node (BM11.6): the state before and the state after, like every
## road edit. Node and road ids stay, so nothing that names them has to follow.

## Undo tokens of the ground under each road, in the order they were levelled.
var _grounds: Array = []


func _init(p_network: RoadNetwork = null, p_plan: Dictionary = {}) -> void:
	super._init(p_network, p_plan)
	command_name = &"road_move"


func _carry_out() -> bool:
	var reason := ""
	if not bool(plan.get("ok", false)):
		reason = RoadTool.player_reason(str(plan.get("reason", "")))
	elif not _built and network.get_revision() != int(plan["source_revision"]):
		reason = RoadTool.player_reason("The road changed")
	else:
		# Asked again on redo: a lot may have been built on since.
		for row: RoadSegment in plan["rows"]:
			if reason.is_empty():
				reason = RoadClearance.corridor_problem(row.get_plan_polyline(), row.get_total_width())
	if reason.is_empty() and not EconomyManager.can_afford(_charge_cents):
		reason = "Not enough money: this costs %s and you have %s." % _amounts(_charge_cents, EconomyManager.get_balance_cents())
	if not reason.is_empty():
		EventBus.notice_posted.emit({"text": reason, "severity": 1, "focus": _plan_focus()})
		return false
	if _built:
		for ground: Variant in _grounds:
			SiteGrading.redo(ground)
		network.apply_state(_after)
	else:
		_before = network.capture_state()
		for row: RoadSegment in plan["rows"]:
			if not row.profile.is_path():
				_grounds.append(SiteGrading.apply_to_terrain(SiteGrading.road_site(row.get_plan_polyline(), row.get_total_width() * 0.5)))
		_after = _moved_state()
		network.apply_state(_after)
		_built = true
	_apply_cost()
	return true


func _moved_state() -> Dictionary:
	var rows: Array = plan["rows"]
	var to: Vector3 = plan["position"]
	if _grounds.any(func(ground: Variant) -> bool: return ground != null):
		to.y = TerrainService.get_height_at(to.x, to.z)
		for road: RoadSegment in rows:
			for i in range(1, road.control_points.size() - 1):
				road.control_points[i].y = TerrainService.get_height_at(road.control_points[i].x, road.control_points[i].z)
			road.control_points[0 if road.start_node_id == plan["node_move"] else -1] = to
	var copy := network.duplicate_for_dry_run()
	var moved := plan.duplicate()
	moved["position"] = to
	moved["source_revision"] = copy.get_revision()
	RoadNodeMove.apply(copy, moved)
	var state := copy.capture_state()
	copy.free()
	return state


func undo() -> bool:
	if network == null or not is_instance_valid(network) or _before.is_empty():
		return false
	network.apply_state(_before)
	for i in range(_grounds.size() - 1, -1, -1):
		SiteGrading.undo(_grounds[i])
	_stands = false
	if _charge_cents > 0:
		EconomyManager.credit(_charge_cents, "Road refund")
	return true


func get_description() -> String:
	return "Move road"


func to_dict() -> Dictionary:
	return {"kind": "road_move", "node": String(plan.get("node_move", "")), "charge_cents": _charge_cents}
