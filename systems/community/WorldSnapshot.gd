class_name WorldSnapshot
extends RefCounted
## Plain-data snapshot of the world around a plan rect, for snapping and the
## validation gates (DESIGN.md §7, §5.3).
##
## Runs on the main thread and returns only primitives, vectors and packed arrays:
## no Object or Resource reference reaches the preview worker. Every service it
## reads is late-bound, and a missing one leaves its key empty instead of failing —
## a Wave 2 tree with no `&"parcels"` or no `&"road_batch"` still previews.

## The district's world bounds (skills/01 §8); used when the rect is degenerate.
const WORLD_BOUNDS := Rect2(-200.0, -200.0, 400.0, 400.0)


## `rect` is the area of interest (normally the plan bounds). Result keys:
##   bounds             Rect2
##   communities        Array[Dictionary] {id, name, polygon}
##   community_polygons Array[PackedVector2Array]
##   community_vertices PackedVector2Array   (every vertex, for 1.5 m snapping)
##   community_edges    Array[Dictionary] {community_id, start, end, curve_t, bulge_h}
##   parcel_polygons    Array[PackedVector2Array]
##   parcel_ids         Array[StringName]    (parallel to parcel_polygons)
##   road_edges         Array[Dictionary]    (RoadService.query_edges_in_rect rows)
## Nothing here is a live reference; the caller may hand it to a worker thread.
static func build(rect: Rect2) -> Dictionary:
	var bounds := rect if rect.has_area() else WORLD_BOUNDS
	var out := {
		"bounds": bounds,
		"communities": [] as Array[Dictionary],
		"community_polygons": [] as Array[PackedVector2Array],
		"community_vertices": PackedVector2Array(),
		"community_edges": [] as Array[Dictionary],
		"parcel_polygons": [] as Array[PackedVector2Array],
		"parcel_ids": [] as Array[StringName],
		"road_edges": [] as Array[Dictionary],
	}
	_collect_communities(bounds, out)
	_collect_parcels(bounds, out)
	_collect_roads(bounds, out)
	return out


## Boundary polygon of a plan, CCW in (x, z), or an empty array. Public so the
## session, registry and modules share one conversion instead of three.
static func plan_polygon(plan: CommunityPlan) -> PackedVector2Array:
	if plan == null:
		return PackedVector2Array()
	return ArcEdgeMath.boundary_polygon(edge_rows(plan))


## `plan.edges` as the plain dictionaries ArcEdgeMath's seam takes.
static func edge_rows(plan: CommunityPlan) -> Array:
	var rows: Array = []
	if plan == null:
		return rows
	for edge in plan.edges:
		if edge != null:
			rows.append(edge.to_dict())
	return rows


static func _collect_communities(rect: Rect2, out: Dictionary) -> void:
	var registry: Object = ServiceLocator.get_service(&"communities")
	if registry == null or not registry.has_method("get_communities"):
		return
	var plans: Variant = registry.call("get_communities")
	if not plans is Array:
		return
	var communities: Array[Dictionary] = []
	var polygons: Array[PackedVector2Array] = []
	var vertices := PackedVector2Array()
	var edges: Array[Dictionary] = []
	for raw_plan in plans as Array:
		var plan := raw_plan as CommunityPlan
		if plan == null:
			continue
		var polygon := ArcEdgeMath.boundary_polygon(edge_rows(plan))
		if polygon.size() < 3:
			continue
		var plan_bounds := _polygon_bounds(polygon)
		if plan_bounds.has_area() and not plan_bounds.intersects(rect):
			continue
		communities.append({"id": plan.id, "name": plan.name, "polygon": polygon})
		polygons.append(polygon)
		for point in polygon:
			vertices.append(point)
		for edge in plan.edges:
			if edge == null:
				continue
			edges.append({
				"community_id": plan.id,
				"start": edge.start,
				"end": edge.end,
				"curve_t": edge.curve_t,
				"bulge_h": edge.bulge_h,
			})
	out["communities"] = communities
	out["community_polygons"] = polygons
	out["community_vertices"] = vertices
	out["community_edges"] = edges


static func _collect_parcels(rect: Rect2, out: Dictionary) -> void:
	var manager: Object = ServiceLocator.get_service(&"parcels")
	if manager == null or not manager.has_method("get_parcels"):
		return
	var parcels: Variant = manager.call("get_parcels")
	if not parcels is Array:
		return
	var polygons: Array[PackedVector2Array] = []
	var ids: Array[StringName] = []
	for raw_parcel in parcels as Array:
		var parcel := raw_parcel as ZoneParcel
		if parcel == null or parcel.polygon.size() < 3:
			continue
		if not _polygon_bounds(parcel.polygon).intersects(rect):
			continue
		polygons.append(parcel.get_polygon())
		ids.append(parcel.id)
	out["parcel_polygons"] = polygons
	out["parcel_ids"] = ids


static func _collect_roads(rect: Rect2, out: Dictionary) -> void:
	var rows: Array[Dictionary] = []
	if RoadService.is_ready():
		for row in RoadService.query_edges_in_rect(rect):
			if row is Dictionary:
				rows.append((row as Dictionary).duplicate(true))
	out["road_edges"] = rows


static func _polygon_bounds(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for index in range(1, polygon.size()):
		bounds = bounds.expand(polygon[index])
	return bounds
