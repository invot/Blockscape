extends "res://tests/TestCase.gd"

const Fixtures := preload("res://tests/acceptance/road_building/rb1/fixtures.gd")


func test_pavement_is_one_coplanar_layer() -> void:
	var root := RoadRoot.new()
	var library := RoadProfileLibrary.new(false)
	var asym := RoadProfile.new()
	asym.sidewalk_r = 0.6
	asym.parking_l = RoadProfile.Parking.NONE
	asym.lane_fwd = 2
	var reverse := asym.copy()
	reverse.lane_back = 2
	reverse.lane_fwd = 1
	check_ne(asym.signature(), reverse.signature(), "opposite lane allocations have distinct materials")
	for profile: RoadProfile in [RoadProfile.new(), asym, reverse, library.get_profile(&"alley")]:
		var segment := RoadSegment.new()
		segment.profile = profile
		segment.control_points = PackedVector3Array([Vector3(30, 0, 0), Vector3.ZERO])
		var mesh := RoadMeshBuilder.build(segment)
		var area := 0.0
		var upward := true
		var faces := mesh.get_faces()
		for i in range(0, faces.size(), 3):
			var a := faces[i]
			var b := faces[i + 1]
			var c := faces[i + 2]
			var twice := (b - a).cross(c - a).y
			if absf(twice) > 0.00001:
				area += absf(twice) * 0.5
				upward = upward and Geom2D.faces_up(a, b, c)
		check_true(upward, "all non-vertical faces wind up")
		check_almost(area, profile.get_total_width() * 30.0, 0.01, "no duplicate asphalt under paint")
		var paint := root._asphalt_material(profile) as ShaderMaterial
		# BM11.8: the player chose the earlier look, so streets no longer show the pack's pages.
		check_true(paint.shader.resource_path.ends_with("road_surface.gdshader"), "the road shader")
		if profile.kind == RoadProfile.Kind.STREET:
			check_eq(paint.get_shader_parameter("divider_count"), profile.get_divider_offsets().size(), "dividers")
			check_eq(root._material_for("markings", profile), paint, "same shader on both disjoint bands")
	root._traffic.free()
	root.free()


func test_bay_phase_and_cut() -> void:
	var segment := RoadSegment.new()
	segment.id = &"bays"
	segment.profile = RoadProfile.new()
	segment.control_points = PackedVector3Array([Vector3.ZERO, Vector3(49, 0, 0)])
	segment.uv_origin_m = 5.0
	var cuts := [{"side": 1, "start_m": 14.0, "end_m": 19.7}]
	var runs := RoadMeshBuilder.parking_runs(segment, cuts, 1, 0.0, 0.0)
	# BM11.8: bays of 6.2 m between T marks, set back from the ends, instead of 6 m boxes.
	_check_runs(runs, [Vector2(5.9, 12.1), Vector2(24.5, 43.1)], "driveway removes both partial bays")
	_check_runs(RoadMeshBuilder.parking_runs(segment, cuts, -1, 0, 0), [Vector2(5.9, 43.1)], "opposite side remains available")
	var mesh := RoadMeshBuilder.build_with_curb_cuts(segment, cuts)
	var arrays := mesh.surface_get_arrays(mesh.surface_find_by_name("markings"))
	var parking := 0
	var blocked := 0
	for i in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		if arrays[Mesh.ARRAY_TEX_UV][i].x < -0.5 and arrays[Mesh.ARRAY_VERTEX][i].z > 0.0:
			parking += 1
			if arrays[Mesh.ARRAY_VERTEX][i].x > 12.3 and arrays[Mesh.ARRAY_VERTEX][i].x < 24.3:
				blocked += 1
	check_true(parking > 0, "complete stalls select the overlay")
	check_eq(blocked, 0, "no bay texture across cut")
	segment.is_bridge = true
	check_true(RoadMeshBuilder.parking_runs(segment, cuts, 1, 0, 0).is_empty(), "no bridge parking")


func _check_runs(runs: Array[Vector2], expected: Array, what: String) -> void:
	check_eq(runs.size(), expected.size(), what)
	for i in mini(runs.size(), expected.size()):
		check_almost(runs[i].x, expected[i].x, 0.01, what)
		check_almost(runs[i].y, expected[i].y, 0.01, what)


func test_ring_join_crossing_and_reload() -> void:
	var counters := Ids.snapshot()
	var net := RoadNetwork.new()
	net.set_emissions_enabled(false)
	net.apply_state(Fixtures.rows())
	var state := net.save_state()
	for pass_index in 2:
		if pass_index == 1:
			net.clear()
			check_eq(net.load_state(state), OK, "reload")
		var heights := StreetHeights.new(net)
		for id: StringName in [&"frontage", &"through", &"ring0", &"bend", &"deck"]:
			var segment := net.get_segment(id)
			var trims := [0.0, 0.0]
			for k in 2:
				var node := net.get_road_node(segment.start_node_id if k == 0 else segment.end_node_id)
				var arms := StreetZones.arms(net, node)
				if RoadIntersectionBuilder.needs_slab(node, arms):
					trims[k] = RoadIntersectionBuilder.apron_reach(node, arms)
			if id == &"ring0":
				check_eq(trims, [0.0, 0.0], "no phantom corner on a circular join")
			var mesh := RoadMeshBuilder.build_street(net, segment, [], trims[0], trims[1], Callable(), 0, 0)
			check_true(mesh.get_surface_count() > 0, "%s rendered" % id)
			if id == &"deck":
				check_true(mesh.surface_find_by_name("bridge") >= 0, "structural deck")
			if id == &"frontage" or id == &"through":
				var x := segment.get_end_position().x - float(trims[1]) - 1.8
				var z := segment.get_end_position().z
				var walk := heights.height_at(Vector2(x, z + 6.8))
				check_almost(walk, heights.height_at(Vector2(x, z + 1.5)), 0.002, "flush crossing")
				var hit := -INF
				var faces := mesh.get_faces()
				for j in range(0, faces.size(), 3):
					var p: Variant = Geometry3D.ray_intersects_triangle(Vector3(x, 12, z + 6.8), Vector3.DOWN,
						faces[j], faces[j + 1], faces[j + 2])
					if p != null:
						hit = maxf(hit, p.y)
				check_almost(hit, walk, 0.02, "sampled contact matches lowered sidewalk triangles")
	net.free()
	Ids.restore(counters)

func test_ring_cars_fit_painted_footprints() -> void:
	var counters := Ids.snapshot()
	var net := RoadNetwork.new()
	net.set_emissions_enabled(false)
	net.apply_state(Fixtures.rows())
	var traffic := RoadRoot.RoadTraffic.new()
	traffic._heights = StreetHeights.new(net)
	var count := 0
	var west := 0
	for i in 4:
		var segment := net.get_segment(StringName("ring%d" % i))
		var before := traffic.get_child_count()
		count += traffic._park(segment, {}, 20)
		for j in range(before, traffic.get_child_count()):
			var car := traffic.get_child(j) as MeshInstance3D
			var box := car.get_aabb()
			if car.position.x < -87.0 and absf(car.position.z + 52.0) < 7.0:
				west += 1
			for x: float in [box.position.x, box.end.x]:
				for z: float in [box.position.z, box.end.z]:
					var q := car.transform * Vector3(x, 0, z)
					var point := Vector2(q.x, q.z)
					var lateral := float(PathShape.nearest(segment.get_plan_polyline(0.25), point).distance)
					check_true(lateral >= 3.4 and lateral <= 5.8, "car footprint inside parking band at %s" % point)
					check_almost(traffic._heights.height_at(point), q.y, 0.02, "tire plane in contact at %s" % point)
	check_true(count > 0, "curved bay parking exercised")
	check_true(west > 0, "outer west bay from the board checked")
	traffic.free()
	net.free()
	Ids.restore(counters)


func test_split_reload_keeps_tops_and_phase() -> void:
	var counters := Ids.snapshot()
	var net := RoadNetwork.new()
	net.set_emissions_enabled(false)
	var left := net.add_node(Vector3.ZERO)
	var right := net.add_node(Vector3(90, 0, 0))
	var segment := net.add_segment(left.id, right.id, RoadProfile.new())
	var split := net.split_segment(segment.id, Vector2(43, 0))
	check_true(split.ok, "split")
	for i in 2:
		if i == 1:
			var state := net.save_state()
			net.clear()
			check_eq(net.load_state(state), OK, "split reload")
		var second := net.get_segment(split.segment_b)
		var mesh := RoadMeshBuilder.build(second)
		var arrays := mesh.surface_get_arrays(mesh.surface_find_by_name("asphalt"))
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		check_almost(uv[0].y, 43.0, 0.01, "phase after split")
		var height := StreetHeights.new(net)
		for x: float in [42.995, 43.005]:
			check_almost(height.height_at(Vector2(x, 1.7)), arrays[Mesh.ARRAY_VERTEX][0].y, 0.02, "wheel contact on both pieces")
	net.free()
	Ids.restore(counters)
