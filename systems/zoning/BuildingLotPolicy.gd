class_name BuildingLotPolicy
extends RefCounted
## Pure lot evaluation for the Building Creator: one proposed exterior shell and its
## site work, judged against one target parcel, a caller-provided road snapshot and a
## caller-provided neighbour snapshot.
##
## The policy is a pure function. It derives no price, mutates no parcel, calls no
## service and keeps no state (the district bounds and the zone/use table are
## constants). The caller passes world-space polygons that are
## already rotated; this class never re-rotates or re-snaps geometry. Manual editing
## may acknowledge an advisory issue (DESIGN.md "overridable advisories"); physically
## blocking issues can never be acknowledged. Strict growth uses the same checks and
## ignores every acknowledgement, so automatic growth never reuses a manual override.
##
## Issue records: {code: StringName, severity: StringName (&"advisory" | &"blocking"),
## reason: String, target: StringName, target_kind: StringName}. The severity token is
## the one BC1.1's kernel emits and BC1.4's HUD reads, so an issue list passes through
## without a normaliser. The codes below are stable: BC2.1/BC5.1 may add call sites,
## but a rename is a contract change.
##
## Refresh rules. The result is a snapshot; re-run evaluate() after any of these:
##   shell polygons ........ invalid_geometry, outside_district, overlaps_road,
##                           overlaps_neighbor_building, overlaps_neighbor_parcel,
##                           outside_parcel, setback_overhang
##   site polygon .......... invalid_geometry, outside_district, site_outside_parcel,
##                           no_site_access, driveway_unreachable, overlaps_road,
##                           overlaps_neighbor_building, overlaps_neighbor_parcel
##   parcel polygon/zone .... outside_parcel, setback_overhang, site_outside_parcel,
##                           zone_mismatch, stale_target
##   parcel garage/access ... garage_access (the door does not face the access)
##   use_tag/height_m ....... zone_mismatch, height_limit
##   rules .................. setback_overhang, height_limit, no_site_access,
##                           site_outside_parcel, overlaps_road (fallback width),
##                           overlaps_neighbor_building (clearance)
##   roads snapshot ......... overlaps_road, no_site_access, driveway_unreachable,
##                           site_outside_parcel
##   neighbour snapshot ..... overlaps_neighbor_building, overlaps_neighbor_parcel
##                           (shells, site work AND driveway)
##   driveway polygon ....... invalid_geometry, overlaps_road, driveway_unreachable,
##                           overlaps_neighbor_building, overlaps_neighbor_parcel
##   revisions .............. stale_target
## An acknowledgement applies to one proposal. Clear it whenever the issue set, the
## geometry or the rule inputs change (DESIGN.md), then evaluate again.

## Advisory = a rule mismatch a player may acknowledge. Blocking = physically
## impossible or conflicting with another owner; no override exists. Both are the
## StringName tokens BC1.1 and the BC1.4 HUD already use.
const SEVERITY_ADVISORY := &"advisory"
const SEVERITY_BLOCKING := &"blocking"

const CODE_INVALID_GEOMETRY := &"invalid_geometry"
const CODE_STALE_TARGET := &"stale_target"
const CODE_OUTSIDE_DISTRICT := &"outside_district"
const CODE_OVERLAPS_ROAD := &"overlaps_road"
const CODE_OVERLAPS_NEIGHBOR_BUILDING := &"overlaps_neighbor_building"
const CODE_OVERLAPS_NEIGHBOR_PARCEL := &"overlaps_neighbor_parcel"
const CODE_OUTSIDE_PARCEL := &"outside_parcel"
const CODE_SETBACK_OVERHANG := &"setback_overhang"
const CODE_SITE_OUTSIDE_PARCEL := &"site_outside_parcel"
const CODE_ZONE_MISMATCH := &"zone_mismatch"
const CODE_HEIGHT_LIMIT := &"height_limit"
const CODE_NO_SITE_ACCESS := &"no_site_access"
const CODE_DRIVEWAY_UNREACHABLE := &"driveway_unreachable"
## A boundary edit that leaves less land than a lot must have.
const CODE_LOT_TOO_SMALL := &"lot_too_small"
## CP4.3: a lot that backs onto an alley grows a house whose garage faces it. The
## rule is advisory for a manual placement (acknowledgeable) and a strict filter for
## growth, where strict_eligible treats every issue as a refusal.
const CODE_GARAGE_ACCESS := &"garage_access"

## Player-readable fallbacks. Manual placement may pass its existing refusal text to
## make_issue() instead, so BC2.1 keeps the words players already know.
const REASONS := {
	CODE_INVALID_GEOMETRY: "The footprint is not a valid outline.",
	CODE_STALE_TARGET: "The target lot is no longer available.",
	CODE_OUTSIDE_DISTRICT: "Outside the district.",
	CODE_OVERLAPS_ROAD: "Too close to a road.",
	CODE_OVERLAPS_NEIGHBOR_BUILDING: "Overlaps an existing building.",
	CODE_OVERLAPS_NEIGHBOR_PARCEL: "Overlaps a neighboring lot.",
	CODE_OUTSIDE_PARCEL: "The building is outside the target lot.",
	CODE_SETBACK_OVERHANG: "The building crosses the setback line.",
	CODE_SITE_OUTSIDE_PARCEL: "Site work leaves the lot.",
	CODE_ZONE_MISMATCH: "The building use does not match the lot zone.",
	CODE_HEIGHT_LIMIT: "The building is above the height limit.",
	CODE_NO_SITE_ACCESS: "No road access to the site.",
	CODE_DRIVEWAY_UNREACHABLE: "The driveway cannot reach both the site and a road.",
	CODE_LOT_TOO_SMALL: "The lot would be too small.",
	CODE_GARAGE_ACCESS: "The garage does not face the lot's access.",
}

const KEY_RULES := "rules"
const KEY_USE_TAG := "use_tag"
const KEY_HEIGHT_M := "height_m"
const KEY_ROADS := "roads"
const KEY_NEIGHBORS := "neighbors"
const KEY_DRIVEWAY := "driveway"
const KEY_BUILDINGS := "buildings"
const KEY_ACKNOWLEDGED := "acknowledged"
const KEY_IGNORE_IDS := "ignore_ids"
const KEY_EXPECTED_REVISION := "expected_parcel_revision"
const KEY_PARCEL_REVISION := "parcel_revision"
## An explicit world-space garage door direction. Optional: when it is absent the
## rule reads the proposal's own hardscape instead (the apron sits outside the door).
const KEY_GARAGE_DIR := "garage_dir"

## Rule keys, merged over default_rules().
const RULE_SETBACK_M := "setback_m"
const RULE_MAX_HEIGHT_M := "max_height_m"
const RULE_ACCESS_DISTANCE_M := "access_distance_m"
const RULE_APRON_REACH_M := "apron_reach_m"
const RULE_ROAD_HALF_WIDTH_M := "road_half_width_m"
## Extra building-to-building distance. Zero keeps the old positive-area rule; a
## caller that still applies BuildingPlacer's grading halo passes its radius here.
## The halo comes from terrain pixel spacing, so the policy cannot derive it.
const RULE_NEIGHBOR_CLEARANCE_M := "neighbor_clearance_m"

const DEFAULT_ACCESS_DISTANCE_M := 30.0
## How far the site may leave the target parcel and still count as a driveway apron
## reaching a curb. A site escape farther than this from a road is a fit warning.
## The test is distance-only, so a caller that models the apron direction can pass a
## site polygon without it.
const DEFAULT_APRON_REACH_M := 4.0
## Used only when a road edge publishes no half_width. BuildingPlacer's 3 m
## clearance is half of a 6 m cross-section; matching it keeps old refusals stable.
const DEFAULT_ROAD_HALF_WIDTH_M := 3.0
const BOUNDARY_TOLERANCE_M := 0.02
const DISTRICT_TOLERANCE_M := 0.02
const CONTAINMENT_AREA_TOLERANCE := 0.1
const OVERLAP_AREA_EPSILON := 0.01
const ACCESS_TOUCH_TOLERANCE_M := 0.25
const PERIMETER_SAMPLE_M := 1.0
const EPSILON := 0.000001


static func default_rules() -> Dictionary:
	return {
		RULE_SETBACK_M: 0.0,
		RULE_MAX_HEIGHT_M: 0.0, ## 0 = no height limit
		RULE_ACCESS_DISTANCE_M: DEFAULT_ACCESS_DISTANCE_M,
		RULE_APRON_REACH_M: DEFAULT_APRON_REACH_M,
		RULE_ROAD_HALF_WIDTH_M: DEFAULT_ROAD_HALF_WIDTH_M,
		RULE_NEIGHBOR_CLEARANCE_M: 0.0,
	}


## Evaluate one proposal. `shell_polygons` are world-space exterior shells on the
## ground, already rotated and translated; `site_polygon` is the ground site work
## (empty means none). `parcel` is the target; its polygon is read, never written.
##
## Request keys (all optional): rules, use_tag, height_m, roads, neighbors,
## driveway, acknowledged, ignore_ids, expected_parcel_revision, parcel_revision.
## `neighbors` holds {id, kind: "building"|"parcel", polygon}. `roads` holds the
## CR-010 edge keys {segment_id, a, b, side, half_width}; a missing `roads` key means
## "no snapshot supplied" and skips access checks, while an empty array means "no
## roads exist". When both revision keys are present, a mismatch is a stale target.
static func evaluate(
	shell_polygons: Array[PackedVector2Array],
	site_polygon: PackedVector2Array,
	parcel: ZoneParcel,
	request: Dictionary = {}
) -> Dictionary:
	var issues: Array[Dictionary] = []
	var target := parcel.id if parcel != null else &""
	var rules := _rules_from(request)
	var has_road_snapshot := request.has(KEY_ROADS)
	var roads := _dictionary_array(request.get(KEY_ROADS, []))
	var ignore_ids := _string_name_set(request.get(KEY_IGNORE_IDS, []))

	var shells := _valid_shells(shell_polygons, issues, target)
	var site := PackedVector2Array()
	if site_polygon.size() >= 3:
		if Geom2D.is_simple(site_polygon) and ZoneGeom.area(site_polygon) > OVERLAP_AREA_EPSILON:
			site = Geom2D.to_ccw(site_polygon)
		else:
			_add_issue(issues, CODE_INVALID_GEOMETRY, SEVERITY_BLOCKING, "The site outline is not a valid closed shape.", target, &"site")
	elif not site_polygon.is_empty():
		_add_issue(issues, CODE_INVALID_GEOMETRY, SEVERITY_BLOCKING, "The site outline is not a valid closed shape.", target, &"site")

	# The physical proposal is every shell plus the site work plus the driveway. A
	# strip may reach its own curb, but no part of the proposal may cover asphalt or
	# a neighbour. The driveway joins this list so a strip that crosses the road body
	# cannot hide behind the reach test.
	var driveway_value: Variant = request.get(KEY_DRIVEWAY, PackedVector2Array())
	var driveway := _valid_driveway(driveway_value)
	var physical: Array[PackedVector2Array] = []
	physical.append_array(shells)
	if not site.is_empty():
		physical.append(site)
	if not driveway.is_empty():
		physical.append(driveway)

	# Target identity. A missing lot means the proposal can no longer commit anywhere.
	if parcel == null:
		_add_issue(issues, CODE_STALE_TARGET, SEVERITY_BLOCKING, "", &"", &"parcel")
	elif request.has(KEY_EXPECTED_REVISION) and request.has(KEY_PARCEL_REVISION):
		if int(request.get(KEY_EXPECTED_REVISION)) != int(request.get(KEY_PARCEL_REVISION)):
			_add_issue(issues, CODE_STALE_TARGET, SEVERITY_BLOCKING, "The lot changed since this proposal was made.", target, &"parcel")

	# District bounds: inclusive, with a small numeric tolerance at the edge.
	var district := GridManager.get_bounds()
	var out_of_bounds := false
	for polygon in _all_polygons(shells, site):
		for point in polygon:
			if not _in_rect(point, district, DISTRICT_TOLERANCE_M):
				out_of_bounds = true
				break
		if out_of_bounds:
			break
	if out_of_bounds:
		_add_issue(issues, CODE_OUTSIDE_DISTRICT, SEVERITY_BLOCKING, "", target, &"district")

	# No part of the physical proposal may sit on asphalt. The band is the road side
	# of the published curb edge; an unpublished width falls back to BuildingPlacer's
	# 3 m half-width. A curb-line touch has zero area and stays legal.
	if not roads.is_empty():
		for edge in roads:
			var segment_id := StringName(str(edge.get("segment_id", "")))
			var band := _road_band(edge, float(rules.get(RULE_ROAD_HALF_WIDTH_M, DEFAULT_ROAD_HALF_WIDTH_M)))
			if band.is_empty():
				continue
			if _any_overlaps(physical, band):
				_add_issue(issues, CODE_OVERLAPS_ROAD, SEVERITY_BLOCKING, "", segment_id, &"road")

	# Neighbour snapshots. A site strip that reaches its own curb is legal, but the
	# same strip crossing a neighbour's lot or building is not. An unknown kind is
	# skipped, never guessed as a building (a newer snapshot must not silently take
	# the wrong code).
	var clearance_m := maxf(float(rules.get(RULE_NEIGHBOR_CLEARANCE_M, 0.0)), 0.0)
	var neighbors := _dictionary_array(request.get(KEY_NEIGHBORS, []))
	for neighbor in neighbors:
		var neighbor_id := StringName(str(neighbor.get("id", "")))
		if neighbor_id == &"" or neighbor_id == target or ignore_ids.has(neighbor_id):
			continue
		var polygon_value: Variant = neighbor.get("polygon", PackedVector2Array())
		if not (polygon_value is PackedVector2Array):
			continue
		var polygon: PackedVector2Array = polygon_value
		if polygon.size() < 3 or not Geom2D.is_simple(polygon):
			continue
		var kind := StringName(str(neighbor.get("kind", "building")))
		if kind == &"parcel":
			if _any_overlaps(physical, polygon):
				_add_issue(issues, CODE_OVERLAPS_NEIGHBOR_PARCEL, SEVERITY_BLOCKING, "", neighbor_id, &"parcel")
		elif kind == &"building":
			for blocker in _expanded(polygon, clearance_m):
				if _any_overlaps(physical, blocker):
					_add_issue(issues, CODE_OVERLAPS_NEIGHBOR_BUILDING, SEVERITY_BLOCKING, "", neighbor_id, &"building")
					break

	var parcel_polygon := parcel.get_polygon() if parcel != null else PackedVector2Array()
	if parcel != null and parcel_polygon.size() < 3:
		_add_issue(issues, CODE_STALE_TARGET, SEVERITY_BLOCKING, "The target lot has no outline.", target, &"parcel")
		parcel_polygon = PackedVector2Array()

	# Lot fit. Outside the lot is an advisory; crossing a neighbour's lot is already
	# blocking above. Each shell reports at most one of the two fit issues, but every
	# shell is checked: one wing outside the lot must not hide another wing crossing
	# the setback.
	if parcel_polygon.size() >= 3:
		var setback_m := maxf(float(rules.get(RULE_SETBACK_M, 0.0)), 0.0)
		for shell in shells:
			if not _contained(shell, parcel_polygon):
				_add_issue(issues, CODE_OUTSIDE_PARCEL, SEVERITY_ADVISORY, "", target, &"parcel")
				continue
			if setback_m > EPSILON and not _inside_setback(shell, parcel_polygon, setback_m):
				_add_issue(
					issues,
					CODE_SETBACK_OVERHANG,
					SEVERITY_ADVISORY,
					"The building crosses the %.1f m setback." % setback_m,
					target,
					&"parcel"
				)

		if not site.is_empty() and not _contained(site, parcel_polygon):
			var apron_reach := maxf(float(rules.get(RULE_APRON_REACH_M, DEFAULT_APRON_REACH_M)), 0.0)
			var escapes_without_apron := false
			for point in _perimeter_samples(site):
				if _inside_point(point, parcel_polygon):
					continue
				if not has_road_snapshot or roads.is_empty():
					escapes_without_apron = true
					break
				if _distance_to_edges(point, roads) > apron_reach:
					escapes_without_apron = true
					break
			if escapes_without_apron:
				_add_issue(issues, CODE_SITE_OUTSIDE_PARCEL, SEVERITY_ADVISORY, "", target, &"site")

	# Zone and height are rule mismatches for manual editing, never physical blockers.
	var use_tag := StringName(str(request.get(KEY_USE_TAG, "")))
	if parcel != null and use_tag != &"" and not zone_allows_use(int(parcel.zone), use_tag):
		_add_issue(
			issues,
			CODE_ZONE_MISMATCH,
			SEVERITY_ADVISORY,
			"This parcel does not allow a %s building." % String(use_tag),
			target,
			&"parcel"
		)
	var max_height := maxf(float(rules.get(RULE_MAX_HEIGHT_M, 0.0)), 0.0)
	var height := float(request.get(KEY_HEIGHT_M, 0.0))
	if max_height > EPSILON and is_finite(height) and height > max_height + EPSILON:
		_add_issue(
			issues,
			CODE_HEIGHT_LIMIT,
			SEVERITY_ADVISORY,
			"%.1f m is above the %.1f m height limit." % [height, max_height],
			target,
			&"parcel"
		)

	# Garage access (CP4.3, DESIGN.md §6.4.8). The lot says which street its garage
	# must face; the proposal's hardscape says where the door actually opens. Nothing
	# is judged without both, so a legacy parcel or a garage-less design is untouched.
	var garage_issue := LotAccessOrientation.check_placement(
		parcel, shells, site, request.get(KEY_GARAGE_DIR, null)
	)
	if not garage_issue.is_empty():
		issues.append(garage_issue)

	# Ordinary access is advisory guidance. A caller that supplies no road snapshot
	# owns access elsewhere, so its absence is not a warning.
	if has_road_snapshot:
		var access_distance := maxf(float(rules.get(RULE_ACCESS_DISTANCE_M, DEFAULT_ACCESS_DISTANCE_M)), 0.0)
		var nearest := INF
		if not site.is_empty():
			nearest = _nearest_road_distance(site, roads)
		else:
			# Two disconnected shells on one lot: the closest one owns the frontage.
			# Taking shells[0] would warn an eligible design for its array order.
			for shell in shells:
				nearest = minf(nearest, _nearest_road_distance(shell, roads))
		if nearest > access_distance:
			_add_issue(
				issues,
				CODE_NO_SITE_ACCESS,
				SEVERITY_ADVISORY,
				"No road frontage within %.0f m of the site." % access_distance,
				target,
				&"parcel"
			)

	# A driveway is only judged when there is a road snapshot to judge it against.
	if driveway_value is PackedVector2Array and has_road_snapshot:
		var supplied_driveway: PackedVector2Array = driveway_value
		if supplied_driveway.size() >= 3:
			if driveway.is_empty():
				_add_issue(issues, CODE_INVALID_GEOMETRY, SEVERITY_BLOCKING, "The driveway outline is not a valid closed shape.", target, &"site")
			else:
				var connects_to_site := false
				if not site.is_empty():
					connects_to_site = _polygons_touch(driveway, site, ACCESS_TOUCH_TOLERANCE_M)
				if not connects_to_site:
					for shell in shells:
						if _polygons_touch(driveway, shell, ACCESS_TOUCH_TOLERANCE_M):
							connects_to_site = true
							break
				if not connects_to_site:
					_add_issue(
						issues,
						CODE_DRIVEWAY_UNREACHABLE,
						SEVERITY_BLOCKING,
						"The driveway does not connect to the site.",
						target,
						&"site"
					)
				elif _nearest_road_distance(driveway, roads) > ACCESS_TOUCH_TOLERANCE_M:
					_add_issue(
						issues,
						CODE_DRIVEWAY_UNREACHABLE,
						SEVERITY_BLOCKING,
						"The driveway does not reach a road.",
						target,
						&"road"
					)
		elif not supplied_driveway.is_empty():
			_add_issue(issues, CODE_INVALID_GEOMETRY, SEVERITY_BLOCKING, "The driveway outline is not a valid closed shape.", target, &"site")

	var acknowledged := _string_name_set(request.get(KEY_ACKNOWLEDGED, []))
	var blocking: Array[Dictionary] = []
	var advisory: Array[Dictionary] = []
	var unacknowledged: Array[Dictionary] = []
	var codes: Array[StringName] = []
	for issue in issues:
		var code: StringName = issue.get("code", &"")
		codes.append(code)
		if StringName(issue.get("severity", SEVERITY_ADVISORY)) == SEVERITY_BLOCKING:
			blocking.append(issue)
		else:
			advisory.append(issue)
			if not acknowledged.has(code):
				unacknowledged.append(issue)
	return {
		"ok": blocking.is_empty(),
		"can_apply": blocking.is_empty() and unacknowledged.is_empty(),
		"strict_eligible": issues.is_empty(),
		"issues": issues,
		"blocking": blocking,
		"advisory": advisory,
		"unacknowledged": unacknowledged,
		"codes": codes,
		"target": target,
	}


## Strict growth: the same checks with every issue treated as a filter. Manual
## acknowledgements are erased on purpose, because growth never reuses an override.
static func evaluate_for_growth(
	shell_polygons: Array[PackedVector2Array],
	site_polygon: PackedVector2Array,
	parcel: ZoneParcel,
	request: Dictionary = {}
) -> Dictionary:
	var clean := request.duplicate(true)
	clean.erase(KEY_ACKNOWLEDGED)
	var result := evaluate(shell_polygons, site_polygon, parcel, clean)
	result["eligible"] = bool(result.get("strict_eligible", false))
	return result


## Every building of one lot together: a primary and the accessories that depend on
## it (BM3.4, CR-094). The rules between them live in PropertyLotRules; a property
## of one building gets exactly evaluate()'s answers.
static func evaluate_property(
	structures: Array[Dictionary],
	site_polygon: PackedVector2Array,
	parcel: ZoneParcel,
	request: Dictionary = {}
) -> Dictionary:
	return PropertyLotRules.evaluate(structures, site_polygon, parcel, request)


## True for a placed building that depends on another one. An instance without the
## property is a building of its own, as every building was before CR-094.
static func is_accessory(instance: Object) -> bool:
	var primary: Variant = instance.get("primary_id") if instance != null else null
	return primary != null and not str(primary).is_empty()


static func check_ownership(structures: Array[Dictionary]) -> Array[Dictionary]:
	return PropertyLotRules.check_ownership(structures)


static func removal_group(structures: Array[Dictionary], id: StringName) -> Array[StringName]:
	return PropertyLotRules.removal_group(structures, id)


## Same zone table as ParcelManager.zone_allows_use(), read from its one definition.
## Unset use, unzoned ground and an unknown future zone stay permissive, so an old
## save or a newer file never makes a district unbuildable.
static func zone_allows_use(zone_value: int, use_tag: StringName) -> bool:
	if use_tag == &"":
		return true
	var allowed: Variant = ParcelManager.ZONE_USES.get(zone_value)
	if allowed == null:
		return true
	return (allowed as Array).has(use_tag)


## Build one issue record. BC2.1 passes the exact refusal text a player already sees,
## so routing an old BuildingPlacer refusal through this class changes no wording.
static func make_issue(
	code: StringName,
	severity: StringName,
	reason: String = "",
	target: StringName = &"",
	target_kind: StringName = &""
) -> Dictionary:
	var text := reason
	if text.is_empty():
		text = str(REASONS.get(code, "The lot does not allow this placement."))
	return {
		"code": code,
		"severity": severity_name(severity),
		"reason": text,
		"target": target,
		"target_kind": target_kind,
	}


## Canonical token for one issue. An unknown or empty token degrades to advisory,
## never to blocking: a typo must not invent a refusal that no acknowledgement clears.
static func severity_name(severity: StringName) -> StringName:
	return SEVERITY_BLOCKING if severity == SEVERITY_BLOCKING else SEVERITY_ADVISORY


## Instance-facing facade for ServiceLocator key &"lot_policy". The zoning root
## (`ParcelRoot`) registers one stateless instance; every method delegates to the
## static functions above, so the object is a handle, not a second implementation.
class LotPolicyService extends RefCounted:
	func default_rules() -> Dictionary:
		return BuildingLotPolicy.default_rules()

	func evaluate(
		shell_polygons: Array[PackedVector2Array],
		site_polygon: PackedVector2Array,
		parcel: ZoneParcel,
		request: Dictionary = {}
	) -> Dictionary:
		return BuildingLotPolicy.evaluate(shell_polygons, site_polygon, parcel, request)

	func evaluate_for_growth(
		shell_polygons: Array[PackedVector2Array],
		site_polygon: PackedVector2Array,
		parcel: ZoneParcel,
		request: Dictionary = {}
	) -> Dictionary:
		return BuildingLotPolicy.evaluate_for_growth(shell_polygons, site_polygon, parcel, request)

	## Boundary edits (BC4.4) use the same policy, through the same seam.
	func evaluate_boundary(
		proposed_polygon: PackedVector2Array,
		parcel: ZoneParcel,
		request: Dictionary = {}
	) -> Dictionary:
		return BuildingLotPolicy.evaluate_boundary(proposed_polygon, parcel, request)

	## Several buildings on one lot (BM3.4).
	func evaluate_property(
		structures: Array[Dictionary],
		site_polygon: PackedVector2Array,
		parcel: ZoneParcel,
		request: Dictionary = {}
	) -> Dictionary:
		return BuildingLotPolicy.evaluate_property(structures, site_polygon, parcel, request)

	func check_ownership(structures: Array[Dictionary]) -> Array[Dictionary]:
		return BuildingLotPolicy.check_ownership(structures)

	func removal_group(structures: Array[Dictionary], id: StringName) -> Array[StringName]:
		return BuildingLotPolicy.removal_group(structures, id)

	func zone_allows_use(zone_value: int, use_tag: StringName) -> bool:
		return BuildingLotPolicy.zone_allows_use(zone_value, use_tag)

	func make_issue(
		code: StringName,
		severity: StringName,
		reason: String = "",
		target: StringName = &"",
		target_kind: StringName = &""
	) -> Dictionary:
		return BuildingLotPolicy.make_issue(code, severity, reason, target, target_kind)

	func severity_name(severity: StringName) -> StringName:
		return BuildingLotPolicy.severity_name(severity)

	func legacy_reason_code(reason_id: StringName) -> StringName:
		return BuildingLotPolicy.legacy_reason_code(reason_id)


## Map a BuildingPlacer reason_id to the shared code. An unmapped id returns &"" and
## stays the caller's issue: affordability, a missing blueprint and site slope are
## not lot-policy checks and must not be disguised as one.
static func legacy_reason_code(reason_id: StringName) -> StringName:
	match reason_id:
		&"geometry", &"no_slab":
			return CODE_INVALID_GEOMETRY
		&"bounds":
			return CODE_OUTSIDE_DISTRICT
		&"overlap":
			return CODE_OVERLAPS_NEIGHBOR_BUILDING
		&"road":
			return CODE_OVERLAPS_ROAD
		&"zone":
			return CODE_ZONE_MISMATCH
	return &""



## Evaluate one proposed lot outline (a boundary move or reshape). Same issue shape
## and codes as evaluate(), no price and no mutation. Blocking means the lot would be
## unusable or would take another owner's land; advisory means a placement concern
## the player may override (a building left outside its lot, lost frontage).
## `buildings` holds the lot's own association ({id, polygon}); `neighbors` holds
## every other lot or building near the proposal.
static func evaluate_boundary(
	proposed_polygon: PackedVector2Array,
	parcel: ZoneParcel,
	request: Dictionary = {}
) -> Dictionary:
	var issues: Array[Dictionary] = []
	var target := parcel.id if parcel != null else &""
	var rules := _rules_from(request)
	var candidate := PackedVector2Array()
	if proposed_polygon.size() >= 3 and Geom2D.is_simple(proposed_polygon) and ZoneGeom.area(proposed_polygon) > OVERLAP_AREA_EPSILON:
		candidate = Geom2D.to_ccw(proposed_polygon)
	else:
		_add_issue(issues, CODE_INVALID_GEOMETRY, SEVERITY_BLOCKING, "The lot outline is not a valid closed shape.", target, &"parcel")

	if parcel == null:
		_add_issue(issues, CODE_STALE_TARGET, SEVERITY_BLOCKING, "", &"", &"parcel")
	elif request.has(KEY_EXPECTED_REVISION) and request.has(KEY_PARCEL_REVISION):
		if int(request.get(KEY_EXPECTED_REVISION)) != int(request.get(KEY_PARCEL_REVISION)):
			_add_issue(issues, CODE_STALE_TARGET, SEVERITY_BLOCKING, "The lot changed since this edit was staged.", target, &"parcel")

	if not candidate.is_empty():
		if ZoneGeom.area(candidate) < ZoneGeom.MIN_LOT_AREA:
			_add_issue(
				issues,
				CODE_LOT_TOO_SMALL,
				SEVERITY_BLOCKING,
				"The lot would be smaller than %d m²." % int(ZoneGeom.MIN_LOT_AREA),
				target,
				&"parcel"
			)
		for point in candidate:
			if not _in_rect(point, GridManager.get_bounds(), DISTRICT_TOLERANCE_M):
				_add_issue(issues, CODE_OUTSIDE_DISTRICT, SEVERITY_BLOCKING, "", target, &"district")
				break

	var roads := _dictionary_array(request.get(KEY_ROADS, []))
	var has_road_snapshot := request.has(KEY_ROADS)
	var road_bands: Array[PackedVector2Array] = []
	for edge in roads:
		var segment_id := StringName(str(edge.get("segment_id", "")))
		var band := _road_band(edge, float(rules.get(RULE_ROAD_HALF_WIDTH_M, DEFAULT_ROAD_HALF_WIDTH_M)))
		if band.is_empty():
			continue
		road_bands.append(band)
		if not candidate.is_empty() and ZoneGeom.overlaps(candidate, band):
			_add_issue(issues, CODE_OVERLAPS_ROAD, SEVERITY_BLOCKING, "", segment_id, &"road")

	var neighbors := _dictionary_array(request.get(KEY_NEIGHBORS, []))
	var ignore_ids := _string_name_set(request.get(KEY_IGNORE_IDS, []))
	var neighbor_parcels: Array[PackedVector2Array] = []
	for neighbor in neighbors:
		var neighbor_id := StringName(str(neighbor.get("id", "")))
		if neighbor_id == &"" or neighbor_id == target or ignore_ids.has(neighbor_id):
			continue
		var polygon_value: Variant = neighbor.get("polygon", PackedVector2Array())
		if not (polygon_value is PackedVector2Array):
			continue
		var polygon: PackedVector2Array = polygon_value
		if polygon.size() < 3 or not Geom2D.is_simple(polygon):
			continue
		var kind := StringName(str(neighbor.get("kind", "parcel")))
		if kind == &"parcel":
			neighbor_parcels.append(polygon)
			if not candidate.is_empty() and ZoneGeom.overlaps(candidate, polygon):
				_add_issue(issues, CODE_OVERLAPS_NEIGHBOR_PARCEL, SEVERITY_BLOCKING, "", neighbor_id, &"parcel")
		elif kind == &"building":
			if not candidate.is_empty() and ZoneGeom.overlaps(candidate, polygon):
				_add_issue(issues, CODE_OVERLAPS_NEIGHBOR_BUILDING, SEVERITY_BLOCKING, "", neighbor_id, &"building")

	# The lot's own buildings stay where they are. A shell left outside the new lot
	# is an overridable warning; a shell pushed over a neighbour or onto asphalt is
	# physical and blocks the whole edit.
	if not candidate.is_empty():
		for row in _dictionary_array(request.get(KEY_BUILDINGS, [])):
			var building_id := StringName(str(row.get("id", "")))
			var footprint_value: Variant = row.get("polygon", PackedVector2Array())
			if not (footprint_value is PackedVector2Array):
				continue
			var footprint: PackedVector2Array = footprint_value
			if footprint.size() < 3 or not Geom2D.is_simple(footprint):
				continue
			if not _contained(footprint, candidate):
				_add_issue(issues, CODE_OUTSIDE_PARCEL, SEVERITY_ADVISORY, "The building is outside the redrawn lot.", building_id, &"building")
			for other in neighbor_parcels:
				if ZoneGeom.overlaps(footprint, other):
					_add_issue(issues, CODE_OVERLAPS_NEIGHBOR_PARCEL, SEVERITY_BLOCKING, "", building_id, &"building")
					break
			for band in road_bands:
				if ZoneGeom.overlaps(footprint, band):
					_add_issue(issues, CODE_OVERLAPS_ROAD, SEVERITY_BLOCKING, "", building_id, &"building")
					break

	if has_road_snapshot and not candidate.is_empty():
		var access_distance := maxf(float(rules.get(RULE_ACCESS_DISTANCE_M, DEFAULT_ACCESS_DISTANCE_M)), 0.0)
		if _nearest_road_distance(candidate, roads) > access_distance:
			_add_issue(
				issues,
				CODE_NO_SITE_ACCESS,
				SEVERITY_ADVISORY,
				"No road frontage within %.0f m of the redrawn lot." % access_distance,
				target,
				&"parcel"
			)

	var acknowledged := _string_name_set(request.get(KEY_ACKNOWLEDGED, []))
	var blocking: Array[Dictionary] = []
	var advisory: Array[Dictionary] = []
	var unacknowledged: Array[Dictionary] = []
	var codes: Array[StringName] = []
	for issue in issues:
		var code: StringName = issue.get("code", &"")
		codes.append(code)
		if StringName(issue.get("severity", SEVERITY_ADVISORY)) == SEVERITY_BLOCKING:
			blocking.append(issue)
		else:
			advisory.append(issue)
			if not acknowledged.has(code):
				unacknowledged.append(issue)
	return {
		"ok": blocking.is_empty(),
		"can_apply": blocking.is_empty() and unacknowledged.is_empty(),
		"strict_eligible": issues.is_empty(),
		"issues": issues,
		"blocking": blocking,
		"advisory": advisory,
		"unacknowledged": unacknowledged,
		"codes": codes,
		"target": target,
	}

# --- checks -----------------------------------------------------------------


static func _valid_shells(
	shell_polygons: Array[PackedVector2Array],
	issues: Array[Dictionary],
	target: StringName
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for index in shell_polygons.size():
		var polygon: PackedVector2Array = shell_polygons[index]
		if polygon.size() < 3 or not Geom2D.is_simple(polygon) or ZoneGeom.area(polygon) <= OVERLAP_AREA_EPSILON:
			_add_issue(
				issues,
				CODE_INVALID_GEOMETRY,
				SEVERITY_BLOCKING,
				"Shell %d is not a closed, valid outline." % (index + 1),
				target,
				&"shell"
			)
			continue
		out.append(Geom2D.to_ccw(polygon))
	if out.is_empty() and shell_polygons.is_empty():
		_add_issue(
			issues,
			CODE_INVALID_GEOMETRY,
			SEVERITY_BLOCKING,
			"No building outline to evaluate.",
			target,
			&"shell"
		)
	return out


## A − B leaves nothing missing. Area is the measure; a coincident boundary is not
## a fit failure, and a concave lot is handled by the real clip, not a vertex test.
static func _contained(inner: PackedVector2Array, outer: PackedVector2Array) -> bool:
	if inner.size() < 3 or outer.size() < 3:
		return false
	if not ZoneGeom.bounds(outer).grow(BOUNDARY_TOLERANCE_M).encloses(ZoneGeom.bounds(inner)):
		return false
	var covered := 0.0
	for raw_piece in Geometry2D.intersect_polygons(Geom2D.to_ccw(inner), Geom2D.to_ccw(outer)):
		var piece: PackedVector2Array = raw_piece
		covered += maxf(0.0, Geom2D.signed_area(piece))
	return ZoneGeom.area(inner) - covered <= CONTAINMENT_AREA_TOLERANCE


static func _inside_setback(shell: PackedVector2Array, parcel_polygon: PackedVector2Array, setback_m: float) -> bool:
	var pieces := Geometry2D.offset_polygon(Geom2D.to_ccw(parcel_polygon), -setback_m)
	for raw_piece in pieces:
		var piece: PackedVector2Array = raw_piece
		if Geom2D.signed_area(piece) <= EPSILON:
			continue
		if _contained(shell, piece):
			return true
	return false


## Neighbour building clearance: 0 keeps the polygon, a positive radius expands it
## the way BuildingPlacer's grading halo did. Parcel neighbours are never expanded:
## two lots are supposed to share a boundary.
static func _expanded(polygon: PackedVector2Array, clearance_m: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if clearance_m <= EPSILON:
		out.append(polygon)
		return out
	for raw_piece in Geometry2D.offset_polygon(Geom2D.to_ccw(polygon), clearance_m):
		var piece: PackedVector2Array = raw_piece
		if Geom2D.signed_area(piece) > EPSILON:
			out.append(piece)
	return out


static func _any_overlaps(polygons: Array[PackedVector2Array], other: PackedVector2Array) -> bool:
	for polygon in polygons:
		if ZoneGeom.overlaps(polygon, other):
			return true
	return false


static func _inside_point(point: Vector2, polygon: PackedVector2Array) -> bool:
	if Geom2D.point_in_polygon(point, polygon):
		return true
	return _distance_to_polygon(point, polygon) <= BOUNDARY_TOLERANCE_M


static func _polygons_touch(a: PackedVector2Array, b: PackedVector2Array, tolerance: float) -> bool:
	if a.size() < 3 or b.size() < 3:
		return false
	if ZoneGeom.overlaps(a, b):
		return true
	for point in _perimeter_samples(a):
		if _distance_to_polygon(point, b) <= tolerance:
			return true
	return false


static func _distance_to_polygon(point: Vector2, polygon: PackedVector2Array) -> float:
	var best := INF
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		if a.is_equal_approx(b):
			continue
		best = minf(best, point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)))
	return best


static func _road_band(edge: Dictionary, fallback_half_width: float) -> PackedVector2Array:
	var half_width := float(edge.get("half_width", 0.0))
	if half_width <= EPSILON:
		half_width = fallback_half_width
	if half_width <= EPSILON:
		return PackedVector2Array()
	var a_value: Variant = edge.get("a", Vector2.ZERO)
	var b_value: Variant = edge.get("b", Vector2.ZERO)
	if not (a_value is Vector2) or not (b_value is Vector2):
		return PackedVector2Array()
	var a: Vector2 = a_value
	var b: Vector2 = b_value
	var side := int(edge.get("side", 1))
	return ZoneGeom.road_band(a, b, half_width, side)


static func _nearest_road_distance(polygon: PackedVector2Array, edges: Array) -> float:
	var best := INF
	for point in _perimeter_samples(polygon):
		best = minf(best, _distance_to_edges(point, edges))
		if best <= EPSILON:
			break
	return best


static func _distance_to_edges(point: Vector2, edges: Array) -> float:
	var best := INF
	for raw_edge in edges:
		if not (raw_edge is Dictionary):
			continue
		var edge: Dictionary = raw_edge
		var a_value: Variant = edge.get("a", Vector2.ZERO)
		var b_value: Variant = edge.get("b", Vector2.ZERO)
		if not (a_value is Vector2) or not (b_value is Vector2):
			continue
		var a: Vector2 = a_value
		var b: Vector2 = b_value
		if a.is_equal_approx(b):
			continue
		best = minf(best, point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)))
	return best


# --- helpers ----------------------------------------------------------------


static func _add_issue(
	issues: Array[Dictionary],
	code: StringName,
	severity: StringName,
	reason: String,
	target: StringName,
	target_kind: StringName
) -> void:
	for existing in issues:
		if existing.get("code", &"") == code and existing.get("target", &"") == target:
			# Same rule, same owner: one reason is enough. Two neighbouring shells
			# inside one building must not double the warning list.
			return
	issues.append(make_issue(code, severity, reason, target, target_kind))


## Only a well-formed driveway is physical. The invalid-shape issue is raised in the
## driveway section so the check order and its one reason per input stay stable.
static func _valid_driveway(value: Variant) -> PackedVector2Array:
	if not (value is PackedVector2Array):
		return PackedVector2Array()
	var polygon: PackedVector2Array = value
	if polygon.size() < 3 or not Geom2D.is_simple(polygon) or ZoneGeom.area(polygon) <= OVERLAP_AREA_EPSILON:
		return PackedVector2Array()
	return Geom2D.to_ccw(polygon)


static func _all_polygons(shells: Array[PackedVector2Array], site: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	out.append_array(shells)
	if not site.is_empty():
		out.append(site)
	return out


static func _perimeter_samples(polygon: PackedVector2Array) -> PackedVector2Array:
	if polygon.size() < 2:
		return polygon.duplicate()
	var out := Geom2D.resample_polyline(polygon, PERIMETER_SAMPLE_M, true)
	for point in polygon:
		out.append(point)
	return out


static func _in_rect(point: Vector2, rect: Rect2, tolerance: float) -> bool:
	return (
		point.x >= rect.position.x - tolerance and point.x <= rect.end.x + tolerance
		and point.y >= rect.position.y - tolerance and point.y <= rect.end.y + tolerance
	)


static func _rules_from(request: Dictionary) -> Dictionary:
	var rules := default_rules()
	var supplied: Variant = request.get(KEY_RULES, null)
	if supplied is Dictionary:
		for key in (supplied as Dictionary).keys():
			rules[str(key)] = (supplied as Dictionary)[key]
	return rules


## Only dictionary rows: a malformed snapshot entry is skipped, not a crash.
static func _dictionary_array(value: Variant) -> Array:
	var out: Array = []
	if not (value is Array):
		return out
	for entry in value as Array:
		if entry is Dictionary:
			out.append(entry)
	return out


static func _string_name_set(value: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (value is Array):
		return out
	for entry in value as Array:
		out[StringName(str(entry))] = true
	return out
