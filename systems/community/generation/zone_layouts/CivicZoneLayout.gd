class_name CivicZoneLayout
extends RefCounted
## CP2.5 - civic custom zone (DESIGN.md §6.7).
##
## One institutional lot, a drop-off loop (radius at least 12.5 m) or a bus bay,
## parking stalls from the ratio per 100 m² of the estimated GFA, and a reserved
## expansion pad of 15-30 % of the lot. The lot and pad are clipped to the zone;
## the drop-off loop is a closed plan-space polyline, not a placeholder rectangle.


## Estimated floors used to turn the institutional lot into GFA.
const GFA_STORIES := 2.0
const DROP_OFF_RADIUS_M := 12.5
const DROP_OFF_WIDTH_M := 7.0
const DROP_OFF_CLEARANCE_M := 4.0
const EXPANSION_MIN_PCT := 0.15
const EXPANSION_MAX_PCT := 0.30
const LOT_WIDTH_SHARE := 0.65
const LOT_DEPTH_SHARE := 0.55
const MODULE_DEPTH_M := 18.3
const MIN_LOT_AREA_M2 := 40.0
const LOOP_SEGMENTS := 32


## DESIGN §6.7: stalls per 100 m² of GFA, rounded up.
static func stall_capacity(gfa_m2: float, ratio: float) -> int:
	return int(ceil(maxf(0.0, gfa_m2) / 100.0 * maxf(0.0, ratio)))


static func build(zone: Dictionary, street_graph: Dictionary) -> Dictionary:
	var result := {
		"lots": [],
		"paths": [],
		"pads": [],
		"parking": [],
		"issues": [],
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
	var front := float(p.get("setback_front_m", 12.2))
	var side := float(p.get("setback_side_m", 7.6))
	var rear := float(p.get("setback_rear_m", 9.1))
	var typology := ZoneLayoutCommon.enum_name(p.get("typology", &"school"), &"school")
	var ratio := float(p.get("parking_ratio", 3.0))
	var usable_x0 := float(frame["min_x"]) + side
	var usable_x1 := float(frame["max_x"]) - side
	var usable_width := usable_x1 - usable_x0
	var front_y := maxf(float(frame["min_y"]), 0.0) + front
	var available_depth := float(frame["max_y"]) - rear - front_y
	if usable_width < 12.0 or available_depth < 12.0:
		(result["issues"] as Array).append(
			ZoneLayoutCommon.issue(&"zone_too_small", "The zone has no room for a civic lot.", key)
		)
		return result

	var lot_width := usable_width * LOT_WIDTH_SHARE
	var lot_depth := available_depth * LOT_DEPTH_SHARE
	var lot_x0 := usable_x0 + (usable_width - lot_width) * 0.5
	var lot_rect := ZoneLayoutCommon.rect_polygon(
		frame, lot_x0, lot_x0 + lot_width, front_y, front_y + lot_depth
	)
	var lot_polygon := ZoneLayoutCommon.clip_to_zone(lot_rect, zone_polygon, MIN_LOT_AREA_M2)
	var lot_area := ZoneLayoutCommon.area(lot_polygon)
	if lot_polygon.size() >= 3:
		(result["lots"] as Array).append({
			"key": StringName("%s/lot_0" % String(key)),
			"block_key": &"",
			"zone_key": key,
			"kind": &"lot",
			"role": &"institution",
			"typology": typology,
			"polygon": lot_polygon,
			"s0": 0.0,
			"s1": 0.0,
			"frontage_m": lot_width,
			"depth_m": lot_depth,
			"area_m2": lot_area,
			"frontage_edge": StringName(frame.get("edge_key", &"")),
			"frontage_dir": frame.get("direction", Vector2.RIGHT),
			"access_dir": frame.get("inward", Vector2.DOWN),
			"garage": &"front",
			"setbacks_m": Vector3(front, side, rear),
			"zone": value,
			"pinned": false,
			"issues": [],
			"source": &"zone",
		})

	var gfa := lot_area * GFA_STORIES
	var stalls := stall_capacity(gfa, ratio)
	_add_parking(result, zone, frame, zone_polygon, usable_x0, usable_x1, front_y, rear, gfa, ratio, stalls, value)
	_add_drop_off(result, zone, frame, front_y, available_depth, value)
	_add_expansion(result, zone, frame, zone_polygon, p, lot_x0, lot_width, front_y + lot_depth, lot_area, value)
	return result


static func _add_parking(
	result: Dictionary,
	zone: Dictionary,
	frame: Dictionary,
	zone_polygon: PackedVector2Array,
	x0: float,
	x1: float,
	front_y: float,
	rear: float,
	gfa: float,
	ratio: float,
	stalls: int,
	value: int
) -> void:
	var y0 := float(frame["max_y"]) - rear - MODULE_DEPTH_M
	if y0 < front_y:
		y0 = front_y
	var rect := ZoneLayoutCommon.rect_polygon(frame, x0, x1, y0, y0 + MODULE_DEPTH_M)
	var clipped := ZoneLayoutCommon.clip_to_zone(rect, zone_polygon, 20.0)
	var key := StringName(zone.get("key", &"zone"))
	(result["parking"] as Array).append({
		"key": StringName("%s/parking" % String(key)),
		"zone_key": key,
		"kind": &"civic",
		"polygon": clipped,
		"width_m": x1 - x0,
		"depth_m": MODULE_DEPTH_M,
		"stalls": stalls,
		"gfa_m2": gfa,
		"ratio": ratio,
		"area_m2": ZoneLayoutCommon.area(clipped),
		"zone": value,
	})


static func _add_drop_off(
	result: Dictionary,
	zone: Dictionary,
	frame: Dictionary,
	front_y: float,
	available_depth: float,
	value: int
) -> void:
	var p := ZoneLayoutCommon.params(zone)
	var mode := ZoneLayoutCommon.enum_name(p.get("drop_off", &"none"), &"none")
	if mode == &"none":
		return
	var radius := DROP_OFF_RADIUS_M
	var needed := DROP_OFF_CLEARANCE_M + radius * 2.0
	var key := StringName(zone.get("key", &"zone"))
	if available_depth < needed:
		(result["issues"] as Array).append(
			ZoneLayoutCommon.issue(
				&"drop_off_too_small",
				"A 12.5 m drop-off loop does not fit; use a bus bay.",
				key
			)
		)
		return
	var centre_x := (float(frame["min_x"]) + float(frame["max_x"])) * 0.5
	var centre_y := front_y + DROP_OFF_CLEARANCE_M * 0.5 + radius
	var origin: Vector2 = frame["origin"]
	var u: Vector2 = frame["direction"]
	var n: Vector2 = frame["inward"]
	var centre := origin + u * centre_x + n * centre_y
	var loop := ZoneLayoutCommon.circle(centre, radius, LOOP_SEGMENTS)
	(result["paths"] as Array).append({
		"key": StringName("%s/drop_off" % String(key)),
		"zone_key": key,
		"kind": &"drop_off_loop",
		"mode": mode,
		"polyline": loop,
		"closed": true,
		"radius_m": radius,
		"width_m": DROP_OFF_WIDTH_M,
		"length_m": ZoneLayoutCommon.ring_length(loop, true),
		"zone": value,
	})


static func _add_expansion(
	result: Dictionary,
	zone: Dictionary,
	frame: Dictionary,
	zone_polygon: PackedVector2Array,
	params: Dictionary,
	lot_x0: float,
	lot_width: float,
	lot_bottom: float,
	lot_area: float,
	value: int
) -> void:
	var pct := clampf(float(params.get("expansion_pct", 0.15)), EXPANSION_MIN_PCT, EXPANSION_MAX_PCT)
	if lot_area <= 0.0 or lot_width <= 0.0:
		return
	var depth := lot_area * pct / lot_width
	var rect := ZoneLayoutCommon.rect_polygon(
		frame, lot_x0, lot_x0 + lot_width, lot_bottom, lot_bottom + depth
	)
	var clipped := ZoneLayoutCommon.clip_to_zone(rect, zone_polygon, 10.0)
	if clipped.is_empty():
		(result["issues"] as Array).append(
			ZoneLayoutCommon.issue(
				&"expansion_no_fit",
				"The reserved expansion pad does not fit behind the civic lot.",
				StringName(zone.get("key", &"zone"))
			)
		)
		return
	var key := StringName(zone.get("key", &"zone"))
	(result["pads"] as Array).append({
		"key": StringName("%s/expansion" % String(key)),
		"zone_key": key,
		"kind": &"expansion",
		"pct": pct,
		"polygon": clipped,
		"area_m2": ZoneLayoutCommon.area(clipped),
		"zone": value,
	})
