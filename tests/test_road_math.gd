extends "res://tests/TestCase.gd"
## P1.2 roads: the resource maths, the graph, the mesh builders, the junction recipe,
## the tool, the commands and the facade. skills/03 §9 is the checklist.
##
## No test touches a real scene: RoadRoot gets its own scene test, everything else
## drives RoadNetwork / RoadTool directly so a headless run covers the logic.

var _toasts: Array = []
var _library: RoadProfileLibrary = null


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	Ids.reset()
	GridManager.reset()
	GridManager.angle_snap_deg = 45.0
	_toasts.clear()
	if not EventBus.toast.is_connected(_record_toast):
		EventBus.toast.connect(_record_toast)
	if not EventBus.notice_posted.is_connected(_record_notice):
		EventBus.notice_posted.connect(_record_notice)
	RoadService.set_network(null)
	_library = RoadProfileLibrary.new(false)


func _record_toast(severity: int, message: String) -> void:
	_toasts.append([severity, message])


func _record_notice(notice: Dictionary) -> void:
	_toasts.append([int(notice.get("severity", 0)), str(notice.get("text", ""))])


func _toast_contains(text: String) -> bool:
	for entry in _toasts:
		if String(entry[1]).contains(text):
			return true
	return false


func _network() -> RoadNetwork:
	var net := RoadNetwork.new()
	get_tree_root().add_child(net)
	return net


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if RoadService.get_network() == node:
		RoadService.set_network(null)
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _profile(profile_id: String = "street") -> RoadProfile:
	return _library.get_profile(StringName(profile_id))


func _line(net: RoadNetwork, from: Vector3, to: Vector3, profile: RoadProfile) -> RoadSegment:
	var start := net.add_node(from)
	var end := net.add_node(to)
	return net.add_segment(start.id, end.id, profile)


func _make_tool(net: RoadNetwork) -> RoadTool:
	var tool := RoadTool.new()
	get_tree_root().add_child(tool)
	tool.setup(net, null, _library)
	return tool


## Godot 4 has no is_polygon_simple(); a polyline is simple when no two edges that do not share
## an endpoint cross.
func _polyline_is_simple(points: PackedVector2Array) -> bool:
	for i in points.size() - 1:
		for j in range(i + 2, points.size() - 1):
			if Geometry2D.segment_intersects_segment(points[i], points[i + 1], points[j], points[j + 1]) != null:
				return false
	return true


func _hit(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0.0, z), "normal": Vector3.UP}


func _button(pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	return event


func _press(tool: RoadTool, x: float, z: float) -> bool:
	return tool.handle_pointer(_button(true), _hit(x, z))


func _move(tool: RoadTool, x: float, z: float) -> bool:
	return tool.handle_pointer(InputEventMouseMotion.new(), _hit(x, z))


func _move_shift(tool: RoadTool, x: float, z: float) -> bool:
	var event := InputEventMouseMotion.new()
	event.shift_pressed = true
	return tool.handle_pointer(event, _hit(x, z))


func _first_triangle_normal(arrays: Array) -> Vector3:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if vertices.size() < 3 or indices.size() < 3:
		return Vector3.ZERO
	return (
		(vertices[indices[1]] - vertices[indices[0]])
		.cross(vertices[indices[2]] - vertices[indices[0]])
	)


# --- spline maths -----------------------------------------------------------

func test_sample_baked_arc_length_is_uniform() -> void:
	_begin()
	var net := _network()
	var quarter := PackedVector3Array()
	for i in 19:
		var angle := deg_to_rad(5.0 * float(i))
		quarter.append(Vector3(10.0 * sin(angle), 0.0, 10.0 * (1.0 - cos(angle))))
	var start := net.add_node(quarter[0])
	var finish := net.add_node(quarter[quarter.size() - 1])
	var segment := net.add_segment(start.id, finish.id, _profile(), quarter)

	check_almost(segment.get_length(), 15.708, 0.05, "quarter circle radius 10 is 15.71 m")

	var mean := segment.get_length() / 100.0
	var smallest := INF
	var largest := 0.0
	var previous := segment.sample_point(0.0)
	for i in range(1, 101):
		var point := segment.sample_point(segment.get_length() * float(i) / 100.0)
		var chord := previous.distance_to(point)
		smallest = minf(smallest, chord)
		largest = maxf(largest, chord)
		previous = point
	check_lt(absf(smallest - mean) / mean, 0.02, "shortest chord within 2 % of the mean")
	check_lt(absf(largest - mean) / mean, 0.02, "longest chord within 2 % of the mean")
	_dispose(net)


func test_tangent_points_forward_not_backwards() -> void:
	_begin()
	var net := _network()
	var east := _line(net, Vector3(0, 0, 0), Vector3(10, 0, 0), _profile())
	var north := _line(net, Vector3(0, 0, 0), Vector3(0, 0, 10), _profile())

	var east_tangent := east.sample_tangent(5.0)
	check_almost(east_tangent.x, 1.0, 0.001, "+X segment tangent is +X")
	check_almost(east_tangent.z, 0.0, 0.001, "…and has no z component")
	check_almost(east_tangent.dot(Vector3.UP), 0.0, 0.001, "flat tangent is perpendicular to up")

	var basis_z := east.sample_transform(5.0).basis.z
	check_almost(basis_z.x, -1.0, 0.001, "sample_baked_with_rotation basis.z points backwards")

	var north_tangent := north.sample_tangent(5.0)
	check_almost(north_tangent.z, 1.0, 0.001, "+Z segment tangent is +Z")
	_dispose(net)


func test_segment_geometry_helpers() -> void:
	_begin()
	var net := _network()
	var segment := _line(net, Vector3(0, 0, 0), Vector3(20, 0, 0), _profile())
	check_almost(segment.get_length(), 20.0, 0.001, "straight length")
	check_eq(segment.get_plan_polyline(1.0).size(), 21, "20 m at 1 m -> 21 plan samples")
	check_almost(segment.get_aabb().size.x, 20.0 + 15.6, 0.01, "AABB grown by the full width")
	check_eq(segment.get_other_node_id(segment.start_node_id), segment.end_node_id, "other node")
	check_true(segment.has_node(segment.end_node_id), "has_node")
	check_almost(segment.sample_point(0.0).x, 0.0, 0.001, "start sample")
	check_almost(segment.sample_point(20.0).x, 20.0, 0.001, "end sample")
	check_almost(segment.sample_point(999.0).x, 20.0, 0.001, "sampling clamps to the end")
	_dispose(net)


# --- cross-sections ---------------------------------------------------------

func test_width_sums_for_six_profiles() -> void:
	_begin()
	var ids := ["street", "avenue", "boulevard", "lane", "walkway", "bike"]
	var expected := {}
	for profile_id in ids:
		var profile := _profile(profile_id)
		check_true(profile != null, "%s exists" % profile_id)
		if profile == null:
			continue
		var total := profile.get_total_width()
		expected[profile_id] = total
		check_almost(
			total,
			profile.sidewalk_l + RoadProfile.parking_span(profile.parking_l)
			+ float(profile.lane_back) * profile.lane_width + profile.get_median_width()
			+ float(profile.lane_fwd) * profile.lane_width
			+ RoadProfile.parking_span(profile.parking_r) + profile.sidewalk_r,
			0.0001,
			"%s width equals the sum of its parts" % profile_id
		)
		var bands := profile.get_bands()
		check_true(bands.size() >= 1, "%s has bands" % profile_id)
		check_almost(float(bands[0]["a"]), -total * 0.5, 0.0001, "%s starts at -w/2" % profile_id)
		check_almost(float(bands[bands.size() - 1]["b"]), total * 0.5, 0.0001, "%s ends at +w/2" % profile_id)
		for k in range(1, bands.size()):
			check_almost(float(bands[k]["a"]), float(bands[k - 1]["b"]), 0.0001, "%s bands are contiguous" % profile_id)
	check_almost(float(expected["street"]), 15.6, 0.001, "street is 15.6 m")
	check_almost(float(expected["walkway"]), 3.2, 0.001, "walkway is 3.2 m")
	check_true(_profile("walkway").is_path(), "walkway is a path profile")
	check_true(_profile("bike").is_path(), "bike is a path profile")
	check_false(_profile("street").is_path(), "street is not a path")


func test_profile_cost_is_integer_cents_and_reprices() -> void:
	_begin()
	var street := _profile("street")
	check_eq(typeof(street.cost_per_meter_cents), TYPE_INT, "cost per metre is an int")
	# 11.6 m asphalt x 220 + 4.0 m sidewalk x 380 = 4072 cents per metre.
	check_eq(street.cost_per_meter_cents, 4072, "street costs 4072 cents per metre")
	check_eq(street.get_cost_cents(50.0), 203_600, "50 m is 203,600 cents")
	check_eq(typeof(street.get_cost_cents(12.5)), TYPE_INT, "the quote is an int too")

	var avenue := _profile("avenue")
	check_true(avenue.cost_per_meter_cents > street.cost_per_meter_cents, "avenue costs more than street")

	var draft := street.copy()
	var before := draft.cost_per_meter_cents
	draft.lane_fwd = 3
	draft.sanitise()
	draft.recompute_cost()
	check_true(draft.cost_per_meter_cents > before, "a wider draft re-prices upward")


func test_markings_and_dividers() -> void:
	_begin()
	var street := _profile("street")
	check_eq(street.get_marking_bands().size(), 2, "only edge lines on a residential street")
	check_eq(street.get_divider_offsets().size(), 0, "one lane each way has no divider")

	var avenue := _profile("avenue")
	check_eq(avenue.get_divider_offsets().size(), 2, "two lanes each way -> two dividers")
	check_eq(avenue.get_marking_bands().size(), 3, "edge lines plus the painted median fill")

	check_eq(_profile("boulevard").get_divider_offsets().size(), 0, "a landscaped median separates single lanes")
	check_eq(_profile("walkway").get_marking_bands().size(), 0, "a path has no markings")
	check_eq(_profile("walkway").get_divider_offsets().size(), 0, "a path has no dividers")


# --- meshes -----------------------------------------------------------------

func test_every_surface_faces_up_in_the_renderer() -> void:
	_begin()
	var net := _network()
	var segment := _line(net, Vector3(0, 0, 0), Vector3(40, 0, 0), _profile())
	var mesh := RoadMeshBuilder.build(segment)
	check_eq(mesh.get_surface_count(), 3, "a street has asphalt, sidewalk and markings")
	for index in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var name := mesh.surface_get_name(index)
		# Geom2D.faces_up() is the project's single winding test (CR-009): Godot draws the
		# clockwise side, so a surface the player looks down on stores the opposite right-hand
		# normal. Winding it the intuitive way made every road invisible while the junction slabs
		# (whose indices come from Geometry2D) still drew - caught by the windowed probe.
		var faces_up := indices.size() >= 3 and Geom2D.faces_up(
			vertices[indices[0]], vertices[indices[1]], vertices[indices[2]]
		)
		check_true(faces_up, "%s is wound the way Godot draws front faces" % name)
		var shading: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		check_true(shading.size() > 0 and shading[0].y > 0.5, "%s shades upward" % name)
	check_true(RoadMeshBuilder.surface_index(mesh, RoadMeshBuilder.SURFACE_ASPHALT) >= 0, "asphalt surface is named")
	check_true(RoadMeshBuilder.surface_index(mesh, RoadMeshBuilder.SURFACE_SIDEWALK) >= 0, "sidewalk surface is named")
	check_true(RoadMeshBuilder.surface_index(mesh, RoadMeshBuilder.SURFACE_MARKINGS) >= 0, "markings surface is named")

	var asphalt: Array = mesh.surface_get_arrays(RoadMeshBuilder.surface_index(mesh, RoadMeshBuilder.SURFACE_ASPHALT))
	var uv2: PackedVector2Array = asphalt[Mesh.ARRAY_TEX_UV2]
	check_true(uv2.size() > 0, "asphalt carries UV2 for the marking shader")
	check_lt(absf(uv2[0].x), 1.0, "UV2.x is normalised across the width")
	check_lt(absf(uv2[0].y), 1.0, "UV2.y is the arc length in metres")
	_dispose(net)


func test_path_profile_is_one_ribbon_surface() -> void:
	_begin()
	var net := _network()
	var path := _profile("walkway")
	var segment := _line(net, Vector3(0, 0, 0), Vector3(30, 0, 0), path)
	var mesh := RoadMeshBuilder.build(segment)
	check_eq(mesh.get_surface_count(), 1, "a walkway has exactly one surface")
	check_eq(mesh.surface_get_name(0), RoadMeshBuilder.SURFACE_SIDEWALK, "and it is the ribbon")
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	check_true(vertices.size() > 0, "the ribbon has geometry")
	if vertices.size() > 0:
		# Curb height above the road surface, and the road itself sits SURFACE_LIFT_M above the
		# terrain so the two never z-fight.
		check_almost(
			vertices[0].y,
			RoadProfile.CURB_RISE + RoadMeshBuilder.SURFACE_LIFT_M,
			0.001,
			"the ribbon sits at curb height"
		)
	_dispose(net)


func test_curb_risers_have_horizontal_normals() -> void:
	_begin()
	var net := _network()
	var segment := _line(net, Vector3(0, 0, 0), Vector3(20, 0, 0), _profile())
	var mesh := RoadMeshBuilder.build(segment)
	var index := RoadMeshBuilder.surface_index(mesh, RoadMeshBuilder.SURFACE_SIDEWALK)
	var arrays: Array = mesh.surface_get_arrays(index)
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var horizontal := 0
	for normal in normals:
		if absf(normal.y) < 0.001 and normal.length() > 0.5:
			horizontal += 1
	check_true(horizontal > 0, "curb risers carry explicit horizontal normals")
	var upward := 0
	for normal in normals:
		if normal.y > 0.99:
			upward += 1
	check_true(upward > 0, "the sidewalk top stays up-facing")
	_dispose(net)


func test_rebuild_is_idempotent() -> void:
	_begin()
	var net := _network()
	var segment := _line(net, Vector3(0, 0, 0), Vector3(30, 0, 0), _profile("avenue"))
	var first := RoadMeshBuilder.build(segment)
	var second := RoadMeshBuilder.build(segment)
	check_eq(first.get_surface_count(), second.get_surface_count(), "same surface count")
	for index in first.get_surface_count():
		var a: Array = first.surface_get_arrays(index)
		var b: Array = second.surface_get_arrays(index)
		check_eq((a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), (b[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), "same vertex count on surface %d" % index)
	check_eq(first.get_aabb(), second.get_aabb(), "same AABB")
	_dispose(net)


# --- junctions --------------------------------------------------------------

func test_trimmed_segment_stops_at_the_apron() -> void:
	_begin()
	var net := _network()
	var segment := _line(net, Vector3(0, 0, 0), Vector3(40, 0, 0), _profile())
	var mesh := RoadMeshBuilder.build(segment, 8.0, 6.0)
	check_eq(mesh.get_surface_count(), 3, "a trimmed street keeps all three surfaces")
	var min_x := INF
	var max_x := -INF
	for index in mesh.get_surface_count():
		var vertices: PackedVector3Array = mesh.surface_get_arrays(index)[Mesh.ARRAY_VERTEX]
		for v in vertices:
			min_x = minf(min_x, v.x)
			max_x = maxf(max_x, v.x)
	check_almost(min_x, 8.0, 0.01, "nothing is drawn inside the start apron")
	check_almost(max_x, 34.0, 0.01, "nothing is drawn inside the end apron")
	var asphalt: Array = mesh.surface_get_arrays(RoadMeshBuilder.surface_index(mesh, RoadMeshBuilder.SURFACE_ASPHALT))
	var uv2: PackedVector2Array = asphalt[Mesh.ARRAY_TEX_UV2]
	var min_v := INF
	for uv in uv2:
		min_v = minf(min_v, uv.y)
	check_almost(min_v, segment.uv_origin_m + 8.0, 0.01, "UV2.y keeps the true arc distance after a trim")
	var swallowed := RoadMeshBuilder.build(segment, 25.0, 20.0)
	check_eq(swallowed.get_surface_count(), 0, "two aprons that cover the segment leave nothing to extrude")
	_dispose(net)


func test_paths_are_never_trimmed_and_streets_overlap_the_slab() -> void:
	_begin()
	var net := _network()
	var street := _line(net, Vector3(0, 0, 0), Vector3(40, 0, 0), _profile())
	var path := _line(net, Vector3(0, 0, 20), Vector3(40, 0, 20), _profile("walkway"))
	var aprons := {street.start_node_id: 9.0, path.start_node_id: 9.0}
	check_almost(RoadRoot.trim_at(street, street.start_node_id, aprons), 9.0 - RoadRoot.APRON_OVERLAP_M, 0.0001,
		"a street stops just inside the apron")
	check_almost(RoadRoot.trim_at(street, street.end_node_id, aprons), 0.0, 0.0001, "no slab, no trim")
	check_almost(RoadRoot.trim_at(path, path.start_node_id, aprons), 0.0, 0.0001, "a path keeps its own ribbon")
	_dispose(net)


func test_crosswalks_only_at_junctions_of_three_or_more_roads() -> void:
	_begin()
	var net := _network()
	var street := _line(net, Vector3(0, 0, 0), Vector3(60, 0, 0), _profile())
	var origin := street.uv_origin_m
	var bands := RoadRoot.crosswalk_bands(street, 8.0, 7.0, 3, 2)
	check_almost(bands[0], origin + 8.0 + RoadRoot.CROSSWALK_GAP_M, 0.0001, "start band begins at the apron edge")
	check_almost(bands[1] - bands[0], RoadRoot.CROSSWALK_DEPTH_M, 0.0001, "and is one crossing deep")
	check_eq(bands[2], -1.0, "a two-road corner gets no crossing")
	check_eq(bands[3], -1.0, "a two-road corner gets no crossing (to)")
	var both := RoadRoot.crosswalk_bands(street, 8.0, 7.0, 4, 3)
	check_almost(both[3], origin + 60.0 - 7.0 - RoadRoot.CROSSWALK_GAP_M, 0.0001, "end band ends at the far apron edge")
	check_true(both[2] < both[3], "end band is ordered from < to")
	var untrimmed := RoadRoot.crosswalk_bands(street, 0.0, 0.0, 3, 3)
	check_eq(untrimmed[0], -1.0, "no apron, no crossing")
	var short := RoadRoot.crosswalk_bands(street, 28.0, 28.0, 3, 3)
	check_eq(short[0], -1.0, "a stub between two aprons is too short for crossings")
	var path := _line(net, Vector3(0, 0, 20), Vector3(60, 0, 20), _profile("walkway"))
	check_eq(RoadRoot.crosswalk_bands(path, 8.0, 8.0, 3, 3)[0], -1.0, "paths never get crossings")
	_dispose(net)


func test_baked_road_textures_and_crosswalk_uniforms() -> void:
	_begin()
	for file_name in [
		"asphalt_albedo.png", "asphalt_normal.png", "sidewalk_albedo.png",
		"sidewalk_normal.png", "path_brick_albedo.png", "path_brick_normal.png",
	]:
		var path := RoadRoot.TEXTURE_DIR.path_join(file_name)
		check_true(FileAccess.file_exists(path), "%s is baked" % path)
	for shader_path in [RoadRoot.SHADER_PATH, RoadRoot.MARKINGS_SHADER_PATH]:
		var text := FileAccess.get_file_as_string(shader_path)
		for uniform in ["cross_start_from_m", "cross_start_to_m", "cross_end_from_m", "cross_end_to_m"]:
			check_true(text.contains("instance uniform float %s" % uniform), "%s declares %s" % [shader_path, uniform])


## A 1.2 m knoll under the middle of a flat-ended road: undraped, the straight node-to-node line
## runs through it; draped, every vertex clears it.
func _knoll(x: float, z: float) -> float:
	return 1.2 if absf(x - 20.0) < 4.0 and absf(z) < 8.0 else 0.0


func test_draped_road_never_dips_below_the_ground() -> void:
	_begin()
	var net := _network()
	var segment := _line(net, Vector3(0, 0, 0), Vector3(40, 0, 0), _profile())
	var flat := RoadMeshBuilder.build(segment)
	var flat_asphalt: PackedVector3Array = flat.surface_get_arrays(
		RoadMeshBuilder.surface_index(flat, RoadMeshBuilder.SURFACE_ASPHALT))[Mesh.ARRAY_VERTEX]
	var buried := false
	for v in flat_asphalt:
		if v.y < _knoll(v.x, v.z):
			buried = true
	check_true(buried, "without a ground sampler the straight line runs through the knoll")

	var draped := RoadMeshBuilder.build(segment, 0.0, 0.0, _knoll)
	for name in [RoadMeshBuilder.SURFACE_ASPHALT, RoadMeshBuilder.SURFACE_MARKINGS]:
		var vertices: PackedVector3Array = draped.surface_get_arrays(
			RoadMeshBuilder.surface_index(draped, name))[Mesh.ARRAY_VERTEX]
		var lowest_clearance := INF
		for v in vertices:
			lowest_clearance = minf(lowest_clearance, v.y - _knoll(v.x, v.z))
		check_true(lowest_clearance > 0.0, "draped %s clears the ground everywhere (%.3f m)" % [name, lowest_clearance])
	var sidewalk: PackedVector3Array = draped.surface_get_arrays(
		RoadMeshBuilder.surface_index(draped, RoadMeshBuilder.SURFACE_SIDEWALK))[Mesh.ARRAY_VERTEX]
	var deepest := INF
	for v in sidewalk:
		deepest = minf(deepest, v.y)
	check_true(deepest < 0.0, "the skirt over the knoll reaches back down to the flat ground")
	_dispose(net)


func test_junction_slab_is_raised_over_the_ground() -> void:
	_begin()
	var net := _network()
	var center := net.add_node(Vector3(0, 0, 0))
	for target in [Vector3(40, 0, 0), Vector3(-40, 0, 0), Vector3(0, 0, 40)]:
		var other := net.add_node(target)
		net.add_segment(center.id, other.id, _profile())
	var incident: Array = []
	for raw_id in center.segment_ids:
		incident.append(net.get_segment(raw_id))
	var bump := func(_x: float, _z: float) -> float: return 0.5
	var flat := RoadIntersectionBuilder.build(center, incident)
	var raised := RoadIntersectionBuilder.build(center, incident, bump)
	check_true(bool(raised["ok"]), "a raised junction still builds")
	check_almost(float(flat["surface_y"]), 0.0, 0.0001, "no sampler, the slab sits at the node")
	check_true(float(raised["surface_y"]) > 0.5, "with ground at 0.5 m the slab clears it")
	_dispose(net)


func test_bulldozing_a_road_is_one_undoable_step() -> void:
	_begin()
	var net := _network()
	var keep := _line(net, Vector3(0, 0, 0), Vector3(40, 0, 0), _profile())
	var doomed := net.add_segment(keep.end_node_id, net.add_node(Vector3(40, 0, 40)).id, _profile())
	var doomed_id := doomed.id
	var nodes_before := net.get_node_count()
	var balance := EconomyManager.get_balance_cents()
	check_true(CommandStack.commit(RemoveRoadCommand.new(net, doomed_id)), "the removal commits")
	check_true(net.get_segment(doomed_id) == null, "the segment is gone")
	check_eq(net.get_node_count(), nodes_before - 1, "its now-orphaned far node is pruned")
	check_true(net.get_segment(keep.id) != null, "the road it joined is untouched")
	check_eq(EconomyManager.get_balance_cents(), balance, "bulldozing is free and refunds nothing")
	check_true(CommandStack.undo(), "undo")
	check_true(net.get_segment(doomed_id) != null, "undo restores the same segment id")
	check_eq(net.get_node_count(), nodes_before, "and its node")
	check_true(CommandStack.redo(), "redo")
	check_true(net.get_segment(doomed_id) == null, "redo removes it again")
	check_false(RemoveRoadCommand.new(net, &"no_such_segment").execute(), "a missing segment is refused")
	_dispose(net)


## The junction ring invariants (surface names, curb clearance, band width, corner symmetry) are
## owned by tests/test_road_math_rings.gd, outside this file, so a rewrite here cannot drop them.
func test_three_way_and_five_way_junctions() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	for arms in [3, 5]:
		var centre := net.add_node(Vector3.ZERO)
		var incident: Array[RoadSegment] = []
		for i in arms:
			var angle := TAU * float(i) / float(arms)
			var other := net.add_node(Vector3(cos(angle), 0.0, sin(angle)) * 40.0)
			incident.append(net.add_segment(centre.id, other.id, street))
		check_true(RoadIntersectionBuilder.needs_slab(centre, incident), "%d-way needs a slab" % arms)
		var planned := RoadIntersectionBuilder.plan(centre, incident)
		check_true(bool(planned["ok"]), "%d-way union builds" % arms)
		if not bool(planned["ok"]):
			continue
		var pavement: PackedVector2Array = planned["pavement"]
		var area := absf(Geom2D.signed_area(pavement))
		var width := street.get_total_width()
		# A paved apron, not a token ring: the corner fillets eat most of a full annulus, so the
		# bound is half the road's squared width (a 3-way comes out around 217 m²).
		check_true(area >= width * width * 0.5, "%d-way pavement area (%.0f) >= w²/2 (%.0f)" % [arms, area, width * width * 0.5])
		check_false(Geom2D.triangulate(pavement).is_empty(), "%d-way pavement triangulates" % arms)
		var built := RoadIntersectionBuilder.build(centre, incident)
		check_true(bool(built["ok"]), "%d-way mesh builds" % arms)
		var half := street.get_total_width() * 0.5
		var reach := 0.0
		for point in pavement:
			reach = maxf(reach, point.length())
		# A 3-way at 120° has its corner at half/sin60°, a 5-way at 72° at half/sin36°: the apron
		# must reach it, or the corner is a disc notch instead of a paved point.
		var corner := RoadIntersectionBuilder.curb_half(street) / sin(PI / float(arms))
		check_true(reach >= corner - 0.5, "%d-way apron reaches the curb corner (%.1f >= %.1f)" % [arms, reach, corner])
		net.clear()

	_dispose(net)


## The preview's dash walk must always advance. 4.5 m is exactly 2.5 dash periods: `fmod()` leaves
## ~1e-16 of a metre there, the pre-fix loop added that as its own step and never ended, and the
## first real pointer motion over a 30 m stroke froze the whole game.
func test_preview_dash_walk_always_advances() -> void:
	_begin()
	var edge := RoadPreview.dash_spans(0.0, 4.5)
	check_true(edge.size() >= 2, "a stroke that lands on a dash boundary still terminates")
	check_almost(edge[0], 0.0, 0.0001, "the first dash starts at the stroke start")
	var spans := RoadPreview.dash_spans(0.0, 30.016)
	check_true(spans.size() / 2 >= 20, "a 30 m stroke gets its dashes (%d)" % (spans.size() / 2))
	var covered := 0.0
	var monotone := true
	for i in range(0, spans.size() - 1, 2):
		covered += spans[i + 1] - spans[i]
		monotone = monotone and spans[i + 1] >= spans[i] and spans[i + 1] <= 30.016 + 0.0001
	check_true(monotone, "every dash runs forward and stays inside the stroke")
	check_true(covered > 10.0, "the dashes cover a real share of the stroke (%.1f m)" % covered)


func test_junction_needs_slab_rules() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var west := net.add_node(Vector3(-40, 0, 0))
	var centre := net.add_node(Vector3.ZERO)
	var east := net.add_node(Vector3(40, 0, 0))
	var first := net.add_segment(west.id, centre.id, street)
	var second := net.add_segment(centre.id, east.id, street)
	var straight: Array[RoadSegment] = [first, second]
	check_false(RoadIntersectionBuilder.needs_slab(centre, straight), "a straight continuation butts cleanly")

	var turn := net.add_node(Vector3(0, 0, 40))
	var third := net.add_segment(centre.id, turn.id, street)
	var corner: Array[RoadSegment] = [first, third]
	check_true(RoadIntersectionBuilder.needs_slab(centre, corner), "a 90° corner needs a slab")

	var dead_end: Array[RoadSegment] = [first]
	check_true(RoadIntersectionBuilder.needs_slab(west, dead_end), "a dead end gets a cap")

	var walkway := net.add_segment(west.id, net.add_node(Vector3(-80, 0, 0)).id, _profile("walkway"))
	var ribbon_end: Array[RoadSegment] = [walkway]
	check_false(
		RoadIntersectionBuilder.needs_slab(west, ribbon_end),
		"a walkway dead end keeps its own cap (an asphalt disc would poke past the ribbon)"
	)
	var trail_corner := net.add_node(Vector3(0, 0, 0))
	var bend := net.add_node(Vector3(20, 0, 0))
	var trail := net.add_node(Vector3(0, 0, 20))
	var first_trail := net.add_segment(trail_corner.id, bend.id, _profile("walkway"))
	var second_trail := net.add_segment(trail_corner.id, trail.id, _profile("walkway"))
	var ribbons: Array[RoadSegment] = [first_trail, second_trail]
	check_false(
		RoadIntersectionBuilder.needs_slab(trail_corner, ribbons),
		"two paths meeting at a corner need no asphalt slab under the ribbons"
	)
	_dispose(net)


## A steep arm is not refused any more: `build()` raises the slab clear of the highest ground
## under it and returns the raise, and RoadMeshBuilder lifts the arm's end onto the slab. The old
## 0.5 m veto rejected joints the builder reconciles -- a hilly arm lost its slab, curb ring and
## crosswalks entirely, which the pointer acceptance caught as a missing corner.
func test_steep_arm_junction_raises_instead_of_refusing() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var centre := net.add_node(Vector3.ZERO)
	var high := net.add_node(Vector3(0, 4.0, 12))
	var flat := net.add_node(Vector3(40, 0, 0))
	var climb := net.add_segment(centre.id, high.id, street)
	var level := net.add_segment(centre.id, flat.id, street)
	var incident: Array[RoadSegment] = [climb, level]
	check_true(bool(RoadIntersectionBuilder.plan(centre, incident)["ok"]), "a 4 m rise arms builds its junction")
	var ground := func(_x: float, _z: float) -> float: return 2.0
	var built := RoadIntersectionBuilder.build(centre, incident, ground)
	check_true(bool(built["ok"]), "the raised junction mesh builds")
	# build() reports the height it used (surface_y), not a separate `raise`; the raise is
	# necessarily derived so this test cannot pass on a key the builder never sets.
	var raise := float(built.get("surface_y", centre.position.y)) - centre.position.y
	check_true(raise > 1.0, "the slab reports the raise the arms need (%.2f m)" % raise)
	check_true(float(built["surface_y"]) > centre.position.y + 1.0, "the slab sits clear of the ground")
	_dispose(net)


## The raise must land ON the joint, not somewhere along the arm: a trimmed arm is lifted by the
## junction's full `raise` at its first sample. The old lerp scaled by the full segment length, so
## a 9.1 m trim on a 26 m arm received only 65 % of the raise and hung below the slab -- the seam
## the deleted elevation veto used to hide.
func test_trimmed_arm_meets_a_raised_slab() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var centre := net.add_node(Vector3.ZERO)
	var east := net.add_node(Vector3(26, 0, 0))
	var north := net.add_node(Vector3(0, 0, 26))
	var arm := net.add_segment(centre.id, east.id, street)
	var side := net.add_segment(centre.id, north.id, street)
	var incident: Array[RoadSegment] = [arm, side]
	var ground := func(_x: float, _z: float) -> float: return 2.0
	var slab := RoadIntersectionBuilder.build(centre, incident, ground)
	check_true(bool(slab["ok"]), "the raised slab builds")
	# build() returns surface_y, not the raise; RoadRoot._ensure_slab derives the same value.
	var surface_y := float(slab["surface_y"])
	var raise := maxf(surface_y - centre.position.y, 0.0)
	# The slab's own asphalt sits SURFACE_LIFT_M over its surface, minus the sink.
	var slab_asphalt_y := surface_y - RoadIntersectionBuilder.SLAB_SINK_M + RoadMeshBuilder.SURFACE_LIFT_M
	check_true(raise > 0.5, "the slab sits clear of the ground (%.2f m)" % raise)
	var trim := maxf(RoadIntersectionBuilder.apron_reach(centre, incident) - RoadRoot.APRON_OVERLAP_M, 0.0)
	var mesh := RoadMeshBuilder.build(arm, 0.0, trim, Callable(), 0.0, raise)
	check_true(mesh.get_surface_count() > 0, "the trimmed arm builds")
	if mesh.get_surface_count() == 0:
		_dispose(net)
		return
	var edge := arm.sample_point(arm.get_length() - trim)
	var edge_xz := Vector2(edge.x, edge.z)
	var gap := INF
	for vertex in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
		if Vector2(vertex.x, vertex.z).distance_to(edge_xz) < 0.75:
			gap = minf(gap, absf(vertex.y - slab_asphalt_y))
	check_true(gap < 0.05, "the arm's asphalt row at the apron meets the slab's asphalt (%.3f m gap)" % gap)
	_dispose(net)


## A climbing arm carries the junction's full raise at its apron edge, whatever its own grade:
## the lift used to be scaled by trim/full_length, so a 6.7 m trim on a 26 m arm got 26 % of it.
func test_climbing_arm_is_lifted_by_the_full_raise_at_its_apron() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var centre := net.add_node(Vector3.ZERO)
	var high := net.add_node(Vector3(0, 4.0, 26))
	var far := net.add_node(Vector3(26, 0, 0))
	var climb := net.add_segment(centre.id, high.id, street)
	var side := net.add_segment(centre.id, far.id, street)
	var incident: Array[RoadSegment] = [climb, side]
	var ground := func(_x: float, _z: float) -> float: return 2.0
	var slab := RoadIntersectionBuilder.build(centre, incident, ground)
	var raise := maxf(float(slab["surface_y"]) - centre.position.y, 0.0)
	var trim := maxf(RoadIntersectionBuilder.apron_reach(centre, incident) - RoadRoot.APRON_OVERLAP_M, 0.0)
	var mesh := RoadMeshBuilder.build(climb, trim, 0.0, Callable(), raise, 0.0)
	check_true(mesh.get_surface_count() > 0, "the climbing arm builds")
	if mesh.get_surface_count() == 0:
		_dispose(net)
		return
	var apron := climb.sample_point(trim)
	var apron_xz := Vector2(apron.x, apron.z)
	var top := -INF
	for vertex in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
		if Vector2(vertex.x, vertex.z).distance_to(apron_xz) < 0.75:
			top = maxf(top, vertex.y)
	var want := apron.y + raise + RoadMeshBuilder.SURFACE_LIFT_M
	check_true(absf(top - want) < 0.05, "the apron row carries the full raise (%.3f vs %.3f m)" % [top, want])
	_dispose(net)


func test_disc_fallback_on_untriangulable_pavement() -> void:
	_begin()
	var bow_tie := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 10), Vector2(10, 0), Vector2(0, 10)
	])
	var built := RoadIntersectionBuilder.mesh_from(bow_tie, 0.0)
	check_true(bool(built["fallback"]), "a self-intersecting pavement falls back to the disc")
	var mesh: ArrayMesh = built["mesh"]
	check_true(mesh.get_surface_count() >= 1, "the fallback still builds geometry")


func test_junction_ring_keeps_sidewalk_off_the_carriageway() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var centre := net.add_node(Vector3.ZERO)
	var west := net.add_node(Vector3(-40, 0, 0))
	var fork := net.add_node(Vector3(40, 0, -40))
	var arm := net.add_segment(centre.id, west.id, street)
	var other := net.add_segment(centre.id, fork.id, street)
	var half := RoadIntersectionBuilder.curb_half(street)
	# The junction used half the *cross-section* as its carriageway, which put the curb two metres
	# out and left every clip and apron straddling the sidewalks. The curb is the asphalt edge.
	check_true(
		absf(half - (street.get_total_width() - 2.0 * street.get_sidewalk_width()) * 0.5) < 0.01,
		"the junction curb sits at the asphalt edge (%.2f m)" % half
	)
	var incident: Array[RoadSegment] = [arm, other]
	var built := RoadIntersectionBuilder.build(centre, incident)
	check_true(bool(built["ok"]), "the fork junction builds")
	_dispose(net)


func test_dead_end_cap_wraps_half_a_turn() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var end := net.add_node(Vector3.ZERO)
	var far := net.add_node(Vector3(40, 0, 0))
	var only := net.add_segment(end.id, far.id, street)
	var incident: Array[RoadSegment] = [only]
	var built := RoadIntersectionBuilder.build(end, incident)
	check_true(bool(built["ok"]), "a dead end builds")
	var mesh: ArrayMesh = built["mesh"]
	var sidewalk := mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	# The arm runs along +x, so the cap has to sweep 90°..270° behind the node and stop on both
	# curb lines instead of wrapping back toward the road.
	var least := INF
	var most := -INF
	for vertex in sidewalk:
		if vertex.x > 0.0:
			continue
		var angle := rad_to_deg(atan2(vertex.z, vertex.x))
		if angle < 0.0:
			angle += 360.0
		least = minf(least, angle)
		most = maxf(most, angle)
	check_true(least <= 95.0, "the cap reaches the curb line behind the node (%.0f°)" % least)
	check_true(most >= 265.0, "the cap reaches the far curb line (%.0f°)" % most)
	check_true(least >= 85.0 and most <= 275.0, "the cap stops on the curb lines (%.0f°..%.0f°)" % [least, most])
	_dispose(net)


# --- graph ------------------------------------------------------------------

func test_node_snapping_and_cell_index() -> void:
	_begin()
	var net := _network()
	var segment := _line(net, Vector3(0, 0, 0), Vector3(0, 0, 40), _profile())

	check_true(net.find_node_within(Vector2(1.0, 1.0), 3.0) != null, "a node within 3 m snaps")
	check_true(net.find_node_within(Vector2(0.0, 4.0), 3.0) == null, "4 m away does not snap")

	var edges := net.query_edges_in_rect(Rect2(-20, -1, 40, 2))
	check_true(edges.size() >= 2, "both curbs are published in the rect")
	var right_curb_found := false
	var left_curb_found := false
	for raw in edges:
		var edge: Dictionary = raw
		check_true(edge.has("half_width"), "edges publish half_width for the lot tools")
		check_true(edge.has("sidewalk_width"), "edges publish sidewalk_width for the lot tools")
		check_almost(float(edge["half_width"]), 7.8, 0.001, "half width is 7.8 m")
		var a: Vector2 = edge["a"]
		if int(edge["side"]) == 1:
			right_curb_found = true
			check_almost(a.x, -7.8, 0.001, "side +1 is the right-hand curb")
		else:
			left_curb_found = true
			check_almost(a.x, 7.8, 0.001, "side -1 is the left-hand curb")
	check_true(right_curb_found and left_curb_found, "both sides are emitted exactly once per edge")
	check_true(net.query_edges_in_rect(Rect2(100, 100, 10, 10)).is_empty(), "empty rect is empty")

	var nearest := net.nearest_segment(Vector2(20, 20))
	check_true(nearest.has("segment_id"), "nearest_segment finds the road")
	if nearest.has("segment_id"):
		check_almost(float(nearest["distance"]), 20.0, 0.2, "distance is measured to the centreline")
		check_almost((nearest["point"] as Vector2).x, 0.0, 0.2, "nearest point is on the centreline")
	check_true(net.nearest_segment(Vector2(500, 500)).is_empty(), "nothing far away")
	check_eq(segment.id, nearest.get("segment_id"), "the right segment id comes back")
	_dispose(net)


func test_revision_bumps_and_segments_prune() -> void:
	_begin()
	var net := _network()
	var start := net.add_node(Vector3.ZERO)
	var revision := net.get_revision()
	var end := net.add_node(Vector3(10, 0, 0))
	var segment := net.add_segment(start.id, end.id, _profile())
	check_true(net.get_revision() > revision, "adding a segment bumps the revision")
	check_eq(net.get_node_count(), 2, "two nodes")

	check_true(net.remove_segment(segment.id), "remove_segment succeeds")
	check_eq(net.get_segment_count(), 0, "segment removed")
	check_eq(net.get_node_count(), 0, "isolated nodes are pruned")
	check_false(net.remove_segment(segment.id), "removing twice is refused")
	_dispose(net)


func test_split_conserves_length_and_guards_the_ends() -> void:
	_begin()
	var net := _network()
	var segment := _line(net, Vector3(0, 0, 0), Vector3(60, 0, 0), _profile())
	var original := segment.get_length()

	var result := net.split_segment(segment.id, Vector2(30, 0))
	check_true(bool(result["ok"]), "splitting mid-span succeeds")
	check_eq(net.get_node_count(), 3, "split inserts one node")
	check_eq(net.get_segment_count(), 2, "split leaves two segments")
	if bool(result["ok"]):
		var first := net.get_segment(result["segment_a"])
		var second := net.get_segment(result["segment_b"])
		check_true(first != null and second != null, "both halves exist")
		if first != null and second != null:
			check_almost(first.get_length() + second.get_length(), original, 0.01, "lengths sum to the original")
			check_almost(first.get_length(), 30.0, 0.01, "split point is 30 m along")
		check_eq(first.start_node_id, segment.start_node_id, "the first half keeps the original start id")
		check_eq(second.end_node_id, segment.end_node_id, "the second half keeps the original end id")

	var too_close := net.split_segment(net.get_segments()[0].id, Vector2(1, 0))
	check_false(bool(too_close["ok"]), "a split within 2 m of a node is refused")
	check_true(String(too_close["reason"]).contains("junction"), "the reason names the junction guard")
	_dispose(net)


func test_removing_a_node_removes_its_segments() -> void:
	_begin()
	var net := _network()
	var centre := net.add_node(Vector3.ZERO)
	var east := net.add_node(Vector3(30, 0, 0))
	var west := net.add_node(Vector3(-30, 0, 0))
	net.add_segment(centre.id, east.id, _profile())
	net.add_segment(centre.id, west.id, _profile())
	check_true(net.remove_node(centre.id), "removing a node succeeds")
	check_eq(net.get_segment_count(), 0, "its segments are gone")
	check_eq(net.get_node_count(), 2, "the other nodes stay")
	_dispose(net)


# --- acute-angle matrix -----------------------------------------------------

func test_acute_angle_matrix() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var origin := net.add_node(Vector3.ZERO)
	var east := net.add_node(Vector3(40, 0, 0))
	net.add_segment(origin.id, east.id, street)

	var cases := [
		[180.0, true],
		[150.0, true],
		[90.0, true],
		[45.0, true],
		[30.0, false],
		[0.0, false],
	]
	for entry in cases:
		var angle := float(entry[0])
		var accept := bool(entry[1])
		var direction := Vector3(cos(deg_to_rad(angle)), 0.0, sin(deg_to_rad(angle)))
		var plan := net.plan_placement(origin.id, origin.position, origin.position + direction * 30.0, street)
		check_eq(bool(plan["ok"]), accept, "%.0f° is %s" % [angle, "accepted" if accept else "refused"])
		if not accept:
			check_true(String(plan["reason"]).contains("acute"), "%.0f° refusal names the angle" % angle)
	_dispose(net)


# --- commands ---------------------------------------------------------------

func test_road_command_charges_and_refunds_exactly() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var before := EconomyManager.get_balance_cents()
	var plan := net.plan_placement(&"", Vector3.ZERO, Vector3(50, 0, 0), street)
	check_true(bool(plan["ok"]), "a 50 m straight run plans")
	check_eq(int(plan["charge_cents"]), 203_600, "the plan quotes 50 m of street")

	var command := RoadCommand.new(net, plan)
	check_true(CommandStack.commit(command), "the command commits")
	check_eq(EconomyManager.get_balance_cents(), before - 203_600, "execute charged the plan")
	check_eq(net.get_segment_count(), 1, "one segment built")
	check_eq(net.get_node_count(), 2, "two nodes created")
	var built_id := String(net.get_segments()[0].id)

	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(net.get_segment_count(), 0, "undo removes the segment")
	check_eq(net.get_node_count(), 0, "undo removes its nodes")
	check_eq(EconomyManager.get_balance_cents(), before, "undo refunds exactly")

	check_true(CommandStack.redo(), "redo succeeds")
	check_eq(net.get_segment_count(), 1, "redo re-creates the segment")
	check_eq(String(net.get_segments()[0].id), built_id, "redo reuses the same segment id")
	check_eq(EconomyManager.get_balance_cents(), before - 203_600, "redo charges again")
	_dispose(net)


func test_road_command_refuses_without_funds() -> void:
	_begin()
	var net := _network()
	EconomyManager.set_balance_cents(1_000)
	var plan := net.plan_placement(&"", Vector3.ZERO, Vector3(50, 0, 0), _profile())
	var command := RoadCommand.new(net, plan)
	check_false(CommandStack.commit(command), "an unaffordable road is refused")
	check_eq(net.get_segment_count(), 0, "nothing is built")
	check_eq(EconomyManager.get_balance_cents(), 1_000, "nothing is charged")
	_dispose(net)


func test_placement_across_a_road_makes_a_four_way_junction() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	_line(net, Vector3(0, 0, -40), Vector3(0, 0, 40), street)
	var before := EconomyManager.get_balance_cents()
	var plan := net.plan_placement(&"", Vector3(-50, 0, 0), Vector3(50, 0, 0), street)
	check_true(bool(plan["ok"]), "crossing a road plans")
	check_eq(int(plan["charge_cents"]), 407_200, "the whole 100 m is charged")
	var command := RoadCommand.new(net, plan)
	check_true(CommandStack.commit(command), "the crossing commits as one command")
	check_eq(net.get_segment_count(), 4, "the host splits in two and the new road is two spans")
	check_eq(net.get_node_count(), 5, "two new ends plus the crossing")

	var junction := net.find_node_within(Vector2(0, 0), 1.0)
	check_true(junction != null, "a junction node exists at the crossing")
	if junction != null:
		check_eq(junction.incident_count(), 4, "two host halves and two new halves meet there")

	check_true(CommandStack.undo(), "undo of a crossing succeeds")
	check_eq(net.get_segment_count(), 1, "undo restores the single original road")
	check_eq(net.get_node_count(), 2, "and its two nodes")
	check_eq(EconomyManager.get_balance_cents(), before, "and the treasury")
	_dispose(net)


func test_placement_starting_mid_span_splits_the_host_road() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	_line(net, Vector3(0, 0, -40), Vector3(0, 0, 40), street)
	var plan := net.plan_placement(&"", Vector3(0, 0, 0), Vector3(50, 0, 0), street)
	check_true(bool(plan["ok"]), "starting on a road plans")
	check_true(CommandStack.commit(RoadCommand.new(net, plan)), "the T junction commits")
	check_eq(net.get_segment_count(), 3, "host split in two plus the new road")
	var middle := net.find_node_within(Vector2(0, 0), 1.0)
	check_true(middle != null, "the split node is at the start point")
	if middle != null:
		check_eq(middle.incident_count(), 3, "start node is a T junction")
	_dispose(net)


func test_a_shallow_branch_onto_a_mid_span_is_refused() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	_line(net, Vector3(0, 0, -40), Vector3(0, 0, 40), street)
	# 20° off the host's own direction, starting on its centreline - the case the 45° rule exists
	# for. The host passes through the split in both directions, so either half can be too acute.
	var shallow := Vector3(sin(deg_to_rad(20.0)), 0.0, cos(deg_to_rad(20.0))) * 30.0
	var refused := net.plan_placement(&"", Vector3.ZERO, shallow, street)
	check_false(bool(refused["ok"]), "a 20° branch on a mid-span is refused")
	check_true(String(refused["reason"]).contains("acute"), "and says the angle is acute")
	check_eq(net.get_segment_count(), 1, "a refused plan splits nothing")
	var square := net.plan_placement(&"", Vector3.ZERO, Vector3(30, 0, 0), street)
	check_true(bool(square["ok"]), "the same click at 90° still plans")
	check_eq(net.get_segment_count(), 1, "and planning still mutates nothing")
	_dispose(net)


func test_curve_bulge_is_clamped_so_the_road_cannot_fold() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var plan := net.plan_placement(&"", Vector3.ZERO, Vector3(40, 0, 0), street, true, 500.0)
	check_true(bool(plan["ok"]), "an absurd bulge still plans")
	var draft: PackedVector3Array = plan["draft"]
	var flat := PackedVector2Array()
	var widest := 0.0
	for point in draft:
		flat.append(Vector2(point.x, point.z))
		widest = maxf(widest, absf(point.z))
	check_true(_polyline_is_simple(flat), "the clamped curve is simple, not folded")
	check_true(widest <= 40.0 * 0.75 * 0.6 + 0.5, "the bend stays inside the clamp")
	_dispose(net)


func test_saving_a_custom_profile_twice_overwrites_one_file() -> void:
	_begin()
	var net := _network()
	var tool := _make_tool(net)
	tool.set_option(&"save_profile", 1)
	var first_id := tool.draft.profile_id
	check_eq(String(tool.draft.display_name), "Street (custom)", "the saved profile is marked custom")
	check_eq(_library.user_profile_count(), 1, "one user profile on disk")
	tool.set_option(&"save_profile", 1)
	check_eq(String(tool.draft.display_name), "Street (custom)", "a second save does not stack suffixes")
	check_eq(tool.draft.profile_id, first_id, "and overwrites the same file instead of copying")
	check_eq(_library.user_profile_count(), 1, "still exactly one user profile")
	if not String(first_id).is_empty():
		DirAccess.remove_absolute("%s/%s.tres" % [RoadProfileLibrary.USER_DIR, first_id])
	_dispose(tool)
	_dispose(net)


func test_split_command_restores_the_original_segment() -> void:
	_begin()
	var net := _network()
	var segment := _line(net, Vector3(0, 0, 0), Vector3(60, 0, 0), _profile())
	var original_id := String(segment.id)
	check_true(CommandStack.commit(SplitSegmentCommand.new(net, segment.id, Vector2(30, 0))), "split command commits")
	check_eq(net.get_segment_count(), 2, "two segments after the split")
	check_true(CommandStack.undo(), "split command undoes")
	check_eq(net.get_segment_count(), 1, "one segment is back")
	check_eq(String(net.get_segments()[0].id), original_id, "with its original id")
	check_almost(net.get_segments()[0].get_length(), 60.0, 0.01, "and its original length")
	check_eq(net.get_node_count(), 2, "and only its two nodes")

	var refused := SplitSegmentCommand.new(net, net.get_segments()[0].id, Vector2(1, 0))
	check_false(CommandStack.commit(refused), "a split at the very end is refused")
	check_true(_toast_contains("junction"), "the refusal reaches the player as a toast")
	_dispose(net)


# --- tool -------------------------------------------------------------------

func test_tool_options_match_the_skill_table() -> void:
	_begin()
	var net := _network()
	var tool := _make_tool(net)
	var ids: Array = []
	for option in tool.get_option_specs():
		ids.append(option.id)
	# User decision 2026-12-10: the cross-section is picked from the Landscape >
	# Roads thumbnail grid, so the bar keeps only the gesture options.
	check_eq(ids, [&"mode", &"snap", &"angle_step"], "the bar keeps only the gesture options")

	var specs: Array[ToolOption] = tool.get_option_specs()
	var by_id: Dictionary = {}
	for option in specs:
		by_id[option.id] = option
	check_eq(by_id[&"mode"].kind, ToolOption.Kind.SELECT, "mode is a select")
	check_eq(by_id[&"snap"].kind, ToolOption.Kind.TOGGLE, "snap is a toggle")

	tool.set_option(&"mode", "Curve")
	check_eq(tool.mode, 1, "a label selects a mode")
	tool.set_option(&"mode", 0)
	check_eq(tool.mode, 0, "an index selects a mode")
	tool.set_option(&"lane_fwd", 3)
	check_eq(tool.draft.lane_fwd, 3, "lane count edits the draft")
	tool.set_option(&"lane_fwd", 99)
	check_eq(tool.draft.lane_fwd, 3, "lane count clamps")
	tool.set_option(&"lane_width", 9.0)
	check_almost(tool.draft.lane_width, 4.0, 0.001, "lane width clamps to 4 m")
	tool.set_option(&"median_type", "Planted")
	check_eq(int(tool.draft.median_type), int(RoadProfile.Median.PLANTED), "the median type selects")
	check_true(tool.draft.get_median_width() >= 2.5, "a planted median gets a real width")
	tool.set_option(&"profile", 4)
	check_true(tool.draft.is_path(), "selecting Pedestrian Path swaps in a path draft")
	check_almost(tool.draft.get_total_width(), 3.2, 0.001, "and its width")
	tool.set_option(&"lane_fwd", 2)
	check_eq(tool.draft.lane_fwd, 0, "lane counts are inert on a path profile")
	_dispose(tool)
	_dispose(net)


func test_tool_cost_preview_equals_the_command_charge() -> void:
	_begin()
	var net := _network()
	var tool := _make_tool(net)
	var before := EconomyManager.get_balance_cents()

	check_true(_press(tool, 0.0, 0.0), "the first click arms the tool")
	check_true(tool.is_armed(), "the tool reports itself armed")
	_move(tool, 50.0, 0.0)
	var preview := tool.get_cost_preview()
	check_true(bool(preview["valid"]), "the 50 m draft is valid")
	check_eq(int(preview["total_cents"]), -203_600, "the preview quotes the plan")
	check_eq((preview["items"] as Array).size(), 2, "one price row plus the width row")
	check_true(bool(preview["affordable"]), "the road is affordable")

	check_true(_press(tool, 50.0, 0.0), "the second click commits")
	check_eq(net.get_segment_count(), 1, "one segment placed")
	check_eq(
		EconomyManager.get_balance_cents(), before + int(preview["total_cents"]),
		"the charge equals the preview"
	)
	check_false(tool.is_armed(), "the tool disarms after placing")
	_dispose(tool)
	_dispose(net)


func test_tool_refuses_a_sliver_with_a_visible_reason() -> void:
	_begin()
	var net := _network()
	_line(net, Vector3(0, 0, 0), Vector3(40, 0, 0), _profile())
	var tool := _make_tool(net)
	tool.set_option(&"angle_step", 2)
	check_true(_press(tool, 0.0, 0.0), "arming on the existing node")
	tool.handle_pointer(InputEventMouseMotion.new(), _hit(25.98, 15.0))
	check_false(_press(tool, 25.98, 15.0), "the 30° sliver is refused")
	check_eq(net.get_segment_count(), 1, "nothing was built")
	check_true(_toast_contains("45"), "the reason is visible as a toast")
	check_true(tool.is_armed(), "the tool stays armed so the angle can be fixed")
	check_eq(CommandStack.get_undo_count(), 0, "a refusal pushes no command")
	tool.cancel()
	check_false(tool.is_armed(), "Esc cancels the draft")
	_dispose(tool)
	_dispose(net)


func test_street_scale_and_residential_parking() -> void:
	_begin()
	var limit := _profile("alley").get_total_width() * 3.0
	for row in RoadProfileLibrary.picker_variants():
		var profile := RoadProfile.from_dict(row["profile"])
		check_true(profile.get_total_width() <= limit + 0.0001, "%s fits the street envelope" % row["id"])
		var built := _library.get_profile(profile.profile_id)
		if built != null:
			check_eq(profile.signature(), built.signature(), "picker matches built-in %s" % row["id"])
		if profile.kind == RoadProfile.Kind.STREET and profile.median_type == RoadProfile.Median.NONE:
			check_true(profile.parking_r == RoadProfile.Parking.PARALLEL, "residential parking")
			for stripe in profile.get_marking_bands():
				check_true(absf(float(stripe["a"])) > 1.0, "no residential centre paint")


func test_move_and_replace_keep_identity_and_refund_one_gesture() -> void:
	_begin()
	var net := _network()
	var segment := _line(net, Vector3.ZERO, Vector3(30, 0, 0), _profile())
	var tool := _make_tool(net)
	var balance := EconomyManager.get_balance_cents()
	tool.set_option(&"mode", "Move")
	tool.set_option(&"angle_step", "Free")
	check_true(_press(tool, 30, 0), "move an existing tip")
	tool.handle_pointer(_button(false), _hit(30, 0))
	_move(tool, 40, 15)
	check_eq(net.get_segment(segment.id).get_end_position(), Vector3(30, 0, 0), "preview leaves graph intact")
	check_true(_press(tool, 40, 15), "move by click")
	check_eq(net.get_segment(segment.id).get_end_position(), Vector3(40, 0, 15), "moved tip")
	tool.use_profile(_profile("avenue"))
	tool.set_option(&"mode", "Replace")
	check_true(_press(tool, 20, 7.5), "replace street")
	check_eq(net.get_segment(segment.id).profile.profile_id, &"avenue", "same segment, new section")
	check_eq(CommandStack.get_undo_count(), 2, "two edits")
	CommandStack.undo()
	check_eq(net.get_segment(segment.id).profile.profile_id, &"street", "undo upgrade")
	CommandStack.undo()
	check_eq(net.get_segment(segment.id).get_end_position(), Vector3(30, 0, 0), "undo move")
	check_eq(EconomyManager.get_balance_cents(), balance, "full refund")
	_dispose(tool)
	_dispose(net)


func test_tool_angle_step_snaps_the_direction() -> void:
	_begin()
	var net := _network()
	var tool := _make_tool(net)
	tool.set_option(&"snap", false)
	tool.set_option(&"angle_step", 0)
	_press(tool, 0.0, 0.0)
	_move(tool, 5.0, 20.0)
	_move(tool, 40.0, 10.0)
	_press(tool, 40.0, 10.0)
	check_eq(net.get_segment_count(), 1, "a 14° drag still places a road")
	if net.get_segment_count() == 1:
		var end := net.get_segments()[0].get_end_position()
		check_almost(end.z, 0.0, 0.001, "45° snapping flattens the 14° drag onto +X")
	_dispose(tool)
	_dispose(net)


func test_tool_curve_mode_bends_the_cubic() -> void:
	_begin()
	var net := _network()
	var tool := _make_tool(net)
	tool.set_option(&"mode", "Curve")
	tool.set_option(&"snap", false)
	check_true(_press(tool, 0.0, 0.0), "curve mode arms")
	_move(tool, 60.0, 0.0)
	_move_shift(tool, 30.0, 20.0)
	check_true(_press(tool, 60.0, 0.0), "curve mode commits")
	check_eq(net.get_segment_count(), 1, "one curve placed")
	if net.get_segment_count() == 1:
		var segment := net.get_segments()[0]
		check_true(segment.is_curve, "the segment is flagged as a curve")
		var middle := segment.sample_point(segment.get_length() * 0.5)
		check_true(middle.z > 10.0, "the midpoint bulges to the drag side (%.1f m)" % middle.z)
		check_almost(middle.z, 15.0, 2.0, "0.75 x the 20 m bulge")
	_dispose(tool)
	_dispose(net)


# --- facade -----------------------------------------------------------------

func test_service_delegates_and_degrades_without_a_network() -> void:
	_begin()
	RoadService.set_network(null)
	check_false(RoadService.is_ready(), "no network -> not ready")
	check_true(RoadService.get_segments().is_empty(), "no segments")
	check_true(RoadService.get_nodes().is_empty(), "no nodes")
	check_eq(RoadService.get_segment(&"missing"), null, "no segment by id")
	check_true(RoadService.query_edges_in_rect(Rect2(-200, -200, 400, 400)).is_empty(), "no edges")
	check_eq(RoadService.nearest_segment(Vector2.ZERO), {}, "no nearest segment")
	check_eq(RoadService.get_revision(), 0, "revision 0")
	check_eq(RoadService.save_state(), {}, "nothing to save")

	var net := _network()
	var segment := _line(net, Vector3(0, 0, 0), Vector3(40, 0, 0), _profile())
	RoadService.set_network(net)
	check_true(RoadService.is_ready(), "attached network is ready")
	check_eq(RoadService.get_segments().size(), 1, "segments delegated")
	check_eq(RoadService.get_nodes().size(), 2, "nodes delegated")
	check_eq(RoadService.get_segment(segment.id), segment, "segment by id delegated")
	check_eq(RoadService.get_revision(), net.get_revision(), "revision delegated")
	check_false(RoadService.query_edges_in_rect(Rect2(-5, -10, 10, 20)).is_empty(), "edges delegated")
	check_true(RoadService.nearest_segment(Vector2(10, 10)).has("segment_id"), "nearest delegated")

	RoadService.set_network(null)
	check_false(RoadService.is_ready(), "detaching degrades again")
	_dispose(net)


func test_save_state_round_trip() -> void:
	_begin()
	var net := _network()
	var street := _profile("avenue")
	var first := _line(net, Vector3(0, 0, 0), Vector3(40, 0, 0), street)
	var state := net.save_state()
	var first_id := String(first.id)

	var loaded := _network()
	check_eq(loaded.load_state(state), OK, "load_state accepts its own save")
	check_eq(loaded.get_segment_count(), 1, "one segment loaded")
	check_eq(loaded.get_node_count(), 2, "two nodes loaded")
	if loaded.get_segment_count() == 1:
		var restored := loaded.get_segment(StringName(first_id))
		check_true(restored != null, "the segment id survives")
		if restored != null:
			check_almost(restored.get_length(), 40.0, 0.01, "the length survives")
			check_eq(String(restored.profile.profile_id), "avenue", "the profile survives")
	check_eq(loaded.load_state({}), OK, "a missing section is tolerated")
	check_eq(loaded.get_segment_count(), 0, "missing means empty, not broken")

	_dispose(loaded)
	_dispose(net)


func test_shader_draws_markings_from_uv2() -> void:
	_begin()
	var path := "res://systems/roads/road_surface.gdshader"
	check_true(FileAccess.file_exists(path), "the road shader exists")
	var text := FileAccess.get_file_as_string(path)
	check_true(text.contains("UV2"), "the shader reads UV2")
	check_true(text.contains("divider_m"), "lane dividers come from a uniform array")
	check_true(text.contains("void fragment()"), "it is a spatial shader")
	check_true(text.contains("shader_type spatial"), "declared as spatial")


func test_edge_traffic_survives_branching_and_stops_on_removal() -> void:
	_begin()
	var net := _network()
	var traffic := preload("res://systems/roads/RoadTraffic.gd").new()
	get_tree_root().add_child(traffic)
	var road := _line(net, Vector3(-199, 0, 191), Vector3(199, 0, 191), _profile("avenue"))
	traffic.rebuild(net, {})
	var count := traffic.get_child_count()
	check_true(count > 1, "cars in both directions")
	check_eq(net.get_segment_count(), 1, "visual extensions are outside the network")
	if count > 1:
		var first := traffic.get_child(0) as MeshInstance3D
		var second := traffic.get_child(1) as MeshInstance3D
		check_true(first.mesh.get_surface_count() > 0, "generated car geometry")
		var x := first.position.x
		var x2 := second.position.x
		var speed := GameClock.get_speed_index()
		GameClock.set_speed(1)
		traffic._process(0.1)
		check_true(first.position.x > x and second.position.x < x2, "two opposing lanes")
		GameClock.set_speed(speed)
	var split := net.split_segment(road.id, Vector2(0, 191))
	traffic.rebuild(net, {})
	check_eq(traffic.get_child_count(), count, "split keeps a continuous route")
	net.remove_segment(split["segment_b"])
	traffic.rebuild(net, {})
	check_eq(traffic.get_child_count(), 0, "no through traffic across a removed segment")
	_line(net, Vector3.ZERO, Vector3(70, 0, 0), _profile())
	traffic.rebuild(net, {})
	check_true(traffic.get_child_count() > 0, "parked vehicles on a residential street")
	_dispose(traffic)
	_dispose(net)


func test_scene_root_wires_network_and_tool() -> void:
	_begin()
	var packed := load("res://systems/roads/RoadRoot.tscn") as PackedScene
	check_true(packed != null, "RoadRoot.tscn loads")
	if packed == null:
		return
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	check_true(root.get_node_or_null("%RoadNetwork") is RoadNetwork, "network child present")
	check_true(root.get_node_or_null("%RoadTool") is RoadTool, "tool child present")
	check_true(root.get_node_or_null("%RoadPreview") is RoadPreview, "preview child present")
	check_true(RoadService.is_ready(), "the root attaches the facade")
	var network := RoadService.get_network()
	check_true(network != null, "the facade sees the network")
	if network != null:
		check_eq(network.get_segment_count(), 0, "a fresh root has no roads")

	var parent := root.get_parent()
	if parent != null:
		parent.remove_child(root)
	root.free()
	check_false(RoadService.is_ready(), "freeing the root detaches the facade")


func test_profile_library_saves_a_user_profile() -> void:
	_begin()
	var library := RoadProfileLibrary.new(false)
	var draft := _profile("walkway").copy()
	draft.display_name = "Test Path"
	draft.profile_id = &"test_p12"
	check_eq(library.save_user_profile(draft), OK, "the profile saves to user://profiles")
	var path := "%s/test_p12.tres" % RoadProfileLibrary.USER_DIR
	check_true(FileAccess.file_exists(path), "the .tres exists on disk")
	var reloaded := RoadProfileLibrary.new(true)
	check_true(reloaded.get_profile(&"test_p12") != null, "a fresh library loads it back")
	check_almost(reloaded.get_profile(&"test_p12").get_total_width(), 3.2, 0.001, "with its width")
	DirAccess.remove_absolute(path)
