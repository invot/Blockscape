extends "res://tests/TestCase.gd"
## CP3.2 - drag, draw and reshape streets with the angle guard.
##
## Acceptance from the prompt (docs/community-planner/prompts/CP3.2.prompt.txt):
## a 10 m node drag changes only that node and its edges and adds one history entry; a 30 degree
## junction is projected to >= 45 degrees with every incident pair checked; drawing from an edge
## makes a T and splits it; a crossing makes a 4-way junction; deleting a spur removes its lots'
## frontage and the tiler re-fronts or merges them with coverage intact; reset restores the
## automatic geometry; an orphaned move_node after a pattern change is reported, not applied.
##
## The module is driven through its own pointer surface (`press_at`/`move_to`/`release_at`) and
## through the frozen `ctx.apply_edit`/`preview_edit` seam. Unit-level geometry uses a `FakeCtx`
## over a hand-built street graph; the end-to-end tests use CP2.1's session with CP2.2's
## `PlanEvaluator` injected synchronously (no worker thread in a headless test).

const SESSION_MODULE := "res://systems/community/editing/StreetEditModule.gd"


## Stand-in for CP2.1's session: the same duck-typed ctx surface, records applied through the
## real `StreetOverrides`, so a record shape is proved against the code that will consume it.
class FakeCtx extends RefCounted:
	var graph_data: Dictionary = {}
	var records: Array[Dictionary] = []
	var previews: Array[Dictionary] = []
	var refusal := &""
	var cancel_calls := 0
	var refuse := false

	func get_preview_result() -> Dictionary:
		return {"street_graph": StreetOverrides.apply(graph_data, records)}

	func get_plan_snapshot() -> Dictionary:
		return {"overrides": records.duplicate(true), "edges": [], "entries": [], "zones": []}

	func preview_edit(record: Dictionary) -> void:
		previews.append(record.duplicate(true))

	func apply_edit(record: Dictionary, _label: String) -> bool:
		if refuse:
			refusal = "refused for the test"
			return false
		var reason := PlanRecords.validate(record)
		if not reason.is_empty():
			refusal = StringName(reason)
			return false
		records.append(record.duplicate(true))
		return true

	func get_last_refusal() -> String:
		return String(refusal)

	func cancel_gesture() -> bool:
		cancel_calls += 1
		return true

	func applied() -> Dictionary:
		return StreetOverrides.apply(graph_data, records)


## CP2.2's synchronous path, so a test sees the whole pipeline without a worker thread.
class SyncPipeline extends RefCounted:
	signal result_ready(revision: int, result: Dictionary)

	var latest: Dictionary = {}
	var submits: Array[Dictionary] = []

	func submit(snapshot: Dictionary) -> int:
		submits.append(snapshot.duplicate(true))
		latest = PlanEvaluator.evaluate(snapshot, latest)
		return int(snapshot.get("revision", 0))

	func evaluate_now(snapshot: Dictionary) -> Dictionary:
		latest = PlanEvaluator.evaluate(snapshot, latest)
		return latest

	func get_latest() -> Dictionary:
		return latest


# --- fixtures --------------------------------------------------------------------------------


func _edge_row(key: String, a: String, b: String, edge_class: StringName = &"local") -> Dictionary:
	return {
		"key": StringName(key), "a": StringName(a), "b": StringName(b),
		"class": edge_class, "profile_id": &"street", "is_curve": false, "bulge": 0.0,
		"points": PackedVector2Array(), "half_width": 6.0, "source": &"generated",
		"existing_segment_id": &"",
	}


## A 3 x 3 lattice, 40 m spacing, one entry, straight edges with real 2-point centrelines.
func _hand_graph() -> Dictionary:
	var nodes: Array[Dictionary] = []
	var positions: Dictionary = {}
	for row in 3:
		for column in 3:
			var key := StringName("n%d" % (row * 3 + column))
			var pos := Vector2(column * 40, row * 40)
			positions[key] = pos
			nodes.append({
				"key": key,
				"pos": pos,
				"kind": &"junction" if not (row == 0 and column == 0) else &"entry",
				"entry_id": &"e0" if row == 0 and column == 0 else &"",
				"external_node_id": &"", "pinned": false,
			})
	var edges: Array[Dictionary] = []
	for row in 3:
		for column in 3:
			var index := row * 3 + column
			if column < 2:
				edges.append(_edge_row("e:n%d-n%d" % [index, index + 1], "n%d" % index, "n%d" % (index + 1)))
			if row < 2:
				edges.append(_edge_row("e:n%d-n%d" % [index, index + 3], "n%d" % index, "n%d" % (index + 3)))
	_hand_points(edges, positions)
	return {"version": 1, "nodes": nodes, "edges": edges, "issues": []}


## A chain with a single bridge, so deleting the bridge disconnects the far end.
func _bridge_graph() -> Dictionary:
	var nodes: Array[Dictionary] = []
	var positions: Dictionary = {}
	for i in 4:
		var key := StringName("n%d" % i)
		var pos := Vector2(30 * i, 0)
		positions[key] = pos
		nodes.append({
			"key": key, "pos": pos,
			"kind": &"entry" if i == 0 else &"junction", "entry_id": &"e0" if i == 0 else &"",
			"external_node_id": &"", "pinned": false,
		})
	var edges: Array[Dictionary] = [
		_edge_row("c1", "n0", "n1"), _edge_row("c2", "n1", "n2"), _edge_row("c3", "n2", "n3"),
	]
	_hand_points(edges, positions)
	return {"version": 1, "nodes": nodes, "edges": edges, "issues": []}


## Every hand-built edge needs a real two-point centreline: picking and the angle helpers read
## it, and an empty polyline is invisible to both.
func _hand_points(edges: Array[Dictionary], positions: Dictionary) -> void:
	for row in edges:
		var edge: Dictionary = row
		var a: Vector2 = positions.get(edge["a"], Vector2.ZERO)
		var b: Vector2 = positions.get(edge["b"], Vector2.ZERO)
		edge["points"] = PackedVector2Array([a, b])


func _module_with(graph: Dictionary) -> Array:
	var ctx := FakeCtx.new()
	ctx.graph_data = graph
	var module: PlanEditModule = load(SESSION_MODULE).new()
	module.activate(ctx)
	return [module, ctx]


func _street_graph(data: Dictionary) -> StreetGraph:
	var built := StreetGraph.new()
	for raw in data.get("nodes", []) as Array:
		var node: Dictionary = raw
		built.nodes[StringName(str(node["key"]))] = node.duplicate(true)
	for raw in data.get("edges", []) as Array:
		var edge: Dictionary = raw
		built.edges[StringName(str(edge["key"]))] = edge.duplicate(true)
	return built


func _degree(data: Dictionary, key: StringName) -> int:
	return _street_graph(data).degree(key)


const BULGE_TOLERANCE := 0.01


func _edge_by_key(data: Dictionary, key: StringName) -> Dictionary:
	for raw in data.get("edges", []) as Array:
		var edge: Dictionary = raw
		if StringName(str(edge.get("key", &""))) == key:
			return edge
	return {}


func _edge_mid(data: Dictionary, key: StringName) -> Vector2:
	var edge := _edge_by_key(data, key)
	var points: PackedVector2Array = edge.get("points", PackedVector2Array())
	if points.size() < 2:
		return Vector2.ZERO
	var probe := StreetGraph.point_at_arc(points, RoadDraftMath.polyline_length(points) * 0.5)
	var point: Variant = probe.get("point", points[0])
	return point if point is Vector2 else points[0]


func _long_edge(data: Dictionary) -> StringName:
	var built := _street_graph(data)
	for key in built.edges.keys():
		if built.edge_length(key) >= 40.0:
			return key
	return &""


func _node_at_key(data: Dictionary, key: StringName) -> Dictionary:
	for raw in data.get("nodes", []) as Array:
		var node: Dictionary = raw
		if StringName(str(node.get("key", &""))) == key:
			return node
	return {}


func _node_by_pos(data: Dictionary, pos: Vector2, tolerance: float = 0.5) -> Dictionary:
	for raw in data.get("nodes", []) as Array:
		var node: Dictionary = raw
		if (node["pos"] as Vector2).distance_to(pos) <= tolerance:
			return node
	return {}


func _incident_points(graph: Dictionary, node_key: StringName) -> Array:
	var built := _street_graph(graph)
	var out: Array = []
	for edge_key in built.incident(node_key):
		var points: PackedVector2Array = built.edges[edge_key]["points"]
		if points.size() >= 2:
			out.append(points)
	return out


func _all_pair_angles(pos: Vector2, neighbours: Array) -> Array[float]:
	var directions := AngleGuard.departures(pos, neighbours)
	var out: Array[float] = []
	for i in directions.size():
		for j in range(i + 1, directions.size()):
			out.append(rad_to_deg(acos(clampf(directions[i].dot(directions[j]), -1.0, 1.0))))
	return out


# --- AngleGuard ------------------------------------------------------------------------------


func test_angle_guard_projects_a_thirty_degree_junction() -> void:
	var origin := Vector2(0, 5)
	var neighbours: Array = [Vector2(10, 0), Vector2(10, 10)]
	var proposed := Vector2(30, 5)
	check_lt(AngleGuard.incident_angle(proposed, neighbours), 45.0, "the proposed spot is acute")
	var projected := AngleGuard.project(origin, neighbours, proposed)
	check_true(bool(projected["clamped"]), "an acute drag is clamped")
	var pos: Vector2 = projected["pos"]
	check_true(AngleGuard.incident_angle(pos, neighbours) >= 45.0 - 0.01, "the release position is >= 45 degrees")
	check_true(AngleGuard.is_valid(pos, neighbours), "and every incident pair is checked")
	check_true(pos.distance_to(proposed) > 0.1, "the guard actually moved the node")
	check_true(
		pos.distance_to(proposed) < origin.distance_to(proposed),
		"the guard returns the nearest valid position, not the original one"
	)
	var valid := AngleGuard.project(origin, neighbours, Vector2(0, 6))
	check_false(bool(valid["clamped"]), "a legal position is left alone")
	check_eq(valid["pos"], Vector2(0, 6), "and returned unchanged")


func test_angle_guard_checks_every_incident_pair() -> void:
	var neighbours: Array = [Vector2(30, 0), Vector2(0, 30), Vector2(-30, 0)]
	var proposed := Vector2(40, 26)
	var angles := _all_pair_angles(proposed, neighbours)
	var worst := 180.0
	for angle in angles:
		worst = minf(worst, angle)
	check_true(worst < 45.0, "one pair is acute at the proposed spot")
	var pos: Vector2 = AngleGuard.project(Vector2.ZERO, neighbours, proposed)["pos"]
	var after := _all_pair_angles(pos, neighbours)
	check_eq(after.size(), 3, "three departures give three pairs")
	for angle in after:
		check_true(angle >= 45.0 - 0.01, "every pair is at least 45 degrees (got %.2f)" % angle)


func test_curve_limits_follow_the_chord_and_the_class_radius() -> void:
	var short_chord := 40.0
	var short_cap := AngleGuard.max_bulge_for_radius(short_chord, 25.0)
	check_almost(short_cap, 10.0 / 0.75, 0.01, "a 40 m chord fits the 25 m local radius")
	check_true(AngleGuard.meets_class_radius(short_chord, short_cap, 25.0), "and meets it")
	check_almost(AngleGuard.radius_for_bulge(short_chord, short_cap), 25.0, 0.1, "radius_for_bulge inverts the fit")
	var long_chord := 80.0
	var long_cap := AngleGuard.max_bulge_for_radius(long_chord, 25.0)
	check_almost(long_cap, 0.6 * long_chord, 0.001, "a chord past twice the radius is capped at 0.6 x chord")
	check_true(
		AngleGuard.meets_class_radius(long_chord, long_cap, 25.0),
		"the cap keeps a radius a local street can live with"
	)
	check_false(
		AngleGuard.meets_class_radius(short_chord, 20.0, 25.0),
		"a tighter curve than the class radius is reported, not silently accepted"
	)


# --- drags, curves and history ----------------------------------------------------------------


func test_node_drag_projects_and_commits_one_record() -> void:
	var prepared := _module_with(_hand_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	var node_key := &"n4"
	var origin := Vector2(40, 40)
	var neighbours: Array = [Vector2(40, 50), Vector2(50, 40), Vector2(30, 40), Vector2(40, 30)]
	var target := Vector2(40, 50)  # 10 m: valid, straight through the vertical pair
	check_true(module.press_at(origin), "a press on a node starts a drag")
	check_true(module.move_to(target), "the motion is consumed")
	check_eq(ctx.previews.size(), 1, "one live preview per motion")
	check_eq(StringName(str(ctx.previews[0].get("kind", &""))), &"move_node", "the preview is a move_node")
	check_eq(ctx.records.size(), 0, "a live drag records nothing")
	check_true(module.release_at(target), "the release commits")
	check_eq(ctx.records.size(), 1, "exactly one record")
	var record: Dictionary = ctx.records[0]
	check_eq(StringName(str(record.get("key", &""))), node_key, "for the dragged node")
	var applied := ctx.applied()
	check_eq(_node_by_pos(applied, target).get("key", &""), node_key, "the node moved exactly 10 m")
	# Only that node and its edges moved.
	var before := _street_graph(ctx.graph_data)
	var after := _street_graph(applied)
	for key in before.nodes.keys():
		if key == node_key:
			continue
		check_eq(after.node_pos(key), before.node_pos(key), "node %s stayed put" % key)
	for key in before.edges.keys():
		var points_before: PackedVector2Array = before.edges[key]["points"]
		var points_after: PackedVector2Array = after.edges[key]["points"]
		var touches: bool = before.edges[key]["a"] == node_key or before.edges[key]["b"] == node_key
		if touches:
			check_ne(points_after, points_before, "incident edge %s follows the node" % key)
		else:
			check_eq(points_after, points_before, "edge %s is untouched" % key)
	check_true(
		_street_graph(applied).min_junction_angle() >= 45.0 - 0.01,
		"every junction stays inside the 45 degree envelope"
	)


func test_acute_drag_is_projected_on_release_and_amber_during_it() -> void:
	var prepared := _module_with(_hand_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	var node_key := &"n1"  # degree 2: neighbours n0 (west) and n2 (east)
	var target := Vector2(120, 1)  # far past n2: the west-east pair collapses
	check_true(module.press_at(Vector2(40, 0)), "the node is grabbed")
	module.move_to(target)
	check_true(bool(module.get_hover().get("amber", false)), "the guard is amber during the drag")
	check_eq((module.get_hover().get("guides", []) as Array).size(), 1, "with one angle guide")
	module.release_at(target)
	check_eq(ctx.records.size(), 1, "one record on release")
	var pos: Vector2 = ctx.records[0]["pos"]
	var neighbours: Array = [Vector2(0, 0), Vector2(80, 0)]
	var angles := _all_pair_angles(pos, neighbours)
	for angle in angles:
		check_true(angle >= 45.0 - 0.01, "the released pair is legal (%.2f)" % angle)
	check_false(bool(module.get_hover().get("amber", false)), "the amber clears after the drop")


func test_edge_mid_handle_curves_within_the_caps() -> void:
	var graph := _hand_graph()
	var prepared := _module_with(graph)
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	var mid := Vector2(20, 0)  # mid handle of e:n0-n1 (40 m chord)
	check_true(module.press_at(mid), "the mid handle is grabbable")
	module.move_to(Vector2(20, 60))
	module.release_at(Vector2(20, 60))
	check_eq(ctx.records.size(), 1, "one set_edge_curve record")
	check_eq(StringName(str(ctx.records[0].get("kind", &""))), &"set_edge_curve", "the record curves the edge")
	var bulge := float(ctx.records[0]["bulge"])
	check_almost(bulge, 13.333, 0.02, "the bulge fits the 25 m local radius, not just the chord cap")
	check_true(absf(bulge) <= 0.6 * 40.0, "and never exceeds 0.6 x chord")
	var edge: Dictionary = (_street_graph(ctx.applied()).edges[&"e:n0-n1"] as Dictionary)
	check_true(bool(edge["is_curve"]), "the applied edge is a curve")
	check_true(
		AngleGuard.meets_class_radius(40.0, float(edge["bulge"]), 25.0),
		"the applied curve keeps the class radius"
	)


# --- drawing ----------------------------------------------------------------------------------


func test_drawing_from_an_edge_makes_a_t_and_splits_it() -> void:
	var prepared := _module_with(_hand_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	var start := Vector2(0, 30)  # on e:n0-n3, away from its mid handle
	check_true(module.press_at(start), "a press on an edge body starts a draw")
	module.move_to(Vector2(20, 30))
	module.release_at(Vector2(20, 30))
	check_eq(ctx.records.size(), 1, "a drawn street is one add_edge record")
	var record: Dictionary = ctx.records[0]
	check_eq(StringName(str(record.get("kind", &""))), &"add_edge", "the record adds an edge")
	check_eq((record.get("split_edges", []) as Array).size(), 1, "and splits the start edge")
	var applied := ctx.applied()
	var split_node := _node_by_pos(applied, start)
	check_false(split_node.is_empty(), "the T node exists at the press point")
	if split_node.is_empty():
		return
	var split_key := StringName(str(split_node["key"]))
	check_eq(_degree(applied, split_key), 3, "the split node is a T junction")
	check_true(
		_street_graph(applied).edges.has(&"e:n0-n3"),
		"the parent keeps its key"
	)
	check_true(
		_street_graph(applied).edges.has(&"e:n0-n3:b"),
		"and its second half is the :b sibling"
	)
	check_true(_street_graph(applied).edges.has(StringName(str(record["key"]))), "the new street exists")
	check_true(
		_street_graph(applied).min_junction_angle() >= 45.0 - 0.01,
		"the T is inside the angle envelope"
	)
	var halves: Array = []
	for edge_key in _street_graph(applied).incident(split_key):
		halves.append(String(edge_key))
	check_true(halves.has("e:n0-n3") and halves.has("e:n0-n3:b"), "both halves keep their street ids")


func test_drawing_across_a_street_makes_a_four_way_junction() -> void:
	var prepared := _module_with(_hand_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	check_true(module.press_at(Vector2(30, 0)), "the draw starts on e:n0-n1")
	module.move_to(Vector2(30, 60))
	module.release_at(Vector2(30, 60))
	check_eq(ctx.records.size(), 1, "the crossing is still one record")
	var record: Dictionary = ctx.records[0]
	check_true(record.has("via"), "the record carries a via node")
	var applied := ctx.applied()
	var via := _node_by_pos(applied, Vector2(30, 40))
	check_false(via.is_empty(), "a node exists where the streets cross")
	if via.is_empty():
		return
	var via_key := StringName(str(via["key"]))
	check_eq(_degree(applied, via_key), 4, "the crossing is a 4-way junction")
	check_eq(StringName(str(via["kind"])), &"junction", "and it is typed as one")
	check_true(
		_street_graph(applied).edges.has(&"e:n3-n4:b"),
		"the crossed street is split, keeping its own key"
	)
	check_true(
		_street_graph(applied).min_junction_angle() >= 45.0 - 0.01,
		"the crossing holds the 45 degree rule"
	)


func test_a_dead_end_over_sixty_metres_gets_a_bulb() -> void:
	var prepared := _module_with(_hand_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	# Press beside n2 (80, 0) within the 12 m anchor radius: a node press moves the node, a
	# drag from just outside it draws a street that starts at the node.
	check_true(module.press_at(Vector2(88, 4)), "the draw starts at the top-right node")
	module.move_to(Vector2(120, 80))
	module.release_at(Vector2(120, 80))
	check_eq(ctx.records.size(), 1, "one record")
	var record: Dictionary = ctx.records[0]
	check_true(bool(record.get("bulb", false)), "the record asks for a turning head")
	if not record.has("b_pos"):
		check_true(false, "the drawn end carries its position")
		return
	var applied := ctx.applied()
	var b_pos: Vector2 = record["b_pos"]
	var end := _node_by_pos(applied, b_pos)
	check_false(end.is_empty(), "the dead end has a node")
	if not end.is_empty():
		check_eq(StringName(str(end["kind"])), &"bulb", "typed as a turning head")
		check_true(_degree(applied, StringName(str(end["key"]))) >= 3, "the bulb ring is real edges")


# --- reset, delete and orphans ----------------------------------------------------------------


func test_reset_restores_the_automatic_geometry() -> void:
	var prepared := _module_with(_hand_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	var baseline := _street_graph(ctx.graph_data)
	check_true(module.press_at(Vector2(40, 40)), "grab the centre node")
	module.move_to(Vector2(40, 52))
	module.release_at(Vector2(40, 52))
	check_eq(ctx.records.size(), 1, "the move is recorded")
	check_ne(_street_graph(ctx.applied()).node_pos(&"n4"), baseline.node_pos(&"n4"), "the move applied")
	check_true(module.apply_reset(&"n4"), "reset accepts the key")
	check_eq(ctx.records.size(), 2, "reset is one more record")
	check_true(bool(ctx.records[1].get("reset", false)), "and it is a cancelling record")
	var restored := _street_graph(ctx.applied())
	check_eq(restored.node_pos(&"n4"), baseline.node_pos(&"n4"), "the node is automatic again")
	for key in baseline.edges.keys():
		if baseline.edges[key]["a"] != &"n4" and baseline.edges[key]["b"] != &"n4":
			continue
		check_eq(restored.edges[key]["points"], baseline.edges[key]["points"], "edge %s is back too" % key)
	check_false(module.apply_reset(&"n7"), "a key with no override cannot be reset")
	check_true(module.get_last_refusal().contains("Nothing to reset"), "and says why")


func test_delete_refuses_a_street_that_disconnects_the_network() -> void:
	var prepared := _module_with(_bridge_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	check_false(module.apply_delete(&"c2"), "deleting the bridge is refused")
	check_true(module.get_last_refusal().contains("not connected"), "with the StreetOverrides reason")
	check_eq(ctx.records.size(), 0, "nothing was recorded")
	check_true(module.apply_delete(&"c3"), "deleting the far spur is allowed")
	check_eq(ctx.records.size(), 1, "one delete record")
	check_false(_street_graph(ctx.applied()).edges.has(&"c3"), "the spur is gone")


func test_orphaned_move_after_a_pattern_change_is_reported_not_applied() -> void:
	var session := _session(_fixture_plan(150.0, 150.0, {}))
	var before := _graph_of(session)
	var node_key := &""
	for raw in before.get("nodes", []) as Array:
		var node: Dictionary = raw
		if StringName(str(node["kind"])) == &"junction":
			node_key = StringName(str(node["key"]))
			break
	check_ne(node_key, &"", "the grid generated a junction")
	if node_key == &"":
		return
	var moved := Vector2(17, 23)
	check_true(
		session.apply_edit({"kind": &"move_node", "key": node_key, "pos": moved}, "Move"),
		"the override is accepted"
	)
	check_true(
		session.request_planner_action(&"set_param", {"key": &"pattern", "value": &"courts"}),
		"the pattern changes"
	)
	var result := session.evaluate_preview_now()
	var orphaned: Array = result.get("orphaned_overrides", [])
	check_true(orphaned.size() >= 1, "the orphaned record is reported")
	if orphaned.is_empty():
		return
	check_eq(StringName(str((orphaned[0] as Dictionary).get("key", &""))), node_key, "with its key")
	var codes: Array = []
	for raw in result.get("issues", []) as Array:
		codes.append(StringName(str((raw as Dictionary).get("code", &""))))
	check_true(codes.has(&"override_orphaned"), "and an override_orphaned advisory")
	for raw in result.get("street_graph", {}).get("nodes", []) as Array:
		var node: Dictionary = raw
		check_ne(node.get("pos", Vector2.ZERO), moved, "no node was moved to the orphaned position")
		break


# --- the real session and pipeline ------------------------------------------------------------


func test_node_drag_through_the_session_is_one_history_entry_and_lots_follow() -> void:
	var session := _session(_fixture_plan(150.0, 150.0, {}))
	var module := _active_module(session)
	if module == null:
		return
	var before := _graph_of(session)
	var baseline_result := session.evaluate_preview_now()
	var lots_before := _lots_signature(baseline_result)
	var blocks_ok_before := _coverage_ok_blocks(baseline_result)
	var pick := _drag_candidate(before)
	check_false(pick.is_empty(), "the fixture has a draggable degree-2 node")
	if pick.is_empty():
		return
	var origin: Vector2 = pick["pos"]
	var target: Vector2 = origin + (pick["dir"] as Vector2) * 10.0
	var expected: Vector2 = AngleGuard.project(origin, pick["neighbours"], target)["pos"]
	check_true(module.press_at(origin), "the node is grabbable in the real session")
	module.move_to(target)
	check_eq(session.undo_depth(), 0, "the live drag has no history yet")
	check_true(session.is_gesture_open(), "but the gesture is open")
	var pipeline: SyncPipeline = session.get_pipeline()
	var last_submit: Dictionary = pipeline.submits[pipeline.submits.size() - 1]
	check_true(last_submit.has("preview_edit"), "the live record rides with the submitted snapshot")
	module.release_at(target)
	check_eq(session.get_plan().overrides.size(), 1, "the release recorded one override")
	check_eq(session.undo_depth(), 1, "and exactly one history entry")
	var after := _graph_of(session)
	var before_graph := _street_graph(before)
	var after_graph := _street_graph(after)
	for key in before_graph.nodes.keys():
		if key == StringName(str(pick["key"])):
			continue
		check_eq(after_graph.node_pos(key), before_graph.node_pos(key), "node %s did not move" % key)
	check_almost(
		after_graph.node_pos(StringName(str(pick["key"]))).x, expected.x, 0.01,
		"the committed node sits where AngleGuard projected it (x)"
	)
	check_almost(
		after_graph.node_pos(StringName(str(pick["key"]))).y, expected.y, 0.01,
		"the committed node sits where AngleGuard projected it (y)"
	)
	var result := session.evaluate_preview_now()
	check_true(int(result["counts"]["lots"]) > 0, "the plan still tiles")
	check_ne(_lots_signature(result), lots_before, "the lots re-sliced around the moved node")
	check_true(blocks_ok_before > 0, "the fixture tiles at least one block edge to edge")
	check_eq(
		_coverage_ok_blocks(result), blocks_ok_before,
		"coverage is intact: the same blocks still cover edge to edge"
	)
	check_true(session.undo(), "undo succeeds")
	check_eq(_graph_of(session), before, "undo restores the generated graph exactly")


func test_deleting_a_spur_re_fronts_its_lots_with_coverage_intact() -> void:
	var session := _session(_fixture_plan(150.0, 150.0, {}))
	var module := _active_module(session)
	if module == null:
		return
	var baseline := session.evaluate_preview_now()
	var blocks_ok_before := _coverage_ok_blocks(baseline)
	var graph := _graph_of(session)
	var built := _street_graph(graph)
	var candidate := &""
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var key := StringName(str(edge["key"]))
		if built.degree(StringName(str(edge["a"]))) > 1 and built.degree(StringName(str(edge["b"]))) > 1:
			continue
		if _frontage_count(baseline, key) <= 0:
			continue
		if module.apply_delete(key):
			candidate = key
			break
	check_ne(candidate, &"", "a spur with lots on it was deleted")
	if candidate == &"":
		return
	var result := session.evaluate_preview_now()
	check_eq(_frontage_count(result, candidate), 0, "no lot still fronts the deleted spur")
	check_true(
		int(result["counts"]["lots"]) > 0,
		"the tiler re-fronts or merges instead of dropping lots"
	)
	check_true(blocks_ok_before > 0, "the fixture tiles at least one block edge to edge")
	check_true(
		_coverage_ok_blocks(result) >= blocks_ok_before,
		"coverage is not lost by the spur removal (got %d, had %d)" % [
			_coverage_ok_blocks(result), blocks_ok_before,
		]
	)
	check_eq(session.undo_depth(), 1, "the delete is one history entry")


func test_options_change_the_selected_street_type() -> void:
	var prepared := _module_with(_hand_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	check_true(module.press_at(Vector2(0, 30)), "press the edge body")
	module.release_at(Vector2(0, 30))
	check_eq(StringName(str(module.get_selection().get("kind", &""))), &"edge", "a click selects the edge")
	var specs := module.get_option_specs()
	check_eq(specs.size(), 2, "class and profile are offered")
	module.set_option(&"street_class", &"collector")
	check_eq(ctx.records.size(), 1, "the change is one set_edge_profile record")
	check_eq(StringName(str(ctx.records[0].get("class", &""))), &"collector", "with the new class")
	check_true(module.get_context_actions(&"n4").size() >= 2, "a node offers its own actions")


# --- review-fix: straightening a curved street, no-op and failed releases ---------------------


func test_curving_then_straightening_commits_both_edits() -> void:
	var prepared := _module_with(_hand_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	var mid := Vector2(20, 0)
	check_true(module.press_at(mid), "the straight mid handle is grabbable")
	module.move_to(Vector2(20, 60))
	check_true(module.release_at(Vector2(20, 60)), "the curve commits")
	check_eq(ctx.records.size(), 1, "one curve record")
	check_true(absf(float(ctx.records[0]["bulge"])) > 1.0, "with a real bulge")
	var apex := _edge_mid(ctx.applied(), &"e:n0-n1")
	check_true(apex.distance_to(mid) > 1.0, "the mid handle now sits on the curve")
	check_true(module.press_at(apex), "the curved mid handle is grabbable")
	module.move_to(mid)
	var last_preview: Dictionary = ctx.previews[ctx.previews.size() - 1]
	check_almost(float(last_preview["bulge"]), 0.0, 0.01, "the drag previews a straight street")
	check_true(module.release_at(mid), "the straightening commits")
	check_eq(ctx.records.size(), 2, "it is a second edit, not a silent no-op")
	check_almost(float(ctx.records[1]["bulge"]), 0.0, BULGE_TOLERANCE, "and it stores exactly zero")
	var edge := _edge_by_key(ctx.applied(), &"e:n0-n1")
	check_false(bool(edge["is_curve"]), "the applied street is straight again")
	check_eq((edge["points"] as PackedVector2Array).size(), 2, "with a two-point centreline")


func test_straightening_a_curved_street_closes_the_gesture() -> void:
	var session := _session(_fixture_plan(150.0, 150.0, {}))
	var module := _active_module(session)
	if module == null:
		return
	var graph := _graph_of(session)
	var target := _long_edge(graph)
	check_ne(target, &"", "the fixture has a long edge")
	if target == &"":
		return
	check_true(
		session.apply_edit({"kind": &"set_edge_curve", "key": target, "bulge": 6.0}, "Curve"),
		"the street is curved first"
	)
	var curved := _graph_of(session)
	var edge := _edge_by_key(curved, target)
	var built := _street_graph(curved)
	var a := built.node_pos(StringName(str(edge["a"])))
	var b := built.node_pos(StringName(str(edge["b"])))
	var chord_mid := (a + b) * 0.5
	check_true(module.press_at(_edge_mid(curved, target)), "the curved mid handle is grabbable")
	module.move_to(chord_mid)
	var live: Dictionary = (session.get_pipeline() as SyncPipeline).latest
	check_false(
		bool(_edge_by_key(live["street_graph"], target)["is_curve"]),
		"the live preview already shows the straightened street"
	)
	check_true(module.release_at(chord_mid), "the release commits the straightening")
	check_false(session.is_gesture_open(), "and the session gesture is closed")
	check_eq(session.undo_depth(), 2, "one history entry each for curve and straighten")
	var overrides: Array = session.get_plan_snapshot()["overrides"]
	check_eq(StringName(str((overrides[1] as Dictionary)["kind"])), &"set_edge_curve", "the edit is a curve record")
	check_almost(float((overrides[1] as Dictionary)["bulge"]), 0.0, BULGE_TOLERANCE, "stored at zero")
	check_false(bool(_edge_by_key(_graph_of(session), target)["is_curve"]), "the graph is straight")
	check_true(session.undo(), "undo works right after the release")
	check_true(bool(_edge_by_key(_graph_of(session), target)["is_curve"]), "and restores the curve")


func test_a_no_op_curve_release_cancels_the_preview() -> void:
	var prepared := _module_with(_hand_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	check_true(module.press_at(Vector2(20, 0)), "the straight mid handle is grabbable")
	module.move_to(Vector2(20, 40))
	check_eq(ctx.previews.size(), 1, "the drag previews")
	module.move_to(Vector2(20, 0))
	check_false(module.release_at(Vector2(20, 0)), "nothing changed, nothing commits")
	check_eq(ctx.records.size(), 0, "no record was stored")
	check_true(ctx.cancel_calls >= 1, "the live preview is cancelled")
	check_false(module.is_gesture_open(), "the module's gesture is closed")

	var session := _session(_fixture_plan(150.0, 150.0, {}))
	var real_module := _active_module(session)
	if real_module == null:
		return
	var target := _long_edge(_graph_of(session))
	if target == &"":
		check_true(false, "the fixture has a long edge")
		return
	var mid := _edge_mid(_graph_of(session), target)
	check_true(real_module.press_at(mid), "the straight mid handle is grabbable in the session")
	real_module.move_to(mid + Vector2(0, 15))
	check_true(session.is_gesture_open(), "a live gesture is open")
	check_false(real_module.release_at(mid), "a no-op release commits nothing")
	check_false(session.is_gesture_open(), "cancelling the preview keeps undo unblocked")
	check_eq((session.get_plan_snapshot()["overrides"] as Array).size(), 0, "and stores nothing")


func test_a_failed_release_cancels_the_preview() -> void:
	var prepared := _module_with(_hand_graph())
	var module: PlanEditModule = prepared[0]
	var ctx: FakeCtx = prepared[1]
	check_true(module.press_at(Vector2(20, 0)), "the mid handle is grabbable")
	module.move_to(Vector2(20, 40))
	ctx.refuse = true
	check_false(module.release_at(Vector2(20, 40)), "a refused apply reports failure")
	check_eq(ctx.records.size(), 0, "nothing was recorded")
	check_true(ctx.cancel_calls >= 1, "the gesture is cancelled so nothing is left open")
	check_false(module.is_gesture_open(), "the module's gesture is closed")


# --- follow-up: live preview vs saved state, and manual-node pruning --------------------------


func test_the_pending_preview_is_ephemeral_and_the_saved_state_matches() -> void:
	var session := _session(_fixture_plan(150.0, 150.0, {}))
	var module := _active_module(session)
	if module == null:
		return
	var before := session.get_plan_snapshot()
	var pick := _drag_candidate(_graph_of(session))
	check_false(pick.is_empty(), "the fixture has a draggable node")
	if pick.is_empty():
		return
	var key := StringName(str(pick["key"]))
	var origin: Vector2 = pick["pos"]
	var target: Vector2 = origin + (pick["dir"] as Vector2) * 10.0
	var expected: Vector2 = AngleGuard.project(origin, pick["neighbours"], target)["pos"]
	check_true(module.press_at(origin), "the node is grabbed")
	module.move_to(target)
	# The live pass reads the pending record, on an ephemeral copy.
	var pipeline: SyncPipeline = session.get_pipeline()
	var live: Dictionary = pipeline.latest
	var live_graph := _street_graph(live.get("street_graph", {}))
	check_almost(live_graph.node_pos(key).x, expected.x, 0.01, "the live preview shows the drag (x)")
	check_almost(live_graph.node_pos(key).y, expected.y, 0.01, "the live preview shows the drag (y)")
	# Nothing was persisted and nothing entered the planner history.
	check_eq(session.get_plan_snapshot(), before, "the preview mutated no plan state")
	check_eq((session.get_plan_snapshot()["overrides"] as Array).size(), 0, "no override was stored")
	check_eq(session.undo_depth(), 0, "no history entry was recorded")
	# The release persists one record, and the saved state evaluates to the same graph.
	module.release_at(target)
	check_eq((session.get_plan_snapshot()["overrides"] as Array).size(), 1, "the release stores one override")
	var saved := PlanEvaluator.evaluate(session.get_plan_snapshot())
	var saved_graph := _street_graph(saved["street_graph"])
	check_almost(saved_graph.node_pos(key).x, live_graph.node_pos(key).x, 0.01, "saved == preview (x)")
	check_almost(saved_graph.node_pos(key).y, live_graph.node_pos(key).y, 0.01, "saved == preview (y)")


func test_evaluate_does_not_touch_the_callers_override_list() -> void:
	var session := _session(_fixture_plan(150.0, 150.0, {}))
	var pick := _drag_candidate(_graph_of(session))
	if pick.is_empty():
		check_true(false, "the fixture has a draggable node")
		return
	var key := StringName(str(pick["key"]))
	var moved: Vector2 = (pick["pos"] as Vector2) + Vector2(0, 10)
	var snapshot := session.build_preview_snapshot()
	var stored := (snapshot["overrides"] as Array).duplicate(true)
	snapshot["preview_edit"] = {"kind": &"move_node", "key": key, "pos": moved}
	var result := PlanEvaluator.evaluate(snapshot)
	var graph := _street_graph(result["street_graph"])
	check_almost(graph.node_pos(key).y, moved.y, 0.01, "the pending record was applied")
	check_eq((snapshot["overrides"] as Array), stored, "the caller's override array is untouched")
	check_eq((snapshot["overrides"] as Array).size(), 0, "and nothing was appended to it")
	var plain := PlanEvaluator.evaluate(session.build_preview_snapshot())
	var plain_graph := _street_graph(plain["street_graph"])
	check_ne(plain_graph.node_pos(key), moved, "without the key the stored plan is evaluated instead")
	snapshot["preview_edit"] = {"kind": &"move_node", "key": key}
	var refused := PlanEvaluator.effective_overrides(snapshot)
	check_eq(refused.size(), 0, "a malformed pending record is ignored, not fatal")


func test_idle_manual_nodes_are_pruned_and_a_pin_survives() -> void:
	var first := _module_with(_hand_graph())
	var module: PlanEditModule = first[0]
	var ctx: FakeCtx = first[1]
	module.press_at(Vector2(0, 30))
	module.move_to(Vector2(20, 30))
	module.release_at(Vector2(20, 30))
	var drawn: Dictionary = ctx.records[0]
	var idle_key := StringName(str(drawn["b"]))
	check_false(_node_at_key(ctx.applied(), idle_key).is_empty(), "the drawn end exists with its street")
	check_true(module.apply_delete(StringName(str(drawn["key"]))), "the drawn street deletes")
	check_true(
		_node_at_key(ctx.applied(), idle_key).is_empty(),
		"the idle manual end is pruned with its street"
	)

	var second := _module_with(_hand_graph())
	var pinned_module: PlanEditModule = second[0]
	var pinned_ctx: FakeCtx = second[1]
	pinned_module.press_at(Vector2(0, 30))
	pinned_module.move_to(Vector2(20, 30))
	pinned_module.release_at(Vector2(20, 30))
	var second_drawn: Dictionary = pinned_ctx.records[0]
	var anchor_key := StringName(str(second_drawn["b"]))
	check_true(pinned_module.apply_pin(anchor_key), "the end is pinned as an anchor")
	check_true(pinned_module.apply_delete(StringName(str(second_drawn["key"]))), "its street deletes")
	var kept := _node_at_key(pinned_ctx.applied(), anchor_key)
	check_false(kept.is_empty(), "a pinned manual node survives as a usable anchor")
	check_true(bool(kept.get("pinned", false)), "and is still pinned")
	var generated := _node_at_key(pinned_ctx.applied(), &"n4")
	check_false(generated.is_empty(), "generated nodes are never pruned")


# --- helpers ----------------------------------------------------------------------------------


func _active_module(session: CommunityPlannerSession) -> PlanEditModule:
	for module in session.get_modules():
		if module.get_module_id() == StreetEditModule.MODULE_ID:
			return module
	return null


func _graph_of(session: CommunityPlannerSession) -> Dictionary:
	var result := session.evaluate_preview_now()
	var value: Variant = result.get("street_graph", {})
	return value if value is Dictionary else {}


func _frontage_count(result: Dictionary, key: StringName) -> int:
	var count := 0
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("frontage_edge", &""))) == key:
			count += 1
		elif StringName(str(lot.get("access_edge", &""))) == key:
			count += 1
	return count


func _lots_signature(result: Dictionary) -> String:
	var rows: Array = []
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		rows.append([str(lot.get("key", &"")), lot.get("polygon", PackedVector2Array())])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return str(a[0]) < str(b[0]))
	return var_to_str(rows)


## How many blocks satisfy `LotTiler.check_coverage()` for their own lots. The preview does
## not run coverage (CP2.2 leaves that to Gate 4), so "intact" is measured as before == after.
func _coverage_ok_blocks(result: Dictionary) -> int:
	var covered := 0
	var lots: Array = result.get("lots", [])
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var block_key := StringName(str(block.get("key", &"")))
		var mine: Array = []
		for entry in lots:
			var lot: Dictionary = entry
			if StringName(str(lot.get("block_key", &""))) == block_key:
				mine.append(lot)
		if mine.is_empty():
			continue
		var report := LotTiler.check_coverage(block, mine)
		if bool(report.get("ok", false)):
			covered += 1
	return covered


## The first degree-2, non-entry node with clearance, plus the direction away from both
## neighbours and the neighbour points `AngleGuard` needs.
func _drag_candidate(graph: Dictionary) -> Dictionary:
	var built := _street_graph(graph)
	for key in built.nodes.keys():
		if built.degree(key) != 2:
			continue
		if StringName(str(built.nodes[key]["kind"])) == &"entry":
			continue
		var origin := built.node_pos(key)
		var neighbours: Array = []
		var directions: Array = []
		var clear := true
		for edge_key in built.incident(key):
			var direction := built.outward_direction(edge_key, key)
			if direction.is_zero_approx():
				clear = false
				break
			var length := built.edge_length(edge_key)
			if length < 30.0:
				clear = false
				break
			neighbours.append(origin + direction * minf(length, 10.0))
			directions.append(direction)
		if not clear or neighbours.size() != 2:
			continue
		var bisector := (directions[0] as Vector2) + (directions[1] as Vector2)
		if bisector.is_zero_approx():
			continue
		return {"key": key, "pos": origin, "dir": bisector.normalized(), "neighbours": neighbours}
	return {}


func _session(plan: CommunityPlan) -> CommunityPlannerSession:
	var session := CommunityPlannerSession.new()
	session.setup(null, plan)
	session.set_pipeline(SyncPipeline.new())
	session.set_active(true)
	session.clear_modules()
	var module: PlanEditModule = load(SESSION_MODULE).new()
	session.register_module(module)
	session.request_planner_action(&"select_step", {"step": &"streets"})
	return session


func _edge(start: Vector2, end: Vector2) -> CommunityEdge:
	var edge := CommunityEdge.new()
	edge.start = start
	edge.end = end
	return edge


func _entry(id: StringName, edge_index: int, t: float, mode: int) -> EntryNode:
	var entry := EntryNode.new()
	entry.id = id
	entry.edge_index = edge_index
	entry.t_along_edge = t
	entry.mode = mode
	return entry


func _fixture_plan(width: float, depth: float, params: Dictionary) -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"plan_cp32"
	plan.name = "CP3.2 fixture"
	plan.edges = [
		_edge(Vector2(0, 0), Vector2(width, 0)),
		_edge(Vector2(width, 0), Vector2(width, depth)),
		_edge(Vector2(width, depth), Vector2(0, depth)),
		_edge(Vector2(0, depth), Vector2(0, 0)),
	]
	plan.entries = [
		_entry(&"entry_south", 0, 0.3, EntryNode.Mode.ROAD),
		_entry(&"entry_north", 2, 0.7, EntryNode.Mode.ROAD),
	]
	plan.params = PlanParams.from_dict(params)
	return plan
