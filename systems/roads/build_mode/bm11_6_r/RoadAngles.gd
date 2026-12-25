class_name RoadAngles
extends RefCounted
## Where a moved road end lands so that the road keeps clean angles (BM11.6). Plain Vector2
## maths, used by the Roads tool and by street nodes in the Community planner.
##
## An anchor is the far end of a road that follows the moved node: `{pos, roads}`, where
## `roads` are the unit directions in which other roads leave that far end. From there the
## road may run at multiples of the step to the world and to each of those roads, and never
## closer than 45 degrees to one of them.

## The Roads tool's Angle option (45, 90, Free). Street nodes in the planner follow it too.
static var chosen := 0
const STEPS: Array[float] = [45.0, 90.0, 0.0]
const MIN_JOIN_DEG := 45.0
## With several roads at the node, clean angles attract it from this near and no farther:
## otherwise a bend in a straight street could not be pulled out at all.
const CATCH_M := 4.0
const MIN_LENGTH_M := 2.0
const SAME_DEG := 0.01


## `{point, lines}`: the place for a node pulled to `point`, and per clean road the
## `[anchor, point]` it runs along. One road: always clean. Several: see CATCH_M.
static func snap(point: Vector2, anchors: Array, step_deg: float, catch_m: float = CATCH_M) -> Dictionary:
	var out := {"point": point, "lines": []}
	if step_deg <= 0.0 or anchors.is_empty():
		return out
	var rays: Array = anchors.map(func(anchor: Dictionary) -> Array: return directions(anchor, step_deg))
	var best := INF
	for i in anchors.size():
		for j in range(i + 1, anchors.size()):
			var a: Vector2 = anchors[i]["pos"]
			var b: Vector2 = anchors[j]["pos"]
			for u: Vector2 in rays[i]:
				for v: Vector2 in rays[j]:
					var hit: Variant = _crossing(a, u, b, v)
					if hit == null or point.distance_to(hit) >= minf(best, catch_m) or _acute(hit, anchors):
						continue
					best = point.distance_to(hit)
					out = {"point": hit, "lines": [[a, hit], [b, hit]]}
	if best < INF:
		return out
	for i in anchors.size():
		var from: Vector2 = anchors[i]["pos"]
		for ray: Vector2 in rays[i]:
			var along := (point - from).dot(ray)
			if along < MIN_LENGTH_M:
				continue
			var spot := from + ray * along
			var off := point.distance_to(spot)
			if off < best and (anchors.size() == 1 or off < catch_m and not _acute(spot, anchors)):
				best = off
				out = {"point": spot, "lines": [[from, spot]]}
	return out


## The directions a road may leave `anchor` in. Without a legal one, all of them.
static func directions(anchor: Dictionary, step_deg: float) -> Array[Vector2]:
	var roads: Array = anchor.get("roads", [])
	var all: Array[Vector2] = []
	var legal: Array[Vector2] = []
	for base: Vector2 in [Vector2.RIGHT] + roads:
		for k in roundi(360.0 / step_deg):
			var ray := base.rotated(deg_to_rad(step_deg) * k)
			if all.any(func(other: Vector2) -> bool: return rad_to_deg(absf(other.angle_to(ray))) < SAME_DEG):
				continue
			all.append(ray)
			if roads.all(func(road: Vector2) -> bool: return rad_to_deg(absf(road.angle_to(ray))) >= MIN_JOIN_DEG - SAME_DEG):
				legal.append(ray)
	return all if legal.is_empty() else legal


## Where a clean direction out of `anchor`, or one clean to `line` itself, meets `line`
## nearest to `point`; null when none does within `reach_m`.
static func on_line(point: Vector2, anchor: Dictionary, line: PackedVector2Array, step_deg: float, reach_m: float) -> Variant:
	if step_deg <= 0.0:
		return null
	var best: Variant = null
	var from: Vector2 = anchor["pos"]
	for i in line.size() - 1:
		var rays := directions(anchor, step_deg)
		for k in roundi(360.0 / step_deg):
			rays.append(line[i].direction_to(line[i + 1]).rotated(deg_to_rad(step_deg) * k))
		for ray in rays:
			var hit: Variant = Geometry2D.segment_intersects_segment(from, from + ray * 2000.0, line[i], line[i + 1])
			if hit != null and point.distance_to(hit) < reach_m and from.distance_to(hit) >= MIN_LENGTH_M:
				reach_m = point.distance_to(hit)
				best = hit
	return best


static func _crossing(a: Vector2, u: Vector2, b: Vector2, v: Vector2) -> Variant:
	var turn := u.cross(v)
	if absf(turn) < 0.0001:
		return null
	var along := (b - a).cross(v) / turn
	return a + u * along if along >= MIN_LENGTH_M and (b - a).cross(u) / turn >= MIN_LENGTH_M else null


static func _acute(at: Vector2, anchors: Array) -> bool:
	for i in anchors.size():
		for j in range(i + 1, anchors.size()):
			var angle := ((anchors[i]["pos"] as Vector2) - at).angle_to((anchors[j]["pos"] as Vector2) - at)
			if rad_to_deg(absf(angle)) < MIN_JOIN_DEG - SAME_DEG:
				return true
	return false
