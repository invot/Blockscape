class_name DistrictPick
extends RefCounted
## Picking by what is drawn under the pointer, not only by the ground behind it (BM3.2).
## The ground ray alone goes through a tower and names the lot at its back, and from high
## up a bench is smaller than a pixel.

## A prop is picked within this many pixels of its base, and stays hovered a little longer.
const REACH_PX := 10.0
const KEEP_PX := 14.0
## Zoomed out those pixels cover whole lots, so the reach has a limit on the ground.
const MAX_REACH_M := 4.0
## Tallest building the ray looks for, and how wide of the ray its origin may stand.
const TOP_M := 80.0
const WIDE_M := 40.0
const FAR_M := 400.0


## The building whose walls or roof plane the ray meets first, closer than `limit` metres.
## `{}` or `{"target": BuildingInstance, "distance": float}`.
static func building(origin: Vector3, direction: Vector3, ground_y: float, limit: float) -> Dictionary:
	var service: Object = ServiceLocator.get_service(&"buildings")
	if service == null or not service.has_method(&"query_aabb"):
		return {}
	var near := 0.0
	var far := limit if limit < INF else FAR_M
	if direction.y < -0.0001:
		near = maxf(0.0, (ground_y + TOP_M - origin.y) / direction.y)
	if far <= near:
		return {}
	var from := origin + direction * near
	var to := origin + direction * far
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	var hits: Variant = service.call(&"query_aabb", Rect2(a, Vector2.ZERO).expand(b).grow(0.01))
	if not (hits is Array):
		return {}
	var best: Dictionary = {}
	for item: Variant in hits as Array:
		var instance := item as BuildingInstance
		if instance == null or instance.blueprint == null:
			continue
		var at := Vector2(instance.transform.origin.x, instance.transform.origin.z)
		if at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, b)) > WIDE_M:
			continue
		var base := instance.get_base_y()
		var distance := prism_distance(
			origin, direction, instance.get_footprint_world(), base, base + instance.blueprint.total_height())
		if distance < limit and distance < float(best.get("distance", INF)):
			best = {"target": instance, "distance": distance}
	return best


## Where a ray enters an upright prism, in metres along it. INF for a miss.
static func prism_distance(
	origin: Vector3, direction: Vector3, outline: PackedVector2Array, low: float, high: float
) -> float:
	if outline.size() < 3 or high <= low:
		return INF
	var best := INF
	if direction.y < -0.0001:
		var over := (high - origin.y) / direction.y
		var top := origin + direction * over
		if over >= 0.0 and Geometry2D.is_point_in_polygon(Vector2(top.x, top.z), outline):
			best = over
	var start := Vector2(origin.x, origin.z)
	var run := Vector2(direction.x, direction.z)
	for i in outline.size():
		var edge := outline[(i + 1) % outline.size()] - outline[i]
		var turn := run.cross(edge)
		if absf(turn) < 0.000001:
			continue
		var gap := outline[i] - start
		var distance := gap.cross(edge) / turn
		var share := gap.cross(run) / turn
		if distance < 0.0 or distance >= best or share < 0.0 or share > 1.0:
			continue
		var y := origin.y + direction.y * distance
		if y >= low and y <= high:
			best = distance
	return best


## The prop whose base is nearest to the pointer on screen. `ground` is the point under
## the pointer and `held` the prop already hovered.
static func prop(
	camera: Camera3D, screen: Vector2, ground: Vector3, field: PropField, held: StringName = &""
) -> PropHandle:
	if camera == null or field == null or not is_instance_valid(field):
		return null
	var here := Vector2(ground.x, ground.z)
	var best: PropHandle = null
	var best_away := INF
	for handle in field.handles_in_polygon(PackedVector2Array([
		here + Vector2(-1, -1) * MAX_REACH_M, here + Vector2(1, -1) * MAX_REACH_M,
		here + Vector2(1, 1) * MAX_REACH_M, here + Vector2(-1, 1) * MAX_REACH_M,
	])):
		if camera.is_position_behind(handle.position):
			continue
		var away := camera.unproject_position(handle.position).distance_to(screen)
		var kept := handle.id == held
		if away > (KEEP_PX if kept else REACH_PX):
			continue
		if kept:
			away *= REACH_PX / KEEP_PX
		if away < best_away:
			best_away = away
			best = handle
	return best
