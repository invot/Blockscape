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
## estimated_cents, breakdown, stories, lot, options.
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
const DEFAULT_USE_TAG := &"residential"
const SLAB_MATERIAL := &"concrete"
const SLAB_THICKNESS := 0.25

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

	var story_views: Array[Dictionary] = []
	var kept_stories: Array[Dictionary] = []
	var elevation := 0.0
	var count := mini(stories_in.size(), MAX_STORIES)
	for index in count:
		var raw_story: Variant = stories_in[index]
		if not (raw_story is Dictionary):
			_add_issue(issues, ISSUE_BAD_DRAFT, SEVERITY_BLOCKING,
				"Story %d is not a valid row." % (index + 1), &"")
			continue
		var story: Dictionary = raw_story
		var row := _build_story(index, story, facade, thickness, issues)
		blueprint.floors.append(row["floor"])
		var view: Dictionary = row["view"]
		view["elevation"] = elevation
		elevation += float(view["height"])
		story_views.append(view)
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
	blueprint.authoring = authoring

	if not blueprint.validate():
		_add_issue(issues, ISSUE_INVALID_BLUEPRINT, SEVERITY_BLOCKING,
			"The assembled shell is not a valid blueprint.", &"")

	var blocking := false
	for issue in issues:
		if StringName(issue["severity"]) == SEVERITY_BLOCKING:
			blocking = true
			break
	var shell_cents := BuildingCosts.calculate(blueprint)
	var runs := open_run_costs(authoring, facade)
	var cents := shell_cents + int(runs["total_cents"])
	return {
		"compiled": true,
		"session_mode": StringName(str(draft.get("session_mode", &"studio"))),
		"blueprint": blueprint,
		"authoring": authoring,
		"issues": issues,
		"blocking": blocking,
		"can_save": not blocking and not blueprint.floors.is_empty(),
		"estimated_cents": cents,
		"breakdown": _breakdown(shell_cents, cents, runs),
		"stories": story_views,
		"lot": lot_preset(lot_id_option(options)),
		"options": options,
		"selection": selection.duplicate(true),
	}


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
static func _breakdown(shell_cents: int, total_cents: int, runs: Dictionary) -> Dictionary:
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
	return {"items": items, "total_cents": total_cents}


static func _build_story(
	index: int,
	story: Dictionary,
	facade: StringName,
	thickness: float,
	issues: Array[Dictionary]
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
	floor_data.rebuild_slab()

	var local_issues: Array[Dictionary] = []
	if not bool(compiled["has_envelope"]):
		_add_issue(local_issues, ISSUE_INCOMPLETE_STORY, SEVERITY_BLOCKING,
			"%s has no closed exterior yet. Add a block or close the walls." % label, story_id)
	for raw in compiled["issues"] as Array:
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
			"is_closed": bool(compiled["is_closed"]),
			"has_envelope": bool(compiled["has_envelope"]),
			"area": float(compiled["area"]),
			"issues": local_issues,
			"source_summary": (compiled["source_summary"] as Dictionary).duplicate(true),
			"exterior_loops": _copy_loops(compiled["exterior_loops"]),
			"courtyard_loops": _copy_loops(compiled["courtyard_loops"]),
		},
	}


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
	if stories.is_empty():
		_add_issue(issues, ISSUE_BAD_DRAFT, SEVERITY_BLOCKING, "The draft has no stories.", &"")
	return {"title": title, "stories": stories, "features": features, "options": options}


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
		"features": (features as Dictionary).duplicate(true) if features is Dictionary else {},
		"options": _normalized_options(snapshot_value.get("options", {})),
	}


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
	return {
		"story_id": story_id,
		"height": clampf(float(story.get("height", ExteriorDraft.DEFAULT_STORY_HEIGHT)),
			MIN_STORY_HEIGHT, MAX_STORY_HEIGHT),
		"blocks": blocks,
		"components": components,
		"features": (raw_features as Dictionary).duplicate(true) if raw_features is Dictionary else {},
	}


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
			stored["legacy_exact"] = true
			stored["legacy_reason"] = ""
			return stored
	return _legacy_snapshot(blueprint)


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
			"facade": String(DEFAULT_FACADE),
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
