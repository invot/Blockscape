class_name CommunityOverview
extends RefCounted
## Read-only view of the committed community plans and the kept drafts (CP4.4,
## DESIGN.md §10, §12). The flyout lists one row per community and the Review step
## derives its default name from the committed count, so both read this one helper
## instead of guessing at the registry's shape twice.
##
## `ui/` may not import `systems/`, so every read goes through ServiceLocator and
## WorldRead's duck typing. A missing service, a missing method or an empty registry
## answers an empty value: "not built yet" is never an error.
##
## Lot and area numbers come from the zoning parcels a plan committed
## (`ZoneParcel.community_id`), which is the live answer. Before the parcels service
## exists the plan's own `key_to_parcel_ids` map still gives the lot count and the
## area stands at zero rather than inventing one.

const SERVICE_KEY := &"communities"
const PARCELS_KEY := &"parcels"


## Committed communities first, then the kept drafts; every row is
## `{id, name, lots, built_lots, area_m2, is_draft, summary}`.
static func rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var committed := _plans()
	for index in committed.size():
		out.append(_row(committed[index], false, index))
	var kept := _drafts()
	for index in kept.size():
		out.append(_row(kept[index], true, index))
	return out


static func count() -> int:
	return _plans().size()


static func draft_count() -> int:
	return _drafts().size()


## The next free default name: "Community 3" when two communities are committed.
static func next_name() -> String:
	return "Community %d" % (count() + 1)


static func _plans() -> Array:
	return _list_from(["get_communities"])


static func _drafts() -> Array:
	return _list_from(["get_drafts"])


static func _list_from(methods: Array) -> Array:
	var service: Object = ServiceLocator.get_service(SERVICE_KEY)
	var value: Variant = WorldRead.read_member(service, methods)
	return value as Array if value is Array else []


## `CommunityPlan` inherits an empty `get_name()`, and `read_member()` tries methods
## before properties, so the property is asked for first and the method only as a
## fallback for another shape.
static func _plan_name(plan: Variant) -> String:
	if plan is Dictionary:
		return str((plan as Dictionary).get("name", "")).strip_edges()
	var value: Variant = WorldRead.read_property(plan, ["name"])
	if value is String:
		return (value as String).strip_edges()
	value = WorldRead.read_member(plan, ["get_name"])
	return str(value).strip_edges() if value is String else ""


static func _row(plan: Variant, is_draft: bool, index: int) -> Dictionary:
	var id := StringName(str(WorldRead.read_member(plan, ["get_id", "id"])))
	var name := _plan_name(plan)
	if name.is_empty():
		name = ("Draft %d" % (index + 1)) if is_draft else ("Community %d" % (index + 1))
	var parcels := _parcels_for(id)
	var lots := 0
	var built := 0
	var area_m2 := 0.0
	if not parcels.is_empty():
		for parcel in parcels:
			lots += 1
			area_m2 += WorldRead.parcel_area(parcel)
			var buildings: Variant = WorldRead.read_member(parcel, ["get_building_ids", "building_ids"])
			if buildings is Array and not (buildings as Array).is_empty():
				built += 1
	else:
		lots = _stored_lot_count(plan)
	var summary := ""
	if is_draft:
		summary = "Draft · %d %s · %s m²" % [
			lots,
			"lot" if lots == 1 else "lots",
			HudFormat.format_grouped(roundi(area_m2)),
		]
	else:
		summary = "%d %s · %d built · %s m²" % [
			lots,
			"lot" if lots == 1 else "lots",
			built,
			HudFormat.format_grouped(roundi(area_m2)),
		]
	return {
		"id": id,
		"name": name,
		"lots": lots,
		"built_lots": built,
		"area_m2": area_m2,
		"is_draft": is_draft,
		"summary": summary,
	}


## The plan's own parcel-id map, used while no zoning service answers. A plan that has
## never committed has no map, so the answer is zero.
static func _stored_lot_count(plan: Variant) -> int:
	var key_map: Variant = WorldRead.read_member(plan, ["key_to_parcel_ids"])
	if not (key_map is Dictionary):
		return 0
	return (key_map as Dictionary).size()


## `ParcelManager.community_parcels(community_id)` takes an argument, which
## `read_member()` cannot pass, so the call is made directly once the method exists.
static func _parcels_for(id: StringName) -> Array:
	if id == &"":
		return []
	var manager: Object = ServiceLocator.get_service(PARCELS_KEY)
	if manager == null or not manager.has_method("community_parcels"):
		return []
	var value: Variant = manager.call("community_parcels", id)
	return value as Array if value is Array else []
