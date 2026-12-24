class_name PathPorches
extends RefCounted
## Paths and the decks and porches of houses (BM6.2b): a path ends at the foot of the steps, or
## at the open edge of a patio. None is laid through a floor or up to a rail.

## A path may touch a floor or its steps this closely with its side.
const TOUCH_M := 0.3
## So far beside the steps an end still means them.
const ASIDE_M := 0.35
## Farthest a platform reaches from its house.
const PLATFORM_REACH_M := 16.0


## The platforms on the ground floor's level in and around an area.
static func near(area: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	if registry == null:
		return out
	for home in registry.query_aabb(area.grow(PLATFORM_REACH_M)):
		for porch: Dictionary in PathDoors.porches(home):
			if int(porch["level"]) == 0 and (porch["floors"] as Array).any(func(piece: Dictionary) -> bool:
					return StreetZones.bounds(piece["outline"]).intersects(area.grow(1.0), true)):
				out.append(porch)
	return out


static func covers(porches: Array[Dictionary], point: Vector2) -> bool:
	for porch in porches:
		if _is_on(porch, point):
			return true
	return false


## The line without an end that lies on a platform, or with a "reason" when it can't be laid.
static func leave(line: Dictionary, porches: Array[Dictionary]) -> Dictionary:
	if porches.is_empty():
		return line
	var points: PackedVector2Array = line["points"]
	var end := PathShape.lengths(points)[-1]
	var on := StreetZones.stretches(points, func(p: Vector2) -> bool: return covers(porches, p))
	var from := 0.0
	var to := end
	if not on.is_empty() and on[0].x <= 0.0:
		from = on[0].y
	if not on.is_empty() and on[-1].y >= end - 0.0001:
		to = on[-1].x
	if to - from < 0.1:
		return _refused(line, "This path would lie on a %s. Draw it beside." % _name(porches, points[0]))
	var out := line
	if from > 0.0 or to < end:
		out = PathShape.slice(points, line["widths"], line["handles"], from, to)
	points = out["points"]
	for cut: Array in [[from > 0.0, points[0]], [to < end, points[-1]]]:
		if cut[0]:
			var why := _closed_at(porches, cut[1])
			if not why.is_empty():
				return _refused(line, why)
	# Its sides may touch what its ends come to.
	var at := PathShape.lengths(points)
	var widest := 0.0
	for width: float in out["widths"]:
		widest = maxf(widest, width)
	for side: float in [maxf(widest * 0.5 - TOUCH_M, 0.1), 0.05]:
		var first := side * 2.0 if from > 0.0 or _is_beside(porches, points[0], side) else 0.0
		var last := at[-1] - (side * 2.0 if to < end or _is_beside(porches, points[-1], side) else 0.0)
		if last - first < 0.1:
			continue
		var clear: PackedVector2Array = PathShape.slice(points, out["widths"], PackedInt32Array(), first, last)["points"]
		for band in Geometry2D.offset_polyline(clear, side, Geometry2D.JOIN_ROUND, Geometry2D.END_BUTT):
			for porch in porches:
				for piece: Dictionary in porch["floors"]:
					if not Geometry2D.is_polygon_clockwise(band) and not Geometry2D.intersect_polygons(band, piece["outline"]).is_empty():
						return _refused(line, "This path would run through a %s. End it at the steps, or go around." % porch["type"])
	return out


static func _refused(line: Dictionary, reason: String) -> Dictionary:
	var out := line.duplicate()
	out["reason"] = reason
	return out


## Why nobody can go on from a path that ends here, "" when he can.
static func _closed_at(porches: Array[Dictionary], point: Vector2) -> String:
	for porch in porches:
		var rails: PackedVector2Array = porch["rails"]
		var shut := false
		for i in range(0, rails.size(), 2):
			shut = shut or point.distance_to(Geometry2D.get_closest_point_to_segment(point, rails[i], rails[i + 1])) < 0.15
		var access: Dictionary = porch["access"]
		if not access.is_empty():
			var foot: Vector2 = access["foot"]
			var way: Vector2 = access["way"]
			var off := point - foot
			var across := absf(off.cross(way))
			if across < float(access["width"]) * 0.5 + ASIDE_M and off.dot(way) > -PathDoors.LANDING_M * 0.5 - 0.1:
				return ""
		if shut:
			return "The %s is closed here. End the path at the foot of its steps." % porch["type"] if not access.is_empty() \
					else "The %s has no steps. Give it some first, or end the path elsewhere." % porch["type"]
	return ""


static func _is_on(porch: Dictionary, point: Vector2) -> bool:
	return (porch["floors"] as Array).any(func(piece: Dictionary) -> bool: return Geometry2D.is_point_in_polygon(point, piece["outline"]))


static func _is_beside(porches: Array[Dictionary], point: Vector2, reach: float) -> bool:
	for porch in porches:
		for piece: Dictionary in porch["floors"]:
			var outline: PackedVector2Array = piece["outline"]
			for i in outline.size():
				if point.distance_to(Geometry2D.get_closest_point_to_segment(point, outline[i], outline[(i + 1) % outline.size()])) < reach:
					return true
	return false


static func _name(porches: Array[Dictionary], point: Vector2) -> String:
	for porch in porches:
		if _is_on(porch, point):
			return porch["type"]
	return "deck"
