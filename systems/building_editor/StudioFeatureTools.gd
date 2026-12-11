class_name StudioFeatureTools
extends RefCounted
## BC4.1 — the Studio dispatcher for every exterior feature tool.
##
## The structure tools (block, wall, half wall, fence, select) keep their own
## `StudioStructureTool`. Everything a Wave 3 feature module authored comes here:
## curved walls, split-level pads and exterior access (Structure tab), roof
## pieces, openings, finishes, exterior details and site items.
##
## Ownership and atomicity:
##   * one gesture at a time; `begin`/`update`/`end`/`cancel` is the whole state
##     machine, and only `end` writes;
##   * validation happens on the candidate value before any mutation, so an
##     invalid anchor, outline or opening is a clean refusal with a reason and the
##     draft is untouched;
##   * a feature bucket has no public writer yet (BC3.2 §6.1 asked for
##     `set_story_feature`), so every write goes through the existing
##     `capture()`/`restore()` path: build a candidate `ExteriorDraft.Snapshot`,
##     restore it inside ONE gesture, and the draft history records exactly one
##     undo entry. That is the CR-054 path: no second history stack.
##
## Categories are resolved from the tool id the HUD submits, never from widget
## state. `tab_for_tool()` answers the tab a tool belongs to, which is how a
## player switches between tabs and tools without losing the story or the
## selection: the draft owns both, and this class never clears them.
##
## Money stays integer cents: the feature modules price their own rows and this
## class only forwards their `cents` values.

signal preview_changed(preview: Dictionary)

const TAB_STRUCTURE := &"structure"
const TAB_ROOFS := &"roofs"
const TAB_OPENINGS := &"openings"
const TAB_FINISHES := &"finishes"
const TAB_DETAILS := &"details"
const TAB_SITE := &"site"
const TAB_TEMPLATES := &"templates"
const TAB_IDS: Array[StringName] = [
	TAB_STRUCTURE, TAB_ROOFS, TAB_OPENINGS, TAB_FINISHES, TAB_DETAILS, TAB_SITE, TAB_TEMPLATES,
]

## One mode per gesture family. The mode decides the preview shape, the candidate
## value and the single write `end()` performs.
enum Mode {
	NONE,
	DRAW_PAD,
	DRAW_ARC,
	PLACE_ACCESS,
	DRAW_ROOF,
	PLACE_OPENING,
	PAINT_FACE,
	PLACE_DETAIL,
	PLACE_SITE,
}

## Split levels move in exact 0.2 m steps (DESIGN.md).
const LEVEL_STEP := 0.2
## A face pick reaches this far from a wall run, plus the wall half-thickness.
const FACE_REACH := 1.2
const MIN_OPENING_WIDTH := 0.4
const MAX_OPENING_WIDTH := 12.0
const DEFAULT_OPENING_WIDTH := 1.2
const DEFAULT_OPENING_HEIGHT := 1.5
## A roof outline below this is refused by the planner; the preview uses the same
## floor, so the visual and the refusal agree.
const MIN_RECT := 0.5
const PB_SLOT := &"wall_field"
const DEFAULT_FACE := &"outward"
const DETAIL_ANCHOR_WALL := &"wall"
const DETAIL_ANCHOR_SLAB := &"slab"

const OP_LINK_STACK := &"link_stack"
const OP_DETACH_STORY := &"detach_story"
const OP_SET_STORY_HEIGHT := &"set_story_height"
const OP_SET_LEVEL_OFFSET := &"set_level_offset"
const OP_REMOVE_PLATFORM := &"remove_platform"
const OP_RECOVER_ANCHORS := &"recover_anchors"
const OP_SET_ROOF_PROFILE := &"set_roof_profile"
const OP_REMOVE_ROOF := &"remove_roof"
const OP_REMOVE_SITE := &"remove_site"
const OP_REMOVE_OPENING := &"remove_opening"
const OP_ACTIONS: Array[StringName] = [
	OP_LINK_STACK, OP_DETACH_STORY, OP_SET_STORY_HEIGHT, OP_SET_LEVEL_OFFSET,
	OP_REMOVE_PLATFORM, OP_RECOVER_ANCHORS, OP_SET_ROOF_PROFILE, OP_REMOVE_ROOF,
	OP_REMOVE_SITE, OP_REMOVE_OPENING,
]

var _history: ExteriorDraftHistory = null
var _draft: ExteriorDraft = null
## Returns {thickness: float, facade: StringName, lot: Rect2} for run collection
## and the site preview. Optional: the defaults below are used when unbound.
var _context: Callable = Callable()
var _guard: Callable = Callable()

var _tool: StringName = &""
var _tab: StringName = &""
var _mode: int = Mode.NONE
var _story_id: StringName = &""
var _press := Vector2.ZERO
var _current := Vector2.ZERO
var _runs: Array[Dictionary] = []
var _face_pick: Dictionary = {}
var _preview: Dictionary = {}
var _guides: Array[Dictionary] = []
var _refusal := ""
## Per-tool control values from the W3 descriptors, clamped by the catalog.
var _controls: Dictionary = {}
var _control_rows: Array[Dictionary] = []
## The last refused or advisory issue set, kept for the context panel.
var _roof_issues: Array[Dictionary] = []
var _site_issues: Array[Dictionary] = []
## Cached plan value: a curve or platform edit changes the runs the next pick sees.
var _plan: Dictionary = {}
var _plan_dirty := true


func _init(history: ExteriorDraftHistory = null, draft: ExteriorDraft = null) -> void:
	_history = history
	_draft = draft if draft != null else (history.get_draft() if history != null else null)


## Bind the session's read-only context (wall thickness, facade, lot bounds).
func bind_context(provider: Callable) -> void:
	_context = provider


## Bind the session's geometry lock. The callable returns a refusal reason, or an
## empty String to allow the edit. A legacy shell the draft cannot rebuild stays
## locked for feature edits too, because a reprojection would drop them.
func bind_guard(guard: Callable) -> void:
	_guard = guard


# --- catalog ----------------------------------------------------------------


## Every Wave 3 tool row, per tab. Additive: the BC2.1 `catalog()` keeps its five
## Structure rows and its honest empty tabs until BC4.5 renders these, so BC2.1's
## pinned catalog test stays true.
static func catalog() -> Dictionary:
	var rows: Dictionary = {}
	rows[TAB_STRUCTURE] = MassingCatalog.added_rows()
	rows[TAB_ROOFS] = _roof_rows()
	rows[TAB_OPENINGS] = FacadeModule.tool_rows(TAB_OPENINGS)
	rows[TAB_FINISHES] = FacadeModule.tool_rows(TAB_FINISHES)
	rows[TAB_DETAILS] = ExteriorDetails.catalog_entries()
	rows[TAB_SITE] = SiteCatalog.catalog_rows()
	rows[TAB_TEMPLATES] = []
	return rows


static func _roof_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in RoofProfileCatalog.all():
		var row: Dictionary = raw
		var profile := StringName(str(row.get("id", &"")))
		if String(profile).is_empty():
			continue
		out.append({
			"id": profile,
			"label": str(row.get("label", String(profile).capitalize())),
			"icon": &"ti-home-roof",
			"hint": "Drag a roof footprint on the active story.",
			"available": true,
			"tab": TAB_ROOFS,
			"controls": (row.get("controls", []) as Array).duplicate(true),
		})
	return out


## The tab a tool id belongs to, or &"" when no catalog owns it. This is the one
## place that maps an id to a family, so a new descriptor needs no dispatcher edit.
static func tab_for_tool(tool_id: StringName) -> StringName:
	if String(tool_id).is_empty():
		return &""
	if StudioStructureTool.TOOL_IDS.has(tool_id) or MassingCatalog.has_tool(tool_id):
		return TAB_STRUCTURE
	if RoofProfileCatalog.is_valid_id(tool_id):
		return TAB_ROOFS
	if FacadeCatalog.has_kind(tool_id):
		return TAB_OPENINGS
	if FacadeCatalog.has_finish(tool_id):
		return TAB_FINISHES
	if ExteriorDetails.descriptor(tool_id) != null:
		return TAB_DETAILS
	if SiteCatalog.has_kind(tool_id):
		return TAB_SITE
	return &""


## True when this dispatcher, not the structure tool, owns the id.
static func owns(tool_id: StringName) -> bool:
	if StudioStructureTool.TOOL_IDS.has(tool_id):
		return false
	return not String(tab_for_tool(tool_id)).is_empty()


# --- tool and controls -------------------------------------------------------


func set_tool(tool_id: StringName) -> bool:
	var tab := tab_for_tool(tool_id)
	if String(tab).is_empty() or not owns(tool_id):
		return false
	if _tool == tool_id:
		return true
	cancel()
	_tool = tool_id
	_tab = tab
	# A new tool starts clean: the last tool's refusal is not its state.
	_refusal = ""
	_control_rows = _rows_for_tool(tool_id, tab)
	_controls = _defaults_for(tool_id, tab)
	_seed_control_defaults()
	_roof_issues = []
	_site_issues = []
	_preview = {}
	_guides = []
	preview_changed.emit(_preview)
	return true


## The structure tool took the pointer back: this dispatcher holds no stroke and
## must not act on the next press.
func clear_tool() -> void:
	cancel()
	_tool = &""
	_tab = &""
	_refusal = ""
	_control_rows = []
	_controls = {}
	_preview = {}
	_guides = []
	_roof_issues = []
	_site_issues = []
	preview_changed.emit(_preview)


func get_tool_id() -> StringName:
	return _tool


func get_tab() -> StringName:
	return _tab


func get_controls() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in _control_rows:
		var copy := (raw as Dictionary).duplicate(true)
		var control_id := StringName(str(copy.get("id", "")))
		var fallback: Variant = copy.get("default", copy.get("value", null))
		copy["value"] = _controls.get(control_id, fallback)
		out.append(copy)
	return out


func get_control_values() -> Dictionary:
	return _controls.duplicate(true)


## True when the active feature tool publishes this control id. The session uses
## it to route a `set_property` intent, so a control can never shadow a draft
## property the tool does not own.
func has_control(control_id: StringName) -> bool:
	return _controls.has(control_id)


func set_control(control_id: StringName, value: Variant) -> bool:
	if not _controls.has(control_id):
		return false
	var next: Variant = _clamp_control(control_id, value)
	if next == null:
		return false
	if _controls[control_id] == next:
		return true
	_controls[control_id] = next
	# A control change never mutates the draft: it tunes the next gesture, so a
	# slider drag stays out of the undo stack, exactly like a tool option.
	if is_dragging():
		_refresh_preview()
	preview_changed.emit(_preview)
	return true


func _rows_for_tool(tool_id: StringName, tab: StringName) -> Array[Dictionary]:
	if tab == TAB_STRUCTURE:
		return MassingCatalog.controls_for(tool_id)
	if tab == TAB_ROOFS:
		var roof := RoofProfileCatalog.descriptor(tool_id)
		return _as_rows(roof.get("controls", []))
	if tab == TAB_OPENINGS:
		return _as_rows(FacadeCatalog.controls(tool_id))
	if tab == TAB_FINISHES:
		# The HUD's swatch strip and scope chips submit `finish` and
		# `paint_scope`. Both are real controls here, so `set_property` can
		# tune them and `feature_controls` publishes their current values.
		var finish_options: Array = []
		for raw in FacadeCatalog.finishes():
			finish_options.append(String((raw as Dictionary).get("id", "")))
		var out: Array[Dictionary] = []
		out.append({
			"id": &"finish", "label": "Finish", "kind": "select",
			"options": finish_options, "default": String(tool_id),
		})
		out.append({
			"id": &"paint_scope", "label": "Paint scope", "kind": "select",
			"options": ["face", "perimeter", "story"], "default": "face",
		})
		return out
	if tab == TAB_SITE:
		return _as_rows(SiteCatalog.controls_for(tool_id))
	if tab == TAB_DETAILS:
		var descriptor: DetailDescriptor = ExteriorDetails.descriptor(tool_id)
		if descriptor != null:
			return _as_rows(descriptor.controls)
	return []


## Control defaults as StringName keys, because every lookup in this class uses a
## control id and the W3 catalogs publish a mix of String and StringName keys.
func _defaults_for(tool_id: StringName, tab: StringName) -> Dictionary:
	var raw := {}
	if tab == TAB_STRUCTURE:
		raw = MassingCatalog.defaults_for(tool_id)
	elif tab == TAB_ROOFS:
		raw = RoofProfileCatalog.default_handles(tool_id)
	elif tab == TAB_OPENINGS:
		raw = FacadeCatalog.default_size(tool_id)
	elif tab == TAB_FINISHES:
		raw = {"finish": String(tool_id), "paint_scope": "face"}
	elif tab == TAB_SITE:
		raw = SiteCatalog.defaults_for(tool_id)
	elif tab == TAB_DETAILS:
		var descriptor: DetailDescriptor = ExteriorDetails.descriptor(tool_id)
		if descriptor != null:
			raw = descriptor.default_params()
	var out := {}
	for key in raw.keys():
		out[StringName(str(key))] = raw[key]
	return out


## Some W3 descriptors name a choice with `value` + `options` and no `default`,
## and their catalog's defaults table names only the numeric fields: the Door's
## Trim, Frame and Glass are this shape. Seed only an option-bearing row, or
## `has_control()` is false and `set_control()` refuses a value the HUD shows.
## A numeric field stays owned by its defaults table: `default_params()` leaves
## Details' width, depth and elevation_offset out on purpose, as placement
## columns, and a seed here would let the HUD override the placement geometry.
func _seed_control_defaults() -> void:
	for raw in _control_rows:
		var control: Dictionary = raw
		var control_id := StringName(str(control.get("id", &"")))
		if String(control_id).is_empty() or _controls.has(control_id):
			continue
		if _option_list(control.get("options", null)).is_empty():
			continue
		if control.has("default"):
			_controls[control_id] = control["default"]
		elif control.has("value"):
			_controls[control_id] = control["value"]


## The W3 catalogs publish option lists as either a plain Array or a
## PackedStringArray. Read both as one flat list. An absent or unknown shape is
## empty, so a select with no choices refuses the value instead of guessing a
## number from it.
static func _option_list(raw: Variant) -> Array:
	if raw is Array:
		return raw as Array
	var out: Array = []
	if raw is PackedStringArray:
		for option in raw as PackedStringArray:
			out.append(option)
	return out


## Clamp one UI value into the descriptor's range. The W3 catalogs publish three
## shapes (`default`, `value`, and a bare number), so the kind is inferred when it
## is not declared: an option list is a select, a bool is a toggle, and the rest
## is a slider or a stepper.
func _clamp_control(control_id: StringName, value: Variant) -> Variant:
	for raw in _control_rows:
		var control: Dictionary = raw
		if StringName(str(control.get("id", ""))) != control_id:
			continue
		var kind := str(control.get("kind", ""))
		var raw_options: Variant = control.get("options", null)
		var options := _option_list(raw_options)
		if kind.is_empty():
			if raw_options is Array or raw_options is PackedStringArray:
				kind = "select"
			elif control.get("value") is bool or control.get("default") is bool:
				kind = "toggle"
			else:
				kind = "slider"
		if kind == "toggle":
			return bool(value)
		if kind == "select":
			for option in options:
				if str(option) == str(value):
					return option
			return null
		if not (value is int or value is float):
			return null
		var low := float(control.get("min", 0.0))
		var high := float(control.get("max", 1.0))
		var step := maxf(float(control.get("step", 0.01)), 0.0001)
		var number := clampf(float(value), low, high)
		if kind == "stepper":
			return snappedf(number, step)
		return number
	return null


static func _as_rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				out.append((raw as Dictionary).duplicate(true))
	return out


# --- state ------------------------------------------------------------------


func is_dragging() -> bool:
	return _mode != Mode.NONE


func get_preview() -> Dictionary:
	return _preview.duplicate(true)


func get_guides() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in _guides:
		out.append((row as Dictionary).duplicate(true))
	return out


## The reason the last refusal carried, empty when the last gesture applied.
func get_refusal() -> String:
	return _refusal


func invalidate() -> void:
	_plan_dirty = true


func _active_story_id() -> StringName:
	return _draft.get_active_story_id() if _draft != null else &""


func _story() -> Dictionary:
	if _draft == null:
		return {}
	return _draft.get_story(_active_story_id())


func _context_value() -> Dictionary:
	var base := {"thickness": ExteriorDraft.WALL_THICKNESS, "facade": &"brick", "lot": Rect2()}
	if not _context.is_valid():
		return base
	var value: Variant = _context.call()
	if value is Dictionary:
		for key in (value as Dictionary).keys():
			base[key] = (value as Dictionary)[key]
	return base


func _story_options() -> Dictionary:
	var context := _context_value()
	return {
		"base_y": _draft.get_story_elevation(_active_story_id()) if _draft != null else 0.0,
		"thickness": float(context.get("thickness", ExteriorDraft.WALL_THICKNESS)),
	}


func _locked_reason() -> String:
	if not _guard.is_valid():
		return ""
	var value: Variant = _guard.call()
	return str(value) if value is String else ""


# --- plan value -------------------------------------------------------------


## The massing plan for this draft: the draft owns story order, ids and heights;
## the stored `features.massing` value owns stack grouping, curves, pads and access.
func plan() -> Dictionary:
	if not _plan_dirty and not _plan.is_empty():
		return _plan
	_plan_dirty = false
	_plan = _read_plan()
	return _plan


func _read_plan() -> Dictionary:
	if _draft == null:
		return {}
	var stored := MassingPlan.from_feature(_draft.get_draft_features().get(&"massing", {}))
	var stacks := {}
	for raw in MassingPlan.stories_of(stored):
		var row: Dictionary = raw
		stacks[String(row.get("story_id", &""))] = StringName(str(row.get("stack_id", &"")))
	var story_rows: Array = []
	for raw in _draft.get_stories():
		var story: Dictionary = raw
		var story_id := StringName(str(story.get("story_id", &"")))
		var stack := StringName(str(stacks.get(story_id, story_id)))
		if String(stack).is_empty():
			stack = story_id
		story_rows.append({"story_id": story_id, "height": float(story.get("height", 0.0)), "stack_id": stack})
	var loaded := MassingPlan.from_stories(story_rows, {
		MassingPlan.BUCKET_CURVES: stored.get(MassingPlan.BUCKET_CURVES, []),
		MassingPlan.BUCKET_PLATFORMS: stored.get(MassingPlan.BUCKET_PLATFORMS, []),
		MassingPlan.BUCKET_ACCESS: stored.get(MassingPlan.BUCKET_ACCESS, []),
	})
	var plan_value: Dictionary = loaded["plan"]
	plan_value["title"] = _draft.get_title()
	return plan_value


## The shared runs of the active story, including the massing curves, so an
## opening or a detail can attach to a curved wall.
func _collect_runs() -> Array[Dictionary]:
	if _draft == null:
		return []
	var extra: Array = []
	var evaluated := MassingPlan.evaluate(plan())
	for raw in evaluated.get("extra_runs", []) as Array:
		if raw is Dictionary:
			extra.append((raw as Dictionary).duplicate(true))
	return FacadeRuns.collect(_story(), extra, _story_options())


func _nearest_run(point: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	for raw in _runs:
		var run: Dictionary = raw
		var length := float(run.get("length", 0.0))
		if length <= 0.0:
			continue
		var steps := clampi(int(ceil(length / 0.25)), 1, 64)
		for index in steps + 1:
			var offset := length * float(index) / float(steps)
			var probe := FacadeRuns.point_at(run, offset)
			var distance := point.distance_to(probe)
			if distance < best_distance:
				best_distance = distance
				best = {"run": run, "offset_m": offset, "distance": distance, "point": probe}
	if best.is_empty():
		return {}
	var run_row: Dictionary = best["run"]
	var reach := FACE_REACH + float(run_row.get("thickness", ExteriorDraft.WALL_THICKNESS)) * 0.5
	if best_distance > reach:
		return {}
	return best


# --- gesture ----------------------------------------------------------------


## Start one gesture. `pick` is the structure pick at the press point; a feature
## tool reads it only to keep the story context, never to move a block.
func begin(point: Vector2, pick: Dictionary = {}) -> bool:
	if _draft == null or _history == null or _mode != Mode.NONE:
		return false
	var refusal := _locked_reason()
	if not refusal.is_empty():
		_refuse(refusal)
		return false
	_press = point
	_current = point
	_story_id = _active_story_id()
	_face_pick = {}
	_preview = {}
	_guides = []
	_refusal = ""
	_runs = _collect_runs()
	_mode = _mode_for_tool()
	if _mode == Mode.NONE:
		_refuse("That tool has no placing gesture in the Studio yet.")
		return false
	# A click tool needs a face under the pointer: refuse before any mutation, so
	# an invalid anchor never reaches the draft.
	if _needs_face():
		_face_pick = _nearest_run(point)
		if _face_pick.is_empty():
			_mode = Mode.NONE
			_refuse("Point at a wall face on the active story.")
			return false
	if _mode == Mode.PLACE_ACCESS and _nearest_platform(point).is_empty():
		_mode = Mode.NONE
		_refuse("Point at a split-level pad edge.")
		return false
	_refresh_preview()
	preview_changed.emit(_preview)
	return true


func update(point: Vector2) -> bool:
	if _mode == Mode.NONE:
		return false
	_current = point
	_refresh_preview()
	preview_changed.emit(_preview)
	return true


## Close the gesture and perform exactly one write. False when the preview was
## invalid, the feature module refused it, or nothing changed; the draft then
## keeps its state and the refusal carries the reason.
func end(point: Variant = null) -> bool:
	if _mode == Mode.NONE:
		return false
	if point is Vector2:
		_current = point
		_refresh_preview()
	var mode := _mode
	# Close the gesture state first, so a write that reports a refusal cannot leave
	# a half-open stroke behind.
	_mode = Mode.NONE
	if not bool(_preview.get("valid", false)):
		var reason := str(_preview.get("reason", ""))
		_reset()
		_refuse(reason if not reason.is_empty() else "The draft is not valid yet.")
		return false
	var applied := _commit(mode)
	_reset()
	return applied


func cancel() -> bool:
	if _mode == Mode.NONE:
		return false
	_mode = Mode.NONE
	_refusal = ""
	_reset()
	preview_changed.emit({})
	return true


## A preview without a gesture: the pointer moved over a face or the story plane.
## Nothing is mutated, so a hover can run at pointer rate.
func hover(point: Vector2) -> Dictionary:
	if _draft == null or _tool == &"" or _mode != Mode.NONE:
		return _preview
	var mode := _mode_for_tool()
	if mode == Mode.NONE:
		return {}
	_story_id = _active_story_id()
	_runs = _collect_runs()
	if _needs_face_for(mode) or mode == Mode.PLACE_ACCESS:
		if _needs_face_for(mode):
			var hit := _nearest_run(point)
			if hit.is_empty():
				_preview = {}
				_guides = []
				return _preview
			_face_pick = hit
		_press = point
		_current = point
		return _preview_for_face(mode, point, true)
	_press = point
	_current = point
	return _preview_for_rect(mode, point, true)


func _mode_for_tool() -> int:
	var tab := tab_for_tool(_tool)
	match tab:
		TAB_STRUCTURE:
			if _tool == MassingCatalog.TOOL_ARC:
				return Mode.DRAW_ARC
			if _tool == MassingCatalog.TOOL_PLATFORM:
				return Mode.DRAW_PAD
			if _tool == MassingCatalog.TOOL_ACCESS:
				return Mode.PLACE_ACCESS
			return Mode.NONE
		TAB_ROOFS:
			return Mode.DRAW_ROOF
		TAB_OPENINGS:
			return Mode.PLACE_OPENING
		TAB_FINISHES:
			return Mode.PAINT_FACE
		TAB_DETAILS:
			return Mode.PLACE_DETAIL
		TAB_SITE:
			return Mode.PLACE_SITE
	return Mode.NONE


func _needs_face() -> bool:
	return _needs_face_for(_mode)


## Openings, paint and details anchor on a wall face. Access (stairs and ramps)
## anchors on a split-level pad edge instead, which begin() checks on its own, so a
## stair on a pad edge away from the building is not refused for want of a wall.
static func _needs_face_for(mode: int) -> bool:
	return mode == Mode.PLACE_OPENING or mode == Mode.PAINT_FACE \
		or mode == Mode.PLACE_DETAIL


func _reset() -> void:
	_preview = {}
	_guides = []
	_face_pick = {}
	_runs = []
	preview_changed.emit(_preview)


func _refuse(reason: String) -> void:
	_refusal = reason
	if not reason.is_empty():
		EventBus.toast.emit(1, reason)
	preview_changed.emit(_preview)


func _refresh_preview() -> void:
	_refusal = ""
	match _mode:
		Mode.DRAW_PAD, Mode.DRAW_ROOF, Mode.PLACE_SITE:
			_preview_for_rect(_mode, _current, false)
		Mode.DRAW_ARC:
			_preview_for_arc()
		Mode.PLACE_OPENING, Mode.PAINT_FACE, Mode.PLACE_DETAIL, Mode.PLACE_ACCESS:
			_preview_for_face(_mode, _current, false)


# --- previews ---------------------------------------------------------------


func _preview_for_rect(mode: int, point: Vector2, hover: bool) -> Dictionary:
	var rect := Rect2(_press, point - _press).abs()
	var valid := rect.size.x >= MIN_RECT and rect.size.y >= MIN_RECT
	var reason := "" if valid else "Drag at least %.1f m in each direction." % MIN_RECT
	var kind := &"pad"
	var color := &"#7f8c9a"
	match mode:
		Mode.DRAW_ROOF:
			kind = &"roof"
			color = &"#8a5a44"
		Mode.PLACE_SITE:
			kind = &"site"
			color = &"#5c6b7a"
	if hover:
		# A hover has no drag yet: a small footprint under the pointer reads as the
		# default size and never as an invalid 0 x 0 rect.
		rect = Rect2(point - Vector2(2.0, 2.0), Vector2(4.0, 4.0))
		valid = true
		reason = ""
	_guides = _axis_guides(point)
	_preview = {
		"kind": kind,
		"mode": &"create",
		"story_id": _story_id,
		"rect": rect,
		"valid": valid,
		"reason": reason,
		"tool_id": _tool,
		"hover": hover,
		"color": color,
	}
	return _preview


func _preview_for_arc() -> void:
	var end_point := _current
	var length := _press.distance_to(end_point)
	var valid := length >= MIN_RECT
	_guides = [{"axis": &"run", "from": _press, "to": end_point}]
	_preview = {
		"kind": &"curve",
		"mode": &"create",
		"story_id": _story_id,
		"a": _press,
		"b": end_point,
		"length": length,
		"valid": valid,
		"reason": "" if valid else "Drag a chord of at least %.1f m." % MIN_RECT,
		"tool_id": _tool,
	}
	preview_changed.emit(_preview)


func _preview_for_face(mode: int, point: Vector2, hover: bool) -> Dictionary:
	var run: Dictionary = _face_pick.get("run", {})
	if run.is_empty() and mode != Mode.PLACE_ACCESS:
		_preview = {}
		_guides = []
		return _preview
	var offset := float(_face_pick.get("offset_m", 0.0))
	_guides = []
	if not run.is_empty():
		var start := FacadeRuns.point_at(run, 0.0)
		var finish := FacadeRuns.point_at(run, float(run.get("length", 0.0)))
		_guides = [{"axis": &"run", "from": start, "to": finish}]
	var result := {}
	match mode:
		Mode.PLACE_OPENING:
			result = _opening_preview(run, offset)
		Mode.PAINT_FACE:
			result = _paint_preview(run, offset)
		Mode.PLACE_DETAIL:
			result = _detail_preview(run, point)
		Mode.PLACE_ACCESS:
			result = _access_preview(point)
	var preview: Dictionary = result.get("preview", {})
	preview["tool_id"] = _tool
	preview["hover"] = hover
	_preview = preview
	return _preview


func _opening_preview(run: Dictionary, offset: float) -> Dictionary:
	var request := _opening_request(run, offset)
	var result := FacadeModule.preview_opening(_story(), request, _extra_runs())
	var width := float(request.get("width", DEFAULT_OPENING_WIDTH))
	var a := FacadeRuns.point_at(run, maxf(offset - width * 0.5, 0.0))
	var b := FacadeRuns.point_at(run, minf(offset + width * 0.5, float(run.get("length", 0.0))))
	var valid := bool(result.get("valid", false))
	return {
		"preview": {
			"kind": &"opening",
			"mode": &"create",
			"story_id": _story_id,
			"a": a,
			"b": b,
			"valid": valid,
			"reason": str(result.get("reason", "")) if not valid else "",
			"row": result.get("row", {}),
		},
	}


func _paint_preview(run: Dictionary, offset: float) -> Dictionary:
	var request := _paint_request(run, offset)
	var result := FacadeModule.preview_paint(_story(), request, _extra_runs())
	var valid := bool(result.get("ok", false))
	return {
		"preview": {
			"kind": &"paint",
			"mode": &"create",
			"story_id": _story_id,
			"a": FacadeRuns.point_at(run, 0.0),
			"b": FacadeRuns.point_at(run, float(run.get("length", 0.0))),
			"valid": valid,
			"reason": str(result.get("reason", "")) if not valid else "",
		},
	}


func _detail_preview(run: Dictionary, point: Vector2) -> Dictionary:
	var context := ExteriorDetails.context_from_stories(_draft.get_stories(), 0.0)
	var placement := _make_detail(run, point)
	if placement == null:
		return {"preview": {"kind": &"detail", "mode": &"create", "valid": false,
			"reason": "That detail needs a wall or slab anchor."}}
	var evaluated := ExteriorDetails.evaluate(placement, context)
	var valid := bool(evaluated.get("ok", false)) and not bool(evaluated.get("blocking", false))
	var centre := _centre_of(run, point)
	var width := maxf(float(placement.width), 0.5)
	var depth := maxf(float(placement.depth), 0.5)
	return {
		"preview": {
			"kind": &"detail",
			"mode": &"create",
			"story_id": _story_id,
			"rect": Rect2(centre - Vector2(depth * 0.5, width * 0.5), Vector2(depth, width)),
			"valid": valid,
			"reason": "" if valid else _first_issue(evaluated.get("issues", [])),
		},
		"placement": placement,
	}


func _access_preview(point: Vector2) -> Dictionary:
	var target := _nearest_platform(point)
	if target.is_empty():
		return {"preview": {"kind": &"access", "mode": &"create", "valid": false,
			"reason": "Point at a split-level pad edge."}}
	var result := MassingPlan.add_access(
		plan(),
		StringName(str(target["platform_id"])),
		StringName(str(_controls.get(&"kind", MassingAccess.KIND_STAIR))),
		int(target["side"]),
		float(target["t"]),
		{
			"width": float(_controls.get(&"width", MassingAccess.DEFAULT_WIDTH)),
			"max_riser": float(_controls.get(&"max_riser", MassingAccess.DEFAULT_MAX_RISER)),
			"tread": float(_controls.get(&"tread", MassingAccess.DEFAULT_TREAD)),
		}
	)
	var ok := bool(result.get("ok", false))
	return {
		"preview": {
			"kind": &"access",
			"mode": &"create",
			"story_id": _story_id,
			"a": point,
			"b": point,
			"valid": ok,
			"reason": "" if ok else _first_issue(result.get("issues", [])),
		},
	}


func _axis_guides(point: Vector2) -> Array[Dictionary]:
	return [
		{"axis": &"horizontal", "from": point - Vector2(20.0, 0.0), "to": point + Vector2(20.0, 0.0)},
		{"axis": &"vertical", "from": point - Vector2(0.0, 20.0), "to": point + Vector2(0.0, 20.0)},
	]


# --- requests ---------------------------------------------------------------


func _extra_runs() -> Array:
	var out: Array = []
	if _draft == null:
		return out
	var evaluated := MassingPlan.evaluate(plan())
	for raw in evaluated.get("extra_runs", []) as Array:
		if raw is Dictionary:
			out.append((raw as Dictionary).duplicate(true))
	return out


func _opening_request(run: Dictionary, offset: float) -> Dictionary:
	var anchor := FacadeRuns.anchor_from_run(run, offset, DEFAULT_FACE)
	var width := float(_controls.get(&"width", DEFAULT_OPENING_WIDTH))
	if _mode == Mode.PLACE_OPENING and not _press.is_equal_approx(_current):
		width = _press.distance_to(_current)
	width = clampf(width, MIN_OPENING_WIDTH, MAX_OPENING_WIDTH)
	return {
		"kind": _tool,
		"anchor": anchor,
		"width": width,
		"height": float(_controls.get(&"height", DEFAULT_OPENING_HEIGHT)),
		"sill": float(_controls.get(&"sill", 0.0)),
		"depth": float(_controls.get(&"depth", 0.09)),
		"options": _story_options(),
	}


## Tests set this to stand in for the keyboard; production reads the real key.
var shift_override := -1


func shift_held() -> bool:
	if shift_override >= 0:
		return shift_override == 1
	return Input.is_key_pressed(KEY_SHIFT)


func _paint_request(run: Dictionary, offset: float) -> Dictionary:
	var anchor := FacadeRuns.anchor_from_run(run, offset, DEFAULT_FACE)
	# The chosen swatch and the scope chip are the stamp: both the preview and
	# the stored row take these values, not the tool id and a hard-coded face.
	var finish_id := StringName(str(_controls.get(&"finish", _tool)))
	var scope := StringName(str(_controls.get(
		&"paint_scope", _controls.get(&"scope", FacadeFinishes.SCOPE_FACE)
	)))
	# A click paints the one face under the pointer; Shift paints every touching
	# wall on this floor (user decision 2026-12-10).
	if shift_held():
		scope = FacadeFinishes.SCOPE_PERIMETER
	return {
		"slot": StringName(str(_controls.get(&"slot", PB_SLOT))),
		"finish_id": finish_id,
		"scope": scope,
		"anchor": anchor,
		"face": DEFAULT_FACE,
		"options": _story_options(),
	}


func _make_detail(run: Dictionary, point: Vector2) -> DetailPlacement:
	var anchor_kind := DETAIL_ANCHOR_SLAB
	var source_id := &""
	var anchor_point := point
	if not run.is_empty():
		anchor_kind = DETAIL_ANCHOR_WALL
		source_id = StringName(str(run.get("source_id", &"")))
		anchor_point = FacadeRuns.point_at(run, float(run.get("length", 0.0)) * 0.5)
	var descriptor := ExteriorDetails.descriptor(_tool)
	var spans := descriptor != null and descriptor.family == DetailsCatalog.FAMILY_SPAN
	# A span (skybridge) runs between two faces: its near anchor is where the drag
	# started, not the middle of that wall, so the deck lines up with the far end.
	if spans and not run.is_empty() and _face_pick.has("point"):
		anchor_point = _face_pick["point"]
	var placement := ExteriorDetails.make_placement(_tool, _story_id, anchor_kind, anchor_point, source_id)
	if placement == null:
		return null
	placement.width = clampf(float(_controls.get(&"width", placement.width)), 0.5, 20.0)
	# Each descriptor owns its depth range (a skybridge deck is 0.2–0.4 m thick); a
	# blanket 0.5 m floor made every skybridge refuse itself.
	var depth := float(_controls.get(&"depth", placement.depth))
	placement.depth = descriptor.clamp_depth(depth) if descriptor != null else clampf(depth, 0.5, 8.0)
	placement.elevation_offset = float(_controls.get(&"elevation_offset", placement.elevation_offset))
	if spans:
		placement.span = _span_anchor(run, point)
	return placement


## The far end of a span detail: the wall face under the release point, on the
## active story, when it is another face than the one the drag started on. Empty
## when there is none; the solver then names the missing anchor.
func _span_anchor(near_run: Dictionary, point: Vector2) -> Dictionary:
	var far := _nearest_run(point)
	if far.is_empty():
		return {}
	var far_run: Dictionary = far["run"]
	var far_point: Vector2 = far["point"]
	if not near_run.is_empty() and _face_pick.has("point") \
			and far_point.distance_to(_face_pick["point"]) <= FACE_REACH:
		return {}
	var length := float(far_run.get("length", 0.0))
	return {
		"kind": DETAIL_ANCHOR_WALL,
		"story_id": _story_id,
		"point": far_point,
		"source_id": StringName(str(far_run.get("source_id", &""))),
		"t": clampf(float(far["offset_m"]) / length, 0.0, 1.0) if length > 0.0 else 0.5,
		"face": 1,
	}


func _centre_of(run: Dictionary, point: Vector2) -> Vector2:
	if run.is_empty():
		return point
	return FacadeRuns.point_at(run, float(run.get("length", 0.0)) * 0.5)


# --- commit -----------------------------------------------------------------


func _commit(mode: int) -> bool:
	match mode:
		Mode.DRAW_PAD:
			return _commit_pad()
		Mode.DRAW_ARC:
			return _commit_arc()
		Mode.PLACE_ACCESS:
			return _commit_access()
		Mode.DRAW_ROOF:
			return _commit_roof()
		Mode.PLACE_OPENING:
			return _commit_opening()
		Mode.PAINT_FACE:
			return _commit_paint()
		Mode.PLACE_DETAIL:
			return _commit_detail()
		Mode.PLACE_SITE:
			return _commit_site()
	return false


func _commit_pad() -> bool:
	var rect := Rect2(_press, _current - _press).abs()
	var offset := float(_controls.get(&"offset", 0.4))
	var envelope := MassingPlan.add_platform(plan(), _story_id, rect, offset, {
		"skirt": bool(_controls.get(&"skirt", true)),
		"skirt_thickness": float(_controls.get(&"skirt_thickness", MassingLevels.SKIRT_THICKNESS)),
	})
	return _apply_massing(envelope, &"add_platform")


func _commit_arc() -> bool:
	# The curved wall is as tall as the story it stands on (a 4.5 m lobby gets a
	# 4.5 m curve), unless a control asks otherwise.
	var story_height := float(_draft.get_story(_story_id).get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT))
	var row := MassingCurve.make(_story_id, _press, _current, float(_controls.get(&"bulge", 0.2)), {
		"height": float(_controls.get(&"height", story_height)),
		"thickness": float(_controls.get(&"thickness", ExteriorDraft.WALL_THICKNESS)),
		"segments": int(_controls.get(&"segments", MassingCurve.DEFAULT_SEGMENTS)),
	})
	if row.is_empty():
		_refuse("That arc is not a finite curve.")
		return false
	return _apply_massing(MassingPlan.add_curve(plan(), row), &"add_curve")


func _commit_access() -> bool:
	var target := _nearest_platform(_current)
	if target.is_empty():
		_refuse("Point at a split-level pad edge.")
		return false
	var envelope := MassingPlan.add_access(
		plan(),
		StringName(str(target["platform_id"])),
		StringName(str(_controls.get(&"kind", MassingAccess.KIND_STAIR))),
		int(target["side"]),
		float(target["t"]),
		{
			"width": float(_controls.get(&"width", MassingAccess.DEFAULT_WIDTH)),
			"max_riser": float(_controls.get(&"max_riser", MassingAccess.DEFAULT_MAX_RISER)),
			"tread": float(_controls.get(&"tread", MassingAccess.DEFAULT_TREAD)),
		}
	)
	return _apply_massing(envelope, &"add_access")


func _commit_roof() -> bool:
	var rect := Rect2(_press, _current - _press).abs()
	var planned := _roof_plan(rect, _tool)
	_roof_issues = _issue_rows(planned.get("issues", []))
	if not bool(planned.get("ok", false)):
		_refuse(_first_issue(_roof_issues))
		return false
	var piece := _roof_row(rect, _tool)
	if piece.is_empty():
		_refuse("That roof footprint is too small.")
		return false
	var rows := _story_bucket(_story(), &"roofs")
	rows.append(piece)
	return _write(_candidate_with_story_bucket(&"roofs", rows), &"add_roof")


func _commit_opening() -> bool:
	var run: Dictionary = _face_pick.get("run", {})
	if run.is_empty():
		_refuse("Point at a wall face on the active story.")
		return false
	var request := _opening_request(run, float(_face_pick.get("offset_m", 0.0)))
	var result := FacadeModule.add_opening(_story(), request, _extra_runs())
	if not bool(result.get("ok", false)):
		_refuse(_first_issue(result.get("issues", []), str(result.get("reason", ""))))
		return false
	var rows: Array[Dictionary] = []
	for raw in result.get("rows", []) as Array:
		if raw is Dictionary:
			rows.append((raw as Dictionary).duplicate(true))
	return _write(_candidate_with_story_bucket(&"openings", rows), &"add_opening")


func _commit_paint() -> bool:
	var run: Dictionary = _face_pick.get("run", {})
	if run.is_empty():
		_refuse("Point at a wall face on the active story.")
		return false
	var request := _paint_request(run, float(_face_pick.get("offset_m", 0.0)))
	var result := FacadeModule.paint(_story(), request, _extra_runs())
	if not bool(result.get("ok", false)):
		_refuse(_first_issue(result.get("issues", []), str(result.get("reason", ""))))
		return false
	var rows: Array[Dictionary] = []
	for raw in result.get("rows", []) as Array:
		if raw is Dictionary:
			rows.append((raw as Dictionary).duplicate(true))
	return _write(_candidate_with_story_bucket(&"finishes", rows), &"paint_face")


func _commit_detail() -> bool:
	var run: Dictionary = _face_pick.get("run", {})
	var placement := _make_detail(run, _current)
	if placement == null:
		_refuse("That detail needs a wall or slab anchor.")
		return false
	var context := ExteriorDetails.context_from_stories(_draft.get_stories(), 0.0)
	var evaluated := ExteriorDetails.evaluate(placement, context)
	if not bool(evaluated.get("ok", false)) or bool(evaluated.get("blocking", false)):
		_refuse(_first_issue(evaluated.get("issues", [])))
		return false
	var rows := _story_bucket(_story(), &"details")
	rows.append(placement.to_dict())
	var packed: Array[Dictionary] = []
	for raw in ExteriorDetails.encode_bucket(rows):
		packed.append((raw as Dictionary).duplicate(true))
	return _write(_candidate_with_story_bucket(&"details", packed), &"add_detail")


func _commit_site() -> bool:
	var rect := Rect2(_press, _current - _press).abs()
	if rect.size.x < MIN_RECT or rect.size.y < MIN_RECT:
		_refuse("Drag a site footprint of at least %.1f m." % MIN_RECT)
		return false
	var centre := rect.get_center()
	var item_controls := {}
	for key in _controls.keys():
		item_controls[str(key)] = _controls[key]
	var item := SiteCatalog.make_item(_tool, centre, 0.0, {
		"points": _rect_points(rect),
		"controls": item_controls,
	})
	if item.is_empty():
		_refuse("That site item is not in the catalog.")
		return false
	var base := SitePlan.from_feature(_draft.get_draft_features().get(&"site", []))
	var candidate := SitePlan.with_item(base, item)
	var preview := SitePlan.preview(candidate, _site_context())
	_site_issues = _issue_rows(preview.get("issues", []))
	if bool(preview.get("blocking", false)):
		_refuse(_first_issue(_site_issues))
		return false
	return _write(_candidate_with_draft_bucket(&"site", SitePlan.to_feature(candidate)), &"add_site_item")


## The massing edits all share one path: the plan envelope carries the draft
## intents (story height, insert) and the plan value the draft cannot store, and
## both land inside the same gesture, so one edit is one undo entry.
func _apply_massing(envelope: Dictionary, label: StringName) -> bool:
	if not bool(envelope.get("ok", false)):
		_refuse(_first_issue(envelope.get("issues", [])))
		return false
	if (envelope.get("changes", []) as Array).is_empty():
		_refuse("That edit did not change the plan.")
		return false
	var nested := _history.is_gesture_open()
	if not nested and not _history.begin_gesture(label):
		_refuse("Another edit is already open.")
		return false
	for raw in envelope.get("intents", []) as Array:
		var intent: Dictionary = raw
		var action := StringName(str(intent.get("action", &"")))
		var payload: Dictionary = intent.get("payload", {})
		if not _draft.apply_intent(action, payload):
			if not nested:
				_history.cancel_gesture()
			_refuse("That story edit was refused.")
			return false
	if not _store_plan(envelope.get("plan", {})):
		if not nested:
			_history.cancel_gesture()
		_refuse("The plan could not be stored.")
		return false
	if nested:
		# A slider's own gesture owns the entry.
		return true
	if not _history.end_gesture():
		_refuse("That edit changed nothing.")
		return false
	return true


## Duplicate Story's second half. The draft copies a story's blocks, runs and
## feature rows, but curved walls live in the massing plan, so a copy that carried
## glazing on a curve pointed at a wall its story did not have and the design could
## not save. This copies every curve of `source_story` onto `target_story` with a
## fresh id and points the copied rows that anchor on it at the new curve. Runs
## inside the caller's open gesture, so the whole duplicate is one undo entry.
func copy_story_curves(source_story: StringName, target_story: StringName) -> bool:
	if _draft == null or not _draft.has_story(source_story) or not _draft.has_story(target_story):
		return false
	_plan_dirty = true
	var working := plan()
	var remap := {}
	for raw in (working.get(MassingPlan.BUCKET_CURVES, []) as Array).duplicate(true):
		var curve: Dictionary = raw
		if StringName(str(curve.get("story_id", &""))) != source_story:
			continue
		var row := MassingCurve.make(target_story, curve.get("a", Vector2.ZERO), curve.get("b", Vector2.ZERO),
			float(curve.get("bulge", MassingCurve.DEFAULT_BULGE)), {
				"height": float(curve.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
				"thickness": float(curve.get("thickness", ExteriorDraft.WALL_THICKNESS)),
				"segments": int(curve.get("segments", MassingCurve.DEFAULT_SEGMENTS)),
			})
		if row.is_empty():
			continue
		var envelope := MassingPlan.add_curve(working, row)
		if not bool(envelope.get("ok", false)):
			continue
		working = envelope.get("plan", working)
		remap[String(curve.get("curve_id", ""))] = String(row.get("curve_id", ""))
	if remap.is_empty():
		return true
	var candidate := _candidate()
	candidate.features[String(&"massing")] = MassingPlan.to_feature(working)
	for story_value in candidate.stories:
		var story: Dictionary = story_value
		if StringName(str(story.get("story_id", &""))) == target_story:
			story["features"] = _remap_sources(story.get("features", {}), remap)
	var stored := _draft.restore(candidate)
	_plan_dirty = true
	return stored


## A deep copy of `value` with every anchor source that names a key of `remap`
## pointed at its value.
static func _remap_sources(value: Variant, remap: Dictionary) -> Variant:
	if value is Dictionary:
		var out := {}
		for key in (value as Dictionary).keys():
			var item: Variant = (value as Dictionary)[key]
			var name := String(key)
			if (name == "source" or name == "source_id" or name == "anchor_source_id") \
					and (item is String or item is StringName) and remap.has(String(item)):
				out[key] = StringName(remap[String(item)]) if item is StringName else remap[String(item)]
			else:
				out[key] = _remap_sources(item, remap)
		return out
	if value is Array:
		var rows: Array = []
		for item in value as Array:
			rows.append(_remap_sources(item, remap))
		return rows
	return value


func _store_plan(plan_value: Dictionary) -> bool:
	if plan_value.is_empty():
		return false
	var candidate := _candidate()
	candidate.features[String(&"massing")] = MassingPlan.to_feature(plan_value)
	var stored := _draft.restore(candidate)
	if stored:
		_plan_dirty = true
	return stored


## A mutable copy of the draft value with no fingerprint yet. `Snapshot.copy()`
## seals a hash of the value it copies, so a candidate built with copy() would
## compare equal to the draft forever; this one hashes when the history asks.
func _candidate() -> ExteriorDraft.Snapshot:
	var source := _draft.capture()
	var candidate := ExteriorDraft.Snapshot.new()
	candidate.title = source.title
	candidate.stories = candidate.copy_rows(source.stories)
	candidate.features = source.features.duplicate(true)
	return candidate


func _write(candidate: ExteriorDraft.Snapshot, label: StringName) -> bool:
	if candidate == null:
		_refuse("The edit could not be prepared.")
		return false
	var before := _draft.capture()
	if before.matches(candidate):
		_refuse("That edit changed nothing.")
		return false
	if not _history.begin_gesture(label):
		_refuse("Another edit is already open.")
		return false
	if not _draft.restore(candidate):
		_history.cancel_gesture()
		_refuse("The draft refused the edit.")
		return false
	if not _history.end_gesture():
		_refuse("That edit changed nothing.")
		return false
	_plan_dirty = true
	return true


# --- candidate snapshots -----------------------------------------------------


## A copy of the draft with one story's feature bucket replaced. The bucket is
## the only thing that changes, so undo restores exactly the other buckets too.
func _candidate_with_story_bucket(
	bucket: StringName, rows: Array[Dictionary], story_id: StringName = &""
) -> ExteriorDraft.Snapshot:
	var target := story_id if not String(story_id).is_empty() else _active_story_id()
	var candidate := _candidate()
	for raw in candidate.stories:
		var story: Dictionary = raw
		if StringName(str(story.get("story_id", &""))) != target:
			continue
		var features: Dictionary = {}
		if story.get("features") is Dictionary:
			features = (story["features"] as Dictionary).duplicate(true)
		features[String(bucket)] = rows.duplicate(true)
		story["features"] = features
	return candidate


func _candidate_with_draft_bucket(bucket: StringName, value: Variant) -> ExteriorDraft.Snapshot:
	var candidate := _candidate()
	candidate.features[String(bucket)] = value
	return candidate


## The stored rows of one story bucket, as copies. `ExteriorDraft` normalises a
## missing bucket to an empty Array on restore, so an absent key reads as [].
func _story_bucket(story: Dictionary, bucket: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var features: Variant = story.get("features", {})
	if not (features is Dictionary):
		return out
	var raw: Variant = (features as Dictionary).get(String(bucket), [])
	if not (raw is Array):
		return out
	for item in raw as Array:
		if item is Dictionary:
			out.append((item as Dictionary).duplicate(true))
	return out


# --- roofs ------------------------------------------------------------------


func _roof_plan(rect: Rect2, profile: StringName) -> Dictionary:
	if rect.size.x < MIN_RECT or rect.size.y < MIN_RECT:
		return {"ok": false, "issues": [_issue(&"roof_outline_too_small",
			"A roof footprint needs at least %.1f m in each direction." % MIN_RECT)]}
	return RoofPiecePlanner.plan({
		"profile": profile,
		"outline": _rect_points(rect),
		"base_y": _roof_base_y(),
		"handles": _roof_handles(profile),
		"slots": {},
	})


func _roof_row(rect: Rect2, profile: StringName) -> Dictionary:
	var planned := _roof_plan(rect, profile)
	if not bool(planned.get("ok", false)):
		return {}
	var pieces: Array = planned.get("pieces", [])
	var roof_id := Ids.next(&"roof")
	if not pieces.is_empty():
		var piece: Dictionary = pieces[0]
		var piece_id := StringName(str(piece.get("piece_id", &"")))
		if not String(piece_id).is_empty():
			roof_id = piece_id
	return {
		"roof_id": roof_id,
		"profile": profile,
		"outline": _rect_points(rect),
		"handles": _roof_handles(profile),
		"slots": {},
	}


func _roof_base_y() -> float:
	if _draft == null:
		return 0.0
	var story := _story()
	return _draft.get_story_elevation(_story_id) + float(story.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT))


func _roof_handles(profile: StringName) -> Dictionary:
	var out := RoofProfileCatalog.default_handles(profile)
	for key in out.keys():
		var control := StringName(str(key))
		if _controls.has(control):
			out[key] = _controls[control]
	# The catalog names the pitch control `pitch`; the authored handle is
	# `pitch_deg`. Accept either without renaming a frozen key.
	if _controls.has(&"pitch"):
		out["pitch_deg"] = _controls[&"pitch"]
	if _controls.has(&"parapet"):
		out["parapet_height"] = _controls[&"parapet"]
	return out


# --- site -------------------------------------------------------------------


func _site_context() -> Dictionary:
	var context := _context_value()
	return {
		"lot": context.get("lot", Rect2()),
		"shell": _shell_loop(),
	}


func _shell_loop() -> PackedVector2Array:
	if _draft == null:
		return PackedVector2Array()
	var compiled := ExteriorShapeKernel.compile(ExteriorAssembly.story_sources(_story()))
	var loops: Variant = compiled.get("exterior_loops", [])
	if loops is Array and not (loops as Array).is_empty():
		var first: Variant = (loops as Array)[0]
		if first is PackedVector2Array:
			return first
	return PackedVector2Array()


# --- platforms --------------------------------------------------------------


## The nearest split-level pad edge under `point`, as {platform_id, side, t}.
func _nearest_platform(point: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	var pads: Array = (plan().get(MassingPlan.BUCKET_PLATFORMS, []) as Array)
	for raw in pads:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(str(row.get("story_id", &""))) != _story_id:
			continue
		var rect: Variant = row.get("rect", null)
		if not (rect is Rect2):
			continue
		var value: Rect2 = rect
		var edges := [
			[MassingGeom.SIDE_SOUTH, value.position, Vector2(value.end.x, value.position.y)],
			[MassingGeom.SIDE_EAST, Vector2(value.end.x, value.position.y), value.end],
			[MassingGeom.SIDE_NORTH, value.end, Vector2(value.position.x, value.end.y)],
			[MassingGeom.SIDE_WEST, Vector2(value.position.x, value.end.y), value.position],
		]
		for edge in edges:
			var a: Vector2 = edge[1]
			var b: Vector2 = edge[2]
			var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
			var distance := point.distance_to(closest)
			if distance >= best_distance:
				continue
			var length := maxf(a.distance_to(b), 0.0001)
			best_distance = distance
			best = {
				"platform_id": StringName(str(row.get("platform_id", &""))),
				"side": int(edge[0]),
				"t": clampf(a.distance_to(closest) / length, 0.05, 0.95),
				"distance": distance,
			}
	if best.is_empty() or best_distance > FACE_REACH:
		return {}
	return best


# --- operations -------------------------------------------------------------


## One named, non-gesture edit. Every operation writes exactly one undo entry.
func apply_operation(op: StringName, payload: Dictionary = {}) -> bool:
	if _draft == null or _history == null:
		return false
	var refusal := _locked_reason()
	if not refusal.is_empty():
		_refuse(refusal)
		return false
	_refusal = ""
	match op:
		OP_LINK_STACK:
			return _op_link_stack(payload)
		OP_DETACH_STORY:
			return _op_detach(payload)
		OP_SET_STORY_HEIGHT:
			return _op_story_height(payload)
		OP_SET_LEVEL_OFFSET:
			return _op_level_offset(payload)
		OP_REMOVE_PLATFORM:
			return _op_remove_platform(payload)
		OP_RECOVER_ANCHORS:
			return _op_recover_anchors(payload)
		OP_SET_ROOF_PROFILE:
			return _op_roof_profile(payload)
		OP_REMOVE_ROOF:
			return _op_remove_roof(payload)
		OP_REMOVE_SITE:
			return _op_remove_site(payload)
		OP_REMOVE_OPENING:
			return _op_remove_opening(payload)
	_refuse("That feature action is not known.")
	return false


func _op_link_stack(payload: Dictionary) -> bool:
	var story_id := StringName(str(payload.get("story_id", _active_story_id())))
	var count := maxi(int(payload.get("count", 2)), 2)
	var envelope := MassingPlan.link_range(plan(), story_id, count, bool(payload.get("include_below", false)))
	return _apply_massing(envelope, &"link_stack")


func _op_detach(payload: Dictionary) -> bool:
	var story_id := StringName(str(payload.get("story_id", _active_story_id())))
	var envelope := MassingPlan.detach_story(plan(), story_id, StringName(str(payload.get("stack_id", &""))))
	return _apply_massing(envelope, &"detach_story")


func _op_story_height(payload: Dictionary) -> bool:
	var story_id := StringName(str(payload.get("story_id", _active_story_id())))
	var story := _draft.get_story(story_id)
	var height := float(payload.get("height", story.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)))
	var propagate := bool(payload.get("propagate", true))
	return _apply_massing(MassingPlan.set_story_height(plan(), story_id, height, propagate), &"set_story_height")


func _op_level_offset(payload: Dictionary) -> bool:
	var platform_id := StringName(str(payload.get("platform_id", &"")))
	if String(platform_id).is_empty():
		_refuse("Select a split-level pad first.")
		return false
	var offset := float(payload.get("offset", LEVEL_STEP))
	return _apply_massing(MassingPlan.edit_platform(plan(), platform_id, {"offset_m": offset}), &"set_level_offset")


func _op_remove_platform(payload: Dictionary) -> bool:
	var platform_id := StringName(str(payload.get("platform_id", &"")))
	if String(platform_id).is_empty():
		_refuse("Select a split-level pad first.")
		return false
	return _apply_massing(MassingPlan.remove_platform(plan(), platform_id), &"remove_platform")


## Rebind every opening whose wall changed, and keep a row that cannot fit with
## its reason. One gesture, so a recovery pass is one undo entry.
func _op_recover_anchors(payload: Dictionary = {}) -> bool:
	# The selection names its story. A recovery must use that story for both the
	# read and the write, never the story of the last pointer event.
	var target := StringName(str(payload.get("story_id", _active_story_id())))
	var story := _draft.get_story(target) if _draft != null else {}
	if story.is_empty():
		_refuse("Open a story first.")
		return false
	var result := FacadeModule.reattach_openings(story, _extra_runs())
	if not bool(result.get("changed", false)):
		_refuse("Nothing to recover: every opening still fits its wall.")
		return false
	var rows: Array[Dictionary] = []
	for raw in result.get("rows", []) as Array:
		if raw is Dictionary:
			rows.append((raw as Dictionary).duplicate(true))
	return _write(_candidate_with_story_bucket(&"openings", rows, target), &"recover_anchors")


func _op_roof_profile(payload: Dictionary) -> bool:
	var profile := StringName(str(payload.get("profile", &"")))
	if not RoofProfileCatalog.is_valid_id(profile):
		_refuse("That roof profile is not in the catalog.")
		return false
	var rows := _story_bucket(_story(), &"roofs")
	if rows.is_empty():
		_refuse("Place a roof piece first.")
		return false
	var index := clampi(int(payload.get("index", rows.size() - 1)), 0, rows.size() - 1)
	var row: Dictionary = rows[index]
	var outline := _outline_of(row.get("outline", PackedVector2Array()))
	if outline.size() < 3:
		_refuse("That roof piece has no outline to re-profile.")
		return false
	var planned := _roof_plan(_bounds_of(outline), profile)
	_roof_issues = _issue_rows(planned.get("issues", []))
	if not bool(planned.get("ok", false)):
		_refuse(_first_issue(_roof_issues))
		return false
	row["profile"] = profile
	row["handles"] = _roof_handles(profile)
	rows[index] = row
	return _write(_candidate_with_story_bucket(&"roofs", rows), &"set_roof_profile")


func _op_remove_roof(payload: Dictionary) -> bool:
	var rows := _story_bucket(_story(), &"roofs")
	if rows.is_empty():
		_refuse("There is no roof piece to remove.")
		return false
	var index := clampi(int(payload.get("index", rows.size() - 1)), 0, rows.size() - 1)
	rows.remove_at(index)
	return _write(_candidate_with_story_bucket(&"roofs", rows), &"remove_roof")


## Remove one opening by id. This is the second half of the blocked-anchor
## outcome: a split wall may not accept a reattach, so the player can remove the
## opening instead. One gesture, so one undo entry.
func remove_opening(opening_id: StringName, story_id: StringName = &"") -> bool:
	if String(opening_id).is_empty():
		_refuse("Select an opening to remove.")
		return false
	# The removal is scoped by the selection's story. Falling back to the active
	# story would read one story and write another when the cached gesture story
	# is empty or stale, which can silently change the wrong story.
	var target := story_id if not String(story_id).is_empty() else _active_story_id()
	var story := _draft.get_story(target) if _draft != null else {}
	if story.is_empty():
		_refuse("Open a story first.")
		return false
	var rows := _story_bucket(story, &"openings")
	var next: Array[Dictionary] = []
	var found := false
	for row in rows:
		if StringName(str(row.get("opening_id", &""))) == opening_id:
			found = true
			continue
		next.append(row)
	if not found:
		_refuse("That opening is no longer on this story.")
		return false
	return _write(_candidate_with_story_bucket(&"openings", next, target), &"remove_opening")


func _op_remove_opening(payload: Dictionary) -> bool:
	return remove_opening(
		StringName(str(payload.get("opening_id", &""))),
		StringName(str(payload.get("story_id", &"")))
	)


func _op_remove_site(payload: Dictionary) -> bool:
	var item_id := StringName(str(payload.get("item_id", &"")))
	if String(item_id).is_empty():
		_refuse("Select a site item first.")
		return false
	var base := SitePlan.from_feature(_draft.get_draft_features().get(&"site", []))
	var next := SitePlan.without_item(base, item_id)
	if SitePlan.fingerprint(next) == SitePlan.fingerprint(base):
		_refuse("That site item is not on the lot.")
		return false
	return _write(_candidate_with_draft_bucket(&"site", SitePlan.to_feature(next)), &"remove_site_item")


# --- context ----------------------------------------------------------------


## Rows for the context panel: the linked stack, detached openings, roof
## alternatives and the pad/site summaries. Each row may carry an `action` and a
## `payload`, so the HUD can offer it without knowing a domain.
func context_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _draft == null:
		return out
	var evaluated := MassingPlan.evaluate(plan())
	var levels: Array = evaluated.get("levels", [])
	if levels.size() > 1:
		var stack_count := int((evaluated.get("stacks", []) as Array).size())
		out.append({
			"label": "Stories",
			"value": "%d · %d stack%s" % [levels.size(), stack_count, "" if stack_count == 1 else "s"],
			"tone": 0,
		})
	var linked := _linked_scope()
	if linked.size() > 1:
		out.append({
			"label": "Linked",
			"value": "%d stories move together" % linked.size(),
			"tone": 0,
			"action": OP_DETACH_STORY,
			"payload": {"story_id": _active_story_id()},
		})
	var pads := int((evaluated.get("platforms", []) as Array).size())
	if pads > 0:
		out.append({
			"label": "Split levels",
			"value": "%d pad%s" % [pads, "" if pads == 1 else "s"],
			"tone": 0,
		})
	var detached := detached_openings()
	if not detached.is_empty():
		out.append({
			"label": "Anchors",
			"value": "%d opening%s need%s a wall" % [
				detached.size(), "" if detached.size() == 1 else "s",
				"s" if detached.size() == 1 else "",
			],
			"tone": 2,
			"action": OP_RECOVER_ANCHORS,
			"payload": {"story_id": _active_story_id()},
		})
		for raw in detached:
			var descriptor: Dictionary = raw
			var opening_label := str(descriptor.get("label", "Opening")).strip_edges()
			if opening_label.is_empty():
				opening_label = "Opening"
			out.append({
				"label": opening_label,
				"value": str(descriptor.get("reason", "This anchor no longer fits its wall.")),
				"tone": 2,
				"action": OP_REMOVE_OPENING,
				"payload": {
					"opening_id": StringName(str(descriptor.get("opening_id", &""))),
					"story_id": _active_story_id(),
				},
			})
	for raw in _roof_issues:
		out.append(roof_context_row(raw))
	for raw in _site_issues:
		var issue: Dictionary = raw
		out.append({
			"label": "Site",
			"value": str(issue.get("reason", "")),
			"tone": 2 if StringName(str(issue.get("severity", &""))) == &"blocking" else 1,
		})
	return out



## One roof issue as a context row: the reason, the alternatives the planner named,
## and the action that re-profiles the piece. Static so a resolved BC4.2 issue can be
## formatted the same way without a session.
static func roof_context_row(issue: Dictionary) -> Dictionary:
	var alternatives: Array = issue.get("alternatives", [])
	var text := str(issue.get("reason", ""))
	if not alternatives.is_empty():
		var names: PackedStringArray = []
		for option in alternatives:
			names.append(str(option))
		text = "%s Try %s." % [text, ", ".join(names)]
	var payload := {}
	if not alternatives.is_empty():
		payload = {"profile": StringName(str(alternatives[0]))}
	return {
		"label": "Roof profile",
		"value": text,
		"tone": 2 if StringName(str(issue.get("severity", &""))) == &"blocking" else 1,
		"action": OP_SET_ROOF_PROFILE,
		"payload": payload,
	}

## The issues this dispatcher wants merged into the shared snapshot: the plan,
## the facade rows of the active story, the last roof plan and the last site plan.
func issues() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _draft == null:
		return out
	var evaluated := MassingPlan.evaluate(plan())
	for raw in evaluated.get("issues", []) as Array:
		if raw is Dictionary:
			out.append((raw as Dictionary).duplicate(true))
	var story := _story()
	if story.is_empty():
		return out
	var facade := FacadeModule.evaluate(story, _extra_runs(), _story_options())
	for raw in facade.get("issues", []) as Array:
		if raw is Dictionary:
			out.append((raw as Dictionary).duplicate(true))
	for raw in _roof_issues:
		out.append((raw as Dictionary).duplicate(true))
	for raw in _site_issues:
		out.append((raw as Dictionary).duplicate(true))
	for raw in _stored_roof_issues():
		out.append(raw)
	return out


func _stored_roof_issues() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rows := _story_bucket(_story(), &"roofs")
	if rows.is_empty():
		return out
	for raw in rows:
		var row: Dictionary = raw
		var outline := _outline_of(row.get("outline", PackedVector2Array()))
		if outline.size() < 3:
			out.append(_issue(&"roof_outline_missing", "A roof piece has no outline."))
			continue
		var planned := RoofPiecePlanner.plan({
			"profile": StringName(str(row.get("profile", RoofProfileCatalog.PROFILE_FLAT))),
			"outline": outline,
			"base_y": _roof_base_y(),
			"handles": row.get("handles", {}),
		})
		for issue in planned.get("issues", []) as Array:
			if issue is Dictionary:
				out.append((issue as Dictionary).duplicate(true))
	return out


## The massing view the session publishes: stacks, levels, quantities and the
## integer-cent massing subtotal. BC4.2 adds `massing_cents` to the quote.
func massing_snapshot() -> Dictionary:
	var evaluated := MassingPlan.evaluate(plan())
	return {
		"stacks": evaluated.get("stacks", []),
		"levels": evaluated.get("levels", []),
		"platforms": evaluated.get("platforms", []),
		"access": evaluated.get("access", []),
		"quantities": evaluated.get("quantities", {}),
		"massing_cents": int(evaluated.get("massing_cents", 0)),
	}


## Story rows with their stack, for the session's `stories` snapshot key.
func story_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var evaluated := MassingPlan.evaluate(plan())
	var counts: Dictionary = {}
	for raw in evaluated.get("stacks", []) as Array:
		var stack: Dictionary = raw
		counts[String(stack.get("stack_id", &""))] = int(stack.get("count", 1))
	for raw in evaluated.get("levels", []) as Array:
		var level: Dictionary = raw
		var stack_id := StringName(str(level.get("stack_id", &"")))
		var size := int(counts.get(String(stack_id), 1))
		out.append({
			"story_id": level.get("story_id", &""),
			"index": int(level.get("index", 0)),
			"label": "Story %d" % (int(level.get("index", 0)) + 1),
			"height": float(level.get("height", 0.0)),
			"elevation": float(level.get("base_y", 0.0)),
			"stack_id": stack_id,
			"stack_size": size,
			"linked": size > 1,
		})
	return out


func _linked_scope() -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in MassingPlan.linked_scope(plan(), _active_story_id()):
		out.append(StringName(str(raw)))
	return out


## Every opening the current assembly reports as detached. A stored row keeps
## `state: placed`; only the evaluated descriptor knows that its wall split or
## shrank. This is the one source for the context row, the recovery count and
## the selection action, so the report cannot disagree with the issue list.
func detached_openings() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _draft == null:
		return out
	var evaluation := FacadeModule.evaluate(_story(), _extra_runs(), _story_options())
	var openings: Dictionary = evaluation.get("openings", {})
	for raw in openings.get("descriptors", []) as Array:
		if not (raw is Dictionary):
			continue
		var descriptor: Dictionary = raw
		if StringName(str(descriptor.get("status", &""))) == FacadeOpenings.STATE_DETACHED:
			out.append(descriptor.duplicate(true))
	return out


## The active tool's state before a press: a feature tool that needs a wall face
## cannot be ready on a story with no runs. The session merges this with its own
## lock, refusal and draft issues to publish `tool_state`.
func readiness() -> Dictionary:
	if _draft == null or _tool == &"":
		return {}
	var mode := _mode_for_tool()
	if mode == Mode.NONE:
		return {
			"status": &"blocked",
			"reason": "That tool has no placing gesture in the Studio yet.",
		}
	if mode != Mode.PLACE_ACCESS and _needs_face_for(mode) and _collect_runs().is_empty():
		return {
			"status": &"blocked",
			"reason": "Point at a wall face on the active story.",
		}
	return {"status": &"ready", "reason": ""}


# --- helpers ----------------------------------------------------------------


static func _rect_points(rect: Rect2) -> PackedVector2Array:
	var value := rect.abs()
	return PackedVector2Array([
		value.position,
		Vector2(value.end.x, value.position.y),
		value.end,
		Vector2(value.position.x, value.end.y),
	])


static func _outline_of(value: Variant) -> PackedVector2Array:
	if value is PackedVector2Array:
		return value
	if value is Array:
		var out := PackedVector2Array()
		for raw in value as Array:
			if raw is Vector2:
				out.append(raw)
		return out
	return PackedVector2Array()


static func _bounds_of(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var rect := Rect2(points[0], Vector2.ZERO)
	for point in points:
		rect = rect.expand(point)
	return rect


static func _issue(code: StringName, reason: String) -> Dictionary:
	return {"code": code, "severity": &"blocking", "reason": reason, "target_id": &""}


static func _issue_rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				out.append((raw as Dictionary).duplicate(true))
	return out


static func _first_issue(value: Variant, fallback: String = "") -> String:
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				var reason := str((raw as Dictionary).get("reason", "")).strip_edges()
				if not reason.is_empty():
					return reason
	if not fallback.strip_edges().is_empty():
		return fallback.strip_edges()
	return "The feature module refused that edit."
