class_name DeleteCommunityCommand
extends EditorCommand
## CP5.1 - delete one committed community (DESIGN.md §8, CP5.1 prompt).
##
## One command removes the community's generated streets, every lot it owns and its
## registry entry. Adopted existing roads are not the community's and are never touched
## (`keep_segment_ids`: the caller resolves them from the evaluated plan's `existing`
## edges). Deletion is refused while any lot holds a building; the refusal names the
## building so the player knows what to move.
##
## Undo puts the registry entry, the parcels (ids and registration indices) and the road
## graph (segment and node ids) back exactly. Nothing is charged or refunded: removal
## refunds nothing, per DESIGN.md §8.

const COMMAND_NAME := &"community_delete"
const REFUSAL_BUILDING := "Community not deleted: %s still stands on lot '%s'."
const REFUSAL_WORLD := "The community cannot be deleted here; the world changed."

## The committed plan to remove.
var plan: CommunityPlan = null
var registry: CommunityRegistry = null
## Segment ids that belong to somebody else (adopted existing roads).
var keep_segment_ids: Array[StringName] = []

var _state: Dictionary = {}
var _refusal: String = ""
## Kept true across `undo()`: the stack re-runs `execute()` for a redo.
var _has_committed := false
var _is_reverted := false


func _init() -> void:
	super(COMMAND_NAME, 0)


func execute() -> bool:
	_refusal = ""
	if _has_committed:
		return _redo()
	if plan == null or plan.id == &"":
		return _refuse("There is no community to delete.")
	var lots: Object = ServiceLocator.get_service(&"parcels")
	var roads: Object = ServiceLocator.get_service(CommunityRoadEdit.ROAD_BATCH_KEY)
	var book: CommunityRegistry = registry
	if book == null:
		book = ServiceLocator.get_service(&"communities") as CommunityRegistry
	if lots == null or roads == null or book == null:
		return _refuse("This community can't be deleted right now. Save, reload and try again.")
	var stored: CommunityPlan = book.get_community(plan.id)
	if stored == null:
		return _refuse("This community no longer exists. Pick another one.")
	var occupied := _occupied_lot(stored, lots)
	if not occupied.is_empty():
		_refusal = REFUSAL_BUILDING % [str(occupied.get("building", "A building")), str(occupied.get("lot", ""))]
		EventBus.toast.emit(1, _refusal)
		return false
	# CP6.1: the zoning community row is part of the committed community (the second
	# save provider). Capture it before any write so a refusal and an undo restore it.
	var community := _take_community(lots, stored.id)
	if not bool(community.get("ok", false)):
		return _refuse("The community's zoning area could not be read.")
	var parcel_ids := _community_parcel_ids(stored, lots)
	var old_parcels: Array[ZoneParcel] = []
	var old_indices: Array[int] = []
	for id in parcel_ids:
		var parcel: Variant = lots.call("get_parcel", id)
		if not (parcel is ZoneParcel):
			return _refuse("A lot of this community no longer exists.")
		old_parcels.append((parcel as ZoneParcel).duplicate_parcel())
		old_indices.append(int(lots.call("get_parcel_index", id)))
	var additions: Array[Dictionary] = []
	var captured := CommunityRoadEdit.capture(roads, additions)
	if not bool(captured.get("ok", false)):
		CommunityTransaction.restore_zoning_community(lots, community)
		return _refuse(str(captured.get("reason", "The streets could not be read.")))
	var remove_ids := CommunityRoadEdit.owned_segment_ids(stored, keep_segment_ids)
	var road_state: Dictionary = captured.get("state", {})
	if not remove_ids.is_empty():
		var trimmed := CommunityRoadEdit.trim(road_state, remove_ids)
		if not CommunityRoadEdit.install(roads, trimmed):
			CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
			CommunityTransaction.restore_zoning_community(lots, community)
			return _refuse(REFUSAL_WORLD)
		road_state = trimmed
	if not parcel_ids.is_empty():
		var removed_now: Variant = lots.call("remove_batch_deferred", parcel_ids)
		if not (removed_now is Array) or (removed_now as Array).size() != parcel_ids.size():
			_restore_lots(lots, old_parcels, old_indices)
			CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
			CommunityTransaction.restore_zoning_community(lots, community)
			return _refuse("The community's lots could not be removed.")
	if not book.remove(stored.id):
		_restore_lots(lots, old_parcels, old_indices)
		CommunityRoadEdit.cancel(roads, captured.get("before_state", {}))
		CommunityTransaction.restore_zoning_community(lots, community)
		return _refuse("The community could not be removed. Nothing changed. Try again.")
	_state = {
		"road_before": captured.get("before_state", {}),
		"road_after": road_state,
		"removed_parcels": old_parcels,
		"removed_indices": old_indices,
		"registry_previous": stored.duplicate_plan().to_save_dict(),
		"community": community,
		"plan": stored,
		"deferred": bool(captured.get("deferred", false)),
	}
	# One publication point: the staged lot removals, then the road graph. A listener
	# never sees the community half gone while the roads still carry it.
	_has_committed = true
	lots.call("announce_removed_batch", parcel_ids)
	if bool(captured.get("deferred", false)):
		CommunityRoadEdit.publish(roads)
	return true


func undo() -> bool:
	if not _has_committed or _is_reverted:
		return false
	var plan_ref: CommunityPlan = _state.get("plan") as CommunityPlan
	var lots: Object = ServiceLocator.get_service(&"parcels")
	var roads: Object = ServiceLocator.get_service(CommunityRoadEdit.ROAD_BATCH_KEY)
	var book: CommunityRegistry = registry
	if book == null:
		book = ServiceLocator.get_service(&"communities") as CommunityRegistry
	if plan_ref == null or lots == null or roads == null or book == null:
		return false
	if book.has_community(plan_ref.id):
		return false
	if not bool(roads.call("revert", _state.get("road_before", {}))):
		EventBus.toast.emit(1, REFUSAL_WORLD)
		return false
	var previous: Variant = _state.get("registry_previous", {})
	if previous is Dictionary and not (previous as Dictionary).is_empty():
		book.add(CommunityPlan.from_save_dict(previous as Dictionary))
	CommunityTransaction.restore_zoning_community(lots, _state.get("community", {}))
	_restore_lots(lots, _state.get("removed_parcels", []), _state.get("removed_indices", []))
	cost_cents = 0
	_is_reverted = true
	return true


func redo() -> bool:
	_refusal = ""
	var plan_ref: CommunityPlan = _state.get("plan") as CommunityPlan
	var lots: Object = ServiceLocator.get_service(&"parcels")
	var roads: Object = ServiceLocator.get_service(CommunityRoadEdit.ROAD_BATCH_KEY)
	var book: CommunityRegistry = registry
	if book == null:
		book = ServiceLocator.get_service(&"communities") as CommunityRegistry
	if plan_ref == null or lots == null or roads == null or book == null:
		return false
	# A building may have been placed while the deletion was undone. Re-check the
	# occupants **before any write**: the same rule as a first delete, and no road, lot
	# or registry change is allowed on the refusal path.
	var occupied := _occupied_lot(plan_ref, lots)
	if not occupied.is_empty():
		_refusal = REFUSAL_BUILDING % [str(occupied.get("building", "A building")), str(occupied.get("lot", ""))]
		EventBus.toast.emit(1, _refusal)
		return false
	var deferred := roads.has_method("reapply_deferred") and bool(_state.get("deferred", false))
	if not bool(roads.call("reapply_deferred" if deferred else "reapply", _state.get("road_after", {}))):
		return false
	var community := _take_community(lots, plan_ref.id)
	if not bool(community.get("ok", false)):
		roads.call("revert", _state.get("road_before", {}))
		CommunityRoadEdit.publish(roads)
		return false
	var parcel_ids := _ids_of(_state.get("removed_parcels", []))
	if not parcel_ids.is_empty():
		var removed_now: Variant = lots.call("remove_batch_deferred", parcel_ids)
		if not (removed_now is Array) or (removed_now as Array).size() != parcel_ids.size():
			roads.call("revert", _state.get("road_before", {}))
			CommunityRoadEdit.publish(roads)
			CommunityTransaction.restore_zoning_community(lots, community)
			return false
	if not book.remove(plan_ref.id):
		_restore_lots(lots, _state.get("removed_parcels", []), _state.get("removed_indices", []))
		roads.call("revert", _state.get("road_before", {}))
		CommunityRoadEdit.publish(roads)
		CommunityTransaction.restore_zoning_community(lots, community)
		return false
	lots.call("announce_removed_batch", parcel_ids)
	if deferred:
		CommunityRoadEdit.publish(roads)
	_has_committed = true
	_is_reverted = false
	return true


func get_description() -> String:
	var name := plan.name if plan != null else ""
	return "Community deleted: %s" % name


func to_dict() -> Dictionary:
	return {
		"command": String(COMMAND_NAME),
		"name": get_description(),
		"plan_id": String(plan.id) if plan != null else "",
		"plan": plan.to_save_dict() if plan != null else {},
	}


func get_last_refusal() -> String:
	return _refusal


# --- internals --------------------------------------------------------------

## `{lot, building}` for the first lot that holds anything, else `{}`. A lot's own
## `building_ids` is authoritative; the `&"buildings"` registry supplies the name.
static func _occupied_lot(stored: CommunityPlan, lots: Object) -> Dictionary:
	for id in _community_parcel_ids(stored, lots):
		var parcel: Variant = lots.call("get_parcel", id)
		if not (parcel is ZoneParcel):
			continue
		var owners: Array[StringName] = (parcel as ZoneParcel).get_building_ids()
		if owners.is_empty():
			continue
		return {"lot": String((parcel as ZoneParcel).lot_key), "building": _building_name(owners[0])}
	return {}


static func _building_name(id: StringName) -> String:
	var registry: Object = ServiceLocator.get_service(&"buildings")
	if registry != null and registry.has_method("get_instance"):
		var instance: Variant = registry.call("get_instance", id)
		if instance != null:
			if instance.has_method("get_inspect_title"):
				var title := str(instance.call("get_inspect_title"))
				if not title.is_empty():
					return title
			var named: Variant = instance.get("name")
			if named != null and not str(named).is_empty():
				return str(named)
	return String(id)


## Remove and return the zoning community row so a delete/undo pair can restore it.
static func _take_community(lots: Object, id: StringName) -> Dictionary:
	var out := {"ok": true, "id": id, "previous": {}, "index": -1}
	if lots == null or id == &"" or not lots.has_method("get_community"):
		return out
	var previous: Variant = lots.call("get_community", id)
	if not (previous is Dictionary) or (previous as Dictionary).is_empty():
		return out
	out["previous"] = (previous as Dictionary).duplicate(true)
	if lots.has_method("get_community_index"):
		out["index"] = int(lots.call("get_community_index", id))
	if not bool(lots.call("remove_community", id)):
		out["ok"] = false
	return out


static func _community_parcel_ids(stored: CommunityPlan, lots: Object) -> Array[StringName]:
	var out: Array[StringName] = []
	if stored == null:
		return out
	if lots != null and lots.has_method("community_parcels"):
		var rows: Variant = lots.call("community_parcels", stored.id)
		if rows is Array:
			for raw in rows as Array:
				if raw is ZoneParcel and not out.has((raw as ZoneParcel).id):
					out.append((raw as ZoneParcel).id)
	if not out.is_empty():
		return out
	for key in stored.key_to_parcel_ids.keys():
		var values: Variant = stored.key_to_parcel_ids[key]
		if values is Array:
			for raw in values as Array:
				var id := StringName(str(raw))
				if id != &"" and not out.has(id):
					out.append(id)
	return out


func _restore_lots(lots: Object, parcels: Variant, indices: Variant) -> void:
	if lots == null or not (parcels is Array) or not (indices is Array):
		return
	var rows: Array = parcels as Array
	var slots: Array = indices as Array
	var order: Array[int] = []
	for index in mini(rows.size(), slots.size()):
		order.append(index)
	order.sort_custom(func(a: int, b: int) -> bool:
		return int(slots[a]) < int(slots[b])
	)
	for index in order:
		if rows[index] is ZoneParcel:
			lots.call("insert_parcel_at", int(slots[index]), rows[index])


static func _ids_of(parcels: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if parcels is Array:
		for raw in parcels as Array:
			if raw is ZoneParcel:
				out.append((raw as ZoneParcel).id)
	return out


func _refuse(reason: String) -> bool:
	_refusal = reason
	EventBus.toast.emit(1, reason)
	return false


func _redo() -> bool:
	if redo():
		return true
	# `redo()` sets the specific refusal (e.g. a building placed after undo).
	if _refusal.is_empty():
		_refusal = REFUSAL_WORLD
		EventBus.toast.emit(1, _refusal)
	return false
