class_name ParcelTool
extends ToolBase
## Lot authoring: Marquee / Polygon / Frontage / Erase (skills/04 §3).
##
## One completed shape = one command. The tool never charges money itself: the
## command does, inside execute(), so undo refunds exactly (contract §4).
## Frontage queries RoadService through the facade and degrades to a single toast
## when there is no road lane yet — the Wave 1 zero-road case.
##
## Post-draw editing (BC4.4): Move and Reshape select the lot under the pointer and
## stage a ParcelBoundaryEdit. The live polygon changes only on release, as one
## command; Esc/cancel drops the stage. Reshape grabs the nearest corner or edge
## midpoint; an edge keeps its length and slides.
##
## A community lot belongs to the Community Planner (CP4.3): reshaping or erasing it
## here would desync the committed plan, so the tool refuses, names the community and
## asks for `edit_community` instead.

signal preview_changed(polygon: PackedVector2Array, valid: bool)
signal hovered_changed(parcel_id: StringName)
## A click that never dragged: the lot under it, or an empty id for bare ground (which
## asks the caller to clear). ParcelRoot turns it into the real selection
## (SelectionService), so the tool never talks to selection itself.
signal selection_requested(parcel_id: StringName)

enum Mode { MARQUEE, POLYGON, FRONTAGE, ERASE, MOVE, RESHAPE, STAMP }

const MODE_OPTIONS := ["Marquee", "Polygon", "Frontage", "Erase", "Move", "Reshape", "Stamp"]
## One authority each: the lot floor and the vertex tolerance live in their owners.
const MIN_LOT_AREA := ZoneGeom.MIN_LOT_AREA
const MIN_VERTEX_SPACING := ZoneParcel.MIN_VERTEX_SPACING
const REUSE_VERTEX_DISTANCE := 0.4
## Pointer travel at or below this many screen pixels is a click, not a drag.
const CLICK_DRAG_PIXELS := 4.0
const ROAD_QUERY_RADIUS := 80.0
## The edge query filters by the curb segment's own bounds, so a lot sitting in the
## middle of the asphalt is further from the curb than its own half-size. Reach
## across the widest street (the default profile is ~15.8 m, i.e. ~8 m a side).
const ROAD_QUERY_MARGIN := 30.0
const MIN_RECT_SIDE := 0.5
## Corner/edge handle reach, in metres.
const HANDLE_RADIUS := 1.25
const EDIT_KIND_WHOLE := &"whole"
const EDIT_KIND_VERTEX := &"vertex"
const EDIT_KIND_EDGE := &"edge"

var manager: ParcelManager = null
## Injected by tests; defaults to the RoadService autoload.
var road_service: Object = null

var mode: Mode = Mode.MARQUEE
var zone: int = ZoneParcel.Zone.RESIDENTIAL
var density: int = 0
var depth: float = 20.0
var setback: float = 3.0
var max_width: float = 40.0

var _dragging: bool = false
var _anchor: Vector2 = Vector2.ZERO
var _press_screen: Vector2 = Vector2.ZERO
var _cursor: Vector2 = Vector2.ZERO
var _has_cursor: bool = false
## Shift released the snap for the cursor, and for any corner already set in this draft.
var _cursor_free := false
var _draft_free := false
## The same point before the grid, so a moved lot follows the pointer when freed.
var _cursor_raw := Vector2.ZERO
var _edit_anchor_raw := Vector2.ZERO
var _exact_stamp := false
var _turned := false
var _stamp_key: Array = []
var _stamp_row: Array[PackedVector2Array] = []
var _stamp_error := ""
var _stamp_fee := 0
var _vertices: PackedVector2Array = PackedVector2Array()
var _frontage: PackedVector2Array = PackedVector2Array()
var _hovered_id: StringName = &""
## Staged boundary edit. `_edit_before` is the live outline at press time; the live
## parcel is not touched until the plan commits.
var _edit_id: StringName = &""
var _edit_before: PackedVector2Array = PackedVector2Array()
var _edit_polygon: PackedVector2Array = PackedVector2Array()
var _edit_kind: StringName = &""
var _edit_index: int = -1
var _edit_anchor: Vector2 = Vector2.ZERO
var _edit_revision: int = -1
var _edit_plan: ParcelBoundaryEdit = null


func _init() -> void:
	tool_id = &"parcel"
	display_name = "Lots"
	icon_name = &"ti-square"
	_apply_lot_preset()


func _ready() -> void:
	GridManager.district_changed.connect(_apply_lot_preset)


func _apply_lot_preset() -> void:
	var preset := GridManager.lot_size
	mode = Mode.MARQUEE if preset == Vector2.ZERO else Mode.STAMP
	max_width = preset.x if preset.x > 0 else 40.0
	depth = preset.y if preset.y > 0 else 20.0
	_turned = false
	_exact_stamp = false
	_stamp_key.clear()
	_has_cursor = false


# --- ToolBase ---------------------------------------------------------------

func get_option_specs() -> Array[ToolOption]:
	var specs: Array[ToolOption] = []
	specs.append(_option(&"mode", "Mode", ToolOption.Kind.SELECT, int(mode), 0.0, 0.0, 0.0, PackedStringArray(MODE_OPTIONS), ""))
	specs.append(_option(&"zone", "Zone", ToolOption.Kind.SELECT, zone, 0.0, 0.0, 0.0, PackedStringArray(ZoneParcel.ZONE_NAMES), ""))
	specs.append(_option(&"density", "Density", ToolOption.Kind.STEPPER, density, 0.0, 2.0, 1.0, PackedStringArray(), ""))
	specs.append(_option(&"depth", "Depth", ToolOption.Kind.SLIDER, depth, 5.0, 60.0, 1.0, PackedStringArray(), "m"))
	specs.append(_option(&"setback", "Setback", ToolOption.Kind.SLIDER, setback, 0.0, 12.0, 0.5, PackedStringArray(), "m"))
	specs.append(_option(&"max_width", "Width" if mode == Mode.STAMP else "Max width", ToolOption.Kind.SLIDER, max_width, 5.0, 120.0, 1.0, PackedStringArray(), "m"))
	return specs


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"reset_size":
			if GridManager.lot_size != Vector2.ZERO:
				max_width = GridManager.lot_size.x
				depth = GridManager.lot_size.y
				_turned = false
		&"mode":
			var next := _option_index(value, MODE_OPTIONS, int(mode))
			if next != int(mode):
				_clear_edit()
				_clear_draft()
				mode = next as Mode
				_emit_preview()
		&"zone":
			zone = clampi(_option_index(value, ZoneParcel.ZONE_NAMES, zone), 0, ZoneParcel.Zone.size() - 1)
		&"density":
			density = clampi(int(value), 0, 2)
		&"depth":
			depth = clampf(float(value), 5.0, 60.0)
		&"setback":
			setback = clampf(float(value), 0.0, 12.0)
		&"max_width":
			max_width = clampf(float(value), 5.0, 120.0)
	if mode in [Mode.FRONTAGE, Mode.STAMP]:
		_refresh_draft()


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if mode == Mode.STAMP and event is InputEventMouse and not _dragging:
		_exact_stamp = (event as InputEventMouse).alt_pressed or bool(ground_hit.get("snap_free", false))
	if event is InputEventMouseMotion:
		if not _read_hit(ground_hit) and mode == Mode.STAMP:
			_has_cursor = false
		if _dragging or mode in [Mode.POLYGON, Mode.FRONTAGE, Mode.STAMP]:
			_refresh_draft()
			return _dragging or not _vertices.is_empty()
		_emit_hover()
		return false

	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if button.pressed:
			return _on_press(button, ground_hit)
		return _on_release(ground_hit, button.position)

	if event is InputEventKey:
		var key := event as InputEventKey
		if mode == Mode.STAMP and not _dragging and not key.echo:
			if key.keycode == KEY_ALT:
				_exact_stamp = key.pressed
				_emit_preview()
				return true
			if key.pressed and key.keycode == KEY_R and not key.ctrl_pressed:
				_turned = not _turned
				_emit_preview()
				return true
		if key.pressed and not key.echo:
			if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
				return commit()
			if key.keycode == KEY_BACKSPACE:
				return remove_last_vertex()
		return false

	return false


## Same numbers the command will charge: one fee function, two consumers.
func get_cost_preview() -> Dictionary:
	if mode == Mode.STAMP:
		_update_stamps()
		var label := "Click for one lot or drag a row"
		if not _stamp_row.is_empty():
			var first := _stamp_row[0]
			var count := _stamp_row.size()
			label = "%d %s · %.1f × %.1f m" % [count, "lot" if count == 1 else "lots",
				first[0].distance_to(first[1]), first[1].distance_to(first[2])]
		return {"items": [{"label": label, "cents": -_stamp_fee}], "total_cents": -_stamp_fee,
			"affordable": EconomyManager.can_afford(_stamp_fee), "valid": is_preview_valid(),
			"reason": _stamp_error, "lot_count": _stamp_row.size()}
	if _is_edit_mode():
		return _edit_cost_preview()
	var shape := get_preview_polygon()
	if mode == Mode.ERASE:
		var affected := _parcels_in(shape)
		var refund := 0
		var erase_area := 0.0
		var editable := 0
		var planner_lots := 0
		for parcel in affected:
			# A planner lot is refused on commit, so it must not advertise a refund the
			# player will never get: the preview shows the same numbers the command does.
			if parcel.is_community_lot() and (parcel.lot_key != &"" or not _manager().enforce_communities):
				planner_lots += 1
				continue
			editable += 1
			erase_area += parcel.get_area()
			refund += ZoneCommand.quote_fee_cents(int(parcel.zone), parcel.get_area())
		var items: Array[Dictionary] = [
			{"label": "Erase %d lot(s) · %.0f m²" % [editable, erase_area], "cents": refund},
		]
		if planner_lots > 0:
			items.append({
				"label": "%d community lot(s) stay with the planner" % planner_lots,
				"cents": 0,
			})
		return {"items": items, "total_cents": refund, "affordable": true}
	# Quote the land the command will actually zone: the marquee after clipping to the
	# district and subtracting existing lots and road bands. Using the raw shape quoted
	# asphalt and taken lot area the command never charges for.
	var piece: PackedVector2Array = _free_lot(shape).get("piece", PackedVector2Array())
	var area := ZoneGeom.area(piece)
	var fee := ZoneCommand.quote_fee_cents(zone, area)
	return {
		"items": [
			{"label": "Zone %s · %.0f m²" % [ZoneParcel.zone_name(zone), area], "cents": -fee},
		],
		"total_cents": -fee,
		"affordable": EconomyManager.can_afford(fee),
	}


func commit() -> bool:
	if _is_edit_mode():
		return _commit_edit()
	match mode:
		Mode.STAMP:
			if not _has_cursor:
				return false
			var placed := _place_stamps()
			_dragging = false
			_emit_preview()
			return placed
		Mode.MARQUEE, Mode.ERASE:
			var raw := _rect_from(_anchor, _cursor)
			if raw.is_empty():
				return false
			var ok := _erase_in_polygon(raw) if mode == Mode.ERASE else _create_lot(raw)
			_clear_draft()
			return ok
		Mode.POLYGON:
			if _vertices.size() < 3:
				_notify("A lot needs at least three corners. Add another corner.", 1, _focus_of(_vertices))
				return false
			var created := _create_lot(_vertices)
			if created:
				_clear_draft()
			return created
		Mode.FRONTAGE:
			if not _has_cursor:
				return false
			return _create_frontage(_cursor)
	return false


func cancel() -> void:
	_has_cursor = false
	_clear_edit()
	_clear_draft()


## ToolService calls this when another tool takes over. A draft and its outline must
## not survive the switch, and the hover must not linger on the next tool's canvas.
func deactivate() -> void:
	_has_cursor = false
	_clear_edit()
	_clear_draft()
	_emit_hover()


## True while a stroke or a polygon draft is live: Ctrl+Z is ignored (skills/11 §8).
## A frontage hover is only a preview, not a stroke.
func is_armed() -> bool:
	return _dragging or not _vertices.is_empty()


# --- preview ----------------------------------------------------------------

func get_preview_polygon() -> PackedVector2Array:
	if _is_edit_mode():
		return _edit_polygon.duplicate() if _dragging else PackedVector2Array()
	match mode:
		Mode.STAMP:
			_update_stamps()
			return _stamp_row[0].duplicate() if not _stamp_row.is_empty() else PackedVector2Array()
		Mode.MARQUEE, Mode.ERASE:
			if not _dragging:
				return PackedVector2Array()
			return _rect_from(_anchor, _cursor)
		Mode.POLYGON:
			if _vertices.size() < 2:
				return _vertices.duplicate()
			var outline := _vertices.duplicate()
			if _has_cursor and outline[outline.size() - 1].distance_to(_cursor) > MIN_VERTEX_SPACING:
				outline.append(_cursor)
			return outline
		Mode.FRONTAGE:
			return _frontage.duplicate()
	return PackedVector2Array()


func is_preview_valid() -> bool:
	if mode == Mode.STAMP:
		_update_stamps()
		return not _stamp_row.is_empty() and _stamp_error.is_empty() and EconomyManager.can_afford(_stamp_fee)
	if _is_edit_mode():
		return _dragging and _edit_plan != null and _edit_plan.is_valid()
	var shape := get_preview_polygon()
	if mode == Mode.ERASE:
		if shape.size() < 3:
			return false
		return not _parcels_in(shape).is_empty()
	if shape.size() < 3:
		return false
	if not ZoneGeom.is_valid_lot(shape, MIN_LOT_AREA):
		return false
	if not GridManager.is_in_bounds(ZoneGeom.centroid(shape)):
		return false
	# The tint must tell the truth: a marquee that only covers existing lots or
	# asphalt has no free piece and is invalid before release, not after.
	var piece: PackedVector2Array = _free_lot(shape).get("piece", PackedVector2Array())
	return ZoneGeom.is_valid_lot(piece, MIN_LOT_AREA)


func remove_last_vertex() -> bool:
	if mode != Mode.POLYGON or _vertices.is_empty():
		return false
	_vertices.remove_at(_vertices.size() - 1)
	_emit_preview()
	return true


# --- pointer internals ------------------------------------------------------

func _on_press(event: InputEventMouseButton, ground_hit: Dictionary) -> bool:
	if not _read_hit(ground_hit):
		return false
	# Every gesture records its screen origin here: Marquee and the edit modes both
	# need a pixel test on release to tell a click from a drag.
	_press_screen = event.position

	match mode:
		Mode.STAMP:
			_anchor = _cursor
			_dragging = true
			_emit_preview()
			return true
		Mode.MARQUEE, Mode.ERASE:
			_dragging = true
			_anchor = _cursor
			_draft_free = _cursor_free
			_press_screen = event.position
			_emit_preview()
			return true
		Mode.POLYGON:
			if event.double_click and _vertices.size() >= 3:
				return commit()
			if not _vertices.is_empty() and _vertices[0].distance_to(_cursor) <= REUSE_VERTEX_DISTANCE:
				if _vertices.size() >= 3:
					return commit()
				return true
			if not _vertices.is_empty() and _vertices[_vertices.size() - 1].distance_to(_cursor) <= MIN_VERTEX_SPACING:
				return true
			_vertices.append(_cursor)
			_draft_free = _draft_free or _cursor_free
			_emit_preview()
			return true
		Mode.FRONTAGE:
			return _create_frontage(_cursor)
		Mode.MOVE, Mode.RESHAPE:
			return _on_edit_press()
	return false


func _on_release(ground_hit: Dictionary, screen_position: Vector2) -> bool:
	if _is_edit_mode():
		return _on_edit_release(ground_hit, screen_position)
	if not _dragging:
		return false
	if mode == Mode.STAMP:
		if _read_hit(ground_hit):
			commit()
		else:
			cancel()
		return true
	# The release carries the stroke's final ground point; without this a pointer-up
	# that lands before the next motion closes the marquee at a stale corner.
	_read_hit(ground_hit)
	# A click, not a drag: the pointer slipped a few pixels, or the marquee could never
	# become a lot (empty, or under the 20 m² floor). The pixel test keeps a click a
	# click at any zoom and at the 5 m grid, where a one-pixel slip across a cell line
	# snaps into a 25 m² rectangle; the floor test keeps a tiny drag on a lot a select.
	# Marquee only, and erase never selects: a click there must not change meaning.
	if mode == Mode.MARQUEE:
		var marquee := _rect_from(_anchor, _cursor)
		var slipped := _press_screen.distance_to(screen_position) <= CLICK_DRAG_PIXELS
		if slipped or marquee.is_empty() or ZoneGeom.area(marquee) < MIN_LOT_AREA:
			var parcel := _parcel_at(_anchor)
			if parcel != null:
				_clear_draft()
				selection_requested.emit(parcel.id)
				return true
			if slipped or marquee.is_empty():
				# A click on bare ground asks for nothing, so a lot picked earlier is
				# dismissible. A tiny *drag* still falls through: it is an authoring
				# attempt and commit() explains why it was refused.
				_clear_draft()
				selection_requested.emit(&"")
				return true
	return commit()


func _read_hit(ground_hit: Dictionary) -> bool:
	if ground_hit.is_empty() or not bool(ground_hit.get("hit", false)):
		return false
	var position: Variant = ground_hit.get("position")
	if not (position is Vector3):
		return false
	var point: Vector3 = position
	var plan := Vector2(point.x, point.z)
	_cursor_free = bool(ground_hit.get("snap_free", false))
	_cursor_raw = plan
	_cursor = GridManager.clamp_to_bounds(plan if _cursor_free else GridManager.snap_position(plan))
	_has_cursor = true
	return true


## The grid a new outline is cleaned with. A corner set with Shift must stay where the
## preview showed it, so such a draft is not rounded again on commit.
func _outline_step() -> float:
	return 0.0 if _draft_free or _cursor_free else GridManager.grid_snap_increment


## How far a held lot or edge has moved. Freed, it is measured from the pointer's own
## press point: from the snapped one it would jump by up to half a cell.
func _edit_travel() -> Vector2:
	return _cursor_raw - _edit_anchor_raw if _cursor_free else _cursor - _edit_anchor


func _refresh_draft() -> void:
	if _is_edit_mode():
		if _dragging:
			_refresh_edit()
		_emit_hover()
		return
	if mode == Mode.FRONTAGE and _has_cursor:
		_frontage = _build_frontage(_cursor)
	elif mode != Mode.FRONTAGE:
		_frontage = PackedVector2Array()
	_emit_preview()
	_emit_hover()


func _emit_preview() -> void:
	preview_changed.emit(get_preview_polygon(), is_preview_valid())


func _emit_hover() -> void:
	var next: StringName = &""
	if _has_cursor:
		var registry := _manager()
		if registry != null:
			var parcel := registry.parcel_at(_cursor)
			if parcel != null:
				next = parcel.id
	if next == _hovered_id:
		return
	_hovered_id = next
	hovered_changed.emit(_hovered_id)


func _clear_draft() -> void:
	_dragging = false
	_draft_free = false
	_anchor = Vector2.ZERO
	_vertices = PackedVector2Array()
	_frontage = PackedVector2Array()
	_emit_preview()


# --- commands ---------------------------------------------------------------

## The clip chain the live tint and the commit share, so they cannot disagree.
## Returns {"clipped": bool, "piece": PackedVector2Array}.
func _free_lot(raw: PackedVector2Array) -> Dictionary:
	var cleaned := ZoneGeom.sanitize(raw, _outline_step())
	var clipped := ZoneGeom.clip_to_rect(cleaned, GridManager.get_bounds())
	if clipped.is_empty():
		return {"clipped": false, "piece": PackedVector2Array()}
	var pieces: Array[PackedVector2Array] = [clipped]
	# Lots exist only inside a zoned community (user decision 2026-12-10).
	var registry := _manager()
	if registry != null and registry.enforce_communities:
		pieces = registry.clip_to_communities(clipped)
		if pieces.is_empty():
			return {"clipped": true, "piece": PackedVector2Array(), "outside_community": true}
	pieces = ZoneGeom.subtract(pieces, _nearby_polygons(clipped))
	pieces = ZoneGeom.subtract(pieces, _road_bands(clipped))
	return {"clipped": true, "piece": ZoneGeom.largest(pieces)}


## A revision change invalidates an idle preview too, e.g. after undo.
func _update_stamps() -> void:
	var registry := _manager()
	var service := _road_service()
	var roads := int(service.call("get_revision")) if service != null and service.has_method("get_revision") else -1
	var key := [_cursor, _has_cursor, _dragging, _anchor, _exact_stamp, _turned, max_width,
		depth, zone, registry, _manager_revision(), roads, GridManager.get_bounds()]
	if _stamp_key == key:
		return
	_stamp_key = key
	_stamp_row.clear()
	_stamp_error = ""
	_stamp_fee = 0
	if not _has_cursor or registry == null:
		return
	var size := Vector2(depth, max_width) if _turned else Vector2(max_width, depth)
	var start := _anchor if _dragging else _cursor
	var shapes := LotStampLayout.new().layout(start, _cursor - start, size, _exact_stamp, registry, service)
	for shape in shapes:
		var reason := _stamp_obstacle(shape, registry)
		if not reason.is_empty():
			if _stamp_row.is_empty():
				_stamp_row.append(shape)
				_stamp_error = reason
			break
		_stamp_row.append(shape)
		_stamp_fee += ZoneCommand.quote_fee_cents(zone, ZoneGeom.area(shape))


func get_stamp_row() -> Array[PackedVector2Array]:
	if mode != Mode.STAMP:
		return []
	_update_stamps()
	return _stamp_row.duplicate()


func _stamp_obstacle(shape: PackedVector2Array, registry: ParcelManager) -> String:
	for vertex in shape:
		if not GridManager.is_in_bounds(vertex):
			return "This spot is outside the map. Move the lot inside the district."
	if not registry.is_inside_communities(shape):
		return "Lots must be inside a community. Move the lot into one, or draw a community first."
	if not _parcels_in(shape).is_empty():
		return "This spot already has a lot. Try the next open space."
	if not _road_bands(shape).is_empty():
		return "Lots can't overlap a street. Move the lot off the road."
	if not ZoneGeom.is_valid_lot(shape, MIN_LOT_AREA):
		return "This lot is too small. Increase the lot size or drag a larger area."
	return ""


func _place_stamps() -> bool:
	if not is_preview_valid():
		var text := _stamp_error if not _stamp_error.is_empty() else "This row can't be placed here. Try a shorter row or a smaller lot."
		var focus := _focus_of(_stamp_row[0]) if not _stamp_row.is_empty() else _focus_at(_cursor)
		_notify(text, 1, focus)
		return false
	var parcels: Array[ZoneParcel] = []
	for shape in _stamp_row:
		var parcel := ZoneParcel.new()
		parcel.id = Ids.next(&"parcel")
		parcel.zone = zone as ZoneParcel.Zone
		parcel.density = density
		if not parcel.assign_polygon(shape, 0.0):
			return false
		parcels.append(parcel)
	return CommandStack.commit(ZoneCommand.fitted_row(_manager(), parcels))


func _create_lot(raw: PackedVector2Array) -> bool:
	var registry := _manager()
	if registry == null:
		push_warning("ParcelTool: no parcel manager is available.")
		_notify("That tool isn't available in this game.", 1, _focus_of(raw))
		return false

	var free := _free_lot(raw)
	var best: PackedVector2Array = free.get("piece", PackedVector2Array())
	if best.size() < 3:
		if bool(free.get("outside_community", false)):
			_notify("Lots must be inside a community. Draw one in Community mode first.", 1, _focus_of(raw))
		elif bool(free.get("clipped", false)):
			_notify("No free land there. Lots can't overlap a road or another lot. Try a clear spot.", 1, _focus_of(raw))
		else:
			_notify("This lot is too small. Drag a larger area.", 1, _focus_of(raw))
		return false
	if not ZoneGeom.is_valid_lot(best, MIN_LOT_AREA):
		_notify("This lot is too small. Drag a larger area.", 1, _focus_of(raw))
		return false

	var parcel := ZoneParcel.new()
	parcel.id = Ids.next(&"parcel")
	parcel.zone = zone as ZoneParcel.Zone
	parcel.density = density
	if not parcel.assign_polygon(best, _outline_step()):
		_notify("This lot is too small. Drag a larger area.", 1, _focus_of(raw))
		return false
	if _outline_step() <= 0.0:
		# create() rounds to the grid once more; the fitted command keeps the outline.
		var exact: Array[ZoneParcel] = [parcel]
		return CommandStack.commit(ZoneCommand.fitted_row(registry, exact))
	return CommandStack.commit(ZoneCommand.create(registry, parcel))


func _erase_in_polygon(shape: PackedVector2Array) -> bool:
	var registry := _manager()
	if registry == null:
		return false
	var affected := _parcels_in(shape)
	if affected.is_empty():
		_notify("There are no lots there. Drag over a lot to remove it.", 1, _focus_of(shape))
		return false
	# All or nothing: one community lot under the marquee refuses the whole erase, so
	# the planner's lots never disappear half-erased.
	for parcel in affected:
		if _refuse_community_lot(parcel):
			return false
	return CommandStack.commit(ZoneCommand.erase(registry, affected))


func _create_frontage(cursor: Vector2) -> bool:
	var shape := _build_frontage(cursor)
	if shape.is_empty():
		# Nothing to front: drop the old outline instead of showing a lot that is
		# no longer under the cursor.
		_frontage = PackedVector2Array()
		_emit_preview()
		_notify("No road edge here. Point at the curb of a road.", 1, _focus_at(cursor))
		return false
	var created := _create_lot(shape)
	if created:
		_clear_draft()
	return created


func _build_frontage(cursor: Vector2) -> PackedVector2Array:
	var service := _road_service()
	if service == null or not service.has_method("query_edges_in_rect"):
		return PackedVector2Array()
	var radius := Vector2(ROAD_QUERY_RADIUS, ROAD_QUERY_RADIUS)
	var edges: Array = service.call("query_edges_in_rect", Rect2(cursor - radius, radius * 2.0))
	if edges.is_empty():
		return PackedVector2Array()

	var best: Dictionary = {}
	var best_distance := INF
	for raw in edges:
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var a: Variant = edge.get("a")
		var b: Variant = edge.get("b")
		if not (a is Vector2) or not (b is Vector2):
			continue
		var point_a: Vector2 = a
		var point_b: Vector2 = b
		if point_a.distance_to(point_b) < 0.05:
			continue
		var closest := Geometry2D.get_closest_point_to_segment(cursor, point_a, point_b)
		var distance := cursor.distance_to(closest)
		if distance < best_distance:
			best_distance = distance
			best = edge
	if best.is_empty() or best_distance > ROAD_QUERY_RADIUS:
		return PackedVector2Array()

	var edge_a: Vector2 = best.get("a")
	var edge_b: Vector2 = best.get("b")
	return ZoneGeom.build_frontage(edge_a, edge_b, depth, _frontage_setback(best), max_width, cursor)


## The setback is the road's own sidewalk width when the edge publishes one (CR-010),
## otherwise the tool's slider: replacement, not addition, so it is never counted twice.
func _frontage_setback(edge: Dictionary) -> float:
	var published: Variant = edge.get("sidewalk_width")
	if published != null:
		return maxf(float(published), 0.0)
	# Same fallback chain as _edge_half_width: an edge that carries only the frozen
	# keys may still own a segment resource that knows its sidewalk width (CR-010).
	var from_segment := _segment_width(edge, &"get_sidewalk_width")
	return from_segment if from_segment >= 0.0 else setback



# --- boundary editing (Move / Reshape) --------------------------------------

func _is_edit_mode() -> bool:
	return mode == Mode.MOVE or mode == Mode.RESHAPE


## Click semantics in the edit modes: pick the lot under the pointer (or keep the
## selected one), then arm one handle. A click with no lot clears the selection.
func _on_edit_press() -> bool:
	var registry := _manager()
	if registry == null:
		return false
	var target := _edit_target(registry)
	var picked := registry.parcel_at(_cursor)
	if picked == null and target != null and _near_outline(target.get_polygon(), _cursor):
		picked = target
	if picked == null:
		_clear_edit()
		selection_requested.emit(&"")
		return true
	if _refuse_community_lot(picked):
		_clear_edit()
		return true
	# Every gesture starts from the live outline: an undo can put the lot back while
	# this tool still holds the previous target.
	var switched := target == null or target.id != picked.id
	_edit_id = picked.id
	_edit_before = picked.get_polygon()
	_edit_revision = registry.get_revision()
	if switched:
		selection_requested.emit(picked.id)
	if mode == Mode.MOVE:
		_start_edit_drag(EDIT_KIND_WHOLE, -1)
		return true
	var handle := _handle_at(_cursor)
	if handle.is_empty():
		# The click selected the lot; nothing is under a handle yet.
		_emit_preview()
		return true
	_start_edit_drag(StringName(handle.get("kind", EDIT_KIND_VERTEX)), int(handle.get("index", -1)))
	return true


## A handle can sit on the boundary, where Geometry2D.is_point_in_polygon() is
## allowed to answer false. Treat the outline itself as part of the lot.
func _near_outline(polygon: PackedVector2Array, point: Vector2) -> bool:
	if polygon.size() < 3:
		return false
	if Geom2D.point_in_polygon(point, polygon):
		return true
	for index in polygon.size():
		var closest := Geometry2D.get_closest_point_to_segment(
			point, polygon[index], polygon[(index + 1) % polygon.size()]
		)
		if point.distance_to(closest) <= HANDLE_RADIUS:
			return true
	return false


## The lot this tool edits: its own target while it still exists, else the current
## SelectionService target (the HUD can pick a lot for the tool).
func _edit_target(registry: ParcelManager) -> ZoneParcel:
	if _edit_id != &"":
		var current := registry.get_parcel(_edit_id)
		if current != null:
			return current
	var selected := SelectionService.get_selected()
	if selected is ZoneParcel:
		var parcel := selected as ZoneParcel
		if registry.get_parcel(parcel.id) != null:
			_edit_id = parcel.id
			_edit_before = parcel.get_polygon()
			_edit_revision = registry.get_revision()
			return parcel
	return null


## Nearest corner wins, then the nearest edge midpoint. Both use one radius, so a
## 20 m lot never has two handles fighting over the pointer.
func _handle_at(point: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := HANDLE_RADIUS
	for index in _edit_before.size():
		var distance := point.distance_to(_edit_before[index])
		if distance <= best_distance:
			best_distance = distance
			best = {"kind": EDIT_KIND_VERTEX, "index": index}
	if not best.is_empty():
		return best
	var count := _edit_before.size()
	for index in count:
		var midpoint := (_edit_before[index] + _edit_before[(index + 1) % count]) * 0.5
		var distance := point.distance_to(midpoint)
		if distance <= best_distance:
			best_distance = distance
			best = {"kind": EDIT_KIND_EDGE, "index": index}
	return best


func _start_edit_drag(kind: StringName, index: int) -> void:
	_dragging = true
	_edit_kind = kind
	_edit_index = index
	_edit_anchor = _cursor
	_edit_anchor_raw = _cursor_raw
	_edit_polygon = _edit_before.duplicate()
	_edit_plan = _prepare_plan(_edit_polygon)
	_emit_preview()


## Stage the dragged outline. The live parcel is not written here; only the preview
## and the plan change, so a cancel leaves the polygon intact.
func _refresh_edit() -> void:
	var proposed := _edit_before.duplicate()
	match _edit_kind:
		EDIT_KIND_WHOLE:
			var delta := _clamp_translation(_edit_before, _edit_travel())
			for index in proposed.size():
				proposed[index] += delta
		EDIT_KIND_VERTEX:
			if _edit_index >= 0 and _edit_index < proposed.size():
				var corner := GridManager.clamp_to_bounds(_cursor)
				var previous := proposed[(_edit_index + proposed.size() - 1) % proposed.size()]
				var next := proposed[(_edit_index + 1) % proposed.size()]
				if corner.distance_to(previous) > MIN_VERTEX_SPACING and corner.distance_to(next) > MIN_VERTEX_SPACING:
					proposed[_edit_index] = corner
		EDIT_KIND_EDGE:
			var count := proposed.size()
			if _edit_index >= 0 and _edit_index < count:
				var other := (_edit_index + 1) % count
				var pair := PackedVector2Array([proposed[_edit_index], proposed[other]])
				var delta := _clamp_translation(pair, _edit_travel())
				proposed[_edit_index] += delta
				proposed[other] += delta
	_edit_polygon = proposed
	_edit_plan = _prepare_plan(proposed)
	_emit_preview()


func _prepare_plan(proposed: PackedVector2Array) -> ParcelBoundaryEdit:
	var registry := _manager()
	if registry == null or _edit_id == &"":
		return null
	return ParcelBoundaryEdit.prepare(
		registry,
		_edit_id,
		proposed,
		{
			"kind": ParcelBoundaryEdit.KIND_MOVE if _edit_kind == EDIT_KIND_WHOLE else _edit_kind,
			"road_service": _road_service(),
			"allow_advisories": true,
			"expected_revision": _edit_revision,
		}
	)


## Clamp one rigid translation so every vertex stays inside the district. The shape
## is never distorted by a per-vertex clamp.
func _clamp_translation(polygon: PackedVector2Array, delta: Vector2) -> Vector2:
	if polygon.is_empty():
		return Vector2.ZERO
	var bounds := GridManager.get_bounds()
	var min_point := polygon[0]
	var max_point := polygon[0]
	for point in polygon:
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Vector2(
		clampf(delta.x, bounds.position.x - min_point.x, bounds.end.x - max_point.x),
		clampf(delta.y, bounds.position.y - min_point.y, bounds.end.y - max_point.y)
	)


func _on_edit_release(ground_hit: Dictionary, screen_position: Vector2) -> bool:
	if not _dragging:
		return false
	# The release carries the final ground point; without this the last motion wins
	# and the outline can commit one frame behind the pointer.
	_read_hit(ground_hit)
	_refresh_edit()
	# A click selects; it must not write. Pressing a lot in Move starts the drag so
	# the preview is live, and without this a press-and-release would push a
	# zero-delta command and bump the revision for a selection.
	if _press_screen.distance_to(screen_position) <= CLICK_DRAG_PIXELS:
		_reset_edit_stroke()
		return true
	_commit_edit()
	return true


func _commit_edit() -> bool:
	if _edit_id != &"":
		var registry := _manager()
		var target: ZoneParcel = registry.get_parcel(_edit_id) if registry != null else null
		if _refuse_community_lot(target):
			_reset_edit_stroke()
			return false
	if _edit_plan == null:
		_reset_edit_stroke()
		return false
	if not _edit_plan.is_valid():
		var focus_points := _edit_polygon if not _edit_polygon.is_empty() else _edit_before
		_notify(_edit_reason(), 1, _focus_of(focus_points))
		_reset_edit_stroke()
		return false
	var plan := _edit_plan
	_reset_edit_stroke()
	if not CommandStack.commit(plan.to_command()):
		return false
	_edit_before = plan.get_after_polygon()
	_edit_revision = _manager_revision()
	return true


func _edit_cost_preview() -> Dictionary:
	var label := "Select a lot"
	var valid := false
	var reason := ""
	if _dragging and _edit_plan != null:
		match _edit_kind:
			EDIT_KIND_WHOLE:
				label = "Move lot · %.0f m²" % _edit_plan.get_after_area()
			EDIT_KIND_EDGE:
				label = "Reshape edge · %.0f m²" % _edit_plan.get_after_area()
			_:
				label = "Reshape corner · %.0f m²" % _edit_plan.get_after_area()
		valid = _edit_plan.is_valid()
		reason = _edit_reason()
	elif _edit_id != &"":
		label = "Drag the lot, a corner, or an edge to reshape it"
	return {
		"items": [{"label": label, "cents": 0}],
		"total_cents": 0,
		"affordable": true,
		"valid": valid,
		"reason": reason,
	}


func _edit_reason() -> String:
	if _edit_plan != null:
		var mapped := player_lot_reason(_edit_plan.get_reason(), "")
		if not mapped.is_empty():
			return mapped
		if not _edit_plan.is_valid():
			return "This lot edit isn't allowed. Try another edit."
		return ""
	return "Select a lot outline to edit."


func _manager_revision() -> int:
	var registry := _manager()
	return registry.get_revision() if registry != null else -1


## A community lot is the planner's. Refuse the edit, name the community and hand the
## request to the planner; the lot itself is never touched.
##
## Payload note: `EventBus.action_requested` types its second argument as `Object`, so
## the DESIGN §11 `{community_id}` dictionary cannot pass through it. The emitting
## parcel carries the same id and is a valid Object until the contract is widened.
func _refuse_community_lot(parcel: ZoneParcel) -> bool:
	if parcel == null or not parcel.is_community_lot() or (_manager().enforce_communities and parcel.lot_key == &""):
		return false
	var label := _community_label(parcel)
	EventBus.notice_posted.emit({
		"text": "This lot belongs to %s. Edit it in the community planner." % label,
		"severity": 1,
		"focus": _focus_at(parcel.get_centroid()),
	})
	EventBus.action_requested.emit(&"edit_community", parcel)
	return true


func _community_label(parcel: ZoneParcel) -> String:
	var registry := _manager()
	if registry != null and registry.has_method("get_community"):
		var info: Variant = registry.call("get_community", parcel.community_id)
		if info is Dictionary:
			var label := str((info as Dictionary).get("name", ""))
			if not label.is_empty():
				return label
	return "a community"


## Drop the drag but keep the selected lot, so a refused release leaves the lot
## selected and its polygon untouched.
func _reset_edit_stroke() -> void:
	_dragging = false
	_edit_kind = &""
	_edit_index = -1
	_edit_polygon = PackedVector2Array()
	_edit_plan = null
	_emit_preview()


func _clear_edit() -> void:
	_edit_id = &""
	_edit_before = PackedVector2Array()
	_edit_revision = -1
	_reset_edit_stroke()

# --- world queries ----------------------------------------------------------

func _manager() -> ParcelManager:
	if manager != null and is_instance_valid(manager):
		return manager
	return ServiceLocator.get_service(&"parcels") as ParcelManager


func _road_service() -> Object:
	if road_service != null and is_instance_valid(road_service):
		return road_service
	return RoadService


func _parcel_at(point: Vector2) -> ZoneParcel:
	var registry := _manager()
	if registry == null:
		return null
	return registry.parcel_at(point)


func _parcels_in(shape: PackedVector2Array) -> Array[ZoneParcel]:
	var registry := _manager()
	if registry == null or shape.size() < 3:
		return []
	return registry.parcels_intersecting_polygon(shape)


func _nearby_polygons(shape: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for parcel in _parcels_in(shape):
		out.append(parcel.get_polygon())
	return out


## Asphalt must not become a lot. Every edge carries its curb->centreline half-width
## and the curb's side (CR-010, accepted and published), so the band is cut from the
## curb line; an edge without a width cuts nothing.
func _road_bands(shape: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var service := _road_service()
	if service == null or not service.has_method("query_edges_in_rect"):
		return out
	var rect := ZoneGeom.bounds(shape).grow(ROAD_QUERY_MARGIN)
	var edges: Array = service.call("query_edges_in_rect", rect)
	for raw in edges:
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var a: Variant = edge.get("a")
		var b: Variant = edge.get("b")
		if not (a is Vector2) or not (b is Vector2):
			continue
		var width := _edge_half_width(edge)
		if width <= 0.0:
			continue
		var band := ZoneGeom.road_band(a, b, width, int(edge.get("side", 1)))
		if band.size() >= 3 and ZoneGeom.overlaps(band, shape):
			out.append(band)
	return out


func _edge_half_width(edge: Dictionary) -> float:
	var published: Variant = edge.get("half_width")
	if published != null:
		return maxf(float(published), 0.0)
	return maxf(_segment_width(edge, &"get_total_width"), 0.0) * 0.5


## A metric the edge's segment resource reports, or -1 when nothing can answer.
## Both road reads share this one lookup chain so they cannot drift apart.
func _segment_width(edge: Dictionary, method: StringName) -> float:
	var service := _road_service()
	if service == null or not service.has_method("get_segment"):
		return -1.0
	var segment_id: Variant = edge.get("segment_id")
	if segment_id == null:
		return -1.0
	var segment: Variant = service.call("get_segment", StringName(segment_id))
	if segment == null or not (segment is Object):
		return -1.0
	var object: Object = segment
	if not object.has_method(method):
		return -1.0
	return maxf(float(object.call(method)), 0.0)


# --- helpers ----------------------------------------------------------------

func _rect_from(a: Vector2, b: Vector2) -> PackedVector2Array:
	var min_point := Vector2(minf(a.x, b.x), minf(a.y, b.y))
	var max_point := Vector2(maxf(a.x, b.x), maxf(a.y, b.y))
	if max_point.x - min_point.x < MIN_RECT_SIDE or max_point.y - min_point.y < MIN_RECT_SIDE:
		return PackedVector2Array()
	return ZoneGeom.rect_polygon(Rect2(min_point, max_point - min_point))


func _option(id: StringName, label: String, kind: ToolOption.Kind, value: Variant, min_value: float, max_value: float, step: float, options: PackedStringArray, unit: String) -> ToolOption:
	var option := ToolOption.new()
	option.id = id
	option.label = label
	option.kind = kind
	option.value = value
	option.min_value = min_value
	option.max_value = max_value
	option.step = step
	option.options = options
	option.unit = unit
	option.live_preview = true
	return option


func _option_index(value: Variant, labels: Array, fallback: int) -> int:
	if value is int or value is float:
		return int(value)
	var index := labels.find(String(value))
	return index if index >= 0 else fallback


func _focus_at(point: Vector2) -> Vector3:
	return Vector3(point.x, TerrainService.get_height_at(point.x, point.y), point.y)


func _focus_of(points: PackedVector2Array) -> Vector3:
	if points.is_empty():
		return _focus_at(_cursor)
	var sum := Vector2.ZERO
	for point in points:
		sum += point
	return _focus_at(sum / float(points.size()))


func _notify(text: String, severity: int, focus: Vector3) -> void:
	EventBus.notice_posted.emit({"text": text, "severity": severity, "focus": focus})


## Turns the lot policy's refusal reasons into player words: the cause and the next step.
static func player_lot_reason(reason_text: String, fallback: String = "This lot edit isn't allowed. Try another edit.") -> String:
	var raw := reason_text.strip_edges()
	if raw.is_empty():
		return fallback
	if raw.begins_with("The footprint is not a valid outline") or raw.begins_with("No building outline") or raw.begins_with("Shell "):
		return "This design's outline is broken. Fix it in the Studio, then try again."
	if raw.begins_with("The lot outline is not a valid closed shape"):
		return "This lot outline is not a valid closed shape. Redraw it without crossing lines."
	if raw.begins_with("The lot would be smaller than") or raw.begins_with("The lot would be too small"):
		return "This lot is too small. Drag a larger shape or merge lots."
	if raw.begins_with("The lot changed since"):
		return "The lot changed while you were editing it. Start the edit again."
	if raw.begins_with("The target lot is no longer available") or raw.begins_with("The target lot has no outline"):
		return "This lot is no longer there. Pick a lot again."
	if raw.begins_with("Outside the district"):
		return "Part of this lot is outside the district. Move it inside the map."
	if raw.begins_with("Lots go inside a zoned community"):
		return "This lot would be outside a community. Move it inside a community."
	if raw.begins_with("This parcel does not allow a") or raw.begins_with("The building use does not match"):
		return "This lot's zone doesn't allow this building. Pick a lot in another zone."
	if raw.begins_with("The building is above the height limit") or raw.ends_with("height limit."):
		return "This building is taller than the lot allows. Lower it or pick another lot."
	if raw.begins_with("Too close to a road") or raw.begins_with("Overlaps a road"):
		return "This lot would overlap a road. Move it back from the street."
	if raw.begins_with("Overlaps a neighboring lot"):
		return "This lot would overlap a neighboring lot. Move it away from the other lot."
	if raw.begins_with("Overlaps an existing building") or raw.begins_with("Overlaps a building"):
		return "This lot would overlap a building. Move the lot or remove the building first."
	if raw.begins_with("The building is outside the redrawn lot") or raw.begins_with("The building is outside the target lot"):
		return "A building would be outside the new lot. Redraw the lot to include it, or move the building first."
	if raw.begins_with("No road frontage") or raw.begins_with("No road access"):
		return "This lot would be too far from a road. Redraw it closer to the street."
	if raw.begins_with("The lot outline cannot be changed"):
		return "This lot outline can't be changed. Try another edit."
	if raw.begins_with("The site outline is not a valid closed shape"):
		return "The yard outline is not a valid closed shape. Redraw it without crossing lines."
	if raw.begins_with("Site work leaves the lot") or raw.begins_with("The building crosses the"):
		return "Part of the building or yard would be outside the lot. Adjust the lot outline or move the building first."
	return raw
