class_name PlanEditModule
extends RefCounted
## Base class and full interface for a planner step module (DESIGN.md §11).
##
## A module owns one step's pointer handling and options. It changes the plan only
## through `ctx.apply_edit(record, label)` (one history entry per completed gesture)
## and `ctx.preview_edit(record)` (live drag, no history); it never touches
## `CommandStack`, `RoadService` or `ParcelManager`. Every method is a safe no-op
## here, so Wave 3 files can land one at a time and the session never edits itself.

## `get_step()` may return this to serve every step (a shared handle module).
const STEP_ANY := &""

## The session, set by `activate()`. Modules read it with `get_plan_snapshot()`
## and `get_preview_result()`, and write through `apply_edit()`/`preview_edit()`.
var ctx: Object = null


func get_module_id() -> StringName:
	return &""


## The step id this module serves; `STEP_ANY` for all of them.
func get_step() -> StringName:
	return STEP_ANY


func activate(context: Object) -> void:
	ctx = context


func deactivate() -> void:
	ctx = null


## True when the module consumed the pointer event.
func handle_pointer(_event: InputEvent, _ground_hit: Dictionary) -> bool:
	return false


## `{key, kind, handle, cursor_hint, guides}` per DESIGN.md §11.
func get_hover() -> Dictionary:
	return {"key": &"", "kind": &"", "handle": &"", "cursor_hint": "", "guides": []}


func get_option_specs() -> Array[ToolOption]:
	return []


func set_option(_id: StringName, _value: Variant) -> void:
	pass


func cancel() -> void:
	pass


## True while a drag is live. The session ignores undo/redo during a gesture.
func is_gesture_open() -> bool:
	return false
