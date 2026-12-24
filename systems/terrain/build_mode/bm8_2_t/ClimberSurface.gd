class_name ClimberSurface
extends RefCounted
## BM8.2: the host of a climber laid out flat. Takes the surface rows of BM8.1 (GrowthSurfaces)
## as plain data and joins a surface with those its plant may go on to, such as the pergola
## above a trellis, into one plane. The first surface keeps its own u, v. Pure functions.
##
## Sheet: {key, cling, foot, panels: [{key, outline, box, square, out, back, frame, thickness,
##  open, level}], holes: [Rect2 | PackedVector2Array], battens: [PackedVector2Array of 2],
##  box: Rect2, stamp}. `out` turns the u, v of a panel's surface into a place on the sheet, `back` undoes
## it; `frame` takes (u, v, metres in front) into the space of the rows.

const MAX_PANELS := 4


## `rows` holds the surfaces the plant may continue on; without them it stays on its own.
static func lay_out(row: Dictionary, rows: Array = []) -> Dictionary:
	var sheet := {"key": String(row.get("key", "")), "cling": bool(row.get("cling", false)), "panels": [], "holes": [],
		"battens": [], "box": Rect2(), "foot": row.get("foot", PackedVector2Array()), "stamp": []}
	if row.is_empty():
		return sheet
	var by_key := {}
	for other: Dictionary in rows:
		by_key[String(other.get("key", ""))] = other
	var used := {String(row.get("key", "")): true}
	var todo: Array = [[row, Transform2D.IDENTITY]]
	while not todo.is_empty():
		var step: Array = todo.pop_front()
		var from: Dictionary = step[0]
		var turn: Transform2D = step[1]
		_add(sheet, from, turn)
		for link: Dictionary in from.get("next", []):
			var key := String(link.get("key", ""))
			if used.has(key) or not by_key.has(key) or used.size() >= MAX_PANELS:
				continue
			var fold: Variant = _fold(from, turn, link, by_key[key])
			if fold is Transform2D:
				used[key] = true
				todo.append([by_key[key], fold])
	return sheet


static func _add(sheet: Dictionary, row: Dictionary, turn: Transform2D) -> void:
	var size: Vector2 = row.get("size", Vector2.ZERO)
	var outline: PackedVector2Array = row.get("outline", PackedVector2Array())
	if outline.size() < 3:
		outline = PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
	outline = turn * outline
	var first := (sheet["panels"] as Array).is_empty()
	var whole := ProtectionMap.bounds_of(outline)
	sheet["box"] = whole if first else (sheet["box"] as Rect2).merge(whole)
	for panel: Dictionary in ClimberRules.panels_of(row):
		var frame: Transform3D = panel["frame"]
		(sheet["panels"] as Array).append({"key": String(row.get("key", "")), "outline": outline,
			"box": (turn * (panel["rect"] as Rect2)).intersection(whole), "square": square(outline),
			"out": turn, "back": turn.affine_inverse(), "frame": frame, "thickness": float(row.get("thickness", 0.0)),
			"level": absf(frame.basis.y.y) < 0.5, "open": not bool(row.get("cling", false))})
	for hole: Variant in row.get("clear", []):
		var points: PackedVector2Array = hole.get("points", PackedVector2Array()) if hole is Dictionary else hole
		if points.size() < 3:
			continue
		points = turn * points
		# Upright rectangles stay rectangles: they are nearly all there is, and far quicker.
		(sheet["holes"] as Array).append(ProtectionMap.bounds_of(points) if square(points) else points)
	var bars: PackedVector2Array = turn * (row.get("supports", PackedVector2Array()) as PackedVector2Array)
	for i in range(0, bars.size() - 1, 2):
		(sheet["battens"] as Array).append(PackedVector2Array([bars[i], bars[i + 1]]))
	(sheet["stamp"] as Array).append_array([row.get("key", ""), row.get("stamp", 0), turn])


## Unfold the next surface over the edge it shares with this one.
static func _fold(from: Dictionary, turn: Transform2D, link: Dictionary, to: Dictionary) -> Variant:
	var a: Vector2 = link["from"]
	var b: Vector2 = link["to"]
	if a.distance_to(b) < 0.1:
		return null
	var p := uv_of(to, ClimberRules.at_uv(from, a))
	var q := uv_of(to, ClimberRules.at_uv(from, b))
	if p.distance_to(q) < 0.1:
		return null
	var here := turn * a
	var edge := (turn * b - here).normalized()
	var over := edge.orthogonal()
	if (turn * _middle(from) - here).dot(over) > 0.0:
		over = -over # away from this surface
	var along := (q - p).normalized()
	var inner := along.orthogonal()
	if (_middle(to) - p).dot(inner) < 0.0:
		inner = -inner
	# u, v of the other surface: p + along * s + inner * t becomes here + edge * s + over * t.
	var x := edge * along.x + over * inner.x
	var y := edge * along.y + over * inner.y
	return Transform2D(x, y, here - x * p.x - y * p.y)


static func _middle(row: Dictionary) -> Vector2:
	return (row.get("size", Vector2.ONE) as Vector2) * 0.5


static func uv_of(row: Dictionary, point: Vector3) -> Vector2:
	var frame: Transform3D = ClimberRules.panels_of(row)[0]["frame"]
	return Vector2((point - frame.origin).dot(frame.basis.x), (point - frame.origin).dot(frame.basis.y))


static func square(points: PackedVector2Array) -> bool:
	if points.size() != 4:
		return false
	var box := ProtectionMap.bounds_of(points)
	for corner in points:
		if not (is_equal_approx(corner.x, box.position.x) or is_equal_approx(corner.x, box.end.x)) \
				or not (is_equal_approx(corner.y, box.position.y) or is_equal_approx(corner.y, box.end.y)):
			return false
	return true


# --- places on a sheet -------------------------------------------------------------


static func holds(sheet: Dictionary, place: Vector2) -> bool:
	for panel: Dictionary in sheet["panels"]:
		if (panel["box"] as Rect2).grow(0.001).has_point(place) and (panel["square"] or Geometry2D.is_point_in_polygon(place, panel["outline"])):
			return true
	return false


## Metres to the nearest opening, 0 inside one.
static func gap(sheet: Dictionary, place: Vector2) -> float:
	var nearest := 1.0e9
	for hole: Variant in sheet["holes"]:
		if hole is Rect2:
			var box: Rect2 = hole
			nearest = minf(nearest, Vector2(maxf(maxf(box.position.x - place.x, place.x - box.end.x), 0.0),
				maxf(maxf(box.position.y - place.y, place.y - box.end.y), 0.0)).length())
		elif Geometry2D.is_point_in_polygon(place, hole):
			return 0.0
		else:
			nearest = minf(nearest, ProtectionMap.edge_distance(hole, place, true))
	return nearest


static func panel_at(sheet: Dictionary, place: Vector2) -> Dictionary:
	var best := {}
	var nearest := 1.0e9
	for panel: Dictionary in sheet["panels"]:
		var box: Rect2 = panel["box"]
		var away := place.distance_squared_to(place.clamp(box.position, box.end))
		if away < nearest:
			nearest = away
			best = panel
			if away == 0.0:
				break
	return best


## The point `off` metres in front of a place, in the space of the rows.
static func point(sheet: Dictionary, place: Vector2, off := 0.0) -> Vector3:
	var panel := panel_at(sheet, place)
	if panel.is_empty():
		return Vector3.ZERO
	var uv: Vector2 = (panel["back"] as Transform2D) * place
	return (panel["frame"] as Transform3D) * Vector3(uv.x, uv.y, off)


## Where u, v of one of the joined surfaces lies on the sheet, INF when it is not part of it.
static func place_of(sheet: Dictionary, key: String, uv: Vector2) -> Vector2:
	for panel: Dictionary in sheet["panels"]:
		if panel["key"] == key:
			return (panel["out"] as Transform2D) * uv
	return Vector2.INF


## Height of the foot of the first surface at `u`: where a root goes into the ground.
static func foot_at(sheet: Dictionary, u: float) -> float:
	var foot: PackedVector2Array = sheet["foot"]
	for i in range(1, foot.size()):
		if u <= foot[i].x:
			var run := foot[i].x - foot[i - 1].x
			return lerpf(foot[i - 1].y, foot[i].y, clampf((u - foot[i - 1].x) / run, 0.0, 1.0)) if run > 0.0 else foot[i].y
	return foot[-1].y if not foot.is_empty() else 0.0
