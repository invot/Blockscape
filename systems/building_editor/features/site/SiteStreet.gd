class_name SiteStreet
extends RefCounted
## Caller-supplied street geometry for the Site feature package (BC3.4).
##
## The Building lane never queries or edits roads. A caller passes the CR-010 edge
## rows it already has: a blank Studio lot can supply a frontage edge, live mode
## can supply RoadService.query_edges_in_rect() later. Each row is
##   {segment_id: StringName, a: Vector2, b: Vector2, side: int,
##    half_width: float, sidewalk_width: float}
## where a and b lie on the curb line and `side` points into the road body, the
## same convention as ZoneGeom.road_band().
##
## Everything here is pure: no service call, no mutation, no resource.

const DEFAULT_REACH_M := 12.0
const MIN_APRON_WIDTH_M := 3.5
const MAX_APRON_ANGLE_DEG := 60.0
const MAX_APRON_LENGTH_M := 20.0
const EDGE_MIN_LENGTH_M := 0.5
const SIDE_TOLERANCE_M := 0.05


## {supplied: bool, edges: Array[Dictionary]}. `supplied` separates "no street
## snapshot at all" (skip access checks) from "a snapshot with no edges" (nothing
## to connect to).
static func normalize_source(source: Variant) -> Dictionary:
	if source == null:
		return {"supplied": false, "edges": []}
	if source is Array:
		return {"supplied": true, "edges": _edges(source as Array)}
	if source is Dictionary:
		var row: Dictionary = source
		var raw_edges: Variant = row.get("edges", null)
		if raw_edges is Array:
			return {"supplied": true, "edges": _edges(raw_edges as Array)}
		if row.has("a") and row.has("b"):
			return {"supplied": true, "edges": _edges([row])}
		return {"supplied": true, "edges": []}
	return {"supplied": true, "edges": []}


static func edges(source: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var normalized := normalize_source(source)
	var rows: Array = normalized["edges"]
	for raw in rows:
		if raw is Dictionary:
			out.append(raw as Dictionary)
	return out


static func _edges(rows: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var a := SiteGeom.as_vector2(edge.get("a", Vector2.ZERO), Vector2(INF, INF))
		var b := SiteGeom.as_vector2(edge.get("b", Vector2.ZERO), Vector2(INF, INF))
		if not SiteGeom.finite_point(a) or not SiteGeom.finite_point(b):
			continue
		if a.distance_to(b) < EDGE_MIN_LENGTH_M:
			continue
		var side := int(edge.get("side", 1))
		if side == 0:
			side = 1
		out.append({
			"segment_id": StringName(str(edge.get("segment_id", &""))),
			"a": a,
			"b": b,
			"side": side,
			"half_width": maxf(float(edge.get("half_width", 0.0)), 0.0),
			"sidewalk_width": maxf(float(edge.get("sidewalk_width", 0.0)), 0.0),
		})
	return out


## The curb row nearest `reference`, with the lot-side normal. `ok` is false when
## no street was supplied, the snapshot is empty, the nearest curb is farther than
## `reach`, or the reference sits on the road side of the curb.
static func curb_candidate(
	source: Variant,
	reference: Vector2,
	reach: float = DEFAULT_REACH_M
) -> Dictionary:
	var normalized := normalize_source(source)
	var result := {
		"ok": false,
		"supplied": bool(normalized["supplied"]),
		"reason": "",
		"segment_id": &"",
		"side": 0,
		"curb_a": Vector2.ZERO,
		"curb_b": Vector2.ZERO,
		"curb_point": Vector2.ZERO,
		"curb_tangent": Vector2.RIGHT,
		"curb_normal": Vector2.UP,
		"lot_normal": Vector2.UP,
		"road_normal": Vector2.DOWN,
		"distance_m": INF,
		"reach_m": reach,
		"half_width": 0.0,
		"sidewalk_width": 0.0,
		"on_lot_side": false,
	}
	if not bool(normalized["supplied"]):
		result["reason"] = "No street data was supplied."
		return result
	var rows: Array = normalized["edges"]
	if rows.is_empty():
		result["reason"] = "The street snapshot has no curb edges."
		return result

	var best_distance := INF
	var best: Dictionary = {}
	for edge in rows:
		var nearest := SiteGeom.nearest_on_segment(reference, edge["a"], edge["b"])
		if float(nearest["distance"]) < best_distance:
			best_distance = float(nearest["distance"])
			best = edge.duplicate()
			best["nearest"] = nearest
	if best.is_empty():
		result["reason"] = "No usable curb edge was found."
		return result

	var a: Vector2 = best["a"]
	var b: Vector2 = best["b"]
	var tangent := (b - a).normalized()
	var normal := Vector2(-tangent.y, tangent.x)
	var side := int(best["side"])
	var lot_normal := normal * float(side)
	var nearest_row: Dictionary = best["nearest"]
	var curb_point: Vector2 = nearest_row["point"]
	var on_lot := (reference - curb_point).dot(lot_normal) >= -SIDE_TOLERANCE_M
	result["segment_id"] = StringName(best["segment_id"])
	result["side"] = side
	result["curb_a"] = a
	result["curb_b"] = b
	result["curb_point"] = curb_point
	result["curb_tangent"] = tangent
	result["curb_normal"] = normal
	result["lot_normal"] = lot_normal
	result["road_normal"] = -lot_normal
	result["distance_m"] = best_distance
	result["half_width"] = float(best["half_width"])
	result["sidewalk_width"] = float(best["sidewalk_width"])
	result["on_lot_side"] = on_lot
	if not on_lot:
		result["reason"] = "The connection point is on the road side of the curb."
		return result
	if best_distance > reach:
		result["reason"] = "The nearest curb is %.1f m away; the reach is %.1f m." % [best_distance, reach]
		return result
	result["ok"] = true
	return result


## The apron between the curb line and the driveway's curb end: a quad that spans
## the driveway width at the end and the same width on the curb, kept inside the
## edge. `approach` points from the curb into the path.
static func apron(
	candidate: Dictionary,
	end: Vector2,
	approach: Vector2,
	width: float
) -> Dictionary:
	var result := {
		"ok": false,
		"reason": "",
		"polygon": PackedVector2Array(),
		"area_m2": 0.0,
		"width_m": 0.0,
		"length_m": 0.0,
		"angle_deg": 0.0,
		"oblique": false,
		"curb_interval": PackedVector2Array(),
	}
	if not bool(candidate.get("ok", false)):
		result["reason"] = str(candidate.get("reason", "No usable curb was found."))
		return result
	var curb_point: Vector2 = candidate["curb_point"]
	var tangent: Vector2 = candidate["curb_tangent"]
	var lot_normal: Vector2 = candidate["lot_normal"]
	var direction := approach.normalized()
	if direction.length_squared() <= 0.0000000001:
		direction = -lot_normal
	if (end - curb_point).dot(lot_normal) < -SIDE_TOLERANCE_M:
		result["reason"] = "The driveway end is on the road side of the curb."
		return result
	var depth := (end - curb_point).dot(direction)
	if depth <= 0.1:
		result["reason"] = "The driveway end does not head away from the curb."
		return result
	if depth > MAX_APRON_LENGTH_M:
		result["reason"] = "The apron would be %.1f m long; the maximum is %.1f m." % [depth, MAX_APRON_LENGTH_M]
		return result

	var half := maxf(width, MIN_APRON_WIDTH_M) * 0.5
	var curb_positive := curb_point + tangent * half
	var curb_negative := curb_point - tangent * half
	if SiteGeom.nearest_on_segment(curb_positive, candidate["curb_a"], candidate["curb_b"])["distance"] > SIDE_TOLERANCE_M:
		result["reason"] = "The apron is wider than the remaining curb edge."
		return result
	if SiteGeom.nearest_on_segment(curb_negative, candidate["curb_a"], candidate["curb_b"])["distance"] > SIDE_TOLERANCE_M:
		result["reason"] = "The apron is wider than the remaining curb edge."
		return result

	var side_normal := Vector2(-direction.y, direction.x)
	var drive_a := end + side_normal * half
	var drive_b := end - side_normal * half
	var drive_positive := drive_a if drive_a.dot(tangent) >= drive_b.dot(tangent) else drive_b
	var drive_negative := drive_b if drive_positive == drive_a else drive_a
	var polygon := Geom2D.to_ccw(PackedVector2Array([
		curb_positive,
		curb_negative,
		drive_negative,
		drive_positive,
	]))
	var apron_area := SiteGeom.area(polygon)
	if apron_area <= 0.01 or not Geom2D.is_simple(polygon):
		result["reason"] = "The apron geometry is not a valid closed shape."
		return result

	# 0° means the driveway heads straight into the lot, square to the curb.
	var angle := rad_to_deg(acos(clampf(direction.dot(lot_normal), -1.0, 1.0)))
	result["ok"] = true
	result["polygon"] = polygon
	result["area_m2"] = apron_area
	result["width_m"] = half * 2.0
	result["length_m"] = depth
	result["angle_deg"] = angle
	result["oblique"] = angle > MAX_APRON_ANGLE_DEG
	result["curb_interval"] = PackedVector2Array([curb_positive, curb_negative])
	return result
