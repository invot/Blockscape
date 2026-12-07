class_name ToolBase
extends Node
## Every authoring tool subclasses this. The UI never types a tool: it renders
## get_option_specs() and calls ToolService.set_option().
## Contract: skills/01-architecture-contracts.md §6.

var tool_id: StringName = &""
var display_name: String = ""
var icon_name: StringName = &""


func activate() -> void:
	pass


func deactivate() -> void:
	pass


## Return true when the tool consumed the pointer event.
func handle_pointer(_event: InputEvent, _ground_hit: Dictionary) -> bool:
	return false


func get_option_specs() -> Array[ToolOption]:
	return []


func set_option(_id: StringName, _value: Variant) -> void:
	pass


## Same numbers the command will charge: one function, two consumers.
func get_cost_preview() -> Dictionary:
	return {"items": [], "total_cents": 0}


func commit() -> bool:
	return false


func cancel() -> void:
	pass


## True while a drag stroke is live. Ctrl+Z is ignored during a stroke.
func is_armed() -> bool:
	return false
