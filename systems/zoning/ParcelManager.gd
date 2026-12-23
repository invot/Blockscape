class_name ParcelManager
extends Node
## Parcel registry with a uniform 10 m index for O(1)-ish placement previews.
## Registers as ServiceLocator &"parcels" in _ready() and unregisters in _exit_tree().
## Works with zero roads (skills/04 §4): only evaluate_property() asks RoadService, and
## it skips access when there are none.
##
## Parcels are data, not nodes: one Resource per lot, never one Node3D per lot.
##
## The district's Allowed Building Pool (BC5.3) lives here too: one optional
## "district_pool" key in the same save section, written only when the pool has an
## entry or a growth seed. A Wave 4 section has no such key and loads with an
## empty pool, and a Wave 4 reader ignores the key, so the section version stays 2.

signal parcel_added(parcel_id: StringName)
signal parcel_removed(parcel_id: StringName)
## The zoned communities changed (one was zoned, removed or the set was replaced).
signal communities_changed()

const INDEX_CELL_SIZE := 10.0
## The parcel section's own format version. v2 adds the association/protection keys;
## a v1 section has none and loads with their defaults, so the step is additive.
const SAVE_VERSION := 2
## The provider contract the SaveService compares. It stays at 1: a v1 reader ignores
## the unknown v2 keys, and a v2 reader defaults the missing v1 keys, so no
## migrate_state() hook is needed. Bump this only when an old section cannot load.
const PROVIDER_VERSION := 1
const MIN_AREA_EPSILON := 0.01

## Which building uses each zone admits (skills/05 §6: "a Residential lot cannot take
## an industrial shell"). BuildingPlacer asks this before it quotes, so the rule lives
## here, with the zone data, and lane B needs no copy of it.
const ZONE_USES := {
	ZoneParcel.Zone.RESIDENTIAL: [&"residential", &"civic"],
	ZoneParcel.Zone.COMMERCIAL: [&"commercial", &"civic", &"mixed_use"],
	ZoneParcel.Zone.CIVIC: [&"civic"],
	ZoneParcel.Zone.INDUSTRIAL: [&"industrial"],
	ZoneParcel.Zone.PARK: [&"park"],
}

var _parcels: Dictionary = {} ## StringName -> ZoneParcel
var _ids: Array[StringName] = [] ## insertion order; the index and get_parcels() follow it
var _cells: Dictionary = {} ## Vector2i -> Array[StringName]
var _index_dirty: bool = true
var _revision: int = 0
## Per-lot change counter. A transaction guard reads one lot, so an edit to an
## unrelated lot cannot invalidate it (BC5 review D9).
var _parcel_revisions: Dictionary = {} ## StringName -> int
## Batch window (BC5.1 transaction): while a batch is open, mutations change the
## lot data but publish nothing and bump no revision. The outermost end_batch()
## announces each changed lot once on commit, or announces nothing on rollback.
var _batch_depth: int = 0
var _batch_touched: Array[StringName] = []
## Original registration index of each parcel remove_batch() returned, parallel to
## that call's result, so an undo can insert in the right order without rescanning.
var _last_removed_indices: Array[int] = []
## District Allowed Building Pool, restored by load_state() and edited by BC6.3.
var _building_pool: DistrictBuildingPool = DistrictBuildingPool.new()
## Zoned communities (user decision 2026-12-10): every lot and every building must
## sit inside one. Roads and paths may go anywhere. Each entry is
## {"id": StringName, "name": String, "polygon": PackedVector2Array}.
var _communities: Array[Dictionary] = []
var _community_revision := 0
## The rule is enforced in a played district (Main turns it on at launch). A bare
## manager, as the unit tests build it, keeps the old free-lot behaviour.
var enforce_communities := false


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


## Monotonic registry revision. A staged boundary edit records it and refuses to
## apply when any lot changed in between, so a stale plan fails cleanly.
func get_revision() -> int:
	return _revision


## How many times this one lot changed. 0 before its first change and after a
## clear(). A transaction records it for the lots it touched, so a touch on a
## different lot leaves the guard valid.
func get_parcel_revision(id: StringName) -> int:
	return int(_parcel_revisions.get(id, 0))


## Open one transaction window. Nested calls add depth: only the outermost
## end_batch() publishes. Every write between the two calls lands in the lot data
## at once, which is what keeps a failing composite invisible (BC5 review D4).
func begin_batch() -> void:
	_batch_depth += 1


## Close one window. With commit=true each changed lot gets one revision bump and
## one parcel_changed; with commit=false every pending announcement is discarded, so
## a rollback leaves the revision, the signals and the guard intact.
func end_batch(commit: bool = true) -> void:
	if _batch_depth <= 0:
		return
	_batch_depth -= 1
	if _batch_depth > 0:
		return
	var touched := _batch_touched.duplicate()
	_batch_touched.clear()
	if not commit:
		return
	touched.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for id in touched:
		_revision += 1
		_parcel_revisions[id] = int(_parcel_revisions.get(id, 0)) + 1
		EventBus.parcel_changed.emit(id)


func is_batching() -> bool:
	return _batch_depth > 0


## Record one lot change: a per-lot bump plus one announcement, or a deferred
## announcement while a batch is open.
func _changed(id: StringName) -> void:
	if _batch_depth > 0:
		if not _batch_touched.has(id):
			_batch_touched.append(id)
		return
	_revision += 1
	_parcel_revisions[id] = int(_parcel_revisions.get(id, 0)) + 1
	EventBus.parcel_changed.emit(id)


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


## Tail every single insert path shares: one staged row, then its revision and
## signals. register_batch() uses the same two halves, so a batch is fully staged
## before its first listener runs.
func _register(index: int, parcel: ZoneParcel) -> bool:
	if not _stage_parcel(index, parcel):
		return false
	_announce_registered(parcel.id)
	return true


## Insert one row (uniqueness, area floor, order, index dirty) without bumping the
## revision or publishing anything.
func _stage_parcel(index: int, parcel: ZoneParcel) -> bool:
	if not accepts_site(parcel):
		return false
	if enforce_communities and parcel.community_id == &"":
		parcel.community_id = community_for_outline(parcel.get_polygon())
	if _parcels.has(parcel.id):
		push_warning("ParcelManager: id '%s' already exists; parcel rejected." % parcel.id)
		return false
	if parcel.get_area() <= MIN_AREA_EPSILON:
		return false
	_ids.insert(clampi(index, 0, _ids.size()), parcel.id)
	_parcels[parcel.id] = parcel
	_index_dirty = true
	return true


## Drop a staged row again. Only the unreachable batch-rollback path needs it, so it
## publishes nothing and leaves the revision alone (none was bumped for this row).
func _unstage_parcel(id: StringName) -> void:
	_parcels.erase(id)
	_ids.erase(id)
	_index_dirty = true


## Bump one staged row's revision and announce it: parcel_added, then the bus
## signal, exactly the order single-parcel callers have always seen.
func _announce_registered(id: StringName) -> void:
	_revision += 1
	_parcel_revisions[id] = int(_parcel_revisions.get(id, 0)) + 1
	parcel_added.emit(id)
	EventBus.parcel_changed.emit(id)


func remove_parcel(id: StringName) -> bool:
	if not _parcels.has(id):
		return false
	if enforce_communities and not get_parcel(id).building_ids.is_empty():
		return false
	_parcels.erase(id)
	_ids.erase(id)
	_index_dirty = true
	_revision += 1
	parcel_removed.emit(id)
	EventBus.parcel_removed.emit(id)
	return true


# --- planner batches (CP2.4, CR-067) ----------------------------------------

## Register a planner's lots in one atomic step. Every parcel is validated first —
## non-null, non-empty id, polygon simple and above the area floor — and the call
## returns false without touching the registry when any of them fails, so a refused
## commit leaves no partial district behind. Given ids are kept verbatim (never
## re-issued; the caller commits `Ids.next()` ids once, skills/12 §2.2) and rows land
## in argument order at the tail. The spatial index is marked dirty once for the whole
## batch and rebuilds lazily on the next query. Every row and every revision is staged
## before the first signal, so a listener in the first parcel_added / parcel_changed
## already sees the complete batch (count, order, revision and a full spatial index);
## each lot then emits its own parcel_added / parcel_changed in argument order, the
## overlay debouncing them into one rebuild.
func register_batch(parcels: Array[ZoneParcel]) -> bool:
	if not _stage_batch(parcels):
		return false
	var announced: Array[StringName] = []
	for parcel in parcels:
		announced.append(parcel.id)
	_announce_batch_ids(announced)
	return true


## Stage a planner batch **without announcing it**: every row, revision and index flag
## lands exactly as `register_batch()` leaves them, and the call emits no
## `parcel_added` / `parcel_changed` at all. CP4.1's commit needs this so its lots are
## already registered when the treasury signal fires; the caller then publishes with
## `announce_batch()` once the whole community is written. A refused staging emits
## nothing either, so a rollback leaves no listener to correct.
func register_batch_deferred(parcels: Array[ZoneParcel]) -> bool:
	return _stage_batch(parcels)


## Publish a staged batch: one `parcel_added` and one `EventBus.parcel_changed` per id,
## in argument order. Ids that are not registered are skipped, so a caller can publish
## the batch it staged even after a partial rollback without inventing signals.
func announce_batch(ids: Array[StringName]) -> void:
	var announced: Array[StringName] = []
	for id in ids:
		if _parcels.has(id):
			announced.append(id)
	_announce_batch_ids(announced)


## Announce already-staged rows in argument order. The revisions were bumped by
## `_stage_batch()`; this only publishes.
func _announce_batch_ids(ids: Array[StringName]) -> void:
	for id in ids:
		parcel_added.emit(id)
		EventBus.parcel_changed.emit(id)


## Validate and stage every row plus its revision. No signal, no announcement: the
## caller owns publication. Shared by `register_batch()` and
## `register_batch_deferred()` so both keep the same all-or-nothing guarantee.
func _stage_batch(parcels: Array[ZoneParcel]) -> bool:
	if parcels.is_empty():
		return true
	var outlines: Array[PackedVector2Array] = []
	var seen: Dictionary = {}
	for parcel in parcels:
		if parcel == null or parcel.id == &"":
			push_warning("ParcelManager.register_batch(): a parcel has no id; batch refused.")
			return false
		if _parcels.has(parcel.id) or seen.has(parcel.id):
			push_warning("ParcelManager.register_batch(): id '%s' is not unique; batch refused." % parcel.id)
			return false
		var clean := ZoneParcel.canonical_outline(parcel.get_polygon(), 0.0)
		if clean.is_empty() or ZoneGeom.area(clean) <= MIN_AREA_EPSILON:
			push_warning("ParcelManager.register_batch(): parcel '%s' has no usable outline; batch refused." % parcel.id)
			return false
		if enforce_communities and community_for_outline(clean, parcel.community_id) == &"":
			return false
		seen[parcel.id] = true
		outlines.append(clean)

	for i in parcels.size():
		var parcel := parcels[i]
		parcel.assign_polygon(outlines[i], 0.0)
		if _stage_parcel(_ids.size(), parcel):
			continue
		# Unreachable after the validation above; if it ever fires, undo the rows this
		# call already staged so the promise "all or nothing" still holds.
		for j in i:
			_unstage_parcel(parcels[j].id)
		push_error("ParcelManager.register_batch(): '%s' failed after validation; batch rolled back." % parcel.id)
		return false

	# Every row is in the registry; stage the revisions too before the first signal, so
	# a listener that reads get_revision() or queries the index sees the finished batch
	# instead of a half-applied one. The index rebuilds once, on the first query.
	for parcel in parcels:
		_revision += 1
		_parcel_revisions[parcel.id] = int(_parcel_revisions.get(parcel.id, 0)) + 1
	_index_dirty = true
	return true


## Remove several lots in one atomic step and return them so undo can put them back.
## Every id must exist exactly once or nothing is removed and the result is empty.
## Returned parcels follow original registration order; get_last_removed_indices()
## gives the parallel indices, so `insert_parcel_at(index, parcel)` restores order
## exactly. Each lot emits its own parcel_removed / EventBus.parcel_removed.
func remove_batch(ids: Array[StringName]) -> Array[ZoneParcel]:
	var removed := _take_batch(ids)
	var announced: Array[StringName] = []
	for parcel in removed:
		if parcel != null:
			announced.append(parcel.id)
	for id in announced:
		parcel_removed.emit(id)
		EventBus.parcel_removed.emit(id)
	return removed


## Remove a staged batch **without announcing it**, for a commit that is rolling back
## before it ever published the reservation. Removes exactly what `remove_batch()`
## removes, in the same order, and emits nothing: a listener that never saw the add must
## not be told about the removal.
func remove_batch_deferred(ids: Array[StringName]) -> Array[ZoneParcel]:
	return _take_batch(ids)


## Publish removals staged by `remove_batch_deferred()` at the caller's single
## publication point, in argument order. Ids that are still registered are skipped, and
## a repeated id is announced once. Same signals `remove_batch()` emits
## (`parcel_removed` and `EventBus.parcel_removed`), so a listener cannot tell which
## entry point removed the lot.
func announce_removed_batch(ids: Array[StringName]) -> void:
	var announced: Array[StringName] = []
	for id in ids:
		if id == &"" or _parcels.has(id) or announced.has(id):
			continue
		announced.append(id)
	for id in announced:
		parcel_removed.emit(id)
		EventBus.parcel_removed.emit(id)


## Validate, erase and stage the revision for every id. Shared by `remove_batch()` and
## `remove_batch_deferred()`; neither publishes here.
func _take_batch(ids: Array[StringName]) -> Array[ZoneParcel]:
	var removed: Array[ZoneParcel] = []
	_last_removed_indices.clear()
	if ids.is_empty():
		return removed
	var wanted: Array[StringName] = []
	var seen: Dictionary = {}
	for id in ids:
		if seen.has(id) or not _parcels.has(id):
			return removed
		if enforce_communities and not get_parcel(id).building_ids.is_empty():
			return removed
		seen[id] = true
		wanted.append(id)
	wanted.sort_custom(func(a: StringName, b: StringName) -> bool: return _ids.find(a) < _ids.find(b))
	for id in wanted:
		removed.append(get_parcel(id))
		_last_removed_indices.append(_ids.find(id))
	for id in wanted:
		_parcels.erase(id)
		_ids.erase(id)
	_index_dirty = true
	_revision += 1
	return removed


## The registration indices of the parcels the last remove_batch() returned, in the
## same order. Empty when that call was refused or removed nothing.
func get_last_removed_indices() -> Array[int]:
	var out: Array[int] = []
	out.assign(_last_removed_indices)
	return out


## Lots that belong to one zoning community, in registration order. An empty id is
## never a community, so it returns nothing (ordinary lots stay with the Lots tool).
func community_parcels(community_id: StringName) -> Array[ZoneParcel]:
	var out: Array[ZoneParcel] = []
	if community_id == &"":
		return out
	for id in _ids:
		var parcel := get_parcel(id)
		if parcel != null and parcel.community_id == community_id:
			out.append(parcel)
	return out


## Notify listeners (overlay, HUD) that an existing parcel changed. The manager owns
## the signal, so RezoneCommand never emits EventBus directly (contract §3).
func touch(id: StringName) -> void:
	if _parcels.has(id):
		_changed(id)


## Replace one lot outline in place. The candidate is canonicalised with the same
## rule ZoneParcel stores (snap 0, dedupe, CCW), so a plan that staged
## canonical_outline() and this write record the same vertices: undo/redo compares them
## verbatim, the same rule as insert_parcel_at. Everything is validated before the
## write, so a refused call changes nothing — no polygon, revision, index or signal
## (BC4 review D5) — and a composite transaction can roll back around it. The floor
## here is MIN_AREA_EPSILON; the policy's 20 m² lot floor belongs to BuildingLotPolicy,
## so a plan enforces it and a direct caller must.
func apply_boundary_polygon(id: StringName, polygon: PackedVector2Array) -> bool:
	var parcel := get_parcel(id)
	if parcel == null:
		return false
	var clean := ZoneParcel.canonical_outline(polygon)
	if clean.is_empty() or ZoneGeom.area(clean) <= MIN_AREA_EPSILON:
		return false
	if enforce_communities:
		if community_for_outline(clean, parcel.community_id) == &"":
			return false
		var buildings := ServiceLocator.get_service(&"buildings")
		if buildings != null and buildings.has_method("get_instance"):
			for key in parcel.building_ids:
				var home := buildings.call("get_instance", key) as BuildingInstance
				if home != null and not contains_outline(clean, home.get_footprint_world()):
					return false
	if not parcel.assign_polygon(clean, 0.0):
		return false
	_index_dirty = true
	_changed(id)
	return true


# --- association and protection (BC4.4, consumed by BC5.3) ------------------

## Link a building to a lot. `protect` marks a manual placement, which locks the lot
## against automatic replacement.
func assign_building(parcel_id: StringName, building_id: StringName, protect: bool = false) -> bool:
	var parcel := get_parcel(parcel_id)
	if parcel == null or not parcel.assign_building(building_id, protect):
		return false
	touch(parcel_id)
	return true


## Unlink one building. The lot unlocks only when no other protected manual
## building remains there (DESIGN.md).
func release_building(parcel_id: StringName, building_id: StringName) -> bool:
	var parcel := get_parcel(parcel_id)
	if parcel == null or not parcel.release_building(building_id):
		return false
	touch(parcel_id)
	return true


func set_parcel_locked(parcel_id: StringName, value: bool) -> bool:
	var parcel := get_parcel(parcel_id)
	if parcel == null:
		return false
	if parcel.locked == value:
		return true
	parcel.set_locked(value)
	touch(parcel_id)
	return true


func set_parcel_provenance(parcel_id: StringName, value: StringName) -> bool:
	var parcel := get_parcel(parcel_id)
	if parcel == null:
		return false
	parcel.set_provenance(value)
	touch(parcel_id)
	return true


func is_parcel_locked(parcel_id: StringName) -> bool:
	var parcel := get_parcel(parcel_id)
	return parcel != null and parcel.is_locked()


func get_buildings_for(parcel_id: StringName) -> Array[StringName]:
	var parcel := get_parcel(parcel_id)
	if parcel == null:
		return []
	return parcel.get_building_ids()


## Lots that name `building_id`, in registration order. BC5.3 uses this to find the
## protected lot a manual building belongs to.
func get_parcels_for_building(building_id: StringName) -> Array[ZoneParcel]:
	var out: Array[ZoneParcel] = []
	if building_id == &"":
		return out
	for id in _ids:
		var parcel := get_parcel(id)
		if parcel != null and parcel.has_building(building_id):
			out.append(parcel)
	return out


# --- property: a primary and its accessories (BM3.4, CR-094) ------------------

## The buildings standing on a lot, by role. `structures` holds one row per building,
## ready for evaluate_property(). `orphan_ids` are accessories whose primary is gone.
func get_property(parcel_id: StringName) -> Dictionary:
	var structures: Array[Dictionary] = []
	var primary_id := &""
	var accessory_ids: Array[StringName] = []
	var orphan_ids: Array[StringName] = []
	var registry: Object = ServiceLocator.get_service(&"buildings")
	if registry != null and registry.has_method("get_instance"):
		for id in get_buildings_for(parcel_id):
			var instance: Variant = registry.call("get_instance", id)
			if instance is Object and is_instance_valid(instance):
				structures.append(_structure_row(id, parcel_id, instance))
	for row in structures:
		if row["primary_id"] == &"" and primary_id == &"":
			primary_id = row["id"]
	for row in structures:
		if row["primary_id"] == &"":
			continue
		if row["primary_id"] == primary_id:
			accessory_ids.append(row["id"])
		else:
			orphan_ids.append(row["id"])
	return {
		"primary_id": primary_id,
		"accessory_ids": accessory_ids,
		"orphan_ids": orphan_ids,
		"structures": structures,
	}


## Judge everything a lot will hold after an Apply, against the live district. The
## caller lists every structure that stays, changes or is new, and names what it
## demolishes in `removing`; this fills in neighbours, roads and live revisions.
## Reads only: nothing is linked, charged or announced.
func evaluate_property(
	parcel_id: StringName, structures: Array[Dictionary], request: Dictionary = {}
) -> Dictionary:
	var parcel := get_parcel(parcel_id)
	var live := request.duplicate()
	var registry: Object = ServiceLocator.get_service(&"buildings")
	var knows_buildings := registry != null and registry.has_method("get_instance")
	var own: Array[StringName] = []
	for id: Variant in request.get(PropertyLotRules.KEY_REMOVING, []):
		own.append(StringName(str(id)))
	var rect := Rect2()
	if parcel != null:
		rect = ZoneGeom.bounds(parcel.get_polygon())
	var rows: Array[Dictionary] = []
	for source in structures:
		var row := source.duplicate()
		var id := StringName(str(row.get("id", "")))
		own.append(id)
		if knows_buildings:
			var instance: Variant = registry.call("get_instance", id)
			row["revision"] = int(instance.get("revision")) if instance is Object else -1
		for piece: Variant in row.get("polygons", []):
			if piece is PackedVector2Array and (piece as PackedVector2Array).size() >= 3:
				rect = rect.merge(ZoneGeom.bounds(piece)) if rect.has_area() else ZoneGeom.bounds(piece)
		rows.append(row)
	for ground: Variant in [request.get(PropertyLotRules.KEY_SITE_POLYGON), request.get(BuildingLotPolicy.KEY_DRIVEWAY)]:
		if ground is PackedVector2Array and (ground as PackedVector2Array).size() >= 3:
			rect = rect.merge(ZoneGeom.bounds(ground))

	if parcel != null:
		live[BuildingLotPolicy.KEY_PARCEL_REVISION] = get_parcel_revision(parcel_id)
		if knows_buildings:
			var standing: Array[StringName] = []
			for id in parcel.building_ids:
				if registry.call("get_instance", id) != null:
					standing.append(id)
			live[PropertyLotRules.KEY_LIVE_IDS] = standing
	if enforce_communities:
		live[PropertyLotRules.KEY_STRICT_CONTAINMENT] = true
	if not live.has(BuildingLotPolicy.KEY_NEIGHBORS):
		live[BuildingLotPolicy.KEY_NEIGHBORS] = _property_neighbors(parcel_id, own, rect)
	if not live.has(BuildingLotPolicy.KEY_ROADS):
		# A district without roads is not judged on access, as in BuildingPlacer.
		var roads: Array = RoadService.query_edges_in_rect(rect.grow(BuildingLotPolicy.DEFAULT_ACCESS_DISTANCE_M))
		if not roads.is_empty() or not RoadService.get_segments().is_empty():
			live[BuildingLotPolicy.KEY_ROADS] = roads
	var site: Variant = request.get(PropertyLotRules.KEY_SITE_POLYGON)
	return BuildingLotPolicy.evaluate_property(
		rows, site if site is PackedVector2Array else PackedVector2Array(), parcel, live
	)


func _structure_row(id: StringName, parcel_id: StringName, instance: Object) -> Dictionary:
	var primary: Variant = instance.get("primary_id")
	var polygons: Array[PackedVector2Array] = []
	if instance.has_method("get_footprint_world"):
		polygons.append(instance.call("get_footprint_world"))
	var row := {
		"id": id,
		"primary_id": StringName(str(primary)) if primary != null else &"",
		"parcel_id": parcel_id,
		"polygons": polygons,
		"expected_revision": int(instance.get("revision")),
	}
	var blueprint: Variant = instance.get("blueprint")
	if blueprint is BuildingBlueprint:
		row["use_tag"] = (blueprint as BuildingBlueprint).use_tag
		row["height_m"] = (blueprint as BuildingBlueprint).total_height()
	return row


## Everybody else's lots and buildings near the proposal.
func _property_neighbors(parcel_id: StringName, own: Array[StringName], rect: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for other in parcels_in_rect(rect):
		if other.id != parcel_id:
			out.append({"id": other.id, "kind": &"parcel", "polygon": other.get_polygon()})
	var registry: Object = ServiceLocator.get_service(&"buildings")
	if registry == null or not registry.has_method("query_aabb"):
		return out
	for instance: Object in registry.call("query_aabb", rect.grow(BuildingLotPolicy.DEFAULT_APRON_REACH_M)):
		var id := StringName(str(instance.get("id")))
		if not own.has(id):
			out.append({"id": id, "kind": &"building", "polygon": instance.call("get_footprint_world")})
	return out


## Drop everything. Used by load_state; emits parcel_removed per lot.
func clear() -> void:
	var removed := _ids.duplicate()
	_parcels.clear()
	_ids.clear()
	_cells.clear()
	_building_pool = DistrictBuildingPool.new()
	_auto_fill_off.clear()
	_index_dirty = false
	_revision += 1
	_parcel_revisions.clear()
	_last_removed_indices.clear()
	if not _communities.is_empty():
		_communities.clear()
		_community_revision += 1
		communities_changed.emit()
	_batch_touched.clear()
	for id in removed:
		parcel_removed.emit(id)
		EventBus.parcel_removed.emit(id)


# --- zoned communities -------------------------------------------------------

func get_communities() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for community in _communities:
		out.append(community.duplicate())
	return out


func get_community_count() -> int:
	return _communities.size()


func get_community_revision() -> int:
	return _community_revision


func get_community(id: StringName) -> Dictionary:
	for community in _communities:
		if community["id"] == id:
			return community.duplicate()
	return {}


## Zone a community over `polygon` (clipped to the district). Returns its id, or an
## empty id when the area is too small. `forced_id` restores a saved or undone one.
func add_community(polygon: PackedVector2Array, community_name: String = "", forced_id: StringName = &"") -> StringName:
	var bounds := GridManager.get_bounds()
	var clipped := Geom2D.to_ccw(polygon) if bounds.encloses(ZoneGeom.bounds(polygon)) else ZoneGeom.clip_to_rect(polygon, bounds)
	if clipped.size() < 3 or absf(Geom2D.signed_area(clipped)) < 25.0:
		return &""
	var id := forced_id if forced_id != &"" else Ids.next(&"community")
	if community_name.is_empty():
		community_name = "Community %d" % (_communities.size() + 1)
	_communities.append({"id": id, "name": community_name, "polygon": clipped})
	_community_revision += 1
	communities_changed.emit()
	return id


## Insert a community at `index` (an undo restores the original order).
func insert_community(index: int, community: Dictionary) -> bool:
	if community.is_empty() or not community.has("id"):
		return false
	_communities.insert(clampi(index, 0, _communities.size()), community.duplicate())
	_community_revision += 1
	communities_changed.emit()
	return true


func get_community_index(id: StringName) -> int:
	for i in _communities.size():
		if _communities[i]["id"] == id:
			return i
	return -1


func remove_community(id: StringName) -> bool:
	var index := get_community_index(id)
	if index < 0:
		return false
	_communities.remove_at(index)
	_community_revision += 1
	communities_changed.emit()
	return true


## The community under a district point, or {}.
func community_at(world_xz: Vector2) -> Dictionary:
	for i in range(_communities.size() - 1, -1, -1):
		if Geometry2D.is_point_in_polygon(world_xz, _communities[i]["polygon"]):
			return _communities[i].duplicate()
	return {}


## Containment uses the whole outline, including edges crossing a concavity.
## Shared borders count. A union of adjacent communities is never a single site.
static func contains_outline(outer: PackedVector2Array, inner: PackedVector2Array) -> bool:
	if outer.size() < 3 or inner.size() < 3:
		return false
	if not ZoneGeom.bounds(outer).grow(0.002).encloses(ZoneGeom.bounds(inner)):
		return false
	for part in Geometry2D.clip_polygons(inner, outer):
		if absf(Geom2D.signed_area(part)) > 0.001:
			return false
	return true


func community_for_outline(polygon: PackedVector2Array, owner: StringName = &"") -> StringName:
	for row in _communities:
		if (owner == &"" or owner == row.id) and contains_outline(row.polygon, polygon):
			return row.id
	return &""


func is_inside_communities(polygon: PackedVector2Array) -> bool:
	return not enforce_communities or community_for_outline(polygon) != &""


func accepts_site(parcel: ZoneParcel) -> bool:
	return parcel != null and (not enforce_communities or community_for_outline(parcel.get_polygon(), parcel.community_id) != &"")


## The parts of `polygon` that fall inside a community, largest first. Returns
## [polygon] unchanged while the rule is off.
func clip_to_communities(polygon: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if not enforce_communities:
		out.append(polygon)
		return out
	for community in _communities:
		# Two simple polygons intersect into outlines only, never holes.
		for piece in Geometry2D.intersect_polygons(polygon, community["polygon"]):
			out.append(piece)
	return out


## Lots that already exist outside every community (a scenario's starting layout or
## an older save) get a community drawn around them, so the rule never strands them.
func ensure_communities_cover_parcels(margin: float = 6.0) -> int:
	var added := 0
	for id in _ids:
		var parcel := get_parcel(id)
		if parcel == null:
			continue
		var polygon := parcel.get_polygon()
		if is_inside_communities_ignoring_rule(polygon):
			continue
		var bounds := Rect2(polygon[0], Vector2.ZERO)
		for point in polygon:
			bounds = bounds.expand(point)
		bounds = bounds.grow(margin)
		var rect := PackedVector2Array([
			bounds.position,
			Vector2(bounds.end.x, bounds.position.y),
			bounds.end,
			Vector2(bounds.position.x, bounds.end.y),
		])
		if add_community(rect) != &"":
			added += 1
	return added


func is_inside_communities_ignoring_rule(polygon: PackedVector2Array) -> bool:
	var was := enforce_communities
	enforce_communities = true
	var inside := is_inside_communities(polygon)
	enforce_communities = was
	return inside


# --- which lot types fill themselves ------------------------------------------
#
# The player chooses per zone, saved with the district. A scenario may fix the
# choice instead: the lock is the scenario's, so it is neither saved here nor
# touched by clear(), and the player's own setting is ignored while it holds.

signal auto_fill_changed()

var _auto_fill_off: Array[int] = []
var _auto_fill_locked := false
var _auto_fill_locked_off: Array[int] = []


func is_auto_fill_enabled(zone_value: int) -> bool:
	return not get_auto_fill_off_zones().has(zone_value)


func is_auto_fill_locked() -> bool:
	return _auto_fill_locked


## The zones whose empty lots growth must leave alone.
func get_auto_fill_off_zones() -> Array[int]:
	return (_auto_fill_locked_off if _auto_fill_locked else _auto_fill_off).duplicate()


## The player's choice. False when a scenario holds it or nothing would change.
func set_auto_fill(zone_value: int, enabled: bool) -> bool:
	if _auto_fill_locked or zone_value < 0 or zone_value >= ZoneParcel.Zone.size():
		return false
	if enabled != _auto_fill_off.has(zone_value):
		return false
	if enabled:
		_auto_fill_off.erase(zone_value)
	else:
		_auto_fill_off.append(zone_value)
		_auto_fill_off.sort()
	auto_fill_changed.emit()
	return true


func lock_auto_fill(off_zones: Array[int]) -> void:
	_auto_fill_locked = true
	_auto_fill_locked_off = off_zones.duplicate()
	auto_fill_changed.emit()


func unlock_auto_fill() -> void:
	_auto_fill_locked = false
	_auto_fill_locked_off.clear()
	auto_fill_changed.emit()


# --- district building pool (BC5.3) -----------------------------------------

## The district's pool object. Callers may stage edits on it; persist with save().
func seed_growth_library() -> void:
	if not _building_pool.is_empty():
		return
	for design in [&"stock_cottage", &"stock_garden_house", &"stock_row_house", &"stock_duplex",
			&"stock_cafe", &"stock_bakery_shop", &"stock_office", &"stock_office_tower",
			&"stock_clinic", &"stock_library", &"stock_workshop", &"stock_warehouse"]:
		_building_pool.add_entry(design)


func get_building_pool() -> DistrictBuildingPool:
	return _building_pool


## Replace the pool object. A null value empties it. The district keeps the
## reference, so a caller that wants rollback passes a duplicate_pool().
func set_building_pool(pool: DistrictBuildingPool) -> void:
	_building_pool = pool if pool != null else DistrictBuildingPool.new()


## Deterministic growth seed (BC5.3/BC6.2). Stored with the pool.
func get_growth_seed() -> int:
	return _building_pool.get_seed()


func set_growth_seed(value: int) -> void:
	_building_pool.set_seed(value)


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return PROVIDER_VERSION


func save_state() -> Dictionary:
	var rows: Array = []
	for id in _ids:
		var parcel := get_parcel(id)
		if parcel == null:
			continue
		var building_ids: Array = []
		for building_id in parcel.building_ids:
			building_ids.append(String(building_id))
		var protected_ids: Array = []
		for building_id in parcel.protected_building_ids:
			protected_ids.append(String(building_id))
		# CP2.4 plan fields. Defaults are written too: a v2 reader defaults a missing
		# key, so this stays additive and needs no version bump (skills/01 §5b).
		rows.append({
			"id": String(parcel.id),
			"polygon": parcel.get_polygon(),
			"zone": int(parcel.zone),
			"subdivision_id": String(parcel.subdivision_id),
			"density": parcel.density,
			"locked": parcel.locked,
			"provenance": String(parcel.provenance),
			"building_ids": building_ids,
			"protected_building_ids": protected_ids,
			"community_id": String(parcel.community_id),
			"lot_key": String(parcel.lot_key),
			"frontage_dir": parcel.frontage_dir,
			"access_dir": parcel.access_dir,
			"garage": String(parcel.garage),
			"setbacks_m": parcel.setbacks_m,
			"pinned": parcel.pinned,
		})
	var section := {"save_version": SAVE_VERSION, "parcels": rows}
	# BC5.3: an optional key. Written only when the district has a pool or a seed,
	# so a Wave 4 section is byte-identical and loads with an empty pool.
	if not _building_pool.is_empty() or _building_pool.get_seed() != 0:
		section["district_pool"] = _building_pool.to_state()
	# Optional and additive too: only a district that turned a lot type off writes it.
	if not _auto_fill_off.is_empty():
		section["auto_fill_off"] = _auto_fill_off.duplicate()
	# Optional and additive, like the pool: a district with no community writes no key.
	if not _communities.is_empty():
		var communities: Array = []
		for community in _communities:
			communities.append({
				"id": String(community["id"]),
				"name": str(community.get("name", "")),
				"polygon": community["polygon"],
			})
		section["communities"] = communities
	return section


func load_state(state: Dictionary) -> Error:
	clear()
	# A v1 section carries no version and no association keys. Default their values
	# per row below, so an old city loads exactly as it was saved: unprotected and
	# with an unknown origin, never a guessed `drawn`.
	var version := int(state.get("save_version", 1))
	var rows: Array = state.get("parcels", [])
	# The pool is optional and additive; a missing key clears it (a load replaces
	# the district). A malformed pool is reported by its own loader, never here.
	var pool_value: Variant = state.get("district_pool", {})
	if pool_value is Dictionary and not (pool_value as Dictionary).is_empty():
		_building_pool.load_state(pool_value as Dictionary)
	var off_value: Variant = state.get("auto_fill_off", [])
	if off_value is Array:
		for raw in off_value as Array:
			var zone_value := int(raw)
			if zone_value >= 0 and zone_value < ZoneParcel.Zone.size() and not _auto_fill_off.has(zone_value):
				_auto_fill_off.append(zone_value)
	var community_rows: Variant = state.get("communities", [])
	if community_rows is Array:
		for raw in community_rows:
			if not (raw is Dictionary):
				continue
			var polygon: Variant = (raw as Dictionary).get("polygon", PackedVector2Array())
			if polygon is PackedVector2Array:
				var loaded_id := StringName(str((raw as Dictionary).get("id", "")))
				var made := add_community(polygon, str((raw as Dictionary).get("name", "")), loaded_id)
				if made == &"" and (polygon as PackedVector2Array).size() >= 3:
					# A saved row is already trusted and clipped. `add_community()` runs it through
					# Godot's clipper again, which can drop a long arc-sampled ring and silently lose
					# the row on reload; keep the saved ring exactly instead.
					if loaded_id == &"":
						loaded_id = Ids.next(&"community")
					insert_community(_communities.size(), {
						"id": loaded_id,
						"name": str((raw as Dictionary).get("name", "")),
						"polygon": Geom2D.to_ccw(polygon as PackedVector2Array),
					})
				if loaded_id != &"":
					Ids.observe(loaded_id)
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
		parcel.locked = bool(entry.get("locked", false))
		parcel.provenance = _loaded_provenance(entry, version)
		parcel.building_ids.assign(_loaded_ids(entry.get("building_ids", [])))
		parcel.protected_building_ids.assign(_loaded_ids(entry.get("protected_building_ids", [])))
		# CP2.4 plan fields. An older save has none of these keys; the defaults keep
		# the lot an ordinary, unpinned, community-free parcel.
		parcel.community_id = _loaded_string_name(entry.get("community_id", &""))
		parcel.lot_key = _loaded_string_name(entry.get("lot_key", &""))
		parcel.frontage_dir = _loaded_vector2(entry.get("frontage_dir", Vector2.ZERO))
		parcel.access_dir = _loaded_vector2(entry.get("access_dir", Vector2.ZERO))
		parcel.garage = _loaded_string_name(entry.get("garage", &""))
		parcel.setbacks_m = _loaded_vector3(entry.get("setbacks_m", Vector3.ZERO))
		parcel.pinned = bool(entry.get("pinned", false))
		# A protected id must also be associated, and a protected building keeps the
		# lock alive even if a hand-edited file forgot the flag.
		for building_id in parcel.protected_building_ids.duplicate():
			if not parcel.building_ids.has(building_id):
				parcel.protected_building_ids.erase(building_id)
		if not parcel.protected_building_ids.is_empty():
			parcel.locked = true
		if not _register(_ids.size(), parcel):
			continue
		# A loaded id must never be handed out again by Ids.next().
		Ids.observe(parcel.id)
	return OK


## A v1 row has no provenance key: its origin is unknown, not `drawn`, so BC5.3 can
## tell an old lot from one the player drew in this build.
## A StringName key from a save row; anything else loads as the "unset" id, so one
## malformed field never fails the whole load (contract §5b).
func _loaded_string_name(value: Variant) -> StringName:
	if value is StringName:
		return value
	if value is String:
		return StringName(value)
	return &""


func _loaded_vector2(value: Variant) -> Vector2:
	return value if value is Vector2 else Vector2.ZERO


func _loaded_vector3(value: Variant) -> Vector3:
	return value if value is Vector3 else Vector3.ZERO


func _loaded_provenance(entry: Dictionary, version: int) -> StringName:
	if entry.has("provenance"):
		return StringName(str(entry.get("provenance")))
	return ZoneParcel.PROVENANCE_LEGACY if version < 2 else ZoneParcel.PROVENANCE_DRAWN


## Building-id rows from a save, deduped and with empty entries dropped. A malformed
## entry is skipped: one bad id must not fail the whole load (contract §5b).
func _loaded_ids(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if not (value is Array):
		return out
	for raw in value as Array:
		var id := StringName(str(raw))
		if id != &"" and not out.has(id):
			out.append(id)
	return out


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
