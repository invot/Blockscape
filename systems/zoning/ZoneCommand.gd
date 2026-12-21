class_name ZoneCommand
extends EditorCommand
## Create or delete zoned lots. The whole parcel is snapshotted so undo restores the
## exact polygon, zone, density and id — building and inspection references survive
## (skills/04 §6). Cost is applied inside execute() and reversed inside undo(); the
## stack never touches EconomyManager.
##
## Fees are per square metre with a per-zone multiplier; PARK is free. Erase refunds
## the same schedule, so create -> erase is net zero and an undone erase re-charges
## exactly what it refunded.

const FEE_CENTS_PER_M2 := 1500 ## §15 / m² before the zone multiplier
const ZONE_FEE_RATE := [1.0, 1.4, 0.8, 1.6, 0.0] ## Residential, Commercial, Civic, Industrial, Park

enum Kind { CREATE, DELETE }

var kind: Kind = Kind.CREATE
var manager: ParcelManager = null
var _fitted := false
## Terrain undo token for the pads levelled under newly created lots.
var _grading: Variant = null
var _entries: Array[Dictionary] = [] ## [{"parcel": ZoneParcel snapshot, "index": int}]


static func zone_rate(zone_value: int) -> float:
	return float(ZONE_FEE_RATE[clampi(zone_value, 0, ZONE_FEE_RATE.size() - 1)])


## The one fee function: the tool's preview and the command's charge both call it.
static func quote_fee_cents(zone_value: int, area_m2: float) -> int:
	var rate := zone_rate(zone_value)
	if rate <= 0.0 or area_m2 <= 0.0:
		return 0
	return roundi(FEE_CENTS_PER_M2 * rate * area_m2)


## One new lot. `index` is where the registry should hold it (-1 = append).
## Snapping happens on the snapshot too, so a direct caller cannot slip an unsnapped
## polygon past the registry and the quoted fee always matches the stored area.
static func create(p_target: ParcelManager, parcel: ZoneParcel, index: int = -1) -> ZoneCommand:
	var command := ZoneCommand.new(&"zone_create", 0)
	command.kind = Kind.CREATE
	command.manager = p_target
	if parcel != null:
		var snapshot := parcel.duplicate_parcel()
		if not snapshot.assign_polygon(snapshot.get_polygon(), GridManager.grid_snap_increment):
			return command
		var start_index := index
		if start_index < 0:
			start_index = p_target.get_count() if p_target != null else 0
		command._entries.append({"parcel": snapshot, "index": start_index})
		command.cost_cents = -quote_fee_cents(int(snapshot.zone), snapshot.get_area())
	return command


## One gesture that removes whole parcels, however many it hit. Ascending index
## order on restore keeps the registry order stable.
static func erase(p_target: ParcelManager, parcels: Array[ZoneParcel]) -> ZoneCommand:
	var command := ZoneCommand.new(&"zone_delete", 0)
	command.kind = Kind.DELETE
	command.manager = p_target
	var refund := 0
	for parcel in parcels:
		if parcel == null:
			continue
		var index := p_target.get_parcel_index(parcel.id) if p_target != null else -1
		command._entries.append({"parcel": parcel.duplicate_parcel(), "index": index})
		refund += quote_fee_cents(int(parcel.zone), parcel.get_area())
	command._entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("index", 0)) < int(b.get("index", 0))
	)
	command.cost_cents = refund
	return command


## Fitted frontages already use the snapped centre. Snapping individual
## corners again would move shared fences and cut into diagonal roads.
static func fitted_row(target: ParcelManager, parcels: Array[ZoneParcel]) -> ZoneCommand:
	var command := ZoneCommand.new(&"zone_create", 0)
	command.manager = target
	command._fitted = true
	for parcel in parcels:
		command._entries.append({"parcel": parcel.duplicate_parcel(),
			"index": target.get_count() + command._entries.size()})
		command.cost_cents -= quote_fee_cents(int(parcel.zone), parcel.get_area())
	return command


func _row_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for index in _entries.size():
		ids.append(_entry_parcel(index).id)
	return ids


func execute() -> bool:
	if manager == null or not is_instance_valid(manager):
		return false
	if _entries.is_empty():
		return false
	if kind == Kind.CREATE:
		return _execute_create()
	return _execute_delete()


func undo() -> bool:
	if manager == null or not is_instance_valid(manager):
		return false
	if _fitted:
		if manager.remove_batch(_row_ids()).is_empty():
			return false
		SiteGrading.undo(_grading)
		return _apply_cost(-cost_cents)
	if kind == Kind.CREATE:
		var parcel := _entry_parcel(0)
		if parcel == null or not manager.remove_parcel(parcel.id):
			return false
		SiteGrading.undo(_grading)
		return _apply_cost(-cost_cents)
	return _undo_delete()


func get_description() -> String:
	if _fitted and _entries.size() > 1:
		return "Place %d lots" % _entries.size()
	if kind == Kind.CREATE:
		var parcel := _entry_parcel(0)
		if parcel == null:
			return "Zone lot"
		return "Zone %s lot (%.0f m²)" % [ZoneParcel.zone_name(int(parcel.zone)), parcel.get_area()]
	var area := 0.0
	for entry in _entries:
		var parcel := entry.get("parcel") as ZoneParcel
		if parcel != null:
			area += parcel.get_area()
	return "Erase %d lot(s) (%.0f m²)" % [_entries.size(), area]


func to_dict() -> Dictionary:
	var rows: Array = []
	for entry in _entries:
		var parcel := entry.get("parcel") as ZoneParcel
		if parcel == null:
			continue
		var flat: Array = []
		for point in parcel.get_polygon():
			flat.append([point.x, point.y])
		rows.append({
			"id": String(parcel.id),
			"polygon": flat,
			"zone": int(parcel.zone),
			"density": parcel.density,
			"index": int(entry.get("index", -1)),
		})
	return {
		"kind": "zone_create" if kind == Kind.CREATE else "zone_delete",
		"cost_cents": cost_cents,
		"parcels": rows,
	}


func _execute_create() -> bool:
	for entry in _entries:
		var target := entry.get("parcel") as ZoneParcel
		if not manager.accepts_site(target):
			if target != null:
				_post_parcel_notice("Draw a community first. The entire lot must fit inside it.", 1, target)
			return false
	if _fitted:
		var copies: Array[ZoneParcel] = []
		for i in _entries.size():
			var parcel := _entry_parcel(i)
			if manager.get_parcel(parcel.id) != null or not manager.parcels_intersecting_polygon(parcel.get_polygon()).is_empty():
				_post_parcel_notice("This spot already has a lot or overlaps one. Try the next open space.", 1, parcel)
				return false
			copies.append(parcel.duplicate_parcel())
		if not manager.register_batch_deferred(copies):
			_post_parcel_notice("Some lots in this row can't be placed. Try a shorter row or a smaller lot.", 1, _entry_parcel(0))
			return false
		if not _apply_cost(cost_cents):
			manager.remove_batch_deferred(_row_ids())
			_post_parcel_notice(_not_enough_money_text(-cost_cents, EconomyManager.get_balance_cents()), 1, _entry_parcel(0))
			return false
		manager.announce_batch(_row_ids())
		_level_lots()
		return true
	var snapshot := _entry_parcel(0)
	if snapshot == null:
		return false
	if manager.get_parcel(snapshot.id) != null:
		_post_parcel_notice("This lot is already on the map. Try a clear spot.", 1, snapshot)
		return false
	var copy := snapshot.duplicate_parcel()
	if not manager.insert_parcel_at(int(_entries[0].get("index", -1)), copy):
		_post_parcel_notice("Lots can't overlap a road or another lot. Try a clear spot.", 1, copy)
		return false
	if not _apply_cost(cost_cents):
		manager.remove_parcel(copy.id)
		_post_parcel_notice(_not_enough_money_text(-cost_cents, EconomyManager.get_balance_cents()), 1, snapshot)
		return false
	_level_lots()
	return true


## Level a pad under each new lot. A redo re-applies the same ground.
func _level_lots() -> void:
	if _grading != null:
		SiteGrading.redo(_grading)
		return
	var polygons: Array = []
	for index in _entries.size():
		polygons.append(_entry_parcel(index).get_polygon())
	_grading = SiteGrading.apply_to_terrain(SiteGrading.lot_site(polygons, _row_ids()))


func _execute_delete() -> bool:
	# Refuse the whole gesture when any lot is already gone: a partial delete would
	# refund more than undo re-charges.
	for entry in _entries:
		var snapshot := entry.get("parcel") as ZoneParcel
		if snapshot == null or manager.get_parcel(snapshot.id) == null:
			return false
		var live := manager.get_parcel(snapshot.id)
		if manager.enforce_communities and (not live.building_ids.is_empty() or live.lot_key != &""):
			_post_parcel_notice("Remove its building first. Change planned lots by editing their community.", 1, live)
			return false
	for entry in _entries:
		var parcel := entry.get("parcel") as ZoneParcel
		manager.remove_parcel(parcel.id)
	return _apply_cost(cost_cents)


func _undo_delete() -> bool:
	# If any id came back some other way, restoring the rest would double-charge.
	for entry in _entries:
		var existing := entry.get("parcel") as ZoneParcel
		if existing != null and manager.get_parcel(existing.id) != null:
			return false
	var restored: Array[StringName] = []
	for entry in _entries:
		var snapshot := entry.get("parcel") as ZoneParcel
		if snapshot == null:
			continue
		var copy := snapshot.duplicate_parcel()
		if not manager.insert_parcel_at(int(entry.get("index", -1)), copy):
			for id in restored:
				manager.remove_parcel(id)
			return false
		restored.append(copy.id)
	return _apply_cost(-cost_cents)


func _entry_parcel(index: int) -> ZoneParcel:
	if index < 0 or index >= _entries.size():
		return null
	return _entries[index].get("parcel") as ZoneParcel


## Negative = spend, positive = refund. The sign convention is EditorCommand's.
func _apply_cost(cents: int) -> bool:
	if cents < 0:
		return EconomyManager.deduct(-cents, _reason())
	if cents > 0:
		return EconomyManager.credit(cents, _reason())
	return true


func _reason() -> String:
	return "Zone lot" if kind == Kind.CREATE else "Erase lots"


func _post_parcel_notice(text: String, severity: int, parcel: ZoneParcel) -> void:
	var notice := {"text": text, "severity": severity}
	var focus := _parcel_focus(parcel)
	if focus != Vector3.ZERO:
		notice["focus"] = focus
	EventBus.notice_posted.emit(notice)


static func _parcel_focus(parcel: ZoneParcel) -> Vector3:
	if parcel == null:
		return Vector3.ZERO
	var polygon := parcel.get_polygon()
	if polygon.is_empty():
		return Vector3.ZERO
	var center := ZoneGeom.centroid(polygon) if polygon.size() >= 3 else polygon[0]
	return Vector3(center.x, TerrainService.get_height_at(center.x, center.y), center.y)


static func _whole_money(cents: int) -> String:
	var units := absi(cents) / 100
	var text := EconomyManager.format_cents(units * 100)
	if cents < 0 and units > 0:
		text = "-" + text
	return text


static func _not_enough_money_text(cost_cents: int, have_cents: int) -> String:
	return "Not enough money: this costs %s and you have %s." % [
		_whole_money(cost_cents), _whole_money(have_cents)
	]
