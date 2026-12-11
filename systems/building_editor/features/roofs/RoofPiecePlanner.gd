class_name RoofPiecePlanner
extends RefCounted
## BC3.1 — the roof feature entry point: plan, build, measure, hand off.
##
## plan(input) normalises value data, clamps handles, decides applicability and
## splits a concave outline into convex pieces when the profile allows it. It
## never builds geometry.
##
## build(input, materials) returns the plan plus one merged RoofSurfaceSet, an
## ArrayMesh and the summed measurements. append_to() adds the same surfaces to a
## caller-owned set, which is how BC4.2 merges roofs into a building mesh.
##
## A piece record is the shape stored in ExteriorDraft's &"roofs" bucket:
##   {roof_id: StringName, profile: StringName, outline: PackedVector2Array,
##    handles: {pitch_deg, overhang, parapet_height}, slots: {slot: material}}
## `pieces` at the top level makes a multi-piece roof; each row takes its own
## profile, handles, outline or segment. No input is mutated.
##
## No CSG, no nodes, no treasury. Areas are float square metres; a caller prices
## them in integer cents with its own table (this module never creates money).

const MAX_PIECES := 32
const MIN_PIECE_AREA := 0.25
const MIN_OUTLINE_SPAN := 0.5
const RECTILINEAR_TOLERANCE := 0.001
const DEFAULT_SEGMENT_WIDTH := 6.0
const MIN_SEGMENT_WIDTH := 0.5
const MAX_SEGMENT_WIDTH := 40.0
const MERGE_GUARD := 64

const ISSUE_MISSING := &"roof_outline_missing"
const ISSUE_INVALID := &"roof_outline_invalid"
const ISSUE_TOO_SMALL := &"roof_outline_too_small"
const ISSUE_TOO_COMPLEX := &"roof_outline_too_complex"
const ISSUE_NEEDS_CONVEX := &"roof_needs_convex"
const ISSUE_NOT_RECTILINEAR := &"roof_outline_not_rectilinear"
const ISSUE_SUBDIVIDED := &"roof_subdivided"
const ISSUE_UNKNOWN_PROFILE := &"roof_unknown_profile"
const ISSUE_DOME_ELONGATED := &"roof_dome_elongated"
const ISSUE_BARREL_SQUARE := &"roof_barrel_square"
const ISSUE_BAD_PIECE := &"roof_bad_piece"

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"

## Concave outlines are split into rectangles for these profiles only. Barrel and
## dome are one continuous surface, so they refuse instead of producing a seam.
const ADDITIVE_QUANTITIES: Array[StringName] = [
	&"projected_area_m2",
	&"roof_surface_area_m2",
	&"end_area_m2",
	&"trim_area_m2",
	&"gutter_area_m2",
	&"soffit_area_m2",
	&"cap_area_m2",
	&"eave_length_m",
	&"ridge_length_m",
	&"hip_length_m",
	&"fascia_length_m",
	&"gutter_length_m",
	&"parapet_length_m",
	&"coping_length_m",
	&"crown_length_m",
	&"triangle_count",
	&"bad_triangle_count",
	&"trim_point_count",
	&"piece_count",
]


# --- planning ----------------------------------------------------------------


static func plan(input: Dictionary) -> Dictionary:
	var issues: Array[Dictionary] = []
	var slots := _slots(input.get("slots", {}))
	var base_y := clampf(_finite(input.get("base_y", 0.0), 0.0), -1000.0, 1000.0)
	var top_profile := _profile_of(input, RoofProfileCatalog.PROFILE_FLAT, issues, &"")
	var top_handles := RoofProfileCatalog.clamp_handles(top_profile, input.get("handles", {}))
	var raw_pieces: Array = []
	var source_pieces: Variant = input.get("pieces", null)
	if source_pieces is Array and not (source_pieces as Array).is_empty():
		raw_pieces = source_pieces
	else:
		raw_pieces = [input]

	var pieces: Array[Dictionary] = []
	var seen: Dictionary = {}
	var subdivided := false
	var concave_any := false
	for index in raw_pieces.size():
		var raw: Variant = raw_pieces[index]
		if not (raw is Dictionary):
			issues.append(_issue(ISSUE_BAD_PIECE, SEVERITY_BLOCKING,
				"Roof piece %d is not a value record." % index, &""))
			continue
		var row: Dictionary = raw
		var piece_id := _piece_id(row, index, seen)
		var profile := _profile_of(row, top_profile, issues, piece_id)
		var handles := RoofProfileCatalog.clamp_handles(profile, row.get("handles", top_handles))
		var piece_base := clampf(_finite(row.get("base_y", base_y), base_y), -1000.0, 1000.0)
		var piece_slots := _slots(row.get("slots", slots)) if row.has("slots") else slots
		var outline := _outline_of(row)
		if outline.size() < 3:
			if _has_outline_input(row):
				issues.append(_issue(ISSUE_INVALID, SEVERITY_BLOCKING,
					"The roof outline is not a simple polygon. Check for crossing edges or non-finite points.", piece_id))
			else:
				issues.append(_issue(ISSUE_MISSING, SEVERITY_BLOCKING,
					"Select a roof footprint or a segment first.", piece_id))
			continue
		var area := absf(Geom2D.signed_area(outline))
		var bounds := _bounds(outline)
		var span := maxf(bounds.size.x, bounds.size.y)
		if area < MIN_PIECE_AREA or span < MIN_OUTLINE_SPAN:
			issues.append(_issue(ISSUE_TOO_SMALL, SEVERITY_BLOCKING,
				"The roof outline is too small. It needs at least %.2f m² and %.2f m across." % [MIN_PIECE_AREA, MIN_OUTLINE_SPAN],
				piece_id))
			continue
		var concave := not _is_convex(outline)
		concave_any = concave_any or concave
		var descriptor := RoofProfileCatalog.descriptor(profile)
		if concave and bool(descriptor["needs_convex"]):
			if bool(descriptor["subdivides"]):
				# The split builds axis-aligned cells, so a slanted concave outline has
				# no exact split. Refuse it with a valid alternative instead of roofing
				# the outline's bounding rectangle across the notch.
				if not _is_rectilinear(outline):
					issues.append(_issue(ISSUE_NOT_RECTILINEAR, SEVERITY_BLOCKING,
						"%s can only split a footprint with square corners. This outline has a slanted edge; choose flat or shed, which keep it exact." % str(descriptor["label"]),
						piece_id, [RoofProfileCatalog.PROFILE_FLAT, RoofProfileCatalog.PROFILE_SHED]))
					continue
				var parts := _decompose(outline)
				if parts.is_empty() or parts.size() > MAX_PIECES:
					issues.append(_issue(ISSUE_TOO_COMPLEX, SEVERITY_BLOCKING,
						"This outline needs more than %d pieces. Choose a flat or shed roof, or split the outline yourself." % MAX_PIECES,
						piece_id, [RoofProfileCatalog.PROFILE_FLAT, RoofProfileCatalog.PROFILE_SHED]))
					continue
				if not _covers_outline(parts, outline):
					issues.append(_issue(ISSUE_NOT_RECTILINEAR, SEVERITY_BLOCKING,
						"The square-corner split does not cover this outline exactly; choose flat or shed, which keep it exact.",
						piece_id, [RoofProfileCatalog.PROFILE_FLAT, RoofProfileCatalog.PROFILE_SHED]))
					continue
				if parts.size() > 1:
					subdivided = true
					issues.append(_issue(ISSUE_SUBDIVIDED, SEVERITY_ADVISORY,
						"The concave outline was split into %d %s pieces." % [parts.size(), str(descriptor["label"]).to_lower()],
						piece_id, [], true))
				for part_index in parts.size():
					pieces.append(_piece_row(
						StringName("%s_%d" % [piece_id, part_index]),
						profile,
						_rect_polygon(parts[part_index]),
						handles,
						piece_base,
						piece_slots,
						piece_id
					))
			else:
				issues.append(_issue(ISSUE_NEEDS_CONVEX, SEVERITY_BLOCKING,
					"%s needs a convex footprint. Choose flat or shed, or split the outline into pieces." % str(descriptor["label"]),
					piece_id, [RoofProfileCatalog.PROFILE_FLAT, RoofProfileCatalog.PROFILE_SHED]))
				continue
		else:
			pieces.append(_piece_row(piece_id, profile, outline, handles, piece_base, piece_slots, &""))
			_add_applicability_advisory(profile, outline, issues, piece_id)

	var blocking := false
	for issue in issues:
		if StringName(issue["severity"]) == SEVERITY_BLOCKING:
			blocking = true
			break
	if pieces.is_empty() and not blocking:
		issues.append(_issue(ISSUE_MISSING, SEVERITY_BLOCKING,
			"Select a roof footprint or a segment first.", &""))
		blocking = true
	var descriptor := RoofProfileCatalog.descriptor(top_profile)
	return {
		"ok": not blocking,
		"blocking": blocking,
		"profile": top_profile,
		"descriptor": descriptor,
		"handles": top_handles,
		"base_y": base_y,
		"slots": slots,
		"pieces": pieces,
		"piece_count": pieces.size(),
		"concave": concave_any,
		"subdivided": subdivided,
		"issues": issues,
		"material_slots": (descriptor["material_slots"] as Array).duplicate(),
		"trim": (descriptor["trim"] as Array).duplicate(),
	}


## One authored record with a stable id. The draft mints the id once; a plan
## never invents a new one, so undo and duplicate keep identity.
static func record(
	profile: StringName,
	outline: PackedVector2Array,
	handles: Dictionary = {},
	roof_id: StringName = &""
) -> Dictionary:
	var resolved := RoofProfileCatalog.resolve(profile)
	return {
		"roof_id": roof_id if not String(roof_id).is_empty() else Ids.next(&"roof"),
		"profile": resolved,
		"outline": outline.duplicate(),
		"handles": RoofProfileCatalog.clamp_handles(resolved, handles),
		"slots": {},
	}


## Convert a legacy BuildingBlueprint roof name into a record. An unconfigured
## shell keeps its old default: flat, 30 deg, 0.4 m overhang, 0.9 m parapet.
static func legacy_record(
	roof_type: Variant,
	outline: PackedVector2Array,
	handles: Dictionary = {}
) -> Dictionary:
	return record(RoofProfileCatalog.legacy_profile(roof_type), outline, handles)


# --- building ----------------------------------------------------------------


static func build(input: Dictionary, materials: Dictionary = {}) -> Dictionary:
	var planned := plan(input)
	var surfaces := RoofSurfaceSet.new()
	var run := _build_into(planned, surfaces, Vector2.ZERO)
	var out := _out_from(planned, run)
	var material_map: Dictionary = materials if not materials.is_empty() else BuildingMaterials.all()
	out["surfaces"] = surfaces
	out["mesh"] = surfaces.commit(material_map)
	return out


## Add this roof's surfaces to a caller-owned accumulator. Nothing is committed,
## so BC4.2 can merge several features into one mesh. `origin` is subtracted from
## every plan point (the assembly centres a shell on its footprint centroid).
static func append_to(
	input: Dictionary,
	surfaces: RoofSurfaceSet,
	origin: Vector2 = Vector2.ZERO
) -> Dictionary:
	var planned := plan(input)
	var run := _build_into(planned, surfaces, origin)
	return _out_from(planned, run)


## Build a list of single-piece records as one roof, for the &"roofs" bucket.
static func build_many(records: Array, materials: Dictionary = {}) -> Dictionary:
	var rows: Array = []
	for raw in records:
		if raw is Dictionary:
			rows.append(raw)
	if rows.is_empty():
		return build({}, materials)
	return build({"pieces": rows}, materials)


static func _build_into(
	planned: Dictionary,
	surfaces: RoofSurfaceSet,
	origin: Vector2
) -> Dictionary:
	var piece_results: Array[Dictionary] = []
	var totals := _empty_totals()
	var trim_points: Array[Dictionary] = []
	var issues: Array[Dictionary] = []
	for raw in planned["issues"] as Array:
		issues.append((raw as Dictionary).duplicate(true))
	var ok := bool(planned["ok"])
	if ok:
		for raw in planned["pieces"] as Array:
			var piece: Dictionary = raw
			var result := RoofPieceGeometry.build_piece(piece, surfaces, origin)
			piece_results.append(result)
			_add_quantities(totals, result["quantities"] as Dictionary)
			totals["piece_count"] = int(totals["piece_count"]) + 1
			for raw_point in result["trim_points"] as Array:
				trim_points.append((raw_point as Dictionary).duplicate(true))
			for raw_issue in result["issues"] as Array:
				issues.append((raw_issue as Dictionary).duplicate(true))
			if not bool(result["ok"]):
				ok = false
	return {
		"ok": ok,
		"piece_results": piece_results,
		"totals": totals,
		"trim_points": trim_points,
		"issues": issues,
	}


static func _out_from(planned: Dictionary, run: Dictionary) -> Dictionary:
	var out: Dictionary = planned.duplicate(true)
	out["ok"] = bool(run["ok"])
	out["issues"] = run["issues"]
	out["piece_results"] = run["piece_results"]
	out["trim_points"] = run["trim_points"]
	out["quantities"] = _finalize_totals(run["totals"] as Dictionary, planned)
	out["resolved_slots"] = _resolved_slots(planned)
	return out


# --- quantities --------------------------------------------------------------


static func _empty_totals() -> Dictionary:
	var out := {
		"piece_count": 0,
		"max_height_m": 0.0,
	}
	for key in ADDITIVE_QUANTITIES:
		out[key] = 0.0 if _is_float_quantity(key) else 0
	return out


static func _add_quantities(total: Dictionary, part: Dictionary) -> void:
	for key in ADDITIVE_QUANTITIES:
		var value: Variant = part.get(key, 0)
		if value is int:
			total[key] = int(total.get(key, 0)) + int(value)
		else:
			total[key] = float(total.get(key, 0.0)) + float(value)
	total["max_height_m"] = maxf(float(total.get("max_height_m", 0.0)), float(part.get("max_height_m", 0.0)))


static func _finalize_totals(total: Dictionary, planned: Dictionary) -> Dictionary:
	var out := total.duplicate(true)
	var projected := float(out.get("projected_area_m2", 0.0))
	var roof_area := float(out.get("roof_surface_area_m2", 0.0))
	var end_area := float(out.get("end_area_m2", 0.0))
	out["surface_area_m2"] = roof_area + end_area
	out["costable_area_m2"] = roof_area
	out["slope_factor"] = roof_area / projected if projected > 0.0001 else 0.0
	out["profile"] = String(planned["profile"])
	var handles: Dictionary = planned["handles"]
	out["pitch_deg"] = float(handles.get("pitch_deg", 0.0))
	out["overhang_m"] = float(handles.get("overhang", 0.0))
	out["parapet_height_m"] = float(handles.get("parapet_height", 0.0))
	out["concave"] = bool(planned["concave"])
	out["subdivided"] = bool(planned["subdivided"])
	return out


static func _is_float_quantity(key: StringName) -> bool:
	match key:
		&"triangle_count", &"bad_triangle_count", &"trim_point_count", &"piece_count":
			return false
		_:
			return true


static func _resolved_slots(planned: Dictionary) -> Dictionary:
	var slots: Dictionary = planned["slots"]
	return {
		"roof": StringName(str(slots.get(&"roof", &"roof"))),
		"trim": StringName(str(slots.get(&"trim", &"trim"))),
		"gutter": StringName(str(slots.get(&"gutter", &"trim"))),
	}


# --- piece normalization -----------------------------------------------------


static func _piece_row(
	piece_id: StringName,
	profile: StringName,
	outline: PackedVector2Array,
	handles: Dictionary,
	base_y: float,
	slots: Dictionary,
	source_id: StringName
) -> Dictionary:
	return {
		"piece_id": piece_id,
		"profile": profile,
		"outline": outline.duplicate(),
		"handles": handles.duplicate(true),
		"base_y": base_y,
		"slots": slots.duplicate(true),
		"source_id": source_id,
		"projected_area_m2": absf(Geom2D.signed_area(outline)),
	}


static func _piece_id(row: Dictionary, index: int, seen: Dictionary) -> StringName:
	var raw := str(row.get("piece_id", row.get("roof_id", row.get("id", "")))).strip_edges()
	var base := raw if not raw.is_empty() else "roof_piece_%d" % index
	var candidate := StringName(base)
	var suffix := 2
	while seen.has(candidate):
		candidate = StringName("%s_%d" % [base, suffix])
		suffix += 1
	seen[candidate] = true
	return candidate


static func _profile_of(
	source: Dictionary,
	fallback: StringName,
	issues: Array[Dictionary],
	target: StringName
) -> StringName:
	var raw: Variant = source.get("profile", null)
	if raw == null:
		raw = source.get("roof_profile", null)
	if raw == null:
		raw = source.get("roof_type", null)
	if raw == null or str(raw).strip_edges().is_empty():
		return fallback
	if not RoofProfileCatalog.is_known(raw):
		issues.append(_issue(ISSUE_UNKNOWN_PROFILE, SEVERITY_ADVISORY,
			"Unknown roof profile '%s'; flat was used." % str(raw), target))
		return RoofProfileCatalog.PROFILE_FLAT
	return RoofProfileCatalog.resolve(raw)


static func _has_outline_input(row: Dictionary) -> bool:
	if row.has("outline") or row.has("polygon"):
		return true
	return row.get("segment", null) is Dictionary


static func _outline_of(row: Dictionary) -> PackedVector2Array:
	var raw: Variant = row.get("outline", row.get("polygon", null))
	if raw is PackedVector2Array or raw is Array:
		return _clean_outline(raw)
	var segment: Variant = row.get("segment", null)
	if segment is Dictionary:
		return _segment_outline(segment)
	return PackedVector2Array()


static func _segment_outline(segment: Dictionary) -> PackedVector2Array:
	var a: Variant = segment.get("a", null)
	var b: Variant = segment.get("b", null)
	if not (a is Vector2) or not (b is Vector2):
		return PackedVector2Array()
	var start: Vector2 = a
	var end: Vector2 = b
	if start.distance_to(end) < MIN_OUTLINE_SPAN:
		return PackedVector2Array()
	var width := clampf(_finite(segment.get("width", DEFAULT_SEGMENT_WIDTH), DEFAULT_SEGMENT_WIDTH),
		MIN_SEGMENT_WIDTH, MAX_SEGMENT_WIDTH)
	var direction := (end - start).normalized()
	var normal := Vector2(-direction.y, direction.x) * (width * 0.5)
	return _clean_outline(PackedVector2Array([
		start + normal,
		end + normal,
		end - normal,
		start - normal,
	]))


static func _clean_outline(value: Variant) -> PackedVector2Array:
	var raw := PackedVector2Array()
	if value is PackedVector2Array:
		raw = value
	elif value is Array:
		for row in value as Array:
			if row is Vector2:
				raw.append(row)
			else:
				return PackedVector2Array()
	else:
		return PackedVector2Array()
	var out := PackedVector2Array()
	for point in raw:
		if not point.is_finite():
			return PackedVector2Array()
		if out.is_empty() or out[out.size() - 1].distance_to(point) > 0.00001:
			out.append(point)
	if out.size() >= 2 and out[0].distance_to(out[out.size() - 1]) <= 0.00001:
		out.remove_at(out.size() - 1)
	if out.size() < 3 or not Geom2D.is_simple(out):
		return PackedVector2Array()
	return Geom2D.to_ccw(out)


# --- decomposition -----------------------------------------------------------


## True when every edge runs along x or z. The rectangular split below is exact
## only for such an outline (an L, a U, a T), so a slanted edge is refused first.
static func _is_rectilinear(poly: PackedVector2Array) -> bool:
	var count := poly.size()
	if count < 3:
		return false
	for index in count:
		var edge := poly[(index + 1) % count] - poly[index]
		if absf(edge.x) > RECTILINEAR_TOLERANCE and absf(edge.y) > RECTILINEAR_TOLERANCE:
			return false
	return true


## Every cell centre inside the outline, and the cells adding up to its area. A
## gap or a spill means the split is not exact, so the plan is refused rather than
## covered by the outline's bounding rectangle.
static func _covers_outline(parts: Array[Rect2], poly: PackedVector2Array) -> bool:
	var total := 0.0
	for rect in parts:
		if not Geom2D.point_in_polygon(rect.get_center(), poly):
			return false
		total += rect.get_area()
	var want := absf(Geom2D.signed_area(poly))
	return absf(total - want) <= maxf(0.001, want * 0.000001)


## Rectangular decomposition by the polygon's own coordinate grid, then a greedy
## merge. An L-shaped outline becomes two rectangles; ids are `<parent>_0`, `_1`.
static func _decompose(poly: PackedVector2Array) -> Array[Rect2]:
	var xs := _unique_coordinates(poly, true)
	var ys := _unique_coordinates(poly, false)
	var cells: Array[Rect2] = []
	for y_index in maxi(0, ys.size() - 1):
		for x_index in maxi(0, xs.size() - 1):
			var rect := Rect2(
				xs[x_index],
				ys[y_index],
				xs[x_index + 1] - xs[x_index],
				ys[y_index + 1] - ys[y_index]
			)
			if rect.get_area() < MIN_PIECE_AREA:
				continue
			if Geom2D.point_in_polygon(rect.get_center(), poly):
				cells.append(rect)
	var merged := _merge_rectangles(cells)
	merged.sort_custom(func(a: Rect2, b: Rect2) -> bool:
		if absf(a.position.y - b.position.y) > 0.0001:
			return a.position.y < b.position.y
		return a.position.x < b.position.x
	)
	return merged


static func _unique_coordinates(poly: PackedVector2Array, use_x: bool) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	for point in poly:
		values.append(point.x if use_x else point.y)
	values.sort()
	var out := PackedFloat32Array()
	for value in values:
		if out.is_empty() or absf(out[out.size() - 1] - value) > 0.00001:
			out.append(value)
	return out


static func _merge_rectangles(cells: Array[Rect2]) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for cell in cells:
		out.append(cell)
	var guard := 0
	var changed := true
	while changed and guard < MERGE_GUARD:
		guard += 1
		changed = false
		for i in out.size():
			for j in range(i + 1, out.size()):
				var merged := _merge_pair(out[i], out[j])
				if merged.size.x <= 0.0 or merged.size.y <= 0.0:
					continue
				out[i] = merged
				out.remove_at(j)
				changed = true
				break
			if changed:
				break
	return out


static func _merge_pair(a: Rect2, b: Rect2) -> Rect2:
	var empty := Rect2()
	if absf(a.position.y - b.position.y) <= 0.0001 and absf(a.size.y - b.size.y) <= 0.0001:
		if absf(a.end.x - b.position.x) <= 0.0001 or absf(b.end.x - a.position.x) <= 0.0001:
			return a.merge(b)
	if absf(a.position.x - b.position.x) <= 0.0001 and absf(a.size.x - b.size.x) <= 0.0001:
		if absf(a.end.y - b.position.y) <= 0.0001 or absf(b.end.y - a.position.y) <= 0.0001:
			return a.merge(b)
	return empty


static func _rect_polygon(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])


# --- applicability -----------------------------------------------------------


static func _add_applicability_advisory(
	profile: StringName,
	outline: PackedVector2Array,
	issues: Array[Dictionary],
	target: StringName
) -> void:
	var bounds := _bounds(outline)
	var long_side := maxf(bounds.size.x, bounds.size.y)
	var short_side := maxf(0.001, minf(bounds.size.x, bounds.size.y))
	var ratio := long_side / short_side
	if profile == RoofProfileCatalog.PROFILE_DOME and ratio > 1.35:
		issues.append(_issue(ISSUE_DOME_ELONGATED, SEVERITY_ADVISORY,
			"A dome reads best on a round footprint; this outline is %.1f times longer than it is wide." % ratio,
			target))
	elif profile == RoofProfileCatalog.PROFILE_BARREL and ratio < 1.2:
		issues.append(_issue(ISSUE_BARREL_SQUARE, SEVERITY_ADVISORY,
			"A barrel vault reads best on an elongated footprint; this outline is nearly square. A dome suits a square bay.",
			target))


static func _is_convex(poly: PackedVector2Array) -> bool:
	var count := poly.size()
	if count < 3:
		return false
	var sign := 0
	for i in count:
		var a := poly[i]
		var b := poly[(i + 1) % count]
		var c := poly[(i + 2) % count]
		var cross := (b - a).cross(c - b)
		if absf(cross) <= 0.000001:
			continue
		var current := 1 if cross > 0.0 else -1
		if sign == 0:
			sign = current
		elif sign != current:
			return false
	return true


# --- issues ------------------------------------------------------------------


static func _issue(
	code: StringName,
	severity: StringName,
	reason: String,
	target: StringName,
	alternatives: Array = [],
	can_subdivide: bool = false
) -> Dictionary:
	var alternative_ids: Array[StringName] = []
	for raw in alternatives:
		alternative_ids.append(StringName(raw))
	return {
		"code": code,
		"severity": severity,
		"reason": reason,
		"target": target,
		"alternatives": alternative_ids,
		"can_subdivide": can_subdivide,
	}


# --- value helpers -----------------------------------------------------------


static func _slots(value: Variant) -> Dictionary:
	var out := {}
	if not (value is Dictionary):
		return out
	var source: Dictionary = value
	for key in ["roof", "trim", "gutter"]:
		var raw: Variant = source.get(key, source.get(StringName(key), null))
		if raw == null:
			continue
		var text := str(raw).strip_edges()
		if not text.is_empty():
			out[StringName(key)] = StringName(text)
	return out


static func _finite(value: Variant, fallback: float) -> float:
	if value is float:
		return float(value) if is_finite(float(value)) else fallback
	if value is int:
		return float(value)
	return fallback


static func _bounds(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var minimum := poly[0]
	var maximum := poly[0]
	for point in poly:
		minimum.x = minf(minimum.x, point.x)
		minimum.y = minf(minimum.y, point.y)
		maximum.x = maxf(maximum.x, point.x)
		maximum.y = maxf(maximum.y, point.y)
	return Rect2(minimum, maximum - minimum)
