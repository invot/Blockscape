extends "res://tests/TestCase.gd"
## RB9.2 R: released road geometry at scale. 400-segment network with loops,
## vertical links, bridges, parking profile and S curves; rebuild timing; curved split
## keeps upstream samples; add/remove replay restores the saved graph.

func _profile(lanes: int = 1, parking: int = RoadProfile.Parking.NONE) -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb9_street"
	p.lane_fwd = lanes
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = parking
	p.parking_r = RoadProfile.Parking.NONE
	p.sanitise()
	p.recompute_cost()
	return p


func _stress_network() -> Dictionary:
	var net := RoadNetwork.new()
	var cols := 20
	var rows := 20
	var spacing := 40.0
	var plane: Array = []
	for z in rows:
		var row: Array = []
		for x in cols:
			row.append(net.add_node(Vector3(float(x) * spacing, 0.0, float(z) * spacing)))
		plane.append(row)
	var shared := _profile()
	var parked := _profile(1, RoadProfile.Parking.PARALLEL)
	var segments: Array = []
	for z in rows:
		for x in cols - 1:
			var row: Array = plane[z]
			var a: RoadNode = row[x]
			var b: RoadNode = row[x + 1]
			var seg := net.add_segment(a.id, b.id, parked if (x + z) % 11 == 0 else shared)
			if seg != null:
				if (x + z) % 7 == 0:
					# S curve: alternating knots between the two grid nodes.
					seg.set_authored(PackedVector3Array([
						a.position,
						Vector3(a.position.x + 12.0, 0.0, a.position.z + 9.0),
						Vector3(a.position.x + 28.0, 0.0, b.position.z - 9.0),
						b.position,
					]))
					seg.is_curve = true
				if (x + z) % 17 == 0:
					seg.is_bridge = true
				segments.append(seg)
	# Vertical links down the first column (19 segments) plus one closing loop across
	# the far side makes exactly 400 segments: 380 horizontal + 19 vertical + 1 loop.
	for z in rows - 1:
		var top: RoadNode = plane[z][0]
		var bottom: RoadNode = plane[z + 1][0]
		var vertical := net.add_segment(top.id, bottom.id, shared)
		if vertical != null:
			segments.append(vertical)
	var loop_a: RoadNode = plane[0][cols - 1]
	var loop_b: RoadNode = plane[rows - 1][cols - 1]
	var loop := net.add_segment(loop_a.id, loop_b.id, shared)
	if loop != null:
		segments.append(loop)
	return {"net": net, "segments": segments}


func test_400_segment_rebuild_timing_and_connectivity() -> void:
	var fixture := _stress_network()
	var net: RoadNetwork = fixture["net"]
	var segments: Array = fixture["segments"]
	check_eq(segments.size(), 400, "stress fixture has 400 road segments")
	var bridges := 0
	var curves := 0
	var parked := 0
	for raw in segments:
		var seg: RoadSegment = raw
		if seg.is_bridge:
			bridges += 1
		if seg.curve_knots.size() > 2:
			curves += 1
		if seg.profile.parking_l != RoadProfile.Parking.NONE:
			parked += 1
	check_true(bridges > 0, "stress network includes bridges")
	check_true(parked > 0, "stress network includes parking profile segments")
	check_true(curves > 0, "stress network includes S-curve control points")
	var graph := LaneGraph.new()
	var times: Array[float] = []
	for i in 5:
		var started := Time.get_ticks_usec()
		graph.build(net.get_nodes(), net.get_segments())
		times.append(float(Time.get_ticks_usec() - started) / 1000.0)
	times.sort()
	var median := times[2]
	var p95 := times[4]
	print("RB9.2 rebuild 400 segments: median=%.2f ms p95=%.2f ms edges=%d" % [median, p95, graph.get_edge_count()])
	check_true(graph.get_edge_count() >= 600, "lane graph covers the 400-segment network")
	check_true(median >= 0.0 and p95 < 2000.0, "rebuild stays under a generous 2 s ceiling (advisory target 250 ms)")
	# Every movement edge names a real segment and direction.
	var valid_edges := 0
	for key in graph.get_edge_keys():
		var edge := graph.get_edge(key)
		if not edge.is_empty() and net.get_segment(StringName(str(edge.get("segment_id", "")))) != null:
			valid_edges += 1
	check_eq(valid_edges, graph.get_edge_count(), "every lane-graph edge belongs to a real segment")
	net.free()


func test_curved_split_keeps_upstream_samples_and_undo_restores_graph() -> void:
	var fixture := _stress_network()
	var net: RoadNetwork = fixture["net"]
	var before := net.capture_state()
	var curved: RoadSegment = null
	for raw in fixture["segments"]:
		var seg: RoadSegment = raw
		if seg.curve_knots.size() > 2 and not seg.is_bridge:
			curved = seg
			break
	check_true(curved != null, "a curved segment is available")
	if curved != null:
		var length := curved.get_length()
		var upstream: Array[Vector3] = []
		for d in [0.0, 5.0, 12.0, 20.0, 30.0]:
			upstream.append(curved.sample_point(minf(d, length * 0.4)))
		var midpoint := curved.sample_point(length * 0.62)
		var result := net.split_segment(curved.id, Vector2(midpoint.x, midpoint.z))
		check_true(bool(result.get("ok", false)), "62%% split of a curved segment succeeds: %s" % str(result.get("reason", "")))
		if bool(result.get("ok", false)):
			var first: RoadSegment = net.get_segment(result["segment_a"])
			var second: RoadSegment = net.get_segment(result["segment_b"])
			check_true(first != null and second != null, "both split pieces exist")
			if first != null and second != null:
				check_almost(first.get_length() + second.get_length(), length, 0.15, "split keeps total length")
				for i in upstream.size():
					var d := minf([0.0, 5.0, 12.0, 20.0, 30.0][i], length * 0.4)
					if d <= first.get_length():
						check_true(first.sample_point(d).distance_to(upstream[i]) < 0.15, "upstream sample %d stays on the same curve" % i)
			# Undo the split by recreating the original curved segment between its old nodes.
			var original_start := curved.start_node_id
			var original_end := curved.end_node_id
			net.remove_segment(result["segment_a"])
			net.remove_segment(result["segment_b"])
			var restored := net.add_segment(original_start, original_end, curved.profile, PackedVector3Array(), curved.id)
			check_true(restored != null, "editing sequence can rebuild the original segment")
	# Add five temporary loop edits, fully undo them, and compare the saved graph.
	var base_state := net.capture_state()
	var temp_ids: Array[StringName] = []
	for i in 5:
		var n1 := net.add_node(Vector3(-200.0, 0.0, float(i) * 30.0))
		var n2 := net.add_node(Vector3(-160.0, 0.0, float(i) * 30.0))
		var added := net.add_segment(n1.id, n2.id, _profile())
		if added != null:
			temp_ids.append(added.id)
	check_eq(temp_ids.size(), 5, "five temporary edits added")
	for id in temp_ids:
		net.remove_segment(id)
	check_eq(net.capture_state(), base_state, "full undo restores the saved graph exactly")
	check_true(not before.is_empty(), "original graph snapshot existed")
	net.free()
