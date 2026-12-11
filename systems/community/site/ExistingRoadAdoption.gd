class_name ExistingRoadAdoption
extends RefCounted
## CP4.2 — roads inside or along a community boundary become fixed `existing` edges.
##
## Input is plain data only: `WorldSnapshot.road_edges` rows (`a`/`b` curb-span endpoints,
## `side`, `half_width`, `sidewalk_width`) or rows that already carry a `points` centreline.
## A curb row is the true right-of-way half width published by `RoadService`, so a 9 m
## avenue is adopted at 9 m and a 3 m alley at 3 m — never at the `DEFAULT_PROFILE_HALF_WIDTHS`
## default. The centreline is reconstructed by moving the curb back by exactly that half
## width toward the centre, which is the inverse of `RoadNetwork.query_edges_in_rect`.
##
## A road qualifies when its right-of-way band (centreline + half width + sidewalk) touches
## the area: inside the boundary, or within `ALONG_MARGIN_M` of it. Each qualifying stretch
## is clipped exactly at the boundary, resampled at `RoadDraftMath.DRAFT_SAMPLE_M` and
## returned as one `preclipped` row per span, in the shape `StreetSynth.generate()` adopts.
## Adoption never charges (QuoteEstimator skips `source == "existing"`) and the rows are
## marked `protected`, so nothing in the planner deletes them.
##
## Pure and deterministic: equal rows give equal rows, ordered by segment id then span index.

const VERSION := 1
## How far outside the boundary the right-of-way band may sit and still count as "along".
const ALONG_MARGIN_M := 0.25
const MIN_SPAN_M := 2.0
const EPSILON := 0.0001
## Only used when a row arrives without a half width at all (a hand-written fixture).
const FALLBACK_HALF_WIDTH_M := 6.0
const AVENUE_HALF_WIDTH_M := 9.0
const ALLEY_HALF_WIDTH_M := 3.5


## One adoption pass. Result keys:
##   version        int
##   rows           Array[Dictionary]  `{segment_id, points, half_width, sidewalk_width,
##                                      profile_id, adopted, protected, preclipped,
##                                      span_index, position}` — feeds `existing` or
##                                      `params.adopted_edges`
##   inside_count   int   spans whose midpoint is inside the boundary
##   along_count    int   spans adopted from the band that only touches the boundary
##   segment_ids    Array[StringName]
##   issues         Array[Dictionary]  the Gate issue shape
static func collect(
	boundary: PackedVector2Array,
	road_rows: Array,
	options: Dictionary = {}
) -> Dictionary:
	var margin := float(options.get("along_margin_m", ALONG_MARGIN_M))
	var poly := Geom2D.to_ccw(_dedupe(boundary))
	var adopted: Array[Dictionary] = []
	var segment_ids: Array[StringName] = []
	var issues: Array[Dictionary] = []
	var span_cursor: Dictionary = {}
	var inside_count := 0
	var along_count := 0
	if poly.size() < 3:
		issues.append(_issue(
			&"existing_boundary_invalid", &"advisory",
			"Existing roads need a boundary with three points to be adopted."
		))
		return {
			"version": VERSION,
			"rows": adopted,
			"inside_count": inside_count,
			"along_count": along_count,
			"segment_ids": segment_ids,
			"issues": issues,
		}

	for centre in centrelines(road_rows):
		var segment_id := StringName(str(centre["segment_id"]))
		var half := float(centre["half_width"])
		var sidewalk := float(centre["sidewalk_width"])
		var corridor := _outward_buffer(poly, half + sidewalk + margin)
		if corridor.size() < 3:
			continue
		var spans := StreetSynth.clip_spans(centre["points"], corridor)
		# One counter per segment: a road published in pieces keeps the CP1.3 suffix
		# convention (`g:existing:<seg>`, `:1`, `:2` …) across every piece.
		var span_index := int(span_cursor.get(segment_id, 0))
		var touched := false
		for span in spans:
			if RoadDraftMath.polyline_length(span) < MIN_SPAN_M:
				continue
			var inside_plan := Geom2D.point_in_polygon(_midpoint(span), poly)
			var pieces: Array[PackedVector2Array] = []
			if inside_plan:
				pieces = StreetSynth.clip_spans(span, poly)
			else:
				pieces = [Geom2D.resample_polyline(span, RoadDraftMath.DRAFT_SAMPLE_M, false)]
			for piece in pieces:
				var sampled := Geom2D.resample_polyline(piece, RoadDraftMath.DRAFT_SAMPLE_M, false)
				if RoadDraftMath.polyline_length(sampled) < MIN_SPAN_M:
					continue
				adopted.append({
					"segment_id": segment_id,
					"points": sampled,
					"half_width": half,
					"sidewalk_width": sidewalk,
					"profile_id": StringName(str(centre["profile_id"])),
					"adopted": true,
					"protected": true,
					"preclipped": true,
					"span_index": span_index,
					"position": &"inside" if inside_plan else &"along",
				})
				span_index += 1
				touched = true
				if inside_plan:
					inside_count += 1
				else:
					along_count += 1
		if touched:
			span_cursor[segment_id] = span_index
			if not segment_ids.has(segment_id):
				segment_ids.append(segment_id)

	return {
		"version": VERSION,
		"rows": adopted,
		"inside_count": inside_count,
		"along_count": along_count,
		"segment_ids": segment_ids,
		"issues": issues,
	}


## Every continuous centreline piece, one row per piece, sorted by segment id then part.
##
## A row that carries `points` is authoritative. Otherwise the published curb spans are moved
## back onto the centreline by the row's own true half width — `centre = a - right * half *
## side`. A gap in the published spans starts a new piece instead of dropping everything after
## it, and each piece keeps the width of the rows that produced it, so an avenue that narrows
## into an alley stays an avenue where it is wide and an alley where it is narrow.
##
## Result keys: `segment_id`, `part_index`, `points`, `half_width`, `sidewalk_width`,
## `profile_id`.
static func centrelines(road_rows: Array) -> Array[Dictionary]:
	var by_segment: Dictionary = {}
	for raw in road_rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var segment_id := StringName(str(row.get("segment_id", row.get("id", &""))))
		if segment_id == &"":
			continue
		var entry: Dictionary = by_segment.get(segment_id, {
			"segment_id": segment_id,
			"runs": [] as Array[Dictionary],
			"sidewalk_width": 0.0,
			"profile_id": &"",
		})
		entry["sidewalk_width"] = maxf(
			float(entry["sidewalk_width"]), float(row.get("sidewalk_width", 0.0))
		)
		var profile := StringName(str(row.get("profile_id", &"")))
		if profile != &"":
			entry["profile_id"] = profile
		var half := float(row.get("half_width", 0.0))
		if half <= 0.0:
			half = FALLBACK_HALF_WIDTH_M
		var points := _polyline(row.get("points", null))
		var runs: Array[Dictionary] = entry["runs"]
		if points.size() >= 2:
			runs.append({"kind": &"points", "points": points, "half_width": half})
		else:
			var a_value: Variant = row.get("a", null)
			var b_value: Variant = row.get("b", null)
			if a_value is Vector2 and b_value is Vector2:
				var side := int(row.get("side", 1))
				if side == 0:
					side = 1
				runs.append({
					"kind": &"curb",
					"a": a_value as Vector2,
					"b": b_value as Vector2,
					"side": side,
					"half_width": half,
				})
		entry["runs"] = runs
		by_segment[segment_id] = entry

	var keys: Array[StringName] = []
	for raw_key in by_segment.keys():
		keys.append(raw_key as StringName)
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))

	var out: Array[Dictionary] = []
	for segment_id in keys:
		var entry: Dictionary = by_segment[segment_id]
		var runs: Array = entry["runs"]
		var profile := StringName(str(entry["profile_id"]))
		var pieces: Array[Dictionary] = []
		for run in runs:
			var row: Dictionary = run
			if StringName(str(row["kind"])) == &"points":
				pieces.append({
					"points": row["points"],
					"half_width": float(row["half_width"]),
				})
		for piece in _curb_pieces(runs):
			pieces.append(piece)
		var part_index := 0
		for piece in pieces:
			var points: PackedVector2Array = piece["points"]
			if points.size() < 2:
				continue
			var half := float(piece["half_width"])
			var piece_profile := profile if profile != &"" else _profile_for_half_width(half)
			out.append({
				"segment_id": segment_id,
				"part_index": part_index,
				"points": points,
				"half_width": half,
				"sidewalk_width": float(entry["sidewalk_width"]),
				"profile_id": piece_profile,
			})
			part_index += 1
	return out


## Chain one side's curb spans into centreline pieces, splitting at any gap. Only the side
## with the most spans is used, so the two published curbs never produce two roads.
static func _curb_pieces(runs: Array) -> Array[Dictionary]:
	var chosen := 1
	var best := -1
	for candidate in [1, -1]:
		var count := 0
		for raw in runs:
			var row: Dictionary = raw
			if StringName(str(row.get("kind", &""))) == &"curb" and int(row["side"]) == candidate:
				count += 1
		if count > best:
			best = count
			chosen = candidate
	var pieces: Array[Dictionary] = []
	var current := PackedVector2Array()
	var current_width := 0.0
	for raw in runs:
		var row: Dictionary = raw
		if StringName(str(row.get("kind", &""))) != &"curb" or int(row["side"]) != chosen:
			continue
		var width := float(row.get("half_width", 0.0))
		if width <= 0.0:
			width = FALLBACK_HALF_WIDTH_M
		var a: Vector2 = row["a"]
		var b: Vector2 = row["b"]
		var tangent := b - a
		if tangent.length_squared() <= 0.000001:
			continue
		tangent = tangent.normalized()
		var right := Vector2(-tangent.y, tangent.x)
		var centre_a := a - right * width * float(chosen)
		var centre_b := b - right * width * float(chosen)
		if not current.is_empty() and current[current.size() - 1].distance_to(centre_a) > 0.5:
			if current.size() >= 2:
				pieces.append({"points": current, "half_width": current_width})
			current = PackedVector2Array()
		if current.is_empty():
			current.append(centre_a)
			current_width = width
		current.append(centre_b)
		current_width = maxf(current_width, width)
	if current.size() >= 2:
		pieces.append({"points": current, "half_width": current_width})
	return pieces


## Segment ids protected by this adoption. A commit or a revision keeps every one.
static func protected_segment_ids(rows: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if not bool(row.get("protected", false)):
			continue
		var segment_id := StringName(str(row.get("segment_id", &"")))
		if segment_id != &"" and not out.has(segment_id):
			out.append(segment_id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


static func total_length(rows: Array) -> float:
	var total := 0.0
	for raw in rows:
		if raw is Dictionary:
			total += RoadDraftMath.polyline_length((raw as Dictionary).get("points", PackedVector2Array()))
	return total


## True when every row in `rows` is marked protected (empty rows is `false`: nothing to keep).
static func all_protected(rows: Array) -> bool:
	if rows.is_empty():
		return false
	for raw in rows:
		if not (raw is Dictionary) or not bool((raw as Dictionary).get("protected", false)):
			return false
	return true


# --- internals -----------------------------------------------------------------------------


## Largest outward offset piece of the boundary, or an empty polygon.
static func _outward_buffer(poly: PackedVector2Array, distance: float) -> PackedVector2Array:
	if distance <= 0.0:
		return poly.duplicate()
	var pieces := Geometry2D.offset_polygon(Geom2D.to_ccw(poly), distance, Geometry2D.JOIN_MITER)
	var best := PackedVector2Array()
	var best_area := 0.0
	for piece in pieces:
		var area := absf(Geom2D.signed_area(piece))
		if area > best_area:
			best_area = area
			best = Geom2D.to_ccw(piece)
	return best


static func _profile_for_half_width(half_width: float) -> StringName:
	if half_width >= AVENUE_HALF_WIDTH_M:
		return &"avenue"
	if half_width <= ALLEY_HALF_WIDTH_M:
		return &"alley"
	return &"street"


static func _polyline(value: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	if value is PackedVector2Array:
		return value
	if value is Array:
		for raw in value as Array:
			if raw is Vector2:
				out.append(raw as Vector2)
			elif raw is Vector3:
				var point: Vector3 = raw
				out.append(Vector2(point.x, point.z))
			elif raw is Array:
				var row: Array = raw
				if row.size() >= 2:
					out.append(Vector2(float(row[0]), float(row[1])))
	return out


static func _midpoint(points: PackedVector2Array) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	if points.size() == 1:
		return points[0]
	var travelled := RoadDraftMath.polyline_length(points) * 0.5
	var walked := 0.0
	for i in range(0, points.size() - 1):
		var span := points[i].distance_to(points[i + 1])
		if walked + span >= travelled:
			var t := 0.0 if span < 0.0001 else (travelled - walked) / span
			return points[i].lerp(points[i + 1], t)
		walked += span
	return points[points.size() - 1]


static func _dedupe(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in poly:
		if out.is_empty() or out[out.size() - 1].distance_to(point) > 0.01:
			out.append(point)
	if out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= 0.01:
		out.remove_at(out.size() - 1)
	return out


static func _issue(code: StringName, severity: StringName, reason: String) -> Dictionary:
	return {
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_key": &"",
	}
