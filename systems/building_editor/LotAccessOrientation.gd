class_name LotAccessOrientation
extends RefCounted
## CP4.3 — where a building's front and garage door face on one lot.
##
## The lot owns the intent (`ZoneParcel.frontage_dir`, `access_dir`, `garage`); the
## design owns the geometry (the BC3.4 `features.site` garage row). This class is
## the one place that turns the two into a rotation, so the placement ghost, the lot
## policy and automatic growth cannot disagree.
##
## Pure: no service, no node, no mutation, no money. Plan space is Vector2(x, z)
## metres. `rotation_y` is Godot's yaw in radians — the value `Basis(Vector3.UP, r)`
## and `BuildingPlacer.compute(rotation)` take. `rotation_deg` is the same turn in
## the plan/growth convention (`DistrictBuildingGrowthPolicy` stores degrees whose
## world yaw is the negative), so a reader never re-derives the sign.
##
## Legacy tolerance: a parcel saved before the planner fields (zero `frontage_dir`,
## zero `access_dir`) falls back to its own outline — the longest edge is the
## frontage, and the rear alley is opposite it. A parcel with no garage intent
## (empty `garage`) yields no issue at all, so ordinary Lots-tool lots are untouched.

## Lot garage intents (DESIGN.md §6.4.8), the values `PlanParams.GARAGES` writes.
const GARAGE_FRONT := &"front"
const GARAGE_REAR_ALLEY := &"rear_alley"
const GARAGE_SIDE_TURN := &"side_turn"

const SEVERITY_ADVISORY := &"advisory"

## The building's front in blueprint plan space when the design has no door to say
## otherwise: +Z, the face the studio draws a front-load garage door on. A design with
## a front door uses that door's own side (`front_local`); the stock houses have it on -Z.
const FRONT_LOCAL := Vector2(0.0, 1.0)
## A front-load garage door opens on the same face as the front.
const DOOR_FRONT_LOCAL := Vector2(0.0, 1.0)
## BC3.4's side-load garage turns its frame −90°, so the door opens on +X.
const DOOR_SIDE_LOCAL := Vector2(1.0, 0.0)

## Beyond this departure the garage is not "facing" the required street. The grid
## makes a real error 90°; 30° keeps an authored diagonal alley legal.
const ALIGN_TOLERANCE_DEG := 30.0
const EPSILON := 0.0001

## No garage in the design while the lot asks for an alley or side turn. Advisory:
## the building may still be placed.
const CODE_NO_GARAGE := &"no_garage_for_alley"
## The garage door does not face the lot's access (the policy rule name).
const CODE_GARAGE_ACCESS := &"garage_access"

const REASONS := {
	CODE_NO_GARAGE: "This design has no garage for the lot's access.",
	CODE_GARAGE_ACCESS: "The garage does not face the lot's access.",
}

const REASON_REAR := "The garage does not face the alley."
const REASON_SIDE := "The garage does not face the side street."
const REASON_FRONT := "The garage does not face the street."


## Blank result: every key present, nothing aligned. A caller reading a missing key
## gets the old rotation.
static func blank() -> Dictionary:
	var issues: Array[Dictionary] = []
	return {
		"ok": false,
		"rotation_y": 0.0,
		"rotation_deg": 0.0,
		"garage_side": &"",
		"has_garage": false,
		"front_dir": PackedVector2Array(),
		"door_dir": DOOR_FRONT_LOCAL,
		"want_dir": Vector2.ZERO,
		"matches": true,
		"issues": issues,
	}


## The rotation that puts this design on this lot.
##
## `footprint` is the design: a `BuildingBlueprint` (its `authoring.features.site`
## garage row is read) or a blueprint-local `PackedVector2Array` outline. The
## outline form has no garage data, so it aligns the body's front only.
static func orient(parcel: ZoneParcel, footprint: Variant = null) -> Dictionary:
	var out := blank()
	if parcel == null:
		return out
	var garage := garage_info(footprint)
	var issues: Array[Dictionary] = out["issues"]
	var side := StringName(parcel.garage)
	var stored_frontage := _unit(parcel.frontage_dir)
	var stored_access := _unit(parcel.access_dir)
	# An ordinary lot with no intent and no direction (a drawn parcel, or an old save)
	# and nothing to orient: keep the caller's angle. A community lot always carries a
	# frontage, so its front still faces the street.
	if (
		side == &""
		and not bool(garage["has_garage"])
		and stored_frontage == Vector2.ZERO
		and stored_access == Vector2.ZERO
	):
		return out
	var frontage := stored_frontage
	var access := stored_access
	if frontage == Vector2.ZERO:
		frontage = longest_edge_outward(parcel.get_polygon())
	var front := front_local(footprint)
	if access == Vector2.ZERO and side == GARAGE_REAR_ALLEY:
		# A legacy lot still knows which way the alley is: opposite its frontage.
		access = -frontage

	var local := front
	var want := Vector2.ZERO
	match side:
		GARAGE_REAR_ALLEY:
			want = access if access != Vector2.ZERO else -frontage
			if garage["has_garage"]:
				local = garage["dir"]
			else:
				want = frontage
				issues.append(make_issue(
					CODE_NO_GARAGE,
					"This design has no garage, so the rear alley stays unused.",
					parcel.id,
					&"parcel"
				))
		GARAGE_SIDE_TURN:
			want = access if access != Vector2.ZERO else _perpendicular(frontage)
			if garage["has_garage"]:
				local = garage["dir"]
			else:
				want = frontage
				issues.append(make_issue(
					CODE_NO_GARAGE,
					"This design has no garage for the side street.",
					parcel.id,
					&"parcel"
				))
		_:
			if side == &"" and garage["has_garage"]:
				# A design with a garage on a lot that names no intent: face the street.
				side = GARAGE_FRONT
			if garage["has_garage"]:
				local = FRONT_LOCAL
			want = frontage if frontage != Vector2.ZERO else access

	out["garage_side"] = side
	out["has_garage"] = bool(garage["has_garage"])
	out["door_dir"] = garage["dir"]
	out["want_dir"] = want
	out["issues"] = issues
	if want == Vector2.ZERO or local == Vector2.ZERO:
		return out
	var rotation_y := wrapf(atan2(local.y, local.x) - atan2(want.y, want.x), -PI, PI)
	out["ok"] = true
	out["rotation_y"] = rotation_y
	out["rotation_deg"] = wrapf(-rad_to_deg(rotation_y), -180.0, 180.0)
	out["front_dir"] = front.rotated(-rotation_y)
	var facing: Vector2 = out["front_dir"]
	if bool(garage["has_garage"]):
		var door: Vector2 = out["door_dir"]
		facing = door.rotated(-rotation_y)
	out["matches"] = direction_ok(facing, want)
	return out


## Judge a rotation the player chose. Same issues as `orient()` plus the
## `garage_access` advisory when the door no longer faces the required street.
## `matches` is false only for that advisory; `no_garage_for_alley` is not a mismatch.
static func evaluate(parcel: ZoneParcel, footprint: Variant, rotation_y: float) -> Dictionary:
	var out := orient(parcel, footprint)
	var issues: Array[Dictionary] = out["issues"]
	out["rotation_y"] = rotation_y
	out["rotation_deg"] = wrapf(-rad_to_deg(rotation_y), -180.0, 180.0)
	out["front_dir"] = front_local(footprint).rotated(-rotation_y)
	out["matches"] = true
	if not out["ok"]:
		return out
	var target: Vector2 = out["want_dir"]
	var actual := Vector2.ZERO
	if bool(out["has_garage"]):
		actual = (out["door_dir"] as Vector2).rotated(-rotation_y)
	if direction_ok(actual, target):
		return out
	out["matches"] = false
	issues.append(make_issue(
		CODE_GARAGE_ACCESS,
		mismatch_reason(StringName(parcel.garage)),
		parcel.id,
		&"parcel"
	))
	out["issues"] = issues
	return out


## The policy's view of the same rule: the proposal's own hardscape says where the
## garage opens (the apron sits outside the door). Returns {} when there is nothing
## to judge, so a design without a garage, an old parcel or a caller with no site
## work can never be refused by this rule.
##
## `garage_dir` is an optional explicit world-space door direction for a caller
## that already knows it; otherwise it is the site's offset from the shell.
static func check_placement(
	parcel: ZoneParcel,
	shells: Array[PackedVector2Array],
	site: PackedVector2Array,
	garage_dir: Variant = null
) -> Dictionary:
	if parcel == null or StringName(parcel.garage) == &"":
		return {}
	var want := required_direction(parcel)
	if want == Vector2.ZERO:
		return {}
	var actual := Vector2.ZERO
	if garage_dir is Vector2:
		actual = _unit(garage_dir)
	else:
		var shell_centre := _combined_centroid(shells)
		if site.size() >= 3 and shell_centre != Vector2.ZERO:
			actual = _unit(_centroid(site) - shell_centre)
	if actual == Vector2.ZERO or direction_ok(actual, want):
		return {}
	return make_issue(
		CODE_GARAGE_ACCESS,
		mismatch_reason(StringName(parcel.garage)),
		parcel.id,
		&"parcel"
	)


## The direction the garage must open toward, derived from the lot the same way for
## orient() and the policy. Zero when the lot names no garage or no direction.
static func required_direction(parcel: ZoneParcel) -> Vector2:
	if parcel == null:
		return Vector2.ZERO
	var side := StringName(parcel.garage)
	if side == &"":
		return Vector2.ZERO
	var frontage := _unit(parcel.frontage_dir)
	var access := _unit(parcel.access_dir)
	if frontage == Vector2.ZERO:
		frontage = longest_edge_outward(parcel.get_polygon())
	match side:
		GARAGE_REAR_ALLEY:
			return access if access != Vector2.ZERO else -frontage
		GARAGE_SIDE_TURN:
			return access if access != Vector2.ZERO else _perpendicular(frontage)
		GARAGE_FRONT:
			return frontage if frontage != Vector2.ZERO else access
	return Vector2.ZERO


## The side the design's front door is on, in blueprint plan space: the outward normal
## of the first ground-floor wall with a door. `FRONT_LOCAL` for a design with no door.
static func front_local(footprint: Variant) -> Vector2:
	if not (footprint is BuildingBlueprint):
		return FRONT_LOCAL
	var blueprint: BuildingBlueprint = footprint
	if blueprint.floors.is_empty() or blueprint.floors[0] == null:
		return FRONT_LOCAL
	var centre := blueprint.footprint_centroid()
	for wall in blueprint.floors[0].walls:
		if wall == null:
			continue
		for opening in wall.openings:
			if str(opening.get("kind", "")) != "door":
				continue
			var along := wall.end_pt - wall.start_pt
			var outward := _unit(Vector2(along.y, -along.x))
			if outward == Vector2.ZERO:
				continue
			if outward.dot((wall.start_pt + wall.end_pt) * 0.5 - centre) < 0.0:
				outward = -outward
			return outward
	return FRONT_LOCAL


## The design's garage, read from the blueprint's BC3.4 site feature bucket.
## `{has_garage, dir (blueprint plan space), side_load, item_id}`.
static func garage_info(footprint: Variant) -> Dictionary:
	var out := {
		"has_garage": false,
		"dir": DOOR_FRONT_LOCAL,
		"side_load": false,
		"item_id": &"",
	}
	if not (footprint is BuildingBlueprint):
		return out
	var blueprint: BuildingBlueprint = footprint
	if not blueprint.has_authoring():
		return out
	var features: Variant = (blueprint.authoring as Dictionary).get("features", {})
	if not (features is Dictionary):
		return out
	var plan := _site_plan((features as Dictionary).get("site", null))
	if plan.is_empty():
		return out
	var plan_rotation := float(plan.get("rotation", 0.0))
	var items: Variant = plan.get("items", [])
	if not (items is Array):
		return out
	for raw in items as Array:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(str(row.get("kind", ""))) != &"garage":
			continue
		var controls: Dictionary = {}
		var controls_value: Variant = row.get("controls", {})
		if controls_value is Dictionary:
			controls = controls_value
		var side_load := bool(controls.get("side_load", false))
		var base := DOOR_SIDE_LOCAL if side_load else DOOR_FRONT_LOCAL
		# The plan's own rotation turns every item inside it; the item rotation is
		# on top, exactly as SitePlan.preview composes them.
		var rotation := plan_rotation + float(row.get("rotation", 0.0))
		out["has_garage"] = true
		out["side_load"] = side_load
		out["dir"] = _unit(base.rotated(rotation))
		out["item_id"] = StringName(str(row.get("item_id", "")))
		return out
	return out


## The normalized BC3.4 site plan behind `authoring.features.site`. The bucket is
## `[SitePlan.to_dict(plan)]`; a bare item array is the older/looser form and is
## accepted too, with the same rule SitePlan itself uses for it.
static func _site_plan(value: Variant) -> Dictionary:
	if value is Dictionary:
		return SitePlan.from_feature(value)
	if value is Array:
		var rows: Array = value
		if rows.is_empty():
			return {}
		if rows[0] is Dictionary and (rows[0] as Dictionary).has("items"):
			return SitePlan.from_feature(rows[0])
		return SitePlan.normalize({"items": rows})
	return {}


## True when two directions point the same way within the alignment tolerance.
static func direction_ok(actual: Vector2, expected: Vector2) -> bool:
	var a := _unit(actual)
	var e := _unit(expected)
	if a == Vector2.ZERO or e == Vector2.ZERO:
		return true
	return a.dot(e) >= cos(deg_to_rad(ALIGN_TOLERANCE_DEG))


## The outward normal of the longest bounding edge: the frontage of a parcel that
## carries no planner direction. Plan polygons are CCW, so the outward side is the
## right of travel.
static func longest_edge_outward(polygon: PackedVector2Array) -> Vector2:
	if polygon.size() < 3:
		return Vector2.ZERO
	var best := Vector2.ZERO
	var best_length := 0.0
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		var edge := b - a
		if edge.length() <= best_length:
			continue
		best_length = edge.length()
		best = Vector2(edge.y, -edge.x)
	return _unit(best)


static func mismatch_reason(side: StringName) -> String:
	match side:
		GARAGE_REAR_ALLEY:
			return REASON_REAR
		GARAGE_SIDE_TURN:
			return REASON_SIDE
		_:
			return REASON_FRONT


static func make_issue(
	code: StringName,
	reason: String = "",
	target: StringName = &"",
	target_kind: StringName = &""
) -> Dictionary:
	var text := reason
	if text.is_empty():
		text = str(REASONS.get(code, "The garage does not face the lot's access."))
	return {
		"code": code,
		"severity": SEVERITY_ADVISORY,
		"reason": text,
		"target": target,
		"target_kind": target_kind,
	}


static func _perpendicular(value: Vector2) -> Vector2:
	var unit := _unit(value)
	if unit == Vector2.ZERO:
		return Vector2.ZERO
	return Vector2(unit.y, -unit.x)


static func _unit(value: Vector2) -> Vector2:
	if not (is_finite(value.x) and is_finite(value.y)):
		return Vector2.ZERO
	if value.length() < EPSILON:
		return Vector2.ZERO
	return value.normalized()


static func _centroid(polygon: PackedVector2Array) -> Vector2:
	if polygon.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


## One centre for every shell: the area-weighted centroid of the whole body, so a
## two-wing design does not move its door side because of shell order.
static func _combined_centroid(shells: Array[PackedVector2Array]) -> Vector2:
	var sum := Vector2.ZERO
	var weight := 0.0
	for polygon in shells:
		if polygon.size() < 3:
			continue
		var area := absf(Geom2D.signed_area(polygon))
		if area <= EPSILON:
			continue
		sum += _centroid(polygon) * area
		weight += area
	if weight <= EPSILON:
		return Vector2.ZERO
	return sum / weight
