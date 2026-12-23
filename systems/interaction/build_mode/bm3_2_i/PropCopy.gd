class_name PropCopy
extends RefCounted
## A Ctrl-drag of one prop or a group of props (BM3.2). The copies keep their places
## relative to each other and the grabbed one stays under the pointer. Every rule and
## price is PropTool's own: one hidden tool per copy judges and commits it.

const GROUP_LABEL := &"copy props"
## Alignment looks at this many of the nearest props.
const NEIGHBOURS := 8
const NEIGHBOUR_M := 12.0

var valid := false
var reason := ""
var outlines: Array[PackedVector2Array] = []
var guides: Array[PackedVector2Array] = []

var _field: PropField = null
var _tools: Array[PropTool] = []
var _sources: Array[PropHandle] = []
var _grabbed: PropHandle = null
var _press := Vector2.ZERO
var _hits: Array[Dictionary] = []


func _init(field: PropField, sources: Array[PropHandle], grabbed: PropHandle, press: Vector2) -> void:
	_field = field
	_sources = sources
	_grabbed = grabbed
	_press = press
	for source in sources:
		var tool := PropTool.new()
		tool.setup(field, null, source.entry_id)
		tool.rotation_deg = source.rotation_deg
		_tools.append(tool)


## Footprints of the nearest placed props as plan rectangles, nearest first.
static func neighbours(field: PropField, centre: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if field == null or not is_instance_valid(field):
		return out
	var square := Rect2(centre, Vector2.ZERO).grow(NEIGHBOUR_M)
	for handle in field.handles_in_polygon(PackedVector2Array([
		square.position, Vector2(square.end.x, square.position.y),
		square.end, Vector2(square.position.x, square.end.y),
	])):
		out.append(Rect2(Vector2(handle.position.x, handle.position.z), Vector2.ZERO).grow(
			PropCatalog.radius_m(handle.entry_id)))
	out.sort_custom(func(a: Rect2, b: Rect2) -> bool:
		return a.get_center().distance_squared_to(centre) < b.get_center().distance_squared_to(centre))
	return out.slice(0, NEIGHBOURS)


## Stage the copies for the ground point under the pointer.
func move(point: Vector2, snap: ScreenSnap, m_per_px: Vector2) -> void:
	var from := Vector2(_grabbed.position.x, _grabbed.position.z)
	var centre := from + point - _press
	var step: float = GridManager.snap_increment if GridManager.grid_enabled else 0.0
	var solved := snap.solve_centre(centre, Vector2.ONE * PropCatalog.radius_m(_grabbed.entry_id) * 2.0,
		neighbours(_field, centre), m_per_px, step)
	guides = solved["guides"]
	var travel: Vector2 = solved["centre"] - from
	outlines = []
	_hits = []
	valid = true
	reason = ""
	var total := 0
	var filled: Dictionary = {}
	for i in _sources.size():
		var at := _sources[i].position + Vector3(travel.x, 0.0, travel.y)
		var spot := Vector2(at.x, at.z)
		outlines.append(PropCatalog.footprint_polygon(_sources[i].entry_id, spot))
		var hit := {"hit": true, "position": at, "snap_free": true}
		_hits.append(hit)
		_tools[i].handle_pointer(InputEventMouseMotion.new(), hit)
		var quote := _tools[i].get_cost_preview()
		total -= int(quote["total_cents"])
		var refusal := "" if bool(quote["valid"]) else str(quote["reason"])
		if refusal.is_empty():
			refusal = _crowding(spot, _sources[i].entry_id, _tools[i], filled)
		if not refusal.is_empty() and valid:
			valid = false
			reason = refusal
	if valid and not EconomyManager.can_afford(total):
		valid = false
		reason = "Not enough money: this costs %s." % EconomyManager.format_cents(total)


## The copies before this one also take places in the lot.
func _crowding(spot: Vector2, entry_id: StringName, tool: PropTool, filled: Dictionary) -> String:
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	var lot: ZoneParcel = null
	if parcels != null and parcels.has_method(&"parcel_at"):
		lot = parcels.call(&"parcel_at", spot) as ZoneParcel
	var lot_id: StringName = lot.id if lot != null else &""
	var kind := "%s/%s" % [lot_id, entry_id]
	var before := int(filled.get(String(lot_id), 0))
	var same := int(filled.get(kind, 0))
	filled[String(lot_id)] = before + 1
	filled[kind] = same + 1
	if tool.current_count() + before >= (tool.parcel_cap if lot != null else tool.loose_cap):
		return "There isn't room for all of these. Copy fewer, or pick another spot."
	if lot != null and _field.count_type_in_parcel(entry_id, lot_id) + same \
			>= PropCatalog.max_per_parcel(entry_id):
		return "This lot can't take that many of one kind. Copy fewer, or pick another spot."
	return ""


## All copies or none, as one undo step. Returns the new props.
func commit() -> Array[PropHandle]:
	var made: Array[PropHandle] = []
	if not valid or _hits.is_empty():
		var notice := {"severity": 1,
			"text": reason if not reason.is_empty() else "Drag the copy to an empty spot."}
		if not _hits.is_empty():
			notice["focus"] = _hits[0]["position"]
		EventBus.notice_posted.emit(notice)
		return made
	if CommandStack.is_group_open():
		return made
	CommandStack.begin_group(GROUP_LABEL)
	for i in _tools.size():
		# Judged again: the copy before it may have filled the lot.
		_tools[i].handle_pointer(InputEventMouseMotion.new(), _hits[i])
		if not _tools[i].commit():
			AbortGestureCommand.roll_back_group()
			made.clear()
			return made
		var at: Vector3 = _hits[i]["position"]
		made.append(_field.query_at(Vector2(at.x, at.z)))
	CommandStack.end_group()
	return made


## The hidden tools are nodes outside the tree.
func dispose() -> void:
	for tool in _tools:
		tool.free()
	_tools.clear()
