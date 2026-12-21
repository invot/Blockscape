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

## CP5.2 follow-up: the magnetic reference for the current gesture. Built from the newest
## preview result once per revision and reused for every motion event, so the reference is
## the plan the gesture started against and a drag costs arithmetic, not a plan scan.
var _snap_reference: Dictionary = {}
var _snap_revision: int = -1


func get_module_id() -> StringName:
	return &""


## The step id this module serves; `STEP_ANY` for all of them.
func get_step() -> StringName:
	return STEP_ANY


func activate(context: Object) -> void:
	ctx = context
	reset_snap_reference()


func deactivate() -> void:
	ctx = null
	reset_snap_reference()


## True when the module consumed the pointer event.
func handle_pointer(_event: InputEvent, _ground_hit: Dictionary) -> bool:
	return false


## Modules whose drags own their own angle projection can opt out; none do today.
func snap_enabled() -> bool:
	return true


func reset_snap_reference() -> void:
	_snap_reference = {}
	_snap_revision = -1


## CP5.2: the magnetic drag point. `AlignmentGuides` against the plan's boundary, streets
## and lot lines, 1.5 m reach; `shift` (held) suspends it and returns the raw point with no
## guides. A module that is handed a context without a preview result (a test stub) gets the
## raw point back, so snapping never invents geometry. Returns
## `{point, snapped, guides, suspend}`.
func snapped_drag_point(point: Vector2, shift: bool) -> Dictionary:
	var raw := {"point": point, "snapped": false, "guides": [] as Array, "suspend": shift}
	if not snap_enabled() or ctx == null or not ctx.has_method("get_preview_result"):
		return raw
	var result: Variant = ctx.call("get_preview_result")
	if not (result is Dictionary) or (result as Dictionary).is_empty():
		return raw
	var revision := int((result as Dictionary).get("revision", -1))
	if _snap_reference.is_empty() or revision != _snap_revision:
		_snap_reference = AlignmentGuides.context(result)
		_snap_revision = revision
	return AlignmentGuides.build({"point": point}, _snap_reference, {"suspend": shift})


## Metres of ground one reference pixel covers at `point`, or 0 when no camera is known (a
## headless test). Handles are drawn and picked through this one number, so what the player
## sees is what they can grab at every zoom.
func metres_per_pixel(point: Vector2) -> float:
	if ctx == null or not ctx.has_method("metres_per_pixel"):
		return 0.0
	return float(ctx.call("metres_per_pixel", point))


## A pick radius of `pixels` at `point`; `fallback_m` without a camera.
func pick_radius(point: Vector2, pixels: float, fallback_m: float) -> float:
	var scale := metres_per_pixel(point)
	return pixels * scale if scale > 0.0 else fallback_m


## What `ShapeHandles` draws for this step, or {} for nothing. Keys: `draft` (placed
## points), `cursor`, `closing`, `valid`, `edges` (outline rows), `handles`
## (`[{kind, point, dir, hot}]`), `hint` and `pointer`.
func get_shape_view() -> Dictionary:
	return {}


## Corners placed in an unfinished outline; 0 when none is being drawn.
func get_draft_count() -> int:
	return 0


## Take back the last placed corner. False when no outline is being drawn.
func step_back() -> bool:
	return false


## Finish the unfinished outline as if the first corner was clicked.
func finish_drawing() -> bool:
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
