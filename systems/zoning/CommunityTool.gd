class_name CommunityTool
extends ToolBase
## Community mode's zoning tool. Draw: press, drag a rectangle, release to zone a
## community there. Erase: click inside a community to remove it (refused while it
## still holds lots). Lots and buildings may only go inside a community; roads and
## paths may go anywhere.

signal preview_changed(polygon: PackedVector2Array, valid: bool)

enum Mode { DRAW, ERASE }

const MODE_OPTIONS := ["Draw", "Erase"]
const MIN_SIDE := 5.0

var manager: ParcelManager = null
var mode: Mode = Mode.DRAW

var _dragging := false
var _anchor := Vector2.ZERO
var _cursor := Vector2.ZERO


func _init() -> void:
	tool_id = &"community"
	display_name = "Zone community"
	icon_name = &"ti-home-2"


func get_option_specs() -> Array[ToolOption]:
	var option := ToolOption.new()
	option.id = &"mode"
	option.label = "Mode"
	option.kind = ToolOption.Kind.SELECT
	option.value = int(mode)
	option.options = PackedStringArray(MODE_OPTIONS)
	option.live_preview = true
	var specs: Array[ToolOption] = [option]
	return specs


func set_option(id: StringName, value: Variant) -> void:
	if id != &"mode":
		return
	var index := int(value) if (value is int or value is float) else MODE_OPTIONS.find(str(value))
	mode = clampi(index, 0, MODE_OPTIONS.size() - 1) as Mode
	cancel()


func get_cost_preview() -> Dictionary:
	var rect := get_preview_polygon()
	var area := absf(Geom2D.signed_area(rect)) if rect.size() >= 3 else 0.0
	return {
		"items": [{"label": "Community · %d m²" % roundi(area), "cents": 0}],
		"total_cents": 0,
		"affordable": true,
		"valid": rect.size() >= 3 or mode == Mode.ERASE,
		"reason": "",
	}


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	var point := _point(ground_hit)
	if event is InputEventMouseMotion:
		if point != Vector2.INF:
			_cursor = point
		if _dragging:
			_emit()
			return true
		return false
	if not (event is InputEventMouseButton):
		return false
	var button := event as InputEventMouseButton
	if button.button_index != MOUSE_BUTTON_LEFT:
		return false
	if button.pressed:
		if point == Vector2.INF:
			return false
		if mode == Mode.ERASE:
			return erase_at(point)
		_anchor = point
		_cursor = point
		_dragging = true
		_emit()
		return true
	if not _dragging:
		return false
	_dragging = false
	if point != Vector2.INF:
		_cursor = point
	var polygon := get_preview_polygon()
	preview_changed.emit(PackedVector2Array(), false)
	if polygon.size() < 3:
		var focus_point := point if point != Vector2.INF else _cursor
		EventBus.notice_posted.emit({
			"text": "Drag out a square at least %d m on each side." % int(MIN_SIDE),
			"severity": 1,
			"focus": _focus_at(focus_point),
		})
		return true
	zone(polygon)
	return true


## Zone `polygon` as a community through the command stack.
func zone(polygon: PackedVector2Array) -> bool:
	if manager == null:
		push_warning("CommunityTool.zone(): no parcel manager is available.")
		var notice := {"text": "That tool isn't available in this game.", "severity": 1}
		var focus := _polygon_focus(polygon)
		if focus != Vector3.ZERO:
			notice["focus"] = focus
		EventBus.notice_posted.emit(notice)
		return false
	return CommandStack.commit(CommunityCommand.create(manager, polygon))


func erase_at(point: Vector2) -> bool:
	if manager == null:
		return false
	var community := manager.community_at(point)
	if community.is_empty():
		EventBus.notice_posted.emit({
			"text": "There's no community there. Click inside a community to remove it.",
			"severity": 0,
			"focus": _focus_at(point),
		})
		return true
	CommandStack.commit(CommunityCommand.erase(manager, community["id"]))
	return true


func get_preview_polygon() -> PackedVector2Array:
	if not _dragging:
		return PackedVector2Array()
	var a := GridManager.snap_position(_anchor)
	var b := GridManager.snap_position(_cursor)
	var low := Vector2(minf(a.x, b.x), minf(a.y, b.y))
	var high := Vector2(maxf(a.x, b.x), maxf(a.y, b.y))
	if high.x - low.x < MIN_SIDE or high.y - low.y < MIN_SIDE:
		return PackedVector2Array()
	return PackedVector2Array([low, Vector2(high.x, low.y), high, Vector2(low.x, high.y)])


func cancel() -> void:
	_dragging = false
	preview_changed.emit(PackedVector2Array(), false)


func deactivate() -> void:
	cancel()


func is_armed() -> bool:
	return _dragging


func _emit() -> void:
	var polygon := get_preview_polygon()
	preview_changed.emit(polygon, polygon.size() >= 3)


func _point(ground_hit: Dictionary) -> Vector2:
	if not bool(ground_hit.get("hit", false)):
		return Vector2.INF
	var position: Variant = ground_hit.get("position")
	if not (position is Vector3):
		return Vector2.INF
	var hit: Vector3 = position
	return GridManager.clamp_to_bounds(Vector2(hit.x, hit.z))


func _focus_at(point: Vector2) -> Vector3:
	return Vector3(point.x, TerrainService.get_height_at(point.x, point.y), point.y)


func _polygon_focus(polygon: PackedVector2Array) -> Vector3:
	if polygon.is_empty():
		return Vector3.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return _focus_at(sum / float(polygon.size()))
