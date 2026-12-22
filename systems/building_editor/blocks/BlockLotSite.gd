class_name BlockLotSite
extends RefCounted
## Where a Block Builder design stands in the district and what building it there
## would mean. Everything here only reads the city; BuildingRoot commits.


## The site of a standing building: its blocks stay where they are.
static func for_instance(instance: BuildingInstance) -> Dictionary:
	return {"transform": instance.transform, "pivot": instance.blueprint.footprint_centroid()}


## The site of a new building on a lot: the spot and angle the Build tool would pick.
static func for_lot(blueprint: BuildingBlueprint, lot_id: StringName, registry: BuildingRegistry) -> Dictionary:
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	var parcel := parcels.get_parcel(lot_id) if parcels != null else null
	if parcel == null or blueprint == null:
		return {}
	var tool := PlaceBuildingTool.new(blueprint, registry, null)
	tool.lot_id = lot_id
	var centre := parcel.get_centroid()
	var ground := Vector3(centre.x, TerrainService.get_height_at(centre.x, centre.y), centre.y)
	tool.handle_pointer(InputEventMouseMotion.new(), {"hit": true, "position": ground})
	var at := Transform3D(Basis(Vector3.UP, tool.rotation_rad), ground)
	var quote: Dictionary = tool.placement.get("quote", {})
	var staged: Transform3D = quote.get("transform", Transform3D.IDENTITY)
	if not staged.is_equal_approx(Transform3D.IDENTITY):
		at = staged
	tool.free()
	return {"transform": at, "pivot": blueprint.footprint_centroid()}


## The same quote request the lot tools use, for the session's plan where it stands.
## Empty when the building it reshapes is gone.
static func request(session: BlockSession, blueprint: BuildingBlueprint, registry: BuildingRegistry) -> Dictionary:
	var at := session.site_transform(blueprint)
	var out := {"blueprint": blueprint, "registry": registry, "terrain": TerrainService}
	if session.mode == &"edit":
		var instance := registry.get_instance(session.instance_id) if registry != null else null
		if instance == null or instance.blueprint == null:
			return {}
		out.merge({
			"kind": LiveLotQuote.KIND_REVISION, "building_id": instance.id,
			"parcel_id": instance.parcel_id, "anchor_transform": at,
		})
	else:
		out.merge({
			"kind": LiveLotQuote.KIND_NEW, "parcel_id": session.lot_id,
			"anchor": Vector2(at.origin.x, at.origin.z),
			# The site already chose the spot; snapping again would move the blocks.
			"rotation": at.basis.get_euler().y, "snap": false,
		})
	return out


## The one line the builder shows about a quote:
## {"charge_cents": int, "status": &"ok" | &"warning" | &"blocked", "text": String}.
static func status(quote: Dictionary) -> Dictionary:
	var out := {"charge_cents": int(quote.get("charge_cents", 0)), "status": &"ok", "text": "Fits this lot."}
	var warnings: Array = quote.get("unacknowledged", [])
	var blocking: Array = quote.get("blocking", [])
	if not blocking.is_empty():
		out["status"] = &"blocked"
		out["text"] = str(blocking[0].get("reason", ""))
	elif not bool(quote.get("ok", false)):
		out["status"] = &"blocked"
		out["text"] = str(quote.get("reason", ""))
	elif not bool(quote.get("affordable", true)):
		out["status"] = &"blocked"
		out["text"] = "Not enough funds."
	elif not warnings.is_empty():
		out["status"] = &"warning"
		var lines := PackedStringArray()
		for issue: Dictionary in warnings:
			lines.append(str(issue.get("reason", "")))
		out["text"] = " ".join(lines)
	elif not bool(quote.get("can_apply", false)) and not bool(quote.get("is_noop", false)):
		out["status"] = &"blocked"
		out["text"] = str(quote.get("reason", ""))
	if str(out["text"]).is_empty():
		out["text"] = "This doesn't fit here."
	return out
