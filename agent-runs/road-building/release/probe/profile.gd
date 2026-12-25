extends "release_base.gd"
## Release closure: memory and draw-call profiling, and the traffic tick.
##   profile.gd roads  -> 400-segment road network: draws, primitives, memory, rebuild, TrafficSim step
##   profile.gd town   -> 24-house district with traffic: draws, primitives, memory, frame cost at 1x and 3x

var _origin: StringName = &""
var _dest: StringName = &""
var _added := 0


func _profile(parking: int) -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"release_probe_parked" if parking != RoadProfile.Parking.NONE else &"release_probe_street"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = parking
	p.parking_r = RoadProfile.Parking.NONE
	p.sanitise()
	p.recompute_cost()
	return p


func _h(x: float, z: float) -> float:
	return TerrainService.get_height_at(x, z)


func _info(label: String, settle: bool = true) -> void:
	if settle:
		await drawn(2)
	else:
		await get_tree().process_frame
		await get_tree().process_frame
	var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var objects := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
	var video := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
	var tex := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
	var buf := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)
	print("RESULT stats | %s | draws %d prims %d objects %d | video %.1f MB texture %.1f MB buffer %.1f MB | static %.1f MB peak %.1f MB" % [
		label, draws, prims, objects, float(video) / 1048576.0, float(tex) / 1048576.0, float(buf) / 1048576.0,
		float(OS.get_static_memory_usage()) / 1048576.0, float(OS.get_static_memory_peak_usage()) / 1048576.0])
	check(draws > 0 and prims > 0, "%s: draws and primitives are counted" % label)
	check(video >= 0 and OS.get_static_memory_usage() > 0, "%s: memory is reported" % label)


func _stress(net: RoadNetwork) -> int:
	var cols := 20
	var rows := 20
	var spacing := 20.0
	var base := -190.0
	var plane: Array = []
	for z in rows:
		var row: Array = []
		for x in cols:
			var px := base + float(x) * spacing
			var pz := base + float(z) * spacing
			row.append(net.add_node(Vector3(px, _h(px, pz), pz)))
		plane.append(row)
	var shared := _profile(RoadProfile.Parking.NONE)
	var parked := _profile(RoadProfile.Parking.PARALLEL)
	var count := 0
	for z in rows:
		for x in cols - 1:
			var row: Array = plane[z]
			var a: RoadNode = row[x]
			var b: RoadNode = row[x + 1]
			var seg := net.add_segment(a.id, b.id, parked if (x + z) % 11 == 0 else shared)
			if seg == null:
				continue
			count += 1
			if (x + z) % 7 == 0:
				var k1 := Vector3(a.position.x + 6.0, _h(a.position.x + 6.0, a.position.z + 5.0), a.position.z + 5.0)
				var k2 := Vector3(a.position.x + 14.0, _h(a.position.x + 14.0, b.position.z - 5.0), b.position.z - 5.0)
				seg.set_authored(PackedVector3Array([a.position, k1, k2, b.position]))
				seg.is_curve = true
			if (x + z) % 17 == 0:
				seg.is_bridge = true
	for z in rows - 1:
		var top: RoadNode = plane[z][0]
		var bottom: RoadNode = plane[z + 1][0]
		if net.add_segment(top.id, bottom.id, shared) != null:
			count += 1
	var loop_a: RoadNode = plane[0][cols - 1]
	var loop_b: RoadNode = plane[rows - 1][cols - 1]
	if net.add_segment(loop_a.id, loop_b.id, shared) != null:
		count += 1
	_origin = (plane[0][0] as RoadNode).id
	_dest = (plane[rows - 1][cols - 1] as RoadNode).id
	return count


func _profile_roads() -> void:
	EconomyManager.set_balance_cents(900_000_000)
	await aim(Vector2(0, 0), 0.0, 60.0, 260.0)
	await frames(20)
	await _info("empty sandbox")
	await aim(Vector2(0, 0), 0.0, 75.0, 520.0)
	_added = _stress(net)
	EventBus.road_network_changed.emit()
	await frames(30)
	await get_tree().create_timer(1.5).timeout
	await frames(30)
	check(_added == 400, "the stress fixture added 400 segments: %d" % _added)
	check(net.get_segment_count() >= 400, "the live network holds the 400 segments: %d" % net.get_segment_count())
	await _info("400-segment road network, overview")
	quiet_window()
	await frames(10)
	await _info("400-segment road network, quiet", false)
	await time_path("400 segments overview", func(_t: float) -> void: pass, 120)
	await _info("400-segment road network, after timing", false)

	var graph := LaneGraph.new()
	var times: Array[float] = []
	for i in 5:
		var started := Time.get_ticks_usec()
		graph.build(net.get_nodes(), net.get_segments())
		times.append(float(Time.get_ticks_usec() - started) / 1000.0)
	times.sort()
	print("RESULT rebuild | 400 segments | median %.2f ms p95 %.2f ms edges %d" % [times[2], times[4], graph.get_edge_count()])
	check(graph.get_edge_count() >= 600, "the lane graph covers the 400 segments: %d edges" % graph.get_edge_count())

	var sim := TrafficSim.new()
	sim.setup(graph)
	var routed := sim.add_trip(_origin, _dest, 900.0)
	sim.settle()
	check(routed, "one trip routes through the stress network")
	var steps: Array[float] = []
	for i in 60:
		var started := Time.get_ticks_usec()
		sim.step()
		steps.append(float(Time.get_ticks_usec() - started) / 1000.0)
	steps.sort()
	print("RESULT traffic | 400 segments | TrafficSim step median %.3f ms p95 %.3f ms over 60 steps" % [steps[30], steps[57]])
	check(steps[57] < 100.0, "a traffic step stays under a generous 100 ms: %.3f ms" % steps[57])


func _profile_town() -> void:
	await town(24)
	check(lane.registry.get_all().size() == 24, "24 houses stand: %d" % lane.registry.get_all().size())
	await aim(Vector2(0, 100), 25.0, 52.0, 170.0)
	await frames(30)
	await _info("24-house district day")
	var traffic := main.find_child("RoadTraffic", true, false)
	if traffic != null:
		var counts: Variant = traffic.call("get_vehicle_counts")
		print("RESULT traffic | 24-house district | %s" % str(counts))
	else:
		check(false, "the RoadTraffic node is in the district")
	quiet_window()
	await frames(10)
	await _info("24-house district quiet", false)
	GameClock.set_speed(1)
	await time_path("24-house district, normal play (1x)", func(_t: float) -> void: pass, 120)
	GameClock.set_speed(3)
	await time_path("24-house district, fast play (3x)", func(_t: float) -> void: pass, 120)
	await _info("24-house district after fast play", false)


func run() -> void:
	await begin()
	var mode_text := arg(2, "roads")
	if mode_text == "town":
		await _profile_town()
	else:
		await _profile_roads()
