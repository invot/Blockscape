class_name ParkZoneLayout
extends RefCounted
## CP2.5 - park custom zone (DESIGN.md §6.7).
##
## 1/2/3 inward loop trails for low/moderate/high density, an optional 1.8 m
## perimeter sidewalk, the canopy percentage passed through for the detailing lane,
## and amenity pads (playground 20 x 20, pool 25 x 15, tennis 36.6 x 18.3, gazebo
## 8 x 8) placed deterministically at the first frame position where each one fits
## inside the zone without overlapping a pad already placed.


const TRAIL_WIDTH_M := 2.4
const SIDEWALK_WIDTH_M := 1.8
## First loop sits this far inside the boundary buffer, then one every 8 m.
const TRAIL_BASE_INSET_M := 3.0
const TRAIL_STEP_M := 8.0

const DENSITY_LOOPS := {
	&"low": 1,
	&"moderate": 2,
	&"high": 3,
}

const AMENITY_SIZES := {
	&"playground": Vector2(20.0, 20.0),
	&"pool": Vector2(25.0, 15.0),
	&"tennis": Vector2(36.6, 18.3),
	&"gazebo": Vector2(8.0, 8.0),
}
const AMENITY_ORDER: Array[StringName] = [&"playground", &"pool", &"tennis", &"gazebo"]


static func build(zone: Dictionary, street_graph: Dictionary) -> Dictionary:
	var result := {
		"lots": [],
		"paths": [],
		"pads": [],
		"parking": [],
		"issues": [],
		"canopy_pct": 0.0,
	}
	var zone_polygon := ZoneLayoutCommon.polygon(zone)
	var key := StringName(zone.get("key", &"zone"))
	var frame := ZoneLayoutCommon.frame(zone, street_graph)
	if zone_polygon.size() < 3 or frame.is_empty():
		(result["issues"] as Array).append(
			ZoneLayoutCommon.issue(&"zone_invalid", "The zone polygon is not a simple ring.", key, &"blocking")
		)
		return result

	var p := ZoneLayoutCommon.params(zone)
	var value := ZoneLayoutCommon.zone_value(zone)
	var density := ZoneLayoutCommon.enum_name(p.get("trail_density", &"moderate"), &"moderate")
	var loops := int(DENSITY_LOOPS.get(density, 2))
	var buffer := maxf(0.0, float(p.get("boundary_buffer_m", 3.0)))
	var base := buffer + TRAIL_BASE_INSET_M

	var paths: Array = result["paths"]
	for i in loops:
		var ring := ZoneLayoutCommon.inset_ring(zone_polygon, base + float(i) * TRAIL_STEP_M)
		if ring.size() < 3:
			break
		paths.append({
			"key": StringName("%s/trail_%d" % [String(key), i]),
			"zone_key": key,
			"kind": &"trail_loop",
			"loop_index": i,
			"polyline": ring,
			"closed": true,
			"width_m": TRAIL_WIDTH_M,
			"length_m": ZoneLayoutCommon.ring_length(ring, true),
			"zone": value,
		})

	if bool(p.get("perimeter_sidewalk", true)):
		var sidewalk := ZoneLayoutCommon.inset_ring(zone_polygon, SIDEWALK_WIDTH_M * 0.5)
		if sidewalk.size() >= 3:
			paths.append({
				"key": StringName("%s/sidewalk" % String(key)),
				"zone_key": key,
				"kind": &"perimeter_sidewalk",
				"polyline": sidewalk,
				"closed": true,
				"width_m": SIDEWALK_WIDTH_M,
				"length_m": ZoneLayoutCommon.ring_length(sidewalk, true),
				"zone": value,
			})

	_place_amenities(result, zone, frame, zone_polygon, p, buffer, value)
	result["canopy_pct"] = clampf(float(p.get("canopy_pct", 0.35)), 0.0, 1.0)
	return result


static func _place_amenities(
	result: Dictionary,
	zone: Dictionary,
	frame: Dictionary,
	zone_polygon: PackedVector2Array,
	params: Dictionary,
	buffer: float,
	value: int
) -> void:
	var wanted := _amenity_list(params.get("amenities", []))
	var placed: Array[PackedVector2Array] = []
	var key := StringName(zone.get("key", &"zone"))
	var min_x := float(frame["min_x"]) + buffer
	var max_x := float(frame["max_x"]) - buffer
	var min_y := maxf(float(frame["min_y"]), 0.0) + buffer
	var max_y := float(frame["max_y"]) - buffer
	for amenity in wanted:
		if not AMENITY_SIZES.has(amenity):
			continue
		var size: Vector2 = AMENITY_SIZES[amenity]
		var found := false
		var y := min_y
		while y + size.y <= max_y + 0.001 and not found:
			var x := min_x
			while x + size.x <= max_x + 0.001:
				var rect := ZoneLayoutCommon.rect_polygon(frame, x, x + size.x, y, y + size.y)
				if ZoneLayoutCommon.fits(rect, zone_polygon) and not _overlaps_any(rect, placed):
					var clipped := ZoneLayoutCommon.clip_to_zone(
						rect, zone_polygon, size.x * size.y * ZoneLayoutCommon.INSIDE_RATIO
					)
					if not clipped.is_empty():
						(result["pads"] as Array).append({
							"key": StringName("%s/pad_%s" % [String(key), String(amenity)]),
							"zone_key": key,
							"kind": &"amenity",
							"amenity": amenity,
							"width_m": size.x,
							"depth_m": size.y,
							"polygon": clipped,
							"area_m2": ZoneLayoutCommon.area(clipped),
							"zone": value,
						})
						placed.append(clipped)
						found = true
						break
				x += ZoneLayoutCommon.FIT_STEP_M
			y += ZoneLayoutCommon.FIT_STEP_M
		if not found:
			(result["issues"] as Array).append(
				ZoneLayoutCommon.issue(
					&"amenity_no_fit",
					"The %s does not fit inside the park." % String(amenity),
					key
				)
			)


static func _amenity_list(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if value is Array:
		for raw in value as Array:
			var name := ZoneLayoutCommon.enum_name(raw, &"")
			if name != &"":
				out.append(name)
	elif value is StringName or value is String:
		var single := ZoneLayoutCommon.enum_name(value, &"")
		if single != &"":
			out.append(single)
	if out.is_empty():
		out.assign(AMENITY_ORDER)
	return out


static func _overlaps_any(rect: PackedVector2Array, placed: Array[PackedVector2Array]) -> bool:
	for other in placed:
		if ZoneLayoutCommon.overlap_area(rect, other) > 0.05:
			return true
	return false
