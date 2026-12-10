class_name MassingAccess
extends RefCounted
## BC3.5 — exterior access anchors for split-level platforms.
##
## An access row is stored in the story's `access` feature bucket:
##   {access_id, platform_id, story_id, kind: "stair"|"ramp", side: int,
##    t: float (0..1 along the platform edge), width: float, max_riser, tread}
##
## resolve() turns the anchor into a buildable flight or ramp from grade to the
## platform top: the landing point on the platform edge, the outward direction,
## the rise, the step count or ramp run, and a walk-surface record for mobility.
## It never writes navigation, a mesh, a draft or the treasury.
##
## A rise too tall for one flight is blocking `access_too_many_steps` with the
## number in the reason; a ramp is always 1:12, so a run beyond the caller's
## reach is blocking `access_run_too_long`. Width below 1.0 m is blocking.

const KIND_STAIR := &"stair"
const KIND_RAMP := &"ramp"
const KINDS: Array[StringName] = [KIND_STAIR, KIND_RAMP]

const MAX_RISERS := 18
const DEFAULT_MAX_RISER := 0.18
const MIN_MAX_RISER := 0.15
const MAX_MAX_RISER := 0.2
const DEFAULT_TREAD := 0.28
const MIN_TREAD := 0.25
const MAX_TREAD := 0.32
const RAMP_SLOPE := 1.0 / 12.0
const DEFAULT_WIDTH := 1.2
## A usable stair or ramp is at least 1.0 m; a narrower anchor is stored so the
## edit can be repaired, and it is blocking until then.
const MIN_WIDTH := 1.0
const MIN_STORED_WIDTH := 0.6
const MAX_WIDTH := 3.0
const NARROW_WIDTH := 1.1
const RAMP_NARROW_WIDTH := 1.2
const DEFAULT_MAX_RUN := 40.0

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"
const ISSUE_BAD_ROW := &"access_bad_row"
const ISSUE_NOT_NEEDED := &"access_not_needed"
const ISSUE_TOO_MANY_STEPS := &"access_too_many_steps"
const ISSUE_RISER_TOO_HIGH := &"access_riser_too_high"
const ISSUE_RUN_TOO_LONG := &"access_run_too_long"
const ISSUE_TOO_NARROW := &"access_too_narrow"
const ISSUE_NARROW := &"access_narrow"


# --- rows --------------------------------------------------------------------


static func make(
	platform_id: StringName,
	story_id: StringName,
	kind: StringName = KIND_STAIR,
	side: int = MassingGeom.SIDE_SOUTH,
	t: float = 0.5,
	options: Dictionary = {}
) -> Dictionary:
	var access_id := StringName(str(options.get("access_id", "")))
	if String(access_id).is_empty():
		access_id = Ids.next(&"access")
	var resolved_kind := kind if KINDS.has(kind) else KIND_STAIR
	return {
		"access_id": access_id,
		"platform_id": platform_id,
		"story_id": story_id,
		"kind": resolved_kind,
		"side": clampi(side, 0, MassingGeom.SIDES.size() - 1),
		"t": clampf(t, 0.02, 0.98),
		"width": clampf(_number(options.get("width", DEFAULT_WIDTH), DEFAULT_WIDTH), MIN_STORED_WIDTH, MAX_WIDTH),
		"max_riser": clampf(_number(options.get("max_riser", DEFAULT_MAX_RISER), DEFAULT_MAX_RISER),
			MIN_MAX_RISER, MAX_MAX_RISER),
		"tread": clampf(_number(options.get("tread", DEFAULT_TREAD), DEFAULT_TREAD), MIN_TREAD, MAX_TREAD),
	}


static func normalize(value: Variant, context: Dictionary = {}) -> Dictionary:
	var evaluated := evaluate(value, context)
	if bool(evaluated["ok"]):
		return (evaluated["access"] as Dictionary).duplicate(true)
	return {}


## Normalise one row without resolving it against a platform.
static func evaluate(value: Variant, context: Dictionary = {}) -> Dictionary:
	var issues: Array[Dictionary] = []
	if not (value is Dictionary):
		_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING,
			"An access anchor must be a value record.", &"")
		return {"ok": false, "blocking": true, "access": {}, "issues": issues}
	var source: Dictionary = value
	var access_id := StringName(str(source.get("access_id", source.get("id", ""))))
	if String(access_id).is_empty():
		access_id = StringName(str(context.get("access_id", "")))
	var platform_id := StringName(str(source.get("platform_id", "")))
	if String(access_id).is_empty() or String(platform_id).is_empty():
		_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING,
			"An access anchor needs its own id and a platform.", access_id)
		return {"ok": false, "blocking": true, "access": {}, "issues": issues}
	var story_id := StringName(str(source.get("story_id", context.get("story_id", ""))))
	var kind := StringName(str(source.get("kind", KIND_STAIR)))
	if not KINDS.has(kind):
		_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING,
			"Unknown access kind '%s'; use a stair or a ramp." % String(kind), access_id)
		return {"ok": false, "blocking": true, "access": {}, "issues": issues}
	var row := {
		"access_id": access_id,
		"platform_id": platform_id,
		"story_id": story_id,
		"kind": kind,
		"side": MassingGeom.side_index(source.get("side", MassingGeom.SIDE_SOUTH)),
		"t": clampf(_number(source.get("t", 0.5), 0.5), 0.02, 0.98),
		"width": clampf(_number(source.get("width", DEFAULT_WIDTH), DEFAULT_WIDTH), MIN_STORED_WIDTH, MAX_WIDTH),
		"max_riser": clampf(_number(source.get("max_riser", DEFAULT_MAX_RISER), DEFAULT_MAX_RISER),
			MIN_MAX_RISER, MAX_MAX_RISER),
		"tread": clampf(_number(source.get("tread", DEFAULT_TREAD), DEFAULT_TREAD), MIN_TREAD, MAX_TREAD),
	}
	return {"ok": true, "blocking": false, "access": row, "issues": issues}


# --- resolution --------------------------------------------------------------


## Resolve one anchor against its solved platform and grade. `platform` is the
## platform record evaluate() publishes (`rect`, `top_y`, `platform_id`).
static func resolve(
	access_row: Dictionary,
	platform: Dictionary,
	ground_y: float,
	context: Dictionary = {}
) -> Dictionary:
	var issues: Array[Dictionary] = []
	var access_id := StringName(str(access_row.get("access_id", "")))
	if platform.is_empty():
		_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING,
			"This access anchor points at a platform that no longer exists.", access_id)
		return {"ok": false, "blocking": true, "issues": issues, "walk_surface": {}}
	var rect: Rect2 = platform.get("rect", Rect2())
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING,
			"This access anchor's platform has no usable footprint.", access_id)
		return {"ok": false, "blocking": true, "issues": issues, "walk_surface": {}}
	var top_y := _number(platform.get("top_y", 0.0), 0.0)
	var ground := ground_y if is_finite(ground_y) else 0.0
	var rise := top_y - ground
	var width := clampf(_number(access_row.get("width", DEFAULT_WIDTH), DEFAULT_WIDTH), MIN_STORED_WIDTH, MAX_WIDTH)
	var kind := StringName(str(access_row.get("kind", KIND_STAIR)))
	var side := MassingGeom.side_index(access_row.get("side", MassingGeom.SIDE_SOUTH))
	var t := clampf(_number(access_row.get("t", 0.5), 0.5), 0.02, 0.98)
	var anchor := MassingGeom.side_point(rect, side, t)
	var direction := MassingGeom.outward(side)
	if rise <= 0.05:
		_add_issue(issues, ISSUE_NOT_NEEDED, SEVERITY_ADVISORY,
			"This pad is at grade; a stair or ramp is not needed.", access_id)
		return {
			"ok": false, "blocking": false, "access": access_row.duplicate(true),
			"platform_id": platform.get("platform_id", &""),
			"issues": issues, "walk_surface": {},
			"quantities": _zero_quantities(width),
			"anchor": anchor, "anchor_y": top_y, "direction": direction,
		}
	if width < MIN_WIDTH:
		_add_issue(issues, ISSUE_TOO_NARROW, SEVERITY_BLOCKING,
			"An exterior stair or ramp needs at least %.1f m clear width." % MIN_WIDTH, access_id)
	if kind == KIND_RAMP and width < RAMP_NARROW_WIDTH:
		_add_issue(issues, ISSUE_NARROW, SEVERITY_ADVISORY,
			"A ramp is easier to use at %.1f m wide or more; this one is %.2f m." % [RAMP_NARROW_WIDTH, width],
			access_id)
	if kind == KIND_STAIR and width < NARROW_WIDTH:
		_add_issue(issues, ISSUE_NARROW, SEVERITY_ADVISORY,
			"A stair is easier to use at %.1f m wide or more; this one is %.2f m." % [NARROW_WIDTH, width],
			access_id)

	var steps := 0
	var riser := 0.0
	var tread := 0.0
	var run := 0.0
	var slope := 0.0
	if kind == KIND_RAMP:
		run = rise / RAMP_SLOPE
		slope = RAMP_SLOPE
		var max_run := _number(context.get("max_run", DEFAULT_MAX_RUN), DEFAULT_MAX_RUN)
		if run > max_run + 0.001:
			_add_issue(issues, ISSUE_RUN_TOO_LONG, SEVERITY_BLOCKING,
				"A 1:12 ramp for %.2f m of rise needs %.1f m; only %.1f m is available." % [rise, run, max_run],
				access_id)
	else:
		var max_riser := clampf(_number(access_row.get("max_riser", DEFAULT_MAX_RISER), DEFAULT_MAX_RISER),
			MIN_MAX_RISER, MAX_MAX_RISER)
		tread = clampf(_number(access_row.get("tread", DEFAULT_TREAD), DEFAULT_TREAD), MIN_TREAD, MAX_TREAD)
		steps = maxi(1, ceili(rise / max_riser - 0.0001))
		riser = rise / float(steps)
		run = float(steps) * tread
		if steps > MAX_RISERS:
			_add_issue(issues, ISSUE_TOO_MANY_STEPS, SEVERITY_BLOCKING,
				"%.2f m of rise needs %d steps; one flight is limited to %d. Split it with a landing."
					% [rise, steps, MAX_RISERS], access_id)
		if riser > MAX_MAX_RISER + 0.0001:
			_add_issue(issues, ISSUE_RISER_TOO_HIGH, SEVERITY_BLOCKING,
				"A riser of %.3f m is above the %.2f m maximum." % [riser, MAX_MAX_RISER], access_id)

	var blocking := _has_blocking(issues)
	var landing := anchor + direction * 1.2
	var footprint := _run_polygon(anchor, direction, width, run, 1.2 if kind == KIND_STAIR else 0.0)
	var walk := {
		"id": access_id,
		"kind": kind,
		"platform_id": platform.get("platform_id", &""),
		"story_id": platform.get("story_id", &""),
		"elevation": top_y,
		"width": width,
		"rise_m": rise,
		"run_m": run,
		"steps": steps,
		"riser_m": riser,
		"tread_m": tread,
		"slope": slope,
		"entry_a": anchor,
		"entry_b": landing,
		"direction": direction,
		"footprint": footprint,
	}
	return {
		"ok": not blocking,
		"blocking": blocking,
		"access": (access_row as Dictionary).duplicate(true),
		"platform_id": platform.get("platform_id", &""),
		"issues": issues,
		"anchor": anchor,
		"anchor_y": top_y,
		"direction": direction,
		"landing": landing,
		"footprint": footprint,
		"walk_surface": walk,
		"quantities": {
			"rise_m": rise,
			"run_m": run,
			"steps": steps,
			"riser_m": riser,
			"tread_m": tread,
			"slope": slope,
			"width_m": width,
			"ramp_area_m2": run * width if kind == KIND_RAMP else 0.0,
			"walk_area_m2": run * width,
		},
	}


## Both ways up, with the reason a span cannot work. The stair is recommended for
## a rise over 0.6 m; a low stoop prefers the accessible ramp when it fits.
static func options_for(rise: float, width: float = DEFAULT_WIDTH, context: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var max_run := _number(context.get("max_run", DEFAULT_MAX_RUN), DEFAULT_MAX_RUN)
	var stair_steps := maxi(1, ceili(rise / DEFAULT_MAX_RISER - 0.0001))
	var stair_run := float(stair_steps) * DEFAULT_TREAD
	var stair_ok := rise > 0.05 and stair_steps <= MAX_RISERS
	out.append({
		"kind": KIND_STAIR,
		"label": "Stair — %d steps, %.1f m run" % [stair_steps, stair_run],
		"steps": stair_steps,
		"riser_m": rise / float(maxi(stair_steps, 1)),
		"run_m": stair_run,
		"ok": stair_ok,
		"reason": "" if stair_ok else "A %.2f m rise needs %d steps; split it with a landing." % [rise, stair_steps],
	})
	var ramp_run := rise / RAMP_SLOPE
	var ramp_ok := rise > 0.05 and ramp_run <= max_run
	out.append({
		"kind": KIND_RAMP,
		"label": "Ramp 1:12 — %.1f m run" % ramp_run,
		"run_m": ramp_run,
		"slope": RAMP_SLOPE,
		"width_m": width,
		"ramp_area_m2": ramp_run * width,
		"ok": ramp_ok,
		"reason": "" if ramp_ok else "A 1:12 ramp needs %.1f m; only %.1f m is available." % [ramp_run, max_run],
	})
	out[0]["recommended"] = rise > 0.6 and stair_ok
	out[1]["recommended"] = not bool(out[0]["recommended"]) and ramp_ok
	return out


## Resolve every access row against the solved platform list. An orphan anchor is
## blocking and stays in the output with its reason, never silently dropped.
static func resolve_all(
	rows: Array,
	platforms: Array[Dictionary],
	ground_y: float,
	context: Dictionary = {}
) -> Dictionary:
	var by_id: Dictionary = {}
	for platform in platforms:
		by_id[String(platform.get("platform_id", ""))] = platform
	var out: Array[Dictionary] = []
	var issues: Array[Dictionary] = []
	var walk_surfaces: Array[Dictionary] = []
	var blocking := false
	for raw in rows:
		if not (raw is Dictionary):
			_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING,
				"An access row is not a value record.", &"")
			continue
		var normalized := evaluate(raw, context)
		for issue in normalized["issues"] as Array:
			issues.append((issue as Dictionary).duplicate(true))
		if not bool(normalized["ok"]):
			blocking = true
			continue
		var access: Dictionary = normalized["access"]
		var platform: Dictionary = by_id.get(String(access["platform_id"]), {})
		var resolved := resolve(access, platform, ground_y, context)
		for issue in resolved["issues"] as Array:
			issues.append((issue as Dictionary).duplicate(true))
		if bool(resolved["blocking"]):
			blocking = true
		out.append(resolved)
		if not (resolved["walk_surface"] as Dictionary).is_empty():
			walk_surfaces.append((resolved["walk_surface"] as Dictionary).duplicate(true))
	for issue in issues:
		if StringName(issue["severity"]) == SEVERITY_BLOCKING:
			blocking = true
	return {
		"ok": not blocking,
		"blocking": blocking,
		"access": out,
		"walk_surfaces": walk_surfaces,
		"issues": issues,
	}


# --- helpers -----------------------------------------------------------------


static func _zero_quantities(width: float) -> Dictionary:
	return {
		"rise_m": 0.0, "run_m": 0.0, "steps": 0, "riser_m": 0.0, "tread_m": 0.0,
		"slope": 0.0, "width_m": width, "ramp_area_m2": 0.0, "walk_area_m2": 0.0,
	}


## The plan footprint of the flight or ramp plus its landing.
static func _run_polygon(anchor: Vector2, direction: Vector2, width: float, run: float, landing: float) -> PackedVector2Array:
	var side := Vector2(-direction.y, direction.x)
	var half := width * 0.5
	var end := anchor + direction * maxf(run, 0.3)
	var far := end + direction * landing
	return PackedVector2Array([
		anchor - side * half,
		far - side * half,
		far + side * half,
		anchor + side * half,
	])


static func _has_blocking(issues: Array[Dictionary]) -> bool:
	for issue in issues:
		if StringName(issue["severity"]) == SEVERITY_BLOCKING:
			return true
	return false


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
