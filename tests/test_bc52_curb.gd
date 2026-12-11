extends "res://tests/TestCase.gd"
## BC5.2 — curb cut and driveway connection planning (lane R).
##
## Covers the CR-057 adapter: pure preparation, strict refusals, perpendicular and
## angled apron geometry, a cut-aware road mesh with no curb overlap, exact
## apply/restore, save/load round trips and the terrain-edit notification. Road
## topology, profiles, lane data and existing facade calls are asserted untouched.

var _library: RoadProfileLibrary = null


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	CommandStack.clear()
	Ids.reset()
	GridManager.reset()
	RoadService.set_network(null)
	RoadService.clear_curb_plans()
	_library = RoadProfileLibrary.new(false)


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


func _street_segment(net: RoadNetwork, from_x: float = 0.0, to_x: float = 80.0, profile_id: StringName = &"street") -> RoadSegment:
	var profile := _library.get_profile(profile_id)
	var start := net.add_node(Vector3(from_x, 0.0, 0.0))
	var end := net.add_node(Vector3(to_x, 0.0, 0.0))
	return net.add_segment(start.id, end.id, profile)


## A request whose point sits on the outer edge of `side` at arc distance `s`,
## with `angle_deg` between the driveway centreline and the curb normal.
func _request(
	segment: RoadSegment,
	s: float,
	side: int,
	width: float,
	angle_deg: float,
	plan_id: StringName = &""
) -> Dictionary:
	var center := segment.sample_point(s)
	var tangent3 := segment.sample_tangent(s)
	var tangent := Vector2(tangent3.x, tangent3.z).normalized()
	var right := Vector2(-tangent.y, tangent.x) * float(side)
	var outer := segment.profile.get_total_width() * 0.5
	var point := Vector2(center.x, center.z) + right * outer
	var approach := right.rotated(deg_to_rad(angle_deg) * float(side))
	return {
		"point": point,
		"approach": approach,
		"width_m": width,
		"side": side,
		"curb_plan_id": plan_id,
	}


func _prepare(net: RoadNetwork, request: Dictionary) -> Dictionary:
	RoadService.set_network(net)
	return RoadService.prepare_driveway_connection(request)


func _apply(net: RoadNetwork, request: Dictionary) -> Dictionary:
	var prepared := _prepare(net, request)
	check_true(bool(prepared.get("ok", false)), "preparation succeeds before apply: %s" % String(prepared.get("reason", "")))
	if not bool(prepared.get("ok", false)):
		return prepared
	return RoadService.apply_curb_plan(prepared["plan"])


func _check_mesh_equal(a: ArrayMesh, b: ArrayMesh, what: String) -> void:
	check_eq(a.get_surface_count(), b.get_surface_count(), what + ": surface count")
	var count := mini(a.get_surface_count(), b.get_surface_count())
	for index in count:
		check_eq(a.surface_get_name(index), b.surface_get_name(index), what + ": surface %d name" % index)
		var aa := a.surface_get_arrays(index)
		var bb := b.surface_get_arrays(index)
		check_eq(aa[Mesh.ARRAY_VERTEX], bb[Mesh.ARRAY_VERTEX], what + ": surface %d vertices" % index)
		check_eq(aa[Mesh.ARRAY_INDEX], bb[Mesh.ARRAY_INDEX], what + ": surface %d indices" % index)


func _check_prefix_equal(base: ArrayMesh, extended: ArrayMesh, what: String) -> void:
	check_true(extended.get_surface_count() > base.get_surface_count(), what + ": an apron surface was appended")
	var count := mini(base.get_surface_count(), extended.get_surface_count())
	for index in count:
		check_eq(extended.surface_get_name(index), base.surface_get_name(index), what + ": prefix surface %d name" % index)
		var aa := base.surface_get_arrays(index)
		var bb := extended.surface_get_arrays(index)
		check_eq(bb[Mesh.ARRAY_VERTEX], aa[Mesh.ARRAY_VERTEX], what + ": prefix surface %d vertices" % index)
		check_eq(bb[Mesh.ARRAY_INDEX], aa[Mesh.ARRAY_INDEX], what + ": prefix surface %d indices" % index)


func _triangles(mesh: ArrayMesh, surface_name: String) -> Array:
	var out: Array = []
	for index in mesh.get_surface_count():
		if mesh.surface_get_name(index) != surface_name:
			continue
		var arrays := mesh.surface_get_arrays(index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size() - 2, 3):
			out.append([vertices[indices[i]], vertices[indices[i + 1]], vertices[indices[i + 2]]])
	return out


## [tops, risers] of the road's own sidewalk that still lie inside a cut. Both
## must be zero: the apron replaces that strip exactly.
func _sidewalk_in_cut(mesh: ArrayMesh, cut_start: float, cut_end: float, side: int) -> Array:
	var curb_half := 5.8
	var half_total := 7.8
	var tops := 0
	var risers := 0
	for raw in _triangles(mesh, "sidewalk"):
		var tri: Array = raw
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		var centroid := (a + b + c) / 3.0
		if centroid.x <= cut_start + 0.02 or centroid.x >= cut_end - 0.02:
			continue
		if centroid.z * float(side) <= 0.0:
			continue
		var lateral := absf(centroid.z)
		var highest := maxf(a.y, maxf(b.y, c.y))
		var lowest := minf(a.y, minf(b.y, c.y))
		if absf(lateral - curb_half) < 0.02 and highest - lowest > 0.05:
			risers += 1
		elif lateral > curb_half + 0.02 and lateral < half_total - 0.02 and lowest > 0.1:
			tops += 1
	return [tops, risers]


func _sidewalk_outside_cut(mesh: ArrayMesh, cut_start: float, cut_end: float, side: int) -> int:
	var count := 0
	for raw in _triangles(mesh, "sidewalk"):
		var tri: Array = raw
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		var centroid := (a + b + c) / 3.0
		if centroid.x <= cut_end + 0.5 and centroid.x >= cut_start - 0.5:
			continue
		if centroid.z * float(side) <= 0.0:
			continue
		var lateral := absf(centroid.z)
		if lateral <= 5.8 + 0.02 or lateral >= 7.8 - 0.02:
			continue
		if minf(a.y, minf(b.y, c.y)) > 0.1:
			count += 1
	return count


func _check_winding(mesh: ArrayMesh) -> void:
	for index in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size() - 2, 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			var face := (c - a).cross(b - a)
			var stored := normals[indices[i]]
			check_true(face.dot(stored) >= -0.0001, "triangle faces its stored normal")


func _is_serializable(value: Variant) -> bool:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME:
			return true
		TYPE_ARRAY:
			for item in (value as Array):
				if not _is_serializable(item):
					return false
			return true
		TYPE_DICTIONARY:
			var data: Dictionary = value
			for key in data.keys():
				var key_value: Variant = key
				if typeof(key_value) != TYPE_STRING and typeof(key_value) != TYPE_STRING_NAME:
					return false
				if not _is_serializable(data[key]):
					return false
			return true
	return false


func _point_in_or_on(polygon: PackedVector2Array, point: Vector2, tolerance: float = 0.01) -> bool:
	if Geom2D.point_in_polygon(point, polygon):
		return true
	for i in polygon.size():
		var closest := Geometry2D.get_closest_point_to_segment(point, polygon[i], polygon[(i + 1) % polygon.size()])
		if point.distance_to(closest) <= tolerance:
			return true
	return false


func _plan_equals(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for key in a.keys():
		if not b.has(key):
			return false
		if typeof(a[key]) != typeof(b[key]):
			return false
		if a[key] != b[key]:
			return false
	return true


## The corridor's four corners at the curb line and the outer edge. The apron
## must contain all of them, angled or not.
func _corridor_corners(segment: RoadSegment, plan: Dictionary) -> PackedVector2Array:
	var s := float(plan["s"])
	var side := int(plan["side"])
	var curb := float(plan["curb_offset_m"])
	var outer := float(plan["outer_offset_m"])
	var curb_start := float(plan["curb_start_m"])
	var curb_end := float(plan["curb_end_m"])
	var lot_start := float(plan["lot_start_m"])
	var lot_end := float(plan["lot_end_m"])
	var center := segment.sample_point(s)
	var tangent3 := segment.sample_tangent(s)
	var tangent := Vector2(tangent3.x, tangent3.z).normalized()
	var right := Vector2(-tangent.y, tangent.x) * float(side)
	var base := Vector2(center.x, center.z)
	return PackedVector2Array([
		base + right * curb + tangent * (curb_start - s),
		base + right * curb + tangent * (curb_end - s),
		base + right * outer + tangent * (lot_start - s),
		base + right * outer + tangent * (lot_end - s),
	])


# --- perpendicular and angled connections -----------------------------------

func test_perpendicular_connection_plans_and_renders_without_curb_overlap() -> void:
	_begin()
	var net := _network()
	var segment := _street_segment(net)
	RoadService.set_network(net)
	var before_state := net.save_state().duplicate(true)
	var before_revision := net.get_revision()

	var request := _request(segment, 40.0, 1, 3.5, 0.0, &"curb_perp")
	var prepared := RoadService.prepare_driveway_connection(request)
	check_true(bool(prepared.get("ok", false)), "the perpendicular connection prepares: %s" % String(prepared.get("reason", "")))
	check_eq(net.save_state(), before_state, "preparation does not mutate the road graph")
	check_eq(net.get_revision(), before_revision, "preparation does not bump the network revision")
	if not bool(prepared.get("ok", false)):
		_dispose(net)
		return

	var plan: Dictionary = prepared["plan"]
	check_eq(StringName(str(plan["segment_id"])), segment.id, "the plan targets the segment")
	check_eq(int(plan["side"]), 1, "side +1 is the right curb")
	check_almost(float(plan["s"]), 40.0, 0.01, "the connection stays at arc 40 m")
	check_almost(float(plan["cut_start_m"]), 38.25, 0.01, "a 3.5 m perpendicular cut starts 1.75 m back")
	check_almost(float(plan["cut_end_m"]), 41.75, 0.01, "and ends 1.75 m forward")
	check_almost(float(plan["angle_deg"]), 0.0, 0.01, "the approach is perpendicular")
	check_almost(float(plan["curb_offset_m"]), 5.8, 0.001, "the curb is the real asphalt edge")
	check_almost(float(plan["outer_offset_m"]), 7.8, 0.001, "the outer edge is half the profile")
	check_almost(float(plan["sidewalk_width_m"]), 2.0, 0.001, "the apron covers the sidewalk band")
	check_true(_is_serializable(plan), "the plan contains primitives only")

	var apron: PackedVector2Array = prepared["apron"]
	check_almost(Geom2D.signed_area(apron), 3.5 * 2.0, 0.05, "the apron is width x sidewalk")
	check_true(Geom2D.is_simple(apron), "the apron footprint is a simple polygon")

	var revision_before := RoadService.get_curb_revision()
	var applied := RoadService.apply_curb_plan(plan)
	check_true(bool(applied.get("ok", false)), "the prepared plan applies")
	check_eq(RoadService.get_curb_plan_count(), 1, "one active curb plan")
	check_eq(RoadService.get_curb_revision(), revision_before + 1, "apply bumps the curb revision")
	check_eq(net.save_state(), before_state, "apply stores metadata only, never a road edit")

	var cuts := RoadService.get_curb_cuts_for_segment(segment.id)
	check_eq(cuts.size(), 1, "the facade publishes one cut for the segment")
	var cut_mesh := RoadMeshBuilder.build_with_curb_cuts(segment, cuts)
	var in_cut := _sidewalk_in_cut(cut_mesh, 38.25, 41.75, 1)
	check_eq(int(in_cut[0]), 0, "no sidewalk top remains inside the cut")
	check_eq(int(in_cut[1]), 0, "no curb riser remains inside the cut")
	check_true(_sidewalk_outside_cut(cut_mesh, 38.25, 41.75, 1) > 0, "the sidewalk continues outside the cut")

	var apron_mesh: ArrayMesh = prepared["mesh"]
	var apron_tris := _triangles(apron_mesh, "sidewalk")
	check_true(apron_tris.size() > 0, "the apron mesh has triangles")
	_check_winding(apron_mesh)
	var min_lateral := INF
	var max_lateral := -INF
	var min_x := INF
	var max_x := -INF
	var curb_low_found := false
	var outer_top_found := false
	for raw in apron_tris:
		var tri: Array = raw
		for vertex_value in tri:
			var vertex: Vector3 = vertex_value
			var lateral := absf(vertex.z)
			min_lateral = minf(min_lateral, lateral)
			max_lateral = maxf(max_lateral, lateral)
			min_x = minf(min_x, vertex.x)
			max_x = maxf(max_x, vertex.x)
			check_true(vertex.z >= 5.8 - 0.001, "the apron stays off the asphalt")
			if absf(lateral - 5.8) < 0.002 and absf(vertex.y - 0.06) < 0.01:
				curb_low_found = true
			if absf(lateral - 7.8) < 0.002 and absf(vertex.y - 0.21) < 0.01:
				outer_top_found = true
	check_almost(min_lateral, 5.8, 0.01, "the apron starts at the curb face")
	check_almost(max_lateral, 7.8, 0.01, "the apron ends at the sidewalk outer edge")
	check_almost(min_x, 38.25, 0.02, "the apron starts at the cut")
	check_almost(max_x, 41.75, 0.02, "the apron ends at the cut")
	check_true(curb_low_found, "the apron meets the road surface at the curb")
	check_true(outer_top_found, "the apron meets the sidewalk top at the outer edge")

	var combined := RoadService.build_segment_mesh(segment.id)
	_check_prefix_equal(cut_mesh, combined, "the composed mesh keeps the cut road surfaces")

	var plain := RoadMeshBuilder.build(segment)
	var explicit_plain := RoadMeshBuilder.build_with_curb_cuts(segment, [])
	_check_mesh_equal(plain, explicit_plain, "build() is build_with_curb_cuts() with no cuts")

	# The left curb is a separate sign path; a 3 m cut must not touch the right one.
	var left := _apply(net, _request(segment, 65.0, -1, 3.0, 0.0, &"curb_left"))
	check_true(bool(left.get("ok", false)), "the left-side connection applies")
	check_eq(RoadService.get_curb_plan_count(), 2, "two active plans")
	var both_cuts := RoadService.get_curb_cuts_for_segment(segment.id)
	check_eq(both_cuts.size(), 2, "both cuts are published")
	var left_start := 65.0 - 1.5
	var left_end := 65.0 + 1.5
	var left_mesh := RoadMeshBuilder.build_with_curb_cuts(segment, both_cuts)
	var left_in_cut := _sidewalk_in_cut(left_mesh, left_start, left_end, -1)
	check_eq(int(left_in_cut[0]), 0, "the left sidewalk top is cut")
	check_eq(int(left_in_cut[1]), 0, "the left curb riser is cut")
	var right_still_cut := _sidewalk_in_cut(left_mesh, 38.25, 41.75, 1)
	check_eq(int(right_still_cut[0]), 0, "the right cut survives a second plan")
	check_eq(int(right_still_cut[1]), 0, "the right riser stays cut")

	_dispose(net)


func test_angled_connection_plans_and_renders_without_curb_overlap() -> void:
	_begin()
	var net := _network()
	var segment := _street_segment(net)
	RoadService.set_network(net)
	var prepared := RoadService.prepare_driveway_connection(
		_request(segment, 40.0, 1, 4.0, 35.0, &"curb_angle")
	)
	check_true(bool(prepared.get("ok", false)), "the 35-degree connection prepares: %s" % String(prepared.get("reason", "")))
	if not bool(prepared.get("ok", false)):
		_dispose(net)
		return
	var plan: Dictionary = prepared["plan"]
	check_almost(float(plan["angle_deg"]), 35.0, 0.01, "the plan keeps the approach angle")
	var a_n := cos(deg_to_rad(35.0))
	check_almost(float(plan["cut_end_m"]) - float(plan["cut_start_m"]), 4.0 / a_n + 2.0 * tan(deg_to_rad(35.0)), 0.02, "the cut widens by the angle and the sidewalk shift")
	check_true(float(plan["cut_end_m"]) - float(plan["cut_start_m"]) > 4.0, "an angled cut is wider than the driveway")

	var apron: PackedVector2Array = prepared["apron"]
	var corners := _corridor_corners(segment, plan)
	for corner in corners:
		check_true(_point_in_or_on(apron, corner), "the apron contains the angled corridor")
	check_almost(Geom2D.signed_area(apron), (float(plan["cut_end_m"]) - float(plan["cut_start_m"])) * 2.0, 0.05, "the apron spans the whole angled cut")

	var applied := RoadService.apply_curb_plan(plan)
	check_true(bool(applied.get("ok", false)), "the angled plan applies")
	var cuts := RoadService.get_curb_cuts_for_segment(segment.id)
	var cut_mesh := RoadMeshBuilder.build_with_curb_cuts(segment, cuts)
	var in_cut := _sidewalk_in_cut(cut_mesh, float(plan["cut_start_m"]), float(plan["cut_end_m"]), 1)
	check_eq(int(in_cut[0]), 0, "no sidewalk top remains in the angled cut")
	check_eq(int(in_cut[1]), 0, "no curb riser remains in the angled cut")

	var apron_mesh: ArrayMesh = prepared["mesh"]
	for raw in _triangles(apron_mesh, "sidewalk"):
		var tri: Array = raw
		for vertex_value in tri:
			var vertex: Vector3 = vertex_value
			check_true(vertex.z >= 5.8 - 0.001, "the angled apron stays off the asphalt")
	_check_winding(apron_mesh)
	_dispose(net)


# --- refusals ---------------------------------------------------------------

func test_impossible_connections_are_refused_without_mutating_road_state() -> void:
	_begin()
	var net := _network()
	var segment := _street_segment(net)
	RoadService.set_network(net)

	var cases: Array[Dictionary] = [
		{"request": _request(segment, 40.0, 1, 1.0, 0.0), "code": DrivewayCurbPlan.CODE_DRIVEWAY_TOO_NARROW, "what": "a 1 m driveway"},
		{"request": _request(segment, 40.0, 1, 20.0, 0.0), "code": DrivewayCurbPlan.CODE_DRIVEWAY_TOO_WIDE, "what": "a 20 m driveway"},
		{"request": _request(segment, 40.0, 1, 3.5, 80.0), "code": DrivewayCurbPlan.CODE_ANGLE_OBLIQUE, "what": "an 80-degree approach"},
		{"request": _request(segment, 2.0, 1, 3.5, 0.0), "code": DrivewayCurbPlan.CODE_JUNCTION_CLEARANCE, "what": "a cut inside the junction apron"},
		{"request": {"point": Vector2(40, 0), "approach": Vector2(0, 1), "width_m": 3.5, "side": 1}, "code": DrivewayCurbPlan.CODE_INVALID_REQUEST, "what": "a point on the centreline"},
		{"request": {"point": Vector2(500, 500), "approach": Vector2(0, 1), "width_m": 3.5}, "code": DrivewayCurbPlan.CODE_NO_ROAD, "what": "a point with no road"},
	]
	for raw_case in cases:
		var test_case: Dictionary = raw_case
		var before_state := net.save_state().duplicate(true)
		var before_revision := net.get_revision()
		var result := RoadService.prepare_driveway_connection(test_case["request"])
		check_false(bool(result.get("ok", true)), "%s is refused" % String(test_case["what"]))
		check_eq(StringName(str(result.get("code", ""))), StringName(str(test_case["code"])), "%s carries the strict code" % String(test_case["what"]))
		check_true(not String(result.get("reason", "")).is_empty(), "%s carries a reason" % String(test_case["what"]))
		check_eq(net.save_state(), before_state, "%s leaves the graph unchanged" % String(test_case["what"]))
		check_eq(net.get_revision(), before_revision, "%s leaves the revision unchanged" % String(test_case["what"]))
		check_eq(RoadService.get_curb_plan_count(), 0, "%s stores no plan" % String(test_case["what"]))

	# A path has no curb at all.
	var walkway_start := net.add_node(Vector3(0, 0, 40))
	var walkway_end := net.add_node(Vector3(40, 0, 40))
	var walkway := net.add_segment(walkway_start.id, walkway_end.id, _library.get_profile(&"walkway"))
	var walkway_request := _request(walkway, 20.0, 1, 3.0, 0.0)
	walkway_request["segment_id"] = walkway.id
	var walkway_result := RoadService.prepare_driveway_connection(walkway_request)
	check_false(bool(walkway_result.get("ok", true)), "a walkway connection is refused")
	check_eq(StringName(str(walkway_result.get("code", ""))), DrivewayCurbPlan.CODE_CURB_UNAVAILABLE, "a walkway has no curb")

	# Overlap on the same curb.
	var first := _apply(net, _request(segment, 40.0, 1, 3.5, 0.0, &"curb_first"))
	check_true(bool(first.get("ok", false)), "the first plan applies")
	var before_overlap_state := net.save_state().duplicate(true)
	var plans_before := RoadService.get_curb_plan_count()
	var overlap := RoadService.prepare_driveway_connection(_request(segment, 41.0, 1, 3.5, 0.0))
	check_false(bool(overlap.get("ok", true)), "an overlapping cut is refused")
	check_eq(StringName(str(overlap.get("code", ""))), DrivewayCurbPlan.CODE_CURB_OVERLAP, "overlap has its own code")
	check_eq(net.save_state(), before_overlap_state, "overlap leaves the graph unchanged")
	check_eq(RoadService.get_curb_plan_count(), plans_before, "overlap leaves the active curb unchanged")

	# A duplicate id is refused, not silently replaced.
	var duplicate := RoadService.prepare_driveway_connection(_request(segment, 60.0, 1, 3.0, 0.0, &"curb_first"))
	check_false(bool(duplicate.get("ok", true)), "a duplicate plan id is refused")
	check_eq(StringName(str(duplicate.get("code", ""))), DrivewayCurbPlan.CODE_DUPLICATE, "duplicate has its own code")

	# No network at all.
	RoadService.set_network(null)
	var no_network := RoadService.prepare_driveway_connection(_request(segment, 40.0, 1, 3.5, 0.0))
	check_false(bool(no_network.get("ok", true)), "no network is refused")
	check_eq(StringName(str(no_network.get("code", ""))), DrivewayCurbPlan.CODE_ROAD_UNAVAILABLE, "no network has its own code")
	_dispose(net)


func test_a_stale_or_tampered_plan_is_refused_and_restores_unchanged() -> void:
	_begin()
	var net := _network()
	var segment := _street_segment(net)
	RoadService.set_network(net)
	var baseline := net.save_state().duplicate(true)

	var prepared := RoadService.prepare_driveway_connection(_request(segment, 30.0, 1, 3.5, 0.0, &"curb_stale"))
	check_true(bool(prepared.get("ok", false)), "the baseline plan prepares")
	var plan: Dictionary = prepared["plan"]
	var revision_before := RoadService.get_curb_revision()

	# The target segment changes in place: the stored road_key no longer matches.
	var moved := segment.control_points.duplicate()
	moved[1] = moved[1] + Vector3(0.0, 0.0, 1.0)
	segment.control_points = moved
	segment.invalidate()
	var stale := RoadService.apply_curb_plan(plan)
	check_false(bool(stale.get("ok", true)), "a stale plan is refused")
	check_eq(StringName(str(stale.get("code", ""))), DrivewayCurbPlan.CODE_STALE_TARGET, "stale has its own code")
	check_eq(RoadService.get_curb_plan_count(), 0, "a stale apply stores nothing")
	check_eq(RoadService.get_curb_revision(), revision_before, "a stale apply bumps no revision")

	net.apply_state(baseline)
	var restored_segment := net.get_segment(segment.id)
	check_true(restored_segment != null, "the baseline road is back")
	if restored_segment != null:
		var tampered: Dictionary = plan.duplicate(true)
		tampered["cut_end_m"] = float(tampered["cut_end_m"]) + 1.0
		var refused := RoadService.apply_curb_plan(tampered)
		check_false(bool(refused.get("ok", true)), "a tampered interval is refused")
		check_eq(StringName(str(refused.get("code", ""))), DrivewayCurbPlan.CODE_INVALID_REQUEST, "the interval mismatch has its own code")
		var missing := DrivewayCurbPlan.from_dict({})
		check_true(missing.is_empty(), "an empty plan row is not a plan")
	_dispose(net)


# --- restore and persistence ------------------------------------------------

func test_restore_remakes_the_exact_earlier_curb() -> void:
	_begin()
	var net := _network()
	var segment := _street_segment(net)
	RoadService.set_network(net)
	var a := _apply(net, _request(segment, 25.0, 1, 3.5, 0.0, &"curb_a"))
	var b := _apply(net, _request(segment, 55.0, 1, 3.0, 20.0, &"curb_b"))
	check_true(bool(a.get("ok", false)) and bool(b.get("ok", false)), "both plans apply")

	var dirtied: Array[StringName] = []
	var on_dirty := func(segment_id: StringName) -> void: dirtied.append(segment_id)
	RoadService.curb_mesh_dirty.connect(on_dirty)
	var saved := RoadService.capture_curb_state()
	var saved_mesh := RoadService.build_segment_mesh(segment.id)
	var saved_plans := RoadService.get_curb_plans()
	check_eq(saved_plans.size(), 2, "two plans are captured")

	check_true(RoadService.remove_curb_plan(&"curb_b"), "the second plan is removed")
	var third := _apply(net, _request(segment, 40.0, -1, 3.0, 0.0, &"curb_c"))
	check_true(bool(third.get("ok", false)), "a different plan applies while the first is missing")
	check_eq(RoadService.get_curb_plan_count(), 2, "the replacement is active")

	check_eq(RoadService.restore_curb_state(saved), OK, "the snapshot restores")
	check_true(dirtied.has(segment.id), "restore marks the segment dirty for the renderer")
	check_eq(RoadService.get_curb_plan_count(), 2, "the exact earlier count is back")
	var restored_plans := RoadService.get_curb_plans()
	check_true(_plan_equals(restored_plans[0], saved_plans[0]), "plan 1 is byte-equal")
	check_true(_plan_equals(restored_plans[1], saved_plans[1]), "plan 2 is byte-equal")
	check_eq(RoadService.capture_curb_state(), saved, "capture -> restore -> capture is unchanged")
	_check_mesh_equal(saved_mesh, RoadService.build_segment_mesh(segment.id), "restore rebuilds the exact earlier mesh")

	check_eq(RoadService.restore_curb_state({"version": 1, "plans": []}), OK, "an empty snapshot restores")
	check_eq(RoadService.get_curb_plan_count(), 0, "an empty snapshot clears every curb")
	check_true(dirtied.size() >= 3, "each restore and clear notifies the segment owner")
	RoadService.curb_mesh_dirty.disconnect(on_dirty)
	_dispose(net)


func test_save_and_load_preserve_curb_connections_and_meshes() -> void:
	_begin()
	var net := _network()
	var segment := _street_segment(net)
	RoadService.set_network(net)
	var a := _apply(net, _request(segment, 25.0, 1, 3.5, 0.0, &"curb_save_a"))
	var b := _apply(net, _request(segment, 55.0, 1, 3.0, 20.0, &"curb_save_b"))
	check_true(bool(a.get("ok", false)) and bool(b.get("ok", false)), "both plans apply before the save")
	var state := RoadService.save_state()
	check_true(state.has("curbs"), "the road save section carries the curbs")
	check_eq((state["curbs"] as Dictionary).get("version", 0), 1, "the curb section is versioned")
	check_eq(RoadService.get_curb_plan_count(), 2, "two plans are saved")
	var saved_mesh := RoadService.build_segment_mesh(segment.id)

	var fresh_net := _network()
	var fresh: Node = load("res://systems/roads/RoadService.gd").new()
	fresh.set_network(fresh_net)
	check_eq(fresh.load_state(state), OK, "the road section loads into a fresh service")
	check_eq(fresh.get_curb_plan_count(), 2, "both connections survive save/load")
	check_eq(fresh.save_state(), state, "save -> load -> save is unchanged")
	var fresh_segment := fresh_net.get_segment(segment.id)
	check_true(fresh_segment != null, "the road segment survives with its id")
	if fresh_segment != null:
		_check_mesh_equal(saved_mesh, fresh.build_segment_mesh(segment.id), "the saved connection rebuilds the same mesh")

	var legacy := state.duplicate(true)
	legacy.erase("curbs")
	check_eq(fresh.load_state(legacy), OK, "a v1 road section without curbs loads")
	check_eq(fresh.get_curb_plan_count(), 0, "a missing curb section means no curbs")
	check_eq(fresh.save_state(), legacy, "a legacy load saves the same road section")

	var broken := state.duplicate(true)
	var curbs: Dictionary = broken["curbs"]
	var rows: Array = curbs["plans"]
	rows.append({"id": "curb_broken"})
	curbs["plans"] = rows
	broken["curbs"] = curbs
	check_eq(fresh.load_state(broken), OK, "a malformed row does not fail the load")
	check_eq(fresh.get_curb_plan_count(), 2, "the valid rows still load")
	check_eq(fresh.save_state(), state, "the malformed row is dropped, not saved back")

	# A plan made after the load must not reuse a loaded id.
	check_eq(fresh.load_state(state), OK, "the good section reloads")
	var loaded_ids: Array[String] = []
	for plan in fresh.get_curb_plans():
		loaded_ids.append(str(plan["id"]))
	var after: Dictionary = fresh.prepare_driveway_connection(_request(fresh_segment, 70.0, 1, 3.0, 0.0))
	check_true(bool(after.get("ok", false)), "a new plan prepares after a load")
	if bool(after.get("ok", false)):
		var new_id := str((after["plan"] as Dictionary)["id"])
		check_false(loaded_ids.has(new_id), "the new curb id does not collide with a loaded one")

	fresh.free()
	_dispose(fresh_net)
	_dispose(net)


# --- re-grading -------------------------------------------------------------

func test_re_grading_marks_only_touched_curbs_dirty() -> void:
	_begin()
	var net := _network()
	var segment := _street_segment(net)
	RoadService.set_network(net)
	var applied := _apply(net, _request(segment, 40.0, 1, 3.5, 0.0, &"curb_regrade"))
	check_true(bool(applied.get("ok", false)), "the plan applies before re-grading")
	var counter := [0]
	var callback := func() -> void: counter[0] += 1
	RoadService.curb_plans_changed.connect(callback)
	var revision_before := RoadService.get_curb_revision()

	EventBus.terrain_edited.emit(Rect2(39.0, 5.0, 3.0, 4.0))
	check_eq(int(counter[0]), 1, "a terrain edit over the apron notifies the curb owner")
	check_eq(RoadService.get_curb_revision(), revision_before + 1, "the curb mesh revision bumps")
	check_eq(RoadService.get_curb_plan_count(), 1, "re-grading keeps the connection")

	EventBus.terrain_edited.emit(Rect2(200.0, 200.0, 5.0, 5.0))
	check_eq(int(counter[0]), 1, "a far terrain edit does not notify")
	check_eq(RoadService.get_curb_revision(), revision_before + 1, "a far edit bumps nothing")
	RoadService.curb_plans_changed.disconnect(callback)
	_dispose(net)


func test_re_grading_rebuilds_the_existing_road_root() -> void:
	_begin()
	var packed := load("res://systems/roads/RoadRoot.tscn") as PackedScene
	check_true(packed != null, "RoadRoot.tscn loads")
	if packed == null:
		return
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var network: RoadNetwork = root.get_node_or_null("%RoadNetwork")
	check_true(network != null, "the root owns a network")
	if network == null:
		root.free()
		return
	var street := _library.get_profile(&"street")
	var start := network.add_node(Vector3(0, 0, 0))
	var end := network.add_node(Vector3(40, 0, 0))
	network.add_segment(start.id, end.id, street)
	var meshes: Node3D = root.get_node_or_null("%RoadMeshes")
	check_true(meshes != null, "the root owns a mesh layer")
	if meshes == null:
		root.free()
		return
	var before := meshes.get_child_count()
	check_true(before > 0, "the existing rebuild produced road meshes")

	root._on_terrain_edited(Rect2(10.0, -20.0, 4.0, 40.0))
	root._rebuild_deferred()
	check_eq(meshes.get_child_count(), before, "re-grading runs the existing road rebuild once")
	check_true(is_equal_approx(RoadService.get_revision(), float(network.get_revision())), "the facade still sees the graph")

	var parent := root.get_parent()
	if parent != null:
		parent.remove_child(root)
	root.free()
	check_false(RoadService.is_ready(), "freeing the root detaches the facade")


# --- draped apron wall ------------------------------------------------------

func test_apron_side_walls_follow_a_draped_road() -> void:
	_begin()
	var net := _network()
	var segment := _street_segment(net)
	RoadService.set_network(net)
	var prepared := _prepare(net, _request(segment, 40.0, 1, 3.5, 0.0, &"curb_drape"))
	check_true(bool(prepared.get("ok", false)), "the draped connection prepares")
	if not bool(prepared.get("ok", false)):
		_dispose(net)
		return
	var plan: Dictionary = prepared["plan"]
	var ground := func(_x: float, _z: float) -> float: return 0.8
	var mesh := DrivewayCurbPlan.build_apron_mesh(segment, plan, ground)
	var base := 0.8 + RoadMeshBuilder.DRAPE_CLEARANCE_M
	var curb_low := base + DrivewayCurbPlan.SURFACE_LIFT_M
	var outer_top := curb_low + RoadProfile.CURB_RISE
	var walls := 0
	for raw in _triangles(mesh, "sidewalk"):
		var tri: Array = raw
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		var span_x := maxf(a.x, maxf(b.x, c.x)) - minf(a.x, minf(b.x, c.x))
		if span_x > 0.01:
			continue
		var lowest := minf(a.y, minf(b.y, c.y))
		var highest := maxf(a.y, maxf(b.y, c.y))
		if highest - lowest < 0.1:
			continue
		walls += 1
		check_almost(lowest, curb_low, 0.001, "the cut face starts on the draped road")
		check_almost(highest, outer_top, 0.001, "the cut face meets the draped sidewalk top")
	check_eq(walls, 2, "both cut faces are closed on a raised road")
	_dispose(net)


# --- mounted render path ----------------------------------------------------

func _mount_road_root() -> Dictionary:
	var packed := load("res://systems/roads/RoadRoot.tscn") as PackedScene
	check_true(packed != null, "RoadRoot.tscn loads for the render test")
	if packed == null:
		return {}
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var network: RoadNetwork = root.get_node_or_null("%RoadNetwork")
	var meshes: Node3D = root.get_node_or_null("%RoadMeshes")
	check_true(network != null and meshes != null, "the mounted root has a network and a mesh layer")
	if network == null or meshes == null:
		root.free()
		return {}
	var segment := _street_segment(network, 0.0, 80.0)
	check_true(segment != null, "the mounted root builds a real street")
	if segment == null:
		root.free()
		return {}
	return {"root": root, "network": network, "meshes": meshes, "segment": segment}


func _rendered_segment(meshes: Node3D, segment_id: StringName) -> MeshInstance3D:
	for child in meshes.get_children():
		if child is MeshInstance3D and StringName(String(child.name)) == segment_id:
			return child as MeshInstance3D
	return null


func test_road_root_renders_cuts_and_restores_the_exact_curb() -> void:
	_begin()
	var mounted := _mount_road_root()
	if mounted.is_empty():
		return
	var root: Node3D = mounted["root"]
	var network: RoadNetwork = mounted["network"]
	var meshes: Node3D = mounted["meshes"]
	var segment: RoadSegment = mounted["segment"]
	RoadService.set_network(network)
	var empty_state := RoadService.capture_curb_state()
	var baseline_instance := _rendered_segment(meshes, segment.id)
	check_true(baseline_instance != null, "the mounted plain road is present before any curb")
	var baseline_mesh: ArrayMesh = baseline_instance.mesh if baseline_instance != null else null
	var added := [0]
	var on_added := func(node: Node) -> void:
		if String(node.name) == String(segment.id):
			added[0] += 1
	meshes.child_entered_tree.connect(on_added)

	var perpendicular := RoadService.prepare_driveway_connection(_request(segment, 40.0, 1, 3.5, 0.0, &"curb_render_perp"))
	check_true(bool(perpendicular.get("ok", false)), "the mounted perpendicular plan prepares")
	if bool(perpendicular.get("ok", false)):
		var plan: Dictionary = perpendicular["plan"]
		check_true(bool(RoadService.apply_curb_plan(plan).get("ok", false)), "the mounted perpendicular plan applies")
		root._flush_curb_rebuild()
		check_eq(int(added[0]), 1, "the mounted root rebuilds one segment once, not twice")
		var instance := _rendered_segment(meshes, segment.id)
		check_true(instance != null, "the segment instance stays mounted")
		if instance != null:
			var rendered := instance.mesh as ArrayMesh
			var in_cut := _sidewalk_in_cut(rendered, float(plan["cut_start_m"]), float(plan["cut_end_m"]), 1)
			check_eq(int(in_cut[0]), 0, "the mounted perpendicular mesh has no sidewalk top in the cut")
			check_eq(int(in_cut[1]), 0, "the mounted perpendicular mesh has no curb riser in the cut")
			check_eq(rendered.get_surface_count(), 4, "the mounted mesh carries the apron surface")
			check_true(_sidewalk_outside_cut(rendered, float(plan["cut_start_m"]), float(plan["cut_end_m"]), 1) > 0, "the mounted sidewalk continues outside the cut")

	var dirtied: Array[StringName] = []
	var on_dirty := func(segment_id: StringName) -> void: dirtied.append(segment_id)
	RoadService.curb_mesh_dirty.connect(on_dirty)
	check_eq(RoadService.restore_curb_state(empty_state), OK, "the mounted curb restores")
	check_true(dirtied.has(segment.id), "restore dirties the rendered segment")
	root._flush_curb_rebuild()
	check_eq(int(added[0]), 2, "restore replaces the segment once")
	var restored_instance := _rendered_segment(meshes, segment.id)
	check_true(restored_instance != null, "the restored segment is mounted")
	if restored_instance != null:
		var restored_mesh := restored_instance.mesh as ArrayMesh
		if baseline_mesh != null:
			_check_mesh_equal(baseline_mesh, restored_mesh, "the mounted restore is the exact earlier road")
	RoadService.curb_mesh_dirty.disconnect(on_dirty)

	var angled := RoadService.prepare_driveway_connection(_request(segment, 40.0, 1, 4.0, 35.0, &"curb_render_angle"))
	check_true(bool(angled.get("ok", false)), "the mounted angled plan prepares")
	if bool(angled.get("ok", false)):
		var plan: Dictionary = angled["plan"]
		check_true(bool(RoadService.apply_curb_plan(plan).get("ok", false)), "the mounted angled plan applies")
		root._flush_curb_rebuild()
		check_eq(int(added[0]), 3, "the angled apply rebuilds one segment once")
		var instance := _rendered_segment(meshes, segment.id)
		check_true(instance != null, "the angled segment is mounted")
		if instance != null:
			var rendered := instance.mesh as ArrayMesh
			var in_cut := _sidewalk_in_cut(rendered, float(plan["cut_start_m"]), float(plan["cut_end_m"]), 1)
			check_eq(int(in_cut[0]), 0, "the mounted angled mesh has no sidewalk top in the cut")
			check_eq(int(in_cut[1]), 0, "the mounted angled mesh has no curb riser in the cut")
			check_eq(rendered.get_surface_count(), 4, "the angled mounted mesh carries the apron")

	# Save -> load -> render: the loaded road must rebuild the cut, not only the
	# service state. The segment reference is replaced by network.load_state().
	var segment_id := segment.id
	var reload_state := RoadService.save_state()
	check_eq(RoadService.load_state(reload_state), OK, "the mounted road section reloads")
	root._flush_curb_rebuild()
	check_eq(RoadService.save_state(), reload_state, "the mounted reload saves the same section")
	var reloaded_instance := _rendered_segment(meshes, segment_id)
	check_true(reloaded_instance != null, "the reloaded segment is mounted")
	if reloaded_instance != null and not RoadService.get_curb_plans().is_empty():
		var reloaded_plan: Dictionary = RoadService.get_curb_plans()[0]
		var reloaded_cut := _sidewalk_in_cut(
			reloaded_instance.mesh as ArrayMesh,
			float(reloaded_plan["cut_start_m"]), float(reloaded_plan["cut_end_m"]), 1
		)
		check_eq(int(reloaded_cut[0]), 0, "the reloaded mesh has no sidewalk top in the cut")
		check_eq(int(reloaded_cut[1]), 0, "the reloaded mesh has no curb riser in the cut")
		check_eq((reloaded_instance.mesh as ArrayMesh).get_surface_count(), 4, "the reloaded mesh carries the apron")

	meshes.child_entered_tree.disconnect(on_added)
	var parent := root.get_parent()
	if parent != null:
		parent.remove_child(root)
	root.free()
	check_false(RoadService.is_ready(), "freeing the mounted root detaches the facade")


# --- geometry and determinism ----------------------------------------------

func test_geometry_is_deterministic_and_round_trips() -> void:
	_begin()
	var net := _network()
	var segment := _street_segment(net)
	RoadService.set_network(net)
	var first := _prepare(net, _request(segment, 30.0, 1, 3.5, 15.0, &"curb_det_a"))
	var second := _prepare(net, _request(segment, 30.0, 1, 3.5, 15.0, &"curb_det_b"))
	check_true(bool(first.get("ok", false)) and bool(second.get("ok", false)), "both deterministic plans prepare")
	if bool(first.get("ok", false)) and bool(second.get("ok", false)):
		check_eq(StringName(str(first["geometry_key"])), StringName(str(second["geometry_key"])), "equal geometry has one canonical key")
		check_eq(DrivewayCurbPlan.to_dict(first["plan"]), first["plan"], "to_dict is lossless")
		var normalized := DrivewayCurbPlan.from_dict(first["plan"])
		check_true(_plan_equals(normalized, first["plan"]), "from_dict reproduces the plan exactly")
		check_eq(DrivewayCurbPlan.plan_bounds(normalized).has_area(), true, "the plan carries a usable terrain bound")
		check_almost(DrivewayCurbPlan.SURFACE_LIFT_M, RoadMeshBuilder.SURFACE_LIFT_M, 0.0001, "the apron lift matches the road lift")

	var driveways := PackedVector2Array([Vector2(40, 7.8), Vector2(44, 15.8)])
	var from_spline := RoadService.prepare_driveway_connection({
		"driveway": driveways,
		"width_m": 3.0,
		"curb_plan_id": &"curb_spline",
	})
	check_true(bool(from_spline.get("ok", false)), "a site-plan spline resolves to a curb request: %s" % String(from_spline.get("reason", "")))
	if bool(from_spline.get("ok", false)):
		var spline_plan: Dictionary = from_spline["plan"]
		check_almost(float(spline_plan["angle_deg"]), 26.565, 0.1, "the spline direction sets the approach angle")

	# The avenue's real cross-section is used, not the street's.
	var avenue := _street_segment(net, 0.0, 80.0, &"avenue")
	var avenue_plan := _prepare(net, _request(avenue, 30.0, -1, 3.0, 0.0, &"curb_avenue"))
	check_true(bool(avenue_plan.get("ok", false)), "an avenue connection prepares")
	if bool(avenue_plan.get("ok", false)):
		var plan: Dictionary = avenue_plan["plan"]
		check_almost(float(plan["curb_offset_m"]), 7.3, 0.001, "the avenue curb is its asphalt edge")
		check_almost(float(plan["outer_offset_m"]), 10.3, 0.001, "the avenue outer edge is half its profile")
		check_almost(float(plan["sidewalk_width_m"]), 3.0, 0.001, "the avenue apron covers its sidewalk")
	_dispose(net)
