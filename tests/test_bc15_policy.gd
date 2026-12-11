extends "res://tests/TestCase.gd"
## BC1.5 — shared warning and fit evaluation. Deterministic fixtures only: world-space
## polygons, literal road and neighbour snapshots, and a ZoneParcel built in the test.
## Nothing here imports a Building system (skills/01 §1), so the policy stays a pure
## Zoning file and the test proves the seam one wave before Building consumes it.

const SEVERITY_ADVISORY := BuildingLotPolicy.SEVERITY_ADVISORY
const SEVERITY_BLOCKING := BuildingLotPolicy.SEVERITY_BLOCKING


# --- fixtures ---------------------------------------------------------------


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _rotated_rect(center: Vector2, size: Vector2, degrees: float) -> PackedVector2Array:
	var half := size * 0.5
	var corners := [
		Vector2(-half.x, -half.y),
		Vector2(half.x, -half.y),
		Vector2(half.x, half.y),
		Vector2(-half.x, half.y),
	]
	var basis := Basis(Vector3.UP, deg_to_rad(degrees))
	var out := PackedVector2Array()
	for corner in corners:
		var rotated := basis * Vector3(corner.x, 0.0, corner.y)
		out.append(center + Vector2(rotated.x, rotated.z))
	return Geom2D.to_ccw(out)


func _parcel(points: PackedVector2Array, zone_value: int = 0, parcel_id: String = "lot_a") -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = StringName(parcel_id)
	parcel.zone = zone_value as ZoneParcel.Zone
	check_true(parcel.assign_polygon(points, 0.0), "fixture parcel is valid")
	return parcel


func _one(polygon: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	out.append(polygon)
	return out


func _none() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	return out


func _road_edge(a: Vector2 = Vector2(0, 0), b: Vector2 = Vector2(40, 0), half_width: float = 5.0) -> Dictionary:
	return {
		"segment_id": &"seg_1",
		"a": a,
		"b": b,
		"side": 1,
		"half_width": half_width,
	}


func _evaluate(
	shells: Array[PackedVector2Array],
	site: PackedVector2Array,
	parcel: ZoneParcel,
	request: Dictionary = {}
) -> Dictionary:
	return BuildingLotPolicy.evaluate(shells, site, parcel, request)


func _issue(result: Dictionary, code: StringName) -> Dictionary:
	for raw in result.get("issues", []):
		var issue: Dictionary = raw
		if StringName(issue.get("code", &"")) == code:
			return issue
	return {}


func _has(result: Dictionary, code: StringName) -> bool:
	return not _issue(result, code).is_empty()


func _acknowledged(result: Dictionary, code: StringName) -> bool:
	for raw in result.get("unacknowledged", []):
		var issue: Dictionary = raw
		if StringName(issue.get("code", &"")) == code:
			return false
	return true


# --- geometry tolerance -----------------------------------------------------


func test_coincident_boundaries_are_tolerated() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var result := _evaluate(_one(_rect(0, 0, 40, 40)), _rect(0, 0, 40, 40), parcel)
	check_true(bool(result["ok"]), "a shell and site on the lot's own outline are valid")
	check_false(_has(result, BuildingLotPolicy.CODE_OUTSIDE_PARCEL), "the shared boundary is not outside the lot")
	check_false(_has(result, BuildingLotPolicy.CODE_SETBACK_OVERHANG), "setback 0 has no overhang")
	check_false(_has(result, BuildingLotPolicy.CODE_SITE_OUTSIDE_PARCEL), "a site sharing the lot outline stays in the lot")
	check_true(bool(result["strict_eligible"]), "and growth may take it")

	var shared_edge := _evaluate(_one(_rect(0, 0, 40, 20)), _rect(0, 0, 40, 20), parcel)
	check_true(bool(shared_edge["strict_eligible"]), "sharing two lot edges is still a fit")

	var neighbor := {"id": &"lot_b", "kind": &"parcel", "polygon": _rect(40, 0, 40, 40)}
	var touching := _evaluate(
		_one(_rect(0, 0, 40, 20)),
		_rect(0, 0, 40, 20),
		parcel,
		{"neighbors": [neighbor]}
	)
	check_false(
		_has(touching, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL),
		"a coincident edge with a neighbouring lot is not an overlap"
	)

	var setback := _evaluate(
		_one(_rect(0, 0, 40, 40)),
		_rect(0, 0, 40, 40),
		parcel,
		{"rules": {"setback_m": 2.0}}
	)
	check_true(_has(setback, BuildingLotPolicy.CODE_SETBACK_OVERHANG), "a full-lot shell crosses a 2 m setback")
	check_true(bool(setback["ok"]), "the setback stays an advisory")
	var setback_issue := _issue(setback, BuildingLotPolicy.CODE_SETBACK_OVERHANG)
	check_eq(StringName(setback_issue.get("severity", &"")), SEVERITY_ADVISORY, "setback severity")
	check_eq(StringName(setback_issue.get("target", &"")), &"lot_a", "setback names the lot")
	check_false(bool(setback["can_apply"]), "an unacknowledged setback stops Apply")


func test_rotated_shell_fits_and_outside_is_advisory() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var inside := _rotated_rect(Vector2(20, 20), Vector2(20, 10), 45.0)
	var result := _evaluate(_one(inside), PackedVector2Array(), parcel, {"rules": {"setback_m": 3.0}})
	check_true(bool(result["strict_eligible"]), "a 45° shell inside the lot and its setback has no issue (codes: %s)" % str(result["codes"]))

	var outside := _rotated_rect(Vector2(35, 35), Vector2(20, 10), 45.0)
	var over := _evaluate(_one(outside), PackedVector2Array(), parcel, {"rules": {"setback_m": 3.0}})
	check_true(_has(over, BuildingLotPolicy.CODE_OUTSIDE_PARCEL), "a rotated corner past the lot line is reported")
	check_true(bool(over["ok"]), "outside the target lot is a rule mismatch, not a physical block")
	check_false(bool(over["can_apply"]), "manual editing needs the acknowledgement")
	check_true(bool(over["strict_eligible"]) == false, "growth never accepts it")

	check_true(
		bool(_evaluate(_one(outside), PackedVector2Array(), parcel, {
			"rules": {"setback_m": 3.0},
			"acknowledged": [BuildingLotPolicy.CODE_OUTSIDE_PARCEL],
		})["can_apply"]),
		"acknowledging outside_parcel lets manual editing apply"
	)
	check_false(
		bool(BuildingLotPolicy.evaluate_for_growth(_one(outside), PackedVector2Array(), parcel, {
			"rules": {"setback_m": 3.0},
			"acknowledged": [BuildingLotPolicy.CODE_OUTSIDE_PARCEL],
		})["eligible"]),
		"strict growth ignores that acknowledgement"
	)

	var near_edge := _rotated_rect(Vector2(6, 20), Vector2(6, 6), 45.0)
	var close := _evaluate(_one(near_edge), PackedVector2Array(), parcel, {"rules": {"setback_m": 3.0}})
	check_true(_has(close, BuildingLotPolicy.CODE_SETBACK_OVERHANG), "a rotated shell inside the lot can still cross the setback")
	check_false(_has(close, BuildingLotPolicy.CODE_OUTSIDE_PARCEL), "it is not outside the lot")

	var recentered := _evaluate(_one(inside), PackedVector2Array(), parcel, {"rules": {"setback_m": 3.0}})
	check_true(bool(recentered["strict_eligible"]), "moving the shell back refreshes the result")


func test_setback_overhang_is_advisory() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40), int(ZoneParcel.Zone.COMMERCIAL))
	var result := _evaluate(
		_one(_rect(1, 18, 8, 4)),
		PackedVector2Array(),
		parcel,
		{"rules": {"setback_m": 3.0}}
	)
	check_true(_has(result, BuildingLotPolicy.CODE_SETBACK_OVERHANG), "8 m wide against a 3 m side setback")
	check_false(_has(result, BuildingLotPolicy.CODE_OUTSIDE_PARCEL), "the shell is still inside the lot")
	check_true(bool(result["ok"]), "so Apply is possible after acknowledgement")
	check_true(
		String(_issue(result, BuildingLotPolicy.CODE_SETBACK_OVERHANG).get("reason", "")).contains("3.0 m"),
		"the reason names the rule"
	)
	check_true(
		bool(_evaluate(
			_one(_rect(1, 18, 8, 4)),
			PackedVector2Array(),
			parcel,
			{"rules": {"setback_m": 3.0}, "acknowledged": [BuildingLotPolicy.CODE_SETBACK_OVERHANG]}
		)["can_apply"]),
		"acknowledging the setback lets Apply proceed"
	)


# --- rule warnings ----------------------------------------------------------


func test_zone_and_height_warnings_are_advisories() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40), int(ZoneParcel.Zone.RESIDENTIAL))
	var shell := _one(_rect(10, 10, 10, 10))
	var result := _evaluate(shell, PackedVector2Array(), parcel, {
		"use_tag": &"industrial",
		"height_m": 12.4,
		"rules": {"max_height_m": 10.0},
	})
	check_true(_has(result, BuildingLotPolicy.CODE_ZONE_MISMATCH), "industrial use on a residential lot")
	check_true(_has(result, BuildingLotPolicy.CODE_HEIGHT_LIMIT), "12.4 m against a 10 m limit")
	check_true(bool(result["ok"]), "both are advisories")
	check_false(bool(result["can_apply"]), "both need acknowledging")
	check_eq(StringName(_issue(result, BuildingLotPolicy.CODE_ZONE_MISMATCH).get("severity", &"")), SEVERITY_ADVISORY, "zone severity")
	check_eq(StringName(_issue(result, BuildingLotPolicy.CODE_HEIGHT_LIMIT).get("severity", &"")), SEVERITY_ADVISORY, "height severity")
	check_true(
		String(_issue(result, BuildingLotPolicy.CODE_ZONE_MISMATCH).get("reason", "")).contains("This parcel does not allow"),
		"the zone text matches BuildingPlacer's refusal"
	)

	var accepted := _evaluate(shell, PackedVector2Array(), parcel, {
		"use_tag": &"industrial",
		"height_m": 12.4,
		"rules": {"max_height_m": 10.0},
		"acknowledged": [
			BuildingLotPolicy.CODE_ZONE_MISMATCH,
			BuildingLotPolicy.CODE_HEIGHT_LIMIT,
		],
	})
	check_true(bool(accepted["can_apply"]), "both advisories acknowledged")
	check_true(_acknowledged(accepted, BuildingLotPolicy.CODE_ZONE_MISMATCH), "zone acknowledgement is recorded")
	check_false(bool(accepted["strict_eligible"]), "growth still rejects the same proposal")

	var clean := _evaluate(shell, PackedVector2Array(), parcel, {
		"use_tag": &"residential",
		"height_m": 9.5,
		"rules": {"max_height_m": 10.0},
	})
	check_true(bool(clean["strict_eligible"]), "a matching use under the limit is clean")

	var wrong_only := _evaluate(shell, PackedVector2Array(), parcel, {
		"use_tag": &"industrial",
		"acknowledged": [BuildingLotPolicy.CODE_HEIGHT_LIMIT],
	})
	check_false(bool(wrong_only["can_apply"]), "acknowledging a code that is not raised changes nothing")


func test_zone_table_matches_the_registry() -> void:
	var manager := ParcelManager.new()
	var uses: Array[StringName] = [&"", &"residential", &"commercial", &"civic", &"industrial", &"park"]
	for zone_value in ZoneParcel.Zone.size():
		for use_tag in uses:
			check_eq(
				BuildingLotPolicy.zone_allows_use(zone_value, use_tag),
				manager.zone_allows_use(zone_value, use_tag),
				"zone %d use %s matches ParcelManager" % [zone_value, String(use_tag)]
			)
	check_true(BuildingLotPolicy.zone_allows_use(-1, &"industrial"), "unzoned ground allows any use")
	check_true(BuildingLotPolicy.zone_allows_use(99, &"industrial"), "an unknown future zone stays permissive")
	check_true(BuildingLotPolicy.zone_allows_use(int(ZoneParcel.Zone.PARK), &""), "an unset use is never vetoed")
	manager.free()


# --- physical conflicts -----------------------------------------------------


func test_neighbor_overlap_is_blocking() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var neighbor := {"id": &"bld_neighbor", "kind": &"building", "polygon": _rect(50, 0, 10, 10)}
	var result := _evaluate(_one(_rect(45, 0, 10, 10)), PackedVector2Array(), parcel, {"neighbors": [neighbor]})
	var issue := _issue(result, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING)
	check_false(issue.is_empty(), "two shells sharing area are reported")
	check_eq(StringName(issue.get("severity", &"")), SEVERITY_BLOCKING, "a neighbour building is a physical block")
	check_eq(StringName(issue.get("target", &"")), &"bld_neighbor", "the issue names the building")
	check_eq(StringName(issue.get("target_kind", &"")), &"building", "and its kind")
	check_false(bool(result["ok"]), "the proposal cannot apply")
	check_false(
		bool(_evaluate(_one(_rect(45, 0, 10, 10)), PackedVector2Array(), parcel, {
			"neighbors": [neighbor],
			"acknowledged": [BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING],
		})["can_apply"]),
		"a blocking issue is never acknowledged"
	)

	var ignored := _evaluate(_one(_rect(10, 10, 10, 10)), PackedVector2Array(), parcel, {
		"neighbors": [{"id": &"bld_self", "kind": &"building", "polygon": _rect(12, 12, 4, 4)}],
		"ignore_ids": [&"bld_self"],
	})
	check_true(bool(ignored["strict_eligible"]), "the building being edited does not veto its own site")

	var parcel_neighbor := {"id": &"lot_b", "kind": &"parcel", "polygon": _rect(40, 0, 40, 40)}
	var crossing := _evaluate(_one(_rect(35, 0, 10, 10)), PackedVector2Array(), parcel, {
		"neighbors": [parcel_neighbor],
	})
	var parcel_issue := _issue(crossing, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL)
	check_false(parcel_issue.is_empty(), "a shell crossing a neighbouring lot is reported")
	check_eq(StringName(parcel_issue.get("severity", &"")), SEVERITY_BLOCKING, "a neighbouring lot is a physical block")
	check_eq(StringName(parcel_issue.get("target", &"")), &"lot_b", "the issue names the lot")


func test_touching_neighbors_do_not_overlap() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var neighbor := {"id": &"lot_b", "kind": &"parcel", "polygon": _rect(50, 0, 40, 40)}
	var result := _evaluate(_one(_rect(40, 0, 10, 10)), PackedVector2Array(), parcel, {"neighbors": [neighbor]})
	check_false(_has(result, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL), "a shared edge is not an overlap")
	check_true(_has(result, BuildingLotPolicy.CODE_OUTSIDE_PARCEL), "but the shell is outside its own lot")
	check_true(bool(result["ok"]), "outside the target lot stays an advisory")

	var road := _evaluate(_one(_rect(10, 0.5, 10, 6)), PackedVector2Array(), parcel, {"roads": [_road_edge()]})
	check_false(_has(road, BuildingLotPolicy.CODE_OVERLAPS_ROAD), "0.5 m clear of the curb is not in the road body")
	check_true(bool(road["strict_eligible"]), "and it is otherwise clean")

	var on_road := _evaluate(_one(_rect(10, -4, 10, 6)), PackedVector2Array(), parcel, {"roads": [_road_edge()]})
	var road_issue := _issue(on_road, BuildingLotPolicy.CODE_OVERLAPS_ROAD)
	check_false(road_issue.is_empty(), "a shell on the asphalt is reported")
	check_eq(StringName(road_issue.get("severity", &"")), SEVERITY_BLOCKING, "the road body is a physical block")
	check_eq(StringName(road_issue.get("target", &"")), &"seg_1", "the issue names the segment")


func test_site_work_cannot_cross_a_neighbour() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	# 2 m past the lot line but still inside the 4 m apron reach of the curb: site
	# fit alone would excuse this strip, so the neighbouring lot must block it.
	var site := _rect(35, 2, 7, 1.5)
	var neighbor := {"id": &"lot_b", "kind": &"parcel", "polygon": _rect(40, 0, 40, 40)}
	var result := _evaluate(
		_one(_rect(10, 10, 10, 10)),
		site,
		parcel,
		# The road runs past the lot, so every escaping point is inside apron reach.
		{"roads": [_road_edge(Vector2(0, 0), Vector2(80, 0))], "neighbors": [neighbor]}
	)
	var issue := _issue(result, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL)
	check_false(issue.is_empty(), "site work crossing a neighbouring lot is reported")
	check_eq(StringName(issue.get("severity", &"")), SEVERITY_BLOCKING, "site work on a neighbour's lot is physical")
	check_eq(StringName(issue.get("target", &"")), &"lot_b", "the site issue names the lot")
	check_false(_has(result, BuildingLotPolicy.CODE_SITE_OUTSIDE_PARCEL), "the apron exemption alone would have passed")
	check_false(bool(result["ok"]), "so Apply is blocked")

	var building := {"id": &"bld_neighbor", "kind": &"building", "polygon": _rect(10, 10, 5, 5)}
	var over_building := _evaluate(
		_one(_rect(30, 30, 5, 5)),
		_rect(5, 5, 20, 20),
		parcel,
		{"neighbors": [building]}
	)
	check_true(_has(over_building, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING), "site work under a neighbouring building is reported")
	check_false(bool(over_building["ok"]), "and blocks")


func test_neighbour_clearance_rule() -> void:
	var parcel := _parcel(_rect(0, 0, 80, 40))
	var shell := _one(_rect(45, 10, 5, 10))
	var neighbor := {"id": &"bld_neighbor", "kind": &"building", "polygon": _rect(52, 10, 8, 8)}
	var gapped := _evaluate(shell, PackedVector2Array(), parcel, {"neighbors": [neighbor]})
	check_false(_has(gapped, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING), "a 2 m gap is not an overlap at clearance 0")
	check_true(bool(gapped["strict_eligible"]), "and is clean")

	var close := _evaluate(shell, PackedVector2Array(), parcel, {
		"neighbors": [neighbor],
		"rules": {"neighbor_clearance_m": 2.5},
	})
	var issue := _issue(close, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING)
	check_false(issue.is_empty(), "the caller's grading clearance reaches the neighbour")
	check_eq(StringName(issue.get("severity", &"")), SEVERITY_BLOCKING, "clearance is physical")
	check_false(bool(close["ok"]), "and blocks")


func test_unknown_neighbor_kind_is_skipped() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var result := _evaluate(
		_one(_rect(10, 10, 10, 10)),
		PackedVector2Array(),
		parcel,
		{"neighbors": [{"id": &"x_future", "kind": &"parcels", "polygon": _rect(10, 10, 10, 10)}]}
	)
	check_true(bool(result["strict_eligible"]), "a newer neighbour kind is skipped, not guessed as a building")


func test_district_bounds_are_inclusive() -> void:
	var parcel := _parcel(_rect(150, 0, 50, 40))
	var edge := _evaluate(_one(_rect(195, 0, 5, 10)), PackedVector2Array(), parcel)
	check_false(_has(edge, BuildingLotPolicy.CODE_OUTSIDE_DISTRICT), "a vertex exactly at x = 200 is inside")

	var beyond := _evaluate(_one(_rect(195, 0, 5.5, 10)), PackedVector2Array(), parcel)
	var issue := _issue(beyond, BuildingLotPolicy.CODE_OUTSIDE_DISTRICT)
	check_false(issue.is_empty(), "0.5 m past the district edge is reported")
	check_eq(StringName(issue.get("severity", &"")), SEVERITY_BLOCKING, "the district edge is a physical block")
	check_false(bool(beyond["ok"]), "and the proposal cannot apply")


func test_stale_target_blocks() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var shells := _one(_rect(10, 10, 10, 10))
	var stale := _evaluate(shells, PackedVector2Array(), parcel, {
		"expected_parcel_revision": 3,
		"parcel_revision": 4,
	})
	check_true(_has(stale, BuildingLotPolicy.CODE_STALE_TARGET), "a moved lot is stale")
	check_eq(StringName(_issue(stale, BuildingLotPolicy.CODE_STALE_TARGET).get("severity", &"")), SEVERITY_BLOCKING, "stale is blocking")

	var fresh := _evaluate(shells, PackedVector2Array(), parcel, {
		"expected_parcel_revision": 4,
		"parcel_revision": 4,
	})
	check_false(_has(fresh, BuildingLotPolicy.CODE_STALE_TARGET), "matching revisions are fresh")

	var missing := _evaluate(shells, PackedVector2Array(), null)
	check_true(_has(missing, BuildingLotPolicy.CODE_STALE_TARGET), "a missing target is a stale target")
	check_false(bool(missing["can_apply"]), "and blocks")

	var empty := ZoneParcel.new()
	empty.id = &"lot_empty"
	var no_outline := _evaluate(shells, PackedVector2Array(), empty)
	check_true(_has(no_outline, BuildingLotPolicy.CODE_STALE_TARGET), "a lot with no outline is stale")
	check_true(_has(no_outline, BuildingLotPolicy.CODE_INVALID_GEOMETRY) == false, "the shell itself is still valid")


func test_invalid_geometry_blocks() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var none := _evaluate(_none(), PackedVector2Array(), parcel)
	check_true(_has(none, BuildingLotPolicy.CODE_INVALID_GEOMETRY), "no shell is not a proposal")
	check_false(bool(none["ok"]), "nothing to evaluate cannot apply")

	var bow_tie := PackedVector2Array([Vector2(0, 0), Vector2(10, 10), Vector2(10, 0), Vector2(0, 10)])
	var broken := _evaluate(_one(bow_tie), PackedVector2Array(), parcel)
	check_true(_has(broken, BuildingLotPolicy.CODE_INVALID_GEOMETRY), "a self-intersecting shell is refused")
	check_eq(StringName(_issue(broken, BuildingLotPolicy.CODE_INVALID_GEOMETRY).get("severity", &"")), SEVERITY_BLOCKING, "invalid is blocking")

	var short_site := _evaluate(_one(_rect(10, 10, 10, 10)), PackedVector2Array([Vector2.ZERO, Vector2.ONE]), parcel)
	check_true(_has(short_site, BuildingLotPolicy.CODE_INVALID_GEOMETRY), "a two-point site outline is refused")

	var short_driveway := _evaluate(_one(_rect(10, 10, 10, 10)), PackedVector2Array(), parcel, {
		"roads": [_road_edge()],
		"driveway": PackedVector2Array([Vector2.ZERO, Vector2.ONE]),
	})
	check_true(_has(short_driveway, BuildingLotPolicy.CODE_INVALID_GEOMETRY), "a two-point driveway outline is refused")


# --- access -----------------------------------------------------------------


func test_site_access_is_ordinary_guidance() -> void:
	var near_parcel := _parcel(_rect(0, 0, 40, 40))
	var near := _evaluate(
		_one(_rect(10, 10, 10, 10)),
		_rect(5, 5, 20, 20),
		near_parcel,
		{"roads": [_road_edge()]}
	)
	check_false(_has(near, BuildingLotPolicy.CODE_NO_SITE_ACCESS), "5 m to the curb is ordinary access")
	check_true(bool(near["strict_eligible"]), "and growth may take it")

	var far_parcel := _parcel(_rect(0, 90, 40, 40), 0, "lot_far")
	var far := _evaluate(
		_one(_rect(10, 105, 10, 10)),
		_rect(5, 95, 20, 20),
		far_parcel,
		{"roads": [_road_edge()]}
	)
	var issue := _issue(far, BuildingLotPolicy.CODE_NO_SITE_ACCESS)
	check_false(issue.is_empty(), "95 m from the curb is reported")
	check_eq(StringName(issue.get("severity", &"")), SEVERITY_ADVISORY, "access is advisory")
	check_true(bool(far["ok"]), "so it does not block manual editing")
	check_true(
		bool(_evaluate(
			_one(_rect(10, 105, 10, 10)),
			_rect(5, 95, 20, 20),
			far_parcel,
			{"roads": [_road_edge()], "acknowledged": [BuildingLotPolicy.CODE_NO_SITE_ACCESS]}
		)["can_apply"]),
		"the player may acknowledge the access warning"
	)

	var wider_rule := _evaluate(
		_one(_rect(10, 105, 10, 10)),
		_rect(5, 95, 20, 20),
		far_parcel,
		{"roads": [_road_edge()], "rules": {"access_distance_m": 200.0}}
	)
	check_false(_has(wider_rule, BuildingLotPolicy.CODE_NO_SITE_ACCESS), "a district rule can widen access")

	var no_snapshot := _evaluate(
		_one(_rect(10, 105, 10, 10)),
		_rect(5, 95, 20, 20),
		far_parcel
	)
	check_false(_has(no_snapshot, BuildingLotPolicy.CODE_NO_SITE_ACCESS), "no road snapshot means the caller owns access")

	var no_roads := _evaluate(
		_one(_rect(10, 105, 10, 10)),
		_rect(5, 95, 20, 20),
		far_parcel,
		{"roads": []}
	)
	check_true(_has(no_roads, BuildingLotPolicy.CODE_NO_SITE_ACCESS), "an empty snapshot is a real no-road case")


func test_multiple_shells_access_uses_the_closest() -> void:
	var parcel := _parcel(_rect(0, 0, 80, 80))
	var shells: Array[PackedVector2Array] = []
	shells.append(_rect(10, 60, 10, 10))
	shells.append(_rect(10, 2, 10, 10))
	var result := _evaluate(
		shells,
		PackedVector2Array(),
		parcel,
		{"roads": [_road_edge(Vector2(0, 0), Vector2(80, 0))]}
	)
	check_false(_has(result, BuildingLotPolicy.CODE_NO_SITE_ACCESS), "the closest shell owns access, not the first array entry")
	check_true(bool(result["strict_eligible"]), "two detached shells with one frontage are clean")


func test_driveway_must_reach_site_and_road() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var site := _rect(5, 5, 20, 20)
	var shell := _one(_rect(10, 10, 6, 6))
	var roads := [_road_edge()]

	var connected := _evaluate(shell, site, parcel, {
		"roads": roads,
		"driveway": _rect(10, 0, 4, 5),
	})
	check_false(_has(connected, BuildingLotPolicy.CODE_DRIVEWAY_UNREACHABLE), "a strip from the site to the curb connects")
	check_true(bool(connected["strict_eligible"]), "and is clean for growth")

	var short := _evaluate(shell, site, parcel, {
		"roads": roads,
		"driveway": _rect(12, 12, 4, 4),
	})
	var short_issue := _issue(short, BuildingLotPolicy.CODE_DRIVEWAY_UNREACHABLE)
	check_false(short_issue.is_empty(), "a driveway that stops inside the site is impossible")
	check_eq(StringName(short_issue.get("severity", &"")), SEVERITY_BLOCKING, "a driveway is physical")
	check_true(String(short_issue.get("reason", "")).contains("road"), "the reason names the missing half")
	check_false(bool(short["ok"]), "and it blocks Apply")

	var detached := _evaluate(shell, site, parcel, {
		"roads": roads,
		"driveway": _rect(100, 100, 4, 4),
	})
	var detached_issue := _issue(detached, BuildingLotPolicy.CODE_DRIVEWAY_UNREACHABLE)
	check_false(detached_issue.is_empty(), "a driveway away from the site is impossible")
	check_true(String(detached_issue.get("reason", "")).contains("site"), "the reason names the site")

	var no_snapshot := _evaluate(shell, site, parcel, {"driveway": _rect(100, 100, 4, 4)})
	check_false(_has(no_snapshot, BuildingLotPolicy.CODE_DRIVEWAY_UNREACHABLE), "without roads the driveway is not judged")


# --- strict growth and purity -----------------------------------------------


func test_strict_growth_rejects_a_manual_override() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var shells := _one(_rect(1, 1, 6, 6))
	var request := {
		"rules": {"setback_m": 3.0},
		"acknowledged": [BuildingLotPolicy.CODE_SETBACK_OVERHANG],
	}
	var manual := _evaluate(shells, PackedVector2Array(), parcel, request)
	check_true(_has(manual, BuildingLotPolicy.CODE_SETBACK_OVERHANG), "the proposal raises one advisory")
	check_true(bool(manual["can_apply"]), "manual editing can apply after the acknowledgement")
	check_false(bool(manual["strict_eligible"]), "the strict view does not")

	var growth := BuildingLotPolicy.evaluate_for_growth(shells, PackedVector2Array(), parcel, request)
	check_false(bool(growth["eligible"]), "growth rejects the same acknowledged proposal")
	check_false(bool(growth["strict_eligible"]), "and reports the strict flag")
	check_eq((growth["issues"] as Array).size(), _issue_count(manual), "growth uses the same checks, not a copy")
	check_eq((growth["issues"] as Array).size(), 1, "the setback is the only filter")

	var clean := BuildingLotPolicy.evaluate_for_growth(
		_one(_rect(10, 10, 10, 10)),
		PackedVector2Array(),
		parcel,
		{"rules": {"setback_m": 3.0}}
	)
	check_true(bool(clean["eligible"]), "a clean proposal is eligible")
	check_true(bool(clean["strict_eligible"]), "with no issues to filter")

	var neighbor := {"id": &"bld_neighbor", "kind": &"building", "polygon": _rect(12, 12, 4, 4)}
	var blocked := BuildingLotPolicy.evaluate_for_growth(_one(_rect(10, 10, 10, 10)), PackedVector2Array(), parcel, {
		"neighbors": [neighbor],
		"acknowledged": [BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING],
	})
	check_false(bool(blocked["eligible"]), "a blocking overlap is never eligible")
	check_false(bool(blocked["can_apply"]), "and is never acknowledged")


func _issue_count(result: Dictionary) -> int:
	return (result.get("issues", []) as Array).size()


func test_no_price_and_no_mutation() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40), int(ZoneParcel.Zone.COMMERCIAL))
	var before := parcel.get_polygon()
	var before_area := parcel.get_area()
	var result := _evaluate(
		_one(_rotated_rect(Vector2(20, 20), Vector2(20, 10), 30.0)),
		_rect(5, 5, 20, 20),
		parcel,
		{
			"use_tag": &"commercial",
			"height_m": 8.0,
			"rules": {"setback_m": 3.0, "max_height_m": 10.0},
			"roads": [_road_edge()],
			"neighbors": [{"id": &"lot_b", "kind": &"parcel", "polygon": _rect(50, 0, 40, 40)}],
			"driveway": _rect(10, 0, 4, 5),
			"acknowledged": [BuildingLotPolicy.CODE_SETBACK_OVERHANG],
		}
	)
	check_eq(parcel.get_polygon(), before, "the policy never rewrites the lot outline")
	check_almost(parcel.get_area(), before_area, 0.000001, "and never rescales its area")
	check_eq(int(parcel.zone), int(ZoneParcel.Zone.COMMERCIAL), "the zone is untouched")
	for key in ["cost", "price", "total_cents", "cost_cents", "balance_cents"]:
		check_false(result.has(key), "no price field '%s'" % key)
	check_true(result.has("issues") and result.has("codes"), "the result is issues only")
	check_true((result["codes"] as Array).size() == (result["issues"] as Array).size(), "every issue has one stable code")


func test_legacy_refusal_mapping() -> void:
	check_eq(BuildingLotPolicy.legacy_reason_code(&"geometry"), BuildingLotPolicy.CODE_INVALID_GEOMETRY, "geometry")
	check_eq(BuildingLotPolicy.legacy_reason_code(&"no_slab"), BuildingLotPolicy.CODE_INVALID_GEOMETRY, "no_slab")
	check_eq(BuildingLotPolicy.legacy_reason_code(&"bounds"), BuildingLotPolicy.CODE_OUTSIDE_DISTRICT, "bounds")
	check_eq(BuildingLotPolicy.legacy_reason_code(&"overlap"), BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING, "overlap")
	check_eq(BuildingLotPolicy.legacy_reason_code(&"road"), BuildingLotPolicy.CODE_OVERLAPS_ROAD, "road")
	check_eq(BuildingLotPolicy.legacy_reason_code(&"zone"), BuildingLotPolicy.CODE_ZONE_MISMATCH, "zone")
	check_eq(BuildingLotPolicy.legacy_reason_code(&"steep"), &"", "terrain slope is not lot policy")
	check_eq(BuildingLotPolicy.legacy_reason_code(&"unaffordable"), &"", "affordability is not lot policy")
	check_eq(BuildingLotPolicy.legacy_reason_code(&"no_blueprint"), &"", "a missing blueprint is not lot policy")

	var issue := BuildingLotPolicy.make_issue(
		BuildingLotPolicy.CODE_ZONE_MISMATCH,
		SEVERITY_ADVISORY,
		"This parcel does not allow a industrial building.",
		&"lot_a",
		&"parcel"
	)
	check_eq(StringName(issue["severity"]), &"advisory", "severity token")
	check_eq(String(issue["reason"]), "This parcel does not allow a industrial building.", "the caller's words survive")
	check_eq(StringName(issue["target"]), &"lot_a", "target identity")
	check_eq(String(issue["target_kind"]), "parcel", "target kind")

	var defaulted := BuildingLotPolicy.make_issue(BuildingLotPolicy.CODE_HEIGHT_LIMIT, SEVERITY_BLOCKING)
	check_eq(String(defaulted["reason"]), str(BuildingLotPolicy.REASONS[BuildingLotPolicy.CODE_HEIGHT_LIMIT]), "default reason")
	check_eq(StringName(defaulted["severity"]), &"blocking", "blocking token")
	check_eq(BuildingLotPolicy.severity_name(&"unknown"), &"advisory", "an unknown token degrades to advisory")


# --- post-review regressions -----------------------------------------------


## B1: a blocking issue must read as "blocking" to BC1.4's HUD, not as the string
## "2". The HUD does StringName(str(issue.get("severity", "advisory"))) == &"blocking".
func test_issue_severity_matches_the_hud_token() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var blocking := _evaluate(_one(_rect(10, -4, 10, 6)), PackedVector2Array(), parcel, {"roads": [_road_edge()]})
	var blocking_issue := _issue(blocking, BuildingLotPolicy.CODE_OVERLAPS_ROAD)
	check_eq(typeof(blocking_issue.get("severity", null)), TYPE_STRING_NAME, "severity is a StringName")
	check_eq(StringName(blocking_issue.get("severity", &"")), SEVERITY_BLOCKING, "a road block carries the blocking token")
	check_true(
		StringName(str(blocking_issue.get("severity", "advisory"))) == &"blocking",
		"the BC1.4 HUD's exact read agrees with the issue"
	)
	check_false(blocking_issue.has("severity_name"), "one severity field, not two")

	var advisory := _evaluate(
		_one(_rect(1, 18, 8, 4)),
		PackedVector2Array(),
		parcel,
		{"rules": {"setback_m": 3.0}}
	)
	var advisory_issue := _issue(advisory, BuildingLotPolicy.CODE_SETBACK_OVERHANG)
	check_eq(typeof(advisory_issue.get("severity", null)), TYPE_STRING_NAME, "advisory severity is a StringName too")
	check_eq(StringName(advisory_issue.get("severity", &"")), SEVERITY_ADVISORY, "the advisory token")
	check_true(
		StringName(str(advisory_issue.get("severity", "blocking"))) != &"blocking",
		"the HUD does not count an advisory as blocking"
	)


## B2: the road body applies to site work and the driveway, not only to shells. The
## site escape below is inside the 4 m apron reach, so only the road check can catch it.
func test_site_and_driveway_cannot_cover_the_road_body() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var shell := _one(_rect(10, 10, 10, 10))
	var roads := [_road_edge()]

	var site_on_road := _evaluate(shell, _rect(10, -2, 4, 2), parcel, {"roads": roads})
	var site_issue := _issue(site_on_road, BuildingLotPolicy.CODE_OVERLAPS_ROAD)
	check_false(site_issue.is_empty(), "site work covering asphalt is reported")
	check_eq(StringName(site_issue.get("severity", &"")), SEVERITY_BLOCKING, "the road body is a physical block")
	check_false(_has(site_on_road, BuildingLotPolicy.CODE_SITE_OUTSIDE_PARCEL), "the apron reach alone would have passed it")
	check_false(bool(site_on_road["ok"]), "so Apply is blocked")

	var driveway_on_road := _evaluate(
		shell,
		_rect(5, 5, 20, 20),
		parcel,
		{"roads": roads, "driveway": _rect(10, -2, 4, 7)}
	)
	check_true(_has(driveway_on_road, BuildingLotPolicy.CODE_OVERLAPS_ROAD), "a driveway covering asphalt is reported")
	check_false(_has(driveway_on_road, BuildingLotPolicy.CODE_DRIVEWAY_UNREACHABLE), "it still reaches the site and the road")
	check_false(bool(driveway_on_road["ok"]), "and it blocks")

	var curb_touch := _evaluate(
		shell,
		_rect(10, 0, 4, 5),
		parcel,
		{"roads": roads, "driveway": _rect(10, 0, 4, 5)}
	)
	check_false(_has(curb_touch, BuildingLotPolicy.CODE_OVERLAPS_ROAD), "touching the curb line is not covering the road")
	check_true(bool(curb_touch["strict_eligible"]), "so growth may take a site that ends at the curb")

	var neighbor_building := {"id": &"bld_front", "kind": &"building", "polygon": _rect(18, 1, 4, 4)}
	var driveway_under_neighbor := _evaluate(
		shell,
		_rect(5, 5, 20, 20),
		parcel,
		{"roads": roads, "driveway": _rect(18, 0, 4, 20), "neighbors": [neighbor_building]}
	)
	check_true(
		_has(driveway_under_neighbor, BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING),
		"a driveway under a neighbouring building is reported"
	)
	check_false(bool(driveway_under_neighbor["ok"]), "and it blocks")


## B3: a break in the fit loop hid the second wing's issue. Every shell is checked;
## each shell still reports at most one of outside_parcel and setback_overhang.
func test_every_shell_reports_its_own_lot_fit_issue() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var overhang := _rect(1, 18, 8, 4)
	var outside := _rect(45, 18, 8, 8)
	var rules := {"setback_m": 3.0}

	var first: Array[PackedVector2Array] = []
	first.append(overhang)
	first.append(outside)
	var first_result := _evaluate(first, PackedVector2Array(), parcel, {"rules": rules})
	check_true(_has(first_result, BuildingLotPolicy.CODE_SETBACK_OVERHANG), "the first wing crosses the setback")
	check_true(_has(first_result, BuildingLotPolicy.CODE_OUTSIDE_PARCEL), "the second wing outside the lot is not hidden")
	check_true(bool(first_result["ok"]), "both stay advisories")
	check_false(bool(first_result["can_apply"]), "so Apply waits for both acknowledgements")

	var second: Array[PackedVector2Array] = []
	second.append(outside)
	second.append(overhang)
	var second_result := _evaluate(second, PackedVector2Array(), parcel, {"rules": rules})
	check_true(_has(second_result, BuildingLotPolicy.CODE_OUTSIDE_PARCEL), "the outside wing is reported first")
	check_true(_has(second_result, BuildingLotPolicy.CODE_SETBACK_OVERHANG), "and the setback wing is still reported")


## B4: a road row with a null or text endpoint is skipped, not read as Vector2.ZERO.
## The probe lambda turns the pre-fix runtime error into a recorded failed assertion.
func test_malformed_road_rows_are_skipped() -> void:
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var malformed: Array = [
		{"segment_id": &"seg_null_a", "a": null, "b": Vector2(40, 0), "side": 1, "half_width": 5.0},
		{"segment_id": &"seg_null_b", "a": Vector2(0, 0), "b": null, "side": 1, "half_width": 5.0},
		{"segment_id": &"seg_text", "a": "oops", "b": Vector2(40, 0), "side": 1, "half_width": 5.0},
	]
	var box: Array = [null]
	var probe := func():
		box[0] = _evaluate(
			_one(_rect(10, 10, 10, 10)),
			PackedVector2Array(),
			parcel,
			{"roads": malformed.duplicate(true)}
		)
	probe.call()
	var outcome: Variant = box[0]
	check_true(outcome is Dictionary, "a malformed road row is skipped, not a runtime error")
	if not (outcome is Dictionary):
		return
	var result: Dictionary = outcome
	check_false(_has(result, BuildingLotPolicy.CODE_OVERLAPS_ROAD), "a null or text endpoint is not the origin")
	check_true(_has(result, BuildingLotPolicy.CODE_NO_SITE_ACCESS), "the snapshot has no usable edge, so access warns")
	check_true(bool(result["ok"]), "and the proposal still previews")

	var mixed := _evaluate(
		_one(_rect(10, 10, 10, 10)),
		PackedVector2Array(),
		parcel,
		{"roads": [_road_edge()] + malformed}
	)
	check_false(_has(mixed, BuildingLotPolicy.CODE_OVERLAPS_ROAD), "the valid row does not overlap the shell")
	check_false(_has(mixed, BuildingLotPolicy.CODE_NO_SITE_ACCESS), "and it still supplies access")
	check_true(bool(mixed["strict_eligible"]), "so the valid row is used and the proposal is clean")


## Integrator decision for item 6: the creator reaches the pure policy through
## ServiceLocator key &"lot_policy". The facade is stateless and delegates.
func test_service_facade_registers_under_lot_policy() -> void:
	var service := BuildingLotPolicy.LotPolicyService.new()
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var result := service.evaluate(_one(_rect(10, 10, 10, 10)), PackedVector2Array(), parcel)
	check_true(bool(result["ok"]), "the facade delegates evaluate()")
	check_true(service.zone_allows_use(int(ZoneParcel.Zone.RESIDENTIAL), &"residential"), "and the zone table")
	check_eq(StringName(service.make_issue(BuildingLotPolicy.CODE_ZONE_MISMATCH, &"blocking")["severity"]), &"blocking", "and make_issue()")
	var growth := service.evaluate_for_growth(
		_one(_rect(1, 1, 6, 6)),
		PackedVector2Array(),
		parcel,
		{"rules": {"setback_m": 3.0}, "acknowledged": [BuildingLotPolicy.CODE_SETBACK_OVERHANG]}
	)
	check_false(bool(growth["eligible"]), "growth ignores overrides through the facade")
	ServiceLocator.register(&"lot_policy", service)
	check_true(ServiceLocator.get_service(&"lot_policy") == service, "ParcelRoot can register it under &'lot_policy'")
	ServiceLocator.unregister(&"lot_policy", service)
	check_true(ServiceLocator.get_service(&"lot_policy") == null, "and unregister it")


## The real Zoning root owns the registration (CR-052). A reader that finds no key
## falls back to the static call, so a missing root is a degraded preview, not a crash;
## this test proves the root publishes the facade and drops only its own registration.
func test_the_zoning_root_registers_and_releases_lot_policy() -> void:
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	check_true(packed != null, "ParcelRoot.tscn loads")
	if packed == null:
		return
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var service: Object = ServiceLocator.get_service(ParcelRoot.LOT_POLICY_KEY)
	check_eq(ParcelRoot.LOT_POLICY_KEY, &"lot_policy", "the key the creator reads")
	check_true(service != null, "the zoning root registers the lot evaluator")
	check_true(service is BuildingLotPolicy.LotPolicyService, "as the stateless facade")
	var parcel := _parcel(_rect(0, 0, 40, 40))
	var result: Dictionary = service.evaluate(_one(_rect(10, 10, 10, 10)), PackedVector2Array(), parcel)
	check_true(bool(result["ok"]), "and the registered handle evaluates a clean shell")

	root.free()
	check_true(ServiceLocator.get_service(ParcelRoot.LOT_POLICY_KEY) == null, "the root drops its key when it leaves")

	# A newer registration under the same key must survive an earlier root's exit.
	var second := packed.instantiate()
	get_tree_root().add_child(second)
	var newer := BuildingLotPolicy.LotPolicyService.new()
	ServiceLocator.register(ParcelRoot.LOT_POLICY_KEY, newer)
	second.free()
	check_true(
		ServiceLocator.get_service(ParcelRoot.LOT_POLICY_KEY) == newer,
		"a departing root cannot erase a newer registration"
	)
	ServiceLocator.unregister(ParcelRoot.LOT_POLICY_KEY, newer)
