class_name ZoneLayouts
extends RefCounted
## CP2.5 - custom zone layouts (DESIGN.md §6.7, seam in §10).
##
## `layout(zone, street_graph)` normalises a zone record (defaults from CP1.1's
## CustomZonePlan, polygon sampled from its arc edges through ZoneCarver), dispatches
## to one file per category under `zone_layouts/`, and guarantees the result shape
## `{lots, paths, pads, parking, issues}` plus the zone metadata later prompts read.
##
## Every returned polygon is CCW in (x, z) per Geom2D.signed_area, every zone item
## carries the zone's `ZoneParcel.Zone` value, and repeated calls with the same input
## return byte-identical data. Pure static maths: the preview worker may call it.

const CATEGORY_LAYOUTS := {
	CustomZonePlan.Category.RESIDENTIAL: "residential",
	CustomZonePlan.Category.COMMERCIAL: "commercial",
	CustomZonePlan.Category.PARK: "park",
	CustomZonePlan.Category.CIVIC: "civic",
}


static func layout(zone: Dictionary, street_graph: Dictionary = {}) -> Dictionary:
	var normalised := ZoneCarver.normalise_zone(zone)
	var result: Dictionary
	if ZoneLayoutCommon.polygon(normalised).size() < 3:
		result = _empty(normalised)
		(result["issues"] as Array).append(ZoneLayoutCommon.issue(
			&"zone_invalid", "The zone polygon is not a simple ring.", normalised["key"], &"blocking"
		))
		_normalise_result(result, normalised)
		return result
	match int(normalised["category"]):
		CustomZonePlan.Category.COMMERCIAL:
			result = CommercialZoneLayout.build(normalised, street_graph)
		CustomZonePlan.Category.PARK:
			result = ParkZoneLayout.build(normalised, street_graph)
		CustomZonePlan.Category.CIVIC:
			result = CivicZoneLayout.build(normalised, street_graph)
		_:
			result = ResidentialZoneLayout.build(normalised, street_graph)
	_normalise_result(result, normalised)
	return result


## The residential parameter overrides LotTiler should use on blocks inside this
## zone (DESIGN §6.7). Empty for a non-residential category or an unusable zone.
static func lot_params(zone: Dictionary) -> Dictionary:
	var normalised := ZoneCarver.normalise_zone(zone)
	if int(normalised["category"]) != CustomZonePlan.Category.RESIDENTIAL:
		return {}
	if ZoneLayoutCommon.polygon(normalised).size() < 3:
		return {}
	return ResidentialZoneLayout.lot_params(normalised)


static func category_id(zone: Dictionary) -> int:
	return int(ZoneCarver.normalise_zone(zone).get("category", CustomZonePlan.Category.RESIDENTIAL))


static func supports(category_value: int) -> bool:
	return CATEGORY_LAYOUTS.has(category_value)


static func layout_name(category_value: int) -> StringName:
	return StringName(CATEGORY_LAYOUTS.get(category_value, "residential"))


static func _empty(zone: Dictionary) -> Dictionary:
	return {
		"lots": [],
		"paths": [],
		"pads": [],
		"parking": [],
		"issues": [],
	}


## Ensure the shared shape, CCW polygons, unique keys and the zone stamp on every
## item, whatever a category module returned.
static func _normalise_result(result: Dictionary, zone: Dictionary) -> void:
	var category := int(zone.get("category", CustomZonePlan.Category.RESIDENTIAL))
	var value := int(zone.get("zone", CustomZonePlan.zone_value(category)))
	var key := StringName(zone.get("key", &"zone"))
	var polygon := ZoneLayoutCommon.polygon(zone)
	for bucket in ["lots", "paths", "pads", "parking"]:
		var rows: Variant = result.get(bucket, [])
		if not (rows is Array):
			rows = []
		var cleaned: Array = []
		var index := 0
		for raw in rows as Array:
			if not (raw is Dictionary):
				continue
			var item: Dictionary = raw
			if StringName(item.get("key", &"")) == &"":
				item["key"] = StringName("%s/%s_%d" % [String(key), bucket.trim_suffix("s"), index])
			if not item.has("zone"):
				item["zone"] = value
			if not item.has("zone_key"):
				item["zone_key"] = key
			var item_polygon: Variant = item.get("polygon", null)
			if item_polygon is PackedVector2Array and (item_polygon as PackedVector2Array).size() >= 3:
				item["polygon"] = Geom2D.to_ccw(item_polygon as PackedVector2Array)
			cleaned.append(item)
			index += 1
		result[bucket] = cleaned
	var issues: Variant = result.get("issues", [])
	if not (issues is Array):
		issues = []
	result["issues"] = issues
	result["zone_key"] = key
	result["category"] = category
	result["zone_value"] = value
	result["area_m2"] = ZoneLayoutCommon.area(polygon)
