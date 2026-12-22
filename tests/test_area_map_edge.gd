extends "res://tests/TestCase.gd"
## Dragging a community past the map edge stops its outline at the edge, and a junction's
## middle never bulges out of a through road.


class FakePipeline extends RefCounted:
	func submit(_snapshot: Dictionary) -> int:
		return 0

	func evaluate_now(_snapshot: Dictionary) -> Dictionary:
		return {}

	func get_latest() -> Dictionary:
		return {}


func _drawn_session() -> CommunityPlannerSession:
	var session := CommunityPlannerSession.new()
	session.setup(null)
	session.set_pipeline(FakePipeline.new())
	session.set_active(true)
	var rows := PolygonDrawController.rows(PolygonDrawController.edges_from_points(
		PackedVector2Array([Vector2(0, 0), Vector2(80, 0), Vector2(80, 60), Vector2(0, 60)])
	))
	session.apply_edit({"kind": &"set_edges", "edges": rows}, "Draw area")
	return session


func _send(session: CommunityPlannerSession, event: InputEvent, at: Vector2, off_map: bool) -> void:
	var world := Vector3(at.x, 0, at.y)
	var hit := {"hit": true, "position": world}
	if off_map:
		hit = {"hit": false, "position": Vector3.ZERO, "beyond": world}
	session.handle_pointer(event, hit)


func _drag(session: CommunityPlannerSession, from: Vector2, to: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	_send(session, InputEventMouseMotion.new(), from, not GridManager.is_in_bounds(from))
	_send(session, press, from, not GridManager.is_in_bounds(from))
	_send(session, InputEventMouseMotion.new(), to, not GridManager.is_in_bounds(to))
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	_send(session, release, to, not GridManager.is_in_bounds(to))


func _corners(session: CommunityPlannerSession) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for edge in session.get_plan().edges:
		out.append(edge.start)
	return out


func test_a_corner_dragged_past_the_map_stops_at_the_edge() -> void:
	var session := _drawn_session()
	var edge := GridManager.get_bounds().end
	_drag(session, Vector2(80, 60), edge + Vector2(150, 90))
	check_true(_corners(session).has(edge), "the corner lands on the map corner: %s" % [_corners(session)])


func _click(session: CommunityPlannerSession, at: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	_send(session, InputEventMouseMotion.new(), at, not GridManager.is_in_bounds(at))
	_send(session, press, at, not GridManager.is_in_bounds(at))
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	_send(session, release, at, not GridManager.is_in_bounds(at))


func test_a_shape_drawn_past_the_map_snaps_to_the_edge_and_finishes() -> void:
	var session := CommunityPlannerSession.new()
	session.setup(null)
	session.set_pipeline(FakePipeline.new())
	session.set_active(true)
	var end := GridManager.get_bounds().end
	var start := end - Vector2(80, 60)
	for point: Vector2 in [start, Vector2(end.x + 70, start.y), end + Vector2(90, 120), Vector2(start.x, end.y + 40)]:
		_click(session, point)
		OS.delay_msec(PolygonDrawController.DOUBLE_CLICK_MSEC + 20)
	_click(session, start)
	var corners := _corners(session)
	check_eq(corners.size(), 4, "the outline finishes: %s" % [corners])
	for corner in corners:
		check_true(GridManager.is_in_bounds(corner), "%s is on the map" % corner)
	check_true(corners.has(end), "the far corner is the map corner: %s" % [corners])


func test_resizing_past_the_map_fills_to_the_edge() -> void:
	var session := _drawn_session()
	var grip: Vector2 = Vector2.INF
	for row in session.get_shape_view().get("handles", []):
		if row["kind"] == &"resize":
			grip = row["point"]
	check_true(grip != Vector2.INF, "there is a resize grip")
	_drag(session, grip, grip * 40.0)
	var end := GridManager.get_bounds().end
	var corners := _corners(session)
	for corner in corners:
		check_true(GridManager.is_in_bounds(corner), "%s is on the map" % corner)
	check_true(corners.has(end), "the far corner is the map corner: %s" % [corners])


func test_moving_past_the_map_slides_along_the_edge() -> void:
	var session := _drawn_session()
	_drag(session, Vector2(40, 30), Vector2(900, 30))
	var end := GridManager.get_bounds().end
	var corners := _corners(session)
	check_true(corners.has(Vector2(end.x, 0)) and corners.has(Vector2(end.x - 80, 60)),
		"the area keeps its size against the edge: %s" % [corners])


func test_a_side_branch_does_not_bulge_the_far_side_of_a_through_road() -> void:
	var library := RoadProfileLibrary.new(false)
	var narrow := library.get_profile(&"street")
	var wide := RoadProfileLibrary.picker_profile(&"avenue_wide")
	var network := RoadNetwork.new()
	var middle := network.add_node(Vector3.ZERO)
	for row in [[Vector3(0, 0, -60), narrow], [Vector3(0, 0, 60), narrow], [Vector3(60, 0, 0), wide]]:
		var far := network.add_node(row[0])
		network.add_segment(middle.id, far.id, row[1])
	var incident: Array[RoadSegment] = []
	for segment in network.get_segments():
		incident.append(segment)
	var planned := RoadIntersectionBuilder.plan(middle, incident)
	var reach := 0.0
	for point in planned["pavement"] as PackedVector2Array:
		reach = minf(reach, point.x)
	check_almost(reach, -RoadIntersectionBuilder.curb_half(narrow), 0.05, "the far curb stays straight")
	network.free()


## Regression (BM0.5): the land past the fence was wound face down, so it was lit from below
## and drew a dark hard edge around the map.
func test_the_land_past_the_fence_faces_up_and_shares_the_district_grass() -> void:
	var parent := Node3D.new()
	var ring := WorldDressing.build_outer_ground(parent, 200.0)
	var arrays := ring.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var down := 0
	for index in range(0, indices.size() - 2, 3):
		if not Geom2D.faces_up(vertices[indices[index]], vertices[indices[index + 1]], vertices[indices[index + 2]]):
			down += 1
	check_eq(indices.size(), 24, "four sides, two triangles each")
	check_eq(down, 0, "every triangle faces up")
	var terrain := ShaderMaterial.new()
	terrain.shader = load("res://systems/terrain/shaders/terrain_surface.gdshader")
	terrain.set_shader_parameter("grass_color", Color("426d5b"))
	WorldDressing.match_grass(ring, terrain)
	var material := ring.material_override as ShaderMaterial
	check_eq(material.get_shader_parameter("grass_a"), Color("426d5b"), "the ring takes the biome grass")
	parent.free()
