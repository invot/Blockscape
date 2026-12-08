extends Node
## Owns exactly one active ToolBase. The UI renders get_option_specs() generically
## and never types a tool. Contract: skills/01-architecture-contracts.md §6.

var _active: ToolBase = null


func activate_tool(tool: ToolBase) -> bool:
	if tool == null:
		return false
	if _active == tool:
		return true

	if _active != null and is_instance_valid(_active):
		var previous := _active
		_active = null
		previous.deactivate()
		EventBus.tool_deactivated.emit(previous.tool_id)

	_active = tool
	tool.activate()
	EventBus.tool_activated.emit(tool.tool_id)
	EventBus.tool_options_changed.emit()
	return true


func deactivate() -> void:
	if _active == null:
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
	if _active != null and not is_instance_valid(_active):
		_active = null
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
