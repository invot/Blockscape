extends RoadCommand
## One quoted graph replacement. All fallible checks precede the single patch
## write and graph publication. Redo restores the same saved IDs and curves.
var steps: Array[Dictionary]
var stamp: Dictionary


func _init(live: RoadNetwork, history: Array[Dictionary], base: Dictionary) -> void:
	var quote: Dictionary = history[-1].quote
	super(live, {"ok": true, "charge_cents": quote.cost_cents, "length_m": quote.length_m})
	command_name = &"road_plan"
	steps = history
	stamp = base
	_before = steps[0].state
	_after = steps[-1].state


static func _service_stamp(key: StringName) -> Array:
	var provider := ServiceLocator.get_service(key)
	if provider == null or not provider.has_method("get_revision"):
		return []
	return [provider.get_instance_id(), provider.call("get_revision")]


static func source_stamp(live: RoadNetwork) -> Dictionary:
	var ids := Ids.snapshot()
	var canvas := TerrainService.get_canvas()
	return {"roads": live.get_revision() if is_instance_valid(live) else -1,
		"terrain": TerrainService.get_revision(), "canvas": canvas.get_instance_id() if canvas != null else 0,
		"parcels": _service_stamp(&"parcels"), "buildings": _service_stamp(&"buildings"),
		"cover": TerrainService.get_cover_revision(), "relief": canvas.get_revision() if canvas != null else 0,
		"curbs": RoadService.get_curb_revision(), "node": ids.get("node", 0), "seg": ids.get("seg", 0)}


static func issue(live: RoadNetwork, base: Dictionary) -> String:
	if not is_instance_valid(live) or RoadService.get_network() != live:
		return "The district road network is unavailable."
	if source_stamp(live) != base:
		return "The district changed. Discard this plan and start again."
	return ""


func validate() -> String:
	if not is_instance_valid(network) or RoadService.get_network() != network:
		return "The district road network is unavailable."
	if not _built:
		var reason := issue(network, stamp)
		if not reason.is_empty():
			return reason
	for curb in RoadService.get_curb_plans():
		var id := StringName(curb.get("segment_id", &""))
		if steps[-1].changed.has(id) or steps[-1].state.segments.all(func(row: Dictionary) -> bool: return StringName(row.id) != id):
			return "Disconnect the driveway before editing its road."
	var check := network.duplicate_for_dry_run()
	for i in range(1, steps.size()):
		var step: Dictionary = steps[i].plan
		if step.has("lane_plan"):
			# CR-212: an accepted lane edit carries no clearance question of its own;
			# RoadLaneEdit.plan already screened parcels, buildings and entrances.
			check.apply_state(steps[i].state)
			continue
		var blocked := RoadNodeMove.problem(step, check) if step.has("rows") else RoadClearance.plan_problem(step, check)
		if not blocked.is_empty():
			check.free()
			return blocked
		check.apply_state(steps[i].state)
	check.free()
	return ""


func execute() -> bool:
	var reason := validate()
	if not EconomyManager.can_afford(_charge_cents):
		reason = "Not enough money for this plan."
	if not reason.is_empty():
		EventBus.notice_posted.emit({"text": reason, "severity": 1})
		return false
	if _built:
		SiteGrading.redo(_grading)
	elif not steps[-1].patch.is_empty():
		_grading = TerrainService.write_height_patch(steps[-1].patch, steps[-1].heights)
		if _grading == null:
			EventBus.notice_posted.emit({"text": "The ground changed. Start a new road plan.", "severity": 1})
			return false
	_built = true
	_publish(_after, false)
	return true


func undo() -> bool:
	if not is_instance_valid(network) or not _built:
		return false
	SiteGrading.undo(_grading)
	_publish(_before, true)
	return true


func _publish(state: Dictionary, refund: bool) -> void:
	var enabled := network.set_emissions_enabled(false)
	network.apply_state(state)
	network.set_emissions_enabled(enabled)
	if _charge_cents > 0:
		if refund:
			EconomyManager.credit(_charge_cents, "Road plan refund")
		else:
			EconomyManager.deduct(_charge_cents, "Road plan")
	network.notify_network_changed()


func to_dict() -> Dictionary:
	return {"kind": "road_plan", "charge_cents": _charge_cents, "length_m": plan.length_m, "state": _after.duplicate(true)}
