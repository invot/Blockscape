extends Node
## Owns exactly one active ToolBase. The UI renders get_option_specs() generically
## and never types a tool. Contract: skills/01-architecture-contracts.md §6.

signal road_plan_changed

var _planning := false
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
