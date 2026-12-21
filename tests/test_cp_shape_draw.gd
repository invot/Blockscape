extends "res://tests/TestCase.gd"
## Drawing a community outline and changing it afterwards, driven through the real session:
## the third corner makes a shape, more corners extend it, nothing the player drew is lost by
## Esc or a refusal, and every handle the world draws can be grabbed where it is drawn.

const TRIANGLE := [Vector2(0, 0), Vector2(80, 0), Vector2(80, 60)]


class FakePipeline extends RefCounted:
	func submit(_snapshot: Dictionary) -> int:
		return 0

	func evaluate_now(_snapshot: Dictionary) -> Dictionary:
		return {}

	func get_latest() -> Dictionary:
		return {}


func _session() -> CommunityPlannerSession:
	var session := CommunityPlannerSession.new()
	session.setup(null)
	session.set_pipeline(FakePipeline.new())
	session.set_active(true)
	return session


func _button(session: CommunityPlannerSession, at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	session.handle_pointer(event, {"hit": true, "position": Vector3(at.x, 0, at.y)})


func _click(session: CommunityPlannerSession, at: Vector2) -> void:
	_button(session, at, true)
	_button(session, at, false)


func _move(session: CommunityPlannerSession, at: Vector2) -> void:
	session.handle_pointer(InputEventMouseMotion.new(), {"hit": true, "position": Vector3(at.x, 0, at.y)})


func _drag(session: CommunityPlannerSession, from: Vector2, to: Vector2) -> void:
	_move(session, from)
	_button(session, from, true)
	_move(session, from.lerp(to, 0.5))
	_move(session, to)
	_button(session, to, false)


func _place(session: CommunityPlannerSession, points: Array) -> void:
	for at: Vector2 in points:
		_click(session, at)


## A closed 80 x 60 rectangle, past the double-click guard.
func _drawn_session() -> CommunityPlannerSession:
	var session := _session()
	var rows := PolygonDrawController.rows(PolygonDrawController.edges_from_points(
		PackedVector2Array([Vector2(0, 0), Vector2(80, 0), Vector2(80, 60), Vector2(0, 60)])
	))
	session.apply_edit({"kind": &"set_edges", "edges": rows}, "Draw area")
	return session


func _starts(session: CommunityPlannerSession) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for edge in session.get_plan().edges:
		out.append(edge.start)
	return out


func _handle(session: CommunityPlannerSession, kind: StringName) -> Vector2:
	for row in session.get_shape_view().get("handles", []):
		if row["kind"] == kind:
			return row["point"]
	return Vector2.INF


func test_three_corners_make_a_shape_that_keeps_growing() -> void:
	var session := _session()
	_place(session, TRIANGLE)
	var view := session.get_shape_view()
	check_eq((view["draft"] as PackedVector2Array).size(), 3, "the world draws every placed corner")
	check_true(view["valid"], "three corners are a usable shape")
	check_false(session.is_boundary_closed(), "drawing goes on")
	check_true(str(session.get_planner_snapshot()["hint"]).contains("first corner"), "the hint says how to finish")
	_click(session, Vector2(0, 60))
	check_eq((session.get_shape_view()["draft"] as PackedVector2Array).size(), 4, "a fourth click adds a corner")
	_move(session, Vector2(0.5, 0.5))
	check_true(session.get_shape_view()["closing"], "the first corner lights up as the finish")
	_click(session, Vector2(0, 0))
	check_eq(session.get_plan().edges.size(), 4, "clicking the first corner finishes the shape")
	check_eq(session.undo_depth(), 1, "the drawing is one undo")
	session.teardown()


func test_moving_on_or_enter_finishes_a_drawn_shape() -> void:
	var session := _session()
	_place(session, TRIANGLE)
	check_true(session.request_planner_action(&"select_step", {"step": &"access"}), "Access opens")
	check_eq(session.get_plan().edges.size(), 3, "and the drawn shape is kept")
	session.teardown()
	session = _session()
	_place(session, TRIANGLE)
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	check_true(session.handle_key(enter), "Enter is taken while drawing")
	check_true(session.is_boundary_closed(), "Enter finishes the shape")
	session.teardown()


func test_esc_and_undo_take_back_one_corner() -> void:
	var session := _session()
	_place(session, TRIANGLE)
	check_eq(session.cancel(), &"gesture", "Esc stays inside the drawing")
	check_eq(session.get_shape_view()["draft"].size(), 2, "Esc removes one corner")
	check_true(session.can_undo(), "undo is offered while drawing")
	check_true(session.undo(), "undo removes a corner too")
	check_eq(session.get_shape_view()["draft"].size(), 1, "one corner is left")
	check_true(session.is_active(), "the planner stays open")
	session.teardown()


func test_a_placed_corner_can_be_dragged_while_drawing() -> void:
	var session := _session()
	_place(session, TRIANGLE)
	_drag(session, Vector2(80, 0), Vector2(90, -10))
	var draft: PackedVector2Array = session.get_shape_view()["draft"]
	check_eq(draft.size(), 3, "dragging adds no corner")
	check_eq(draft[1], Vector2(90, -10), "the corner moved")
	session.teardown()


func test_a_refused_outline_is_kept_for_fixing() -> void:
	var session := _session()
	var far := GridManager.get_bounds().end.x + 40.0
	_place(session, [Vector2(0, 0), Vector2(far, 0), Vector2(far, 60)])
	_click(session, Vector2(0, 0))
	check_false(session.is_boundary_closed(), "an outline outside the district is refused")
	var view := session.get_shape_view()
	check_eq(view["draft"].size(), 3, "the corners are still there")
	check_true(str(view["hint"]).contains("bounds"), "the pointer hint says why")
	session.teardown()


func test_move_and_resize_handles() -> void:
	var session := _drawn_session()
	var centre := _handle(session, &"move")
	check_eq(centre, Vector2(40, 30), "the move handle sits in the middle")
	_drag(session, centre, centre + Vector2(10, -20))
	check_true(_starts(session).has(Vector2(10, -20)), "the shape moved as a whole")
	check_true(session.undo(), "a move is one undo")
	var grip := _handle(session, &"resize")
	_drag(session, grip, grip * 1.5)
	var starts := _starts(session)
	check_true(starts.has(Vector2(0, 0)), "the opposite corner stays put")
	var far := Vector2.ZERO
	for at in starts:
		far = far.max(at)
	check_almost(far.x, 120.0, 0.01, "the width grew by half")
	check_almost(far.y, 90.0, 0.01, "the depth grew by half")
	check_eq(session.undo_depth(), 2, "a resize is one undo")
	session.teardown()


func test_pulling_an_edge_adds_one_corner_in_one_undo() -> void:
	var session := _drawn_session()
	_drag(session, Vector2(20, 0), Vector2(20, -15))
	check_eq(session.get_plan().edges.size(), 5, "the edge gained a corner")
	check_true(_starts(session).has(Vector2(20, -15)), "it landed where the pointer let go")
	check_eq(session.undo_depth(), 2, "insert and drag are one undo")
	session.teardown()


func test_the_boundary_stays_editable_on_review() -> void:
	var session := _drawn_session()
	session.apply_edit({"kind": &"set_entries", "entries": [
		{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0},
	]}, "Entry")
	check_true(session.request_planner_action(&"select_step", {"step": &"review"}), "Review opens")
	check_true(_handle(session, &"corner").is_finite(), "the handles are shown")
	_drag(session, Vector2(80, 60), Vector2(90, 70))
	check_true(_starts(session).has(Vector2(90, 70)), "a corner drags on Review")
	check_eq(session.get_step(), &"review", "and the player stays there")
	session.teardown()


## Zoomed out, one pixel covers a metre: a press 10 m off is still on the corner.
func test_handles_are_picked_at_screen_size() -> void:
	var session := _drawn_session()
	session.view_scale = func(_at: Vector2) -> float: return 1.0
	_drag(session, Vector2(-7, -7), Vector2(-20, -20))
	check_true(_starts(session).has(Vector2(-20, -20)), "the corner was grabbed from 10 m away")
	session.view_scale = func(_at: Vector2) -> float: return 0.02
	_move(session, Vector2(79, 1))
	check_eq(session.get_hover()["key"], &"", "zoomed in, a metre is a clear miss")
	session.teardown()
