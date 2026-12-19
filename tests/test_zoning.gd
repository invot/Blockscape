extends "res://tests/TestCase.gd"
## P1.3 zoning: ZoneParcel, ZoneGeom, ParcelManager, the tool, the commands and the
## overlay. skills/04 §7 is the checklist; every assertion here fails if the feature
## is removed. No test touches a real RoadService graph: the stub is the Wave 1 case.


## An edge that carries only the frozen keys still names a segment that knows its
## cross-section (CR-010 calls this the fallback).
class FakeSegment extends Resource:
	var sidewalk_width: float = 0.0
	var total_width: float = 0.0

	func get_sidewalk_width() -> float:
		return sidewalk_width

	func get_total_width() -> float:
		return total_width


## A road lane double: the frontage tool only needs query_edges_in_rect(). It honours
## the rect exactly as RoadNetwork does (curb segment bounds), so a query window too
## small to reach the curb is visible here instead of only in the world.
## A provider for a different info overlay: enabling it must switch zoning off
## through OverlayService's group rule, not through any HUD code.
class FakeInfoOverlay extends RefCounted:
	func get_overlay_group() -> StringName:
		return &"info"

	func get_heatmap() -> Texture2D:
		return null


class FakeRoads extends RefCounted:
	var edges: Array = []
	var segments: Dictionary = {}

	func query_edges_in_rect(rect: Rect2) -> Array:
		var out: Array = []
		for edge in edges:
			var a: Vector2 = edge.get("a", Vector2.ZERO)
			var b: Vector2 = edge.get("b", Vector2.ZERO)
			var box := Rect2(a, Vector2.ZERO).expand(b)
			if box.intersects(rect, true):
				out.append(edge)
		return out

	func get_segment(segment_id: StringName) -> Resource:
		return segments.get(segment_id, null)


var _toasts: Array = []


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	Ids.reset()
	GridManager.reset()
	SelectionService.clear_selection()
	SelectionService.clear_hover()
	if ToolService.get_active_tool() != null:
		ToolService.deactivate()
	_toasts.clear()
	if not EventBus.toast.is_connected(_record_toast):
		EventBus.toast.connect(_record_toast)
	if not EventBus.notice_posted.is_connected(_record_notice):
		EventBus.notice_posted.connect(_record_notice)


func _record_toast(severity: int, message: String) -> void:
	_toasts.append([severity, message])


func _record_notice(notice: Dictionary) -> void:
	_toasts.append([int(notice.get("severity", 0)), str(notice.get("text", ""))])


func _toast_contains(text: String) -> bool:
	for entry in _toasts:
		if String(entry[1]).contains(text):
			return true
	return false


func _make_manager() -> ParcelManager:
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	return manager


func _make_tool(manager: ParcelManager) -> ParcelTool:
	var tool := ParcelTool.new()
	get_tree_root().add_child(tool)
	tool.manager = manager
	return tool


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _parcel(points: PackedVector2Array, zone_value: int = 0, parcel_id: String = "") -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = StringName(parcel_id) if not parcel_id.is_empty() else Ids.next(&"parcel")
	parcel.zone = zone_value as ZoneParcel.Zone
	parcel.assign_polygon(points, 0.0)
	return parcel


func _hit(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0.0, z), "normal": Vector3.UP}


## Screen pixels per metre for the fake pointer positions the tool reads when it tells
## a click from a drag.
const TEST_PIXELS_PER_METRE := 4.0


func _button(pressed: bool, at: Vector2 = Vector2.ZERO) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at * TEST_PIXELS_PER_METRE
	event.global_position = event.position
	return event


func _press(tool: ParcelTool, x: float, z: float) -> bool:
	return tool.handle_pointer(_button(true, Vector2(x, z)), _hit(x, z))


func _move(tool: ParcelTool, x: float, z: float) -> bool:
	var event := InputEventMouseMotion.new()
	event.position = Vector2(x, z) * TEST_PIXELS_PER_METRE
	event.global_position = event.position
	return tool.handle_pointer(event, _hit(x, z))


func _release(tool: ParcelTool, x: float, z: float) -> bool:
	return tool.handle_pointer(_button(false, Vector2(x, z)), _hit(x, z))


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	return event


func _screen_button(at: Vector2, pressed: bool) -> InputEventMouseButton:
	return _button(pressed, at / TEST_PIXELS_PER_METRE)


func _screen_motion(at: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	return event


func _drag(tool: ParcelTool, from: Vector2, to: Vector2) -> bool:
	var consumed := _press(tool, from.x, from.y)
	_move(tool, to.x, to.y)
	return _release(tool, to.x, to.y) or consumed


func _click(tool: ParcelTool, at: Vector2) -> bool:
	var consumed := _press(tool, at.x, at.y)
	return _release(tool, at.x, at.y) or consumed


# --- ZoneParcel -------------------------------------------------------------

func test_zone_parcel_normalises_winding_and_caches_area() -> void:
	_begin()
	var parcel := ZoneParcel.new()
	# Clockwise input: (0,0) -> (0,20) -> (20,20) -> (20,0).
	var clockwise := PackedVector2Array([
		Vector2(0, 0), Vector2(0, 20), Vector2(20, 20), Vector2(20, 0)
	])
	check_true(parcel.assign_polygon(clockwise), "CW square is accepted")
	check_true(Geom2D.signed_area(parcel.get_polygon()) > 0.0, "stored polygon is CCW")
	check_almost(parcel.get_area(), 400.0, 0.001, "cached area")
	check_almost(parcel.area_m2, 400.0, 0.001, "area_m2 field is the cache")
	check_eq(parcel.get_centroid(), Vector2(10, 10), "area-weighted centroid")
	check_almost(parcel.distance_to_boundary(Vector2(10, 10)), 10.0, 0.001, "distance to the nearest edge")
	check_almost(parcel.distance_to_boundary(Vector2(0, 10)), 0.0, 0.001, "boundary point is zero away")


func test_zone_parcel_snaps_and_dedupes() -> void:
	_begin()
	var parcel := ZoneParcel.new()
	var messy := PackedVector2Array([
		Vector2(0.2, 0.2),
		Vector2(10.4, 0.2),
		Vector2(10.4, 0.21), # collapses onto the previous vertex after snapping
		Vector2(10.4, 10.2),
		Vector2(0.2, 10.2),
		Vector2(0.2, 0.2), # explicit closing duplicate
	])
	check_true(parcel.assign_polygon(messy, 1.0), "messy square is accepted")
	check_eq(parcel.get_polygon().size(), 4, "close duplicate and snapped repeat are dropped")
	check_almost(parcel.get_area(), 100.0, 0.001, "10 x 10 after snapping")
	check_eq(parcel.get_polygon()[0], Vector2(0, 0), "vertices snap to the grid increment")


func test_zone_parcel_rejects_bow_tie() -> void:
	_begin()
	var parcel := ZoneParcel.new()
	var bow_tie := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 10), Vector2(10, 0), Vector2(0, 10)
	])
	check_false(parcel.assign_polygon(bow_tie), "bow-tie is refused")
	check_false(parcel.assign_polygon(PackedVector2Array([Vector2.ZERO, Vector2(10, 0)])), "two points are refused")
	check_true(parcel.get_polygon().is_empty(), "a refused assignment leaves the parcel untouched")
	check_true(parcel.assign_polygon(_rect(0, 0, 4, 4)), "a valid square still lands")
	check_almost(parcel.get_area(), 16.0, 0.001, "small but valid area")


func test_to_ccw_is_idempotent() -> void:
	_begin()
	var clockwise := PackedVector2Array([
		Vector2(0, 0), Vector2(0, 10), Vector2(10, 10), Vector2(10, 0)
	])
	var once := Geom2D.to_ccw(clockwise)
	check_true(Geom2D.signed_area(once) > 0.0, "to_ccw makes the area positive")
	check_eq(Geom2D.to_ccw(once), once, "to_ccw is idempotent")
	check_eq(once.size(), clockwise.size(), "no vertex is added or lost")


func test_concave_l_triangulates_upward() -> void:
	_begin()
	var l_shape := PackedVector2Array([
		Vector2(0, 0), Vector2(40, 0), Vector2(40, 20), Vector2(20, 20), Vector2(20, 40), Vector2(0, 40)
	])
	check_almost(Geom2D.signed_area(l_shape), 1200.0, 0.001, "L area")
	var indices := Geom2D.triangulate(l_shape)
	check_eq(indices.size(), 3 * (l_shape.size() - 2), "concave L yields 3 * (n - 2) indices")
	var all_up := true
	for i in range(0, indices.size() - 2, 3):
		var a := l_shape[indices[i]]
		var b := l_shape[indices[i + 1]]
		var c := l_shape[indices[i + 2]]
		var pa := Vector3(a.x, 0.0, a.y)
		var pb := Vector3(b.x, 0.0, b.y)
		var pc := Vector3(c.x, 0.0, c.y)
		if not Geom2D.faces_up(pa, pb, pc):
			all_up = false
	check_true(all_up, "every lifted triangle is visible from above (Geom2D.faces_up)")


# --- frontage geometry ------------------------------------------------------

func test_frontage_area_is_width_times_depth() -> void:
	_begin()
	var poly := ZoneGeom.build_frontage(Vector2(0, 0), Vector2(30, 0), 25.0, 4.0, 40.0, Vector2(15, 10))
	check_false(poly.is_empty(), "30 m edge builds a lot")
	check_almost(ZoneGeom.area(poly), 750.0, 22.5, "30 x 25 within 3 %")
	var box := ZoneGeom.bounds(poly)
	check_almost(box.position.y, 4.0, 0.001, "setback measured from the curb")
	check_almost(box.size.y, 25.0, 0.001, "depth measured from the setback, not the centreline")
	check_almost(box.size.x, 30.0, 0.001, "the whole edge is used when max_width allows")
	check_true(Geom2D.is_simple(poly), "the lot is simple")


func test_frontage_follows_the_cursor_side() -> void:
	_begin()
	var tangent := Vector2(1, 0)
	var left_normal := Vector2(-tangent.y, tangent.x)
	var left := ZoneGeom.build_frontage(Vector2(0, 0), Vector2(30, 0), 20.0, 2.0, 40.0, Vector2(15, 10))
	var right := ZoneGeom.build_frontage(Vector2(0, 0), Vector2(30, 0), 20.0, 2.0, 40.0, Vector2(15, -10))
	check_true(ZoneGeom.centroid(left).dot(left_normal) > 0.0, "cursor left -> lot on the left")
	check_true(ZoneGeom.centroid(right).dot(left_normal) < 0.0, "cursor right -> lot on the right")
	check_true(Geom2D.signed_area(right) > 0.0, "a right-side lot is still CCW")


func test_frontage_clamps_to_max_width() -> void:
	_begin()
	var poly := ZoneGeom.build_frontage(Vector2(0, 0), Vector2(30, 0), 20.0, 0.0, 10.0, Vector2(15, 5))
	check_almost(ZoneGeom.area(poly), 200.0, 6.0, "10 m wide x 20 m deep")
	check_almost(ZoneGeom.bounds(poly).size.x, 10.0, 0.001, "width is clamped")

	var edge_lot := ZoneGeom.build_frontage(Vector2(0, 0), Vector2(30, 0), 20.0, 0.0, 40.0, Vector2(2, 5))
	check_almost(ZoneGeom.area(edge_lot), 340.0, 10.2, "clicking near the end shrinks the lot, never overflows")
	check_almost(ZoneGeom.bounds(edge_lot).position.x, 0.0, 0.001, "the lot stays on the edge")


func test_road_band_cuts_only_the_road_side() -> void:
	_begin()
	var band := ZoneGeom.road_band(Vector2(0, 0), Vector2(30, 0), 5.0, 1)
	check_almost(ZoneGeom.area(band), 150.0, 0.001, "30 m x 5 m band")
	check_almost(ZoneGeom.bounds(band).position.y, -5.0, 0.001, "side +1 puts the asphalt on the -z side")
	check_true(ZoneGeom.road_band(Vector2(0, 0), Vector2(30, 0), 0.0, 1).is_empty(), "no width -> no band")
	check_almost(
		ZoneGeom.bounds(ZoneGeom.road_band(Vector2(0, 0), Vector2(30, 0), 5.0, -1)).position.y,
		0.0,
		0.001,
		"side -1 flips the band"
	)


func test_subtract_refuses_to_swallow_an_enclosed_lot() -> void:
	_begin()
	var big := ZoneGeom.rect_polygon(Rect2(0, 0, 40, 40))
	var island := ZoneGeom.rect_polygon(Rect2(15, 15, 10, 10))
	var pieces := ZoneGeom.subtract([big] as Array[PackedVector2Array], [island] as Array[PackedVector2Array])
	check_true(pieces.is_empty(), "a ring is refused rather than filling the island")

	var touching := ZoneGeom.rect_polygon(Rect2(40, 0, 10, 40))
	var untouched := ZoneGeom.subtract([big] as Array[PackedVector2Array], [touching] as Array[PackedVector2Array])
	check_eq(untouched.size(), 1, "a merely touching cutter does not merge")
	check_almost(ZoneGeom.area(untouched[0]), 1600.0, 0.001, "the original lot is unchanged")


# --- tool: frontage ---------------------------------------------------------

func test_frontage_tool_degrades_with_zero_roads() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.FRONTAGE

	var consumed := _press(tool, 10.0, 10.0)

	check_false(tool.is_armed(), "nothing is armed after a refused frontage")
	check_eq(manager.get_count(), 0, "no lot without a road")
	check_eq(_toasts.size(), 1, "exactly one toast, no error spam")
	check_true(_toast_contains("No road edge"), "the toast explains why")
	check_false(consumed, "an empty click is not reported as consumed")
	_dispose(tool)
	_dispose(manager)


func test_frontage_tool_builds_from_a_road_edge() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	var roads := FakeRoads.new()
	roads.edges = [{"segment_id": &"seg_1", "a": Vector2(0, 0), "b": Vector2(30, 0), "side": 1}]
	tool.road_service = roads
	tool.mode = ParcelTool.Mode.FRONTAGE
	tool.depth = 20.0
	tool.setback = 4.0
	tool.max_width = 40.0
	var before := EconomyManager.get_balance_cents()

	check_true(_press(tool, 15.0, 10.0), "clicking a road edge consumes the click")

	var parcels := manager.get_parcels()
	check_eq(parcels.size(), 1, "one lot from one edge")
	if parcels.is_empty():
		_dispose(tool)
		_dispose(manager)
		return
	check_almost(parcels[0].get_area(), 600.0, 18.0, "30 x 20 within 3 %")
	check_true(parcels[0].get_centroid().y > 0.0, "the lot is on the clicked side")
	check_eq(
		EconomyManager.get_balance_cents(),
		before - ZoneCommand.quote_fee_cents(int(parcels[0].zone), parcels[0].get_area()),
		"the tool charges the quoted fee"
	)
	_dispose(tool)
	_dispose(manager)


## One frontage lot from `edge` with `slider` as the tool's setback. The tool and
## registry are torn down; returns {built, count, inner_y, depth, area}.
func _frontage_lot(edge: Dictionary, slider: float, segments: Dictionary = {}) -> Dictionary:
	var manager := _make_manager()
	var tool := _make_tool(manager)
	var roads := FakeRoads.new()
	roads.edges = [edge]
	roads.segments = segments
	tool.road_service = roads
	tool.mode = ParcelTool.Mode.FRONTAGE
	tool.depth = 20.0
	tool.setback = slider
	tool.max_width = 40.0

	var built := _press(tool, 15.0, 10.0)
	var result := {"built": built, "count": manager.get_count(), "inner_y": INF, "depth": INF, "area": 0.0}
	if manager.get_count() > 0:
		var polygon := manager.get_parcels()[0].get_polygon()
		var box := ZoneGeom.bounds(polygon)
		result["inner_y"] = box.position.y
		result["depth"] = box.size.y
		result["area"] = ZoneGeom.area(polygon)
	_dispose(tool)
	_dispose(manager)
	return result


func test_frontage_setback_defaults_to_the_published_sidewalk() -> void:
	_begin()
	# Slider deliberately 4, edge 6: the published width is the setback, not 4 + 6.
	var edge := {"segment_id": &"seg_1", "a": Vector2(0, 0), "b": Vector2(30, 0), "side": 1, "sidewalk_width": 6.0}
	var lot := _frontage_lot(edge, 4.0)
	check_eq(lot["count"], 1, "one lot from the edge")
	check_almost(lot["inner_y"], 6.0, 0.001, "setback is the published 6 m sidewalk")
	check_almost(lot["depth"], 20.0, 0.001, "depth is measured from the setback")
	check_almost(lot["area"], 600.0, 18.0, "30 x 20 within 3 %")


func test_frontage_setback_honours_a_published_zero() -> void:
	_begin()
	var edge := {"segment_id": &"seg_1", "a": Vector2(0, 0), "b": Vector2(30, 0), "side": 1, "sidewalk_width": 0.0}
	var lot := _frontage_lot(edge, 4.0)
	check_eq(lot["count"], 1, "one lot from the edge")
	check_almost(lot["inner_y"], 0.0, 0.001, "a published 0 means no sidewalk: the lot abuts the curb")


func test_frontage_setback_falls_back_to_the_slider() -> void:
	_begin()
	var edge := {"segment_id": &"seg_1", "a": Vector2(0, 0), "b": Vector2(30, 0), "side": 1}
	var lot := _frontage_lot(edge, 4.0)
	check_eq(lot["count"], 1, "one lot from the edge")
	check_almost(lot["inner_y"], 4.0, 0.001, "no published width and no segment -> the slider's 4 m")
	check_almost(lot["depth"], 20.0, 0.001, "depth is measured from the setback")


func test_frontage_setback_reads_the_segment_when_the_edge_has_no_key() -> void:
	_begin()
	var segment := FakeSegment.new()
	segment.sidewalk_width = 5.0
	var edge := {"segment_id": &"seg_1", "a": Vector2(0, 0), "b": Vector2(30, 0), "side": 1}
	var lot := _frontage_lot(edge, 4.0, {&"seg_1": segment})
	check_eq(lot["count"], 1, "one lot from the edge")
	check_almost(lot["inner_y"], 5.0, 0.001, "the segment's sidewalk width is the edge's published width")


# --- tool: marquee / erase --------------------------------------------------

func test_marquee_clips_overlaps_to_the_union() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MARQUEE

	_drag(tool, Vector2(0, 0), Vector2(20, 20))
	check_eq(manager.get_count(), 1, "first marquee creates a lot")
	check_almost(manager.get_parcels()[0].get_area(), 400.0, 0.01, "20 x 20")

	_drag(tool, Vector2(10, 0), Vector2(30, 20))
	check_eq(manager.get_count(), 2, "the second marquee creates a second lot")
	check_almost(manager.get_parcels()[1].get_area(), 200.0, 0.01, "overlap is clipped away")
	check_almost(manager.get_total_area_m2(), 600.0, 0.02, "total equals the union of both marquees")
	_dispose(tool)
	_dispose(manager)


func test_marquee_refuses_a_tiny_lot() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MARQUEE

	_drag(tool, Vector2(0, 0), Vector2(3, 3))

	check_eq(manager.get_count(), 0, "9 m² is below the 20 m² floor")
	check_true(_toast_contains("too small"), "the refusal names the reason")
	check_eq(CommandStack.get_undo_count(), 0, "a refused lot pushes nothing")
	_dispose(tool)
	_dispose(manager)


func test_marquee_clips_to_district_bounds() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MARQUEE

	_drag(tool, Vector2(180, 0), Vector2(260, 20))

	check_eq(manager.get_count(), 1, "a lot that crosses the edge is clipped, not refused")
	if manager.get_count() > 0:
		check_almost(manager.get_parcels()[0].get_area(), 400.0, 0.5, "only the 20 x 20 inside the district")
		check_lt(ZoneGeom.bounds(manager.get_parcels()[0].get_polygon()).end.x, 200.5, "no vertex beyond x = 200")
	_dispose(tool)
	_dispose(manager)


func test_erase_is_one_command_and_restores_ids() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), 0, "lot_a"))
	manager.add_parcel(_parcel(_rect(30, 0, 20, 20), 0, "lot_b"))
	var before := EconomyManager.get_balance_cents()
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.ERASE

	_drag(tool, Vector2(-5, -5), Vector2(55, 25))

	check_eq(manager.get_count(), 0, "whole lots are removed")
	check_eq(CommandStack.get_undo_count(), 1, "one gesture is one command")
	check_eq(EconomyManager.get_balance_cents(), before + 1_200_000, "two 400 m² lots refund at 1500/m²")

	check_true(CommandStack.undo(), "undo restores the erased lots")
	check_eq(manager.get_count(), 2, "both lots are back")
	check_eq(String(manager.get_parcels()[0].id), "lot_a", "ids survive undo")
	check_eq(String(manager.get_parcels()[1].id), "lot_b", "registration order survives undo")
	check_eq(manager.get_parcel_index(&"lot_a"), 0, "index 0 restored")
	check_eq(EconomyManager.get_balance_cents(), before, "undo re-charges the refund")
	_dispose(tool)
	_dispose(manager)


func test_polygon_mode_closes_with_a_double_click() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.POLYGON
	tool.zone = ZoneParcel.Zone.CIVIC

	for corner in [Vector2(0, 0), Vector2(30, 0), Vector2(30, 30), Vector2(0, 30)]:
		_click(tool, corner)
	check_eq(manager.get_count(), 0, "a draft is not a command yet")
	check_true(tool.is_armed(), "an open polygon disables undo")

	var closing := InputEventMouseButton.new()
	closing.button_index = MOUSE_BUTTON_LEFT
	closing.pressed = true
	closing.double_click = true
	tool.handle_pointer(closing, _hit(15, 15))

	check_eq(manager.get_count(), 1, "a double click closes the polygon")
	check_almost(manager.get_parcels()[0].get_area(), 900.0, 0.01, "30 x 30 lot")
	check_false(tool.is_armed(), "an empty draft is disarmed")
	_dispose(tool)
	_dispose(manager)


func test_deactivate_drops_the_draft_and_the_hover() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), 0, "lot_a"))
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.POLYGON
	_click(tool, Vector2(20, 20))
	_click(tool, Vector2(40, 20))
	check_true(tool.is_armed(), "a polygon draft is live")

	tool.handle_pointer(InputEventMouseMotion.new(), _hit(5.0, 5.0))
	check_eq(String(tool.get("_hovered_id")), "lot_a", "the pointer hovers the lot")
	var hovers: Array[StringName] = []
	tool.hovered_changed.connect(func(id: StringName) -> void: hovers.append(id))

	tool.deactivate()
	check_false(tool.is_armed(), "a tool switch drops the draft")
	check_eq(tool.get_preview_polygon().size(), 0, "and its outline")
	check_true(hovers.has(&""), "the hover is released for the next tool")
	_dispose(tool)
	_dispose(manager)


func test_erase_refuses_when_a_lot_already_vanished() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), 0, "lot_a"))
	manager.add_parcel(_parcel(_rect(30, 0, 20, 20), 0, "lot_b"))
	var before := EconomyManager.get_balance_cents()
	var command := ZoneCommand.erase(manager, manager.get_parcels())
	manager.remove_parcel(&"lot_b")

	check_false(CommandStack.commit(command), "a partial erase is refused, not half-applied")
	check_eq(manager.get_count(), 1, "the remaining lot is untouched")
	check_eq(EconomyManager.get_balance_cents(), before, "no refund for a refused gesture")
	_dispose(manager)


func test_create_snaps_an_unsnapped_parcel_before_snapshotting() -> void:
	_begin()
	GridManager.set_snap_increment(1.0)
	var manager := _make_manager()
	var raw := ZoneParcel.new()
	raw.id = &"lot_raw"
	raw.zone = ZoneParcel.Zone.RESIDENTIAL
	check_true(
		raw.assign_polygon(
			[Vector2(0.4, 0.4), Vector2(20.4, 0.4), Vector2(20.4, 20.4), Vector2(0.4, 20.4)],
			0.0
		),
		"the caller's parcel is deliberately unsnapped"
	)

	var command := ZoneCommand.create(manager, raw)
	check_true(CommandStack.commit(command), "a direct create commits")
	check_eq(manager.get_count(), 1, "the lot is registered")
	if manager.get_count() > 0:
		var stored := manager.get_parcels()[0]
		check_eq(stored.get_polygon()[0], Vector2.ZERO, "the snapshot snapped to the grid before storing")
		check_almost(stored.get_area(), 400.0, 0.01, "and the stored area is the snapped one")
	check_eq(command.cost_cents, -600000, "the fee is quoted from the snapped area")
	_dispose(manager)


# --- commands ---------------------------------------------------------------

func test_create_undo_refunds_the_exact_fee() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MARQUEE
	var start := EconomyManager.get_balance_cents()
	check_eq(ZoneCommand.quote_fee_cents(ZoneParcel.Zone.RESIDENTIAL, 400.0), 600_000, "400 m² at §15/m²")

	_drag(tool, Vector2(0, 0), Vector2(20, 20))
	check_eq(EconomyManager.get_balance_cents(), start - 600_000, "execute charged the fee")

	check_true(CommandStack.undo(), "undo of a create succeeds")
	check_eq(manager.get_count(), 0, "undo removes the parcel")
	check_eq(EconomyManager.get_balance_cents(), start, "undo refunds exactly 600,000 cents")

	check_true(CommandStack.redo(), "redo succeeds")
	check_eq(manager.get_count(), 1, "redo re-creates the parcel")
	check_eq(EconomyManager.get_balance_cents(), start - 600_000, "redo charges it again")
	_dispose(tool)
	_dispose(manager)


func test_undo_and_load_keep_vertices_on_a_grid_change() -> void:
	_begin()
	GridManager.set_snap_increment(0.25)
	var manager := _make_manager()
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MARQUEE
	_drag(tool, Vector2(0.25, 0.25), Vector2(20.25, 20.25))
	check_eq(manager.get_count(), 1, "a 0.25 m marquee commits")
	var drawn := manager.get_parcels()[0].get_polygon().duplicate()

	GridManager.set_snap_increment(1.0)
	check_true(CommandStack.undo(), "undo")
	check_true(CommandStack.redo(), "redo")
	check_eq(manager.get_parcels()[0].get_polygon(), drawn, "redo restores every vertex verbatim")

	var state := manager.save_state()
	_dispose(manager)
	var loaded := _make_manager()
	check_eq(loaded.load_state(state), OK, "load")
	check_eq(loaded.get_parcels()[0].get_polygon(), drawn, "load restores every vertex verbatim")
	_dispose(loaded)
	_dispose(tool)


func test_marquee_over_existing_lots_previews_invalid() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 40, 40), 0, "lot_a"))
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MARQUEE

	_press(tool, 5.0, 5.0)
	_move(tool, 35.0, 35.0)
	check_false(tool.is_preview_valid(), "a marquee inside an existing lot is invalid before release")
	check_true(_toasts.is_empty(), "the red tint does not spam toasts")

	_release(tool, 35.0, 35.0)
	check_eq(manager.get_count(), 1, "release refuses instead of creating anything")
	check_true(_toast_contains("No free land"), "the refusal explains why")
	_dispose(tool)
	_dispose(manager)


func test_marquee_cuts_the_asphalt_when_the_road_publishes_its_width() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	var roads := FakeRoads.new()
	roads.edges = [{"segment_id": &"seg_1", "a": Vector2(0, 0), "b": Vector2(40, 0), "side": 1, "half_width": 5.0}]
	tool.road_service = roads
	tool.mode = ParcelTool.Mode.MARQUEE

	_drag(tool, Vector2(0, -20), Vector2(40, 20))

	check_eq(manager.get_count(), 1, "the marquee commits the largest free piece")
	if manager.get_count() > 0:
		var lot := manager.get_parcels()[0]
		check_almost(lot.get_area(), 800.0, 0.01, "40 x 20 kept, the 5 m asphalt band refused")
		check_almost(ZoneGeom.bounds(lot.get_polygon()).position.y, 0.0, 0.01, "side +1 puts the road on the -z side")
	_dispose(tool)
	_dispose(manager)


func test_a_marquee_inside_the_asphalt_is_refused() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	var roads := FakeRoads.new()
	roads.edges = [{"segment_id": &"seg_1", "a": Vector2(0, 0), "b": Vector2(60, 0), "side": 1, "half_width": 8.0}]
	tool.road_service = roads
	tool.mode = ParcelTool.Mode.MARQUEE

	# 10 x 4 m, wholly inside the 8 m asphalt band and more than the marquee's own
	# size away from the curb: the road query must still reach that curb.
	_drag(tool, Vector2(10, -6), Vector2(20, -2))

	check_eq(manager.get_count(), 0, "no lot may be created on the asphalt")
	check_true(_toast_contains("No free land"), "and the refusal explains why")
	_dispose(tool)
	_dispose(manager)


func test_zone_parcel_accepts_a_concave_l() -> void:
	var parcel := ZoneParcel.new()
	parcel.zone = ZoneParcel.Zone.RESIDENTIAL
	var l := PackedVector2Array([
		Vector2(0, 0), Vector2(40, 0), Vector2(40, 20),
		Vector2(20, 20), Vector2(20, 40), Vector2(0, 40),
	])
	check_true(parcel.assign_polygon(l, 1.0), "a concave L is accepted")
	check_almost(parcel.get_area(), 1200.0, 0.01, "the L's area is exact")
	check_true(Geom2D.is_simple(parcel.get_polygon()), "and the L stays simple")


func test_difference_keeps_a_concave_remainder() -> void:
	var shape := PackedVector2Array([
		Vector2(0, 0), Vector2(60, 0), Vector2(60, 10), Vector2(10, 10),
		Vector2(10, 50), Vector2(60, 50), Vector2(60, 60), Vector2(0, 60),
	])
	var cutter := PackedVector2Array([
		Vector2(50, 0), Vector2(60, 0), Vector2(60, 10), Vector2(50, 10),
	])
	var pieces: Array[PackedVector2Array] = [shape]
	var cutters: Array[PackedVector2Array] = [cutter]
	pieces = ZoneGeom.subtract(pieces, cutters)
	check_eq(pieces.size(), 1, "the remainder of a concave shape survives")
	if pieces.size() > 0:
		check_almost(ZoneGeom.area(pieces[0]), 1500.0, 0.01, "and keeps its area")
		check_almost(ZoneGeom.area(ZoneGeom.clip_to_rect(pieces[0], Rect2(0, 0, 60, 60))), 1500.0, 0.01, "none of it sits under the cutter")


func test_cost_preview_equals_the_charge() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MARQUEE
	var before := EconomyManager.get_balance_cents()

	_press(tool, 0.0, 0.0)
	_move(tool, 20.0, 20.0)
	var preview := tool.get_cost_preview()
	check_eq(int(preview["total_cents"]), -600_000, "preview total uses the command's fee function")
	check_true(bool(preview["affordable"]), "a 400 m² lot is affordable")
	check_eq((preview["items"] as Array).size(), 1, "one row: zone and area, priced by the command's function")

	_release(tool, 20.0, 20.0)
	check_eq(EconomyManager.get_balance_cents(), before + int(preview["total_cents"]), "the charge matches the preview")

	EconomyManager.set_balance_cents(1_000)
	_press(tool, 40.0, 40.0)
	_move(tool, 60.0, 60.0)
	check_false(bool(tool.get_cost_preview()["affordable"]), "an unaffordable lot is flagged")
	tool.cancel()
	_dispose(tool)
	_dispose(manager)


func test_rezone_charges_the_fee_difference() -> void:
	_begin()
	var manager := _make_manager()
	var parcel := _parcel(_rect(0, 0, 20, 20), ZoneParcel.Zone.RESIDENTIAL, "lot_a")
	manager.add_parcel(parcel)
	var before := EconomyManager.get_balance_cents()
	var industrial_fee := ZoneCommand.quote_fee_cents(ZoneParcel.Zone.INDUSTRIAL, 400.0)
	check_eq(industrial_fee, 960_000, "industrial rate is 1.6x")

	var command := RezoneCommand.new(manager, parcel, ZoneParcel.Zone.INDUSTRIAL, 2)
	check_true(CommandStack.commit(command), "a rezone commits")

	check_eq(int(manager.get_parcel(&"lot_a").zone), int(ZoneParcel.Zone.INDUSTRIAL), "zone changed in place")
	check_eq(manager.get_parcel(&"lot_a").density, 2, "density changed")
	check_eq(EconomyManager.get_balance_cents(), before - 360_000, "only the difference is charged")

	check_true(CommandStack.undo(), "rezone undoes")
	check_eq(int(manager.get_parcel(&"lot_a").zone), int(ZoneParcel.Zone.RESIDENTIAL), "zone restored")
	check_eq(manager.get_parcel(&"lot_a").density, 0, "density restored")
	check_eq(EconomyManager.get_balance_cents(), before, "difference refunded exactly")

	var rezone_refused := RezoneCommand.new(manager, parcel, ZoneParcel.Zone.RESIDENTIAL, 0)
	check_false(CommandStack.commit(rezone_refused), "a no-op rezone is refused")
	_dispose(manager)


# --- registry ---------------------------------------------------------------

func test_parcel_at_matches_point_in_polygon() -> void:
	_begin()
	var manager := _make_manager()
	for column in 3:
		for row in 3:
			var index := column * 3 + row
			manager.add_parcel(_parcel(
				_rect(float(column) * 20.0, float(row) * 20.0, 20.0, 20.0),
				ZoneParcel.Zone.RESIDENTIAL,
				"lot_%d" % index
			))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261208
	var hits := 0
	var mismatches := 0
	for i in 200:
		var point := Vector2(rng.randf_range(-5.0, 65.0), rng.randf_range(-5.0, 65.0))
		var found := manager.parcel_at(point)
		var expected: ZoneParcel = null
		for parcel in manager.get_parcels():
			if Geometry2D.is_point_in_polygon(point, parcel.get_polygon()):
				expected = parcel
				break
		if expected == null:
			if found != null:
				mismatches += 1
		else:
			hits += 1
			if found == null or found.id != expected.id:
				mismatches += 1
	check_eq(mismatches, 0, "the 10 m index agrees with is_point_in_polygon on 200 random points")
	check_true(hits > 100, "the sample actually landed inside lots (%d hits)" % hits)
	check_eq(manager.get_zone_at(Vector2(5, 5)), int(ZoneParcel.Zone.RESIDENTIAL), "zone at a point")
	check_eq(manager.get_zone_at(Vector2(-50, -50)), -1, "no zone outside")
	_dispose(manager)


func test_manager_registers_and_survives_zero_roads() -> void:
	_begin()
	var manager := _make_manager()
	check_eq(ServiceLocator.get_service(&"parcels"), manager, "registered under &\"parcels\"")
	check_true(SaveService.has_provider(&"parcels"), "registered as a save provider")
	check_eq(manager.get_count(), 0, "zero roads and zero lots is a valid state")
	check_eq(manager.parcel_at(Vector2.ZERO), null, "no parcel at the origin")
	check_lt(manager.get_total_area_m2(), 0.001, "zero total area")

	manager.add_parcel(_parcel(_rect(0, 0, 10, 10), 0, "lot_a"))
	check_eq(manager.parcel_at(Vector2(5, 5)), manager.get_parcel(&"lot_a"), "the 10 m index finds the lot")

	_dispose(manager)
	check_eq(ServiceLocator.get_service(&"parcels"), null, "unregistered in _exit_tree")
	check_false(SaveService.has_provider(&"parcels"), "save provider unregistered too")


func test_manager_rejects_duplicate_ids() -> void:
	_begin()
	var manager := _make_manager()
	check_true(manager.add_parcel(_parcel(_rect(0, 0, 10, 10), 0, "lot_a")), "first add succeeds")
	check_false(manager.add_parcel(_parcel(_rect(20, 0, 10, 10), 0, "lot_a")), "duplicate id is refused")
	check_eq(manager.get_count(), 1, "the registry is unchanged")
	check_false(manager.add_parcel(null), "null is refused")
	_dispose(manager)


func test_parcels_in_rect_and_intersecting_polygon() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 10, 10), 0, "lot_a"))
	manager.add_parcel(_parcel(_rect(30, 0, 10, 10), 0, "lot_b"))

	check_eq(manager.parcels_in_rect(Rect2(-5, -5, 20, 20)).size(), 1, "one lot in the left rect")
	check_eq(manager.parcels_in_rect(Rect2(-5, -5, 50, 20)).size(), 2, "both lots in the wide rect")
	check_eq(manager.parcels_in_rect(Rect2(12, -5, 10, 20)).size(), 0, "none in the gap")
	check_eq(manager.parcels_in_rect(Rect2(10, -5, 10, 20)).size(), 0, "touching is not intersecting")
	check_eq(
		manager.parcels_intersecting_polygon(_rect(5, 5, 30, 30)).size(),
		2,
		"a polygon spanning both lots hits both"
	)
	check_true(manager.parcels_in_rect(Rect2(0, 0, 0, 0)).is_empty(), "a zero-size rect is empty")
	_dispose(manager)


func test_save_state_round_trip() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), ZoneParcel.Zone.COMMERCIAL, "lot_a"))
	var industrial := _parcel(_rect(30, 0, 10, 10), ZoneParcel.Zone.INDUSTRIAL, "lot_b")
	industrial.density = 2
	manager.add_parcel(industrial)
	var state := manager.save_state()
	var polygon_a := manager.get_parcel(&"lot_a").get_polygon()
	_dispose(manager)

	var loaded := _make_manager()
	check_eq(loaded.load_state(state), OK, "load_state accepts its own save")
	check_eq(loaded.get_count(), 2, "both lots load")
	check_eq(String(loaded.get_parcels()[0].id), "lot_a", "ids survive the round trip")
	check_eq(int(loaded.get_parcel(&"lot_a").zone), int(ZoneParcel.Zone.COMMERCIAL), "zone survives")
	check_eq(loaded.get_parcel(&"lot_b").density, 2, "density survives")
	check_eq(loaded.get_parcel(&"lot_a").get_polygon(), polygon_a, "polygon survives")
	_dispose(loaded)

	var empty := _make_manager()
	check_eq(empty.load_state({}), OK, "a missing section is tolerated")
	check_eq(empty.get_count(), 0, "missing section means empty, not broken")
	_dispose(empty)


# --- overlay ----------------------------------------------------------------

func test_overlay_builds_fill_and_outline_surfaces() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), ZoneParcel.Zone.PARK, "lot_a"))
	var overlay := ZoneOverlayMesh.new()
	overlay.manager = manager
	get_tree_root().add_child(overlay)

	check_eq(overlay.mesh.get_surface_count(), 1, "one fill surface for every parcel")
	var arrays: Array = overlay.mesh.surface_get_arrays(0)
	check_eq(overlay.mesh.surface_get_primitive_type(0), Mesh.PRIMITIVE_TRIANGLES, "fill is triangles")
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	check_almost(vertices[0].y, 0.06, 0.0001, "fill sits at terrain + 0.06 m")
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	check_almost(colors[0].a, 0.16, 0.01, "idle lots use the base alpha (8-bit vertex colour)")

	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var all_up := true
	for i in range(0, indices.size() - 2, 3):
		if not Geom2D.faces_up(vertices[indices[i]], vertices[indices[i + 1]], vertices[indices[i + 2]]):
			all_up = false
	check_true(all_up, "every overlay triangle faces up")
	check_true(indices.size() > 6 and indices.size() % 3 == 0, "the fill is tessellated, not one flat quad")
	var interior := 0
	for vertex in vertices:
		var plan := Vector2(vertex.x, vertex.z)
		if plan.x > 0.01 and plan.x < 19.99 and plan.y > 0.01 and plan.y < 19.99:
			interior += 1
	check_true(interior > 0, "generated vertices sit inside the lot, where the ground is")
	var follows_ground := true
	for vertex in vertices:
		if not is_equal_approx(vertex.y, TerrainService.get_height_at(vertex.x, vertex.z) + 0.06):
			follows_ground = false
	check_true(follows_ground, "every fill vertex samples the terrain, not a corner plane")

	overlay.set_selected(&"lot_a")
	check_eq(overlay.mesh.get_surface_count(), 2, "a second PRIMITIVE_LINES surface draws the outline")
	check_eq(overlay.mesh.surface_get_primitive_type(1), Mesh.PRIMITIVE_LINES, "outline is lines")
	var selected_colors: PackedColorArray = overlay.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	check_almost(selected_colors[0].a, 0.42, 0.01, "the selected lot is highlighted")
	var outline: PackedVector3Array = overlay.mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX]
	check_true(outline.size() > 8, "each edge is stepped so the outline can follow a slope")
	check_almost(outline[0].y, 0.08, 0.0001, "outline sits above the fill")
	var outline_follows := true
	for vertex in outline:
		if not is_equal_approx(vertex.y, TerrainService.get_height_at(vertex.x, vertex.z) + 0.08):
			outline_follows = false
	check_true(outline_follows, "every outline vertex samples the terrain too")

	var preview_instance := overlay.get_node_or_null("PreviewOutline") as MeshInstance3D
	check_true(preview_instance != null, "the tool preview has its own node")
	overlay.set_preview(_rect(-20, -20, 10, 10), false)
	check_eq(overlay.mesh.get_surface_count(), 2, "a preview does not rebuild the parcel mesh")
	check_eq(preview_instance.mesh.get_surface_count(), 1, "the preview draws its own line surface")

	_dispose(overlay)
	_dispose(manager)


func test_a_terrain_edit_moves_the_cached_fill() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), 0, "lot_hill"))
	var hill := [false]
	var overlay := ZoneOverlayMesh.new()
	overlay.manager = manager
	overlay.height_source = func(point: Vector2) -> float:
		if hill[0] and point.distance_to(Vector2(10.0, 10.0)) < 8.0:
			return 6.0
		return 0.0
	get_tree_root().add_child(overlay)
	check_almost(_fill_top(overlay), 0.06, 0.001, "flat ground: the fill sits on the terrain")

	# Sculpt a hill under the lot. The cached geometry still holds the old heights, so
	# the terrain edit signal is what has to throw them away.
	hill[0] = true
	overlay.rebuild_now()
	check_almost(_fill_top(overlay), 0.06, 0.001, "a plain rebuild reuses the sampled cache")
	EventBus.terrain_edited.emit(Rect2(0, 0, 20, 20))
	overlay.rebuild_now()
	check_true(_fill_top(overlay) > 6.0, "a terrain edit re-samples the fill (%.2f m)" % _fill_top(overlay))

	EventBus.terrain_edited.emit(Rect2(400, 400, 10, 10))
	overlay.rebuild_now()
	check_true(_fill_top(overlay) > 6.0, "an edit elsewhere keeps the cached fill")
	_dispose(overlay)
	_dispose(manager)


func _fill_top(overlay: ZoneOverlayMesh) -> float:
	if overlay.mesh == null or overlay.mesh.get_surface_count() == 0:
		return -INF
	var vertices: PackedVector3Array = overlay.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var top := -INF
	for vertex in vertices:
		top = maxf(top, vertex.y)
	return top


func test_overlay_debounces_parcel_changes() -> void:
	_begin()
	var manager := _make_manager()
	var overlay := ZoneOverlayMesh.new()
	overlay.manager = manager
	get_tree_root().add_child(overlay)
	check_eq(overlay.mesh.get_surface_count(), 0, "an empty registry draws nothing")

	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), 0, "lot_a"))
	check_eq(overlay.mesh.get_surface_count(), 0, "not rebuilt inside the 150 ms window")
	overlay._process(0.05)
	check_eq(overlay.mesh.get_surface_count(), 0, "still waiting")
	overlay._process(0.2)
	check_eq(overlay.mesh.get_surface_count(), 1, "the debounce fired")

	manager.remove_parcel(&"lot_a")
	overlay._process(0.2)
	check_eq(overlay.mesh.get_surface_count(), 0, "an emptied registry clears the mesh")
	_dispose(overlay)
	_dispose(manager)


func test_overlay_without_a_registry_is_silent() -> void:
	_begin()
	var overlay := ZoneOverlayMesh.new()
	get_tree_root().add_child(overlay)
	overlay.rebuild_now()
	check_eq(overlay.mesh.get_surface_count(), 0, "no registry, no surfaces")
	check_true(_toasts.is_empty(), "no toast for a missing registry")
	_dispose(overlay)


func test_the_overlay_serves_the_provider_api() -> void:
	_begin()
	var overlay := ZoneOverlayMesh.new()
	get_tree_root().add_child(overlay)
	check_eq(overlay.get_overlay_group(), &"info", "zoning is an info-group overlay")
	check_eq(overlay.get_overlay_label(), "Zoning", "the label the picker and legend show")
	check_eq(overlay.get_heatmap(), null, "the fill is geometry, so there is no heatmap raster")
	check_true(
		overlay.has_method("draw_overlay"),
		"it draws itself, so the legend shows live data instead of 'no data yet'"
	)
	overlay.draw_overlay(null)
	check_true(overlay.is_overlay_active(), "zoning starts on")
	overlay.set_overlay_active(false)
	check_false(overlay.is_overlay_active(), "and follows the toggle")
	_dispose(overlay)


func test_the_root_registers_the_zoning_overlay_and_the_toggle_reaches_the_fill() -> void:
	_begin()
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var manager := root.get_node("%ParcelManager") as ParcelManager
	var overlay := root.get_node("%ZoneOverlay") as ZoneOverlayMesh
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), 0, "lot_overlay"))
	overlay._process(0.2)

	check_true(
		OverlayService.has_provider(ZoneOverlayMesh.OVERLAY_ID),
		"the root registers the zoning overlay with OverlayService"
	)
	check_eq(
		OverlayService.get_provider(ZoneOverlayMesh.OVERLAY_ID),
		overlay,
		"the registered provider is the root's own mesh"
	)
	check_eq(OverlayService.get_group(ZoneOverlayMesh.OVERLAY_ID), &"info", "in the HUD's info group")
	check_eq(OverlayService.get_label(ZoneOverlayMesh.OVERLAY_ID), "Zoning", "labelled Zoning")
	check_true(OverlayService.is_active(ZoneOverlayMesh.OVERLAY_ID), "zoning is on, matching the fills")
	check_eq(overlay.mesh.get_surface_count(), 1, "the active overlay draws the fill")

	OverlayService.set_overlay(ZoneOverlayMesh.OVERLAY_ID, false)
	check_false(overlay.is_overlay_active(), "switching the overlay off reaches the mesh")
	check_eq(overlay.mesh.get_surface_count(), 0, "an inactive zoning layer draws no fill")
	overlay.set_hovered(&"lot_overlay")
	check_eq(
		overlay.mesh.get_surface_count(),
		1,
		"a hover outline still draws while the fill is off (it is pick feedback, not zoning)"
	)
	overlay.set_hovered(&"")

	OverlayService.set_overlay(ZoneOverlayMesh.OVERLAY_ID, true)
	check_true(overlay.is_overlay_active(), "switching it back on reaches the mesh")
	check_eq(overlay.mesh.get_surface_count(), 1, "and the fill comes back")

	# Group exclusivity carries through to the 3D fills: a peer info overlay wins.
	OverlayService.register_provider(&"t_other_info", FakeInfoOverlay.new())
	OverlayService.set_overlay(&"t_other_info", true)
	check_false(overlay.is_overlay_active(), "a peer info overlay switches the zoning fill off")
	check_eq(overlay.mesh.get_surface_count(), 0, "so nothing is drawn")
	OverlayService.set_overlay(&"t_other_info", false)
	OverlayService.unregister_provider(&"t_other_info")
	OverlayService.set_overlay(ZoneOverlayMesh.OVERLAY_ID, true)

	_dispose(root)
	check_false(
		OverlayService.has_provider(ZoneOverlayMesh.OVERLAY_ID),
		"the provider is unregistered when the root leaves"
	)
	check_false(OverlayService.is_active(ZoneOverlayMesh.OVERLAY_ID), "and is no longer active")


func test_a_hover_from_another_source_highlights_the_lot_in_3d() -> void:
	_begin()
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var manager := root.get_node("%ParcelManager") as ParcelManager
	var overlay := root.get_node("%ZoneOverlay") as ZoneOverlayMesh
	var parcel := _parcel(_rect(0, 0, 20, 20), 0, "lot_map")
	manager.add_parcel(parcel)
	overlay._process(0.2)
	check_eq(overlay.mesh.get_surface_count(), 1, "the lot draws its fill")

	# The minimap publishes its pick through SelectionService, never through the lot tool.
	SelectionService.set_hover(parcel)
	check_eq(String(overlay.hovered_id), "lot_map", "a hover from the map reaches the 3D overlay")
	check_eq(overlay.mesh.get_surface_count(), 2, "and draws its hover outline")

	SelectionService.set_hover(null)
	check_eq(String(overlay.hovered_id), "", "a cleared hover clears the 3D outline")
	check_eq(overlay.mesh.get_surface_count(), 1, "the fill stays")

	var stranger := _parcel(_rect(40, 40, 10, 10), 0, "lot_stranger")
	SelectionService.set_hover(stranger)
	check_eq(String(overlay.hovered_id), "", "a lot the registry does not own is not highlighted")
	SelectionService.clear_hover()

	# A building or prop pick on top of the same lot must not switch its outline off:
	# the pointer is still over that lot, so the lot tool's hover wins.
	var tool := root.get_node("%ParcelTool") as ParcelTool
	tool.handle_pointer(InputEventMouseMotion.new(), _hit(10.0, 10.0))
	check_eq(String(overlay.hovered_id), "lot_map", "the lot tool's hover lights the lot")
	var card := BuildingInstance.new()
	card.id = &"bld_card"
	SelectionService.set_hover(card)
	check_eq(String(overlay.hovered_id), "lot_map", "a building pick on the lot keeps the lot outline")
	SelectionService.clear_hover()
	check_eq(String(overlay.hovered_id), "", "clearing the hover clears the outline")

	_dispose(root)


# --- scene root -------------------------------------------------------------

func test_scene_root_wires_registry_overlay_and_tool() -> void:
	_begin()
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	check_true(packed != null, "ParcelRoot.tscn loads")
	if packed == null:
		return
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var manager := root.get_node("%ParcelManager") as ParcelManager
	var overlay := root.get_node("%ZoneOverlay") as ZoneOverlayMesh
	var tool := root.get_node("%ParcelTool") as ParcelTool
	check_true(manager != null, "ParcelManager present")
	check_true(overlay != null, "ZoneOverlayMesh present")
	check_true(tool != null, "ParcelTool present")
	if manager == null or overlay == null or tool == null:
		_dispose(root)
		return

	check_eq(overlay.manager, manager, "overlay wired to the registry")
	check_eq(tool.manager, manager, "tool wired to the registry")
	check_eq(manager.get_count(), 0, "a fresh root has no lots")

	manager.add_parcel(_parcel(_rect(0, 0, 10, 10), 0, "lot_scene"))
	overlay._process(0.2)
	check_eq(overlay.mesh.get_surface_count(), 1, "the overlay follows the registry")

	# ParcelRoot, not the test, connects the tool's hover and preview to the overlay.
	tool.handle_pointer(InputEventMouseMotion.new(), _hit(5.0, 5.0))
	check_eq(String(overlay.hovered_id), "lot_scene", "the tool's hover reaches the overlay")
	check_eq(overlay.mesh.get_surface_count(), 2, "the hovered lot draws its outline")
	_press(tool, 20.0, 20.0)
	_move(tool, 40.0, 40.0)
	check_eq((overlay._preview as PackedVector2Array).size(), 4, "the tool's preview reaches the overlay")
	tool.cancel()
	_dispose(root)

	var reloaded := packed.instantiate()
	get_tree_root().add_child(reloaded)
	var reloaded_manager := reloaded.get_node("%ParcelManager") as ParcelManager
	check_eq(reloaded_manager.get_count(), 0, "a scene reload has no lots (no save system yet)")
	_dispose(reloaded)


func test_parcel_is_inspectable_so_selection_accepts_it() -> void:
	_begin()
	var parcel := _parcel(_rect(0, 0, 20, 20), ZoneParcel.Zone.COMMERCIAL, "lot_a")
	parcel.density = 2

	check_eq(parcel.get_inspect_kind(), &"parcel", "the card labels the kind")
	check_eq(parcel.get_inspect_title(), "Commercial lot", "the title names the zone")
	var rows := parcel.get_inspect_rows()
	check_eq(rows.size(), 3, "zone, area and density")
	if rows.size() >= 3:
		check_eq(String(rows[0].get("value", "")), "Commercial", "zone row")
		check_eq(String(rows[1].get("value", "")), "400 m²", "area row")
		check_eq(String(rows[2].get("value", "")), "High", "density row")

	SelectionService.set_selection(parcel)
	check_eq(SelectionService.get_selected(), parcel, "SelectionService stores a lot")
	SelectionService.clear_selection()
	check_eq(SelectionService.get_selected(), null, "and clears it")


func test_click_selects_the_lot_under_it_instead_of_drawing() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), 0, "lot_a"))
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MARQUEE
	var selected: Array[StringName] = []
	tool.selection_requested.connect(func(id: StringName) -> void: selected.append(id))

	_press(tool, 10.0, 10.0)
	_release(tool, 10.0, 10.0)
	check_eq(manager.get_count(), 1, "a click never creates a lot")
	check_eq(selected.size(), 1, "the click asks for a selection")
	if selected.size() == 1:
		check_eq(String(selected[0]), "lot_a", "of the lot under the pointer")
	check_false(tool.is_armed(), "the click leaves no draft behind")

	_drag(tool, Vector2(30, 0), Vector2(50, 20))
	check_eq(manager.get_count(), 2, "dragging still draws")
	check_eq(selected.size(), 1, "and does not select")

	# A drag under the 20 m² floor can never make a lot, so it selects too: that is the
	# second half of the click rule, next to the few-pixel slip.
	_press(tool, 10.0, 10.0)
	_move(tool, 11.0, 11.0)
	_release(tool, 11.0, 11.0)
	check_eq(manager.get_count(), 2, "a sub-floor drag creates nothing")
	check_eq(selected.size(), 2, "and selects the lot it started on")

	tool.mode = ParcelTool.Mode.ERASE
	var selected_before_erase := selected.size()
	_press(tool, 10.0, 10.0)
	_release(tool, 10.0, 10.0)
	check_eq(manager.get_count(), 2, "a zero-size erase stays a no-op")
	check_eq(selected.size(), selected_before_erase, "erase never selects")

	tool.mode = ParcelTool.Mode.MARQUEE
	var selected_before_bare := selected.size()
	_click(tool, Vector2(60, 60))
	check_eq(selected.size(), selected_before_bare + 1, "a click on bare ground asks to clear")
	if selected.size() > selected_before_bare:
		check_eq(String(selected[selected.size() - 1]), "", "with an empty id")


func test_a_slipped_click_selects_at_the_coarsest_grid() -> void:
	_begin()
	GridManager.set_snap_increment(5.0)
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 40, 40), 0, "lot_coarse"))
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MARQUEE
	var selected: Array[StringName] = []
	tool.selection_requested.connect(func(id: StringName) -> void: selected.append(id))

	# The press snaps to (10, 10) and the release to (15, 15), so the snapped marquee is
	# 25 m² — above the lot floor — while the pointer only slipped about a pixel. It is
	# still a click, and a click at the coarsest legal grid must still select.
	_press(tool, 12.4, 12.4)
	_release(tool, 12.6, 12.6)

	check_eq(manager.get_count(), 1, "the slipped click creates nothing")
	check_eq(selected.size(), 1, "it selects the lot under the press")
	if selected.size() == 1:
		check_eq(String(selected[0]), "lot_coarse", "of the lot the press landed on")
	_dispose(tool)
	_dispose(manager)


func test_hover_and_selection_use_the_real_services() -> void:
	_begin()
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	if packed == null:
		check_true(false, "ParcelRoot.tscn loads")
		return
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var manager := root.get_node("%ParcelManager") as ParcelManager
	var overlay := root.get_node("%ZoneOverlay") as ZoneOverlayMesh
	var tool := root.get_node("%ParcelTool") as ParcelTool
	var parcel := _parcel(_rect(0, 0, 20, 20), ZoneParcel.Zone.INDUSTRIAL, "lot_pick")
	manager.add_parcel(parcel)
	overlay._process(0.2)

	tool.handle_pointer(InputEventMouseMotion.new(), _hit(10.0, 10.0))
	check_eq(SelectionService.get_hovered(), parcel, "hovering a lot stores it in SelectionService")

	_press(tool, 10.0, 10.0)
	_release(tool, 10.0, 10.0)
	check_eq(SelectionService.get_selected(), parcel, "a click selects it through the tool and the root")
	check_eq(String(overlay.selected_id), "lot_pick", "and the overlay highlights it")
	check_eq(overlay.mesh.get_surface_count(), 2, "fill plus the selected outline")

	# The lot's inspector card has no close control, so a click on bare ground has to be
	# the way out of a selection; otherwise picking a lot is a dead end.
	_press(tool, 60.0, 60.0)
	_release(tool, 60.0, 60.0)
	check_eq(SelectionService.get_selected(), null, "a click on bare ground clears the selection")
	check_eq(String(overlay.selected_id), "", "and its outline")

	_press(tool, 10.0, 10.0)
	_release(tool, 10.0, 10.0)
	check_eq(SelectionService.get_selected(), parcel, "the lot can be picked again")
	var doomed: Array[ZoneParcel] = [parcel]
	check_true(CommandStack.commit(ZoneCommand.erase(manager, doomed)), "erase the selected lot")
	check_eq(SelectionService.get_selected(), null, "removing it clears the selection")
	check_eq(String(overlay.selected_id), "", "and the overlay's highlight")
	_dispose(root)


func test_the_input_bridge_activates_the_tool_only_in_community_mode() -> void:
	_begin()
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var tool := root.get_node("%ParcelTool") as ParcelTool
	var previous := GameState.mode
	var key := InputEventKey.new()
	key.keycode = KEY_L
	key.physical_keycode = KEY_L
	key.pressed = true

	GameState.set_mode(GameState.Mode.COMMUNITY)
	root._unhandled_input(key)
	check_eq(ToolService.get_active_tool(), tool, "L activates the lots tool in Community mode")

	ToolService.deactivate()
	GameState.set_mode(GameState.Mode.BUILD)
	root._unhandled_input(key)
	check_eq(ToolService.get_active_tool(), null, "the same key does nothing outside Community mode")

	GameState.set_mode(previous)
	_dispose(root)


func test_the_bridge_draws_and_hovers_without_a_camera() -> void:
	_begin()
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var manager := root.get_node("%ParcelManager") as ParcelManager
	var overlay := root.get_node("%ZoneOverlay") as ZoneOverlayMesh
	var previous := GameState.mode
	GameState.set_mode(GameState.Mode.COMMUNITY)
	var hits := {
		Vector2(100, 100): Vector3(0.0, 0.0, 0.0),
		Vector2(200, 200): Vector3(20.0, 0.0, 20.0),
		Vector2(150, 150): Vector3(10.0, 0.0, 10.0),
	}
	root.ground_picker = func(position: Vector2) -> Dictionary:
		return {
			"hit": hits.has(position),
			"position": hits.get(position, Vector3.ZERO),
			"normal": Vector3.UP,
		}

	root._unhandled_input(_key(KEY_L))
	check_true(ToolService.get_active_tool() != null, "L arms the lots tool")
	root._unhandled_input(_screen_button(Vector2(100, 100), true))
	root._unhandled_input(_screen_button(Vector2(200, 200), false))
	check_eq(manager.get_count(), 1, "press and release through the bridge draw a lot")
	if manager.get_count() == 1:
		check_almost(manager.get_parcels()[0].get_area(), 400.0, 0.01, "the bridge drew 20 x 20 m")
	root._unhandled_input(_screen_motion(Vector2(150, 150)))
	if manager.get_count() == 1:
		check_eq(
			String(overlay.hovered_id),
			String(manager.get_parcels()[0].id),
			"motion through the bridge hovers the lot"
		)

	GameState.set_mode(previous)
	ToolService.deactivate()
	_dispose(root)


func test_the_catalog_entry_arms_the_lots_tool() -> void:
	_begin()
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var tool := root.get_node("%ParcelTool") as ParcelTool
	var previous := GameState.mode

	# The Community > Communities Lots tile reaches this root as EventBus.action_requested;
	# the HUD composes the same id from FlyoutContent.TOOL_ACTION_PREFIX.
	GameState.set_mode(GameState.Mode.COMMUNITY)
	EventBus.action_requested.emit(ParcelRoot.TOOL_ACTION, null)
	check_eq(ToolService.get_active_tool(), tool, "the catalog's Lots entry arms the tool")

	ToolService.deactivate()
	GameState.set_mode(GameState.Mode.BUILD)
	EventBus.action_requested.emit(ParcelRoot.TOOL_ACTION, null)
	check_eq(ToolService.get_active_tool(), null, "and never arms it outside Community mode")

	check_eq(ParcelRoot.TOOL_ACTION, &"tool:parcel", "the id the HUD has to send")
	GameState.set_mode(previous)
	_dispose(root)


func test_leaving_community_mode_drops_the_tool_and_its_highlight() -> void:
	_begin()
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var manager := root.get_node("%ParcelManager") as ParcelManager
	var overlay := root.get_node("%ZoneOverlay") as ZoneOverlayMesh
	var tool := root.get_node("%ParcelTool") as ParcelTool
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), 0, "lot_mode"))
	overlay._process(0.2)

	var previous := GameState.mode
	GameState.set_mode(GameState.Mode.COMMUNITY)
	check_true(ToolService.activate_tool(tool), "the lots tool is active")
	tool.handle_pointer(InputEventMouseMotion.new(), _hit(10.0, 10.0))
	check_eq(String(overlay.hovered_id), "lot_mode", "hovering while in Community mode")

	GameState.set_mode(GameState.Mode.LANDSCAPE)
	check_eq(ToolService.get_active_tool(), null, "leaving Community mode deactivates the tool")
	check_eq(String(overlay.hovered_id), "", "and clears the hover highlight")
	GameState.set_mode(previous)
	_dispose(root)


func test_tool_options_share_the_price() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	var specs := tool.get_option_specs()
	check_eq(specs.size(), 6, "six options: mode, zone, density, depth, setback, max width")

	var by_id: Dictionary = {}
	for option in specs:
		by_id[option.id] = option
	check_eq(by_id[&"mode"].kind, ToolOption.Kind.SELECT, "mode is a select")
	check_eq(by_id[&"mode"].value, int(ParcelTool.Mode.MARQUEE), "marquee is the default mode")
	check_eq(by_id[&"zone"].options.size(), 5, "five zones")
	check_eq(by_id[&"density"].kind, ToolOption.Kind.STEPPER, "density is a stepper")

	tool.set_option(&"mode", "Erase")
	check_eq(int(tool.mode), int(ParcelTool.Mode.ERASE), "a label selects a mode")
	tool.set_option(&"mode", int(ParcelTool.Mode.MARQUEE))
	check_eq(int(tool.mode), int(ParcelTool.Mode.MARQUEE), "an index selects a mode")
	tool.set_option(&"zone", "Industrial")
	check_eq(tool.zone, int(ZoneParcel.Zone.INDUSTRIAL), "a label selects a zone")
	tool.set_option(&"depth", 999.0)
	check_almost(tool.depth, 60.0, 0.001, "depth clamps to its maximum")
	tool.set_option(&"density", 7)
	check_eq(tool.density, 2, "density clamps to 2")
	check_eq(by_id[&"setback"].unit, "m", "widths are in metres")
	_dispose(tool)
	_dispose(manager)


func test_zone_use_gating_matches_the_building_rule() -> void:
	_begin()
	var manager := _make_manager()
	check_true(
		manager.zone_allows_use(int(ZoneParcel.Zone.RESIDENTIAL), &"residential"),
		"a house is allowed on a residential lot"
	)
	check_true(
		manager.zone_allows_use(int(ZoneParcel.Zone.RESIDENTIAL), &"civic"),
		"a residential lot may still take a civic building"
	)
	check_false(
		manager.zone_allows_use(int(ZoneParcel.Zone.RESIDENTIAL), &"industrial"),
		"an industrial shell is refused on a residential lot"
	)
	check_false(
		manager.zone_allows_use(int(ZoneParcel.Zone.PARK), &"commercial"),
		"a park lot takes no shop"
	)
	check_true(manager.zone_allows_use(-1, &"industrial"), "unzoned ground allows any use")
	check_true(manager.zone_allows_use(int(ZoneParcel.Zone.PARK), &""), "an unset use is never vetoed")
	_dispose(manager)


## The tint says "valid" for the free piece, so the price must be the free piece too:
## quoting the raw marquee charged the player for ground an existing lot already owned.
func test_cost_preview_quotes_the_same_land_the_command_zones() -> void:
	_begin()
	var manager := _make_manager()
	var tool := _make_tool(manager)
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), int(ZoneParcel.Zone.RESIDENTIAL), "lot_taken"))
	var balance_before := EconomyManager.get_balance_cents()

	_press(tool, 0.0, 0.0)
	_move(tool, 40.0, 20.0)
	var preview := tool.get_cost_preview()
	var expected := -ZoneCommand.quote_fee_cents(tool.zone, 400.0)
	check_eq(
		int(preview.get("total_cents", 0)),
		expected,
		"the preview quotes the free 20 x 20 m piece only"
	)
	_release(tool, 40.0, 20.0)
	check_eq(manager.get_count(), 2, "the free piece is zoned")
	check_eq(
		balance_before - EconomyManager.get_balance_cents(),
		-expected,
		"the charge is exactly the previewed amount"
	)
	_dispose(tool)
	_dispose(manager)
