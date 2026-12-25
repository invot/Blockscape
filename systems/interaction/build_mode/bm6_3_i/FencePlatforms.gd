extends RefCounted
## BM6.3b: the decks, porches and balconies a fence would run into, with their steps and
## ramps. Reads the city through BM7.1's outlines and remembers them house by house.

const PlatformSite := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
## Metres from a house its attachments and their steps can reach.
const REACH := 40.0
## A fence may stand this far in: it meets the rim there.
const EDGE := 0.1
const SEAM := 0.01
## Room between the top of a fence and a floor above it.
const ROOM := 0.1
## From the rim to the middle of the post of a fence that ends there.
const POST := 0.08
const FLOOR_M := 0.3
const KEPT := 512

var _houses: Dictionary = {} ## building id -> {blueprint, transform, rows}
var _standing: Dictionary = {} ## house with attachments -> [blueprint, transform, revision, area]
var _seen := [0, -1] ## the registry and its revision when `_standing` was made


func forget() -> void:
	_houses.clear()


## Why a fence of this height can't stand along `line`, or "".
func refusal(line: PackedVector2Array, height: float) -> String:
	for row in _near(FenceShape.bounds(line)):
		for area: PackedVector2Array in row["areas"]:
			for part: PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(line, area):
				var middle := FenceShape.at(part, FenceShape.length(part) * 0.5)
				if FenceShape.length(part) > SEAM and _is_low(row, middle, height):
					return row["reason"]
	return ""


## (point) -> bool: a low floor, steps or a ramp lie there. One that came later interrupts a
## fence as a house does. Invalid when nothing is near (BM11.4).
func blocks(near: Rect2, height: float) -> Callable:
	var rows := _near(near)
	if rows.is_empty():
		return Callable()
	return func(point: Vector2) -> bool:
		for row in rows:
			if not (row["bounds"] as Rect2).has_point(point) or not _is_low(row, point, height):
				continue
			for area: PackedVector2Array in row["areas"]:
				if Geometry2D.is_point_in_polygon(point, area):
					return true
		return false


## The openings a fence gets there, shaped like FenceField.holes_of(): it ends right at the rim.
func holes(line: PackedVector2Array, height: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rows := _near(FenceShape.bounds(line))
	var from := 0.0
	for i in range(1, line.size()):
		for row in rows:
			for area: PackedVector2Array in row["areas"]:
				for part: PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([line[i - 1], line[i]]), area):
					var ends := Vector2(line[i - 1].distance_to(part[0]), line[i - 1].distance_to(part[-1]))
					if absf(ends.x - ends.y) > SEAM and _is_low(row, (part[0] + part[-1]) * 0.5, height):
						var span := FenceShape.clip(line, from + minf(ends.x, ends.y) - EDGE - POST, from + maxf(ends.x, ends.y) + EDGE + POST)
						out.append({"from_m": span.x, "to_m": span.y, "form": &"gap"})
		from += line[i - 1].distance_to(line[i])
	return out


## Where attachments came, went, moved or changed since the last call. Costs nothing while the
## registry's revision stays the same.
func changes() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	var now := [registry.get_instance_id(), registry.get_revision()] if registry != null else [0, -1]
	if now == _seen:
		return out
	_seen = now
	var found: Dictionary = {}
	for house in (registry.get_all() if registry != null else ([] as Array[BuildingInstance])):
		if not PlatformSite.has_any(house.blueprint):
			continue
		var was: Array = _standing.get(house.id, [])
		if not was.is_empty() and is_same(was[0], house.blueprint) and was[1] == house.transform and was[2] == house.revision:
			found[house.id] = was
			continue
		found[house.id] = [house.blueprint, house.transform, house.revision, house.get_aabb().grow(REACH)]
		out.append(found[house.id][3])
		if not was.is_empty():
			out.append(was[3])
	for id: StringName in _standing:
		if not found.has(id):
			out.append(_standing[id][3])
	_standing = found
	return out


## The outlines a fence of this height can end at.
func edges(near: Rect2, height: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for row in _near(near):
		for rim: PackedVector2Array in row["rims"]:
			if _is_low(row, rim[0], height):
				out.append(rim)
	return out


static func _is_low(row: Dictionary, at: Vector2, height: float) -> bool:
	return float(row["under"]) < FenceField.ground_at(at) + height + ROOM


func _near(rect: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if buildings == null or not buildings.has_method(&"query_aabb"):
		return out
	for house: BuildingInstance in buildings.call(&"query_aabb", rect.grow(REACH)):
		if not PlatformSite.has_any(house.blueprint):
			continue
		var known: Dictionary = _houses.get(house.id, {})
		if known.is_empty() or known["blueprint"] != house.blueprint or known["transform"] != house.transform:
			if _houses.size() >= KEPT:
				_houses.clear()
			known = {"blueprint": house.blueprint, "transform": house.transform, "rows": _rows_of(house)}
			_houses[house.id] = known
		for row: Dictionary in known["rows"]:
			if (row["bounds"] as Rect2).intersects(rect.grow(EDGE)):
				out.append(row)
	return out


## One row for the floor of every attachment and one for its way down:
## {areas (where no fence can stand), rims, bounds, under (world height), reason}.
static func _rows_of(house: BuildingInstance) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var plan := BlockPlan.from_dict(house.blueprint.blocks)
	if plan == null:
		return out
	var world := PlatformSite.outlines(house.blueprint, house.transform)
	for shape in plan.platforms():
		if shape["type"] == "awning":
			continue
		var floors: Array[PackedVector2Array] = []
		var count := (shape["outlines"] as Array).size()
		var access: Dictionary = shape["access"]
		var name := str(shape["label"]).to_lower()
		for i in count:
			var outline: PackedVector2Array = world["%d:%d" % [shape["id"], i]]
			if access.has("area") and i == count - 1:
				# Steps and ramps come down to the ground: nothing passes under them.
				_add(out, [outline], -INF, "The %s of the %s %s in the way. End the fence beside %s." % (["ramp", name, "is", "it"] \
					if access.get("kind") == &"ramp" else ["steps", name, "are", "them"]))
			else:
				floors.append(outline)
		var lowest := float(shape["y"]) - float(shape.get("drop", 0.0)) * (int(shape["tiers"]) - 1)
		_add(out, floors, house.transform.origin.y + lowest - FLOOR_M, "The %s is in the way. End the fence at its edge." % name)
	return out


static func _add(out: Array[Dictionary], pieces: Array[PackedVector2Array], under: float, reason: String) -> void:
	# A floor comes in pieces side by side; between them is no edge.
	var whole: Array[PackedVector2Array] = []
	for piece in pieces:
		var grown := Geometry2D.offset_polygon(piece, SEAM, Geometry2D.JOIN_MITER)
		if grown.is_empty():
			continue
		var joined := grown[0]
		var apart: Array[PackedVector2Array] = []
		for other in whole:
			var merged := Geometry2D.merge_polygons(joined, other).filter(func(ring: PackedVector2Array) -> bool: return not Geometry2D.is_polygon_clockwise(ring))
			if merged.size() == 1:
				joined = merged[0]
			else:
				apart.append(other)
		apart.append(joined)
		whole = apart
	var row := {"areas": [] as Array[PackedVector2Array], "rims": [] as Array[PackedVector2Array], "under": under, "reason": reason}
	for ring in whole:
		row["areas"].append_array(Geometry2D.offset_polygon(ring, -EDGE - SEAM, Geometry2D.JOIN_MITER))
		row["rims"].append_array(Geometry2D.offset_polygon(ring, -SEAM, Geometry2D.JOIN_MITER))
	if row["rims"].is_empty():
		return
	row["bounds"] = FenceShape.bounds(row["rims"][0])
	for rim: PackedVector2Array in row["rims"]:
		row["bounds"] = (row["bounds"] as Rect2).merge(FenceShape.bounds(rim))
	out.append(row)
