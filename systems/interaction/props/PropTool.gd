class_name PropTool
extends ToolBase
## Detailing: place benches, bins, streetlamps and trees from the data catalogue into
## PropRoot (skills/11 §9, P2.1). One click is one PlacePropCommand, so one Ctrl+Z
## removes exactly one prop and refunds exactly its cost.
##
## The lot cap is a placement rule, not a command rule: a full lot tints the ghost
## red and the click is refused with the reason, before any money moves. The live
## count is a read-only ToolOptions entry (a stepper whose min equals its max) plus a
## cost-preview row, so it reaches the options bar with zero UI edits.

const TOOL_ID := &"prop"
const ROTATION_STEP_DEG := 15.0
const ROAD_CLEARANCE_QUERY_M := 40.0
const MIN_COUNT := 0

## Test seam: set lower to exercise the cap without placing 16 props.
var parcel_cap: int = PropCatalog.PER_PARCEL_CAP
## The same seam for bare ground: the loose-prop cap used outside every lot.
var loose_cap: int = PropCatalog.DISTRICT_LOOSE_CAP

var field: PropField = null
var ghost: GhostPreview = null

var entry_index := 0
var rotation_deg := 0.0
var snap_enabled := true

var _preview: Dictionary = {}
var _pressed := false
var _last_hit: Dictionary = {}
var _warned_missing_field := false


func _init() -> void:
	tool_id = TOOL_ID
	display_name = "Detailing"
	icon_name = &"ti-plant-2"


func setup(p_field: PropField, p_ghost: GhostPreview = null, p_entry: StringName = &"") -> void:
	field = p_field
	ghost = p_ghost
	if p_entry != &"":
		var index := PropCatalog.index_of(p_entry)
		if index >= 0:
			entry_index = index
	_cancel_preview()


# --- ToolBase ---------------------------------------------------------------

func activate() -> void:
	_preview = {}
	_last_hit = {}


func deactivate() -> void:
	cancel()


func cancel() -> void:
	_pressed = false
	_preview = {}
	if ghost != null and is_instance_valid(ghost):
		ghost.clear()


func is_armed() -> bool:
	return _pressed


func get_option_specs() -> Array[ToolOption]:
	var specs: Array[ToolOption] = []
	specs.append(_option(
		&"prop", "Prop", ToolOption.Kind.SELECT, entry_index, 0.0, 0.0, 0.0,
		PropCatalog.labels(), ""
	))
	specs.append(_option(
		&"rotation", "Rotation", ToolOption.Kind.STEPPER, rotation_deg, -180.0, 180.0,
		ROTATION_STEP_DEG, PackedStringArray(), "°"
	))
	specs.append(_option(&"snap", "Snap", ToolOption.Kind.TOGGLE, snap_enabled, 0.0, 1.0, 0.0, PackedStringArray(), ""))
	# Read-only: the cap and the count are one number the player cannot step. The bar
	# renders a stepper with both arrows disabled, so no special case is needed.
	var in_lot := _preview_parcel_id() != &""
	var count := current_count()
	var cap := parcel_cap if in_lot else loose_cap
	specs.append(_option(
		&"count", "In this lot" if in_lot else "Loose props", ToolOption.Kind.STEPPER, count,
		float(count), float(count), 1.0, PackedStringArray(), " / %d" % cap
	))
	return specs


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"prop":
			entry_index = clampi(_index_of(value), 0, maxi(PropCatalog.count() - 1, 0))
		&"rotation":
			rotation_deg = wrapf(float(value), -180.0, 180.0)
		&"snap":
			snap_enabled = bool(value)
		_:
			return
	_refresh(_last_hit)


func get_cost_preview() -> Dictionary:
	var entry := PropCatalog.entry_at(entry_index)
	var label := str(entry.get("label", "Prop"))
	var cost := int(entry.get("cost_cents", 0))
	var in_lot := _preview_parcel_id() != &""
	var cap := parcel_cap if in_lot else loose_cap
	var count := current_count()
	var capped := count >= cap
	var where := "In this lot" if in_lot else "Loose props"
	var items: Array[Dictionary] = [
		{"label": label, "cents": -cost},
		{"label": "%s %d / %d" % [where, count, cap], "cents": 0},
	]
	return {
		"items": items,
		"total_cents": -cost,
		"affordable": EconomyManager.can_afford(cost) and not capped,
		"valid": bool(_preview.get("valid", false)),
		"reason": str(_preview.get("reason", "")),
	}


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if event is InputEventMouseMotion:
		_refresh(ground_hit)
		return not _preview.is_empty()
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if button.pressed:
			_pressed = true
			_refresh(ground_hit)
			return true
		if not _pressed:
			return false
		_pressed = false
		_refresh(ground_hit)
		commit()
		_refresh(ground_hit)
		return true
	return false


func commit() -> bool:
	if not bool(_preview.get("valid", false)):
		var reason := str(_preview.get("reason", "That prop can't go there. Pick another spot."))
		var notice := {"text": reason, "severity": 1}
		var spot: Variant = _preview.get("position", null)
		if spot is Vector3:
			notice["focus"] = spot
		EventBus.notice_posted.emit(notice)
		return false
	if field == null or not is_instance_valid(field):
		push_warning("PropTool.commit(): no prop storage is available.")
		var notice := {"text": "That tool isn't available in this game.", "severity": 1}
		var spot: Variant = _preview.get("position", null)
		if spot is Vector3:
			notice["focus"] = spot
		EventBus.notice_posted.emit(notice)
		return false
	var entry := PropCatalog.entry_at(entry_index)
	var position: Vector3 = _preview.get("position", Vector3.ZERO)
	var record := {
		"id": Ids.next(&"prop"),
		"entry_id": StringName(entry.get("id", &"")),
		"position": position,
		"rotation_deg": rotation_deg,
		"parcel_id": StringName(_preview.get("parcel_id", &"")),
	}
	var command := PlacePropCommand.new(field, record, int(entry.get("cost_cents", 0)))
	if not CommandStack.commit(command):
		return false
	# The count in the options bar and the total are now stale.
	EventBus.tool_options_changed.emit()
	return true


## Read-only option value: how many props sit in the lot under the cursor, or how
## many loose props the district holds when the cursor is off every lot.
func current_count() -> int:
	if field == null or not is_instance_valid(field):
		return 0
	var parcel_id := _preview_parcel_id()
	if parcel_id == &"":
		return field.count_without_parcel()
	return field.count_in_parcel(parcel_id)


func _preview_parcel_id() -> StringName:
	return StringName(_preview.get("parcel_id", &""))


# --- placement rules --------------------------------------------------------

func _refresh(ground_hit: Dictionary) -> void:
	_last_hit = ground_hit
	if not bool(ground_hit.get("hit", false)):
		_preview = {}
		_clear_ghost()
		return
	var point: Vector3 = ground_hit.get("position", Vector3.ZERO)
	var raw := Vector2(point.x, point.z)
	if not GridManager.is_in_bounds(raw):
		# Bounds are tested on the RAW point: `clamp_to_bounds()` pulls an off-district
		# point onto the edge and a clamped point is always in bounds, so testing after
		# the clamp made this refusal dead code and placed a charged prop on the border.
		_show_off_district(raw)
		return
	var xz := raw
	# Shift, or a guide the controller already lined the point up with.
	if snap_enabled and not bool(ground_hit.get("snap_free", false)):
		xz = GridManager.snap_position(xz)
	var entry := PropCatalog.entry_at(entry_index)
	var entry_id := StringName(entry.get("id", &""))
	var polygon := PropCatalog.footprint_polygon(entry_id, xz)
	var ground := TerrainService.get_height_at(xz.x, xz.y)
	var reason := ""
	var parcel_id: StringName = &""
	if ground < PropCatalog.WATER_LEVEL:
		reason = "Props can't go in the water. Place it on dry land."
	else:
		var parcel := _parcel_at(xz)
		if parcel != null:
			parcel_id = parcel.id
		reason = _blocking_reason(polygon, xz, entry_id, parcel_id)
	var valid := reason.is_empty()
	_preview = {
		"valid": valid,
		"reason": reason,
		"position": Vector3(xz.x, ground, xz.y),
		"parcel_id": parcel_id,
		"polygon": polygon,
	}
	if ghost != null and is_instance_valid(ghost):
		ghost.show_polygon(polygon, valid)


func _blocking_reason(
	polygon: PackedVector2Array, xz: Vector2, entry_id: StringName, parcel_id: StringName
) -> String:
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if buildings != null and buildings.has_method(&"overlaps_polygon"):
		var blockers: Variant = buildings.call(&"overlaps_polygon", polygon)
		if blockers is Array and not (blockers as Array).is_empty():
			return "A building is already there. Pick an empty spot."
	var road := _road_band(xz)
	if road > 0.0:
		return "Props can't go on the road. Place it beside the street."
	if field == null or not is_instance_valid(field):
		if not _warned_missing_field:
			_warned_missing_field = true
			push_warning("PropTool: no prop storage is available.")
		return "Props aren't available in this game."
	# Footprints must not overlap: a second click on the same square used to stack a
	# bench on a bench, charge twice and z-fight.
	if field.overlaps_footprint(xz, PropCatalog.radius_m(entry_id)):
		return "Another prop is already there. Pick an empty spot."
	if parcel_id != &"":
		if field.count_in_parcel(parcel_id) >= parcel_cap:
			return "This lot is full. Remove a prop or place it somewhere else."
		if field.count_type_in_parcel(entry_id, parcel_id) >= PropCatalog.max_per_parcel(entry_id):
			return "This lot can't take another %s. Remove one or pick another spot." % PropCatalog.display_name(entry_id).to_lower()
	elif field.count_without_parcel() >= loose_cap:
		# The cap used to apply inside lots only, so bare ground took unlimited props.
		return "The district has enough loose props: %d is the limit. Remove one or place it inside a lot." % loose_cap
	return ""


## Distance from `xz` to the nearest road centreline, minus half its width; > 0 means
## the point is on asphalt or inside the curb.
func _road_band(xz: Vector2) -> float:
	if not RoadService.is_ready():
		return 0.0
	var nearest := RoadService.nearest_segment(xz, ROAD_CLEARANCE_QUERY_M)
	if nearest.is_empty():
		return 0.0
	var segment := RoadService.get_segment(StringName(nearest.get("segment_id", &"")))
	var width := segment.get_total_width() if segment != null else 0.0
	return maxf(width * 0.5 - float(nearest.get("distance", INF)), 0.0)


func _parcel_at(xz: Vector2) -> ZoneParcel:
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method(&"parcel_at"):
		return null
	return parcels.call(&"parcel_at", xz) as ZoneParcel


## Off-district hover: show the red footprint pinned at the nearest edge point, so
## the refusal is visible without pretending the prop would land there.
func _show_off_district(raw: Vector2) -> void:
	var edge := GridManager.clamp_to_bounds(raw)
	var entry := PropCatalog.entry_at(entry_index)
	var polygon := PropCatalog.footprint_polygon(StringName(entry.get("id", &"")), edge)
	var ground := TerrainService.get_height_at(edge.x, edge.y)
	_preview = {
		"valid": false,
		"reason": "That spot is outside the district. Move the prop inside the map.",
		"position": Vector3(edge.x, ground, edge.y),
		"parcel_id": &"",
		"polygon": polygon,
	}
	if ghost != null and is_instance_valid(ghost):
		ghost.show_polygon(polygon, false)


func _clear_ghost() -> void:
	if ghost != null and is_instance_valid(ghost):
		ghost.clear()


func _cancel_preview() -> void:
	_preview = {}
	_clear_ghost()


# --- helpers ----------------------------------------------------------------

func _index_of(value: Variant) -> int:
	if value is int or value is float:
		return int(value)
	var index := PropCatalog.labels().find(String(value))
	return index if index >= 0 else entry_index


func _option(
	id: StringName,
	label: String,
	kind: ToolOption.Kind,
	value: Variant,
	min_value: float,
	max_value: float,
	step: float,
	options: PackedStringArray,
	unit: String
) -> ToolOption:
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
