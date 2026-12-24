extends RefCounted
## Build mode BM8.1: the shape of every trellis of a block plan, worked out from its row and
## what it hangs on, so that a preview and the finished building are the same lattice.
## Deterministic and free of the scene, in plan metres.
##
## A shape has what the shapes of PlatformLayout have where callers look at any attachment
## ({id, row, type, kind, label, status, issues, cents, outlines, rects, ..}) and its own:
## {frame: x along it (left to right from in front), y up, z out; size, tall (the height that
## was set), room (the most there is), outline, holes: [{kind, points}], bars and laths:
## [a, b, ..] in u, v; posts: [{u, foot, top}]; ground: v of the ground or floor below;
## next: id of the pergola it reaches}.

const Rules := preload("res://systems/building_editor/build_mode/bm8_1_b/Trellises.gd")
const Marks := preload("res://systems/building_editor/build_mode/bm8_1_b/WallMarks.gd")
const Layout := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformLayout.gd")

const WALL_GAP := 0.13  ## clear of plinths, bands and corner boards
const EDGE_GAP := 0.12  ## in front of a floor's edge and its rails
const CLEAR := 0.05     ## between the ground and the lowest lath
const BURIED := 0.4
const POST := 0.07
const POST_SPACING := 2.0
const BAR := 0.045
const LATH := 0.028
const SHORTEST := 0.06
const LEAST_SHARE := 0.15
const ARCH_STEPS := 12
const CENTS_PER_M2 := 4_200
const POST_CENTS := 1_800


static func solve(plan: BlockPlan) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Variant in plan.attachments:
		if Rules.is_mine(row) and out.size() < Rules.Platforms.MOST:
			out.append(_shape(plan, row))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	return out


static func _blank(row: Dictionary) -> Dictionary:
	return {"id": int(row["id"]), "row": row, "type": Rules.TYPE, "kind": str(row["host"]["kind"]), "label": Rules.label_of(row),
		"status": AttachmentRules.LOST, "why": "", "dir": 0, "level": 0, "y": 0.0, "length": 0.0, "from": 0.0, "to": 0.0,
		"depth": Rules.DEPTH, "wraps": [0.0, 0.0], "rects": [] as Array[Rect2], "edges": [] as Array[Dictionary], "access": {},
		"outlines": [] as Array[PackedVector2Array], "issues": [] as Array[Dictionary], "cents": 0, "used": {}, "posts": [] as Array[Dictionary],
		"along": Vector3.LEFT, "out": Vector3.FORWARD, "frame": Transform3D.IDENTITY, "size": Vector2.ZERO, "tall": 0.0, "room": 0.0,
		"outline": PackedVector2Array(), "holes": [] as Array[Dictionary], "bars": PackedVector2Array(), "laths": PackedVector2Array(),
		"ground": 0.0, "next": 0}


static func _shape(plan: BlockPlan, row: Dictionary) -> Dictionary:
	var out := _blank(row)
	var holes: Array[Dictionary] = []
	match out["kind"]:
		AttachmentRules.WALL:
			holes = _on_wall(plan, out)
		AttachmentRules.ATTACHMENT:
			_on_platform(plan, out)
		AttachmentRules.GROUND:
			_on_ground(plan, out)
	if out["status"] != AttachmentRules.LOST:
		_lattice(out, holes)
	if out["status"] == AttachmentRules.LOST:
		var lost := AttachmentRules.lost_issue(row, out["label"])
		lost["reason"] = "The %s has nothing to hold it: its %s is gone or too short." % [str(out["label"]).to_lower(),
			"wall" if out["kind"] == AttachmentRules.WALL else "porch or deck"]
		if not str(out["why"]).is_empty():
			lost["reason"] = "The %s can't be built here. %s" % [str(out["label"]).to_lower(), out["why"]]
		out["issues"] = [lost] as Array[Dictionary]
		return out
	_finish(plan, out)
	return out


## Face a side of the plan: out of the wall, `along` from left to right as seen from there.
static func _face(shape: Dictionary, dir: int) -> void:
	var way := BlockPlan.DIRS[dir]
	shape["dir"] = dir
	shape["out"] = Vector3(way.x, 0.0, way.y)
	shape["along"] = Vector3.UP.cross(shape["out"])


## Stand it at `middle` with its lowest lath `y` high.
static func _stand(shape: Dictionary, middle: Vector2, y: float, width: float, height: float) -> void:
	var along: Vector3 = shape["along"]
	shape["size"] = Vector2(width, height)
	shape["y"] = y
	shape["frame"] = Transform3D(Basis(along, Vector3.UP, shape["out"]), Vector3(middle.x, y, middle.y) - along * width * 0.5)


static func _on_wall(plan: BlockPlan, out: Dictionary) -> Array[Dictionary]:
	var none: Array[Dictionary] = []
	var row: Dictionary = out["row"]
	var host: Dictionary = row["host"]
	var frame := plan.frame_of(int(host["sid"]))
	var dir := int(host["face"])
	if frame.is_empty() or int(host["storey"]) < 0 or int(host["storey"]) >= int(frame["floors"]):
		return none
	if plan.masses[int(frame["index"])]["shape"] == "tower":
		out["why"] = "A round tower has no straight wall to hold it."
		return none
	var length := BlockPlan.side_length(frame, dir)
	var fit := AttachmentRules.fit_on(row, length, Rules.LEAST, Rules.width_of(row))
	if fit["status"] == AttachmentRules.LOST:
		return none
	_face(out, dir)
	var width: float = fit["width_m"]
	var from := float(fit["at_m"]) - width * 0.5
	var level := int(frame["base"]) + int(host["storey"])
	var ground := plan.level_base(level)
	# It stands on the highest floor or ground in front of it.
	for floor in Marks.floors(plan, frame, dir):
		if minf(floor["to"], from + width) - maxf(floor["from"], from) > 0.1 and float(floor["y"]) > ground and float(floor["y"]) - ground < 1.2:
			ground = float(floor["y"])
	var top := plan.level_base(int(frame["base"]) + int(frame["floors"])) - 0.2
	var y := ground + maxf(Rules.lift_of(row), CLEAR)
	var tall := float(Rules.param(row, "height_m"))
	out.merge({"status": fit["status"], "level": level, "length": length, "from": from, "to": from + width, "room": top - y}, true)
	if top - y < 0.4:
		out["status"] = AttachmentRules.LOST
		out["why"] = "The wall is not high enough there."
		return none
	if tall > top - y + 0.005:
		tall = top - y
		out["status"] = AttachmentRules.MOVED
	out["tall"] = tall
	var line := Rules.Platforms.wall_line(frame, dir) + Layout.way_of(dir) * WALL_GAP
	var at := (float(frame["x"] if dir % 2 == 0 else frame["z"])) + from + width * 0.5
	_stand(out, Vector2(at, line) if dir % 2 == 0 else Vector2(line, at), y, width, tall)
	out["ground"] = ground - y
	var room := Rect2(from, y, width, tall)
	var holes: Array[Dictionary] = []
	for mark in Marks.of_wall(plan, frame, dir):
		var rect := (mark["rect"] as Rect2).intersection(room)
		if rect.size.x < 0.02 or rect.size.y < 0.02:
			continue
		rect = Rect2(rect.position - room.position, rect.size)
		if dir < 2:
			rect.position.x = width - rect.end.x
		holes.append({"kind": mark["kind"], "points": Layout.corners_of(rect)})
	return holes


static func _on_platform(plan: BlockPlan, out: Dictionary) -> void:
	var row: Dictionary = out["row"]
	var host: Dictionary = row["host"]
	var on := {}
	for shape in plan.platforms():
		if int(shape["id"]) == int(host["sid"]):
			on = shape
	if on.is_empty() or on["status"] == AttachmentRules.LOST or (on["rects"] as Array).is_empty() or on["type"] == "awning":
		return
	var dir := int(host["face"])
	var axis := dir % 2
	var rect: Rect2 = on["rects"][0]
	var length := rect.size[axis]
	var fit := AttachmentRules.fit_on(row, length, Rules.LEAST, Rules.width_of(row))
	if fit["status"] == AttachmentRules.LOST:
		return
	var width: float = fit["width_m"]
	var at := rect.position[axis] + float(fit["at_m"])
	var best := {}
	var most := -INF
	for edge in Layout.open_edges(on):
		if int(edge["dir"]) != dir:
			continue
		for run in Layout.closed_runs(on, edge):
			if run.y - run.x < Rules.LEAST:
				continue
			# The stretch that holds most of it, else the nearest one.
			var shared := minf(at + width * 0.5, run.y) - maxf(at - width * 0.5, run.x)
			if shared > most + 0.001:
				most = shared
				best = {"edge": edge, "run": run}
	if best.is_empty():
		out["why"] = "There is no open side left on it."
		return
	var run: Vector2 = best["run"]
	var edge: Dictionary = best["edge"]
	var wide := minf(width, run.y - run.x)
	var middle := clampf(at, run.x + wide * 0.5, run.y - wide * 0.5)
	var moved: bool = fit["status"] == AttachmentRules.MOVED or absf(wide - width) > 0.005 or absf(middle - at) > 0.005
	_face(out, dir)
	var floor := Layout.tier_y(on, edge["tier"])
	var lift := Rules.lift_of(row)
	var tall := float(Rules.param(row, "height_m"))
	var room: float = Rules.RANGES["height_m"][1]
	var cover := str(Layout.Rules.param(on["row"], "cover")) if on.has("eaves") else "none"
	if cover != "none":
		room = maxf(float(on["eaves"]) - floor - lift, 0.4)
		if tall > room + 0.005:
			tall = room
			moved = true
	var from := middle - wide * 0.5 - rect.position[axis]
	var bottom := floor + lift
	var ground := floor
	var spot := Layout.edge_point(edge, middle, -EDGE_GAP)
	if int(on["level"]) == 0 and on["kind"] != AttachmentRules.ROOF:
		var highest := -INF
		for i in 5:
			highest = maxf(highest, Layout.ground_at(plan, Layout.edge_point(edge, lerpf(middle - wide * 0.5, middle + wide * 0.5, i / 4.0), -EDGE_GAP)))
		if floor - highest < 1.6:
			# It stands in the bed in front of the floor.
			ground = highest
			if lift <= 0.0:
				bottom = minf(highest + CLEAR, floor)
	out.merge({"status": AttachmentRules.MOVED if moved else AttachmentRules.OK, "level": on["level"], "length": length, "from": from, "to": from + wide,
		"room": room, "tall": tall}, true)
	_stand(out, spot, bottom, wide, floor + lift + tall - bottom)
	out["ground"] = ground - bottom
	if cover == "pergola" and floor + lift + tall > float(on["eaves"]) - 0.35:
		out["next"] = int(on["id"])
	_posts(out, func(point: Vector2) -> float: return Layout.ground_at(plan, point) if ground < floor else floor - 0.02, ground < floor)


static func _on_ground(plan: BlockPlan, out: Dictionary) -> void:
	var row: Dictionary = out["row"]
	var host: Dictionary = row["host"]
	var turn := deg_to_rad(Rules.turn_of(row))
	var width := Rules.width_of(row)
	var tall := float(Rules.param(row, "height_m"))
	var middle := Vector2(float(host["x_m"]), float(host["z_m"]))
	out["dir"] = posmod(int(host.get("turn", 0)), 4)
	out["out"] = Vector3(sin(turn), 0.0, -cos(turn)).snapped(Vector3.ONE * 0.000001)
	out["along"] = Vector3.UP.cross(out["out"])
	var way := Vector2(out["along"].x, out["along"].z)
	var highest := -INF
	for i in 7:
		highest = maxf(highest, Layout.ground_at(plan, middle + way * width * (i / 6.0 - 0.5)))
	highest = snappedf(highest, AttachmentRules.SNAP_M)
	var bottom := highest + maxf(Rules.lift_of(row), CLEAR)
	out.merge({"status": AttachmentRules.OK, "length": width, "to": width, "tall": tall, "room": Rules.RANGES["height_m"][1]}, true)
	_stand(out, middle, bottom, width, tall)
	out["ground"] = highest - bottom
	_posts(out, func(point: Vector2) -> float: return Layout.ground_at(plan, point), true)
	var inside := false
	for i in 9:
		var point := middle + way * width * (i / 8.0 - 0.5)
		var cell := plan.cell_at(point)
		inside = inside or plan.has(Vector3i(cell.x, 0, cell.y))
	if inside:
		_block(out, &"no_room", "It stands in the house.", "Move it out into the garden, or put it on the wall.")
		return
	var a := middle - way * width * 0.5
	var b := middle + way * width * 0.5
	for front in Layout.ground_doors(plan, plan.auto_door()):
		if _crosses(a, b, (front["area"] as Rect2).grow(-0.05)):
			_block(out, &"blocked_access", "It stands in front of a door.", "Move it aside.")
			return
	for shape in plan.platforms():
		if shape["status"] == AttachmentRules.LOST:
			continue
		if (shape["access"] as Dictionary).has("area") and _crosses(a, b, (shape["access"]["area"] as Rect2).grow(-0.05)):
			_block(out, &"blocked_access", "It stands in the way of the steps.", "Move it aside.")
			return


static func _block(out: Dictionary, code: StringName, reason: String, remedy: String) -> void:
	(out["issues"] as Array).append({"code": code, "severity": AttachmentRules.BLOCKING, "target": out["id"], "reason": reason, "remedy": remedy})


static func _crosses(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	return rect.has_area() and (rect.has_point(a) or rect.has_point(b)
		or not Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a, b]), Layout.corners_of(rect)).is_empty())


## Posts at both ends and between, down into the ground or on the floor.
static func _posts(out: Dictionary, ground: Callable, buried: bool) -> void:
	var size: Vector2 = out["size"]
	var frame: Transform3D = out["frame"]
	var count := maxi(1, ceili((size.x - POST) / POST_SPACING))
	for i in count + 1:
		var u := lerpf(POST * 0.5, size.x - POST * 0.5, float(i) / count)
		var at := frame * Vector3(u, 0.0, 0.0)
		var foot: float = float(ground.call(Vector2(at.x, at.z))) - frame.origin.y
		(out["posts"] as Array).append({"u": u, "foot": minf(foot, 0.0) - (BURIED if buried else 0.0), "top": size.y})


# --- the lattice --------------------------------------------------------------


static func _outline(size: Vector2, pattern: String, top: String) -> PackedVector2Array:
	if pattern == "fan":
		var foot := minf(0.3, size.x * 0.4)
		return PackedVector2Array([Vector2(size.x * 0.5 - foot, 0), Vector2(size.x * 0.5 + foot, 0), size, Vector2(0, size.y)])
	if top != "arch":
		return PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
	var rise := minf(size.x * 0.5, size.y * 0.4)
	var out := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0)])
	for i in ARCH_STEPS + 1:
		var angle := PI * i / ARCH_STEPS
		out.append(Vector2(size.x * 0.5 * (1.0 + cos(angle)), size.y - rise + sin(angle) * rise))
	return out


static func _lines(size: Vector2, pattern: String, spacing: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	match pattern:
		"diagonal":
			var step := spacing * sqrt(2.0)
			var count := ceili((size.x + size.y) / step / 2.0)
			var middle := size.x * 0.5
			for i in range(-count, count + 1):
				# Both ways from the middle, so that a wider one only gets more of them.
				var at := middle + i * step
				out.append_array([Vector2(at - size.y * 0.5, 0), Vector2(at + size.y * 0.5, size.y)])
				out.append_array([Vector2(at + size.y * 0.5, 0), Vector2(at - size.y * 0.5, size.y)])
		"fan":
			var rays := clampi(roundi(size.x / spacing), 3, 24)
			var foot := minf(0.3, size.x * 0.4)
			for i in range(1, rays):
				var part := float(i) / rays * 2.0 - 1.0
				out.append_array([Vector2(size.x * 0.5 + part * foot, 0), Vector2(size.x * 0.5 * (1.0 + part), size.y)])
			var rungs := maxi(2, roundi(size.y / 0.5))
			for i in range(1, rungs):
				out.append_array([Vector2(0, size.y * i / rungs), Vector2(size.x, size.y * i / rungs)])
		_:
			var across := maxi(1, roundi(size.x / (spacing if pattern == "grid" else maxf(spacing * 3.0, 0.6))))
			var up := maxi(1, roundi(size.y / spacing))
			for i in range(1, across):
				out.append_array([Vector2(size.x * i / across, 0), Vector2(size.x * i / across, size.y)])
			for i in range(1, up):
				out.append_array([Vector2(0, size.y * i / up), Vector2(size.x, size.y * i / up)])
	return out


static func _lattice(out: Dictionary, holes: Array[Dictionary]) -> void:
	var row: Dictionary = out["row"]
	var size: Vector2 = out["size"]
	var pattern := str(Rules.param(row, "pattern"))
	var outline := _outline(size, pattern, str(Rules.param(row, "top")))
	out["outline"] = outline
	out["holes"] = holes
	var whole := 0.0
	var laths := PackedVector2Array()
	var lines := _lines(size, pattern, float(Rules.param(row, "spacing_m")))
	for i in range(0, lines.size(), 2):
		for piece in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([lines[i], lines[i + 1]]), outline):
			whole += piece[0].distance_to(piece[-1])
			_cut(laths, piece[0], piece[-1], holes)
	var left := 0.0
	for i in range(0, laths.size(), 2):
		left += laths[i].distance_to(laths[i + 1])
	var share := left / whole if whole > 0.0 else 0.0
	if share < LEAST_SHARE:
		out["status"] = AttachmentRules.LOST
		out["why"] = "Openings or another part take all of its place."
		return
	var bars := PackedVector2Array()
	for i in outline.size():
		var next := (i + 1) % outline.size()
		_cut(bars, outline[i], outline[next], holes)
	for hole in holes:
		# A frame round what is left out, where the lattice goes on beside it.
		var points: PackedVector2Array = hole["points"]
		var others := holes.filter(func(other: Dictionary) -> bool: return not is_same(other, hole))
		for i in points.size():
			for piece in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([points[i], points[(i + 1) % points.size()]]), _shrunk(size)):
				_cut(bars, piece[0], piece[-1], others)
	out["laths"] = laths
	out["bars"] = bars
	out["area"] = size.x * size.y * share
	out["cents"] = roundi(size.x * size.y * share * CENTS_PER_M2) + (out["posts"] as Array).size() * POST_CENTS


static func _shrunk(size: Vector2) -> PackedVector2Array:
	return Layout.corners_of(Rect2(Vector2.ZERO, size).grow(-0.01))


## Append what is left of a lath outside every hole.
static func _cut(into: PackedVector2Array, a: Vector2, b: Vector2, holes: Array) -> void:
	var pieces: Array[PackedVector2Array] = [PackedVector2Array([a, b])]
	for hole: Dictionary in holes:
		var left: Array[PackedVector2Array] = []
		for piece in pieces:
			left.append_array(Geometry2D.clip_polyline_with_polygon(piece, hole["points"]))
		pieces = left
	for piece in pieces:
		if piece.size() >= 2 and piece[0].distance_to(piece[-1]) >= SHORTEST:
			into.append(piece[0].snapped(Vector2.ONE * 0.0001))
			into.append(piece[-1].snapped(Vector2.ONE * 0.0001))


static func _finish(_plan: BlockPlan, out: Dictionary) -> void:
	var frame: Transform3D = out["frame"]
	var a := frame * Vector3(0, 0, 0.03)
	var b := frame * Vector3((out["size"] as Vector2).x, 0, 0.03)
	var c := b - (out["out"] as Vector3) * 0.1
	var d := a - (out["out"] as Vector3) * 0.1
	var points := PackedVector2Array([Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z), Vector2(d.x, d.z)])
	(out["outlines"] as Array).append(points)
	var box := Rect2(points[0], Vector2.ZERO)
	for point in points:
		box = box.expand(point)
	(out["rects"] as Array).append(box)
	var front := frame * Vector3((out["size"] as Vector2).x * 0.5, 0.0, -WALL_GAP)
	out["anchor"] = Vector2(front.x, front.z)
	out["used"] = {&"post": true, &"infill": true}
