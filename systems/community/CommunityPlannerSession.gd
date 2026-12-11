class_name CommunityPlannerSession
extends RefCounted
## The planner's authored session (DESIGN.md §3, §7, §11; skills/12 §4).
##
## Holds the draft `CommunityPlan`, the current step, selection and hover, the
## planner-local undo/redo, the step modules and the preview pipeline. The HUD binds
## it through `get_planner_snapshot()` / `request_planner_action()` and the
## `planner_state_changed` signal; the tool forwards pointer and option calls here.
##
## Rules this file keeps:
## - Steps other than Area are disabled until the boundary is closed.
## - `apply_edit()` is the ONLY plan writer: `PlanRecords.validate()` first, then one
##   `PlanHistory` entry per completed gesture. `preview_edit()` mutates nothing and
##   records nothing; it submits a snapshot carrying the pending record.
## - Undo/redo are ignored during an unfinished gesture.
## - Every submitted snapshot carries the three main-thread context keys (§7):
##   `profile_table`, `terrain_grid` and `world`, all plain data.
## - Money stays int cents; the quote is read from the preview, never recomputed here.

signal planner_state_changed

## ServiceLocator / save ids owned by CP2.1 (contract §14.1).
const SERVICE_KEY := &"community_planner"
const ROAD_BATCH_KEY := &"road_batch"
const PIPELINE_PATH := "res://systems/community/pipeline/PreviewPipeline.gd"
## CP4.1's commit files (same lane, this wave).
const COMMIT_PATH := "res://systems/community/commit/CommunityCommitCommand.gd"
## CP4.5 lands in parallel; the library is loaded by path when it exists.
const PRESET_LIBRARY_PATH := "res://systems/community/generation/PresetLibrary.gd"

## Modules load by path so Wave 3 files need no session edit (skills/12 §4).
const EDIT_MODULE_PATHS: Array[String] = [
	"res://systems/community/editing/AreaEditModule.gd",
	"res://systems/community/editing/AccessEditModule.gd",
	"res://systems/community/editing/ZoneShapeModule.gd",
	"res://systems/community/editing/StreetEditModule.gd",
	"res://systems/community/editing/LotEditModule.gd",
	"res://systems/community/editing/GapAlleyModule.gd",
]

const STEP_AREA := &"area"
const STEP_REVIEW := &"review"
## The step a freshly loaded, already-closed plan opens on.
const STEP_AFTER_AREA := &"access"
## The six authoring steps (PlannerStepRail's list); Review is the commit surface,
## reachable with `select_step` but not rendered as an authoring step.
const STEPS := [
	{"id": &"area", "label": "Area"},
	{"id": &"access", "label": "Access"},
	{"id": &"streets", "label": "Streets"},
	{"id": &"lots", "label": "Lots"},
	{"id": &"gaps_alleys", "label": "Gaps & Alleys"},
	{"id": &"zones", "label": "Zones"},
]

const TERRAIN_STEP_M := 2.0
const BOUNDS_MARGIN_M := 20.0

## Used when lane R's `&"road_batch"` is absent (CP2.3 lands in parallel). Same row
## shape as `profile_table()`; prices are int cents per 100 m.
const DEFAULT_PROFILE_TABLE := {
	"avenue": {
		"label": "Avenue", "kind": "avenue", "half_width": 11.0,
		"cost_cents_per_100m": 407_200,
	},
	"street": {
		"label": "Street", "kind": "street", "half_width": 7.0,
		"cost_cents_per_100m": 407_200,
	},
	"alley": {
		"label": "Alley", "kind": "alley", "half_width": 4.0,
		"cost_cents_per_100m": 180_000,
	},
}

const PARAM_LABELS := {
	"pattern": "Pattern",
	"seed": "Seed",
	"grid_angle_deg": "Grid angle",
	"block_length_m": "Block length",
	"lot_width_m": "Lot width",
	"lot_depth_m": "Lot depth",
	"curviness": "Curviness",
	"collector_profile": "Collector",
	"local_profile": "Local street",
	"alley_profile": "Alley",
	"rear_alleys": "Rear alleys",
	"perimeter_street": "Perimeter street",
	"setbacks_front_m": "Setback front",
	"setbacks_side_m": "Setback side",
	"setbacks_rear_m": "Setback rear",
	"garage": "Garage",
	"greenway": "Greenway",
}

## The HUD's control ids for step options, mapped to the id the module publishes.
## Both spellings are accepted by `set_param`; the alias list is the whole public set.
const STEP_OPTION_ALIASES := {
	&"gap_width_m": &"gap_width",
	&"brush_width_m": &"brush_width",
	&"access_mode": &"entry_mode",
	&"access_entry_mode": &"entry_mode",
}

const STEP_HINTS := {
	&"area": "Click to place points. Close on the first vertex or double-click.",
	&"access": "Click the perimeter to add a road, bike or walk entry.",
	&"streets": "Pick a pattern, then drag a node or draw an extra street.",
	&"lots": "Drag a lot line, or place a lot on a frontage.",
	&"gaps_alleys": "Open a gap between lots or turn on a rear alley.",
	&"zones": "Draw a zone inside the community and set its parameters.",
	&"review": "Read the issues and the quote, then commit.",
}

var plan: CommunityPlan = null
var step: StringName = STEP_AREA
var selection: Dictionary = {}
var hover: Dictionary = {}
## Bumped on every submitted snapshot; the latest revision wins.
var revision: int = 0
## True while the tool is armed. An inactive session consumes no pointer events.
var active: bool = false
## True after an edit that is not committed or kept as a draft.
var dirty: bool = false

var registry: CommunityRegistry = null

var _history := PlanHistory.new()
var _modules: Array[PlanEditModule] = []
var _module_by_id: Dictionary = {} ## StringName -> PlanEditModule
var _active_module: PlanEditModule = null

var _pipeline: Object = null
## True once a pipeline was created by path or injected; lazy so a test session
## never boots CP2.2's threaded driver just to replace it with a fake.
var _pipeline_loaded := false
var _preview_result: Dictionary = {}

var _gesture_open := false
var _gesture_before: Dictionary = {}
var _preview_record: Dictionary = {}
var _last_refusal: String = ""
var _last_edit_label: String = ""
var _discard_offered := false

var _terrain_grid_data: Dictionary = {}
var _terrain_rect := Rect2()
var _terrain_service_revision := -1

## CP4.1: the quote the player is confirming, and the prepared write behind it.
var _commit_confirm: Dictionary = {}
var _prepared_commit: Dictionary = {}
var _last_commit_refusal: String = ""
var _preset_library: Object = null
var _preset_loaded := false
var _gate_revision := -1
var _gate_issues_cache: Array = []


## Attach the registry drafts go to, build the empty plan, then load every module and
## the preview pipeline that exists at this revision.
func setup(owner_registry: CommunityRegistry = null, initial_plan: CommunityPlan = null) -> void:
	registry = owner_registry
	plan = initial_plan if initial_plan != null else CommunityPlan.new()
	plan.sanitise()
	_load_modules()
	_refresh_preview()


# --- state ------------------------------------------------------------------

func is_active() -> bool:
	return active


func set_active(value: bool) -> void:
	if active == value:
		return
	if value:
		active = true
		if _pipeline == null and not _pipeline_loaded:
			_load_pipeline()
		_refresh_preview()
	else:
		_keep_draft()
		active = false
		_gesture_open = false
		_gesture_before = {}
		_preview_record = {}
		_set_step(STEP_AREA, false)
	planner_state_changed.emit()


func get_step() -> StringName:
	return step


func get_plan() -> CommunityPlan:
	return plan


func get_registry() -> CommunityRegistry:
	return registry


func get_last_refusal() -> String:
	return _last_refusal


func get_last_edit_label() -> String:
	return _last_edit_label


func is_gesture_open() -> bool:
	return _gesture_open


func is_boundary_closed() -> bool:
	return plan != null and plan.is_closed()


func get_plan_snapshot() -> Dictionary:
	return plan.to_snapshot() if plan != null else {}


func get_preview_result() -> Dictionary:
	return _preview_result


# --- snapshot ---------------------------------------------------------------

## DESIGN.md §11 snapshot. Every key is present, so the HUD never guesses.
func get_planner_snapshot() -> Dictionary:
	_ensure_plan()
	var closed := plan.is_closed()
	var steps: Array[Dictionary] = []
	for entry in STEPS:
		var id := StringName(str(entry["id"]))
		steps.append({
			"id": id,
			"label": str(entry["label"]),
			"enabled": _step_enabled(id, closed),
			"done": id == STEP_AREA and closed,
		})
	return {
		"active": active,
		"step": step,
		"steps": steps,
		"tool_mode": &"community_planner",
		"selection": selection.duplicate(true),
		"params": _params_view(),
		"param_specs": _param_specs(),
		# Authoritative step surface (CP3.6): the active module's options, the access
		# step's accepted-entry ghosts, and the selected item's context actions.
		"step_options": _step_options_view(),
		"access_suggestions": _access_suggestions_view(),
		"context_actions": _context_actions_view(),
		"patterns": _patterns(),
		"counts": _counts(),
		"quote": get_quote(),
		"issues": _issues(),
		"hint": str(STEP_HINTS.get(step, "")),
		"can_undo": can_undo(),
		"can_redo": can_redo(),
		"can_commit": can_commit(),
		"dirty": dirty,
		"is_revision": plan.is_committed,
		"seed": plan.params.seed,
		"name": plan.name,
		"presets": _presets_view(),
		"commit_confirm": _commit_confirm.duplicate(true),
	}


## `{items, total_cents, revision}` in int cents. Empty until CP2.2's pipeline
## reports a quote; the commit function will be the same one (DESIGN.md §7).
func get_quote() -> Dictionary:
	var out := {"items": [], "total_cents": 0, "revision": revision}
	var quote: Variant = _preview_result.get("quote")
	if quote is Dictionary:
		var rows: Dictionary = quote
		for key in rows.keys():
			out[key] = rows[key]
	out["total_cents"] = int(out.get("total_cents", 0))
	out["revision"] = int(out.get("revision", revision))
	return out


func get_cost_preview() -> Dictionary:
	var quote := get_quote()
	var items: Variant = quote.get("items", [])
	return {
		"items": items if items is Array else [],
		"total_cents": int(quote.get("total_cents", 0)),
		"valid": true,
		"reason": "",
	}


## The Commit button opens the confirm only for an open, closed plan whose current
## preview raises no blocking issue (DESIGN.md §9: advisories never block).
func can_commit() -> bool:
	if not active or not is_boundary_closed() or _preview_result.is_empty():
		return false
	return not ValidationGates.has_blocking(_issues())


func get_commit_confirm() -> Dictionary:
	return _commit_confirm.duplicate(true)


func get_last_commit_refusal() -> String:
	return _last_commit_refusal


# --- commit (CP4.1) ---------------------------------------------------------

## Build the confirm card. `prepare()` runs the four gates and takes the evaluator's
## quote, so the number in the modal is the number `execute()` charges.
func _open_commit_confirm() -> bool:
	_last_commit_refusal = ""
	if not active:
		return _refuse("The planner is not open.")
	if not is_boundary_closed():
		return _refuse("Close the area before committing.")
	var prepared := _prepare_commit()
	if prepared.is_empty() or not bool(prepared.get("ok", false)):
		var reason := str(prepared.get("reason", "The plan cannot be committed yet."))
		_commit_confirm = {}
		_prepared_commit = {}
		_last_commit_refusal = reason
		EventBus.toast.emit(2, "Commit refused: %s" % reason)
		planner_state_changed.emit()
		return false
	_prepared_commit = prepared
	var quote: Dictionary = prepared.get("quote", {}) if prepared.get("quote", {}) is Dictionary else {}
	var issues: Array = prepared.get("issues", []) if prepared.get("issues", []) is Array else []
	var total := int(quote.get("total_cents", 0))
	var items: Variant = quote.get("items", [])
	var counts: Variant = prepared.get("counts", {})
	_commit_confirm = {
		"items": (items as Array).duplicate(true) if items is Array else [],
		"total_cents": total,
		"balance_after_cents": EconomyManager.get_balance_cents() - total,
		"advisories": ValidationGates.advisories(issues),
		"blocking": ValidationGates.blocking(issues),
		"quote_revision": int(quote.get("revision", revision)),
		"counts": (counts as Dictionary).duplicate(true) if counts is Dictionary else {},
	}
	_set_step(STEP_REVIEW)
	planner_state_changed.emit()
	return true


## The session's prepare seam. The command calls it again only when the world moved.
func _prepare_commit() -> Dictionary:
	if plan == null:
		return {}
	var evaluation := evaluate_preview_now()
	if evaluation.is_empty():
		return {"ok": false, "reason": "The preview has not finished evaluating."}
	return CommunityTransaction.prepare(plan, evaluation, _commit_world())


## The `WorldSnapshot` dictionary the gates read, plus this plan's own parameters and
## its already-committed parcels (a revision must not overlap itself).
func _commit_world() -> Dictionary:
	var world := WorldSnapshot.build(_plan_bounds())
	world["bounds"] = WorldSnapshot.WORLD_BOUNDS
	world["plan_id"] = plan.id if plan != null else &""
	if plan != null and plan.params != null:
		world["lot_width_m"] = plan.params.lot_width_m
		world["lot_depth_m"] = plan.params.lot_depth_m
	return world


## Confirmation must name the quote the player reviewed. A stale or missing
## `quote_revision` is refused and the modal has to be opened again.
func _confirm_commit(payload: Dictionary) -> bool:
	_last_commit_refusal = ""
	if not active:
		return _refuse("The planner is not open.")
	if _commit_confirm.is_empty():
		return _refuse("Press Commit to review the quote first.")
	var expected := int(_commit_confirm.get("quote_revision", -1))
	var given: Variant = payload.get("quote_revision", null)
	if not (given is int or given is float) or int(given) != expected:
		_commit_confirm = {}
		_last_commit_refusal = "The confirmation does not match the current quote."
		EventBus.toast.emit(1, "The quote changed. Review it and confirm again.")
		_refresh_preview()
		planner_state_changed.emit()
		return false
	var command := CommunityCommitCommand.new()
	command.plan = plan
	command.prepared = _prepared_commit
	command.prepare_callable = Callable(self, "_prepare_commit")
	command.registry = registry
	if not CommandStack.commit(command):
		_last_commit_refusal = command.get_last_refusal()
		_commit_confirm = {}
		planner_state_changed.emit()
		return false
	var counts: Variant = _commit_confirm.get("counts", {})
	var built := int((counts as Dictionary).get("lots", 0)) if counts is Dictionary else 0
	plan.is_committed = true
	plan.is_draft = false
	dirty = false
	_history.clear()
	_commit_confirm = {}
	_prepared_commit = {}
	active = false
	_gesture_open = false
	_gesture_before = {}
	_preview_record = {}
	_set_step(STEP_AREA, false)
	_refresh_preview()
	EventBus.toast.emit(0, "Community built: %d lots" % built)
	planner_state_changed.emit()
	return true


## A one-click fix from the issue card. The descriptor comes from `ValidationGates`;
## an issue with no fix (or a fix the current step cannot satisfy) is a clean refusal.
func _fix_issue(code: StringName, target_key: StringName) -> bool:
	var rows: Array = _issues()
	if not _prepared_commit.is_empty() and _prepared_commit.get("issues", []) is Array:
		rows = _prepared_commit.get("issues", [])
	var issue: Dictionary = {}
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(str(row.get("code", &""))) != code:
			continue
		if target_key != &"" and StringName(str(row.get("target_key", &""))) != target_key:
			continue
		issue = row
		break
	if issue.is_empty():
		return _refuse("That issue no longer exists.")
	var fix: Variant = issue.get("fix", {})
	if not (fix is Dictionary) or (fix as Dictionary).is_empty():
		return _refuse("That issue has no one-click fix.")
	var action := StringName(str((fix as Dictionary).get("action", &"")))
	match action:
		&"select_step":
			return _set_step(StringName(str((fix as Dictionary).get("step", step))))
		&"select_item":
			if not _set_step(StringName(str((fix as Dictionary).get("step", step)))):
				return false
			var item := StringName(str((fix as Dictionary).get("key", issue.get("target_key", &""))))
			if item == &"":
				return _refuse("That issue names no item to select.")
			selection = {"kind": &"item", "key": item, "label": String(item)}
			planner_state_changed.emit()
			return true
		&"reset_overrides":
			return replace_overrides([])
	return _refuse("That issue has no one-click fix.")


# --- presets (CP4.5 seam) ---------------------------------------------------

## `res://systems/community/generation/PresetLibrary.gd` when CP4.5 has landed. It is
## loaded by path, so the session never takes a compile-time dependency on a file that
## may not exist; a missing library simply publishes an empty `presets` list.
func _load_presets() -> Object:
	if _preset_loaded:
		return _preset_library
	_preset_loaded = true
	if not ResourceLoader.exists(PRESET_LIBRARY_PATH):
		return null
	var script := load(PRESET_LIBRARY_PATH) as GDScript
	if script == null:
		return null
	# CP4.5's library is static. Keep the script resource itself (callable through
	# `call`) and fall back to an instance for a library authored with instance methods.
	_preset_library = script
	return _preset_library


## Call a preset-library function whether it is static (CP4.5) or an instance method.
func _call_preset(library: Object, method: String, args: Array = []) -> Variant:
	if library.has_method(method):
		return library.callv(method, args)
	if library is GDScript and (library as GDScript).can_instantiate():
		var instance: Variant = (library as GDScript).new()
		if instance != null and instance.has_method(method):
			return instance.callv(method, args)
	return null


func _presets_view() -> Array:
	var out: Array = []
	var library := _load_presets()
	if library == null:
		return out
	var rows: Variant = null
	for method in ["presets", "get_presets", "list_presets"]:
		rows = _call_preset(library, method)
		if rows is Array:
			break
	if not (rows is Array):
		return out
	for raw in rows as Array:
		if raw is Dictionary:
			out.append((raw as Dictionary).duplicate(true))
	return out


func _apply_preset(id: StringName) -> bool:
	var library := _load_presets()
	if library == null:
		return _refuse("No presets are installed yet.")
	# CR-CP4.5-a: a preset applied to a drawn plan is a merge, not a replacement. CP4.5's
	# `apply_to_plan(plan, id)` writes only the preset's parameters and appends zones whose
	# keys are not already present, leaving the boundary, entries, authored zones, overrides
	# and manual pins untouched. The history entry makes the whole preset one undo. With no
	# drawn plan (or fewer than three edges) the canonical starting snapshot is loaded.
	if plan != null and plan.edges.size() >= 3:
		var before := plan.to_snapshot()
		var merged: Variant = _call_preset(library, "apply_to_plan", [plan, id])
		if merged is Dictionary and bool((merged as Dictionary).get("ok", false)):
			_history.push(before)
			dirty = true
			active = true
			_refresh_preview()
			planner_state_changed.emit()
			return true
		if merged is Dictionary:
			return _refuse(str((merged as Dictionary).get("reason", "Unknown preset '%s'." % id)))
	var snapshot: Variant = null
	for method in ["plan_snapshot", "to_plan_snapshot", "plan_for", "get_plan"]:
		snapshot = _call_preset(library, method, [id])
		if snapshot is Dictionary and not (snapshot as Dictionary).is_empty():
			break
	if not (snapshot is Dictionary) or (snapshot as Dictionary).is_empty():
		return _refuse("Unknown preset '%s'." % id)
	if not load_plan(snapshot):
		return false
	dirty = true
	active = true
	planner_state_changed.emit()
	return true


# --- intents ----------------------------------------------------------------

## Every DESIGN.md §11 intent. An unknown action or a malformed payload is a clean
## `false`; the HUD then re-reads the snapshot.
func request_planner_action(action: StringName, payload: Dictionary) -> bool:
	if action == &"":
		return _refuse("The request has no action.")
	match action:
		&"select_step":
			var target := _payload_name(payload, "step")
			if target == &"":
				target = _payload_name(payload, "id")
			if not _is_step_known(target):
				return _refuse("Unknown step '%s'." % target)
			return _set_step(target)
		&"set_param":
			if not payload.has("key") or not payload.has("value"):
				return _refuse("set_param needs 'key' and 'value'.")
			var key := _payload_name(payload, "key")
			if key == &"":
				return _refuse("set_param needs a StringName key.")
			return _set_param(key, payload.get("value"))
		&"select_pattern":
			var pattern := _payload_name(payload, "pattern")
			if pattern == &"":
				pattern = _payload_name(payload, "id")
			if not PlanParams.PATTERNS.has(pattern):
				return _refuse("Unknown pattern '%s'." % pattern)
			return _set_param(&"pattern", pattern)
		&"vary_seed":
			return _vary_seed()
		&"undo":
			return undo()
		&"redo":
			return redo()
		&"commit":
			return _open_commit_confirm()
		&"confirm_commit":
			return _confirm_commit(payload)
		&"discard":
			_discard_plan()
			return true
		&"request_close":
			return request_close()
		&"keep_draft":
			# An accepted keep is a close: the draft is stored and the session goes inactive
			# through the ordinary close path (CP4.4 hides the planner on this signal). A
			# refused keep (nothing to save, no registry) leaves the planner open.
			if not _keep_draft():
				planner_state_changed.emit()
				return false
			return request_close()
		&"context_action":
			var context_action := _payload_name(payload, "action")
			var context_key := _payload_name(payload, "key")
			if context_action == &"" or context_key == &"":
				return _refuse("context_action needs 'action' and 'key'.")
			# Routed to the step that owns the item, never to a fixed module: merge/split/
			# pin/unpin/reset/garage belong to Lots, delete to Streets/Gaps/Zones.
			if _active_module == null or not _active_module.has_method("handle_context_action"):
				return _refuse("The %s step has no context actions." % step)
			return _active_module.handle_context_action(context_action, context_key)
		&"fix_issue":
			var issue_code := _payload_name(payload, "code")
			if issue_code == &"":
				return _refuse("fix_issue needs 'code'.")
			return _fix_issue(issue_code, _payload_name(payload, "target_key"))
		&"reset_all":
			return _reset_all()
		&"focus_item":
			var item := _payload_name(payload, "key")
			if item == &"":
				return _refuse("focus_item needs 'key'.")
			selection = {"kind": &"item", "key": item, "label": String(item)}
			planner_state_changed.emit()
			return true
		&"set_name":
			if not payload.has("name") or not (payload.get("name") is String):
				return _refuse("set_name needs a String name.")
			var new_name := str(payload.get("name")).strip_edges()
			if new_name.is_empty():
				return _refuse("set_name cannot be empty.")
			return _rename(new_name)
		&"apply_preset":
			var preset_id := _payload_name(payload, "id")
			if preset_id == &"":
				preset_id = _payload_name(payload, "preset")
			if preset_id == &"":
				return _refuse("apply_preset needs an 'id'.")
			return _apply_preset(preset_id)
		&"load_plan":
			var source: Variant = payload.get("plan")
			if not source is Dictionary:
				return _refuse("load_plan needs a plan dictionary.")
			return load_plan(source)
	return _refuse("Unknown planner action '%s'." % action)


# --- editing ----------------------------------------------------------------

## Validate, apply and record exactly one history entry for the completed gesture.
func apply_edit(record: Dictionary, label: String) -> bool:
	if not active:
		return _refuse("The planner is not open.")
	var reason := PlanRecords.validate(record)
	if not reason.is_empty():
		return _refuse(reason)
	_ensure_plan()
	var before := plan.to_snapshot()
	if _gesture_open and not _gesture_before.is_empty():
		before = _gesture_before.duplicate(true)
	if not _apply_record(record):
		return false
	var after := plan.to_snapshot()
	if after != before:
		_history.push(before)
	_last_edit_label = label
	_gesture_open = false
	_gesture_before = {}
	_preview_record = {}
	_discard_offered = false
	dirty = true
	_refresh_preview()
	planner_state_changed.emit()
	return true


## Live drag preview: no plan mutation, no history. The record rides along in the
## submitted snapshot so the pipeline can apply it on its scratch copy.
func preview_edit(record: Dictionary) -> void:
	if not active:
		return
	if not PlanRecords.validate(record).is_empty():
		return
	_ensure_plan()
	_discard_offered = false
	if not _gesture_open:
		_gesture_before = plan.to_snapshot()
		_gesture_open = true
	var copied: Variant = PlanParams.copy_plain(record)
	_preview_record = copied if copied is Dictionary else record.duplicate(true)
	_refresh_preview({"preview_edit": _preview_record})


func cancel_gesture() -> bool:
	if not _gesture_open and _preview_record.is_empty():
		return false
	_gesture_open = false
	_gesture_before = {}
	_preview_record = {}
	_refresh_preview()
	planner_state_changed.emit()
	return true


## Esc cascade (DESIGN.md §3): gesture -> step -> discard offer -> close. Returns
## the rung that answered, so a test (and the HUD status line) can name it. The
## close rung keeps a modified plan as a draft, never drops it silently.
func cancel() -> StringName:
	if cancel_gesture():
		return &"gesture"
	if step == STEP_REVIEW:
		_set_step(_last_authoring_step())
		return &"step"
	var index := _step_index(step)
	if index > 0:
		_set_step(StringName(str(STEPS[index - 1]["id"])))
		return &"step"
	# Area with nothing left to step back to: offer once, then close on the next Esc.
	if dirty and not _discard_offered:
		_discard_offered = true
		planner_state_changed.emit()
		return &"discard_offered"
	request_close()
	return &"close"


func undo() -> bool:
	if not active or _gesture_open:
		return false
	_ensure_plan()
	var restored := _history.undo(plan.to_snapshot())
	if restored.is_empty():
		return false
	plan = CommunityPlan.from_snapshot(restored)
	selection = {}
	hover = {}
	_discard_offered = false
	dirty = true
	_refresh_preview()
	planner_state_changed.emit()
	return true


func redo() -> bool:
	if not active or _gesture_open:
		return false
	_ensure_plan()
	var restored := _history.redo(plan.to_snapshot())
	if restored.is_empty():
		return false
	plan = CommunityPlan.from_snapshot(restored)
	selection = {}
	hover = {}
	_discard_offered = false
	dirty = true
	_refresh_preview()
	planner_state_changed.emit()
	return true


func can_undo() -> bool:
	return _history.can_undo()


func can_redo() -> bool:
	return _history.can_redo()


func undo_depth() -> int:
	return _history.undo_depth()


func redo_depth() -> int:
	return _history.redo_depth()


# --- modules and pointer ----------------------------------------------------

func register_module(module: PlanEditModule) -> bool:
	if module == null:
		return false
	var module_id := module.get_module_id()
	if module_id == &"":
		return false
	_module_by_id[module_id] = module
	if not _modules.has(module):
		_modules.append(module)
	if _module_matches(module, step):
		_activate_module_for(step)
	return true


func clear_modules() -> void:
	_deactivate_module()
	_modules.clear()
	_module_by_id.clear()


func get_modules() -> Array[PlanEditModule]:
	var out: Array[PlanEditModule] = []
	out.assign(_modules)
	return out


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if not active or _active_module == null:
		return false
	return _active_module.handle_pointer(event, ground_hit)


## Keyboard events for the active step (Del/Backspace to delete the selected item,
## `[`/`]` to step a brush width). The root calls this BEFORE any global world delete,
## so a selected lot line, gap, zone or street is what the key acts on.
func handle_key(event: InputEvent) -> bool:
	if not active or _active_module == null:
		return false
	if not (event is InputEventKey):
		return false
	return _active_module.handle_key(event)


func get_hover() -> Dictionary:
	if _active_module == null:
		return {"key": &"", "kind": &"", "handle": &"", "cursor_hint": "", "guides": []}
	return _active_module.get_hover()


func get_option_specs() -> Array[ToolOption]:
	var out: Array[ToolOption] = []
	if _active_module != null:
		for option in _active_module.get_option_specs():
			out.append(option)
		return out
	for spec in _param_specs():
		var option := ToolOption.new()
		option.id = StringName(str(spec.get("id", &"")))
		option.label = str(spec.get("label", option.id))
		option.kind = _tool_kind(str(spec.get("kind", "slider")))
		option.value = spec.get("value")
		option.min_value = float(spec.get("min_value", 0.0))
		option.max_value = float(spec.get("max_value", 1.0))
		option.step = float(spec.get("step", 0.1))
		var packed := PackedStringArray()
		var options: Variant = spec.get("options", [])
		if options is Array:
			for entry in options as Array:
				packed.append(str(entry))
		option.options = packed
		option.unit = str(spec.get("unit", ""))
		out.append(option)
	return out


func set_option(id: StringName, value: Variant) -> void:
	if _active_module != null:
		_active_module.set_option(id, value)
		planner_state_changed.emit()
		return
	_set_param(id, value)


## Replace the whole override list in one history entry. Lot reset/merge produce a
## reduced list, and "Reset to automatic" must be exact rather than a stack of
## cancelling records.
func replace_overrides(rows: Variant, label: String = "Reset overrides") -> bool:
	if not active:
		return _refuse("The planner is not open.")
	if not rows is Array:
		return _refuse("replace_overrides needs an Array.")
	_ensure_plan()
	var before := plan.to_snapshot()
	var copied: Array[Dictionary] = []
	for row in rows as Array:
		var plain: Variant = PlanParams.copy_plain(row)
		if plain is Dictionary:
			copied.append(plain)
	plan.overrides = copied
	plan.sanitise()
	if plan.to_snapshot() == before:
		return true
	_history.push(before)
	_last_edit_label = label
	dirty = true
	_refresh_preview()
	planner_state_changed.emit()
	return true


# --- preview ----------------------------------------------------------------

## Plain-data snapshot for the worker (DESIGN.md §7). The three context keys are
## gathered here, on the main thread, and are siblings of the plan keys.
func build_preview_snapshot(extra: Dictionary = {}) -> Dictionary:
	_ensure_plan()
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = revision
	snapshot["profile_table"] = _profile_table()
	snapshot["terrain_grid"] = _terrain_grid()
	snapshot["world"] = WorldSnapshot.build(_plan_bounds())
	for key in extra.keys():
		snapshot[key] = extra[key]
	return snapshot


## Synchronous evaluation for tests and for the Accept path. No history, no submit.
func evaluate_preview_now() -> Dictionary:
	if _pipeline == null or not _pipeline.has_method("evaluate_now"):
		return {}
	var result: Variant = _pipeline.call("evaluate_now", build_preview_snapshot())
	if result is Dictionary:
		_preview_result = result
		# The gates read this result, so their cached answer is stale now.
		_gate_revision = -1
	return _preview_result


func set_pipeline(pipeline: Object) -> void:
	_disconnect_pipeline()
	_shutdown_pipeline()
	_pipeline = pipeline
	_pipeline_loaded = true
	_connect_pipeline()
	_refresh_preview()


func get_pipeline() -> Object:
	return _pipeline


func teardown() -> void:
	_disconnect_pipeline()
	_shutdown_pipeline()
	if _pipeline is Node and is_instance_valid(_pipeline):
		(_pipeline as Node).free()
	_pipeline = null
	_deactivate_module()
	_modules.clear()
	_module_by_id.clear()
	registry = null
	plan = null


# --- drafts, load, close ----------------------------------------------------

## Keep a modified plan as a draft (never lose work silently). False when there is
## nothing to keep: no edits, no plan or no registry.
func keep_draft() -> bool:
	return _keep_draft()


func request_close() -> bool:
	_keep_draft()
	active = false
	_gesture_open = false
	_gesture_before = {}
	_preview_record = {}
	planner_state_changed.emit()
	return true


## Load a fixture, a kept draft or a committed plan. Accepts a snapshot or a
## save-shaped dictionary (a `version` key marks the latter).
func load_plan(source: Dictionary) -> bool:
	if source.is_empty():
		return false
	var loaded: CommunityPlan = null
	if source.has("version"):
		loaded = CommunityPlan.from_save_dict(source)
	else:
		loaded = CommunityPlan.from_snapshot(source)
	if loaded == null:
		return _refuse("That plan could not be read.")
	plan = loaded
	_history.clear()
	selection = {}
	hover = {}
	_discard_offered = false
	dirty = false
	step = STEP_AREA
	if plan.is_closed():
		step = STEP_AFTER_AREA
	_activate_module_for(step)
	_refresh_preview()
	planner_state_changed.emit()
	return true


# --- internals --------------------------------------------------------------

func _ensure_plan() -> void:
	if plan == null:
		plan = CommunityPlan.new()
		plan.sanitise()


func _refuse(reason: String) -> bool:
	_last_refusal = reason
	return false


func _payload_name(payload: Dictionary, key: String) -> StringName:
	var value: Variant = payload.get(key)
	if value is StringName:
		return value
	if value is String:
		return StringName(value)
	return &""


func _step_index(id: StringName) -> int:
	for index in STEPS.size():
		if StringName(str(STEPS[index]["id"])) == id:
			return index
	return -1


func _is_step_known(id: StringName) -> bool:
	return id == STEP_REVIEW or _step_index(id) >= 0


func _last_authoring_step() -> StringName:
	return StringName(str(STEPS[STEPS.size() - 1]["id"]))


func _step_enabled(id: StringName, closed: bool) -> bool:
	return id == STEP_AREA or closed


func _set_step(id: StringName, emit_change: bool = true) -> bool:
	if not _is_step_known(id):
		return _refuse("Unknown step '%s'." % id)
	if id != STEP_AREA and not is_boundary_closed():
		return _refuse("Close the area first.")
	if id == step:
		return true
	_deactivate_module()
	step = id
	_activate_module_for(step)
	if emit_change:
		planner_state_changed.emit()
	return true


func _load_modules() -> void:
	for path in EDIT_MODULE_PATHS:
		if not ResourceLoader.exists(path):
			continue
		var script := load(path) as GDScript
		if script == null or not script.can_instantiate():
			push_warning("CommunityPlannerSession: %s does not instantiate; skipped." % path)
			continue
		var module: Variant = script.new()
		if module is PlanEditModule:
			register_module(module as PlanEditModule)
		else:
			push_warning("CommunityPlannerSession: %s is not a PlanEditModule; skipped." % path)


func _load_pipeline() -> void:
	_pipeline_loaded = true
	if not ResourceLoader.exists(PIPELINE_PATH):
		return
	var script := load(PIPELINE_PATH) as GDScript
	if script == null or not script.can_instantiate():
		push_warning("CommunityPlannerSession: %s is not a usable PreviewPipeline." % PIPELINE_PATH)
		return
	var pipeline: Variant = script.new()
	if pipeline == null:
		return
	set_pipeline(pipeline)


func _module_matches(module: PlanEditModule, for_step: StringName) -> bool:
	var module_step := module.get_step()
	return module_step == PlanEditModule.STEP_ANY or module_step == for_step


func _activate_module_for(for_step: StringName) -> void:
	_deactivate_module()
	for module in _modules:
		if module != null and _module_matches(module, for_step):
			_active_module = module
			module.activate(self)
			return


func _deactivate_module() -> void:
	if _active_module != null:
		_active_module.deactivate()
	_active_module = null


func _apply_record(record: Dictionary) -> bool:
	var kind := StringName(str(record.get("kind", "")))
	match kind:
		&"set_param":
			return _set_param(StringName(str(record["key"])), record.get("value"), false, false)
		&"set_name":
			return _rename(str(record["name"]), false, false)
		&"set_edges":
			# Additive (wave 3): the optional `entries` key lands in the same mutation, so a
			# gesture that re-indexes the boundary and re-anchors its entries is one undo.
			return _replace_edges(record.get("edges"), _optional_field(record, "entries"))
		&"set_entries":
			return _replace_entries(record.get("entries"))
		&"set_zone":
			return _apply_zone(record)
		&"remove_zone":
			return _remove_zone(StringName(str(record.get("key", ""))))
	var copied: Variant = PlanParams.copy_plain(record)
	if not copied is Dictionary:
		return _refuse("That record is not plain data.")
	plan.overrides.append(copied)
	return true


## Boundary replacement. `entry_rows` is the additive wave-3 companion: when it is not
## null the entries are replaced in the same assignment, so the caller gets one history
## entry and one undo for "boundary + re-anchored entries". An empty boundary is refused
## (a plan with no area is not a valid destination), while an empty entry list is legal.
func _replace_edges(rows: Variant, entry_rows: Variant = null) -> bool:
	if not rows is Array:
		return _refuse("set_edges needs an Array.")
	var edges: Array[CommunityEdge] = []
	for row in rows as Array:
		if row is Dictionary:
			edges.append(CommunityEdge.from_dict(row))
	if edges.is_empty():
		return _refuse("set_edges needs at least one edge.")
	var entries: Array[EntryNode] = []
	if entry_rows != null:
		if not entry_rows is Array:
			return _refuse("set_edges 'entries' must be an Array.")
		for row in entry_rows as Array:
			if not row is Dictionary:
				continue
			var entry := EntryNode.from_dict(row)
			# Every re-anchored entry must point at an edge of THIS boundary; checked before
			# anything is assigned, so a refused record leaves the plan and history untouched.
			if entry.edge_index < 0 or entry.edge_index >= edges.size():
				return _refuse(
					"Entry '%s' anchors to edge %d, which this boundary does not have." % [
						entry.id, entry.edge_index,
					]
				)
			entries.append(entry)
	if entry_rows != null and entries.size() != (entry_rows as Array).size():
		return _refuse("set_edges 'entries' must contain only dictionaries.")
	plan.edges = edges
	if entry_rows != null:
		plan.entries = entries
	plan.sanitise()
	return true


## Create or replace one custom zone from a `set_zone` record (DESIGN §6.7). The geometry
## and parameters are the wave-3 additive keys; a key+category record from before the
## extension still updates an existing zone's category. New zones need their boundary,
## and zones need a closed community area, so an empty initial plan cannot grow a zone.
func _apply_zone(record: Dictionary) -> bool:
	if plan.edges.size() < 3:
		return _refuse("Close the area before drawing zones.")
	var key := StringName(str(record.get("key", "")))
	if key == &"":
		return _refuse("A zone needs a key.")
	var category := int(record.get("category", CustomZonePlan.Category.RESIDENTIAL))
	var rows: Variant = _optional_field(record, "edges")
	var zone_edges: Array[CommunityEdge] = []
	if rows != null:
		if not rows is Array:
			return _refuse("set_zone 'edges' must be an Array.")
		for row in rows as Array:
			if row is Dictionary:
				zone_edges.append(CommunityEdge.from_dict(row))
		if zone_edges.size() < 3:
			return _refuse("A zone needs at least three edges.")
		if not _zone_geometry_ok(zone_edges):
			return _refuse("The zone boundary crosses itself.")
		# The module's own policy, shared rather than duplicated: a structurally valid ring
		# outside the plan or over another zone is refused here too. The zone being replaced
		# is excluded by key, so a drag can never collide with its own previous geometry.
		var edge_rows: Array = []
		for edge in zone_edges:
			edge_rows.append(edge.to_dict())
		var problem := ZoneShapeModule.zone_problem(
			edge_rows, _boundary_polygon(), _zone_rows(), key
		)
		if not problem.is_empty():
			return _refuse(problem)
	var index := -1
	for i in plan.zones.size():
		var candidate: CustomZonePlan = plan.zones[i]
		if candidate != null and candidate.key == key:
			index = i
			break
	if index < 0 and rows == null:
		return _refuse("A new zone needs its boundary.")
	var zone: CustomZonePlan = plan.zones[index] if index >= 0 else CustomZonePlan.new()
	if zone == null:
		return _refuse("That zone could not be read.")
	zone.key = key
	if rows != null:
		zone.edges = zone_edges
	zone.category = clampi(category, 0, CustomZonePlan.Category.size() - 1)
	var params: Variant = _optional_field(record, "params")
	if params is Dictionary:
		zone.params = PlanParams.copy_plain(params)
	elif zone.params.is_empty():
		zone.params = CustomZonePlan.default_params(zone.category)
	zone.sanitise()
	if index < 0:
		plan.zones.append(zone)
	return true


func _remove_zone(key: StringName) -> bool:
	if key == &"":
		return _refuse("A zone needs a key.")
	for index in plan.zones.size():
		var zone: CustomZonePlan = plan.zones[index]
		if zone != null and zone.key == key:
			plan.zones.remove_at(index)
			return true
	return _refuse("That zone no longer exists.")


## Structural zone validity: a closed chain of three or more edges and a simple sampled
## polygon. Inside-the-boundary and overlap policy is not duplicated here: it comes from
## `ZoneShapeModule.zone_problem()`, the same pure predicate the module drags through, so a
## direct record and a live gesture can never disagree.
func _zone_geometry_ok(edges: Array[CommunityEdge]) -> bool:
	if edges.size() < 3:
		return false
	var rows: Array = []
	for index in edges.size():
		var edge: CommunityEdge = edges[index]
		if edge == null:
			return false
		if index > 0:
			var previous: CommunityEdge = edges[index - 1]
			if previous.end.distance_to(edge.start) > CommunityPlan.EDGE_JOIN_TOLERANCE_M:
				return false
		rows.append(edge.to_dict())
	if edges[edges.size() - 1].end.distance_to(edges[0].start) > CommunityPlan.EDGE_JOIN_TOLERANCE_M:
		return false
	var polygon := ArcEdgeMath.boundary_polygon(rows)
	if polygon.size() < 3:
		return false
	return Geom2D.is_simple(Geom2D.resample_polyline(polygon, 2.0, true))


## The community outline as plain sampled points, the input the zone policy takes.
func _boundary_polygon() -> PackedVector2Array:
	var rows: Array = []
	for edge in plan.edges:
		if edge != null:
			rows.append(edge.to_dict())
	return ArcEdgeMath.boundary_polygon(rows)


## Existing custom zones as plain rows, for the shared overlap predicate.
func _zone_rows() -> Array:
	var rows: Array = []
	for zone in plan.zones:
		if zone != null:
			rows.append(zone.to_dict())
	return rows


## A record key may be spelled as String or StringName. Null means "absent".
func _optional_field(record: Dictionary, key: String) -> Variant:
	if record.has(key):
		return record[key]
	if record.has(StringName(key)):
		return record[StringName(key)]
	return null


func _replace_entries(rows: Variant) -> bool:
	if not rows is Array:
		return _refuse("set_entries needs an Array.")
	var entries: Array[EntryNode] = []
	for row in rows as Array:
		if row is Dictionary:
			entries.append(EntryNode.from_dict(row))
	plan.entries = entries
	plan.sanitise()
	return true


func _set_param(key: StringName, value: Variant, emit_change: bool = true, record_history: bool = true) -> bool:
	# Step options come first: the HUD's control ids name the active module's options
	# (or one of STEP_OPTION_ALIASES), never a plan parameter, so `set_param` must not
	# answer "Unknown plan parameter" for them.
	var step_option := _step_option_key(key)
	if step_option != &"":
		_active_module.set_option(step_option, value)
		if emit_change:
			planner_state_changed.emit()
		return true
	if key == &"accept_suggestions":
		return _accept_suggestions()
	var zone_param := _zone_param_id(key)
	if not zone_param.is_empty():
		return _set_zone_param(zone_param, value, emit_change)
	_ensure_plan()
	var before := plan.to_snapshot()
	match key:
		&"setbacks_front_m", &"setbacks_side_m", &"setbacks_rear_m":
			if not (value is float or value is int):
				return _refuse("%s needs a number." % key)
			var amount := float(value)
			var part := 0
			if key == &"setbacks_side_m":
				part = 1
			elif key == &"setbacks_rear_m":
				part = 2
			var limits: Variant = PlanParams.param_ranges().get(String(key), [])
			if limits is Array and (limits as Array).size() == 2:
				amount = clampf(amount, float(limits[0]), float(limits[1]))
			var setbacks := plan.params.setbacks_m
			if part == 0:
				setbacks.x = amount
			elif part == 1:
				setbacks.y = amount
			else:
				setbacks.z = amount
			plan.params.setbacks_m = setbacks
		_:
			if not PlanParams.param_keys().has(key):
				return _refuse("Unknown plan parameter '%s'." % key)
			if not _assign_param(key, value):
				return false
	plan.params.sanitise()
	if plan.to_snapshot() != before:
		if record_history:
			_history.push(before)
		dirty = true
		_refresh_preview()
		if emit_change:
			planner_state_changed.emit()
	return true


func _assign_param(key: StringName, value: Variant) -> bool:
	match key:
		&"pattern":
			var pattern := StringName(str(value))
			if not PlanParams.PATTERNS.has(pattern):
				return _refuse("Unknown pattern '%s'." % pattern)
			plan.params.pattern = pattern
		&"garage":
			var garage := StringName(str(value))
			if not PlanParams.GARAGES.has(garage):
				return _refuse("Unknown garage '%s'." % garage)
			plan.params.garage = garage
		&"seed":
			if not (value is int or value is float):
				return _refuse("seed needs an integer.")
			plan.params.seed = int(value)
		&"rear_alleys":
			if not value is bool:
				return _refuse("rear_alleys needs a boolean.")
			plan.params.rear_alleys = value
		&"perimeter_street":
			if not value is bool:
				return _refuse("perimeter_street needs a boolean.")
			plan.params.perimeter_street = value
		&"greenway":
			if not value is bool:
				return _refuse("greenway needs a boolean.")
			plan.params.greenway = value
		&"collector_profile", &"local_profile", &"alley_profile":
			var profile := StringName(str(value))
			if profile == &"":
				return _refuse("%s needs a profile id." % key)
			plan.params.set(String(key), profile)
		&"grid_angle_deg", &"block_length_m", &"lot_width_m", &"lot_depth_m", &"curviness":
			if not (value is float or value is int):
				return _refuse("%s needs a number." % key)
			plan.params.set(String(key), float(value))
		_:
			return _refuse("Unknown plan parameter '%s'." % key)
	return true


func _rename(new_name: String, emit_change: bool = true, record_history: bool = true) -> bool:
	_ensure_plan()
	var trimmed := new_name.strip_edges()
	if trimmed.is_empty():
		return _refuse("A community needs a name.")
	var before := plan.to_snapshot()
	plan.name = trimmed
	if plan.to_snapshot() != before:
		if record_history:
			_history.push(before)
		dirty = true
		_refresh_preview()
		if emit_change:
			planner_state_changed.emit()
	return true


func _vary_seed() -> bool:
	_ensure_plan()
	var before := plan.to_snapshot()
	plan.params.seed += 1
	_history.push(before)
	dirty = true
	_refresh_preview()
	planner_state_changed.emit()
	return true


func _reset_all() -> bool:
	_ensure_plan()
	var before := plan.to_snapshot()
	plan.overrides.clear()
	plan.zones.clear()
	plan.params = PlanParams.new()
	dirty = true
	_history.push(before)
	_refresh_preview()
	planner_state_changed.emit()
	return true


func _discard_plan() -> void:
	plan = CommunityPlan.new()
	plan.sanitise()
	_history.clear()
	selection = {}
	hover = {}
	_discard_offered = false
	dirty = false
	step = STEP_AREA
	_deactivate_module()
	_refresh_preview()
	active = false
	planner_state_changed.emit()


func _keep_draft() -> bool:
	if not dirty or plan == null or registry == null:
		return false
	# One Ids allocation for a brand-new draft; a restored/reopened plan keeps the id
	# it loaded with, so repeated keeps replace the same draft row.
	if plan.id == &"":
		plan.id = Ids.next(&"draft")
		if plan.id == &"":
			return _refuse("A draft needs an id.")
	var draft := plan.duplicate_plan()
	draft.is_draft = true
	if not registry.add_draft(draft):
		return _refuse("The draft could not be kept.")
	dirty = false
	return true


func _refresh_preview(extra: Dictionary = {}) -> void:
	revision += 1
	if _pipeline == null:
		_preview_result = {}
		return
	if not _pipeline.has_method("submit"):
		return
	var submitted: Variant = _pipeline.call("submit", build_preview_snapshot(extra))
	# CP2.2's pipeline owns the revision counter; follow it so `result_ready` is
	# never discarded as stale for a live submission.
	if submitted is int and int(submitted) > 0:
		revision = int(submitted)


func _connect_pipeline() -> void:
	if _pipeline == null:
		return
	if _pipeline.has_signal("result_ready") and not _pipeline.is_connected("result_ready", Callable(self, "_on_pipeline_result")):
		_pipeline.connect("result_ready", Callable(self, "_on_pipeline_result"))


func _disconnect_pipeline() -> void:
	if _pipeline == null:
		return
	if _pipeline.has_signal("result_ready") and _pipeline.is_connected("result_ready", Callable(self, "_on_pipeline_result")):
		_pipeline.disconnect("result_ready", Callable(self, "_on_pipeline_result"))


## CP2.2's pipeline connects to `SceneTree.process_frame` in `_init()`; dropping the
## reference alone would leave it polling behind every session (and at engine exit).
func _shutdown_pipeline() -> void:
	if _pipeline != null and is_instance_valid(_pipeline) and _pipeline.has_method("shutdown"):
		_pipeline.call("shutdown")


func _on_pipeline_result(result_revision: int, result: Dictionary) -> void:
	if result_revision < revision:
		return
	_preview_result = result
	planner_state_changed.emit()


# --- snapshot helpers -------------------------------------------------------

## The HUD reads `params` by `StringName` row id, so the snapshot publishes that
## spelling rather than `PlanParams.to_dict()`'s String keys.
func _params_view() -> Dictionary:
	_ensure_plan()
	var plain := plan.params.to_dict()
	var values := {}
	for key in PlanParams.param_keys():
		values[key] = plain.get(String(key))
	values[&"setbacks_front_m"] = plan.params.setbacks_m.x
	values[&"setbacks_side_m"] = plan.params.setbacks_m.y
	values[&"setbacks_rear_m"] = plan.params.setbacks_m.z
	# The active step's own options, so the HUD re-values from one authoritative
	# snapshot. The HUD's spellings ride along as aliases of the same value.
	if _active_module != null:
		for option in _active_module.get_option_specs():
			values[option.id] = option.value
	for alias in STEP_OPTION_ALIASES.keys():
		var source: StringName = STEP_OPTION_ALIASES[alias]
		if values.has(source):
			values[alias] = values[source]
	return values


# --- step surface ------------------------------------------------------------


## The alias-resolved id when `id` names one of the active module's options.
func _step_option_key(id: StringName) -> StringName:
	if _active_module == null:
		return &""
	var alias := StringName(str(STEP_OPTION_ALIASES.get(id, id)))
	return alias if _active_module.owns_option(alias) else &""


## `{category, param}` for the HUD's `zone_<category>_<param>` ids; `{}` otherwise.
func _zone_param_id(id: StringName) -> Dictionary:
	var text := String(id)
	if not text.begins_with("zone_") or text == "zone_category":
		return {}
	var rest := text.substr(5)
	for index in ZoneShapeModule.CATEGORY_NAMES.size():
		var name: String = ZoneShapeModule.CATEGORY_NAMES[index]
		var prefix := name + "_"
		if rest.begins_with(prefix) and rest.length() > prefix.length():
			return {"category": index, "param": StringName(rest.substr(prefix.length()))}
	return {}


func _set_zone_param(info: Dictionary, value: Variant, emit_change: bool) -> bool:
	if _active_module == null or not _active_module.has_method("set_zone_param"):
		return _refuse("Zone parameters are only available on the Zones step.")
	if not bool(_active_module.call("set_zone_param", int(info["category"]), StringName(info["param"]), value)):
		return false
	if emit_change:
		planner_state_changed.emit()
	return true


func _accept_suggestions() -> bool:
	if _active_module == null or not _active_module.has_method("accept_suggestions"):
		return _refuse("There are no entry suggestions on this step.")
	return bool(_active_module.call("accept_suggestions"))


## The active step's options as plain rows; the HUD never has to guess an id.
func _step_options_view() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for option in get_option_specs():
		out.append({
			"id": option.id,
			"label": option.label,
			"kind": option.kind,
			"value": option.value,
			"min_value": option.min_value,
			"max_value": option.max_value,
			"step": option.step,
			"options": Array(option.options),
			"unit": option.unit,
		})
	return out


func _access_suggestions_view() -> Array:
	var out: Array = []
	if _active_module == null or not _active_module.has_method("get_suggestions"):
		return out
	var rows: Variant = _active_module.call("get_suggestions")
	if not rows is Array:
		return out
	for row in rows as Array:
		if row is Dictionary:
			out.append((row as Dictionary).duplicate(true))
	return out


func _context_actions_view() -> Array:
	var out: Array = []
	if _active_module == null:
		return out
	var key := StringName(str(selection.get("key", &"")))
	for row in _active_module.get_context_actions(key):
		if row is Dictionary:
			out.append((row as Dictionary).duplicate(true))
	return out


func _param_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	var ranges := PlanParams.param_ranges()
	var values := _params_view()
	for key in PlanParams.param_keys():
		# `setbacks_m` is a Vector3; the HUD gets the three scalars below.
		if key == &"setbacks_m":
			continue
		specs.append(_spec_for(key, ranges, values))
	for key in [&"setbacks_front_m", &"setbacks_side_m", &"setbacks_rear_m"]:
		specs.append(_spec_for(key, ranges, values))
	return specs


func _spec_for(key: StringName, ranges: Dictionary, values: Dictionary) -> Dictionary:
	var key_text := String(key)
	var kind := &"slider"
	var options: Array = []
	var limits: Variant = ranges.get(key_text, [])
	var min_value := 0.0
	var max_value := 1.0
	var step := 0.1
	var unit := "m" if key_text.ends_with("_m") else ""
	match key:
		&"pattern":
			kind = &"select"
			options.assign(PlanParams.PATTERNS)
		&"garage":
			kind = &"select"
			options.assign(PlanParams.GARAGES)
		&"collector_profile", &"local_profile", &"alley_profile":
			kind = &"select"
			options.assign(_profile_options())
		&"rear_alleys", &"perimeter_street", &"greenway":
			kind = &"toggle"
			unit = ""
		&"seed":
			kind = &"stepper"
			min_value = 0.0
			max_value = 9_999.0
			step = 1.0
			unit = ""
		&"setbacks_front_m", &"setbacks_side_m", &"setbacks_rear_m":
			unit = "m"
	if limits is Array and (limits as Array).size() == 2:
		min_value = float(limits[0])
		max_value = float(limits[1])
	if key == &"curviness":
		step = 0.05
	elif key_text.ends_with("_m"):
		step = 0.1
	return {
		"id": key,
		"label": str(PARAM_LABELS.get(key_text, key_text.capitalize())),
		"kind": kind,
		"value": values.get(key),
		"min_value": min_value,
		"max_value": max_value,
		"step": step,
		"options": options,
		"unit": unit,
	}


func _profile_options() -> Array:
	var table := _profile_table()
	var ids: Array = table.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	return ids


func _patterns() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pattern in PlanParams.PATTERNS:
		out.append({
			"id": pattern,
			"label": String(pattern).capitalize(),
			"preview": PackedVector2Array(),
		})
	return out


func _counts() -> Dictionary:
	var counts := {
		"lots": 0, "homes": 0, "gaps": 0,
		"alley_m": 0.0, "street_m": 0.0, "path_m": 0.0, "area_m2": 0.0,
	}
	var reported: Variant = _preview_result.get("counts")
	if reported is Dictionary:
		for key in (reported as Dictionary).keys():
			counts[key] = (reported as Dictionary)[key]
	if plan != null:
		var polygon := WorldSnapshot.plan_polygon(plan)
		if polygon.size() >= 3:
			counts["area_m2"] = absf(Geom2D.signed_area(polygon))
	return counts


## Preview advisories plus the CP4.1 commit gates, so the review card and `can_commit`
## read one authoritative list (DESIGN.md §9, §11). The gates are cached per preview
## revision: coverage is O(lots²) and must not run once per snapshot key.
func _issues() -> Array:
	var out: Array = []
	var reported: Variant = _preview_result.get("issues")
	if reported is Array:
		out = (reported as Array).duplicate(true)
	out.append_array(_gate_issues())
	return out


func _gate_issues() -> Array:
	if plan == null or not plan.is_closed() or _preview_result.is_empty():
		return []
	if revision == _gate_revision:
		return _gate_issues_cache
	_gate_revision = revision
	_gate_issues_cache = ValidationGates.run(_preview_result, _commit_world())
	return _gate_issues_cache


func _profile_table() -> Dictionary:
	var batch: Object = ServiceLocator.get_service(ROAD_BATCH_KEY)
	if batch != null and batch.has_method("profile_table"):
		var table: Variant = batch.call("profile_table")
		if table is Dictionary and not (table as Dictionary).is_empty():
			return table
	return DEFAULT_PROFILE_TABLE.duplicate(true)


func _terrain_grid() -> Dictionary:
	var bounds := _plan_bounds()
	var live_revision := TerrainService.get_revision()
	if not _terrain_grid_data.is_empty() and _terrain_rect == bounds and _terrain_service_revision == live_revision:
		return _terrain_grid_data
	var heights := TerrainService.sample_height_grid(bounds, TERRAIN_STEP_M)
	_terrain_rect = bounds
	_terrain_service_revision = live_revision
	_terrain_grid_data = {"rect": bounds, "step": TERRAIN_STEP_M, "heights": heights}
	return _terrain_grid_data


func _plan_bounds() -> Rect2:
	var points := PackedVector2Array()
	if plan != null:
		points = WorldSnapshot.plan_polygon(plan)
		if points.is_empty():
			for edge in plan.edges:
				if edge != null:
					points.append(edge.start)
					points.append(edge.end)
	if points.is_empty():
		return Rect2(Vector2(-BOUNDS_MARGIN_M, -BOUNDS_MARGIN_M), Vector2(BOUNDS_MARGIN_M, BOUNDS_MARGIN_M) * 2.0)
	var bounds := Rect2(points[0], Vector2.ZERO)
	for index in range(1, points.size()):
		bounds = bounds.expand(points[index])
	return bounds.grow(BOUNDS_MARGIN_M)


func _tool_kind(name: String) -> int:
	match name:
		"toggle":
			return ToolOption.Kind.TOGGLE
		"select":
			return ToolOption.Kind.SELECT
		"stepper":
			return ToolOption.Kind.STEPPER
		"button":
			return ToolOption.Kind.BUTTON
	return ToolOption.Kind.SLIDER
