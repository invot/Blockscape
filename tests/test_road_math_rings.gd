extends "res://tests/TestCase.gd"
## The junction sidewalk ring invariants. They live here, not in lane R's test_road_math.gd, so a
## rewrite of that file cannot drop them; the file name makes `scripts/test.sh road_math` run both.
##
## What this pins: every junction shape builds exactly two surfaces, asphalt then sidewalk, named
## for the material that reads them; the ring keeps the curb distance from every arm's centreline,
## measured from the junction node rather than from world zero, so a junction anywhere on the map
## reads the same; it hugs the pavement outline at exactly one sidewalk width and never lies on the
## pavement itself; and a symmetric junction gets equal sidewalk area in every corner. The junction
## recipe is skills/03 §4 and the test contract is skills/08; the ring rules are pinned here.
## Nothing here drives a real scene or touches autoload state.

var _library: RoadProfileLibrary = null


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	_library = RoadProfileLibrary.new(false)


func _network() -> RoadNetwork:
	var net := RoadNetwork.new()
	get_tree_root().add_child(net)
	return net


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _profile(profile_id: String = "street") -> RoadProfile:
	return _library.get_profile(StringName(profile_id))


## A symmetric junction built at `origin`: {"node", "incident", "mesh", "pavement"}.
func _radial_junction(net: RoadNetwork, origin: Vector3, profile: RoadProfile, arms: int = 3) -> Dictionary:
	var node := net.add_node(origin)
	var incident: Array[RoadSegment] = []
	for i in arms:
		var angle := TAU * float(i) / float(arms)
		var far := net.add_node(origin + Vector3(cos(angle), 0.0, sin(angle)) * 40.0)
		incident.append(net.add_segment(node.id, far.id, profile))
	var built := RoadIntersectionBuilder.build(node, incident)
	return {
		"node": node,
		"incident": incident,
		"mesh": built.get("mesh"),
		"pavement": built.get("pavement", PackedVector2Array()),
	}


# --- the invariants ---------------------------------------------------------

## This is the invariant the broken build violated: it took half the cross-section as the curb,
## so the ring sat on the carriageway centreline. The band is one sidewalk width wide and the
## ring must stay outside every arm's carriageway.
func test_radial_junctions_keep_one_ring_outside_every_carriageway() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var half := RoadIntersectionBuilder.curb_half(street)
	var sidewalk := street.get_sidewalk_width()
	for arms in [3, 4, 5]:
		var built := _radial_junction(net, Vector3.ZERO, street, arms)
		var mesh: ArrayMesh = built["mesh"]
		check_true(mesh != null, "%d-way junction builds a mesh" % arms)
		if mesh == null:
			continue
		check_eq(
			mesh.get_surface_count(),
			2,
			"%d-way has pavement and one ring (surfaces=%d)" % [arms, mesh.get_surface_count()]
		)
		if mesh.get_surface_count() < 2:
			continue
		check_eq(
			mesh.surface_get_name(0),
			RoadIntersectionBuilder.SURFACE_ASPHALT,
			"%d-way surface 0 is the asphalt slab" % arms
		)
		check_eq(
			mesh.surface_get_name(1),
			RoadIntersectionBuilder.SURFACE_SIDEWALK,
			"%d-way surface 1 is the sidewalk ring" % arms
		)
		var node: RoadNode = built["node"]
		var ring := mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var clearance := _min_lateral_clearance(
			ring, _arm_directions(built["incident"], node), node.get_position_2d()
		)
		check_true(is_finite(clearance), "%d-way clearance was measured" % arms)
		check_true(
			clearance >= half - 0.06,
			"%d-way ring keeps off every carriageway (%.2f m of %.2f)" % [arms, clearance, half]
		)
		var pavement: PackedVector2Array = built["pavement"]
		var band := _max_offset_from_outline(mesh, 1, pavement)
		check_true(
			band <= sidewalk + 0.06,
			"%d-way ring stays within one sidewalk width (%.2f m of %.2f)" % [arms, band, sidewalk]
		)
		check_eq(_sidewalk_over_pavement(mesh, pavement), 0, "%d-way sidewalk stays off the pavement" % arms)
		var sectors := _ring_sector_areas(mesh, node, arms)
		var mean := 0.0
		var least := INF
		for area in sectors:
			mean += area
			least = minf(least, area)
		mean /= float(arms)
		check_true(
			mean > 1.0 and least >= mean * 0.98,
			"%d-way corners get equal sidewalk (least %.2f of mean %.2f)" % [arms, least, mean]
		)
	_dispose(net)


## A 90° corner leaves ground outside both carriageways, so it needs its own curb band. Without
## it the outer corner has no sidewalk and the arm sidewalks end in a gap.
func test_fork_ring_stays_off_both_carriageways() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var centre := net.add_node(Vector3.ZERO)
	var west := net.add_node(Vector3(-40, 0, 0))
	var fork := net.add_node(Vector3(40, 0, -40))
	var incident: Array[RoadSegment] = [
		net.add_segment(centre.id, west.id, street),
		net.add_segment(centre.id, fork.id, street),
	]
	var built := RoadIntersectionBuilder.build(centre, incident)
	check_true(bool(built["ok"]), "the fork junction builds")
	var mesh: ArrayMesh = built["mesh"]
	check_true(mesh != null, "the fork junction builds a mesh")
	if mesh != null:
		check_eq(mesh.get_surface_count(), 2, "the fork has pavement and a ring (surfaces=%d)" % mesh.get_surface_count())
	if mesh != null and mesh.get_surface_count() > 1:
		check_eq(
			mesh.surface_get_name(1),
			RoadIntersectionBuilder.SURFACE_SIDEWALK,
			"the fork ring is the sidewalk surface"
		)
		var half := RoadIntersectionBuilder.curb_half(street)
		var ring := mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var clearance := _min_lateral_clearance(ring, _arm_directions(incident, centre), centre.get_position_2d())
		check_true(is_finite(clearance), "the fork clearance was measured")
		check_true(
			clearance >= half - 0.06,
			"the fork ring keeps off both carriageways (%.2f m of %.2f)" % [clearance, half]
		)
		var pavement: PackedVector2Array = built["pavement"]
		var band := _max_offset_from_outline(mesh, 1, pavement)
		check_true(
			band <= street.get_sidewalk_width() + 0.06,
			"the fork ring stays within one sidewalk width (%.2f m of %.2f)" % [band, street.get_sidewalk_width()]
		)
		check_eq(_sidewalk_over_pavement(mesh, pavement), 0, "the fork sidewalk stays off the pavement")
	_dispose(net)


## A dead end gets a half-turn cap; it is the same stroke, so the same width rule holds.
func test_dead_end_cap_stays_within_one_sidewalk_width() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var end := net.add_node(Vector3.ZERO)
	var far := net.add_node(Vector3(40, 0, 0))
	var incident: Array[RoadSegment] = [net.add_segment(end.id, far.id, street)]
	var built := RoadIntersectionBuilder.build(end, incident)
	check_true(bool(built["ok"]), "a dead end builds")
	var mesh: ArrayMesh = built["mesh"]
	check_true(mesh != null, "a dead end builds a mesh")
	if mesh != null:
		check_eq(mesh.get_surface_count(), 2, "a dead end has pavement and a cap (surfaces=%d)" % mesh.get_surface_count())
	if mesh != null and mesh.get_surface_count() > 1:
		check_eq(
			mesh.surface_get_name(1),
			RoadIntersectionBuilder.SURFACE_SIDEWALK,
			"the cap is the sidewalk surface"
		)
		var pavement: PackedVector2Array = built["pavement"]
		var band := _max_offset_from_outline(mesh, 1, pavement)
		check_true(
			band <= street.get_sidewalk_width() + 0.06,
			"the dead-end cap stays within one sidewalk width (%.2f m of %.2f)" % [band, street.get_sidewalk_width()]
		)
		check_eq(_sidewalk_over_pavement(mesh, pavement), 0, "the dead-end sidewalk stays off the pavement")
	_dispose(net)


## The ring is measured from the node, not from world zero. The same fixture at (120, 0, -40) and
## at the origin must read the same clearance; a world-space measurement reads 70 m against 6 m.
func test_ring_is_translation_invariant() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var half := RoadIntersectionBuilder.curb_half(street)
	var far := _radial_junction(net, Vector3(120, 0, -40), street, 3)
	var near := _radial_junction(net, Vector3.ZERO, street, 3)
	var far_mesh: ArrayMesh = far["mesh"]
	var near_mesh: ArrayMesh = near["mesh"]
	check_true(far_mesh != null and near_mesh != null, "both 3-way junctions build")
	if far_mesh != null:
		check_eq(
			far_mesh.get_surface_count(),
			2,
			"the off-origin junction keeps its ring (surfaces=%d)" % far_mesh.get_surface_count()
		)
	if near_mesh != null:
		check_eq(
			near_mesh.get_surface_count(),
			2,
			"the junction at the origin keeps its ring (surfaces=%d)" % near_mesh.get_surface_count()
		)
	if far_mesh != null and near_mesh != null and far_mesh.get_surface_count() > 1 and near_mesh.get_surface_count() > 1:
		var far_node: RoadNode = far["node"]
		var near_node: RoadNode = near["node"]
		var far_clearance := _min_lateral_clearance(
			far_mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX] as PackedVector3Array,
			_arm_directions(far["incident"], far_node),
			far_node.get_position_2d()
		)
		var near_clearance := _min_lateral_clearance(
			near_mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX] as PackedVector3Array,
			_arm_directions(near["incident"], near_node),
			near_node.get_position_2d()
		)
		check_true(
			is_finite(far_clearance) and is_finite(near_clearance), "both clearances were measured"
		)
		check_true(
			far_clearance >= half - 0.06,
			"the off-origin ring keeps off every carriageway (%.2f m of %.2f)" % [far_clearance, half]
		)
		check_almost(
			far_clearance, near_clearance, 0.001, "moving the junction does not move the clearance"
		)
	_dispose(net)


## Street corners are an arc between the crosswalks, not a point: the sharp curb crossing is
## paved, no turn on the outline is steep, and the arc is over before the apron edge.
func test_street_corners_are_rounded_between_the_crosswalks() -> void:
	_begin()
	var net := _network()
	var street := _profile()
	var half := RoadIntersectionBuilder.curb_half(street)
	# T junctions in both draw orders: the apron reach must not depend on the order.
	for angles in [[0, 90, 180, 270], [0, 180, 90], [0, 180, 270], [0, 60, 200], [0, 50, 200], [0, 90]]:
		# The 50° fork at world zero is where micron-apart union points once lost the rounding.
		var node := net.add_node(Vector3.ZERO if 50 in angles else Vector3(30, 0, -20))
		var origin := node.get_position_2d()
		var incident: Array[RoadSegment] = []
		for degrees in angles:
			var ray := Vector2.from_angle(deg_to_rad(degrees)) * 40.0
			var far := net.add_node(node.position + Vector3(ray.x, 0.0, ray.y))
			incident.append(net.add_segment(node.id, far.id, street))
		var pavement: PackedVector2Array = RoadIntersectionBuilder.plan(node, incident)["pavement"]
		var reach := RoadIntersectionBuilder.apron_reach(node, incident)
		var sorted_angles: Array = angles.duplicate()
		sorted_angles.sort()
		for i in sorted_angles.size():
			var gap := deg_to_rad(fposmod(sorted_angles[(i + 1) % sorted_angles.size()] - sorted_angles[i], 360.0))
			if gap > deg_to_rad(140.0):  # nearly straight: the arc barely leaves the sharp point
				continue
			var middle := Vector2.from_angle(deg_to_rad(sorted_angles[i]) + gap * 0.5)
			var sharp := origin + middle * (half / sin(gap * 0.5) + 0.1)
			check_true(
				Geometry2D.is_point_in_polygon(sharp, pavement),
				"%s corner %d is cut back past the sharp point" % [str(angles), i]
			)
		var steepest := 0.0
		var count := pavement.size()
		for i in count:
			var before := pavement[i] - pavement[(i - 1 + count) % count]
			var after := pavement[(i + 1) % count] - pavement[i]
			if before.length() < 0.01 or after.length() < 0.01:
				continue
			# Only turns into the pavement are street corners; the arm ends turn the other way.
			steepest = maxf(steepest, -rad_to_deg(before.angle_to(after)))
		check_true(steepest < 25.0, "%s has no sharp street corner (%.0f°)" % [str(angles), steepest])
		var patches := RoadIntersectionBuilder.corner_returns(node, incident, reach)
		check_true(patches.size() >= 1, "%s has rounded corners" % str(angles))
		for patch in patches:
			for point in patch:
				for degrees in angles:
					var ray := Vector2.from_angle(deg_to_rad(degrees))
					check_true((point - origin).dot(ray) < reach, "%s arc ends before the crosswalk" % str(angles))
		net.clear()
	_dispose(net)


# --- helpers ----------------------------------------------------------------

## Unit vectors from the junction node down each incident arm, in `incident` order.
func _arm_directions(incident: Array, node: RoadNode) -> Array[Vector2]:
	var node_2d := node.get_position_2d()
	var out: Array[Vector2] = []
	for segment in incident:
		var far: Vector3 = segment.get_start_position() if segment.start_node_id != node.id else segment.get_end_position()
		out.append((Vector2(far.x, far.z) - node_2d).normalized())
	return out


## Closest a plan point comes to a carriageway centreline it projects onto, measured from the
## junction node the way `_outside_carriageway` clips. Arm directions are unit vectors and
## `cross` is the exact perpendicular distance at any length, where a clamped closest-point
## segment stops at its far end. Returns INF when no vertex projects ahead of any arm, which is
## why every caller asserts `is_finite` before the threshold.
func _min_lateral_clearance(points: PackedVector3Array, directions: Array[Vector2], origin: Vector2) -> float:
	var clearance := INF
	for vertex in points:
		var point := Vector2(vertex.x, vertex.z) - origin
		for direction in directions:
			if direction.dot(point) < 0.0:
				continue
			clearance = minf(clearance, absf(direction.cross(point)))
	return clearance


## Furthest a plan point on `surface` sits from the pavement outline. The band hugs the outline
## at exactly one width, so a join that overshoots (an uncapped miter reaches 1.5 widths at a
## sharp corner) shows up here as a number past the width.
func _max_offset_from_outline(mesh: ArrayMesh, surface: int, pavement: PackedVector2Array) -> float:
	if mesh == null or mesh.get_surface_count() <= surface:
		return INF
	var furthest := 0.0
	for vertex in mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
		furthest = maxf(furthest, _distance_to_outline(Vector2(vertex.x, vertex.z), pavement))
	return furthest


## Shortest plan distance from a point to the outline of a polygon.
func _distance_to_outline(point: Vector2, polygon: PackedVector2Array) -> float:
	var closest := INF
	var count := polygon.size()
	if count < 2:
		return closest
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		closest = minf(closest, point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)))
	return closest


## Sidewalk triangles whose plan centroid falls on the pavement, or -1 when there is no ring.
## The band belongs outside the asphalt; every other guard here measures against a carriageway
## centreline and would not notice a band piece lying on the road surface itself.
func _sidewalk_over_pavement(mesh: ArrayMesh, pavement: PackedVector2Array) -> int:
	if mesh == null or mesh.get_surface_count() < 2 or pavement.size() < 3:
		return -1
	var vertices := mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var indices := mesh.surface_get_arrays(1)[Mesh.ARRAY_INDEX] as PackedInt32Array
	var over := 0
	for i in range(0, indices.size() - 2, 3):
		var a := Vector2(vertices[indices[i]].x, vertices[indices[i]].z)
		var b := Vector2(vertices[indices[i + 1]].x, vertices[indices[i + 1]].z)
		var c := Vector2(vertices[indices[i + 2]].x, vertices[indices[i + 2]].z)
		if absf((b - a).cross(c - a)) <= 0.000001:
			continue
		if Geometry2D.is_point_in_polygon((a + b + c) / 3.0, pavement):
			over += 1
	return over


## Top-band area of the ring in each `TAU / arms` sector about the node. A symmetric junction
## puts the same sidewalk area in every corner, so a clipped or misplaced wedge shows up as an
## uneven split. Vertical wall triangles project to zero plan area and drop out.
func _ring_sector_areas(mesh: ArrayMesh, node: RoadNode, arms: int = 3) -> Array[float]:
	var areas: Array[float] = []
	for i in arms:
		areas.append(0.0)
	if mesh == null or mesh.get_surface_count() < 2:
		return areas
	var origin := node.get_position_2d()
	var vertices := mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var indices := mesh.surface_get_arrays(1)[Mesh.ARRAY_INDEX] as PackedInt32Array
	for i in range(0, indices.size() - 2, 3):
		var a := Vector2(vertices[indices[i]].x, vertices[indices[i]].z) - origin
		var b := Vector2(vertices[indices[i + 1]].x, vertices[indices[i + 1]].z) - origin
		var c := Vector2(vertices[indices[i + 2]].x, vertices[indices[i + 2]].z) - origin
		var centroid := (a + b + c) / 3.0
		var angle := wrapf(atan2(centroid.y, centroid.x), 0.0, TAU)
		var sector := clampi(int(angle / (TAU / float(arms))), 0, arms - 1)
		areas[sector] += absf((b - a).cross(c - a)) * 0.5
	return areas
