class_name RoadCurve
extends RefCounted
## Authored road curves: knot evaluation (tangent-continuous cubic Hermite),
## adaptive subdivision, validation and editable anchors. One canonical sampler
## feeds preview, commit, split and persistence.

const VERSION := 1
## Largest allowed plan deviation between the authored spline and derived control points.
const TOLERANCE_M := 0.05
## Curved spans are also split at least this often so trims, crossings and curbs stay close.
const MAX_CHORD_M := 4.0
const MIN_KNOT_GAP_M := 0.5
const MIN_LENGTH_M := 2.0
const MAX_DEPTH := 10
const LEGACY_ANCHOR_TOLERANCE_M := 0.35
const SPLIT_KNOT_STEP_M := 8.0


static func length_of(points: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i].distance_to(points[i - 1])
	return total


static func _override(tangents: PackedVector3Array, index: int) -> Vector3:
	if index < 0 or index >= tangents.size():
		return Vector3.ZERO
	var value := tangents[index]
	value.y = 0.0
	return value


static func _corner(corners: PackedInt32Array, index: int) -> bool:
	return corners.has(index)


## Derivative vectors (per unit span parameter) for the span from knot `i` to `i + 1`.
static func _span_derivatives(
	knots: PackedVector3Array, corners: PackedInt32Array, tangents: PackedVector3Array, i: int
) -> Array[Vector3]:
	var count := knots.size()
	var p0 := knots[i]
	var p1 := knots[i + 1]
	var span := p1 - p0
	var span_len := span.length()
	if span_len <= 0.000001:
		return [Vector3.ZERO, Vector3.ZERO]
	var chord_dir := span / span_len
	var d0_dir := chord_dir
	var d1_dir := chord_dir
	if i > 0 and not _corner(corners, i):
		var prev := knots[i - 1]
		var candidate := p1 - prev
		var flat_prev := Vector2(candidate.x, candidate.z)
		if flat_prev.length_squared() > 0.000001:
			flat_prev = flat_prev.normalized()
			d0_dir = Vector3(flat_prev.x, chord_dir.y, flat_prev.y).normalized()
	if i + 2 < count and not _corner(corners, i + 1):
		var next := knots[i + 2]
		var candidate_next := next - p0
		var flat_next := Vector2(candidate_next.x, candidate_next.z)
		if flat_next.length_squared() > 0.000001:
			flat_next = flat_next.normalized()
			d1_dir = Vector3(flat_next.x, chord_dir.y, flat_next.y).normalized()
	var start_override := _override(tangents, i)
	if start_override.length_squared() > 0.000001:
		var flat_start := Vector2(start_override.x, start_override.z).normalized()
		d0_dir = Vector3(flat_start.x, chord_dir.y, flat_start.y).normalized()
	var end_override := _override(tangents, i + 1)
	if end_override.length_squared() > 0.000001:
		var flat_end := Vector2(end_override.x, end_override.z).normalized()
		d1_dir = Vector3(flat_end.x, chord_dir.y, flat_end.y).normalized()
	return [d0_dir * span_len, d1_dir * span_len]


static func _is_curved(p0: Vector3, p1: Vector3, d0: Vector3, d1: Vector3) -> bool:
	var chord := (p1 - p0)
	var span_len := chord.length()
	if span_len <= 0.000001:
		return false
	var chord_dir := chord / span_len
	if d0.distance_to(chord_dir * span_len) > 0.001:
		return true
	if d1.distance_to(chord_dir * span_len) > 0.001:
		return true
	return false


static func _hermite(p0: Vector3, p1: Vector3, d0: Vector3, d1: Vector3, s: float) -> Vector3:
	var s2 := s * s
	var s3 := s2 * s
	var h00 := 2.0 * s3 - 3.0 * s2 + 1.0
	var h10 := s3 - 2.0 * s2 + s
	var h01 := -2.0 * s3 + 3.0 * s2
	var h11 := s3 - s2
	return p0 * h00 + d0 * h10 + p1 * h01 + d1 * h11


static func _emit(
	out: PackedVector3Array, p0: Vector3, p1: Vector3, d0: Vector3, d1: Vector3,
	s0: float, s1: float, a: Vector3, b: Vector3, depth: int, tolerance: float, curved: bool
) -> void:
	var sm := (s0 + s1) * 0.5
	var pm := _hermite(p0, p1, d0, d1, sm)
	var dev := pm.distance_to(a.lerp(b, 0.5))
	var chord_len := a.distance_to(b)
	if depth >= MAX_DEPTH or (dev <= tolerance and (not curved or chord_len <= MAX_CHORD_M)):
		out.append(b)
		return
	_emit(out, p0, p1, d0, d1, s0, sm, a, pm, depth + 1, tolerance, curved)
	_emit(out, p0, p1, d0, d1, sm, s1, pm, b, depth + 1, tolerance, curved)


## Evaluate an authored curve through `knots`. Smooth interior knots share one tangent;
## indices in `corners` break the tangent (controlled corner). Non-zero `tangents[i]`
## overrides the plan direction at knot `i`. Returns the derived control polyline.
static func sample(
	knots: PackedVector3Array,
	corners := PackedInt32Array(),
	tangents := PackedVector3Array(),
	tolerance := TOLERANCE_M
) -> PackedVector3Array:
	var out := PackedVector3Array()
	if knots.size() < 2:
		return out
	out.append(knots[0])
	for i in range(knots.size() - 1):
		var p0 := knots[i]
		var p1 := knots[i + 1]
		if p1.distance_to(p0) <= 0.0001:
			continue
		var derivatives := _span_derivatives(knots, corners, tangents, i)
		var d0: Vector3 = derivatives[0]
		var d1: Vector3 = derivatives[1]
		var curved := _is_curved(p0, p1, d0, d1)
		_emit(out, p0, p1, d0, d1, 0.0, 1.0, p0, p1, 0, maxf(tolerance, 0.0001), curved)
	if out.size() < 2:
		out.append(knots[knots.size() - 1])
	out[0] = knots[0]
	out[out.size() - 1] = knots[knots.size() - 1]
	return out


## Build a simple through-point curve plan for the three given world points.
static func through_point(
	start: Vector3, through: Vector3, end: Vector3,
	start_tangent := Vector3.ZERO, end_tangent := Vector3.ZERO, corner := false
) -> Dictionary:
	if Vector2(through.x - start.x, through.z - start.z).length() < MIN_KNOT_GAP_M:
		return {"ok": false, "reason": "Move the bend farther from the start."}
	if Vector2(end.x - through.x, end.z - through.z).length() < MIN_KNOT_GAP_M:
		return {"ok": false, "reason": "Move the end farther from the bend."}
	if Vector2(end.x - start.x, end.z - start.z).length() < MIN_LENGTH_M:
		return {"ok": false, "reason": "Road too short (2 m minimum)."}
	var knots := PackedVector3Array([start, through, end])
	var corners := PackedInt32Array([1]) if corner else PackedInt32Array()
	var tangents := PackedVector3Array([start_tangent, Vector3.ZERO, end_tangent])
	var points := sample(knots, corners, tangents)
	return {
		"ok": true, "reason": "", "knots": knots, "corners": corners, "tangents": tangents,
		"points": points, "length_m": length_of(points),
	}


## Consecutive knots must be far enough apart to form editable spans.
static func validate_knots(knots: PackedVector3Array) -> String:
	for i in range(1, knots.size()):
		var gap := Vector2(knots[i].x - knots[i - 1].x, knots[i].z - knots[i - 1].z).length()
		if gap < MIN_KNOT_GAP_M:
			return "Move the bend farther from the ends."
	return ""


## Why a sampled plan is not allowed, in a player sentence; empty when valid.
static func validate(points: PackedVector3Array, half_width: float = 0.0) -> String:
	if points.size() < 2:
		return "Road too short (2 m minimum)."
	for point in points:
		if not point.is_finite():
			return "This road can't be placed here. Pick another start or end point."
	var flat := PackedVector2Array()
	for i in points.size():
		flat.append(Vector2(points[i].x, points[i].z))
	for i in range(1, flat.size()):
		if flat[i].distance_to(flat[i - 1]) <= 0.0001:
			return "This road has a zero-length span."
	var total := 0.0
	var directions := PackedVector2Array()
	for i in range(1, flat.size()):
		var span: Vector2 = flat[i] - flat[i - 1]
		total += span.length()
		directions.append(span.normalized())
	for i in range(1, directions.size()):
		if directions[i].dot(directions[i - 1]) <= -0.9:
			return "This bend folds back on itself."
	if total < MIN_LENGTH_M:
		return "Road too short (2 m minimum)."
	for i in range(flat.size() - 1):
		for j in range(i + 2, flat.size() - 1):
			var hit: Variant = Geometry2D.segment_intersects_segment(flat[i], flat[i + 1], flat[j], flat[j + 1])
			if hit != null:
				return "This bend crosses itself."
	if half_width > 0.0:
		var normals := PackedVector2Array()
		for i in flat.size():
			var tangent := Vector2.ZERO
			if i > 0:
				tangent += directions[i - 1]
			if i < directions.size():
				tangent += directions[i]
			if tangent.length_squared() <= 0.000001:
				tangent = directions[mini(i, directions.size() - 1)]
			tangent = tangent.normalized()
			normals.append(Vector2(-tangent.y, tangent.x))
		for side: float in [-1.0, 1.0]:
			for i in range(flat.size() - 1):
				var direction: Vector2 = directions[i]
				var q0: Vector2 = flat[i] + normals[i] * half_width * side
				var q1: Vector2 = flat[i + 1] + normals[i + 1] * half_width * side
				if (q1 - q0).dot(direction) <= 0.0001:
					return "This bend is too tight for the road width."
	return ""


## Anchor rows for a segment. Authored curves use their knots (end, corner or through).
## Legacy sampled curves get simplified interior anchors from the existing polyline;
## path grips (`handles`) are kept. Rows: {index, point_index, position, kind, editable, authored}.
static func anchors(segment: RoadSegment) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if segment == null:
		return out
	if segment.is_authored_curve():
		var count := segment.curve_knots.size()
		for i in count:
			var kind: StringName = &"end"
			if i > 0 and i < count - 1:
				kind = &"corner" if segment.curve_corners.has(i) else &"through"
			out.append({
				"index": i, "point_index": -1, "position": segment.curve_knots[i],
				"kind": kind, "editable": i > 0 and i < count - 1, "authored": true,
			})
		return out
	var points := segment.control_points
	if points.size() < 2:
		return out
	var indices := PackedInt32Array()
	indices.append(0)
	if not segment.handles.is_empty():
		var seen := {0: true, points.size() - 1: true}
		indices.append(points.size() - 1)
		for raw in segment.handles:
			var index := int(raw)
			if index > 0 and index < points.size() - 1 and not seen.has(index):
				indices.append(index)
				seen[index] = true
		var sorted := Array(indices)
		sorted.sort()
		indices = PackedInt32Array(sorted)
	else:
		var simplified := simplify_indices(points, LEGACY_ANCHOR_TOLERANCE_M)
		indices = simplified if simplified.size() >= 2 else PackedInt32Array([0, points.size() - 1])
	for ordinal in indices.size():
		var point_index := int(indices[ordinal])
		var kind: StringName = &"end" if point_index == 0 or point_index == points.size() - 1 else &"bend"
		out.append({
			"index": ordinal, "point_index": point_index, "position": points[point_index],
			"kind": kind, "editable": point_index > 0 and point_index < points.size() - 1,
			"authored": false,
		})
	return out


## Douglas-Peucker keep-indices for a legacy sampled polyline.
static func simplify_indices(points: PackedVector3Array, tolerance: float) -> PackedInt32Array:
	var keep := PackedInt32Array()
	if points.size() < 2:
		return keep
	keep.append(0)
	keep.append(points.size() - 1)
	if points.size() > 2:
		var stack: Array[Vector2i] = [Vector2i(0, points.size() - 1)]
		while not stack.is_empty():
			var span: Vector2i = stack.pop_back()
			var a := points[span.x]
			var b := points[span.y]
			var best := -1
			var best_distance := -1.0
			for i in range(span.x + 1, span.y):
				var distance := _distance_to_segment_3d(points[i], a, b)
				if distance > best_distance:
					best_distance = distance
					best = i
			if best >= 0 and best_distance > tolerance:
				keep.append(best)
				stack.append(Vector2i(span.x, best))
				stack.append(Vector2i(best, span.y))
	var sorted := Array(keep)
	sorted.sort()
	return PackedInt32Array(sorted)


static func _distance_to_segment_3d(point: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var length_sq := ab.length_squared()
	if length_sq <= 0.0000001:
		return Vector2(point.x - a.x, point.z - a.z).length()
	var ap := Vector2(point.x - a.x, point.z - a.z)
	var t := clampf(ap.dot(ab) / length_sq, 0.0, 1.0)
	var closest := Vector2(a.x, a.z) + ab * t
	return Vector2(point.x, point.z).distance_to(closest)


## Move one editable anchor of `segment` without publishing it. Returns
## {ok, reason, points, authored, curve_version, curve_knots, curve_corners, curve_tangents}.
## For legacy curves only the span between the neighbouring anchors changes; every
## control point outside that span stays byte-identical.
static func move_anchor(segment: RoadSegment, anchor_index: int, position: Vector3, tolerance := TOLERANCE_M) -> Dictionary:
	if segment == null:
		return {"ok": false, "reason": "No road to reshape."}
	var rows := anchors(segment)
	if anchor_index < 0 or anchor_index >= rows.size():
		return {"ok": false, "reason": "This grip is no longer on the road."}
	var row: Dictionary = rows[anchor_index]
	if not bool(row.get("editable", false)):
		return {"ok": false, "reason": "Ends are moved with the Move end tool."}
	if not position.is_finite():
		return {"ok": false, "reason": "That point is not on the map."}
	var half := segment.get_total_width() * 0.5
	if segment.is_authored_curve():
		var knots := segment.curve_knots.duplicate()
		knots[int(row["index"])] = position
		var points := sample(knots, segment.curve_corners, segment.curve_tangents, tolerance)
		var reason := validate(points, half)
		if not reason.is_empty():
			return {"ok": false, "reason": reason}
		for point in points:
			if not GridManager.is_in_bounds(Vector2(point.x, point.z)):
				return {"ok": false, "reason": "Outside the district."}
		return {
			"ok": true, "reason": "", "points": points, "authored": true,
			"curve_version": VERSION, "curve_knots": knots,
			"curve_corners": segment.curve_corners.duplicate(),
			"curve_tangents": segment.curve_tangents.duplicate(),
		}
	# Legacy sampled curve.
	var original := segment.control_points
	var pi := int(row["point_index"])
	if pi <= 0 or pi >= original.size() - 1:
		return {"ok": false, "reason": "Ends are moved with the Move end tool."}
	if not segment.widths.is_empty() or not segment.handles.is_empty() or not segment.path_id.is_empty():
		# Paths with per-point widths or handles keep their point count: move just the grip.
		var moved := original.duplicate()
		moved[pi] = position
		var reason := validate(moved, half)
		if not reason.is_empty():
			return {"ok": false, "reason": reason}
		return {
			"ok": true, "reason": "", "points": moved, "authored": false,
			"curve_version": 0, "curve_knots": PackedVector3Array(),
			"curve_corners": PackedInt32Array(), "curve_tangents": PackedVector3Array(),
		}
	var prev_index := 0
	for ordinal in range(anchor_index - 1, -1, -1):
		if bool(rows[ordinal].get("editable", false)) or int(rows[ordinal]["point_index"]) == 0:
			prev_index = int(rows[ordinal]["point_index"])
			break
	var next_index := original.size() - 1
	for ordinal in range(anchor_index + 1, rows.size()):
		if bool(rows[ordinal].get("editable", false)) or int(rows[ordinal]["point_index"]) == original.size() - 1:
			next_index = int(rows[ordinal]["point_index"])
			break
	if next_index <= prev_index + 1:
		var single := original.duplicate()
		single[pi] = position
		var single_reason := validate(single, half)
		if not single_reason.is_empty():
			return {"ok": false, "reason": single_reason}
		return {
			"ok": true, "reason": "", "points": single, "authored": false,
			"curve_version": 0, "curve_knots": PackedVector3Array(),
			"curve_corners": PackedInt32Array(), "curve_tangents": PackedVector3Array(),
		}
	var local_knots := PackedVector3Array([original[prev_index], position, original[next_index]])
	var local_points := sample(local_knots, PackedInt32Array(), PackedVector3Array(), tolerance)
	var out := PackedVector3Array()
	for i in range(0, prev_index + 1):
		out.append(original[i])
	for i in range(1, local_points.size() - 1):
		out.append(local_points[i])
	for i in range(next_index, original.size()):
		out.append(original[i])
	var reason := validate(out, half)
	if not reason.is_empty():
		return {"ok": false, "reason": reason}
	return {
		"ok": true, "reason": "", "points": out, "authored": false,
		"curve_version": 0, "curve_knots": PackedVector3Array(),
		"curve_corners": PackedInt32Array(), "curve_tangents": PackedVector3Array(),
	}


## Straighten a segment to the chord between its ends.
static func straighten(segment: RoadSegment) -> Dictionary:
	if segment == null or segment.control_points.size() < 2:
		return {"ok": false, "reason": "No road to straighten."}
	var first := segment.control_points[0]
	var last := segment.control_points[segment.control_points.size() - 1]
	var points := PackedVector3Array([first, last])
	return {
		"ok": true, "reason": "", "points": points, "authored": true,
		"curve_version": VERSION, "curve_knots": points,
		"curve_corners": PackedInt32Array(), "curve_tangents": PackedVector3Array(),
	}


## Knot subset of an authored curve between two arc distances along its derived
## polyline. Used when a split or crossing cuts an authored curve into pieces.
static func slice_knots(
	knots: PackedVector3Array, corners: PackedInt32Array, tangents: PackedVector3Array,
	points: PackedVector3Array, from_m: float, to_m: float, start_pos: Vector3, end_pos: Vector3
) -> Dictionary:
	if knots.size() < 2 or points.size() < 2:
		return {}
	var cumulative := PackedFloat32Array([0.0])
	for i in range(1, points.size()):
		cumulative.append(cumulative[i - 1] + points[i].distance_to(points[i - 1]))
	var total := cumulative[cumulative.size() - 1]
	if total <= 0.0001:
		return {}
	var from := clampf(from_m, 0.0, total)
	var to := clampf(to_m, 0.0, total)
	var knot_arcs: Array[float] = []
	var knot_corner_flags: Array[bool] = []
	var cursor := 0
	for i in knots.size():
		var best := cursor
		var best_d := INF
		for j in range(cursor, points.size()):
			var d := Vector2(points[j].x - knots[i].x, points[j].z - knots[i].z).length()
			if d < best_d:
				best_d = d
				best = j
			if d <= 0.02:
				break
		if best_d <= 0.25:
			knot_arcs.append(cumulative[best])
			knot_corner_flags.append(corners.has(i))
			cursor = best
		else:
			knot_arcs.append(-1.0)
			knot_corner_flags.append(false)
	var entries: Array[Dictionary] = []
	for i in range(1, knots.size() - 1):
		var arc := knot_arcs[i]
		if arc > from + 0.05 and arc < to - 0.05:
			entries.append({"arc": arc, "corner": knot_corner_flags[i], "position": knots[i]})
	var step_arc := from + SPLIT_KNOT_STEP_M
	while step_arc < to - 1.0:
		var near_existing := false
		for row in entries:
			if absf(float(row["arc"]) - step_arc) < 2.5:
				near_existing = true
				break
		if not near_existing:
			entries.append({
				"arc": step_arc, "corner": false,
				"position": _point_on_polyline(points, cumulative, step_arc),
			})
		step_arc += SPLIT_KNOT_STEP_M
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["arc"]) < float(b["arc"]))
	var new_knots := PackedVector3Array([start_pos])
	var new_corners := PackedInt32Array()
	for row in entries:
		if bool(row.get("corner", false)):
			new_corners.append(new_knots.size())
		new_knots.append(row["position"])
	new_knots.append(end_pos)
	var new_tangents := PackedVector3Array()
	for i in new_knots.size():
		new_tangents.append(Vector3.ZERO)
	return {
		"authored": true, "curve_version": VERSION, "curve_knots": new_knots,
		"curve_corners": new_corners, "curve_tangents": new_tangents,
	}


static func _point_on_polyline(
	points: PackedVector3Array, cumulative: PackedFloat32Array, distance: float
) -> Vector3:
	var total := cumulative[cumulative.size() - 1]
	if distance <= 0.0:
		return points[0]
	if distance >= total:
		return points[points.size() - 1]
	for i in range(1, points.size()):
		if cumulative[i] >= distance:
			var span := cumulative[i] - cumulative[i - 1]
			if span <= 0.000001:
				return points[i]
			return points[i - 1].lerp(points[i], (distance - cumulative[i - 1]) / span)
	return points[points.size() - 1]


## Polygon winding/winding helper shared by tests and callers: signed area of a plan polyline.
static func signed_area(points: PackedVector3Array) -> float:
	var area := 0.0
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		area += a.x * b.z - b.x * a.z
	return area * 0.5
