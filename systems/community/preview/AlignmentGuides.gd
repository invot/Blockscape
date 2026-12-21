class_name AlignmentGuides
extends RefCounted
## CP5.2 - snapping guides, magnetism and dimension text in PLAN space (DESIGN.md §2.6, §3).
##
## Pure and allocation-light: no node, no service, no scene. `PlanOverlay` calls it once per
## drag frame with the newest evaluator result and hands the answer to `GuideMesh` (dashed 3D
## lines that follow the terrain) and `DimensionLabels` (a pooled `Label3D` set).
##
## Footprint rule (the CP5.2 fix): a guide is a line **clipped to the plan bounds**, grown by
## `GUIDE_MARGIN_M`. It can never draw a reference line three times the plan's size, because
## the reference geometry is the plan's own boundary, streets and lot lines and the emitted
## segment is intersected with that rectangle.
##
## Magnetism: a dragged point within `SNAP_M` of a plan line takes the parallel (onto the
## line) or perpendicular (square to it) constraint, and between two parallel plan lines it
## takes their midline when the gaps are equal within `SNAP_M`. `options.suspend` (Shift)
## turns the whole thing off and returns the raw point with no guides.

## DESIGN.md §2.6 / prompt: magnetic inside 1.5 m.
const SNAP_M := 1.5
## A reference shorter than this is a tick, not a line worth aligning to.
const MIN_SEGMENT_M := 1.0
## Two directions closer than this share an axis (about 1.1 degrees).
const DIRECTION_EPS := 0.02
## How far a guide may run past the plan's own bounds (metres).
const GUIDE_MARGIN_M := 4.0
## Reference segments are capped so a 600-lot plan costs the same as a 120-lot plan.
const MAX_REFERENCE_SEGMENTS := 512
## A reference line's projection must fall within its span plus this much to count.
const SPAN_SLACK_M := 30.0
## Perpendicular snaps only make sense near the reference's own anchor.
const PERPENDICULAR_SLACK_M := 30.0

const KIND_PARALLEL := &"parallel"
const KIND_PERPENDICULAR := &"perpendicular"
const KIND_EQUAL_SPACING := &"equal_spacing"

const CURSOR_GRAB := &"grab"
const CURSOR_INSERT := &"insert"
const CURSOR_CURVE := &"curve"
const CURSOR_REFUSE := &"refuse"


## A drag payload from a module's hover: `{point, position, pointer, kind, handle, key}`.
## Returns `{point, position, pointer}` in plan space, or `{}` when the hover carries none.
static func drag_point(hover: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in ["point", "position", "pointer"]:
		var value: Variant = hover.get(key, null)
		if value is Vector2:
			out[key] = value
	var point: Variant = out.get("point", null)
	if point == null:
		point = out.get("position", null)
	if point == null:
		point = out.get("pointer", null)
	if point is Vector2:
		out["point"] = point
	return out


## Reference geometry from the evaluator result: boundary edges, street edges and the lot
## polygon edges, plus the plan's own bounds. Every segment names its plan key so a guide can
## say what it aligns with.
static func context(result: Dictionary) -> Dictionary:
	var segments: Array[Dictionary] = []
	var bounds := Rect2()
	var has_bounds := false
	for raw in _rows(result.get("edge_rows", [])):
		var a: Variant = raw.get("start", null)
		var b: Variant = raw.get("end", null)
		if not (a is Vector2) or not (b is Vector2):
			continue
		var start: Vector2 = a
		var end: Vector2 = b
		if not has_bounds:
			bounds = Rect2(start, Vector2.ZERO)
			has_bounds = true
		bounds = bounds.expand(start).expand(end)
		if start.distance_to(end) >= MIN_SEGMENT_M:
			segments.append({
				"a": start, "b": end, "kind": &"boundary",
				"target_key": StringName(str(raw.get("key", &"boundary"))),
			})
	var graph := _dict(result.get("street_graph", {}))
	for raw in _rows(graph.get("edges", [])):
		if segments.size() >= MAX_REFERENCE_SEGMENTS:
			break
		var points := _polyline(raw.get("points", PackedVector2Array()))
		if points.size() < 2:
			continue
		var first := points[0]
		var last := points[points.size() - 1]
		if first.distance_to(last) < MIN_SEGMENT_M:
			continue
		segments.append({
			"a": first, "b": last, "kind": &"street",
			"target_key": StringName(str(raw.get("key", &"street"))),
		})
	for raw in _rows(result.get("lots", [])):
		if segments.size() >= MAX_REFERENCE_SEGMENTS:
			break
		var polygon := _polyline(raw.get("polygon", PackedVector2Array()))
		if polygon.size() < 2:
			continue
		var lot_key := StringName(str(raw.get("key", &"lot")))
		for index in polygon.size():
			var a := polygon[index]
			var b := polygon[(index + 1) % polygon.size()]
			if a.distance_to(b) < MIN_SEGMENT_M:
				continue
			segments.append({"a": a, "b": b, "kind": &"lot_line", "target_key": lot_key})
			if segments.size() >= MAX_REFERENCE_SEGMENTS:
				break
	if not has_bounds:
		for segment in segments:
			var a: Vector2 = segment["a"]
			var b: Vector2 = segment["b"]
			bounds = Rect2(a, Vector2.ZERO) if not bounds.has_area() else bounds
			bounds = bounds.expand(a).expand(b)
	var segments_out: Array = segments
	return {"segments": segments_out, "bounds": bounds}


## `drag` is the hover payload; `reference` is `context(result)`. Returns
## `{point, snapped, guides, suspend}` - `guides` is empty while suspended (Shift).
static func build(drag: Dictionary, reference: Dictionary, options: Dictionary = {}) -> Dictionary:
	var point: Vector2 = Vector2.ZERO
	var start: Variant = drag.get("point", drag.get("position", drag.get("pointer", null)))
	if start is Vector2:
		point = start
	var suspend := bool(options.get("suspend", false))
	var out := {"point": point, "snapped": false, "guides": [] as Array, "suspend": suspend}
	if suspend:
		return out
	var bounds: Rect2 = reference.get("bounds", Rect2())
	var segments: Array = reference.get("segments", [])
	if segments.is_empty():
		return out

	var best_parallel := {"distance": SNAP_M, "segment": {}}
	var best_perpendicular := {"distance": SNAP_M, "segment": {}}
	for raw in segments:
		if not (raw is Dictionary):
			continue
		var segment: Dictionary = raw
		var a: Vector2 = segment.get("a", Vector2.ZERO)
		var b: Vector2 = segment.get("b", Vector2.ZERO)
		var span := a.distance_to(b)
		if span < MIN_SEGMENT_M:
			continue
		var direction := (b - a) / span
		var normal := direction.orthogonal()
		var offset := point - a
		var along := offset.dot(direction)
		var across := offset.dot(normal)
		if absf(across) <= float(best_parallel["distance"]) \
				and along >= -SPAN_SLACK_M and along <= span + SPAN_SLACK_M:
			best_parallel = {"distance": absf(across), "segment": segment, "across": across}
		var anchor := (a + b) * 0.5
		var from_anchor := point - anchor
		var along_mid := from_anchor.dot(direction)
		if absf(along_mid) <= float(best_perpendicular["distance"]) \
				and absf(from_anchor.dot(normal)) <= span * 0.5 + PERPENDICULAR_SLACK_M:
			best_perpendicular = {"distance": absf(along_mid), "segment": segment, "along": along_mid}

	var snapped := point
	var guides: Array = []
	var parallel_segment: Dictionary = best_parallel.get("segment", {})
	var perpendicular_segment: Dictionary = best_perpendicular.get("segment", {})
	var parallel_hit := not parallel_segment.is_empty() and float(best_parallel["distance"]) <= SNAP_M
	var perpendicular_hit := not perpendicular_segment.is_empty() \
		and float(best_perpendicular["distance"]) <= SNAP_M

	# Priority: onto a line (parallel), then equal spacing between two lines, then square to a
	# line's midpoint (perpendicular). A point directly over a midpoint is zero metres from
	# that normal, so perpendicular must lose to an equal-spacing constraint.
	var equal: Dictionary = {} if parallel_hit else _equal_spacing(point, segments)
	if parallel_hit:
		var a: Vector2 = parallel_segment["a"]
		var b: Vector2 = parallel_segment["b"]
		var direction := (b - a).normalized()
		snapped -= direction.orthogonal() * float(best_parallel["across"])
		guides.append(_guide(
			KIND_PARALLEL, snapped, direction, bounds,
			StringName(str(parallel_segment.get("target_key", &""))),
			float(best_parallel["distance"])
		))
	elif not equal.is_empty():
		snapped = equal["point"]
		guides.append(_guide(
			KIND_EQUAL_SPACING, snapped, equal["direction"], bounds,
			StringName(str(equal.get("target_key", &""))),
			float(equal.get("distance", 0.0))
		))
	elif perpendicular_hit:
		var a: Vector2 = perpendicular_segment["a"]
		var b: Vector2 = perpendicular_segment["b"]
		var direction := (b - a).normalized()
		snapped -= direction * float(best_perpendicular["along"])
		guides.append(_guide(
			KIND_PERPENDICULAR, snapped, direction.orthogonal(), bounds,
			StringName(str(perpendicular_segment.get("target_key", &""))),
			float(best_perpendicular["distance"])
		))

	out["point"] = snapped
	out["snapped"] = not guides.is_empty()
	out["guides"] = guides
	return out


## Between two parallel reference lines, the point takes their midline when the midline is
## within `SNAP_M` and the two gaps differ by less than `SNAP_M` (equal spacing). `{}` when
## no such pair brackets the point.
static func _equal_spacing(point: Vector2, segments: Array) -> Dictionary:
	var best: Dictionary = {}
	for index in segments.size():
		var first := segments[index] as Dictionary
		var a: Vector2 = first.get("a", Vector2.ZERO)
		var b: Vector2 = first.get("b", Vector2.ZERO)
		var span_a := a.distance_to(b)
		if span_a < MIN_SEGMENT_M:
			continue
		var direction := (b - a) / span_a
		var normal := direction.orthogonal()
		for other_index in range(index + 1, segments.size()):
			var second := segments[other_index] as Dictionary
			var c: Vector2 = second.get("a", Vector2.ZERO)
			var d: Vector2 = second.get("b", Vector2.ZERO)
			var span_b := c.distance_to(d)
			if span_b < MIN_SEGMENT_M:
				continue
			var other_direction := (d - c) / span_b
			if absf(direction.dot(other_direction)) < 1.0 - DIRECTION_EPS:
				continue
			var gap_a := (point - a).dot(normal)
			var gap_b := (point - c).dot(normal)
			if gap_a * gap_b > 0.0:
				continue
			var distance_a := absf(gap_a)
			var distance_b := absf(gap_b)
			if distance_a > SNAP_M * 2.0 or distance_b > SNAP_M * 2.0:
				continue
			if absf(distance_a - distance_b) > SNAP_M:
				continue
			var midline := (gap_a + gap_b) * 0.5
			if absf(midline) > SNAP_M:
				continue
			var candidate := point - normal * midline
			var score := absf(distance_a - distance_b) + midline * 0.0
			if best.is_empty() or score < float(best.get("score", INF)):
				best = {
					"point": candidate,
					"direction": normal,
					"target_key": StringName(str(first.get("target_key", &""))),
					"distance": maxf(distance_a, distance_b),
					"score": score,
				}
	return best


## The guide line through `point` along `direction`, clipped to the plan bounds. The returned
## dictionary is the contract `GuideMesh` and the tests read.
static func _guide(
	kind: StringName, point: Vector2, direction: Vector2, bounds: Rect2, target_key: StringName,
	distance: float
) -> Dictionary:
	var clip := bounds.grow(GUIDE_MARGIN_M) if bounds.has_area() else Rect2()
	var span := 200.0
	var a := point - direction.normalized() * span
	var b := point + direction.normalized() * span
	if clip.has_area():
		var clipped := clip_line(a, b, clip)
		if not clipped.is_empty():
			a = clipped[0]
			b = clipped[1]
	return {
		"kind": kind, "a": a, "b": b, "target_key": target_key,
		"distance_m": distance, "through": point, "direction": direction.normalized(),
	}


## Liang-Barsky clip of the infinite line `a..b` to `rect`. Returns `[a, b]` or `[]`.
static func clip_line(a: Vector2, b: Vector2, rect: Rect2) -> Array:
	if a.distance_squared_to(b) < 0.000001:
		return []
	var direction := b - a
	var low := -INF
	var high := INF
	for axis in 2:
		var origin := a.x if axis == 0 else a.y
		var delta := direction.x if axis == 0 else direction.y
		var minimum := rect.position.x if axis == 0 else rect.position.y
		var maximum := rect.end.x if axis == 0 else rect.end.y
		if absf(delta) < 0.0000001:
			if origin < minimum or origin > maximum:
				return []
			continue
		var t1 := (minimum - origin) / delta
		var t2 := (maximum - origin) / delta
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		low = maxf(low, t1)
		high = minf(high, t2)
		if low > high:
			return []
	if low > high or low == INF or high == -INF:
		return []
	return [a + direction * low, a + direction * high]


## Dimension text for the current hover, in plan space: `[{text, point}]`.
## Lot widths come from the module's own `width_label` rows, a gap from its polygon, a street
## from its length and bearing, an area edge from its length and arc radius.
static func dimension_items(result: Dictionary, hover: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var kind := StringName(str(hover.get("kind", &"")))
	var guides: Array = hover.get("guides", []) if hover.get("guides", []) is Array else []
	for raw in guides:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(str(row.get("kind", &""))) != &"width_label":
			continue
		var at: Variant = row.get("position", null)
		if at is Vector2:
			out.append({"text": str(row.get("text", "")), "point": at})
	if kind == &"lot_line":
		return out
	if kind == &"gap":
		var polygon := _polyline(hover.get("polygon", PackedVector2Array()))
		if polygon.size() >= 3:
			var bounds := _bounds(polygon)
			var width := minf(bounds.size.x, bounds.size.y)
			out.append({"text": "%.1f m gap" % width, "point": _centroid(polygon)})
		return out
	var key := StringName(str(hover.get("key", &"")))
	var graph := _dict(result.get("street_graph", {}))
	if kind == &"node":
		for raw in _rows(graph.get("edges", [])):
			var edge: Dictionary = raw
			if StringName(str(edge.get("a", &""))) != key and StringName(str(edge.get("b", &""))) != key:
				continue
			var row := _street_label(edge)
			if not row.is_empty():
				out.append(row)
		return out
	if kind == &"edge" or kind == &"handle" or kind == &"arc_handle":
		var edge := _edge_by_key(graph, key)
		if not edge.is_empty():
			out.append(_street_label(edge))
			return out
		var index := _edge_index(key)
		if index >= 0 and not bool(hover.get("length_shown", false)):
			var rows := _rows(result.get("edge_rows", []))
			if index < rows.size():
				out.append(_boundary_label(rows[index]))
		return out
	if kind == &"brush" or kind == &"freeform":
		var ghost: Variant = hover.get("ghost", null)
		if ghost is Dictionary:
			var placed: Dictionary = (ghost as Dictionary).get("placed", {})
			var width := float((ghost as Dictionary).get("width", 0.0))
			var polygon := _polyline(placed.get("polygon", PackedVector2Array()))
			if width > 0.0 and polygon.size() >= 3:
				out.append({"text": "%.1f m" % width, "point": _centroid(polygon)})
	return out


## The cursor a handle asks for: grab, insert, curve, refuse. `&""` when nothing is hovered.
static func cursor_for(hover: Dictionary) -> StringName:
	if hover.is_empty():
		return &""
	if bool(hover.get("refused", false)):
		return CURSOR_REFUSE
	var kind := StringName(str(hover.get("kind", &"")))
	var handle := StringName(str(hover.get("handle", &"")))
	if kind == &"" and handle == &"":
		return &""
	match handle:
		&"drag_arc", &"mid", &"curve":
			return CURSOR_CURVE
		&"insert_vertex", &"ghost":
			return CURSOR_INSERT
		&"divider", &"node", &"drag_vertex", &"lot", &"body", &"drag":
			return CURSOR_GRAB
	if kind == &"edge":
		return CURSOR_GRAB
	if hover.has("reason") and str(hover.get("reason", "")) != "":
		return CURSOR_REFUSE
	if str(hover.get("cursor_hint", "")).to_lower().contains("cannot") \
			or str(hover.get("cursor_hint", "")).to_lower().contains("stops"):
		return CURSOR_REFUSE
	return CURSOR_GRAB


# --- helpers -------------------------------------------------------------------------------

static func _street_label(edge: Dictionary) -> Dictionary:
	var points := _polyline(edge.get("points", PackedVector2Array()))
	if points.size() < 2:
		return {}
	var first := points[0]
	var last := points[points.size() - 1]
	var length := 0.0
	for index in points.size() - 1:
		length += points[index].distance_to(points[index + 1])
	if length < 0.1:
		return {}
	var direction := last - first
	var degrees := rad_to_deg(atan2(-direction.y, direction.x))
	if degrees < 0.0:
		degrees += 180.0
	if degrees < 0.5:
		degrees = 0.0
	return {
		"text": "%.1f m · %.0f°" % [length, degrees],
		"point": (first + last) * 0.5,
	}


static func _boundary_label(row: Dictionary) -> Dictionary:
	var start: Variant = row.get("start", null)
	var end: Variant = row.get("end", null)
	if not (start is Vector2) or not (end is Vector2):
		return {}
	var a: Vector2 = start
	var b: Vector2 = end
	var length := a.distance_to(b)
	var bulge := absf(float(row.get("bulge_h", 0.0)))
	if bulge <= 0.25 or length < 0.1:
		return {"text": "%.1f m" % length, "point": (a + b) * 0.5}
	var radius := (length * length * 0.25 + bulge * bulge) / (2.0 * bulge)
	return {"text": "%.1f m · R %.0f m" % [length, radius], "point": (a + b) * 0.5}


static func _edge_by_key(graph: Dictionary, key: StringName) -> Dictionary:
	for raw in _rows(graph.get("edges", [])):
		if StringName(str(raw.get("key", &""))) == key:
			return raw
	return {}


static func _edge_index(key: StringName) -> int:
	var text := str(key)
	if not text.begins_with("edge_"):
		return -1
	var tail := text.substr(5)
	if not tail.is_valid_int():
		return -1
	return int(tail)


static func _centroid(polygon: PackedVector2Array) -> Vector2:
	if polygon.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


static func _bounds(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var rect := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		rect = rect.expand(point)
	return rect


static func _rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				out.append(raw as Dictionary)
	return out


static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _polyline(value: Variant) -> PackedVector2Array:
	if value is PackedVector2Array:
		return value as PackedVector2Array
	var out := PackedVector2Array()
	if value is Array:
		for raw in value as Array:
			if raw is Vector2:
				out.append(raw as Vector2)
	return out
