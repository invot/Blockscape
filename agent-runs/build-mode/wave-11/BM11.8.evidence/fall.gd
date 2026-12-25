extends "res://tests/acceptance/landscape_smoke.gd"
## Every shape a road can have, in Main's rolling ground: scan for ground above the road, then pictures.
var net
var T
const RR := 0
func node(x, z, up := 0.0): return net.add_node(Vector3(x, T.get_height_at(x, z) + up, z)).id
func road(a, b, profile, mid := []):
	var p := PackedVector3Array()
	var from: Vector3 = net.get_road_node(a).position
	var to: Vector3 = net.get_road_node(b).position
	var plan := [Vector2(from.x, from.z)]
	plan.append_array(mid)
	plan.append(Vector2(to.x, to.z))
	for i in plan.size() - 1:
		var n := maxi(1, ceili(plan[i].distance_to(plan[i + 1]) / 2.0))
		for k in n:
			var q: Vector2 = plan[i].lerp(plan[i + 1], float(k) / n)
			p.append(Vector3(q.x, T.get_height_at(q.x, q.y), q.y))
	# a ramp of 1 in 14 from a raised end, as the drawn bridges have
	for i in p.size():
		var ground: float = p[i].y
		for e in [from, to]:
			var up: float = e.y - T.get_height_at(e.x, e.z)
			p[i].y = maxf(p[i].y, ground + up - Vector2(p[i].x - e.x, p[i].z - e.z).length() / 14.0)
	p[0] = from
	p.append(to)
	return net.add_segment(a, b, profile, p)
func arc(c: Vector2, r: float, a0: float, a1: float, n: int) -> Array:
	var out := []
	for i in range(1, n): out.append(c + Vector2.from_angle(deg_to_rad(lerpf(a0, a1, float(i) / n))) * r)
	return out
func _render() -> void:
	root.size = Vector2i(1200, 750)
	main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	T = root.get_node("TerrainService")
	await process_frame
	root.get_node("GameState").set_mode(4)
	root.get_node("EconomyManager").is_infinite_funds = true
	root.get_node("GameClock").set_speed(0)
	net = root.get_node("RoadService").get_network()
	var lib = net.get_parent().library
	var street = lib.get_profile(&"street")
	var avenue = lib.get_profile(&"avenue")
	var fall := 0.08
	for a in OS.get_cmdline_user_args(): if a.begins_with("--fall="): fall = float(a.trim_prefix("--fall=")) / 100.0
	var canvas = T.get_canvas()
	var size: int = canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(size * size)
	for z in size: for x in size: values[z * size + x] = 14.0 + canvas.pixel_to_world(x, z).x * fall
	canvas.set_height_region(Rect2i(0, 0, size, size), values)
	canvas.flush_all()
	var CS = root.get_node("CommandStack")
	var RC = load("res://systems/roads/RoadCommand.gd")
	for row in [[Vector2(-90, 0), Vector2(90, 0), street, 0.0], [Vector2(-30, 0), Vector2(-30, -60), street, 0.0], [Vector2(40, -55), Vector2(40, 60), street, 0.0],
			[Vector2(0, 0), Vector2(-45, 55), street, 0.0], [Vector2(90, 0), Vector2(125, 50), street, -10.0], [Vector2(-100, -80), Vector2(90, -80), avenue, 0.0]]:
		var e := []
		for q in 2: e.append(Vector3(row[q].x, T.get_height_at(row[q].x, row[q].y), row[q].y))
		var pl = net.plan_placement(net.get_nodes().filter(func(n): return row[3] != 0.0 and n.position.distance_to(e[0]) < 1.0).map(func(n): return n.id).front() if row[3] != 0.0 else &"", e[0], e[1], row[2], row[3] != 0.0, row[3])
		if not pl.ok or not CS.commit(RC.new(net, pl)): print("POKE no road ", pl.get("reason", ""))
	for i in 8: await process_frame
	var rr = net.get_parent()
	for s in net.get_segments(): print("SEG ", s.id, " ", s.get_start_position(), s.get_end_position(), " len %.2f" % s.get_length())
	var spots := {"t": Vector2(-30, 0), "slant": Vector2(0, 0), "short": Vector2(-15, 0), "east": Vector2(20, 0), "cross": Vector2(40, 0), "joint": Vector2(90, 0)}
	if OS.get_cmdline_user_args().has("--corner"):
		var cam := Camera3D.new()
		main.world_viewport.add_child(cam)
		cam.current = true
		cam.fov = 45
		for c in [[90, 2, 22], [-14, 4, 34], [47, 12, 14]]:
			var at := Vector3(c[0], T.get_surface_height_at(c[0], c[1]), c[1])
			cam.look_at_from_position(at + Vector3(0.3, 0.75, 0.65) * c[2], at)
			for i in 6: await RenderingServer.frame_post_draw
			main.world_viewport.get_texture().get_image().save_jpg("res://shots/f%d_%d.jpg" % [roundi(fall * 100), c[0]], 0.9)
		quit(0)
		return
	for key in spots:
		var bad := 0
		var worst := -9.0
		var at := Vector2.ZERO
		var hang := 0
		var deep := -9.0
		var rim := 0
		for x in range(-140, 141):
			for z in range(-140, 141):
				var p: Vector2 = spots[key] + Vector2(x, z) * 0.25
				var top = rr.ribbons.surface_height_at(p)
				if not is_finite(top): continue
				for d in [Vector2(0.25, 0), Vector2(-0.25, 0), Vector2(0, 0.25), Vector2(0, -0.25)]:
					if not is_finite(rr.ribbons.surface_height_at(p + d)):
						rim += 1
						var open: float = top - 0.25 - T.get_drawn_height_at(p.x + d.x, p.y + d.y)
						if open > 0.0: hang += 1
						deep = maxf(deep, open)
						break
				var over = T.get_drawn_height_at(p.x, p.y) - top
				if over > 0.0: bad += 1
				if over > 0.0 and key in ['t','joint','cross']: print('  AT %.2f %.2f over %.3f top %.2f grade %.2f' % [p.x, p.y, over, top, T.get_height_at(p.x, p.y)])
				if over > worst:
					worst = over
					at = p - spots[key]
		print("POKE %s %d worst %.3f at %s" % [key, bad, worst, at], "  HANG %d of %d worst %.3f" % [hang, rim, deep])
		if OS.get_cmdline_user_args().has("--why"):
			var w: Vector2 = spots[key] + at
			var relief = T.canvas.relief if "canvas" in T else T.get_canvas().relief
			var st: float = relief._step
			var q: Vector2i = Vector2i(((w + Vector2.ONE * relief._half) / st).floor())
			var fr: Vector2 = (w + Vector2.ONE * relief._half) / st - Vector2(q)
			print("  f ", fr)
			for k in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
				var wp: Vector2 = Vector2(q + k) * st - Vector2.ONE * relief._half
				print("  v ", wp, " grade %.3f lift %.3f bed %.3f top %.3f" % [relief._grade_of(q + k), relief._lift_of(q + k), relief.bed_vertex(q + k), rr.ribbons.surface_height_at(wp)])
			var line := ""
			for d in range(-8, 9): line += "%.3f " % rr.ribbons.surface_height_at(w + Vector2(d * 0.25, 0))
			print("  x ", line)
			line = ""
			for d in range(-8, 9): line += "%.3f " % rr.ribbons.surface_height_at(w + Vector2(0, d * 0.25))
			print("  z ", line)
	if OS.get_cmdline_user_args().has("--scan"):
		quit(0)
		return
	quit(0)
