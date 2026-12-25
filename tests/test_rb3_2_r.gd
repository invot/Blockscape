extends "res://tests/TestCase.gd"
## Authored curve fit, anchors, tool gestures, split and persistence.

var _library: RoadProfileLibrary


func _setup() -> void:
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(100000000)
	RoadService.set_network(null)
	_library = RoadProfileLibrary.new(false)


func _profile() -> RoadProfile:
	if _library == null:
		_library = RoadProfileLibrary.new(false)
	return _library.get_profile(&"street")


func _restore(ids: Dictionary, funds: Dictionary, old: RoadNetwork = null) -> void:
	RoadService.set_network(old)
	CommandStack.clear()
	EconomyManager.load_state(funds)
	Ids.restore(ids)


func _hit(pos: Vector3) -> Dictionary:
	return {"hit": true, "position": pos, "normal": Vector3.UP}


func _button(pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	return event


func _click(tool: RoadTool, pos: Vector3) -> bool:
	var a := tool.handle_pointer(_button(true), _hit(pos))
	tool.handle_pointer(_button(false), _hit(pos))
	return a


func _move(tool: RoadTool, pos: Vector3) -> bool:
	return tool.handle_pointer(InputEventMouseMotion.new(), _hit(pos))


func _make_tool(net: RoadNetwork) -> RoadTool:
	var tool := RoadTool.new()
	tool.setup(net, null, _library)
	return tool


func _new_net(ids: Dictionary) -> RoadNetwork:
	var net := RoadNetwork.new()
	RoadService.set_network(net)
	ids.merge(Ids.snapshot(), true)
	return net


func _is_simple(points: PackedVector3Array) -> bool:
	var flat := PackedVector2Array()
	for point in points:
		flat.append(Vector2(point.x, point.z))
	for i in range(flat.size() - 1):
		for j in range(i + 2, flat.size() - 1):
			var hit: Variant = Geometry2D.segment_intersects_segment(flat[i], flat[i + 1], flat[j], flat[j + 1])
			if hit != null:
				return false
	return true


func _point_segment_distance(point: Vector2, a: Vector2, b: Vector2) -> float:
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b))


func _max_deviation(coarse: PackedVector3Array, fine: PackedVector3Array) -> float:
	var worst := 0.0
	for sample in fine:
		var p := Vector2(sample.x, sample.z)
		var best := INF
		for i in range(coarse.size() - 1):
			var a := Vector2(coarse[i].x, coarse[i].z)
			var b := Vector2(coarse[i + 1].x, coarse[i + 1].z)
			best = minf(best, _point_segment_distance(p, a, b))
		worst = maxf(worst, best)
	return worst


func _dir_near(points: PackedVector3Array, target: Vector3) -> Array[Vector2]:
	var best := 0
	var best_d := INF
	for i in points.size():
		var d := Vector2(points[i].x - target.x, points[i].z - target.z).length()
		if d < best_d:
			best_d = d
			best = i
	var before := Vector2(points[best].x - points[best - 1].x, points[best].z - points[best - 1].z).normalized() if best > 0 else Vector2.RIGHT
	var after := Vector2(points[best + 1].x - points[best].x, points[best + 1].z - points[best].z).normalized() if best + 1 < points.size() else before
	return [before, after]


func test_quarter_turn_and_tangent_continuity() -> void:
	var knots := PackedVector3Array([
		Vector3(30, 0, 0), Vector3(25.98, 0, 15), Vector3(15, 0, 25.98), Vector3(0, 0, 30),
	])
	var points := RoadCurve.sample(knots)
	var fine := RoadCurve.sample(knots, PackedInt32Array(), PackedVector3Array(), 0.0005)
	check_true(points.size() >= 4, "quarter turn is sampled")
	check_eq(points[0], knots[0], "start knot kept")
	check_eq(points[points.size() - 1], knots[knots.size() - 1], "end knot kept")
	check_lt(_max_deviation(points, fine), 0.051, "adaptive plan stays within 5 cm of the spline")
	check_true(_is_simple(points), "quarter turn is simple")
	check_eq(RoadCurve.validate(points, 7.8), "", "wide street passes validation")
	check_true(RoadCurve.signed_area(points) != 0.0, "consistent winding")
	for interior in [1, 2]:
		var directions := _dir_near(points, knots[interior])
		check_true(directions[0].dot(directions[1]) > 0.85, "tangent continuous through knot %d" % interior)
	var worst_radius := 0.0
	for p in points:
		worst_radius = maxf(worst_radius, absf(Vector2(p.x, p.z).length() - 30.0))
	check_lt(worst_radius, 1.0, "circle-like quarter turn stays near the circle")


func test_s_inflection_and_controlled_corners() -> void:
	var knots := PackedVector3Array([
		Vector3(-40, 0, 0), Vector3(-15, 0, 15), Vector3(15, 0, -15), Vector3(40, 0, 0),
	])
	var points := RoadCurve.sample(knots)
	check_true(_is_simple(points), "S curve is simple")
	check_eq(RoadCurve.validate(points, 4.0), "", "S curve valid")
	var has_pos := false
	var has_neg := false
	for p in points:
		has_pos = has_pos or p.z > 5.0
		has_neg = has_neg or p.z < -5.0
	check_true(has_pos and has_neg, "S curve crosses its inflection")
	for interior in [1, 2]:
		var directions := _dir_near(points, knots[interior])
		check_true(directions[0].dot(directions[1]) > 0.85, "S tangent smooth at knot %d" % interior)
	var smooth := RoadCurve.through_point(Vector3(0, 0, 0), Vector3(20, 0, 14), Vector3(40, 0, 0))
	check_true(bool(smooth.get("ok", false)), "smooth through point plans")
	var corner := RoadCurve.through_point(Vector3(0, 0, 0), Vector3(20, 0, 14), Vector3(40, 0, 0), Vector3.ZERO, Vector3.ZERO, true)
	check_true(bool(corner.get("ok", false)), "corner through point plans")
	var smooth_dirs := _dir_near(smooth["points"], Vector3(20, 0, 14))
	var corner_dirs := _dir_near(corner["points"], Vector3(20, 0, 14))
	check_true(smooth_dirs[0].dot(smooth_dirs[1]) > 0.85, "smooth through point is tangent continuous")
	check_true(corner_dirs[0].dot(corner_dirs[1]) < smooth_dirs[0].dot(smooth_dirs[1]) - 0.02, "corner breaks the tangent")
	check_true((corner["corners"] as PackedInt32Array).has(1), "corner flag recorded")
	check_lt(_max_deviation(smooth["points"], RoadCurve.sample([Vector3(0, 0, 0), Vector3(20, 0, 14), Vector3(40, 0, 0)])), 0.051, "preview sampler consistent")


func test_near_straight_and_straighten() -> void:
	GridManager.reset()
	Ids.reset()
	var knots := PackedVector3Array([Vector3(0, 0, 0), Vector3(20, 0, 0.02), Vector3(40, 0, 0)])
	var points := RoadCurve.sample(knots)
	check_eq(RoadCurve.validate(points, 4.0), "", "near-straight span valid")
	check_almost(RoadCurve.length_of(points), 40.0, 0.1, "near-straight keeps its length")
	var net := RoadNetwork.new()
	var node_a := net.add_node(Vector3.ZERO)
	var node_b := net.add_node(Vector3(40, 0, 0))
	var seg := net.add_segment(node_a.id, node_b.id, _profile())
	seg.set_authored(knots)
	var chord := RoadCurve.straighten(seg)
	check_true(bool(chord["ok"]), "straighten works")
	check_eq((chord["points"] as PackedVector3Array).size(), 2, "straighten restores the chord")
	check_almost(RoadCurve.length_of(chord["points"]), 40.0, 0.001, "chord is exact")
	var plan := net.plan_curve_edit(seg.id, chord["curve_knots"], chord["curve_corners"], chord["curve_tangents"], false)
	check_true(bool(plan["ok"]), "straight chord edits the segment")
	check_true(net.apply_plan(plan), "straight edit applies")
	check_eq(seg.is_authored_curve(), true, "straighten keeps authored version")
	check_eq(seg.curve_knots.size(), 2, "two knots after straighten")
	net.free()


func test_rejects_cusp_reversal_tight_and_near_singular() -> void:
	GridManager.reset()
	Ids.reset()
	var reversed := RoadCurve.sample(PackedVector3Array([Vector3(0, 0, 0), Vector3(20, 0, 0), Vector3(10, 0, 0)]))
	check_true(RoadCurve.validate(reversed) != "", "reversed span is refused")
	var cusp := PackedVector3Array([
		Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(10.05, 0, 0.01), Vector3(2, 0, 0.01),
	])
	check_true(RoadCurve.validate(cusp).contains("fold"), "cusp is refused with a fold message")
	var bowtie := PackedVector3Array([
		Vector3(0, 0, 0), Vector3(20, 0, 20), Vector3(20, 0, 0), Vector3(0, 0, 20),
	])
	check_true(RoadCurve.validate(bowtie).contains("crosses"), "self-crossing bend is refused")
	var tight_knots := PackedVector3Array([
		Vector3(6, 0, 0), Vector3(4.24, 0, 4.24), Vector3(0, 0, 6),
	])
	var tight := RoadCurve.sample(tight_knots)
	check_eq(RoadCurve.validate(tight, 2.0), "", "tight bend legal for a narrow road")
	check_true(RoadCurve.validate(tight, 7.0).contains("tight"), "tight inner curb is refused for a wide road")
	var near := RoadCurve.through_point(Vector3.ZERO, Vector3(0.1, 0, 0.05), Vector3(40, 0, 0))
	check_false(bool(near["ok"]), "near-singular grip refused")
	check_true(String(near["reason"]).contains("farther"), "near-singular grip explains the repair")
	var net := RoadNetwork.new()
	var end := net.add_node(Vector3(40, 0, 0))
	var start := net.add_node(Vector3.ZERO)
	var bad := net.plan_placement(&"", Vector3.ZERO, Vector3(40, 0, 0), _profile(), false, 0.0, end.id,
		{"knots": PackedVector3Array([Vector3.ZERO, Vector3(30, 0, 0), Vector3(10, 0, 0), Vector3(40, 0, 0)]), "is_curve": true})
	check_false(bool(bad["ok"]), "network refuses a reversed authored span")
	net.free()


func test_through_point_tool_stages_canonical_curve() -> void:
	_setup()
	var ids := Ids.snapshot()
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var tool := _make_tool(live)
	tool.begin_road_plan()
	tool.set_option(&"mode", RoadTool.THROUGH)
	check_true(_click(tool, Vector3(0, 0, 0)), "through curve arms")
	_check_curve_tool_flow(tool, live)
	tool.free()
	live.free()
	_restore(ids, funds, old)


func _check_curve_tool_flow(tool: RoadTool, live: RoadNetwork) -> void:
	_move(tool, Vector3(20, 0, 8))
	check_true(_click(tool, Vector3(20, 0, 12)), "second click fixes the through point")
	_move(tool, Vector3(60, 0, 0))
	var preview: PackedVector3Array = tool._plan.get("draft", PackedVector3Array())
	check_true(preview.size() >= 3, "curve preview is sampled")
	check_true(bool(tool._plan.get("authored", false)), "preview is an authored curve")
	check_true(_click(tool, Vector3(60, 0, 0)), "third click stages the curve")
	var snap := tool.road_plan_snapshot()
	check_eq(snap.get("items", []).size(), 1, "one draft step")
	check_true(bool(snap.get("dirty", false)), "dirty plan")
	check_true(bool(snap.get("curve", false)), "snapshot reports a curve")
	var staged: PackedVector3Array = tool._graph.get_segments()[0].control_points
	var worst := 0.0
	for p in preview:
		var nearest := INF
		for q in staged:
			nearest = minf(nearest, Vector2(p.x - q.x, p.z - q.z).length())
		worst = maxf(worst, nearest)
	check_lt(worst, 0.05, "preview matches the staged curve within 5 cm")
	var segment := tool._session.graph.get_segments()[0]
	check_true(segment.is_authored_curve(), "staged segment is authored")
	check_eq(segment.curve_version, RoadCurve.VERSION, "curve version pinned")
	check_eq(segment.curve_knots.size(), 3, "three authored knots")
	check_true(segment.is_curve, "curve flag set")
	check_eq(tool._graph.get_segment_count(), 1, "live graph untouched")
	check_eq(live.get_segment_count(), 0, "no live segment yet")
	var price := int(snap.get("cost_cents", 0))
	check_true(price > 0, "curve is priced")
	check_true(tool.road_plan_history(false), "local undo")
	check_false(bool(tool.road_plan_snapshot().get("dirty", true)), "local undo clears the draft")
	check_true(tool.road_plan_history(true), "local redo")
	var cmd := tool.road_plan_command()
	tool.deactivate()
	check_true(cmd != null, "one curve command")
	if cmd == null:
		return
	check_eq(cmd.cost_cents, -price, "command charges the quote")
	var template_count := live.get_segment_count()
	check_true(CommandStack.commit(cmd), "apply the authored curve")
	var built: RoadSegment = live.get_segments()[0]
	check_eq(live.get_segment_count(), template_count + 1, "one built segment")
	check_true(built.is_authored_curve(), "built segment keeps authored data")
	var built_worst := 0.0
	for p in preview:
		var nearest := INF
		for q in built.control_points:
			nearest = minf(nearest, Vector2(p.x - q.x, p.z - q.z).length())
		built_worst = maxf(built_worst, nearest)
	check_lt(built_worst, 0.05, "built road matches the preview within 5 cm")
	check_true(absf(built.get_length() - float(snap.get("length_m", 0.0))) < 0.1, "quoted length matches the built road")
	var after := live.capture_state()
	var mesh := RoadMeshBuilder.build(built)
	var asphalt_index := RoadMeshBuilder.surface_index(mesh, RoadMeshBuilder.SURFACE_ASPHALT)
	check_true(asphalt_index >= 0, "asphalt surface built")
	if asphalt_index >= 0:
		var arrays := mesh.surface_get_arrays(asphalt_index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		check_true(vertices.size() >= 3 and indices.size() >= 3, "asphalt geometry exists")
		if vertices.size() >= 3 and indices.size() >= 3:
			check_true(Geom2D.faces_up(vertices[indices[0]], vertices[indices[1]], vertices[indices[2]]), "asphalt winding faces up")
	check_true(CommandStack.undo(), "undo the curve")
	check_eq(live.get_segment_count(), template_count, "curve removed")
	check_true(CommandStack.redo(), "redo the curve")
	check_eq(live.capture_state(), after, "redo restores curves and IDs")
	# Persistence: authored version round-trips; legacy saves without the keys still load.
	var state := live.capture_state()
	var loaded := RoadNetwork.new()
	loaded.load_state(state)
	var round: RoadSegment = loaded.get_segments()[0]
	check_true(round.is_authored_curve(), "authored curve reloads")
	check_eq(round.curve_knots, built.curve_knots, "knots round-trip")
	check_eq(round.curve_corners, built.curve_corners, "corners round-trip")
	check_eq(round.curve_tangents, built.curve_tangents, "tangents round-trip")
	check_eq(round.control_points, built.control_points, "control points round-trip")
	var legacy_state := state.duplicate(true)
	var row: Dictionary = legacy_state["segments"][0]
	row.erase("curve_version")
	row.erase("curve_knots")
	row.erase("curve_corners")
	row.erase("curve_tangents")
	var legacy_loaded := RoadNetwork.new()
	legacy_loaded.load_state(legacy_state)
	var legacy_seg: RoadSegment = legacy_loaded.get_segments()[0]
	check_false(legacy_seg.is_authored_curve(), "save without curve keys loads as legacy")
	check_eq(legacy_seg.curve_version, 0, "legacy default version")
	check_eq(legacy_seg.control_points, built.control_points, "legacy points kept")
	loaded.free()
	legacy_loaded.free()


func test_bend_grip_straighten_finish_and_cancel() -> void:
	_setup()
	var ids := Ids.snapshot()
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var tool := _make_tool(live)
	tool.begin_road_plan()
	check_true(_click(tool, Vector3(0, 0, 0)), "straight arms")
	_move(tool, Vector3(60, 0, 0))
	var grip := tool.get_bend_grip()
	check_false(grip.is_empty(), "straight preview shows a bend grip")
	check_almost(float(grip.get("position", Vector3.ZERO).x), 30.0, 0.1, "grip sits at the midpoint")
	var grips := tool.get_curve_grips()
	check_true(grips.any(func(row: Dictionary) -> bool: return row.get("kind", &"") == &"bend"), "snapshot grip list has the bend")
	# Press on the grip and drag it: this is the no-modifier bend gesture.
	check_true(tool.handle_pointer(_button(true), _hit(Vector3(30, 0, 0))), "grip press consumed")
	check_true(tool.is_armed(), "grip drag keeps the stroke alive")
	_move(tool, Vector3(30, 0, 16))
	check_true(bool(tool._plan.get("ok", false)), "dragged bend is valid")
	check_true(bool(tool.road_plan_snapshot().get("can_straighten", false)), "armed curve can straighten")
	check_true(bool(tool.road_plan_snapshot().get("can_finish", false)), "armed curve can finish")
	var curve_draft: PackedVector3Array = tool._plan.get("draft", PackedVector3Array())
	var max_z := 0.0
	for p in curve_draft:
		max_z = maxf(max_z, absf(p.z))
	check_true(max_z > 8.0, "preview bends through the dragged grip")
	check_true(bool(tool._plan.get("authored", false)), "grip bend is authored")
	# Dragging into a self-crossing spot keeps the last valid grip.
	var last_through := tool._through
	_move(tool, Vector3(0.05, 0, 0))
	check_true(bool(tool._plan.get("ok", false)), "invalid grip move keeps the last valid plan")
	check_true(tool._through.is_equal_approx(last_through), "last editable grip kept")
	check_true(not tool._reason.is_empty(), "failed grip shows repair advice")
	_move(tool, Vector3(30, 0, 16))
	tool.handle_pointer(_button(false), _hit(Vector3(30, 0, 16)))
	var snap := tool.road_plan_snapshot()
	check_eq(snap.get("items", []).size(), 1, "bend grip stages one step")
	# Local undo removes the bend, redo restores it.
	check_true(tool.road_plan_history(false), "undo bend")
	check_true(tool.road_plan_history(true), "redo bend")
	var bent := tool._session.graph.get_segments()[0]
	check_true(bent.is_authored_curve() and bent.curve_knots.size() == 3, "bend stored three knots")
	# New straight stroke, converted to a through-point curve, then straightened and finished.
	check_true(_click(tool, Vector3(0, 0, 40)), "second stroke arms")
	_move(tool, Vector3(50, 0, 40))
	check_true(_click(tool, Vector3(50, 0, 40)), "second stroke staged")
	var before_items: Array = tool.road_plan_snapshot().get("items", [])
	var before_second := before_items.size()
	check_true(_click(tool, Vector3(0, 0, 70)), "third stroke arms")
	_move(tool, Vector3(40, 0, 70))
	check_true(tool.curve_intent(&"curve"), "curve intent enters through mode")
	check_eq(tool.mode, RoadTool.THROUGH, "through mode selected")
	check_true(_click(tool, Vector3(20, 0, 70)), "through point accepted")
	_move(tool, Vector3(40, 0, 70))
	_move(tool, Vector3(45, 0, 78))
	check_true(bool(tool._plan.get("authored", false)), "through preview is curved: ok=%s reason=%s" % [str(tool._plan.get("ok", false)), str(tool._plan.get("reason", ""))])
	check_true(tool.curve_intent(&"corner"), "corner intent toggles")
	check_true((tool._plan.get("curve_corners", PackedInt32Array()) as PackedInt32Array).has(1), "corner applied to through knot")
	check_true(tool.curve_intent(&"straighten"), "straighten intent")
	check_false(bool(tool._plan.get("authored", false)), "straighten restores a straight preview")
	check_eq((tool._plan.get("draft", PackedVector3Array()) as PackedVector3Array).size(), 2, "straighten is the chord")
	check_true(tool.curve_intent(&"finish"), "finish commits the straight")
	check_eq(tool.road_plan_snapshot().get("items", []).size(), before_second + 1, "finished stroke is one step")
	var finished: RoadSegment = tool._session.graph.get_segments()[tool._session.graph.get_segments().size() - 1]
	check_false(finished.is_authored_curve(), "straightened chord is a plain straight")
	# Cancel path before staging another curve.
	check_true(_click(tool, Vector3(-60, 0, 40)), "cancel stroke arms")
	_move(tool, Vector3(-20, 0, 50))
	check_eq(tool.road_plan_snapshot().get("items", []).size(), before_second + 1, "cancel preview not staged")
	check_true(tool.curve_intent(&"cancel"), "cancel intent")
	check_false(tool.is_armed(), "cancel clears the pending stroke")
	check_eq(tool.road_plan_snapshot().get("items", []).size(), before_second + 1, "accepted steps unchanged by cancel")
	tool.deactivate()
	tool.free()
	live.free()
	_restore(ids, funds, old)


func test_anchor_move_is_one_step_and_cancel_keeps_curve() -> void:
	_setup()
	var ids := Ids.snapshot()
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var start := live.add_node(Vector3(-40, 0, 0))
	var finish := live.add_node(Vector3(40, 0, 0))
	var seg := live.add_segment(start.id, finish.id, _profile())
	seg.set_authored(PackedVector3Array([Vector3(-40, 0, 0), Vector3(0, 0, 18), Vector3(40, 0, 0)]))
	seg.is_curve = true
	var original_knots := seg.curve_knots.duplicate()
	var original_points := seg.control_points.duplicate()
	var accepted_state := live.capture_state()
	var tool := _make_tool(live)
	tool.begin_road_plan()
	var picked := tool.pick_anchor(_hit(Vector3(0, 0, 18)), 3.0)
	check_false(picked.is_empty(), "middle bend is pickable")
	check_eq(int(picked.get("index", -1)), 1, "middle anchor picked")
	check_true(tool.begin_anchor_drag(picked), "anchor drag begins")
	check_true(tool.drag_anchor(Vector3(8, 0, 24)), "anchor moves")
	check_true(tool.is_anchor_dragging(), "drag in progress")
	check_eq(live.get_segment(seg.id).curve_knots, original_knots, "live graph untouched during drag")
	# A cancel after a valid move must leave the accepted control points alone.
	tool.cancel_anchor_drag()
	check_eq(live.get_segment(seg.id).control_points, original_points, "cancel keeps accepted points")
	check_true(tool.begin_anchor_drag(picked), "anchor drag begins again")
	check_true(tool.drag_anchor(Vector3(8, 0, 24)), "anchor moves again")
	var preview_points: PackedVector3Array = tool._plan.get("draft", PackedVector3Array())
	check_true(tool.finish_anchor_drag(), "anchor drag stages one step")
	var snap := tool.road_plan_snapshot()
	check_eq(snap.get("items", []).size(), 1, "one draft step for the grip move")
	check_true(bool(snap.get("dirty", false)), "dirty after grip move")
	check_eq(tool._session.graph.get_segment(seg.id).curve_knots[1], Vector3(8, 0, 24), "staged knot moved")
	var staged_points: PackedVector3Array = tool._session.graph.get_segment(seg.id).control_points
	var worst := 0.0
	for p in preview_points:
		var nearest := INF
		for q in staged_points:
			nearest = minf(nearest, Vector2(p.x - q.x, p.z - q.z).length())
		worst = maxf(worst, nearest)
	check_lt(worst, 0.05, "grip preview matches staged geometry")
	check_true(tool.road_plan_history(false), "undo grip move")
	check_eq(tool._session.graph.get_segment(seg.id).curve_knots, original_knots, "undo restores knots")
	check_true(tool.road_plan_history(true), "redo grip move")
	# The inverse drag on the moved anchor is refused and keeps the accepted curve.
	check_true(tool.begin_anchor_drag(tool.pick_anchor(_hit(Vector3(8, 0, 24)), 3.0)), "moved anchor pickable")
	check_false(tool.drag_anchor(Vector3(8, 0, 300.0)), "out-of-bounds anchor move refused")
	tool.cancel_anchor_drag()
	check_eq(tool._session.graph.get_segment(seg.id).curve_knots[1], Vector3(8, 0, 24), "refused move kept accepted knot")
	var cmd := tool.road_plan_command()
	tool.deactivate()
	check_true(cmd != null, "grip move command")
	if cmd != null:
		check_true(CommandStack.commit(cmd), "apply grip move")
		check_eq(live.get_segment(seg.id).curve_knots[1], Vector3(8, 0, 24), "live knot moved")
		check_true(CommandStack.undo(), "district undo restores one grip move")
		check_eq(live.capture_state(), accepted_state, "district undo restores the accepted state exactly")
		check_eq(live.get_segment(seg.id).curve_knots, original_knots, "district undo restores original curve")
	tool.free()
	live.free()
	_restore(ids, funds, old)


func test_legacy_curve_anchor_edit_preserves_untouched_spans() -> void:
	_setup()
	var ids := Ids.snapshot()
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var alley := _library.get_profile(&"alley")
	var plan := live.plan_placement(&"", Vector3(-40, 0, 0), Vector3(40, 0, 0), alley, true, 12.0)
	check_true(bool(plan["ok"]), "legacy curve plans")
	check_true(CommandStack.commit(RoadCommand.new(live, plan)), "legacy curve built")
	var seg: RoadSegment = live.get_segments()[0]
	check_true(seg.is_curve, "legacy curve flagged")
	check_false(seg.is_authored_curve(), "legacy curve has no authored version")
	check_eq(seg.curve_version, 0, "legacy default version")
	var row_keys: Array = (live.capture_state()["segments"][0] as Dictionary).keys()
	check_eq(row_keys, ["id", "a", "b", "curve", "points", "profile", "markings", "speed"], "legacy save keeps the old keys")
	var anchors := RoadCurve.anchors(seg)
	check_true(anchors.size() >= 3, "legacy curve exposes editable anchors")
	var editable: Array[Dictionary] = anchors.filter(func(r: Dictionary) -> bool: return bool(r.get("editable", false)))
	check_false(editable.is_empty(), "legacy has an editable interior anchor")
	var chosen: Dictionary = editable[0]
	var ordinal := int(chosen["index"])
	var prev_index := 0
	for i in range(ordinal - 1, -1, -1):
		if bool(anchors[i].get("editable", false)) or int(anchors[i]["point_index"]) == 0:
			prev_index = int(anchors[i]["point_index"])
			break
	var next_index := seg.control_points.size() - 1
	for i in range(ordinal + 1, anchors.size()):
		if bool(anchors[i].get("editable", false)) or int(anchors[i]["point_index"]) == seg.control_points.size() - 1:
			next_index = int(anchors[i]["point_index"])
			break
	var original_points := seg.control_points.duplicate()
	var new_position: Vector3 = chosen["position"] + Vector3(0, 0, 6)
	var moved := RoadCurve.move_anchor(seg, ordinal, new_position)
	check_true(bool(moved.get("ok", false)), "legacy anchor moves: %s" % str(moved.get("reason", "")))
	if bool(moved.get("ok", false)):
		check_false(bool(moved.get("authored", false)), "legacy edit stays legacy")
		var points: PackedVector3Array = moved["points"]
		var untouched := true
		for i in range(0, prev_index + 1):
			if points[i] != original_points[i]:
				untouched = false
		for i in range(next_index, original_points.size()):
			var offset := points.size() - original_points.size() + i
			if offset < 0 or offset >= points.size() or points[offset] != original_points[i]:
				untouched = false
		check_true(untouched, "control points outside the edited span are untouched")
		check_true(points.size() > 2, "edited span resampled")
	# Stage the same grip move through the tool: one step, exact undo.
	var tool := _make_tool(live)
	tool.begin_road_plan()
	var picked := tool.pick_anchor({"hit": true, "position": chosen["position"]}, 3.0)
	check_false(picked.is_empty(), "legacy anchor pickable through the tool")
	check_true(tool.begin_anchor_drag(picked), "legacy anchor drag begins")
	check_true(tool.drag_anchor(new_position), "legacy anchor drags")
	check_false(bool(tool._session.snapshot().get("dirty", false)), "drag is not staged yet")
	check_true(tool.finish_anchor_drag(), "legacy anchor stages")
	check_eq(tool.road_plan_snapshot().get("items", []).size(), 1, "legacy move is one draft step")
	var cmd := tool.road_plan_command()
	tool.deactivate()
	check_true(cmd != null, "legacy move command")
	if cmd != null:
		check_true(CommandStack.commit(cmd), "legacy move applies")
		var changed_points := live.get_segment(seg.id).control_points
		check_true(changed_points.size() > 2, "changed road remains")
		check_true(CommandStack.undo(), "legacy move undo")
		check_eq(live.get_segment(seg.id).control_points, original_points, "undo restores exact legacy points")
	tool.free()
	live.free()
	_restore(ids, funds, old)


func test_split_preserves_authored_curve_and_uv() -> void:
	_setup()
	var ids := Ids.snapshot()
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var start := live.add_node(Vector3(-48, 0, 0))
	var finish := live.add_node(Vector3(48, 0, 0))
	var seg := live.add_segment(start.id, finish.id, _profile())
	seg.set_authored(PackedVector3Array([Vector3(-48, 0, 0), Vector3(0, 0, 20), Vector3(48, 0, 0)]))
	seg.is_curve = true
	var original_length := seg.get_length()
	var midpoint := seg.sample_point(original_length * 0.5)
	var split := live.split_segment(seg.id, Vector2(midpoint.x, midpoint.z))
	check_true(bool(split.get("ok", false)), "authored curve splits: %s" % str(split.get("reason", "")))
	if bool(split.get("ok", false)):
		var first: RoadSegment = live.get_segment(split["segment_a"])
		var second: RoadSegment = live.get_segment(split["segment_b"])
		check_true(first.is_authored_curve() and second.is_authored_curve(), "both split pieces stay authored")
		check_almost(first.get_length() + second.get_length(), original_length, 0.05, "split conserves length")
		check_almost(first.uv_origin_m, 0.0, 0.001, "first piece starts the UV run")
		check_almost(second.uv_origin_m, first.get_length(), 0.05, "second piece continues the UV origin")
		check_true(first.curve_knots.size() >= 2 and second.curve_knots.size() >= 2, "each piece has knots")
		var split_anchor := RoadCurve.anchors(second)
		check_true(split_anchor.size() >= 2, "split piece remains inspectable")
		var resampled := RoadCurve.sample(second.curve_knots, second.curve_corners, second.curve_tangents)
		check_true(resampled.size() >= 2, "split piece knots still evaluate")
		check_almost(RoadCurve.length_of(resampled), second.get_length(), 0.3, "split spline matches the kept piece")
		# Cost: the pieces price as their own lengths (existing profile cost function).
		var cost := second.profile.get_cost_cents(second.get_length())
		check_true(cost > 0, "split piece keeps a cost")
	live.free()
	_restore(ids, funds, old)


func test_bridge_crossing_leaves_authored_curve_intact() -> void:
	_setup()
	var ids := Ids.snapshot()
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var start := live.add_node(Vector3(-48, 0, 0))
	var finish := live.add_node(Vector3(48, 0, 0))
	var curve := live.add_segment(start.id, finish.id, _profile())
	curve.set_authored(PackedVector3Array([Vector3(-48, 0, 0), Vector3(0, 0, 10), Vector3(48, 0, 0)]))
	curve.is_curve = true
	var before_state := live.capture_state()
	var tool := _make_tool(live)
	tool.begin_road_plan()
	tool.set_option(&"mode", RoadTool.BRIDGE)
	tool.set_option(&"bridge_style", BridgeStructure.Style.STONE)
	tool.set_option(&"bridge_profile", 0)
	_move(tool, Vector3(0, 0, 60))
	# A bridge crossing the curved street at its middle with deck clearance makes no junction.
	check_true(_stroke_between(tool, Vector3(0, 0, -50), Vector3(0, 0, 60)), "bridge stroke commits to the plan")
	var snap := tool.road_plan_snapshot()
	check_eq(snap.get("items", []).size(), 1, "bridge is one draft step")
	check_eq(tool._graph.get_segment_count(), 2, "bridge adds one segment")
	check_eq(tool._graph.get_node_count(), 4, "no crossing dot under the arch")
	var curve_after: RoadSegment = tool._graph.get_segment(curve.id)
	check_true(curve_after != null and curve_after.is_authored_curve(), "curved host stays authored")
	check_eq(curve_after.curve_knots, curve.curve_knots, "curved host knots untouched")
	check_eq(curve_after.control_points, curve.control_points, "curved host geometry untouched")
	var bridge_segment: Array = tool._graph.get_segments().filter(func(s: RoadSegment) -> bool: return s.is_bridge)
	check_eq(bridge_segment.size(), 1, "one bridge segment staged")
	check_eq(live.capture_state(), before_state, "live graph untouched until apply")
	tool.deactivate()
	tool.free()
	live.free()
	_restore(ids, funds, old)


func _stroke_between(tool: RoadTool, a: Vector3, b: Vector3) -> bool:
	var armed := _click(tool, a)
	if not armed:
		return false
	_move(tool, b)
	if tool.mode == RoadTool.BRIDGE:
		_move(tool, b)
	var ok := _click(tool, b)
	if not ok:
		# A drag-release also commits; a click-click commits on the second press.
		ok = bool(tool._session.snapshot().get("items", []).size() > 0)
	return ok


func test_join_angle_boundary_with_authored_curve() -> void:
	_setup()
	var ids := Ids.snapshot()
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var node := live.add_node(Vector3.ZERO)
	var other := live.add_node(Vector3(-50, 0, 0))
	var existing := live.add_segment(node.id, other.id, _profile())
	var forty_five := live.plan_placement(node.id, Vector3.ZERO, Vector3(-50, 0, 28.0), _profile(), false, 0.0, &"",
		{"knots": PackedVector3Array([Vector3.ZERO, Vector3(-20, 0, 20), Vector3(-50, 0, 28.0)]), "is_curve": true})
	check_true(bool(forty_five.get("ok", false)), "45-degree authored join is accepted: %s" % str(forty_five.get("reason", "")))
	var thirty := live.plan_placement(node.id, Vector3.ZERO, Vector3(-46.19, 0, 26.67), _profile(), false, 0.0, &"",
		{"knots": PackedVector3Array([Vector3.ZERO, Vector3(-17.32, 0, 10), Vector3(-46.19, 0, 26.67)]), "is_curve": true})
	check_false(bool(thirty.get("ok", false)), "30-degree authored join is refused")
	check_true(String(thirty.get("reason", "")).contains("acute"), "acute join explains itself")
	# Straight after the curve keeps its geometry and the new join uses the endpoint tangent.
	check_true(live.apply_plan(forty_five), "45-degree authored curve applies")
	var end_node := live.find_node_within(Vector2(-50, 28.0), 3.0)
	check_true(end_node != null, "curve end node created")
	var chain := live.plan_placement(end_node.id if end_node != null else &"", Vector3(-50, 0, 28.0), Vector3(-90, 0, 20.0), _profile(), false, 0.0, &"",
		{"knots": PackedVector3Array([Vector3(-50, 0, 28.0), Vector3(-70, 0, 32.0), Vector3(-90, 0, 20.0)]), "is_curve": true})
	check_true(bool(chain.get("ok", false)), "next span plans off the curve end")
	# Verify tangent preservation on a dedicated two-span chain.
	var second := live.plan_placement(&"", Vector3(0, 0, 80), Vector3(50, 0, 80), _profile(), false, 0.0, &"",
		{"knots": PackedVector3Array([Vector3(0, 0, 80), Vector3(20, 0, 92), Vector3(50, 0, 80)]), "is_curve": true,
		 "tangents": PackedVector3Array([Vector3(1, 0, 0), Vector3.ZERO, Vector3.ZERO])})
	check_true(bool(second.get("ok", false)), "tangent-preserved span plans: %s" % str(second.get("reason", "")))
	if bool(second.get("ok", false)):
		var tangents: PackedVector3Array = second.get("curve_tangents", PackedVector3Array())
		check_true(tangents.size() >= 2 and tangents[0].dot(Vector3(1, 0, 0)) > 0.99, "start tangent override kept")
	check_true(existing != null, "existing road kept")
	live.free()
	_restore(ids, funds, old)


func test_chain_tangent_continuity_through_tool() -> void:
	_setup()
	var ids := Ids.snapshot()
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var tool := _make_tool(live)
	tool.begin_road_plan()
	tool.set_option(&"mode", RoadTool.THROUGH)
	# First curve heading toward +X at its end, ending at node (40,0,0) roughly along +X.
	check_true(_click(tool, Vector3(0, 0, 0)), "first curve arms")
	_move(tool, Vector3(20, 0, 4))
	check_true(_click(tool, Vector3(20, 0, 4)), "first through point")
	_move(tool, Vector3(40, 0, 0))
	check_true(_click(tool, Vector3(40, 0, 0)), "first curve staged")
	var first_seg: RoadSegment = tool._session.graph.get_segments()[0]
	var arrive_tangent := first_seg.sample_tangent(first_seg.get_length())
	# Second curve starts at the same endpoint node, heading roughly +X too.
	check_true(_click(tool, Vector3(40, 0, 0)), "second curve snaps to the node")
	_move(tool, Vector3(60, 0, -4))
	check_true(_click(tool, Vector3(60, 0, -4)), "second through point")
	_move(tool, Vector3(80, 0, 0))
	var plan_curve: PackedVector3Array = tool._plan.get("draft", PackedVector3Array())
	check_true(plan_curve.size() >= 2, "second preview sampled")
	var start_dir := Vector2(plan_curve[1].x - plan_curve[0].x, plan_curve[1].z - plan_curve[0].z).normalized()
	var arrival_flat := Vector2(arrive_tangent.x, arrive_tangent.z).normalized()
	check_true(start_dir.dot(arrival_flat) > 0.9, "next span preserves the arrival tangent")
	check_true(_click(tool, Vector3(80, 0, 0)), "second curve staged")
	check_eq(tool.road_plan_snapshot().get("items", []).size(), 2, "two chained curve steps")
	check_eq(tool._session.graph.get_segment_count(), 2, "two segments share the node")
	tool.deactivate()
	tool.free()
	live.free()
	_restore(ids, funds, old)
