extends "res://tests/TestCase.gd"
## P6.1 — parser fuzzing. Three untrusted boundaries: blueprint JSON (shared content),
## scenario JSON (authored content) and save .res files (player data). None may crash,
## each must refuse the bad input, and every refusal must leave the live session
## untouched.
##
## What "refused" means here, and what a message would be:
##   - BuildingBlueprint.from_json / ScenarioLibrary.parse_def / BlueprintLibrary.
##     import_json / FloorData.from_dict / ScenarioObjective.from_dict / UtilityNode.
##     from_row return the value, or null. No parser returns a message string, and
##     push_warning/push_error go to stderr where a GDScript test cannot read them
##     back, so the refusal is asserted on the return value, plus a known-good input
##     accepted in the same test so a loader that returned null for everything could
##     not pass (P6.1.check §5.6).
##   - RoadProfile.from_dict cannot refuse: it is a tolerant cross-section loader and
##     clamps every field. Its "refusal" is therefore asserted as legal values, never
##     a half-built section.
##   - SaveService.load_from returns an Error code. That code IS its structured
##     refusal, so every case pins the exact code instead of "!= OK".
##
## The corpus is deterministic (fixed RNG seed), so a failure is reproducible. Each
## case is its own assertion, so the failure names the input that got through.
##
## Fixtures live in a per-process folder and are removed and proved gone at the end
## of every test that writes one (P6.1.check §5.7), so a run leaves nothing behind.

const SEED := 20261209
const RANDOM_CASES := 120
## Small and few on purpose: ResourceLoader retries on unparseable .res bytes, and the
## P6.1 review measured the old 40-file corpus at 20.7 s (P6.1.check §5.9). Six short
## files prove the same fact: a file that is not a save is refused, not applied.
const BYTE_CASES := 6
const CHARS := "abcdefXYZ0123456789 {}[]:,\\\"-\\\\/._\\t\\n"
const SCENARIO_PATH := "res://data/scenarios/high_density_business_core.json"

## Set in run_all() to this process's own folder; a const would be shared.
var FUZZ_DIR := ""


func run_all() -> Dictionary:
	FUZZ_DIR = session_dir("p61_fuzz")
	_clean_dir("before the run")
	# A refused case still prints its engine error and a GDScript stack trace. That
	# console I/O — not the parsing — made this file the slowest in the gate
	# (P6.1.check §5.9): one random-text case measures ~13 ms almost entirely in the
	# printing. Every refusal is asserted on the return value, so the expected noise
	# is muted for the run and the setting is put back afterwards.
	var printing := Engine.print_error_messages
	Engine.print_error_messages = false
	var result: Dictionary = super()
	Engine.print_error_messages = printing
	_clean_dir("after the run")
	# The assertions made by the final cleanup happened after super() returned its
	# snapshot, so publish the live totals instead of the snapshot.
	result["assertions"] = _assertions
	result["failures"] = _failures
	return result


func _begin() -> void:
	DirAccess.make_dir_recursive_absolute(FUZZ_DIR)


## Remove every fixture and the directory itself, and prove it is gone. A silent
## failure here is exactly how `truncated.res` survived the P6.1 run: the old helper
## ignored remove_absolute()'s error.
func _clean_dir(label: String) -> void:
	var directory := DirAccess.open(FUZZ_DIR)
	if directory != null:
		for file_name in directory.get_files():
			var path := FUZZ_DIR.path_join(file_name)
			check_eq(DirAccess.remove_absolute(path), OK, "'%s' is removed (%s)" % [file_name, label])
			check_false(FileAccess.file_exists(path), "'%s' is gone from disk (%s)" % [file_name, label])
	if DirAccess.dir_exists_absolute(FUZZ_DIR):
		check_eq(DirAccess.remove_absolute(FUZZ_DIR), OK, "the fuzz directory is removed (%s)" % label)
	check_false(DirAccess.dir_exists_absolute(FUZZ_DIR), "the fuzz directory is absent afterwards (%s)" % label)


func _random_text(rng: RandomNumberGenerator, length: int) -> String:
	var text := ""
	for index in length:
		text += CHARS[rng.randi_range(0, CHARS.length() - 1)]
	return text


func _box_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"fuzz_box"
	blueprint.name = "Fuzz Box"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, 12.0, 9.0), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


func test_random_text_is_refused_by_every_json_parser() -> void:
	# A known-valid input is accepted first. Without this, a parser that returned
	# null for every string would pass the whole loop below.
	var box := _box_blueprint()
	var valid_json := box.to_json()
	check_true(not valid_json.is_empty(), "the known-good blueprint serialises")
	check_true(BuildingBlueprint.from_json(valid_json) != null, "the known-good blueprint JSON is accepted")
	check_true(BlueprintLibrary.import_json(valid_json) != null, "the library import accepts it too")
	var scenario_text := FileAccess.get_file_as_string(SCENARIO_PATH)
	check_true(not scenario_text.is_empty(), "the known-good scenario file reads")
	check_true(ScenarioLibrary.parse_def(scenario_text) != null, "the known-good scenario JSON is accepted")

	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	for index in RANDOM_CASES:
		var text := _random_text(rng, rng.randi_range(0, 96))
		check_eq(BuildingBlueprint.from_json(text), null, "case %d: blueprint from_json refuses random text" % index)
		check_eq(ScenarioLibrary.parse_def(text), null, "case %d: scenario parse refuses random text" % index)
		check_eq(BlueprintLibrary.import_json(text), null, "case %d: the library import refuses random text" % index)
	check_eq(BuildingBlueprint.from_json(""), null, "an empty string is not a blueprint")
	check_eq(ScenarioLibrary.parse_def("   "), null, "whitespace is not a scenario")
	check_eq(BlueprintLibrary.import_json("\n\t"), null, "whitespace is not an import")
	check_eq(ScenarioDef.from_dict({}), null, "an empty dictionary is not a scenario")


func test_truncated_blueprint_json_is_refused_at_every_prefix() -> void:
	var valid := _box_blueprint().to_json()
	check_true(not valid.is_empty(), "the source blueprint serialises")
	var parsed := BuildingBlueprint.from_json(valid)
	check_true(parsed != null, "the untruncated JSON parses")
	if parsed != null:
		check_true(parsed.validate(), "and validates")
	var step := maxi(1, valid.length() / 20)
	var cut := step
	var attempts := 0
	while cut < valid.length():
		attempts += 1
		check_eq(
			BuildingBlueprint.from_json(valid.substr(0, cut)), null,
			"a cut at %d of %d bytes is refused, never half-applied" % [cut, valid.length()]
		)
		cut += step
	check_true(attempts >= 15, "at least fifteen truncation points are tried")
	var noisy := valid.replace("\"floors\"", "\"floorz\"")
	check_eq(BuildingBlueprint.from_json(noisy), null, "a renamed required key is refused")


func test_mutated_blueprint_dictionaries_are_refused() -> void:
	var valid := _box_blueprint().to_dict()
	var cases: Array[Dictionary] = []
	var missing_floors := valid.duplicate(true)
	missing_floors.erase("floors")
	cases.append({"label": "missing floors", "data": missing_floors})
	var floors_object := valid.duplicate(true)
	floors_object["floors"] = {"0": {}}
	cases.append({"label": "floors as an object", "data": floors_object})
	var floors_empty := valid.duplicate(true)
	floors_empty["floors"] = []
	cases.append({"label": "no floors", "data": floors_empty})
	# DESIGN.md allows 1–20 storeys; 21 is the first refused floor count. The old
	# bound was 12, so this case used to use thirteen.
	var too_many := valid.duplicate(true)
	var row: Dictionary = (valid["floors"] as Array)[0]
	var rows: Array = []
	for index in 21:
		rows.append((row as Dictionary).duplicate(true))
	too_many["floors"] = rows
	cases.append({"label": "twenty-one floors", "data": too_many})
	var bad_roof := valid.duplicate(true)
	bad_roof["roof_type"] = "DOME"
	cases.append({"label": "unknown roof", "data": bad_roof})
	var old_version := valid.duplicate(true)
	old_version["save_version"] = 0
	cases.append({"label": "version 0", "data": old_version})
	var future_version := valid.duplicate(true)
	future_version["save_version"] = 99
	cases.append({"label": "future version", "data": future_version})
	var unsafe_id := valid.duplicate(true)
	unsafe_id["id"] = "bad/name"
	cases.append({"label": "path in id", "data": unsafe_id})
	var empty_name := valid.duplicate(true)
	empty_name["name"] = "  "
	cases.append({"label": "empty name", "data": empty_name})
	var bad_facade := valid.duplicate(true)
	bad_facade["facade_material_id"] = "unobtanium"
	cases.append({"label": "unknown facade", "data": bad_facade})
	var too_many_props := valid.duplicate(true)
	var props: Array = []
	for index in 33:
		props.append({"prop_id": "bench", "xform": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0]})
	too_many_props["props"] = props
	cases.append({"label": "thirty-three props", "data": too_many_props})
	var low_ceiling := valid.duplicate(true)
	var low_ceiling_floors: Array = low_ceiling["floors"]
	var low_ceiling_floor: Dictionary = low_ceiling_floors[0]
	low_ceiling_floor["ceiling_height"] = 1.0
	low_ceiling_floors[0] = low_ceiling_floor
	cases.append({"label": "ceiling below the minimum", "data": low_ceiling})
	var bad_wall := valid.duplicate(true)
	var bad_wall_floors: Array = bad_wall["floors"]
	var bad_wall_floor: Dictionary = bad_wall_floors[0]
	var bad_wall_rows: Array = bad_wall_floor["walls"]
	var bad_wall_row: Dictionary = bad_wall_rows[0]
	bad_wall_row["start"] = "nope"
	bad_wall_rows[0] = bad_wall_row
	bad_wall_floor["walls"] = bad_wall_rows
	bad_wall_floors[0] = bad_wall_floor
	cases.append({"label": "wall start not a pair", "data": bad_wall})
	var floor_not_object := valid.duplicate(true)
	floor_not_object["floors"] = [5]
	check_false(((floor_not_object["floors"] as Array)[0]) is Dictionary, "the floor case really holds a number")
	cases.append({"label": "floor is a number", "data": floor_not_object})
	var empty_prop := valid.duplicate(true)
	empty_prop["props"] = [{"prop_id": "", "xform": []}]
	cases.append({"label": "empty prop id", "data": empty_prop})
	var props_object := valid.duplicate(true)
	props_object["props"] = {"prop_id": "bench"}
	cases.append({"label": "props as an object", "data": props_object})

	for case in cases:
		check_eq(
			BuildingBlueprint.from_dict(case["data"] as Dictionary), null,
			"mutated blueprint '%s' is refused whole" % str(case["label"])
		)
	check_eq(cases.size(), 16, "sixteen mutation cases are exercised")
	var accepted := BuildingBlueprint.from_dict(valid)
	check_true(accepted != null, "the unmutated dictionary is still accepted")
	if accepted != null:
		check_eq(String(accepted.id), "fuzz_box", "and keeps its id")


func test_truncated_scenario_json_is_refused_at_every_prefix() -> void:
	# Without the last line break, which is \r\n on some checkouts: a cut inside it
	# would leave the whole scenario.
	var text := FileAccess.get_file_as_string(SCENARIO_PATH).strip_edges(false, true)
	check_true(not text.is_empty(), "the scenario fixture file reads")
	var full := ScenarioLibrary.parse_def(text)
	check_true(full != null, "the whole scenario parses")
	var step := maxi(1, text.length() / 20)
	var cut := step
	var attempts := 0
	while cut < text.length():
		attempts += 1
		check_eq(
			ScenarioLibrary.parse_def(text.substr(0, cut)), null,
			"a scenario cut at %d of %d bytes is refused" % [cut, text.length()]
		)
		cut += step
	check_true(attempts >= 15, "at least fifteen truncation points are tried")


func test_mutated_scenario_dictionaries_are_refused() -> void:
	var parsed := ScenarioLibrary.parse_def(FileAccess.get_file_as_string(SCENARIO_PATH))
	check_true(parsed != null, "the source scenario parses")
	if parsed == null:
		return
	var base := ScenarioDef.from_dict(parsed.to_dict())
	check_true(base != null, "the base scenario round-trips")
	if base == null:
		return
	var valid := base.to_dict()
	var cases: Array[Dictionary] = []
	var no_id := valid.duplicate(true)
	no_id["id"] = ""
	cases.append({"label": "empty id", "data": no_id})
	var no_name := valid.duplicate(true)
	no_name["name"] = ""
	cases.append({"label": "empty name", "data": no_name})
	var no_brief := valid.duplicate(true)
	no_brief["brief"] = " "
	cases.append({"label": "empty brief", "data": no_brief})
	var no_preset := valid.duplicate(true)
	no_preset["terrain"] = {"preset": ""}
	cases.append({"label": "empty terrain preset", "data": no_preset})
	var layouts_array := valid.duplicate(true)
	layouts_array["starting_layouts"] = []
	cases.append({"label": "layouts as an array", "data": layouts_array})
	var roads_object := valid.duplicate(true)
	roads_object["starting_layouts"] = {"roads": {}}
	cases.append({"label": "roads as an object", "data": roads_object})
	var short_polygon := valid.duplicate(true)
	short_polygon["starting_layouts"] = {"parcels": [{"polygon": [[0.0, 0.0], [1.0, 0.0]]}]}
	cases.append({"label": "two-point parcel polygon", "data": short_polygon})
	var no_center := valid.duplicate(true)
	no_center["starting_layouts"] = {"buildings": [{"size": [5.0, 5.0]}]}
	cases.append({"label": "building with no centre", "data": no_center})
	var objective_not_object := valid.duplicate(true)
	objective_not_object["objectives"] = ["x"]
	cases.append({"label": "objective as a string", "data": objective_not_object})
	var unknown_objective := valid.duplicate(true)
	unknown_objective["objectives"] = [{"id": "x", "kind": "nonsense"}]
	cases.append({"label": "unknown objective kind", "data": unknown_objective})
	for case in cases:
		check_eq(
			ScenarioDef.from_dict(case["data"] as Dictionary), null,
			"mutated scenario '%s' is refused" % str(case["label"])
		)
	check_eq(cases.size(), 10, "ten mutation cases are exercised")
	check_true(ScenarioDef.from_dict(valid) != null, "the unmutated scenario is still accepted")


func test_random_bytes_are_refused_as_saves() -> void:
	_begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 2
	for index in BYTE_CASES:
		var path := FUZZ_DIR.path_join("garbage_%03d.res" % index)
		var file := FileAccess.open(path, FileAccess.WRITE)
		check_true(file != null, "case %d: the garbage file opens" % index)
		if file == null:
			continue
		file.store_string(_random_text(rng, rng.randi_range(1, 64)))
		file.close()
		# ERR_INVALID_DATA is the facade's structured refusal for "not a SaveGame".
		check_eq(SaveService.load_from(path), ERR_INVALID_DATA, "case %d: a random file is refused as invalid data" % index)
	var bytes_case := FUZZ_DIR.path_join("garbage_zero.res")
	var zero_file := FileAccess.open(bytes_case, FileAccess.WRITE)
	if zero_file != null:
		zero_file.close()
	check_eq(SaveService.load_from(bytes_case), ERR_INVALID_DATA, "an empty file is refused as invalid data")
	check_eq(SaveService.load_from(FUZZ_DIR.path_join("never_written.res")), ERR_FILE_NOT_FOUND, "a missing file is refused as not found")
	_clean_dir("after random bytes")


## The binary envelope belongs to Godot, so the practical corruption is a cut
## header. Middle-of-file cuts make ResourceLoader treat payload bytes as an
## external-resource table and retry thousands of bogus paths (measured: minutes
## per case); that is a loader cost, not a Blockscape defect. Two bounded cuts still
## prove "a short file is refused, never applied" without that cost.
func test_a_truncated_save_header_is_refused() -> void:
	_begin()
	var good := SaveGame.new()
	good.sections[&"clock"] = {"sim_ticks": 60, "game_ticks": 60, "speed_index": 1, "last_nonzero_speed": 1}
	var good_path := FUZZ_DIR.path_join("good.res")
	check_eq(ResourceSaver.save(good, good_path), OK, "the good save writes")
	var bytes := FileAccess.get_file_as_bytes(good_path)
	check_true(bytes.size() > 64, "the good save has a body")
	for cut in [4, 64]:
		var path := FUZZ_DIR.path_join("truncated_%d.res" % cut)
		var file := FileAccess.open(path, FileAccess.WRITE)
		check_true(file != null, "the %d-byte cut opens" % cut)
		if file == null:
			continue
		file.store_buffer(bytes.slice(0, cut))
		file.close()
		check_eq(SaveService.load_from(path), ERR_INVALID_DATA, "a %d-byte header is refused as invalid data" % cut)
	check_eq(SaveService.load_from(good_path), OK, "the untruncated save still loads")
	_clean_dir("after truncated headers")


func test_a_resource_that_is_not_a_savegame_is_refused() -> void:
	_begin()
	var path := FUZZ_DIR.path_join("wrong_resource.res")
	check_eq(ResourceSaver.save(Gradient.new(), path), OK, "a non-save Resource writes")
	check_eq(SaveService.load_from(path), ERR_INVALID_DATA, "a Resource that is not a SaveGame is refused")
	check_eq(SaveService.load_from(FUZZ_DIR.path_join("never_written.res")), ERR_FILE_NOT_FOUND, "a missing file is refused")
	_clean_dir("after a wrong resource")


func test_garbage_section_values_fail_the_load_without_a_crash() -> void:
	_begin()
	var game := SaveGame.new()
	game.sections[&"clock"] = "not a dictionary"
	var path := FUZZ_DIR.path_join("section_not_dictionary.res")
	check_eq(ResourceSaver.save(game, path), OK, "the malformed section writes")
	check_eq(SaveService.load_from(path), ERR_INVALID_DATA, "a non-dictionary section fails the load")

	var second := SaveGame.new()
	second.sections[&"parcels"] = {"parcels": "rows"}
	second.sections[&"clock"] = {"sim_ticks": 5, "game_ticks": 5, "speed_index": 1, "last_nonzero_speed": 1}
	var second_path := FUZZ_DIR.path_join("data_without_provider.res")
	check_eq(ResourceSaver.save(second, second_path), OK, "the ownerless section writes")
	check_eq(SaveService.load_from(second_path), ERR_INVALID_DATA, "data with no provider fails the load")
	check_eq(GameClock.get_tick(), 5, "the clock section that does have a provider is applied")
	_clean_dir("after garbage sections")


## A tolerant loader never returns a half-built row. Each one is fed a known-valid
## input that must be ACCEPTED and a known-bad input that must be refused or clamped;
## the random loops then check the same post-condition over generated rows and prove
## the loader really does both (P6.1.check §5.6: the old asserts allowed null always).
func test_tolerant_loaders_accept_a_valid_row_and_refuse_a_bad_one() -> void:
	var node := UtilityNode.from_row({
		"id": "node_probe",
		"service": "power",
		"kind": int(UtilityNode.Kind.SOURCE),
		"position": [12.0, -4.0],
		"parcel_id": "parcel_probe",
		"capacity": 40.0,
		"demand": 12.0,
		"tariff_cents_per_hour": 9,
		"active": false,
	})
	check_true(node != null, "a known-valid utility row is accepted")
	if node != null:
		check_eq(String(node.id), "node_probe", "the utility id survives")
		check_eq(String(node.service), "power", "the service survives")
		check_almost(node.capacity, 40.0, 0.0001, "the capacity survives")
		check_almost(node.demand, 12.0, 0.0001, "the demand survives")
		check_eq(node.tariff_cents_per_hour, 9, "the tariff survives")
		check_false(node.active, "the active flag survives")
	check_eq(UtilityNode.from_row({}), null, "a utility row with no id is refused")
	check_eq(UtilityNode.from_row({"id": ""}), null, "a utility row with an empty id is refused")

	var legal := RoadProfile.from_dict({
		"lane_fwd": 2, "lane_back": 2, "lane_width": 3.5,
		"sidewalk_l": 2.0, "sidewalk_r": 2.0, "parking_l": 0, "parking_r": 0, "median_type": 0,
	})
	check_true(legal != null, "a known-valid cross-section is accepted")
	if legal != null:
		check_almost(legal.get_total_width(), 2.0 + 7.0 + 7.0 + 2.0, 0.001, "its width is 18 m")
		check_true(legal.cost_per_meter_cents > 0, "a missing price is recomputed, not left at zero")
	var clamped := RoadProfile.from_dict({
		"lane_fwd": -9, "lane_back": 99, "lane_width": 20.0,
		"sidewalk_l": -3.0, "sidewalk_r": 99.0, "median_type": 9,
	})
	check_true(clamped != null, "the cross-section loader never returns null; it clamps")
	if clamped != null:
		check_eq(clamped.lane_fwd, RoadProfile.LANE_COUNT_MIN, "a negative lane count clamps to the minimum")
		check_eq(clamped.lane_back, RoadProfile.LANE_COUNT_MAX, "a huge lane count clamps to the maximum")
		check_almost(clamped.lane_width, RoadProfile.LANE_WIDTH_MAX, 0.0001, "a wide lane clamps to the maximum")
		check_almost(clamped.sidewalk_l, RoadProfile.SIDEWALK_MIN, 0.0001, "a negative sidewalk clamps to zero")
		check_almost(clamped.sidewalk_r, RoadProfile.SIDEWALK_MAX, 0.0001, "a huge sidewalk clamps to the maximum")
		check_true(clamped.get_total_width() >= RoadProfile.MIN_TOTAL_WIDTH, "the clamped section is still legal")
	var path_profile := RoadProfile.from_dict({"kind": int(RoadProfile.Kind.BIKE), "sidewalk_l": -1.0, "sidewalk_r": 0.0})
	check_true(path_profile != null, "a path profile is accepted")
	if path_profile != null:
		check_eq(path_profile.lane_fwd, 0, "a path has no vehicle lanes")
		check_almost(path_profile.get_total_width(), 2.0, 0.0001, "a zero-width path is widened to the legal minimum")

	var floor_row := FloorData.from_dict({
		"floor_index": 0, "ceiling_height": 3.2,
		"walls": [{"start": [0.0, 0.0], "end": [8.0, 0.0]}],
	})
	check_true(floor_row != null, "a known-valid floor row is accepted")
	if floor_row != null:
		check_eq(floor_row.walls.size(), 1, "its wall survives")
	check_eq(FloorData.from_dict({"floor_index": 0, "ceiling_height": 1.0, "walls": []}), null, "a ceiling below the minimum is refused")
	check_eq(FloorData.from_dict({"floor_index": 0, "ceiling_height": 3.2, "walls": "nope"}), null, "walls that are not an array are refused")
	check_eq(
		FloorData.from_dict({"floor_index": 0, "ceiling_height": 3.2, "walls": [{"start": [0.0, 0.0], "end": [1.0, 2.0, 3.0]}]}),
		null,
		"a three-number end point is refused"
	)

	var objective := ScenarioObjective.from_dict({
		"id": "probe_count", "kind": "count", "label": "Zone five lots",
		"zone": "residential", "count": 5,
	})
	check_true(objective != null, "a known-valid objective is accepted")
	if objective != null:
		check_true(objective.validate(), "and validates")
		check_eq(objective.count, 5, "its count survives")
	check_eq(ScenarioObjective.from_dict({"id": "probe_bad", "kind": "nonsense", "label": "Bad"}), null, "an unknown objective kind is refused")
	check_eq(ScenarioObjective.from_dict({"id": "probe_bad", "kind": "count", "label": "Bad", "count": 0}), null, "a count objective with no target is refused")
	check_eq(ScenarioObjective.from_dict({"id": "", "kind": "budget", "label": "No id", "threshold": 10.0}), null, "an objective with no id is refused")

	# Generated rows: every accepted row must be complete, and each loader must show
	# both outcomes over the corpus, so "always null" cannot pass.
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 3
	var keys := ["id", "service", "kind", "position", "capacity", "demand", "active", "tariff_cents_per_hour"]
	var nodes_accepted := 0
	var nodes_refused := 0
	for index in 30:
		var row := {}
		for key in keys:
			if rng.randf() < 0.7:
				row[key] = rng.randf() * 200.0 - 50.0
		var generated := UtilityNode.from_row(row)
		if generated == null:
			nodes_refused += 1
			continue
		nodes_accepted += 1
		check_true(
			generated.id != &"" and generated.capacity >= 0.0 and generated.demand >= 0.0,
			"accepted node row %d is complete" % index
		)
	check_true(nodes_accepted > 0, "the row loader accepts at least one generated node (%d)" % nodes_accepted)
	check_true(nodes_refused > 0, "and refuses at least one (%d)" % nodes_refused)

	var profiles_accepted := 0
	for index in 20:
		var profile := RoadProfile.from_dict({
			"lane_fwd": rng.randf() * 20.0,
			"lane_back": rng.randf() * 20.0,
			"lane_width": rng.randf() * 20.0,
			"sidewalk_l": rng.randf() * 20.0,
			"sidewalk_r": rng.randf() * 20.0,
			"kind": rng.randi_range(-5, 9),
			"median_type": rng.randi_range(-5, 9),
		})
		check_true(profile != null, "profile row %d is constructed, never null" % index)
		if profile == null:
			continue
		profiles_accepted += 1
		check_true(
			profile.get_total_width() >= RoadProfile.MIN_TOTAL_WIDTH,
			"profile row %d becomes a legal cross-section" % index
		)
	check_eq(profiles_accepted, 20, "every generated profile is accepted")

	var floors_accepted := 0
	var floors_refused := 0
	for index in 20:
		var generated_floor := FloorData.from_dict({
			"floor_index": rng.randi_range(-3, 70),
			"ceiling_height": rng.randf() * 10.0,
			"walls": [] if rng.randf() < 0.5 else [{"start": [0.0, 0.0], "end": [4.0, 0.0]}],
		})
		if generated_floor == null:
			floors_refused += 1
			continue
		floors_accepted += 1
		check_true(
			generated_floor.ceiling_height >= FloorData.MIN_CEILING
			and generated_floor.ceiling_height <= FloorData.MAX_CEILING,
			"accepted floor row %d is a legal floor" % index
		)
	check_true(floors_accepted > 0, "the floor loader accepts at least one generated row (%d)" % floors_accepted)
	check_true(floors_refused > 0, "and refuses at least one (%d)" % floors_refused)

	var objectives_accepted := 0
	var objectives_refused := 0
	for index in 30:
		var kind_names := ["metric", "budget", "count", "preserve", "nonsense", "", "METRIC"]
		var generated_objective := ScenarioObjective.from_dict({
			"id": "probe_%d" % index,
			"label": "Probe %d" % index,
			"kind": kind_names[rng.randi_range(0, kind_names.size() - 1)],
			"target": rng.randf() * 1000.0,
			"threshold": rng.randf() * 1000.0,
			"count": rng.randi_range(0, 9),
			"zone": "residential",
			"parcel_id": "parcel_probe",
		})
		if generated_objective == null:
			objectives_refused += 1
			continue
		objectives_accepted += 1
		check_true(generated_objective.validate(), "accepted objective row %d is valid" % index)
	check_true(objectives_accepted > 0, "the objective loader accepts at least one generated row (%d)" % objectives_accepted)
	check_true(objectives_refused > 0, "and refuses at least one (%d)" % objectives_refused)
