class_name PathDoors
extends RefCounted
## The outside doors of the buildings in a district, as places a path can lead to (BM5.1).
## A door that opens onto a porch or deck is reached at the foot of its steps (BM6.2b).

## A path that ends this near to a door reaches it.
const REACH_M := 1.5
const SAME_DOOR_M := 0.4
## The foot of steps may lie this far from the house.
const PORCH_M := 16.0
## Depth of the landing at the foot of steps.
const LANDING_M := 0.6
## Buildings whose decks are remembered, before the list starts anew.
const MOST_KNOWN := 2000

static var _known := {} ## building id -> {blueprint, transform, rows}


## Rows {"at": Vector2, "normal": Vector2 (outward), "building": StringName} within `radius`.
## Behind a porch `at` and `normal` are the foot of its steps and the way on from there, and
## the row has "door" and "facing" (the door itself), "way" (from the door to the foot) and
## "width" as well, or "shut" when nothing leads down.
static func near(point: Vector2, radius: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var registry := ServiceLocator.get_service(&"buildings")
	if registry == null or not registry.has_method(&"query_aabb"):
		return out
	for home: BuildingInstance in registry.call(&"query_aabb", Rect2(point, Vector2.ZERO).grow(radius + PORCH_M)):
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
			out.append(_behind_porch(home, Vector2(world.x, world.z), Vector2(facing.x, facing.z).normalized()))
	return out


## The decks and porches of one building: rows of PlatformWays with their "type". Main thread.
static func porches(home: BuildingInstance) -> Array:
	if home == null or home.blueprint == null or not home.blueprint.blocks.has(AttachmentRules.KEY):
		return []
	var known: Dictionary = _known.get(home.id, {})
	if known.is_empty() or not is_same(known["blueprint"], home.blueprint) or known["transform"] != home.transform:
		if _known.size() > MOST_KNOWN:
			_known.clear()
		var rows := PlatformWays.rows(home.blueprint, home.transform)
		for row in rows:
			row["type"] = str(AttachmentRules.find(home.blueprint.blocks[AttachmentRules.KEY], row["id"]).get("type", "deck"))
		known = {"blueprint": home.blueprint, "transform": home.transform, "rows": rows}
		_known[home.id] = known
	return known["rows"]


static func _behind_porch(home: BuildingInstance, at: Vector2, facing: Vector2) -> Dictionary:
	var out := {"at": at, "normal": facing, "building": home.id}
	for row: Dictionary in porches(home):
		if int(row["level"]) != 0:
			continue
		for door: Dictionary in row["doors"]:
			if at.distance_to(door["at"]) > SAME_DOOR_M:
				continue
			out["door"] = at
			out["facing"] = facing
			if door["open"]:
				var way := PackedVector2Array()
				for spot: Vector3 in door["way"]:
					way.append(Vector2(spot.x, spot.z))
				way.reverse()
				out.merge({"at": way[-1], "normal": door["out"], "way": way, "width": door["width"]}, true)
			elif not (row["rails"] as PackedVector2Array).is_empty():
				out["shut"] = true
			return out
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
