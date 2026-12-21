extends "res://tests/TestCase.gd"
## CP3.6 - Wave 3 serial integration (DESIGN.md §3, §11; skills/12 §4).
##
## The evidence that the six steps, the session, the HUD's control ids and the evaluator
## now close their CP3 seams. Everything below runs through the REAL session and the REAL
## modules loaded from `EDIT_MODULE_PATHS`: no fake ctx, no fake module. A fake pipeline
## that calls `PlanEvaluator.evaluate()` stands in for CP2.2's threaded driver so the
## preview graph, lots, blocks and zones exist synchronously.
##
## Covered: P arms the planner on the real Main; a drawn area, an entry, a street node, a
## lot, a gap option, a drawn zone and one undo each; `set_param` for every published step
## option and its HUD alias; `context_action` routed to the step that owns the item; Del and
## `[`/`]` reaching the active tool before any global world delete; and a pending
## `set_edges`/`set_entries`/`set_zone`/`remove_zone` changing only the evaluator's scratch
## copy.

const SCENE_PATH := "res://scenes/Main.tscn"
const CORNERS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0), Vector2(0.0, 100.0),
]


## Synchronous pipeline: the real evaluator, no thread, so a test can read the graph.
class EvalPipeline extends RefCounted:
	var latest: Dictionary = {}

	func submit(snapshot: Dictionary) -> int:
		latest = PlanEvaluator.evaluate(snapshot)
		return int(latest.get("revision", 0))

	func evaluate_now(snapshot: Dictionary) -> Dictionary:
		latest = PlanEvaluator.evaluate(snapshot)
		return latest

	func get_latest() -> Dictionary:
		return latest


# --- helpers ----------------------------------------------------------------


func _ground(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0.0, z), "normal": Vector3.UP}


func _click(target: Object, x: float, z: float) -> bool:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2(x, z)
	return bool(target.handle_pointer(event, _ground(x, z)))


func _move(target: Object, x: float, z: float) -> bool:
	var event := InputEventMouseMotion.new()
	event.position = Vector2(x, z)
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	return bool(target.handle_pointer(event, _ground(x, z)))


func _release(target: Object, x: float, z: float) -> bool:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	event.position = Vector2(x, z)
	return bool(target.handle_pointer(event, _ground(x, z)))


func _key_event(code: int) -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	return key


func _session() -> CommunityPlannerSession:
	var session := CommunityPlannerSession.new()
	session.setup(null)
	session.set_pipeline(EvalPipeline.new())
	session.set_active(true)
	return session


## A session with the square area already drawn through the real Area module, on the
## Access step, with the evaluator's graph available.
func _closed_session() -> CommunityPlannerSession:
	var session := _session()
	for corner in CORNERS:
		_click(session, corner.x, corner.y)
	_click(session, CORNERS[3].x, CORNERS[3].y)
	_click(session, CORNERS[3].x, CORNERS[3].y)
	# HUD v2 step gate: Streets and later need one accepted entry.
	session.apply_edit(
		{"kind": &"set_entries", "entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]},
		"Entry"
	)
	_evaluate(session)
	return session


func _evaluate(session: CommunityPlannerSession) -> Dictionary:
	session.evaluate_preview_now()
	return session.get_preview_result()


func _spawn_main() -> Control:
	var packed := load(SCENE_PATH) as PackedScene
	check_true(packed != null, "Main.tscn loads")
	if packed == null:
		return null
	var main := packed.instantiate() as Control
	var tree_root := get_tree_root()
	if main == null or tree_root == null:
		check_true(false, "Main.tscn instantiates in a live tree")
		return null
	tree_root.add_child(main)
	return main


func _community_root_of(main: Control) -> CommunityRoot:
	var world: Node = main.get_node("%World")
	for index in range(world.get_child_count() - 1, -1, -1):
		var child := world.get_child(index) as CommunityRoot
		if child != null:
			return child
	return null


# --- the step walk ----------------------------------------------------------


## One pass over the wave: draw the area, add an entry, change a street node, place a
## brush lot, set the gap options, draw a zone and remove it — each as one history entry
## with one undo — then walk Esc back out.
func test_every_step_edits_with_one_undo_and_escape_walks_out() -> void:
	var session := _session()
	check_eq(session.get_step(), &"area", "a fresh session opens on Area")

	# Area: five clicks, close on the fourth corner (click, then the close click).
	for corner in CORNERS:
		_click(session, corner.x, corner.y)
	_click(session, CORNERS[3].x, CORNERS[3].y)
	_click(session, CORNERS[3].x, CORNERS[3].y)
	check_eq(session.get_plan().edges.size(), 4, "the real Area module closed the boundary")
	check_eq(session.undo_depth(), 1, "the drawn area is one history entry")

	# Access: a click on the perimeter is one entry, one undo.
	check_true(session.request_planner_action(&"select_step", {"step": &"access"}), "Access opens")
	_click(session, 100.0, 50.0)
	check_eq(session.get_plan().entries.size(), 1, "the real Access module added an entry")
	check_eq(session.undo_depth(), 2, "the entry is one more history entry")
	check_true(session.undo(), "the entry undoes")
	check_eq(session.get_plan().entries.size(), 0, "the entry is gone")
	check_true(session.redo(), "the entry redoes")

	# Streets: the evaluator sees the entry, so a street node exists to pin.
	check_true(session.request_planner_action(&"select_step", {"step": &"streets"}), "Streets opens")
	var preview: Dictionary = _evaluate(session)
	var graph: Dictionary = preview.get("street_graph", {})
	var nodes: Array = graph.get("nodes", [])
	check_true(nodes.size() > 0, "the preview produced street nodes")
	if not nodes.is_empty():
		var node_key := StringName(str((nodes[0] as Dictionary).get("key", &"")))
		var before := session.undo_depth()
		check_true(
			session.request_planner_action(&"context_action", {"action": &"pin", "key": node_key}),
			"the Street module pins the node through the session"
		)
		check_eq(session.undo_depth(), before + 1, "the street pin is one history entry")

	# Lots: the published `brush_width_m` id reaches the module, and `[`/`]` too.
	check_true(session.request_planner_action(&"select_step", {"step": &"lots"}), "Lots opens")
	check_true(
		session.request_planner_action(&"set_param", {"key": &"brush_width_m", "value": 24.0}),
		"brush_width_m is a real step option"
	)
	var lot_options := session.get_planner_snapshot()["step_options"] as Array
	var brush := 0.0
	for row in lot_options:
		if StringName(str((row as Dictionary).get("id", &""))) == &"brush_width":
			brush = float((row as Dictionary).get("value", 0.0))
	check_almost(brush, 24.0, 0.0001, "the module took the aliased value")
	check_true(session.handle_key(_key_event(KEY_BRACKETRIGHT)), "`]` reaches the active tool")
	var wider := 0.0
	for row in session.get_planner_snapshot()["step_options"] as Array:
		if StringName(str((row as Dictionary).get("id", &""))) == &"brush_width":
			wider = float((row as Dictionary).get("value", 0.0))
	check_true(wider > 24.0, "the bracket widened the brush")

	# Gaps & Alleys: both HUD ids are accepted, and nothing is recorded for an option.
	check_true(
		session.request_planner_action(&"select_step", {"step": &"gaps_alleys"}),
		"Gaps & Alleys opens"
	)
	var gap_depth := session.undo_depth()
	check_true(
		session.request_planner_action(&"set_param", {"key": &"gap_width_m", "value": 7.5}),
		"gap_width_m is accepted"
	)
	check_true(
		session.request_planner_action(&"set_param", {"key": &"gap_kind", "value": &"walk"}),
		"gap_kind is accepted"
	)
	check_eq(session.undo_depth(), gap_depth, "changing an option is not a plan edit")

	# Zones: draw one, then remove it through the context route.
	check_true(session.request_planner_action(&"select_step", {"step": &"zones"}), "Zones opens")
	check_true(
		session.request_planner_action(&"set_param", {"key": &"zone_category", "value": &"park"}),
		"the zone category is a step option"
	)
	for corner in [Vector2(20.0, 20.0), Vector2(40.0, 20.0), Vector2(40.0, 40.0), Vector2(20.0, 40.0)]:
		_click(session, corner.x, corner.y)
	_click(session, 20.0, 40.0)
	_click(session, 20.0, 40.0)
	var zones := session.get_plan().zones
	check_eq(zones.size(), 1, "the real Zones module drew a zone")
	check_eq(zones[0].category, CustomZonePlan.Category.PARK, "the chosen category is applied")
	var zone_depth := session.undo_depth()
	check_true(
		session.request_planner_action(&"context_action", {"action": &"delete", "key": &"zone_1"}),
		"the zone removes through the context route"
	)
	check_eq(session.get_plan().zones.size(), 0, "the zone is gone")
	check_eq(session.undo_depth(), zone_depth + 1, "the removal is one history entry")
	check_true(session.undo(), "one undo restores the zone")
	check_eq(session.get_plan().zones.size(), 1, "the zone is back")

	# Esc cascade: gesture -> step -> step ... -> discard offer -> close.
	check_eq(session.cancel(), &"step", "Esc steps back to Gaps & Alleys")
	check_eq(session.cancel(), &"step", "Esc steps back to Lots")
	session.cancel()
	session.cancel()
	check_eq(session.cancel(), &"step", "Esc reaches Access")
	check_eq(session.cancel(), &"discard_offered", "Esc offers to discard at Area")
	check_eq(session.cancel(), &"close", "the next Esc closes the planner")
	check_false(session.is_active(), "the planner closed itself")
	session.teardown()


# --- set_param --------------------------------------------------------------


## Every control id the HUD publishes resolves to the active module (or its alias), and a
## plan-parameter id still reaches the plan exactly as before.
func test_set_param_routes_published_options_and_aliases() -> void:
	var session := _closed_session()
	check_true(
		session.request_planner_action(&"select_step", {"step": &"access"}), "Access opens"
	)
	check_true(
		session.request_planner_action(&"set_param", {"key": &"access_mode", "value": &"bike"}),
		"access_mode is the HUD's spelling of entry_mode"
	)
	check_eq(
		str(session.get_planner_snapshot()["params"].get(&"access_mode", "")),
		"bike",
		"the snapshot publishes the active entry mode"
	)
	check_true(
		session.request_planner_action(&"set_param", {"key": &"entry_mode", "value": &"walk"}),
		"the module's own id is accepted too"
	)
	check_eq(
		str(session.get_planner_snapshot()["params"].get(&"access_mode", "")),
		"walk",
		"the alias follows the native id"
	)
	check_false(
		session.request_planner_action(&"set_param", {"key": &"not_an_option", "value": 1}),
		"an unknown id is still refused"
	)
	check_true(
		session.request_planner_action(&"set_param", {"key": &"seed", "value": 4242}),
		"a real plan parameter still applies"
	)
	check_eq(session.get_plan().params.seed, 4242, "the plan parameter landed")

	check_true(session.request_planner_action(&"select_step", {"step": &"zones"}), "Zones opens")
	check_true(
		session.request_planner_action(&"set_param", {"key": &"zone_category", "value": 2}),
		"an int zone_category is accepted"
	)
	check_eq(
		str(session.get_planner_snapshot()["params"].get(&"zone_category", "")),
		"park",
		"an int category is published by name"
	)
	check_true(
		session.request_planner_action(&"set_param", {"key": &"zone_category", "value": &"residential"}),
		"the category switches back for the draw"
	)
	check_true(
		session.request_planner_action(
			&"set_param", {"key": &"zone_residential_lot_width_m", "value": 18.0}
		),
		"the HUD's per-category zone parameter id is accepted"
	)
	for corner in [Vector2(20.0, 20.0), Vector2(40.0, 20.0), Vector2(40.0, 40.0), Vector2(20.0, 40.0)]:
		_click(session, corner.x, corner.y)
	_click(session, 20.0, 40.0)
	_click(session, 20.0, 40.0)
	var zone := session.get_plan().zones[0]
	check_almost(float(zone.params.get("lot_width_m", 0.0)), 18.0, 0.001, "the value is the zone's")
	session.teardown()


# --- context actions --------------------------------------------------------


## `context_action` reaches the module that owns the step, never a fixed one: lots pin and
## reset, a zone removes, a street node pins, and a step with no selection refuses.
func test_context_actions_route_to_the_owning_step() -> void:
	var session := _closed_session()
	check_true(session.request_planner_action(&"select_step", {"step": &"lots"}), "Lots opens")
	var result := _evaluate(session)
	var blocks: Array = result.get("blocks", [])
	var block_key := &""
	if not blocks.is_empty():
		block_key = StringName(str((blocks[0] as Dictionary).get("key", &"")))
	check_ne(String(block_key), "", "the preview produced a block")
	if block_key != &"":
		# The lot key routes to its block; `set_block_depth` then writes a real record.
		var lot_key := StringName("%s/lot_0" % String(block_key))
		var before := session.undo_depth()
		check_true(
			session.request_planner_action(
				&"context_action", {"action": &"set_block_depth", "key": lot_key}
			),
			"the Lots module writes the block depth through the session"
		)
		check_eq(session.undo_depth(), before + 1, "the depth is one history entry")
		check_eq(
			StringName(str(session.get_plan().overrides[-1].get("kind", &""))),
			&"set_block_depth", "the record is a lot override"
		)
		check_true(
			session.request_planner_action(&"context_action", {"action": &"reset", "key": lot_key}),
			"reset routes to the same module and replaces the override list"
		)
		# A block-depth record is not a lot record, so the lot reset leaves it: the
		# reduced list is exact rather than all-or-nothing.
		check_eq(session.get_plan().overrides.size(), 1, "only the lot records are dropped")

	check_true(session.request_planner_action(&"select_step", {"step": &"zones"}), "Zones opens")
	for corner in [Vector2(20.0, 20.0), Vector2(40.0, 20.0), Vector2(40.0, 40.0), Vector2(20.0, 40.0)]:
		_click(session, corner.x, corner.y)
	_click(session, 20.0, 40.0)
	_click(session, 20.0, 40.0)
	check_eq(session.get_plan().zones.size(), 1, "a zone exists to act on")
	check_true(
		session.request_planner_action(&"context_action", {"action": &"delete", "key": &"zone_1"}),
		"delete reaches the Zones module"
	)
	check_eq(session.get_plan().zones.size(), 0, "the zone was removed by the owning module")

	check_true(session.request_planner_action(&"select_step", {"step": &"streets"}), "Streets opens")
	var street_preview: Dictionary = _evaluate(session)
	var street_graph: Dictionary = street_preview.get("street_graph", {})
	var nodes: Array = street_graph.get("nodes", [])
	if nodes.size() > 0:
		var node_key := StringName(str((nodes[0] as Dictionary).get("key", &"")))
		check_true(
			session.request_planner_action(&"context_action", {"action": &"pin", "key": node_key}),
			"pin reaches the Streets module"
		)
		check_eq(
			StringName(str(session.get_plan().overrides[-1].get("kind", &""))),
			&"move_node",
			"the street pin is a move_node record"
		)

	# The context route never invents an item: a key the step does not own is refused.
	check_false(
		session.request_planner_action(&"context_action", {"action": &"merge", "key": &"nope"}),
		"an unknown key refuses"
	)
	check_false(
		session.request_planner_action(&"context_action", {"action": &"pin"}),
		"a missing key still refuses"
	)
	session.teardown()


# --- keys -------------------------------------------------------------------


## Del and the bracket keys reach the active tool; a pointer-only step ignores them.
func test_step_keys_are_consumed_by_the_active_tool() -> void:
	var session := _closed_session()
	check_true(session.request_planner_action(&"select_step", {"step": &"zones"}), "Zones opens")
	for corner in [Vector2(20.0, 20.0), Vector2(40.0, 20.0), Vector2(40.0, 40.0), Vector2(20.0, 40.0)]:
		_click(session, corner.x, corner.y)
	_click(session, 20.0, 40.0)
	_click(session, 20.0, 40.0)
	var depth := session.undo_depth()
	check_true(session.handle_key(_key_event(KEY_DELETE)), "Del reaches the Zones module")
	check_eq(session.get_plan().zones.size(), 0, "Del removed the selected zone")
	check_eq(session.undo_depth(), depth + 1, "Del is one history entry")

	check_true(session.request_planner_action(&"select_step", {"step": &"lots"}), "Lots opens")
	var before := float(session.get_planner_snapshot()["params"].get(&"brush_width_m", 0.0))
	check_true(session.handle_key(_key_event(KEY_BRACKETLEFT)), "`[` reaches the Lots module")
	var after := float(session.get_planner_snapshot()["params"].get(&"brush_width_m", 0.0))
	check_true(after < before, "the bracket narrowed the brush")

	check_false(session.handle_key(InputEventMouseButton.new()), "a non-key event is not a step key")
	session.teardown()


# --- evaluator scratch ------------------------------------------------------


## A pending edit of a whole section moves the preview without touching the caller's
## snapshot: no mutation, no revision bump, no history.
func test_pending_sections_change_only_the_evaluator_scratch() -> void:
	var session := _closed_session()
	var edges: Array = session.get_plan_snapshot()["edges"]
	var snapshot := session.build_preview_snapshot()
	var revision := int(snapshot.get("revision", 0))

	var moved: Array = edges.duplicate(true)
	moved[0] = {
		"start": Vector2(0.0, 0.0), "end": Vector2(120.0, 0.0),
		"curve_t": 0.5, "bulge_h": 0.0,
	}
	var record := {"kind": &"set_edges", "edges": moved, "entries": []}
	var depth_before := session.undo_depth()
	session.preview_edit(record)
	var live := session.build_preview_snapshot()
	live["preview_edit"] = record
	var preview := PlanEvaluator.pending_snapshot(live)
	check_eq((preview["edges"] as Array).size(), 4, "the pending boundary replaced the section")
	check_ne(
		(preview["edges"] as Array)[0],
		(snapshot["edges"] as Array)[0],
		"the scratch boundary is the pending one"
	)
	check_eq((snapshot["edges"] as Array)[0], (edges as Array)[0], "the caller's snapshot is untouched")
	check_eq(int(preview.get("revision", 0)), int(live.get("revision", 0)), "the revision does not move")
	check_eq(session.get_plan().edges.size(), 4, "the plan itself did not change")
	check_eq(session.undo_depth(), depth_before, "a preview records no history")

	var zone_record := {
		"kind": &"set_zone", "key": &"zone_1", "category": 0,
		"edges": session.get_plan_snapshot()["edges"], "params": {},
	}
	var zone_preview := session.build_preview_snapshot()
	zone_preview["preview_edit"] = zone_record
	var with_zone := PlanEvaluator.pending_snapshot(zone_preview)
	check_eq((with_zone["zones"] as Array).size(), 1, "the pending zone is on the scratch copy")
	check_eq((zone_preview["zones"] as Array).size(), 0, "the snapshot has no zone")
	check_eq(PlanEvaluator.evaluate(with_zone)["zones"].size(), 1, "the evaluator sees the zone")

	var removal := session.build_preview_snapshot()
	removal["preview_edit"] = {"kind": &"remove_zone", "key": &"zone_1"}
	var without := PlanEvaluator.pending_snapshot(removal)
	check_eq((without["zones"] as Array).size(), 0, "remove_zone drops it from the scratch copy")

	var result := PlanEvaluator.evaluate(with_zone)
	check_true(result.get("ok", false), "the scratch plan evaluates")
	check_eq(session.get_plan().zones.size(), 0, "none of the previews reached the plan")
	session.teardown()


# --- Main -------------------------------------------------------------------


## The real Main: P arms the planner, a drawn area lands, `[`/`]` reach the tool through
## the root's key route, and Esc through the session closes the planner.
func test_main_arms_with_p_and_routes_area_keys() -> void:
	var main := _spawn_main()
	if main == null:
		return
	var root := _community_root_of(main)
	check_true(root != null, "the real Main mounts the planner root")
	if root == null:
		main.free()
		return
	root.session.set_pipeline(EvalPipeline.new())
	GameState.set_mode(GameState.Mode.COMMUNITY)
	check_true(root.handle_input(_key_event(KEY_P)), "P arms the planner on the normal Main")
	var begin := main.find_child("DrawBoundary", true, false) as Button
	check_true(begin != null, "P opens the community parameters")
	if begin != null:
		begin.pressed.emit()
	root.session.set_option(&"area_shape", "polygon")
	check_true(root.session.is_active(), "the session is open")
	for corner in CORNERS:
		root.session.handle_pointer(_press_event(corner.x, corner.y), _ground(corner.x, corner.y))
	var last := CORNERS[3]
	root.session.handle_pointer(_press_event(last.x, last.y), _ground(last.x, last.y))
	root.session.handle_pointer(_press_event(last.x, last.y), _ground(last.x, last.y))
	check_eq(root.session.get_plan().edges.size(), 4, "a drawn area lands through the real root")
	check_eq(root.session.undo_depth(), 1, "it is one undo")
	# The root's key route reaches the active tool: on Lots a bracket is a step key.
	root.session.apply_edit(
		{"kind": &"set_entries", "entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]},
		"Entry"
	)
	root.session.request_planner_action(&"select_step", {"step": &"lots"})
	check_true(root.handle_input(_key_event(KEY_BRACKETRIGHT)), "a step key is routed through the root")
	# Esc walks the cascade out: gesture -> step ... -> discard offer -> close.
	var rung := &""
	for _step in 10:
		rung = root.session.cancel()
		if rung == &"close":
			break
	check_eq(rung, &"close", "Esc closes the planner from the real root")
	check_false(root.session.is_active(), "the planner closed")
	main.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


## The live preview is drawn by the real `PlanOverlay` under the planner root: the newest
## evaluator result is handed to it with the active snapshot, and closing clears it.
func test_the_root_draws_the_live_preview_overlay() -> void:
	var main := _spawn_main()
	if main == null:
		return
	var root := _community_root_of(main)
	check_true(root != null, "the real Main mounts the planner root")
	if root == null:
		main.free()
		return
	root.session.set_pipeline(EvalPipeline.new())
	GameState.set_mode(GameState.Mode.COMMUNITY)
	check_true(root.handle_input(_key_event(KEY_P)), "P arms the planner")
	var begin := main.find_child("DrawBoundary", true, false) as Button
	check_true(begin != null, "P opens the community parameters")
	if begin != null:
		begin.pressed.emit()
	root.session.set_option(&"area_shape", "polygon")
	for corner in CORNERS:
		root.session.handle_pointer(_press_event(corner.x, corner.y), _ground(corner.x, corner.y))
	var last := CORNERS[3]
	root.session.handle_pointer(_press_event(last.x, last.y), _ground(last.x, last.y))
	root.session.handle_pointer(_press_event(last.x, last.y), _ground(last.x, last.y))
	root.session.evaluate_preview_now()
	root.session.planner_state_changed.emit()
	var overlay := root.get_node_or_null("PlanOverlay") as Node3D
	check_true(overlay != null, "the planner root mounted the overlay")
	if overlay != null:
		check_true(bool(overlay.call("has_result")), "the overlay holds the evaluated plan")
	root.session.request_close()
	if overlay != null:
		check_false(bool(overlay.call("has_result")), "closing clears the overlay meshes")
		check_false(overlay.visible, "closing hides the overlay")
	main.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


func _press_event(x: float, z: float) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2(x, z)
	return event
