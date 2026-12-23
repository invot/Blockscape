class_name PathShape
extends RefCounted
## The line of a pedestrian path (BM5.1): from the points a player set to the sampled curve
## the graph stores, and back. Pure plan geometry in metres.
##
## A segment stores the sampled line as its control points, with the full width at each. Its
## `handles` say which of them the player set. Cutting a path at a crossing slices the
## samples, so the crossing never changes its course.

const STEP_M := 0.5
## Below this bend a stretch is straight and needs no points in between.
const STRAIGHT_M := 0.004
const MIN_HANDLE_GAP_M := 0.3
## A freehand stroke keeps the points that lie further than this from the simpler line.
const STROKE_TOLERANCE_M := 0.3
const STROKE_GAP_M := 1.2


## {"points": PackedVector2Array, "widths": PackedFloat32Array, "handles": PackedInt32Array}.
## `curved`: a smooth line through every handle; otherwise straight from one to the next.
static func build(grips: PackedVector2Array, grip_widths: PackedFloat32Array, curved: bool) -> Dictionary:
	var points := PackedVector2Array()
	var widths := PackedFloat32Array()
	var handles := PackedInt32Array()
	var count := grips.size()
	for i in count:
		handles.append(points.size())
		points.append(grips[i])
		widths.append(grip_widths[i])
		if i == count - 1:
			break
		var a := grips[i]
		var b := grips[i + 1]
		var before := grips[i - 1] if i > 0 else a * 2.0 - b
		var after := grips[i + 2] if i + 2 < count else b * 2.0 - a
		var steps := maxi(2, ceili(a.distance_to(b) / STEP_M))
		var inner := PackedVector2Array()
		var bend := 0.0
		if curved:
			for k in range(1, steps):
				var p := _through(before, a, b, after, float(k) / steps)
				inner.append(p)
				bend = maxf(bend, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
		var tapers := absf(grip_widths[i] - grip_widths[i + 1]) > 0.001
		if bend <= STRAIGHT_M:
			if not tapers:
				continue
			inner.clear()
			for k in range(1, steps):
				inner.append(a.lerp(b, float(k) / steps))
		for k in inner.size():
			points.append(inner[k])
			widths.append(lerpf(grip_widths[i], grip_widths[i + 1], smoothstep(0.0, 1.0, float(k + 1) / steps)))
	return {"points": points, "widths": widths, "handles": handles}


## Centripetal Catmull-Rom between b and c: passes through every point without loops or
## cusps, however sharp the turn or uneven the spacing.
static func _through(a: Vector2, b: Vector2, c: Vector2, d: Vector2, t: float) -> Vector2:
	var t1 := maxf(sqrt(a.distance_to(b)), 0.001)
	var t2 := t1 + maxf(sqrt(b.distance_to(c)), 0.001)
	var t3 := t2 + maxf(sqrt(c.distance_to(d)), 0.001)
	var at := lerpf(t1, t2, t)
	var p := a.lerp(b, at / t1)
	var q := b.lerp(c, (at - t1) / (t2 - t1))
	var r := c.lerp(d, (at - t2) / (t3 - t2))
	return p.lerp(q, at / t2).lerp(q.lerp(r, (at - t1) / (t3 - t1)), (at - t1) / (t2 - t1))


## The few points that carry a freehand stroke.
static func handles_of_stroke(stroke: PackedVector2Array) -> PackedVector2Array:
	if stroke.size() < 3:
		return stroke.duplicate()
	# The hand shakes: average each point with its neighbours first, ends excepted.
	var calm := stroke.duplicate()
	for i in range(1, stroke.size() - 1):
		calm[i] = (stroke[i - 1] + stroke[i] * 2.0 + stroke[i + 1]) * 0.25
	var out := PackedVector2Array()
	for index in _simplified(calm, STROKE_TOLERANCE_M):
		if out.is_empty() or out[-1].distance_to(calm[index]) >= STROKE_GAP_M:
			out.append(calm[index])
	var last := stroke[-1]
	if out.size() > 1 and out[-1].distance_to(last) < STROKE_GAP_M:
		out[-1] = last
	elif out[-1] != last:
		out.append(last)
	return out


## Douglas-Peucker: indices of the points that matter, first and last included.
static func _simplified(line: PackedVector2Array, tolerance: float) -> PackedInt32Array:
	var keep := {0: true, line.size() - 1: true}
	var open: Array[Vector2i] = [Vector2i(0, line.size() - 1)]
	while not open.is_empty():
		var span: Vector2i = open.pop_back()
		var far := -1
		var most := tolerance
		for i in range(span.x + 1, span.y):
			var off := line[i].distance_to(Geometry2D.get_closest_point_to_segment(line[i], line[span.x], line[span.y]))
			if off > most:
				most = off
				far = i
		if far >= 0:
			keep[far] = true
			open.append(Vector2i(span.x, far))
			open.append(Vector2i(far, span.y))
	var out := PackedInt32Array(keep.keys())
	out.sort()
	return out


static func flat(points: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in points:
		out.append(Vector2(point.x, point.z))
	return out


static func lengths(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array([0.0])
	for i in range(1, points.size()):
		out.append(out[i - 1] + points[i].distance_to(points[i - 1]))
	return out


## Full width at every control point of a segment.
static func widths_of(segment: RoadSegment) -> PackedFloat32Array:
	if segment.widths.size() == segment.control_points.size():
		return segment.widths
	var out := PackedFloat32Array()
	out.resize(segment.control_points.size())
	out.fill(segment.get_total_width())
	return out


## The points a player can grab. An old path has none stored: its corners do.
static func handles_of(segment: RoadSegment) -> PackedInt32Array:
	var last := segment.control_points.size() - 1
	if segment.handles.size() >= 2 and segment.handles[-1] == last:
		return segment.handles
	if last < 1:
		return PackedInt32Array()
	return _simplified(flat(segment.control_points), 0.05)


## The stretch from `from_m` to `to_m` along a line, everything that belongs to it included.
## Both cut ends become handles.
static func slice(points: PackedVector2Array, widths: PackedFloat32Array, handles: PackedInt32Array,
	from_m: float, to_m: float) -> Dictionary:
	var at := lengths(points)
	var out_points := PackedVector2Array([point_at(points, at, from_m)])
	var out_widths := PackedFloat32Array([value_at(widths, at, from_m)])
	var out_handles := PackedInt32Array([0])
	for i in points.size():
		if at[i] > from_m + 0.001 and at[i] < to_m - 0.001:
			if handles.has(i) and at[i] > from_m + MIN_HANDLE_GAP_M and at[i] < to_m - MIN_HANDLE_GAP_M:
				out_handles.append(out_points.size())
			out_points.append(points[i])
			out_widths.append(widths[i])
	out_handles.append(out_points.size())
	out_points.append(point_at(points, at, to_m))
	out_widths.append(value_at(widths, at, to_m))
	return {"points": out_points, "widths": out_widths, "handles": out_handles}


static func place_on(at: PackedFloat32Array, distance: float) -> Vector2:
	for i in range(1, at.size()):
		if at[i] >= distance:
			var span := at[i] - at[i - 1]
			return Vector2(i - 1, clampf((distance - at[i - 1]) / span, 0.0, 1.0) if span > 0.000001 else 1.0)
	return Vector2(maxi(0, at.size() - 2), 1.0)


static func point_at(points: PackedVector2Array, at: PackedFloat32Array, distance: float) -> Vector2:
	if points.size() < 2:
		return points[0] if points.size() == 1 else Vector2.ZERO
	var place := place_on(at, distance)
	return points[int(place.x)].lerp(points[int(place.x) + 1], place.y)


static func value_at(values: PackedFloat32Array, at: PackedFloat32Array, distance: float) -> float:
	if values.size() < 2:
		return values[0] if values.size() == 1 else 0.0
	var place := place_on(at, distance)
	return lerpf(values[int(place.x)], values[int(place.x) + 1], place.y)


## Nearest place on a line: {"d", "point", "distance", "index"}.
static func nearest(points: PackedVector2Array, spot: Vector2) -> Dictionary:
	var best := {"d": 0.0, "point": points[0], "distance": spot.distance_to(points[0]), "index": 0}
	var travelled := 0.0
	for i in range(1, points.size()):
		var close := Geometry2D.get_closest_point_to_segment(spot, points[i - 1], points[i])
		var away := spot.distance_to(close)
		if away < float(best["distance"]):
			best = {"d": travelled + points[i - 1].distance_to(close), "point": close, "distance": away, "index": i - 1}
		travelled += points[i - 1].distance_to(points[i])
	return best


## The line with points at most `step` apart, and the widths there.
static func resample(points: PackedVector2Array, widths: PackedFloat32Array, step := STEP_M) -> Dictionary:
	var out_points := PackedVector2Array([points[0]])
	var out_widths := PackedFloat32Array([widths[0]])
	for i in range(1, points.size()):
		var pieces := maxi(1, ceili(points[i - 1].distance_to(points[i]) / step - 0.001))
		for k in range(1, pieces + 1):
			out_points.append(points[i - 1].lerp(points[i], float(k) / pieces))
			out_widths.append(lerpf(widths[i - 1], widths[i], float(k) / pieces))
	return {"points": out_points, "widths": out_widths}


static func area(points: PackedVector2Array, widths: PackedFloat32Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i].distance_to(points[i - 1]) * (widths[i] + widths[i - 1]) * 0.5
	return total


# --- the segment's own fields -------------------------------------------------


## Hand a split segment's path data to its two halves (RoadNetwork.split_segment).
static func share(whole: RoadSegment, distance: float, first: RoadSegment, second: RoadSegment) -> void:
	if first == null or second == null:
		return
	for half: RoadSegment in [first, second]:
		half.path_id = whole.path_id
		half.lot_id = whole.lot_id
	if whole.profile == null or not whole.profile.is_surfaced():
		return
	var points := flat(whole.control_points)
	var end := lengths(points)[-1]
	put(first, slice(points, widths_of(whole), handles_of(whole), 0.0, distance))
	put(second, slice(points, widths_of(whole), handles_of(whole), distance, end))


## Lay a line from build() or slice() into a segment, between the nodes it already has.
static func put(segment: RoadSegment, line: Dictionary) -> void:
	var points: PackedVector2Array = line["points"]
	var world := PackedVector3Array()
	for point in points:
		world.append(Vector3(point.x, TerrainService.get_height_at(point.x, point.y), point.y))
	if segment.control_points.size() >= 2:
		world[0] = segment.control_points[0]
		world[-1] = segment.control_points[-1]
	segment.control_points = world
	segment.handles = line["handles"]
	var widths: PackedFloat32Array = line["widths"]
	var even := true
	for width in widths:
		even = even and absf(width - segment.get_total_width()) < 0.0005
	segment.widths = PackedFloat32Array() if even else widths
	segment.invalidate()


## Only what differs from an old path is saved.
static func write(segment: RoadSegment, row: Dictionary) -> void:
	if not segment.path_id.is_empty() and segment.path_id != segment.id:
		row["path"] = String(segment.path_id)
	if not segment.lot_id.is_empty():
		row["lot"] = String(segment.lot_id)
	if not segment.widths.is_empty():
		row["widths"] = segment.widths.duplicate()
	if not segment.handles.is_empty():
		row["handles"] = segment.handles.duplicate()


static func read(segment: RoadSegment, row: Dictionary) -> void:
	segment.path_id = StringName(str(row.get("path", "")))
	if segment.path_id.is_empty() and segment.profile != null and segment.profile.is_path():
		segment.path_id = segment.id
	segment.lot_id = StringName(str(row.get("lot", "")))
	var widths: Variant = row.get("widths")
	if widths is PackedFloat32Array and (widths as PackedFloat32Array).size() == segment.control_points.size():
		segment.widths = (widths as PackedFloat32Array).duplicate()
	var handles: Variant = row.get("handles")
	if handles is PackedInt32Array and (handles as PackedInt32Array).size() >= 2 \
			and (handles as PackedInt32Array)[-1] == segment.control_points.size() - 1:
		segment.handles = (handles as PackedInt32Array).duplicate()
