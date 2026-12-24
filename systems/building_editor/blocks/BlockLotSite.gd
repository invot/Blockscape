class_name BlockLotSite
extends RefCounted
const PlatformSite := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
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
	var inside := PlatformSite.inside_lot(blueprint, at, parcel.polygon)
	if inside != at:
		inside.origin.y = TerrainService.get_height_at(inside.origin.x, inside.origin.z)
		var there := LiveLotQuote.compute({"kind": LiveLotQuote.KIND_NEW, "blueprint": blueprint, "parcel_id": lot_id, "registry": registry,
			"anchor": Vector2(inside.origin.x, inside.origin.z), "rotation": inside.basis.get_euler().y, "snap": false, "terrain": TerrainService})
		if (there.get("blocking", []) as Array).is_empty():
			at = inside
	return {"transform": at, "pivot": blueprint.footprint_centroid()}


## The same quote request the lot tools use, for the session's plan where it stands, or
## for every building of the lot that is new, changed or taken away. `blueprint` is the
## building on screen. Empty when a building it reshapes is gone.
static func request(session: BlockSession, blueprint: BuildingBlueprint, registry: BuildingRegistry) -> Dictionary:
	if session.lot_parts.is_alone():
		return _request_alone(session, blueprint, registry)
	var parts: Array[Dictionary] = []
	var keys: Array[int] = []
	var main := registry.get_instance(session.instance_id) if registry != null and session.mode == &"edit" else null
	if session.mode == &"edit" and main == null:
		return {}
	var lot_id := main.parcel_id if main != null else session.lot_id
	for row in session.structures():
		var id: StringName = row["instance_id"]
		if id != &"" and not row["changed"]:
			continue
		var at: Transform3D = row["transform"]
		var part := {"blueprint": row["blueprint"], "label": BuildingProperty.label_of(row["blueprint"])}
		if id != &"":
			if not registry.has(id):
				return {}
			part.merge({"kind": LiveLotQuote.KIND_REVISION, "building_id": id, "anchor_transform": at})
		else:
			part.merge({"kind": LiveLotQuote.KIND_NEW, "anchor": Vector2(at.origin.x, at.origin.z),
				"rotation": at.basis.get_euler().y, "snap": false})
			if main != null:
				part["primary_id"] = main.id
		parts.append(part)
		keys.append(row["key"])
	for id in session.lot_parts.removed():
		if not registry.has(id):
			return {}
		parts.append({"remove": true, "building_id": id})
		keys.append(0)
	if parts.is_empty():
		parts.append({"kind": LiveLotQuote.KIND_REVISION, "building_id": main.id, "blueprint": main.blueprint})
		keys.append(BlockSession.Detached.MAIN)
	return {"parts": parts, "keys": keys, "parcel_id": lot_id, "registry": registry, "terrain": TerrainService}


## What is wrong with each building, by the session's key: {key: reason}.
static func problems(session: BlockSession, asked: Dictionary, quote: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var keys: Array = asked.get("keys", [])
	for issue: Dictionary in quote.get("blocking", []):
		var about := String(issue.get("structure", ""))
		if about.is_empty():
			continue
		var key: Variant = null
		if about.begins_with("new_"):
			var index := int(about.trim_prefix("new_"))
			key = keys[index] if index < keys.size() else null
		elif about == String(session.instance_id):
			key = BlockSession.Detached.MAIN
		else:
			key = session.lot_parts.instances.find_key(StringName(about))
		if key != null and not out.has(key):
			out[key] = str(issue.get("reason", ""))
	return out


static func _request_alone(session: BlockSession, blueprint: BuildingBlueprint, registry: BuildingRegistry) -> Dictionary:
	if blueprint != null and not (session.plan.links.is_empty() and session.plan.attachments.is_empty()):
		# What stands here has the doors its paths lead to and the ground under its porch;
		# the design in hand has not.
		blueprint = session.site_blueprint()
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
