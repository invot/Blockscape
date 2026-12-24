class_name StreetSurfaceFixtures
extends RefCounted
## Real layout polygons and legacy rows shared by the display and headless gates.
const District := preload("res://tests/acceptance/road_building/rb0/district.gd")


static func rows() -> Dictionary:
	var out := District.district().get_section(&"roads")
	var street: Dictionary = out.segments[0].profile
	var path: Dictionary = out.segments[4].profile.duplicate()
	path.merge({"surface": String(PathSurfaces.GRAVEL), "sidewalk_l": 1.0, "sidewalk_r": 1.0}, true)
	_line(out, "private", Vector2(-18, 7.74), Vector2(-18, 28), path)
	out.segments[-1]["lot"] = "house_lot"
	# A skewed four-way, two offset T arms and an approach to an S.
	_line(out, "through", Vector2(-90, 72), Vector2(-48, 72), street)
	_line(out, "eastbound", Vector2(-48, 72), Vector2(-7, 72), street)
	_line(out, "up", Vector2(-48, 72), Vector2(-60, 44), street)
	_line(out, "down", Vector2(-48, 72), Vector2(-36, 100), street)
	_line(out, "offset", Vector2(-7, 72), Vector2(23, 72), street)
	_line(out, "north", Vector2(-7, 72), Vector2(-7, 44), street)
	_line(out, "south", Vector2(23, 72), Vector2(23, 100), street)
	_line(out, "bend", Vector2(23, 72), Vector2(103, 83), street)
	var samples := PackedVector3Array()
	for i in 81:
		var t := clampf((i - 15.0) / 50.0, 0.0, 1.0)
		samples.append(Vector3(23 + i, 0, 72 + 11 * smoothstep(0.0, 1.0, t)))
	out.segments[-1].points = samples
	var ring := PackedVector3Array()
	for i in 65:
		var angle := TAU * i / 64.0
		ring.append(Vector3(-60 + 24 * cos(angle), 0, -52 + 24 * sin(angle)))
	for i in 4:
		var a := ring[i * 16]
		var b := ring[((i + 1) * 16) % 64]
		_line(out, "ring%d" % i, Vector2(a.x, a.z), Vector2(b.x, b.z), street)
		out.segments[-1].points = ring.slice(i * 16, i * 16 + 17)
	return out


static func _line(out: Dictionary, id: String, a: Vector2, b: Vector2, profile: Dictionary) -> void:
	var endpoints: Array[String] = []
	for p: Vector2 in [a, b]:
		var key := "p_%d_%d" % [p.x, p.y]
		endpoints.append(key)
		if not out.nodes.any(func(row: Dictionary) -> bool: return row.id == key):
			out.nodes.append({"id": key, "pos": [p.x, 0, p.y]})
	out.segments.append({"id": id, "a": endpoints[0], "b": endpoints[1], "profile": profile,
		"points": PackedVector3Array([Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y)])})


static func site(x: float) -> Dictionary:
	var drive := {"kind": &"driveway", "controls": {"width_m": 4.0},
		"points": PackedVector2Array([Vector2(x, 7.8), Vector2(x, 11)])}
	var items: Array[Dictionary] = [{"kind": drive.kind, "world": SiteLayout.build(drive, {})}]
	for layout: Array in [[90, "left", -38.0], [45, "left", 14.0], [45, "right", 48.0]]:
		var row := {"kind": &"parking", "controls": {"stalls": 6, "angle": layout[0],
			"accessible": 1, "ev": 2, "hand": layout[1]}}
		var at := Vector2(layout[2], 17)
		items.append({"kind": row.kind, "world": SiteLayout.build(row, {"translation": at})})
	return {"items": items}


static func visible_top(mesh: ArrayMesh, point: Vector2) -> float:
	var faces := mesh.get_faces()
	var top := -INF
	var eye := Vector3(point.x, 15.0, point.y)
	for i in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(eye, Vector3.DOWN,
			faces[i], faces[i + 1], faces[i + 2])
		if hit != null:
			top = maxf(top, (hit as Vector3).y)
	return top
