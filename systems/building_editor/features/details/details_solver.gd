class_name DetailsSolver
extends RefCounted
## The pure Exterior Details solver (BC3.3).
##
## One placement plus the assembly's story rows go in; plan geometry, rail runs,
## columns, stair/ramp options, walk-surface anchors, issues, quantities and an
## integer-cent cost come out. No scene tree, no treasury, no RNG: moving an
## anchor moves the same geometry every time, so anchoring is deterministic and a
## test can hand-compute the cost.
##
## Context shape (every key optional):
##   {
##     "stories": Array[Dictionary],   # ExteriorAssembly.assemble()["stories"]:
##        # {story_id, label, height, elevation, exterior_loops, blocks, components}
##     "terrain": {"height": float} or {"height_at": Callable(Vector2) -> float},
##     "terrain_height": float,        # flat terrain alternative
##     "available_run": float,         # clear run in front of a stair/ramp; 0 = unknown
##     "navigation_available": bool,   # read-only; set by ExteriorDetails
##   }
##
## Anchors are explicit: slab, wall, story or terrain. A missing host degrades to
## the nearest story, then to a slab edge, then to the terrain, and every
## degradation is an advisory `attachment_fallback` issue. A missing second
## bridge anchor is blocking `missing_anchor`.

const EPSILON := 0.0001
const DECK_THICKNESS := 0.16
## A pick farther than this from the nearest wall is a fallback, not an exact hit,
## so a stray pick cannot report that it landed on a wall it never touched.
const EDGE_SNAP_LIMIT := 1.5

const MIN_RISE := 0.15
const MAX_STEPS_PER_FLIGHT := 18
const DEFAULT_MAX_RISER := 0.18
const DEFAULT_TREAD := 0.28
const DEFAULT_LANDING := 0.9
const RAMP_SLOPE := 1.0 / 12.0
const RAIL_HEIGHT_MIN := 0.9
const RAIL_HEIGHT_MAX := 1.2
const HANDRAIL_HEIGHT := 0.95
const HANDRAIL_THICKNESS := 0.06
const HANDRAIL_DEPTH := 0.08

const MIN_CLEARANCE := 1.8
const BASE_CLEARANCE := 2.4
const MIN_BALCONY_LIFT := 1.2
const MAX_CANTILEVER := 2.0
const TRUSS_DEPTH_MIN := 0.3
const TRUSS_DEPTH_MAX := 1.2
const ENCLOSED_HEIGHT := 2.4
const HEADROOM_ADVISORY := 2.0
const HEADROOM_BLOCKING := 1.7
const AWNING_CLEARANCE_ADVISORY := 2.1

const SEVERITY_ADVISORY := &"advisory"
const SEVERITY_BLOCKING := &"blocking"

const ISSUE_MISSING_ANCHOR := &"missing_anchor"
const ISSUE_ATTACHMENT_FALLBACK := &"attachment_fallback"
const ISSUE_IMPOSSIBLE_SPAN := &"impossible_span"
const ISSUE_SPAN_TOO_SHORT := &"span_too_short"
const ISSUE_BAD_CLEARANCE := &"bad_clearance"
const ISSUE_OUT_OF_RANGE := &"out_of_range"
const ISSUE_UNKNOWN_DESCRIPTOR := &"unknown_descriptor"
const ISSUE_UNKNOWN_SLOT := &"unknown_material_slot"
const ISSUE_SUPPORT_REQUIRED := &"support_required"
const ISSUE_NOT_ELEVATED := &"not_elevated"
const ISSUE_FLAT_CONNECTION := &"flat_connection"
const ISSUE_LEVEL_MISMATCH := &"level_mismatch"

## Every rate is integer cents per unit (m, m² or piece). One rounding per line,
## then an integer sum, so a quote and its stored total cannot drift.
const DECK_CENTS_PER_M2 := 26_000
const SKIRT_CENTS_PER_M2 := 9_000
const RAIL_CENTS_PER_M := 12_500
const POST_CENTS := 4_500
const COLUMN_CENTS_PER_M := 12_000
const BRACKET_CENTS := 8_500
const STEP_CENTS := 5_500
const RAMP_CENTS_PER_M2 := 18_000
const AWNING_CENTS_PER_M2 := 21_000
const BRIDGE_CENTS_PER_M2 := 78_000
const TRUSS_CENTS_PER_M := 26_000
const GLASS_CENTS_PER_M2 := 42_000

## Typed loop domain: a Variant element would make every derived value Variant.
const SIDES: Array[float] = [-1.0, 1.0]


# --- public ------------------------------------------------------------------


## Solve one placement. Always returns a result dictionary. `ok` and `usable`
## mean the same thing: no blocking issue. A blocked result keeps its anchor,
## issues and offered connection options so the Studio can explain the refusal,
## but carries no parts, walk surfaces, quantities or cost. A refused placement
## (an unknown descriptor) returns the same shape with an empty anchor.
static func evaluate(placement: DetailPlacement, context: Dictionary) -> Dictionary:
	var descriptor := DetailsCatalog.descriptor(placement.descriptor_id)
	if descriptor == null:
		return _refused(placement, ISSUE_UNKNOWN_DESCRIPTOR,
			"Unknown detail type; pick one from the Exterior Details catalog.", context)
	var issues: Array[Dictionary] = []
	var p := _prepare(placement, descriptor, issues)
	var materials := _resolve_materials(p, descriptor, issues)
	var anchor := _resolve_anchor(p, context, issues)
	var layout := {}
	match descriptor.family:
		DetailsCatalog.FAMILY_PLATFORM:
			layout = _layout_platform(p, descriptor, anchor, context, issues, materials)
		DetailsCatalog.FAMILY_CANTILEVER:
			layout = _layout_cantilever(p, descriptor, anchor, context, issues, materials)
		DetailsCatalog.FAMILY_RUN:
			layout = _layout_rail(p, anchor, context, issues, materials)
		DetailsCatalog.FAMILY_SUPPORT:
			layout = _layout_column(p, anchor, context, issues, materials)
		DetailsCatalog.FAMILY_CONNECTION:
			layout = _layout_connection(p, descriptor, anchor, context, issues, materials)
		DetailsCatalog.FAMILY_SHADE:
			layout = _layout_awning(p, anchor, context, issues, materials)
		DetailsCatalog.FAMILY_SPAN:
			layout = _layout_bridge(p, descriptor, anchor, context, issues, materials)
		_:
			_add_issue(issues, ISSUE_UNKNOWN_DESCRIPTOR,
				SEVERITY_BLOCKING, "This detail type has no solver family.", p.id)
			layout = {}
	return _result(p, descriptor, anchor, layout, issues, context)


## Stair and ramp options for one exterior height difference.
##
## `available_run` is the clear horizontal run in front of the platform; 0 means
## "unknown", so neither option is refused for length. The stair is recommended
## unless the rise is a low stoop (<= 0.6 m) and a ramp fits, where the accessible
## option wins. Both rows carry a player-readable label and the exact reason a
## span is impossible.
static func suggest_connections(
	rise: float,
	available_run: float = 0.0,
	width: float = 1.2,
	max_riser: float = DEFAULT_MAX_RISER,
	tread: float = DEFAULT_TREAD,
	landing: float = DEFAULT_LANDING,
	ramp_slope: float = RAMP_SLOPE
) -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	if rise < MIN_RISE:
		return options
	var safe_riser := clampf(max_riser, 0.15, 0.22)
	var safe_tread := clampf(tread, 0.25, 0.35)
	var safe_landing := clampf(landing, 0.0, 3.0)
	var safe_slope := clampf(ramp_slope, 1.0 / 14.0, 1.0 / 8.0)

	var steps := maxi(1, ceili(rise / safe_riser - 0.000001))
	var riser := rise / float(steps)
	var run := float(steps) * safe_tread
	var stair_reasons: Array[String] = []
	if steps > MAX_STEPS_PER_FLIGHT:
		stair_reasons.append(
			"%d steps is more than one flight allows; add a landing or use two flights." % steps
		)
	if available_run > 0.0 and run + safe_landing > available_run + EPSILON:
		stair_reasons.append(
			"Needs %.1f m of clear run; %.1f m is available." % [run + safe_landing, available_run]
		)
	options.append({
		"kind": &"stair",
		"label": "%d steps — %.2f m run" % [steps, run],
		"rise_m": rise,
		"run_m": run,
		"total_run_m": run + safe_landing,
		"steps": steps,
		"riser_m": riser,
		"tread_m": safe_tread,
		"landing_m": safe_landing,
		"width_m": width,
		"slope": rise / maxf(run, EPSILON),
		"slope_percent": 100.0 * rise / maxf(run, EPSILON),
		"valid": stair_reasons.is_empty(),
		"reasons": stair_reasons,
		"recommended": false,
	})

	var ramp_run := rise / safe_slope
	var ramp_reasons: Array[String] = []
	if available_run > 0.0 and ramp_run + safe_landing > available_run + EPSILON:
		ramp_reasons.append(
			"Needs %.1f m of clear run; %.1f m is available." % [ramp_run + safe_landing, available_run]
		)
	if rise > 3.0:
		ramp_reasons.append("A %.1f m rise is too tall for one accessible ramp." % rise)
	options.append({
		"kind": &"ramp",
		"label": "Ramp 1:%d — %.1f m run" % [int(round(1.0 / safe_slope)), ramp_run],
		"rise_m": rise,
		"run_m": ramp_run,
		"total_run_m": ramp_run + safe_landing,
		"steps": 0,
		"riser_m": 0.0,
		"tread_m": 0.0,
		"landing_m": safe_landing,
		"width_m": width,
		"slope": safe_slope,
		"slope_percent": safe_slope * 100.0,
		"valid": ramp_reasons.is_empty(),
		"reasons": ramp_reasons,
		"recommended": false,
	})

	var stair_row: Dictionary = options[0]
	var ramp_row: Dictionary = options[1]
	if rise <= 0.6 and bool(ramp_row["valid"]):
		ramp_row["recommended"] = true
	elif bool(stair_row["valid"]):
		stair_row["recommended"] = true
	elif bool(ramp_row["valid"]):
		ramp_row["recommended"] = true
	return options


## Sampled terrain height. Flat by default, so a studio context needs no terrain
## service and a test needs no fixture.
static func terrain_height(context: Dictionary, point: Vector2) -> float:
	var terrain: Variant = context.get("terrain", null)
	if terrain is Dictionary:
		var rows: Dictionary = terrain
		var callback: Variant = rows.get("height_at", null)
		if callback is Callable and (callback as Callable).is_valid():
			var sampled: Variant = (callback as Callable).call(point)
			if sampled is float or sampled is int:
				return float(sampled)
		if rows.has("height"):
			return float(rows["height"])
	if context.has("terrain_height"):
		return float(context["terrain_height"])
	return 0.0


# --- preparation -------------------------------------------------------------


static func _prepare(placement: DetailPlacement, descriptor: DetailDescriptor, issues: Array[Dictionary]) -> DetailPlacement:
	var out := placement.copy()
	if not (is_finite(out.anchor_point.x) and is_finite(out.anchor_point.y)):
		out.anchor_point = Vector2.ZERO
		_add_issue(issues, ISSUE_OUT_OF_RANGE, SEVERITY_ADVISORY,
			"The anchor point is not a number; the detail sits at the plan origin.", out.id)
	var width_range := _control_range(descriptor, "width", descriptor.min_width, descriptor.max_width)
	var requested_width := out.width
	if requested_width <= 0.0:
		requested_width = float(descriptor.default_of(&"width", width_range.y * 0.5))
	out.width = clampf(requested_width, width_range.x, width_range.y)
	if absf(out.width - requested_width) > 0.001:
		_add_issue(issues, ISSUE_OUT_OF_RANGE, SEVERITY_ADVISORY,
			"%s width is limited to %.2f–%.2f m." % [descriptor.label, width_range.x, width_range.y], out.id)
	var depth_range := _control_range(descriptor, "depth", descriptor.min_depth, descriptor.max_depth)
	var requested_depth := out.depth
	if requested_depth <= 0.0:
		requested_depth = float(descriptor.default_of(&"depth", depth_range.x))
	out.depth = clampf(requested_depth, depth_range.x, depth_range.y)
	if absf(out.depth - requested_depth) > 0.001:
		_add_issue(issues, ISSUE_OUT_OF_RANGE, SEVERITY_ADVISORY,
			"%s depth is limited to %.2f–%.2f m." % [descriptor.label, depth_range.x, depth_range.y], out.id)
	var offset_range := _control_range(descriptor, "elevation_offset", -1.0, 2.0)
	out.elevation_offset = clampf(out.elevation_offset, offset_range.x, offset_range.y)
	if not is_finite(out.elevation_offset):
		out.elevation_offset = 0.0
	out.params = _prepare_params(out, descriptor, issues)
	return out


static func _prepare_params(placement: DetailPlacement, descriptor: DetailDescriptor, issues: Array[Dictionary]) -> Dictionary:
	var out: Dictionary = placement.params.duplicate(true)
	for raw in descriptor.controls:
		var control: Dictionary = raw
		var key := str(control.get("id", ""))
		if key.is_empty() or key == "width" or key == "depth" or key == "elevation_offset":
			continue
		var kind := str(control.get("kind", "slider"))
		var default_value: Variant = control.get("default", null)
		if not out.has(key):
			out[key] = default_value
			continue
		match kind:
			"slider", "stepper":
				var low := float(control.get("min", 0.0))
				var high := float(control.get("max", 0.0))
				var requested := float(out[key])
				if not is_finite(requested):
					requested = low
					_add_issue(issues, ISSUE_OUT_OF_RANGE, SEVERITY_ADVISORY,
						"%s is not a number; the default is used." % str(control.get("label", key)), placement.id)
				var clamped := clampf(requested, low, high)
				if absf(clamped - requested) > 0.001:
					var unit_text := str(control.get("unit", "")).strip_edges()
					var unit_suffix := " %s" % unit_text if not unit_text.is_empty() else ""
					_add_issue(issues, ISSUE_OUT_OF_RANGE, SEVERITY_ADVISORY,
						"%s is limited to %.2f–%.2f%s." % [str(control.get("label", key)), low, high, unit_suffix],
						placement.id)
				out[key] = clamped
			"toggle":
				out[key] = bool(out[key])
			"select":
				var options: PackedStringArray = control.get("options", PackedStringArray())
				var text := str(out[key])
				if not options.has(text):
					_add_issue(issues, ISSUE_OUT_OF_RANGE, SEVERITY_ADVISORY,
						"%s is not one of %s; %s is used." % [
							str(control.get("label", key)), ", ".join(options), str(default_value)
						], placement.id)
					out[key] = str(default_value)
				else:
					out[key] = text
	return out


static func _control_range(descriptor: DetailDescriptor, control_id: StringName, fallback_min: float, fallback_max: float) -> Vector2:
	var row := descriptor.control(control_id)
	if row.is_empty():
		return Vector2(fallback_min, fallback_max)
	var low := float(row.get("min", fallback_min))
	var high := float(row.get("max", fallback_max))
	if low >= high:
		return Vector2(fallback_min, fallback_max)
	return Vector2(low, high)


static func _resolve_materials(placement: DetailPlacement, descriptor: DetailDescriptor, issues: Array[Dictionary]) -> Dictionary:
	var out: Dictionary = {}
	for raw in descriptor.material_slots:
		var slot: Dictionary = raw
		var slot_id := str(slot.get("id", ""))
		var fallback := StringName(str(slot.get("material", "trim")))
		var chosen := fallback
		if placement.slots.has(slot_id):
			var candidate := StringName(str(placement.slots[slot_id]))
			if BuildingMaterials.IDS.has(candidate):
				chosen = candidate
			else:
				_add_issue(issues, ISSUE_UNKNOWN_SLOT, SEVERITY_ADVISORY,
					"%s is not a known material; %s is used for the %s slot." % [
						String(candidate), String(fallback), str(slot.get("label", slot_id))
					], placement.id)
		out[slot_id] = chosen
	return out


# --- anchors -----------------------------------------------------------------


static func _resolve_anchor(
	placement: DetailPlacement,
	context: Dictionary,
	issues: Array[Dictionary]
) -> Dictionary:
	var rows := _story_rows(context)
	var requested := placement.anchor_kind
	var story_index := _find_story(rows, placement.story_id)
	var story: Dictionary = {}
	var status := &"exact"
	var fallback := &""
	var reason := ""
	if story_index >= 0:
		story = rows[story_index]
	elif not rows.is_empty():
		story_index = 0
		story = rows[0]
		status = &"fallback"
		fallback = &"nearest_story"
		reason = "Story %s is not in the draft; the detail is attached to %s." % [
			String(placement.story_id), str(story.get("label", "Story 1"))
		]
		_add_issue(issues, ISSUE_ATTACHMENT_FALLBACK, SEVERITY_ADVISORY, reason, placement.id)
	var elevation := float(story.get("elevation", 0.0))
	var anchor := {
		"kind": &"terrain",
		"requested": requested,
		"status": status,
		"story_id": StringName(str(story.get("story_id", ""))),
		"story_index": story_index,
		"point": placement.anchor_point,
		"elevation": elevation,
		"tangent": Vector2(1.0, 0.0),
		"normal": Vector2(0.0, 1.0),
		"source_id": placement.anchor_source_id,
		"edge_index": -1,
		"edge_start": placement.anchor_point,
		"edge_end": placement.anchor_point,
		"edge_length": 0.0,
		"fallback": fallback,
		"reason": reason,
		"label": str(story.get("label", "")),
	}

	if requested == DetailPlacement.ANCHOR_TERRAIN:
		var terrain_anchor := _anchor_on_terrain(anchor, context, placement.anchor_point, story)
		terrain_anchor["status"] = status
		terrain_anchor["fallback"] = fallback
		terrain_anchor["reason"] = reason
		return terrain_anchor

	if requested == DetailPlacement.ANCHOR_WALL:
		var run := _find_wall(story, placement.anchor_source_id, placement.anchor_point)
		if not run.is_empty():
			var chord: Vector2 = (run["b"] as Vector2) - (run["a"] as Vector2)
			var tangent := chord.normalized()
			var t := clampf(float(run.get("t", placement.anchor_t)), 0.0, 1.0)
			var point: Vector2 = (run["a"] as Vector2) + chord * t
			anchor["kind"] = &"wall"
			anchor["point"] = point
			anchor["tangent"] = tangent
			anchor["normal"] = Vector2(tangent.y, -tangent.x) * (1.0 if placement.face >= 0 else -1.0)
			anchor["source_id"] = placement.anchor_source_id
			anchor["edge_start"] = run["a"]
			anchor["edge_end"] = run["b"]
			anchor["edge_length"] = chord.length()
			return anchor
		var wall_edge := _nearest_edge(_edge_candidates(story), placement.anchor_point, placement.face)
		if not wall_edge.is_empty():
			if not String(placement.anchor_source_id).is_empty():
				_add_issue(issues, ISSUE_ATTACHMENT_FALLBACK, SEVERITY_ADVISORY,
					"Wall %s is missing; the detail is attached to the nearest slab edge." % String(placement.anchor_source_id),
					placement.id)
				anchor["status"] = &"fallback"
				anchor["fallback"] = &"slab_edge"
				anchor["reason"] = "The wall anchor is missing."
			_mark_far_pick(anchor, wall_edge, issues, placement)
			return _anchor_from_edge(anchor, wall_edge, &"wall", placement)
		_add_issue(issues, ISSUE_ATTACHMENT_FALLBACK, SEVERITY_ADVISORY,
			"No wall or slab edge is available; the detail stands on the terrain.", placement.id)
		var fallback_terrain := _anchor_on_terrain(anchor, context, placement.anchor_point, story)
		fallback_terrain["status"] = &"fallback"
		fallback_terrain["fallback"] = &"terrain"
		fallback_terrain["reason"] = "No wall or slab edge is available."
		return fallback_terrain

	var edge_candidates := _edge_candidates(story)
	if edge_candidates.is_empty():
		_add_issue(issues, ISSUE_ATTACHMENT_FALLBACK, SEVERITY_ADVISORY,
			"No slab edge is available; the detail stands on the terrain.", placement.id)
		var slabless := _anchor_on_terrain(anchor, context, placement.anchor_point, story)
		slabless["status"] = &"fallback"
		slabless["fallback"] = &"terrain"
		slabless["reason"] = "No slab edge is available."
		return slabless
	var edge := _nearest_edge(edge_candidates, placement.anchor_point, placement.face)
	if edge.is_empty():
		var empty_edge := _anchor_on_terrain(anchor, context, placement.anchor_point, story)
		empty_edge["status"] = &"fallback"
		empty_edge["fallback"] = &"terrain"
		return empty_edge
	_mark_far_pick(anchor, edge, issues, placement)
	var kind := &"story" if requested == DetailPlacement.ANCHOR_STORY else &"slab"
	return _anchor_from_edge(anchor, edge, kind, placement)


static func _anchor_from_edge(anchor: Dictionary, edge: Dictionary, kind: StringName, placement: DetailPlacement) -> Dictionary:
	anchor["kind"] = kind
	anchor["point"] = edge["point"]
	anchor["tangent"] = edge["tangent"]
	anchor["normal"] = edge["normal"]
	anchor["edge_index"] = int(edge.get("edge_index", -1))
	anchor["edge_start"] = edge.get("a", placement.anchor_point)
	anchor["edge_end"] = edge.get("b", placement.anchor_point)
	anchor["edge_length"] = float(edge.get("length", 0.0))
	var source := str(edge.get("source_id", ""))
	if not source.is_empty():
		anchor["source_id"] = StringName(source)
	return anchor


static func _anchor_on_terrain(anchor: Dictionary, context: Dictionary, point: Vector2, story: Dictionary) -> Dictionary:
	var normal := Vector2(0.0, 1.0)
	if not story.is_empty():
		var delta := point - _story_centroid(story)
		if delta.length() > 0.25:
			normal = delta.normalized()
	anchor["kind"] = &"terrain"
	anchor["point"] = point
	anchor["elevation"] = terrain_height(context, point)
	anchor["normal"] = normal
	anchor["tangent"] = Vector2(-normal.y, normal.x)
	anchor["edge_start"] = point
	anchor["edge_end"] = point
	anchor["edge_length"] = 0.0
	return anchor


static func _story_rows(context: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rows: Variant = context.get("stories", [])
	if rows is Array:
		for raw in rows as Array:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			if String(row.get("story_id", "")).is_empty():
				continue
			out.append(row)
	return out


static func _find_story(rows: Array[Dictionary], story_id: StringName) -> int:
	if String(story_id).is_empty():
		return -1
	for index in rows.size():
		if StringName(str(rows[index].get("story_id", ""))) == story_id:
			return index
	return -1


static func _story_centroid(story: Dictionary) -> Vector2:
	var loops: Variant = story.get("exterior_loops", [])
	var total := Vector2.ZERO
	var count := 0
	if loops is Array:
		for raw in loops as Array:
			if not (raw is PackedVector2Array):
				continue
			for point in raw as PackedVector2Array:
				total += point
				count += 1
	if count > 0:
		return total / float(count)
	var blocks: Variant = story.get("blocks", [])
	if blocks is Array:
		for raw in blocks as Array:
			if not (raw is Dictionary):
				continue
			var rect: Variant = (raw as Dictionary).get("rect", null)
			if rect is Rect2:
				var rect_value: Rect2 = rect
				total += rect_value.get_center()
				count += 1
	if count > 0:
		return total / float(count)
	return Vector2.ZERO


## Closed exterior loops, plus a block rectangle when a story has no envelope yet,
## plus every standalone wall run as an open edge. Deterministic order.
static func _edge_candidates(story: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var envelope := 0
	var loops: Variant = story.get("exterior_loops", [])
	if loops is Array:
		for raw in loops as Array:
			if raw is PackedVector2Array and (raw as PackedVector2Array).size() >= 3:
				out.append({"closed": true, "points": Geom2D.to_ccw(raw as PackedVector2Array)})
				envelope += 1
	# A story with no envelope yet publishes its block rectangles instead. The test is
	# about the envelope alone: a courtyard below must not hide the outer wall.
	if envelope == 0:
		var blocks: Variant = story.get("blocks", [])
		if blocks is Array:
			for raw in blocks as Array:
				if not (raw is Dictionary):
					continue
				var rect: Variant = (raw as Dictionary).get("rect", null)
				if rect is Rect2 and (rect as Rect2).size.x >= 0.25 and (rect as Rect2).size.y >= 0.25:
					var loop := _rect_loop(rect as Rect2)
					out.append({
						"closed": true,
						"points": loop,
						"source_id": str((raw as Dictionary).get("block_id", "")),
					})
	# A courtyard is a CW hole loop (ExteriorShapeKernel:157,188). It stays CW so the
	# closed-loop normal points away from the solid, into the courtyard: that is the
	# side a porch, awning or balcony must grow to.
	var courtyards: Variant = story.get("courtyard_loops", [])
	if courtyards is Array:
		var courtyard_index := 0
		for raw in courtyards as Array:
			if not (raw is PackedVector2Array):
				continue
			var hole: PackedVector2Array = raw as PackedVector2Array
			if hole.size() < 3:
				continue
			out.append({
				"closed": true,
				"points": _cw_loop(hole),
				"source_id": "courtyard_%d" % courtyard_index,
			})
			courtyard_index += 1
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
			var start: Vector2 = a
			var end: Vector2 = b
			if start.distance_to(end) < 0.25:
				continue
			out.append({
				"closed": false,
				"points": PackedVector2Array([start, end]),
				"source_id": str(component.get("component_id", "")),
			})
	return out


## Nearest edge to a plan point. Closed loops give an outward normal; an open run
## takes its side from `face`. Ties keep the first edge, so the result is stable.
static func _nearest_edge(candidates: Array[Dictionary], point: Vector2, face: int) -> Dictionary:
	var best: Dictionary = {}
	for candidate in candidates:
		var points: PackedVector2Array = candidate["points"]
		var closed := bool(candidate["closed"])
		var count := points.size() if closed else points.size() - 1
		for index in count:
			var a := points[index]
			var b := points[(index + 1) % points.size()]
			var edge := b - a
			var length_squared := edge.length_squared()
			if length_squared <= EPSILON * EPSILON:
				continue
			var t := clampf((point - a).dot(edge) / length_squared, 0.0, 1.0)
			var projected := a + edge * t
			var dist := projected.distance_to(point)
			if not best.is_empty() and dist >= float(best["distance"]) - 0.0000001:
				continue
			var length := sqrt(length_squared)
			var tangent := edge / length
			var normal := Vector2(tangent.y, -tangent.x)
			if not closed:
				normal *= 1.0 if face >= 0 else -1.0
			best = {
				"point": projected,
				"distance": dist,
				"t": t,
				"tangent": tangent,
				"normal": normal,
				"edge_index": index,
				"a": a,
				"b": b,
				"length": length,
				"source_id": str(candidate.get("source_id", "")),
			}
	return best


## The wall a detail anchors on: a standalone run by its component id, or one of a
## block's own walls by the block id (the Studio anchors on block walls, so without
## this every balcony, awning and skybridge on a block fell back to the slab edge
## with a "wall is missing" warning). A block wall is the edge nearest `near`,
## oriented so its (tangent.y, -tangent.x) normal faces out of the block, with `t`
## the projection of `near` on it.
static func _find_wall(story: Dictionary, source_id: StringName, near: Vector2 = Vector2(INF, INF)) -> Dictionary:
	if String(source_id).is_empty():
		return {}
	var blocks: Variant = story.get("blocks", [])
	if blocks is Array:
		for raw in blocks as Array:
			if not (raw is Dictionary):
				continue
			if StringName(str((raw as Dictionary).get("block_id", ""))) != source_id:
				continue
			var rect_value: Variant = (raw as Dictionary).get("rect", null)
			if rect_value is Rect2:
				return _block_wall(rect_value, near)
	var components: Variant = story.get("components", [])
	if not (components is Array):
		return {}
	for raw in components as Array:
		if not (raw is Dictionary):
			continue
		var component: Dictionary = raw
		if StringName(str(component.get("component_id", ""))) != source_id:
			continue
		var a: Variant = component.get("a", null)
		var b: Variant = component.get("b", null)
		if not (a is Vector2) or not (b is Vector2):
			continue
		if (a as Vector2).distance_to(b) < 0.25:
			continue
		return {"a": a, "b": b}
	return {}


static func _block_wall(rect: Rect2, near: Vector2) -> Dictionary:
	var corners: Array[Vector2] = [
		rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y),
	]
	var centre := rect.get_center()
	var finite := is_finite(near.x) and is_finite(near.y)
	var best: Dictionary = {}
	var best_distance := INF
	for index in corners.size():
		var a: Vector2 = corners[index]
		var b: Vector2 = corners[(index + 1) % corners.size()]
		if a.distance_to(b) < 0.25:
			continue
		var tangent := (b - a).normalized()
		if Vector2(tangent.y, -tangent.x).dot((a + b) * 0.5 - centre) < 0.0:
			var swap := a
			a = b
			b = swap
		var closest := Geometry2D.get_closest_point_to_segment(near, a, b) if finite else (a + b) * 0.5
		var distance := closest.distance_to(near) if finite else 0.0
		if distance < best_distance:
			best_distance = distance
			best = {"a": a, "b": b, "t": a.distance_to(closest) / a.distance_to(b)}
	return best


## A courtyard loop in plan space is clockwise. Keep it that way (a CCW source is
## reversed), because `_nearest_edge` derives a closed loop's normal as
## (tangent.y, -tangent.x): CW gives the direction into the courtyard.
static func _cw_loop(poly: PackedVector2Array) -> PackedVector2Array:
	var out := poly.duplicate()
	if Geom2D.signed_area(out) > 0.0:
		out.reverse()
	return out


## A pick beyond EDGE_SNAP_LIMIT is an honest fallback, never an exact hit.
static func _mark_far_pick(
	anchor: Dictionary,
	edge: Dictionary,
	issues: Array[Dictionary],
	placement: DetailPlacement
) -> void:
	var distance := float(edge.get("distance", 0.0))
	if distance <= EDGE_SNAP_LIMIT + EPSILON:
		return
	var reason := "The nearest wall is %.1f m from the pick; the detail is attached to it." % distance
	# Keep an earlier cause (for example a missing named wall) and its named fallback;
	# add the distance instead of replacing them.
	var existing := str(anchor.get("reason", "")).strip_edges()
	anchor["reason"] = reason if existing.is_empty() else "%s %s" % [existing, reason]
	anchor["status"] = &"fallback"
	if String(anchor.get("fallback", "")).is_empty():
		anchor["fallback"] = &"far_pick"
	_add_issue(issues, ISSUE_ATTACHMENT_FALLBACK, SEVERITY_ADVISORY, reason, placement.id)


static func _rect_loop(rect: Rect2) -> PackedVector2Array:
	var normalised := rect.abs()
	var loop := PackedVector2Array([
		normalised.position,
		Vector2(normalised.end.x, normalised.position.y),
		normalised.end,
		Vector2(normalised.position.x, normalised.end.y),
	])
	return Geom2D.to_ccw(loop)


# --- platform ----------------------------------------------------------------


static func _layout_platform(
	p: DetailPlacement,
	descriptor: DetailDescriptor,
	anchor: Dictionary,
	context: Dictionary,
	issues: Array[Dictionary],
	materials: Dictionary
) -> Dictionary:
	var frame := _platform_frame(anchor, p.width, p.depth)
	var walk_y := float(anchor["elevation"]) + p.elevation_offset
	var centroid := _midpoint(anchor["point"], frame["outer_left"], frame["outer_right"])
	var ground := terrain_height(context, centroid)
	var parts: Array[Dictionary] = []
	var quantities: Dictionary = {}
	var cost_items: Array[Dictionary] = []
	var columns: Array[Dictionary] = []
	var walk_surfaces: Array[Dictionary] = []
	var rails: Array[Dictionary] = []
	var area := absf(Geom2D.signed_area(Geom2D.to_ccw(frame["footprint"])))
	var deck_material: StringName = materials.get("deck", &"timber")
	parts.append({
		"kind": &"prism",
		"footprint": frame["footprint"],
		"base": walk_y - DECK_THICKNESS,
		"top": walk_y,
		"material": deck_material,
	})
	_accum(quantities, "deck_area_m2", area)
	_add_cost(cost_items, &"deck", "Deck platform", int(roundf(area * DECK_CENTS_PER_M2)), area, "m2")

	var exposed := walk_y - DECK_THICKNESS - ground
	if exposed > 0.05 and _flag(p, "skirt", true):
		var skirt_material: StringName = materials.get("skirt", &"concrete")
		parts.append({
			"kind": &"prism",
			"footprint": frame["footprint"],
			"base": ground - 0.15,
			"top": walk_y - DECK_THICKNESS,
			"material": skirt_material,
		})
		var perimeter := 2.0 * (p.width + p.depth)
		var skirt_area := perimeter * exposed
		_accum(quantities, "skirt_area_m2", skirt_area)
		_add_cost(cost_items, &"skirt", "Foundation skirt", int(roundf(skirt_area * SKIRT_CENTS_PER_M2)), skirt_area, "m2")

	if descriptor.id == &"deck" and exposed > 0.45 and _flag(p, "support_posts", true):
		var post_material: StringName = materials.get("columns", &"timber")
		var post_height := walk_y - DECK_THICKNESS - ground
		for corner in [frame["inner_left"], frame["inner_right"], frame["outer_right"], frame["outer_left"]]:
			_add_column(parts, columns, corner, 0.1, ground - 0.1, walk_y - DECK_THICKNESS, "square", post_material, post_material, false, post_material)
		_accum(quantities, "column_count", 4)
		_accum(quantities, "column_length_m", post_height * 4.0)
		_add_cost(cost_items, &"posts", "Support posts", int(roundf(post_height * 4.0 * COLUMN_CENTS_PER_M)), post_height * 4.0, "m")

	if descriptor.id == &"porch":
		var mode := str(_param(p, "columns", "corners"))
		var column_height := clampf(_number(p, "column_height", 2.7), 2.0, 4.0)
		var spacing := clampf(_number(p, "column_spacing", 2.4), 1.0, 5.0)
		var points := _column_points(mode, frame["outer_left"], frame["outer_right"], spacing)
		var column_material: StringName = materials.get("columns", &"render")
		var capital_material: StringName = materials.get("rail", &"trim")
		for point in points:
			_add_column(parts, columns, point, 0.14, walk_y, walk_y + column_height, "round", column_material, column_material, true, capital_material)
		if not points.is_empty():
			var column_length := column_height * float(points.size())
			_accum(quantities, "column_count", points.size())
			_accum(quantities, "column_length_m", column_length)
			_add_cost(cost_items, &"columns", "Porch posts", int(roundf(column_length * COLUMN_CENTS_PER_M)), column_length, "m")

	var access_width := _access_width(p)
	var options: Array[Dictionary] = []
	if descriptor.supports_connection:
		options = _connection_options(walk_y - ground, p, context, access_width)
	var chosen := _choose_connection(p, options, issues)
	var opening := 0.0
	var connection_kind := &""
	if not chosen.is_empty():
		opening = clampf(float(chosen["width_m"]), 0.8, maxf(0.8, p.width - 0.2))
		connection_kind = StringName(str(chosen["kind"]))
	rails = _platform_rails("platform", frame, walk_y, p, materials, opening)
	_add_rails(rails, parts, quantities, cost_items)

	var walk_surface: Dictionary = _walk_surface(
		str(p.id) + "_walk", &"deck", walk_y, frame["footprint"], float(anchor["elevation"]),
		Vector2(anchor["point"]), Vector2(anchor["normal"]), p.width, area
	)
	walk_surfaces.append(walk_surface)

	if not chosen.is_empty():
		var start: Vector2 = frame["outer_mid"]
		var end_y := walk_y - float(chosen["rise_m"])
		_build_connection(
			connection_kind, str(p.id), start, anchor["normal"], opening, walk_y, end_y,
			chosen, p, materials, parts, quantities, cost_items, walk_surfaces
		)

	return {
		"walk_y": walk_y,
		"footprint": frame["footprint"],
		"parts": parts,
		"rails": rails,
		"columns": columns,
		"connections": options,
		"chosen_connection": chosen,
		"walk_surfaces": walk_surfaces,
		"quantities": quantities,
		"cost_items": cost_items,
		"materials": materials,
	}


# --- cantilever --------------------------------------------------------------


static func _layout_cantilever(
	p: DetailPlacement,
	descriptor: DetailDescriptor,
	anchor: Dictionary,
	context: Dictionary,
	issues: Array[Dictionary],
	materials: Dictionary
) -> Dictionary:
	var frame := _platform_frame(anchor, p.width, p.depth)
	var walk_y := float(anchor["elevation"]) + p.elevation_offset
	var centroid := _midpoint(anchor["point"], frame["outer_left"], frame["outer_right"])
	var ground := terrain_height(context, centroid)
	var parts: Array[Dictionary] = []
	var quantities: Dictionary = {}
	var cost_items: Array[Dictionary] = []
	var columns: Array[Dictionary] = []
	var walk_surfaces: Array[Dictionary] = []
	var area := absf(Geom2D.signed_area(Geom2D.to_ccw(frame["footprint"])))
	var deck_material: StringName = materials.get("deck", &"concrete")
	parts.append({
		"kind": &"prism",
		"footprint": frame["footprint"],
		"base": walk_y - DECK_THICKNESS,
		"top": walk_y,
		"material": deck_material,
	})
	_accum(quantities, "deck_area_m2", area)
	_add_cost(cost_items, &"deck", "Balcony slab", int(roundf(area * DECK_CENTS_PER_M2)), area, "m2")

	var elevated := walk_y - ground
	if descriptor.id == &"balcony" and elevated < MIN_BALCONY_LIFT:
		_add_issue(issues, ISSUE_NOT_ELEVATED, SEVERITY_BLOCKING,
			"A balcony must sit at least %.1f m above the ground." % MIN_BALCONY_LIFT, p.id)

	var mode := str(_param(p, "support_columns", "auto"))
	var supported := descriptor.id == &"loggia"
	if descriptor.id == &"balcony":
		supported = mode == "always" or (mode == "auto" and p.depth > MAX_CANTILEVER)
	if p.depth > MAX_CANTILEVER + EPSILON and descriptor.id == &"balcony":
		_add_issue(issues, ISSUE_SUPPORT_REQUIRED, SEVERITY_ADVISORY,
			"A %.1f m projection needs posts; they are added to the ground." % p.depth, p.id)
	if descriptor.max_span > 0.0 and p.depth > descriptor.max_span + EPSILON:
		_add_issue(issues, ISSUE_IMPOSSIBLE_SPAN, SEVERITY_BLOCKING,
			"A %s can project %.1f m; this is %.1f m. Use posts or a loggia." % [
				descriptor.label.to_lower(), descriptor.max_span, p.depth
			], p.id)

	var column_material: StringName = materials.get("columns", &"render")
	var column_height := 0.0
	if supported and elevated > 0.2:
		var spacing := clampf(_number(p, "column_spacing", 2.4), 1.6, 4.0)
		var points: Array[Vector2] = []
		if descriptor.id == &"loggia":
			points = _column_points("evenly", frame["outer_left"], frame["outer_right"], spacing)
		else:
			points = [frame["outer_left"], frame["outer_right"]]
		column_height = walk_y - DECK_THICKNESS - ground
		for point in points:
			_add_column(parts, columns, point, 0.14, ground, walk_y - DECK_THICKNESS, "round", column_material, column_material, false, column_material)
		if not points.is_empty():
			_accum(quantities, "column_count", points.size())
			_accum(quantities, "column_length_m", column_height * float(points.size()))
			_add_cost(cost_items, &"columns", "Support posts", int(roundf(column_height * float(points.size()) * COLUMN_CENTS_PER_M)), column_height * float(points.size()), "m")

	if descriptor.id == &"balcony" and _flag(p, "brackets", true) and not supported:
		var bracket_material: StringName = materials.get("brackets", &"trim")
		var half := p.width * 0.5
		var side: Vector2 = anchor["tangent"]
		for side_sign in SIDES:
			var offset := side * (half - 0.12) * side_sign
			var start := Vector3(anchor["point"].x + offset.x, walk_y - 0.1, anchor["point"].y + offset.y)
			var end := Vector3(frame["outer_mid"].x + offset.x, walk_y - p.depth * 0.35, frame["outer_mid"].y + offset.y)
			parts.append({"kind": &"sloped_beam", "a": start, "b": end, "thickness": 0.08, "height": 0.12, "material": bracket_material})
		_accum(quantities, "bracket_count", 2)
		_add_cost(cost_items, &"brackets", "Balcony brackets", BRACKET_CENTS * 2, 2.0, "each")

	if _flag(p, "parapet", false):
		p.params["rail_infill"] = "panel"
		p.params["rail_height"] = 1.0
	var rails := _platform_rails("platform", frame, walk_y, p, materials, 0.0)
	_add_rails(rails, parts, quantities, cost_items)
	walk_surfaces.append(_walk_surface(
		str(p.id) + "_walk", descriptor.id, walk_y, frame["footprint"], float(anchor["elevation"]),
		Vector2(anchor["point"]), Vector2(anchor["normal"]), p.width, area
	))

	return {
		"walk_y": walk_y,
		"footprint": frame["footprint"],
		"parts": parts,
		"rails": rails,
		"columns": columns,
		"connections": [],
		"chosen_connection": {},
		"walk_surfaces": walk_surfaces,
		"quantities": quantities,
		"cost_items": cost_items,
		"materials": materials,
	}


# --- rail --------------------------------------------------------------------


static func _layout_rail(
	p: DetailPlacement,
	anchor: Dictionary,
	context: Dictionary,
	issues: Array[Dictionary],
	materials: Dictionary
) -> Dictionary:
	var base_y := float(anchor["elevation"]) + p.elevation_offset
	var tangent: Vector2 = anchor["tangent"]
	var length := p.width
	var edge_length := float(anchor["edge_length"])
	var start := Vector2(anchor["point"])
	if edge_length > 0.05:
		if length > edge_length:
			length = edge_length
			_add_issue(issues, ISSUE_OUT_OF_RANGE, SEVERITY_ADVISORY,
				"The rail is limited to the %.1f m edge it is attached to." % edge_length, p.id)
		var along := (Vector2(anchor["point"]) - Vector2(anchor["edge_start"])).dot(tangent)
		var offset := clampf(along - length * 0.5, 0.0, maxf(0.0, edge_length - length))
		start = Vector2(anchor["edge_start"]) + tangent * offset
	var end := start + tangent * length
	var runs: Array[Dictionary] = []
	runs.append(_rail_run(str(p.id) + "_rail_1", start, end, base_y, p, materials))
	var parts: Array[Dictionary] = []
	var quantities: Dictionary = {}
	var cost_items: Array[Dictionary] = []
	_add_rails(runs, parts, quantities, cost_items)
	return {
		"walk_y": base_y,
		"footprint": PackedVector2Array(),
		"parts": parts,
		"rails": runs,
		"columns": [],
		"connections": [],
		"chosen_connection": {},
		"walk_surfaces": [],
		"quantities": quantities,
		"cost_items": cost_items,
		"materials": materials,
	}


# --- column ------------------------------------------------------------------


static func _layout_column(
	p: DetailPlacement,
	anchor: Dictionary,
	context: Dictionary,
	issues: Array[Dictionary],
	materials: Dictionary
) -> Dictionary:
	var base_y := float(anchor["elevation"]) + p.elevation_offset
	var height := clampf(_number(p, "height", 2.7), 1.4, 6.0)
	var radius := maxf(0.05, p.width * 0.5)
	var profile := str(_param(p, "profile", "round"))
	var base_height := clampf(_number(p, "base_height", 0.12), 0.0, 0.4)
	var capital := _flag(p, "capital", true)
	var parts: Array[Dictionary] = []
	var columns: Array[Dictionary] = []
	var shaft_material: StringName = materials.get("column", &"render")
	var base_material: StringName = materials.get("base", &"concrete")
	var capital_material: StringName = materials.get("capital", &"trim")
	_add_column(parts, columns, Vector2(anchor["point"]), radius, base_y, base_y + height, profile, shaft_material, base_material, capital, capital_material, base_height)
	var quantities: Dictionary = {}
	var cost_items: Array[Dictionary] = []
	_accum(quantities, "column_count", 1)
	_accum(quantities, "column_length_m", height)
	_add_cost(cost_items, &"columns", "Column", int(roundf(height * COLUMN_CENTS_PER_M)), height, "m")
	if height < HEADROOM_BLOCKING:
		_add_issue(issues, ISSUE_BAD_CLEARANCE, SEVERITY_BLOCKING,
			"Only %.2f m of headroom under the beam; 1.70 m is the minimum." % height, p.id)
	elif height < HEADROOM_ADVISORY:
		_add_issue(issues, ISSUE_BAD_CLEARANCE, SEVERITY_ADVISORY,
			"Only %.2f m of headroom under the beam; 2.00 m is comfortable." % height, p.id)
	return {
		"walk_y": base_y,
		"footprint": PackedVector2Array(),
		"parts": parts,
		"rails": [],
		"columns": columns,
		"connections": [],
		"chosen_connection": {},
		"walk_surfaces": [],
		"quantities": quantities,
		"cost_items": cost_items,
		"materials": materials,
	}


# --- stair / ramp ------------------------------------------------------------


static func _layout_connection(
	p: DetailPlacement,
	descriptor: DetailDescriptor,
	anchor: Dictionary,
	context: Dictionary,
	issues: Array[Dictionary],
	materials: Dictionary
) -> Dictionary:
	var top_y := float(anchor["elevation"]) + p.elevation_offset
	var origin := Vector2(anchor["point"])
	var normal: Vector2 = anchor["normal"]
	var estimated_run := maxf(1.0, top_y - terrain_height(context, origin)) * 3.0
	var ground := terrain_height(context, origin + normal * estimated_run)
	var rise := top_y - ground
	var width := p.width
	var options := _connection_options(rise, p, context, width)
	var chosen := {}
	if rise < MIN_RISE:
		_add_issue(issues, ISSUE_FLAT_CONNECTION, SEVERITY_ADVISORY,
			"The two levels are flush; no stair or ramp is needed.", p.id)
	else:
		for option in options:
			if StringName(str(option["kind"])) == descriptor.id:
				chosen = option
				break
		if chosen.is_empty():
			chosen = options[0] if not options.is_empty() else {}
		if not chosen.is_empty() and not bool(chosen["valid"]):
			for reason in chosen["reasons"]:
				_add_issue(issues, ISSUE_IMPOSSIBLE_SPAN, SEVERITY_BLOCKING, reason, p.id)
	var parts: Array[Dictionary] = []
	var quantities: Dictionary = {}
	var cost_items: Array[Dictionary] = []
	var walk_surfaces: Array[Dictionary] = []
	if not chosen.is_empty():
		var kind := StringName(str(chosen["kind"]))
		var end_y := top_y - float(chosen["rise_m"])
		_build_connection(kind, str(p.id), origin, normal, width, top_y, end_y, chosen, p, materials, parts, quantities, cost_items, walk_surfaces)
	return {
		"walk_y": top_y,
		"footprint": PackedVector2Array(),
		"parts": parts,
		"rails": [],
		"columns": [],
		"connections": options,
		"chosen_connection": chosen,
		"walk_surfaces": walk_surfaces,
		"quantities": quantities,
		"cost_items": cost_items,
		"materials": materials,
	}


# --- awning ------------------------------------------------------------------


static func _layout_awning(
	p: DetailPlacement,
	anchor: Dictionary,
	context: Dictionary,
	issues: Array[Dictionary],
	materials: Dictionary
) -> Dictionary:
	var tangent: Vector2 = anchor["tangent"]
	var normal: Vector2 = anchor["normal"]
	var origin := Vector2(anchor["point"])
	var half := p.width * 0.5
	var mount_height := clampf(_number(p, "mount_height", 2.6), 1.8, 4.0)
	var drop := clampf(_number(p, "drop", 0.35), 0.1, 1.2)
	var valance := clampf(_number(p, "valance", 0.25), 0.0, 0.5)
	var mount_y := float(anchor["elevation"]) + p.elevation_offset + mount_height
	var inner_left := origin - tangent * half
	var inner_right := origin + tangent * half
	var outer_mid := origin + normal * p.depth
	var outer_left := outer_mid - tangent * half
	var outer_right := outer_mid + tangent * half
	var canopy_material: StringName = materials.get("canopy", &"roof")
	var frame_material: StringName = materials.get("frame", &"trim")
	var valance_material: StringName = materials.get("valance", &"render")
	var parts: Array[Dictionary] = []
	var quantities: Dictionary = {}
	var cost_items: Array[Dictionary] = []
	var corners := PackedVector3Array([
		Vector3(inner_left.x, mount_y, inner_left.y),
		Vector3(inner_right.x, mount_y, inner_right.y),
		Vector3(outer_right.x, mount_y - drop, outer_right.y),
		Vector3(outer_left.x, mount_y - drop, outer_left.y),
	])
	parts.append({"kind": &"sloped_slab", "corners": corners, "thickness": 0.06, "material": canopy_material})
	var slope_length := sqrt(p.depth * p.depth + drop * drop)
	var canopy_area := p.width * slope_length
	_accum(quantities, "canopy_area_m2", canopy_area)
	_accum(quantities, "pitch_deg", rad_to_deg(atan2(drop, p.depth)))
	_add_cost(cost_items, &"canopy", "Awning canopy", int(roundf(canopy_area * AWNING_CENTS_PER_M2)), canopy_area, "m2")

	if valance > 0.05:
		parts.append({
			"kind": &"prism",
			"footprint": _beam_loop(outer_left, outer_right, 0.05),
			"base": mount_y - drop - valance,
			"top": mount_y - drop,
			"material": valance_material,
		})
		_accum(quantities, "valance_length_m", p.width)

	if _flag(p, "brackets", true):
		for side_sign in SIDES:
			var offset := tangent * (half - 0.15) * side_sign
			var start := Vector3(origin.x + offset.x, mount_y - 0.12, origin.y + offset.y)
			var end := Vector3(outer_mid.x + offset.x, mount_y - drop - 0.08, outer_mid.y + offset.y)
			parts.append({"kind": &"sloped_beam", "a": start, "b": end, "thickness": 0.06, "height": 0.1, "material": frame_material})
		_accum(quantities, "bracket_count", 2)

	if _flag(p, "posts", false):
		var ground := terrain_height(context, outer_mid)
		var post_height := mount_y - drop - ground
		var post_material: StringName = materials.get("frame", &"trim")
		var columns: Array[Dictionary] = []
		for point in [outer_left, outer_right]:
			_add_column(parts, columns, point, 0.08, ground, mount_y - drop, "square", post_material, post_material, false, post_material)
		_accum(quantities, "column_count", 2)
		_accum(quantities, "column_length_m", post_height * 2.0)
		_add_cost(cost_items, &"posts", "Awning posts", int(roundf(post_height * 2.0 * COLUMN_CENTS_PER_M)), post_height * 2.0, "m")

	var clearance := mount_height - drop
	if clearance < MIN_CLEARANCE:
		_add_issue(issues, ISSUE_BAD_CLEARANCE, SEVERITY_BLOCKING,
			"Only %.2f m of headroom under the awning; 1.80 m is the minimum." % clearance, p.id)
	elif clearance < AWNING_CLEARANCE_ADVISORY:
		_add_issue(issues, ISSUE_BAD_CLEARANCE, SEVERITY_ADVISORY,
			"Only %.2f m of headroom under the awning; 2.10 m is comfortable." % clearance, p.id)

	return {
		"walk_y": mount_y,
		"footprint": PackedVector2Array([inner_left, inner_right, outer_right, outer_left]),
		"parts": parts,
		"rails": [],
		"columns": [],
		"connections": [],
		"chosen_connection": {},
		"walk_surfaces": [],
		"quantities": quantities,
		"cost_items": cost_items,
		"materials": materials,
	}


# --- bridge ------------------------------------------------------------------


static func _layout_bridge(
	p: DetailPlacement,
	descriptor: DetailDescriptor,
	anchor: Dictionary,
	context: Dictionary,
	issues: Array[Dictionary],
	materials: Dictionary
) -> Dictionary:
	if p.span.is_empty():
		_add_issue(issues, ISSUE_MISSING_ANCHOR, SEVERITY_BLOCKING,
			"The skybridge has no second anchor; pick the far end.", p.id)
		return {}
	var second := _resolve_second_anchor(p, context, issues)
	if second.is_empty():
		return {}
	var start := Vector2(anchor["point"])
	var end := Vector2(second["point"])
	var chord := end - start
	var span := chord.length()
	if span <= EPSILON:
		_add_issue(issues, ISSUE_SPAN_TOO_SHORT, SEVERITY_BLOCKING,
			"The two bridge anchors are at the same point.", p.id)
		return {}
	var direction := chord / span
	var side := Vector2(-direction.y, direction.x)
	var half := p.width * 0.5
	var walk_y := maxf(float(anchor["elevation"]), float(second["elevation"])) + p.elevation_offset
	var corners := PackedVector2Array([
		start - side * half,
		start + side * half,
		end + side * half,
		end - side * half,
	])
	var parts: Array[Dictionary] = []
	var quantities: Dictionary = {}
	var cost_items: Array[Dictionary] = []
	var walk_surfaces: Array[Dictionary] = []
	var deck_material: StringName = materials.get("deck", &"concrete")
	var area := absf(Geom2D.signed_area(Geom2D.to_ccw(corners)))
	parts.append({
		"kind": &"prism",
		"footprint": corners,
		"base": walk_y - DECK_THICKNESS,
		"top": walk_y,
		"material": deck_material,
	})
	_accum(quantities, "deck_area_m2", area)
	_accum(quantities, "span_m", span)
	_add_cost(cost_items, &"deck", "Bridge deck", int(roundf(area * BRIDGE_CENTS_PER_M2)), area, "m2")

	if span < 1.2:
		_add_issue(issues, ISSUE_SPAN_TOO_SHORT, SEVERITY_BLOCKING,
			"A %.1f m span is too short to bridge; move the far anchor out." % span, p.id)
	if descriptor.max_span > 0.0 and span > descriptor.max_span + EPSILON:
		_add_issue(issues, ISSUE_IMPOSSIBLE_SPAN, SEVERITY_BLOCKING,
			"A skybridge spans %.1f m at most; this is %.1f m. Split it with a pier." % [descriptor.max_span, span],
			p.id)
	elif span > descriptor.max_span * 0.6:
		_add_issue(issues, ISSUE_IMPOSSIBLE_SPAN, SEVERITY_ADVISORY,
			"A %.1f m span needs a deep truss; the web is %.1f m deep." % [span, _truss_depth(span)], p.id)

	var truss := _flag(p, "truss", true)
	var truss_material: StringName = materials.get("truss", &"trim")
	if truss:
		var depth := _truss_depth(span)
		var inset := maxf(0.0, half - 0.12)
		for side_sign in SIDES:
			var offset := side * inset * side_sign
			var beam_start := start + offset
			var beam_end := end + offset
			parts.append({
				"kind": &"prism",
				"footprint": _beam_loop(beam_start, beam_end, 0.18),
				"base": walk_y - DECK_THICKNESS - depth,
				"top": walk_y - DECK_THICKNESS,
				"material": truss_material,
			})
		_accum(quantities, "truss_length_m", span * 2.0)
		_accum(quantities, "truss_depth_m", depth)
		_add_cost(cost_items, &"truss", "Bridge truss", int(roundf(span * 2.0 * TRUSS_CENTS_PER_M)), span * 2.0, "m")

	var enclosed := _flag(p, "enclosed", false)
	var glass_material: StringName = materials.get("infill", &"glass")
	var roof_material: StringName = materials.get("roof", &"roof")
	var rails: Array[Dictionary] = []
	if enclosed:
		var roof_y := walk_y + ENCLOSED_HEIGHT
		for side_sign in SIDES:
			var offset := side * maxf(0.0, half - 0.06) * side_sign
			var wall_start := start + offset
			var wall_end := end + offset
			parts.append({
				"kind": &"prism",
				"footprint": _beam_loop(wall_start, wall_end, 0.12),
				"base": walk_y,
				"top": roof_y,
				"material": glass_material,
			})
			parts.append({
				"kind": &"prism",
				"footprint": _beam_loop(wall_start, wall_end, 0.12),
				"base": roof_y,
				"top": roof_y + 0.15,
				"material": roof_material,
			})
		parts.append({
			"kind": &"prism",
			"footprint": corners,
			"base": roof_y + 0.15,
			"top": roof_y + 0.3,
			"material": roof_material,
		})
		_accum(quantities, "glazing_area_m2", span * ENCLOSED_HEIGHT * 2.0)
		_accum(quantities, "roof_area_m2", area)
		_add_cost(cost_items, &"glazing", "Breezeway glazing", int(roundf(span * ENCLOSED_HEIGHT * 2.0 * GLASS_CENTS_PER_M2)), span * ENCLOSED_HEIGHT * 2.0, "m2")
		_add_cost(cost_items, &"roof", "Breezeway roof", int(roundf(area * DECK_CENTS_PER_M2)), area, "m2")
	else:
		for side_sign in SIDES:
			var offset := side * maxf(0.0, half - 0.05) * side_sign
			rails.append(_rail_run(
				"%s_rail_%d" % [str(p.id), 1 if side_sign > 0.0 else 2],
				start + offset, end + offset, walk_y, p, materials
			))
		_add_rails(rails, parts, quantities, cost_items)

	var ground := terrain_height(context, (start + end) * 0.5)
	var clearance := walk_y - DECK_THICKNESS - ground
	var required := clampf(_number(p, "clearance", BASE_CLEARANCE), 2.0, 6.0)
	_accum(quantities, "clearance_m", clearance)
	if clearance < MIN_CLEARANCE:
		_add_issue(issues, ISSUE_BAD_CLEARANCE, SEVERITY_BLOCKING,
			"Only %.2f m under the bridge deck; 1.80 m is the minimum." % clearance, p.id)
	elif clearance < required:
		_add_issue(issues, ISSUE_BAD_CLEARANCE, SEVERITY_ADVISORY,
			"Only %.2f m under the bridge deck; %.2f m is requested." % [clearance, required], p.id)

	var level_difference := absf(float(anchor["elevation"]) - float(second["elevation"]))
	if level_difference >= MIN_RISE:
		var options := suggest_connections(level_difference, 0.0, p.width)
		_add_issue(issues, ISSUE_LEVEL_MISMATCH, SEVERITY_ADVISORY,
			"The two ends differ by %.2f m; add a stair or ramp at the lower end." % level_difference, p.id)
		walk_surfaces.append(_walk_surface(
			str(p.id) + "_walk", &"bridge", walk_y, corners, float(anchor["elevation"]),
			start, direction, p.width, area
		))
		var mismatched: Dictionary = walk_surfaces[walk_surfaces.size() - 1]
		mismatched["level_difference_m"] = level_difference
		mismatched["connection_options"] = options
	else:
		walk_surfaces.append(_walk_surface(
			str(p.id) + "_walk", &"bridge", walk_y, corners, float(anchor["elevation"]),
			start, direction, p.width, area
		))
	var surface: Dictionary = walk_surfaces[0]
	surface["entry_a"] = Vector3(start.x + direction.x * 0.05, walk_y, start.y + direction.y * 0.05)
	surface["entry_b"] = Vector3(end.x - direction.x * 0.05, walk_y, end.y - direction.y * 0.05)
	surface["direction"] = Vector3(direction.x, 0.0, direction.y)

	return {
		"walk_y": walk_y,
		"footprint": corners,
		"parts": parts,
		"rails": rails,
		"columns": [],
		"connections": [],
		"chosen_connection": {},
		"walk_surfaces": walk_surfaces,
		"quantities": quantities,
		"cost_items": cost_items,
		"materials": materials,
	}


static func _resolve_second_anchor(
	p: DetailPlacement,
	context: Dictionary,
	issues: Array[Dictionary]
) -> Dictionary:
	var second := DetailPlacement.new()
	second.id = p.id
	second.descriptor_id = p.descriptor_id
	second.story_id = StringName(str(p.span.get("story_id", "")))
	second.anchor_kind = StringName(str(p.span.get("kind", DetailPlacement.ANCHOR_SLAB)))
	second.anchor_point = DetailPlacement.decode_point(p.span.get("point", []))
	second.anchor_source_id = StringName(str(p.span.get("source_id", "")))
	second.anchor_t = clampf(float(p.span.get("t", 0.5)), 0.0, 1.0)
	second.face = -1 if int(p.span.get("face", 1)) < 0 else 1
	if not (is_finite(second.anchor_point.x) and is_finite(second.anchor_point.y)):
		_add_issue(issues, ISSUE_MISSING_ANCHOR, SEVERITY_BLOCKING,
			"The far bridge anchor is not a valid point.", p.id)
		return {}
	return _resolve_anchor(second, context, issues)


static func _truss_depth(span: float) -> float:
	return clampf(span / 12.0, TRUSS_DEPTH_MIN, TRUSS_DEPTH_MAX)


# --- geometry helpers --------------------------------------------------------


static func _platform_frame(anchor: Dictionary, width: float, depth: float) -> Dictionary:
	var tangent: Vector2 = anchor["tangent"]
	var normal: Vector2 = anchor["normal"]
	var origin := Vector2(anchor["point"])
	var half := width * 0.5
	var outer_mid := origin + normal * depth
	var inner_left := origin - tangent * half
	var inner_right := origin + tangent * half
	var outer_right := outer_mid + tangent * half
	var outer_left := outer_mid - tangent * half
	return {
		"inner_mid": origin,
		"outer_mid": outer_mid,
		"inner_left": inner_left,
		"inner_right": inner_right,
		"outer_left": outer_left,
		"outer_right": outer_right,
		"footprint": PackedVector2Array([inner_left, inner_right, outer_right, outer_left]),
	}


static func _midpoint(origin: Vector2, left: Vector2, right: Vector2) -> Vector2:
	return (left + right) * 0.5 if left.distance_to(right) > 0.01 else origin


static func _column_points(mode: String, left: Vector2, right: Vector2, spacing: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if mode == "none":
		return out
	if mode == "corners":
		out.append(left)
		out.append(right)
		return out
	var length := left.distance_to(right)
	if length < 0.05:
		return out
	var count := maxi(2, ceili(length / maxf(spacing, 0.1)) + 1)
	for index in count:
		out.append(left.lerp(right, float(index) / float(count - 1)))
	return out


static func _platform_rails(
	prefix: String,
	frame: Dictionary,
	walk_y: float,
	p: DetailPlacement,
	materials: Dictionary,
	opening: float
) -> Array[Dictionary]:
	var runs: Array[Dictionary] = []
	var sides := str(_param(p, "rail_sides", "outer_and_sides"))
	if sides == "none":
		return runs
	var outer_left: Vector2 = frame["outer_left"]
	var outer_right: Vector2 = frame["outer_right"]
	var inner_left: Vector2 = frame["inner_left"]
	var inner_right: Vector2 = frame["inner_right"]
	var width := outer_left.distance_to(outer_right)
	if opening > 0.05 and width - opening > 0.2:
		var direction := (outer_right - outer_left).normalized()
		var centre := outer_left.lerp(outer_right, 0.5)
		var left_end := centre - direction * (opening * 0.5)
		var right_start := centre + direction * (opening * 0.5)
		runs.append(_rail_run(prefix + "_rail_1", outer_left, left_end, walk_y, p, materials))
		runs.append(_rail_run(prefix + "_rail_2", right_start, outer_right, walk_y, p, materials))
	elif opening <= 0.05:
		runs.append(_rail_run(prefix + "_rail_1", outer_left, outer_right, walk_y, p, materials))
	if sides == "outer_and_sides":
		runs.append(_rail_run(prefix + "_rail_3", inner_left, outer_left, walk_y, p, materials))
		runs.append(_rail_run(prefix + "_rail_4", inner_right, outer_right, walk_y, p, materials))
	return runs


static func _rail_run(run_id: String, a: Vector2, b: Vector2, base_y: float, p: DetailPlacement, materials: Dictionary) -> Dictionary:
	var length := a.distance_to(b)
	var height := clampf(_number(p, "rail_height", 1.05), RAIL_HEIGHT_MIN, RAIL_HEIGHT_MAX)
	var spacing := clampf(_number(p, "post_spacing", 1.5), 0.9, 2.4)
	var posts := 0
	if length > 0.05:
		posts = maxi(2, ceili(length / spacing) + 1)
	return {
		"run_id": run_id,
		"a": a,
		"b": b,
		"length_m": length,
		"base_y": base_y,
		"height": height,
		"post_spacing": spacing,
		"post_count": posts,
		"infill": str(_param(p, "rail_infill", "balusters")),
		"material": materials.get("rail", &"trim"),
		"infill_material": materials.get("infill", &"glass"),
	}


static func _add_rails(
	runs: Array[Dictionary],
	parts: Array[Dictionary],
	quantities: Dictionary,
	cost_items: Array[Dictionary]
) -> float:
	var total := 0.0
	var posts := 0
	for raw in runs:
		var run: Dictionary = raw
		var length := float(run["length_m"])
		total += length
		posts += int(run["post_count"])
		parts.append({
			"kind": &"rail_run",
			"a": run["a"],
			"b": run["b"],
			"base": float(run["base_y"]),
			"height": float(run["height"]),
			"infill": str(run["infill"]),
			"material": run["material"],
			"infill_material": run["infill_material"],
			"post_spacing": float(run["post_spacing"]),
		})
	if total > 0.0:
		_accum(quantities, "rail_length_m", total)
		_accum(quantities, "rail_post_count", posts)
		_add_cost(cost_items, &"rails", "Rails", int(roundf(total * RAIL_CENTS_PER_M)), total, "m")
		_add_cost(cost_items, &"rail_posts", "Rail posts", POST_CENTS * posts, float(posts), "each")
	return total


static func _add_column(
	parts: Array[Dictionary],
	columns: Array[Dictionary],
	point: Vector2,
	radius: float,
	base_y: float,
	top_y: float,
	profile: String,
	shaft_material: StringName,
	base_material: StringName,
	capital: bool,
	capital_material: StringName,
	base_height: float = 0.12
) -> void:
	if top_y - base_y <= 0.05:
		return
	parts.append({
		"kind": &"column",
		"point": point,
		"radius": maxf(0.03, radius),
		"base": base_y,
		"top": top_y,
		"profile": profile,
		"material": shaft_material,
		"base_material": base_material,
		"capital": capital,
		"capital_material": capital_material,
		"base_height": base_height,
	})
	columns.append({
		"id": "column_%d" % (columns.size() + 1),
		"point": point,
		"radius": radius,
		"base_y": base_y,
		"top_y": top_y,
		"height_m": top_y - base_y,
		"profile": profile,
	})


static func _build_connection(
	kind: StringName,
	prefix: String,
	origin: Vector2,
	normal: Vector2,
	width: float,
	top_y: float,
	bottom_y: float,
	option: Dictionary,
	p: DetailPlacement,
	materials: Dictionary,
	parts: Array[Dictionary],
	quantities: Dictionary,
	cost_items: Array[Dictionary],
	walk_surfaces: Array[Dictionary]
) -> void:
	var half := width * 0.5
	var side := Vector2(-normal.y, normal.x)
	var rise := top_y - bottom_y
	var run := float(option.get("run_m", 0.0))
	if run <= EPSILON:
		return
	var end := origin + normal * run
	if kind == &"ramp":
		var surface_material: StringName = materials.get("surface", &"concrete")
		var kerb_material: StringName = materials.get("kerb", &"concrete")
		var corners := PackedVector3Array([
			Vector3(origin.x - side.x * half, top_y, origin.y - side.y * half),
			Vector3(origin.x + side.x * half, top_y, origin.y + side.y * half),
			Vector3(end.x + side.x * half, bottom_y, end.y + side.y * half),
			Vector3(end.x - side.x * half, bottom_y, end.y - side.y * half),
		])
		parts.append({"kind": &"sloped_slab", "corners": corners, "thickness": 0.12, "material": surface_material})
		var ramp_area := run * width
		_accum(quantities, "ramp_area_m2", ramp_area)
		_add_cost(cost_items, &"ramp", "Ramp surface", int(roundf(ramp_area * RAMP_CENTS_PER_M2)), ramp_area, "m2")
		var kerb := clampf(_number(p, "kerb", 0.12), 0.0, 0.2)
		if kerb > 0.0:
			for side_sign in SIDES:
				var offset := side * (half - 0.04) * side_sign
				parts.append({
					"kind": &"sloped_beam",
					"a": Vector3(origin.x + offset.x, top_y + kerb, origin.y + offset.y),
					"b": Vector3(end.x + offset.x, bottom_y + kerb, end.y + offset.y),
					"thickness": 0.08,
					"height": kerb,
					"material": kerb_material,
				})
	else:
		var treads_material: StringName = materials.get("treads", &"concrete")
		var steps := int(option.get("steps", 0))
		var riser := float(option.get("riser_m", 0.0))
		var tread := float(option.get("tread_m", 0.0))
		for index in range(1, steps + 1):
			var centre := origin + normal * ((float(index) - 1.0) * tread + tread * 0.5)
			parts.append({
				"kind": &"box",
				"center": centre,
				"forward": normal,
				"length": tread,
				"width": width,
				"base": bottom_y - 0.1,
				"top": top_y - float(index) * riser,
				"material": treads_material,
			})
		_accum(quantities, "step_count", steps)
		_add_cost(cost_items, &"steps", "Stair steps", STEP_CENTS * steps, float(steps), "each")

	var landing := float(option.get("landing_m", 0.0))
	var landing_material: StringName = materials.get("treads", materials.get("surface", &"concrete"))
	if landing > 0.05:
		var pad_centre := origin + normal * (run + landing * 0.5)
		parts.append({
			"kind": &"box",
			"center": pad_centre,
			"forward": normal,
			"length": landing,
			"width": width,
			"base": bottom_y - 0.12,
			"top": bottom_y + 0.02,
			"material": landing_material,
		})
		_accum(quantities, "landing_area_m2", landing * width)

	if _flag(p, "railings", true):
		var rail_material: StringName = materials.get("rail", &"trim")
		var length := sqrt(run * run + rise * rise)
		for side_sign in SIDES:
			var offset := side * (half - 0.05) * side_sign
			parts.append({
				"kind": &"sloped_beam",
				"a": Vector3(origin.x + offset.x, top_y + HANDRAIL_HEIGHT, origin.y + offset.y),
				"b": Vector3(end.x + offset.x, bottom_y + HANDRAIL_HEIGHT, end.y + offset.y),
				"thickness": HANDRAIL_THICKNESS,
				"height": HANDRAIL_DEPTH,
				"material": rail_material,
			})
		_accum(quantities, "handrail_length_m", length * 2.0)
		_add_cost(cost_items, &"handrails", "Handrails", int(roundf(length * 2.0 * RAIL_CENTS_PER_M)), length * 2.0, "m")

	walk_surfaces.append({
		"id": prefix + "_walk",
		"kind": kind,
		"elevation": top_y,
		"bottom_y": bottom_y,
		"width": width,
		"start": Vector3(origin.x, top_y, origin.y),
		"end": Vector3(end.x, bottom_y, end.y),
		"direction": Vector3(normal.x, 0.0, normal.y),
		"run_m": run,
		"rise_m": rise,
		"steps": int(option.get("steps", 0)),
		"landing_m": landing,
	})


static func _walk_surface(
	surface_id: String,
	kind: StringName,
	elevation: float,
	footprint: PackedVector2Array,
	host_elevation: float,
	inner_point: Vector2,
	normal: Vector2,
	width: float,
	area: float
) -> Dictionary:
	var loop := PackedVector3Array()
	for point in footprint:
		loop.append(Vector3(point.x, elevation, point.y))
	var direction := Vector3(normal.x, 0.0, normal.y)
	var outer_entry := inner_point + normal * 0.5
	if footprint.size() >= 4:
		outer_entry = (footprint[2] + footprint[3]) * 0.5
	return {
		"id": surface_id,
		"kind": kind,
		"elevation": elevation,
		"host_elevation": host_elevation,
		"width": width,
		"area_m2": area,
		"loop": loop,
		"entry_a": Vector3(inner_point.x, elevation, inner_point.y),
		"entry_b": Vector3(outer_entry.x, elevation, outer_entry.y),
		"direction": direction,
	}


static func _beam_loop(a: Vector2, b: Vector2, thickness: float) -> PackedVector2Array:
	var chord := b - a
	var length := chord.length()
	if length <= EPSILON:
		return PackedVector2Array()
	var direction := chord / length
	var side := Vector2(-direction.y, direction.x) * (thickness * 0.5)
	return PackedVector2Array([a - side, b - side, b + side, a + side])


static func _connection_options(rise: float, p: DetailPlacement, context: Dictionary, width: float) -> Array[Dictionary]:
	var max_riser := clampf(_number(p, "max_riser", DEFAULT_MAX_RISER), 0.15, 0.22)
	var tread := clampf(_number(p, "tread", DEFAULT_TREAD), 0.25, 0.35)
	var landing := clampf(_number(p, "landing", DEFAULT_LANDING), 0.0, 3.0)
	return suggest_connections(rise, _available_run(context), width, max_riser, tread, landing, _ramp_ratio(p))


static func _ramp_ratio(p: DetailPlacement) -> float:
	var text := str(_param(p, "slope", "1:12"))
	match text:
		"1:8":
			return 0.125
		"1:10":
			return 0.1
		_:
			return RAMP_SLOPE


static func _choose_connection(p: DetailPlacement, options: Array[Dictionary], issues: Array[Dictionary]) -> Dictionary:
	var choice := str(_param(p, "connection", "auto"))
	if choice == "none" or options.is_empty():
		return {}
	if choice == "stair" or choice == "ramp":
		for option in options:
			if StringName(str(option["kind"])) == StringName(choice):
				if not bool(option["valid"]):
					for reason in option["reasons"] as Array:
						_add_issue(issues, ISSUE_IMPOSSIBLE_SPAN, SEVERITY_BLOCKING, str(reason), p.id)
				return option
		return {}
	for option in options:
		if bool(option["valid"]) and bool(option["recommended"]):
			return option
	for option in options:
		if bool(option["valid"]):
			return option
	if not options.is_empty():
		var preferred: Dictionary = options[0]
		for reason in preferred["reasons"] as Array:
			_add_issue(issues, ISSUE_IMPOSSIBLE_SPAN, SEVERITY_BLOCKING, str(reason), p.id)
	return {}


static func _access_width(p: DetailPlacement) -> float:
	return clampf(_number(p, "connection_width", 1.2), 0.8, 3.0)


static func _available_run(context: Dictionary) -> float:
	return maxf(0.0, float(context.get("available_run", 0.0)))


# --- small helpers -----------------------------------------------------------


static func _param(p: DetailPlacement, key: String, fallback: Variant) -> Variant:
	return p.params.get(key, fallback)


static func _number(p: DetailPlacement, key: String, fallback: float) -> float:
	var value: Variant = p.params.get(key, fallback)
	if value is float or value is int:
		var number := float(value)
		if is_finite(number):
			return number
	return fallback


static func _flag(p: DetailPlacement, key: String, fallback: bool) -> bool:
	var value: Variant = p.params.get(key, fallback)
	if value is bool:
		return value
	if value is float or value is int:
		return float(value) > 0.5
	return fallback


static func _accum(quantities: Dictionary, key: String, value: Variant) -> void:
	quantities[key] = quantities.get(key, 0) + value


static func _add_cost(
	items: Array[Dictionary],
	item_id: StringName,
	label: String,
	cents: int,
	quantity: float,
	unit: String
) -> void:
	if cents <= 0:
		return
	items.append({
		"id": item_id,
		"label": label,
		"cents": cents,
		"quantity": quantity,
		"unit": unit,
	})


static func _add_issue(
	issues: Array[Dictionary],
	code: StringName,
	severity: StringName,
	reason: String,
	target_id: StringName = &""
) -> void:
	issues.append({
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_id": target_id,
	})


static func _result(
	p: DetailPlacement,
	descriptor: DetailDescriptor,
	anchor: Dictionary,
	layout: Dictionary,
	issues: Array[Dictionary],
	context: Dictionary
) -> Dictionary:
	var blocking := false
	for issue in issues:
		if StringName(issue.get("severity", SEVERITY_ADVISORY)) == SEVERITY_BLOCKING:
			blocking = true
			break
	var cost_items := _as_rows(layout.get("cost_items", []))
	var total := 0
	for item in cost_items:
		total += int(item.get("cents", 0))
	var footprint: PackedVector2Array = layout.get("footprint", PackedVector2Array())
	var walk_y := float(layout.get("walk_y", float(anchor.get("elevation", 0.0))))
	var quantities := _as_dict(layout.get("quantities", {}))
	var materials := _as_dict(layout.get("materials", {}))
	if blocking:
		# One contract for a refusal: no geometry and no charge, so a caller that
		# gates on `ok` or merges the parts can never build or bill a blocked detail.
		footprint = PackedVector2Array()
		quantities.clear()
		cost_items.clear()
		total = 0
	return {
		"ok": not blocking,
		"usable": not blocking,
		"blocking": blocking,
		"placement_id": p.id,
		"descriptor_id": descriptor.id,
		"kind": descriptor.id,
		"family": descriptor.family,
		"label": descriptor.label,
		"anchor": anchor,
		"walk_y": walk_y,
		"footprint": footprint,
		"rails": [] if blocking else _as_rows(layout.get("rails", [])),
		"columns": [] if blocking else _as_rows(layout.get("columns", [])),
		"parts": [] if blocking else _as_rows(layout.get("parts", [])),
		"connections": _as_rows(layout.get("connections", [])),
		"chosen_connection": {} if blocking else _as_row(layout.get("chosen_connection", {})),
		"walk_surfaces": [] if blocking else _as_rows(layout.get("walk_surfaces", [])),
		"issues": issues,
		"quantities": quantities,
		"cost_items": cost_items,
		"cost_cents": total,
		"materials": materials,
		"navigation_available": bool(context.get("navigation_available", false)),
	}


static func _refused(placement: DetailPlacement, code: StringName, reason: String, context: Dictionary) -> Dictionary:
	var issues: Array[Dictionary] = [{
		"code": code,
		"severity": SEVERITY_BLOCKING,
		"reason": reason,
		"target_id": placement.id,
	}]
	return {
		"ok": false,
		"usable": false,
		"blocking": true,
		"placement_id": placement.id,
		"descriptor_id": placement.descriptor_id,
		"kind": placement.descriptor_id,
		"family": &"",
		"label": "",
		"anchor": {},
		"walk_y": 0.0,
		"footprint": PackedVector2Array(),
		"rails": [],
		"columns": [],
		"parts": [],
		"connections": [],
		"chosen_connection": {},
		"walk_surfaces": [],
		"issues": issues,
		"quantities": {},
		"cost_items": [],
		"cost_cents": 0,
		"materials": {},
		"navigation_available": bool(context.get("navigation_available", false)),
	}


static func _as_rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				out.append(raw as Dictionary)
	return out


static func _as_row(value: Variant) -> Dictionary:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	return {}


static func _as_dict(value: Variant) -> Dictionary:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	return {}
