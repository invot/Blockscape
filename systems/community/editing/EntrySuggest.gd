class_name EntrySuggest
extends RefCounted
## Access suggestions for the Community Planner's Access step (CP3.1, DESIGN.md §2.1, §5.3).
##
## Pure static maths over the boundary edges and the world snapshot's road rows, so the
## Access module and a test share one implementation and nothing here touches a node.
##
## A ghost is proposed where the perimeter comes within ROAD_RANGE_M (30 m) of an existing
## road, at the nearest perimeter point, one per SPACING_M (40 m) of perimeter. Path rows
## (a WorldSnapshot addition once a path source exists) give bike and walk ghosts at the
## tighter PATH_RANGE_M.
##
## Context keys:
##   road_edges: Array[Dictionary]  RoadService.query_edges_in_rect rows (a, b, segment_id)
##   paths:      Array[Dictionary]  same row shape, optional `class` (&"bike"|&"walk")
##
## A suggestion row is `{mode, edge_index, t, point, distance, external_kind, external_id}`,
## which the module turns into an `EntryNode` row. `external_kind` is &"node" only when the
## row carries a node id (`a_node_id`/`b_node_id`, additive); otherwise &"segment" for a T.
## The current world snapshot has no node ids, so suggestions are T links today.

const ROAD_RANGE_M := 30.0
const PATH_RANGE_M := 15.0
const SPACING_M := 40.0
## A road running along an edge gets one entrance per this much shared length, evenly spaced.
const ALONG_SPACING_M := 120.0
const PARALLEL := 0.87
const ROAD_SAMPLE_STEP_M := 5.0
const NODE_SNAP_M := 6.0
const EPSILON := 0.000001


## Every suggestion for the boundary, nearest first, at least SPACING_M apart.
static func suggest(edges: Array, context: Dictionary) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	var along := _along_roads(edges, _rows(context.get("road_edges", [])))
	for found in along["found"] as Array:
		candidates.append(_suggestion(found, found["row"], EntryNode.Mode.ROAD, found["distance"]))
	for row in along["rest"] as Array:
		var found := nearest_road_point(edges, row)
		if found.is_empty() or float(found["distance"]) > ROAD_RANGE_M:
			continue
		candidates.append(_suggestion(found, row, EntryNode.Mode.ROAD, found["distance"]))
	for row in _rows(context.get("paths", [])):
		var found := nearest_road_point(edges, row)
		if found.is_empty() or float(found["distance"]) > PATH_RANGE_M:
			continue
		var mode := EntryNode.Mode.BIKE if StringName(str(row.get("class", &""))) == &"bike" else EntryNode.Mode.WALK
		candidates.append(_suggestion(found, row, mode, found["distance"]))
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("distance", INF)) < float(b.get("distance", INF))
	)
	var out: Array[Dictionary] = []
	for row in candidates:
		var point: Vector2 = row.get("point", Vector2.ZERO)
		var crowded := false
		for accepted in out:
			if point.distance_to(accepted.get("point", Vector2.ZERO)) < SPACING_M:
				crowded = true
				break
		if not crowded:
			out.append(row)
	return out


## Roads that run beside a straight edge: `{found, rest}`. `found` holds evenly spaced entrances
## over the stretch they share, so one long road gives one entrance in the middle and not a few
## wherever its segments happen to come closest. `rest` is every other road.
static func _along_roads(edges: Array, rows: Array) -> Dictionary:
	var found: Array[Dictionary] = []
	var used := {}
	for index in edges.size():
		var edge: Variant = edges[index]
		if absf(float(edge.get("bulge_h"))) > 0.01:
			continue
		var start: Vector2 = edge.get("start")
		var length := start.distance_to(edge.get("end"))
		if length < 1.0:
			continue
		var tangent: Vector2 = ((edge.get("end") as Vector2) - start) / length
		var spans: Array[Dictionary] = []
		for r in rows.size():
			var row: Dictionary = rows[r]
			if not (row.get("a") is Vector2) or not (row.get("b") is Vector2):
				continue
			var a: Vector2 = (row["a"] as Vector2) - start
			var b: Vector2 = (row["b"] as Vector2) - start
			if absf((b - a).normalized().dot(tangent)) < PARALLEL:
				continue
			var low := maxf(minf(a.dot(tangent), b.dot(tangent)), 0.0)
			var high := minf(maxf(a.dot(tangent), b.dot(tangent)), length)
			var gap := maxf(absf(tangent.cross(a)), absf(tangent.cross(b)))
			if high < low - SPACING_M or gap > ROAD_RANGE_M:
				continue
			# The next stretch of the same road, just past the corner, adds no entrance of its own.
			used[r] = true
			if high - low < 1.0:
				continue
			spans.append({"low": low, "high": high, "row": row})
		spans.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["low"]) < float(b["low"]))
		var i := 0
		while i < spans.size():
			var low := float(spans[i]["low"])
			var high := float(spans[i]["high"])
			var j := i + 1
			while j < spans.size() and float(spans[j]["low"]) <= high + 10.0:
				high = maxf(high, float(spans[j]["high"]))
				j += 1
			var count := maxi(1, int(round((high - low) / ALONG_SPACING_M)))
			for k in count:
				var at := low + (high - low) * (float(k) + 0.5) / float(count)
				for span in spans.slice(i, j):
					if at < float(span["low"]) - 10.0 or at > float(span["high"]) + 10.0:
						continue
					var point := start + tangent * at
					var row: Dictionary = span["row"]
					found.append({
						"point": point, "edge_index": index, "t": at / length, "row": row,
						"distance": float(_nearest_on_segment(row["a"], row["b"], point)["distance"]),
					})
					break
			i = j
	var rest: Array = []
	for r in rows.size():
		if not used.has(r):
			rest.append(rows[r])
	return {"found": found, "rest": rest}


## Nearest perimeter point to one road/path row: `{point, edge_index, t, distance, on_row}`.
## Empty when the edges or the row are degenerate.
static func nearest_road_point(edges: Array, row: Dictionary) -> Dictionary:
	if edges.is_empty():
		return {}
	var a: Variant = row.get("a", null)
	var b: Variant = row.get("b", null)
	if not (a is Vector2) or not (b is Vector2):
		return {}
	var start: Vector2 = a
	var end: Vector2 = b
	if start.distance_to(end) <= EPSILON:
		return {}
	var boundary := ArcEdgeMath.boundary_polygon(edges)
	if boundary.size() < 3:
		return {}
	var best := INF
	var best_point := Vector2.ZERO
	var samples := maxi(2, int(ceil(start.distance_to(end) / ROAD_SAMPLE_STEP_M)))
	for index in samples + 1:
		var on_row := start.lerp(end, float(index) / float(samples))
		var perimeter := _nearest_on_perimeter(boundary, on_row)
		if perimeter.is_empty():
			continue
		if float(perimeter["distance"]) < best:
			best = float(perimeter["distance"])
			best_point = perimeter["point"]
	if best == INF:
		return {}
	var located := ArcEdgeMath.point_to_param(edges, best_point)
	if int(located.get("edge_index", -1)) < 0:
		return {}
	return {
		"point": located.get("point", best_point),
		"edge_index": int(located["edge_index"]),
		"t": float(located.get("t", 0.0)),
		"distance": best,
	}


## What an entry at `point` would link to: `{kind, id, point, distance, label}`.
## `kind` is &"", &"node" or &"segment"; a missing road is an advisory, never an error.
static func link_preview(point: Vector2, context: Dictionary) -> Dictionary:
	var best := {
		"kind": &"",
		"id": &"",
		"point": point,
		"distance": INF,
		"label": "No link yet - connects when a road reaches it",
	}
	for row in _rows(context.get("road_edges", [])):
		var a: Variant = row.get("a", null)
		var b: Variant = row.get("b", null)
		if not (a is Vector2) or not (b is Vector2):
			continue
		var start: Vector2 = a
		var end: Vector2 = b
		if start.distance_to(end) <= EPSILON:
			continue
		var nearest := _nearest_on_segment(start, end, point)
		var distance := float(nearest["distance"])
		if distance > ROAD_RANGE_M or distance >= float(best["distance"]):
			continue
		var link_point: Vector2 = nearest["point"]
		var kind: StringName = &"segment"
		var id := StringName(str(row.get("segment_id", &"")))
		if distance <= NODE_SNAP_M:
			if link_point.distance_to(start) <= NODE_SNAP_M and row.has("a_node_id"):
				kind = &"node"
				id = StringName(str(row.get("a_node_id")))
			elif link_point.distance_to(end) <= NODE_SNAP_M and row.has("b_node_id"):
				kind = &"node"
				id = StringName(str(row.get("b_node_id")))
		best = {
			"kind": kind,
			"id": id,
			"point": link_point,
			"distance": distance,
			"label": ("Join %s" % id) if kind == &"node" else ("T onto %s" % id),
		}
	return best


# --- internals --------------------------------------------------------------


static func _suggestion(found: Dictionary, row: Dictionary, mode: EntryNode.Mode, distance: float) -> Dictionary:
	var external_kind: StringName = &"segment"
	var external_id := StringName(str(row.get("segment_id", &"")))
	return {
		"mode": int(mode),
		"edge_index": int(found.get("edge_index", 0)),
		"t": float(found.get("t", 0.5)),
		"point": found.get("point", Vector2.ZERO),
		"distance": distance,
		"external_kind": external_kind,
		"external_id": external_id,
	}


## Nearest point on the boundary polyline to `point`, with the distance.
static func _nearest_on_perimeter(boundary: PackedVector2Array, point: Vector2) -> Dictionary:
	var best := INF
	var nearest := Vector2.ZERO
	for index in boundary.size():
		var segment_start := boundary[index]
		var segment_end := boundary[(index + 1) % boundary.size()]
		var found := _nearest_on_segment(segment_start, segment_end, point)
		if float(found["distance"]) < best:
			best = float(found["distance"])
			nearest = found["point"]
	if best == INF:
		return {}
	return {"point": nearest, "distance": best}


static func _nearest_on_segment(start: Vector2, end: Vector2, point: Vector2) -> Dictionary:
	var span := end - start
	var length := span.length()
	if length <= EPSILON:
		return {"point": start, "distance": start.distance_to(point)}
	var fraction := clampf((point - start).dot(span) / (length * length), 0.0, 1.0)
	var candidate := start + span * fraction
	return {"point": candidate, "distance": candidate.distance_to(point)}


static func _rows(value: Variant) -> Array:
	return value if value is Array else []
