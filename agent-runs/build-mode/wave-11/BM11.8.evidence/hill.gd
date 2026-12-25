extends "res://agent-runs/build-mode/wave-11/BM11.6.evidence/probe/ui.gd"
var cam: Camera3D
func run() -> void:
	await begin()
	var canvas := TerrainService.get_canvas()
	var n := canvas.get_resolution()
	var v := PackedFloat32Array()
	v.resize(n * n)
	for z in n:
		for x in n:
			var p := canvas.pixel_to_world(x, z)
			v[z * n + x] = 6.0 + 2.6 * sin(p.x * 0.05) + 2.2 * cos(p.y * 0.06 + p.x * 0.01)
	canvas.set_height_region(Rect2i(0, 0, n, n), v)
	await frames(10)
	var profile := RoadProfileLibrary.new().get_profile(&"street")
	var c := net.add_node(Vector3(20, TerrainService.get_height_at(20, 10), 10)).id
	for far: Vector2 in [Vector2(75, 14), Vector2(-40, 6), Vector2(16, 62), Vector2(24, -45)]:
		var other := net.add_node(Vector3(far.x, TerrainService.get_height_at(far.x, far.y), far.y)).id
		var pts := PackedVector3Array()
		for i in 21:
			var p := Vector2(20, 10).lerp(far, i / 20.0)
			pts.append(Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y))
		net.add_segment(c, other, profile, pts)
	net.notify_network_changed()
	await frames(30)
	var root: RoadRoot = net.get_parent()
	var pick := []
	for s in net.get_segments():
		if s.start_node_id != c: continue
		for at: float in [17.0, 24.0, 32.0]:
			for side: int in [-1, 1]:
				var y: float = DrivewayCurbPlan._sample_frame(s, at, RoadRoot.ground_sampler()).position.y
				var line: Dictionary = root.ribbons.heights._segment(s.id)
				var k: float = (at - line.start) / line.step
				pick.append([y - line.tops[roundi(k)], s, at, side])
	print("RESULT lifts ", pick.map(func(r): return "%s@%d:%.2f" % [r[1].id, r[2], -r[0]] if r[3] > 0 else ""))
	pick = pick.filter(func(r): return r[2] == 24.0)
	pick.sort_custom(func(a, b):
		var f := func(r) -> float:
			var q: Vector3 = r[1].sample_point(24.0) + r[1].sample_tangent(24.0).cross(Vector3.UP).normalized() * r[3] * 9.0
			return TerrainService.get_height_at(q.x, q.z)
		return String(a[1].id) < String(b[1].id) if a[1].id != b[1].id else f.call(a) < f.call(b))
	hud.visible = false
	var walk := PathPlan.stroke(net, {"grips": PackedVector2Array([Vector2(26, 19), Vector2(50, 24)]), "surface": PathSurfaces.CONCRETE, "width": 1.8, "curved": false})
	print("RESULT path ", walk.ok, " ", walk.get("reason"), " ", CommandStack.commit(RoadCommand.new(net, walk)) if walk.ok else false)
	await frames(30)
	var used := {}
	var shown := 0
	for row: Array in pick:
		var s: RoadSegment = row[1]
		if used.has(s.id) or shown == 3: continue
		used[s.id] = true
		var q := s.sample_point(row[2])
		var out3: Vector3 = s.sample_tangent(row[2]).cross(Vector3.UP).normalized() * row[3]
		var out := Vector2(out3.x, out3.z)
		var edge := Vector2(q.x, q.z) + out * profile.get_total_width() * 0.5
		var got := RoadService.prepare_driveway_connection({"segment_id": s.id, "side": row[3], "point": edge, "approach": out, "width_m": 4.0, "curb_plan_id": StringName("hill%d" % shown)})
		if not got.ok or not RoadService.apply_curb_plan(got.plan).ok:
			print("RESULT refused ", got.get("reason"))
			continue
		await frames(40)
		var drive := {"kind": &"driveway", "controls": {"width_m": 4.0}, "points": PackedVector2Array([edge, edge + out * 10.0])}
		var pad := {"kind": &"parking", "controls": {"stalls": 3, "angle": 90}}
		var mesh := MeshInstance3D.new()
		mesh.mesh = load("res://systems/building_editor/features/site/SitePreview.gd").build_mesh({"items": [{"kind": drive.kind, "world": SiteLayout.build(drive, {})}]})
		root.add_child(mesh)
		var car := MeshInstance3D.new()
		car.mesh = RoadRoot.RoadTraffic.Vehicles.mesh(3 + shown)
		root.add_child(car)
		var mid := edge + out * 0.4
		var f := TerrainService.get_surface_height_at((mid - out * 1.4).x, (mid - out * 1.4).y)
		var b := TerrainService.get_surface_height_at((mid + out * 1.4).x, (mid + out * 1.4).y)
		car.look_at_from_position(Vector3(mid.x, (f + b) * 0.5, mid.y), Vector3(mid.x - out.x * 1.4, (f + b) * 0.5 + (f - b) * 0.5, mid.y - out.y * 1.4))
		var row2 := ""
		var street := root.get_node("RoadMeshes/" + String(s.id)) as MeshInstance3D
		var space := street.mesh.get_faces()
		for d in range(12, 36):
			var p := Vector2(q.x, q.z) + out * d * 0.25
			var top := -INF
			for i in range(0, space.size(), 3):
				var hit = Geometry3D.ray_intersects_triangle(Vector3(p.x, 60, p.y), Vector3.DOWN, space[i], space[i + 1], space[i + 2])
				if hit != null: top = maxf(top, hit.y)
			row2 += "%.2f/%.2f/%.2f " % [top, TerrainService.get_surface_height_at(p.x, p.y), TerrainService.get_drawn_height_at(p.x, p.y)]
		print("RESULT gap %.2f mesh/walk/ground " % row[0], row2)
		var eye := edge + out * 9.0 + Vector2(-out.y, out.x) * 9.0
		var ey := maxf(TerrainService.get_height_at(eye.x, eye.y), car.position.y) + 3.2
		if cam == null:
			cam = Camera3D.new()
			cam.fov = 45
			main.get_node("%WorldViewport").add_child(cam)
			cam.make_current()
		cam.look_at_from_position(Vector3(eye.x, ey, eye.y), Vector3(edge.x, car.position.y - 0.2, edge.y))
		await frames(30)
		await shot("%s_hill%d" % [tag, shown])
		shown += 1
	for g in net.get_segments():
		print("RESULT seg ", g.id, " ", g.get_length(), " ", g.start_node_id, "-", g.end_node_id, " ", g.profile.is_path(), " ", root.ribbons.heights._segment(g.id).get("tops", PackedFloat32Array()).slice(0, 3), " y ", net.get_road_node(g.start_node_id).position, root.ribbons.heights.raise_at(g.start_node_id), " reach ", root.ribbons.heights._node(g.start_node_id).get("reach"))
	cam.look_at_from_position(Vector3(40, TerrainService.get_height_at(40, 34) + 9.0, 34), Vector3(34, TerrainService.get_height_at(34, 18), 16))
	await frames(30)
	await shot("%s_path" % tag)
