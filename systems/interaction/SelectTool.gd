class_name SelectTool
extends ToolBase
## Inspect: hover and click go through SelectionService only (skills/11 §3, §9).
## The controller owns the throttled hover pick and hands this tool the fresh pick on
## a click, so the tool keeps no copy of the world and no pick logic of its own.
##
## A click on bare ground clears the selection, which is how a card is dismissed
## without a key.

const TOOL_ID := &"select"

## (ground_hit: Dictionary) -> Object, injected by InteractionRoot.
var picker: Callable = Callable()

var _pressed := false


func _init() -> void:
	tool_id = TOOL_ID
	display_name = "Select"
	icon_name = &"ti-pointer"


func deactivate() -> void:
	_pressed = false


func cancel() -> void:
	_pressed = false


func is_armed() -> bool:
	return _pressed


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if not (event is InputEventMouseButton):
		return false
	var button := event as InputEventMouseButton
	if button.button_index != MOUSE_BUTTON_LEFT:
		return false
	if button.pressed:
		_pressed = true
		return true
	if not _pressed:
		return false
	_pressed = false
	SelectionService.set_selection(pick(ground_hit))
	return true


## The inspectable under the pointer, or null for bare ground/terrain.
func pick(ground_hit: Dictionary) -> Object:
	if picker.is_valid():
		return picker.call(ground_hit)
	return null


func get_cost_preview() -> Dictionary:
	var target := SelectionService.get_selected()
	var label := "Inspect"
	if target != null and is_instance_valid(target) and target.has_method("get_inspect_title"):
		label = str(target.call("get_inspect_title"))
	return {
		"items": [{"label": label, "cents": 0}],
		"total_cents": 0,
		"affordable": true,
	}
