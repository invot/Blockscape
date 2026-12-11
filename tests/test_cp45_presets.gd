extends "res://tests/TestCase.gd"
## CP4.5 - the five original starter presets.
## Seams: `PresetLibrary.list()`, `PresetLibrary.apply(id, params, boundary)` and the real
## Wave 1 kernels (`StreetSynth`, `BlockExtractor`, `LotTiler`) on ONE canonical fixture,
## so "distinctive" and "deterministic" are measured against identical input.
##
## Everything here is plain data; nothing compares pixels.

const LIB := preload("res://systems/community/generation/PresetLibrary.gd")
const PRESET_DIR := "res://data/community/presets"
const EXPECTED_IDS: Array[StringName] = [
	&"garden_suburb", &"alley_grid", &"courts", &"town_centre", &"row_streets",
]
const VALID_LOT_KINDS: Array[StringName] = [&"lot", &"gap", &"path", &"commons"]
const MIN_JUNCTION_DEG := 45.0


# --- fixtures ---------------------------------------------------------------


func _params(seed: int = 4242) -> Dictionary:
	var params := PlanParams.default_dict()
	params["seed"] = seed
	return params


## The canonical 160 x 120 m fixture, evaluated with the preset's own parameters and
## scaled zone templates through the real pipeline (`PlanEvaluator`, which runs
## StreetSynth, BlockExtractor, AlleyCarver and LotTiler): the evaluation a commit quotes.
## The seed is the plan default (or the preset's own fixed seed), so "the same fixture"
## means the same seed too.
func _generate(id: StringName) -> Dictionary:
	var boundary: PackedVector2Array = LIB.canonical_boundary()
	var applied: Dictionary = LIB.apply(id, PlanParams.default_dict(), boundary)
	var result: Dictionary = PlanEvaluator.evaluate(
		LIB.canonical_snapshot(applied["params"], applied["zones"])
	)
	return {
		"applied": applied,
		"result": result,
		"graph": result.get("street_graph", {}),
		"blocks": result.get("blocks", []),
		"lots": result.get("lots", []),
	}


func _outward(points: PackedVector2Array, from_start: bool) -> Vector2:
	var origin := points[0] if from_start else points[points.size() - 1]
	var probe := Vector2.ZERO
	var walked := 0.0
	for i in range(1, points.size()):
		var index := i if from_start else points.size() - 1 - i
		var previous := index - 1 if from_start else index + 1
		walked += points[previous].distance_to(points[index])
		probe = points[index]
		if walked >= 2.5:
			break
	if probe.distance_squared_to(origin) < 0.0001:
		return Vector2.ZERO
	return (probe - origin).normalized()


## Minimum pairwise departure angle over the whole graph, vectors pointing away from
## each node (the CP1.3 invariant, re-measured here rather than trusted).
func _min_junction_angle(graph: Dictionary) -> float:
	var departures: Dictionary = {}
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var a_dir := _outward(points, true)
		var b_dir := _outward(points, false)
		if a_dir.length_squared() > 0.0:
			departures[edge["a"]] = departures.get(edge["a"], []) + [a_dir]
		if b_dir.length_squared() > 0.0:
			departures[edge["b"]] = departures.get(edge["b"], []) + [b_dir]
	var worst := 180.0
	for key in departures.keys():
		var rows: Array = departures[key]
		for i in rows.size():
			for j in range(i + 1, rows.size()):
				var left: Vector2 = rows[i]
				var right: Vector2 = rows[j]
				worst = minf(worst, rad_to_deg(acos(clampf(left.dot(right), -1.0, 1.0))))
	return worst


func _lots_of_block(lots: Array, block_key: StringName) -> Array:
	var out: Array = []
	for raw in lots:
		var lot: Dictionary = raw
		if StringName(lot.get("block_key", &"")) == block_key:
			out.append(lot)
	return out


func _thumbnail_signature(id: StringName) -> String:
	return var_to_str(LIB.thumbnail(id))


# --- catalog ----------------------------------------------------------------


func test_the_five_presets_load_and_sanitise() -> void:
	var rows: Array[Dictionary] = LIB.catalog()
	check_eq(rows.size(), 5, "five presets are catalogued")
	check_eq(LIB.ids(), EXPECTED_IDS, "ids are stable and in HUD order")
	for row in rows:
		var id := StringName(row["id"])
		check_true(not String(row["label"]).is_empty(), "%s has a label" % id)
		check_true(not String(row["description"]).is_empty(), "%s has copy" % id)
		var path := "%s/%s" % [PRESET_DIR, String(row["file"])]
		check_true(FileAccess.file_exists(path), "%s ships %s" % [id, path])
		var preset: PlanParams = LIB.get_preset(id)
		check_true(preset != null, "%s loads as a PlanParams Resource" % id)
		if preset == null:
			continue
		var before := preset.to_dict()
		preset.sanitise()
		check_eq(preset.to_dict(), before, "%s is authored inside every legal range" % id)
		check_eq(
			PlanParams.from_dict(before).to_dict(),
			before,
			"%s survives a save round-trip" % id
		)


# --- apply ------------------------------------------------------------------


func test_apply_writes_exactly_the_preset_keys() -> void:
	var base := _params()
	var before := base.duplicate(true)
	for id in EXPECTED_IDS:
		var applied: Dictionary = LIB.apply(id, base, LIB.canonical_boundary())
		check_true(bool(applied["ok"]), "%s applies" % id)
		var merged: Dictionary = applied["params"]
		var preset := LIB.get_preset(id)
		var source := preset.to_dict()
		var owned: Array = applied["keys"]
		check_eq(owned.size(), LIB.OWNED_KEYS.size(), "%s owns the pinned key set" % id)
		for key in PlanParams.param_keys():
			var name := String(key)
			if key == &"seed":
				continue
			if owned.has(key):
				check_eq(merged[name], source[name], "%s writes %s" % [id, name])
			else:
				check_eq(merged[name], before[name], "%s leaves %s alone" % [id, name])
		for key in applied["changed_keys"] as Array:
			check_true(owned.has(key), "%s changed_keys stays inside its own keys" % id)
	check_eq(base, before, "apply() never mutates the caller's Dictionary")


func test_the_seed_is_the_players_unless_the_preset_sets_one() -> void:
	for id in EXPECTED_IDS:
		var applied: Dictionary = LIB.apply(id, _params(777), LIB.canonical_boundary())
		var seed_value := int(applied["params"]["seed"])
		if bool(LIB.describe(id)["sets_seed"]):
			check_eq(seed_value, int(LIB.describe(id)["seed"]), "%s keeps its own seed" % id)
			check_true(seed_value != 777, "%s overrides the player's seed" % id)
		else:
			check_eq(seed_value, 777, "%s keeps the player's seed" % id)


# --- generation on the canonical fixture ------------------------------------


func test_every_preset_generates_a_tidy_plan_on_the_canonical_fixture() -> void:
	for id in EXPECTED_IDS:
		var run := _generate(id)
		var graph: Dictionary = run["graph"]
		var blocking := 0
		for raw in run["result"].get("issues", []) as Array:
			if StringName((raw as Dictionary).get("severity", &"")) == &"blocking":
				blocking += 1
		check_eq(blocking, 0, "%s reports no blocking issue" % id)
		check_true((graph.get("edges", []) as Array).size() >= 3, "%s lays streets" % id)
		check_almost(
			minf(_min_junction_angle(graph), MIN_JUNCTION_DEG),
			MIN_JUNCTION_DEG,
			0.01,
			"%s keeps every junction at 45 degrees or more" % id
		)
		var lots: Array = run["lots"]
		check_true(lots.size() >= 4, "%s produces a usable lot count (%d)" % [id, lots.size()])


func test_lots_tile_every_block_they_claim() -> void:
	for id in EXPECTED_IDS:
		var run := _generate(id)
		var blocks: Array = run["blocks"]
		var lots: Array = run["lots"]
		check_true(blocks.size() >= 1, "%s extracts blocks" % id)
		var block_keys: Array[StringName] = []
		for block in blocks:
			block_keys.append(StringName(block["key"]))
		var keys_seen: Dictionary = {}
		var bad_kind := 0
		var bad_winding := 0
		var orphan := 0
		for raw in lots:
			var lot: Dictionary = raw
			var key := StringName(lot.get("key", &""))
			if key == &"" or keys_seen.has(key):
				bad_kind += 1
			keys_seen[key] = true
			if not VALID_LOT_KINDS.has(StringName(lot.get("kind", &""))):
				bad_kind += 1
			if Geom2D.signed_area(lot.get("polygon", PackedVector2Array())) <= 0.0:
				bad_winding += 1
			if not block_keys.has(StringName(lot.get("block_key", &""))):
				orphan += 1
		check_eq(bad_kind, 0, "%s lot keys and kinds are commit-shaped" % id)
		check_eq(bad_winding, 0, "%s every lot ring is CCW in (x, z)" % id)
		check_eq(orphan, 0, "%s every lot belongs to an extracted block" % id)
		for block in blocks:
			var block_key := StringName(block["key"])
			var coverage := LotTiler.check_coverage(block, _lots_of_block(lots, block_key))
			check_true(
				bool(coverage["ok"]),
				"%s covers %s (err %.4f, untyped %d, overlaps %d, outside %d)" % [
					id,
					block_key,
					float(coverage["area_error_ratio"]),
					(coverage["untyped"] as Array).size(),
					(coverage["overlaps"] as Array).size(),
					(coverage["outside"] as Array).size(),
				]
			)
			check_true(
				float(coverage["area_error_ratio"]) <= LotTiler.COVERAGE_TOLERANCE,
				"%s area error on %s is inside the invariant" % [id, block_key]
			)


# --- zones ------------------------------------------------------------------


func test_zone_templates_scale_skip_and_validate() -> void:
	var boundary: PackedVector2Array = LIB.canonical_boundary()
	var town: Dictionary = LIB.apply(&"town_centre", _params(), boundary)
	check_eq((town["zones"] as Array).size(), 2, "Town Centre brings two zone templates")
	check_eq((town["zone_polygons"] as Array).size(), 2, "and their scaled polygons")
	check_true((town["notes"] as Array).is_empty(), "nothing was skipped on the canonical fixture")
	var seen: Dictionary = {}
	for raw in town["zones"] as Array:
		var record: Dictionary = raw
		check_eq(PlanRecords.validate(record), "", "zone record validates: %s" % record.get("key", &""))
		check_eq(StringName(record["kind"]), LIB.SET_ZONE_KIND, "a zone template is a set_zone record")
		check_true((record["edges"] as Array).size() >= 3, "a zone ring is closed and CCW")
		check_true(record["params"] is Dictionary, "a zone carries its plain params")
		check_true(not seen.has(record["key"]), "zone keys are unique")
		seen[record["key"]] = true
	for raw in town["zone_polygons"] as Array:
		var zone: Dictionary = raw
		var polygon: PackedVector2Array = zone["polygon"]
		check_true(Geom2D.signed_area(polygon) > 0.0, "%s is CCW" % zone["key"])
		check_true(absf(Geom2D.signed_area(polygon)) >= LIB.MIN_ZONE_AREA_M2, "%s is a real zone" % zone["key"])
		var inside := 0.0
		for piece in Geometry2D.intersect_polygons(boundary, polygon):
			inside += absf(Geom2D.signed_area(piece))
		check_almost(inside, absf(Geom2D.signed_area(polygon)), 1.0, "%s sits inside the boundary" % zone["key"])

	var tiny := PackedVector2Array([
		Vector2(-10.0, -10.0), Vector2(10.0, -10.0), Vector2(10.0, 10.0), Vector2(-10.0, 10.0),
	])
	var small: Dictionary = LIB.apply(&"town_centre", _params(), tiny)
	check_eq((small["zones"] as Array).size(), 0, "a 20 x 20 m boundary cannot fit the templates")
	check_true(not (small["notes"] as Array).is_empty(), "and the skip is explained")

	var no_boundary: Dictionary = LIB.apply(&"town_centre", _params())
	check_eq((no_boundary["zones"] as Array).size(), 0, "no boundary means no zones")
	check_true(not (no_boundary["notes"] as Array).is_empty(), "with a note, not a crash")

	for id in [&"garden_suburb", &"alley_grid", &"courts", &"row_streets"]:
		var applied: Dictionary = LIB.apply(id, _params(), boundary)
		check_eq((applied["zones"] as Array).size(), 0, "%s has no zone templates" % id)

	var kept: Dictionary = LIB.apply(&"town_centre", _params(), boundary, [&"town_centre_park"])
	check_eq((kept["zones"] as Array).size(), 1, "an existing zone key is not replaced")
	check_true(not (kept["notes"] as Array).is_empty(), "and the skip is explained")

	var unknown: Dictionary = LIB.apply(&"no_such_preset", _params(), boundary)
	check_true(not bool(unknown["ok"]), "an unknown id is refused")
	check_true(not String(unknown["reason"]).is_empty(), "with a reason")


# --- authored work survives a preset ----------------------------------------


func _manual_zone() -> CustomZonePlan:
	var corners := [Vector2(-30.0, -20.0), Vector2(-10.0, -20.0), Vector2(-10.0, 0.0), Vector2(-30.0, 0.0)]
	var zone := CustomZonePlan.new()
	zone.key = &"my_corner_shop"
	zone.category = CustomZonePlan.Category.COMMERCIAL
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		zone.edges.append(edge)
	zone.params = {&"typology": &"strip"}
	zone.sanitise()
	return zone


## Full-snapshot diff: a preset merge on an open plan changes `params` (owned keys only)
## and appends zones, and nothing else — manual zones, overrides, pins, counters and the
## saved key-to-id maps are byte-identical.
func test_preset_application_keeps_authored_zones_and_pins() -> void:
	var plan := CommunityPlan.from_snapshot(LIB.plan_snapshot(&"garden_suburb"))
	plan.zones.append(_manual_zone())
	plan.overrides.append({
		"kind": &"pin_station", "block_key": &"block_1", "edge_key": &"e1", "t": 0.5,
		"kind_after": &"lot",
	})
	plan.overrides.append({"kind": &"set_block_alley", "block_key": &"block_1", "on": true})
	plan.manual_counter = 9
	plan.key_to_parcel_ids = {&"block_1/lot_1": [&"parcel_1f"]}
	plan.sanitise()
	var overrides_before := plan.overrides.duplicate(true)
	var manual_counter_before := plan.manual_counter

	var before := plan.to_snapshot()
	var before_kept := before.duplicate(true)
	before_kept.erase("params")
	before_kept.erase("zones")
	var applied: Dictionary = LIB.apply_to_plan(plan, &"town_centre")
	check_true(bool(applied["ok"]), "the preset merges into the open plan")
	var after := plan.to_snapshot()
	var after_kept := after.duplicate(true)
	after_kept.erase("params")
	after_kept.erase("zones")
	check_eq(after_kept, before_kept, "only params and zones move: pins, overrides, counters, id maps are untouched")
	check_eq((after["overrides"] as Array).size(), 2, "both authored override records survive")
	check_eq(int(after["manual_counter"]), 9, "the manual key counter survives")
	check_eq(after["key_to_parcel_ids"], before["key_to_parcel_ids"], "the saved parcel ids survive")
	check_eq(after["entries"], before["entries"], "the entries are not rebuilt")

	var zones_after: Array = after["zones"] as Array
	check_eq(zones_after.size(), (before["zones"] as Array).size() + 2, "the two preset zones are appended")
	check_eq(zones_after[0], (before["zones"] as Array)[0], "the authored zone is byte-identical")
	check_eq(StringName((zones_after[0] as Dictionary)["key"]), &"my_corner_shop", "and it is still first")
	check_true((applied["zones_added"] as Array).size() == 2, "the result reports the zones it added")

	var params: Dictionary = after["params"]
	for key in LIB.OWNED_KEYS:
		check_eq(params[String(key)], LIB.apply(&"town_centre", PlanParams.default_dict(),
			LIB.canonical_boundary())["params"][String(key)], "%s comes from the preset" % key)
	check_eq(params["setbacks_m"], before["params"]["setbacks_m"], "an unowned parameter is untouched")

	var again: Dictionary = LIB.apply_to_plan(plan, &"town_centre")
	check_true(bool(again["ok"]), "a second click does not fail")
	check_eq((plan.to_snapshot()["zones"] as Array).size(), zones_after.size(), "no duplicate zones appear")
	check_true(not (again["notes"] as Array).is_empty(), "the already-present zones are noted")
	check_eq(plan.overrides.size(), 2, "the second click still leaves the pins alone")

	var plain: Dictionary = LIB.apply_to_plan(plan, &"garden_suburb")
	check_true(bool(plain["ok"]), "a zone-less preset merges too")
	check_eq((plan.to_snapshot()["zones"] as Array).size(), zones_after.size(), "and adds no zones")
	check_eq(plan.overrides, overrides_before, "nor touches the overrides")
	check_eq(plan.manual_counter, manual_counter_before, "nor the manual counter")


func test_a_caller_cannot_corrupt_the_catalogue() -> void:
	LIB.clear_cache()
	var signature := var_to_str(LIB.thumbnail(&"courts"))
	var stolen: Dictionary = LIB.thumbnail(&"courts")
	(stolen["counts"] as Dictionary)["lots"] = 999
	(stolen["lots"] as Array).clear()
	(stolen["streets"] as Array).append(PackedVector2Array([Vector2.ZERO, Vector2.ONE]))
	var boundary_copy: PackedVector2Array = stolen["boundary"]
	boundary_copy.clear()
	check_eq(var_to_str(LIB.thumbnail(&"courts")), signature, "editing a thumbnail copy leaves the cache intact")

	var rows: Array[Dictionary] = LIB.list()
	var row: Dictionary = rows[2]
	(row["thumbnail"] as Dictionary)["counts"]["lots"] = -1
	check_eq(var_to_str((LIB.list()[2] as Dictionary)["thumbnail"]), signature,
		"list rows are copies too, not the cache")

	var preset: PlanParams = LIB.get_preset(&"courts")
	preset.lot_width_m = 33.3
	preset.sanitise()
	var applied: Dictionary = LIB.apply(&"courts", PlanParams.default_dict(), LIB.canonical_boundary())
	check_almost(float(applied["params"]["lot_width_m"]), 24.0, 0.001,
		"editing a returned preset does not reach apply()")
	check_almost(LIB.get_preset(&"courts").lot_width_m, 24.0, 0.001,
		"get_preset always returns the authored copy again")

	var row_keys: Array = (LIB.catalog()[1] as Dictionary)["keys"]
	row_keys.clear()
	check_eq((LIB.apply(&"alley_grid", PlanParams.default_dict(), LIB.canonical_boundary())["keys"] as Array).size(),
		LIB.OWNED_KEYS.size(), "editing a catalog row cannot shrink a preset's key set")


# --- session handoff --------------------------------------------------------


func test_plan_snapshot_is_a_loadable_plan_with_the_presets_values() -> void:
	check_eq(LIB.presets().size(), 5, "the session's alias sees all five presets")
	for id in EXPECTED_IDS:
		var snapshot: Dictionary = LIB.plan_snapshot(id)
		check_true(not snapshot.is_empty(), "%s has a plan snapshot" % id)
		var plan := CommunityPlan.from_snapshot(snapshot)
		check_true(plan.is_closed(), "%s snapshot is a closed boundary" % id)
		check_almost(Geom2D.signed_area(ArcEdgeMath.boundary_polygon(snapshot["edges"])), 19200.0, 1.0,
			"%s snapshot keeps the 160 x 120 m fixture" % id)
		check_eq(plan.entries.size(), 2, "%s snapshot carries both road entries" % id)
		var applied: Dictionary = LIB.apply(id, PlanParams.default_dict(), LIB.canonical_boundary())
		check_eq(plan.params.to_dict(), applied["params"], "%s snapshot carries the preset's params" % id)
		check_eq(plan.zones.size(), (applied["zones"] as Array).size(),
			"%s snapshot carries its zone templates" % id)
		check_eq(var_to_str(plan.to_snapshot()), var_to_str(snapshot),
			"%s snapshot round-trips through CommunityPlan" % id)
	check_true(LIB.plan_snapshot(&"no_such_preset").is_empty(), "an unknown id has no plan snapshot")


# --- thumbnails -------------------------------------------------------------


func test_thumbnails_are_deterministic_and_distinctive() -> void:
	LIB.clear_cache()
	var first: Dictionary = {}
	for id in EXPECTED_IDS:
		first[id] = _thumbnail_signature(id)
		var thumb: Dictionary = LIB.thumbnail(id)
		check_true(bool(thumb["ok"]), "%s has a thumbnail" % id)
		check_true(int((thumb["counts"] as Dictionary)["lots"]) > 0, "%s thumbnail draws lots" % id)
		check_true((thumb["streets"] as Array).size() > 0, "%s thumbnail draws streets" % id)
		check_eq(
			(thumb["boundary"] as PackedVector2Array).size(),
			4,
			"%s thumbnail uses the canonical boundary" % id
		)
		check_true((thumb["blocks"] as Array).size() >= 1, "%s thumbnail carries its block rings" % id)
		for lot_polygon in thumb["lots"] as Array:
			check_true(
				Geom2D.signed_area(lot_polygon as PackedVector2Array) > 0.0,
				"%s thumbnail lot rings are CCW" % id
			)
		check_eq(var_to_str(LIB.thumbnail(id)), first[id], "%s stays warm between calls" % id)

	LIB.clear_cache()
	for id in EXPECTED_IDS:
		check_eq(_thumbnail_signature(id), first[id], "%s rebuilds byte-identically" % id)

	var signatures: Dictionary = {}
	var distinct := 0
	for id in EXPECTED_IDS:
		if not signatures.has(first[id]):
			signatures[first[id]] = true
			distinct += 1
	check_eq(distinct, EXPECTED_IDS.size(), "all five presets draw a distinct layout")
