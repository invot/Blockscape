class_name MassingPlan
extends RefCounted
## BC3.5 — the public seam for complex massing: curves, split levels, access,
## per-story height and linked story stacks.
##
## A plan is pure value data:
##   {version: int, title: String,
##    stories: [{story_id, height, stack_id}],
##    curves: [MassingCurve rows],
##    platforms: [MassingLevels rows],
##    access: [MassingAccess rows]}
##
## The plan owns no draft, no Studio, no wall or roof builder and no money sink.
## `evaluate()` derives base elevations, resolves platforms and access, exports the
## curves as FacadeRuns extra runs, and returns issues in the shared shape
## `{code, severity, reason, target_id}`. Every edit returns a change set:
##   {ok, blocking, plan, changes, intents, issues, scope, dirty, atomic, gesture}
## `changes` is ordered and each value change carries its `previous`; every
## envelope also carries `before`, so apply_changes() then revert_changes() (or a
## stored before/after pair) restores the input exactly. `intents` is the frozen
## ExteriorDraft intent list; the Studio dispatcher applies it inside one gesture,
## so a linked stack edit is one undo entry. Plan-only edits (curves, platforms,
## access, stack grouping) have no draft intent: the Studio keeps the envelope's
## `before`/`plan` in MassingHistory instead.
##
## Persistence is primitive-only through to_dict()/from_dict(); Feature rows are
## plain dictionaries, not Resources, so they fit BuildingBlueprint.authoring.
## read_plan() keeps the load issues; from_feature()/from_dict() answer the plan
## only, so a loader that needs the blocking state calls read_plan().

const VERSION := 1
const BUCKET_CURVES := "curves"
const BUCKET_PLATFORMS := "platforms"
const BUCKET_ACCESS := "access"
const BUCKETS: Array[String] = [BUCKET_CURVES, BUCKET_PLATFORMS, BUCKET_ACCESS]

const OP_ADD_OBJECT := &"add_story_object"
const OP_SET_OBJECT := &"set_story_object"
const OP_REMOVE_OBJECT := &"remove_story_object"

const GESTURE := &"massing_linked_stack"
const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"
const ISSUE_FEATURE_ORPHANED := &"massing_feature_orphaned"
const ISSUE_DUPLICATE_OBJECT := &"massing_duplicate_object"
const ISSUE_UNKNOWN_OBJECT := &"massing_unknown_object"
const ISSUE_UNKNOWN_PLATFORM := &"massing_unknown_platform"
const ISSUE_OBJECT_UNCHANGED := &"massing_object_unchanged"


# --- loading -----------------------------------------------------------------


static func blank(story_rows: Array = []) -> Dictionary:
	return from_stories(story_rows)["plan"]


## Build a plan from draft story rows and the authored feature buckets. A story
## row needs only `story_id` and `height`; `stack_id`, when absent, makes the
## story its own stack. Feature rows keep their own ids and geometry.
static func from_stories(story_rows: Array, features: Dictionary = {}) -> Dictionary:
	var loaded := MassingStack.from_story_rows(story_rows)
	var plan := _empty_plan()
	plan["stories"] = loaded["stories"]
	var issues: Array[Dictionary] = []
	for issue in loaded["issues"] as Array:
		issues.append((issue as Dictionary).duplicate(true))
	var curves := MassingCurve.normalize_many(features.get(BUCKET_CURVES, []), {})
	for issue in curves["issues"] as Array:
		issues.append((issue as Dictionary).duplicate(true))
	plan[BUCKET_CURVES] = curves["curves"]
	var platforms := _load_platforms(features.get(BUCKET_PLATFORMS, []), issues)
	plan[BUCKET_PLATFORMS] = platforms
	var access := _load_access(features.get(BUCKET_ACCESS, []), issues)
	plan[BUCKET_ACCESS] = access
	return {"plan": plan, "issues": issues, "blocking": _has_blocking(issues)}


## Read any plan-shaped value, with its issues. Malformed rows are skipped and
## a missing bucket is created empty. Never half-loads a single row. Named
## read_plan(), not load(): `load()` is Godot's resource loader.
static func read_plan(value: Variant) -> Dictionary:
	if not (value is Dictionary):
		var empty := _empty_plan()
		return {
			"plan": empty,
			"issues": [_issue(&"massing_bad_plan", SEVERITY_BLOCKING,
				"A massing plan must be a value record.", &"")],
			"blocking": true,
		}
	var source: Dictionary = value
	var stories := MassingStack.normalize_stories(source.get("stories", []))
	var features := {}
	for bucket in BUCKETS:
		features[bucket] = source.get(bucket, [])
	var result := from_stories(stories, features)
	var plan: Dictionary = result["plan"]
	plan["title"] = str(source.get("title", "Massing"))
	plan["version"] = VERSION
	return result


static func normalize(value: Variant) -> Dictionary:
	var result := read_plan(value)
	if (result["plan"] as Dictionary).is_empty():
		return {}
	return (result["plan"] as Dictionary).duplicate(true)


# --- evaluation --------------------------------------------------------------


## Derive everything the Studio needs from the plan value. `context` may carry
## `ground_y` (default 0.0), `max_run` (ramp reach), and `before` (a plan, for a
## dirty-span comparison). No scene tree, no treasury, no mutation.
static func evaluate(plan: Dictionary, context: Dictionary = {}) -> Dictionary:
	var loaded := read_plan(plan)
	var safe: Dictionary = loaded["plan"]
	var issues: Array[Dictionary] = []
	for raw in loaded["issues"] as Array:
		if raw is Dictionary:
			issues.append((raw as Dictionary).duplicate(true))
	var ground_y := _number(context.get("ground_y", 0.0), 0.0)
	var stack_view := MassingStack.evaluate(safe["stories"])
	for issue in stack_view["issues"] as Array:
		issues.append((issue as Dictionary).duplicate(true))
	var story_ids: Dictionary = {}
	var story_index_by_id: Dictionary = {}
	var levels: Array[Dictionary] = stack_view["levels"]
	for row in levels:
		story_ids[String(row["story_id"])] = true
		story_index_by_id[String(row["story_id"])] = int(row["index"])
	var story_bases := MassingStack.base_elevations_map(safe["stories"])

	var curves: Array[Dictionary] = []
	var extra_runs: Array[Dictionary] = []
	var curve_area := 0.0
	for raw in safe[BUCKET_CURVES] as Array:
		if not (raw is Dictionary):
			continue
		var curve: Dictionary = raw
		var story_key := String(curve.get("story_id", ""))
		if not story_ids.has(story_key):
			_add_issue(issues, ISSUE_FEATURE_ORPHANED, SEVERITY_BLOCKING,
				"A curved wall belongs to a story that is no longer in the plan.",
				StringName(str(curve.get("curve_id", &""))))
			continue
		curves.append(curve)
		var base := float(story_bases.get(story_key, 0.0))
		extra_runs.append(MassingCurve.to_extra_run(curve, base))
		curve_area += MassingCurve.length(curve) * float(curve.get("height", 0.0))

	var platform_rows: Array = []
	for raw in safe[BUCKET_PLATFORMS] as Array:
		if raw is Dictionary and story_ids.has(String((raw as Dictionary).get("story_id", ""))):
			platform_rows.append(raw)
		elif raw is Dictionary:
			_add_issue(issues, ISSUE_FEATURE_ORPHANED, SEVERITY_BLOCKING,
				"A split-level pad belongs to a story that is no longer in the plan.",
				StringName(str((raw as Dictionary).get("platform_id", &""))))
	var level_view := MassingLevels.evaluate_all(platform_rows, story_bases, ground_y, story_index_by_id)
	for issue in level_view["issues"] as Array:
		issues.append((issue as Dictionary).duplicate(true))

	var access_view := MassingAccess.resolve_all(
		safe[BUCKET_ACCESS],
		level_view["platforms"],
		ground_y,
		{"max_run": context.get("max_run", MassingAccess.DEFAULT_MAX_RUN)}
	)
	for issue in access_view["issues"] as Array:
		issues.append((issue as Dictionary).duplicate(true))

	var blocking := _has_blocking(issues)
	var dirty: Dictionary = {"spans": [], "count": 0, "story_ids": [], "codes": []}
	var before: Variant = context.get("before", null)
	if before is Dictionary:
		dirty = MassingStack.diff(MassingStack.normalize_stories((before as Dictionary).get("stories", [])),
			safe["stories"])
	var cost_items: Array[Dictionary] = []
	for raw in level_view["cost_items"] as Array:
		if raw is Dictionary:
			cost_items.append((raw as Dictionary).duplicate(true))
	var massing_cents := int(level_view["cost_cents"])
	return {
		"version": VERSION,
		"ok": not blocking,
		"blocking": blocking,
		"plan": safe,
		"stories": safe["stories"],
		"stacks": stack_view["stacks"],
		"levels": levels,
		"curves": curves,
		"extra_runs": extra_runs,
		"platforms": level_view["platforms"],
		"access": access_view["access"],
		"walk_surfaces": access_view["walk_surfaces"],
		"issues": issues,
		"dirty": dirty,
		"cost_items": cost_items,
		"massing_cents": massing_cents,
		"quantities": {
			"story_count": safe["stories"].size(),
			"stack_count": (stack_view["stacks"] as Array).size(),
			"curve_count": curves.size(),
			"curve_wall_area_m2": curve_area,
			"platform_count": int(level_view["quantities"].get("platform_count", 0)),
			"platform_area_m2": float(level_view["quantities"].get("area_m2", 0.0)),
			"skirt_area_m2": float(level_view["quantities"].get("skirt_area_m2", 0.0)),
			"access_count": (access_view["access"] as Array).size(),
			"total_height_m": MassingStack.total_height(safe["stories"]),
		},
	}


## A snapshot fragment for the shared editor snapshot. It never writes the whole
## `estimated_cents`: BC4.2 adds `massing_cents` to the building quote.
static func snapshot_fragment(plan: Dictionary, context: Dictionary = {}) -> Dictionary:
	var evaluated := evaluate(plan, context)
	return {
		"catalog": {String(MassingCatalog.TAB_STRUCTURE): MassingCatalog.catalog_rows()},
		"stories": _snapshot_stories(evaluated),
		"stacks": evaluated["stacks"],
		"levels": evaluated["levels"],
		"issues": evaluated["issues"],
		"massing_cents": evaluated["massing_cents"],
		"cost_items": evaluated["cost_items"],
		"quantities": evaluated["quantities"],
		"dirty": evaluated["dirty"],
	}


static func _snapshot_stories(evaluated: Dictionary) -> Array[Dictionary]:
	var count_by_stack: Dictionary = {}
	for raw in evaluated["stacks"] as Array:
		if raw is Dictionary:
			count_by_stack[String((raw as Dictionary)["stack_id"])] = int((raw as Dictionary)["count"])
	var out: Array[Dictionary] = []
	for raw in evaluated["levels"] as Array:
		var level: Dictionary = raw
		var stack_id := StringName(str(level["stack_id"]))
		out.append({
			"story_id": level["story_id"],
			"index": int(level["index"]),
			"label": "Story %d" % (int(level["index"]) + 1),
			"height": float(level["height"]),
			"height_m": float(level["height"]),
			"elevation": float(level["base_y"]),
			"base_y": float(level["base_y"]),
			"top_y": float(level["top_y"]),
			"stack_id": stack_id,
			"stack_size": int(count_by_stack.get(String(stack_id), 1)),
			"linked": int(count_by_stack.get(String(stack_id), 1)) > 1,
		})
	return out


# --- stack edits -------------------------------------------------------------


static func set_story_height(
	plan: Dictionary,
	story_id: StringName,
	height: float,
	propagate: bool = true
) -> Dictionary:
	var safe := normalize(plan)
	var result := MassingStack.set_height(safe["stories"], story_id, height, propagate)
	return _change_result(safe, result)


static func link_range(
	plan: Dictionary,
	story_id: StringName,
	count: int,
	include_below: bool = false,
	stack_id: StringName = &""
) -> Dictionary:
	var safe := normalize(plan)
	var start_id := story_id
	if include_below:
		var index := MassingStack.find_index(safe["stories"], story_id)
		if index > 0:
			start_id = StringName(str(safe["stories"][index - 1]["story_id"]))
	var wanted := maxi(count, MassingStack.MIN_LINK)
	var result := MassingStack.link_range(safe["stories"], start_id, wanted, stack_id)
	return _change_result(safe, result)


## Insert a story above `above_story_id`. The plan and the draft must share ONE
## story id. Leave `new_story_id` empty and the plan takes the id the draft will
## mint next; the dispatcher then applies the returned add_story intent at once,
## before any other story id is minted, and checks it against the draft's active
## story. Pass the id explicitly only when the draft already owns that story;
## the envelope then carries only the height intent, never a second add_story.
static func insert_story(
	plan: Dictionary,
	above_story_id: StringName,
	new_story_id: StringName = &"",
	height: float = MassingStack.DEFAULT_STORY_HEIGHT,
	link_to_above: bool = true
) -> Dictionary:
	var safe := normalize(plan)
	var minted := String(new_story_id).is_empty()
	var resolved_id := new_story_id
	if minted:
		resolved_id = next_draft_story_id()
	var result := MassingStack.insert(safe["stories"], above_story_id, resolved_id, height, link_to_above)
	var envelope := _change_result(safe, result)
	if not minted:
		var kept: Array[Dictionary] = []
		for raw in envelope["intents"] as Array:
			var intent: Dictionary = raw
			if StringName(str(intent.get("action", &""))) == &"add_story":
				continue
			kept.append(intent)
		envelope["intents"] = kept
	return envelope


## The id ExteriorDraft.add_story() will mint next. Peeked, not consumed, so the
## plan and the draft never diverge on who owns the new story.
static func next_draft_story_id() -> StringName:
	var table := Ids.snapshot()
	var minted := Ids.next(&"story")
	Ids.restore(table)
	return minted


static func detach_story(plan: Dictionary, story_id: StringName, new_stack_id: StringName = &"") -> Dictionary:
	var safe := normalize(plan)
	var result := MassingStack.detach(safe["stories"], story_id, new_stack_id)
	return _change_result(safe, result)


## Remove a story and every curve, platform and access anchor that belonged to
## it. The removal is one change set, so an undo brings the objects back with
## their ids, indices and geometry.
static func remove_story(plan: Dictionary, story_id: StringName) -> Dictionary:
	var safe := normalize(plan)
	var result := MassingStack.remove(safe["stories"], story_id)
	if not bool(result["ok"]):
		return _change_result(safe, result)
	var changes: Array[Dictionary] = []
	for raw in result["changes"] as Array:
		changes.append((raw as Dictionary).duplicate(true))
	for bucket in BUCKETS:
		var rows: Array = safe[bucket]
		for index in rows.size():
			var row: Dictionary = rows[index]
			if StringName(str(row.get("story_id", ""))) != story_id:
				continue
			var object_id := _object_id(row, bucket)
			changes.append({
				"op": OP_REMOVE_OBJECT,
				"bucket": bucket,
				"id": object_id,
				"row": row.duplicate(true),
				"index": index,
			})
	if changes.size() == (result["changes"] as Array).size():
		return _change_result(safe, result)
	var after := apply_changes(safe, changes)
	var issues: Array[Dictionary] = []
	for raw in result["issues"] as Array:
		issues.append((raw as Dictionary).duplicate(true))
	var scope: Array[StringName] = [story_id]
	return _changes_result(safe, after, changes, issues, scope)


static func stories_of(plan: Dictionary) -> Array[Dictionary]:
	return MassingStack.normalize_stories(normalize(plan).get("stories", []))


static func base_elevations(plan: Dictionary) -> Array[Dictionary]:
	return MassingStack.base_elevations(stories_of(plan))


static func linked_scope(plan: Dictionary, story_id: StringName) -> Array[StringName]:
	return MassingStack.scope(stories_of(plan), story_id)


# --- curve edits -------------------------------------------------------------


static func add_curve(plan: Dictionary, row: Dictionary) -> Dictionary:
	var safe := normalize(plan)
	var evaluated := MassingCurve.evaluate(row, {})
	if not bool(evaluated["ok"]):
		return _refused(safe, evaluated["issues"])
	var curve: Dictionary = evaluated["curve"]
	var issues: Array[Dictionary] = []
	for issue in evaluated["issues"] as Array:
		issues.append((issue as Dictionary).duplicate(true))
	if MassingStack.find_index(safe["stories"], StringName(str(curve["story_id"]))) < 0:
		_add_issue(issues, ISSUE_FEATURE_ORPHANED, SEVERITY_BLOCKING,
			"A curved wall needs a story in the plan.", StringName(str(curve["curve_id"])))
		return _refused(safe, issues)
	if _find_object(safe[BUCKET_CURVES], StringName(str(curve["curve_id"])), BUCKET_CURVES) >= 0:
		_add_issue(issues, ISSUE_DUPLICATE_OBJECT, SEVERITY_BLOCKING,
			"Two curved walls share the id %s." % String(curve["curve_id"]), StringName(str(curve["curve_id"])))
		return _refused(safe, issues)
	var change := {
		"op": OP_ADD_OBJECT,
		"bucket": BUCKET_CURVES,
		"id": StringName(str(curve["curve_id"])),
		"row": curve,
		"index": (safe[BUCKET_CURVES] as Array).size(),
	}
	var after := apply_changes(safe, [change])
	return _changes_result(safe, after, [change], issues, [StringName(str(curve["curve_id"]))])


static func edit_curve(
	plan: Dictionary,
	curve_id: StringName,
	handle: StringName,
	point: Vector2
) -> Dictionary:
	var safe := normalize(plan)
	var index := _find_object(safe[BUCKET_CURVES], curve_id, BUCKET_CURVES)
	if index < 0:
		return _unknown_object(safe, curve_id, ISSUE_UNKNOWN_OBJECT)
	var previous: Dictionary = (safe[BUCKET_CURVES] as Array)[index]
	var dragged := MassingCurve.drag(previous, handle, point, {})
	var issues: Array[Dictionary] = []
	for issue in dragged["issues"] as Array:
		issues.append((issue as Dictionary).duplicate(true))
	if not bool(dragged["ok"]):
		return _refused(safe, issues)
	var next: Dictionary = dragged["curve"]
	if _rows_equal(previous, next):
		_add_issue(issues, ISSUE_OBJECT_UNCHANGED, SEVERITY_ADVISORY,
			"The handle did not move the curve.", curve_id)
		return _changes_result(safe, safe, [], issues, [curve_id])
	var change := {
		"op": OP_SET_OBJECT,
		"bucket": BUCKET_CURVES,
		"id": curve_id,
		"row": next,
		"previous": previous.duplicate(true),
	}
	var after := apply_changes(safe, [change])
	return _changes_result(safe, after, [change], issues, [curve_id])


static func remove_curve(plan: Dictionary, curve_id: StringName) -> Dictionary:
	return _remove_object(plan, BUCKET_CURVES, curve_id)


# --- level edits -------------------------------------------------------------


static func add_platform(
	plan: Dictionary,
	story_id: StringName,
	rect: Rect2,
	offset: float = MassingLevels.DEFAULT_LIFT,
	options: Dictionary = {}
) -> Dictionary:
	var safe := normalize(plan)
	var row := MassingLevels.make(story_id, rect, offset, options)
	var issues: Array[Dictionary] = []
	if row.is_empty():
		_add_issue(issues, MassingLevels.ISSUE_TOO_SMALL, SEVERITY_BLOCKING,
			"A split-level pad needs a plan rectangle and a story.", &"")
		return _refused(safe, issues)
	if MassingStack.find_index(safe["stories"], story_id) < 0:
		_add_issue(issues, ISSUE_FEATURE_ORPHANED, SEVERITY_BLOCKING,
			"A split-level pad needs a story in the plan.", StringName(str(row["platform_id"])))
		return _refused(safe, issues)
	if _find_object(safe[BUCKET_PLATFORMS], StringName(str(row["platform_id"])), BUCKET_PLATFORMS) >= 0:
		_add_issue(issues, ISSUE_DUPLICATE_OBJECT, SEVERITY_BLOCKING,
			"Two split-level pads share the id %s." % String(row["platform_id"]),
			StringName(str(row["platform_id"])))
		return _refused(safe, issues)
	var solved := MassingLevels.evaluate(row, 0.0, 0.0, {})
	if not bool(solved["ok"]):
		return _refused(safe, solved["issues"])
	var change := {
		"op": OP_ADD_OBJECT,
		"bucket": BUCKET_PLATFORMS,
		"id": StringName(str(row["platform_id"])),
		"row": row,
		"index": (safe[BUCKET_PLATFORMS] as Array).size(),
	}
	var after := apply_changes(safe, [change])
	return _changes_result(safe, after, [change], issues, [StringName(str(row["platform_id"]))])


## Change a pad's offset (in 0.2 m steps), rectangle or skirt flag.
static func edit_platform(plan: Dictionary, platform_id: StringName, values: Dictionary) -> Dictionary:
	var safe := normalize(plan)
	var index := _find_object(safe[BUCKET_PLATFORMS], platform_id, BUCKET_PLATFORMS)
	if index < 0:
		return _unknown_object(safe, platform_id, ISSUE_UNKNOWN_PLATFORM)
	var previous: Dictionary = (safe[BUCKET_PLATFORMS] as Array)[index]
	var next := previous.duplicate(true)
	if values.has("rect") and values["rect"] is Rect2:
		next["rect"] = (values["rect"] as Rect2).abs()
	if values.has("offset_m") or values.has("level_steps"):
		var steps := int(_number(values.get("level_steps", 0.0), 0.0)) if values.has("level_steps") \
			else MassingGeom.level_steps(_number(values.get("offset_m", 0.0), 0.0))
		next["level_steps"] = clampi(steps, MassingGeom.LEVEL_MIN_STEPS, MassingGeom.LEVEL_MAX_STEPS)
	if values.has("skirt"):
		next["skirt"] = bool(values["skirt"])
	if values.has("skirt_thickness"):
		next["skirt_thickness"] = clampf(
			_number(values["skirt_thickness"], MassingLevels.SKIRT_THICKNESS),
			MassingLevels.MIN_SKIRT_THICKNESS, MassingLevels.MAX_SKIRT_THICKNESS
		)
	var solved := MassingLevels.evaluate(next, 0.0, 0.0, {})
	var issues: Array[Dictionary] = []
	for issue in solved["issues"] as Array:
		issues.append((issue as Dictionary).duplicate(true))
	if not bool(solved["ok"]):
		return _refused(safe, issues)
	var normalized: Dictionary = solved["platform"]
	normalized.erase("offset_m")
	normalized.erase("base_y")
	normalized.erase("top_y")
	normalized.erase("parts")
	if _rows_equal(previous, normalized):
		return _changes_result(safe, safe, [], issues, [platform_id])
	var change := {
		"op": OP_SET_OBJECT,
		"bucket": BUCKET_PLATFORMS,
		"id": platform_id,
		"row": normalized,
		"previous": previous.duplicate(true),
	}
	var after := apply_changes(safe, [change])
	return _changes_result(safe, after, [change], issues, [platform_id])


## Remove a pad and every access anchor on it. The returned plan is the applied
## result, not the input: the pad and its anchors really leave the envelope.
static func remove_platform(plan: Dictionary, platform_id: StringName) -> Dictionary:
	var safe := normalize(plan)
	var index := _find_object(safe[BUCKET_PLATFORMS], platform_id, BUCKET_PLATFORMS)
	if index < 0:
		return _unknown_object(safe, platform_id, ISSUE_UNKNOWN_PLATFORM)
	var changes: Array[Dictionary] = [{
		"op": OP_REMOVE_OBJECT,
		"bucket": BUCKET_PLATFORMS,
		"id": platform_id,
		"row": (safe[BUCKET_PLATFORMS] as Array)[index].duplicate(true),
		"index": index,
	}]
	var access_rows: Array = safe[BUCKET_ACCESS]
	for access_index in access_rows.size():
		var row: Dictionary = access_rows[access_index]
		if StringName(str(row.get("platform_id", ""))) != platform_id:
			continue
		changes.append({
			"op": OP_REMOVE_OBJECT,
			"bucket": BUCKET_ACCESS,
			"id": StringName(str(row["access_id"])),
			"row": row.duplicate(true),
			"index": access_index,
		})
	var after := apply_changes(safe, changes)
	return _changes_result(safe, after, changes, [], [platform_id])


# --- access edits ------------------------------------------------------------


static func add_access(
	plan: Dictionary,
	platform_id: StringName,
	kind: StringName = MassingAccess.KIND_STAIR,
	side: int = MassingGeom.SIDE_SOUTH,
	t: float = 0.5,
	options: Dictionary = {}
) -> Dictionary:
	var safe := normalize(plan)
	var index := _find_object(safe[BUCKET_PLATFORMS], platform_id, BUCKET_PLATFORMS)
	if index < 0:
		return _unknown_object(safe, platform_id, ISSUE_UNKNOWN_PLATFORM)
	var platform: Dictionary = (safe[BUCKET_PLATFORMS] as Array)[index]
	var row := MassingAccess.make(platform_id, StringName(str(platform.get("story_id", ""))), kind, side, t, options)
	if _find_object(safe[BUCKET_ACCESS], StringName(str(row["access_id"])), BUCKET_ACCESS) >= 0:
		var duplicate_issues: Array[Dictionary] = []
		_add_issue(duplicate_issues, ISSUE_DUPLICATE_OBJECT, SEVERITY_BLOCKING,
			"Two access anchors share the id %s." % String(row["access_id"]),
			StringName(str(row["access_id"])))
		return _refused(safe, duplicate_issues)
	var change := {
		"op": OP_ADD_OBJECT,
		"bucket": BUCKET_ACCESS,
		"id": StringName(str(row["access_id"])),
		"row": row,
		"index": (safe[BUCKET_ACCESS] as Array).size(),
	}
	var after := apply_changes(safe, [change])
	return _changes_result(safe, after, [change], [], [StringName(str(row["access_id"]))])


static func edit_access(plan: Dictionary, access_id: StringName, values: Dictionary) -> Dictionary:
	var safe := normalize(plan)
	var index := _find_object(safe[BUCKET_ACCESS], access_id, BUCKET_ACCESS)
	if index < 0:
		return _unknown_object(safe, access_id, ISSUE_UNKNOWN_OBJECT)
	var previous: Dictionary = (safe[BUCKET_ACCESS] as Array)[index]
	var next := previous.duplicate(true)
	for key in ["kind", "side", "t", "width", "max_riser", "tread"]:
		if values.has(key):
			next[key] = values[key]
	var normalized := MassingAccess.normalize(next, {})
	var issues: Array[Dictionary] = []
	if normalized.is_empty():
		_add_issue(issues, MassingAccess.ISSUE_BAD_ROW, SEVERITY_BLOCKING,
			"That access anchor is not valid.", access_id)
		return _refused(safe, issues)
	if _rows_equal(previous, normalized):
		return _changes_result(safe, safe, [], issues, [access_id])
	var change := {
		"op": OP_SET_OBJECT,
		"bucket": BUCKET_ACCESS,
		"id": access_id,
		"row": normalized,
		"previous": previous.duplicate(true),
	}
	var after := apply_changes(safe, [change])
	return _changes_result(safe, after, [change], issues, [access_id])


static func remove_access(plan: Dictionary, access_id: StringName) -> Dictionary:
	return _remove_object(plan, BUCKET_ACCESS, access_id)


# --- change application ------------------------------------------------------


## Apply an ordered change set to a plan. Stack changes go through
## MassingStack.apply_changes(); object changes add, replace or remove one row of
## one bucket. Pure: the input plan is not mutated.
static func apply_changes(plan: Dictionary, changes: Array) -> Dictionary:
	var safe := normalize(plan)
	var stack_changes: Array[Dictionary] = []
	var object_changes: Array[Dictionary] = []
	for raw in changes:
		if not (raw is Dictionary):
			continue
		var change: Dictionary = raw
		if _is_stack_op(StringName(str(change.get("op", "")))):
			stack_changes.append(change)
		else:
			object_changes.append(change)
	var out := safe.duplicate(true)
	out["stories"] = MassingStack.apply_changes(safe["stories"], stack_changes)
	for change in object_changes:
		_apply_object(out, change, false)
	return out


## Undo a change set exactly, newest change first. Every value change carries its
## `previous`, so the restored plan has the same fingerprint as the input.
static func revert_changes(plan: Dictionary, changes: Array) -> Dictionary:
	var safe := normalize(plan)
	var stack_changes: Array[Dictionary] = []
	var object_changes: Array[Dictionary] = []
	for raw in changes:
		if not (raw is Dictionary):
			continue
		var change: Dictionary = raw
		if _is_stack_op(StringName(str(change.get("op", "")))):
			stack_changes.append(change)
		else:
			object_changes.append(change)
	var out := safe.duplicate(true)
	out["stories"] = MassingStack.revert_changes(safe["stories"], stack_changes)
	# A removed object goes back at its recorded index, oldest removal first, so
	# two removed rows of one bucket keep their original order. Other reversals
	# run newest first, so a chain of edits on one id unwinds correctly.
	for change in object_changes:
		if StringName(str(change.get("op", ""))) == OP_REMOVE_OBJECT:
			_apply_object(out, change, true)
	var index := object_changes.size() - 1
	while index >= 0:
		if StringName(str(object_changes[index].get("op", ""))) != OP_REMOVE_OBJECT:
			_apply_object(out, object_changes[index], true)
		index -= 1
	return out


## The frozen ExteriorDraft intents for a change set, in order. Curve, platform
## and access changes are plan data; the dispatcher keeps the envelope's
## before/plan in MassingHistory instead. Height, insert and remove changes
## reach the draft through these intents, so the whole set is one undo entry.
static func draft_intents(changes: Array) -> Array[Dictionary]:
	var stack_changes: Array[Dictionary] = []
	for raw in changes:
		if raw is Dictionary and _is_stack_op(StringName(str((raw as Dictionary).get("op", "")))):
			stack_changes.append(raw as Dictionary)
	return MassingStack.draft_intents(stack_changes)


# --- persistence -------------------------------------------------------------


static func to_dict(plan: Dictionary) -> Dictionary:
	var safe := normalize(plan)
	var stories: Array = []
	for row in safe["stories"] as Array:
		var story: Dictionary = row
		stories.append({
			"story_id": String(story["story_id"]),
			"height": float(story["height"]),
			"stack_id": String(story["stack_id"]),
		})
	var curves: Array = []
	for raw in safe[BUCKET_CURVES] as Array:
		if raw is Dictionary:
			curves.append(_curve_to_dict(raw as Dictionary))
	var platforms: Array = []
	for raw in safe[BUCKET_PLATFORMS] as Array:
		if raw is Dictionary:
			platforms.append(_platform_to_dict(raw as Dictionary))
	var access: Array = []
	for raw in safe[BUCKET_ACCESS] as Array:
		if raw is Dictionary:
			access.append(_access_to_dict(raw as Dictionary))
	return {
		"version": VERSION,
		"title": str(safe.get("title", "Massing")),
		"stories": stories,
		"curves": curves,
		"platforms": platforms,
		"access": access,
	}


## JSON-safe change rows for a Studio undo record. The live rows keep Rect2,
## Vector2 and StringName; this form stores arrays and Strings, and
## changes_from_dict() restores the typed values apply_changes() expects.
static func changes_to_dict(changes: Array) -> Array:
	var out: Array = _primitive_changes(changes)
	return out


static func changes_from_dict(rows: Array) -> Array:
	var out: Array = _typed_changes(rows, "")
	return out


static func from_dict(value: Variant) -> Dictionary:
	var loaded := read_plan(value)
	return (loaded["plan"] as Dictionary).duplicate(true)


## Store the plan in a `features.massing` slot. A dictionary, not an array: the
## plan is one authored record, unlike a list of pieces.
static func to_feature(plan: Dictionary) -> Dictionary:
	return to_dict(plan)


static func from_feature(value: Variant) -> Dictionary:
	return from_dict(value)


static func fingerprint(plan: Dictionary) -> int:
	return hash(var_to_bytes(_canonical(to_dict(plan))))


static func same(a: Dictionary, b: Dictionary) -> bool:
	return fingerprint(a) == fingerprint(b)


static func _curve_to_dict(curve: Dictionary) -> Dictionary:
	var a: Vector2 = curve.get("a", Vector2.ZERO)
	var b: Vector2 = curve.get("b", Vector2.ZERO)
	var out := {
		"curve_id": String(curve.get("curve_id", "")),
		"story_id": String(curve.get("story_id", "")),
		"source_id": String(curve.get("source_id", "")),
		"source_kind": String(curve.get("source_kind", MassingCurve.KIND_CURVE)),
		"a": [a.x, a.y],
		"b": [b.x, b.y],
		"bulge": float(curve.get("bulge", 0.0)),
		"height": float(curve.get("height", 3.0)),
		"thickness": float(curve.get("thickness", 0.2)),
		"segments": int(curve.get("segments", MassingCurve.DEFAULT_SEGMENTS)),
		"original_edge": MassingCurve.original_edge(curve),
	}
	return out


static func _platform_to_dict(row: Dictionary) -> Dictionary:
	var rect: Rect2 = row.get("rect", Rect2())
	return {
		"platform_id": String(row.get("platform_id", "")),
		"story_id": String(row.get("story_id", "")),
		"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"level_steps": int(row.get("level_steps", 0)),
		"skirt": bool(row.get("skirt", true)),
		"skirt_thickness": float(row.get("skirt_thickness", MassingLevels.SKIRT_THICKNESS)),
	}


static func _access_to_dict(row: Dictionary) -> Dictionary:
	return {
		"access_id": String(row.get("access_id", "")),
		"platform_id": String(row.get("platform_id", "")),
		"story_id": String(row.get("story_id", "")),
		"kind": String(row.get("kind", MassingAccess.KIND_STAIR)),
		"side": int(row.get("side", MassingGeom.SIDE_SOUTH)),
		"t": float(row.get("t", 0.5)),
		"width": float(row.get("width", MassingAccess.DEFAULT_WIDTH)),
		"max_riser": float(row.get("max_riser", MassingAccess.DEFAULT_MAX_RISER)),
		"tread": float(row.get("tread", MassingAccess.DEFAULT_TREAD)),
	}


# --- internals ---------------------------------------------------------------


static func _empty_plan() -> Dictionary:
	var stories: Array[Dictionary] = []
	var curves: Array = []
	var platforms: Array = []
	var access: Array = []
	return {
		"version": VERSION,
		"title": "Massing",
		"stories": stories,
		"curves": curves,
		"platforms": platforms,
		"access": access,
	}


static func _load_platforms(value: Variant, issues: Array[Dictionary]) -> Array:
	var out: Array = []
	if not (value is Array):
		return out
	var seen: Dictionary = {}
	for raw in value as Array:
		var row := MassingLevels.normalize(raw, {})
		if row.is_empty():
			_add_issue(issues, MassingLevels.ISSUE_BAD_ROW, SEVERITY_BLOCKING,
				"A split-level row is not valid and was skipped.",
				StringName(str((raw as Dictionary).get("platform_id", ""))) if raw is Dictionary else &"")
			continue
		var platform_id := StringName(str(row["platform_id"]))
		if seen.has(platform_id):
			_add_issue(issues, ISSUE_DUPLICATE_OBJECT, SEVERITY_BLOCKING,
				"Two split-level pads share the id %s; the later one was skipped." % String(platform_id),
				platform_id)
			continue
		seen[platform_id] = true
		out.append(row)
	return out


static func _load_access(value: Variant, issues: Array[Dictionary]) -> Array:
	var out: Array = []
	if not (value is Array):
		return out
	var seen: Dictionary = {}
	for raw in value as Array:
		var row := MassingAccess.normalize(raw, {})
		if row.is_empty():
			_add_issue(issues, MassingAccess.ISSUE_BAD_ROW, SEVERITY_BLOCKING,
				"An access anchor is not valid and was skipped.",
				StringName(str((raw as Dictionary).get("access_id", ""))) if raw is Dictionary else &"")
			continue
		var access_id := StringName(str(row["access_id"]))
		if seen.has(access_id):
			_add_issue(issues, ISSUE_DUPLICATE_OBJECT, SEVERITY_BLOCKING,
				"Two access anchors share the id %s; the later one was skipped." % String(access_id),
				access_id)
			continue
		seen[access_id] = true
		out.append(row)
	return out


static func _change_result(safe: Dictionary, result: Dictionary) -> Dictionary:
	var after: Dictionary = safe.duplicate(true)
	var raw_stories: Variant = result.get("stories", null)
	if raw_stories is Array:
		after["stories"] = MassingStack.normalize_stories(raw_stories)
	var changes: Array[Dictionary] = []
	for raw in result.get("changes", []) as Array:
		if raw is Dictionary:
			changes.append((raw as Dictionary).duplicate(true))
	var issues: Array[Dictionary] = []
	for raw in result.get("issues", []) as Array:
		if raw is Dictionary:
			issues.append((raw as Dictionary).duplicate(true))
	var blocking := _has_blocking(issues) or bool(result.get("blocking", false))
	var scope: Array[StringName] = []
	for raw in result.get("scope", []) as Array:
		scope.append(StringName(str(raw)))
	return {
		"ok": bool(result.get("ok", false)) and not blocking,
		"blocking": blocking,
		"before": safe,
		"plan": after,
		"changes": changes,
		"intents": draft_intents(changes),
		"issues": issues,
		"scope": scope,
		"dirty": MassingStack.diff(safe["stories"], after["stories"]),
		"atomic": true,
		"gesture": GESTURE,
	}


static func _changes_result(
	safe: Dictionary,
	after: Dictionary,
	changes: Array,
	issues: Array,
	scope: Array
) -> Dictionary:
	var change_rows: Array[Dictionary] = []
	for raw in changes:
		if raw is Dictionary:
			change_rows.append((raw as Dictionary).duplicate(true))
	var issue_rows: Array[Dictionary] = []
	for raw in issues:
		if raw is Dictionary:
			issue_rows.append((raw as Dictionary).duplicate(true))
	var scope_ids: Array[StringName] = []
	for raw in scope:
		scope_ids.append(StringName(str(raw)))
	var blocking := _has_blocking(issue_rows)
	return {
		"ok": not blocking,
		"blocking": blocking,
		"before": safe,
		"plan": after,
		"changes": change_rows,
		"intents": draft_intents(change_rows),
		"issues": issue_rows,
		"scope": scope_ids,
		"dirty": MassingStack.diff(safe["stories"], after["stories"]),
		"atomic": true,
		"gesture": GESTURE,
	}


static func _refused(safe: Dictionary, issues: Array) -> Dictionary:
	var rows: Array[Dictionary] = []
	for raw in issues:
		if raw is Dictionary:
			rows.append((raw as Dictionary).duplicate(true))
	return {
		"ok": false,
		"blocking": _has_blocking(rows),
		"before": safe,
		"plan": safe,
		"changes": [],
		"intents": [],
		"issues": rows,
		"scope": [],
		"dirty": MassingStack.diff(safe["stories"], safe["stories"]),
		"atomic": true,
		"gesture": GESTURE,
	}


static func _unknown_object(safe: Dictionary, object_id: StringName, code: StringName) -> Dictionary:
	return _refused(safe, [_issue(code, SEVERITY_BLOCKING, "That object is not in the plan.", object_id)])


static func _remove_object(plan: Dictionary, bucket: String, object_id: StringName) -> Dictionary:
	var safe := normalize(plan)
	var index := _find_object(safe[bucket], object_id, bucket)
	if index < 0:
		return _unknown_object(safe, object_id, ISSUE_UNKNOWN_OBJECT)
	var row: Dictionary = (safe[bucket] as Array)[index]
	var change := {
		"op": OP_REMOVE_OBJECT,
		"bucket": bucket,
		"id": object_id,
		"row": row.duplicate(true),
		"index": index,
	}
	var after := apply_changes(safe, [change])
	return _changes_result(safe, after, [change], [], [object_id])


static func _apply_object(plan: Dictionary, change: Dictionary, reverse: bool) -> void:
	var bucket := str(change.get("bucket", ""))
	if not plan.has(bucket):
		return
	var rows: Array = plan[bucket]
	var object_id := StringName(str(change.get("id", "")))
	var op := StringName(str(change.get("op", "")))
	var forward_add := op == OP_ADD_OBJECT and not reverse
	var forward_set := op == OP_SET_OBJECT and not reverse
	var forward_remove := op == OP_REMOVE_OBJECT and not reverse
	if forward_add:
		var at := clampi(int(change.get("index", rows.size())), 0, rows.size())
		if _find_object(rows, object_id, bucket) < 0:
			rows.insert(at, (change.get("row", {}) as Dictionary).duplicate(true))
	elif forward_set:
		var at := _find_object(rows, object_id, bucket)
		if at >= 0:
			rows[at] = (change.get("row", {}) as Dictionary).duplicate(true)
	elif forward_remove:
		var at := _find_object(rows, object_id, bucket)
		if at >= 0:
			rows.remove_at(at)
	elif op == OP_ADD_OBJECT:
		var at := _find_object(rows, object_id, bucket)
		if at >= 0:
			rows.remove_at(at)
	elif op == OP_SET_OBJECT:
		var at := _find_object(rows, object_id, bucket)
		if at >= 0:
			rows[at] = (change.get("previous", {}) as Dictionary).duplicate(true)
	elif op == OP_REMOVE_OBJECT:
		if _find_object(rows, object_id, bucket) < 0:
			var at := clampi(int(change.get("index", rows.size())), 0, rows.size())
			rows.insert(at, (change.get("row", {}) as Dictionary).duplicate(true))
	plan[bucket] = rows


## Object ids are per bucket: an access row also stores its `platform_id`, so a
## bucket-blind lookup would remove the wrong row.
static func _find_object(rows: Array, object_id: StringName, bucket: String) -> int:
	for index in rows.size():
		var raw: Variant = rows[index]
		if not (raw is Dictionary):
			continue
		if _object_id(raw as Dictionary, bucket) == object_id:
			return index
	return -1


static func _object_id(row: Dictionary, bucket: String) -> StringName:
	match bucket:
		BUCKET_CURVES:
			return StringName(str(row.get("curve_id", "")))
		BUCKET_PLATFORMS:
			return StringName(str(row.get("platform_id", "")))
		BUCKET_ACCESS:
			return StringName(str(row.get("access_id", "")))
		_:
			return StringName(str(row.get("id", "")))


static func _is_stack_op(op: StringName) -> bool:
	return op == MassingStack.OP_HEIGHT or op == MassingStack.OP_LINK \
		or op == MassingStack.OP_DETACH or op == MassingStack.OP_INSERT \
		or op == MassingStack.OP_REMOVE


static func _canonical(value: Variant) -> Variant:
	if value is Dictionary:
		var source: Dictionary = value
		var keys: Array = source.keys()
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
		var out := {}
		for key in keys:
			out[key] = _canonical(source[key])
		return out
	if value is Array:
		var rows: Array = []
		for row in value as Array:
			rows.append(_canonical(row))
		return rows
	return value


static func _rows_equal(a: Dictionary, b: Dictionary) -> bool:
	return hash(var_to_bytes(_canonical(a))) == hash(var_to_bytes(_canonical(b)))


static func _primitive_changes(value: Variant) -> Variant:
	if value is Dictionary:
		var source: Dictionary = value
		var out := {}
		for key in source.keys():
			out[key] = _primitive_changes(source[key])
		return out
	if value is Array:
		var rows: Array = []
		for row in value as Array:
			rows.append(_primitive_changes(row))
		return rows
	if value is Rect2:
		var rect: Rect2 = value
		return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	if value is Vector2:
		var point: Vector2 = value
		return [point.x, point.y]
	if value is StringName:
		return str(value)
	return value


static func _typed_changes(value: Variant, key: String) -> Variant:
	if value is Dictionary:
		var source: Dictionary = value
		var out := {}
		for raw_key in source.keys():
			out[raw_key] = _typed_changes(source[raw_key], str(raw_key))
		return out
	if value is Array:
		var rows: Array = value
		if key == "rect" and rows.size() == 4:
			return Rect2(
				Vector2(float(rows[0]), float(rows[1])),
				Vector2(float(rows[2]), float(rows[3]))
			)
		if key in ["a", "b", "start", "end"] and rows.size() == 2:
			return Vector2(float(rows[0]), float(rows[1]))
		var out_rows: Array = []
		for row in rows:
			out_rows.append(_typed_changes(row, ""))
		return out_rows
	return value


static func _has_blocking(issues: Array) -> bool:
	for raw in issues:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("severity", ""))) == SEVERITY_BLOCKING:
			return true
	return false


static func _issue(code: StringName, severity: StringName, reason: String, target_id: StringName) -> Dictionary:
	return {"code": code, "severity": severity, "reason": reason, "target_id": target_id}


static func _add_issue(
	issues: Array[Dictionary],
	code: StringName,
	severity: StringName,
	reason: String,
	target_id: StringName
) -> void:
	issues.append(_issue(code, severity, reason, target_id))


static func _number(value: Variant, fallback: float) -> float:
	if value is float:
		return float(value) if is_finite(float(value)) else fallback
	if value is int:
		return float(value)
	return fallback
