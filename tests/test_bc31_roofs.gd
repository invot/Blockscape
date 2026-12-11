extends "res://tests/TestCase.gd"
## BC3.1 — roof profiles, piece geometry, handles and trim.
##
## Every fixture is built from value data: no scene, no save, no treasury. The
## tests drive RoofPiecePlanner (the entry point BC4.1/BC4.2 will call) and check
## the measurements against hand-computed areas for a 10 x 6 m rectangle.
##
## Acceptance covered: every profile builds; a concave L is planned into convex
## pieces; curved profiles refuse a concave outline with alternatives; extreme
## handles clamp; no invalid triangles; the costable roof area is measured; trim
## points and material slots are stable.

const COS30 := 0.8660254037844386
const TAN30 := 0.5773502691896257
const TAN60 := 1.7320508075688772
const TAN20 := 0.3639702342662023
const TAN70 := 2.7474774194546225

var _ids_baseline: Dictionary = {}


func run_all() -> Dictionary:
	_ids_baseline = Ids.snapshot()
	var result: Dictionary = super()
	Ids.restore(_ids_baseline)
	return result


# --- fixtures ----------------------------------------------------------------


func _rect(width: float = 10.0, depth: float = 6.0) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0, 0),
		Vector2(width, 0),
		Vector2(width, depth),
		Vector2(0, depth),
	])


func _l_shape() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0, 0),
		Vector2(10, 0),
		Vector2(10, 4),
		Vector2(4, 4),
		Vector2(4, 10),
		Vector2(0, 10),
	])


func _circle(radius: float = 5.0, sides: int = 16) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in sides:
		var angle := TAU * float(i) / float(sides)
		points.append(Vector2(cos(angle), sin(angle)) * radius)
	return points


func _input(profile: StringName, outline: PackedVector2Array, handles: Dictionary = {}) -> Dictionary:
	return {"profile": profile, "outline": outline, "handles": handles}


func _build(profile: StringName, outline: PackedVector2Array, handles: Dictionary = {}) -> Dictionary:
	return RoofPiecePlanner.build(_input(profile, outline, handles))


func _has_issue(issues: Array, code: StringName) -> bool:
	return not _issue_of(issues, code).is_empty()


func _issue_of(issues: Array, code: StringName) -> Dictionary:
	for raw in issues:
		if raw is Dictionary and StringName((raw as Dictionary).get("code", &"")) == code:
			return raw
	return {}


func _trim_kinds(points: Array) -> Dictionary:
	var kinds := {}
	for raw in points:
		var point: Dictionary = raw
		kinds[StringName(point["kind"])] = true
	return kinds


# --- catalog and defaults ----------------------------------------------------


func test_catalog_has_every_profile() -> void:
	var ids := RoofProfileCatalog.PROFILE_IDS
	check_eq(ids.size(), 10, "ten profiles are catalogued")
	for expected in [
		&"gable", &"hip", &"dutch", &"mansard", &"gambrel",
		&"shed", &"flat", &"parapet", &"barrel", &"dome",
	]:
		check_true(ids.has(expected), "the catalog lists %s" % expected)
	var gable := RoofProfileCatalog.descriptor(&"gable")
	check_eq(StringName(gable["id"]), &"gable", "the gable descriptor keeps its id")
	check_eq(str(gable["label"]), "Gable", "the gable has a player label")
	check_true(bool(gable["needs_convex"]), "a gable needs a convex footprint")
	check_true(bool(gable["subdivides"]), "a gable may be subdivided")
	check_true(bool(gable["has_pitch"]), "a gable has a pitch control")
	check_false(bool(gable["has_parapet"]), "a gable has no parapet control")
	check_eq((gable["material_slots"] as Array).size(), 3, "three material slots")
	check_true((gable["trim"] as Array).has(&"fascia"), "the gable lists fascia trim")
	var flat := RoofProfileCatalog.descriptor(&"flat")
	check_false(bool(flat["has_pitch"]), "a flat roof has no pitch control")
	var parapet := RoofProfileCatalog.descriptor(&"parapet")
	check_true(bool(parapet["has_parapet"]), "a parapet has a parapet control")
	check_true((parapet["trim"] as Array).has(&"coping"), "a parapet lists coping trim")
	var dome := RoofProfileCatalog.descriptor(&"dome")
	check_eq(StringName(dome["pitch_role"]), &"curvature", "dome pitch controls curvature")
	check_false(bool(dome["subdivides"]), "a dome is never subdivided")
	check_eq(RoofProfileCatalog.control_specs(&"gable").size(), 2, "gable exposes pitch and overhang")
	check_eq(RoofProfileCatalog.control_specs(&"parapet").size(), 1, "parapet exposes its height only")
	check_true(RoofProfileCatalog.is_known("HIP"), "a legacy HIP name is known")
	check_false(RoofProfileCatalog.is_known("onion"), "an unknown name is refused")


func test_unconfigured_defaults_preserve_existing_roof() -> void:
	var empty := RoofPiecePlanner.plan({})
	check_false(bool(empty["ok"]), "an empty input is not buildable")
	check_eq(StringName(empty["profile"]), &"flat", "the default profile is flat")
	check_true(_has_issue(empty["issues"], RoofPiecePlanner.ISSUE_MISSING), "the missing outline is named")
	var handles: Dictionary = empty["handles"]
	check_almost(float(handles["pitch_deg"]), 30.0, 0.0001, "the default pitch is 30 degrees")
	check_almost(float(handles["overhang"]), 0.4, 0.0001, "the default overhang is 0.4 m")
	check_almost(float(handles["parapet_height"]), 0.9, 0.0001, "the default parapet is 0.9 m")

	var plain := RoofPiecePlanner.plan({"outline": _rect()})
	check_true(bool(plain["ok"]), "an outline with no profile is buildable")
	check_eq(StringName(plain["profile"]), &"flat", "an unconfigured outline stays flat")
	check_eq((plain["pieces"] as Array).size(), 1, "one piece is planned")
	var built := _build(&"flat", _rect())
	check_true(bool(built["ok"]), "the default flat roof builds")
	check_almost(float(built["quantities"]["costable_area_m2"]), 73.44, 0.05, "the flat area includes the 0.4 m eave")

	var legacy := RoofPiecePlanner.legacy_record("PARAPET", _rect())
	check_eq(StringName(legacy["profile"]), &"parapet", "PARAPET maps to the parapet profile")
	check_almost(float(legacy["handles"]["parapet_height"]), 0.9, 0.0001, "the legacy parapet keeps 0.9 m")
	var hip := RoofPiecePlanner.legacy_record("HIP", _rect())
	check_eq(StringName(hip["profile"]), &"hip", "HIP maps to the hip profile")
	var unknown := RoofPiecePlanner.plan({"profile": &"onion", "outline": _rect()})
	check_true(bool(unknown["ok"]), "an unknown profile still builds")
	check_eq(StringName(unknown["profile"]), &"flat", "an unknown profile falls back to flat")
	check_true(_has_issue(unknown["issues"], RoofPiecePlanner.ISSUE_UNKNOWN_PROFILE), "the fallback is explained")

	var clockwise := PackedVector2Array([Vector2(0, 0), Vector2(0, 6), Vector2(10, 6), Vector2(10, 0)])
	var normalized := RoofPiecePlanner.plan({"outline": clockwise})
	check_true(bool(normalized["ok"]), "a clockwise outline is accepted")
	check_almost(float(normalized["pieces"][0]["projected_area_m2"]), 60.0, 0.001, "winding does not change the area")


func test_handle_clamping_extremes() -> void:
	var low := RoofProfileCatalog.clamp_handles(&"gable", {
		"pitch": -12.0, "overhang": -3.0, "parapet_height": -1.0,
	})
	check_almost(float(low["pitch_deg"]), 0.0, 0.0001, "a negative pitch clamps to 0")
	check_almost(float(low["overhang"]), 0.0, 0.0001, "a negative overhang clamps to 0")
	check_almost(float(low["parapet_height"]), 0.3, 0.0001, "a negative parapet clamps to 0.3")
	var high := RoofProfileCatalog.clamp_handles(&"gable", {
		"pitch_deg": 99.0, "overhang": 9.0, "parapet_height": 9.0,
	})
	check_almost(float(high["pitch_deg"]), 60.0, 0.0001, "a high pitch clamps to 60")
	check_almost(float(high["overhang"]), 2.0, 0.0001, "a high overhang clamps to 2 m")
	check_almost(float(high["parapet_height"]), 1.8, 0.0001, "a high parapet clamps to 1.8 m")
	var broken := RoofProfileCatalog.clamp_handles(&"gable", {
		"pitch_deg": NAN, "overhang": INF, "parapet_height": "tall",
	})
	check_almost(float(broken["pitch_deg"]), 30.0, 0.0001, "NaN pitch falls back to the default")
	check_almost(float(broken["overhang"]), 0.4, 0.0001, "infinite overhang falls back to the default")
	check_almost(float(broken["parapet_height"]), 0.9, 0.0001, "a non-number parapet falls back to the default")
	var alias := RoofProfileCatalog.clamp_handles(&"hip", {"pitch": 45.0})
	check_almost(float(alias["pitch_deg"]), 45.0, 0.0001, "pitch is accepted as an alias")


# --- every profile -----------------------------------------------------------


func test_every_profile_builds_a_valid_surface() -> void:
	for profile in RoofProfileCatalog.PROFILE_IDS:
		var built := _build(profile, _rect())
		check_true(bool(built["ok"]), "%s builds" % profile)
		var quantities: Dictionary = built["quantities"]
		check_true(int(quantities["triangle_count"]) > 0, "%s emits triangles" % profile)
		check_eq(int(quantities["bad_triangle_count"]), 0, "%s emits no invalid triangle" % profile)
		check_true(int(quantities["trim_point_count"]) > 0, "%s emits trim points" % profile)
		check_true(float(quantities["costable_area_m2"]) > 0.0, "%s has a costable area" % profile)
		check_true(is_finite(float(quantities["costable_area_m2"])), "%s area is finite" % profile)
		check_true(is_finite(float(quantities["max_height_m"])), "%s height is finite" % profile)
		var mesh: ArrayMesh = built["mesh"]
		check_true(mesh.get_surface_count() > 0, "%s commits at least one surface" % profile)
		if profile in [&"gable", &"hip", &"dutch", &"mansard", &"gambrel", &"shed", &"barrel", &"dome"]:
			check_true(float(quantities["slope_factor"]) >= 1.0, "%s is not flatter than its footprint" % profile)


func test_gable_measurements() -> void:
	var built := _build(&"gable", _rect())
	check_true(bool(built["ok"]), "the gable builds")
	var quantities: Dictionary = built["quantities"]
	var expanded_area := 10.8 * 6.8
	check_almost(float(quantities["roof_surface_area_m2"]), expanded_area / COS30, 0.05, "the gable slope area")
	check_almost(float(quantities["ridge_length_m"]), 10.8, 0.001, "the ridge spans the long axis")
	check_almost(float(quantities["eave_length_m"]), 21.6, 0.001, "both long eaves are measured")
	check_almost(float(quantities["end_area_m2"]), 2.0 * 0.5 * 6.8 * 3.4 * TAN30, 0.05, "both gable ends are closed")
	check_almost(float(quantities["max_height_m"]), 0.02 + 3.4 * TAN30, 0.01, "the ridge height")
	check_almost(float(quantities["slope_factor"]), expanded_area / (60.0 * COS30), 0.01, "the slope factor")
	check_almost(float(quantities["costable_area_m2"]), float(quantities["roof_surface_area_m2"]), 0.0001, "costable area is the roof surface")
	var kinds := _trim_kinds(built["trim_points"])
	for kind in [&"fascia", &"soffit", &"gutter", &"downspout", &"ridge", &"rake"]:
		check_true(kinds.has(kind), "the gable has %s trim points" % kind)


func test_roof_surface_is_visible_from_above() -> void:
	var probe := RoofSurfaceSet.new()
	probe.add_triangle(Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3.UP, &"roof")
	var probe_mesh := probe.commit({})
	var probe_arrays := probe_mesh.surface_get_arrays(0)
	var probe_vertices: PackedVector3Array = probe_arrays[Mesh.ARRAY_VERTEX]
	var probe_indices: PackedInt32Array = probe_arrays[Mesh.ARRAY_INDEX]
	check_true(Geom2D.faces_up(probe_vertices[probe_indices[0]], probe_vertices[probe_indices[1]], probe_vertices[probe_indices[2]]),
		"the roof accumulator stores an up-facing triangle")

	for profile in [&"hip", &"shed"]:
		var roof_material := StandardMaterial3D.new()
		var trim_material := StandardMaterial3D.new()
		var built := RoofPiecePlanner.build(_input(profile, _rect()), {
			&"roof": roof_material,
			&"trim": trim_material,
			&"gutter": trim_material,
		})
		var mesh: ArrayMesh = built["mesh"]
		var found := false
		for surface in mesh.get_surface_count():
			if mesh.surface_get_material(surface) != roof_material:
				continue
			found = true
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for i in range(0, indices.size() - 2, 3):
				check_true(Geom2D.faces_up(vertices[indices[i]], vertices[indices[i + 1]], vertices[indices[i + 2]]),
					"every %s roof triangle faces up" % profile)
		check_true(found, "the %s roof material surface exists" % profile)


func test_hip_measurements() -> void:
	var built := _build(&"hip", _rect())
	check_true(bool(built["ok"]), "the hip builds")
	var quantities: Dictionary = built["quantities"]
	var expanded_area := 10.8 * 6.8
	check_almost(float(quantities["roof_surface_area_m2"]), expanded_area / COS30, 0.05, "the hip ring area")
	check_almost(float(quantities["hip_length_m"]), 2.0 * (10.8 + 6.8), 0.001, "the hip eave perimeter")
	check_almost(float(quantities["cap_area_m2"]), 0.0, 0.001, "a rectangle hip has no flat cap")
	check_almost(float(quantities["max_height_m"]), 0.02 + 3.4 * TAN30, 0.01, "the hip ridge height")
	check_eq(int(quantities["bad_triangle_count"]), 0, "the hip has no invalid triangle")


func test_shed_measurements() -> void:
	var built := _build(&"shed", _rect())
	check_true(bool(built["ok"]), "the shed builds")
	var quantities: Dictionary = built["quantities"]
	check_almost(float(quantities["roof_surface_area_m2"]), 10.8 * 6.8 / COS30, 0.05, "the shed plane area")
	check_almost(float(quantities["eave_length_m"]), 10.8, 0.001, "only the low eave is measured")
	check_almost(float(quantities["gutter_length_m"]), 10.8, 0.001, "the gutter follows the low eave")
	check_almost(float(quantities["max_height_m"]), 0.02 + 6.8 * TAN30, 0.01, "the shed rises across the short axis")
	check_almost(float(quantities["ridge_length_m"]), 0.0, 0.001, "a shed has no ridge line")


func test_dutch_ridge_is_shorter() -> void:
	var built := _build(&"dutch", _rect())
	check_true(bool(built["ok"]), "the Dutch roof builds")
	var quantities: Dictionary = built["quantities"]
	var expected_ridge := 10.8 - 2.0 * clampf(10.8 * 0.28, 0.3, 3.4 * 1.2)
	check_almost(float(quantities["ridge_length_m"]), expected_ridge, 0.02, "the half-hip shortens the ridge")
	check_true(float(quantities["end_area_m2"]) > 0.0, "the half-hip ends are closed")
	check_true(float(quantities["roof_surface_area_m2"]) < 84.8, "the clipped slopes are smaller than a gable")
	check_true(float(quantities["roof_surface_area_m2"]) > 60.0, "the half-hip still covers the footprint")
	check_eq(int(quantities["bad_triangle_count"]), 0, "the Dutch roof has no invalid triangle")


func test_mansard_and_gambrel_have_two_stages() -> void:
	var mansard := _build(&"mansard", _rect())
	check_true(bool(mansard["ok"]), "the mansard builds")
	var mansard_q: Dictionary = mansard["quantities"]
	var expected_mansard := 0.02 + 1.2 * TAN70 + 2.2 * TAN20
	check_almost(float(mansard_q["max_height_m"]), expected_mansard, 0.02, "the mansard has a steep band and a shallow cap")
	check_true(float(mansard_q["roof_surface_area_m2"]) > 84.8, "the mansard is larger than a hip")
	check_eq(int(mansard_q["bad_triangle_count"]), 0, "the mansard has no invalid triangle")

	var gambrel := _build(&"gambrel", _rect())
	check_true(bool(gambrel["ok"]), "the gambrel builds")
	var gambrel_q: Dictionary = gambrel["quantities"]
	var break_inset := clampf(3.4 * 0.35, 0.4, 3.4 * 0.6)
	var expected_gambrel := 0.02 + break_inset * TAN60 + (3.4 - break_inset) * TAN30
	check_almost(float(gambrel_q["max_height_m"]), expected_gambrel, 0.02, "the gambrel has a break line")
	check_true(float(gambrel_q["roof_surface_area_m2"]) > 84.8, "the gambrel is larger than a gable")
	check_true(float(gambrel_q["end_area_m2"]) > 0.0, "the gambrel gable ends are closed")
	check_eq(int(gambrel_q["bad_triangle_count"]), 0, "the gambrel has no invalid triangle")


func test_parapet_builds_walls_and_coping() -> void:
	var built := _build(&"parapet", _rect(), {"parapet_height": 1.8})
	check_true(bool(built["ok"]), "the parapet builds")
	var quantities: Dictionary = built["quantities"]
	check_almost(float(quantities["roof_surface_area_m2"]), 60.0, 0.001, "a parapet roof has no eave overhang")
	check_almost(float(quantities["parapet_length_m"]), 32.0, 0.001, "the parapet follows the outline")
	check_almost(float(quantities["coping_length_m"]), 32.0, 0.001, "the coping follows the parapet")
	check_almost(float(quantities["max_height_m"]), 0.02 + 1.8 + 0.06, 0.01, "the coping tops the parapet")
	check_true(_trim_kinds(built["trim_points"]).has(&"coping"), "the parapet has coping trim points")
	check_eq(int(quantities["bad_triangle_count"]), 0, "the parapet has no invalid triangle")


func test_barrel_has_crown_and_end_caps() -> void:
	var built := _build(&"barrel", _rect())
	check_true(bool(built["ok"]), "the barrel builds")
	var quantities: Dictionary = built["quantities"]
	check_almost(float(quantities["crown_length_m"]), 10.8, 0.001, "the crown spans the long axis")
	check_almost(float(quantities["max_height_m"]), 0.02 + 3.4 * 0.5, 0.01, "the barrel rise")
	check_true(float(quantities["roof_surface_area_m2"]) > 73.44, "the vault is longer than its footprint")
	check_true(float(quantities["roof_surface_area_m2"]) < 120.0, "the vault stays a low barrel")
	check_true(float(quantities["end_area_m2"]) > 0.0, "both barrel ends are closed")
	check_eq(int(quantities["bad_triangle_count"]), 0, "the barrel has no invalid triangle")


func test_dome_has_an_apex() -> void:
	var built := _build(&"dome", _circle())
	check_true(bool(built["ok"]), "the dome builds")
	var quantities: Dictionary = built["quantities"]
	var max_radius := 5.0 + 0.4 / cos(PI / 16.0)
	check_almost(float(quantities["max_height_m"]), 0.02 + max_radius * 0.5, 0.02, "the dome apex height")
	check_true(float(quantities["roof_surface_area_m2"]) > 76.0, "the dome is larger than its footprint")
	check_true(float(quantities["roof_surface_area_m2"]) < 200.0, "the dome stays a shallow shell")
	check_true(_trim_kinds(built["trim_points"]).has(&"ridge"), "the dome has an apex trim point")
	check_eq(int(quantities["bad_triangle_count"]), 0, "the dome has no invalid triangle")


# --- concavity and applicability ---------------------------------------------


func test_concave_l_is_planned_into_pieces() -> void:
	var planned := RoofPiecePlanner.plan(_input(&"gable", _l_shape()))
	check_true(bool(planned["ok"]), "a concave L is planned, not refused")
	check_true(bool(planned["concave"]), "the plan reports concavity")
	check_true(bool(planned["subdivided"]), "the plan reports subdivision")
	check_eq((planned["pieces"] as Array).size(), 2, "the L becomes two rectangles")
	check_true(_has_issue(planned["issues"], RoofPiecePlanner.ISSUE_SUBDIVIDED), "the split is explained")
	var split_issue := _issue_of(planned["issues"], RoofPiecePlanner.ISSUE_SUBDIVIDED)
	check_true(bool(split_issue["can_subdivide"]), "the split issue offers subdivision")
	var total_area := 0.0
	for raw in planned["pieces"] as Array:
		var piece: Dictionary = raw
		total_area += float(piece["projected_area_m2"])
		check_eq(StringName(piece["source_id"]), StringName(planned["pieces"][0]["source_id"]), "pieces share their source id")
	check_almost(total_area, 64.0, 0.001, "the pieces cover the L exactly")
	var built := RoofPiecePlanner.build(_input(&"gable", _l_shape()))
	check_true(bool(built["ok"]), "the split L builds")
	check_eq((built["piece_results"] as Array).size(), 2, "two piece results are returned")
	check_eq(int(built["quantities"]["bad_triangle_count"]), 0, "the split L has no invalid triangle")
	check_true(float(built["quantities"]["costable_area_m2"]) > 64.0, "the split L has a costable area")


func test_concave_l_supports_flat_and_shed() -> void:
	for profile in [&"flat", &"shed"]:
		var planned := RoofPiecePlanner.plan(_input(profile, _l_shape()))
		check_true(bool(planned["ok"]), "%s accepts a concave outline" % profile)
		check_true(bool(planned["concave"]), "%s reports concavity" % profile)
		check_false(bool(planned["subdivided"]), "%s needs no subdivision" % profile)
		check_eq((planned["pieces"] as Array).size(), 1, "%s stays one piece" % profile)
		var built := RoofPiecePlanner.build(_input(profile, _l_shape()))
		check_true(bool(built["ok"]), "%s builds on the L" % profile)
		check_eq(int(built["quantities"]["bad_triangle_count"]), 0, "%s has no invalid triangle on the L" % profile)


func test_curved_profiles_refuse_concave_with_alternatives() -> void:
	for profile in [&"dome", &"barrel"]:
		var planned := RoofPiecePlanner.plan(_input(profile, _l_shape()))
		check_false(bool(planned["ok"]), "%s refuses a concave outline" % profile)
		check_true(bool(planned["blocking"]), "%s reports a blocking issue" % profile)
		check_eq((planned["pieces"] as Array).size(), 0, "%s plans no piece" % profile)
		var issue := _issue_of(planned["issues"], RoofPiecePlanner.ISSUE_NEEDS_CONVEX)
		check_false(issue.is_empty(), "%s names the convex requirement" % profile)
		check_true((issue["alternatives"] as Array).has(&"flat"), "%s offers flat" % profile)
		check_true((issue["alternatives"] as Array).has(&"shed"), "%s offers shed" % profile)
		check_false(bool(issue["can_subdivide"]), "%s does not offer subdivision" % profile)
		var built := RoofPiecePlanner.build(_input(profile, _l_shape()))
		check_false(bool(built["ok"]), "%s build is refused" % profile)
		check_eq((built["mesh"] as ArrayMesh).get_surface_count(), 0, "%s commits no surface" % profile)
		check_eq(int(built["quantities"]["triangle_count"]), 0, "%s emits no triangle" % profile)


func test_invalid_outline_is_not_reported_as_missing() -> void:
	var bow_tie := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 10), Vector2(10, 0), Vector2(0, 10),
	])
	var planned := RoofPiecePlanner.plan({"profile": &"gable", "outline": bow_tie})
	check_false(bool(planned["ok"]), "a bow-tie is refused")
	check_true(_has_issue(planned["issues"], RoofPiecePlanner.ISSUE_INVALID), "the bow-tie is named invalid")
	check_false(_has_issue(planned["issues"], RoofPiecePlanner.ISSUE_MISSING), "the bow-tie is not called missing")
	var nan_outline := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(NAN, 6), Vector2(0, 6),
	])
	var nan_plan := RoofPiecePlanner.plan({"profile": &"gable", "outline": nan_outline})
	check_true(_has_issue(nan_plan["issues"], RoofPiecePlanner.ISSUE_INVALID), "a NaN point is named invalid")
	var missing := RoofPiecePlanner.plan({"profile": &"gable"})
	check_true(_has_issue(missing["issues"], RoofPiecePlanner.ISSUE_MISSING), "no outline is named missing")
	var bad_segment := RoofPiecePlanner.plan({
		"profile": &"gable",
		"segment": {"a": Vector2.ZERO, "b": Vector2.ZERO, "width": 4.0},
	})
	check_true(_has_issue(bad_segment["issues"], RoofPiecePlanner.ISSUE_INVALID), "a degenerate segment is named invalid")


func test_open_ends_are_reported() -> void:
	var hexagon := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(12, 3),
		Vector2(10, 6), Vector2(0, 6), Vector2(-2, 3),
	])
	var gable := _build(&"gable", hexagon)
	check_true(bool(gable["ok"]), "the hexagon gable builds")
	check_true(_has_issue(gable["issues"], RoofPieceGeometry.ISSUE_OPEN_END), "the open gable end is reported")
	var issue := _issue_of(gable["issues"], RoofPieceGeometry.ISSUE_OPEN_END)
	check_true((issue["alternatives"] as Array).has(&"hip"), "the open end offers a hip")
	check_true((issue["alternatives"] as Array).has(&"flat"), "the open end offers flat")
	var rectangle := _build(&"gable", _rect())
	check_false(_has_issue(rectangle["issues"], RoofPieceGeometry.ISSUE_OPEN_END), "a rectangle gable has closed ends")
	var barrel := _build(&"barrel", hexagon)
	check_true(bool(barrel["ok"]), "the hexagon barrel builds")
	check_true(_has_issue(barrel["issues"], RoofPieceGeometry.ISSUE_OPEN_END), "the open barrel end is reported")


func test_segment_input_becomes_a_roof() -> void:
	var planned := RoofPiecePlanner.plan({
		"profile": &"hip",
		"segment": {"a": Vector2(0, 0), "b": Vector2(8, 0), "width": 4.0},
	})
	check_true(bool(planned["ok"]), "a segment is accepted")
	check_almost(float(planned["pieces"][0]["projected_area_m2"]), 32.0, 0.001, "the segment becomes an 8 x 4 rectangle")
	var built := RoofPiecePlanner.build({
		"profile": &"hip",
		"segment": {"a": Vector2(0, 0), "b": Vector2(8, 0), "width": 4.0},
	})
	check_true(bool(built["ok"]), "the segment roof builds")
	check_eq(int(built["quantities"]["bad_triangle_count"]), 0, "the segment roof has no invalid triangle")
	var too_short := RoofPiecePlanner.plan({
		"profile": &"hip",
		"segment": {"a": Vector2(0, 0), "b": Vector2(0.1, 0), "width": 4.0},
	})
	check_false(bool(too_short["ok"]), "a degenerate segment is refused")


func test_multi_piece_roof_builds_each_profile() -> void:
	var records: Array = [
		RoofPiecePlanner.record(&"hip", _rect(), {}, &"roof_main"),
		RoofPiecePlanner.record(&"shed", _rect(8.0, 3.0), {}, &"roof_wing"),
	]
	records[1]["base_y"] = 3.0
	var built := RoofPiecePlanner.build_many(records)
	check_true(bool(built["ok"]), "a two-piece roof builds")
	check_eq((built["piece_results"] as Array).size(), 2, "both pieces are built")
	check_eq(int(built["quantities"]["piece_count"]), 2, "the quantity count sees both pieces")
	check_true((built["mesh"] as ArrayMesh).get_surface_count() >= 2, "the merged mesh has roof and trim surfaces")
	check_true(float(built["quantities"]["costable_area_m2"]) > 84.8, "the two-piece area is the sum")
	var ids: Array[StringName] = []
	for raw in built["trim_points"] as Array:
		ids.append(StringName((raw as Dictionary)["piece_id"]))
	check_true(ids.has(&"roof_main"), "the main piece contributes trim points")
	check_true(ids.has(&"roof_wing"), "the wing contributes trim points")


# --- trim, slots, determinism ------------------------------------------------


func test_trim_points_are_stable_and_finite() -> void:
	var first := _build(&"gable", _rect())
	var second := _build(&"gable", _rect())
	var first_points: Array = first["trim_points"]
	var second_points: Array = second["trim_points"]
	check_eq(first_points.size(), second_points.size(), "the same input gives the same trim count")
	var seen: Dictionary = {}
	for index in first_points.size():
		var point: Dictionary = first_points[index]
		var other: Dictionary = second_points[index]
		check_eq(StringName(point["id"]), StringName(other["id"]), "trim ids are deterministic")
		check_false(seen.has(point["id"]), "trim ids are unique")
		seen[point["id"]] = true
		check_true((point["position"] as Vector3).is_finite(), "the trim position is finite")
		check_almost((point["normal"] as Vector3).length(), 1.0, 0.001, "the trim normal is unit length")
		check_almost((point["tangent"] as Vector3).length(), 1.0, 0.001, "the trim tangent is unit length")


func test_material_slots_resolve() -> void:
	var built := RoofPiecePlanner.build({
		"profile": &"gable",
		"outline": _rect(),
		"slots": {"roof": &"brick", "trim": &"timber", "gutter": &"concrete"},
	})
	check_true(bool(built["ok"]), "the slotted roof builds")
	var resolved: Dictionary = built["resolved_slots"]
	check_eq(StringName(resolved["roof"]), &"brick", "the roof slot resolves")
	check_eq(StringName(resolved["trim"]), &"timber", "the trim slot resolves")
	check_eq(StringName(resolved["gutter"]), &"concrete", "the gutter slot resolves")
	check_eq((built["mesh"] as ArrayMesh).get_surface_count(), 3, "one surface per used material")
	var defaults := _build(&"gable", _rect())
	var default_slots: Dictionary = defaults["resolved_slots"]
	check_eq(StringName(default_slots["roof"]), &"roof", "the default roof material")
	check_eq(StringName(default_slots["trim"]), &"trim", "the default trim material")
	check_eq(StringName(default_slots["gutter"]), &"trim", "the default gutter material")


func test_deterministic_quantities() -> void:
	var first := _build(&"hip", _rect())
	var second := _build(&"hip", _rect())
	check_eq(hash_of(first["quantities"]), hash_of(second["quantities"]), "the measurements are deterministic")
	check_eq(hash_of(first["trim_points"]), hash_of(second["trim_points"]), "the trim points are deterministic")


func test_origin_offsets_the_mesh_and_keeps_quantities() -> void:
	var input := _input(&"hip", _rect())
	var reference := RoofPiecePlanner.build(input)
	var surfaces := RoofSurfaceSet.new()
	var shifted := RoofPiecePlanner.append_to(input, surfaces, Vector2(5, 3))
	check_true(bool(shifted["ok"]), "append_to builds")
	check_almost(float(shifted["quantities"]["roof_surface_area_m2"]),
		float(reference["quantities"]["roof_surface_area_m2"]), 0.0001, "the origin does not change the area")
	check_almost(float(shifted["quantities"]["max_height_m"]),
		float(reference["quantities"]["max_height_m"]), 0.0001, "the origin does not change the height")
	var before: Vector3 = (reference["trim_points"][0] as Dictionary)["position"]
	var after: Vector3 = (shifted["trim_points"][0] as Dictionary)["position"]
	check_almost(after.x, before.x - 5.0, 0.0001, "the origin shifts x")
	check_almost(after.z, before.z - 3.0, 0.0001, "the origin shifts z")
	check_almost(after.y, before.y, 0.0001, "the origin keeps the height")
	var mesh := surfaces.commit(BuildingMaterials.all())
	check_true(mesh.get_surface_count() > 0, "the caller-owned surface set is reusable")


# --- extreme handles ---------------------------------------------------------


func test_extreme_handles_do_not_make_invalid_triangles() -> void:
	var cases: Array = [
		{"profile": &"gable", "handles": {"pitch_deg": 0.0}},
		{"profile": &"gable", "handles": {"pitch_deg": 60.0}},
		{"profile": &"gable", "handles": {"overhang": 0.0}},
		{"profile": &"gable", "handles": {"overhang": 2.0}},
		{"profile": &"hip", "handles": {"pitch_deg": 0.0}},
		{"profile": &"hip", "handles": {"pitch_deg": 60.0, "overhang": 2.0}},
		{"profile": &"shed", "handles": {"pitch_deg": 0.0}},
		{"profile": &"shed", "handles": {"pitch_deg": 60.0}},
		{"profile": &"dutch", "handles": {"pitch_deg": 0.0}},
		{"profile": &"barrel", "handles": {"pitch_deg": 0.0}},
		{"profile": &"dome", "handles": {"pitch_deg": 0.0}},
		{"profile": &"parapet", "handles": {"parapet_height": 0.3}},
		{"profile": &"parapet", "handles": {"parapet_height": 1.8}},
	]
	for row in cases:
		var case_row: Dictionary = row
		var built := _build(StringName(case_row["profile"]), _rect(), case_row["handles"])
		check_true(bool(built["ok"]), "%s builds at the handle extreme" % case_row["profile"])
		check_eq(int(built["quantities"]["bad_triangle_count"]), 0,
			"%s has no invalid triangle at the handle extreme" % case_row["profile"])
	var tiny := _build(&"gable", _rect(1.0, 1.0), {"overhang": 2.0, "pitch_deg": 60.0})
	check_true(bool(tiny["ok"]), "a small footprint with a large overhang builds")
	check_eq(int(tiny["quantities"]["bad_triangle_count"]), 0, "the small footprint has no invalid triangle")


# --- review regressions: the exact outline, or a blocked profile -------------


func _chevron() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0, 0), Vector2(12, 0), Vector2(12, 6), Vector2(8, 2), Vector2(0, 6),
	])


func _comb() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0, 0), Vector2(12, 0), Vector2(12, 6), Vector2(9, 2),
		Vector2(6, 6), Vector2(3, 2), Vector2(0, 6),
	])


## A slanted concave outline has no exact rectangular split. It must be refused
## with flat/shed offered, never roofed by its bounding rectangle (review D3).
func test_a_slanted_concave_outline_is_refused_not_boxed() -> void:
	for outline_value in [_chevron(), _comb()]:
		var outline: PackedVector2Array = outline_value
		var area := absf(Geom2D.signed_area(Geom2D.to_ccw(outline)))
		for profile in [&"gable", &"hip", &"dutch", &"mansard", &"gambrel"]:
			var planned := RoofPiecePlanner.plan(_input(profile, outline))
			check_false(bool(planned["ok"]), "%s refuses a slanted concave outline" % profile)
			check_true(bool(planned["blocking"]), "%s reports the refusal" % profile)
			check_eq((planned["pieces"] as Array).size(), 0, "%s plans no piece" % profile)
			check_false(bool(planned["subdivided"]), "%s does not claim a split" % profile)
			var issue := _issue_of(planned["issues"], RoofPiecePlanner.ISSUE_NOT_RECTILINEAR)
			check_false(issue.is_empty(), "%s names the square-corner requirement" % profile)
			check_true((issue["alternatives"] as Array).has(&"flat"), "%s offers flat" % profile)
			check_true((issue["alternatives"] as Array).has(&"shed"), "%s offers shed" % profile)
			check_false(bool(issue["can_subdivide"]), "%s offers no repeated split" % profile)
		var blocked := RoofPiecePlanner.build(_input(&"gable", outline))
		check_false(bool(blocked["ok"]), "the blocked gable commits nothing")
		check_eq((blocked["mesh"] as ArrayMesh).get_surface_count(), 0, "no surface covers the notch")
		check_eq(int(blocked["quantities"]["triangle_count"]), 0, "no triangle is emitted")
		for profile in [&"flat", &"shed"]:
			var built := RoofPiecePlanner.build(_input(profile, outline))
			check_true(bool(built["ok"]), "%s keeps the submitted outline" % profile)
			check_almost(float(built["quantities"]["projected_area_m2"]), area, 0.001,
				"%s measures the exact outline, not its bounding box" % profile)
			check_false(bool(built["subdivided"]), "%s reports one piece" % profile)


## The dome's outer ring is the eave line on any outline (review D4). On the
## trapezoid the old shell started 2.27 m above the eave at the short-edge corners.
func test_dome_shell_meets_the_eave_on_an_asymmetric_outline() -> void:
	var trapezoid := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(8, 5), Vector2(2, 5),
	])
	var roof_material := StandardMaterial3D.new()
	var built := RoofPiecePlanner.build(_input(&"dome", trapezoid), {
		&"roof": roof_material,
		&"trim": StandardMaterial3D.new(),
		&"gutter": StandardMaterial3D.new(),
	})
	check_true(bool(built["ok"]), "the dome builds on a trapezoid")
	check_eq(int(built["quantities"]["bad_triangle_count"]), 0, "the trapezoid dome has no invalid triangle")
	var mesh: ArrayMesh = built["mesh"]
	var roof_vertices := PackedVector3Array()
	for surface in mesh.get_surface_count():
		if mesh.surface_get_material(surface) == roof_material:
			var arrays := mesh.surface_get_arrays(surface)
			roof_vertices = arrays[Mesh.ARRAY_VERTEX]
	check_true(not roof_vertices.is_empty(), "the dome has a roof surface")
	if roof_vertices.is_empty():
		return
	var lowest := INF
	for vertex in roof_vertices:
		lowest = minf(lowest, vertex.y)
	check_almost(lowest, RoofPieceGeometry.ROOF_LIFT, 0.002, "the lowest shell vertex sits on the eave")
	var centre := Vector2(5.0, 2.5)
	for corner in trapezoid:
		var direction := (corner - centre).normalized()
		var best := Vector3.ZERO
		var reach := -INF
		for vertex in roof_vertices:
			var projection := Vector2(vertex.x, vertex.z).dot(direction)
			if projection > reach + 0.000001:
				reach = projection
				best = vertex
		check_almost(best.y, RoofPieceGeometry.ROOF_LIFT, 0.002,
			"the shell meets the eave at the corner %s" % str(corner))
