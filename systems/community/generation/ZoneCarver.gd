class_name ZoneCarver
extends RefCounted
## CP2.5 - custom zone carving (DESIGN.md §6.7).
##
## `carve()` samples every zone (arc edges through ArcEdgeMath), validates the set
## (no overlap, no zone that leaves its block, no zone that splits a block), and
## subtracts each zone plus its exterior buffer from the block it belongs to. The
## zone becomes an explicit hole in `block["holes"]` and is recorded in
## `block["zone_areas"]`, so the coverage invariant becomes:
##
##     block area = lots + gaps + paths + commons + zone areas
##
## `check_coverage()` enforces that form and delegates overlap/untyped/outside
## detection to the CP1.4 tiler. Everything is pure static maths over plain data:
## no service, node or Resource is touched, so the preview worker can call it.
##
## Interpreting "outside": a zone must lie inside exactly one block and must not
## touch or cross that block's outer ring. A zone crossing a street (or the
## community boundary) is reported blocking as `zone_outside`; block-level land use
## cannot be split across a right-of-way and the block schema carries one outer
## ring. Widening this is a follow-up CR, not a silent reshape.

const MIN_ZONE_AREA_M2 := 4.0
const ZONE_OVERLAP_TOLERANCE_M2 := 0.05
## A zone may not cover a block hole it did not create (that area is not buildable).
## Its *exterior buffer* may, and is then clipped around the reserved hole.
const ZONE_RESERVED_TOLERANCE_M2 := 0.05
## A reserved hole this far inside the buffered silhouette would be enclosed by
## the carve. It must stay reserved, so the carve falls back to the unbuffered zone.
const ENCLOSED_RATIO := 0.99
const ZONE_OUTSIDE_TOLERANCE_M2 := 0.5
const ZONE_OUTSIDE_TOLERANCE_RATIO := 0.005
const EPSILON := 0.0001


# --- normalisation ----------------------------------------------------------


## A plain zone record. Accepts a Dictionary (with `polygon` or arc `edges`), a
## CustomZonePlan Resource, or anything that exposes `to_dict()`. Missing params
## take the category defaults from CP1.1; unknown params are kept verbatim.
static func normalise_zone(zone: Variant) -> Dictionary:
	var raw: Dictionary = {}
	if zone is Dictionary:
		raw = (zone as Dictionary).duplicate(false)
	elif zone is Object and (zone as Object).has_method("to_dict"):
		var converted: Variant = (zone as Object).call("to_dict")
		if converted is Dictionary:
			raw = converted

	var category := clampi(
		int(raw.get("category", CustomZonePlan.Category.RESIDENTIAL)),
		0,
		CustomZonePlan.Category.size() - 1
	)
	var params: Dictionary = CustomZonePlan.default_params(category)
	var raw_params: Variant = raw.get("params", {})
	if raw_params is Dictionary:
		for param_key in (raw_params as Dictionary).keys():
			params[param_key] = PlanParams.copy_plain((raw_params as Dictionary)[param_key])

	var key := StringName(str(raw.get("key", "")))
	if key == &"":
		key = StringName("zone_%d" % category)

	var polygon := zone_polygon(raw)
	var zone_value := int(raw.get("zone", CustomZonePlan.zone_value(category)))
	return {
		"key": key,
		"category": category,
		"zone": zone_value,
		"polygon": polygon,
		"params": params,
		"buffer_m": exterior_buffer(category, params),
	}


## The CCW plan polygon of a zone. `polygon` wins; otherwise its arc `edges`
## are sampled through ArcEdgeMath.boundary_polygon. Empty when unusable.
static func zone_polygon(zone: Variant) -> PackedVector2Array:
	var raw: Dictionary = {}
	if zone is Dictionary:
		raw = zone as Dictionary
	elif zone is Object and (zone as Object).has_method("to_dict"):
		var converted: Variant = (zone as Object).call("to_dict")
		if converted is Dictionary:
			raw = converted
	var direct := FrontageLoop.polygon_of(raw.get("polygon", PackedVector2Array()))
	if direct.size() >= 3:
		return _ccw(direct)
	var edges: Variant = raw.get("edges", [])
	if edges is Array and (edges as Array).size() >= 3:
		var rows: Array = []
		for entry in edges as Array:
			if entry is Dictionary:
				rows.append(entry)
			elif entry is Object and (entry as Object).has_method("to_dict"):
				var row: Variant = (entry as Object).call("to_dict")
				if row is Dictionary:
					rows.append(row)
		if rows.size() >= 3:
			return _ccw(ArcEdgeMath.boundary_polygon(rows))
	return PackedVector2Array()


## DESIGN §6.7's exterior buffer. An explicit `exterior_buffer_m` wins; a park
## uses its own boundary buffer, every other category has no exterior buffer
## (its setbacks live inside the zone and are handed to the tiler).
static func exterior_buffer(category_value: int, params: Dictionary) -> float:
	if params.has("exterior_buffer_m"):
		return maxf(0.0, float(params["exterior_buffer_m"]))
	if category_value == CustomZonePlan.Category.PARK:
		return maxf(0.0, float(params.get("boundary_buffer_m", 3.0)))
	return 0.0


# --- carving ----------------------------------------------------------------


## Carve every zone from the blocks it belongs to. The returned array keeps the
## input block dictionaries (copied) and adds:
##   `zone_areas`  Array[Dictionary] accepted zone records (see below)
##   `zone_holes`  Array[Dictionary] `{key, polygon}` holes this carve added
##   `zones`       the same records, ready for ZoneLayouts.layout()
##   `issues`      `{code, severity, reason, target_key}` records
## A zone record carries `key`, `category`, `zone`, `polygon` (raw, CCW),
## `carved_polygon`, `params`, `buffer_m`, `area_m2` (carved area), `zone_area_m2`.
static func carve(blocks: Array, zones: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in blocks:
		if not (raw is Dictionary):
			continue
		var block: Dictionary = (raw as Dictionary).duplicate()
		# Keep previously carved zone holes: a second carve must be able to find
		# and replace its own ring instead of stacking a duplicate.
		block["zone_areas"] = []
		if not (block.get("zone_holes") is Array):
			block["zone_holes"] = []
		block["zones"] = []
		if not (block.get("issues") is Array):
			block["issues"] = []
		out.append(block)
	if out.is_empty():
		return out

	var ordered: Array[Dictionary] = []
	for raw in zones:
		ordered.append(normalise_zone(raw))
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["key"]) < String(b["key"])
	)

	# Validate in key order. A refused zone is not carved and is never compared
	# against later zones, so the first overlapping key is the one reported.
	var valid: Array[Dictionary] = []
	for zone in ordered:
		var polygon: PackedVector2Array = zone["polygon"]
		var zone_area := absf(Geom2D.signed_area(polygon))
		if polygon.size() < 3 or not Geom2D.is_simple(polygon):
			_issue(out[0], &"zone_invalid", "The zone polygon is not a simple ring.", zone["key"])
			continue
		if zone_area < MIN_ZONE_AREA_M2:
			_issue(out[0], &"zone_invalid", "The zone is smaller than %.0f m²." % MIN_ZONE_AREA_M2, zone["key"])
			continue
		var overlap_key := _first_overlap(valid, polygon)
		if overlap_key != &"":
			_issue(
				out[0], &"zone_overlap",
				"The zone overlaps zone %s." % String(overlap_key), zone["key"], &"blocking"
			)
			continue
		valid.append(zone)

	for zone in valid:
		var polygon: PackedVector2Array = zone["polygon"]
		var zone_area := absf(Geom2D.signed_area(polygon))
		var owner := _owner_block(out, polygon)
		var covered := float(owner.get("covered", 0.0))
		var slack := maxf(ZONE_OUTSIDE_TOLERANCE_M2, zone_area * ZONE_OUTSIDE_TOLERANCE_RATIO)
		if int(owner.get("index", -1)) < 0 or covered < zone_area - slack:
			_issue(
				out[0], &"zone_outside",
				"The zone leaves the community boundary.", zone["key"], &"blocking"
			)
			continue

		var block: Dictionary = out[int(owner["index"])]
		# The outer ring is not the whole block: holes the plan already reserves
		# (anything this carve did not create) are not buildable and must not be
		# handed to a zone. A zone body over one is refused; only its buffer may
		# touch one, and the buffer is clipped around it below.
		var reserved := _reserved_holes(block)
		if _intersection_area_many(polygon, reserved) > ZONE_RESERVED_TOLERANCE_M2:
			_issue(
				block, &"zone_reserved_overlap",
				"The zone overlaps block area reserved by an existing hole.", zone["key"], &"blocking"
			)
			continue
		var carved := _carved_polygon(zone, block, reserved)
		var carved_polygon: PackedVector2Array = carved.get("polygon", PackedVector2Array())
		if carved_polygon.size() < 3 or absf(Geom2D.signed_area(carved_polygon)) < MIN_ZONE_AREA_M2:
			_issue(block, &"zone_outside", "The zone leaves the block.", zone["key"], &"blocking")
			continue
		# A reserved hole may never be absorbed into zone land. When the buffer would
		# enclose one, the carve uses the unbuffered zone instead, so the hole stays
		# a hole and the record reports the buffer that was actually used.
		var effective_buffer := 0.0 if bool(carved.get("fallback", false)) else float(zone.get("buffer_m", 0.0))
		var result := _commit_carve(block, zone, carved_polygon, effective_buffer)
		if not bool(result.get("ok", false)):
			_issue(block, &"zone_outside", String(result.get("reason", "")), zone["key"], &"blocking")

	return out


## The zone record accepted for `block` with `key`, or `{}`.
static func zone_area_for(block: Dictionary, key: StringName) -> Dictionary:
	var rows: Variant = block.get("zone_areas", [])
	if rows is Array:
		for raw in rows as Array:
			if raw is Dictionary and StringName((raw as Dictionary).get("key", &"")) == key:
				return raw
	return {}


## Sum of every accepted zone's carved area across the blocks.
static func total_zone_area(blocks: Array) -> float:
	var total := 0.0
	for raw in blocks:
		if not (raw is Dictionary):
			continue
		var rows: Variant = (raw as Dictionary).get("zone_areas", [])
		if rows is Array:
			for entry in rows as Array:
				if entry is Dictionary:
					total += float((entry as Dictionary).get("area_m2", 0.0))
	return total


## Block coverage including zone areas: gross block area (outer minus non-zone
## holes) must equal the items plus the carved zones within 0.5 %. Overlaps,
## untyped patches and off-block items come from the CP1.4 check unchanged.
static func check_coverage(block: Dictionary, lots: Array) -> Dictionary:
	var base := LotTiler.check_coverage(block, lots)
	var outer := FrontageLoop.polygon_of(block.get("polygon", PackedVector2Array()))
	var holes := LotTiler.block_holes(block)
	var hole_area := 0.0
	for hole in holes:
		hole_area += absf(Geom2D.signed_area(hole))
	var zone_hole_area := 0.0
	var zone_rows: Variant = block.get("zone_holes", [])
	if zone_rows is Array:
		for entry in zone_rows as Array:
			if entry is Dictionary:
				zone_hole_area += absf(
					Geom2D.signed_area(FrontageLoop.polygon_of((entry as Dictionary).get("polygon", PackedVector2Array())))
				)
	var gross := absf(Geom2D.signed_area(outer)) - (hole_area - zone_hole_area)
	var lot_area := 0.0
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var polygon := FrontageLoop.polygon_of((raw as Dictionary).get("polygon", PackedVector2Array()))
		if polygon.size() >= 3:
			lot_area += absf(Geom2D.signed_area(polygon))
	var zone_area := total_zone_area([block])
	var expected := lot_area + zone_area
	var error := 0.0 if gross <= EPSILON else absf(expected - gross) / gross
	return {
		"ok": bool(base.get("ok", false)) and error <= LotTiler.COVERAGE_TOLERANCE,
		"area_error_ratio": error,
		"overlaps": base.get("overlaps", []),
		"untyped": base.get("untyped", []),
		"outside": base.get("outside", []),
		"lot_area_m2": lot_area,
		"zone_area_m2": zone_area,
		"gross_area_m2": gross,
	}


# --- internals --------------------------------------------------------------


static func _ccw(points: PackedVector2Array) -> PackedVector2Array:
	var ring := FrontageLoop.clean_ring(points)
	if ring.size() < 3:
		return PackedVector2Array()
	return Geom2D.to_ccw(ring)


static func _issue(
	block: Dictionary,
	code: StringName,
	reason: String,
	target_key: StringName,
	severity: StringName = &"advisory"
) -> void:
	var issues: Variant = block.get("issues", [])
	if not (issues is Array):
		issues = []
	(issues as Array).append({
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_key": target_key,
	})
	block["issues"] = issues


## Key of the first already-accepted zone whose interior overlaps `polygon`.
static func _first_overlap(accepted: Array[Dictionary], polygon: PackedVector2Array) -> StringName:
	for other in accepted:
		var area := _intersection_area(polygon, other["polygon"])
		if area > ZONE_OVERLAP_TOLERANCE_M2:
			return StringName(other["key"])
	return &""


## Block whose outer ring contains the most of `polygon`, with that area.
static func _owner_block(blocks: Array[Dictionary], polygon: PackedVector2Array) -> Dictionary:
	var best := {"index": -1, "covered": 0.0}
	for i in blocks.size():
		var outer := FrontageLoop.polygon_of(blocks[i].get("polygon", PackedVector2Array()))
		if outer.size() < 3:
			continue
		var covered := _intersection_area(polygon, outer)
		if covered > float(best["covered"]) + EPSILON:
			best = {"index": i, "covered": covered}
	return best


static func _intersection_area(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var total := 0.0
	for piece in Geometry2D.intersect_polygons(a, b):
		total += absf(Geom2D.signed_area(piece))
	return total


## The zone grown by its exterior buffer, clipped to the block's outer ring and
## then clipped around `reserved` holes. Returns `{polygon, fallback}`.
##
## A reserved hole must stay reserved land. If the buffered silhouette would fully
## ENCLOSE one, subtracting it would leave an interior ring that cannot be stored as
## one zone hole, so the carve conservatively falls back to the unbuffered zone
## (`fallback = true`, buffer 0): the body does not overlap reserved land (the caller
## refuses that first), so the zone hole and the reserved hole stay disjoint and the
## hole survives every re-carve.
static func _carved_polygon(
	zone: Dictionary,
	block: Dictionary,
	reserved: Array[PackedVector2Array] = []
) -> Dictionary:
	var polygon: PackedVector2Array = zone["polygon"]
	var grown := polygon
	var buffer := float(zone.get("buffer_m", 0.0))
	if buffer > EPSILON:
		for ring in Geometry2D.offset_polygon(polygon, buffer, Geometry2D.JOIN_ROUND):
			grown = _union_largest(grown, _ccw(FrontageLoop.polygon_of(ring)))
	var outer := FrontageLoop.polygon_of(block.get("polygon", PackedVector2Array()))
	var clipped := _largest_positive(Geometry2D.intersect_polygons(grown, outer))
	if clipped.size() < 3:
		return {"polygon": clipped, "fallback": false}

	for hole in reserved:
		var hole_area := absf(Geom2D.signed_area(hole))
		if hole_area <= EPSILON:
			continue
		if _intersection_area(hole, clipped) >= hole_area * ENCLOSED_RATIO:
			var unbuffered := _largest_positive(Geometry2D.intersect_polygons(polygon, outer))
			return {"polygon": unbuffered, "fallback": true}
	if reserved.is_empty():
		return {"polygon": clipped, "fallback": false}

	var pieces: Array[PackedVector2Array] = [clipped]
	for hole in reserved:
		var next: Array[PackedVector2Array] = []
		for piece in pieces:
			for ring in Geometry2D.clip_polygons(piece, hole):
				var cleaned := FrontageLoop.clean_ring(ring)
				if cleaned.size() >= 3 and Geom2D.signed_area(cleaned) > 0.01:
					next.append(cleaned)
		pieces = next
		if pieces.is_empty():
			break
	return {"polygon": _largest_positive(pieces), "fallback": false}


## Largest CCW piece. Hole rings (clockwise) are skipped, never flipped into an
## outer ring: a flipped hole would silently re-cover reserved area.
static func _largest_positive(pieces: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := 0.0
	for piece in pieces:
		var ring := FrontageLoop.polygon_of(piece)
		if ring.size() < 3 or Geom2D.signed_area(ring) < 0.0:
			continue
		ring = FrontageLoop.clean_ring(ring)
		var area := absf(Geom2D.signed_area(ring))
		if area > best_area + EPSILON:
			best = ring
			best_area = area
	return best


## Block holes this carve did not create (empty and other-zone holes excluded).
static func _reserved_holes(block: Dictionary) -> Array[PackedVector2Array]:
	var zone_rings: Array[PackedVector2Array] = []
	var stored: Variant = block.get("zone_holes", [])
	if stored is Array:
		for raw in stored as Array:
			if raw is Dictionary:
				var ring := FrontageLoop.polygon_of((raw as Dictionary).get("polygon", PackedVector2Array()))
				if ring.size() >= 3:
					zone_rings.append(ring)
	var out: Array[PackedVector2Array] = []
	var holes: Variant = block.get("holes", [])
	if holes is Array:
		for raw in holes as Array:
			var hole := FrontageLoop.polygon_of(raw)
			if hole.size() < 3:
				continue
			var mine := false
			for ring in zone_rings:
				if _same_ring(hole, ring):
					mine = true
					break
			if not mine:
				out.append(hole)
	return out


static func _intersection_area_many(polygon: PackedVector2Array, others: Array[PackedVector2Array]) -> float:
	var total := 0.0
	for other in others:
		total += _intersection_area(polygon, other)
	return total


static func _union_largest(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	if b.size() < 3:
		return a
	if a.size() < 3:
		return b
	var best := PackedVector2Array()
	var best_area := 0.0
	for piece in Geometry2D.merge_polygons(a, b):
		var ring := _ccw(FrontageLoop.polygon_of(piece))
		var area := absf(Geom2D.signed_area(ring))
		if area > best_area + EPSILON:
			best = ring
			best_area = area
	return best if best.size() >= 3 else a


## Subtract `carved` from the block. Returns `{ok, reason}`; on success the block
## keeps its outer ring, gains one or more explicit holes, and its zone record.
## `effective_buffer` is the exterior buffer actually carved (0 on the unbuffered
## fallback), recorded in the existing `buffer_m` key.
static func _commit_carve(
	block: Dictionary,
	zone: Dictionary,
	carved: PackedVector2Array,
	effective_buffer: float = 0.0
) -> Dictionary:
	var outer := FrontageLoop.polygon_of(block.get("polygon", PackedVector2Array()))
	var holes: Variant = block.get("holes", [])
	var kept: Array = []
	if holes is Array:
		for raw in holes as Array:
			var hole := FrontageLoop.polygon_of(raw)
			if hole.size() >= 3:
				kept.append(raw)

	# Re-carving the same zone replaces only that zone's own holes.
	var stored: Variant = block.get("zone_holes", [])
	var current: Array = []
	if stored is Array:
		for raw in stored as Array:
			if not (raw is Dictionary):
				continue
			var entry: Dictionary = raw
			if StringName(entry.get("key", &"")) == StringName(zone["key"]):
				current.append(FrontageLoop.polygon_of(entry.get("polygon", PackedVector2Array())))
			else:
				kept.append(entry.get("polygon", PackedVector2Array()))
	if not current.is_empty():
		var filtered: Array = []
		for raw in kept:
			var hole := FrontageLoop.polygon_of(raw)
			var drop := false
			for ring in current:
				if _same_ring(hole, ring):
					drop = true
					break
			if not drop:
				filtered.append(raw)
		kept = filtered

	var positives: Array[PackedVector2Array] = []
	var negatives: Array[PackedVector2Array] = []
	for piece in Geometry2D.clip_polygons(outer, carved):
		var ring := FrontageLoop.clean_ring(piece)
		if ring.size() < 3 or absf(Geom2D.signed_area(ring)) <= 0.01:
			continue
		if Geom2D.signed_area(ring) >= 0.0:
			positives.append(ring)
		else:
			negatives.append(ring)

	if positives.size() != 1:
		return {"ok": false, "reason": "The zone splits the block; one zone must stay inside one block."}
	if negatives.is_empty():
		return {"ok": false, "reason": "The zone touches the block boundary; zones are interiors."}

	var zone_holes: Array = []
	if stored is Array:
		for raw in stored as Array:
			if raw is Dictionary and StringName((raw as Dictionary).get("key", &"")) != StringName(zone["key"]):
				zone_holes.append(raw)
	var carved_area := 0.0
	for ring in negatives:
		carved_area += absf(Geom2D.signed_area(ring))
		kept.append(ring)
		zone_holes.append({"key": zone["key"], "polygon": ring})

	var record := {
		"key": zone["key"],
		"zone_key": zone["key"],
		"block_key": block.get("key", &""),
		"category": int(zone["category"]),
		"zone": int(zone["zone"]),
		"polygon": zone["polygon"],
		"carved_polygon": carved,
		"params": (zone["params"] as Dictionary).duplicate(true),
		"buffer_m": effective_buffer,
		"area_m2": carved_area,
		"zone_area_m2": absf(Geom2D.signed_area(zone["polygon"])),
	}
	block["holes"] = kept
	block["zone_holes"] = zone_holes
	var areas: Variant = block.get("zone_areas", [])
	if not (areas is Array):
		areas = []
	(areas as Array).append(record)
	block["zone_areas"] = areas
	var zones: Variant = block.get("zones", [])
	if not (zones is Array):
		zones = []
	(zones as Array).append(record)
	block["zones"] = zones
	return {"ok": true, "reason": ""}


## Same carved ring, tolerant of a re-clip that returns a different start vertex
## or winding. A zone hole is unique within a block, so area + centroid +
## perimeter identify it without depending on vertex order.
static func _same_ring(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() < 3 or b.size() < 3:
		return false
	if absf(absf(Geom2D.signed_area(a)) - absf(Geom2D.signed_area(b))) > 0.1:
		return false
	if _centroid(a).distance_to(_centroid(b)) > 0.05:
		return false
	return absf(_perimeter(a) - _perimeter(b)) <= 0.1


static func _centroid(polygon: PackedVector2Array) -> Vector2:
	var total := Vector2.ZERO
	for point in polygon:
		total += point
	return total / float(maxi(1, polygon.size()))


static func _perimeter(polygon: PackedVector2Array) -> float:
	var total := 0.0
	for i in polygon.size():
		total += polygon[i].distance_to(polygon[(i + 1) % polygon.size()])
	return total
