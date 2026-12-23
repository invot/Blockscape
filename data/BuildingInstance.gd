class_name BuildingInstance
extends Resource
## One placed copy of a blueprint: id, transform, variation seed.
## Duck-typed inspectable per contract §7, so a selection card can show it without
## importing lane B's scripts. Blueprint identity stays a StringName, never a pointer
## in save_state (contract §5b).

const KIND := &"building"

@export var id: StringName = &""
@export var blueprint: BuildingBlueprint = null
@export var blueprint_id: StringName = &""
@export var transform := Transform3D.IDENTITY
## Deterministic per-copy variation (awning placement, tint jitter, ...).
@export var variation_seed := 0
## The lot this building belongs to (BC5.1). Empty on an off-lot shell and on a
## save written before the key existed, so an old file loads unchanged.
@export var parcel_id: StringName = &""
## The main building a garage or shed belongs to, on the same lot (CR-094). Empty on
## a main building, and on every save written before the key existed.
@export var primary_id: StringName = &""
## Monotonic edit counter. A staged quote records it and refuses a stale apply; a
## swap of the shell or a relocation bumps it. Old saves load it as 0.
@export var revision := 0


## Blueprint-space footprint moved so its centroid is the origin: the instance
## transform then means "the centre of the building at this point".
func get_local_footprint() -> PackedVector2Array:
	var out := PackedVector2Array()
	if blueprint == null:
		return out
	var polygon := blueprint.compute_footprint_polygon()
	var centroid := blueprint.footprint_centroid()
	for point in polygon:
		out.append(point - centroid)
	return out


func get_footprint_world() -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in get_local_footprint():
		var rotated := transform.basis * Vector3(point.x, 0.0, point.y)
		out.append(Vector2(transform.origin.x + rotated.x, transform.origin.z + rotated.z))
	return out


func get_aabb() -> Rect2:
	var polygon := get_footprint_world()
	if polygon.is_empty():
		return Rect2(transform.origin.x, transform.origin.z, 0.0, 0.0)
	var min_point := polygon[0]
	var max_point := polygon[0]
	for point in polygon:
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Rect2(min_point, max_point - min_point)


func get_base_y() -> float:
	return transform.origin.y


func is_valid() -> bool:
	return blueprint != null and not String(id).is_empty() and blueprint.validate()


# --- Inspectable contract §7 ------------------------------------------------

func get_inspect_kind() -> StringName:
	return KIND


func get_inspect_title() -> String:
	if blueprint == null:
		return "Building"
	return blueprint.name


func get_inspect_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if blueprint == null:
		return rows
	rows.append({"label": "Storeys", "value": str(blueprint.storeys()), "tone": 0})
	var footprint := blueprint.footprint_area()
	rows.append({
		"label": "Footprint",
		"value": "%.1f m² × %.1f m" % [footprint, blueprint.total_height()],
		"tone": 0,
	})
	rows.append({"label": "Roof", "value": blueprint.roof_type_label(), "tone": 0})
	rows.append({
		"label": "Shell cost",
		"value": EconomyManager.format_cents(blueprint.calculate_base_cost()),
		"tone": 1,
	})
	# UX1.5 / PLAN §3.6: one "Not connected" row per unserved utility, read
	# duck-typed through ServiceLocator. No service means no rows.
	var utilities: Object = ServiceLocator.get_service(&"utilities")
	if utilities == null or not utilities.has_method("get_parcel_status"):
		return rows
	var lot_id := parcel_id
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if lot_id != &"" and parcels != null and parcels.has_method("get_parcel"):
		if not (parcels.call("get_parcel", lot_id) is ZoneParcel):
			lot_id = &""
	if lot_id == &"" and parcels != null:
		if parcels.has_method("get_parcels_for_building"):
			var lots: Variant = parcels.call("get_parcels_for_building", id)
			if lots is Array and not (lots as Array).is_empty():
				var first: Variant = (lots as Array)[0]
				if first is ZoneParcel:
					lot_id = (first as ZoneParcel).id
		if lot_id == &"" and parcels.has_method("parcel_at"):
			var found: Variant = parcels.call("parcel_at", Vector2(transform.origin.x, transform.origin.z))
			if found is ZoneParcel:
				lot_id = (found as ZoneParcel).id
	var status: Variant = utilities.call("get_parcel_status", lot_id)
	if not (status is Dictionary):
		return rows
	var status_map: Dictionary = status as Dictionary
	var services: Array = [[&"power", "Power"], [&"water", "Water"], [&"sewage", "Sewer"]]
	for entry in services:
		var service_id: StringName = entry[0]
		if bool(status_map.get(service_id, false)):
			continue
		rows.append({"label": str(entry[1]), "value": "Not connected", "tone": 2})
	return rows


func get_inspect_actions() -> Array[Dictionary]:
	var actions: Array[Dictionary] = [
		{"id": &"edit_shell", "label": "Edit Shell in Builder"},
		{"id": &"relocate", "label": "Relocate"},
	]
	# UX1.5 / PLAN §3.6: when any service is missing, offer the one-click fix.
	var utilities: Object = ServiceLocator.get_service(&"utilities")
	if utilities == null or not utilities.has_method("get_parcel_status"):
		return actions
	var lot_id := parcel_id
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if lot_id != &"" and parcels != null and parcels.has_method("get_parcel"):
		if not (parcels.call("get_parcel", lot_id) is ZoneParcel):
			lot_id = &""
	if lot_id == &"" and parcels != null:
		if parcels.has_method("get_parcels_for_building"):
			var lots: Variant = parcels.call("get_parcels_for_building", id)
			if lots is Array and not (lots as Array).is_empty():
				var first: Variant = (lots as Array)[0]
				if first is ZoneParcel:
					lot_id = (first as ZoneParcel).id
		if lot_id == &"" and parcels.has_method("parcel_at"):
			var found: Variant = parcels.call("parcel_at", Vector2(transform.origin.x, transform.origin.z))
			if found is ZoneParcel:
				lot_id = (found as ZoneParcel).id
	var status: Variant = utilities.call("get_parcel_status", lot_id)
	if not (status is Dictionary):
		return actions
	var status_map: Dictionary = status as Dictionary
	var missing := false
	for service_id in [&"power", &"water", &"sewage"]:
		if not bool(status_map.get(service_id, false)):
			missing = true
			break
	if missing:
		actions.append({"id": &"connect_utilities", "label": "Connect water and power"})
	return actions



# --- Save / JSON primitives -------------------------------------------------

func to_dict() -> Dictionary:
	var basis := transform.basis
	var origin := transform.origin
	var out := {
		"id": String(id),
		"blueprint_id": String(blueprint_id),
		"blueprint": blueprint.to_dict() if blueprint != null else {},
		"transform": [
			basis.x.x, basis.x.y, basis.x.z,
			basis.y.x, basis.y.y, basis.y.z,
			basis.z.x, basis.z.y, basis.z.z,
			origin.x, origin.y, origin.z,
		],
		"variation_seed": variation_seed,
		"parcel_id": String(parcel_id),
		"revision": revision,
	}
	if primary_id != &"":
		out["primary_id"] = String(primary_id)
	return out


## Strict; null on any malformed field. Embedded blueprints are validated by
## BuildingBlueprint.from_dict, so a corrupt save entry cannot half-load.
static func from_dict(data: Dictionary) -> BuildingInstance:
	var instance := BuildingInstance.new()
	instance.id = StringName(str(data.get("id", "")))
	if String(instance.id).is_empty():
		return null

	var blueprint_data: Variant = data.get("blueprint", null)
	if not (blueprint_data is Dictionary):
		return null
	instance.blueprint = BuildingBlueprint.from_dict(blueprint_data as Dictionary)
	if instance.blueprint == null:
		return null
	instance.blueprint_id = instance.blueprint.id

	var values: Variant = data.get("transform", [])
	if not (values is Array) or (values as Array).size() != 12:
		return null
	var numbers: Array[float] = []
	for value in values:
		if not (value is float or value is int) or not is_finite(float(value)):
			return null
		numbers.append(float(value))
	var basis := Basis(
		Vector3(numbers[0], numbers[1], numbers[2]),
		Vector3(numbers[3], numbers[4], numbers[5]),
		Vector3(numbers[6], numbers[7], numbers[8])
	)
	instance.transform = Transform3D(basis, Vector3(numbers[9], numbers[10], numbers[11]))
	instance.variation_seed = int(data.get("variation_seed", 0))
	# Additive keys: a Wave 4 save has neither, and loads with the old behaviour.
	instance.parcel_id = StringName(str(data.get("parcel_id", "")))
	instance.revision = maxi(int(data.get("revision", 0)), 0)
	instance.primary_id = StringName(str(data.get("primary_id", "")))
	return instance
