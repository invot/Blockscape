extends "res://tests/TestCase.gd"
## BM11.8: the earlier look of the roads on the road-building pack. One source for parking bays,
## streets that meet their junction slab, and ground that stays below both.

const SlabJoin := RoadMeshBuilder.SlabJoin

var _network: RoadNetwork
var _ribbons: PathRibbons
var _canvas: TerrainCanvas
var _old := {}


func _hills(x: float, z: float) -> float:
	return 4.0 + 1.6 * sin(x * 0.07) + 1.3 * cos(z * 0.09 + x * 0.02)


func _begin() -> void:
	_old = {"network": RoadService.get_network(), "canvas": TerrainService.get_canvas(), "ids": Ids.snapshot(),
		"service": ServiceLocator.get_service(&"path_surfaces")}
	if _old.service != null:
		ServiceLocator.unregister(&"path_surfaces", _old.service)
	_canvas = TerrainCanvas.new()
	_canvas.auto_flush = false
	_canvas.configure(null, false)
	var side := _canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(side * side)
	for z in side:
		for x in side:
			var at := _canvas.pixel_to_world(x, z)
			values[z * side + x] = _hills(at.x, at.y)
	_canvas.set_height_region(Rect2i(0, 0, side, side), values)
	TerrainService.register_canvas(_canvas)
	_network = RoadNetwork.new()
	RoadService.set_network(_network)
	_ribbons = PathRibbons.new()
	_ribbons.setup(_network)
	ServiceLocator.register(&"path_surfaces", _ribbons)
	EventBus.road_network_changed.connect(_ribbons.refresh)
	_canvas.relief.follow()


func _end() -> void:
	EventBus.road_network_changed.disconnect(_ribbons.refresh)
	ServiceLocator.unregister(&"path_surfaces", _ribbons)
	_ribbons.close()
	TerrainService.unregister_canvas(_canvas)
	_canvas.free()
	if is_instance_valid(_old.canvas):
		TerrainService.register_canvas(_old.canvas)
	RoadService.set_network(_old.network if is_instance_valid(_old.network) else null)
	if is_instance_valid(_old.service):
		ServiceLocator.register(&"path_surfaces", _old.service)
	_network.free()
	Ids.restore(_old.ids)


func _node(x: float, z: float) -> StringName:
	return _network.add_node(Vector3(x, _canvas.get_height_at(x, z), z)).id


func _road(a: StringName, b: StringName, profile: RoadProfile = null) -> RoadSegment:
	return _network.add_segment(a, b, profile if profile != null else RoadProfile.new())


## Three arms at odd angles over hills, and a street that ends in the open.
func _junction() -> StringName:
	var c := _node(0, 0)
	_road(c, _node(52, 9))
	_road(c, _node(-48, 14))
	_road(c, _node(-9, -50))
	_road(_node(-60, 60), _node(40, 66))
	_canvas.relief.follow()
	return c


func _bed(area: Rect2i) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for x in range(area.position.x, area.end.x):
		for z in range(area.position.y, area.end.y):
			out.append(_canvas.relief.bed_vertex(Vector2i(x, z)))
	return out


func _around(reach: float) -> Rect2i:
	var step := _canvas.get_quad_spacing()
	var middle := roundi(_canvas.config.district_size * 0.5 / step)
	var many := ceili(reach / step)
	return Rect2i(middle - many, middle - many, many * 2, many * 2)


func test_ground_stays_below_streets_and_junctions_on_hills() -> void:
	_begin()
	_junction()
	var over := 0
	var asked := 0
	var worst := -INF
	for x in range(-140, 141):
		for z in range(-140, 170):
			var p := Vector2(x, z) * 0.45
			var top := _ribbons.surface_height_at(p)
			if is_finite(top):
				asked += 1
				var above := _canvas.get_drawn_height_at(p.x, p.y) - top
				worst = maxf(worst, above)
				over += 1 if above > 0.002 else 0
	check_true(asked > 5000, "roads were looked at: %d" % asked)
	check_true(over <= asked / 1000 and worst < 0.02, "ground in the road at %d of %d places, worst %.3f m" % [over, asked, worst])
	_end()


func _same(found: PackedFloat32Array, expected: PackedFloat32Array, area: Rect2i, what: String) -> void:
	var others := 0
	var worst := 0.0
	var at := Vector2.ZERO
	for i in found.size():
		if absf(found[i] - expected[i]) > 0.0001:
			others += 1
			if absf(found[i] - expected[i]) > worst:
				worst = absf(found[i] - expected[i])
				at = Vector2(area.position + Vector2i(i / area.size.y, i % area.size.y)) * _canvas.get_quad_spacing() - Vector2.ONE * _canvas.config.district_size * 0.5
	check_eq(others, 0, "%s: worst %.4f m at %s" % [what, worst, at])


func test_ground_is_the_same_however_it_came_about() -> void:
	_begin()
	var area := _around(75.0)
	var empty := _bed(area)
	check_eq(empty.count(0.0), empty.size(), "no road, no change of the ground")
	var c := _node(0, 0)
	for far: Vector2 in [Vector2(52, 9), Vector2(-48, 14), Vector2(-9, -50)]:
		_road(c, _node(far.x, far.y))
		_canvas.relief.follow()
		_bed(area) # looked at between two steps, as the game does
	var stepwise := _bed(area)
	var state := _network.save_state()
	var relief := PathRelief.new(_canvas)
	var old := _canvas.relief
	_canvas.relief = relief
	relief.follow()
	_same(_bed(area), stepwise, area, "at once and step by step")
	_canvas.relief = old
	_road(c, _node(30, 48))
	_canvas.relief.follow()
	check_ne(_bed(area), stepwise, "a fourth arm changes the ground")
	_network.clear()
	_ribbons.refresh()
	_canvas.relief.follow()
	check_eq(_bed(area), empty, "nothing stays behind")
	check_eq(_network.load_state(state), OK, "load")
	_ribbons.refresh()
	_canvas.relief.follow()
	_same(_bed(area), stepwise, area, "the same after loading")
	_end()


func test_streets_leave_the_slab_at_its_height() -> void:
	_begin()
	var c := _junction()
	var heights := StreetHeights.new(_network)
	var node := _network.get_road_node(c)
	var arms := StreetZones.arms(_network, node)
	var trim := RoadIntersectionBuilder.apron_reach(node, arms) - RoadRoot.APRON_OVERLAP_M
	var raise := heights.raise_at(c)
	for segment in arms:
		var tail := heights.raise_at(segment.end_node_id)
		var far := _network.get_road_node(segment.end_node_id)
		var cut := maxf(RoadIntersectionBuilder.apron_reach(far, StreetZones.arms(_network, far)) - RoadRoot.APRON_OVERLAP_M, 0.0)
		var mesh := RoadMeshBuilder.build_street(_network, segment, [], trim, cut, RoadRoot.ground_sampler(), raise, tail)
		var arrays := mesh.surface_get_arrays(mesh.surface_find_by_name("asphalt"))
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var along: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var first := INF
		for i in points.size():
			if along[i].y < segment.uv_origin_m + trim + 0.01:
				check_almost(points[i].y, node.position.y + raise + RoadMeshBuilder.SURFACE_LIFT_M, 0.002, "end of %s" % segment.id)
			first = minf(first, along[i].y)
		check_almost(first, segment.uv_origin_m + trim, 0.01, "starts at the slab")
		# What is drawn is what wheels and feet stand on.
		var worst := 0.0
		for i in range(0, points.size(), 7):
			var at := Vector2(points[i].x, points[i].z)
			var middle := Vector2(node.position.x, node.position.z)
			if at.distance_to(middle) > trim + 9.0 and at.distance_to(Vector2(far.position.x, far.position.z)) > cut + 9.0:
				var toward := segment.sample_point(along[i].y - segment.uv_origin_m)
				at = at.move_toward(Vector2(toward.x, toward.z), 0.01)
				worst = maxf(worst, absf(heights.height_at(at) - points[i].y))
		check_true(worst < 0.02, "contact on %s within %.3f m" % [segment.id, worst])
	_end()


func test_easing_never_dips_into_the_ground() -> void:
	var network := RoadNetwork.new()
	network.set_emissions_enabled(false)
	var ids := Ids.snapshot()
	var c := network.add_node(Vector3.ZERO).id
	var street := network.add_segment(c, network.add_node(Vector3(60, 0, 0)).id, RoadProfile.new())
	var lone := PackedVector3Array()
	var floors := PackedFloat32Array()
	for i in 101:
		lone.append(Vector3(i * 0.5, 1.0, 0.0))
		floors.append(0.95)
	var kept := lone.duplicate()
	SlabJoin.ease_ends(network, street, lone, 0.5, [10.0, 0.0], [0.0, 0.0], floors)
	check_eq(lone, kept, "a dead end keeps its own line")
	network.add_segment(c, network.add_node(Vector3(-60, 0, 0)).id, RoadProfile.new())
	SlabJoin.ease_ends(network, street, lone, 0.5, [10.0, 0.0], [0.0, 0.0], floors)
	check_almost(lone[0].y, 0.0, 0.0001, "meets the slab")
	for i in range(1, 101):
		check_true(lone[i].y >= floors[i] - 0.0001, "never below the ground at %d" % i)
	check_eq(lone[100], kept[100], "the other end is left alone")
	network.free()
	Ids.restore(ids)


func test_marks_mesh_and_cars_share_the_bays() -> void:
	var ids := Ids.snapshot()
	var network := RoadNetwork.new()
	network.set_emissions_enabled(false)
	for kind: int in [RoadProfile.Parking.PARALLEL, RoadProfile.Parking.ANGLED]:
		var profile := RoadProfile.new()
		profile.parking_l = kind
		profile.parking_r = kind
		profile.sanitise()
		var z := 100.0 * kind
		var segment := network.add_segment(network.add_node(Vector3(0, 0, z)).id, network.add_node(Vector3(90, 0, z)).id, profile)
		var traffic := RoadRoot.RoadTraffic.new()
		var count := traffic._park(segment, {}, 20)
		check_true(count >= 4, "cars are parked: %d" % count)
		var runs := RoadMeshBuilder.parking_runs(segment, [], 1, 0.0, 0.0)
		for car: Node3D in traffic.get_children():
			var side := -1 if car.position.z < z else 1
			var slots := RoadMeshBuilder.parking_slots(segment, [], side, 0.0, 0.0)
			var near := INF
			for slot in slots:
				near = minf(near, absf(slot - car.position.x))
			check_almost(near, 0.0, 0.01, "in the middle of a bay")
			check_true(runs.any(func(run: Vector2) -> bool: return car.position.x > run.x and car.position.x < run.y), "between marks")
		traffic.free()
		var mesh := RoadMeshBuilder.build(segment)
		check_true(mesh.surface_find_by_name("markings") >= 0, "a strip for the marks")
		var area := 0.0
		var faces := mesh.get_faces()
		for i in range(0, faces.size(), 3):
			area += absf((faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).y) * 0.5
		check_almost(area, profile.get_total_width() * 90.0, 0.05, "one layer without holes")
	network.free()
	Ids.restore(ids)


func test_a_row_goes_on_over_a_joint_without_double_marks() -> void:
	var ids := Ids.snapshot()
	var network := RoadNetwork.new()
	network.set_emissions_enabled(false)
	var a := network.add_segment(network.add_node(Vector3.ZERO).id, network.add_node(Vector3(90, 0, 0)).id, RoadProfile.new())
	var split := network.split_segment(a.id, Vector2(43, 0))
	check_true(split.ok, "split")
	var left := network.get_segment(split.segment_a)
	var right := network.get_segment(split.segment_b)
	check_true(RoadMeshBuilder.goes_on(network, left, false) and RoadMeshBuilder.goes_on(network, right, true), "a joint")
	for side: int in [-1, 1]:
		var before := RoadMeshBuilder.parking_slots(left, [], side, 0.0, 0.0, network)
		var after := RoadMeshBuilder.parking_slots(right, [], side, 0.0, 0.0, network)
		check_true(left.get_length() - before[-1] >= RoadMeshBuilder.BAY_LENGTH_M * 0.5 - 0.01, "bays end at the joint")
		check_true(after[0] >= RoadMeshBuilder.BAY_LENGTH_M * 0.5 - 0.01, "and begin there")
	network.free()
	Ids.restore(ids)


func test_paint_is_the_earlier_one() -> void:
	var code := FileAccess.get_file_as_string("res://systems/roads/road_surface.gdshader")
	check_false(code.contains("<<<<<<<") or code.contains(">>>>>>>"), "no conflict markers")
	var root := RoadRoot.new()
	var library := RoadProfileLibrary.new(false)
	for id: StringName in [&"street", &"avenue"]:
		var profile := library.get_profile(id)
		var paint := root._asphalt_material(profile) as ShaderMaterial
		var solid := 0
		for band in profile.get_marking_bands():
			solid += 1
		check_eq(paint.get_shader_parameter("solid_count"), solid, "each solid line of %s once" % id)
		for name: String in ["line_color", "solid_color"]:
			var tint: Variant = paint.get_shader_parameter(name)
			if tint == null:
				tint = RenderingServer.shader_get_parameter_default(paint.shader.get_rid(), name)
			if tint is Color:
				check_true(tint.b > tint.r * 0.9, "white, not yellow: %s" % name)
		check_eq(root._material_for("markings", profile), paint, "one material for street and marks")
	var one := library.get_profile(&"street").copy()
	one.one_way = 1
	one.sanitise()
	check_true(root._asphalt_material(one) != null, "one-way streets are painted")
	root._traffic.free()
	root.free()


## A street with a driveway: its mesh, the ramp as DrivewayCurbPlan sets it by itself, and as drawn.
func _driveway(level: Callable, junction: bool) -> Array:
	var c := _node(0, 0)
	var segment := _road(c, _node(52, 9))
	var trim := 0.0
	var raise := 0.0
	if junction:
		_road(c, _node(-48, 14))
		_road(c, _node(-9, -50))
		var node := _network.get_road_node(c)
		trim = RoadIntersectionBuilder.apron_reach(node, StreetZones.arms(_network, node)) - RoadRoot.APRON_OVERLAP_M
		raise = StreetHeights.new(_network).raise_at(c)
	var middle := segment.sample_point(24.0)
	var outward := segment.sample_tangent(24.0).cross(Vector3.UP).normalized()
	var edge := middle + outward * segment.get_total_width() * 0.5
	var prepared := DrivewayCurbPlan.prepare(_network, {"segment_id": segment.id, "side": 1, "point": Vector2(edge.x, edge.z),
		"approach": Vector2(outward.x, outward.z), "width_m": 3.5, "curb_plan_id": &"hill"}, [])
	check_true(prepared.get("ok", false), "driveway: %s" % prepared.get("reason", ""))
	if not prepared.get("ok", false):
		return []
	var plan: Dictionary = prepared.plan
	var street := RoadMeshBuilder.build_street(_network, segment, DrivewayCurbPlan.cuts_for_plans([plan], segment.id), trim, 0.0, level, raise, 0.0)
	return [street, DrivewayCurbPlan.build_apron_mesh(segment, plan, level), SlabJoin.on_street(DrivewayCurbPlan.build_apron_mesh(segment, plan), street, plan)]


func test_driveway_ramps_lie_on_the_street() -> void:
	_begin()
	var row := _driveway(RoadRoot.ground_sampler(), true)
	if row.size() == 3:
		var street: Array = row[0].surface_get_arrays(row[0].surface_find_by_name("asphalt"))
		var ramp: Array = row[2].surface_get_arrays(0)
		var worst := 0.0
		var beside := 0
		for i in range(0, ramp[Mesh.ARRAY_VERTEX].size() - 6):
			if ramp[Mesh.ARRAY_TEX_UV][i].x > 0.5:
				continue
			var foot: Vector3 = ramp[Mesh.ARRAY_VERTEX][i]
			var least := INF
			var height := 0.0
			for other: Vector3 in street[Mesh.ARRAY_VERTEX]:
				var away := Vector2(other.x - foot.x, other.z - foot.z).length()
				if away < least:
					least = away
					height = other.y
			if least < 0.26:
				beside += 1
				worst = maxf(worst, absf(height - foot.y))
		check_true(beside > 10 and worst < 0.05, "foot of the ramp on the street: %d places, worst %.3f m" % [beside, worst])
	_end()


func test_driveway_ramps_on_flat_ground_are_unchanged() -> void:
	_begin()
	var side := _canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(side * side)
	values.fill(3.37)
	_canvas.set_height_region(Rect2i(0, 0, side, side), values)
	for junction: bool in [false, true]:
		_network.clear()
		var row := _driveway(RoadRoot.ground_sampler(), junction)
		if row.size() == 3:
			var before: Array = row[1].surface_get_arrays(0)
			var after: Array = row[2].surface_get_arrays(0)
			for slot: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_INDEX]:
				check_true(before[slot].to_byte_array() == after[slot].to_byte_array(), "equal to the bit, slot %d, junction %s" % [slot, junction])
	_end()


## Square metres of sidewalk of a junction that lie on the lanes of its streets.
func _walk_on_lanes(network: RoadNetwork, id: StringName) -> float:
	var node := network.get_road_node(id)
	var arms := StreetZones.arms(network, node)
	if not RoadIntersectionBuilder.needs_slab(node, arms):
		return 0.0
	var built := RoadIntersectionBuilder.build(node, arms)
	var mesh: ArrayMesh = built.mesh
	var index := mesh.surface_find_by_name("sidewalk")
	if not built.ok or index < 0:
		return 0.0
	var lanes: Array[PackedVector2Array] = []
	for arm in arms:
		var line := PackedVector2Array()
		for i in 41:
			var p := arm.sample_point(arm.get_length() * i / 40.0)
			line.append(Vector2(p.x, p.z))
		lanes.append_array(Geometry2D.offset_polyline(line, RoadIntersectionBuilder.curb_half(arm.profile) - 0.15, Geometry2D.JOIN_ROUND, Geometry2D.END_BUTT))
	var arrays := mesh.surface_get_arrays(index)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var area := 0.0
	for i in range(0, order.size(), 3):
		var tri := PackedVector2Array()
		for k in 3:
			tri.append(Vector2(points[order[i + k]].x, points[order[i + k]].z))
		if absf(Geom2D.signed_area(tri)) < 0.0001:
			continue
		for lane in lanes:
			for piece in Geometry2D.intersect_polygons(tri, lane):
				area += absf(Geom2D.signed_area(piece))
	return area


func test_no_sidewalk_lies_across_the_lanes_of_a_bend() -> void:
	var ids := Ids.snapshot()
	var library := RoadProfileLibrary.new(false)
	for first: StringName in [&"street", &"avenue"]:
		for second: StringName in [&"street", &"avenue"]:
			for degrees: int in range(-150, 151, 15):
				for bend: float in [0.0, 12.0, -12.0]:
					var network := RoadNetwork.new()
					network.set_emissions_enabled(false)
					var c := network.add_node(Vector3.ZERO).id
					network.add_segment(network.add_node(Vector3(-70, 0, 0)).id, c, library.get_profile(first))
					var far := Vector2.from_angle(deg_to_rad(degrees)) * 60.0
					var points := PackedVector3Array()
					for i in 25:
						var t := i / 24.0
						var p := far * t + far.orthogonal().normalized() * bend * 4.0 * t * (1.0 - t)
						points.append(Vector3(p.x, 0, p.y))
					var street := network.add_segment(c, network.add_node(Vector3(far.x, 0, far.y)).id, library.get_profile(second), points)
					street.is_curve = bend != 0.0
					var area := _walk_on_lanes(network, c)
					check_true(area < 0.05, "%s to %s, %d degrees, bend %.0f: %.2f m2 of sidewalk on the lanes" % [first, second, degrees, bend, area])
					network.free()
	Ids.restore(ids)


## On a steep hill the ground keeps its grade beside a street that stands high, and the kerb wall
## goes down to it: no gap below the kerb, no steep bank, no ground in a short steep street.
func test_kerb_walls_reach_the_ground_on_a_steep_hill() -> void:
	_begin()
	var side := _canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(side * side)
	for z in side:
		for x in side:
			values[z * side + x] = 20.0 + _canvas.pixel_to_world(x, z).x * 0.08
	_canvas.set_height_region(Rect2i(0, 0, side, side), values)
	# Two junctions 30 m apart, one of them slanted: 2 m of street climb from slab to slab.
	var a := _node(-30, 0)
	var b := _node(0, 0)
	var middle := _road(a, b)
	_road(_node(-90, 0), a)
	_road(a, _node(-30, -60))
	_road(b, _node(-45, 55))
	_road(b, _node(60, 0))
	_canvas.relief.follow()
	var heights := StreetHeights.new(_network)
	var ground := RoadRoot.ground_sampler()
	var over := -INF
	var steep := 0.0
	for x in range(-110, 60):
		for z in range(-60, 61):
			var p := Vector2(x, z) * 0.5
			var top := _ribbons.surface_height_at(p)
			var here := _canvas.get_drawn_height_at(p.x, p.y)
			if is_finite(top):
				over = maxf(over, here - top)
			else:
				steep = maxf(steep, absf(_canvas.get_drawn_height_at(p.x + 0.5, p.y) - here) * 2.0)
				steep = maxf(steep, absf(_canvas.get_drawn_height_at(p.x, p.y + 0.5) - here) * 2.0)
	check_true(over < 0.02, "no ground in the road, worst %.3f m" % over)
	check_true(steep < 0.42, "no steep bank beside the road, worst %.2f" % steep)
	var open := -INF
	var meshes: Array[Mesh] = []
	for segment in _network.get_segments():
		var trims := []
		for id: StringName in [segment.start_node_id, segment.end_node_id]:
			trims.append(RoadIntersectionBuilder.apron_reach(_network.get_road_node(id), StreetZones.arms(_network, _network.get_road_node(id))) - RoadRoot.APRON_OVERLAP_M)
		meshes.append(RoadMeshBuilder.build_street(_network, segment, [], trims[0], trims[1], ground,
			heights.raise_at(segment.start_node_id), heights.raise_at(segment.end_node_id)))
	for id: StringName in [a, b]:
		meshes.append(RoadIntersectionBuilder.build(_network.get_road_node(id), StreetZones.arms(_network, _network.get_road_node(id)), ground).mesh)
	for mesh: ArrayMesh in meshes:
		var arrays := mesh.surface_get_arrays(mesh.surface_find_by_name("sidewalk"))
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var feet := {}
		for i in points.size():
			if absf(normals[i].y) < 0.1:
				var key := Vector2(snappedf(points[i].x, 0.01), snappedf(points[i].z, 0.01))
				feet[key] = minf(feet.get(key, INF), points[i].y)
		for key: Vector2 in feet:
			var out_ward := false
			for d: Vector2 in [Vector2(0.1, 0), Vector2(-0.1, 0), Vector2(0, 0.1), Vector2(0, -0.1)]:
				out_ward = out_ward or is_nan(_ribbons.surface_height_at(key + d))
			if out_ward:
				open = maxf(open, feet[key] - _canvas.get_drawn_height_at(key.x, key.y))
	check_true(open < 0.0, "every outer kerb wall ends below the ground, worst %.3f m" % open)
	check_true(middle.get_length() < 31.0, "short street")
	_end()


## A driveway off a street that stands high keeps its earth, and leaves none when it goes.
func test_a_driveway_on_a_hill_keeps_its_earth() -> void:
	_begin()
	var before := RoadService.capture_curb_state()
	RoadService.clear_curb_plans()
	var side := _canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(side * side)
	for z in side:
		for x in side:
			values[z * side + x] = 20.0 - _canvas.pixel_to_world(x, z).y * 0.12
	_canvas.set_height_region(Rect2i(0, 0, side, side), values)
	var street := _road(_node(-50, 0), _node(50, 0))
	_canvas.relief.follow()
	var area := _around(40.0)
	var bare := _bed(area)
	var edge := Vector2(0, street.get_total_width() * 0.5)
	var top := _ribbons.surface_height_at(Vector2(0, 0))
	check_true(top - _canvas.get_drawn_height_at(0, edge.y + 0.3) > 0.8, "a wall without a driveway")
	var got := RoadService.prepare_driveway_connection({"segment_id": street.id, "side": 1, "point": edge, "approach": Vector2.DOWN, "width_m": 4.0, "curb_plan_id": &"hill"})
	check_true(got.ok and RoadService.apply_curb_plan(got.plan).ok, "driveway: %s" % got.get("reason", ""))
	_canvas.relief.follow()
	for x: float in [-1.8, 0.0, 1.8]:
		var gap := top - _canvas.get_drawn_height_at(x, edge.y + 0.3)
		check_true(gap > 0.0 and gap < 0.12, "earth at the driveway, %.3f m below the street" % gap)
	check_true(top - _canvas.get_drawn_height_at(12, edge.y + 0.3) > 0.8, "the wall goes on beside it")
	RoadService.remove_curb_plan(&"hill")
	_canvas.relief.follow()
	_same(_bed(area), bare, area, "driveway gone")
	RoadService.restore_curb_state(before)
	_end()


## Two streets that join within reach of a junction: the second begins where its slab ends.
func test_a_joint_close_to_a_junction_stands_at_its_slab() -> void:
	_begin()
	var side := _canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(side * side)
	for z in side:
		for x in side:
			values[z * side + x] = 20.0 - absf(_canvas.pixel_to_world(x, z).x) * 0.12
	_canvas.set_height_region(Rect2i(0, 0, side, side), values)
	var c := _node(0, 0)
	var joint := _node(8.5, 0)
	_road(c, joint)
	_road(joint, _node(60, 0))
	_road(c, _node(-50, 0))
	_road(c, _node(0, -50))
	_canvas.relief.follow()
	var heights := StreetHeights.new(_network)
	var slab := _network.get_road_node(c).position.y + heights.raise_at(c)
	var there := _network.get_road_node(joint).position.y + heights.raise_at(joint)
	check_true(slab - there < 0.03 and there - slab < 0.03, "slab at %.3f, joint at %.3f" % [slab, there])
	_end()
