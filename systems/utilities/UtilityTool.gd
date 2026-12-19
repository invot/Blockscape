class_name UtilityTool
extends ToolBase
## Utility authoring: place an on-site source, buy a perimeter tie-in, or connect two
## points. One gesture = one command; the tool never charges money itself, the
## commands do, inside execute(), so undo refunds exactly (contract §4).
##
## Mode -> what a click does:
##   Source   place the selected substation / water tower / compactor at the cursor
##   Connect  click one end (a source, a junction or a lot), then the other end;
##            "All grids" lays power, water and sewage on the shared trench
##   Import   place a perimeter tie-in for the selected service
##
## The options bar renders these options generically (contract §6), so the HUD needs
## no edit to expose this tool.

signal pending_changed(has_pending: bool)

enum Mode { SOURCE, CONNECT, IMPORT }

const MODE_LABELS := ["Source", "Connect", "Import"]
const SERVICE_LABELS := ["Power", "Water", "Sewage", "All grids"]

var service: UtilityService = null
var mode: Mode = Mode.SOURCE
var source_kind: int = 0
var service_choice: int = 0

var _cursor: Vector2 = Vector2.ZERO
var _has_cursor: bool = false
var _pending: Dictionary = {}
var _has_pending := false


func _init() -> void:
	tool_id = &"utility"
	display_name = "Utilities"
	icon_name = &"ti-bulb"


# --- ToolBase ---------------------------------------------------------------

func get_option_specs() -> Array[ToolOption]:
	var specs: Array[ToolOption] = []
	specs.append(_option(&"mode", "Mode", ToolOption.Kind.SELECT, int(mode), PackedStringArray(MODE_LABELS)))
	specs.append(_option(&"source", "Source", ToolOption.Kind.SELECT, source_kind, PackedStringArray(_source_labels())))
	specs.append(_option(&"service", "Grid", ToolOption.Kind.SELECT, service_choice, PackedStringArray(SERVICE_LABELS)))
	return specs


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"mode":
			var next := _option_index(value, MODE_LABELS, int(mode))
			if next != int(mode):
				_clear_pending()
				mode = next as Mode
		&"source":
			source_kind = clampi(_option_index(value, _source_labels(), source_kind), 0, UtilityConfig.SOURCE_KINDS.size() - 1)
		&"service":
			service_choice = clampi(_option_index(value, SERVICE_LABELS, service_choice), 0, SERVICE_LABELS.size() - 1)


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if event is InputEventMouseMotion:
		_read_hit(ground_hit)
		return false
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
			return false
		if not _read_hit(ground_hit):
			return false
		match mode:
			Mode.SOURCE, Mode.IMPORT:
				return _place_at(_cursor)
			Mode.CONNECT:
				return _finish_connection(_cursor) if _has_pending else _begin_connection(_cursor)
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and (key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER):
			return commit()
	return false


## Same numbers the command will charge: one cost function, two consumers.
func get_cost_preview() -> Dictionary:
	if mode == Mode.CONNECT:
		var valid := _has_pending
		return {
			"items": [{"label": "Connect utility lines", "cents": 0}],
			"total_cents": 0,
			"affordable": true,
			"valid": valid,
			"reason": "" if valid else "Click one end first",
		}
	if mode == Mode.IMPORT:
		var cost := UtilityConfig.IMPORT_CONNECTION_FEE_CENTS
		var invalid_reason := _import_invalid_reason()
		return {
			"items": [{"label": "Import tie-in (%s)" % _import_label(), "cents": -cost}],
			"total_cents": -cost,
			"affordable": EconomyManager.can_afford(cost),
			"valid": invalid_reason.is_empty(),
			"reason": invalid_reason,
		}
	var kind := _source_kind()
	var price := UtilityConfig.source_cost(kind)
	var reason := _source_invalid_reason(kind, _cursor)
	return {
		"items": [{"label": "Place %s" % UtilityConfig.source_label(kind), "cents": -price}],
		"total_cents": -price,
		"affordable": EconomyManager.can_afford(price),
		"valid": reason.is_empty(),
		"reason": reason,
	}


func commit() -> bool:
	if mode == Mode.CONNECT or not _has_cursor:
		return false
	return _place_at(_cursor)


func cancel() -> void:
	_clear_pending()


func deactivate() -> void:
	_clear_pending()
	_has_cursor = false


func is_armed() -> bool:
	return _has_pending


func get_pending_position() -> Vector2:
	return _pending.get("position", Vector2.ZERO)


# --- placement --------------------------------------------------------------

func _place_at(point: Vector2) -> bool:
	if mode == Mode.IMPORT:
		return _place_import(point)
	return _place_source(point)


func _place_source(point: Vector2) -> bool:
	if service == null or not is_instance_valid(service):
		return false
	var kind := _source_kind()
	var reason := _source_invalid_reason(kind, point)
	if not reason.is_empty():
		EventBus.toast.emit(1, reason)
		return false
	var position := GridManager.clamp_to_bounds(GridManager.snap_position(point))
	var node := UtilityService.make_source_node(kind, position)
	var command := PlaceUtilityNodeCommand.new(
		service, node, UtilityConfig.source_cost(kind), UtilityConfig.source_label(kind)
	)
	return CommandStack.commit(command)


func _place_import(point: Vector2) -> bool:
	if service == null or not is_instance_valid(service):
		return false
	var reason := _import_invalid_reason()
	if not reason.is_empty():
		EventBus.toast.emit(1, reason)
		return false
	var service_id := _chosen_services()[0]
	var position := _perimeter_point(point)
	var node := UtilityService.make_import_node(service_id, position)
	var command := PlaceUtilityNodeCommand.new(
		service,
		node,
		UtilityConfig.IMPORT_CONNECTION_FEE_CENTS,
		"%s import tie-in" % UtilityConfig.service_label(service_id)
	)
	return CommandStack.commit(command)


## The nearest point on the inset perimeter band: tie-ins are perimeter infrastructure.
func _perimeter_point(point: Vector2) -> Vector2:
	var inner := GridManager.get_bounds().grow(-UtilityConfig.PERIMETER_INSET)
	var x := clampf(point.x, inner.position.x, inner.end.x)
	var z := clampf(point.y, inner.position.y, inner.end.y)
	var left := absf(x - inner.position.x)
	var right := absf(x - inner.end.x)
	var top := absf(z - inner.position.y)
	var bottom := absf(z - inner.end.y)
	var nearest := minf(minf(left, right), minf(top, bottom))
	if nearest == left:
		x = inner.position.x
	elif nearest == right:
		x = inner.end.x
	elif nearest == top:
		z = inner.position.y
	else:
		z = inner.end.y
	var snapped := GridManager.snap_position(Vector2(x, z))
	return Vector2(
		clampf(snapped.x, inner.position.x, inner.end.x),
		clampf(snapped.y, inner.position.y, inner.end.y)
	)


func _source_invalid_reason(kind: StringName, point: Vector2) -> String:
	if not GridManager.is_in_bounds(point):
		return "That spot is outside the district. Click inside the fence."
	if service == null or not is_instance_valid(service):
		return "Utilities can't place anything right now. Try again in a moment."
	var service_id := UtilityConfig.source_service(kind)
	if service.has_node_near(service_id, point, UtilityConfig.MIN_SOURCE_SPACING):
		return "Too close to another %s facility. Pick a spot farther away." % UtilityConfig.service_label(service_id).to_lower()
	return ""


func _import_invalid_reason() -> String:
	if service == null or not is_instance_valid(service):
		return "Utilities can't place anything right now. Try again in a moment."
	if service_choice < 0 or service_choice >= UtilityConfig.SERVICES.size():
		return "Pick Power, Water or Sewage to import. One tie-in serves one grid."
	return ""


func _import_label() -> String:
	if service_choice < 0 or service_choice >= UtilityConfig.SERVICES.size():
		return "All grids"
	return UtilityConfig.service_label(_chosen_services()[0])


# --- connection -------------------------------------------------------------

func _begin_connection(point: Vector2) -> bool:
	if service == null or not is_instance_valid(service):
		return false
	var endpoints: Dictionary = {}
	for service_id in _chosen_services():
		var endpoint := _endpoint(service_id, point)
		if not endpoint.is_empty():
			endpoints[service_id] = endpoint
	if endpoints.is_empty():
		EventBus.toast.emit(0, "Click a source or a lot to start a utility line.")
		return false
	_pending = {"position": point, "endpoints": endpoints}
	_has_pending = true
	pending_changed.emit(true)
	EventBus.toast.emit(0, "Now click the other end of the line.")
	return true


func _finish_connection(point: Vector2) -> bool:
	if _pending.is_empty():
		return false
	# A service freed between the two clicks must not be dereferenced by _endpoint.
	if service == null or not is_instance_valid(service):
		_clear_pending()
		EventBus.toast.emit(2, "Utilities can't connect right now. Try again in a moment.")
		return false
	var specs: Array[Dictionary] = []
	var pending_endpoints: Dictionary = _pending.get("endpoints", {})
	for raw_service in pending_endpoints.keys():
		var service_id := StringName(str(raw_service))
		var endpoint_b := _endpoint(service_id, point)
		if endpoint_b.is_empty():
			continue
		var endpoint_a: Dictionary = pending_endpoints[raw_service]
		if _same_endpoint(endpoint_a, endpoint_b):
			continue
		specs.append({"service": service_id, "a": endpoint_a, "b": endpoint_b})
	_clear_pending()
	if specs.is_empty():
		EventBus.toast.emit(1, "Pick two different utility points to connect.")
		return false
	return CommandStack.commit(ConnectUtilityCommand.new(service, specs))


## One end of one service: an existing node when the click is near one, otherwise the
## lot under the pointer (its node is created by the command).
func _endpoint(service_id: StringName, point: Vector2) -> Dictionary:
	var node := service.nearest_node(service_id, point, UtilityConfig.NODE_PICK_RADIUS)
	if node != null:
		return {"kind": "node", "node_id": node.id}
	var parcel := _parcel_at(point)
	if parcel == null:
		return {}
	var demand := UtilityConfig.parcel_demand(int(parcel.zone), parcel.get_area(), parcel.density)
	return {
		"kind": "parcel",
		"parcel_id": parcel.id,
		"position": parcel.get_centroid(),
		"demand": float(demand.get(service_id, 0.0)),
	}


func _same_endpoint(a: Dictionary, b: Dictionary) -> bool:
	if str(a.get("kind", "")) != str(b.get("kind", "")):
		return false
	if str(a.get("kind", "")) == "node":
		return StringName(str(a.get("node_id", ""))) == StringName(str(b.get("node_id", "")))
	return StringName(str(a.get("parcel_id", ""))) == StringName(str(b.get("parcel_id", "")))


func _clear_pending() -> void:
	if not _has_pending:
		return
	_pending = {}
	_has_pending = false
	pending_changed.emit(false)


# --- helpers ----------------------------------------------------------------

func _chosen_services() -> Array[StringName]:
	var out: Array[StringName] = []
	if service_choice >= 0 and service_choice < UtilityConfig.SERVICES.size():
		out.append(StringName(str(UtilityConfig.SERVICES[service_choice])))
		return out
	for raw_service in UtilityConfig.SERVICES:
		out.append(StringName(str(raw_service)))
	return out


func _source_kind() -> StringName:
	return StringName(str(UtilityConfig.SOURCE_KINDS[clampi(source_kind, 0, UtilityConfig.SOURCE_KINDS.size() - 1)]))


func _source_labels() -> PackedStringArray:
	var labels := PackedStringArray()
	for raw_kind in UtilityConfig.SOURCE_KINDS:
		labels.append(UtilityConfig.source_label(StringName(str(raw_kind))))
	return labels


func _read_hit(ground_hit: Dictionary) -> bool:
	if ground_hit.is_empty() or not bool(ground_hit.get("hit", false)):
		return false
	var position: Variant = ground_hit.get("position")
	if not (position is Vector3):
		return false
	var point: Vector3 = position
	_cursor = Vector2(point.x, point.z)
	_has_cursor = true
	return true


func _parcel_at(point: Vector2) -> ZoneParcel:
	var registry := ServiceLocator.get_service(&"parcels") as ParcelManager
	if registry == null:
		return null
	return registry.parcel_at(point)


func _option(id: StringName, label: String, kind: ToolOption.Kind, value: Variant, options: PackedStringArray) -> ToolOption:
	var option := ToolOption.new()
	option.id = id
	option.label = label
	option.kind = kind
	option.value = value
	option.options = options
	option.live_preview = true
	return option


func _option_index(value: Variant, labels: Array, fallback: int) -> int:
	if value is int or value is float:
		return int(value)
	var index := labels.find(String(value))
	return index if index >= 0 else fallback
