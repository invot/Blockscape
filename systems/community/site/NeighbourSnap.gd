class_name NeighbourSnap
extends RefCounted
## CP4.2 — make a community fit the community next to it.
##
## `snap()` welds the boundary onto neighbours:
##   * a vertex within `WELD_RADIUS_M` (1.5 m, DESIGN §5.3) becomes the neighbour's vertex
##     exactly — same `Vector2`, not an approximation;
##   * a vertex between 0 and `SLIVER_MAX_M` (0.5 m) off a neighbour edge is projected onto
##     it, so a sliver between the two communities snaps shut instead of leaving a gap;
##   * any area still shared is clipped away, so the two communities never overlap.
## Other residents' polygons are read only: the caller's arrays are never mutated.
##
## `pair_entries()` pairs two entries within `PAIR_RADIUS_M` (5 m) that face each other across
## the shared edge. Both rows come back with the same `pair_id`; `StreetSynth` turns one pair
## into one through street (`g:pair:<pair_id>`) instead of two trunks that both stop at the
## boundary.
##
## Pure and deterministic: vertices are processed in order, neighbours in id order.

const WELD_RADIUS_M := 1.5
const SLIVER_MAX_M := 0.5
const PAIR_RADIUS_M := 5.0
const EPSILON := 0.0001
const MIN_AREA_M2 := 0.01
## A shared vertex is exact when it is this close after welding.
const SHARED_TOLERANCE_M := 0.01


## `neighbours` rows are `{community_id, polygon}` (WorldSnapshot.communities) or a bare
## `PackedVector2Array`. Result keys:
##   boundary          PackedVector2Array  the snapped, non-overlapping boundary
##   welded_count      int                 vertices moved onto a neighbour vertex
##   sliver_count      int                 vertices projected onto a neighbour edge
##   clipped           int                 neighbours whose overlap had to be cut away
##   shared_edges      Array[Dictionary]   {community_id, edge_index, boundary_index, length_m}
##   welds             Array[Dictionary]   {boundary_index, from, to, community_id}
##   slivers           Array[Dictionary]   {boundary_index, from, to, width_m, community_id}
##   overlap_before_m2 float
##   overlap_after_m2  float               always 0 when `ok`
##   ok                bool
##   issues            Array[Dictionary]
static func snap(
	boundary: PackedVector2Array,
	neighbours: Array,
	options: Dictionary = {}
) -> Dictionary:
	var weld_radius := float(options.get("weld_radius_m", WELD_RADIUS_M))
	var sliver_max := float(options.get("sliver_max_m", SLIVER_MAX_M))
	var poly := Geom2D.to_ccw(_dedupe(boundary))
	var others := _neighbour_rows(neighbours)
	var issues: Array[Dictionary] = []
	if poly.size() < 3:
		issues.append(_issue(&"snap_boundary_invalid", &"advisory", "Nothing to snap: the boundary has no area."))
		return {
			"boundary": poly,
			"welded_count": 0,
			"sliver_count": 0,
			"clipped": 0,
			"shared_edges": [] as Array[Dictionary],
			"welds": [] as Array[Dictionary],
			"slivers": [] as Array[Dictionary],
			"overlap_before_m2": 0.0,
			"overlap_after_m2": 0.0,
			"ok": poly.size() >= 3,
			"issues": issues,
		}

	var overlap_before := overlap_area(poly, others)
	var welded := poly.duplicate()
	var welds: Array[Dictionary] = []
	var slivers: Array[Dictionary] = []

	for index in welded.size():
		var hit := _nearest_vertex(welded[index], others, weld_radius)
		if hit.is_empty():
			continue
		welds.append({
			"boundary_index": index,
			"from": welded[index],
			"to": hit["pos"],
			"community_id": hit["community_id"],
		})
		welded[index] = hit["pos"]

	for index in welded.size():
		var edge_hit := _nearest_edge(welded[index], others, sliver_max)
		if edge_hit.is_empty():
			continue
		var width := float(edge_hit["distance"])
		if width <= EPSILON:
			continue
		slivers.append({
			"boundary_index": index,
			"from": welded[index],
			"to": edge_hit["point"],
			"width_m": width,
			"community_id": edge_hit["community_id"],
		})
		welded[index] = edge_hit["point"]

	# A weld or a sliver can fold the ring over itself (a vertex pulled past the edge it was
	# sliding along). Publishing that ring would hand the plan a self-crossing community, so the
	# drawn boundary is kept and the snap refused.
	var folded := _self_intersection(welded)
	if folded >= 0:
		return _refused(poly, others, welds, slivers, 0, overlap_before, folded, issues)

	var clipped := 0
	for other in others:
		if overlap_area(welded, [other]) <= MIN_AREA_M2:
			continue
		var piece := _largest_clip(welded, other["polygon"])
		# Three vertices is a real remainder: clipping one corner off a rectangle leaves a
		# pentagon, but clipping a triangle off a square leaves exactly a triangle.
		if piece.size() < 3 or absf(Geom2D.signed_area(piece)) <= MIN_AREA_M2:
			issues.append(_issue(
				&"snap_overlap_unresolved", &"blocking",
				"The whole area lies inside community %s." % str(other["community_id"])
			))
			continue
		welded = piece
		clipped += 1

	welded = Geom2D.to_ccw(welded)
	var crossing := _self_intersection(welded)
	if crossing >= 0:
		return _refused(poly, others, welds, slivers, clipped, overlap_before, crossing, issues)
	var overlap_after := overlap_area(welded, others)
	var ok := overlap_after <= MIN_AREA_M2 and welded.size() >= 3
	if not ok:
		issues.append(_issue(
			&"snap_overlap", &"blocking",
			"Neighbour overlap of %.3f m² remains after snapping." % overlap_after
		))
	return {
		"boundary": welded,
		"welded_count": welds.size(),
		"sliver_count": slivers.size(),
		"clipped": clipped,
		"shared_edges": shared_edges(welded, others),
		"welds": welds,
		"slivers": slivers,
		"overlap_before_m2": overlap_before,
		"overlap_after_m2": overlap_after,
		"ok": ok,
		"issues": issues,
	}


## The refused-snap result: the drawn boundary is published untouched (a self-crossing ring is
## worse than an unsnapped one), `ok` is false and the crossing is reported blocking.
static func _refused(
	input: PackedVector2Array,
	others: Array[Dictionary],
	welds: Array[Dictionary],
	slivers: Array[Dictionary],
	clipped: int,
	overlap_before: float,
	edge_index: int,
	issues: Array[Dictionary]
) -> Dictionary:
	issues.append(_issue(
		&"snap_self_intersection", &"blocking",
		"The snapped boundary crosses itself at edge %d, so the drawn boundary was kept." % edge_index
	))
	return {
		"boundary": input,
		"welded_count": welds.size(),
		"sliver_count": slivers.size(),
		"clipped": clipped,
		"shared_edges": shared_edges(input, others),
		"welds": welds,
		"slivers": slivers,
		"overlap_before_m2": overlap_before,
		"overlap_after_m2": overlap_area(input, others),
		"ok": false,
		"issues": issues,
	}


## Index of the first edge that crosses a non-adjacent edge, -1 when the ring is simple. Edges
## that share a vertex are never tested, and a touch inside `SHARED_TOLERANCE_M` of any endpoint
## is a shared vertex, not a crossing — that is the same tolerance the shared-edge report uses.
static func _self_intersection(poly: PackedVector2Array) -> int:
	var count := poly.size()
	if count < 4:
		return -1
	for i in count:
		var a := poly[i]
		var b := poly[(i + 1) % count]
		if a.distance_to(b) <= EPSILON:
			continue
		for j in range(i + 1, count):
			if j == i or j == (i + 1) % count or (j + 1) % count == i:
				continue
			var c := poly[j]
			var d := poly[(j + 1) % count]
			if c.distance_to(d) <= EPSILON:
				continue
			var hit: Variant = Geometry2D.segment_intersects_segment(a, b, c, d)
			if hit == null:
				continue
			var point: Vector2 = hit
			var touching := minf(
				minf(point.distance_to(a), point.distance_to(b)),
				minf(point.distance_to(c), point.distance_to(d))
			)
			if touching <= SHARED_TOLERANCE_M:
				continue
			return i
	return -1


## One through street per pair. Own rows keep their order; both sides gain `pair_id`.
## Options: `max_distance_m`, `modes` (Array[StringName], default `[&"road"]`).
static func pair_entries(
	own_entries: Array,
	other_entries: Array,
	options: Dictionary = {}
) -> Dictionary:
	var radius := float(options.get("max_distance_m", PAIR_RADIUS_M))
	var modes: Array = options.get("modes", [&"road"])
	var own := _entry_rows(own_entries)
	var other := _entry_rows(other_entries)
	var used: Dictionary = {}
	var pairs: Array[Dictionary] = []
	for row in own:
		if not modes.has(StringName(str(row["mode"]))):
			continue
		if StringName(str(row.get("pair_id", &""))) != &"":
			continue
		var best_index := -1
		var best_distance := radius
		for index in other.size():
			var candidate: Dictionary = other[index]
			if used.has(index):
				continue
			if not modes.has(StringName(str(candidate["mode"]))):
				continue
			var distance := (candidate["pos"] as Vector2).distance_to(row["pos"] as Vector2)
			if distance > best_distance:
				continue
			var candidate_id := String(str(candidate["id"]))
			if is_equal_approx(distance, best_distance) and best_index >= 0 \
					and candidate_id >= String((other[best_index] as Dictionary)["id"]):
				continue
			best_distance = distance
			best_index = index
		if best_index < 0:
			continue
		used[best_index] = true
		var partner: Dictionary = other[best_index]
		var pair_id := StringName("pair:%s:%s" % [str(row["id"]), str(partner["id"])])
		row["pair_id"] = pair_id
		partner["pair_id"] = pair_id
		pairs.append({
			"pair_id": pair_id,
			"a_id": StringName(str(row["id"])),
			"b_id": StringName(str(partner["id"])),
			"a_pos": row["pos"],
			"b_pos": partner["pos"],
			"distance": best_distance,
			"midpoint": ((row["pos"] as Vector2) + (partner["pos"] as Vector2)) * 0.5,
		})
	return {"pairs": pairs, "entries": own, "other_entries": other}


## Total area shared by every polygon in `polygons` and the neighbours. 0 for disjoint.
static func overlap_area(poly: PackedVector2Array, neighbours: Array) -> float:
	if poly.size() < 3:
		return 0.0
	var total := 0.0
	for other in neighbours:
		var polygon: PackedVector2Array = (other as Dictionary)["polygon"]
		if polygon.size() < 3:
			continue
		for piece in Geometry2D.intersect_polygons(Geom2D.to_ccw(poly), Geom2D.to_ccw(polygon)):
			total += absf(Geom2D.signed_area(piece))
	return total


## Boundary segments that lie exactly on a neighbour edge after welding.
static func shared_edges(boundary: PackedVector2Array, neighbours: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if boundary.size() < 3:
		return out
	for index in boundary.size():
		var a := boundary[index]
		var b := boundary[(index + 1) % boundary.size()]
		for other in neighbours:
			var polygon: PackedVector2Array = (other as Dictionary)["polygon"]
			if polygon.size() < 3:
				continue
			var edge_index := _collinear_edge(a, b, polygon)
			if edge_index < 0:
				continue
			out.append({
				"community_id": StringName(str((other as Dictionary)["community_id"])),
				"edge_index": edge_index,
				"boundary_index": index,
				"length_m": a.distance_to(b),
			})
			break
	return out


# --- internals -----------------------------------------------------------------------------


static func _neighbour_rows(neighbours: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw_rows: Array = []
	for raw in neighbours:
		if raw is PackedVector2Array:
			raw_rows.append({"community_id": &"", "polygon": raw})
		elif raw is Dictionary:
			raw_rows.append(raw)
	raw_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("community_id", "")) < String(b.get("community_id", ""))
	)
	for raw in raw_rows:
		var row: Dictionary = raw
		var polygon := Geom2D.to_ccw(_dedupe(row.get("polygon", PackedVector2Array())))
		if polygon.size() < 3:
			continue
		out.append({"community_id": StringName(str(row.get("community_id", &""))), "polygon": polygon})
	return out


static func _nearest_vertex(point: Vector2, others: Array[Dictionary], radius: float) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := radius
	for other in others:
		var polygon: PackedVector2Array = other["polygon"]
		for vertex in polygon:
			var distance := point.distance_to(vertex)
			if distance <= best_distance and (best.is_empty() or distance < best_distance):
				best_distance = distance
				best = {"pos": vertex, "community_id": other["community_id"], "distance": distance}
	return best


static func _nearest_edge(point: Vector2, others: Array[Dictionary], radius: float) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := radius
	for other in others:
		var polygon: PackedVector2Array = other["polygon"]
		var count := polygon.size()
		if count < 2:
			continue
		for index in count:
			var a := polygon[index]
			var b := polygon[(index + 1) % count]
			var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
			var distance := point.distance_to(closest)
			if distance > EPSILON and distance <= best_distance and (best.is_empty() or distance < best_distance):
				best_distance = distance
				best = {"point": closest, "community_id": other["community_id"], "distance": distance}
	return best


static func _collinear_edge(a: Vector2, b: Vector2, polygon: PackedVector2Array) -> int:
	var count := polygon.size()
	for index in count:
		var p := polygon[index]
		var q := polygon[(index + 1) % count]
		var da := Geometry2D.get_closest_point_to_segment(a, p, q).distance_to(a)
		var db := Geometry2D.get_closest_point_to_segment(b, p, q).distance_to(b)
		if da <= SHARED_TOLERANCE_M and db <= SHARED_TOLERANCE_M:
			return index
	return -1


static func _largest_clip(poly: PackedVector2Array, cutter: PackedVector2Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := 0.0
	for piece in Geometry2D.clip_polygons(Geom2D.to_ccw(poly), Geom2D.to_ccw(cutter)):
		var area := absf(Geom2D.signed_area(piece))
		if area > best_area:
			best_area = area
			best = piece
	if best.size() < 3:
		return PackedVector2Array()
	return best


static func _entry_rows(entries: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in entries:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = (raw as Dictionary).duplicate(true)
		row["id"] = StringName(str(row.get("id", &"")))
		row["mode"] = ExternalLinker.normalize_mode(row.get("mode", &"road"))
		row["pos"] = _as_vector2(row.get("pos", Vector2.ZERO))
		out.append(row)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["id"]) < String(b["id"])
	)
	return out


static func _as_vector2(value: Variant) -> Vector2:
	if value is Vector2:
		return value as Vector2
	if value is Vector3:
		var point: Vector3 = value
		return Vector2(point.x, point.z)
	if value is Array:
		var row: Array = value
		if row.size() >= 2:
			return Vector2(float(row[0]), float(row[1]))
	return Vector2.ZERO


static func _dedupe(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in poly:
		if out.is_empty() or out[out.size() - 1].distance_to(point) > 0.01:
			out.append(point)
	if out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= 0.01:
		out.remove_at(out.size() - 1)
	return out


static func _issue(code: StringName, severity: StringName, reason: String) -> Dictionary:
	return {
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_key": &"",
	}
