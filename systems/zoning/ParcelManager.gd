class_name ParcelManager
extends Node
## Parcel registry with a uniform 10 m index for O(1)-ish placement previews.
## Registers as ServiceLocator &"parcels" in _ready() and unregisters in _exit_tree().
## Works with zero roads: nothing here knows RoadService exists (skills/04 §4).
##
## Parcels are data, not nodes: one Resource per lot, never one Node3D per lot.

signal parcel_added(parcel_id: StringName)
signal parcel_removed(parcel_id: StringName)

const INDEX_CELL_SIZE := 10.0
const SAVE_VERSION := 1
const MIN_AREA_EPSILON := 0.01

## Which building uses each zone admits (skills/05 §6: "a Residential lot cannot take
## an industrial shell"). BuildingPlacer asks this before it quotes, so the rule lives
## here, with the zone data, and lane B needs no copy of it.
const ZONE_USES := {
	ZoneParcel.Zone.RESIDENTIAL: [&"residential", &"civic"],
	ZoneParcel.Zone.COMMERCIAL: [&"commercial", &"civic"],
	ZoneParcel.Zone.CIVIC: [&"civic"],
	ZoneParcel.Zone.INDUSTRIAL: [&"industrial"],
	ZoneParcel.Zone.PARK: [&"park"],
}

var _parcels: Dictionary = {} ## StringName -> ZoneParcel
var _ids: Array[StringName] = [] ## insertion order; the index and get_parcels() follow it
var _cells: Dictionary = {} ## Vector2i -> Array[StringName]
var _index_dirty: bool = true


func _ready() -> void:
	ServiceLocator.register(&"parcels", self)
	SaveService.register_provider(&"parcels", self)


func _exit_tree() -> void:
	ServiceLocator.unregister(&"parcels", self)
	SaveService.unregister_provider(&"parcels")


# --- queries ----------------------------------------------------------------

func get_parcels() -> Array[ZoneParcel]:
	var out: Array[ZoneParcel] = []
	for id in _ids:
		var parcel: Variant = _parcels.get(id)
		if parcel != null:
			out.append(parcel as ZoneParcel)
	return out


func get_parcel(id: StringName) -> ZoneParcel:
	var parcel: Variant = _parcels.get(id)
	if parcel == null:
		return null
	return parcel as ZoneParcel


func get_count() -> int:
	return _ids.size()


## Registration order position, -1 when absent. Commands record it so an undone
## erase restores the original order, not just the id.
func get_parcel_index(id: StringName) -> int:
	return _ids.find(id)


func get_total_area_m2() -> float:
	var total := 0.0
	for id in _ids:
		var parcel := get_parcel(id)
		if parcel != null:
			total += parcel.get_area()
	return total


## First registered parcel containing the point, or null.
func parcel_at(world_xz: Vector2) -> ZoneParcel:
	_ensure_index()
	var ids: Array = _cells.get(_cell_of(world_xz), [])
	for id in ids:
		var parcel := get_parcel(id)
		if parcel != null and Geom2D.point_in_polygon(world_xz, parcel.get_polygon()):
			return parcel
	return null


func get_zone_at(world_xz: Vector2) -> int:
	var parcel := parcel_at(world_xz)
	if parcel == null:
		return -1
	return int(parcel.zone)


## Whether a lot zoned `zone_value` may host a building whose use is `use_tag`.
## Unzoned ground (-1) and an unset tag allow everything: zoning is optional in 0.1,
## and a blueprint that names no use makes no claim. An unknown zone (a newer save)
## is also permissive — a load must never make a district unbuildable.
func zone_allows_use(zone_value: int, use_tag: StringName) -> bool:
	if use_tag == &"":
		return true
	var allowed: Variant = ZONE_USES.get(zone_value)
	if allowed == null:
		return true
	return (allowed as Array).has(use_tag)


## Parcels whose polygon overlaps `rect` with positive area (touching is not in).
func parcels_in_rect(rect: Rect2) -> Array[ZoneParcel]:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return []
	return parcels_intersecting_polygon(ZoneGeom.rect_polygon(rect))


## Parcels overlapping `poly` with positive area. Broad phase through the index,
## exact test through Geometry2D — the same predicate parcel_at() agrees with.
func parcels_intersecting_polygon(poly: PackedVector2Array) -> Array[ZoneParcel]:
	var out: Array[ZoneParcel] = []
	if poly.size() < 3:
		return out
	var rect := ZoneGeom.bounds(poly)
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return out
	_ensure_index()
	var seen: Dictionary = {}
	for cell in _cells_in_rect(rect):
		var ids: Array = _cells.get(cell, [])
		for id in ids:
			if seen.has(id):
				continue
			seen[id] = true
			var parcel := get_parcel(id)
			if parcel != null and ZoneGeom.overlaps(parcel.get_polygon(), poly):
				out.append(parcel)
	return out


# --- mutations --------------------------------------------------------------

## Sanitise (snap + dedupe + CCW) and register. False for a taken id or bad polygon.
## Snapping happens here and in the tool, never on restore: undo/redo and load must
## put the recorded vertices back verbatim, or a 0.25 m lot reloaded at 1.0 m moves.
func add_parcel(parcel: ZoneParcel) -> bool:
	if parcel == null:
		return false
	if not parcel.assign_polygon(parcel.get_polygon(), GridManager.grid_snap_increment):
		push_warning("ParcelManager: parcel '%s' has an invalid polygon; rejected." % parcel.id)
		return false
	return insert_parcel_at(_ids.size(), parcel)


## Store an existing parcel verbatim at a chosen order position. No grid snapping:
## this is the path undo/redo and save/load take, and both must be byte-exact.
func insert_parcel_at(index: int, parcel: ZoneParcel) -> bool:
	if parcel == null or parcel.id == &"":
		return false
	if not parcel.assign_polygon(parcel.get_polygon(), 0.0):
		push_warning("ParcelManager: parcel '%s' has an invalid polygon; rejected." % parcel.id)
		return false
	return _register(index, parcel)


## Tail every insert path shares: uniqueness, area floor, order, index, signals.
func _register(index: int, parcel: ZoneParcel) -> bool:
	if _parcels.has(parcel.id):
		push_warning("ParcelManager: id '%s' already exists; parcel rejected." % parcel.id)
		return false
	if parcel.get_area() <= MIN_AREA_EPSILON:
		return false

	_ids.insert(clampi(index, 0, _ids.size()), parcel.id)
	_parcels[parcel.id] = parcel
	_index_dirty = true
	parcel_added.emit(parcel.id)
	EventBus.parcel_changed.emit(parcel.id)
	return true


func remove_parcel(id: StringName) -> bool:
	if not _parcels.has(id):
		return false
	_parcels.erase(id)
	_ids.erase(id)
	_index_dirty = true
	parcel_removed.emit(id)
	EventBus.parcel_removed.emit(id)
	return true


## Notify listeners (overlay, HUD) that an existing parcel changed. The manager owns
## the signal, so RezoneCommand never emits EventBus directly (contract §3).
func touch(id: StringName) -> void:
	if _parcels.has(id):
		EventBus.parcel_changed.emit(id)


## Drop everything. Used by load_state; emits parcel_removed per lot.
func clear() -> void:
	var removed := _ids.duplicate()
	_parcels.clear()
	_ids.clear()
	_cells.clear()
	_index_dirty = false
	for id in removed:
		parcel_removed.emit(id)
		EventBus.parcel_removed.emit(id)


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	var rows: Array = []
	for id in _ids:
		var parcel := get_parcel(id)
		if parcel == null:
			continue
		rows.append({
			"id": String(parcel.id),
			"polygon": parcel.get_polygon(),
			"zone": int(parcel.zone),
			"subdivision_id": String(parcel.subdivision_id),
			"density": parcel.density,
		})
	return {"parcels": rows}


func load_state(state: Dictionary) -> Error:
	clear()
	var rows: Array = state.get("parcels", [])
	for row in rows:
		if not (row is Dictionary):
			push_warning("ParcelManager.load_state(): skipping a non-dictionary row.")
			continue
		var entry: Dictionary = row
		var parcel := ZoneParcel.new()
		parcel.id = StringName(str(entry.get("id", "")))
		if parcel.id == &"":
			parcel.id = Ids.next(&"parcel")
		var polygon_value: Variant = entry.get("polygon", PackedVector2Array())
		if not (polygon_value is PackedVector2Array):
			push_warning("ParcelManager.load_state(): parcel '%s' has no polygon; skipped." % parcel.id)
			continue
		if not parcel.assign_polygon(polygon_value, 0.0):
			push_warning("ParcelManager.load_state(): parcel '%s' has an invalid polygon; skipped." % parcel.id)
			continue
		var zone_value := clampi(int(entry.get("zone", int(ZoneParcel.Zone.RESIDENTIAL))), 0, ZoneParcel.Zone.size() - 1)
		parcel.zone = zone_value as ZoneParcel.Zone
		parcel.subdivision_id = StringName(str(entry.get("subdivision_id", "")))
		parcel.density = clampi(int(entry.get("density", 0)), 0, 2)
		if not _register(_ids.size(), parcel):
			continue
		# A loaded id must never be handed out again by Ids.next().
		Ids.observe(parcel.id)
	return OK


# --- index ------------------------------------------------------------------

func _ensure_index() -> void:
	if not _index_dirty:
		return
	_cells.clear()
	for id in _ids:
		var parcel := get_parcel(id)
		if parcel == null:
			continue
		var rect := ZoneGeom.bounds(parcel.get_polygon())
		for cell in _cells_in_rect(rect):
			if not _cells.has(cell):
				_cells[cell] = []
			(_cells[cell] as Array).append(id)
	_index_dirty = false


func _cells_in_rect(rect: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var min_cell := _cell_of(rect.position)
	var max_cell := _cell_of(rect.end)
	for x in range(min_cell.x, max_cell.x + 1):
		for y in range(min_cell.y, max_cell.y + 1):
			out.append(Vector2i(x, y))
	return out


func _cell_of(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / INDEX_CELL_SIZE), floori(point.y / INDEX_CELL_SIZE))
