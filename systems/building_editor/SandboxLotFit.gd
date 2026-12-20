extends RefCounted
## A manual placement aid for stock designs. All front doors face local -Z.
## This only proposes a transform. LiveLotQuote still owns feasibility and cost.

const ROAD_REACH := 30.0
const EPSILON := 0.001
const PLANNED_STEP := 0.5


static func design_bounds(design: BuildingBlueprint) -> Rect2:
	var result := Rect2(Vector2.ZERO, Vector2.ZERO)
	for point in BuildingPlacer.local_footprint(design):
		result = result.expand(point)
	# Creator templates may have a porch, platform or driveway past the slab.
	if design.has_authoring():
		var center := design.footprint_centroid()
		var pieces := DistrictBuildingGrowthPolicy.body_polygons(design)
		pieces.append_array(DistrictBuildingGrowthPolicy.site_polygons_from_blueprint(design))
		for piece in pieces:
			for point in piece:
				result = result.expand(point - center)
	return result


static func propose(parcel: ZoneParcel, body: Rect2, residential: bool, roads: Node) -> Dictionary:
	var outline := parcel.get_polygon()
	if outline.size() < 3 or not body.has_area():
		return {}
	if parcel.is_community_lot() and not parcel.frontage_dir.is_zero_approx():
		return _propose_planned(outline, body, parcel.frontage_dir.normalized(), residential)
	var edges: Array = []
	if roads != null and roads.has_method("query_edges_in_rect"):
		edges = roads.call("query_edges_in_rect", ZoneGeom.bounds(outline).grow(ROAD_REACH))
	var facing := _frontage(outline, edges, parcel.frontage_dir)
	var front := maxi(0, facing)
	var a := outline[front]
	var b := outline[(front + 1) % outline.size()]
	var origin := (a + b) * 0.5
	var yaw := -(b - a).angle()
	var local := PackedVector2Array()
	for point in outline:
		local.append((point - origin).rotated(yaw))
	var limits := ZoneGeom.bounds(local)
	var available := limits.size.y - body.size.y
	if available < -EPSILON or limits.size.x + EPSILON < body.size.x:
		return {}
	# On shallow sites split the room between the front and back. A landlocked
	# parcel has no street to line up with, so use its centre.
	var yard := 4.0 if residential else 2.0
	var center := maxf(0.0, available * 0.5)
	if facing == -1:
		yard = center
	var desired := minf(yard, center)
	# Try the consistent building line first. A tapered parcel sometimes fits
	# only nearer the middle, or narrows toward the back.
	for offset in [desired, center, 0.5 * desired, 0.0, center * 1.5, available]:
		var depth := limits.position.y + float(offset) - body.position.y
		var span := _horizontal_range(local, body, depth)
		if span.x > span.y + EPSILON:
			continue
		var x := clampf(-body.get_center().x, span.x, span.y)
		var anchor := origin + Vector2(x, depth).rotated(-yaw)
		return {"anchor": anchor, "rotation": yaw}
	return {}


# A planned lot already knows its street. Its outline can follow a rounded corner or a
# turning circle, so test the real shape: start at the building line in the middle of the
# lot, then look further back and to the sides until the whole house is on the land.
static func _propose_planned(
	outline: PackedVector2Array, body: Rect2, out: Vector2, residential: bool
) -> Dictionary:
	var yaw := -Vector2(-out.y, out.x).angle()
	var local := PackedVector2Array()
	for point in outline:
		local.append(point.rotated(yaw))
	var limits := ZoneGeom.bounds(local)
	var room := limits.size - body.size
	if room.x < -EPSILON or room.y < -EPSILON:
		return {}
	var yard := minf(4.0 if residential else 2.0, room.y * 0.5)
	var depths: Array[float] = [yard]
	var further := yard + PLANNED_STEP
	while further < room.y:
		depths.append(further)
		further += PLANNED_STEP
	depths.append(0.0)
	for depth in depths:
		var y := limits.position.y + depth - body.position.y
		var middle := limits.get_center().x - body.get_center().x
		for step in ceili(room.x * 0.5 / PLANNED_STEP) + 1:
			for side: float in [1.0, -1.0]:
				var at := Vector2(middle + side * step * PLANNED_STEP, y)
				if _on_land(local, Rect2(body.position + at, body.size)):
					return {"anchor": at.rotated(-yaw), "rotation": yaw}
	return {}


static func _on_land(outline: PackedVector2Array, body: Rect2) -> bool:
	var inner := body.grow(-0.01)
	return Geometry2D.clip_polygons(PackedVector2Array([
		inner.position, Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y),
	]), outline).is_empty()


# Choose from parcel edges, never the mouse point. Parallel streets on a corner
# can be equally close. Preserve the first edge (the stamp's frontage) on ties.
static func _frontage(outline: PackedVector2Array, edges: Array, stored: Vector2) -> int:
	var best := -1
	var score := INF
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var tangent := (b - a).normalized()
		var outward := Vector2(tangent.y, -tangent.x)
		var mid := (a + b) * 0.5
		var cost := INF
		if not stored.is_zero_approx():
			cost = 1.0 - outward.dot(stored.normalized())
		else:
			for edge in edges:
				var p: Vector2 = edge["a"]
				var q: Vector2 = edge["b"]
				var street := (q - p).normalized()
				var alignment := absf(tangent.dot(street))
				if alignment < 0.8:
					continue
				var delta := Geometry2D.get_closest_point_to_segment(mid, p, q) - mid
				if delta.dot(outward) < -0.1 or delta.length() > ROAD_REACH:
					continue
				cost = minf(cost, delta.length() + (1.0 - alignment) * 10.0)
		if cost < score - EPSILON:
			score = cost
			best = i
	return best


# For each CCW parcel edge, the whole house must stay in its inward half-plane.
# Its most restrictive corner bounds the translation along the street. This
# works at sub-grid precision and conservatively declines irregular concavities.
static func _horizontal_range(outline: PackedVector2Array, body: Rect2, y: float) -> Vector2:
	var span := Vector2(-INF, INF)
	for i in outline.size():
		var a := outline[i]
		var edge := outline[(i + 1) % outline.size()] - a
		var normal := Vector2(-edge.y, edge.x).normalized()
		var corner := Vector2(
			body.position.x if normal.x >= 0 else body.end.x,
			body.position.y if normal.y >= 0 else body.end.y
		)
		var required := (a - corner - Vector2(0, y)).dot(normal)
		if absf(normal.x) < 0.00001:
			if required > EPSILON:
				return Vector2(1, 0)
		elif normal.x > 0:
			span.x = maxf(span.x, required / normal.x)
		else:
			span.y = minf(span.y, required / normal.x)
	return span
