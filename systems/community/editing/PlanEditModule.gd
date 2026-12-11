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


## True when `id` is one of this step's own options, so the session can route a
## `set_param` that names it instead of treating it as a plan parameter.
func owns_option(id: StringName) -> bool:
	for option in get_option_specs():
		if option.id == id:
			return true
	return false


## A step option's current value (for the snapshot's `params`), or null.
func get_option_value(_id: StringName) -> Variant:
	return null


## DESIGN §11 `context_action` surface for `key`: `[{id, label}]`, empty when the
## item has none. The session publishes this and routes the chosen action back.
func get_context_actions(_key: StringName) -> Array[Dictionary]:
	return []


## Route one context action. False means refused; the module's own reason (if any)
## is already in the session through `apply_edit`/`refuse`.
func handle_context_action(_action: StringName, _key: StringName) -> bool:
	return false


## Keyboard events for this step. The pointer surface already accepts `InputEventKey`,
## so a module with no separate key path inherits this and needs no edit.
func handle_key(event: InputEvent) -> bool:
	return handle_pointer(event, {})


func cancel() -> void:
	pass


## True while a drag is live. The session ignores undo/redo during a gesture.
func is_gesture_open() -> bool:
	return false
