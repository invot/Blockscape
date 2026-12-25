extends Node
## Owns exactly one active ToolBase. The UI renders get_option_specs() generically
## and never types a tool. Contract: skills/01-architecture-contracts.md §6.

signal road_plan_changed

var _planning := false
## Wave 4 RB4.1/CR-202: lane-add session. One gesture stages one plan; accept commits
## one LaneEditCommand. Outside a road plan or without a network the snapshot is
## empty and intents return false. H and I read this public snapshot only.
var _lane_host: StringName = &""
var _lane_requested: Dictionary = {}
var _lane_plan: Dictionary = {}
var _lane_reason: String = ""
var _lane_serial: int = 0
var _junction_node: StringName = &""
var _junction_requested: Dictionary = {}
var _junction_plan: Dictionary = {}
var _junction_reason: String = ""
var _junction_serial: int = 0
var _inspecting := false
var _grade := false
var _exit_pending := false
var _next: ToolBase
var _suspended: Array[StringName] = []
var _applying := false
var _active: ToolBase = null


func activate_tool(tool: ToolBase) -> bool:
	if tool == null:
		return false
	if _active == tool:
		return true

	if not _request_exit(tool):
		return false
	if _active != null and is_instance_valid(_active):
		var previous := _active
		_active = null
		previous.deactivate()
		EventBus.tool_deactivated.emit(previous.tool_id)

	_active = tool
	tool.activate()
	if tool.has_method("begin_road_plan"):
		_planning = true
		_suspended = OverlayService.get_active()
		for id in _suspended:
			OverlayService.set_overlay(id, false)
		GameClock.hold_road_plan(true)
		tool.tree_exiting.connect(_road_owner_leaving)
		tool.call("begin_road_plan")
		road_plan_changed.emit()
	EventBus.tool_activated.emit(tool.tool_id)
	EventBus.tool_options_changed.emit()
	return true


func deactivate() -> void:
	if _active == null or not _request_exit(null):
		return
	var previous := _active
	_active = null
	if is_instance_valid(previous):
		previous.deactivate()
		EventBus.tool_deactivated.emit(previous.tool_id)
	EventBus.tool_options_changed.emit()


## Esc: cancel the pending stroke, keep the tool active.
func cancel() -> void:
	if _active != null and is_instance_valid(_active):
		_active.cancel()
		# Esc drops a draft/cost preview; the generic options bar must redraw.
		EventBus.tool_options_changed.emit()


func get_active_tool() -> ToolBase:
	if not is_instance_valid(_active):
		_active = null
		if _planning:
			_finish_plan()
	return _active


func get_option_specs() -> Array[ToolOption]:
	var tool := get_active_tool()
	if tool == null:
		return []
	return tool.get_option_specs()


func set_option(id: StringName, value: Variant) -> void:
	var tool := get_active_tool()
	if tool == null:
		return
	tool.set_option(id, value)
	EventBus.tool_options_changed.emit()


func road_plan_active() -> bool:
	return _planning


func road_plan_snapshot() -> Dictionary:
	if not _planning or not is_instance_valid(_active):
		return {}
	var state: Dictionary = _active.call("road_plan_snapshot").duplicate(true)
	state.merge({"active": true, "inspecting": _inspecting, "grade": _grade,
		"exit_pending": _exit_pending}, true)
	if str(state.get("reason", "")).is_empty() and not EconomyManager.can_afford(int(state.get("cost_cents", 0))):
		state["reason"] = "Not enough money for this plan."
	return state


## Forward a curve/gesture intent (curve, straighten, corner, finish, cancel) to the
## active tool when it exposes curve_intent(). Additive CR-201 seam for lane H and I.
func road_plan_tool_intent(action: StringName) -> bool:
	if not _planning or _applying or not is_instance_valid(_active):
		return false
	if not _active.has_method("curve_intent"):
		return false
	var handled := bool(_active.call("curve_intent", action))
	if handled:
		road_plan_changed.emit()
	return handled


func road_plan_intent(action: StringName) -> bool:
	if not _planning or _applying or CommandStack.is_executing or CommandStack.is_group_open():
		return false
	if _exit_pending and action not in [&"apply", &"discard", &"keep"]:
		return false
	match action:
		&"exit":
			deactivate()
			return true
		&"keep":
			_exit_pending = false
			_next = null
		&"undo", &"redo":
			cancel()
			if not _active.has_method("road_plan_history") or not _active.call("road_plan_history", action == &"redo"):
				return false
		&"inspect":
			cancel()
			_inspecting = not _inspecting
		&"grade":
			_grade = not _grade
		&"apply", &"discard":
			cancel()
			if action == &"apply":
				var state := road_plan_snapshot()
				if not state.get("dirty", false) or not str(state.get("reason", "")).is_empty():
					return false
				var command := _active.call("road_plan_command") as EditorCommand
				if command == null or -command.cost_cents != int(state["cost_cents"]):
					return false
				_applying = true
				var applied := CommandStack.commit(command)
				_applying = false
				if not applied:
					return false
			var target := _next
			_finish_plan()
			deactivate()
			if is_instance_valid(target):
				activate_tool(target)
			return true
		_:
			return false
	road_plan_changed.emit()
	return true


func _request_exit(target: ToolBase) -> bool:
	if not _planning:
		return true
	if _applying or _exit_pending:
		return false
	cancel()
	if road_plan_snapshot().get("dirty", false):
		_next = target
		_exit_pending = true
		road_plan_changed.emit()
		return false
	_finish_plan()
	return true


func _road_owner_leaving() -> void:
	# Scene teardown cannot keep a modal open or carry a draft into another district.
	_finish_plan()
	deactivate()


func _finish_plan() -> void:
	if is_instance_valid(_active) and _active.tree_exiting.is_connected(_road_owner_leaving):
		_active.tree_exiting.disconnect(_road_owner_leaving)
	_planning = false
	_inspecting = false
	_grade = false
	_exit_pending = false
	_next = null
	for id in OverlayService.get_active():
		OverlayService.set_overlay(id, false)
	for id in _suspended:
		OverlayService.set_overlay(id, true)
	_suspended.clear()
	GameClock.hold_road_plan(false)
	road_plan_changed.emit()


## --- Wave 4 lane edits (CR-202, additive) ----------------------------------

func road_lane_active() -> bool:
	return not _lane_host.is_empty() and not _lane_plan.is_empty()


func road_lane_changed_serial() -> int:
	return _lane_serial


func road_lane_snapshot() -> Dictionary:
	if _lane_host.is_empty():
		return {}
	var out := _lane_plan.duplicate(true)
	var reason := _lane_reason
	if reason.is_empty():
		reason = str(_lane_plan.get("reason", ""))
	var price := int(_lane_plan.get("price_cents", 0))
	if reason.is_empty() and not EconomyManager.can_afford(price):
		reason = "Not enough money for this lane edit."
	var arrival := str(_lane_plan.get("arrival", "continue"))
	out.merge({
		"active": true, "host_id": _lane_host, "selected_id": _lane_host,
		"requested": _lane_requested.duplicate(true),
		"reason": reason, "blocked_reason": str(_lane_plan.get("blocked_reason", "")),
		"can_apply": reason.is_empty() and bool(_lane_plan.get("ok", false)),
		"arrival_label": "Merge into lane" if arrival == "merge" else "Continue beside",
		"side_label": "Right side" if int(_lane_plan.get("side", 1)) > 0 else "Left side",
		"side": int(_lane_plan.get("side", 1)),
		"arrival": arrival,
		"target_successor_id": _lane_plan.get("target_successor_id", &""),
		"continue_lane_id": _lane_plan.get("continue_lane_id", &""),
		"branch_lane_id": _lane_plan.get("branch_lane_id", &""),
		"parking_loss": int(_lane_plan.get("parking_loss", 0)),
		"parking_approval_required": bool(_lane_plan.get("parking_approval_required", false)),
		"parking_conversion": bool(_lane_plan.get("parking_conversion", false)),
	}, true)
	return out


func road_lane_begin(host_id: StringName, params: Dictionary = {}) -> Dictionary:
	_lane_host = host_id
	_lane_requested = params.duplicate(true)
	_lane_plan = {}
	_lane_reason = ""
	_replan_lane()
	_lane_serial += 1
	road_plan_changed.emit()
	return road_lane_snapshot()


func road_lane_update(params: Dictionary) -> Dictionary:
	if _lane_host.is_empty():
		return {}
	for key in params.keys():
		_lane_requested[key] = params[key]
	_replan_lane()
	_lane_serial += 1
	road_plan_changed.emit()
	return road_lane_snapshot()


func _replan_lane() -> void:
	if _lane_host.is_empty():
		return
	var network := RoadService.get_network()
	var candidate := RoadLaneEdit.plan(network, _lane_host, _lane_requested)
	if bool(candidate.get("ok", false)):
		_lane_plan = candidate
		_lane_reason = ""
		return
	# Keep the last valid split, side and mode; report the blocking reason.
	_lane_reason = str(candidate.get("reason", "Cannot plan this lane edit."))
	if _lane_plan.is_empty():
		_lane_plan = candidate


func road_lane_intent(action: StringName) -> bool:
	if _lane_host.is_empty():
		return false
	match action:
		&"continue", &"follow":
			_lane_requested["arrival"] = RoadLaneEdit.ARRIVAL_CONTINUE
		&"merge":
			_lane_requested["arrival"] = RoadLaneEdit.ARRIVAL_MERGE
		&"toggle_arrival", &"arrival":
			var current := str(_lane_plan.get("arrival", "continue"))
			_lane_requested["arrival"] = RoadLaneEdit.ARRIVAL_MERGE if current == RoadLaneEdit.ARRIVAL_CONTINUE else RoadLaneEdit.ARRIVAL_CONTINUE
		&"flip", &"flip_side":
			var side := int(_lane_requested.get("side", _lane_plan.get("side", 1)))
			_lane_requested["side"] = -side if side != 0 else 1
		&"left", &"side_left":
			_lane_requested["side"] = -1
		&"right", &"side_right":
			_lane_requested["side"] = 1
		&"approve_parking", &"use_parking":
			_lane_requested["accept_parking_loss"] = true
		&"remove", &"cancel", &"discard":
			_lane_host = &""
			_lane_requested = {}
			_lane_plan = {}
			_lane_reason = ""
			_lane_serial += 1
			road_plan_changed.emit()
			return true
		&"accept", &"apply":
			return road_lane_commit()
		_:
			return false
	_replan_lane()
	_lane_serial += 1
	road_plan_changed.emit()
	return true


func road_lane_commit() -> bool:
	if _lane_host.is_empty() or _lane_plan.is_empty():
		return false
	if not _lane_reason.is_empty():
		return false
	var network := RoadService.get_network()
	var command := LaneEditCommand.new(network, _lane_plan)
	var problem := command.validate()
	if not problem.is_empty():
		_lane_reason = problem
		_lane_serial += 1
		road_plan_changed.emit()
		return false
	if not EconomyManager.can_afford(command.get_charge_cents()):
		_lane_reason = "Not enough money for this lane edit."
		_lane_serial += 1
		road_plan_changed.emit()
		return false
	if not CommandStack.commit(command):
		return false
	_lane_host = &""
	_lane_requested = {}
	_lane_plan = {}
	_lane_reason = ""
	_lane_serial += 1
	road_plan_changed.emit()
	return true


## RB5.1/RB4.4: public handle query for the live overlay. The projection callback
## maps a world point to viewport pixels; no system or camera type leaks to UI.
func road_lane_handles(project: Callable, selected_id: StringName = &"") -> Array[Dictionary]:
	var network := RoadService.get_network()
	if network == null:
		return []
	return RoadLaneInput.collect_handles(network, project, selected_id)


## RB5.2: choose a parking-to-travel conversion on the selected host side.
func road_lane_approve_parking() -> bool:
	return road_lane_intent(&"approve_parking")


## --- Wave 6 junction upgrades (CR-204, additive) -----------------------------
func road_junction_active() -> bool:
	return not _junction_node.is_empty() and not _junction_plan.is_empty()


func road_junction_changed_serial() -> int:
	return _junction_serial


func road_junction_snapshot() -> Dictionary:
	if _junction_node.is_empty():
		return {}
	var out := _junction_plan.duplicate(true)
	var reason := _junction_reason
	if reason.is_empty():
		reason = str(_junction_plan.get("reason", ""))
	var price := int(_junction_plan.get("price_cents", 0))
	if reason.is_empty() and not EconomyManager.can_afford(price):
		reason = "Not enough money for this junction upgrade."
	out.merge({
		"active": true, "selected_id": _junction_node,
		"requested": _junction_requested.duplicate(true),
		"reason": reason, "blocked_reason": str(_junction_plan.get("blocked_reason", "")),
		"can_apply": reason.is_empty() and bool(_junction_plan.get("ok", false)) and not bool(_junction_plan.get("blocked", false)),
	}, true)
	return out


func road_junction_begin(node_id: StringName, params: Dictionary = {}) -> Dictionary:
	_junction_node = node_id
	_junction_requested = params.duplicate(true)
	_junction_plan = {}
	_junction_reason = ""
	_replan_junction()
	_junction_serial += 1
	road_plan_changed.emit()
	return road_junction_snapshot()


func road_junction_update(params: Dictionary) -> Dictionary:
	if _junction_node.is_empty():
		return {}
	for key in params.keys():
		_junction_requested[key] = params[key]
	_replan_junction()
	_junction_serial += 1
	road_plan_changed.emit()
	return road_junction_snapshot()


func _replan_junction() -> void:
	if _junction_node.is_empty():
		return
	var network := RoadService.get_network()
	var candidate := RoadJunctionEdit.plan(network, _junction_node, _junction_requested)
	if bool(candidate.get("ok", false)):
		_junction_plan = candidate
		_junction_reason = ""
		return
	_junction_reason = str(candidate.get("reason", "Cannot plan this junction upgrade."))
	if _junction_plan.is_empty():
		_junction_plan = candidate


func road_junction_intent(action: StringName, value: Variant = null) -> bool:
	if _junction_node.is_empty():
		return false
	match action:
		&"auto", &"priority", &"signal", &"roundabout":
			var text := String(action)
			_junction_requested["preset"] = text
		&"set_priority", &"priority_arm":
			_junction_requested["priority_arm"] = str(value) if value != null else str(_junction_requested.get("priority_arm", ""))
		&"toggle_turn", &"turn":
			if value != null:
				var movement := str(value)
				var manual: Dictionary = {}
				var requested_manual: Variant = _junction_requested.get("manual_turns", {})
				if requested_manual is Dictionary:
					manual = (requested_manual as Dictionary).duplicate(true)
				var allowed_map: Dictionary = _junction_plan.get("allowed_turns", {}) if _junction_plan.get("allowed_turns", {}) is Dictionary else {}
				var current := bool(manual.get(movement, allowed_map.get(movement, true)))
				manual[movement] = not current
				_junction_requested["manual_turns"] = manual
			else:
				return false
		&"reset_manual":
			_junction_requested["reset_manual"] = true
			_junction_requested["manual_turns"] = {}
		&"reset_arm":
			if value != null:
				var arm_text := str(value)
				var reset_arms: Array = []
				var requested_resets: Variant = _junction_requested.get("reset_arms", [])
				if requested_resets is Array:
					reset_arms = (requested_resets as Array).duplicate()
				if not reset_arms.has(arm_text):
					reset_arms.append(arm_text)
				_junction_requested["reset_arms"] = reset_arms
				var manual_arm: Dictionary = {}
				var requested_arm_manual: Variant = _junction_requested.get("manual_turns", {})
				if requested_arm_manual is Dictionary:
					manual_arm = (requested_arm_manual as Dictionary).duplicate(true)
				for key in manual_arm.keys():
					if str(key).begins_with(arm_text + ">"):
						manual_arm.erase(key)
				_junction_requested["manual_turns"] = manual_arm
		&"toggle_crossing", &"crossing":
			if value != null:
				var crossing := str(value)
				var current_cross: Array = _junction_plan.get("crossings", [])
				var defaults: Dictionary = {}
				var requested_cross: Variant = _junction_requested.get("crossings", {})
				if requested_cross is Dictionary:
					defaults = (requested_cross as Dictionary).duplicate(true)
				var was_enabled := true
				for raw in current_cross:
					if str((raw as Dictionary).get("id", "")) == crossing:
						was_enabled = bool((raw as Dictionary).get("enabled", true))
				defaults[crossing] = not was_enabled
				_junction_requested["crossings"] = defaults
		&"reverse_priority", &"flip_priority":
			var arms: Array = _junction_plan.get("arm_ids", [])
			var current := str(_junction_plan.get("priority_arm", ""))
			var index := arms.find(current)
			if arms.size() > 1:
				_junction_requested["priority_arm"] = str(arms[(index + 1) % arms.size()])
		&"remove", &"cancel", &"discard":
			_junction_node = &""
			_junction_requested = {}
			_junction_plan = {}
			_junction_reason = ""
			_junction_serial += 1
			road_plan_changed.emit()
			return true
		&"accept", &"apply":
			return road_junction_commit()
		_:
			return false
	_replan_junction()
	_junction_serial += 1
	road_plan_changed.emit()
	return true


func road_junction_commit() -> bool:
	if _junction_node.is_empty() or _junction_plan.is_empty():
		return false
	if not _junction_reason.is_empty() or bool(_junction_plan.get("blocked", false)):
		return false
	var network := RoadService.get_network()
	var command := JunctionEditCommand.new(network, _junction_plan)
	var problem := command.validate()
	if not problem.is_empty():
		_junction_reason = problem
		_junction_serial += 1
		road_plan_changed.emit()
		return false
	if not EconomyManager.can_afford(command.get_charge_cents()):
		_junction_reason = "Not enough money for this junction upgrade."
		_junction_serial += 1
		road_plan_changed.emit()
		return false
	if not CommandStack.commit(command):
		return false
	_junction_node = &""
	_junction_requested = {}
	_junction_plan = {}
	_junction_reason = ""
	_junction_serial += 1
	road_plan_changed.emit()
	return true
