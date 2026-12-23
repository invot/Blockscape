class_name FrameTarget
extends RefCounted
## What `F` and `Home` look at (BM1.3). Selections are data Resources, not nodes, so the
## camera asks here for a ground rectangle and a height. An empty Dictionary means the
## target has no place of its own and the caller frames the whole district.

const PROP_HALF_M := 3.0


## `{area: Rect2 (x/z metres), height: float}` or `{}`.
static func of(target: Object) -> Dictionary:
	if target == null or not is_instance_valid(target):
		return {}
	if target is BuildingInstance:
		var building := target as BuildingInstance
		var height := building.blueprint.total_height() if building.blueprint != null else 0.0
		return {"area": building.get_aabb(), "height": height}
	if target is ZoneParcel:
		return _from_points((target as ZoneParcel).get_polygon())
	if target is RoadInspectTarget:
		return of((target as RoadInspectTarget).segment)
	if target is RoadSegment:
		var segment := target as RoadSegment
		var points := PackedVector2Array()
		var length := segment.get_length()
		if length <= 0.0:
			return {}
		for step in 9:
			var point := segment.sample_point(length * float(step) / 8.0)
			points.append(Vector2(point.x, point.z))
		return _from_points(points)
	if target is PropHandle:
		return _around((target as PropHandle).position)
	if target.has_method(&"get_world_anchor"):
		var anchor: Variant = target.call(&"get_world_anchor")
		if anchor is Vector3:
			return _around(anchor as Vector3)
	return {}


## The plan open in the planner, else every lot together, else an empty Rect2.
static func working_area() -> Rect2:
	var points := PackedVector2Array()
	var session: Object = ServiceLocator.get_service(&"community_planner")
	if session != null and session.has_method(&"is_active") and session.has_method(&"get_plan") \
			and bool(session.call(&"is_active")):
		var plan := session.call(&"get_plan") as CommunityPlan
		if plan != null:
			for edge in plan.edges:
				if edge != null:
					points.append(edge.start)
					points.append(edge.end)
	if points.size() < 3:
		points.clear()
		var parcels: Object = ServiceLocator.get_service(&"parcels")
		if parcels != null and parcels.has_method(&"get_parcels"):
			var lots: Variant = parcels.call(&"get_parcels")
			if lots is Array:
				for lot: Variant in lots:
					if lot is ZoneParcel:
						points.append_array((lot as ZoneParcel).get_polygon())
	return _from_points(points).get("area", Rect2())


static func _around(point: Vector3) -> Dictionary:
	var half := Vector2.ONE * PROP_HALF_M
	return {"area": Rect2(Vector2(point.x, point.z) - half, half * 2.0), "height": 0.0}


static func _from_points(points: PackedVector2Array) -> Dictionary:
	if points.is_empty():
		return {}
	var area := Rect2(points[0], Vector2.ZERO)
	for point in points:
		area = area.expand(point)
	return {"area": area, "height": 0.0}
