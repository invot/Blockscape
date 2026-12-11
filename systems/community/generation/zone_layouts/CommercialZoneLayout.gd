class_name CommercialZoneLayout
extends RefCounted
## CP2.5 - commercial custom zone (DESIGN.md §6.7).
##
## Pads by typology (strip, big-box, lifestyle) with the chosen anchor placement, a
## parking court or perimeter lot whose stall count comes from the DESIGN stall
## (2.7 x 5.5 m) and aisle (7.3 m) dimensions, at most two drive-through markers,
## an optional rear service alley and rear loading bays.
##
## Everything is laid out in the zone's plan frame (frontage = nearest street) and
## clipped to the zone polygon, so the result is deterministic and CCW in (x, z).


const STALL_W_M := 2.7
const STALL_D_M := 5.5
const AISLE_M := 7.3
## Double-loaded bay plus its aisle: 5.5 + 7.3 + 5.5 m.
const MODULE_DEPTH_M := STALL_D_M * 2.0 + AISLE_M
const PAD_GAP_M := 2.0
const STRIP_PAD_WIDTH_M := 20.0
const STRIP_PAD_DEPTH_M := 18.0
const BIG_BOX_M := Vector2(60.0, 45.0)
const LIFESTYLE_ANCHOR_M := Vector2(35.0, 30.0)
const LIFESTYLE_PAD_M := Vector2(22.0, 16.0)
const OUTPARCEL_M := Vector2(12.0, 12.0)
const DRIVE_THROUGH_MAX := 2
const SERVICE_ALLEY_M := 6.0
const LOADING_BAY_M := Vector2(3.5, 12.0)
const LOADING_BAY_MAX := 4
const MIN_PAD_AREA_M2 := 20.0


## DESIGN §6.7 stall arithmetic for a parking rectangle: stalls per row across the
## width, two rows per 18.3 m module down the depth.
static func stall_capacity(width_m: float, depth_m: float) -> int:
	if width_m <= 0.0 or depth_m <= 0.0:
		return 0
	var per_row := int(floor(width_m / STALL_W_M))
	var rows := int(floor(depth_m / MODULE_DEPTH_M)) * 2
	return maxi(0, per_row * rows)


static func build(zone: Dictionary, street_graph: Dictionary) -> Dictionary:
	var result := {
		"lots": [],
		"paths": [],
		"pads": [],
		"parking": [],
		"issues": [],
		"markers": [],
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
	var typology := ZoneLayoutCommon.enum_name(p.get("typology", &"strip"), &"strip")
	var anchor := ZoneLayoutCommon.enum_name(p.get("anchor", &"center"), &"center")
	var front := float(p.get("setback_front_m", 10.7))
	var side := float(p.get("setback_side_m", 4.6))
	var rear := float(p.get("setback_rear_m", 9.1))
	var parking_kind := ZoneLayoutCommon.enum_name(p.get("parking", &"court"), &"court")
	var usable_x0 := float(frame["min_x"]) + side
	var usable_x1 := float(frame["max_x"]) - side
	var front_y := maxf(float(frame["min_y"]), 0.0) + front
	var usable_width := usable_x1 - usable_x0
	if usable_width < 10.0 or front_y >= float(frame["max_y"]) - rear:
		(result["issues"] as Array).append(
			ZoneLayoutCommon.issue(&"zone_too_small", "The zone has no room for a commercial pad.", key)
		)
		return result

	var pads: Array = result["pads"]
	var pad_bottom := front_y
	match typology:
		&"big_box":
			var width := minf(usable_width, BIG_BOX_M.x)
			var x0 := usable_x0 + (usable_width - width) * 0.5
			var rect := ZoneLayoutCommon.rect_polygon(frame, x0, x0 + width, front_y, front_y + BIG_BOX_M.y)
			if _add_pad(pads, zone, "box", &"anchor", rect, zone_polygon, value):
				pad_bottom = front_y + BIG_BOX_M.y
		&"lifestyle":
			var anchor_w := minf(usable_width, LIFESTYLE_ANCHOR_M.x)
			var anchor_x := usable_x0 + (usable_width - anchor_w) * 0.5
			var anchor_rect := ZoneLayoutCommon.rect_polygon(
				frame, anchor_x, anchor_x + anchor_w, front_y, front_y + LIFESTYLE_ANCHOR_M.y
			)
			if _add_pad(pads, zone, "anchor", &"anchor", anchor_rect, zone_polygon, value):
				pad_bottom = front_y + LIFESTYLE_ANCHOR_M.y
			var pad_rect := ZoneLayoutCommon.rect_polygon(
				frame, usable_x0, usable_x0 + LIFESTYLE_PAD_M.x, front_y,
				front_y + LIFESTYLE_PAD_M.y
			)
			_add_pad(pads, zone, "pad_w", &"pad", pad_rect, zone_polygon, value)
			var right_x := usable_x1 - LIFESTYLE_PAD_M.x
			var right_rect := ZoneLayoutCommon.rect_polygon(
				frame, right_x, right_x + LIFESTYLE_PAD_M.x, front_y,
				front_y + LIFESTYLE_PAD_M.y
			)
			_add_pad(pads, zone, "pad_e", &"pad", right_rect, zone_polygon, value)
		_:
			var count := clampi(int(floor(usable_width / STRIP_PAD_WIDTH_M)), 1, 3)
			var total := float(count) * STRIP_PAD_WIDTH_M
			var start_x := usable_x0 + (usable_width - total) * 0.5
			for i in count:
				var x0 := start_x + float(i) * STRIP_PAD_WIDTH_M
				var rect := ZoneLayoutCommon.rect_polygon(
					frame, x0, x0 + STRIP_PAD_WIDTH_M, front_y, front_y + STRIP_PAD_DEPTH_M
				)
				_add_pad(
					pads, zone, "strip_%d" % i, &"pad", rect, zone_polygon, value
				)
			pad_bottom = front_y + STRIP_PAD_DEPTH_M

	_mark_anchors(pads, anchor, frame, front_y)
	if anchor == &"outparcel":
		var left := ZoneLayoutCommon.rect_polygon(
			frame, usable_x0, usable_x0 + OUTPARCEL_M.x, front_y, front_y + OUTPARCEL_M.y
		)
		_add_pad(pads, zone, "outparcel_w", &"outparcel", left, zone_polygon, value)
		var right_x := usable_x1 - OUTPARCEL_M.x
		var right := ZoneLayoutCommon.rect_polygon(
			frame, right_x, right_x + OUTPARCEL_M.x, front_y, front_y + OUTPARCEL_M.y
		)
		_add_pad(pads, zone, "outparcel_e", &"outparcel", right, zone_polygon, value)

	_add_parking(result, zone, frame, zone_polygon, parking_kind, usable_x0, usable_x1, pad_bottom, rear, value)
	_add_drive_throughs(result, zone, p, pads)
	_add_loading_bays(result, zone, p, frame, zone_polygon, usable_x0, rear, value)
	if parking_kind == &"rear_alley":
		_add_service_alley(result, zone, frame, zone_polygon, usable_x0, usable_x1, rear)
	return result


static func _add_pad(
	pads: Array,
	zone: Dictionary,
	suffix: String,
	role: StringName,
	rect: PackedVector2Array,
	zone_polygon: PackedVector2Array,
	value: int
) -> bool:
	var clipped := ZoneLayoutCommon.clip_to_zone(rect, zone_polygon, MIN_PAD_AREA_M2)
	if clipped.is_empty():
		return false
	var key := StringName(zone.get("key", &"zone"))
	pads.append({
		"key": StringName("%s/pad_%s" % [String(key), suffix]),
		"zone_key": key,
		"kind": &"pad",
		"role": role,
		"anchor": role == &"anchor",
		"polygon": clipped,
		"area_m2": ZoneLayoutCommon.area(clipped),
		"centre": ZoneLayoutCommon.centroid(clipped),
		"zone": value,
	})
	return true


static func _mark_anchors(pads: Array, anchor: StringName, _frame: Dictionary, _front_y: float) -> void:
	if pads.is_empty():
		return
	match anchor:
		&"corner_flanked":
			(pads[0] as Dictionary)["anchor"] = true
			(pads[pads.size() - 1] as Dictionary)["anchor"] = true
		&"outparcel":
			pass
		_:
			var middle := pads.size() / 2
			(pads[middle] as Dictionary)["anchor"] = true


static func _add_parking(
	result: Dictionary,
	zone: Dictionary,
	frame: Dictionary,
	zone_polygon: PackedVector2Array,
	kind: StringName,
	x0: float,
	x1: float,
	top: float,
	rear: float,
	value: int
) -> void:
	var depth := minf(MODULE_DEPTH_M, float(frame["max_y"]) - rear - top)
	var width := x1 - x0
	if depth < STALL_D_M or width < STALL_W_M * 4.0:
		return
	var rect := ZoneLayoutCommon.rect_polygon(frame, x0, x1, top, top + depth)
	var clipped := ZoneLayoutCommon.clip_to_zone(rect, zone_polygon, MIN_PAD_AREA_M2)
	if clipped.is_empty():
		return
	var key := StringName(zone.get("key", &"zone"))
	(result["parking"] as Array).append({
		"key": StringName("%s/parking" % String(key)),
		"zone_key": key,
		"kind": kind,
		"polygon": clipped,
		"width_m": width,
		"depth_m": depth,
		"module_depth_m": MODULE_DEPTH_M,
		"stalls_per_row": int(floor(width / STALL_W_M)),
		"stalls": stall_capacity(width, depth),
		"area_m2": ZoneLayoutCommon.area(clipped),
		"zone": value,
	})


static func _add_drive_throughs(result: Dictionary, zone: Dictionary, params: Dictionary, pads: Array) -> void:
	var allowed := clampi(int(params.get("drive_through_max", 0)), 0, DRIVE_THROUGH_MAX)
	if allowed <= 0 or pads.is_empty():
		return
	var key := StringName(zone.get("key", &"zone"))
	var markers: Array = result["markers"]
	var picked: Array = []
	picked.append(pads[0])
	if pads.size() > 1:
		picked.append(pads[pads.size() - 1])
	for i in mini(allowed, picked.size()):
		var pad: Dictionary = picked[i]
		markers.append({
			"key": StringName("%s/drive_through_%d" % [String(key), i]),
			"zone_key": key,
			"kind": &"drive_through",
			"pos": pad.get("centre", Vector2.ZERO),
			"pad_key": pad.get("key", &""),
		})


static func _add_loading_bays(
	result: Dictionary,
	zone: Dictionary,
	params: Dictionary,
	frame: Dictionary,
	zone_polygon: PackedVector2Array,
	start_x: float,
	rear: float,
	value: int
) -> void:
	if not bool(params.get("loading_bays", false)):
		return
	var key := StringName(zone.get("key", &"zone"))
	var max_x := float(frame["max_x"])
	var y := float(frame["max_y"]) - rear - LOADING_BAY_M.y
	var x := start_x
	var count := 0
	while count < LOADING_BAY_MAX and x + LOADING_BAY_M.x <= max_x:
		var rect := ZoneLayoutCommon.rect_polygon(
			frame, x, x + LOADING_BAY_M.x, y, y + LOADING_BAY_M.y
		)
		var clipped := ZoneLayoutCommon.clip_to_zone(rect, zone_polygon, MIN_PAD_AREA_M2)
		if not clipped.is_empty():
			(result["pads"] as Array).append({
				"key": StringName("%s/loading_%d" % [String(key), count]),
				"zone_key": key,
				"kind": &"loading_bay",
				"role": &"loading",
				"polygon": clipped,
				"area_m2": ZoneLayoutCommon.area(clipped),
				"zone": value,
			})
			count += 1
		x += LOADING_BAY_M.x * 2.0


static func _add_service_alley(
	result: Dictionary,
	zone: Dictionary,
	frame: Dictionary,
	zone_polygon: PackedVector2Array,
	x0: float,
	x1: float,
	rear: float
) -> void:
	var y := float(frame["max_y"]) - rear + SERVICE_ALLEY_M * 0.5
	var rect := ZoneLayoutCommon.rect_polygon(
		frame, x0, x1, y, y + SERVICE_ALLEY_M
	)
	var clipped := ZoneLayoutCommon.clip_to_zone(rect, zone_polygon, MIN_PAD_AREA_M2)
	if clipped.is_empty():
		return
	var midpoint_y := y + SERVICE_ALLEY_M * 0.5
	var origin: Vector2 = frame["origin"]
	var u: Vector2 = frame["direction"]
	var n: Vector2 = frame["inward"]
	var key := StringName(zone.get("key", &"zone"))
	(result["paths"] as Array).append({
		"key": StringName("%s/service_alley" % String(key)),
		"zone_key": key,
		"kind": &"service_alley",
		"polygon": clipped,
		"polyline": PackedVector2Array([
			origin + u * x0 + n * midpoint_y,
			origin + u * x1 + n * midpoint_y,
		]),
		"width_m": SERVICE_ALLEY_M,
		"length_m": x1 - x0,
	})
