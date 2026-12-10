extends "res://tests/TestCase.gd"
## BC3.5 — complex massing: arc handles, split levels, access anchors, per-story
## height and linked story stacks.
##
## Fixtures cover a positive and a negative bulge, pathological chords, 0.2 m
## split-level transitions, a 20-story linked stack with an 8 m lobby, inserting
## a floor, and detaching one story without moving its siblings. The history test
## drives a real ExteriorDraft and ExteriorDraftHistory with the returned intents
## inside one gesture, then checks the exact base snapshot after undo and redo.

const SEVERITY_BLOCKING := &"blocking"
const SEVERITY_ADVISORY := &"advisory"


# --- fixtures ----------------------------------------------------------------


func _rows(count: int, height: float = 3.0) -> Array:
	var rows: Array = []
	for index in count:
		rows.append({"story_id": StringName("story_%02d" % (index + 1)), "height": height})
	return rows


## Nineteen stories: an 8 m lobby and eighteen linked stories at 3 m. The first
## upper story's id names the stack.
func _linked_rows() -> Array:
	var rows: Array = [{"story_id": &"story_lobby", "height": 8.0}]
	for index in 18:
		rows.append({
			"story_id": StringName("story_%02d" % (index + 2)),
			"height": 3.0,
			"stack_id": &"story_02",
		})
	return rows


func _linked_plan() -> Dictionary:
	return MassingPlan.from_stories(_linked_rows())["plan"]


func _empty_story(story_id: StringName = &"story_01") -> Dictionary:
	return {
		"story_id": story_id,
		"height": 3.0,
		"blocks": [],
		"components": [],
		"features": {},
	}


func _run_for(runs: Array, source_id: StringName) -> Dictionary:
	for raw in runs:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("source_id", ""))) == source_id:
			return (raw as Dictionary).duplicate(true)
	return {}


func _issue_codes(issues: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in issues:
		if raw is Dictionary:
			out.append(StringName(str((raw as Dictionary).get("code", ""))))
	return out


func _has_code(issues: Array, code: StringName) -> bool:
	return _issue_codes(issues).has(code)


func _story_height(plan: Dictionary, story_id: StringName) -> float:
	return float(MassingPlan.stories_of(plan)[MassingStack.find_index(MassingPlan.stories_of(plan), story_id)]["height"])


func _level(plan: Dictionary, story_id: StringName) -> Dictionary:
	for raw in MassingPlan.base_elevations(plan):
		if StringName(str((raw as Dictionary)["story_id"])) == story_id:
			return raw as Dictionary
	return {}


# --- catalog -----------------------------------------------------------------


func test_catalog_adds_six_structure_tools() -> void:
	var rows := MassingCatalog.catalog_rows()
	check_eq(rows.size(), 6, "six massing tools extend the Structure tab")
	check_eq(StringName(str(rows[0]["id"])), MassingCatalog.TOOL_ARC, "arc is first")
	check_eq(StringName(str(rows[5]["id"])), MassingCatalog.TOOL_STACK_DETACH, "detach is last")
	var normalized := CreatorCatalog.entries_for({"structure": rows}, &"structure")
	check_eq(normalized.size(), 6, "the rows normalize as Structure catalog entries")
	check_eq(str(normalized[0]["label"]), "Arc wall", "the arc row has its player label")
	for row in rows:
		check_eq(str(row["tab"]), "structure", "%s belongs to Structure" % str(row["id"]))
		check_true((row["targets"] as Array).size() > 0, "%s names its targets" % str(row["id"]))
		check_true(not (row["preview"] as Dictionary).is_empty(), "%s has preview data" % str(row["id"]))
		for raw_control in row["controls"] as Array:
			var control: Dictionary = raw_control
			check_true(not str(control["id"]).is_empty(), "%s has a control id" % str(row["id"]))
			var kind := str(control["kind"])
			check_true(kind in ["slider", "stepper", "toggle", "select"], "%s control kind is known" % str(control["id"]))
			if kind != "toggle":
				check_true(not str(control["unit"]).is_empty(), "%s control has a unit" % str(control["id"]))
			var default_value: Variant = control.get("default", null)
			if kind == "slider" or kind == "stepper":
				var value := float(default_value)
				check_true(value >= float(control["min"]) and value <= float(control["max"]),
					"%s default is in range" % str(control["id"]))
			elif kind == "select":
				check_true((control["options"] as PackedStringArray).has(str(default_value)),
					"%s default is an option" % str(control["id"]))

	var arc_defaults := MassingCatalog.defaults_for(MassingCatalog.TOOL_ARC)
	check_almost(float(arc_defaults["bulge"]), 0.2, 0.0001, "the arc default is a slight bow")
	var clamped := MassingCatalog.normalize_controls(MassingCatalog.TOOL_ARC, {
		"bulge": 9.0, "thickness": 0.01, "segments": 17.0, "junk": true,
	})
	check_almost(float(clamped["bulge"]), 0.49, 0.0001, "bulge clamps to the arc limit")
	check_almost(float(clamped["thickness"]), 0.08, 0.0001, "thickness clamps to its minimum")
	check_eq(int(clamped["segments"]), 16, "a stepper snaps onto its step")
	check_false(clamped.has("junk"), "an unknown control value is dropped")
	var linked := MassingCatalog.normalize_controls(MassingCatalog.TOOL_STACK_LINK, {"count": 1.0})
	check_eq(int(linked["count"]), 2, "a stack needs at least two stories")
	check_eq(MassingCatalog.controls_for(MassingCatalog.TOOL_STACK_DETACH).size(), 0,
		"detach is one action, with no numeric control")


# --- curves ------------------------------------------------------------------


func test_positive_and_negative_bulge() -> void:
	var a := Vector2(0.0, 0.0)
	var b := Vector2(10.0, 0.0)
	var positive := MassingCurve.make(&"story_01", a, b, 0.25, {"curve_id": &"curve_pos"})
	var positive_mid := MassingCurve.midpoint(positive)
	check_almost(positive_mid.x, 5.0, 0.0001, "the apex sits at the chord midpoint in x")
	check_almost(positive_mid.y, 2.5, 0.0001, "a positive bulge bows left of a -> b")
	check_almost(MassingGeom.sagitta(a, b, 0.25), 2.5, 0.0001, "the sagitta is 0.25 of the chord")
	check_almost(MassingCurve.length(positive), 11.59119, 0.001, "the analytic arc length, not the chord")
	check_true(MassingCurve.length(positive) > 10.0, "a curve is longer than its chord")

	var negative := MassingCurve.with_bulge(positive, -0.25)
	var negative_mid := MassingCurve.midpoint(negative)
	check_almost(negative_mid.y, -2.5, 0.0001, "a negative bulge bows to the other side")
	check_almost(MassingCurve.length(negative), 11.59119, 0.001, "both signs have the same length")
	check_eq(MassingCurve.original_edge(negative), MassingCurve.original_edge(positive),
		"flipping the bulge keeps the original edge")

	var handles := MassingCurve.handles(positive, 4.0)
	check_eq(handles.size(), 3, "two anchors and one bulge handle")
	check_eq(StringName(str(handles[2]["handle"])), MassingCurve.HANDLE_BULGE, "the third handle is the bulge")
	var apex: Vector3 = handles[2]["world"]
	check_almost(apex.y, 4.06, 0.0001, "handles lift above the story plane")

	var pulled := MassingCurve.drag(positive, MassingCurve.HANDLE_BULGE, Vector2(5.0, -4.0))
	check_true(bool(pulled["ok"]), "the bulge handle drags")
	check_almost(float(pulled["curve"]["bulge"]), -0.4, 0.0001, "the sagitta becomes a negative 0.4 bulge")
	var limited := MassingCurve.drag(positive, MassingCurve.HANDLE_BULGE, Vector2(5.0, -40.0))
	check_almost(float(limited["curve"]["bulge"]), -0.49, 0.0001, "the bulge stops at its limit")
	check_true(_has_code(limited["issues"], MassingCurve.ISSUE_BULGE_CLAMPED), "the limit is explained")

	var moved := MassingCurve.drag(positive, MassingCurve.HANDLE_A, Vector2(1.24, 0.0))
	check_true(bool(moved["ok"]), "an anchor handle drags")
	check_true((moved["curve"]["a"] as Vector2).is_equal_approx(Vector2(1.25, 0.0)),
		"an anchor snaps to the 0.25 m structural grid")
	check_almost(MassingCurve.chord_length(moved["curve"]), 8.75, 0.0001, "the chord follows the anchor")
	var original := MassingCurve.original_edge(moved["curve"])
	check_almost(float(original["a"][0]), 0.0, 0.0001, "the original edge keeps its first anchor")
	check_almost(float(original["length"]), 11.59119, 0.001, "the original edge keeps its arc length")

	var story := _empty_story()
	var run := _run_for(FacadeRuns.collect(story, [MassingCurve.to_extra_run(positive, 8.0)]), &"curve_pos")
	check_false(run.is_empty(), "FacadeRuns accepts the curve as an extra run")
	check_almost(float(run["length"]), 11.59119, 0.01, "the facade run uses the analytic arc length")
	check_almost(float(run["base_y"]), 8.0, 0.0001, "the run sits at the story elevation")
	check_almost(absf(float(run["arc_bulge"])), 0.25, 0.0001, "the run keeps its bulge")


func test_pathological_chords_are_refused_or_limited() -> void:
	var zero := MassingCurve.evaluate({
		"curve_id": &"curve_zero", "story_id": &"story_01",
		"a": Vector2(2.0, 2.0), "b": Vector2(2.0, 2.0), "bulge": 0.2,
	})
	check_false(bool(zero["ok"]), "a zero-length chord is refused")
	check_true(_has_code(zero["issues"], MassingCurve.ISSUE_CHORD_SHORT), "the refusal names the chord")
	check_eq(StringName(str((zero["issues"][0] as Dictionary)["severity"])), SEVERITY_BLOCKING,
		"the short-chord refusal is blocking")

	var nan := MassingCurve.evaluate({
		"curve_id": &"curve_nan", "story_id": &"story_01",
		"a": Vector2(NAN, 0.0), "b": Vector2(4.0, 0.0), "bulge": 0.1,
	})
	check_false(bool(nan["ok"]), "a non-finite anchor is refused")
	check_true(_has_code(nan["issues"], MassingCurve.ISSUE_NOT_FINITE), "the refusal names the point")

	var huge := MassingCurve.evaluate({
		"curve_id": &"curve_huge", "story_id": &"story_01",
		"a": Vector2(0.0, 0.0), "b": Vector2(10.0, 0.0), "bulge": 1.0e9,
	})
	check_true(bool(huge["ok"]), "a huge bulge loads, it does not crash")
	check_almost(float(huge["curve"]["bulge"]), 0.49, 0.0001, "a huge bulge clamps to 0.49")
	check_true(_has_code(huge["issues"], MassingCurve.ISSUE_BULGE_CLAMPED), "the clamp is an advisory")
	check_eq(StringName(str((huge["issues"][0] as Dictionary)["severity"])), SEVERITY_ADVISORY,
		"the clamp does not block the wall")

	var long := MassingCurve.evaluate({
		"curve_id": &"curve_long", "story_id": &"story_01",
		"a": Vector2(0.0, 0.0), "b": Vector2(500.0, 0.0), "bulge": 0.0,
	})
	check_true(bool(long["ok"]), "a 500 m chord is valid geometry")
	check_true(_has_code(long["issues"], MassingCurve.ISSUE_CHORD_LONG), "a very long chord is called out")
	check_eq(StringName(str((long["issues"][0] as Dictionary)["severity"])), SEVERITY_ADVISORY,
		"the long chord is advisory")

	var curve := MassingCurve.make(&"story_01", Vector2(0.0, 0.0), Vector2(10.0, 0.0), 0.2, {"curve_id": &"curve_drag"})
	var collapsed := MassingCurve.drag(curve, MassingCurve.HANDLE_B, Vector2(0.1, 0.0))
	check_false(bool(collapsed["ok"]), "dragging an anchor onto its partner is refused")
	check_almost((collapsed["curve"]["b"] as Vector2).x, 10.0, 0.0001, "a refused drag leaves the anchor put")
	check_eq(StringName(str(collapsed["issues"][0]["code"])), MassingCurve.ISSUE_CHORD_SHORT,
		"the refused drag explains the minimum chord")

	var duplicate := MassingCurve.normalize_many([curve, curve], {})
	check_eq((duplicate["curves"] as Array).size(), 1, "a duplicate curve id is skipped")
	check_true(_has_code(duplicate["issues"], MassingCurve.ISSUE_BAD_ROW), "the duplicate is reported")
	check_true((duplicate["issues"] as Array).size() > 0, "a malformed bucket is never silent")


func test_curve_keeps_source_id_and_original_edge_for_remap() -> void:
	var story := _empty_story()
	# The wall itself is gone; its id lives on in the curve that replaced it.
	var curve := MassingCurve.from_edge(
		&"comp_wall", &"wall", &"story_01",
		Vector2(0.0, 0.0), Vector2(8.0, 0.0),
		{"curve_id": &"curve_wall", "bulge": 0.2, "height": 3.0}
	)
	check_eq(StringName(str(curve["source_id"])), &"comp_wall", "the curve keeps the wall's source id")
	check_eq(StringName(str(curve["source_kind"])), &"wall", "the curve keeps the source kind")
	var original := MassingCurve.original_edge(curve)
	check_eq(String(original["source_id"]), "comp_wall", "the original edge names the source")
	check_almost(float(original["bulge"]), 0.2, 0.0001, "the original edge records the first bulge")
	var original_chord := float(original["chord"])
	check_almost(original_chord, 8.0, 0.0001, "the original edge records the wall chord")

	var runs := FacadeRuns.collect(story, [MassingCurve.to_extra_run(curve, 0.0)])
	var run := _run_for(runs, &"comp_wall")
	check_false(run.is_empty(), "the curve run carries the old wall id")
	var anchor := FacadeRuns.anchor(&"comp_wall", &"wall", -1, 0.5, &"outward", run, 4.0)
	var resolved := FacadeRuns.resolve_anchor(runs, story, anchor)
	check_true(bool(resolved["ok"]), "an opening anchored to the wall finds the curve")
	check_almost(float(resolved["run_length"]), float(run["length"]), 0.001, "the opening uses the arc length")
	check_eq(StringName(str(resolved["run"]["source_id"])), &"comp_wall", "the resolved run keeps the source id")

	var dragged := MassingCurve.drag(curve, MassingCurve.HANDLE_A, Vector2(0.0, 1.0))
	check_true(bool(dragged["ok"]), "the curve anchor moves")
	var edited: Dictionary = dragged["curve"]
	var edited_runs := FacadeRuns.collect(story, [MassingCurve.to_extra_run(edited, 0.0)])
	var edited_run := _run_for(edited_runs, &"comp_wall")
	check_false(edited_run.is_empty(), "the recompiled curve still has its source id")
	var re_resolved := FacadeRuns.resolve_anchor(edited_runs, story, anchor)
	check_true(bool(re_resolved["ok"]), "the opening survives a curve reshape on the same source")
	var after := MassingCurve.original_edge(edited)
	check_almost(float(after["a"][0]), 0.0, 0.0001, "a reshape does not rewrite the original anchor")
	check_almost(float(after["a"][1]), 0.0, 0.0001, "a reshape does not rewrite the original z")
	check_almost(float(after["bulge"]), 0.2, 0.0001, "a reshape does not rewrite the original bulge")

	var feature_story := _empty_story()
	feature_story["features"] = {"curves": [curve]}
	check_true(FacadeRuns.source_exists(feature_story, &"comp_wall"),
		"the feature bucket is the source of truth for a curved replacement")


# --- split levels ------------------------------------------------------------


func test_split_levels_use_exact_point_two_metre_steps() -> void:
	var pad := MassingLevels.make(&"story_01", Rect2(0.0, 0.0, 4.0, 3.0), 0.4, {"platform_id": &"level_a"})
	check_eq(int(pad["level_steps"]), 2, "0.4 m is two 0.2 m steps")
	var solved := MassingLevels.evaluate(pad, 0.0, 0.0, {"story_index": 0})
	check_true(bool(solved["ok"]), "a 4 x 3 m pad solves")
	check_almost(float(solved["platform"]["base_y"]), 0.4, 0.0001, "the pad top is 0.4 m above the story base")
	check_almost(float(solved["quantities"]["skirt_area_m2"]), 5.6, 0.0001, "a 14 m perimeter skirt at 0.4 m")
	check_eq(int(solved["cost_cents"]), 211_200, "slab and skirt are exact integer cents")
	check_eq(int((solved["cost_items"][0] as Dictionary)["cents"]), 144_000, "12 m² of slab")
	check_eq(int((solved["cost_items"][1] as Dictionary)["cents"]), 67_200, "5.6 m² of skirt")

	var low := MassingLevels.make(&"story_01", Rect2(0.0, 0.0, 4.0, 3.0), 0.2, {"platform_id": &"level_low"})
	var high := MassingLevels.make(&"story_01", Rect2(0.0, 0.0, 4.0, 3.0), 0.4, {"platform_id": &"level_high"})
	var low_solved := MassingLevels.evaluate(low, 0.0, 0.0, {})
	var high_solved := MassingLevels.evaluate(high, 0.0, 0.0, {})
	check_almost(float(high_solved["platform"]["base_y"]) - float(low_solved["platform"]["base_y"]), 0.2, 0.0001,
		"two adjacent pads are exactly 0.2 m apart")
	check_eq(int(low_solved["platform"]["level_steps"]), 1, "the low pad is one step")

	var odd_solved := MassingLevels.evaluate({
		"platform_id": &"level_odd", "story_id": &"story_01",
		"rect": Rect2(0.0, 0.0, 4.0, 3.0), "offset_m": 0.3, "skirt": true,
	}, 0.0, 0.0, {})
	check_almost(float(odd_solved["platform"]["base_y"]), 0.4, 0.0001, "0.3 m snaps to the 0.4 m step")
	check_true(_has_code(odd_solved["issues"], MassingLevels.ISSUE_LEVEL_SNAPPED), "the snap is explained")

	var upper := MassingLevels.evaluate(pad, 8.0, 0.0, {"story_index": 1})
	check_almost(float(upper["platform"]["base_y"]), 8.4, 0.0001, "a pad adds its steps to the story base")
	check_almost(float(upper["quantities"]["skirt_area_m2"]), 0.0, 0.0001, "no skirt above the ground story")
	check_true(_has_code(upper["issues"], MassingLevels.ISSUE_SKIRT_NEEDS_GROUND),
		"the unused skirt is an advisory")

	var sunken := MassingLevels.make(&"story_01", Rect2(0.0, 0.0, 4.0, 3.0), -0.4, {"platform_id": &"level_sunken"})
	var sunken_solved := MassingLevels.evaluate(sunken, 0.0, 0.0, {"story_index": 0})
	check_eq(int(sunken_solved["platform"]["level_steps"]), -2, "a sunken pad counts negative steps")
	check_almost(float(sunken_solved["quantities"]["retaining_area_m2"]), 5.6, 0.0001,
		"a sunken pad gets a retaining wall")
	check_almost(float(sunken_solved["quantities"]["skirt_area_m2"]), 0.0, 0.0001,
		"a sunken pad has no drop skirt")

	var all := MassingLevels.evaluate_all(
		[pad, MassingLevels.make(&"story_01", Rect2(2.0, 0.0, 4.0, 3.0), 0.6, {"platform_id": &"level_b"})],
		{"story_01": 0.0}, 0.0, {"story_01": 0}
	)
	check_true(bool(all["blocking"]), "two pads on one story cannot overlap")
	check_true(_has_code(all["issues"], MassingLevels.ISSUE_OVERLAP), "the overlap is a blocking issue")
	check_eq(int(all["cost_cents"]), 211_200 + 244_800,
		"each pad is priced; the second is one step higher")

	var grade := MassingLevels.evaluate_all([pad], {"story_01": 0.0}, 1.0, {"story_01": 0})
	check_true(_has_code(grade["issues"], MassingLevels.ISSUE_BELOW_GRADE),
		"a pad below grade is called out")


# --- access ------------------------------------------------------------------


func test_exterior_access_anchors() -> void:
	var platform: Dictionary = MassingLevels.evaluate(
		MassingLevels.make(&"story_01", Rect2(0.0, 0.0, 6.0, 4.0), 1.2, {"platform_id": &"level_dock"}),
		0.0, 0.0, {}
	)["platform"]
	var stair := MassingAccess.make(
		&"level_dock", &"story_01", MassingAccess.KIND_STAIR, MassingGeom.SIDE_SOUTH, 0.5,
		{"access_id": &"access_dock"}
	)
	var resolved := MassingAccess.resolve(stair, platform, 0.0, {"max_run": 20.0})
	check_true(bool(resolved["ok"]), "a 1.2 m dock gets a usable stair")
	check_eq(int(resolved["quantities"]["steps"]), 7, "1.2 m at a 0.18 m riser is seven steps")
	check_almost(float(resolved["quantities"]["riser_m"]), 0.171428, 0.0001, "the riser is shared evenly")
	check_almost(float(resolved["quantities"]["run_m"]), 1.96, 0.0001, "seven 0.28 m treads")
	check_almost((resolved["anchor"] as Vector2).x, 3.0, 0.0001, "the anchor is at the edge midpoint")
	check_almost((resolved["anchor"] as Vector2).y, 4.0, 0.0001, "the anchor is on the south edge")
	check_almost((resolved["direction"] as Vector2).y, 1.0, 0.0001, "the stair runs outward")
	check_eq(StringName(str(resolved["walk_surface"]["kind"])), MassingAccess.KIND_STAIR,
		"the anchor publishes a walk surface")

	var narrow := MassingAccess.make(
		&"level_dock", &"story_01", MassingAccess.KIND_STAIR, MassingGeom.SIDE_SOUTH, 0.5,
		{"access_id": &"access_narrow", "width": 0.8}
	)
	var narrow_resolved := MassingAccess.resolve(narrow, platform, 0.0, {})
	check_true(bool(narrow_resolved["blocking"]), "a 0.8 m stair is refused")
	check_true(_has_code(narrow_resolved["issues"], MassingAccess.ISSUE_TOO_NARROW),
		"the refusal names the clear width")

	var tall_platform: Dictionary = MassingLevels.evaluate(
		MassingLevels.make(&"story_01", Rect2(0.0, 0.0, 6.0, 4.0), 3.4, {"platform_id": &"level_high"}),
		0.0, 0.0, {}
	)["platform"]
	var tall := MassingAccess.resolve(stair, tall_platform, 0.0, {})
	check_eq(int(tall["quantities"]["steps"]), 19, "3.4 m at 0.18 m is nineteen steps")
	check_true(bool(tall["blocking"]), "one flight over eighteen steps is blocking")
	check_true(_has_code(tall["issues"], MassingAccess.ISSUE_TOO_MANY_STEPS), "the reason is the step count")

	var options := MassingAccess.options_for(3.4, 1.2, {"max_run": 40.0})
	check_eq(options.size(), 2, "a rise offers a stair and a ramp")
	check_false(bool(options[0]["ok"]), "the stair option is refused at nineteen steps")
	check_false(bool(options[1]["ok"]), "a 40.8 m ramp does not fit 40 m")
	check_true(str(options[1]["label"]).contains("1:12"), "the ramp label states its slope")

	var ramp_platform: Dictionary = MassingLevels.evaluate(
		MassingLevels.make(&"story_01", Rect2(0.0, 0.0, 6.0, 4.0), 0.4, {"platform_id": &"level_plaza"}),
		0.0, 0.0, {}
	)["platform"]
	var ramp := MassingAccess.resolve(
		MassingAccess.make(&"level_plaza", &"story_01", MassingAccess.KIND_RAMP,
			MassingGeom.SIDE_SOUTH, 0.5, {"access_id": &"access_ramp", "width": 1.4}),
		ramp_platform, 0.0, {"max_run": 10.0}
	)
	check_true(bool(ramp["ok"]), "a 0.4 m rise fits a 4.8 m ramp")
	check_almost(float(ramp["quantities"]["run_m"]), 4.8, 0.0001, "1:12 over 0.4 m is 4.8 m")

	var grade_platform: Dictionary = MassingLevels.evaluate(
		MassingLevels.make(&"story_01", Rect2(0.0, 0.0, 6.0, 4.0), 0.0, {"platform_id": &"level_grade"}),
		0.0, 0.0, {}
	)["platform"]
	var grade := MassingAccess.resolve(stair, grade_platform, 0.0, {})
	check_false(bool(grade["ok"]), "a pad at grade needs no stair")
	check_false(bool(grade["blocking"]), "that is not an error")
	check_true(_has_code(grade["issues"], MassingAccess.ISSUE_NOT_NEEDED), "the advisory says why")

	var orphan := MassingAccess.resolve(stair, {}, 0.0, {})
	check_true(bool(orphan["blocking"]), "an anchor without its platform is blocking")
	check_true(_has_code(orphan["issues"], MassingAccess.ISSUE_BAD_ROW), "the orphan names the platform")


# --- stacks ------------------------------------------------------------------


func test_twenty_story_linked_stack_with_an_eight_metre_lobby() -> void:
	var plan := _linked_plan()
	check_eq(MassingPlan.stories_of(plan).size(), 19, "the fixture starts at nineteen stories")
	var lobby_level := _level(plan, &"story_lobby")
	check_almost(float(lobby_level["base_y"]), 0.0, 0.0001, "the lobby starts at grade")
	check_almost(float(lobby_level["top_y"]), 8.0, 0.0001, "the lobby is 8 m tall")
	var second := _level(plan, &"story_02")
	check_almost(float(second["base_y"]), 8.0, 0.0001, "the first linked story starts at 8 m")
	check_eq(MassingStack.scope(MassingPlan.stories_of(plan), &"story_02").size(), 18,
		"eighteen upper stories share one stack")
	check_eq(MassingStack.scope(MassingPlan.stories_of(plan), &"story_lobby").size(), 1,
		"the lobby is not swept up by the linked stack")

	var renamed := MassingPlan.set_story_height(plan, &"story_05", 4.2, true)
	check_true(bool(renamed["ok"]), "a linked height edit is accepted")
	check_eq((renamed["changes"] as Array).size(), 18, "one atomic change per linked story")
	check_true(bool(renamed["atomic"]), "the change set is atomic")
	check_eq(StringName(str(renamed["gesture"])), MassingPlan.GESTURE, "the dispatcher gets one gesture label")
	check_eq((renamed["intents"] as Array).size(), 18, "the draft gets one height intent per story")
	var after: Dictionary = renamed["plan"]
	check_almost(_story_height(after, &"story_lobby"), 8.0, 0.0001, "the lobby keeps its 8 m")
	check_almost(_story_height(after, &"story_02"), 4.2, 0.0001, "the first linked story takes the new height")
	check_almost(_story_height(after, &"story_19"), 4.2, 0.0001, "the top linked story takes it too")
	var top_before_insert := _level(after, &"story_19")
	check_almost(float(top_before_insert["base_y"]), 79.4, 0.0001, "seventeen 4.2 m stories above the 8 m lobby")
	check_almost(float(top_before_insert["top_y"]), 83.6, 0.0001, "the total height follows the stack")
	var dirty: Dictionary = renamed["dirty"]
	check_eq(int(dirty["count"]), 1, "the height edit dirties one contiguous span")
	check_eq(int((dirty["spans"][0] as Dictionary)["from_index"]), 1, "the span starts at the first linked story")
	check_eq(int((dirty["spans"][0] as Dictionary)["to_index"]), 18, "the span reaches the top")
	check_true((dirty["codes"] as Array).has(&"height") and (dirty["codes"] as Array).has(&"base"),
		"the span names both the edited story and the re-based ones")

	var inserted := MassingPlan.insert_story(after, &"story_02", &"story_20", 3.4, true)
	check_true(bool(inserted["ok"]), "a floor inserts into the linked stack")
	var grown: Dictionary = inserted["plan"]
	check_eq(MassingPlan.stories_of(grown).size(), 20, "the stack becomes twenty stories")
	var new_level := _level(grown, &"story_20")
	check_eq(int(new_level["index"]), 2, "the new floor sits directly above its anchor")
	check_almost(float(new_level["base_y"]), 12.2, 0.0001, "8 m lobby plus one 4.2 m linked story")
	check_almost(float(_level(grown, &"story_03")["base_y"]), 15.6, 0.0001,
		"the story above the insertion moves up by 3.4 m")
	check_eq(StringName(str(new_level["stack_id"])), &"story_02", "the new floor joins the stack above")
	check_almost(float(_level(grown, &"story_19")["top_y"]), 87.0, 0.0001,
		"the twenty-story total is 8 + 3.4 + 18 * 4.2 m")
	check_eq(int((inserted["dirty"] as Dictionary)["count"]), 1, "an insert dirties one span")
	check_eq(int(((inserted["dirty"] as Dictionary)["spans"][0] as Dictionary)["from_index"]), 2,
		"the insert span starts at the new floor")
	check_eq(int(((inserted["dirty"] as Dictionary)["spans"][0] as Dictionary)["to_index"]), 19,
		"every story above the insertion is re-based")

	var full := MassingPlan.insert_story(grown, &"story_19", &"story_21", 3.0, true)
	check_false(bool(full["ok"]), "the twenty-first story is refused")
	check_true(bool(full["blocking"]), "the limit is blocking")
	check_true(_has_code(full["issues"], MassingStack.ISSUE_TOO_MANY), "the reason is the story limit")
	check_eq((full["changes"] as Array).size(), 0, "a refused insert changes nothing")


func test_history_restores_one_atomic_linked_edit_exactly() -> void:
	var id_table := Ids.snapshot()
	var draft := ExteriorDraft.new()
	var history := ExteriorDraftHistory.new(draft)
	history.apply_intent(&"add_story")
	history.apply_intent(&"add_story")
	var ids := draft.get_story_ids()
	history.apply_intent(&"set_property", {"story_id": ids[0], "property": "story_height", "value": 8.0})
	history.apply_intent(&"set_property", {"story_id": ids[1], "property": "story_height", "value": 3.0})
	history.apply_intent(&"set_property", {"story_id": ids[2], "property": "story_height", "value": 3.0})
	var before := draft.capture().fingerprint()
	var undo_before := history.get_undo_count()

	var rows: Array = []
	for index in ids.size():
		rows.append({
			"story_id": ids[index],
			"height": float(draft.get_story(ids[index])["height"]),
			"stack_id": ids[1] if index >= 1 else ids[0],
		})
	var plan: Dictionary = MassingPlan.from_stories(rows)["plan"]
	var result := MassingPlan.set_story_height(plan, ids[1], 4.0, true)
	check_eq((result["changes"] as Array).size(), 2, "two linked stories change")
	check_eq((result["intents"] as Array).size(), 2, "two draft intents come back")

	check_true(history.begin_gesture(StringName(str(result["gesture"]))), "the dispatcher opens one gesture")
	var applied := true
	for raw in result["intents"] as Array:
		var intent: Dictionary = raw
		if not history.apply_intent(StringName(str(intent["action"])), intent["payload"] as Dictionary):
			applied = false
	check_true(applied, "every returned intent applies inside the gesture")
	check_true(history.end_gesture(), "the gesture records one entry")
	check_eq(history.get_undo_count(), undo_before + 1, "the whole stack edit is one undo entry")
	check_almost(float(draft.get_story(ids[1])["height"]), 4.0, 0.0001, "the first linked story is 4 m")
	check_almost(float(draft.get_story(ids[2])["height"]), 4.0, 0.0001, "the second linked story is 4 m")
	check_almost(float(draft.get_story(ids[0])["height"]), 8.0, 0.0001, "the lobby is untouched")
	check_ne(draft.capture().fingerprint(), before, "the draft really changed")

	check_true(history.undo(), "undo restores the linked stack")
	check_eq(draft.capture().fingerprint(), before, "undo restores the exact base snapshot")
	check_eq(history.get_undo_count(), undo_before, "undo removes exactly one entry")
	check_almost(float(draft.get_story(ids[1])["height"]), 3.0, 0.0001, "undo restores the first height")
	check_almost(float(draft.get_story(ids[2])["height"]), 3.0, 0.0001, "undo restores the second height")

	check_true(history.redo(), "redo re-applies the linked stack")
	check_almost(float(draft.get_story(ids[1])["height"]), 4.0, 0.0001, "redo returns the new height")
	check_almost(float(draft.get_story(ids[2])["height"]), 4.0, 0.0001, "redo returns it for every sibling")

	var projected := MassingPlan.apply_changes(plan, result["changes"])
	check_true(MassingPlan.same(projected, MassingPlan.from_stories([
		{"story_id": ids[0], "height": 8.0, "stack_id": ids[0]},
		{"story_id": ids[1], "height": 4.0, "stack_id": ids[1]},
		{"story_id": ids[2], "height": 4.0, "stack_id": ids[1]},
	])["plan"]), "the returned changes project the same plan the draft holds")
	Ids.restore(id_table)


func test_detach_leaves_every_sibling_untouched() -> void:
	var plan: Dictionary = MassingPlan.from_stories(_rows(5))["plan"]
	var linked := MassingPlan.link_range(plan, &"story_02", 4)
	check_true(bool(linked["ok"]), "four consecutive stories link")
	check_eq(MassingPlan.linked_scope(linked["plan"], &"story_03").size(), 4, "the stack has four members")
	var before_levels := MassingPlan.base_elevations(linked["plan"])
	var before_heights: Dictionary = {}
	for row in MassingPlan.stories_of(linked["plan"]):
		before_heights[String(row["story_id"])] = float(row["height"])

	var detached := MassingPlan.detach_story(linked["plan"], &"story_03")
	check_true(bool(detached["ok"]), "one story detaches")
	check_eq((detached["changes"] as Array).size(), 1, "detach is one change")
	var after: Dictionary = detached["plan"]
	var after_levels := MassingPlan.base_elevations(after)
	for index in before_levels.size():
		var old: Dictionary = before_levels[index]
		var current: Dictionary = after_levels[index]
		check_eq(current["story_id"], old["story_id"], "story order is unchanged")
		check_almost(float(current["base_y"]), float(old["base_y"]), 0.0001,
			"%s keeps its base elevation" % str(old["story_id"]))
		if StringName(str(old["story_id"])) == &"story_03":
			check_eq(StringName(str(current["stack_id"])), &"story_03", "the detached story owns its stack")
			continue
		check_eq(StringName(str(current["stack_id"])), StringName(str(old["stack_id"])),
			"%s keeps its stack" % str(old["story_id"]))
		check_almost(float((MassingPlan.stories_of(after)[index] as Dictionary)["height"]),
			float(before_heights[String(old["story_id"])]), 0.0001,
			"%s keeps its height" % str(old["story_id"]))
	check_eq(MassingPlan.linked_scope(after, &"story_02").size(), 3, "three siblings remain linked")
	var dirty: Dictionary = detached["dirty"]
	check_eq(int(dirty["count"]), 1, "detach dirties one span")
	check_eq(int((dirty["spans"][0] as Dictionary)["from_index"]), 2, "the span is the detached index")
	check_eq(int(((dirty["spans"][0] as Dictionary)["to_index"])), 2, "no sibling is in the span")
	check_eq((dirty["codes"] as Array).size(), 1, "only one code is in the span")
	check_eq(StringName(str((dirty["codes"] as Array)[0])), &"stack",
		"only the stack is dirty, not the base")

	var again := MassingPlan.detach_story(after, &"story_03")
	check_false(bool(again["ok"]), "a story already alone cannot detach again")
	check_false(bool(again["blocking"]), "that is an advisory, not an error")
	check_true(_has_code(again["issues"], MassingStack.ISSUE_ALREADY_DETACHED), "the advisory says why")
	check_eq((again["changes"] as Array).size(), 0, "the refused detach changes nothing")

	var resized := MassingPlan.set_story_height(after, &"story_02", 4.0, true)
	var final_plan: Dictionary = resized["plan"]
	check_almost(_story_height(final_plan, &"story_03"), 3.0, 0.0001,
		"a linked edit on the siblings leaves the detached story alone")
	check_almost(_story_height(final_plan, &"story_02"), 4.0, 0.0001, "the siblings move together")


func test_one_story_override_keeps_the_stack_and_warns() -> void:
	var plan := _linked_plan()
	var overridden := MassingPlan.set_story_height(plan, &"story_06", 3.5, false)
	check_true(bool(overridden["ok"]), "an unpropagated height edit is accepted")
	check_eq((overridden["changes"] as Array).size(), 1, "only the chosen story changes")
	check_almost(_story_height(overridden["plan"], &"story_06"), 3.5, 0.0001, "the chosen story takes 3.5 m")
	check_almost(_story_height(overridden["plan"], &"story_05"), 3.0, 0.0001, "its sibling keeps 3 m")
	check_almost(_story_height(overridden["plan"], &"story_lobby"), 8.0, 0.0001, "the lobby keeps 8 m")
	check_almost(float(_level(overridden["plan"], &"story_07")["base_y"]),
		float(_level(plan, &"story_07")["base_y"]) + 0.5, 0.0001,
		"the stories above move up by the 0.5 m")
	var dirty: Dictionary = overridden["dirty"]
	check_eq(int(dirty["count"]), 1, "one story edit has one dirty span")
	check_eq(int((dirty["spans"][0] as Dictionary)["from_index"]), 5, "the span starts at the edited story")
	check_eq(int((dirty["spans"][0] as Dictionary)["to_index"]), 18, "the span re-bases every story above")
	var evaluated := MassingPlan.evaluate(overridden["plan"])
	check_true(_has_code(evaluated["issues"], MassingStack.ISSUE_MIXED_HEIGHTS),
		"a mixed linked stack is an advisory")
	var issue: Dictionary = {}
	for raw in evaluated["issues"] as Array:
		if raw is Dictionary and StringName(str((raw as Dictionary)["code"])) == MassingStack.ISSUE_MIXED_HEIGHTS:
			issue = raw
	check_eq(StringName(str(issue["severity"])), SEVERITY_ADVISORY, "the warning does not block the plan")
	check_eq(StringName(str(issue["target_id"])), &"story_02", "the warning names the stack")

	var curved: Dictionary = MassingPlan.add_curve(overridden["plan"], MassingCurve.make(
		&"story_05", Vector2(0.0, 0.0), Vector2(5.0, 0.0), 0.15, {"curve_id": &"curve_05"}
	))["plan"]
	var curved_eval := MassingPlan.evaluate(curved)
	var curve_run: Dictionary = (curved_eval["extra_runs"] as Array)[0]
	check_almost(float(curve_run["base_y"]), 17.0, 0.0001,
		"a curve exports at its story base: 8 + 3 + 3 + 3 m")
	check_eq(StringName(str(curve_run["source_id"])), &"curve_05", "the exported run keeps the curve id")


func test_link_include_below_and_stack_id_collision() -> void:
	var plan: Dictionary = MassingPlan.from_stories(_rows(5))["plan"]
	var linked := MassingPlan.link_range(plan, &"story_03", 3, true)
	check_true(bool(linked["ok"]), "the link reaches one story below")
	check_eq(MassingPlan.linked_scope(linked["plan"], &"story_02").size(), 3, "stories 2, 3 and 4 link")
	check_eq(MassingPlan.linked_scope(linked["plan"], &"story_05").size(), 1, "story 5 is not in the link")
	check_almost(_story_height(linked["plan"], &"story_05"), 3.0, 0.0001, "linking does not move a height")

	var collision := MassingPlan.detach_story(linked["plan"], &"story_03", &"story_02")
	check_false(bool(collision["ok"]), "a detach cannot reuse an occupied stack id")
	check_true(bool(collision["blocking"]), "the collision is blocking")
	check_true(_has_code(collision["issues"], MassingStack.ISSUE_STACK_IN_USE), "the reason names the stack")
	check_eq((collision["changes"] as Array).size(), 0, "the refused detach changes nothing")
	var own_stack := MassingPlan.detach_story(linked["plan"], &"story_03", &"stack_x")
	check_true(bool(own_stack["ok"]), "a free stack id detaches")
	check_eq(StringName(str(_level(own_stack["plan"], &"story_03")["stack_id"])), &"stack_x",
		"the detached story takes the requested stack")


func test_remove_story_takes_its_objects_and_reverts_exactly() -> void:
	var plan: Dictionary = MassingPlan.from_stories(_rows(4))["plan"]
	plan = MassingPlan.add_curve(plan, MassingCurve.make(&"story_02", Vector2(0.0, 0.0), Vector2(5.0, 0.0), 0.2, {
		"curve_id": &"curve_go",
	}))["plan"]
	plan = MassingPlan.add_platform(plan, &"story_02", Rect2(0.0, 0.0, 4.0, 3.0), 0.4, {
		"platform_id": &"level_go",
	})["plan"]
	plan = MassingPlan.add_access(plan, &"level_go", MassingAccess.KIND_RAMP, MassingGeom.SIDE_SOUTH, 0.5, {
		"access_id": &"access_go",
	})["plan"]
	var before := MassingPlan.fingerprint(plan)
	var removed := MassingPlan.remove_story(plan, &"story_02")
	check_true(bool(removed["ok"]), "a middle story removes with its objects")
	check_eq(MassingPlan.stories_of(removed["plan"]).size(), 3, "one story is gone")
	check_eq((removed["plan"]["curves"] as Array).size(), 0, "its curve is gone")
	check_eq((removed["plan"]["platforms"] as Array).size(), 0, "its pad is gone")
	check_eq((removed["plan"]["access"] as Array).size(), 0, "its access anchor is gone")
	check_eq((removed["changes"] as Array).size(), 4, "one story change and three object changes")
	var reverted := MassingPlan.revert_changes(removed["plan"], removed["changes"])
	check_eq(MassingPlan.fingerprint(reverted), before, "undo restores the story and all three objects exactly")
	check_eq(first_difference(MassingPlan.to_dict(reverted), MassingPlan.to_dict(plan), "plan"), "",
		"no object field is left behind")
	check_eq((reverted["access"] as Array).size(), 1, "the access anchor comes back")
	var evaluated := MassingPlan.evaluate(reverted, {"ground_y": 0.0, "max_run": 10.0})
	check_eq((evaluated["walk_surfaces"] as Array).size(), 1, "the restored anchor still resolves")


func test_duplicate_object_ids_are_refused() -> void:
	var plan: Dictionary = MassingPlan.from_stories(_rows(3))["plan"]
	var curve := MassingCurve.make(&"story_01", Vector2(0.0, 0.0), Vector2(5.0, 0.0), 0.2, {"curve_id": &"curve_dup"})
	var once := MassingPlan.add_curve(plan, curve)
	check_true(bool(once["ok"]), "the first curve is added")
	var twice := MassingPlan.add_curve(once["plan"], curve)
	check_false(bool(twice["ok"]), "a duplicate curve id is refused")
	check_true(_has_code(twice["issues"], MassingPlan.ISSUE_DUPLICATE_OBJECT), "the reason is the duplicate")
	check_eq(MassingPlan.fingerprint(twice["plan"]), MassingPlan.fingerprint(once["plan"]),
		"a refused duplicate changes nothing")

	var pad := MassingPlan.add_platform(once["plan"], &"story_01", Rect2(0.0, 0.0, 4.0, 3.0), 0.4, {
		"platform_id": &"level_dup",
	})
	check_true(bool(pad["ok"]), "the first pad is added")
	var pad_twice := MassingPlan.add_platform(pad["plan"], &"story_01", Rect2(1.0, 1.0, 4.0, 3.0), 0.4, {
		"platform_id": &"level_dup",
	})
	check_false(bool(pad_twice["ok"]), "a duplicate pad id is refused")

	var access := MassingPlan.add_access(pad["plan"], &"level_dup", MassingAccess.KIND_STAIR,
		MassingGeom.SIDE_SOUTH, 0.5, {"access_id": &"access_dup"})
	check_true(bool(access["ok"]), "the first access anchor is added")
	var access_twice := MassingPlan.add_access(access["plan"], &"level_dup", MassingAccess.KIND_RAMP,
		MassingGeom.SIDE_EAST, 0.5, {"access_id": &"access_dup"})
	check_false(bool(access_twice["ok"]), "a duplicate access id is refused")


# --- changes, persistence, snapshot ------------------------------------------


func test_change_sets_revert_to_the_exact_plan() -> void:
	var base: Dictionary = MassingPlan.from_stories(_rows(4))["plan"]
	var linked := MassingPlan.link_range(base, &"story_02", 3)
	var plan0: Dictionary = linked["plan"]
	var before := MassingPlan.fingerprint(plan0)
	var all: Array = []
	var current := plan0

	var curve := MassingCurve.make(&"story_01", Vector2(0.0, 0.0), Vector2(6.0, 0.0), 0.2, {
		"curve_id": &"curve_a", "height": 3.0,
	})
	var added_curve := MassingPlan.add_curve(current, curve)
	check_true(bool(added_curve["ok"]), "the curve is added to the plan")
	_append_changes(all, added_curve["changes"])
	current = added_curve["plan"]

	var added_pad := MassingPlan.add_platform(current, &"story_01", Rect2(0.0, 0.0, 4.0, 3.0), 0.4, {
		"platform_id": &"level_a",
	})
	check_true(bool(added_pad["ok"]), "the pad is added to the plan")
	_append_changes(all, added_pad["changes"])
	current = added_pad["plan"]

	var added_access := MassingPlan.add_access(current, &"level_a", MassingAccess.KIND_STAIR,
		MassingGeom.SIDE_SOUTH, 0.5, {"access_id": &"access_a"})
	check_true(bool(added_access["ok"]), "the access anchor is added to the plan")
	_append_changes(all, added_access["changes"])
	current = added_access["plan"]

	var edited_curve := MassingPlan.edit_curve(current, &"curve_a", MassingCurve.HANDLE_BULGE, Vector2(3.0, 1.5))
	check_true(bool(edited_curve["ok"]), "the curve handle edits the plan")
	check_almost(float((edited_curve["plan"]["curves"] as Array)[0]["bulge"]), 0.25, 0.0001,
		"the edit stores the new bulge")
	_append_changes(all, edited_curve["changes"])
	current = edited_curve["plan"]

	var resized := MassingPlan.set_story_height(current, &"story_02", 4.0, true)
	check_true(bool(resized["ok"]), "the stack height changes")
	_append_changes(all, resized["changes"])
	current = resized["plan"]

	var detached := MassingPlan.detach_story(current, &"story_03")
	check_true(bool(detached["ok"]), "one sibling detaches")
	_append_changes(all, detached["changes"])
	current = detached["plan"]

	var inserted := MassingPlan.insert_story(current, &"story_02", &"story_new", 3.6, true)
	check_true(bool(inserted["ok"]), "a new floor inserts")
	_append_changes(all, inserted["changes"])
	current = inserted["plan"]

	check_true(all.size() >= 9, "the set carries every change as one ordered list")
	var applied := MassingPlan.apply_changes(plan0, all)
	check_true(MassingPlan.same(applied, current), "one apply replays the whole ordered set")
	check_ne(MassingPlan.fingerprint(applied), before, "the applied plan differs from the base")

	var reverted := MassingPlan.revert_changes(applied, all)
	check_eq(MassingPlan.fingerprint(reverted), before, "the revert restores the exact base plan")
	check_eq(first_difference(MassingPlan.to_dict(reverted), MassingPlan.to_dict(plan0), "plan"), "",
		"no field is left behind by the revert")
	check_eq((reverted["curves"] as Array).size(), 0, "the curve is gone")
	check_eq((reverted["platforms"] as Array).size(), 0, "the pad is gone")
	check_eq((reverted["access"] as Array).size(), 0, "the access anchor is gone")
	check_eq(MassingPlan.stories_of(reverted).size(), 4, "the inserted story is gone")


func _append_changes(target: Array, changes: Array) -> void:
	for raw in changes:
		target.append(raw)


func test_plan_round_trips_as_primitives() -> void:
	var plan: Dictionary = MassingPlan.from_stories(_rows(3))["plan"]
	plan = MassingPlan.add_curve(plan, MassingCurve.make(&"story_01", Vector2(0.0, 0.0), Vector2(5.0, 0.0), -0.2, {
		"curve_id": &"curve_p", "height": 3.0,
	}))["plan"]
	plan = MassingPlan.add_platform(plan, &"story_01", Rect2(1.0, 1.0, 4.0, 3.0), 0.2, {
		"platform_id": &"level_p",
	})["plan"]
	plan = MassingPlan.add_access(plan, &"level_p", MassingAccess.KIND_RAMP, MassingGeom.SIDE_EAST, 0.4, {
		"access_id": &"access_p", "width": 1.6,
	})["plan"]

	var dictionary := MassingPlan.to_dict(plan)
	_check_primitives(dictionary, "plan")
	check_eq(int(dictionary["version"]), MassingPlan.VERSION, "the version is written")
	check_eq((dictionary["stories"] as Array).size(), 3, "every story is written")
	check_eq((dictionary["curves"] as Array).size(), 1, "the curve is written")
	check_eq((dictionary["platforms"] as Array).size(), 1, "the pad is written")
	check_eq((dictionary["access"] as Array).size(), 1, "the access anchor is written")
	check_eq(str((dictionary["curves"][0] as Dictionary)["source_id"]), "curve_p", "the source id is stored")
	check_true((dictionary["curves"][0] as Dictionary)["original_edge"] is Dictionary,
		"the original edge is stored")

	var loaded := MassingPlan.from_dict(dictionary)
	check_eq(MassingPlan.fingerprint(loaded), MassingPlan.fingerprint(plan), "to_dict/from_dict is lossless")

	var json_text := JSON.stringify(dictionary)
	var parsed: Variant = JSON.parse_string(json_text)
	check_true(parsed is Dictionary, "the plan is JSON-serialisable")
	var from_json := MassingPlan.from_dict(parsed)
	check_eq(MassingPlan.fingerprint(from_json), MassingPlan.fingerprint(plan),
		"a JSON round trip keeps every int and every id")
	check_eq(StringName(str((MassingPlan.to_dict(from_json)["access"] as Array)[0]["kind"])), "ramp",
		"the JSON round trip keeps the access kind")

	var feature := MassingPlan.to_feature(plan)
	check_eq(MassingPlan.fingerprint(MassingPlan.from_feature(feature)), MassingPlan.fingerprint(plan),
		"the feature bucket round-trips the plan")

	var bad := MassingPlan.read_plan("not a plan")
	check_true(bool(bad["blocking"]), "a malformed plan is a blocking load")
	check_eq(((bad["plan"] as Dictionary)["stories"] as Array).size(), 0, "a malformed plan has no stories")


func _check_primitives(value: Variant, path: String) -> void:
	if value is Dictionary:
		for key in (value as Dictionary).keys():
			_check_primitives((value as Dictionary)[key], "%s.%s" % [path, str(key)])
		return
	if value is Array:
		var rows: Array = value
		for index in rows.size():
			_check_primitives(rows[index], "%s[%d]" % [path, index])
		return
	check_true(value is String or value is StringName or value is float or value is int or value is bool,
		"%s is a primitive" % path)


func test_snapshot_fragment_and_dirty_spans() -> void:
	var plan := _linked_plan()
	plan = MassingPlan.add_platform(plan, &"story_lobby", Rect2(0.0, 0.0, 4.0, 3.0), 0.4, {
		"platform_id": &"level_snap",
	})["plan"]
	var before: Dictionary = MassingPlan.from_stories(_linked_rows())["plan"]
	var fragment := MassingPlan.snapshot_fragment(plan, {"before": before, "ground_y": 0.0})
	check_eq(((fragment["catalog"] as Dictionary)["structure"] as Array).size(), 6,
		"the fragment carries the six Structure rows")
	check_eq((fragment["stories"] as Array).size(), 19, "the fragment carries every story")
	check_eq((fragment["stacks"] as Array).size(), 2, "the fragment carries the lobby and the linked stack")
	check_eq((fragment["levels"] as Array).size(), 19, "the fragment carries base elevations")
	check_eq(int((fragment["stories"][1] as Dictionary)["elevation"]), 8, "the second story starts at 8 m")
	check_true(bool((fragment["stories"][1] as Dictionary)["linked"]), "the second story is linked")
	check_false(bool((fragment["stories"][0] as Dictionary)["linked"]), "the lobby is not linked")
	check_true(int(fragment["massing_cents"]) > 0, "the pad carries an integer-cent subtotal")
	check_true((fragment["dirty"] as Dictionary).has("spans"), "the fragment reports dirty spans")
	check_true(fragment.has("issues"), "the fragment carries a shared issue list")

	var snapshot_dirty := MassingStack.diff(before["stories"], plan["stories"])
	check_eq(int(snapshot_dirty["count"]), 0, "adding a pad does not dirty a story row")
	check_eq((snapshot_dirty["story_ids"] as Array).size(), 0, "the plan rows are identical")

	var edited := MassingPlan.set_story_height(plan, &"story_02", 3.6, true)
	var changed_fragment := MassingPlan.snapshot_fragment(edited["plan"], {"before": plan})
	check_eq(int((changed_fragment["dirty"] as Dictionary)["count"]), 1, "the height edit has one dirty span")
	check_eq((changed_fragment["issues"] as Array).size(), 0, "a uniform linked stack has no warning")


func test_preview_mesh_is_finite_and_non_degenerate() -> void:
	var plan: Dictionary = MassingPlan.from_stories(_rows(4))["plan"]
	plan = MassingPlan.add_curve(plan, MassingCurve.make(&"story_01", Vector2(-3.0, 0.0), Vector2(3.0, 0.0), 0.3, {
		"curve_id": &"curve_mesh", "height": 3.0, "segments": 12,
	}))["plan"]
	plan = MassingPlan.add_platform(plan, &"story_01", Rect2(0.0, 2.0, 4.0, 3.0), 0.4, {
		"platform_id": &"level_mesh",
	})["plan"]
	plan = MassingPlan.add_access(plan, &"level_mesh", MassingAccess.KIND_STAIR,
		MassingGeom.SIDE_SOUTH, 0.5, {"access_id": &"access_mesh"})["plan"]
	var footprints := {}
	for row in MassingPlan.stories_of(plan):
		footprints[String(row["story_id"])] = Rect2(-6.0, -4.0, 12.0, 8.0)
	var evaluated := MassingPlan.evaluate(plan, {"ground_y": 0.0, "max_run": 20.0})
	check_false(bool(evaluated["blocking"]), "the preview fixture is not blocking")
	check_eq((evaluated["extra_runs"] as Array).size(), 1, "the curve is exported as one facade run")
	check_eq((evaluated["walk_surfaces"] as Array).size(), 1, "the access anchor exports one walk surface")

	var mesh := MassingPreview.build_mesh(evaluated, footprints, {"ground_y": 0.0})
	check_true(mesh.get_surface_count() > 0, "the preview builds geometry")
	var finite := true
	var degenerate := 0
	var triangle_count := 0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for vertex in vertices:
			if not vertex.is_finite():
				finite = false
		check_eq(indices.size() % 3, 0, "surface %d is triangles" % surface)
		for index in range(0, indices.size() - 2, 3):
			var a := vertices[indices[index]]
			var b := vertices[indices[index + 1]]
			var c := vertices[indices[index + 2]]
			if (b - a).cross(c - a).length() <= 0.0000001:
				degenerate += 1
			triangle_count += 1
	check_true(finite, "every preview vertex is finite")
	check_eq(degenerate, 0, "no preview triangle is degenerate")
	check_true(triangle_count > 50, "the preview draws bands, walls, pads and steps")


## Winding is MeshSurfaceSet's job (a sibling lane owns it); this checks the
## shading normals this module supplies, which must point out of the storey.
func test_preview_story_wall_normals_face_outward() -> void:
	var plan: Dictionary = MassingPlan.from_stories(_rows(1))["plan"]
	var rect := Rect2(-6.0, -4.0, 12.0, 8.0)
	var evaluated := MassingPlan.evaluate(plan, {"ground_y": 0.0})
	var mesh := MassingPreview.build_mesh(evaluated, {"story_01": rect}, {"ground_y": 0.0})
	var vertical := 0
	var outward := 0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for index in range(0, indices.size() - 2, 3):
			var first := indices[index]
			var normal := normals[first]
			if absf(normal.y) > 0.3:
				continue
			var a := vertices[indices[index]]
			var b := vertices[indices[index + 1]]
			var c := vertices[indices[index + 2]]
			var centre := (a + b + c) / 3.0
			var radial := Vector2(centre.x, centre.z)
			if radial.length() < 0.2:
				continue
			vertical += 1
			if Vector2(normal.x, normal.z).dot(radial) > 0.0:
				outward += 1
	check_true(vertical >= 8, "the storey has vertical wall faces")
	check_eq(outward, vertical, "every storey wall normal points away from the storey centre")
