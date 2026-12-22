extends "res://tests/TestCase.gd"
## HUD v2 HV1.2: the Area step's three outline tools (PROPOSAL §2 "Outline tools", §8.4).
## Rectangle and circle drags run through real pointer events on a fake ground, against
## the real session, so the history count and undo are the session's own.

const COMMUNITY_ROOT := "res://systems/community/CommunityRoot.tscn"


class FakePipeline extends RefCounted:
	func submit(_snapshot: Dictionary) -> int:
		return 1

	func evaluate_now(_snapshot: Dictionary) -> Dictionary:
		return {}

	func get_latest() -> Dictionary:
		return {}


## A module-level ctx with a neighbour vertex to snap to.
class SnapCtx extends RefCounted:
	var plan: Dictionary = {"edges": [], "entries": [], "zones": [], "overrides": []}
	var world: Dictionary = {}
	var applied: Array[Dictionary] = []
	var previewed: Array = []

	func get_plan_snapshot() -> Dictionary:
		return plan

	func apply_edit(record: Dictionary, _label: String) -> bool:
		plan["edges"] = (record.get("edges", []) as Array).duplicate(true)
		applied.append(record.duplicate(true))
		return true

	func preview_edit(record: Dictionary) -> void:
		previewed.append((record.get("edges", []) as Array).duplicate(true))

	func cancel_gesture() -> bool:
		return true

	func build_preview_snapshot() -> Dictionary:
		return {"world": world}

	func get_last_refusal() -> String:
		return ""


func _session() -> CommunityPlannerSession:
	var session := CommunityPlannerSession.new()
	session.setup(null)
	session.set_pipeline(FakePipeline.new())
	session.set_active(true)
	return session


func _ground(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0.0, z), "normal": Vector3.UP}


func _button(target: Object, x: float, z: float, pressed: bool, ctrl: bool = false, index: int = MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	event.ctrl_pressed = ctrl
	event.position = Vector2(x, z)
	target.handle_pointer(event, _ground(x, z))


func _move(target: Object, x: float, z: float, ctrl: bool = false) -> void:
	var event := InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.ctrl_pressed = ctrl
	event.position = Vector2(x, z)
	target.handle_pointer(event, _ground(x, z))


func _drag(target: Object, from: Vector2, to: Vector2, ctrl: bool = false) -> void:
	_button(target, from.x, from.y, true, ctrl)
	_move(target, lerpf(from.x, to.x, 0.5), lerpf(from.y, to.y, 0.5), ctrl)
	_move(target, to.x, to.y, ctrl)
	_button(target, to.x, to.y, false, ctrl)


func _boundary(session: CommunityPlannerSession) -> PackedVector2Array:
	return ArcEdgeMath.boundary_polygon(PolygonDrawController.rows(_edge_rows(session)))


func _edge_rows(session: CommunityPlannerSession) -> Array:
	var rows: Variant = session.get_plan_snapshot().get("edges", [])
	return rows if rows is Array else []


# --- review: planner:open, the mid-gesture cancel and the live preview ----------------


## A closed plan with one road entry, ready for `registry.add`/`add_draft`.
func _closed_plan(id: StringName) -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = id
	plan.name = "Open Me"
	var corners := [Vector2(-30, -20), Vector2(30, -20), Vector2(30, 20), Vector2(-30, 20)]
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		plan.edges.append(edge)
	var entry := EntryNode.new()
	entry.id = &"entry_road"
	entry.edge_index = 0
	entry.t_along_edge = 0.5
	entry.mode = EntryNode.Mode.ROAD
	plan.entries.append(entry)
	plan.sanitise()
	return plan


## `planner:open:<id>` opens a committed community as a revision and a draft as a draft.
func test_planner_open_opens_a_community_and_a_draft() -> void:
	if not ResourceLoader.exists(COMMUNITY_ROOT):
		check_true(false, "CommunityRoot.tscn exists")
		return
	var root := (load(COMMUNITY_ROOT) as PackedScene).instantiate() as CommunityRoot
	get_tree_root().add_child(root)
	if root.session.get_pipeline() == null:
		root.session.set_pipeline(FakePipeline.new())
	var committed := _closed_plan(&"hv12_open_committed")
	check_true(root.registry.add(committed), "the committed plan is stored")
	EventBus.action_requested.emit(&"planner:open:hv12_open_committed", null)
	check_true(root.session.is_active(), "planner:open opens the planner")
	check_eq(root.session.plan.id, &"hv12_open_committed", "on the named community")
	check_true(root.session.is_revision(), "as a revision")
	root.session.teardown()

	var draft := _closed_plan(&"hv12_open_draft")
	draft.is_draft = true
	check_true(root.registry.add_draft(draft), "the draft is stored")
	EventBus.action_requested.emit(&"planner:open:hv12_open_draft", null)
	check_true(root.session.is_active(), "planner:open opens a draft too")
	check_eq(root.session.plan.id, &"hv12_open_draft", "on the draft")
	check_false(root.session.is_revision(), "a draft is not a revision")
	root.session.set_active(false)

	GameState.set_mode(GameState.Mode.COMMUNITY)
	EventBus.action_requested.emit(&"planner:open:missing", null)
	check_false(root.session.is_active(), "an unknown id opens nothing")
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "and switches no mode")
	root.free()


## A shape change mid-drag cancels the gesture and records nothing.
func test_a_shape_change_mid_drag_cancels_the_gesture() -> void:
	var session := _session()
	session.set_option(&"area_shape", "rectangle")
	_button(session, 10, 10, true)
	_move(session, 40, 30)
	check_true(session.is_gesture_open(), "the rectangle drag is open")
	session.set_option(&"area_shape", "circle")
	check_false(session.is_gesture_open(), "the shape change aborts the drag")
	_move(session, 60, 50)
	_button(session, 60, 50, false)
	check_eq(_edge_rows(session).size(), 0, "nothing is committed")
	check_eq(session.undo_depth(), 0, "and nothing is recorded")
	check_eq(String(session.get_option_specs()[0].value), "circle", "the new shape is armed")
	session.teardown()


## Both shape drags show a live band: every motion previews its four edges.
func test_shape_drags_preview_while_they_move() -> void:
	var rectangle := AreaEditModule.new()
	var rect_ctx := SnapCtx.new()
	rectangle.activate(rect_ctx)
	rectangle.set_option(&"area_shape", "rectangle")
	_button(rectangle, 10, 10, true)
	_move(rectangle, 40, 30)
	check_eq(rect_ctx.previewed.size(), 1, "one live preview per motion")
	if not rect_ctx.previewed.is_empty():
		check_eq((rect_ctx.previewed[0] as Array).size(), 4, "the rectangle previews its four edges")
	_button(rectangle, 40, 30, false)
	check_eq(rect_ctx.applied.size(), 1, "the release commits once")
	rectangle.deactivate()

	var round := AreaEditModule.new()
	var round_ctx := SnapCtx.new()
	round.activate(round_ctx)
	round.set_option(&"area_shape", "circle")
	_button(round, 0, 0, true)
	_move(round, 20, 0)
	check_eq(round_ctx.previewed.size(), 1, "the circle previews on motion")
	if not round_ctx.previewed.is_empty():
		check_eq((round_ctx.previewed[0] as Array).size(), 4, "four quarter arcs")
	_button(round, 20, 0, false)
	check_eq(round_ctx.applied.size(), 1, "the circle commits once")
	round.deactivate()


func test_the_area_step_publishes_area_shape() -> void:
	var session := _session()
	var specs := session.get_option_specs()
	check_eq(specs.size(), 1, "one step option")
	if specs.size() == 1:
		check_eq(specs[0].id, &"area_shape", "named area_shape")
		check_eq(String(specs[0].value), "polygon", "polygon by default")
		check_eq(Array(specs[0].options), ["polygon", "rectangle", "circle"], "three shapes")
	session.set_option(&"area_shape", "circle")
	check_eq(String(session.get_option_specs()[0].value), "circle", "the option changes")
	session.teardown()


func test_rectangle_drag_is_one_ccw_record_and_undo_empties_the_area() -> void:
	var session := _session()
	session.set_option(&"area_shape", "rectangle")
	_drag(session, Vector2(10, 10), Vector2(50, 40))
	var edges := _edge_rows(session)
	check_eq(edges.size(), 4, "four edges")
	var ring := PackedVector2Array()
	for row in edges:
		ring.append((row as Dictionary)["start"])
		check_almost(float((row as Dictionary)["bulge_h"]), 0.0, 0.0001, "straight edges")
	check_true(Geom2D.signed_area(ring) > 0.0, "CCW per Geom2D.signed_area")
	check_almost(absf(Geom2D.signed_area(ring)), 40.0 * 30.0, 0.5, "corner to corner")
	check_true(session.is_boundary_closed(), "the boundary is closed")
	check_eq(session.undo_depth(), 1, "one history entry")
	check_true(session.undo(), "undo")
	check_eq(_edge_rows(session).size(), 0, "undo restores the empty area")
	session.teardown()


func test_ctrl_makes_a_square() -> void:
	var session := _session()
	session.set_option(&"area_shape", "rectangle")
	_drag(session, Vector2(0, 0), Vector2(40, 25), true)
	var ring := _boundary(session)
	var box := Rect2(ring[0], Vector2.ZERO)
	for point in ring:
		box = box.expand(point)
	check_almost(box.size.x, box.size.y, 0.01, "Ctrl keeps the sides equal")
	check_almost(box.size.x, 40.0, 0.01, "the longer drag side wins")
	session.teardown()


func test_circle_is_four_quarter_arcs_within_one_percent() -> void:
	var session := _session()
	session.set_option(&"area_shape", "circle")
	var centre := Vector2(20, 20)
	_drag(session, centre, Vector2(50, 20))
	var edges := _edge_rows(session)
	check_eq(edges.size(), 4, "four vertices")
	var radius := 30.0
	var height := radius * (1.0 - cos(PI * 0.25))
	for row in edges:
		var edge: Dictionary = row
		check_almost(float(edge["curve_t"]), 0.5, 0.0001, "curve_t 0.5")
		check_almost(absf(float(edge["bulge_h"])), height, 0.001, "bulge_h r(1 - cos 45°)")
		check_almost((edge["start"] as Vector2).distance_to(centre), radius, 0.001, "vertices on the circle")
		var apex := ArcEdgeMath.apex(
			edge["start"], edge["end"], 0.5, float(edge["bulge_h"]),
			ArcEdgeMath.right_of_travel(edge["start"], edge["end"])
		)
		check_almost(apex.distance_to(centre), radius, radius * 0.01, "each bulge is outward, onto the circle")
	var worst := 0.0
	for point in _boundary(session):
		worst = maxf(worst, absf(point.distance_to(centre) - radius) / radius)
	check_lt(worst, 0.01, "the sampled boundary stays within 1 % of the radius (%.4f)" % worst)
	check_eq(session.undo_depth(), 1, "one history entry")
	session.teardown()


func test_short_drags_and_cancels_leave_nothing() -> void:
	var session := _session()
	session.set_option(&"area_shape", "rectangle")
	_drag(session, Vector2(10, 10), Vector2(11, 12))
	check_eq(_edge_rows(session).size(), 0, "a drag under the minimum is ignored")
	check_eq(session.undo_depth(), 0, "and records nothing")
	_button(session, 10, 10, true)
	_move(session, 40, 40)
	_button(session, 40, 40, true, false, MOUSE_BUTTON_RIGHT)
	_button(session, 40, 40, false)
	check_eq(_edge_rows(session).size(), 0, "a right-click mid-drag leaves nothing")
	_button(session, 10, 10, true)
	_move(session, 40, 40)
	session.cancel()
	_button(session, 40, 40, false)
	check_eq(_edge_rows(session).size(), 0, "Esc (the cancel cascade) mid-drag leaves nothing")
	check_eq(session.undo_depth(), 0, "no history from any of them")
	session.teardown()


## The pointer snaps to the map edge, so a shape aimed past it still places.
func test_a_shape_dragged_past_the_district_stops_at_its_edge() -> void:
	var session := _session()
	session.set_option(&"area_shape", "circle")
	var edge := GridManager.get_bounds().end.x
	_drag(session, Vector2(edge - 5.0, 0.0), Vector2(edge + 20.0, 0.0))
	var rows := _edge_rows(session)
	check_false(rows.is_empty(), "the circle still places")
	for row in rows:
		var start: Vector2 = (row as Dictionary)["start"]
		check_true(GridManager.is_in_bounds(start), "no point leaves the map")
	session.teardown()


func test_a_rectangle_snaps_to_a_neighbouring_community_vertex() -> void:
	var module := AreaEditModule.new()
	var ctx := SnapCtx.new()
	ctx.world = {"community_vertices": PackedVector2Array([Vector2(30.4, 30.3)])}
	module.activate(ctx)
	module.set_option(&"area_shape", "rectangle")
	_drag(module, Vector2(10, 10), Vector2(30, 30))
	check_eq(ctx.applied.size(), 1, "one record")
	var found := false
	for row in ctx.plan["edges"]:
		if ((row as Dictionary)["start"] as Vector2).distance_to(Vector2(30.4, 30.3)) < 0.01:
			found = true
	check_true(found, "the far corner snapped to the neighbour's vertex")
	module.deactivate()


func test_vertex_drag_and_bend_work_on_a_rectangle_and_a_circle() -> void:
	var session := _session()
	session.set_option(&"area_shape", "rectangle")
	_drag(session, Vector2(0, 0), Vector2(40, 30))
	_drag(session, Vector2(0, 0), Vector2(-6, -4))
	var moved := false
	for row in _edge_rows(session):
		if ((row as Dictionary)["start"] as Vector2).distance_to(Vector2(-6, -4)) < 0.01:
			moved = true
	check_true(moved, "a rectangle vertex drags")
	var depth := session.undo_depth()
	# The bottom edge (0,0)->(40,0) moved its start; bend the top edge from its midpoint.
	_drag(session, Vector2(20, 30), Vector2(20, 36))
	var bent := false
	for row in _edge_rows(session):
		if absf(float((row as Dictionary)["bulge_h"])) > 0.5:
			bent = true
	check_true(bent, "a rectangle edge bends from its centre")
	check_eq(session.undo_depth(), depth + 1, "each gesture is one entry")
	session.teardown()

	var round := _session()
	round.set_option(&"area_shape", "circle")
	_drag(round, Vector2(0, 0), Vector2(30, 0))
	_drag(round, Vector2(30, 0), Vector2(36, 0))
	var vertex_moved := false
	for row in _edge_rows(round):
		if ((row as Dictionary)["start"] as Vector2).distance_to(Vector2(36, 0)) < 0.01:
			vertex_moved = true
	check_true(vertex_moved, "a circle vertex drags")
	var before := _edge_rows(round).duplicate(true)
	var edge: Dictionary = before[1]
	var apex := ArcEdgeMath.apex(
		edge["start"], edge["end"], float(edge["curve_t"]), float(edge["bulge_h"]),
		ArcEdgeMath.right_of_travel(edge["start"], edge["end"])
	)
	var out := apex + (apex - Vector2.ZERO).normalized() * 3.0
	_drag(round, apex, out)
	var after := _edge_rows(round)
	check_ne(float((after[1] as Dictionary)["bulge_h"]), float(edge["bulge_h"]), "a circle edge bends further")
	round.teardown()


func test_planner_actions_open_the_right_draft() -> void:
	if not ResourceLoader.exists(COMMUNITY_ROOT):
		check_true(false, "CommunityRoot.tscn exists")
		return
	var root := (load(COMMUNITY_ROOT) as PackedScene).instantiate() as CommunityRoot
	get_tree_root().add_child(root)
	if root.session.get_pipeline() == null:
		root.session.set_pipeline(FakePipeline.new())
	GameState.set_mode(GameState.Mode.BUILD)
	EventBus.action_requested.emit(&"planner:new:circle", null)
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "planner:new switches to Community")
	check_true(root.session.is_active(), "and opens the planner")
	check_eq(root.session.get_step(), &"area", "on the Area step")
	check_eq(String(root.session.get_option_specs()[0].value), "circle", "with the circle armed")

	_drag(root.session, Vector2(0, 0), Vector2(20, 0))
	check_true(root.session.is_boundary_closed(), "the armed circle draws")
	EventBus.action_requested.emit(&"planner:new:rectangle", null)
	check_eq(_edge_rows(root.session).size(), 0, "a second planner:new starts an empty draft")
	check_eq(String(root.session.get_option_specs()[0].value), "rectangle", "with its own shape")

	var catalog := root.session.get_preset_catalog()
	if not catalog.is_empty():
		var preset_id := StringName(catalog[0]["id"])
		EventBus.action_requested.emit(StringName("planner:preset:" + String(preset_id)), null)
		check_eq(_edge_rows(root.session).size(), 0, "a preset opens a fresh draft too")
		root.session.set_option(&"area_shape", "rectangle")
		_drag(root.session, Vector2(-60, -60), Vector2(60, 60))
		check_true(root.session.is_boundary_closed(), "the boundary closes")
		check_true(root.session.undo_depth() >= 2, "and the preset applied on close (%d entries)" % root.session.undo_depth())

	# An unknown id changes nothing: the draft, its edges and the mode stay put.
	var edges_before := _edge_rows(root.session).size()
	var plan_before := root.session.plan.id
	var mode_before := GameState.mode
	EventBus.action_requested.emit(&"planner:new:hexagon", null)
	EventBus.action_requested.emit(&"planner:open:missing", null)
	check_eq(_edge_rows(root.session).size(), edges_before, "an unknown shape leaves the draft alone")
	check_eq(root.session.plan.id, plan_before, "an unknown open id leaves the plan alone")
	check_eq(GameState.mode, mode_before, "and no mode changed")
	root.session.request_close()
	ToolService.deactivate()
	root.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)
