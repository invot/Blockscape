class_name ExteriorAssembly
extends RefCounted
## BC2.1 — the draft → blueprint adapter and the one pricing path for the Studio.
##
## The Studio preview, Save to Library, Save & Place and reopen all call
## assemble(). The signature is the frozen seam in docs/building-creator/DESIGN.md:
##   assemble(draft: Dictionary, selection: Dictionary = {}) -> Dictionary
##
## `draft` is the ExteriorDraft.Snapshot shape plus an `options` Dictionary:
##   {"title": String, "stories": Array[Dictionary], "features": Dictionary,
##    "options": {roof, facade, lot_id, use_tag, id, thickness}}
## A story row is {story_id, height, blocks, components, features} as
## ExteriorDraft publishes it, so its ids survive the round trip.
##
## Result keys: compiled, blueprint, authoring, issues, blocking, can_save,
## estimated_cents, breakdown, stories, lot, options, features, groups, mesh,
## signature. The last four are BC4.2's versioned, uninstanced feature groups.
##
## Half walls and fences never close an exterior (ExteriorShapeKernel rule), so
## they stay authoring data: they are drawn in the Studio and kept in
## BuildingBlueprint.authoring, but they are not FloorData walls this wave.
## A story with no envelope is a blocking `incomplete_story` for save/placement
## while it stays visible in the Studio preview.

const AUTHORING_VERSION := 1
const FEET_TO_METRES := 0.3048
const MAX_STORIES := 20
const MIN_STORY_HEIGHT := 2.0
const MAX_STORY_HEIGHT := 8.0
const DEFAULT_WALL_THICKNESS := 0.2
const MIN_WALL_THICKNESS := 0.08
const MAX_WALL_THICKNESS := 1.0
const MIN_RUN := 0.25
const SNAP := 0.25
const MAX_TITLE_LENGTH := 80
const DEFAULT_LOT_ID := &"lot_60x100"
const DEFAULT_FACADE := &"brick"
## A new, blank design starts in plaster (render, fine stucco): walls read as
## plaster while they are being built until the player paints them (user decision
## 2026-12-10). DEFAULT_FACADE stays the fallback for older data with no facade.
const BLANK_FACADE := &"render"
const DEFAULT_USE_TAG := &"residential"
const SLAB_MATERIAL := &"concrete"
const SLAB_THICKNESS := 0.25
## The net slab areas this assembly stores for BuildingCosts. Keep in sync with
## BuildingCosts.NET_SLAB_AREAS_KEY.
const NET_SLAB_AREAS_KEY := "net_slab_areas_m2"

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"
const ISSUE_INCOMPLETE_STORY := &"incomplete_story"
const ISSUE_INVALID_BLUEPRINT := &"invalid_blueprint"
const ISSUE_BAD_DRAFT := &"bad_draft"
const ISSUE_TOO_MANY_STORIES := &"too_many_stories"
const ISSUE_LEGACY_LOCKED := &"legacy_locked"
## A legacy shell with an edge the Studio cannot rebuild from rectangles keeps
## its real shape and refuses geometry edits until a safe projection exists.
const LEGACY_LOSSY_REASON := "This shell has edges the Studio cannot rebuild yet. Its real shape stays visible. Geometry edits are refused until a safe projection exists."
## Two plan coordinates closer than this are the same line.
const RECT_EPSILON := 0.0001

## BC4.2 — feature assembly. The resolved blueprint stays the source of truth;
## these groups are versioned, uninstanced meshes for BC5.4 and the runtime bake.
const FEATURE_VERSION := 1
const GROUP_VERSION := 1
const GROUP_SHELL := &"shell"
const GROUP_ROOFS := &"roofs"
const GROUP_FACADE := &"facade"
const GROUP_DETAILS := &"details"
const GROUP_SITE := &"site"
const GROUP_MASSING := &"massing"
const GROUP_ORDER: Array[StringName] = [
	GROUP_SHELL, GROUP_ROOFS, GROUP_FACADE, GROUP_DETAILS, GROUP_SITE, GROUP_MASSING,
]

## DESIGN.md lot presets. Metric geometry is authoritative; the feet are labels.
const LOT_PRESETS := [
	{"id": "lot_30x80", "label": "30 × 80 ft", "width_ft": 30.0, "depth_ft": 80.0},
	{"id": "lot_40x100", "label": "40 × 100 ft", "width_ft": 40.0, "depth_ft": 100.0},
	{"id": "lot_60x100", "label": "60 × 100 ft", "width_ft": 60.0, "depth_ft": 100.0},
	{"id": "lot_80x120", "label": "80 × 120 ft", "width_ft": 80.0, "depth_ft": 120.0},
	{"id": "lot_100x150", "label": "100 × 150 ft", "width_ft": 100.0, "depth_ft": 150.0},
	{"id": "lot_150x200", "label": "150 × 200 ft", "width_ft": 150.0, "depth_ft": 200.0},
	{"id": "lot_200x250", "label": "200 × 250 ft", "width_ft": 200.0, "depth_ft": 250.0},
]


# --- lots --------------------------------------------------------------------


static func _meters_from_feet(feet: float) -> float:
	return feet * FEET_TO_METRES


## Every lot preset with metric geometry, centered on the plan origin.
static func lot_presets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in LOT_PRESETS:
		out.append(_lot_row(row))
	return out


static func has_lot(lot_id: StringName) -> bool:
	for row in LOT_PRESETS:
		if StringName(str(row["id"])) == lot_id:
			return true
	return false


static func lot_preset(lot_id: StringName = DEFAULT_LOT_ID) -> Dictionary:
	for row in LOT_PRESETS:
		if StringName(str(row["id"])) == lot_id:
			return _lot_row(row)
	return _lot_row(LOT_PRESETS[0])


static func _lot_row(row: Dictionary) -> Dictionary:
	var width_ft := float(row["width_ft"])
	var depth_ft := float(row["depth_ft"])
	var width_m := _meters_from_feet(width_ft)
	var depth_m := _meters_from_feet(depth_ft)
	return {
		"id": StringName(str(row["id"])),
		"label": str(row["label"]),
		"width_ft": width_ft,
		"depth_ft": depth_ft,
		"width_m": width_m,
		"depth_m": depth_m,
		"bounds": Rect2(-width_m * 0.5, -depth_m * 0.5, width_m, depth_m),
	}


# --- assembly ----------------------------------------------------------------


## The frozen entry point. Pure over the draft value: no scene tree, no treasury.
static func assemble(draft: Dictionary, selection: Dictionary = {}) -> Dictionary:
	var issues: Array[Dictionary] = []
	var safe := _normalize_draft(draft, issues)
	var options: Dictionary = safe["options"]
	var stories_in: Array = safe["stories"]
	var facade := facade_option(options)
	var thickness := thickness_option(options)
	var blueprint := BuildingBlueprint.new()
	blueprint.ensure_id()
	var forced_id := StringName(str(options.get("id", "")))
	if not String(forced_id).is_empty():
		blueprint.id = forced_id
	blueprint.name = str(safe["title"])
	blueprint.roof_type = roof_option(options)
	blueprint.facade_material_id = facade
	blueprint.use_tag = use_tag_option(options)
	# Loose props ride beside the authoring record. The draft key is optional, so
	# every caller that does not carry props keeps its old shell and price.
	for prop in _normalize_props(safe.get("props", []), issues):
		blueprint.props.append(prop)

	# Linked stacks, curves and split levels are one plan value. Every story
	# feature below reads its elevation from this pass, never from a second walk.
	var massing := _resolve_massing(safe)

	var story_views: Array[Dictionary] = []
	var kept_stories: Array[Dictionary] = []
	var facade_results: Array[Dictionary] = []
	var elevation := 0.0
	var count := mini(stories_in.size(), MAX_STORIES)
	for index in count:
		var raw_story: Variant = stories_in[index]
		if not (raw_story is Dictionary):
			_add_issue(issues, ISSUE_BAD_DRAFT, SEVERITY_BLOCKING,
				"Story %d is not a valid row." % (index + 1), &"")
			continue
		var story: Dictionary = raw_story
		var story_id := StringName(str(story.get("story_id", &"")))
		var extra_runs := _extra_runs_for_story(massing, story_id)
		var facade_result := _evaluate_facade(story, extra_runs, elevation, facade, thickness)
		var row := _build_story(index, story, facade, thickness, issues, facade_result)
		blueprint.floors.append(row["floor"])
		var view: Dictionary = row["view"]
		view["elevation"] = elevation
		elevation += float(view["height"])
		story_views.append(view)
		facade_results.append(facade_result)
		kept_stories.append((story as Dictionary).duplicate(true))
	if stories_in.size() > MAX_STORIES:
		_add_issue(issues, ISSUE_TOO_MANY_STORIES, SEVERITY_BLOCKING,
			"Only the first %d stories are kept." % MAX_STORIES, &"")

	blueprint.rebuild_slabs()
	var authoring := authoring_from_snapshot({
		"title": safe["title"],
		"stories": kept_stories,
		"features": safe["features"],
		"options": options,
	})
	# The mesh emits the priced slab minus its courtyards, so the quote bills the
	# same net area. A legacy shell has no record and keeps the polygon estimate.
	authoring[NET_SLAB_AREAS_KEY] = _net_slab_areas(blueprint, story_views)
	blueprint.authoring = authoring

	if not blueprint.validate():
		_add_issue(issues, ISSUE_INVALID_BLUEPRINT, SEVERITY_BLOCKING,
			"The assembled shell is not a valid blueprint.", &"")

	var resolved := _resolve_feature_meshes(
		safe, blueprint, story_views, facade_results, massing, facade, thickness
	)
	# The saved blueprint carries the resolved feature total, so placing it
	# charges what the Studio showed without re-evaluating every feature.
	authoring["feature_cents"] = int(resolved["cents"])
	blueprint.authoring = authoring
	for raw_issue in resolved["issues"] as Array:
		if raw_issue is Dictionary:
			issues.append((raw_issue as Dictionary).duplicate(true))

	var blocking := false
	for issue in issues:
		if StringName(issue["severity"]) == SEVERITY_BLOCKING:
			blocking = true
			break
	var shell_cents := BuildingCosts.shell_cost(blueprint)
	var runs := open_run_costs(authoring, facade)
	var feature_cents := int(resolved["cents"])
	var cents := shell_cents + int(runs["total_cents"]) + feature_cents
	var signature_value := _assembly_signature(authoring, resolved, cents)
	return {
		"compiled": true,
		"session_mode": StringName(str(draft.get("session_mode", &"studio"))),
		"blueprint": blueprint,
		"authoring": authoring,
		"issues": issues,
		"blocking": blocking,
		"can_save": not blocking and not blueprint.floors.is_empty(),
		"estimated_cents": cents,
		"breakdown": _breakdown(shell_cents, cents, runs, resolved["breakdown"]),
		"stories": story_views,
		"lot": lot_preset(lot_id_option(options)),
		"options": options,
		"selection": selection.duplicate(true),
		"features": resolved["features"],
		"groups": resolved["groups"],
		"mesh": resolved["mesh"],
		"signature": signature_value,
	}

## The floor's net built slab: the loop `get_floor_slab` prices minus the
## courtyards the kernel cut for that story, exactly as the slab mesh is emitted.
## A hole counts only when it lies inside the priced loop.
static func _net_slab_areas(blueprint: BuildingBlueprint, story_views: Array[Dictionary]) -> Array:
	var out: Array = []
	for i in blueprint.floors.size():
		var slab: PackedVector2Array = blueprint.get_floor_slab(i)
		var area := 0.0
		if slab.size() >= 3:
			area = absf(Geom2D.signed_area(slab))
			if i < story_views.size():
				var holes_value: Variant = story_views[i].get("courtyard_loops", [])
				if holes_value is Array:
					for raw in holes_value as Array:
						var hole := _vector_loop(raw)
						if hole.size() >= 3 and Geom2D.is_simple(hole) \
								and Geometry2D.is_point_in_polygon(hole[0], slab):
							area -= absf(Geom2D.signed_area(hole))
		out.append(maxf(0.0, area))
	return out


## The first blocking reason, in words, for Save & Place. Empty when clean.
static func first_blocking_reason(result: Dictionary) -> String:
	var issues: Variant = result.get("issues", [])
	if not (issues is Array):
		return ""
	for raw in issues as Array:
		if not (raw is Dictionary):
			continue
		var issue: Dictionary = raw
		if StringName(issue.get("severity", SEVERITY_ADVISORY)) != SEVERITY_BLOCKING:
			continue
		var reason := str(issue.get("reason", "")).strip_edges()
		if not reason.is_empty():
			return reason
	return ""


# --- open-run pricing --------------------------------------------------------


## One run's wall face at the closed-wall rate, in integer cents.
static func _run_cents(length: float, height: float) -> int:
	if length <= 0.0 or height <= 0.0:
		return 0
	return roundi(length * height * float(BuildingCosts.WALL_PER_M2))


## The runs no floor can price: every half wall and fence, plus a standalone full
## wall the envelope does not own. They use WALL_PER_M2 and the shell's facade
## multiplier, so a fence costs what its wall face would.
## Keys: wall, half_wall, fence, total_cents. All ints.
static func open_run_costs(authoring: Dictionary, facade: StringName = DEFAULT_FACADE) -> Dictionary:
	var totals := {"wall": 0, "half_wall": 0, "fence": 0, "total_cents": 0}
	if authoring.is_empty():
		return totals
	var snapshot_value := snapshot_from_authoring(authoring)
	var raw_stories: Variant = snapshot_value.get("stories", [])
	if raw_stories is Array:
		for raw in raw_stories as Array:
			if raw is Dictionary:
				_accumulate_runs(raw as Dictionary, totals)
	var multiplier := BuildingCosts.facade_multiplier(facade)
	var total := 0
	for key in ["wall", "half_wall", "fence"]:
		var cents := BuildingCosts.round_to_100(roundi(float(int(totals[key])) * multiplier))
		totals[key] = cents
		total += cents
	totals["total_cents"] = total
	return totals


## Add one story's runs to the running totals, at their authored length and
## height. A full wall the envelope already owns is left to the shell price.
static func _accumulate_runs(story: Dictionary, totals: Dictionary) -> void:
	var raw_components: Variant = story.get("components", [])
	if not (raw_components is Array):
		return
	# The kernel is needed only to tell a wall the envelope owns from a free run.
	var summary: Dictionary = {}
	for raw in raw_components as Array:
		if not (raw is Dictionary):
			continue
		var component: Dictionary = raw
		var kind := StringName(component.get("kind", &""))
		if not ExteriorDraft.COMPONENT_KINDS.has(kind):
			continue
		if kind == &"wall":
			if summary.is_empty():
				summary = ExteriorShapeKernel.compile(story_sources(story))["source_summary"]
			var component_id := StringName(component.get("component_id", &""))
			var entry: Variant = summary.get(component_id, {})
			if entry is Dictionary and bool((entry as Dictionary).get("on_envelope", false)):
				# That face is a FloorData wall already; the shell price owns it.
				continue
		var a: Variant = component.get("a", null)
		var b: Variant = component.get("b", null)
		if not (a is Vector2) or not (b is Vector2):
			continue
		var run_height := clampf(
			float(component.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
			ExteriorDraft.MIN_COMPONENT_HEIGHT,
			MAX_STORY_HEIGHT
		)
		var key := String(kind)
		totals[key] = int(totals[key]) + _run_cents((a as Vector2).distance_to(b), run_height)


## The shell line plus one line per priced run group, so the lines sum to the
## total the Studio shows and the placement command charges.

static func _breakdown(shell_cents: int, total_cents: int, runs: Dictionary, feature_items: Array = []) -> Dictionary:
	var items: Array[Dictionary] = []
	if shell_cents != 0:
		items.append({"id": &"construction", "label": "Exterior construction", "cents": shell_cents})
	var rows := [
		{"id": &"open_walls", "key": "wall", "label": "Open walls"},
		{"id": &"half_walls", "key": "half_wall", "label": "Half walls"},
		{"id": &"fences", "key": "fence", "label": "Fences"},
	]
	for row in rows:
		var cents := int(runs.get(row["key"], 0))
		if cents != 0:
			items.append({"id": row["id"], "label": row["label"], "cents": cents})
	for raw in feature_items:
		if not (raw is Dictionary):
			continue
		var item: Dictionary = raw
		if int(item.get("cents", 0)) != 0:
			items.append({
				"id": StringName(str(item.get("id", &"feature"))),
				"label": str(item.get("label", "Feature")),
				"cents": int(item.get("cents", 0)),
			})
	return {"items": items, "total_cents": total_cents}


static func _build_story(
	index: int,
	story: Dictionary,
	facade: StringName,
	thickness: float,
	issues: Array[Dictionary],
	facade_result: Dictionary = {}
) -> Dictionary:
	var label := "Story %d" % (index + 1)
	var story_id := StringName(story.get("story_id", &""))
	var height := clampf(
		float(story.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
		MIN_STORY_HEIGHT,
		MAX_STORY_HEIGHT
	)
	var ceiling := clampf(height, FloorData.MIN_CEILING, FloorData.MAX_CEILING)
	var floor_data := FloorData.new()
	floor_data.floor_index = index
	floor_data.ceiling_height = ceiling

	var compiled := ExteriorShapeKernel.compile(story_sources(story))
	for raw_loop in compiled["exterior_loops"] as Array:
		_add_loop_walls(floor_data, raw_loop as PackedVector2Array, facade, thickness)
	# A courtyard is a hole in the slab, but its wall face is real: openings,
	# paint and trim attach to it and its area is priced. FloorData keeps the
	# largest loop as the slab outline, so adding the hole walls is safe.
	for raw_loop in compiled["courtyard_loops"] as Array:
		_add_loop_walls(floor_data, raw_loop as PackedVector2Array, facade, thickness)
	floor_data.rebuild_slab()

	var local_issues: Array[Dictionary] = []
	if not bool(compiled["has_envelope"]):
		_add_issue(local_issues, ISSUE_INCOMPLETE_STORY, SEVERITY_BLOCKING,
			"%s has no closed exterior yet. Add a block or close the walls." % label, story_id)
	for raw in compiled["issues"] as Array:
		if raw is Dictionary:
			local_issues.append(_story_issue(raw as Dictionary, label, story_id))

	if not facade_result.is_empty():
		_apply_facade_to_floor(floor_data, facade_result)
		for raw in facade_result.get("issues", []) as Array:
			if raw is Dictionary:
				local_issues.append(_story_issue(raw as Dictionary, label, story_id))

	for issue in local_issues:
		issues.append(issue)

	return {
		"floor": floor_data,
		"view": {
			"id": story_id,
			"story_id": story_id,
			"label": label,
			"height": height,
			"ceiling": ceiling,
			"elevation": 0.0,
			"blocks": _copy_rows(story.get("blocks", [])),
			"components": _copy_rows(story.get("components", [])),
			"features": _copy_features(story.get("features", {})),
			"is_closed": bool(compiled["is_closed"]),
			"has_envelope": bool(compiled["has_envelope"]),
			"area": float(compiled["area"]),
			"issues": local_issues,
			"source_summary": (compiled["source_summary"] as Dictionary).duplicate(true),
			"exterior_loops": _copy_loops(compiled["exterior_loops"]),
			"courtyard_loops": _copy_loops(compiled["courtyard_loops"]),
		},
	}


static func _copy_features(value: Variant) -> Dictionary:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	return {}


# --- feature resolution -------------------------------------------------------


## One massing plan for the whole draft. A stored plan wins; otherwise the story
## rows and the curve/platform/access buckets build the same value.
static func _resolve_massing(safe: Dictionary) -> Dictionary:
	var features: Dictionary = safe.get("features", {})
	var stories: Array = safe.get("stories", [])
	var plan: Dictionary = {}
	var stored: Variant = features.get("massing", null)
	if stored is Dictionary:
		plan = MassingPlan.from_feature(stored)
	else:
		plan = MassingPlan.from_stories(stories, features)["plan"]
	var evaluated := MassingPlan.evaluate(plan, {"ground_y": 0.0})
	evaluated["plan"] = plan
	return evaluated


static func _extra_runs_for_story(massing: Dictionary, story_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in massing.get("curves", []) as Array:
		if not (raw is Dictionary):
			continue
		var curve: Dictionary = raw
		if StringName(str(curve.get("story_id", &""))) != story_id:
			continue
		out.append(MassingCurve.to_extra_run(curve, 0.0))
	return out


static func _evaluate_facade(
	story: Dictionary,
	extra_runs: Array[Dictionary],
	base_y: float,
	facade: StringName,
	thickness: float
) -> Dictionary:
	var options := {
		"facade": String(facade),
		"base_y": base_y,
		"thickness": thickness,
		"height": clampf(float(story.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
			MIN_STORY_HEIGHT, MAX_STORY_HEIGHT),
	}
	return FacadeModule.evaluate(story, extra_runs, options)


## Put the facade's placed openings into the saved blueprint's walls, so the shell
## price, the saved mesh and the preview cut the same holes. Open walls and curves
## have no FloorData wall; their cuts live in the feature mesh instead.
static func _apply_facade_to_floor(floor_data: FloorData, facade_result: Dictionary) -> void:
	if floor_data == null or facade_result.is_empty():
		return
	var openings: Dictionary = facade_result.get("openings", {})
	var runs: Array = openings.get("runs", [])
	for raw in openings.get("descriptors", []) as Array:
		if not (raw is Dictionary):
			continue
		var descriptor: Dictionary = raw
		if StringName(str(descriptor.get("status", &""))) != &"placed":
			continue
		var run := FacadeRuns.run_by_id(runs, StringName(str(descriptor.get("run_id", &""))))
		if run.is_empty() or bool(run.get("open_wall", false)):
			continue
		var wall := _wall_for_cut(floor_data, descriptor.get("cut", {}))
		if wall == null:
			continue
		var opening := _opening_from_descriptor(wall, descriptor)
		if opening.is_empty():
			continue
		wall.openings.append(opening)
		wall.sanitize_openings()

	var finishes: Dictionary = facade_result.get("finishes", {})
	var assignments: Dictionary = finishes.get("assignments", {})
	for raw in runs as Array:
		if not (raw is Dictionary):
			continue
		var run: Dictionary = raw
		if bool(run.get("open_wall", false)):
			continue
		var run_id := StringName(str(run.get("run_id", &"")))
		var wall := _wall_for_segment(floor_data, run.get("start", Vector2.ZERO), run.get("end", Vector2.ZERO))
		if wall == null:
			continue
		wall.material_id = _material_for_run(facade_result, run_id, wall.material_id)


static func _material_for_run(facade_result: Dictionary, run_id: StringName, fallback: StringName) -> StringName:
	var finishes: Dictionary = facade_result.get("finishes", {})
	var assignments: Dictionary = finishes.get("assignments", {})
	var faces: Dictionary = assignments.get(str(run_id), {})
	var outward: Dictionary = faces.get(str(FacadeRuns.FACE_OUTWARD), {})
	var finish_id := StringName(str(outward.get("wall_field", &"")))
	if String(finish_id).is_empty():
		return BuildingMaterials.resolve(fallback, &"brick")
	var row := FacadeCatalog.finish(finish_id)
	if row.is_empty():
		return BuildingMaterials.resolve(fallback, &"brick")
	return BuildingMaterials.resolve(StringName(str(row.get("base_material", &""))), fallback)


static func _opening_from_descriptor(wall: WallSegment, descriptor: Dictionary) -> Dictionary:
	var cut: Dictionary = descriptor.get("cut", {})
	if cut.is_empty():
		return {}
	var centre_value: Variant = cut.get("centre", null)
	if not (centre_value is Vector3):
		return {}
	var centre: Vector3 = centre_value
	var point := Vector2(centre.x, centre.z)
	var length := wall.chord_length()
	if length <= 0.0001:
		return {}
	var t := clampf((point - wall.start_pt).dot(wall.direction()) / length, 0.0, 1.0)
	var width := clampf(float(cut.get("width", 0.0)), 0.0, length)
	var sill := clampf(float(cut.get("sill", 0.0)), 0.0, wall.height)
	var opening_height := clampf(float(cut.get("height", 0.0)), 0.0, wall.height - sill)
	if width < WallSegment.MIN_OPENING_WIDTH or opening_height < 0.2:
		return {}
	return {
		"kind": "door" if sill <= 0.01 else "window",
		"t": t,
		"width": width,
		"height": opening_height,
		"sill": sill,
	}


static func _wall_for_cut(floor_data: FloorData, cut: Dictionary) -> WallSegment:
	if cut.is_empty():
		return null
	var start_value: Variant = cut.get("start", null)
	var end_value: Variant = cut.get("end", null)
	if not (start_value is Vector3) or not (end_value is Vector3):
		return null
	var start: Vector3 = start_value
	var end: Vector3 = end_value
	return _wall_for_segment(floor_data, Vector2(start.x, start.z), Vector2(end.x, end.z))


static func _wall_for_segment(floor_data: FloorData, a: Vector2, b: Vector2) -> WallSegment:
	if floor_data == null:
		return null
	var best: WallSegment = null
	var best_score := INF
	for raw in floor_data.walls:
		if raw == null:
			continue
		var wall: WallSegment = raw
		var length := wall.chord_length()
		if length <= 0.0001:
			continue
		var ca := Geometry2D.get_closest_point_to_segment(a, wall.start_pt, wall.end_pt)
		var cb := Geometry2D.get_closest_point_to_segment(b, wall.start_pt, wall.end_pt)
		var allowance := maxf(0.35, wall.thickness)
		if ca.distance_to(a) > allowance or cb.distance_to(b) > allowance:
			continue
		var score := ca.distance_to(a) + cb.distance_to(b)
		if score < best_score:
			best_score = score
			best = wall
	return best

static func _add_loop_walls(
	floor_data: FloorData,
	loop: PackedVector2Array,
	facade: StringName,
	thickness: float
) -> void:
	var count := loop.size()
	for i in count:
		var a := _snap_point(loop[i])
		var b := _snap_point(loop[(i + 1) % count])
		if a.distance_to(b) < MIN_RUN - 0.0001:
			continue
		floor_data.add_wall(a, b, facade, thickness)


## Kernel sources for one story row. Only value data enters the kernel.
static func story_sources(story: Dictionary) -> Array:
	var sources: Array = []
	var blocks: Variant = story.get("blocks", [])
	if blocks is Array:
		for raw in blocks as Array:
			if not (raw is Dictionary):
				continue
			var block: Dictionary = raw
			var rect_value: Variant = block.get("rect", null)
			if not (rect_value is Rect2):
				continue
			sources.append(ExteriorShapeKernel.block_source(
				StringName(block.get("block_id", &"")), rect_value
			))
	var components: Variant = story.get("components", [])
	if components is Array:
		for raw in components as Array:
			if not (raw is Dictionary):
				continue
			var component: Dictionary = raw
			var a: Variant = component.get("a", null)
			var b: Variant = component.get("b", null)
			if not (a is Vector2) or not (b is Vector2):
				continue
			var source := ExteriorShapeKernel.wall_source(
				StringName(component.get("component_id", &"")),
				a,
				b,
				StringName(component.get("kind", &"wall"))
			)
			# Carry the authored height and thickness, so a fence is drawn and
			# priced at its own height, not the kernel's default wall height.
			source["height"] = clampf(
				float(component.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
				ExteriorDraft.MIN_COMPONENT_HEIGHT,
				ExteriorDraft.MAX_COMPONENT_HEIGHT
			)
			source["thickness"] = clampf(
				float(component.get("thickness", ExteriorDraft.WALL_THICKNESS)),
				ExteriorDraft.MIN_COMPONENT_THICKNESS,
				ExteriorDraft.MAX_COMPONENT_THICKNESS
			)
			sources.append(source)
	return sources


static func _normalize_draft(draft: Variant, issues: Array[Dictionary]) -> Dictionary:
	var title := "Untitled exterior"
	var stories: Array = []
	var features := {}
	var options := {}
	var props: Variant = []
	if draft is Dictionary:
		var source: Dictionary = draft
		title = str(source.get("title", title)).strip_edges()
		if title.is_empty():
			title = "Untitled exterior"
		if title.length() > MAX_TITLE_LENGTH:
			title = title.substr(0, MAX_TITLE_LENGTH)
		var raw_stories: Variant = source.get("stories", [])
		if raw_stories is Array:
			stories = raw_stories
		var raw_features: Variant = source.get("features", {})
		if raw_features is Dictionary:
			features = (raw_features as Dictionary).duplicate(true)
		var raw_options: Variant = source.get("options", {})
		if raw_options is Dictionary:
			options = (raw_options as Dictionary).duplicate(true)
		if source.has("props"):
			props = source["props"]
	if stories.is_empty():
		_add_issue(issues, ISSUE_BAD_DRAFT, SEVERITY_BLOCKING, "The draft has no stories.", &"")
	var safe := {"title": title, "stories": stories, "features": features, "options": options}
	# Keep the normalized shape unchanged for every caller that carries no props.
	if not (props is Array) or not (props as Array).is_empty():
		safe["props"] = props
	return safe


## Loose legacy props (awnings, HVAC, signage) carried by a blueprint. The seam is
## additive: a draft without the key assembles exactly as before. A malformed row
## is reported and skipped, never half-loaded into the shell or its price.
static func _normalize_props(raw: Variant, issues: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if raw == null:
		return out
	if not (raw is Array):
		_add_issue(issues, ISSUE_BAD_DRAFT, SEVERITY_BLOCKING,
			"The prop list is not a valid row set.", &"")
		return out
	for value in raw as Array:
		if not (value is Dictionary):
			_add_issue(issues, ISSUE_BAD_DRAFT, SEVERITY_BLOCKING,
				"A prop row is not a valid row.", &"")
			continue
		var row: Dictionary = (value as Dictionary).duplicate(true)
		var prop_id := str(row.get("prop_id", "")).strip_edges()
		var xform: Variant = row.get("xform", [])
		var valid := not prop_id.is_empty() and xform is Array \
			and (xform as Array).size() == 12
		if valid:
			for number in xform as Array:
				if not (number is float or number is int) or not is_finite(float(number)):
					valid = false
					break
		if not valid:
			_add_issue(issues, ISSUE_BAD_DRAFT, SEVERITY_BLOCKING,
				"A prop row needs an id and 12 finite transform values.", &"")
			continue
		row["prop_id"] = prop_id
		row["xform"] = (xform as Array).duplicate(true)
		out.append(row)
	return out


# --- options -----------------------------------------------------------------


static func facade_option(options: Dictionary) -> StringName:
	var facade := StringName(str(options.get("facade", DEFAULT_FACADE)))
	return facade if BuildingCosts.is_known_facade(facade) else DEFAULT_FACADE


static func use_tag_option(options: Dictionary) -> StringName:
	var use_tag := StringName(str(options.get("use_tag", DEFAULT_USE_TAG)))
	return use_tag if not String(use_tag).is_empty() else DEFAULT_USE_TAG


static func lot_id_option(options: Dictionary) -> StringName:
	var lot_id := StringName(str(options.get("lot_id", DEFAULT_LOT_ID)))
	return lot_id if has_lot(lot_id) else DEFAULT_LOT_ID


static func thickness_option(options: Dictionary) -> float:
	return clampf(float(options.get("thickness", DEFAULT_WALL_THICKNESS)),
		MIN_WALL_THICKNESS, MAX_WALL_THICKNESS)


static func roof_option(options: Dictionary) -> int:
	var text := str(options.get("roof", "FLAT")).strip_edges().to_upper()
	match text:
		"GABLE":
			return BuildingBlueprint.RoofType.GABLE
		"HIP":
			return BuildingBlueprint.RoofType.HIP
		"MANSARD":
			return BuildingBlueprint.RoofType.MANSARD
		"PARAPET":
			return BuildingBlueprint.RoofType.PARAPET
		_:
			return BuildingBlueprint.RoofType.FLAT


static func roof_name(value: int) -> String:
	return str(BuildingBlueprint.RoofType.keys()[clampi(value, 0, 4)])


# --- authoring storage -------------------------------------------------------


## Primitive-only authoring record for BuildingBlueprint.authoring. Ids are
## Strings and geometry is Arrays, so the same record survives .tres and JSON.
static func authoring_from_snapshot(snapshot_value: Dictionary) -> Dictionary:
	var stories_out: Array = []
	var raw_stories: Variant = snapshot_value.get("stories", [])
	if raw_stories is Array:
		for raw in raw_stories as Array:
			if raw is Dictionary:
				stories_out.append(_encode_story(raw as Dictionary))
	var features: Variant = snapshot_value.get("features", {})
	return {
		"version": AUTHORING_VERSION,
		"title": str(snapshot_value.get("title", "Untitled exterior")),
		"stories": stories_out,
		"features": _plain_value(features) if features is Dictionary else {},
		"options": _normalized_options(snapshot_value.get("options", {})),
	}


## Primitive-only copy for the authoring record. Packed plan arrays become
## [[x, y], ...] and Vector2/Rect2 become number arrays, so a feature row keeps
## its value through .tres, JSON and the save contract.
static func _plain_value(value: Variant) -> Variant:
	if value is PackedVector2Array:
		var points: Array = []
		for point in value:
			points.append([point.x, point.y])
		return points
	if value is Vector2:
		var point: Vector2 = value
		return [point.x, point.y]
	if value is Rect2:
		var rect: Rect2 = value
		return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	if value is StringName:
		return String(value)
	if value is Array:
		var rows: Array = []
		for raw in value as Array:
			rows.append(_plain_value(raw))
		return rows
	if value is Dictionary:
		var out := {}
		for key in value:
			out[str(key)] = _plain_value(value[key])
		return out
	return value


static func _encode_story(story: Dictionary) -> Dictionary:
	var blocks: Array = []
	var raw_blocks: Variant = story.get("blocks", [])
	if raw_blocks is Array:
		for raw in raw_blocks as Array:
			if not (raw is Dictionary):
				continue
			var block: Dictionary = raw
			var rect_value: Variant = block.get("rect", null)
			if not (rect_value is Rect2):
				continue
			var rect: Rect2 = rect_value
			blocks.append({
				"block_id": String(block.get("block_id", "")),
				"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
			})
	var components: Array = []
	var raw_components: Variant = story.get("components", [])
	if raw_components is Array:
		for raw in raw_components as Array:
			if not (raw is Dictionary):
				continue
			var component: Dictionary = raw
			var a: Variant = component.get("a", null)
			var b: Variant = component.get("b", null)
			if not (a is Vector2) or not (b is Vector2):
				continue
			components.append({
				"component_id": String(component.get("component_id", "")),
				"kind": String(component.get("kind", "wall")),
				"a": [a.x, a.y],
				"b": [b.x, b.y],
				"height": float(component.get("height", ExteriorDraft.FENCE_HEIGHT)),
				"thickness": float(component.get("thickness", ExteriorDraft.FENCE_THICKNESS)),
			})
	var raw_features: Variant = story.get("features", {})
	return {
		"story_id": String(story.get("story_id", "")),
		"height": float(story.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
		"stack_id": String(story.get("stack_id", "")),
		"blocks": blocks,
		"components": components,
		"features": (raw_features as Dictionary).duplicate(true) if raw_features is Dictionary else {},
	}


## Decode an authoring record back into the ExteriorDraft snapshot shape.
## Every array is range-checked; a malformed row is skipped, never half-loaded.
static func snapshot_from_authoring(authoring: Dictionary) -> Dictionary:
	var stories_out: Array[Dictionary] = []
	var raw_stories: Variant = authoring.get("stories", [])
	if raw_stories is Array:
		for raw in raw_stories as Array:
			if not (raw is Dictionary):
				continue
			var story := _decode_story(raw as Dictionary)
			if not story.is_empty():
				stories_out.append(story)
	var features: Variant = authoring.get("features", {})
	return {
		"title": str(authoring.get("title", "Untitled exterior")),
		"stories": stories_out,
		"features": (features as Dictionary).duplicate(true) if features is Dictionary else {"site": []},
		"options": _normalized_options(authoring.get("options", {})),
	}


static func _decode_story(story: Dictionary) -> Dictionary:
	var story_id := StringName(str(story.get("story_id", "")))
	if String(story_id).is_empty():
		return {}
	var blocks: Array[Dictionary] = []
	var raw_blocks: Variant = story.get("blocks", [])
	if raw_blocks is Array:
		for raw in raw_blocks as Array:
			if not (raw is Dictionary):
				continue
			var block: Dictionary = raw
			var block_id := StringName(str(block.get("block_id", "")))
			var rect := _decode_rect(block.get("rect", []))
			if String(block_id).is_empty() or rect.size.x < MIN_RUN or rect.size.y < MIN_RUN:
				continue
			blocks.append({"block_id": block_id, "rect": rect})
	var components: Array[Dictionary] = []
	var raw_components: Variant = story.get("components", [])
	if raw_components is Array:
		for raw in raw_components as Array:
			if not (raw is Dictionary):
				continue
			var component: Dictionary = raw
			var component_id := StringName(str(component.get("component_id", "")))
			var kind := StringName(str(component.get("kind", "wall")))
			var a := _decode_point(component.get("a", []))
			var b := _decode_point(component.get("b", []))
			if String(component_id).is_empty() or not ExteriorDraft.COMPONENT_KINDS.has(kind):
				continue
			if a.distance_to(b) < MIN_RUN:
				continue
			var height := clampf(float(component.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
				ExteriorDraft.MIN_COMPONENT_HEIGHT, ExteriorDraft.MAX_COMPONENT_HEIGHT)
			var thickness := clampf(float(component.get("thickness", ExteriorDraft.WALL_THICKNESS)),
				ExteriorDraft.MIN_COMPONENT_THICKNESS, ExteriorDraft.MAX_COMPONENT_THICKNESS)
			components.append({
				"component_id": component_id,
				"kind": kind,
				"a": a,
				"b": b,
				"height": height,
				"thickness": thickness,
			})
	var raw_features: Variant = story.get("features", {})
	var stack_id := StringName(str(story.get("stack_id", "")))
	var out := {
		"story_id": story_id,
		"height": clampf(float(story.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
			MIN_STORY_HEIGHT, MAX_STORY_HEIGHT),
		"blocks": blocks,
		"components": components,
		"features": (raw_features as Dictionary).duplicate(true) if raw_features is Dictionary else {},
	}
	if not String(stack_id).is_empty():
		out["stack_id"] = stack_id
	return out


## The one option record for both directions: encode and decode produce the same
## primitive shape, so there is no second format to keep in step.
static func _normalized_options(value: Variant) -> Dictionary:
	var source: Dictionary = value if value is Dictionary else {}
	return {
		"roof": roof_name(roof_option(source)),
		"facade": String(facade_option(source)),
		"lot_id": String(lot_id_option(source)),
		"use_tag": String(use_tag_option(source)),
		"thickness": thickness_option(source),
	}


static func _decode_rect(value: Variant) -> Rect2:
	if value is Rect2:
		return (value as Rect2).abs()
	if value is Array:
		var rows: Array = value
		if rows.size() == 4:
			return Rect2(
				Vector2(float(rows[0]), float(rows[1])),
				Vector2(float(rows[2]), float(rows[3]))
			).abs()
	return Rect2()


static func _decode_point(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Array:
		var rows: Array = value
		if rows.size() == 2:
			return Vector2(float(rows[0]), float(rows[1]))
	return Vector2.ZERO


# --- blueprint <-> snapshot --------------------------------------------------


## A Studio snapshot for an opened blueprint. With authoring data the draft comes
## back exactly, ids included; a legacy shell becomes one story per floor, a block
## from its slab bounds, or full-wall components when the floor is still open.
static func snapshot_from_blueprint(blueprint: BuildingBlueprint) -> Dictionary:
	if blueprint == null:
		return blank_snapshot()
	if blueprint.has_authoring():
		var stored := snapshot_from_authoring(blueprint.authoring)
		if not (stored["stories"] as Array).is_empty():
			var options: Dictionary = stored["options"]
			options["id"] = String(blueprint.id)
			options["use_tag"] = String(blueprint.use_tag)
			options["roof"] = roof_name(blueprint.roof_type)
			options["facade"] = String(facade_option({"facade": blueprint.facade_material_id}))
			stored["options"] = options
			stored["props"] = _snapshot_props(blueprint)
			stored["legacy_exact"] = true
			stored["legacy_reason"] = ""
			return stored
	return _legacy_snapshot(blueprint)


## Loose props are not part of the authoring value, so the snapshot carries them
## separately. A rebuild from this snapshot keeps the rows and the canonical price.
static func _snapshot_props(blueprint: BuildingBlueprint) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if blueprint == null:
		return out
	for prop in blueprint.props:
		if prop is Dictionary:
			out.append((prop as Dictionary).duplicate(true))
	return out


## A legacy shell becomes one story per floor. A rectilinear slab is split into
## axis-aligned rectangles, so the draft outline is the real outline and a
## rebuild reproduces it. A shape with a diagonal or curved edge cannot be
## rebuilt from rectangles: the draft keeps a bounding block, `legacy_exact` is
## false, and the session keeps the real shell and refuses geometry edits.
static func _legacy_snapshot(blueprint: BuildingBlueprint) -> Dictionary:
	var stories: Array[Dictionary] = []
	var exact := true
	for index in blueprint.floors.size():
		var floor := blueprint.floors[index]
		if floor == null:
			continue
		var story_id := Ids.next(&"story")
		var story_height := clampf(floor.ceiling_height, MIN_STORY_HEIGHT, MAX_STORY_HEIGHT)
		var blocks: Array[Dictionary] = []
		var components: Array[Dictionary] = []
		var slab := blueprint.get_floor_slab(index)
		if slab.size() >= 3:
			blocks = rectilinear_blocks(slab)
			if blocks.is_empty() or not _on_structural_grid(slab):
				exact = false
				blocks = []
				var slab_bounds := _bounds_of(slab)
				if slab_bounds.size.x >= MIN_RUN and slab_bounds.size.y >= MIN_RUN:
					blocks.append({"block_id": Ids.next(&"block"), "rect": slab_bounds})
		else:
			for wall in floor.walls:
				if wall == null or wall.chord_length() < MIN_RUN:
					continue
				if wall.is_arc():
					exact = false
				components.append({
					"component_id": Ids.next(&"comp"),
					"kind": &"wall",
					"a": wall.start_pt,
					"b": wall.end_pt,
					"height": clampf(story_height, ExteriorDraft.MIN_COMPONENT_HEIGHT, ExteriorDraft.MAX_COMPONENT_HEIGHT),
					"thickness": clampf(wall.thickness, ExteriorDraft.MIN_COMPONENT_THICKNESS, ExteriorDraft.MAX_COMPONENT_THICKNESS),
				})
		stories.append({
			"story_id": story_id,
			"height": story_height,
			"blocks": blocks,
			"components": components,
			"features": {},
		})
	if stories.is_empty():
		stories.append(_blank_story())
	var thickness := ExteriorDraft.WALL_THICKNESS
	for floor in blueprint.floors:
		if floor != null and not floor.walls.is_empty() and floor.walls[0] != null:
			thickness = clampf(floor.walls[0].thickness, MIN_WALL_THICKNESS, MAX_WALL_THICKNESS)
			break
	return {
		"title": blueprint.name if not blueprint.name.strip_edges().is_empty() else "Untitled exterior",
		"stories": stories,
		"features": {"site": []},
		"props": _snapshot_props(blueprint),
		"legacy_exact": exact,
		"legacy_reason": "" if exact else LEGACY_LOSSY_REASON,
		"options": {
			"roof": roof_name(blueprint.roof_type),
			"facade": String(facade_option({"facade": blueprint.facade_material_id})),
			"lot_id": String(DEFAULT_LOT_ID),
			"use_tag": String(use_tag_option({"use_tag": blueprint.use_tag})),
			"thickness": thickness,
			"id": String(blueprint.id),
		},
	}


## Split a rectilinear slab into axis-aligned rectangles whose union is exactly
## the polygon. Empty when any edge is not axis-aligned or the union does not
## reproduce the polygon, so a caller can fall back instead of guessing.
## Every edge of a rectilinear polygon lies on a grid line, so each cell is
## wholly inside or outside and the union is exact by construction.
static func rectilinear_blocks(polygon: PackedVector2Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if polygon.size() < 4:
		return out
	var xs: Array[float] = []
	var ys: Array[float] = []
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		if not (a.is_finite() and b.is_finite()):
			return out
		if absf(a.x - b.x) > RECT_EPSILON and absf(a.y - b.y) > RECT_EPSILON:
			return out
		xs.append(a.x)
		ys.append(a.y)
	var columns := _sorted_unique_floats(xs)
	var rows := _sorted_unique_floats(ys)
	if columns.size() < 2 or rows.size() < 2:
		return out
	var width := columns.size() - 1
	var height := rows.size() - 1
	var inside: Array[bool] = []
	inside.resize(width * height)
	for row in height:
		for column in width:
			var centre := Vector2(
				(columns[column] + columns[column + 1]) * 0.5,
				(rows[row] + rows[row + 1]) * 0.5
			)
			inside[row * width + column] = Geom2D.point_in_polygon(centre, polygon)
	var used: Array[bool] = []
	used.resize(width * height)
	used.fill(false)
	var total := 0.0
	for row in height:
		for column in width:
			if not inside[row * width + column] or used[row * width + column]:
				continue
			var right := column
			while right + 1 < width and inside[row * width + right + 1] and not used[row * width + right + 1]:
				right += 1
			var bottom := row
			var can_grow := true
			while can_grow and bottom + 1 < height:
				for c in range(column, right + 1):
					if not inside[(bottom + 1) * width + c] or used[(bottom + 1) * width + c]:
						can_grow = false
						break
				if can_grow:
					bottom += 1
			for r in range(row, bottom + 1):
				for c in range(column, right + 1):
					used[r * width + c] = true
			var rect := Rect2(
				columns[column],
				rows[row],
				columns[right + 1] - columns[column],
				rows[bottom + 1] - rows[row]
			)
			total += rect.get_area()
			out.append({"block_id": Ids.next(&"block"), "rect": rect})
	if absf(total - absf(Geom2D.signed_area(polygon))) > 0.01:
		return []
	return out


static func _sorted_unique_floats(values: Array[float]) -> Array[float]:
	values.sort()
	var out: Array[float] = []
	for value in values:
		if out.is_empty() or absf(value - out[out.size() - 1]) > RECT_EPSILON:
			out.append(value)
	return out


## The Studio rebuilds walls on the 0.25 m structural grid, so a slab vertex off
## that grid cannot be reproduced exactly.
static func _on_structural_grid(polygon: PackedVector2Array) -> bool:
	for point in polygon:
		if absf(point.x * 4.0 - roundf(point.x * 4.0)) > RECT_EPSILON:
			return false
		if absf(point.y * 4.0 - roundf(point.y * 4.0)) > RECT_EPSILON:
			return false
	return true


## An empty Studio draft: one story, no blocks, no components.
static func blank_snapshot() -> Dictionary:
	var stories: Array[Dictionary] = [_blank_story()]
	return {
		"title": "Untitled exterior",
		"stories": stories,
		"features": {"site": []},
		"legacy_exact": true,
		"legacy_reason": "",
		"options": {
			"roof": "FLAT",
			"facade": String(BLANK_FACADE),
			"lot_id": String(DEFAULT_LOT_ID),
			"use_tag": String(DEFAULT_USE_TAG),
			"thickness": DEFAULT_WALL_THICKNESS,
		},
	}


static func _blank_story() -> Dictionary:
	var blocks: Array[Dictionary] = []
	var components: Array[Dictionary] = []
	return {
		"story_id": Ids.next(&"story"),
		"height": ExteriorDraft.DEFAULT_STORY_HEIGHT,
		"blocks": blocks,
		"components": components,
		"features": {},
	}


## Restore a decoded snapshot into a draft through the one state boundary.
static func apply_snapshot(draft: ExteriorDraft, snapshot_value: Dictionary) -> bool:
	if draft == null:
		return false
	var snapshot := ExteriorDraft.Snapshot.new()
	snapshot.title = str(snapshot_value.get("title", "Untitled exterior"))
	var stories: Array[Dictionary] = []
	var raw_stories: Variant = snapshot_value.get("stories", [])
	if raw_stories is Array:
		for raw in raw_stories as Array:
			if raw is Dictionary:
				stories.append((raw as Dictionary).duplicate(true))
	snapshot.stories = stories
	var features: Variant = snapshot_value.get("features", {})
	snapshot.features = (features as Dictionary).duplicate(true) if features is Dictionary else {}
	return draft.restore(snapshot)


## Move matching openings onto a rebuilt shell: a block edit keeps its windows
## when the wall run itself did not move. Returns the number of walls updated.
static func carry_openings(source: BuildingBlueprint, target: BuildingBlueprint) -> int:
	if source == null or target == null:
		return 0
	var carried := 0
	for index in mini(source.floors.size(), target.floors.size()):
		var old_floor := source.floors[index]
		var new_floor := target.floors[index]
		if old_floor == null or new_floor == null:
			continue
		for new_wall in new_floor.walls:
			if new_wall == null:
				continue
			for old_wall in old_floor.walls:
				if old_wall == null or old_wall.openings.is_empty():
					continue
				if not _same_run(new_wall, old_wall):
					continue
				for opening in old_wall.openings:
					if opening is Dictionary:
						new_wall.openings.append((opening as Dictionary).duplicate(true))
				carried += 1
				break
			if not new_wall.openings.is_empty():
				new_wall.sanitize_openings()
	return carried


static func _same_run(a: WallSegment, b: WallSegment) -> bool:
	var tolerance := 0.001
	if a.start_pt.distance_to(b.start_pt) <= tolerance and a.end_pt.distance_to(b.end_pt) <= tolerance:
		return true
	return a.start_pt.distance_to(b.end_pt) <= tolerance and a.end_pt.distance_to(b.start_pt) <= tolerance



# --- feature meshes -----------------------------------------------------------


## Resolve every W3 feature into one versioned group set. The blueprint is
## already complete; this pass only reads it and the authored values, so the
## preview, the saved shell and the runtime bake cannot disagree.
static func _resolve_feature_meshes(
	safe: Dictionary,
	blueprint: BuildingBlueprint,
	story_views: Array[Dictionary],
	facade_results: Array[Dictionary],
	massing: Dictionary,
	facade: StringName,
	thickness: float
) -> Dictionary:
	var origin := blueprint.footprint_centroid()
	var materials := BuildingMaterials.all()
	var sets: Dictionary = {}
	for group_id in GROUP_ORDER:
		sets[group_id] = MeshSurfaceSet.new()
	var issues: Array[Dictionary] = []
	var breakdown: Array[Dictionary] = []

	_append_shell_group(sets[GROUP_SHELL] as MeshSurfaceSet, blueprint, story_views, origin)
	var facade_totals := _append_facade_group(
		sets[GROUP_FACADE] as MeshSurfaceSet, story_views, facade_results, facade, thickness, origin
	)
	var details_totals := _append_details_group(
		sets[GROUP_DETAILS] as MeshSurfaceSet, story_views, origin, issues
	)
	var site_totals := _append_site_group(
		safe, blueprint, origin, issues
	)
	var massing_totals := _append_massing_group(
		sets[GROUP_MASSING] as MeshSurfaceSet, massing, origin, issues
	)
	var roof_totals := _append_roof_group(
		sets[GROUP_ROOFS] as MeshSurfaceSet, safe, blueprint, origin, materials, issues
	)

	if int(facade_totals["finishes_cents"]) > 0:
		breakdown.append({"id": &"facade_finishes", "label": "Facade finishes",
			"cents": int(facade_totals["finishes_cents"])})
	if int(facade_totals["curve_cents"]) > 0:
		breakdown.append({"id": &"curved_walls", "label": "Curved exterior walls",
			"cents": int(facade_totals["curve_cents"])})
	if int(details_totals["cents"]) > 0:
		breakdown.append({"id": &"details", "label": "Exterior details",
			"cents": int(details_totals["cents"])})
	if int(site_totals["cents"]) > 0:
		breakdown.append({"id": &"site_work", "label": "Site work",
			"cents": int(site_totals["cents"])})
	if int(massing_totals["cents"]) > 0:
		breakdown.append({"id": &"massing", "label": "Split levels and access",
			"cents": int(massing_totals["cents"])})
	if int(roof_totals["cents"]) > 0:
		breakdown.append({"id": &"roof_pieces", "label": "Roof pieces",
			"cents": int(roof_totals["cents"])})

	var group_rows: Array[Dictionary] = []
	var merged := MeshSurfaceSet.new()
	var site_mesh: ArrayMesh = site_totals.get("mesh", ArrayMesh.new())
	for group_id in GROUP_ORDER:
		var set := sets[group_id] as MeshSurfaceSet
		var mesh := site_mesh if group_id == GROUP_SITE else set.commit(materials)
		var ids := set.material_ids()
		var triangles := set.triangle_count()
		if group_id == GROUP_SITE:
			triangles = mesh.get_faces().size() / 3
			for index in mesh.get_surface_count():
				var mat := mesh.surface_get_material(index)
				ids.append(mat.get_meta("finish", _material_id_for(mat, materials)))
		else:
			_append_mesh(mesh, merged, materials, Vector2.ZERO)
		group_rows.append({
			"id": group_id,
			"kind": group_id,
			"mesh": mesh,
			"surface_count": mesh.get_surface_count(),
			"triangle_count": triangles,
			"material_ids": ids,
			"empty": triangles == 0,
		})
	var combined := merged.commit(materials)
	_copy_site_surfaces(site_mesh, combined, Vector2.ZERO)

	var cents := int(facade_totals["finishes_cents"]) + int(facade_totals["curve_cents"])
	cents += int(details_totals["cents"]) + int(site_totals["cents"])
	cents += int(massing_totals["cents"]) + int(roof_totals["cents"])
	var quantities: Dictionary = massing.get("quantities", {})
	var summary := {
		"version": FEATURE_VERSION,
		"roofs": {
			"piece_count": int(roof_totals["piece_count"]),
			"profiles": roof_totals["profiles"],
			"cents": int(roof_totals["cents"]),
		},
		"facade": {
			"openings": int(facade_totals["openings"]),
			"detached": int(facade_totals["detached"]),
			"panels": int(facade_totals["panels"]),
			"finishes_cents": int(facade_totals["finishes_cents"]),
		},
		"details": {
			"placements": int(details_totals["placements"]),
			"cents": int(details_totals["cents"]),
		},
		"site": {
			"items": int(site_totals["items"]),
			"footprint_area_m2": float(site_totals["footprint_area_m2"]),
			"cents": int(site_totals["cents"]),
		},
		"massing": {
			"story_count": int(quantities.get("story_count", 0)),
			"stack_count": int(quantities.get("stack_count", 0)),
			"curve_count": int(quantities.get("curve_count", 0)),
			"platform_count": int(quantities.get("platform_count", 0)),
			"cents": int(massing_totals["cents"]),
		},
	}
	var groups := {
		"version": GROUP_VERSION,
		"units": "metres",
		"origin": origin,
		"items": group_rows,
		"mesh": combined,
	}
	return {
		"features": summary,
		"groups": groups,
		"mesh": groups["mesh"],
		"issues": issues,
		"breakdown": breakdown,
		"cents": cents,
	}


static func _append_shell_group(
	surfaces: MeshSurfaceSet,
	blueprint: BuildingBlueprint,
	story_views: Array[Dictionary],
	origin: Vector2
) -> void:
	for index in blueprint.floors.size():
		var floor := blueprint.floors[index]
		if floor == null:
			continue
		var base := blueprint.floor_base_y(index)
		var holes: Array[PackedVector2Array] = []
		if index < story_views.size():
			holes = _copy_loops(story_views[index].get("courtyard_loops", []))
		append_slab_with_holes(surfaces, blueprint.get_floor_slab(index), holes, base, origin)
		WallMeshBuilder.append_floor(floor, surfaces, base, origin)
		BuildingShellBuilder.STOCK.tower_floor(surfaces, blueprint, index, base, origin)


## Slab faces around courtyard holes. A horizontal band decomposition keeps an
## arbitrary hole exact: clip_polygons() returns the boundary and the hole as two
## loops, not a triangulable ring, so the bands below pair outer/hole crossings
## with the even-odd rule instead.
static func append_slab_with_holes(
	surfaces: MeshSurfaceSet,
	outer: PackedVector2Array,
	holes: Array[PackedVector2Array],
	base: float,
	origin: Vector2 = Vector2.ZERO
) -> void:
	if outer.size() < 3:
		return
	var clean_holes: Array[PackedVector2Array] = []
	for raw_hole in holes:
		if raw_hole.size() >= 3 and Geom2D.is_simple(raw_hole):
			clean_holes.append(raw_hole)
	if clean_holes.is_empty():
		_append_slab_polygon(surfaces, Geom2D.to_ccw(outer), base, origin)
		return
	_append_slab_bands(surfaces, Geom2D.to_ccw(outer), clean_holes, base, origin)


## Every edge crossing a horizontal band, sorted and paired. Bands partition the
## ring, so no triangle overlaps another and the courtyard stays open.
static func _append_slab_bands(
	surfaces: MeshSurfaceSet,
	outer: PackedVector2Array,
	holes: Array[PackedVector2Array],
	base: float,
	origin: Vector2
) -> void:
	var loops: Array[PackedVector2Array] = [outer]
	for hole in holes:
		loops.append(Geom2D.to_ccw(hole))
	var levels: Array[float] = []
	for loop in loops:
		for point in loop:
			levels.append(point.y)
	levels.sort()
	var unique: Array[float] = []
	for level in levels:
		if unique.is_empty() or absf(unique[unique.size() - 1] - level) > 0.0001:
			unique.append(level)
	for band in range(unique.size() - 1):
		var y0 := unique[band]
		var y1 := unique[band + 1]
		if y1 - y0 <= 0.0001:
			continue
		var mid := (y0 + y1) * 0.5
		var crossings: Array[float] = []
		for loop in loops:
			var count := loop.size()
			for i in count:
				var a := loop[i]
				var b := loop[(i + 1) % count]
				if (a.y <= mid and b.y > mid) or (b.y <= mid and a.y > mid):
					crossings.append(a.x + (mid - a.y) * (b.x - a.x) / (b.y - a.y))
		crossings.sort()
		for i in range(0, crossings.size() - 1, 2):
			var x0 := crossings[i]
			var x1 := crossings[i + 1]
			if x1 - x0 <= 0.0001:
				continue
			var p0 := Vector3(x0 - origin.x, base, y0 - origin.y)
			var p1 := Vector3(x1 - origin.x, base, y0 - origin.y)
			var p2 := Vector3(x1 - origin.x, base, y1 - origin.y)
			var p3 := Vector3(x0 - origin.x, base, y1 - origin.y)
			surfaces.add_quad(p0, p1, p2, p3, Vector3.UP, SLAB_MATERIAL)
			var q0 := Vector3(x0 - origin.x, base - SLAB_THICKNESS, y0 - origin.y)
			var q1 := Vector3(x1 - origin.x, base - SLAB_THICKNESS, y0 - origin.y)
			var q2 := Vector3(x1 - origin.x, base - SLAB_THICKNESS, y1 - origin.y)
			var q3 := Vector3(x0 - origin.x, base - SLAB_THICKNESS, y1 - origin.y)
			surfaces.add_quad(q0, q1, q2, q3, Vector3.DOWN, SLAB_MATERIAL)


static func _append_slab_polygon(
	surfaces: MeshSurfaceSet,
	polygon: PackedVector2Array,
	base: float,
	origin: Vector2
) -> void:
	var indices := Geom2D.triangulate(polygon)
	if indices.is_empty():
		return
	for i in range(0, indices.size() - 2, 3):
		var a := polygon[indices[i]] - origin
		var b := polygon[indices[i + 1]] - origin
		var c := polygon[indices[i + 2]] - origin
		surfaces.add_triangle(Vector3(a.x, base, a.y), Vector3(b.x, base, b.y),
			Vector3(c.x, base, c.y), Vector3.UP, SLAB_MATERIAL)
		surfaces.add_triangle(Vector3(c.x, base - SLAB_THICKNESS, c.y),
			Vector3(b.x, base - SLAB_THICKNESS, b.y),
			Vector3(a.x, base - SLAB_THICKNESS, a.y), Vector3.DOWN, SLAB_MATERIAL)


## Glass, frames, reveals and trim, plus the open walls and curves the shell
## floor does not own. Finish money is the upgrade only: the shell price already
## covers the plain wall and the openings on it.
static func _append_facade_group(
	surfaces: MeshSurfaceSet,
	story_views: Array[Dictionary],
	facade_results: Array[Dictionary],
	facade: StringName,
	thickness: float,
	origin: Vector2
) -> Dictionary:
	var totals := {
		"openings": 0, "detached": 0, "panels": 0,
		"finishes_cents": 0, "curve_cents": 0,
	}
	var curve_area := 0.0
	var curve_openings := 0
	var o3 := Vector3(origin.x, 0.0, origin.y)
	for index in mini(story_views.size(), facade_results.size()):
		var result: Dictionary = facade_results[index]
		var story: Dictionary = story_views[index]
		var base := float(story.get("elevation", 0.0))
		var openings_bucket: Dictionary = result.get("openings", {})
		var runs: Array = openings_bucket.get("runs", [])
		var descriptors: Array = openings_bucket.get("descriptors", [])
		totals["finishes_cents"] = int(totals["finishes_cents"]) + int(
			(result.get("finishes", {}) as Dictionary).get("cost_cents", 0)
		)

		for raw in descriptors:
			if not (raw is Dictionary):
				continue
			var descriptor: Dictionary = raw
			var status := StringName(str(descriptor.get("status", &"")))
			if status == &"placed":
				totals["openings"] = int(totals["openings"]) + 1
			elif status == &"detached":
				totals["detached"] = int(totals["detached"]) + 1
			var panels: Array = descriptor.get("panels", [])
			totals["panels"] = int(totals["panels"]) + panels.size()
			var run_id := StringName(str(descriptor.get("run_id", &"")))
			var base_material := _material_for_run(result, run_id, facade)
			for raw_panel in panels:
				if not (raw_panel is Dictionary):
					continue
				var panel: Dictionary = raw_panel
				var corners: Array = panel.get("corners", [])
				if corners.size() < 4:
					continue
				var normal_value: Variant = panel.get("normal", Vector3.UP)
				var normal: Vector3 = normal_value if normal_value is Vector3 else Vector3.UP
				var slot := StringName(str(panel.get("slot", &"")))
				var material := BuildingMaterials.slot_material(slot, base_material)
				surfaces.add_quad(
					(corners[0] as Vector3) - o3,
					(corners[1] as Vector3) - o3,
					(corners[2] as Vector3) - o3,
					(corners[3] as Vector3) - o3,
					normal, material
				)

		for raw in runs:
			if not (raw is Dictionary):
				continue
			var run: Dictionary = raw
			if not bool(run.get("open_wall", false)):
				continue
			var run_id := StringName(str(run.get("run_id", &"")))
			var wall := _wall_from_run(run, result, facade, thickness)
			if wall == null:
				continue
			for raw_descriptor in descriptors:
				if not (raw_descriptor is Dictionary):
					continue
				var descriptor: Dictionary = raw_descriptor
				if StringName(str(descriptor.get("status", &""))) != &"placed":
					continue
				if StringName(str(descriptor.get("run_id", &""))) != run_id:
					continue
				var opened := _opening_from_descriptor(wall, descriptor)
				if not opened.is_empty():
					wall.openings.append(opened)
			wall.sanitize_openings()
			var y := float(run.get("base_y", base))
			for piece in wall.tessellate(WallSegment.ARC_SEGMENTS):
				WallMeshBuilder.append_wall(piece, surfaces, y, origin)
			if _run_is_curve(run):
				curve_area += float(run.get("length", wall.chord_length())) * wall.height
				for opening in wall.openings:
					curve_openings += BuildingCosts.opening_cost(opening)

	var multiplier := BuildingCosts.facade_multiplier(facade)
	var raw_cents := roundi(curve_area * float(BuildingCosts.WALL_PER_M2)) + curve_openings
	totals["curve_cents"] = BuildingCosts.round_to_100(roundi(float(raw_cents) * multiplier))
	return totals


static func _run_is_curve(run: Dictionary) -> bool:
	if StringName(str(run.get("source_kind", &""))) == &"curve":
		return true
	return str(run.get("run_id", "")).ends_with("|curve")


static func _wall_from_run(
	run: Dictionary,
	facade_result: Dictionary,
	facade: StringName,
	thickness: float
) -> WallSegment:
	var start_value: Variant = run.get("start", run.get("a", null))
	var end_value: Variant = run.get("end", run.get("b", null))
	if not (start_value is Vector2) or not (end_value is Vector2):
		return null
	var wall := WallSegment.new()
	wall.start_pt = start_value
	wall.end_pt = end_value
	wall.arc_bulge = clampf(float(run.get("arc_bulge", run.get("bulge", 0.0))),
		-WallSegment.MAX_ARC_BULGE, WallSegment.MAX_ARC_BULGE)
	wall.height = clampf(float(run.get("height", 3.0)),
		WallSegment.MIN_HEIGHT, WallSegment.MAX_HEIGHT)
	wall.thickness = clampf(float(run.get("thickness", thickness)),
		WallSegment.MIN_THICKNESS, WallSegment.MAX_THICKNESS)
	var run_id := StringName(str(run.get("run_id", &"")))
	wall.material_id = _material_for_run(facade_result, run_id, facade)
	wall.refresh_kind()
	return wall


static func _append_details_group(
	surfaces: MeshSurfaceSet,
	story_views: Array[Dictionary],
	origin: Vector2,
	issues: Array[Dictionary]
) -> Dictionary:
	var totals := {"placements": 0, "cents": 0}
	var context := ExteriorDetails.context_from_stories(story_views, 0.0)
	var materials := BuildingMaterials.all()
	for story in story_views:
		var features: Dictionary = story.get("features", {})
		var rows: Variant = features.get("details", [])
		if not (rows is Array) or (rows as Array).is_empty():
			continue
		var bucket := ExteriorDetails.assemble_bucket(rows, context)
		totals["placements"] = int(totals["placements"]) + int(bucket.get("placement_count", 0))
		totals["cents"] = int(totals["cents"]) + int(bucket.get("cost_cents", 0))
		for raw in bucket.get("issues", []) as Array:
			if raw is Dictionary:
				issues.append(_feature_issue(raw as Dictionary, "Details"))
		for raw in bucket.get("details", []) as Array:
			if raw is Dictionary:
				_append_mesh(ExteriorDetails.build_mesh(raw as Dictionary), surfaces, materials, origin)
	return totals


## Site pages carry independent UVs and shader materials. The palette
## accumulator only accepts positions, normals and palette identifiers.
static func _copy_site_surfaces(source: ArrayMesh, target: ArrayMesh, origin: Vector2) -> void:
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		if origin != Vector2.ZERO:
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for i in vertices.size():
				vertices[i] -= Vector3(origin.x, 0, origin.y)
			arrays[Mesh.ARRAY_VERTEX] = vertices
		target.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		target.surface_set_material(target.get_surface_count() - 1, source.surface_get_material(surface))


## Rebuild only the detached site for the Studio and placement ghost.
static func site_mesh_for(blueprint: BuildingBlueprint, centered: bool = true) -> ArrayMesh:
	if blueprint == null or not blueprint.has_authoring():
		return null
	var snapshot := snapshot_from_blueprint(blueprint)
	var origin := blueprint.footprint_centroid() if centered else Vector2.ZERO
	return _append_site_group(snapshot, blueprint, origin, []).get("mesh")


static func _append_site_group(
	safe: Dictionary,
	blueprint: BuildingBlueprint,
	origin: Vector2,
	issues: Array[Dictionary]
) -> Dictionary:
	var totals := {"items": 0, "footprint_area_m2": 0.0, "cents": 0}
	var features: Dictionary = safe.get("features", {})
	var site_value: Variant = features.get("site", [])
	if site_value == null:
		return totals
	if not (site_value is Array or site_value is Dictionary):
		return totals
	if site_value is Array and (site_value as Array).is_empty():
		return totals
	var plan := _site_plan_from_feature(site_value)
	var items: Array = plan.get("items", [])
	if items.is_empty():
		return totals
	var options: Dictionary = safe.get("options", {})
	var lot := lot_preset(lot_id_option(options))
	var context := {
		"lot": lot["bounds"],
		"shell": blueprint.compute_footprint_polygon(),
	}
	var preview := SitePlan.preview(plan, context)
	preview["local_space"] = true
	var mesh := ArrayMesh.new()
	_copy_site_surfaces(SitePreview.build_mesh(preview), mesh, origin)
	totals["mesh"] = mesh
	totals["items"] = items.size()
	totals["footprint_area_m2"] = float(preview.get("footprint_area_m2", 0.0))
	totals["cents"] = int((preview.get("cost", {}) as Dictionary).get("total_cents", 0))
	for raw in preview.get("issues", []) as Array:
		if raw is Dictionary:
			issues.append(_feature_issue(raw as Dictionary, "Site"))
	return totals


## Feature roofs replace the legacy single roof. The shell price already charged
## one roof, so this line bills only the positive difference in costable area.
## The site bucket may be a plan dictionary or the older bare array of item rows.
static func _site_plan_from_feature(value: Variant) -> Dictionary:
	if value is Dictionary:
		return SitePlan.from_feature(value)
	if value is Array:
		var rows: Array = value
		if not rows.is_empty() and rows[0] is Dictionary and (rows[0] as Dictionary).has("items"):
			return SitePlan.from_feature(rows[0])
		return SitePlan.normalize({"items": rows})
	return SitePlan.from_feature(value)


static func _append_roof_group(
	surfaces: MeshSurfaceSet,
	safe: Dictionary,
	blueprint: BuildingBlueprint,
	origin: Vector2,
	materials: Dictionary,
	issues: Array[Dictionary]
) -> Dictionary:
	var totals := {"piece_count": 0, "profiles": [], "cents": 0}
	var features: Dictionary = safe.get("features", {})
	var rows: Variant = features.get("roofs", [])
	if not (rows is Array) or (rows as Array).is_empty():
		RoofGenerator.append_roof(blueprint, surfaces, origin)
		return totals
	var pieces: Array = []
	for raw in rows as Array:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = (raw as Dictionary).duplicate(true)
		var outline := _vector_loop(row.get("outline", null))
		if not outline.is_empty():
			row["outline"] = outline
		if not row.has("base_y"):
			row["base_y"] = blueprint.total_height()
		pieces.append(row)
	if pieces.is_empty():
		RoofGenerator.append_roof(blueprint, surfaces, origin)
		return totals
	var result := RoofPiecePlanner.build_many(pieces, materials)
	var mesh_value: Variant = result.get("mesh", null)
	if mesh_value is ArrayMesh:
		_append_mesh(mesh_value as ArrayMesh, surfaces, materials, origin)
	totals["piece_count"] = int(result.get("piece_count", pieces.size()))
	var profiles: Array[StringName] = []
	for raw in result.get("pieces", []) as Array:
		if raw is Dictionary:
			profiles.append(StringName(str((raw as Dictionary).get("profile", &""))))
	totals["profiles"] = profiles
	for raw in result.get("issues", []) as Array:
		if raw is Dictionary:
			issues.append(_feature_issue(raw as Dictionary, "Roofs"))
	var quantities: Dictionary = result.get("quantities", {})
	var area := float(quantities.get("costable_area_m2",
		quantities.get("roof_surface_area_m2", 0.0)))
	var piece_cents := 0
	for raw_piece in result.get("piece_results", []) as Array:
		if not (raw_piece is Dictionary):
			continue
		var piece: Dictionary = raw_piece
		var piece_quantities: Dictionary = piece.get("quantities", {})
		# A piece row carries roof_surface_area_m2; costable_area_m2 exists only
		# on the aggregate. Reading the missing key priced every piece at zero.
		var piece_area := float(piece_quantities.get("roof_surface_area_m2", 0.0))
		var piece_profile := StringName(str(piece.get("profile", "flat")))
		piece_cents += roundi(piece_area * float(
			BuildingCosts.roof_unit_cost(_roof_type_for_profile(piece_profile))))
	if piece_cents == 0:
		var profile := RoofProfileCatalog.resolve(str(result.get("profile", "flat")))
		piece_cents = roundi(area * float(BuildingCosts.roof_unit_cost(_roof_type_for_profile(profile))))
	var included := roundi(BuildingCosts.roof_area(blueprint) * float(
		BuildingCosts.roof_unit_cost(blueprint.effective_roof_type_name())))
	var delta := maxi(0, piece_cents - included)
	var multiplier := BuildingCosts.facade_multiplier(blueprint.facade_material_id)
	totals["cents"] = BuildingCosts.round_to_100(roundi(float(delta) * multiplier))
	return totals


## A stored outline is primitive-encoded ([[x, y], ...]) after authoring, but a
## live draft carries PackedVector2Array. Accept both.
static func _vector_loop(value: Variant) -> PackedVector2Array:
	if value is PackedVector2Array:
		return value as PackedVector2Array
	var out := PackedVector2Array()
	if value is Array:
		for raw in value as Array:
			if raw is Vector2:
				out.append(raw as Vector2)
			elif raw is Array and (raw as Array).size() >= 2:
				out.append(Vector2(float((raw as Array)[0]), float((raw as Array)[1])))
	return out


static func _roof_type_for_profile(profile: StringName) -> StringName:
	match profile:
		&"parapet":
			return &"PARAPET"
		&"gable", &"dutch":
			return &"GABLE"
		&"hip":
			return &"HIP"
		&"mansard", &"gambrel":
			return &"MANSARD"
		_:
			return &"FLAT"


static func _append_massing_group(
	surfaces: MeshSurfaceSet,
	massing: Dictionary,
	origin: Vector2,
	issues: Array[Dictionary]
) -> Dictionary:
	var totals := {"cents": int(massing.get("massing_cents", 0))}
	for raw in massing.get("issues", []) as Array:
		if raw is Dictionary:
			issues.append(_feature_issue(raw as Dictionary, "Massing"))
	for raw_platform in massing.get("platforms", []) as Array:
		if not (raw_platform is Dictionary):
			continue
		var platform: Dictionary = raw_platform
		for raw_part in platform.get("parts", []) as Array:
			if not (raw_part is Dictionary):
				continue
			var part: Dictionary = raw_part
			match StringName(str(part.get("kind", &""))):
				&"slab":
					var polygon: Variant = part.get("polygon", null)
					if polygon is PackedVector2Array:
						_append_prism(
							surfaces, polygon as PackedVector2Array,
							float(part.get("bottom_y", 0.0)),
							float(part.get("top_y", 0.0)),
							&"concrete", origin
						)
				&"skirt", &"retaining":
					var a: Variant = part.get("a", null)
					var b: Variant = part.get("b", null)
					if (a is Vector2) and (b is Vector2):
						var bottom := float(part.get("bottom_y", 0.0))
						var top := float(part.get("top_y", 0.0))
						if top - bottom > 0.0001:
							_append_run(
								surfaces, a as Vector2, b as Vector2, bottom,
								top - bottom,
								clampf(float(part.get("thickness", 0.3)),
									MIN_WALL_THICKNESS, MAX_WALL_THICKNESS),
								&"concrete"
							)
	return totals


## A closed prism from a CCW plan loop. Split-level pads use it for their slab.
static func _append_prism(
	surfaces: MeshSurfaceSet,
	polygon: PackedVector2Array,
	bottom: float,
	top: float,
	material: StringName,
	origin: Vector2
) -> void:
	var loop := Geom2D.to_ccw(polygon)
	if loop.size() < 3 or top <= bottom:
		return
	var indices := Geom2D.triangulate(loop)
	for i in range(0, indices.size() - 2, 3):
		var a := loop[indices[i]] - origin
		var b := loop[indices[i + 1]] - origin
		var c := loop[indices[i + 2]] - origin
		surfaces.add_triangle(Vector3(a.x, top, a.y), Vector3(b.x, top, b.y),
			Vector3(c.x, top, c.y), Vector3.UP, material)
		surfaces.add_triangle(Vector3(c.x, bottom, c.y), Vector3(b.x, bottom, b.y),
			Vector3(a.x, bottom, a.y), Vector3.DOWN, material)
	for i in loop.size():
		var p0 := loop[i] - origin
		var p1 := loop[(i + 1) % loop.size()] - origin
		var delta := p1 - p0
		if delta.length_squared() <= 0.0000001:
			continue
		var normal := Vector3(delta.y, 0.0, -delta.x).normalized()
		surfaces.add_quad(
			Vector3(p0.x, bottom, p0.y), Vector3(p1.x, bottom, p1.y),
			Vector3(p1.x, top, p1.y), Vector3(p0.x, top, p0.y),
			normal, material
		)


## Merge an already-built feature mesh into a group without losing its normals.
## Materials are matched by identity to the session palette, so one surface per
## material still holds.
static func _append_mesh(
	mesh: ArrayMesh,
	surfaces: MeshSurfaceSet,
	materials: Dictionary,
	origin: Vector2
) -> void:
	if mesh == null:
		return
	var o3 := Vector3(origin.x, 0.0, origin.y)
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			indices = PackedInt32Array()
			for i in vertices.size():
				indices.append(i)
		var normals := PackedVector3Array()
		var normal_value: Variant = arrays[Mesh.ARRAY_NORMAL]
		if normal_value is PackedVector3Array:
			normals = normal_value
		var material := _material_id_for(mesh.surface_get_material(surface), materials)
		for i in range(0, indices.size() - 2, 3):
			var ia := indices[i]
			var ib := indices[i + 1]
			var ic := indices[i + 2]
			if ia < 0 or ib < 0 or ic < 0:
				continue
			if ia >= vertices.size() or ib >= vertices.size() or ic >= vertices.size():
				continue
			var a := vertices[ia] - o3
			var b := vertices[ib] - o3
			var c := vertices[ic] - o3
			if normals.size() > ia and normals.size() > ib and normals.size() > ic:
				surfaces.add_triangle_normals(a, b, c, normals[ia], normals[ib], normals[ic], material)
			else:
				var face := (b - a).cross(c - a)
				if face.length_squared() <= 0.0000000001:
					continue
				surfaces.add_triangle(a, b, c, face.normalized(), material)


static func _material_id_for(material: Variant, materials: Dictionary) -> StringName:
	if material is Material:
		for key in materials.keys():
			if materials[key] == material:
				return StringName(key)
	return &"concrete"


## Deterministic over the authored value and every resolved group. Two runs with
## the same input must answer the same number; a mesh edit that changes a group
## changes it too.
static func _assembly_signature(authoring: Dictionary, resolved: Dictionary, cents: int) -> int:
	var groups: Array = []
	var group_items: Array = (resolved.get("groups", {}) as Dictionary).get("items", [])
	for raw in group_items:
		if not (raw is Dictionary):
			continue
		var group: Dictionary = raw
		groups.append({
			"id": str(group.get("id", &"")),
			"triangles": int(group.get("triangle_count", 0)),
			"materials": group.get("material_ids", []),
		})
	return hash(var_to_bytes({
		"authoring": authoring,
		"features": resolved.get("features", {}),
		"groups": groups,
		"cents": cents,
	}))


static func _feature_issue(issue: Dictionary, label: String) -> Dictionary:
	var out := issue.duplicate(true)
	var reason := str(out.get("reason", "check the feature")).strip_edges()
	out["reason"] = "%s: %s" % [label, reason]
	if not out.has("target_id"):
		out["target_id"] = &""
	return out


# --- saved blueprint handoff --------------------------------------------------


## The authoring record as story views: blocks, components, compiled loops and
## the elevation the saved shell uses. The runtime bake and the preview read the
## same rows, so a courtyard and a detail anchor resolve the same way.
static func authoring_story_views(blueprint: BuildingBlueprint) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if blueprint == null or not blueprint.has_authoring():
		return out
	var snapshot := snapshot_from_authoring(blueprint.authoring)
	var stories: Array = snapshot.get("stories", [])
	for index in stories.size():
		if not (stories[index] is Dictionary):
			continue
		var story: Dictionary = (stories[index] as Dictionary).duplicate(true)
		var compiled := ExteriorShapeKernel.compile(story_sources(story))
		var story_id := StringName(str(story.get("story_id", &"")))
		var height := clampf(float(story.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
			MIN_STORY_HEIGHT, MAX_STORY_HEIGHT)
		var elevation := 0.0
		if index < blueprint.floors.size():
			elevation = blueprint.floor_base_y(index)
		var view := {
			"id": story_id,
			"story_id": story_id,
			"label": "Story %d" % (index + 1),
			"height": height,
			"elevation": elevation,
			"blocks": _copy_rows(story.get("blocks", [])),
			"components": _copy_rows(story.get("components", [])),
			"features": _copy_features(story.get("features", {})),
			"is_closed": bool(compiled["is_closed"]),
			"has_envelope": bool(compiled["has_envelope"]),
			"area": float(compiled["area"]),
			"issues": [],
			"source_summary": (compiled["source_summary"] as Dictionary).duplicate(true),
			"exterior_loops": _copy_loops(compiled["exterior_loops"]),
			"courtyard_loops": _copy_loops(compiled["courtyard_loops"]),
		}
		var stack_id := StringName(str(story.get("stack_id", "")))
		if not String(stack_id).is_empty():
			view["stack_id"] = stack_id
		out.append(view)
	return out


## Building-owned features of a saved blueprint: open walls, curves, facade
## panels, details and split-level pads. Site work stays in the lot group: moving
## a building must never drag the driveway with it.
static func append_authoring_features(
	blueprint: BuildingBlueprint,
	surfaces: MeshSurfaceSet,
	origin: Vector2 = Vector2.ZERO
) -> void:
	if blueprint == null or not blueprint.has_authoring():
		return
	var views := authoring_story_views(blueprint)
	if views.is_empty():
		return
	var snapshot := snapshot_from_authoring(blueprint.authoring)
	var features: Dictionary = snapshot.get("features", {})
	var massing := _resolve_massing({"features": features, "stories": views})
	var thickness := _blueprint_thickness(blueprint)
	var facade_results: Array[Dictionary] = []
	for view in views:
		var story_id := StringName(str(view.get("story_id", &"")))
		var extra := _extra_runs_for_story(massing, story_id)
		facade_results.append(_evaluate_facade(
			view, extra, float(view.get("elevation", 0.0)),
			blueprint.facade_material_id, thickness
		))
	_append_facade_group(
		surfaces, views, facade_results, blueprint.facade_material_id, thickness, origin
	)
	var issues: Array[Dictionary] = []
	_append_details_group(surfaces, views, origin, issues)
	_append_massing_group(surfaces, massing, origin, issues)


static func append_authoring_roof(
	blueprint: BuildingBlueprint,
	surfaces: MeshSurfaceSet,
	origin: Vector2 = Vector2.ZERO
) -> void:
	if blueprint == null:
		return
	if not blueprint.has_authoring():
		RoofGenerator.append_roof(blueprint, surfaces, origin)
		return
	var snapshot := snapshot_from_authoring(blueprint.authoring)
	var features: Dictionary = snapshot.get("features", {})
	var rows: Variant = features.get("roofs", [])
	if not (rows is Array) or (rows as Array).is_empty():
		RoofGenerator.append_roof(blueprint, surfaces, origin)
		return
	var issues: Array[Dictionary] = []
	_append_roof_group(surfaces, {"features": features, "options": snapshot.get("options", {})},
		blueprint, origin, BuildingMaterials.all(), issues)


static func _blueprint_thickness(blueprint: BuildingBlueprint) -> float:
	if blueprint.floors.is_empty() or blueprint.floors[0] == null:
		return DEFAULT_WALL_THICKNESS
	for raw in blueprint.floors[0].walls:
		if raw != null:
			return clampf((raw as WallSegment).thickness, MIN_WALL_THICKNESS, MAX_WALL_THICKNESS)
	return DEFAULT_WALL_THICKNESS

# --- preview mesh ------------------------------------------------------------


## One story's mesh at `base_y`. The Studio builds one per story, so story
## isolation can hide a single storey. Blocks draw their compiled exterior, a
## story with no envelope still draws its blocks, and fences and half walls draw
## as their own runs.
##
## `openings_floor` is the projected blueprint floor for this story. When it has
## a wall on a span's exact run, that wall's openings are cut into the preview,
## so a reopened legacy shell shows the windows it will save.
static func build_story_mesh(
	story: Dictionary,
	base_y: float,
	options: Dictionary = {},
	openings_floor: FloorData = null
) -> ArrayMesh:
	var surfaces := MeshSurfaceSet.new()
	_append_story(surfaces, story, base_y, options, openings_floor)
	return surfaces.commit(BuildingMaterials.all())


## One story of a blueprint exactly as saved: its slab and its walls, openings
## included. The Studio uses this when the draft cannot represent the shell.
static func build_blueprint_story_mesh(blueprint: BuildingBlueprint, index: int, base_y: float) -> ArrayMesh:
	var surfaces := MeshSurfaceSet.new()
	if blueprint != null and index >= 0 and index < blueprint.floors.size():
		var floor := blueprint.floors[index]
		if floor != null:
			var slab := blueprint.get_floor_slab(index)
			if slab.size() >= 3:
				_append_slab(surfaces, slab, base_y)
			for wall in floor.walls:
				if wall != null:
					WallMeshBuilder.append_wall(wall, surfaces, base_y)
	return surfaces.commit(BuildingMaterials.all())


static func _append_story(
	surfaces: MeshSurfaceSet,
	story: Dictionary,
	base_y: float,
	options: Dictionary,
	openings_floor: FloorData = null
) -> void:
	var facade := facade_option(options)
	var thickness := thickness_option(options)
	var height := clampf(float(story.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
		MIN_STORY_HEIGHT, MAX_STORY_HEIGHT)
	var compiled := ExteriorShapeKernel.compile(story_sources(story))
	for raw_loop in compiled["exterior_loops"] as Array:
		_append_slab(surfaces, raw_loop as PackedVector2Array, base_y)
	for raw_span in compiled["spans"] as Array:
		if not (raw_span is Dictionary):
			continue
		var span: Dictionary = raw_span
		_append_span(
			surfaces, span["start"], span["end"], base_y, height, thickness, facade, openings_floor
		)
	_append_open_walls(surfaces, story, compiled, base_y, facade, thickness)
	_append_decorations(surfaces, compiled, base_y, facade)


## One exterior span. A wall on the same run in the projected floor contributes
## its openings; otherwise the span draws as a plain run.
static func _append_span(
	surfaces: MeshSurfaceSet,
	a: Vector2,
	b: Vector2,
	base: float,
	height: float,
	thickness: float,
	facade: StringName,
	openings_floor: FloorData
) -> void:
	var openings := _openings_for_run(openings_floor, a, b)
	if openings.is_empty():
		_append_run(surfaces, a, b, base, height, thickness, facade)
		return
	var wall := WallSegment.new()
	wall.set_endpoints(a, b)
	wall.height = height
	wall.thickness = thickness
	wall.material_id = facade
	wall.openings = openings
	WallMeshBuilder.append_wall(wall, surfaces, base)


## Openings of the blueprint wall that covers this run, in this run's parameter
## space. A span that is a sub-range of a wall keeps the openings inside it.
static func _openings_for_run(floor: FloorData, a: Vector2, b: Vector2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if floor == null:
		return out
	var run := a.distance_to(b)
	if run <= 0.0001:
		return out
	var direction := (b - a) / run
	for raw in floor.walls:
		if raw == null:
			continue
		var wall: WallSegment = raw
		if wall.openings.is_empty():
			continue
		var wall_length := wall.chord_length()
		if wall_length <= 0.0001:
			continue
		var wall_direction := (wall.end_pt - wall.start_pt) / wall_length
		if absf(direction.cross(wall_direction)) > 0.001:
			continue
		if absf(direction.cross(wall.start_pt - a)) > 0.001:
			continue
		var start_along := (a - wall.start_pt).dot(wall_direction)
		if start_along < -0.001 or start_along + run > wall_length + 0.001:
			continue
		for opening in wall.openings:
			if not (opening is Dictionary):
				continue
			var span := wall.opening_span(opening)
			if span.x < start_along - 0.001 or span.y > start_along + run + 0.001:
				continue
			var mapped := (opening as Dictionary).duplicate(true)
			mapped["t"] = clampf(((span.x + span.y) * 0.5 - start_along) / run, 0.0, 1.0)
			out.append(mapped)
		if not out.is_empty():
			return out
	return out


static func _append_slab(surfaces: MeshSurfaceSet, loop: PackedVector2Array, base: float) -> void:
	if loop.size() < 3:
		return
	var indices := Geom2D.triangulate(loop)
	if indices.is_empty():
		return
	for i in range(0, indices.size() - 2, 3):
		var a := loop[indices[i]]
		var b := loop[indices[i + 1]]
		var c := loop[indices[i + 2]]
		surfaces.add_triangle(
			Vector3(a.x, base, a.y),
			Vector3(b.x, base, b.y),
			Vector3(c.x, base, c.y),
			Vector3.UP,
			SLAB_MATERIAL
		)
		surfaces.add_triangle(
			Vector3(c.x, base - SLAB_THICKNESS, c.y),
			Vector3(b.x, base - SLAB_THICKNESS, b.y),
			Vector3(a.x, base - SLAB_THICKNESS, a.y),
			Vector3.DOWN,
			SLAB_MATERIAL
		)


static func _append_open_walls(
	surfaces: MeshSurfaceSet,
	story: Dictionary,
	compiled: Dictionary,
	base: float,
	facade: StringName,
	thickness: float
) -> void:
	var summary: Dictionary = compiled["source_summary"]
	var raw_components: Variant = story.get("components", [])
	if not (raw_components is Array):
		return
	for raw in raw_components as Array:
		if not (raw is Dictionary):
			continue
		var component: Dictionary = raw
		if StringName(component.get("kind", &"")) != &"wall":
			continue
		var component_id := StringName(component.get("component_id", &""))
		var entry: Dictionary = summary.get(component_id, {})
		if bool(entry.get("on_envelope", false)):
			continue
		var a: Variant = component.get("a", null)
		var b: Variant = component.get("b", null)
		if not (a is Vector2) or not (b is Vector2):
			continue
		var height := clampf(float(component.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
			MIN_STORY_HEIGHT, MAX_STORY_HEIGHT)
		_append_run(surfaces, a, b, base, height, thickness, facade)


static func _append_decorations(
	surfaces: MeshSurfaceSet,
	compiled: Dictionary,
	base: float,
	facade: StringName
) -> void:
	for raw in compiled["decorations"] as Array:
		if not (raw is Dictionary):
			continue
		var decoration: Dictionary = raw
		var kind := StringName(decoration.get("kind", &""))
		if kind == &"wall":
			continue
		var start: Vector2 = decoration["start"]
		var end: Vector2 = decoration["end"]
		_append_run(
			surfaces,
			start,
			end,
			base,
			clampf(float(decoration.get("height", ExteriorDraft.HALF_WALL_HEIGHT)),
				ExteriorDraft.MIN_COMPONENT_HEIGHT, MAX_STORY_HEIGHT),
			clampf(float(decoration.get("thickness", ExteriorDraft.HALF_WALL_THICKNESS)),
				MIN_WALL_THICKNESS, MAX_WALL_THICKNESS),
			facade
		)


static func _append_run(
	surfaces: MeshSurfaceSet,
	a: Vector2,
	b: Vector2,
	base: float,
	height: float,
	thickness: float,
	material: StringName
) -> void:
	var delta := b - a
	var length := delta.length()
	if length <= 0.0001 or height <= 0.0:
		return
	var direction := delta / length
	var normal := Vector2(direction.y, -direction.x)
	var half := thickness * 0.5
	var a_left := a - normal * half
	var a_right := a + normal * half
	var b_left := b - normal * half
	var b_right := b + normal * half
	var top := base + height
	var side := Vector3(normal.x, 0.0, normal.y)
	surfaces.add_quad(
		Vector3(a_right.x, base, a_right.y),
		Vector3(b_right.x, base, b_right.y),
		Vector3(b_right.x, top, b_right.y),
		Vector3(a_right.x, top, a_right.y),
		side,
		material
	)
	surfaces.add_quad(
		Vector3(b_left.x, base, b_left.y),
		Vector3(a_left.x, base, a_left.y),
		Vector3(a_left.x, top, a_left.y),
		Vector3(b_left.x, top, b_left.y),
		-side,
		material
	)
	surfaces.add_quad(
		Vector3(a_left.x, top, a_left.y),
		Vector3(b_left.x, top, b_left.y),
		Vector3(b_right.x, top, b_right.y),
		Vector3(a_right.x, top, a_right.y),
		Vector3.UP,
		material
	)


# --- helpers -----------------------------------------------------------------


static func _snap_point(point: Vector2) -> Vector2:
	return point.snapped(Vector2(SNAP, SNAP))


static func _bounds_of(loop: PackedVector2Array) -> Rect2:
	if loop.is_empty():
		return Rect2()
	var min_point := loop[0]
	var max_point := loop[0]
	for point in loop:
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Rect2(min_point, max_point - min_point)


static func _copy_loops(loops: Variant) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if loops is Array:
		for raw in loops as Array:
			if raw is PackedVector2Array:
				out.append((raw as PackedVector2Array).duplicate())
	return out


static func _copy_rows(rows: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if rows is Array:
		for raw in rows as Array:
			if raw is Dictionary:
				out.append((raw as Dictionary).duplicate(true))
	return out


static func _story_issue(issue: Dictionary, label: String, story_id: StringName) -> Dictionary:
	var record := issue.duplicate(true)
	record["reason"] = "%s: %s" % [label, str(issue.get("reason", "check the draft"))]
	record["story_id"] = story_id
	return record


static func _add_issue(
	issues: Array[Dictionary],
	code: StringName,
	severity: StringName,
	reason: String,
	target_id: StringName
) -> void:
	issues.append({
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_id": target_id,
	})
