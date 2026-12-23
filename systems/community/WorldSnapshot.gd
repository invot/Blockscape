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
## `EntryNode.Mode` order, so entries publish the same names StreetSynth reads.
const ENTRY_MODE_NAMES: Array[StringName] = [&"road", &"bike", &"walk"]


## `rect` is the area of interest (normally the plan bounds). Result keys:
##   bounds             Rect2
##   communities        Array[Dictionary] {id, name, polygon}
##   community_polygons Array[PackedVector2Array]
##   community_vertices PackedVector2Array   (every vertex, for 1.5 m snapping)
##   community_edges    Array[Dictionary] {community_id, start, end, curve_t, bulge_h}
##   community_entries  Array[Dictionary] {community_id, id, mode, pos, inward} (CP4.2 pairing)
##   parcel_polygons    Array[PackedVector2Array]
##   parcel_ids         Array[StringName]    (parallel to parcel_polygons)
##   road_edges         Array[Dictionary]    (RoadService.query_edges_in_rect rows)
##   road_nodes         Array[Dictionary]    {node_id, pos} (RoadService.get_nodes, CP4.2 join)
## Nothing here is a live reference; the caller may hand it to a worker thread.
##
## `own_plan` leaves the streets that plan built out of the road rows: they are the plan, not
## roads it has to fit around, and a revision regenerates them.
static func build(rect: Rect2, own_plan: CommunityPlan = null) -> Dictionary:
	var bounds := rect if rect.has_area() else GridManager.get_bounds()
	var out := {
		"bounds": bounds,
		"communities": [] as Array[Dictionary],
		"community_polygons": [] as Array[PackedVector2Array],
		"community_vertices": PackedVector2Array(),
		"community_edges": [] as Array[Dictionary],
		"community_entries": [] as Array[Dictionary],
		"parcel_polygons": [] as Array[PackedVector2Array],
		"parcel_ids": [] as Array[StringName],
		"road_edges": [] as Array[Dictionary],
		"road_nodes": [] as Array[Dictionary],
	}
	_collect_communities(bounds, out)
	_collect_parcels(bounds, out)
	out["road_edges"] = road_rows(bounds, own_plan)
	_collect_road_nodes(bounds, out)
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
	var entries: Array[Dictionary] = []
	for raw_plan in plans as Array:
		var plan := raw_plan as CommunityPlan
		if plan == null:
			continue
		var plan_rows := edge_rows(plan)
		var polygon := ArcEdgeMath.boundary_polygon(plan_rows)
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
		# CP4.2: `NeighbourSnap.pair_entries()` needs the neighbours' entries as plain data.
		var centre := _average(polygon)
		for entry in plan.entries:
			if entry == null:
				continue
			var pos := ArcEdgeMath.param_to_point(plan_rows, entry.edge_index, entry.t_along_edge)
			var inward := centre - pos
			entries.append({
				"community_id": plan.id,
				"id": entry.id,
				"mode": ENTRY_MODE_NAMES[clampi(int(entry.mode), 0, ENTRY_MODE_NAMES.size() - 1)],
				"pos": pos,
				"inward": inward.normalized() if inward.length_squared() > 0.01 else Vector2.ZERO,
			})
	out["communities"] = communities
	out["community_polygons"] = polygons
	out["community_vertices"] = vertices
	out["community_edges"] = edges
	out["community_entries"] = entries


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


## Road junction nodes as plain data, so `ExternalLinker` can tell a join (the entry lands on
## an existing node) from a T (it needs one inserted). Rows are duck-typed: `RoadNode` is lane
## R's Resource and community files never import it.
static func _collect_road_nodes(rect: Rect2, out: Dictionary) -> void:
	var rows: Array[Dictionary] = []
	if RoadService.is_ready():
		for raw in RoadService.get_nodes():
			if raw == null:
				continue
			var node_id := StringName(str(raw.get("id")))
			if node_id == &"":
				continue
			var position: Variant = raw.get("position")
			var pos := Vector2.ZERO
			if position is Vector3:
				var point: Vector3 = position
				pos = Vector2(point.x, point.z)
			if not rect.has_point(pos) or _joins_only_paths(raw):
				continue
			rows.append({"node_id": node_id, "pos": pos})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["node_id"]) < String(b["node_id"])
	)
	out["road_nodes"] = rows


## A footpath is no road: a plan neither takes it for one of its streets nor leads a street
## into it. Its streets cross the paths that lie there, and the network joins them (BM6.2).
static func _is_path(segment_id: StringName) -> bool:
	var segment: Resource = RoadService.get_segment(segment_id)
	var profile: Resource = segment.get("profile") if segment != null else null
	return profile != null and profile.has_method("is_path") and bool(profile.call("is_path"))


static func _joins_only_paths(node: Resource) -> bool:
	var ids: Variant = node.get("segment_ids")
	if not ids is Array or (ids as Array).is_empty():
		return false
	return (ids as Array).all(func(id: Variant) -> bool: return _is_path(StringName(str(id))))


## The road rows in `rect`, without footpaths and the streets `own_plan` built itself.
static func road_rows(rect: Rect2, own_plan: CommunityPlan = null) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if not RoadService.is_ready():
		return rows
	var left_out := built_segment_ids(own_plan)
	for row in RoadService.query_edges_in_rect(rect):
		if not row is Dictionary:
			continue
		var id := StringName(str((row as Dictionary).get("segment_id", &"")))
		if not left_out.has(id):
			left_out[id] = _is_path(id)
		if not bool(left_out[id]):
			rows.append((row as Dictionary).duplicate(true))
	return rows


## Segment ids a committed plan built (roads it only adopted are not its own), as a set.
static func built_segment_ids(plan: CommunityPlan) -> Dictionary:
	var out := {}
	if plan == null or not plan.is_committed:
		return out
	var adopted := {}
	for key in plan.key_to_segment_ids.keys():
		var target: Dictionary = adopted if String(key).begins_with("g:existing:") else out
		for raw in plan.key_to_segment_ids[key] as Array:
			target[StringName(str(raw))] = true
	for id in adopted.keys():
		out.erase(id)
	return out


static func _average(polygon: PackedVector2Array) -> Vector2:
	if polygon.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


static func _polygon_bounds(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for index in range(1, polygon.size()):
		bounds = bounds.expand(polygon[index])
	return bounds
