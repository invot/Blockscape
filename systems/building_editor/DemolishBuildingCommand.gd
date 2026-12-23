class_name DemolishBuildingCommand
extends EditorCommand
## Bulldoze one placed building (EventBus.action_requested(&"demolish", instance), sent by the
## Bulldoze tool or an inspector). Undo puts the same instance object back through
## BuildingRegistry.restore(), so its id and every reference to it survive.
##
## Free and refund-free, like road removal. The site grading stays: the flattened pad is a
## terrain edit of its own, and the next building on the lot reuses it.
##
## One building only. BuildingProperty.demolish() takes the garage and the shed along.

const LotRoster := preload("res://systems/building_editor/build_mode/bm3_1_b/LotRoster.gd")

var registry: BuildingRegistry = null
var instance: BuildingInstance = null

## Set by PropertyTransaction, which then owns the announcements (BM3.5 interface 2).
var property_part := false

var _removed := false
var _lot_id: StringName = &""
var _lot_ids: Array[StringName] = [] ## the lot's buildings before, in order
var _lot_protected: Array[StringName] = []
var _regrown: Array[StringName] = [] ## taken off the lot by the last undo
var _protected := false
var _locked := false


func _init(p_registry: BuildingRegistry = null, p_instance: BuildingInstance = null) -> void:
	super._init(&"demolish_building", 0)
	registry = p_registry
	instance = p_instance


func execute() -> bool:
	if _removed or registry == null or instance == null:
		return false
	if not registry.has(instance.id):
		EventBus.toast.emit(1, "That building is already gone.")
		return false
	if registry.detach(instance.id) == null:
		return false
	_removed = true
	if not property_part:
		publish_applied()
	_release_lot()
	return true


func undo() -> bool:
	if not _removed or registry == null or instance == null:
		return false
	_clear_regrowth()
	if not registry.restore(instance):
		return false
	_reclaim_lot()
	_removed = false
	if not property_part:
		publish_reverted()
	return true


func publish_applied() -> void:
	EventBus.building_removed.emit(instance.id)


func publish_reverted() -> void:
	for id in _regrown:
		EventBus.building_removed.emit(id)
	_regrown.clear()


## The lot is free again once its building is gone. Left named, it would refuse the
## next building and count as occupied forever.
func _release_lot() -> void:
	_lot_id = &""
	var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
	if lots == null:
		return
	for lot in lots.get_parcels_for_building(instance.id):
		_lot_id = lot.id
		_lot_ids = lot.get_building_ids()
		_lot_protected = lot.get_protected_building_ids()
		_protected = lot.protected_building_ids.has(instance.id)
		_locked = lot.locked
		lots.release_building(lot.id, instance.id)


func _reclaim_lot() -> void:
	var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
	if lots == null or _lot_id == &"":
		return
	lots.assign_building(_lot_id, instance.id, _protected)
	LotRoster.reorder(lots, _lot_id, _lot_ids, _lot_protected)
	lots.set_parcel_locked(_lot_id, _locked)


## Growth can fill the freed lot without an undo entry. The player's own building
## takes the lot back, otherwise this undo would be refused for good. What stood there
## with it, a house beside its garage, stays.
func _clear_regrowth() -> void:
	var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
	if lots == null or _lot_id == &"":
		return
	for id in lots.get_buildings_for(_lot_id):
		if _lot_ids.has(id):
			continue
		if registry.detach(id) != null:
			_regrown.append(id)
		lots.release_building(_lot_id, id)


func get_description() -> String:
	var name := instance.blueprint.name if instance != null and instance.blueprint != null else "building"
	return "Bulldoze %s" % name


func to_dict() -> Dictionary:
	return {"kind": "demolish_building", "instance": String(instance.id) if instance != null else ""}
