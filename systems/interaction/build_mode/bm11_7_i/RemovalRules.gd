class_name RemovalRules
extends RefCounted
## Whether a click or a marquee would really remove a thing, asked before it happens. The
## answer is the owner's own, so what is highlighted is what goes.

const OCCUPIED := "A building stands on this lot. Bulldoze it first."
const PLANNED := "This lot is part of a planned community. Choose Communities to remove all of it, or edit the community."


## Why `target` has to stay, or "". `without` holds the ids of buildings and roads that the
## same gesture takes away before it.
static func problem(target: Object, without := {}) -> String:
	if target is BuildingInstance:
		var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
		if registry != null and not registry.has((target as BuildingInstance).id):
			return "That building is already gone."
	elif target is ZoneParcel:
		return _lot_problem(target as ZoneParcel, without)
	elif target is RoadSegment:
		var network := RoadService.get_network()
		if network != null:
			return RoadClearance.removal_problem(network, target as RoadSegment, PackedVector2Array(), without)
	elif target is FenceHandle:
		var handle := target as FenceHandle
		if not handle.is_live():
			return "That fence is already gone."
		if handle.link_id >= 0:
			return str(LinkRules.act(handle.field.peek(handle.fence_id).get("links", []), handle.link_id, LinkRules.VARIANT, "gap")["reason"])
	elif target is RemovableCommunity:
		return (target as RemovableCommunity).problem()
	return ""


static func _lot_problem(lot: ZoneParcel, without: Dictionary) -> String:
	var manager := ServiceLocator.get_service(&"parcels") as ParcelManager
	if manager == null or not manager.enforce_communities:
		return ""
	if lot.lot_key != &"":
		return PLANNED
	for id in lot.building_ids:
		if not without.has(id):
			return OCCUPIED
	return ""


## The part of `targets` that one gesture removes, in the order it removes them:
## {"take": Array[Object], "stay": Array[String] (one reason each), "clipped": int}.
static func sort_out(targets: Array[Object], most: int) -> Dictionary:
	var take: Array[Object] = []
	var stay: Array[String] = []
	var without := {}
	var clipped := 0
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	for target in targets:
		if take.size() >= most:
			clipped += 1
			continue
		var reason := problem(target, without)
		if not reason.is_empty():
			stay.append(reason)
			continue
		take.append(target)
		if target is BuildingInstance:
			without[(target as BuildingInstance).id] = true
			for member in along_with(target as BuildingInstance, registry):
				without[member.id] = true
		elif target is RoadSegment:
			without[(target as RoadSegment).id] = true
	return {"take": take, "stay": stay, "clipped": clipped}


## The garage and the shed that go with their house (BuildingProperty.demolish).
static func along_with(house: BuildingInstance, registry: BuildingRegistry) -> Array[BuildingInstance]:
	var out: Array[BuildingInstance] = []
	if registry != null and house.primary_id == &"":
		out.append_array(registry.get_accessories(house.id))
	return out
