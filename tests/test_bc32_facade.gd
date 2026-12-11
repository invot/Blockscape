extends "res://tests/TestCase.gd"
## BC3.2 — doors, windows and finish tools: descriptors, placement, validation,
## reattachment outcomes and paint scope.
##
## Fixtures are plain story rows (the shape ExteriorDraft publishes), so the
## module is exercised exactly as BC4.1 will call it: value in, value out, no
## scene tree. The integration cases go through the real ExteriorAssembly
## authoring seam, so the rows are proven to survive the persistence path that
## BC2.1 already ships.
##
## Acceptance covered here:
##  - several valid openings on one wall, with integer-cent quantities;
##  - overlapping and oversized openings are refused with a reason;
##  - a valid wall resize carries the opening and reports moved/shortened;
##  - a missing anchor keeps the row and names the reason; a rebuilt wall rebinds;
##  - straight, 45-degree and curved walls fit tangentially;
##  - paint changes only the face, perimeter or story scope it was asked for.

const EPSILON := 0.001

var _ids_baseline: Dictionary = {}


func run_all() -> Dictionary:
	_ids_baseline = Ids.snapshot()
	var result: Dictionary = super()
	Ids.restore(_ids_baseline)
	return result


# --- fixtures ----------------------------------------------------------------


func _story(rect: Rect2 = Rect2(0, 0, 6, 4), height: float = 2.8) -> Dictionary:
	return {
		"story_id": "story_facade",
		"height": height,
		"blocks": [{"block_id": "block_shell", "rect": rect}],
		"components": [],
		"features": {"openings": [], "finishes": []},
	}


func _wall_story(a: Vector2, b: Vector2, height: float = 2.8) -> Dictionary:
	return {
		"story_id": "story_wall",
		"height": height,
		"blocks": [],
		"components": [{
			"component_id": "comp_wall",
			"kind": "wall",
			"a": a,
			"b": b,
			"height": height,
			"thickness": 0.2,
		}],
		"features": {"openings": [], "finishes": []},
	}


## A block shell with a wall component drawn along its south edge. The wall can be
## drawn in either direction, which is the reversed-wall case.
func _walled_story(rect: Rect2, a: Vector2, b: Vector2, height: float = 2.8) -> Dictionary:
	return {
		"story_id": "story_walled",
		"height": height,
		# The wall id sorts before the block id, so the coincident run belongs to
		# the wall and the stored anchor names it.
		"blocks": [{"block_id": "zblock_shell", "rect": rect}],
		"components": [{
			"component_id": "comp_wall",
			"kind": "wall",
			"a": a,
			"b": b,
			"height": height,
			"thickness": 0.2,
		}],
		"features": {"openings": [], "finishes": []},
	}


func _anchor(source: String = "block_shell", side: int = 0, t: float = 0.5,
		face: StringName = &"outward", kind: String = "block") -> Dictionary:
	return {"source": source, "source_kind": kind, "side": side, "t": t, "face": face}


func _place(
	story: Dictionary,
	kind: String,
	t: float,
	side: int = 0,
	extra: Dictionary = {},
	source: String = "block_shell",
	source_kind: String = "block",
	extra_runs: Array = []
) -> Dictionary:
	var request := {"kind": kind, "anchor": _anchor(source, side, t, &"outward", source_kind)}
	for key in extra.keys():
		request[key] = extra[key]
	return FacadeOpenings.add(story, request, extra_runs)


func _rows(result: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw_rows: Variant = result.get("rows", [])
	if raw_rows is Array:
		for raw in raw_rows as Array:
			if raw is Dictionary:
				out.append((raw as Dictionary).duplicate(true))
	return out


func _store(story: Dictionary, result: Dictionary) -> Dictionary:
	return FacadeOpenings.with_rows(story, _rows(result))


func _resize(story: Dictionary, rect: Rect2) -> Dictionary:
	var copy := story.duplicate(true)
	var blocks: Array = copy["blocks"]
	var block: Dictionary = blocks[0]
	block["rect"] = rect
	return copy


func _add_block(story: Dictionary, block_id: String, rect: Rect2) -> Dictionary:
	var copy := story.duplicate(true)
	var blocks: Array = copy["blocks"]
	blocks.append({"block_id": block_id, "rect": rect})
	return copy


func _runs(story: Dictionary, extra_runs: Array = []) -> Array[Dictionary]:
	return FacadeRuns.collect(story, extra_runs, {})


func _run_for_side(runs: Array[Dictionary], side: int) -> Dictionary:
	for run in runs:
		if int(run["side"]) == side:
			return run
	return {}


func _face_finish(resolved: Dictionary, run_id: StringName, face: StringName, slot: StringName) -> StringName:
	for raw in resolved["faces"] as Array:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(str(row["run_id"])) != run_id:
			continue
		if StringName(str(row["face"])) != face:
			continue
		if StringName(str(row["slot"])) != slot:
			continue
		return StringName(str(row["finish_id"]))
	return &""


func _face_area(resolved: Dictionary, run_id: StringName, face: StringName, slot: StringName) -> float:
	for raw in resolved["faces"] as Array:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(str(row["run_id"])) != run_id:
			continue
		if StringName(str(row["face"])) != face:
			continue
		if StringName(str(row["slot"])) != slot:
			continue
		return float(row["area_m2"])
	return -1.0


func _descriptor(evaluation: Dictionary, opening_id: StringName) -> Dictionary:
	for raw in evaluation["descriptors"] as Array:
		if raw is Dictionary and StringName(str((raw as Dictionary)["opening_id"])) == opening_id:
			return (raw as Dictionary).duplicate(true)
	return {}


func _issue_codes(issues: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in issues:
		if raw is Dictionary:
			out.append(StringName(str((raw as Dictionary).get("code", &""))))
	return out


# --- catalog -----------------------------------------------------------------


func test_catalog_publishes_three_families_and_named_slots() -> void:
	var kinds := FacadeCatalog.kinds()
	check_eq(kinds.size(), 13, "thirteen opening kinds are published")
	var families: Dictionary = {}
	for row in kinds:
		var kind_id := StringName(str(row["id"]))
		families[StringName(str(row["family"]))] = int(families.get(StringName(str(row["family"])), 0)) + 1
		check_false(str(row["label"]).is_empty(), "%s has a player label" % kind_id)
		check_false(str(row["icon"]).is_empty(), "%s has an icon" % kind_id)
		check_true(int(row["unit_cents"]) > 0, "%s has an integer-cent unit price" % kind_id)
		check_true((row["slots"] as Array).has("glass"), "%s names the glass slot" % kind_id)
		check_true((row["slots"] as Array).has("frame"), "%s names the frame slot" % kind_id)
		check_true(float(row["min_width"]) < float(row["max_width"]), "%s has a width range" % kind_id)
	for family in FacadeCatalog.FAMILIES:
		check_true(int(families.get(family, 0)) >= 2, "the %s family has at least two kinds" % family)

	check_eq(FacadeCatalog.unit_cents(&"door"), BuildingCosts.OPENING_DOOR,
		"the door price comes from the one price table")
	check_eq(FacadeCatalog.unit_cents(&"window"), BuildingCosts.OPENING_WINDOW,
		"the window price comes from the one price table")

	var params := FacadeCatalog.slot_params(&"storefront")
	for slot in [&"glass", &"frame", &"trim"]:
		var row: Dictionary = params.get(slot, {})
		check_false(row.is_empty(), "the storefront publishes %s PBR parameters" % slot)
		check_true(str(row.get("albedo_hex", "")).begins_with("#"), "%s has a representative albedo" % slot)
		check_true(float(row.get("roughness", -1.0)) >= 0.0, "%s has a roughness" % slot)
		check_true(float(row.get("metallic", -1.0)) >= 0.0, "%s has a metallic value" % slot)

	var controls := FacadeCatalog.controls(&"window")
	check_eq(controls.size(), 7, "a window publishes seven controls")
	check_eq(str(controls[0]["id"]), "width", "the first control is the width")
	check_eq(str(controls[0]["unit"]), "m", "the width control is in metres")

	var finishes := FacadeCatalog.finishes()
	check_eq(finishes.size(), 11, "eleven finishes are published")
	var finish_families: Dictionary = {}
	for row in finishes:
		finish_families[StringName(str(row["family"]))] = true
		check_true(FacadeCatalog.has_finish_slot(StringName(str(row["id"])), &"wall_field"),
			"%s has a wall field slot" % row["id"])
	for family in [&"stucco", &"siding", &"masonry", &"timber", &"concrete_metal", &"curtain_wall"]:
		check_true(finish_families.has(family), "the %s finish family is covered" % family)
	check_eq(FacadeCatalog.finish_for_base(&"brick"), &"masonry_brick", "brick resolves to the brick finish")
	check_eq(FacadeCatalog.finish_for_base(&"render"), &"stucco_fine", "render resolves to fine stucco")

	var catalog := FacadeModule.catalog()
	check_eq((catalog[&"openings"] as Array).size(), 13, "the openings tab lists every kind")
	check_eq((catalog[&"finishes"] as Array).size(), 11, "the finishes tab lists every finish")
	for row in CreatorCatalog.normalize(catalog[&"openings"]):
		check_false(StringName(str(row["id"])).is_empty(), "a catalog row normalises for the HUD")
	check_true(CreatorCatalog.entries_for(catalog, &"openings").size() == 13,
		"the HUD reads the openings tab through its own catalog parser")


# --- valid placements --------------------------------------------------------


func test_multiple_openings_on_one_wall() -> void:
	var story := _story()
	var door := _place(story, "door", 0.15)
	check_true(bool(door["ok"]), "the entry door is placed")
	story = _store(story, door)
	var window := _place(story, "window", 0.5)
	check_true(bool(window["ok"]), "the first window is placed")
	story = _store(story, window)
	var second := _place(story, "window", 0.85)
	check_true(bool(second["ok"]), "the second window is placed")
	story = _store(story, second)

	var evaluation := FacadeOpenings.evaluate(story)
	check_false(bool(evaluation["blocking"]), "three well-spaced openings do not block")
	check_eq((evaluation["issues"] as Array).size(), 0, "no issue is raised")
	check_eq((evaluation["descriptors"] as Array).size(), 3, "every opening has a descriptor")
	var counts: Dictionary = evaluation["counts"]
	check_eq(int(counts.get("window", 0)), 2, "two windows are counted")
	check_eq(int(counts.get("door", 0)), 1, "one door is counted")
	var quantities: Dictionary = evaluation["quantities"]
	check_eq(int(quantities["count"]), 3, "the quantities count three openings")
	check_almost(float(quantities["cut_area_m2"]), 0.9 * 2.05 + 2.0 * 1.2 * 1.2, 0.001,
		"the cut area is the sum of the three openings")
	check_true(float(quantities["glass_area_m2"]) > 0.0, "the glass area is measured")
	check_eq(int(quantities["cost_cents"]), BuildingCosts.OPENING_DOOR + 2 * BuildingCosts.OPENING_WINDOW,
		"the cost is the integer-cent sum of the units")

	var rows := FacadeOpenings.read(story)
	var window_descriptor := _descriptor(evaluation, StringName(str(rows[1]["opening_id"])))
	check_eq(StringName(str(window_descriptor["status"])), FacadeOpenings.STATE_PLACED, "the window is placed")
	check_eq(StringName(str(window_descriptor["outcome"])), FacadeRuns.OUTCOME_KEPT, "the window is kept")
	check_true(bool(window_descriptor["valid"]), "the window is valid")
	check_almost(float(window_descriptor["cut"]["centre"].x), 3.0, 0.001, "the window sits at 3 m along the wall")
	check_almost(float(window_descriptor["cut"]["normal"].z), -1.0, 0.001, "the south face points outward")
	check_almost(float(window_descriptor["cut"]["sill"]), 1.0, 0.001, "the window sill is kept")
	check_almost(float(window_descriptor["cut"]["depth"]), 0.09, 0.001, "the glass plane is shallow and set back")
	check_eq((window_descriptor["panels"] as Array).size(), 13,
		"four reveals, one glass, four frame sides and four trim strips")
	var finite := true
	for raw in window_descriptor["panels"] as Array:
		var corners: Array = (raw as Dictionary)["corners"]
		for corner in corners:
			var point: Vector3 = corner
			if not (is_finite(point.x) and is_finite(point.y) and is_finite(point.z)):
				finite = false
	check_true(finite, "every preview corner is a finite world point")
	check_almost(float((window_descriptor["quantities"] as Dictionary)["glass_area_m2"]), 1.44, 0.001,
		"the glass area is 1.2 x 1.2 m")

	var door_descriptor := _descriptor(evaluation, StringName(str(rows[0]["opening_id"])))
	check_almost(float(door_descriptor["cut"]["sill"]), 0.0, 0.001, "the door reaches the floor")
	check_eq((door_descriptor["panels"] as Array).size(), 12, "a door has no sill reveal")


func test_overlap_and_oversize_are_refused() -> void:
	var story := _story()
	var wide := _place(story, "window", 0.5, 0, {"width": 2.0})
	check_true(bool(wide["ok"]), "the first wide window is placed")
	story = _store(story, wide)

	var overlap := _place(story, "window", 0.6, 0, {"width": 2.0})
	check_false(bool(overlap["ok"]), "an overlapping window is refused")
	check_eq(StringName(str(overlap["reason_code"])), FacadeOpenings.CODE_OVERLAP, "the reason names the overlap")
	check_true(str(overlap["reason"]).contains("overlap"), "the reason is readable")
	check_eq(FacadeOpenings.read(story).size(), 1, "the refusal left the rows alone")

	var oversized := _place(story, "window", 0.2, 0, {"width": 8.0})
	check_false(bool(oversized["ok"]), "a window wider than the wall is refused")
	check_eq(StringName(str(oversized["reason_code"])), FacadeOpenings.CODE_OVERSIZED, "the reason names the size")
	check_eq(FacadeOpenings.read(story).size(), 1, "the oversized request stored nothing")

	var too_tall := _place(story, "window", 0.5, 2, {"height": 5.0})
	check_false(bool(too_tall["ok"]), "a window taller than its kind allows is refused")
	check_eq(StringName(str(too_tall["reason_code"])), FacadeOpenings.CODE_OVERSIZED, "the height is a size refusal")

	var bad_sill := _place(story, "door", 0.5, 2, {"sill": 0.5})
	check_false(bool(bad_sill["ok"]), "a door with a sill is refused")

	var bad_kind := _place(story, "skylight", 0.5, 2)
	check_false(bool(bad_kind["ok"]), "an unknown kind is refused")
	check_eq(StringName(str(bad_kind["reason_code"])), FacadeOpenings.CODE_BAD_KIND, "the reason names the kind")

	var bad_size := _place(story, "window", 0.5, 2, {"width": "wide"})
	check_false(bool(bad_size["ok"]), "a non-number width is refused")
	check_eq(StringName(str(bad_size["reason_code"])), FacadeOpenings.CODE_BAD_SIZE, "the reason names the size value")

	var top_floor := _place(story, "window", 0.5, 2, {"height": 2.2, "sill": 0.7})
	check_false(bool(top_floor["ok"]), "an opening that breaks the head clearance is refused")


func test_corner_and_depth_are_advisory() -> void:
	var story := _story()
	var corner := _place(story, "window", 0.1, 0, {"depth": 0.3})
	check_true(bool(corner["ok"]), "an opening near a wall end is placed")
	story = _store(story, corner)
	var evaluation := FacadeOpenings.evaluate(story)
	check_false(bool(evaluation["blocking"]), "a corner and a deep glass plane only advise")
	var codes := _issue_codes(evaluation["issues"] as Array)
	check_true(codes.has(FacadeOpenings.CODE_CORNER), "the corner clearance is reported")
	check_true(codes.has(FacadeOpenings.CODE_DEEP_GLASS), "the deep glass is reported")
	var descriptor := _descriptor(evaluation, StringName(str(FacadeOpenings.read(story)[0]["opening_id"])))
	check_true(bool(descriptor["valid"]), "an advisory does not invalidate the opening")
	check_almost(float(descriptor["cut"]["depth"]), 0.095, 0.001,
		"the glass plane is clamped inside the 0.2 m wall")
	for issue in descriptor["issues"] as Array:
		check_eq(StringName(str((issue as Dictionary)["severity"])), FacadeOpenings.SEVERITY_ADVISORY,
			"every raised issue is advisory")


# --- reattachment ------------------------------------------------------------


func test_openings_carry_through_a_valid_wall_resize() -> void:
	var story := _story()
	var placed := _place(story, "window", 0.5)
	check_true(bool(placed["ok"]), "the window is placed at mid-wall")
	story = _store(story, placed)
	var opening_id := StringName(str(FacadeOpenings.read(story)[0]["opening_id"]))

	# A longer wall keeps the fraction, so the opening moves with its wall.
	var longer := _resize(story, Rect2(0, 0, 10, 4))
	var grown := FacadeOpenings.reattach(longer)
	check_true(bool(grown["changed"]), "the reattachment reports a change")
	check_eq((grown["outcomes"] as Array).size(), 1, "one outcome comes back")
	var outcome: Dictionary = (grown["outcomes"] as Array)[0]
	check_eq(StringName(str(outcome["outcome"])), FacadeRuns.OUTCOME_MOVED, "the opening moved")
	check_eq(StringName(str(outcome["state"])), FacadeOpenings.STATE_PLACED, "the opening stays placed")
	var grown_story := FacadeOpenings.with_rows(longer, _rows(grown))
	var grown_eval := FacadeOpenings.evaluate(grown_story)
	check_false(bool(grown_eval["blocking"]), "the resized wall still validates")
	var descriptor := _descriptor(grown_eval, opening_id)
	check_almost(float(descriptor["cut"]["centre"].x), 5.0, 0.001, "the window centre is now 5 m along the wall")
	check_almost(float(descriptor["cut"]["width"]), 1.2, 0.001, "the width is unchanged")

	var again := FacadeOpenings.reattach(grown_story)
	check_false(bool(again["changed"]), "a second reattachment is a no-op")
	check_eq(StringName(str((again["outcomes"] as Array)[0]["outcome"])), FacadeRuns.OUTCOME_KEPT,
		"the second pass reports kept")

	# A shorter wall that still fits is reported as shortened, never dropped.
	var shorter := _resize(story, Rect2(0, 0, 5.0, 4))
	var shrunk := FacadeOpenings.reattach(shorter)
	var shrunk_outcome: Dictionary = (shrunk["outcomes"] as Array)[0]
	check_eq(StringName(str(shrunk_outcome["outcome"])), FacadeRuns.OUTCOME_SHORTENED,
		"the shortened wall is named")
	check_eq(StringName(str(shrunk_outcome["state"])), FacadeOpenings.STATE_PLACED,
		"the opening still fits and stays placed")
	check_true(str(shrunk_outcome["reason"]).contains("shorter"), "the reason says the wall is shorter")

	# A wall too short for the opening detaches it and keeps the row.
	var tiny := _resize(story, Rect2(0, 0, 1.0, 4))
	var broken := FacadeOpenings.reattach(tiny)
	var broken_outcome: Dictionary = (broken["outcomes"] as Array)[0]
	check_eq(StringName(str(broken_outcome["outcome"])), FacadeOpenings.OUTCOME_NO_FIT, "the opening cannot fit")
	check_eq(StringName(str(broken_outcome["state"])), FacadeOpenings.STATE_DETACHED, "the opening is detached")
	check_true(str(broken_outcome["reason"]).contains("does not fit"), "the reason is readable")
	check_eq((broken["rows"] as Array).size(), 1, "the row is kept, never dropped")
	check_true(bool(broken["blocking"]), "a detached opening blocks the commit")
	check_eq(FacadeOpenings.read(FacadeOpenings.with_rows(tiny, _rows(broken))).size(), 1,
		"the detached row round-trips through storage")


func test_missing_anchor_keeps_the_row_and_explains() -> void:
	var story := _story()
	var placed := _place(story, "window", 0.5)
	check_true(bool(placed["ok"]), "the window is placed")
	story = _store(story, placed)
	var removed := story.duplicate(true)
	removed["blocks"] = []

	var result := FacadeOpenings.reattach(removed)
	var outcome: Dictionary = (result["outcomes"] as Array)[0]
	check_eq(StringName(str(outcome["outcome"])), FacadeRuns.OUTCOME_MISSING, "the missing wall is named")
	check_eq(StringName(str(outcome["reason_code"])), FacadeRuns.CODE_ANCHOR_MISSING, "the reason code is stable")
	check_eq(StringName(str(outcome["state"])), FacadeOpenings.STATE_DETACHED, "the opening is detached")
	check_true(str(outcome["reason"]).contains("removed"), "the reason says the wall was removed")
	check_eq((result["rows"] as Array).size(), 1, "the row is never dropped")

	var evaluation := FacadeOpenings.evaluate(removed)
	check_true(bool(evaluation["blocking"]), "a detached opening blocks")
	var descriptor := _descriptor(evaluation, StringName(str(outcome["opening_id"])))
	check_eq(StringName(str(descriptor["status"])), FacadeOpenings.STATE_DETACHED, "the descriptor is detached")
	check_eq(StringName(str(descriptor["reason_code"])), FacadeRuns.CODE_ANCHOR_MISSING, "the descriptor carries the code")

	var no_anchor := {"kind": "window", "anchor": {}}
	var refused := FacadeOpenings.add(story, no_anchor)
	check_false(bool(refused["ok"]), "an opening without an anchor is refused")
	check_eq(StringName(str(refused["reason_code"])), FacadeRuns.CODE_ANCHOR_EMPTY, "the empty anchor is named")
	var named := _place(story, "window", 0.2)
	check_true(bool(named["ok"]), "the same wall still accepts a valid anchor")


func test_rebuilt_wall_rebinds_the_opening() -> void:
	var story := _story()
	var placed := _place(story, "window", 0.5)
	story = _store(story, placed)
	var rebuilt := story.duplicate(true)
	rebuilt["blocks"] = [{"block_id": "block_rebuilt", "rect": Rect2(0, 0, 6, 4)}]

	var result := FacadeOpenings.reattach(rebuilt)
	var outcome: Dictionary = (result["outcomes"] as Array)[0]
	check_eq(StringName(str(outcome["outcome"])), FacadeRuns.OUTCOME_REBOUND, "the rebuild rebinds the opening")
	check_eq(StringName(str(outcome["state"])), FacadeOpenings.STATE_PLACED, "the rebound opening is placed")
	check_true(str(outcome["reason"]).contains("rebuilt"), "the reason explains the rebind")
	var rows := _rows(result)
	var anchor: Dictionary = rows[0]["anchor"]
	check_eq(str(anchor["source"]), "block_rebuilt", "the anchor now names the new wall")
	var rebound_story := FacadeOpenings.with_rows(rebuilt, rows)
	var evaluation := FacadeOpenings.evaluate(rebound_story)
	check_false(bool(evaluation["blocking"]), "the rebound story validates")
	check_almost(float(_descriptor(evaluation, StringName(str(outcome["opening_id"])))["cut"]["centre"].x), 3.0,
		0.001, "the rebound keeps the visible position")


func test_split_and_buried_walls_report_named_outcomes() -> void:
	# A crossing block buries the middle of a wall, leaving two remaining runs.
	var story := _story(Rect2(0, 0, 12, 4))
	var left := _place(story, "window", 0.1)
	check_true(bool(left["ok"]), "the left window is placed")
	story = _store(story, left)
	var middle := _place(story, "window", 0.5)
	check_true(bool(middle["ok"]), "the middle window is placed")
	story = _store(story, middle)
	var split_story := _add_block(story, "block_cross", Rect2(4, -1, 4, 2))

	var split := FacadeOpenings.reattach(split_story)
	var outcomes: Array = split["outcomes"]
	check_eq(outcomes.size(), 2, "both openings are reported")
	var left_outcome: Dictionary = outcomes[0]
	var middle_outcome: Dictionary = outcomes[1]
	check_eq(StringName(str(left_outcome["outcome"])), FacadeRuns.OUTCOME_SPLIT, "the remaining run is a split")
	check_eq(StringName(str(left_outcome["state"])), FacadeOpenings.STATE_PLACED, "the left window stays placed")
	check_eq(StringName(str(middle_outcome["outcome"])), FacadeRuns.OUTCOME_SPLIT, "the buried middle is a split")
	check_eq(StringName(str(middle_outcome["state"])), FacadeOpenings.STATE_DETACHED, "the middle window is detached")
	check_eq(StringName(str(middle_outcome["reason_code"])), FacadeRuns.CODE_ANCHOR_SPLIT, "the split code is stable")
	check_eq((split["rows"] as Array).size(), 2, "both rows are kept")

	# A block that covers the whole wall face buries it outright.
	var covered := _story(Rect2(0, 0, 12, 4))
	var buried_place := _place(covered, "window", 0.5)
	covered = _store(covered, buried_place)
	var buried_story := _add_block(covered, "block_cover", Rect2(0, -2, 12, 2))
	var buried := FacadeOpenings.reattach(buried_story)
	var buried_outcome: Dictionary = (buried["outcomes"] as Array)[0]
	check_eq(StringName(str(buried_outcome["outcome"])), FacadeRuns.OUTCOME_BURIED, "the buried face is named")
	check_eq(StringName(str(buried_outcome["reason_code"])), FacadeRuns.CODE_ANCHOR_BURIED, "the buried code is stable")
	check_eq(StringName(str(buried_outcome["state"])), FacadeOpenings.STATE_DETACHED, "a buried opening is detached")
	check_true(str(buried_outcome["reason"]).contains("buried"), "the reason says buried")


# --- wall shapes -------------------------------------------------------------


func test_straight_45_and_curved_fits() -> void:
	# A 45-degree free-standing wall keeps its own tangent.
	var diagonal := _wall_story(Vector2(0, 0), Vector2(6, 6))
	var runs := _runs(diagonal)
	check_eq(runs.size(), 1, "the diagonal wall is one run")
	check_almost(float(runs[0]["length"]), 8.4853, 0.001, "the diagonal run is 6 x sqrt(2) m")
	var window := _place(diagonal, "window", 0.5, -1, {}, "comp_wall", "wall")
	check_true(bool(window["ok"]), "a window fits the 45-degree wall")
	var diagonal_story := _store(diagonal, window)
	var diagonal_eval := FacadeOpenings.evaluate(diagonal_story)
	check_false(bool(diagonal_eval["blocking"]), "the diagonal fit validates")
	var diagonal_descriptor := _descriptor(diagonal_eval,
		StringName(str(FacadeOpenings.read(diagonal_story)[0]["opening_id"])))
	check_almost(float(diagonal_descriptor["cut"]["normal"].x), 0.7071, 0.001, "the normal follows the 45-degree face")
	check_almost(float(diagonal_descriptor["cut"]["normal"].z), -0.7071, 0.001, "the normal is square to the run")
	check_almost(float(diagonal_descriptor["cut"]["start"].distance_to(diagonal_descriptor["cut"]["end"])), 1.2,
		0.001, "the chord along the diagonal wall is the opening width")

	# A curved wall fits tangentially and facets its glass.
	var story := _story(Rect2(0, 0, 6, 4), 3.6)
	var bulge := 0.25
	var chord := 4.0
	var radius := chord * (1.0 + 4.0 * bulge * bulge) / (8.0 * bulge)
	var sweep := 2.0 * asin(clampf(chord / (2.0 * radius), 0.0, 1.0))
	var arc_length := radius * sweep
	var curves: Array = [{
		"source_id": "curve_arc",
		"a": Vector2(0, 0),
		"b": Vector2(4, 0),
		"bulge": bulge,
		"height": 3.6,
	}]
	var arc_runs := _runs(story, curves)
	var arc_run: Dictionary = {}
	for run in arc_runs:
		if StringName(str(run["source_id"])) == &"curve_arc":
			arc_run = run
	check_false(arc_run.is_empty(), "the curve becomes a run")
	check_almost(float(arc_run["length"]), arc_length, 0.01, "the curve length is analytic")
	check_true(absf(float(arc_run["arc_bulge"])) > 0.0, "the run keeps its bulge")

	var storefront := _place(story, "storefront", 0.5, -1, {"width": 3.0}, "curve_arc", "curve", curves)
	check_true(bool(storefront["ok"]), "a storefront fits the curve")
	var curved_story := _store(story, storefront)
	var curved_eval := FacadeOpenings.evaluate(curved_story, curves)
	check_false(bool(curved_eval["blocking"]), "the curved fit validates")
	var curved := _descriptor(curved_eval, StringName(str(FacadeOpenings.read(curved_story)[0]["opening_id"])))
	check_true(bool(curved["cut"]["arc"]), "the descriptor knows the cut is on a curve")
	check_almost(float(curved["cut"]["width"]), 3.0, 0.001, "the width is measured along the arc")
	var normals: Dictionary = {}
	var glass_area := 0.0
	for raw in curved["panels"] as Array:
		var panel: Dictionary = raw
		if StringName(str(panel["slot"])) != &"glass":
			continue
		var normal: Vector3 = panel["normal"]
		normals["%.3f|%.3f" % [normal.x, normal.z]] = true
		glass_area += float(panel["area_m2"])
	check_true(normals.size() >= 2, "the curved glass is faceted, so it follows the tangent")
	check_lt(absf(glass_area - 3.0 * 2.6), 0.4, "the faceted glass area is close to the arc area")

	var oversized := _place(story, "storefront", 0.5, -1, {"width": 5.0}, "curve_arc", "curve", curves)
	check_false(bool(oversized["ok"]), "a storefront wider than the arc is refused")
	check_eq(StringName(str(oversized["reason_code"])), FacadeOpenings.CODE_OVERSIZED, "the arc length is the limit")


# --- edit operations ---------------------------------------------------------


func test_move_repeat_and_remove() -> void:
	var story := _story(Rect2(0, 0, 12, 4))
	var placed := _place(story, "window", 0.1)
	check_true(bool(placed["ok"]), "the seed window is placed")
	story = _store(story, placed)
	var seed_id := StringName(str(FacadeOpenings.read(story)[0]["opening_id"]))

	var repeated := FacadeOpenings.repeat_openings(story, seed_id, {"count": 3, "spacing_m": 2.0})
	check_true(bool(repeated["ok"]), "the repeat places copies")
	check_eq((repeated["added"] as Array).size(), 3, "three copies are added")
	check_eq(int(repeated["skipped"]), 0, "nothing was skipped at 2 m spacing")
	story = FacadeOpenings.with_rows(story, _rows(repeated))
	check_eq(FacadeOpenings.read(story).size(), 4, "four openings are stored")
	var ids: Dictionary = {}
	for row in FacadeOpenings.read(story):
		ids[StringName(str(row["opening_id"]))] = true
	check_eq(ids.size(), 4, "every repeat has a unique id")

	var blocked_repeat := FacadeOpenings.repeat_openings(story, seed_id, {"count": 2, "spacing_m": 2.0})
	check_false(bool(blocked_repeat["ok"]), "a repeat onto occupied positions adds nothing")
	check_eq(int(blocked_repeat["skipped"]), 2, "both slots are reported as skipped")
	check_eq((blocked_repeat["issues"] as Array).size(), 1, "one repeat advisory is raised")
	check_eq(StringName(str((blocked_repeat["issues"] as Array)[0]["code"])), FacadeOpenings.CODE_REPEAT_SKIPPED,
		"the advisory names the skipped repeats")

	var last_id := StringName(str(FacadeOpenings.read(story)[3]["opening_id"]))
	var moved := FacadeOpenings.move(story, last_id, {"anchor": _anchor("block_shell", 0, 0.9)})
	check_true(bool(moved["ok"]), "the last copy moves")
	var moved_row: Dictionary = FacadeOpenings.read(FacadeOpenings.with_rows(story, _rows(moved)))[3]
	check_almost(float(moved_row["anchor"]["t"]), 0.9, 0.001, "the anchor records the new position")
	check_almost(float(moved_row["width"]), 1.2, 0.001, "moving keeps the width")
	var moved_eval := FacadeOpenings.evaluate(FacadeOpenings.with_rows(story, _rows(moved)))
	check_almost(float(_descriptor(moved_eval, last_id)["cut"]["centre"].x), 10.8, 0.001,
		"the moved opening sits at 10.8 m")

	var bad_move := FacadeOpenings.move(story, last_id, {"anchor": _anchor("block_shell", 0, 0.3)})
	check_false(bool(bad_move["ok"]), "a move onto another opening is refused")
	check_eq(StringName(str(bad_move["reason_code"])), FacadeOpenings.CODE_OVERLAP, "the move names the overlap")

	var removed := FacadeOpenings.remove(story, seed_id)
	check_true(bool(removed["ok"]), "the seed opening is removed")
	check_eq(FacadeOpenings.read(FacadeOpenings.with_rows(story, _rows(removed))).size(), 3,
		"exactly one opening is gone")
	var second_remove := FacadeOpenings.remove(FacadeOpenings.with_rows(story, _rows(removed)), seed_id)
	check_false(bool(second_remove["ok"]), "removing the same id twice is refused")


# --- paint scope -------------------------------------------------------------


func test_paint_changes_only_the_requested_scope() -> void:
	var story := _story()
	var placed := _place(story, "window", 0.5)
	story = _store(story, placed)
	var runs := _runs(story)
	var south := _run_for_side(runs, 0)
	var east := _run_for_side(runs, 1)
	var south_id := StringName(str(south["run_id"]))
	var east_id := StringName(str(east["run_id"]))

	var base := FacadeFinishes.resolve(story, [], {"facade": "brick"})
	check_eq(_face_finish(base, south_id, &"outward", &"wall_field"), &"masonry_brick",
		"the unpainted wall resolves to the brick finish")

	var whole := FacadeFinishes.paint(story, {
		"slot": &"wall_field", "finish_id": &"timber_board", "scope": &"story",
	})
	check_true(bool(whole["ok"]), "a story paint is accepted")
	story = FacadeFinishes.with_rows(story, _rows(whole))
	var story_paint := FacadeFinishes.resolve(story, [], {"facade": "brick"})
	check_eq(_face_finish(story_paint, south_id, &"outward", &"wall_field"), &"timber_board",
		"the story paint covers the outward face")
	check_eq(_face_finish(story_paint, south_id, &"inward", &"wall_field"), &"timber_board",
		"the story paint covers the inward face")

	var perimeter := FacadeFinishes.paint(story, {
		"slot": &"wall_field", "finish_id": &"siding_lap", "scope": &"perimeter",
	})
	check_true(bool(perimeter["ok"]), "a perimeter paint is accepted")
	story = FacadeFinishes.with_rows(story, _rows(perimeter))
	var shell_paint := FacadeFinishes.resolve(story, [], {"facade": "brick"})
	check_eq(_face_finish(shell_paint, south_id, &"outward", &"wall_field"), &"siding_lap",
		"the perimeter paint covers the outward face")
	check_eq(_face_finish(shell_paint, east_id, &"outward", &"wall_field"), &"siding_lap",
		"the perimeter paint covers every outward face")
	check_eq(_face_finish(shell_paint, south_id, &"inward", &"wall_field"), &"timber_board",
		"the perimeter paint leaves the inward face alone")

	var face_request := {
		"slot": &"wall_field",
		"finish_id": &"stucco_fine",
		"scope": &"face",
		"anchor": _anchor("block_shell", 0, 0.5),
	}
	var preview := FacadeFinishes.preview(story, face_request)
	check_true(bool(preview["ok"]), "the face paint previews")
	var changed: Array = preview["changed"]
	check_eq(changed.size(), 1, "the preview changes only the named slot")
	check_eq(StringName(str((changed[0] as Dictionary)["slot"])), &"wall_field", "the changed slot is the wall field")
	var same_face := true
	for raw in changed:
		var row: Dictionary = raw
		if StringName(str(row["run_id"])) != south_id or StringName(str(row["face"])) != &"outward":
			same_face = false
	check_true(same_face, "the preview touches only the requested face")

	var face_paint := FacadeFinishes.paint(story, face_request)
	check_true(bool(face_paint["ok"]), "the face paint is accepted")
	story = FacadeFinishes.with_rows(story, _rows(face_paint))
	var final := FacadeFinishes.resolve(story, [], {"facade": "brick"})
	check_eq(_face_finish(final, south_id, &"outward", &"wall_field"), &"stucco_fine",
		"the face paint wins over the perimeter paint")
	check_eq(_face_finish(final, south_id, &"inward", &"wall_field"), &"timber_board",
		"the other face of the same wall is unchanged")
	check_eq(_face_finish(final, east_id, &"outward", &"wall_field"), &"siding_lap",
		"another wall is unchanged")
	check_eq(_face_finish(final, south_id, &"outward", &"trim"), &"masonry_brick",
		"painting the wall field leaves the trim slot alone")

	var painted_area := _face_area(final, south_id, &"outward", &"wall_field")
	check_almost(painted_area, 6.0 * 2.8 - 1.2 * 1.2, 0.001,
		"the painted area is net of the window cut")
	check_almost(_face_area(final, south_id, &"outward", &"wall_field") + 1.44,
		float(south["length"]) * float(south["height"]), 0.001,
		"the gross face area is the run length times its height")

	var palette := FacadeFinishes.palette(story)
	check_eq(StringName(str(palette.get("wall_field", ""))), &"stucco_fine",
		"the palette reports the last wall field choice")

	var bad_slot := FacadeFinishes.paint(story, {
		"slot": &"glass", "finish_id": &"stucco_fine", "scope": &"story",
	})
	check_false(bool(bad_slot["ok"]), "glass is not a wall paint slot")
	check_eq(StringName(str(bad_slot["reason_code"])), FacadeFinishes.CODE_BAD_SLOT, "the slot is named")

	var bad_finish := FacadeFinishes.paint(story, {
		"slot": &"wall_field", "finish_id": &"unobtainium", "scope": &"story",
	})
	check_false(bool(bad_finish["ok"]), "an unknown finish is refused")

	var bad_face := FacadeFinishes.paint(story, {
		"slot": &"wall_field", "finish_id": &"stucco_fine", "scope": &"face",
	})
	check_false(bool(bad_face["ok"]), "a face paint without an anchor is refused")
	check_eq(StringName(str(bad_face["reason_code"])), FacadeFinishes.CODE_FACE_MISSING, "the face is named")

	var bad_scope := FacadeFinishes.paint(story, {
		"slot": &"wall_field", "finish_id": &"stucco_fine", "scope": &"roof",
	})
	check_false(bool(bad_scope["ok"]), "an unknown scope is refused")


# --- persistence and composition --------------------------------------------


func test_rows_round_trip_through_authoring_and_json() -> void:
	var story := _story()
	var placed := _place(story, "window", 0.5)
	story = _store(story, placed)
	story = FacadeFinishes.with_rows(story, _rows(FacadeFinishes.paint(story, {
		"slot": &"wall_field", "finish_id": &"stucco_fine", "scope": &"story",
	})))
	var features: Dictionary = story["features"]
	check_true(features["openings"] is Array, "the opening rows are a plain array")
	var row: Dictionary = (features["openings"] as Array)[0]
	check_true(row["opening_id"] is String, "the id is a primitive string")
	check_true(row["width"] is float, "the width is a primitive number")
	var anchor: Dictionary = row["anchor"]
	check_true(anchor["source"] is String, "the anchor source is a string")
	var witness: Dictionary = anchor["witness"]
	check_true((witness["start"] as Array)[0] is float, "the witness is primitive floats")

	# The authoring encoder that BC2.1 ships carries the rows unchanged.
	var authoring := ExteriorAssembly.authoring_from_snapshot({
		"title": "Facade round trip",
		"stories": [story],
		"features": {"site": []},
	})
	var restored := ExteriorAssembly.snapshot_from_authoring(authoring)
	var restored_story: Dictionary = (restored["stories"] as Array)[0]
	var restored_rows := FacadeOpenings.read(restored_story)
	check_eq(restored_rows.size(), 1, "the opening survives the authoring round trip")
	check_almost(float(restored_rows[0]["width"]), 1.2, 0.001, "the width survives the round trip")
	check_eq(FacadeFinishes.read(restored_story).size(), 1, "the paint survives the authoring round trip")

	# JSON import (sharing) turns every number into a float; the rows still read.
	var text := JSON.stringify(features)
	check_false(text.is_empty(), "the features export to JSON text")
	var parsed: Variant = JSON.parse_string(text)
	check_true(parsed is Dictionary, "the JSON parses back")
	if parsed is Dictionary:
		var imported := _story()
		imported["features"] = parsed
		var imported_rows := FacadeOpenings.read(imported)
		check_eq(imported_rows.size(), 1, "the JSON rows read back")
		check_almost(float(imported_rows[0]["width"]), 1.2, 0.001, "the JSON width is a float and still 1.2")
		var evaluation := FacadeOpenings.evaluate(imported)
		check_false(bool(evaluation["blocking"]), "the imported opening validates")

	# A malformed row is dropped; an unknown kind is kept and reported.
	var dirty := _story()
	var dirty_features := {"openings": [
		{"kind": "window"},
		{"opening_id": "open_bad", "kind": "skylight", "anchor": _anchor()},
	], "finishes": []}
	dirty["features"] = dirty_features
	check_eq(FacadeOpenings.read(dirty).size(), 1, "a row without an id is dropped")
	var dirty_eval := FacadeOpenings.evaluate(dirty)
	check_true(bool(dirty_eval["blocking"]), "the unknown kind blocks")
	check_true(_issue_codes(dirty_eval["issues"] as Array).has(FacadeOpenings.CODE_BAD_KIND),
		"the unknown kind is named")

	# The assembly entry point copies the feature buckets into blueprint.authoring.
	var assembled := ExteriorAssembly.assemble({
		"title": "Facade assembled",
		"stories": [story],
		"features": {"site": []},
	})
	var blueprint: BuildingBlueprint = assembled["blueprint"]
	check_true(blueprint != null, "the story assembles to a blueprint")
	if blueprint != null:
		var authored_story: Dictionary = (blueprint.authoring["stories"] as Array)[0]
		var authored_features: Dictionary = authored_story["features"]
		check_eq((authored_features["openings"] as Array).size(), 1,
			"the assembled blueprint keeps the opening rows")
		check_eq((authored_features["finishes"] as Array).size(), 1,
			"the assembled blueprint keeps the paint rows")


func test_finish_invoice_bills_only_painted_slots() -> void:
	var story := _story()
	story = _store(story, _place(story, "window", 0.5))
	var south_id := StringName(str(_run_for_side(_runs(story), 0)["run_id"]))

	var bare := FacadeFinishes.resolve(story)
	check_eq(int(bare["cost_cents"]), 0, "a wall with no paint row is already in the shell price")
	check_eq((bare["quantities"] as Array).size(), 0, "the base finish adds no invoice line")

	var field := FacadeFinishes.paint(story, {
		"slot": &"wall_field", "finish_id": &"stucco_fine", "scope": &"story",
	})
	check_true(bool(field["ok"]), "a story field paint is accepted")
	story = FacadeFinishes.with_rows(story, _rows(field))
	var painted := FacadeFinishes.resolve(story)
	# The south run is 6 x 2.8 = 16.8 m2, less the 1.2 x 1.2 window: 15.36 m2 per
	# face. The story paint bills all four runs on both faces: 20 x 2.8 = 56 m2,
	# less one cut, twice: 109.12 m2 at $9.00 = $982.08.
	check_eq(int(painted["cost_cents"]), 98208, "the field is billed once per face, net of the cut")
	check_almost(_face_area(painted, south_id, &"outward", &"wall_field"), 15.36, 0.01,
		"the outward face is net of the cut")
	check_almost(_face_area(painted, south_id, &"inward", &"wall_field"), 15.36, 0.01,
		"the inward face is net of the same through-cut")

	var trim := FacadeFinishes.paint(story, {
		"slot": &"trim", "finish_id": &"stucco_fine", "scope": &"face",
		"anchor": _anchor("block_shell", 0, 0.5),
	})
	check_true(bool(trim["ok"]), "a face trim paint is accepted")
	story = FacadeFinishes.with_rows(story, _rows(trim))
	var trimmed := FacadeFinishes.resolve(story)
	# The trim is a 0.12 m band on one 6 m face: 0.72 m2, not 6 x 2.8 m.
	check_almost(_face_area(trimmed, south_id, &"outward", &"trim"), 0.72, 0.001,
		"a band slot is billed as a band")
	check_eq(int(trimmed["cost_cents"]), 98856, "the trim adds only its band")


func test_band_openings_fit_above_a_door() -> void:
	var story := _story()
	var door := _place(story, "door", 0.5)
	check_true(bool(door["ok"]), "the door is placed")
	story = _store(story, door)

	var transom := _place(story, "transom", 0.5)
	check_true(bool(transom["ok"]), "a transom fits above the door")
	check_eq(StringName(str(transom["reason_code"])), &"", "the transom raises no refusal")
	story = _store(story, transom)
	check_eq(FacadeOpenings.read(story).size(), 2, "both rows are stored")

	var window := _place(story, "window", 0.5, 0, {"sill": 0.2})
	check_false(bool(window["ok"]), "a window in the same height band is refused")
	check_eq(StringName(str(window["reason_code"])), FacadeOpenings.CODE_OVERLAP,
		"the overlap is named")


func test_module_composes_and_describes() -> void:
	var story := _story()
	var placed := _place(story, "window", 0.5)
	story = _store(story, placed)
	var evaluation := FacadeModule.evaluate(story, [], {"facade": "brick"})
	check_false(bool(evaluation["blocking"]), "the module evaluation is clean")
	check_eq((evaluation["tab_ids"] as Array).size(), 2, "the module owns two tabs")
	check_true(int(evaluation["facade_cents"]) > 0, "the facade subtotal is integer cents")
	check_true((evaluation["runs"] as Array).size() == 4, "the module publishes the wall runs")

	var summary: Dictionary = FacadeModule.summarize(evaluation)
	check_eq(int(summary["openings"]), 1, "the summary counts one opening")
	check_eq(int(summary["detached"]), 0, "the summary counts no detached openings")
	check_eq(int(summary["paint_records"]), 0, "no paint is recorded yet")
	check_almost(float(summary["painted_area_m2"]), 0.0, 0.001,
		"an unpainted wall is already in the shell price, so no finish area is billed")

	var descriptor := _descriptor(evaluation["openings"], StringName(str(FacadeOpenings.read(story)[0]["opening_id"])))
	check_false(descriptor.is_empty(), "the module publishes the descriptor for the HUD")
	var rows: Array[Dictionary] = FacadeModule.describe_rows(descriptor)
	check_true(rows.size() >= 4, "the context panel gets type, size, sill and fit")
	check_eq(str(rows[0]["label"]), "Type", "the first row is the type")
	check_eq(str(rows[0]["value"]), "Window", "the type is the player label")
	check_eq(str(rows[1]["label"]), "Size", "the second row is the size")
	check_eq(str(rows[1]["value"]), "1.20 × 1.20 m", "the size is display text")
	check_eq(str(rows[2]["label"]), "Sill", "the sill row is present")
	var fit: Dictionary = rows[3]
	check_eq(str(fit["label"]), "Fit", "the fit row is present")
	check_eq(int(fit["tone"]), 1, "a clean placement reads as good")
	check_eq(FacadeModule.money_text(210_000), "$2,100.00", "money is formatted once, from integer cents")
	check_eq(FacadeModule.money_text(0), "$0.00", "zero formats cleanly")

	var request := {"kind": "door", "anchor": _anchor("block_shell", 0, 0.15)}
	var preview: Dictionary = FacadeModule.preview_opening(story, request)
	check_true(bool(preview["valid"]), "the hover preview is valid")
	check_eq(StringName(str(preview["descriptor"]["status"])), FacadeOpenings.STATE_PLACED,
		"the preview describes a placed cut")
	check_eq(FacadeOpenings.read(story).size(), 1, "the preview stores nothing")

	var overlap := {"kind": "window", "anchor": _anchor("block_shell", 0, 0.5)}
	var invalid: Dictionary = FacadeModule.preview_opening(story, overlap)
	check_false(bool(invalid["valid"]), "the preview reports the overlap before the click")
	check_eq(StringName(str(invalid["reason_code"])), FacadeOpenings.CODE_OVERLAP,
		"the preview carries the same reason code the commit would use")


# --- wave 3 fix pass: reversed walls and malformed anchors -------------------


func _descriptor_code(evaluation: Dictionary, opening_id: StringName) -> StringName:
	return StringName(str(_descriptor(evaluation, opening_id).get("reason_code", &"")))


func test_reversed_wall_keeps_the_opening_in_place() -> void:
	# A free-standing wall redrawn end-for-end under the same id: the window must
	# not move and must stay on the same physical face.
	var free_forward := _wall_story(Vector2(0, 6), Vector2(6, 6))
	var free_placed := _place(free_forward, "window", 0.25, -1, {}, "comp_wall", "wall")
	check_true(bool(free_placed["ok"]), "the window is placed on the free-standing wall")
	free_forward = _store(free_forward, free_placed)
	var free_id := StringName(str(FacadeOpenings.read(free_forward)[0]["opening_id"]))
	var free_before := _descriptor(FacadeOpenings.evaluate(free_forward), free_id)
	var free_reversed := _wall_story(Vector2(6, 6), Vector2(0, 6))
	free_reversed = FacadeOpenings.with_rows(free_reversed, FacadeOpenings.read(free_forward))
	var free_after := _descriptor(FacadeOpenings.evaluate(free_reversed), free_id)
	check_eq(StringName(str(free_after["status"])), FacadeOpenings.STATE_PLACED,
		"the redrawn wall keeps the window placed")
	check_almost(float((free_after["cut"]["centre"] as Vector3).distance_to(
		free_before["cut"]["centre"] as Vector3)), 0.0, 0.001,
		"the redrawn wall keeps the world position")
	check_almost(float((free_after["cut"]["normal"] as Vector3).dot(
		free_before["cut"]["normal"] as Vector3)), 1.0, 0.001,
		"the redrawn wall keeps the physical face")

	# The review's curve case: the same arc drawn from the other end. An extra run
	# has no story row, so its own drawing direction is the only frame there is.
	var curve_forward: Array = [{"source_id": "curve_arc", "a": Vector2(0, 0),
		"b": Vector2(6, 0), "bulge": 0.2, "height": 3.0}]
	var curve_reversed: Array = [{"source_id": "curve_arc", "a": Vector2(6, 0),
		"b": Vector2(0, 0), "bulge": -0.2, "height": 3.0}]
	var curve_story := {"story_id": "curve", "height": 3.0, "blocks": [], "components": [],
		"features": {"openings": [], "finishes": []}}
	var curve_added := FacadeOpenings.add(curve_story, {"kind": "window", "width": 1.0,
		"height": 1.2, "sill": 1.0, "anchor": {"source": "curve_arc", "source_kind": "curve",
		"side": -1, "t": 4.0 / 6.0, "face": "outward"}}, curve_forward)
	check_true(bool(curve_added["ok"]), "the window is placed on the curve")
	var curve_stored := FacadeOpenings.with_rows(curve_story,
		curve_added["rows"] as Array[Dictionary])
	var curve_id := StringName(str(FacadeOpenings.read(curve_stored)[0]["opening_id"]))
	var curve_before := _descriptor(FacadeOpenings.evaluate(curve_stored, curve_forward), curve_id)
	var curve_after := _descriptor(FacadeOpenings.evaluate(curve_stored, curve_reversed), curve_id)
	check_eq(StringName(str(curve_after["status"])), FacadeOpenings.STATE_PLACED,
		"the redrawn curve keeps the window placed")
	check_almost(float((curve_after["cut"]["centre"] as Vector3).distance_to(
		curve_before["cut"]["centre"] as Vector3)), 0.0, 0.001,
		"the redrawn curve keeps the world position")
	check_almost(float((curve_after["cut"]["normal"] as Vector3).dot(
		curve_before["cut"]["normal"] as Vector3)), 1.0, 0.001,
		"the redrawn curve keeps the physical face")

	# The same on a wall drawn along a block edge, before and after a split.
	var forward := _walled_story(Rect2(0, 0, 6, 4), Vector2(0, 0), Vector2(6, 0))
	var placed := _place(forward, "window", 0.25, -1, {}, "comp_wall", "wall")
	check_true(bool(placed["ok"]), "the window is placed on the forward wall")
	forward = _store(forward, placed)
	var opening_id := StringName(str(FacadeOpenings.read(forward)[0]["opening_id"]))
	check_eq(str(FacadeOpenings.read(forward)[0]["anchor"]["source"]), "comp_wall",
		"the opening anchors to the wall, not to the block behind it")
	var before := _descriptor(FacadeOpenings.evaluate(forward), opening_id)
	check_eq(StringName(str(before["status"])), FacadeOpenings.STATE_PLACED, "the forward window is placed")
	var centre: Vector3 = before["cut"]["centre"]
	var normal: Vector3 = before["cut"]["normal"]
	check_almost(centre.x, 1.5, 0.001, "the forward window sits 1.5 m from the first end")
	check_almost(normal.z, -1.0, 0.001, "the forward window faces the -z side")

	var reversed := _walled_story(Rect2(0, 0, 6, 4), Vector2(6, 0), Vector2(0, 0))
	reversed = FacadeOpenings.with_rows(reversed, FacadeOpenings.read(forward))
	var reversed_eval := FacadeOpenings.evaluate(reversed)
	var after := _descriptor(reversed_eval, opening_id)
	check_eq(StringName(str(after["status"])), FacadeOpenings.STATE_PLACED,
		"the reversed wall keeps the window placed")
	check_almost(float((after["cut"]["centre"] as Vector3).distance_to(centre)), 0.0, 0.001,
		"the reversed wall keeps the world position")
	check_almost(float((after["cut"]["normal"] as Vector3).dot(normal)), 1.0, 0.001,
		"the reversed wall keeps the physical face")
	check_eq(StringName(str(after["outcome"])), FacadeRuns.OUTCOME_KEPT,
		"a reversed wall does not report the opening as moved")

	# A face paint follows the same rule.
	var painted := FacadeFinishes.paint(forward, {
		"slot": &"wall_field",
		"finish_id": &"stucco_fine",
		"scope": &"face",
		"anchor": _anchor("comp_wall", -1, 0.5, &"outward", "wall"),
	})
	check_true(bool(painted["ok"]), "the face paint is accepted")
	forward = FacadeFinishes.with_rows(forward, painted["rows"])
	var reversed_painted := _walled_story(Rect2(0, 0, 6, 4), Vector2(6, 0), Vector2(0, 0))
	reversed_painted = FacadeOpenings.with_rows(reversed_painted, FacadeOpenings.read(forward))
	reversed_painted = FacadeFinishes.with_rows(reversed_painted, FacadeFinishes.read(forward))
	var forward_finish := FacadeFinishes.resolve(forward)
	var reversed_finish := FacadeFinishes.resolve(reversed_painted)
	check_false(bool(reversed_finish["blocking"]), "the reversed wall still resolves the paint")
	check_eq(int(reversed_finish["cost_cents"]), int(forward_finish["cost_cents"]),
		"the paint bills the same cents on the reversed wall")
	var painted_face := &""
	var painted_run: Dictionary = {}
	for raw in reversed_finish["faces"] as Array:
		var row: Dictionary = raw
		if StringName(str(row["finish_id"])) != &"stucco_fine":
			continue
		if StringName(str(row["source"])) != &"face":
			continue
		painted_face = StringName(str(row["face"]))
		painted_run = FacadeRuns.run_by_id(reversed_finish["runs"] as Array[Dictionary],
			StringName(str(row["run_id"])))
		break
	check_false(painted_face.is_empty(), "the face paint lands on a face")
	check_false(painted_run.is_empty(), "the painted run is published")
	var painted_normal := FacadeRuns.face_normal(painted_run, float(painted_run["length"]) * 0.5, painted_face)
	check_almost(painted_normal.dot(Vector2(normal.x, normal.z)), 1.0, 0.001,
		"the paint keeps the same physical side")

	# A crossing block splits both walls; the window stays on the same spot.
	var crossed_forward := forward.duplicate(true)
	(crossed_forward["blocks"] as Array).append({"block_id": "block_cross", "rect": Rect2(3, -1, 2, 2)})
	var crossed_reversed := reversed_painted.duplicate(true)
	(crossed_reversed["blocks"] as Array).append({"block_id": "block_cross", "rect": Rect2(3, -1, 2, 2)})
	var forward_split := _descriptor(FacadeOpenings.evaluate(crossed_forward), opening_id)
	var reversed_split := _descriptor(FacadeOpenings.evaluate(crossed_reversed), opening_id)
	check_eq(StringName(str(forward_split["outcome"])), FacadeRuns.OUTCOME_SPLIT,
		"the forward wall reports the split")
	check_eq(StringName(str(reversed_split["outcome"])), FacadeRuns.OUTCOME_SPLIT,
		"the reversed wall reports the split")
	check_almost(float((reversed_split["cut"]["centre"] as Vector3).distance_to(
		forward_split["cut"]["centre"] as Vector3)), 0.0, 0.001,
		"the split leaves the window in the same world position")
	check_almost(float((reversed_split["cut"]["normal"] as Vector3).dot(
		forward_split["cut"]["normal"] as Vector3)), 1.0, 0.001,
		"the split keeps the same physical face")


	# A free-standing wall rebuilt with a new id, drawn in the other order, still
	# binds the window to the same world point on the same face.
	var rebuilt_from := _wall_story(Vector2(6, 6), Vector2(0, 6))
	var rebuilt_placed := _place(rebuilt_from, "window", 0.25, -1, {}, "comp_wall", "wall")
	check_true(bool(rebuilt_placed["ok"]), "the window is placed on the redrawn wall")
	rebuilt_from = _store(rebuilt_from, rebuilt_placed)
	var rebuilt_id := StringName(str(FacadeOpenings.read(rebuilt_from)[0]["opening_id"]))
	var rebuilt_before := _descriptor(FacadeOpenings.evaluate(rebuilt_from), rebuilt_id)
	var rebuilt := rebuilt_from.duplicate(true)
	var rebuilt_wall: Dictionary = (rebuilt["components"] as Array)[0]
	rebuilt_wall["component_id"] = "comp_rebuilt"
	rebuilt_wall["a"] = Vector2(0, 6)
	rebuilt_wall["b"] = Vector2(6, 6)
	var rebound := FacadeOpenings.reattach(rebuilt)
	var rebound_outcome: Dictionary = (rebound["outcomes"] as Array)[0]
	check_eq(StringName(str(rebound_outcome["outcome"])), FacadeRuns.OUTCOME_REBOUND,
		"a rebuilt wall in the other order rebinds the window")
	check_eq(StringName(str(rebound_outcome["state"])), FacadeOpenings.STATE_PLACED,
		"the rebound window is placed")
	var rebound_story := FacadeOpenings.with_rows(rebuilt, rebound["rows"] as Array[Dictionary])
	var rebound_descriptor := _descriptor(FacadeOpenings.evaluate(rebound_story), rebuilt_id)
	check_almost(float((rebound_descriptor["cut"]["centre"] as Vector3).distance_to(
		rebuilt_before["cut"]["centre"] as Vector3)), 0.0, 0.001,
		"the rebound keeps the world position")
	check_almost(float((rebound_descriptor["cut"]["normal"] as Vector3).dot(
		rebuilt_before["cut"]["normal"] as Vector3)), 1.0, 0.001,
		"the rebound keeps the physical face")


func test_malformed_anchor_fields_are_classified_without_a_crash() -> void:
	var story := _story(Rect2(0, 0, 12, 4))
	var good := _place(story, "window", 0.25)
	check_true(bool(good["ok"]), "the seed window is placed")
	story = _store(story, good)
	var good_id := StringName(str(FacadeOpenings.read(story)[0]["opening_id"]))
	var painted := FacadeFinishes.paint(story, {
		"slot": &"wall_field",
		"finish_id": &"stucco_fine",
		"scope": &"story",
	})
	check_true(bool(painted["ok"]), "the story paint is stored")
	story = FacadeFinishes.with_rows(story, painted["rows"])

	var valid_rows: Array = [
		{"opening_id": "name_side", "kind": "window",
			"anchor": {"source": "block_shell", "source_kind": "block", "side": "south",
				"t": 0.75, "face": "outward"}},
		{"opening_id": "bad_witness", "kind": "window",
			"anchor": {"source": "block_shell", "source_kind": "block", "side": 0, "t": 0.9,
				"face": "outward", "witness": "oops"}},
	]
	var bad_rows: Array = [
		{"opening_id": "bad_side", "kind": "window",
			"anchor": {"source": "block_shell", "source_kind": "block", "side": "up",
				"t": 0.6, "face": "outward"}},
		{"opening_id": "bad_side_value", "kind": "window",
			"anchor": {"source": "block_shell", "source_kind": "block", "side": {"x": 1},
				"t": 0.6, "face": "outward"}},
		{"opening_id": "bad_t", "kind": "window",
			"anchor": {"source": "block_shell", "source_kind": "block", "side": 0,
				"t": "half", "face": "outward"}},
		{"opening_id": "bad_face", "kind": "window",
			"anchor": {"source": "block_shell", "source_kind": "block", "side": 0,
				"t": 0.6, "face": "sideways"}},
		{"opening_id": "bad_kind", "kind": "window",
			"anchor": {"source": "block_shell", "source_kind": "tower", "side": 0,
				"t": 0.6, "face": "outward"}},
		{"opening_id": "no_anchor", "kind": "window", "anchor": "nowhere"},
	]
	var control := story.duplicate(true)
	(control["features"]["openings"] as Array).append_array(valid_rows.duplicate(true))
	var full := story.duplicate(true)
	(full["features"]["openings"] as Array).append_array(valid_rows.duplicate(true))
	(full["features"]["openings"] as Array).append_array(bad_rows.duplicate(true))

	var evaluation := FacadeOpenings.evaluate(full)
	check_eq(StringName(str(_descriptor(evaluation, good_id)["status"])),
		FacadeOpenings.STATE_PLACED, "the valid window is still placed")
	check_almost(float(_descriptor(evaluation, good_id)["cut"]["centre"].x), 3.0, 0.001,
		"the valid window keeps its cut")

	var side_named := _descriptor(evaluation, &"name_side")
	check_eq(StringName(str(side_named["status"])), FacadeOpenings.STATE_PLACED,
		"a named side is accepted")
	check_almost(float(side_named["cut"]["centre"].x), 9.0, 0.001, "south maps to side 0")
	var repaired := _descriptor(evaluation, &"bad_witness")
	check_eq(StringName(str(repaired["status"])), FacadeOpenings.STATE_PLACED,
		"an unreadable witness is dropped, not fatal")
	var repaired_codes := _issue_codes(repaired["issues"] as Array)
	check_true(repaired_codes.has(FacadeRuns.CODE_ANCHOR_BAD_WITNESS),
		"the dropped witness is reported as advice")

	var expected := {
		"bad_side": FacadeRuns.CODE_ANCHOR_BAD_SIDE,
		"bad_side_value": FacadeRuns.CODE_ANCHOR_BAD_SIDE,
		"bad_t": FacadeRuns.CODE_ANCHOR_BAD_T,
		"bad_face": FacadeRuns.CODE_ANCHOR_BAD_FACE,
		"bad_kind": FacadeRuns.CODE_ANCHOR_BAD_KIND,
		"no_anchor": FacadeRuns.CODE_ANCHOR_EMPTY,
	}
	for opening_id in expected.keys():
		var descriptor := _descriptor(evaluation, StringName(opening_id))
		check_eq(StringName(str(descriptor["status"])), FacadeOpenings.STATE_DETACHED,
			"%s is detached" % opening_id)
		check_eq(_descriptor_code(evaluation, StringName(opening_id)), StringName(expected[opening_id]),
			"%s carries its own code" % opening_id)

	var control_paint := FacadeFinishes.resolve(control)
	var full_paint := FacadeFinishes.resolve(full)
	check_false(bool(full_paint["blocking"]), "the paint still resolves cleanly")
	check_eq(int(full_paint["cost_cents"]), int(control_paint["cost_cents"]),
		"malformed anchors do not poison the paint invoice")
	check_eq((full_paint["faces"] as Array).size(), (control_paint["faces"] as Array).size(),
		"the malformed rows add no paint face")