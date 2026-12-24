class_name PlatformWays
extends RefCounted
## Build mode BM7.1: where one stands and walks on porches, decks and patios, and the way from
## the lawn to the door behind them. Read only and free of the scene; world metres in and out.
## Ask on the main thread. The answers are plain values that a worker may keep.

const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")
const Site := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
## A place this near to a door means that door.
const NEAR_DOOR_M := 0.8
## Kept from rails and corners on the way.
const ROOM_M := 0.3
## An open edge higher than this is not stepped over.
const STEP_M := 0.35
const KEPT := 512

static var _known: Dictionary = {} ## hash of a design -> its rows in plan metres


## One row for every platform that stands; [] without any.
## {"id", "level" (0 is the ground floor),
##  "floors": [{"outline": PackedVector2Array, "y"}], tiers, treads and the landing at the foot;
##      a ramp is {"outline", "y" (top), "y_end", "from": Vector2, "to": Vector2},
##  "rails": pairs of ends nobody walks through: rails, screens, drops of more than STEP_M and
##      the sides of steps,
##  "doors": [{"at", "normal" (out of the house), "y" (of the floor there), "open",
##      and when `open`: "foot": Vector3 on the lawn before the lowest step, "out": Vector2 away
##      from the platform there, "way": PackedVector3Array from the foot over steps and floor to
##      the door, "width"}],
##  "access": {} or {"kind": &"stair", &"ramp" or &"level", "top", "foot", "way": Vector2, "width", "foot_y"},
##  "gaps": [{"at": Vector2, "to_id"}]}
static func rows(blueprint: BuildingBlueprint, transform: Transform3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not Site.has_any(blueprint):
		return out
	var at := Site.place(transform, blueprint.footprint_centroid())
	for row: Dictionary in _solved(blueprint):
		out.append(_there(row, at))
	return out


## The row of `doors` for a door near a point, as PathDoors gives it; {} when no platform is there.
static func to_door(blueprint: BuildingBlueprint, transform: Transform3D, door: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var nearest := NEAR_DOOR_M
	for row in rows(blueprint, transform):
		for item: Dictionary in row["doors"]:
			var off := (item["at"] as Vector2).distance_to(door)
			if off < nearest:
				nearest = off
				best = item
	return best


## The height one stands at on the floors, steps and ramps, the lowest there is; NAN beside them.
static func floor_at(blueprint: BuildingBlueprint, transform: Transform3D, point: Vector2) -> float:
	if not Site.has_any(blueprint):
		return NAN
	var at := Site.place(transform, blueprint.footprint_centroid())
	var there := at.affine_inverse() * Vector3(point.x, 0.0, point.y)
	var here := Vector2(there.x, there.z)
	var out := INF
	for row: Dictionary in _solved(blueprint):
		for piece: Dictionary in row["floors"]:
			if (piece["rect"] as Rect2).grow(0.001).has_point(here):
				out = minf(out, _level(piece, here))
	return NAN if is_inf(out) else (at * Vector3(here.x, out, here.y)).y


static func _level(piece: Dictionary, point: Vector2) -> float:
	if not piece.has("y_end"):
		return piece["y"]
	var from: Vector2 = piece["from"]
	var run: Vector2 = (piece["to"] as Vector2) - from
	return lerpf(piece["y"], piece["y_end"], clampf((point - from).dot(run) / maxf(run.length_squared(), 0.0001), 0.0, 1.0))


# --- to the world -------------------------------------------------------------


static func _there(row: Dictionary, at: Transform3D) -> Dictionary:
	var out := {"id": row["id"], "level": row["level"], "rails": _points(row["rails"], at), "access": {}}
	var floors: Array[Dictionary] = []
	for piece: Dictionary in row["floors"]:
		var one := {"outline": _points(Layout.corners_of(piece["rect"]), at), "y": at.origin.y + float(piece["y"])}
		if piece.has("y_end"):
			one.merge({"y_end": at.origin.y + float(piece["y_end"]), "from": _point(piece["from"], at), "to": _point(piece["to"], at)})
		floors.append(one)
	out["floors"] = floors
	var doors: Array[Dictionary] = []
	for door: Dictionary in row["doors"]:
		var one := {"at": _point(door["at"], at), "normal": _way_to(door["normal"], at), "y": at.origin.y + float(door["y"]), "open": door["open"]}
		if door["open"]:
			one.merge({"foot": at * (door["foot"] as Vector3), "out": _way_to(door["out"], at), "way": at * (door["way"] as PackedVector3Array), "width": door["width"]})
		doors.append(one)
	out["doors"] = doors
	var access: Dictionary = row["access"]
	if not access.is_empty():
		out["access"] = {"kind": access["kind"], "top": _point(access["top"], at), "foot": _point(access["foot"], at),
			"way": _way_to(access["way"], at), "width": access["width"], "foot_y": at.origin.y + float(access["foot_y"])}
	var gaps: Array[Dictionary] = []
	for gap: Dictionary in row["gaps"]:
		gaps.append({"at": _point(gap["at"], at), "to_id": gap["to_id"]})
	out["gaps"] = gaps
	return out


static func _point(point: Vector2, at: Transform3D) -> Vector2:
	var there := at * Vector3(point.x, 0.0, point.y)
	return Vector2(there.x, there.z)


static func _way_to(way: Vector2, at: Transform3D) -> Vector2:
	var there := at.basis * Vector3(way.x, 0.0, way.y)
	return Vector2(there.x, there.z).normalized()


static func _points(points: PackedVector2Array, at: Transform3D) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in points:
		out.append(_point(point, at))
	return out


# --- in plan metres -----------------------------------------------------------


static func _solved(blueprint: BuildingBlueprint) -> Array[Dictionary]:
	var key := hash(blueprint.blocks)
	if not _known.has(key):
		if _known.size() >= KEPT:
			_known.erase(_known.keys()[0])
		_known[key] = of_plan(BlockPlan.from_dict(blueprint.blocks))
	return _known[key]


## Rows as above in plan metres; a floor has its `rect` instead of an outline.
static func of_plan(plan: BlockPlan) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if plan == null:
		return out
	var found: Array[Dictionary] = plan.platforms().filter(func(shape: Dictionary) -> bool:
		return shape["status"] != AttachmentRules.LOST and shape["type"] != "awning")
	var walked := _walked(found)
	for shape in found:
		var row := {"id": shape["id"], "level": shape["level"], "floors": [] as Array[Dictionary], "rails": _rails(plan, shape),
			"doors": [] as Array[Dictionary], "access": {}, "gaps": [] as Array[Dictionary]}
		for piece in Layout.pieces(shape):
			(row["floors"] as Array).append({"rect": piece["rect"], "y": Layout.tier_y(shape, piece["tier"])})
		var access: Dictionary = shape["access"]
		if access.has("edge"):
			var line := _profile(shape)
			row["access"] = {"kind": access["kind"], "top": Layout.edge_point(access["edge"], access["at"]), "way": Vector2(BlockPlan.DIRS[access["edge"]["dir"]]),
				"foot": Layout.edge_point(access["edge"], access["at"], -(line[-1].x + line[-2].x) * 0.5 if line.size() > 2 else -line[-1].x),
				"width": access["width"], "foot_y": line[-1].y}
			(row["floors"] as Array).append_array(_steps(shape))
		for gap: Dictionary in shape["gaps"]:
			var middle := (float(gap["from"]) + float(gap["to"])) * 0.5
			for piece in walked:
				if piece["id"] != shape["id"] and (piece["rect"] as Rect2).has_point(Layout.edge_point(gap["edge"], middle, -0.05)):
					(row["gaps"] as Array).append({"at": Layout.edge_point(gap["edge"], middle), "to_id": piece["id"]})
					break
		for door: Dictionary in shape["doors"]:
			var normal := Vector2(BlockPlan.DIRS[(door["key"] as Vector4i).w])
			var stand: Vector2 = (door["at"] as Vector2) + normal * minf(ROOM_M, float(shape["depth"]) * 0.5)
			var goal := _floor_of(walked, shape["id"], stand)
			var item := {"at": door["at"], "normal": normal, "y": shape["y"] if goal < 0 else walked[goal]["y"], "open": false}
			if goal >= 0:
				var way := _way(walked, goal, stand)
				if not way.is_empty():
					var line: PackedVector3Array = way["way"]
					line.append(Vector3(door["at"].x, item["y"], door["at"].y))
					way["way"] = line
					item.merge(way, true)
			(row["doors"] as Array).append(item)
		out.append(row)
	return out


## The pieces of floor one walks on, of all platforms together.
static func _walked(found: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for shape in found:
		for piece in Layout.pieces(shape):
			out.append({"rect": piece["rect"], "y": Layout.tier_y(shape, piece["tier"]), "id": shape["id"], "shape": shape})
	return out


static func _floor_of(walked: Array[Dictionary], id: int, point: Vector2) -> int:
	for i in walked.size():
		if walked[i]["id"] == id and (walked[i]["rect"] as Rect2).grow(0.001).has_point(point):
			return i
	return -1


## (metres out from the edge, height) of the way down, from the edge to the lawn.
static func _profile(shape: Dictionary) -> PackedVector2Array:
	var access: Dictionary = shape["access"]
	var y := Layout.tier_y(shape, access["edge"]["tier"])
	var foot := float(access.get("foot", 0.0))
	match access["kind"]:
		&"stair":
			var tread: float = access["tread_m"]
			var riser: float = access["riser_m"]
			var run := tread * (int(access["steps"]) - 1)
			var out := PackedVector2Array([Vector2(0.0, y)])
			if int(access["rests"]) > 0:
				var half := int(access["steps"]) / 2
				out.append(Vector2(tread * (half - 1), y - riser * half))
				out.append(Vector2(tread * half + Layout.REST, y - riser * half))
				run += Layout.REST
			out.append(Vector2(run, foot))
			out.append(Vector2(run + Layout.LANDING, foot))
			return out
		&"ramp":
			return PackedVector2Array([Vector2(0.0, y), Vector2(access["run_m"], foot), Vector2(float(access["run_m"]) + Layout.LANDING, foot)])
	return PackedVector2Array([Vector2(0.0, y), Vector2(0.6, minf(y, foot))])


## The treads and the landing, or the ramp.
static func _steps(shape: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var access: Dictionary = shape["access"]
	var edge: Dictionary = access["edge"]
	var half := float(access["width"]) * 0.5
	var at := float(access["at"])
	var strip := func(from: float, to: float) -> Rect2:
		var a := Layout.edge_point(edge, at - half, -from)
		return Rect2(a, Layout.edge_point(edge, at + half, -to) - a).abs()
	match access["kind"]:
		&"stair":
			var steps := int(access["steps"])
			var rest := steps / 2 if int(access["rests"]) > 0 else -1
			var y := Layout.tier_y(shape, edge["tier"])
			var run := 0.0
			for i in range(1, steps + 1):
				var deep := float(access["tread_m"]) + (Layout.REST if i == rest else 0.0)
				if i == steps:
					deep = Layout.LANDING
				out.append({"rect": strip.call(run, run + deep), "y": y - float(access["riser_m"]) * i})
				run += deep
		&"ramp":
			var run: float = access["run_m"]
			out.append({"rect": strip.call(0.0, run), "y": Layout.tier_y(shape, edge["tier"]), "y_end": float(access["foot"]),
				"from": Layout.edge_point(edge, at), "to": Layout.edge_point(edge, at, -run)})
			out.append({"rect": strip.call(run, run + Layout.LANDING), "y": float(access["foot"])})
	return out


static func _rails(plan: BlockPlan, shape: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	var open: Array[Array] = []
	var access: Dictionary = shape["access"]
	if access.has("edge"):
		var half := float(access["width"]) * 0.5
		var at := float(access["at"])
		open.append([access["edge"], Vector2(at - half, at + half)])
		var line := _profile(shape)
		if access["kind"] != &"level" and line[0].y - line[-1].y > STEP_M:
			for side: float in [at - half, at + half]:
				out.append(Layout.edge_point(access["edge"], side))
				out.append(Layout.edge_point(access["edge"], side, -line[-2].x))
	for gap: Dictionary in shape["gaps"]:
		open.append([gap["edge"], Vector2(gap["from"], gap["to"])])
	var screened: bool = str(Layout.Rules.param(shape["row"], "screen")) != "none"
	for edge: Dictionary in shape["edges"]:
		if edge["wall"] or int(edge["next"]) >= 0:
			continue
		var beyond := Layout.edge_point(edge, (float(edge["from"]) + float(edge["to"])) * 0.5, -0.2)
		var y := Layout.tier_y(shape, edge["tier"])
		var closed := screened or y - Layout.below(plan, beyond, y) > STEP_M \
			or (shape["rails"] as Array).any(func(rail: Dictionary) -> bool: return rail["edge"] == edge)
		if not closed:
			continue
		var gaps: Array[Vector2] = []
		for row in open:
			if row[0] == edge:
				gaps.append(row[1])
		for part in Layout.without(Vector2(edge["from"], edge["to"]), gaps):
			out.append(Layout.edge_point(edge, part.x))
			out.append(Layout.edge_point(edge, part.y))
	return out


# --- the way ------------------------------------------------------------------


## The shortest way from any steps to `stand` on piece `goal`, over floors that meet.
static func _way(walked: Array[Dictionary], goal: int, stand: Vector2) -> Dictionary:
	var before := {goal: -1}
	var length := {goal: 0.0}
	var spot := {goal: stand}
	var open: Array[int] = [goal]
	var first := -1
	var shortest := INF
	while not open.is_empty():
		open.sort_custom(func(a: int, b: int) -> bool: return length[a] > length[b])
		var at: int = open.pop_back()
		var down: Dictionary = walked[at]["shape"]["access"]
		if down.has("edge"):
			var top := Layout.edge_point(down["edge"], down["at"], 0.02)
			var whole := float(length[at]) + (spot[at] as Vector2).distance_to(top)
			if whole < shortest and (walked[at]["rect"] as Rect2).grow(0.001).has_point(top):
				shortest = whole
				first = at
		for next in walked.size():
			var gap := _crossing(walked[at], walked[next]) if next != at else ([] as Array[Vector2])
			if gap.is_empty():
				continue
			var through := Geometry2D.get_closest_point_to_segment(spot[at], gap[0], gap[1])
			var far := float(length[at]) + (spot[at] as Vector2).distance_to(through)
			if not length.has(next) or far < float(length[next]) - 0.001:
				length[next] = far
				before[next] = at
				spot[next] = through
				if not next in open:
					open.append(next)
	if first < 0:
		return {}
	var shape: Dictionary = walked[first]["shape"]
	var access: Dictionary = shape["access"]
	var edge: Dictionary = access["edge"]
	var out := PackedVector3Array()
	for stop in _profile(shape):
		var point := Layout.edge_point(edge, access["at"], -stop.x)
		out.append(Vector3(point.x, stop.y, point.y))
	out.reverse()
	# Over the floors: the crossings, without those that a straight line makes needless.
	var inside := Layout.edge_point(edge, access["at"], minf(ROOM_M, float(shape["depth"]) * 0.5))
	var stops: Array[Vector3] = [Vector3(inside.x, walked[first]["y"], inside.y)]
	var here := first
	while int(before[here]) >= 0:
		var next: int = before[here]
		var point: Vector2 = spot[here]
		stops.append(Vector3(point.x, walked[here]["y"], point.y))
		if absf(float(walked[here]["y"]) - float(walked[next]["y"])) > 0.01:
			stops.append(Vector3(point.x, walked[next]["y"], point.y))
		here = next
	stops.append(Vector3(stand.x, walked[goal]["y"], stand.y))
	var i := 0
	while i < stops.size():
		out.append(stops[i])
		var next := i + 1
		for k in range(stops.size() - 1, i + 1, -1):
			if _is_free(walked, stops[i], stops[k]):
				next = k
				break
		i = next
	return {"open": true, "foot": out[0], "out": Vector2(BlockPlan.DIRS[edge["dir"]]), "way": out, "width": access["width"]}


## Where one steps from one piece of floor onto the other: [end, end], or [].
static func _crossing(a: Dictionary, b: Dictionary) -> Array[Vector2]:
	var one: Rect2 = a["rect"]
	var two: Rect2 = b["rect"]
	for axis in 2:
		var line := INF
		if absf(one.end[axis] - two.position[axis]) < 0.03:
			line = one.end[axis]
		elif absf(two.end[axis] - one.position[axis]) < 0.03:
			line = one.position[axis]
		if is_inf(line):
			continue
		var from := maxf(one.position[1 - axis], two.position[1 - axis])
		var to := minf(one.end[1 - axis], two.end[1 - axis])
		if a["id"] != b["id"]:
			# Between two platforms only where the rail is open.
			var opening := Vector2.ZERO
			for side: Dictionary in [a, b]:
				for gap: Dictionary in side["shape"]["gaps"]:
					var edge: Dictionary = gap["edge"]
					if int(edge["dir"]) % 2 == 1 - axis and absf(float(edge["line"]) - line) < 0.03:
						var part := Vector2(maxf(from, gap["from"]), minf(to, gap["to"]))
						if part.y - part.x > opening.y - opening.x:
							opening = part
			from = opening.x
			to = opening.y
		if to - from < 0.05:
			continue
		var room := minf(ROOM_M, (to - from) * 0.4)
		var out: Array[Vector2] = [Vector2(line, line), Vector2(line, line)]
		out[0][1 - axis] = from + room
		out[1][1 - axis] = to - room
		return out
	return []


## Whether the straight line between two places stays on one level of floor.
static func _is_free(walked: Array[Dictionary], a: Vector3, b: Vector3) -> bool:
	if absf(a.y - b.y) > 0.01:
		return false
	var from := Vector2(a.x, a.z)
	var to := Vector2(b.x, b.z)
	var side := (to - from).normalized().orthogonal() * 0.2
	var parts := ceili(from.distance_to(to) / 0.15)
	for i in range(1, parts):
		var at := from.lerp(to, float(i) / parts)
		for point: Vector2 in [at - side, at + side]:
			if not walked.any(func(piece: Dictionary) -> bool:
					return absf(float(piece["y"]) - a.y) < 0.01 and (piece["rect"] as Rect2).grow(0.001).has_point(point)):
				return false
	return true
