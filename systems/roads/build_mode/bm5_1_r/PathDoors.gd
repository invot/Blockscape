class_name PathDoors
extends RefCounted
## The outside doors of the buildings in a district, as places a path can lead to (BM5.1).

## A path that ends this near to a door reaches it.
const REACH_M := 1.5


## Rows {"at": Vector2, "normal": Vector2 (outward), "building": StringName} within `radius`.
static func near(point: Vector2, radius: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var registry := ServiceLocator.get_service(&"buildings")
	if registry == null or not registry.has_method(&"query_aabb"):
		return out
	for home: BuildingInstance in registry.call(&"query_aabb", Rect2(point, Vector2.ZERO).grow(radius + 1.0)):
		for door in of(home):
			if (door["at"] as Vector2).distance_to(point) <= radius:
				out.append(door)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["at"] as Vector2).distance_squared_to(point) < (b["at"] as Vector2).distance_squared_to(point))
	return out


## The ground-floor doors of one building.
static func of(home: BuildingInstance) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var house := home.blueprint
	if house == null or house.floors.is_empty():
		return out
	var middle := house.footprint_centroid()
	for wall in house.floors[0].walls:
		for opening in wall.openings:
			if str(opening.get("kind", "")) != "door":
				continue
			var spot := wall.start_pt.lerp(wall.end_pt, float(opening.get("t", 0.5))) - middle
			var along := wall.end_pt - wall.start_pt
			var world := home.transform * Vector3(spot.x, 0.0, spot.y)
			var facing := home.transform.basis * Vector3(along.y, 0.0, -along.x)
			out.append({"at": Vector2(world.x, world.z), "normal": Vector2(facing.x, facing.z).normalized(), "building": home.id})
	return out


## Whether a garden path of a player ends at this door.
static func is_reached(door: Vector2) -> bool:
	var paths := ServiceLocator.get_service(PathRibbons.SERVICE_KEY)
	if paths == null or not paths.has_method(&"get_ribbons"):
		return false
	for row: Dictionary in paths.call(&"get_ribbons", Rect2(door, Vector2.ZERO).grow(REACH_M)):
		if String(row["lot_id"]).is_empty():
			continue
		var points: PackedVector2Array = row["points"]
		if points[0].distance_to(door) <= REACH_M or points[-1].distance_to(door) <= REACH_M:
			return true
	return false
