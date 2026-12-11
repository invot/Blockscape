class_name ResidentialZoneLayout
extends RefCounted
## CP2.5 follow-up - residential custom zone (DESIGN.md §6.7).
##
## A residential zone is tiled through the CP1.4 seam, not by hand: its polygon
## becomes a synthetic in-zone block whose single synthetic street runs along the
## zone's street-facing edge, using the *real* street-graph edge key, so the lots
## that come back name the street they actually front. LotTiler then supplies the
## whole partition — lots on the street face, typed `gap` bands on the sides and
## rear, and an explicit `commons` for a core deeper than the maximum lot depth —
## under the same coverage invariant as any other block.
##
## The zone's own width, depth, setbacks, pattern and garage settings go back as
## `lot_params` for LotTiler on the real blocks inside it. Pure static maths in
## plan coordinates; no service, node or Resource access.


## Half-width of the synthetic street used only to tag the frontage stretch. It
## is not carved, so the zone keeps its full area.
const SYNTHETIC_HALF_WIDTH_M := 0.5
const FRONTAGE_TOLERANCE_M := 1.5


static func build(zone: Dictionary, street_graph: Dictionary) -> Dictionary:
	var result := {
		"lots": [],
		"paths": [],
		"pads": [],
		"parking": [],
		"issues": [],
		"lot_params": {},
		"coverage": {},
	}
	var zone_polygon := ZoneLayoutCommon.polygon(zone)
	var key := StringName(zone.get("key", &"zone"))
	var frame := ZoneLayoutCommon.frame(zone, street_graph)
	if zone_polygon.size() < 3 or frame.is_empty():
		(result["issues"] as Array).append(
			ZoneLayoutCommon.issue(&"zone_invalid", "The zone polygon is not a simple ring.", key, &"blocking")
		)
		return result

	var value := ZoneLayoutCommon.zone_value(zone)
	var overrides := lot_params(zone)
	var block := synthetic_block(zone, street_graph, frame)
	var items := LotTiler.tile(block, overrides, [])
	var lots: Array = result["lots"]
	var paths: Array = result["paths"]
	var pads: Array = result["pads"]
	for raw in items:
		if not (raw is Dictionary):
			continue
		var item: Dictionary = (raw as Dictionary).duplicate(true)
		item["zone_key"] = key
		item["zone"] = value
		var kind := StringName(item.get("kind", &""))
		if kind == &"lot":
			item["role"] = &"residential"
			item["source"] = &"zone_block"
			item["frontage_dir"] = frame["direction"]
			item["access_dir"] = frame["inward"]
			lots.append(item)
		elif kind == &"path":
			paths.append(item)
		else:
			# Typed remainder: a `gap` band or the block's `commons` core. Nothing
			# the tiler typed may be dropped, so coverage stays exact.
			item["role"] = &"commons" if kind == &"commons" else &"remainder"
			pads.append(item)

	result["lot_params"] = overrides
	result["coverage"] = LotTiler.check_coverage(block, items)
	return result


## The DESIGN §6.7 "its own lot width, depth, setbacks, pattern and garage
## settings" overrides for LotTiler. Plain data, ready for `block["params"]`.
static func lot_params(zone: Dictionary) -> Dictionary:
	var p := ZoneLayoutCommon.params(zone)
	return {
		"lot_width_m": float(p.get("lot_width_m", 15.2)),
		"lot_depth_m": float(p.get("lot_depth_m", 33.5)),
		"pattern": ZoneLayoutCommon.enum_name(p.get("pattern", &"grid"), &"grid"),
		"garage": ZoneLayoutCommon.enum_name(p.get("garage", &"front"), &"front"),
		"setbacks_m": Vector3(
			float(p.get("setback_front_m", 7.6)),
			float(p.get("setback_side_m", 1.5)),
			float(p.get("setback_rear_m", 6.1))
		),
	}


## The in-zone block handed to LotTiler: the zone polygon as its outer ring, one
## synthetic street along the street-facing edge (carrying the real street edge
## key when there is one), the zone's tiled parameters, and no zone tag input.
static func synthetic_block(
	zone: Dictionary,
	street_graph: Dictionary,
	frame: Dictionary = {}
) -> Dictionary:
	var zone_polygon := ZoneLayoutCommon.polygon(zone)
	var resolved := frame
	if resolved.is_empty():
		resolved = ZoneLayoutCommon.frame(zone, street_graph)
	var key := StringName(zone.get("key", &"zone"))
	var origin: Vector2 = resolved.get("origin", Vector2.ZERO)
	var direction: Vector2 = resolved.get("direction", Vector2.RIGHT)
	var inward: Vector2 = resolved.get("inward", Vector2.DOWN)
	var front_y := maxf(float(resolved.get("min_y", 0.0)), 0.0)
	var a := origin + direction * float(resolved.get("min_x", 0.0)) + inward * front_y
	var b := origin + direction * float(resolved.get("max_x", 0.0)) + inward * front_y
	var edge_key := StringName(resolved.get("edge_key", &""))
	if edge_key == &"":
		edge_key = &"zone_frontage"
	var frontage := {
		"key": edge_key,
		"a": &"",
		"b": &"",
		"class": &"local",
		"profile_id": &"street",
		"is_curve": false,
		"bulge": 0.0,
		"points": PackedVector2Array([a, b]),
		"half_width": SYNTHETIC_HALF_WIDTH_M,
		"source": &"generated",
		"existing_segment_id": &"",
	}
	var params := lot_params(zone)
	params["zone"] = ZoneLayoutCommon.zone_value(zone)
	return {
		"key": StringName("%s/zone_block" % String(key)),
		"polygon": zone_polygon,
		"holes": [],
		"street_graph": {"version": 1, "nodes": [], "edges": [frontage], "issues": []},
		"params": params,
		"zones": [],
		"tag_tolerance_m": FRONTAGE_TOLERANCE_M,
	}
