class_name MassingCurve
extends RefCounted
## BC3.5 — curved exterior wall runs with two anchors and one bulge handle.
##
## A curve row is pure value data and is stored in the story's `curves` feature
## bucket, which FacadeRuns already reads:
##   {
##     curve_id: StringName, story_id: StringName,
##     source_id: StringName, source_kind: StringName ("curve"),
##     a: Vector2, b: Vector2,                 current chord, plan metres
##     bulge: float,                           sagitta / chord, +0.49 .. -0.49
##     height: float, thickness: float, segments: int,
##     original_edge: Dictionary,              immutable witness of the source
##   }
##
## `original_edge` is the identity anchor the recompile path needs. It is written
## once, when the curve is created (or converted from a wall or block edge), and
## every handle drag leaves it untouched. FacadeRuns can therefore keep an opening
## on the same source id, and rebound to the same recorded geometry, after the
## curve is reshaped. `source_id` is preserved for the same reason: a curve that
## replaces a wall keeps the wall's id, so its openings never detach.
##
## The module is pure: normalise, handles, drag, tessellate, export. It never
## mutates an input row and never touches the draft, the Studio or a mesh builder.

const KIND_CURVE := &"curve"
const HANDLE_A := &"anchor_a"
const HANDLE_B := &"anchor_b"
const HANDLE_BULGE := &"bulge"
const HANDLE_IDS: Array[StringName] = [HANDLE_A, HANDLE_B, HANDLE_BULGE]

const MIN_CHORD := MassingGeom.MIN_CHORD
const MAX_BULGE := MassingGeom.MAX_BULGE
const MAX_CHORD := MassingGeom.MAX_CHORD
const DEFAULT_SEGMENTS := 16
const MIN_SEGMENTS := 2
const MAX_SEGMENTS := 64
const MIN_HEIGHT := 0.5
const MAX_HEIGHT := 12.0
const MIN_THICKNESS := 0.02
const MAX_THICKNESS := 1.0
const DEFAULT_BULGE := 0.2

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"
const ISSUE_BAD_ROW := &"curve_bad_row"
const ISSUE_CHORD_SHORT := &"curve_chord_too_short"
const ISSUE_CHORD_LONG := &"curve_chord_long"
const ISSUE_NOT_FINITE := &"curve_not_finite"
const ISSUE_BULGE_CLAMPED := &"curve_bulge_clamped"
const ISSUE_UNKNOWN_HANDLE := &"curve_unknown_handle"
const ISSUE_BAD_HANDLE_VALUE := &"curve_bad_handle_value"


# --- construction ------------------------------------------------------------


## A new curve row. `source_id` defaults to the curve's own id; pass the original
## wall or block edge id when the curve replaces it, so the recompile path keeps
## the openings that were anchored there.
static func make(
	story_id: StringName,
	a: Vector2,
	b: Vector2,
	bulge: float = DEFAULT_BULGE,
	options: Dictionary = {}
) -> Dictionary:
	# A non-finite bulge is a refused row, not a silent straight wall. The load
	# path reports it as curve_not_finite; the constructor refuses it here.
	if not is_finite(bulge):
		return {}
	var curve_id := StringName(str(options.get("curve_id", "")))
	if String(curve_id).is_empty():
		curve_id = Ids.next(&"curve")
	var source_id := StringName(str(options.get("source_id", curve_id)))
	if String(source_id).is_empty():
		source_id = curve_id
	var height := clampf(_number(options.get("height", 3.0), 3.0), MIN_HEIGHT, MAX_HEIGHT)
	var thickness := clampf(_number(options.get("thickness", 0.2), 0.2), MIN_THICKNESS, MAX_THICKNESS)
	var segments := clampi(int(_number(options.get("segments", DEFAULT_SEGMENTS), DEFAULT_SEGMENTS)),
		MIN_SEGMENTS, MAX_SEGMENTS)
	var safe_bulge := _clamp_bulge(bulge)
	var row := {
		"curve_id": curve_id,
		"story_id": story_id,
		"source_id": source_id,
		"source_kind": KIND_CURVE,
		"a": a,
		"b": b,
		"bulge": safe_bulge,
		"height": height,
		"thickness": thickness,
		"segments": segments,
		"original_edge": {},
	}
	var original: Variant = options.get("original_edge", null)
	if original is Dictionary and not (original as Dictionary).is_empty():
		row["original_edge"] = _normalize_edge(original as Dictionary, source_id, a, b, safe_bulge)
	else:
		row["original_edge"] = _edge_witness(a, b, safe_bulge, source_id)
	return row


## A curve converted from a wall or block edge. The original edge is the given
## source geometry, not the (possibly already bowed) new chord.
static func from_edge(
	source_id: StringName,
	source_kind: StringName,
	story_id: StringName,
	a: Vector2,
	b: Vector2,
	options: Dictionary = {}
) -> Dictionary:
	var merged := options.duplicate(true)
	merged["source_id"] = source_id
	merged["original_edge"] = _edge_witness(a, b, _clamp_bulge(_number(options.get("bulge", 0.0), 0.0)), source_id)
	merged["source_kind"] = source_kind
	var row := make(story_id, a, b, _number(options.get("bulge", 0.0), 0.0), merged)
	row["source_kind"] = StringName(str(source_kind)) if not String(source_kind).is_empty() else KIND_CURVE
	return row


## Normalise a stored or caller-supplied row. False refuses the whole row; the
## returned issues carry the reason. Never half-loads and never invents ids for a
## row that is meant to be an edit of an existing one.
static func normalize(value: Variant, context: Dictionary = {}) -> Dictionary:
	var evaluated := evaluate(value, context)
	if bool(evaluated["ok"]):
		return (evaluated["curve"] as Dictionary).duplicate(true)
	return {}


## The same normalisation as normalize(), with the issues kept. A refused row
## answers `ok = false` and an empty `curve`.
static func evaluate(value: Variant, context: Dictionary = {}) -> Dictionary:
	var issues: Array[Dictionary] = []
	if not (value is Dictionary):
		_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING, "A curve must be a value record.", &"")
		return {"ok": false, "curve": {}, "issues": issues}
	var source: Dictionary = value
	var story_id := StringName(str(source.get("story_id", context.get("story_id", ""))))
	var curve_id := StringName(str(source.get("curve_id", source.get("id", ""))))
	if String(curve_id).is_empty():
		curve_id = StringName(str(context.get("curve_id", "")))
	if String(curve_id).is_empty():
		_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING, "A curve needs a stable id.", &"")
		return {"ok": false, "curve": {}, "issues": issues}
	var a := _point(source.get("a", source.get("start", null)))
	var b := _point(source.get("b", source.get("end", null)))
	if not (a.is_finite() and b.is_finite()):
		_add_issue(issues, ISSUE_NOT_FINITE, SEVERITY_BLOCKING,
			"A curve anchor is not a finite point.", curve_id)
		return {"ok": false, "curve": {}, "issues": issues}
	var chord := a.distance_to(b)
	if chord < MIN_CHORD - MassingGeom.EPSILON:
		_add_issue(issues, ISSUE_CHORD_SHORT, SEVERITY_BLOCKING,
			"A curve needs two anchors at least %.2f m apart." % MIN_CHORD, curve_id)
		return {"ok": false, "curve": {}, "issues": issues}
	if chord > MAX_CHORD:
		_add_issue(issues, ISSUE_CHORD_LONG, SEVERITY_ADVISORY,
			"This curve is %.1f m long. Check that both anchors are on the right walls." % chord, curve_id)
	var bulge_value: Variant = source.get("bulge", source.get("arc_bulge", 0.0))
	var raw_bulge := 0.0
	if bulge_value is float:
		raw_bulge = float(bulge_value)
	elif bulge_value is int:
		raw_bulge = float(bulge_value)
	if not is_finite(raw_bulge):
		_add_issue(issues, ISSUE_NOT_FINITE, SEVERITY_BLOCKING,
			"A curve bulge is not a finite number.", curve_id)
		return {"ok": false, "curve": {}, "issues": issues}
	var bulge := _clamp_bulge(raw_bulge)
	if not is_equal_approx(bulge, raw_bulge):
		_add_issue(issues, ISSUE_BULGE_CLAMPED, SEVERITY_ADVISORY,
			"Bulge is limited to ±%.2f (a half-chord bow); it was clamped from %.2f." % [MAX_BULGE, raw_bulge],
			curve_id)
	var source_id := StringName(str(source.get("source_id", curve_id)))
	if String(source_id).is_empty():
		source_id = curve_id
	var original: Variant = source.get("original_edge", null)
	var original_row: Dictionary = original if original is Dictionary else {}
	var original_edge := _normalize_edge(original_row, source_id, a, b, bulge)
	var row := {
		"curve_id": curve_id,
		"story_id": story_id,
		"source_id": source_id,
		"source_kind": StringName(str(source.get("source_kind", context.get("source_kind", KIND_CURVE)))),
		"a": a,
		"b": b,
		"bulge": bulge,
		"height": clampf(_number(source.get("height", context.get("height", 3.0)), 3.0), MIN_HEIGHT, MAX_HEIGHT),
		"thickness": clampf(_number(source.get("thickness", 0.2), 0.2), MIN_THICKNESS, MAX_THICKNESS),
		"segments": clampi(int(_number(source.get("segments", DEFAULT_SEGMENTS), DEFAULT_SEGMENTS)),
			MIN_SEGMENTS, MAX_SEGMENTS),
		"original_edge": original_edge,
	}
	return {"ok": true, "curve": row, "issues": issues}


## Every curve in a bucket, in array order. A malformed row is skipped with one
## issue, never half-loaded into the plan.
static func normalize_many(value: Variant, context: Dictionary = {}) -> Dictionary:
	var curves: Array[Dictionary] = []
	var issues: Array[Dictionary] = []
	var seen: Dictionary = {}
	if not (value is Array):
		return {"ok": value == null, "curves": curves, "issues": issues}
	for raw in value as Array:
		var evaluated := evaluate(raw, context)
		for issue in evaluated["issues"] as Array:
			issues.append((issue as Dictionary).duplicate(true))
		if not bool(evaluated["ok"]):
			continue
		var row: Dictionary = evaluated["curve"]
		var curve_id := StringName(str(row["curve_id"]))
		if seen.has(curve_id):
			_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING,
				"Two curves share the id %s; the later one was skipped." % String(curve_id), curve_id)
			continue
		seen[curve_id] = true
		curves.append(row)
	return {"ok": true, "curves": curves, "issues": issues}


# --- handles -----------------------------------------------------------------


## The three edit handles: both anchors at the chord ends and the bulge handle at
## the arc apex. `point` is plan space; `lift` is for a view that draws them above
## the story plane.
static func handles(curve: Dictionary, plane_y: float = 0.0, lift: float = 0.06) -> Array[Dictionary]:
	var a := _point(curve.get("a", null))
	var b := _point(curve.get("b", null))
	var bulge := _number(curve.get("bulge", 0.0), 0.0)
	var apex := MassingGeom.midpoint(a, b, bulge)
	return [
		{"handle": HANDLE_A, "point": a, "world": Vector3(a.x, plane_y + lift, a.y), "label": "Start anchor"},
		{"handle": HANDLE_B, "point": b, "world": Vector3(b.x, plane_y + lift, b.y), "label": "End anchor"},
		{"handle": HANDLE_BULGE, "point": apex, "world": Vector3(apex.x, plane_y + lift, apex.y), "label": "Bulge"},
	]


static func handle_point(curve: Dictionary, handle: StringName) -> Vector2:
	for row in handles(curve):
		if StringName(str(row["handle"])) == handle:
			return row["point"]
	return Vector2.ZERO


## Move one handle. An anchor snaps to the structural grid; the bulge handle snaps
## its sagitta to 5 cm. The source id and the original edge are never touched.
## A refused drag returns the input row unchanged.
static func drag(curve: Dictionary, handle: StringName, point: Vector2, options: Dictionary = {}) -> Dictionary:
	var issues: Array[Dictionary] = []
	var curve_id := StringName(str(curve.get("curve_id", "")))
	if not point.is_finite():
		_add_issue(issues, ISSUE_BAD_HANDLE_VALUE, SEVERITY_BLOCKING,
			"That handle position is not a finite point.", curve_id)
		return {"ok": false, "curve": curve.duplicate(true), "issues": issues}
	var out := curve.duplicate(true)
	var a := _point(out.get("a", null))
	var b := _point(out.get("b", null))
	var bulge := _number(out.get("bulge", 0.0), 0.0)
	var snap := _number(options.get("snap", MassingGeom.SNAP), MassingGeom.SNAP)
	match handle:
		HANDLE_A:
			var next_a := MassingGeom.snap_point(point, snap)
			if next_a.distance_to(b) < MIN_CHORD - MassingGeom.EPSILON:
				_add_issue(issues, ISSUE_CHORD_SHORT, SEVERITY_BLOCKING,
					"A curve needs two anchors at least %.2f m apart." % MIN_CHORD, curve_id)
				return {"ok": false, "curve": curve.duplicate(true), "issues": issues}
			out["a"] = next_a
			out["segments"] = clampi(int(out.get("segments", DEFAULT_SEGMENTS)), MIN_SEGMENTS, MAX_SEGMENTS)
		HANDLE_B:
			var next_b := MassingGeom.snap_point(point, snap)
			if a.distance_to(next_b) < MIN_CHORD - MassingGeom.EPSILON:
				_add_issue(issues, ISSUE_CHORD_SHORT, SEVERITY_BLOCKING,
					"A curve needs two anchors at least %.2f m apart." % MIN_CHORD, curve_id)
				return {"ok": false, "curve": curve.duplicate(true), "issues": issues}
			out["b"] = next_b
		HANDLE_BULGE:
			var chord := a.distance_to(b)
			if chord < MIN_CHORD - MassingGeom.EPSILON:
				_add_issue(issues, ISSUE_CHORD_SHORT, SEVERITY_BLOCKING,
					"A curve needs a chord before its bulge can be pulled.", curve_id)
				return {"ok": false, "curve": curve.duplicate(true), "issues": issues}
			var raw := MassingGeom.bulge_from_point(a, b, point)
			var snapped_sagitta := roundf(raw * chord / MassingGeom.BULGE_SNAP) * MassingGeom.BULGE_SNAP
			var next_bulge := snapped_sagitta / chord
			var clamped := _clamp_bulge(next_bulge)
			if not is_equal_approx(clamped, next_bulge):
				_add_issue(issues, ISSUE_BULGE_CLAMPED, SEVERITY_ADVISORY,
					"Bulge is limited to ±%.2f; the handle stopped at the limit." % MAX_BULGE, curve_id)
			out["bulge"] = clamped
		_:
			_add_issue(issues, ISSUE_UNKNOWN_HANDLE, SEVERITY_BLOCKING,
				"Unknown curve handle '%s'." % String(handle), curve_id)
			return {"ok": false, "curve": curve.duplicate(true), "issues": issues}
	return {"ok": true, "curve": out, "issues": issues}


## Set both anchors without touching the bulge or the original edge.
static func with_endpoints(curve: Dictionary, a: Vector2, b: Vector2) -> Dictionary:
	var out := curve.duplicate(true)
	out["a"] = a
	out["b"] = b
	return out


## Set the bulge. Clamped to the same limit as a drag, with no issue (a caller
## that wants the advisory uses normalize()/drag()).
static func with_bulge(curve: Dictionary, bulge: float) -> Dictionary:
	var out := curve.duplicate(true)
	out["bulge"] = _clamp_bulge(bulge)
	return out


# --- geometry and handoff ----------------------------------------------------


static func length(curve: Dictionary) -> float:
	return MassingGeom.arc_length(
		_point(curve.get("a", null)),
		_point(curve.get("b", null)),
		_number(curve.get("bulge", 0.0), 0.0)
	)


static func chord_length(curve: Dictionary) -> float:
	return _point(curve.get("a", null)).distance_to(_point(curve.get("b", null)))


static func midpoint(curve: Dictionary) -> Vector2:
	return MassingGeom.midpoint(
		_point(curve.get("a", null)),
		_point(curve.get("b", null)),
		_number(curve.get("bulge", 0.0), 0.0)
	)


static func polyline(curve: Dictionary, segments: int = 0) -> PackedVector2Array:
	var count := segments if segments > 0 else int(curve.get("segments", DEFAULT_SEGMENTS))
	return MassingGeom.polyline(
		_point(curve.get("a", null)),
		_point(curve.get("b", null)),
		_number(curve.get("bulge", 0.0), 0.0),
		count
	)


static func bounds(curve: Dictionary) -> Rect2:
	var points := polyline(curve, maxi(int(curve.get("segments", DEFAULT_SEGMENTS)), 8))
	if points.is_empty():
		return Rect2()
	var minimum := points[0]
	var maximum := points[0]
	for point in points:
		minimum.x = minf(minimum.x, point.x)
		minimum.y = minf(minimum.y, point.y)
		maximum.x = maxf(maximum.x, point.x)
		maximum.y = maxf(maximum.y, point.y)
	return Rect2(minimum, maximum - minimum)


## The immutable source witness. A caller may read it but must not write it back
## with edited geometry: the whole point is that it does not move.
static func original_edge(curve: Dictionary) -> Dictionary:
	var raw: Variant = curve.get("original_edge", {})
	if not (raw is Dictionary):
		return {}
	return (raw as Dictionary).duplicate(true)


static func source_id(curve: Dictionary) -> StringName:
	return StringName(str(curve.get("source_id", curve.get("curve_id", ""))))


## FacadeRuns' extra-run shape. `base_y` is story-local and always 0: collect()
## adds the story's elevation from its own `base_y` option, so a caller that also
## passes the story base applies it ONCE. `story_base_y` keeps the absolute
## elevation for a consumer that builds its own run list. The source id is the
## curve's, not a new one, which is what keeps an existing opening attached.
static func to_extra_run(curve: Dictionary, story_base_y: float = 0.0) -> Dictionary:
	var a := _point(curve.get("a", null))
	var b := _point(curve.get("b", null))
	var source := source_id(curve)
	return {
		"run_id": StringName("%s|curve" % String(source)),
		"source_id": source,
		"source_kind": StringName(str(curve.get("source_kind", KIND_CURVE))),
		"a": a,
		"b": b,
		"start": a,
		"end": b,
		"bulge": _number(curve.get("bulge", 0.0), 0.0),
		"arc_bulge": _number(curve.get("bulge", 0.0), 0.0),
		"height": clampf(_number(curve.get("height", 3.0), 3.0), MIN_HEIGHT, MAX_HEIGHT),
		"thickness": clampf(_number(curve.get("thickness", 0.2), 0.2), MIN_THICKNESS, MAX_THICKNESS),
		"base_y": 0.0,
		"story_base_y": story_base_y,
		"original_edge": original_edge(curve),
	}


# --- helpers -----------------------------------------------------------------


static func _edge_witness(a: Vector2, b: Vector2, bulge: float, source_id: StringName) -> Dictionary:
	return {
		"source_id": String(source_id),
		"a": [a.x, a.y],
		"b": [b.x, b.y],
		"bulge": bulge,
		"chord": a.distance_to(b),
		"length": MassingGeom.arc_length(a, b, bulge),
	}


## Keep a stored witness whole, and fill any missing field from the current edge.
## A witness never follows a later handle drag: that is the identity record.
static func _normalize_edge(raw: Dictionary, source_id: StringName, a: Vector2, b: Vector2, bulge: float) -> Dictionary:
	var fallback := _edge_witness(a, b, bulge, source_id)
	if raw.is_empty():
		return fallback
	var start := _point(raw.get("a", fallback["a"]))
	var end := _point(raw.get("b", fallback["b"]))
	if not (start.is_finite() and end.is_finite()) or start.distance_to(end) < MIN_CHORD - MassingGeom.EPSILON:
		return fallback
	var stored_bulge := _number(raw.get("bulge", bulge), bulge)
	return {
		"source_id": str(raw.get("source_id", source_id)),
		"a": [start.x, start.y],
		"b": [end.x, end.y],
		"bulge": stored_bulge,
		"chord": start.distance_to(end),
		"length": MassingGeom.arc_length(start, end, stored_bulge),
	}


static func _clamp_bulge(value: float) -> float:
	if not is_finite(value):
		return 0.0
	return clampf(value, -MAX_BULGE, MAX_BULGE)


static func _point(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Array:
		var rows: Array = value
		if rows.size() >= 2:
			var x := _number(rows[0], NAN)
			var y := _number(rows[1], NAN)
			if is_finite(x) and is_finite(y):
				return Vector2(x, y)
	return Vector2(NAN, NAN)


static func _number(value: Variant, fallback: float) -> float:
	if value is float:
		return float(value) if is_finite(float(value)) else fallback
	if value is int:
		return float(value)
	return fallback


static func _add_issue(
	issues: Array[Dictionary],
	code: StringName,
	severity: StringName,
	reason: String,
	target_id: StringName
) -> void:
	issues.append({
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_id": target_id,
	})
