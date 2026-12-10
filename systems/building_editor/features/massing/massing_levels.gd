class_name MassingLevels
extends RefCounted
## BC3.5 — split-level exterior platforms and their foundation skirts.
##
## A platform row is stored in the story's `platforms` feature bucket:
##   {platform_id, story_id, rect: Rect2, level_steps: int,
##    skirt: bool, skirt_thickness: float}
##
## `level_steps` is an integer count of 0.2 m steps from the story base, so a
## 0.2 m transition is exact. The module snaps a requested offset to the nearest
## step and reports the snap; it never stores a free float. A raised pad gets a
## foundation skirt on every side, a sunken pad gets a retaining wall; both are
## published as parts with their face area.
##
## Pure: a platform row and a base elevation in, a solved platform out. No draft,
## no Studio, no mesh builder, no treasury mutation. Money is integer cents and
## only a feature subtotal; BC4.2 merges it into the building quote.

const VERSION := 1
const STEP := MassingGeom.LEVEL_STEP
const MIN_STEPS := MassingGeom.LEVEL_MIN_STEPS
const MAX_STEPS := MassingGeom.LEVEL_MAX_STEPS
const MIN_SIZE := 0.25
const MIN_AREA := 0.25
const SKIRT_THICKNESS := 0.15
const MIN_SKIRT_THICKNESS := 0.1
const MAX_SKIRT_THICKNESS := 0.4
const DEFAULT_LIFT := 0.4
const SLAB_THICKNESS := 0.2

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"
const ISSUE_BAD_ROW := &"platform_bad_row"
const ISSUE_TOO_SMALL := &"platform_too_small"
const ISSUE_LEVEL_SNAPPED := &"platform_level_snapped"
const ISSUE_BELOW_GRADE := &"platform_below_grade"
const ISSUE_SKIRT_NEEDS_GROUND := &"platform_skirt_needs_ground"
const ISSUE_OVERLAP := &"platform_overlap"


# --- construction ------------------------------------------------------------


## A new platform. Returns an empty row when the plan rect is unusable or the id
## is missing, so a caller can refuse cleanly instead of storing a bad pad.
static func make(
	story_id: StringName,
	rect: Rect2,
	offset: float = DEFAULT_LIFT,
	options: Dictionary = {}
) -> Dictionary:
	var platform_id := StringName(str(options.get("platform_id", "")))
	if String(platform_id).is_empty():
		platform_id = Ids.next(&"level")
	var normalized := rect.abs()
	if not normalized.is_finite() or normalized.size.x < MIN_SIZE - MassingGeom.EPSILON \
			or normalized.size.y < MIN_SIZE - MassingGeom.EPSILON:
		return {}
	var steps := MassingGeom.level_steps(offset)
	if options.has("level_steps"):
		steps = clampi(int(_number(options.get("level_steps"), 0.0)), MIN_STEPS, MAX_STEPS)
	return {
		"platform_id": platform_id,
		"story_id": story_id,
		"rect": normalized,
		"level_steps": steps,
		"skirt": bool(options.get("skirt", true)),
		"skirt_thickness": clampf(
			_number(options.get("skirt_thickness", SKIRT_THICKNESS), SKIRT_THICKNESS),
			MIN_SKIRT_THICKNESS, MAX_SKIRT_THICKNESS
		),
	}


## Normalise a stored or caller-supplied row, without derived geometry. A bad
## row answers {}; a good one keeps only the four authored fields plus its id.
static func normalize(value: Variant, context: Dictionary = {}) -> Dictionary:
	var evaluated := evaluate(value, 0.0, 0.0, context)
	if not bool(evaluated["ok"]):
		return {}
	var solved: Dictionary = evaluated["platform"]
	return {
		"platform_id": StringName(str(solved["platform_id"])),
		"story_id": StringName(str(solved["story_id"])),
		"rect": solved["rect"],
		"level_steps": int(solved["level_steps"]),
		"skirt": bool(solved["skirt"]),
		"skirt_thickness": float(solved["skirt_thickness"]),
	}


## The same as normalize() with the issues kept. `story_base_y` is the platform's
## story elevation; the solved row publishes `base_y` and `top_y` on it.
static func evaluate(
	value: Variant,
	story_base_y: float,
	ground_y: float,
	context: Dictionary = {}
) -> Dictionary:
	var issues: Array[Dictionary] = []
	if not (value is Dictionary):
		_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING, "A platform must be a value record.", &"")
		return {"ok": false, "blocking": true, "platform": {}, "issues": issues}
	var source: Dictionary = value
	var platform_id := StringName(str(source.get("platform_id", source.get("id", ""))))
	if String(platform_id).is_empty():
		platform_id = StringName(str(context.get("platform_id", "")))
	if String(platform_id).is_empty():
		_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING, "A platform needs a stable id.", &"")
		return {"ok": false, "blocking": true, "platform": {}, "issues": issues}
	var story_id := StringName(str(source.get("story_id", context.get("story_id", ""))))
	var rect := _rect(source.get("rect", null))
	if rect.size.x < MIN_SIZE - MassingGeom.EPSILON or rect.size.y < MIN_SIZE - MassingGeom.EPSILON:
		_add_issue(issues, ISSUE_TOO_SMALL, SEVERITY_BLOCKING,
			"A split-level pad needs at least %.2f × %.2f m." % [MIN_SIZE, MIN_SIZE], platform_id)
		return {"ok": false, "blocking": true, "platform": {}, "issues": issues}
	var requested_offset := _number(source.get("offset_m", NAN), NAN)
	var steps := 0
	if source.has("level_steps"):
		steps = clampi(int(_number(source.get("level_steps"), 0.0)), MIN_STEPS, MAX_STEPS)
	else:
		steps = MassingGeom.level_steps(_number(source.get("offset_m", DEFAULT_LIFT), DEFAULT_LIFT))
	var offset := MassingGeom.level_offset(steps)
	if is_finite(requested_offset) and absf(requested_offset - offset) > 0.001:
		_add_issue(issues, ISSUE_LEVEL_SNAPPED, SEVERITY_ADVISORY,
			"Split levels move in 0.2 m steps; %.2f m became %.1f m." % [requested_offset, offset],
			platform_id)
	var base_y := story_base_y + offset
	var top_y := base_y
	var story_index := int(context.get("story_index", 0))
	var wants_skirt := bool(source.get("skirt", true))
	var thickness := clampf(
		_number(source.get("skirt_thickness", SKIRT_THICKNESS), SKIRT_THICKNESS),
		MIN_SKIRT_THICKNESS, MAX_SKIRT_THICKNESS
	)
	var ground := ground_y if is_finite(ground_y) else 0.0
	var parts: Array[Dictionary] = []
	var area := rect.get_area()
	parts.append({
		"kind": "slab",
		"polygon": MassingGeom.rect_polygon(rect),
		"top_y": top_y,
		"bottom_y": top_y - SLAB_THICKNESS,
		"area_m2": area,
	})
	var skirt_area := 0.0
	var retaining_area := 0.0
	if wants_skirt and offset > MassingGeom.EPSILON:
		if story_index == 0:
			var skirt_bottom := minf(story_base_y, ground)
			var height := top_y - skirt_bottom
			if height > MassingGeom.EPSILON:
				for raw_side in MassingGeom.rect_sides(rect):
					var side: Dictionary = raw_side
					var length := (side["a"] as Vector2).distance_to(side["b"])
					var face := length * height
					skirt_area += face
					parts.append({
						"kind": "skirt",
						"side": int(side["side"]),
						"a": side["a"],
						"b": side["b"],
						"top_y": top_y,
						"bottom_y": skirt_bottom,
						"height": height,
						"area_m2": face,
						"thickness": thickness,
					})
		else:
			_add_issue(issues, ISSUE_SKIRT_NEEDS_GROUND, SEVERITY_ADVISORY,
				"A foundation skirt only applies to the ground story; this pad sits on Story %d."
					% (story_index + 1), platform_id)
	if top_y < ground - MassingGeom.EPSILON:
		_add_issue(issues, ISSUE_BELOW_GRADE, SEVERITY_ADVISORY,
			"This pad is %.2f m below grade; check drainage and the retaining wall." % (ground - top_y),
			platform_id)
	if offset < -MassingGeom.EPSILON:
		# A sunken pad needs a retaining wall from its top back up to its story
		# base. The story base is known at every story, so an upper sunken pad
		# gets the same wall as a ground one.
		var height := story_base_y - top_y
		if height > MassingGeom.EPSILON:
			for raw_side in MassingGeom.rect_sides(rect):
				var side: Dictionary = raw_side
				var length := (side["a"] as Vector2).distance_to(side["b"])
				var face := length * height
				retaining_area += face
				parts.append({
					"kind": "retaining",
					"side": int(side["side"]),
					"a": side["a"],
					"b": side["b"],
					"top_y": top_y,
					"bottom_y": story_base_y,
					"height": height,
					"area_m2": face,
					"thickness": thickness,
				})
	var facing_area := skirt_area + retaining_area
	var slab_cents := BuildingCosts.round_to_100(roundi(area * float(BuildingCosts.SLAB_PER_M2)))
	# A skirt or a retaining face is vertical wall, so it takes the wall rate.
	var face_cents := BuildingCosts.round_to_100(roundi(facing_area * float(BuildingCosts.WALL_PER_M2)))
	var cost_items: Array[Dictionary] = []
	if area > 0.0:
		cost_items.append({
			"id": &"platform_slab", "label": "Split-level platform",
			"quantity": area, "unit": "m2", "cents": slab_cents,
		})
	if facing_area > 0.0:
		cost_items.append({
			"id": &"platform_skirt",
			"label": "Retaining wall" if offset < 0.0 else "Foundation skirt",
			"quantity": facing_area, "unit": "m2", "cents": face_cents,
		})
	var blocking := false
	for issue in issues:
		if StringName(issue["severity"]) == SEVERITY_BLOCKING:
			blocking = true
			break
	var platform := {
		"platform_id": platform_id,
		"story_id": story_id,
		"rect": rect,
		"level_steps": steps,
		"offset_m": offset,
		"base_y": base_y,
		"top_y": top_y,
		"skirt": wants_skirt,
		"skirt_thickness": thickness,
		"parts": parts,
	}
	return {
		"ok": not blocking,
		"blocking": blocking,
		"platform": platform,
		"parts": parts,
		"issues": issues,
		"quantities": {
			"area_m2": area,
			"perimeter_m": rect.size.x * 2.0 + rect.size.y * 2.0,
			"skirt_area_m2": skirt_area,
			"retaining_area_m2": retaining_area,
			"level_steps": steps,
			"offset_m": offset,
		},
		"cost_items": cost_items,
		"cost_cents": slab_cents + face_cents,
	}


## Every platform of a plan, in story order. `story_bases` maps a story id to its
## base elevation. Overlapping pads on one story are blocking, reported on the
## later pad so the reason has one owner.
static func evaluate_all(
	rows: Array,
	story_bases: Dictionary,
	ground_y: float,
	story_index_by_id: Dictionary = {}
) -> Dictionary:
	var platforms: Array[Dictionary] = []
	var issues: Array[Dictionary] = []
	var cost_items: Array[Dictionary] = []
	var totals := {
		"area_m2": 0.0, "perimeter_m": 0.0, "skirt_area_m2": 0.0,
		"retaining_area_m2": 0.0, "platform_count": 0,
	}
	var cost_cents := 0
	for raw in rows:
		if not (raw is Dictionary):
			_add_issue(issues, ISSUE_BAD_ROW, SEVERITY_BLOCKING,
				"A split-level row is not a value record.", &"")
			continue
		var source: Dictionary = raw
		var story_id := StringName(str(source.get("story_id", "")))
		var base := _number(story_bases.get(String(story_id), 0.0), 0.0)
		var story_index := int(story_index_by_id.get(String(story_id), 0))
		var solved := evaluate(source, base, ground_y, {"story_index": story_index})
		for issue in solved["issues"] as Array:
			issues.append((issue as Dictionary).duplicate(true))
		if not bool(solved["ok"]):
			continue
		var platform: Dictionary = solved["platform"]
		platforms.append(platform)
		totals["area_m2"] = float(totals["area_m2"]) + float(solved["quantities"]["area_m2"])
		totals["perimeter_m"] = float(totals["perimeter_m"]) + float(solved["quantities"]["perimeter_m"])
		totals["skirt_area_m2"] = float(totals["skirt_area_m2"]) + float(solved["quantities"]["skirt_area_m2"])
		totals["retaining_area_m2"] = float(totals["retaining_area_m2"]) + float(solved["quantities"]["retaining_area_m2"])
		totals["platform_count"] = int(totals["platform_count"]) + 1
		for item in solved["cost_items"] as Array:
			cost_items.append((item as Dictionary).duplicate(true))
		cost_cents += int(solved["cost_cents"])
	var overlaps := _overlaps(platforms)
	for issue in overlaps:
		issues.append(issue)
	var blocking := _has_blocking(issues)
	return {
		"ok": not blocking,
		"blocking": blocking,
		"platforms": platforms,
		"issues": issues,
		"quantities": totals,
		"cost_items": cost_items,
		"cost_cents": cost_cents,
	}


## Pairwise overlap on one story. Deterministic: the later row is the target and
## each pair reports once.
static func _overlaps(platforms: Array[Dictionary]) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	for i in platforms.size():
		var a: Dictionary = platforms[i]
		var a_rect: Rect2 = a["rect"]
		var a_story := StringName(str(a["story_id"]))
		for j in range(i + 1, platforms.size()):
			var b: Dictionary = platforms[j]
			if StringName(str(b["story_id"])) != a_story:
				continue
			var b_rect: Rect2 = b["rect"]
			var shared := a_rect.intersection(b_rect)
			if shared.get_area() <= 0.01:
				continue
			_add_issue(issues, ISSUE_OVERLAP, SEVERITY_BLOCKING,
				"Two split-level pads overlap by %.2f m² on the same story." % shared.get_area(),
				StringName(str(b["platform_id"])))
	return issues


# --- helpers -----------------------------------------------------------------


static func _has_blocking(issues: Array[Dictionary]) -> bool:
	for issue in issues:
		if StringName(issue["severity"]) == SEVERITY_BLOCKING:
			return true
	return false


static func _rect(value: Variant) -> Rect2:
	if value is Rect2:
		var rect: Rect2 = value
		return rect.abs() if rect.is_finite() else Rect2()
	if value is Array:
		var rows: Array = value
		if rows.size() >= 4:
			var rect := Rect2(
				Vector2(_number(rows[0], NAN), _number(rows[1], NAN)),
				Vector2(_number(rows[2], 0.0), _number(rows[3], 0.0))
			)
			return rect.abs() if rect.is_finite() else Rect2()
	return Rect2()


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
