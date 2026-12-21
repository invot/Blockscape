extends "res://tests/TestCase.gd"
## CP3.1 - area editing, entries and zone shapes (DESIGN.md §3, §5, §6.6, §6.7).
##
## Everything is driven the way the session drives a module: synthetic InputEvents with a
## ground hit through a fake ctx, exactly as `PlanEditModule.handle_pointer()` receives them.
## The fake ctx records every `apply_edit` and `preview_edit`, so the counts are the real
## pointer-lifecycle evidence: one history record per completed gesture, previews only while
## a gesture is open, and no repaint of committed geometry on plain hover.

const SQUARE := [Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0), Vector2(0.0, 100.0)]


class FakeCtx extends RefCounted:
	var plan: Dictionary = {}
	var world: Dictionary = {}
	var applied: Array[Dictionary] = []
	var previews: Array[Dictionary] = []
	var cancels: int = 0
	var refusal: String = ""


	func _init(edges: Array = [], entries: Array = [], zones: Array = []) -> void:
		plan = {
			"edges": edges.duplicate(true),
			"entries": entries.duplicate(true),
			"zones": zones.duplicate(true),
			"overrides": [],
		}


	func get_plan_snapshot() -> Dictionary:
		return plan


	func apply_edit(record: Dictionary, label: String) -> bool:
		var kind := StringName(str(record.get("kind", "")))
		match kind:
			&"set_edges":
				var edges: Variant = record.get("edges", [])
				if not (edges is Array):
					refusal = "set_edges needs an Array"
					return false
				plan["edges"] = (edges as Array).duplicate(true)
				if record.has("entries"):
					var reanchored: Variant = record.get("entries", [])
					if not (reanchored is Array):
						refusal = "set_edges entries must be an Array"
						return false
					plan["entries"] = (reanchored as Array).duplicate(true)
			&"set_entries":
				var entries: Variant = record.get("entries", [])
				if not (entries is Array):
					refusal = "set_entries needs an Array"
					return false
				plan["entries"] = (entries as Array).duplicate(true)
			&"set_zone":
				var key := StringName(str(record.get("key", "")))
				var zones: Array = plan.get("zones", [])
				var replaced := false
				for index in zones.size():
					if StringName(str((zones[index] as Dictionary).get("key", ""))) == key:
						zones[index] = record.duplicate(true)
						replaced = true
				if not replaced:
					zones.append(record.duplicate(true))
				plan["zones"] = zones
			_:
				refusal = "unknown record kind '%s'" % kind
				return false
		applied.append({"kind": kind, "record": record.duplicate(true), "label": label})
		return true


	func preview_edit(record: Dictionary) -> void:
		previews.append(record.duplicate(true))


	func cancel_gesture() -> bool:
		cancels += 1
		return true


	func build_preview_snapshot() -> Dictionary:
		return {"world": world}


	func get_preview_result() -> Dictionary:
		return {}


	func get_last_refusal() -> String:
		return refusal


class FakePipeline extends RefCounted:
	var submits: Array[Dictionary] = []
	var revision: int = 0

	func submit(snapshot: Dictionary) -> int:
		revision += 1
		submits.append(snapshot)
		return revision

	func evaluate_now(_snapshot: Dictionary) -> Dictionary:
		return {}

	func get_latest() -> Dictionary:
		return {}


# --- fixtures ---------------------------------------------------------------


func _square_edges() -> Array:
	return PolygonDrawController.edges_from_points(PackedVector2Array(SQUARE))


func _square_rows() -> Array:
	return PolygonDrawController.rows(_square_edges())


## Edge 1 (the east side) is a bi-arc: two circles meeting at an apex off curve_t 0.5.
func _bi_arc_rows() -> Array:
	var rows: Array = _square_rows()
	rows[1] = {
		"start": Vector2(100.0, 0.0),
		"end": Vector2(100.0, 100.0),
		"curve_t": 0.3,
		"bulge_h": 4.0,
	}
	return rows


func _ground(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0.0, z), "normal": Vector3.UP}


func _click(module: Object, x: float, z: float, shift: bool = false, ctrl: bool = false) -> bool:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2(x, z)
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	return bool(module.handle_pointer(event, _ground(x, z)))


func _release(module: Object, x: float, z: float) -> bool:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	event.position = Vector2(x, z)
	return bool(module.handle_pointer(event, _ground(x, z)))


func _move(module: Object, x: float, z: float, shift: bool = false, ctrl: bool = false) -> bool:
	var event := InputEventMouseMotion.new()
	event.position = Vector2(x, z)
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	return bool(module.handle_pointer(event, _ground(x, z)))


func _key_event(code: int) -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	return key


# --- drawing ----------------------------------------------------------------


func test_five_click_area_plus_double_click_is_one_set_edges_record() -> void:
	var fake := FakeCtx.new()
	var module := AreaEditModule.new()
	module.activate(fake)
	var corners: Array[Vector2] = [
		Vector2(0.0, 0.0), Vector2(60.0, 0.0), Vector2(80.0, 40.0),
		Vector2(40.0, 80.0), Vector2(-10.0, 40.0),
	]
	for corner in corners:
		_click(module, corner.x, corner.y)
	check_eq(module.controller.point_count(), 5, "five clicks are five points")
	check_true(module.is_gesture_open(), "the drawing loop is open")
	# Double-click on the last point: one gesture, one record.
	_click(module, -10.0, 40.0)
	_click(module, -10.0, 40.0)
	check_eq(fake.applied.size(), 1, "one set_edges record for the completed gesture")
	check_eq(StringName(str(fake.applied[0]["kind"])), &"set_edges", "the record is set_edges")
	check_eq(module.controller.point_count(), 0, "the loop resets after closing")
	check_false(module.is_gesture_open(), "the gesture finished")
	var edges: Array = fake.plan["edges"]
	check_eq(edges.size(), 5, "five edges reach the plan")
	var polygon := PackedVector2Array()
	for edge in edges:
		polygon.append(edge["start"])
	check_true(Geom2D.signed_area(polygon) > 0.0, "the emitted boundary is CCW")


func test_closing_a_bow_tie_is_refused() -> void:
	var fake := FakeCtx.new()
	var module := AreaEditModule.new()
	module.activate(fake)
	_click(module, 0.0, 0.0)
	_click(module, 40.0, 40.0)
	_click(module, 40.0, 0.0)
	_click(module, 0.0, 40.0)
	check_eq(module.controller.point_count(), 4, "four points are held")
	_click(module, 0.0, 40.0)
	_click(module, 0.0, 40.0)
	check_eq(fake.applied.size(), 0, "a bow-tie never reaches the session")
	check_eq(fake.previews.size(), 0, "a refused close records no preview")
	check_eq(module.controller.point_count(), 4, "the points survive the refusal")
	check_true(module.get_last_refusal().contains("crosses"), "the refusal says why")


func test_backspace_removes_the_last_point() -> void:
	var fake := FakeCtx.new()
	var module := AreaEditModule.new()
	module.activate(fake)
	_click(module, 0.0, 0.0)
	_click(module, 30.0, 0.0)
	_click(module, 30.0, 30.0)
	check_eq(module.controller.point_count(), 3, "three points")
	module.handle_pointer(_key_event(KEY_BACKSPACE), _ground(30.0, 30.0))
	check_eq(module.controller.point_count(), 2, "Backspace removed the last point")
	check_eq(fake.applied.size(), 0, "Backspace writes no record")


func test_shift_disables_snapping() -> void:
	var fake := FakeCtx.new()
	var module := AreaEditModule.new()
	module.activate(fake)
	_click(module, 10.3, 20.7, true)
	check_eq(module.controller.point_count(), 1, "the Shift click placed a point")
	check_almost(module.controller.points[0].x, 10.3, 0.0001, "Shift keeps the raw x")
	check_almost(module.controller.points[0].y, 20.7, 0.0001, "Shift keeps the raw z")
	module.cancel()
	_click(module, 10.3, 20.7)
	check_almost(module.controller.points[0].x, 10.0, 0.0001, "the grid snaps x by default")
	check_almost(module.controller.points[0].y, 21.0, 0.0001, "the grid snaps z by default")


func test_ctrl_constrains_to_45_degree_steps() -> void:
	var fake := FakeCtx.new()
	var module := AreaEditModule.new()
	module.activate(fake)
	_click(module, 0.0, 0.0)
	_click(module, 40.7, 3.1, false, true)
	# Snap runs first (41, 3), then Ctrl projects that onto the 45 degree ray.
	var expected := BoundarySnap.constrain_angle(Vector2(0.0, 0.0), Vector2(41.0, 3.0), 45.0)
	var placed: Vector2 = module.controller.points[1]
	check_almost(placed.distance_to(expected), 0.0, 0.0001, "Ctrl projects onto the 45 degree ray")


# --- area editing -----------------------------------------------------------


func test_insert_then_delete_restores_the_shape() -> void:
	var fake := FakeCtx.new(_square_rows())
	var module := AreaEditModule.new()
	module.activate(fake)
	var original: Array = (fake.plan["edges"] as Array).duplicate(true)
	# A click on the edge handle without dragging inserts a vertex at the apex parameter.
	_click(module, 50.0, 0.0)
	_release(module, 50.0, 0.0)
	check_eq((fake.plan["edges"] as Array).size(), 5, "the insert added one edge")
	check_eq(fake.applied.size(), 1, "the insert is one record")
	check_eq(StringName(str(module.get_selection().get("kind", &""))), &"vertex", "the new vertex is selected")
	module.handle_pointer(_key_event(KEY_DELETE), _ground(50.0, 0.0))
	check_eq((fake.plan["edges"] as Array).size(), 4, "the delete healed the vertex")
	check_eq(fake.applied.size(), 2, "the delete is one more record")
	var restored: Array = fake.plan["edges"]
	for index in 4:
		var got: Dictionary = restored[index]
		var want: Dictionary = original[index]
		check_almost(
			(got["start"] as Vector2).distance_to(want["start"]), 0.0, 0.001,
			"vertex %d restored" % index
		)
		check_almost(float(got["bulge_h"]), float(want["bulge_h"]), 0.001, "edge %d stays straight" % index)


func test_arc_drag_past_the_limit_stops_at_clamp_bulge() -> void:
	var fake := FakeCtx.new(_square_rows())
	var module := AreaEditModule.new()
	module.activate(fake)
	_click(module, 50.0, 0.0)
	_move(module, 50.0, -80.0)
	check_eq(fake.applied.size(), 0, "a live arc drag records no history")
	check_true(fake.previews.size() >= 1, "the drag previews")
	var preview: Dictionary = fake.previews[fake.previews.size() - 1]
	var preview_edges: Array = preview["edges"]
	var context := {"world_rect": GridManager.get_bounds()}
	var clamped := ArcEdgeMath.clamp_bulge(_square_edges(), 0, 80.0, context)
	check_true(bool(clamped["limited"]), "the fixture really is past the limit")
	check_almost(float(preview_edges[0]["bulge_h"]), float(clamped["h"]), 0.0001, "the handle stops at clamp_bulge")
	check_true(not str(module.get_hover().get("cursor_hint", "")).is_empty(), "the hint carries the limit reason")
	_release(module, 50.0, -80.0)
	check_eq(fake.applied.size(), 1, "the release commits one record")
	check_almost(
		float((fake.plan["edges"] as Array)[0]["bulge_h"]), float(clamped["h"]), 0.0001,
		"the committed bulge is the clamped one"
	)


func test_pointer_lifecycle_is_one_record_and_committed_geometry_is_not_repainted() -> void:
	var fake := FakeCtx.new(_square_rows())
	var module := AreaEditModule.new()
	module.activate(fake)
	_click(module, 0.0, 0.0)
	check_true(module.is_gesture_open(), "a vertex press opens the gesture")
	_move(module, 2.0, -2.0)
	_move(module, 4.0, -4.0)
	_move(module, 5.0, -5.0)
	check_eq(fake.applied.size(), 0, "motion records no history")
	check_eq(fake.previews.size(), 3, "each motion previews exactly once")
	_release(module, 5.0, -5.0)
	check_eq(fake.applied.size(), 1, "the release is exactly one history entry")
	check_false(module.is_gesture_open(), "the gesture is closed after the release")
	var previews := fake.previews.size()
	_move(module, 80.0, 20.0)
	check_eq(fake.previews.size(), previews, "hovering committed geometry rebuilds nothing")
	check_eq(fake.applied.size(), 1, "hover never writes the plan")


func test_insert_on_a_bi_arc_remaps_entries_by_world_position() -> void:
	var entry := {
		"id": "entry_1",
		"edge_index": 1,
		"t_along_edge": 0.8,
		"mode": EntryNode.Mode.ROAD,
		"external_kind": "segment",
		"external_id": "seg_9",
	}
	var fake := FakeCtx.new(_bi_arc_rows(), [entry])
	var module := AreaEditModule.new()
	module.activate(fake)
	var old_edges: Array = (fake.plan["edges"] as Array).duplicate(true)
	var anchor := ArcEdgeMath.param_to_point(old_edges, 1, 0.8)
	var target := ArcEdgeMath.param_to_point(old_edges, 1, 0.6)
	_click(module, target.x, target.y)
	_release(module, target.x, target.y)
	check_eq(fake.applied.size(), 1, "the insert and its entry re-anchor are one record")
	check_eq(StringName(str(fake.applied[0]["kind"])), &"set_edges", "the record is set_edges")
	check_true(fake.applied[0]["record"].has("entries"), "the entries ride on the same record")
	var new_edges: Array = fake.plan["edges"]
	check_eq(new_edges.size(), 6, "a bi-arc split off its apex returns three edges plus the apex vertex")
	var entries: Array = fake.plan["entries"]
	check_eq(entries.size(), 1, "the entry survives the split")
	var moved: Dictionary = entries[0]
	check_eq(StringName(str(moved["id"])), &"entry_1", "the entry keeps its id")
	check_eq(StringName(str(moved["external_kind"])), &"segment", "the link kind is untouched")
	var remapped := ArcEdgeMath.param_to_point(
		new_edges, int(moved["edge_index"]), float(moved["t_along_edge"])
	)
	check_almost(remapped.distance_to(anchor), 0.0, 0.01, "the entry keeps its world position")


# --- real session -----------------------------------------------------------


## The same lifecycle through the frozen session seam: `CommunityPlannerSession` loads the
## real modules and routes `handle_pointer` to this step's module, so a passing fake-ctx test
## cannot hide a signature mismatch.
func test_real_session_applies_one_edit_and_hover_does_not_resubmit() -> void:
	var session := CommunityPlannerSession.new()
	session.setup(null)
	session.set_pipeline(FakePipeline.new())
	session.set_active(true)
	check_eq(session.get_step(), &"area", "a fresh session opens on the area step")
	var corners: Array[Vector2] = [
		Vector2(0.0, 0.0), Vector2(80.0, 0.0), Vector2(80.0, 60.0),
		Vector2(40.0, 90.0), Vector2(0.0, 60.0),
	]
	for corner in corners:
		_click(session, corner.x, corner.y)
	_click(session, 0.0, 60.0)
	_click(session, 0.0, 60.0)
	check_eq(session.get_plan().edges.size(), 5, "the real session holds the drawn area")
	check_eq(session.undo_depth(), 1, "one gesture is one history entry")
	var pipeline: FakePipeline = session.get_pipeline() as FakePipeline
	var submits := pipeline.submits.size()
	_move(session, 40.0, 40.0)
	check_eq(pipeline.submits.size(), submits, "hovering committed geometry submits no preview")
	check_eq(session.get_plan().edges.size(), 5, "hovering never writes the plan")
	check_true(session.undo(), "the gesture undoes once")
	check_eq(session.get_plan().edges.size(), 0, "undo restores the pre-gesture plan")
	session.teardown()


# --- real session: one mutation per gesture --------------------------------


func _plan_snapshot(edges: Array, entries: Array = [], zones: Array = []) -> Dictionary:
	return {"edges": edges, "entries": entries, "zones": zones}


## A CCW ring as edge rows, the shape `set_zone.edges` takes.
func _ring_rows(points: PackedVector2Array) -> Array:
	return PolygonDrawController.rows(PolygonDrawController.edges_from_points(points))


func _live_session(plan: Dictionary = {}) -> CommunityPlannerSession:
	var session := CommunityPlannerSession.new()
	var loaded: CommunityPlan = null
	if not plan.is_empty():
		loaded = CommunityPlan.from_snapshot(plan)
	session.setup(null, loaded)
	session.set_pipeline(FakePipeline.new())
	session.set_active(true)
	return session


func test_session_applies_edges_and_entry_reanchor_as_one_undo() -> void:
	var entry := {
		"id": "entry_1",
		"edge_index": 1,
		"t_along_edge": 0.8,
		"mode": EntryNode.Mode.ROAD,
		"external_kind": "segment",
		"external_id": "seg_9",
	}
	var session := _live_session(_plan_snapshot(_bi_arc_rows(), [entry]))
	check_eq(session.undo_depth(), 0, "a loaded plan starts with no history")
	var old_edges: Array = session.get_plan_snapshot()["edges"]
	var anchor := ArcEdgeMath.param_to_point(old_edges, 1, 0.8)
	var target := ArcEdgeMath.param_to_point(old_edges, 1, 0.6)
	_click(session, target.x, target.y)
	_release(session, target.x, target.y)
	check_eq(session.undo_depth(), 1, "the insert and its entry re-anchor are one history entry")
	check_eq(session.get_plan().edges.size(), 6, "the split kept both source circles")
	check_eq(session.get_plan().entries.size(), 1, "the entry survives")
	var moved := session.get_plan().entries[0]
	var remapped := ArcEdgeMath.param_to_point(
		session.get_plan_snapshot()["edges"], moved.edge_index, moved.t_along_edge
	)
	check_almost(remapped.distance_to(anchor), 0.0, 0.01, "the entry keeps its world position")
	check_true(session.undo(), "one undo reverses the completed gesture")
	check_eq(session.get_plan().edges.size(), 4, "the boundary is back after one undo")
	check_almost(session.get_plan().entries[0].t_along_edge, 0.8, 0.0001, "the entry anchor is back")
	session.teardown()


func test_session_applies_a_drawn_zone_and_undo_restores_it() -> void:
	# HUD v2 step gate: a closed boundary with one accepted entry opens Zones.
	var session := _live_session(_plan_snapshot(_square_rows(), [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]))
	check_true(session.request_planner_action(&"select_step", {"step": &"zones"}), "the zones step opens")
	for corner in [Vector2(20.0, 20.0), Vector2(40.0, 20.0), Vector2(40.0, 40.0), Vector2(20.0, 40.0)]:
		_click(session, corner.x, corner.y)
	_click(session, 20.0, 40.0)
	_click(session, 20.0, 40.0)
	var zones := session.get_plan().zones
	check_eq(zones.size(), 1, "the session created the zone")
	var zone: CustomZonePlan = zones[0]
	check_eq(zone.key, &"zone_1", "the zone keeps its plan key")
	check_eq(zone.category, CustomZonePlan.Category.RESIDENTIAL, "the category is applied")
	check_eq(zone.edges.size(), 4, "the zone carries its boundary")
	check_false(zone.params.is_empty(), "the zone carries default parameters")
	check_eq(session.undo_depth(), 1, "drawing a zone is one history entry")
	check_true(session.undo(), "one undo reverses the zone draw")
	check_eq(session.get_plan().zones.size(), 0, "the zone is gone after one undo")
	session.teardown()


func test_session_drags_and_removes_a_zone() -> void:
	var zone_row := {
		"key": "zone_1",
		"category": CustomZonePlan.Category.PARK,
		"edges": PolygonDrawController.rows(
			PolygonDrawController.edges_from_points(
				PackedVector2Array([Vector2(20.0, 20.0), Vector2(40.0, 20.0), Vector2(40.0, 40.0), Vector2(20.0, 40.0)])
			)
		),
		"params": CustomZonePlan.default_params(CustomZonePlan.Category.PARK),
	}
	var session := _live_session(_plan_snapshot(_square_rows(), [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}], [zone_row]))
	check_true(session.request_planner_action(&"select_step", {"step": &"zones"}), "the zones step opens")
	_click(session, 20.0, 20.0)
	_move(session, 25.0, 25.0)
	_release(session, 25.0, 25.0)
	var dragged: CustomZonePlan = session.get_plan().zones[0]
	check_almost((dragged.edges[0].start as Vector2).distance_to(Vector2(25.0, 25.0)), 0.0, 0.001, "the drag reshaped the zone")
	check_eq(session.undo_depth(), 1, "the zone drag is one history entry")
	check_true(session.undo(), "one undo reverses the drag")
	check_almost((session.get_plan().zones[0].edges[0].start as Vector2).distance_to(Vector2(20.0, 20.0)), 0.0, 0.001, "the zone is back")
	_click(session, 30.0, 30.0)
	session.handle_pointer(_key_event(KEY_DELETE), {})
	check_eq(session.get_plan().zones.size(), 0, "Del removed the selected zone")
	check_eq(session.undo_depth(), 1, "the removal is one more history entry")
	check_true(session.undo(), "one undo restores the removed zone")
	check_eq(session.get_plan().zones.size(), 1, "the zone is back after the undo")
	session.teardown()


## Review fix: a structurally valid ring is not enough for a direct `set_zone`. The session
## shares the module's predicates, so a record aimed outside the plan is refused with no
## mutation and no history entry.
func test_direct_set_zone_refuses_a_zone_outside_the_plan() -> void:
	var session := _live_session(_plan_snapshot(_square_rows()))
	var record := {
		"kind": &"set_zone",
		"key": &"zone_1",
		"category": CustomZonePlan.Category.PARK,
		"edges": _ring_rows(PackedVector2Array([
			Vector2(120.0, 120.0), Vector2(150.0, 120.0),
			Vector2(150.0, 150.0), Vector2(120.0, 150.0),
		])),
	}
	check_false(session.apply_edit(record, "Zone"), "a zone outside the plan is refused")
	check_true(session.get_last_refusal().contains("inside"), "the shared refusal says why")
	check_eq(session.get_plan().zones.size(), 0, "nothing was added")
	check_eq(session.undo_depth(), 0, "a refused record records no history")
	session.teardown()


## Review fix: overlap is refused at the session boundary too, and replacing a zone by its own
## key never compares that zone with its previous geometry.
func test_direct_set_zone_refuses_overlap_but_replaces_its_own_key() -> void:
	var existing := {
		"key": "zone_1",
		"category": CustomZonePlan.Category.PARK,
		"edges": _ring_rows(PackedVector2Array([
			Vector2(10.0, 10.0), Vector2(50.0, 10.0),
			Vector2(50.0, 50.0), Vector2(10.0, 50.0),
		])),
		"params": {},
	}
	var session := _live_session(_plan_snapshot(_square_rows(), [], [existing]))
	var overlapping := {
		"kind": &"set_zone",
		"key": &"zone_2",
		"category": CustomZonePlan.Category.RESIDENTIAL,
		"edges": _ring_rows(PackedVector2Array([
			Vector2(30.0, 30.0), Vector2(70.0, 30.0),
			Vector2(70.0, 70.0), Vector2(30.0, 70.0),
		])),
	}
	check_false(session.apply_edit(overlapping, "Zone"), "an overlapping zone is refused")
	check_true(session.get_last_refusal().contains("overlaps"), "the shared refusal says why")
	check_eq(session.get_plan().zones.size(), 1, "the existing zone is untouched")
	check_eq(session.undo_depth(), 0, "the refusal left history alone")
	var replacement := {
		"kind": &"set_zone",
		"key": &"zone_1",
		"category": CustomZonePlan.Category.PARK,
		"edges": _ring_rows(PackedVector2Array([
			Vector2(12.0, 12.0), Vector2(40.0, 12.0),
			Vector2(40.0, 40.0), Vector2(12.0, 40.0),
		])),
	}
	check_true(session.apply_edit(replacement, "Zone"), "a smaller ring on its own key is applied")
	check_eq(session.get_plan().zones.size(), 1, "replacing does not add a second zone")
	check_eq(session.undo_depth(), 1, "the replacement is one history entry")
	check_almost(
		(session.get_plan().zones[0].edges[0].start as Vector2).distance_to(Vector2(12.0, 12.0)),
		0.0, 0.001, "the zone took the new boundary"
	)
	check_true(session.undo(), "one undo restores the old ring")
	check_almost(
		(session.get_plan().zones[0].edges[0].start as Vector2).distance_to(Vector2(10.0, 10.0)),
		0.0, 0.001, "undo is exact"
	)
	session.teardown()


## Review fix: the entries in a combined `set_edges` record are validated against the
## boundary in the same record, before anything is applied. A rejected record changes nothing
## and adds no history entry.
func test_combined_set_edges_refuses_an_entry_off_the_new_boundary_atomically() -> void:
	var entry := {
		"id": "entry_1",
		"edge_index": 1,
		"t_along_edge": 0.8,
		"mode": EntryNode.Mode.ROAD,
		"external_kind": "segment",
		"external_id": "seg_9",
	}
	var session := _live_session(_plan_snapshot(_square_rows(), [entry]))
	var before: Dictionary = session.get_plan_snapshot()
	var off_grid := {
		"kind": &"set_edges",
		"edges": _square_rows(),
		"entries": [entry.duplicate(true)],
	}
	(off_grid["entries"] as Array)[0]["edge_index"] = 9
	check_false(session.apply_edit(off_grid, "Edit"), "an anchor with no edge refuses the record")
	check_true(session.get_last_refusal().contains("edge"), "the refusal names the anchor")
	check_eq(session.undo_depth(), 0, "no history entry was added")
	check_eq(
		(session.get_plan_snapshot()["edges"] as Array).size(),
		(before["edges"] as Array).size(),
		"the boundary did not change"
	)
	check_almost(
		session.get_plan().entries[0].t_along_edge, 0.8, 0.0001, "the entry did not change"
	)
	var bad_t := {
		"kind": &"set_edges",
		"edges": _square_rows(),
		"entries": [entry.duplicate(true)],
	}
	(bad_t["entries"] as Array)[0]["t_along_edge"] = 1.5
	check_false(session.apply_edit(bad_t, "Edit"), "a t outside [0, 1] refuses the record")
	check_eq(session.undo_depth(), 0, "still no history")
	check_almost(
		session.get_plan().entries[0].t_along_edge, 0.8, 0.0001, "still the old anchor"
	)
	var good := {
		"kind": &"set_edges",
		"edges": _square_rows(),
		"entries": [entry.duplicate(true)],
	}
	(good["entries"] as Array)[0]["edge_index"] = 2
	check_true(session.apply_edit(good, "Edit"), "an in-range anchor is applied")
	check_eq(session.get_plan().entries[0].edge_index, 2, "the anchor moved")
	check_eq(session.undo_depth(), 1, "exactly one history entry for the accepted record")
	session.teardown()


func test_empty_initial_plan_draws_a_boundary_and_refuses_a_zone() -> void:
	var session := _live_session()
	check_eq(session.get_plan().edges.size(), 0, "the plan starts with no geometry")
	for corner in [Vector2(0.0, 0.0), Vector2(50.0, 0.0), Vector2(50.0, 50.0)]:
		_click(session, corner.x, corner.y)
	_click(session, 50.0, 50.0)
	_click(session, 50.0, 50.0)
	check_eq(session.get_plan().edges.size(), 3, "the first boundary draws from an empty plan")
	check_eq(session.undo_depth(), 1, "the first boundary is one history entry")
	session.teardown()
	var blank := _live_session()
	var record := {
		"kind": &"set_zone",
		"key": &"zone_1",
		"category": CustomZonePlan.Category.PARK,
		"edges": PolygonDrawController.rows(
			PolygonDrawController.edges_from_points(
				PackedVector2Array([Vector2(1.0, 1.0), Vector2(9.0, 1.0), Vector2(9.0, 9.0)])
			)
		),
	}
	check_false(blank.apply_edit(record, "Zone"), "a zone on an empty plan is refused")
	check_true(blank.get_last_refusal().contains("area"), "the refusal says to close the area first")
	blank.teardown()


# --- access -----------------------------------------------------------------


func test_entry_suggest_finds_a_road_20_m_away_and_ignores_one_50_m_away() -> void:
	var edges := _square_edges()
	var near_context := {
		"road_edges": [{
			"a": Vector2(10.0, -20.0), "b": Vector2(90.0, -20.0),
			"segment_id": &"seg_1", "half_width": 3.5,
		}],
		"paths": [],
	}
	var suggestions := EntrySuggest.suggest(edges, near_context)
	check_eq(suggestions.size(), 1, "a road 20 m away proposes one ghost")
	check_almost(float(suggestions[0]["distance"]), 20.0, 0.2, "the ghost is at the nearest point")
	check_almost((suggestions[0]["point"] as Vector2).y, 0.0, 0.01, "the ghost sits on the perimeter")
	check_eq(int(suggestions[0]["mode"]), EntryNode.Mode.ROAD, "the ghost is a road entry")
	check_eq(StringName(str(suggestions[0]["external_id"])), &"seg_1", "the ghost carries its link")
	var far_context := {
		"road_edges": [{
			"a": Vector2(10.0, -50.0), "b": Vector2(90.0, -50.0),
			"segment_id": &"seg_2", "half_width": 3.5,
		}],
		"paths": [],
	}
	check_eq(EntrySuggest.suggest(edges, far_context).size(), 0, "a road 50 m away proposes nothing")


func test_dragging_an_entry_changes_only_t() -> void:
	var entry := {
		"id": "entry_1",
		"edge_index": 0,
		"t_along_edge": 0.2,
		"mode": EntryNode.Mode.ROAD,
		"external_kind": "segment",
		"external_id": "seg_4",
	}
	var fake := FakeCtx.new(_square_rows(), [entry])
	var module := AccessEditModule.new()
	module.activate(fake)
	_click(module, 20.0, 0.0)
	check_true(module.is_gesture_open(), "pressing the entry starts a drag")
	_move(module, 60.0, 0.0)
	check_eq(fake.previews.size(), 1, "the drag previews once")
	_release(module, 60.0, 0.0)
	check_eq(fake.applied.size(), 1, "the drag commits one record")
	var rows: Array = fake.plan["entries"]
	check_eq(rows.size(), 1, "the entry count is unchanged")
	var moved: Dictionary = rows[0]
	check_eq(StringName(str(moved["id"])), &"entry_1", "the id is unchanged")
	check_eq(int(moved["mode"]), EntryNode.Mode.ROAD, "the mode is unchanged")
	check_eq(StringName(str(moved["external_kind"])), &"segment", "the link kind is unchanged")
	check_eq(StringName(str(moved["external_id"])), &"seg_4", "the link id is unchanged")
	check_eq(int(moved["edge_index"]), 0, "the entry stayed on its edge")
	check_almost(float(moved["t_along_edge"]), 0.6, 0.01, "only t moved")


# --- zones ------------------------------------------------------------------


func test_a_zone_outside_the_boundary_is_refused() -> void:
	var fake := FakeCtx.new(_square_rows())
	var module := ZoneShapeModule.new()
	module.activate(fake)
	_click(module, 20.0, 20.0)
	_click(module, 40.0, 20.0)
	_click(module, 40.0, 40.0)
	check_eq(module.controller.point_count(), 3, "three points inside the area")
	_click(module, 150.0, 50.0)
	check_eq(module.controller.point_count(), 3, "a point outside the boundary is refused")
	check_eq(fake.applied.size(), 0, "nothing reaches the session")
	check_true(module.get_last_refusal().contains("inside"), "the refusal says why")
	_click(module, 20.0, 40.0)
	_click(module, 20.0, 40.0)
	check_eq(fake.applied.size(), 1, "an inside zone commits one record")
	check_eq(StringName(str(fake.applied[0]["kind"])), &"set_zone", "the record is set_zone")
	check_eq((fake.plan["zones"] as Array).size(), 1, "the zone lands")
	var zone: Dictionary = (fake.plan["zones"] as Array)[0]
	check_eq(int(zone["category"]), CustomZonePlan.Category.RESIDENTIAL, "the category is the option's")
	check_eq((zone["edges"] as Array).size(), 4, "the zone carries its geometry")
	check_eq(StringName(str(zone["key"])), &"zone_1", "the zone gets a plan-local key")


func test_overlapping_zones_are_refused() -> void:
	var existing := {
		"key": "zone_1",
		"category": CustomZonePlan.Category.PARK,
		"edges": PolygonDrawController.rows(
			PolygonDrawController.edges_from_points(
				PackedVector2Array([Vector2(10.0, 10.0), Vector2(50.0, 10.0), Vector2(50.0, 50.0), Vector2(10.0, 50.0)])
			)
		),
		"params": {},
	}
	var fake := FakeCtx.new(_square_rows(), [], [existing])
	var module := ZoneShapeModule.new()
	module.activate(fake)
	# Every corner is outside zone_1 (so the first click starts drawing rather than selecting
	# it), but the rectangle spans it: x 1..60 crosses 10..50 and y 20..60 crosses 10..50.
	for corner in [Vector2(60.0, 20.0), Vector2(60.0, 60.0), Vector2(1.0, 60.0), Vector2(1.0, 20.0)]:
		_click(module, corner.x, corner.y)
	_click(module, 1.0, 20.0)
	_click(module, 1.0, 20.0)
	check_eq(fake.applied.size(), 0, "an overlapping zone never reaches the session")
	check_true(module.get_last_refusal().contains("overlaps"), "the refusal says why")
