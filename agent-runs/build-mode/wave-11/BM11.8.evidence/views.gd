extends "res://tests/acceptance/landscape_smoke.gd"
## Every shape a road can have, in Main's rolling ground: scan for ground above the road, then pictures.
var net
var T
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
	var one = street.copy()
	one.one_way = 1
	one.lane_fwd = 2
	one.parking_l = 0
	one.sanitise()
	var wide = street.copy()
	wide.lane_fwd = 2
	wide.sanitise()
	# skew junction, five arms
	var c = node(-60, -60)
	for a in [0.0, 52.0, 130.0, 180.0, 250.0]:
		var q := Vector2(-60, -60) + Vector2.from_angle(deg_to_rad(a)) * 55.0
		road(c, node(q.x, q.y), avenue if a in [0.0, 180.0] else street)
	# curve and ring
	road(node(30, -120), node(85, -65), street, arc(Vector2(30, -65), 55, -90, 0, 14))
	var ring := []
	for a in 4: ring.append(node(130 + 24 * cos(a * PI / 2), -110 + 24 * sin(a * PI / 2)))
	for a in 4: road(ring[a], ring[(a + 1) % 4], street, arc(Vector2(130, -110), 24, a * 90, a * 90 + 90, 9))
	# roundabout
	var r = node(60, 20)
	for q in [Vector2(120, 25), Vector2(60, 80), Vector2(5, 20), Vector2(62, -40)]: road(r, node(q.x, q.y), street)
	net.get_road_node(r).junction = {"preset": "roundabout", "roundabout": true, "ring_radius_m": 11.0, "stop_line_m": 4.0, "phases": [], "manual_turns": {}}
	# one-way into two-way, and a lane more
	var m = node(-90, 60)
	road(node(-150, 60), m, one)
	road(m, node(-30, 60), wide)
	# bridge
	var b0 = node(-120, 120, 1.5)
	var b1 = node(-70, 120, 1.5)
	road(node(-170, 120), b0, street)
	var deck = net.add_segment(b0, b1, street)
	deck.is_bridge = true
	road(b1, node(-20, 122), street)
	# steepest place of the map for a crossing
	var best := Vector2(140, 100)
	var steep := 0.0
	for x in range(90, 160, 5):
		for z in range(80, 160, 5):
			var g := absf(T.get_height_at(x + 12, z) - T.get_height_at(x - 12, z)) + absf(T.get_height_at(x, z + 12) - T.get_height_at(x, z - 12))
			if g > steep:
				steep = g
				best = Vector2(x, z)
	print("steepest ", best, " ", steep / 24.0)
	var h = node(best.x, best.y)
	for d in [Vector2(38, 0), Vector2(-45, 0), Vector2(0, 38), Vector2(8, -45)]: road(h, node(best.x + d.x, best.y + d.y), street)
	net.notify_network_changed()
	for i in 8: await process_frame
	var rr = net.get_parent()
	if OS.get_cmdline_user_args().has("--apron"):
		var plan = load("res://systems/roads/DrivewayCurbPlan.gd")
		var hh = rr.ribbons.heights
		var n := 0
		var off := 0
		var most := 0.0
		for s in net.get_segments():
			if s.is_bridge: continue
			var e: Dictionary = hh._segment(s.id)
			for i in e.tops.size():
				var at: float = e.start + i * e.step
				if at < e.start + 3.0 or i > e.tops.size() - 8: continue
				var y: float = plan._sample_frame(s, at, load("res://systems/roads/RoadRoot.gd").ground_sampler()).position.y
				n += 1
				if absf(y - e.tops[i]) > 0.03: off += 1
				most = maxf(most, absf(y - e.tops[i]))
		print("POKE APRON %d of %d off by more than 3 cm, worst %.3f" % [off, n, most])
		quit(0)
		return
	var spots := {"skew": Vector2(-60, -60), "curve": Vector2(70, -105), "ring": Vector2(130, -110), "roundabout": Vector2(60, 20), "oneway": Vector2(-90, 60), "bridge": Vector2(-95, 120), "slope": best}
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
	var traffic = rr._traffic
	traffic._elapsed = 5.0
	traffic._process(0)
	for view in [["skew", -60, -60, 20, 50, 48], ["curve", 70, -100, -20, 50, 45], ["ring", 130, -110, 10, 55, 45], ["roundabout", 60, 20, 15, 48, 45],
			["oneway", -90, 60, 15, 45, 32], ["bridge", -70, 120, 30, 30, 26], ["bridge2", -120, 120, -30, 40, 26], ["slope", best.x, best.y, 30, 32, 42], ["slope2", best.x, best.y, 120, 14, 30],
			["deadend", -60 + 55, -60, 60, 35, 24], ["mouth", 60, 32, 20, 18, 10], ["kerb", best.x - 24, best.y, 15, 16, 9]]:
		main.camera.set_view(Vector3(view[1], T.get_height_at(view[1], view[2]), view[2]), view[3], view[4], view[5])
		for i in 5: await RenderingServer.frame_post_draw
		main.world_viewport.get_texture().get_image().save_jpg("res://shots/v_%s.jpg" % view[0], 0.9)
	quit(0)
