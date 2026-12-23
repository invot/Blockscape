class_name PathRules
extends RefCounted
## Whose land a path lies on, and where none may lie (BM5.1; BM5.5 interface, section 4).
## Every refusal is a sentence for the player.

## A path may touch a lot line or a wall this closely.
const TOUCH_M := 0.3
const WATER_LEVEL_M := -0.1
const WATER_STEP_M := 0.5


## {"lot": StringName, "reason": String}. One lot with an end of the path inside it: private
## to that lot. No lot: public. Anything else is refused.
static func place(points: PackedVector2Array, widths: PackedFloat32Array, zones: Array[Dictionary]) -> Dictionary:
	var out := {"lot": &"", "reason": ""}
	var widest := 0.0
	for width in widths:
		widest = maxf(widest, width)
	for point in points:
		if not GridManager.is_in_bounds(point):
			out["reason"] = "Paths must stay inside the district. Move the point back onto the map."
			return out
	if _is_wet(points, widths):
		out["reason"] = "A path can't cross water. Go around it, or build a footbridge."
		return out
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	if registry == null and parcels == null:
		return out
	var lots := {}
	var half := maxf(widest * 0.5 - TOUCH_M, 0.1)
	var end := PathShape.lengths(points)[-1]
	for run in open_runs(points, zones):
		var line: PackedVector2Array = PathShape.slice(points, widths, PackedInt32Array(), run.x, run.y)["points"]
		# A path that comes to a door at a slant touches the wall with one corner of its end:
		# there only its middle has to be clear.
		for side: float in [half, 0.1] if registry != null else []:
			var from := run.x + (side * 2.0 if run.x <= 0.0 else 0.0)
			var to := run.y - (side * 2.0 if run.y >= end - 0.001 else 0.0)
			if to - from < 0.1:
				continue
			var clear: PackedVector2Array = PathShape.slice(points, widths, PackedInt32Array(), from, to)["points"]
			for piece in Geometry2D.offset_polyline(clear, side, Geometry2D.JOIN_ROUND, Geometry2D.END_BUTT):
				if not Geometry2D.is_polygon_clockwise(piece) and not registry.overlaps_polygon(piece).is_empty():
					out["reason"] = "This path would run through a building. Go around it."
					return out
		for piece in Geometry2D.offset_polyline(line, half, Geometry2D.JOIN_ROUND, Geometry2D.END_BUTT):
			if Geometry2D.is_polygon_clockwise(piece):
				continue
			if parcels != null:
				for lot in parcels.parcels_intersecting_polygon(piece):
					lots[lot.id] = lot
	if lots.is_empty():
		return out
	if lots.size() > 1:
		out["reason"] = "This path would cross %d lots. Keep it on one lot, or go around them." % lots.size()
		return out
	var lot: ZoneParcel = lots.values()[0]
	if not Geometry2D.is_point_in_polygon(points[0], lot.get_polygon()) \
			and not Geometry2D.is_point_in_polygon(points[-1], lot.get_polygon()):
		out["reason"] = "This path would cut through a lot. Start or end it on the lot, or go around."
		return out
	out["lot"] = lot.id
	return out


## Whether water lies anywhere under a path, its full length and width.
static func _is_wet(points: PackedVector2Array, widths: PackedFloat32Array) -> bool:
	if not TerrainService.is_ready():
		return false
	for i in range(1, points.size()):
		var length := points[i].distance_to(points[i - 1])
		var side := (points[i] - points[i - 1]).normalized().orthogonal()
		var pieces := maxi(1, ceili(length / WATER_STEP_M))
		for k in pieces + 1:
			var part := float(k) / pieces
			var point := points[i - 1].lerp(points[i], part)
			var half := lerpf(widths[i - 1], widths[i], part) * 0.5
			for lateral: float in [0.0, -half, half]:
				var at := point + side * lateral
				if TerrainService.get_height_at(at.x, at.y) < WATER_LEVEL_M:
					return true
	return false


## A plan from PathPlan, asked again before it is carried out: growth fills lots meanwhile.
static func problem(plan: Dictionary, network: RoadNetwork) -> String:
	if not plan.has("draft"):
		return ""
	var points := PathShape.flat(plan["draft"])
	var found := place(points, plan["widths"], StreetZones.of(network).near(StreetZones.bounds(points).grow(1.0)))
	if not str(found["reason"]).is_empty():
		return found["reason"]
	if found["lot"] != plan["lot_id"]:
		return "The lots here have changed. Draw the path again."
	return ""


## The stretches outside every street, as [from, to] in metres.
static func open_runs(points: PackedVector2Array, zones: Array[Dictionary]) -> Array[Vector2]:
	var end := PathShape.lengths(points)[-1]
	if zones.is_empty():
		return [Vector2(0.0, end)]
	return outside(StreetZones.stretches(points, func(p: Vector2) -> bool: return StreetZones.covers(zones, p)), end)


## What is left of 0..end between covered stretches.
static func outside(covered: Array[Vector2], end: float, shortest := 0.02) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var from := 0.0
	for stretch in covered:
		if stretch.x - from > shortest:
			out.append(Vector2(from, stretch.x))
		from = maxf(from, stretch.y)
	if end - from > shortest:
		out.append(Vector2(from, end))
	return out
