class_name WalkNet
extends RefCounted
## The ways people are drawn on (BM6.2b): sidewalks with their corners, the painted crossings,
## the round ends of streets, public and garden paths, and the way from a house to them.
## Made from the lines of SidewalkGraph, which stays what the simulation measures with; nothing
## here reaches the simulation. Built and asked on a worker thread: it reads only what build()
## was given, and one job at a time holds it.

enum { CURB, CROSSING, PATH }
## What became of a walk: it leads there; the start is shut in behind rails or fences without a
## way out; the goal is, and the walk ends outside; there is no way between the two.
enum { OPEN, SHUT_IN, SHUT_OUT, NO_WAY }

const CELL_M := 8.0
const WALL_CELL_M := 16.0
## Distance kept from a wall or a fence end when walking around it.
const ROOM_M := 0.6
## Whoever stands this near to a way is on it.
const ON_WAY_M := 1.4
## So near a place is walked to straight, if nothing stands between.
const NEAR_M := 20.0
## So far from the edge of a porch one turns to its steps.
const STEP_IN_M := 0.35
## A metre across a lawn counts as so many on a way.
const LAWN_COST := 3.0
## Garden paths are no short cut for strangers.
const GARDEN_WEIGHT := 5.0
const NO_PATH_COST := 1000.0
const SHUT_COST := 100000.0
const LOT_FENCE_AREA_M2 := 30.0
const MOST_CORNERS := 70
const AROUND_M := 40.0
## Before a place counts as shut in, the search goes this far.
const LAST_CORNERS := 400
const LAST_AROUND_M := 100.0
## Those who find a place shut wait up to this far before it, not all on one spot.
const WAIT_APART_M := 6.0
const TEMP := 1 << 30

var _star := AStar2D.new()
var _next := 0
var _room := PackedFloat32Array() ## per point: how far from the middle one may walk
var _parent := PackedInt32Array() ## union-find: points that are connected
var _from := PackedInt32Array()
var _to := PackedInt32Array()
var _kind := PackedByteArray()
var _lot: Array[StringName] = []
var _cells := {} ## Vector2i -> Array[int] of ways
var _walls := {} ## Vector2i -> PackedVector2Array, pairs of ends
var _houses: Array[Dictionary] = []
var _houses_at := {} ## Vector2i -> Array[int]
var _lots: Array[Dictionary] = []
var _lots_at := {}
var _gates := PackedVector2Array() ## middles of the openings in the players' fences
var _posts := PackedVector2Array() ## places beside the ends of those fences
var _rails := PackedVector2Array() ## of the platforms people walk over, as pairs
var _public := {} ## parts of the network with a sidewalk
var _known := {} ## place -> its ways out, for the places people live and work at


# --- building ------------------------------------------------------------------


## `lines`, `nodes`: SidewalkGraph.get_walk_lines() and get_walk_nodes(). `houses`: rows
## {outline, doors: PathDoors.of(), porches: PathDoors.porches()}. `fences`: records of FenceField. `lots`: rows {id, outline,
## front, fenced}.
func build(lines: Array, nodes: Dictionary, houses: Array, fences: Array, lots: Array) -> void:
	for house: Dictionary in houses:
		_enter_box(_houses_at, house["outline"], _houses.size())
		_houses.append(house)
		_wall_around(house["outline"])
		for porch: Dictionary in house["porches"]:
			if int(porch["level"]) == 0:
				_add_porch(porch)
	var standing := PackedVector2Array()
	for record: Dictionary in fences:
		standing.append_array(_standing(record))
	for i in range(0, standing.size(), 2):
		_wall(standing[i], standing[i + 1])
	_add_lots(lots, fences)
	var streets := {} # node -> Array of arms
	var paths: Array[Dictionary] = []
	var curbs: Array[Dictionary] = []
	for raw: Dictionary in lines:
		var line := raw.duplicate()
		line["flat"] = _flat(raw["points"])
		if (line["flat"] as PackedVector2Array).size() < 2:
			continue
		if line["tag"] == SidewalkGraph.TAG_PATH:
			paths.append(line)
			continue
		line["cut"] = PackedFloat32Array([0.0, 0.0])
		line["ends"] = PackedInt32Array([-1, -1])
		curbs.append(line)
		_enter_arm(streets, line, true)
		_enter_arm(streets, line, false)
	var links: Array[Array] = [] # [line, end, line, end, places between]
	var crossings: Array[PackedVector2Array] = []
	for id: StringName in streets:
		var arms: Array = streets[id].values()
		var node: Vector3 = nodes.get(id, Vector3.ZERO)
		if arms.size() == 1:
			_round_end(arms[0], node, links)
		else:
			_corners(arms, Vector2(node.x, node.y), links)
			if arms.size() > 2:
				_crossings(arms, crossings)
	for line in curbs:
		var cut: PackedFloat32Array = line["cut"]
		var ids := _add_line(_trim(line["flat"], cut[0], cut[1]), clampf(float(line["half"]) - 0.45, 0.0, 0.8), CURB, &"")
		line["ends"] = PackedInt32Array([ids[0], ids[-1]])
	for link in links:
		var last: int = link[0]["ends"][link[1]]
		var goal: int = link[2]["ends"][link[3]]
		for place: Vector2 in link[4]:
			var next := _point(place, minf(_room[last], _room[goal]))
			_way(last, next, CURB, &"")
			last = next
		_way(last, goal, CURB, &"")
	for pair in crossings:
		var a := _on_curb(pair[0], 0.5)
		var b := _on_curb(pair[1], 0.5)
		if a >= 0 and b >= 0:
			_way(a, b, CROSSING, &"")
	_add_paths(paths, nodes, streets, standing)
	for kind: int in [CURB, PATH]:
		for way in _from.size():
			if _kind[way] == kind and _lot[way].is_empty():
				_public[_root(_from[way])] = true
		if not _public.is_empty():
			break # park paths count only where there is no street


static func _flat(points: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in points.size():
		var here := Vector2(points[i].x, points[i].z)
		if out.is_empty() or here.distance_squared_to(out[-1]) > 0.0025:
			out.append(here)
	return _straighten(out, PackedFloat32Array())


## Without the points that lie on the line between their neighbours.
static func _straighten(line: PackedVector2Array, rooms: PackedFloat32Array) -> PackedVector2Array:
	if line.size() < 3:
		return line
	var out := PackedVector2Array([line[0]])
	var kept := PackedFloat32Array([rooms[0]]) if not rooms.is_empty() else rooms
	var from := 0
	for i in range(1, line.size() - 1):
		var bends := not rooms.is_empty() and absf(rooms[i] - rooms[from]) > 0.05
		for k in range(from + 1, i + 1):
			if bends:
				break
			bends = line[k].distance_squared_to(Geometry2D.get_closest_point_to_segment(line[k], line[from], line[i + 1])) > 0.0016
		if bends:
			out.append(line[i])
			if not rooms.is_empty():
				kept.append(rooms[i])
			from = i
	out.append(line[-1])
	if not rooms.is_empty():
		kept.append(rooms[-1])
		rooms.clear()
		rooms.append_array(kept)
	return out


## One street at one of its nodes: {way: out of the node, angle, length, plus, minus}. `plus`
## and `minus` are its sidewalks to the side of rising and of falling angle, [line, end].
static func _enter_arm(streets: Dictionary, line: Dictionary, first: bool) -> void:
	var flat: PackedVector2Array = line["flat"]
	var arms: Dictionary = streets.get_or_add(line["from"] if first else line["to"], {})
	var arm: Dictionary = arms.get_or_add("%s %s" % [line["segment"], first], {})
	if arm.is_empty():
		var way := (flat[1] - flat[0] if first else flat[-2] - flat[-1]).normalized()
		arm["way"] = way
		arm["angle"] = way.angle()
		arm["length"] = PathShape.lengths(flat)[-1]
	arm["plus" if (line["tag"] == SidewalkGraph.TAG_RIGHT) == first else "minus"] = [line, 0 if first else 1]


static func _tip(side: Array) -> Vector2:
	var flat: PackedVector2Array = side[0]["flat"]
	return flat[0 if side[1] == 0 else -1]


## Around the end of a street, on the ring of its turning head or its cap.
static func _round_end(arm: Dictionary, node: Vector3, links: Array[Array]) -> void:
	if not arm.has("plus") or not arm.has("minus"):
		return
	var center := Vector2(node.x, node.y)
	var off := center.distance_to(_tip(arm["plus"]))
	var half := float(arm["plus"][0]["half"])
	var radius := off
	if node.z - half * 2.0 > off - half:
		radius = node.z - half
	var back := sqrt(maxf(radius * radius - off * off, 0.0))
	if back > float(arm["length"]) * 0.45:
		return
	for side: String in ["plus", "minus"]:
		arm[side][0]["cut"][arm[side][1]] = back
	var start := atan2(off, back)
	var steps := ceili((TAU - start * 2.0) / 0.45)
	var ring := PackedVector2Array()
	for i in range(1, steps):
		ring.append(center + Vector2.from_angle(float(arm["angle"]) + lerpf(start, TAU - start, float(i) / steps)) * radius)
	links.append([arm["plus"][0], arm["plus"][1], arm["minus"][0], arm["minus"][1], ring])


## Where the sidewalks of two neighbouring streets meet.
static func _corners(arms: Array, center: Vector2, links: Array[Array]) -> void:
	arms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["angle"] < b["angle"])
	for i in arms.size():
		var a: Dictionary = arms[i]
		var b: Dictionary = arms[(i + 1) % arms.size()]
		if not a.has("plus") or not b.has("minus"):
			continue
		var between := PackedVector2Array()
		var way_a: Vector2 = a["way"]
		var way_b: Vector2 = b["way"]
		var turn := way_a.cross(way_b)
		if absf(turn) > 0.17:
			var gap := _tip(b["minus"]) - _tip(a["plus"])
			var along_a := gap.cross(way_b) / turn
			var along_b := gap.cross(way_a) / turn
			if along_a < float(a["length"]) * 0.45 and along_b < float(b["length"]) * 0.45 and maxf(absf(along_a), absf(along_b)) < 30.0:
				a["plus"][0]["cut"][a["plus"][1]] = maxf(along_a, 0.0)
				b["minus"][0]["cut"][b["minus"][1]] = maxf(along_b, 0.0)
				between.append(_tip(a["plus"]) + way_a * along_a)
		links.append([a["plus"][0], a["plus"][1], b["minus"][0], b["minus"][1], between])


## The painted crossings of a junction: where RoadRoot.crosswalk_bands() has them.
static func _crossings(arms: Array, out: Array[PackedVector2Array]) -> void:
	var reach := RoadIntersectionBuilder.FILLET_RADIUS_M
	for i in arms.size():
		var gap := wrapf(float(arms[(i + 1) % arms.size()]["angle"]) - float(arms[i]["angle"]), 0.0, TAU)
		if gap > 0.05 and gap < PI:
			reach = maxf(reach, maxf(_asphalt(arms[i]), _asphalt(arms[(i + 1) % arms.size()])) / sin(gap * 0.5) + 1.0)
	reach = minf(reach, RoadIntersectionBuilder.MAX_APRON_REACH_M)
	for arm: Dictionary in arms:
		if not arm.has("plus") or not arm.has("minus"):
			continue
		var at := reach - RoadRoot.APRON_OVERLAP_M + RoadRoot.CROSSWALK_GAP_M + RoadRoot.CROSSWALK_DEPTH_M * 0.5
		var ends := PackedVector2Array()
		for side: Array in [arm["plus"], arm["minus"]]:
			var flat: PackedVector2Array = side[0]["flat"]
			var lengths := PathShape.lengths(flat)
			var here := maxf(at, float(side[0]["cut"][side[1]]) + 0.3)
			if here > lengths[-1] * 0.5:
				break
			ends.append(PathShape.point_at(flat, lengths, here if side[1] == 0 else lengths[-1] - here))
		if ends.size() == 2:
			out.append(ends)


static func _asphalt(arm: Dictionary) -> float:
	var line: Dictionary = (arm["plus"] if arm.has("plus") else arm["minus"])[0]
	return absf(float(line["offset"])) - float(line["half"])


static func _trim(flat: PackedVector2Array, start: float, end: float) -> PackedVector2Array:
	if start <= 0.01 and end <= 0.01:
		return flat
	var at := PathShape.lengths(flat)
	var out := PackedVector2Array([PathShape.point_at(flat, at, start)])
	for i in flat.size():
		if at[i] > start + 0.05 and at[i] < at[-1] - end - 0.05:
			out.append(flat[i])
	out.append(PathShape.point_at(flat, at, at[-1] - end))
	return out


## Paths end at the sidewalk they reach, though the network leads them to the middle of the
## street. A path that a wall, a rail or a standing fence lies across is cut there.
func _add_paths(paths: Array[Dictionary], nodes: Dictionary, streets: Dictionary, standing: PackedVector2Array) -> void:
	var ends := {} # node -> how many path ends
	for line in paths:
		for id: StringName in [line["from"], line["to"]]:
			ends[id] = int(ends.get(id, 0)) + 1
	var hubs := {}
	var over := {} # street node -> points where paths reach the sidewalk
	for line in paths:
		var flat: PackedVector2Array = line["flat"]
		var room := clampf(float(line["half"]) - 0.35, 0.0, 0.6)
		var joins := PackedInt32Array([-1, -1])
		for end in 2:
			var id: StringName = line["from"] if end == 0 else line["to"]
			if streets.has(id):
				if end == 1:
					flat.reverse()
				var hit := _first_curb(flat)
				if not hit.is_empty():
					joins[end] = _split(hit["way"], hit["at"])
					var rest := PackedVector2Array([hit["at"]])
					rest.append_array(flat.slice(int(hit["index"]) + 1))
					flat = rest
					(over.get_or_add(id, []) as Array).append(joins[end])
				if end == 1:
					flat.reverse()
			else:
				if not hubs.has(id):
					var node: Vector3 = nodes.get(id, Vector3.ZERO)
					hubs[id] = _point(Vector2(node.x, node.y), room, GARDEN_WEIGHT if not String(line["lot"]).is_empty() else 1.0)
				joins[end] = hubs[id]
				if int(ends[id]) == 1:
					var curb := _on_curb(flat[0 if end == 0 else -1], 2.6)
					if curb >= 0:
						_way(hubs[id], curb, PATH, line["lot"])
		var closed: Array[PackedVector2Array] = []
		var box := _bounds(flat).grow(1.0)
		for pairs: PackedVector2Array in [standing, _rails]:
			for i in range(0, pairs.size(), 2):
				if box.intersects(Rect2(pairs[i], Vector2.ZERO).expand(pairs[i + 1]).grow(0.01)):
					closed.append(PackedVector2Array([pairs[i], pairs[i + 1]]))
		for index in _near_box(_houses_at, box):
			var outline: PackedVector2Array = _houses[index]["outline"]
			# An old path may end inside its house; that is its way in.
			if Geometry2D.is_point_in_polygon(flat[0], outline) or Geometry2D.is_point_in_polygon(flat[-1], outline):
				continue
			for i in outline.size():
				closed.append(PackedVector2Array([outline[i], outline[(i + 1) % outline.size()]]))
		closed = closed.filter(func(wall: PackedVector2Array) -> bool: return box.intersects(_bounds(wall).grow(0.01)))
		_add_line(flat, room, PATH, line["lot"], joins, closed)
	for id: StringName in over:
		if (streets[id] as Dictionary).size() > 2 or (over[id] as Array).size() < 2:
			continue # a real junction has its own crossings
		var node: Vector3 = nodes.get(id, Vector3.ZERO)
		var middle := _point(Vector2(node.x, node.y), 0.4)
		for point: int in over[id]:
			_way(point, middle, CROSSING, &"")


## The first sidewalk a line from the middle of a street comes to: {way, at, index} or {}.
func _first_curb(flat: PackedVector2Array) -> Dictionary:
	var gone := 0.0
	for i in flat.size() - 1:
		var best := {}
		var least := INF
		for way in _ways_near((flat[i] + flat[i + 1]) * 0.5, flat[i].distance_to(flat[i + 1]) * 0.5 + CELL_M):
			if _kind[way] != CURB:
				continue
			var hit: Variant = Geometry2D.segment_intersects_segment(flat[i], flat[i + 1], _star.get_point_position(_from[way]), _star.get_point_position(_to[way]))
			if hit != null and flat[i].distance_to(hit) < least:
				least = flat[i].distance_to(hit)
				best = {"way": way, "at": hit, "index": i}
		if not best.is_empty():
			return best
		gone += flat[i].distance_to(flat[i + 1])
		if gone > 40.0:
			break
	return {}


# --- points and ways -------------------------------------------------------------


func _point(at: Vector2, room: float, weight := 1.0) -> int:
	var id := _next
	_next += 1
	_star.add_point(id, at, weight)
	_room.append(room)
	_parent.append(id)
	return id


func _root(id: int) -> int:
	while _parent[id] != id:
		_parent[id] = _parent[_parent[id]]
		id = _parent[id]
	return id


func _way(a: int, b: int, kind: int, lot: StringName) -> void:
	if a == b:
		return
	_star.connect_points(a, b)
	_parent[_root(a)] = _root(b)
	_from.append(a)
	_to.append(b)
	_kind.append(kind)
	_lot.append(lot)
	_enter_way(_from.size() - 1)


func _enter_way(way: int) -> void:
	var a := _star.get_point_position(_from[way])
	var b := _star.get_point_position(_to[way])
	var steps := maxi(1, ceili(a.distance_to(b) / (CELL_M * 0.5)))
	var last := Vector2i(1 << 30, 0)
	for i in steps + 1:
		var cell := Vector2i((a.lerp(b, float(i) / steps) / CELL_M).floor())
		if cell != last:
			last = cell
			(_cells.get_or_add(cell, []) as Array).append(way)


func _add_line(flat: PackedVector2Array, room: float, kind: int, lot: StringName, joins := PackedInt32Array([-1, -1]),
	closed: Array[PackedVector2Array] = []) -> PackedInt32Array:
	var ids := PackedInt32Array()
	var weight := 1.0 if lot.is_empty() else GARDEN_WEIGHT
	for i in flat.size():
		var join := joins[0] if i == 0 else (joins[1] if i == flat.size() - 1 else -1)
		ids.append(join if join >= 0 else _point(flat[i], room, weight))
		if i == 0:
			continue
		var length := flat[i - 1].distance_to(flat[i])
		var cut := Vector2(INF, -INF) # from the first to the last thing across this piece
		for wall in closed:
			var hit: Variant = Geometry2D.segment_intersects_segment(flat[i - 1], flat[i], wall[0], wall[1])
			if hit != null:
				var far := flat[i - 1].distance_to(hit)
				cut = Vector2(minf(cut.x, far), maxf(cut.y, far))
		if cut.x == INF:
			_way(ids[i - 1], ids[i], kind, lot)
			continue
		if cut.x > ROOM_M * 2.0:
			_way(ids[i - 1], _point(flat[i - 1].move_toward(flat[i], cut.x - ROOM_M), room, weight), kind, lot)
		if cut.y < length - ROOM_M * 2.0:
			_way(_point(flat[i - 1].move_toward(flat[i], cut.y + ROOM_M), room, weight), ids[i], kind, lot)
	return ids


## A point on a way, which becomes two.
func _split(way: int, at: Vector2) -> int:
	var a := _from[way]
	var b := _to[way]
	if at.distance_squared_to(_star.get_point_position(a)) < 0.02:
		return a
	if at.distance_squared_to(_star.get_point_position(b)) < 0.02:
		return b
	var id := _point(at, minf(_room[a], _room[b]), _star.get_point_weight_scale(b) if not _lot[way].is_empty() else 1.0)
	_star.disconnect_points(a, b)
	_star.connect_points(a, id)
	_to[way] = id
	_parent[id] = _root(a)
	_way(id, b, _kind[way], _lot[way])
	return id


func _ways_near(at: Vector2, radius: float) -> Array:
	var seen := {}
	var first := Vector2i(((at - Vector2.ONE * radius) / CELL_M).floor())
	var last := Vector2i(((at + Vector2.ONE * radius) / CELL_M).floor())
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			for way: int in _cells.get(Vector2i(x, y), []):
				seen[way] = true
	return seen.keys()


## The point of the nearest sidewalk within `reach`, or -1.
func _on_curb(at: Vector2, reach: float) -> int:
	var best := -1
	var spot := Vector2.ZERO
	var least := reach
	for way: int in _ways_near(at, reach):
		if _kind[way] != CURB:
			continue
		var near := Geometry2D.get_closest_point_to_segment(at, _star.get_point_position(_from[way]), _star.get_point_position(_to[way]))
		if near.distance_to(at) < least:
			least = near.distance_to(at)
			best = way
			spot = near
	return _split(best, spot) if best >= 0 else -1


# --- what stands in the way --------------------------------------------------------


func _wall(a: Vector2, b: Vector2) -> void:
	for cell in _box_cells(Rect2(a, Vector2.ZERO).expand(b)):
		var pairs: PackedVector2Array = _walls.get(cell, PackedVector2Array())
		pairs.append(a)
		pairs.append(b)
		_walls[cell] = pairs


func _wall_around(outline: PackedVector2Array) -> void:
	for i in outline.size():
		_wall(outline[i], outline[(i + 1) % outline.size()])


## The sections of a fence between its gates, as pairs. Notes the gates and the ends.
func _standing(record: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	var points: PackedVector2Array = record.get("points", PackedVector2Array())
	if points.size() < 2:
		return out
	var at := PathShape.lengths(points)
	var from := 0.0
	var spans: Array[Vector2] = []
	for hole in FenceField.holes_of(record):
		spans.append(Vector2(from, float(hole["from_m"])))
		from = maxf(from, float(hole["to_m"]))
		_gates.append(PathShape.point_at(points, at, (float(hole["from_m"]) + float(hole["to_m"])) * 0.5))
	spans.append(Vector2(from, at[-1]))
	for span in spans:
		if span.y - span.x < 0.05:
			continue
		var last := PathShape.point_at(points, at, span.x)
		for i in points.size():
			if at[i] > span.x + 0.01 and at[i] < span.y - 0.01:
				out.append(last)
				out.append(points[i])
				last = points[i]
		out.append(last)
		out.append(PathShape.point_at(points, at, span.y))
	if points[0].distance_to(points[-1]) > 0.1:
		_posts.append(points[0] + points[1].direction_to(points[0]) * ROOM_M)
		_posts.append(points[-1] + points[-2].direction_to(points[-1]) * ROOM_M)
	for i in range(1, points.size() - 1):
		var side := (points[i - 1].direction_to(points[i]) + points[i + 1].direction_to(points[i])).normalized() * ROOM_M
		_posts.append(points[i] + side)
		_posts.append(points[i] - side)
	return out


## A deck is walked onto by its steps, or over an edge that has no rail and no drop.
func _add_porch(porch: Dictionary) -> void:
	var rails: PackedVector2Array = porch["rails"]
	_rails.append_array(rails)
	for i in range(0, rails.size(), 2):
		_wall(rails[i], rails[i + 1])
	for piece: Dictionary in porch["floors"]:
		for ring in Geometry2D.offset_polygon(piece["outline"], ROOM_M, Geometry2D.JOIN_MITER):
			_posts.append_array(ring)
	var access: Dictionary = porch["access"]
	if not access.is_empty():
		_posts.append_array(PackedVector2Array([access["top"] - (access["way"] as Vector2) * STEP_IN_M, access["foot"]]))


## The fences LotGardens puts between two gardens, where the player drew none.
func _add_lots(lots: Array, fences: Array) -> void:
	for lot: Dictionary in lots:
		var outline: PackedVector2Array = lot["outline"]
		_enter_box(_lots_at, outline, _lots.size())
		_lots.append(lot)
		if not lot["fenced"]:
			continue
		var front: Vector2 = lot["front"]
		if front.is_zero_approx():
			for index in _near_box(_houses_at, _bounds(outline)):
				for door: Dictionary in _houses[index]["doors"]:
					if Geometry2D.is_point_in_polygon(door["at"], outline):
						front = door.get("facing", door["normal"])
		if front.is_zero_approx():
			continue
		for i in outline.size():
			var a := outline[i]
			var b := outline[(i + 1) % outline.size()]
			var inside := a.direction_to(b).orthogonal()
			if not Geometry2D.is_point_in_polygon((a + b) * 0.5 + inside * 0.15, outline):
				inside = -inside
			if inside.dot(front) < -0.4 or _is_drawn(a, b, fences):
				continue
			_wall(a, b)


static func _is_drawn(a: Vector2, b: Vector2, fences: Array) -> bool:
	for record: Dictionary in fences:
		var points: PackedVector2Array = record.get("points", PackedVector2Array())
		for i in points.size() - 1:
			var middle := (points[i] + points[i + 1]) * 0.5
			if middle.distance_to(Geometry2D.get_closest_point_to_segment(middle, a, b)) < 0.5:
				return true
	return false


## Whether one can walk straight from a to b.
func is_clear(a: Vector2, b: Vector2) -> bool:
	for cell in _box_cells(Rect2(a, Vector2.ZERO).expand(b)):
		var pairs: PackedVector2Array = _walls.get(cell, PackedVector2Array())
		for i in range(0, pairs.size(), 2):
			if Geometry2D.segment_intersects_segment(a, b, pairs[i], pairs[i + 1]) != null:
				return false
	return true


static func _bounds(line: PackedVector2Array) -> Rect2:
	var out := Rect2(line[0], Vector2.ZERO)
	for point in line:
		out = out.expand(point)
	return out


static func _box_cells(box: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var first := Vector2i((box.position / WALL_CELL_M).floor())
	var last := Vector2i((box.end / WALL_CELL_M).floor())
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			out.append(Vector2i(x, y))
	return out


static func _enter_box(cells: Dictionary, outline: PackedVector2Array, index: int) -> void:
	if outline.is_empty():
		return
	for cell in _box_cells(_bounds(outline)):
		(cells.get_or_add(cell, []) as Array).append(index)


static func _near_box(cells: Dictionary, box: Rect2) -> Array:
	var seen := {}
	for cell in _box_cells(box):
		for index: int in cells.get(cell, []):
			seen[index] = true
	return seen.keys()


func _row_at(cells: Dictionary, rows: Array[Dictionary], at: Vector2) -> Dictionary:
	for index: int in cells.get(Vector2i((at / WALL_CELL_M).floor()), []):
		if Geometry2D.is_point_in_polygon(at, rows[index]["outline"]):
			return rows[index]
	return {}


# --- from a place to the ways -------------------------------------------------------


## The ways out of a place: rows {legs: the walk from there to the way, way, at, lawn: cost},
## the best one for each connected part of the network.
func _ways_out(place: Vector2) -> Array[Dictionary]:
	var starts: Array[PackedVector2Array] = []
	var house := _row_at(_houses_at, _houses, place)
	for door: Dictionary in _doors_of(house):
		var at: Vector2 = door.get("door", door["at"])
		var start := PackedVector2Array([place])
		if door.has("way"): # over the porch and down its steps
			start.append_array(door["way"])
		else:
			start.append_array(PackedVector2Array([at, at + (door.get("facing", door["normal"]) as Vector2) * 0.5]))
		starts.append(start)
	if starts.is_empty():
		starts.append(PackedVector2Array([place]))
	var lot := StringName(_row_at(_lots_at, _lots, starts[0][-1]).get("id", &""))
	var best := {} # part -> row
	var own_path := false
	for start in starts:
		for row in _reach(start, lot):
			own_path = own_path or bool(row["garden"])
			var part := _root(_from[row["way"]])
			if not best.has(part) or float(row["lawn"]) < float(best[part]["lawn"]):
				best[part] = row
	if starts.size() > 0 and own_path:
		for part: int in best:
			if not bool(best[part]["garden"]):
				best[part]["lawn"] = float(best[part]["lawn"]) + NO_PATH_COST
	var out: Array[Dictionary] = []
	out.assign(best.values())
	return out


## A house without a door is left through the middle of any wall.
static func _doors_of(house: Dictionary) -> Array:
	if house.is_empty() or not (house["doors"] as Array).is_empty():
		var open: Array = (house.get("doors", []) as Array).filter(func(door: Dictionary) -> bool: return not door.has("shut"))
		return open if not open.is_empty() else house.get("doors", [])
	var out := []
	var outline: PackedVector2Array = house["outline"]
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var out_of := a.direction_to(b).orthogonal()
		if Geometry2D.is_point_in_polygon((a + b) * 0.5 + out_of * 0.05, outline):
			out_of = -out_of
		if a.distance_to(b) > 1.5:
			out.append({"at": (a + b) * 0.5, "normal": out_of})
	return out


func _reach(start: PackedVector2Array, lot: StringName) -> Array[Dictionary]:
	var from := start[-1]
	var found: Array[Dictionary] = []
	var own: Array[Dictionary] = [] # garden paths that lead to no sidewalk
	var goals: Array[Dictionary] = []
	for radius: float in [16.0, 40.0, 90.0]:
		found.clear()
		for way: int in _ways_near(from, radius):
			if _kind[way] == CROSSING or not (_lot[way].is_empty() or _lot[way] == lot):
				continue
			var at := Geometry2D.get_closest_point_to_segment(from, _star.get_point_position(_from[way]), _star.get_point_position(_to[way]))
			var far := from.distance_to(at)
			if far <= radius:
				found.append({"way": way, "at": at, "far": far, "garden": far < 2.0 and not _lot[way].is_empty()})
		found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["far"] < b["far"])
		var out := _open_ways(start, found)
		if out.any(_is_public):
			return out
		own = out
		goals = found.filter(_is_public)
		if not goals.is_empty():
			var around := _around(start, goals.slice(0, 12), AROUND_M, MOST_CORNERS)
			if not around.is_empty():
				own.append(around)
				return own
	if goals.is_empty():
		return own
	var last := _around(start, goals.slice(0, 40), LAST_AROUND_M, LAST_CORNERS)
	if last.is_empty():
		# Shut in on all sides. Nobody walks through a rail or a fence.
		last = goals[0]
		last["shut"] = true
		last["legs"] = start
		last["lawn"] = float(last["far"]) * LAWN_COST + SHUT_COST
	own.append(last)
	return own


func _is_public(row: Dictionary) -> bool:
	return _public.has(_root(_from[row["way"]]))


## The nearest way that can be walked to straight, for each part of the network.
func _open_ways(start: PackedVector2Array, found: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var parts := {}
	var tries := 0
	for row in found:
		var part := _root(_from[row["way"]])
		if parts.has(part):
			continue
		tries += 1
		if tries > 40:
			break
		if is_clear(start[-1], row["at"]):
			parts[part] = true
			row["legs"] = start
			row["lawn"] = float(row["far"]) * LAWN_COST
			out.append(row)
	return out


## Around the corners of houses and fences and through gates to the first way that is free.
func _around(start: PackedVector2Array, goals: Array[Dictionary], reach: float, most: int) -> Dictionary:
	var from := start[-1]
	var spots := PackedVector2Array([from])
	var box := Rect2(from, Vector2.ZERO).grow(reach)
	var corners := PackedVector2Array()
	for index in _near_box(_houses_at, box):
		for ring in Geometry2D.offset_polygon(_houses[index]["outline"], ROOM_M, Geometry2D.JOIN_MITER):
			corners.append_array(ring)
	corners.append_array(_gates)
	corners.append_array(_posts)
	var near: Array = Array(corners).filter(func(spot: Vector2) -> bool:
		return box.has_point(spot) and _row_at(_houses_at, _houses, spot).is_empty())
	near.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(from) < b.distance_squared_to(from))
	spots.append_array(PackedVector2Array(near.slice(0, most)))
	var gone := PackedFloat32Array()
	var before := PackedInt32Array()
	gone.resize(spots.size())
	gone.fill(INF)
	gone[0] = 0.0
	before.resize(spots.size())
	before.fill(-1)
	var done := PackedByteArray()
	done.resize(spots.size())
	var best := {}
	var least := INF
	while true:
		var here := -1
		for i in spots.size():
			if done[i] == 0 and gone[i] < INF and (here < 0 or gone[i] < gone[here]):
				here = i
		if here < 0 or gone[here] >= least:
			break
		done[here] = 1
		for row in goals:
			var at := Geometry2D.get_closest_point_to_segment(spots[here], _star.get_point_position(_from[row["way"]]), _star.get_point_position(_to[row["way"]]))
			var all := gone[here] + spots[here].distance_to(at)
			if all < least and is_clear(spots[here], at):
				least = all
				best = {"way": row["way"], "at": at, "garden": false, "last": here}
		for i in spots.size():
			var next := gone[here] + spots[here].distance_to(spots[i])
			if done[i] == 0 and next < gone[i] and next < least and is_clear(spots[here], spots[i]):
				gone[i] = next
				before[i] = here
	if best.is_empty():
		return {}
	var turns := PackedVector2Array()
	var spot: int = best["last"]
	while spot > 0:
		turns.append(spots[spot])
		spot = before[spot]
	turns.reverse()
	best["legs"] = start + turns
	best["lawn"] = least * LAWN_COST
	return best


# --- a whole walk ----------------------------------------------------------------


static func key_of(place: Vector2) -> Vector2i:
	return Vector2i((place * 8.0).round())


## The ways out of a place people live or work at. Their ends become points of the network.
func _ways_of(place: Vector2) -> Array[Dictionary]:
	var key := key_of(place)
	if _known.has(key):
		return _known[key]
	var out := _ways_out(place)
	for row in out:
		row["point"] = _split(row["way"], row["at"])
	_known[key] = out
	return out


## The way someone out in the open is on, or the ways he can reach.
func _ways_from(place: Vector2) -> Array[Dictionary]:
	var best := {}
	var least := ON_WAY_M
	for way: int in _ways_near(place, ON_WAY_M):
		var at := Geometry2D.get_closest_point_to_segment(place, _star.get_point_position(_from[way]), _star.get_point_position(_to[way]))
		if at.distance_to(place) < least and is_clear(place, at):
			least = at.distance_to(place)
			best = {"legs": PackedVector2Array([place]), "way": way, "at": at, "lawn": 0.0, "on": true}
	if best.is_empty():
		return _ways_out(place)
	var out: Array[Dictionary] = [best]
	if not _is_public(best): # a garden path that leads nowhere
		out.append_array(_ways_out(place).filter(_is_public))
	return out


func _over_a_street(from: Vector2, to: Vector2) -> bool:
	var curbs := 0
	for way: int in _ways_near((from + to) * 0.5, from.distance_to(to) * 0.5 + 1.0):
		if _kind[way] == CURB and Geometry2D.segment_intersects_segment(from, to, _star.get_point_position(_from[way]), _star.get_point_position(_to[way])) != null:
			curbs += 1
	return curbs > 1


## The walk from one place to another, both included, or an empty line when there is none.
## `side` (0 to 1): how far to the right of the middle this person keeps. `rest`: `from` is a
## place he stayed at, not one he is passing.
## From a place that is shut in it is `from` alone; to one that is shut it ends outside.
func route(from: Vector2, to: Vector2, side: float, rest: bool) -> PackedVector2Array:
	return trip(from, to, side, rest)["walk"]


## The same as {walk, state}.
func trip(from: Vector2, to: Vector2, side: float, rest: bool) -> Dictionary:
	if from.distance_to(to) < NEAR_M and is_clear(from, to) and not _over_a_street(from, to):
		return {"walk": PackedVector2Array([from, to]), "state": OPEN}
	var goals := _ways_of(to)
	if goals.is_empty():
		return {"walk": PackedVector2Array(), "state": NO_WAY}
	var starts := _ways_of(from) if rest else _ways_from(from)
	var best := INF
	var ids := PackedInt64Array()
	var ends: Array[Dictionary] = []
	for start in starts:
		var first: int = start.get("point", TEMP)
		var part := _root(_from[start["way"]])
		if first == TEMP:
			_star.add_point(TEMP, start["at"])
			_star.connect_points(TEMP, _from[start["way"]])
			_star.connect_points(TEMP, _to[start["way"]])
		for goal in goals:
			var last: int = goal["point"]
			if _root(last) != part:
				continue
			var walk := _star.get_id_path(first, last)
			if walk.is_empty():
				continue
			var cost := float(start["lawn"]) + float(goal["lawn"])
			for i in range(1, walk.size()):
				cost += _star.get_point_position(walk[i - 1]).distance_to(_star.get_point_position(walk[i]))
			if cost < best:
				best = cost
				ids = walk
				ends = [start, goal]
		if first == TEMP:
			_star.remove_point(TEMP)
	if ends.is_empty():
		return {"walk": PackedVector2Array(), "state": NO_WAY}
	if ends[0].has("shut"):
		return {"walk": PackedVector2Array([from]), "state": SHUT_IN}
	var shut: bool = ends[1].has("shut")
	var line: PackedVector2Array = (ends[0]["legs"] as PackedVector2Array).duplicate()
	var rooms := PackedFloat32Array()
	rooms.resize(line.size())
	for id in ids:
		if id == TEMP:
			if ends[0].has("on"):
				continue # he walks on from where he is
			line.append(ends[0]["at"])
			rooms.append(minf(_room[_from[ends[0]["way"]]], _room[_to[ends[0]["way"]]]))
			continue
		line.append(_star.get_point_position(id))
		rooms.append(_room[id])
	if shut:
		if line.size() < 2:
			line.append(ends[1]["at"])
		var far := PathShape.lengths(line)[-1]
		if side > 0.0 and far <= WAIT_APART_M:
			return {"walk": PackedVector2Array([from]), "state": SHUT_OUT} # he waits here already
		# Neighbouring agents have nearly the same side: take them far apart.
		var back := minf(fposmod(side * 72.7, 1.0) * WAIT_APART_M, far * 0.5)
		while line.size() > 2 and back >= line[-1].distance_to(line[-2]):
			back -= line[-1].distance_to(line[-2])
			line.resize(line.size() - 1)
		line[-1] = line[-1].move_toward(line[-2], back)
	else:
		var home: PackedVector2Array = (ends[1]["legs"] as PackedVector2Array).duplicate()
		home.reverse()
		line.append_array(home)
	rooms.resize(line.size())
	return {"walk": _keep_right(_straighten(line, rooms), rooms, side), "state": SHUT_OUT if shut else OPEN}


## The same walk beside the middle of the way, so that people do not go in single file and
## those who meet pass each other.
static func _keep_right(line: PackedVector2Array, rooms: PackedFloat32Array, side: float) -> PackedVector2Array:
	var out := line.duplicate()
	for i in range(1, line.size() - 1):
		if rooms[i] <= 0.0:
			continue
		var into := line[i - 1].direction_to(line[i])
		var on := line[i].direction_to(line[i + 1])
		var middle := into + on
		if middle.length_squared() < 0.2:
			middle = into # turns back
		middle = middle.normalized()
		out[i] += Vector2(-middle.y, middle.x) * rooms[i] * side / maxf(middle.dot(into), 0.6)
	return out
