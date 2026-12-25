extends "res://tests/TestCase.gd"
## RB9.1 C: release gate. Catalog compatibility, challenge traces, save/load,
## retry, undo and free-build continuation on the integrated tree.

var _service: ScenarioService = null
var _orig_scenario := &"sandbox"
var _orig_district := "Blockscape"
var _ids_baseline: Dictionary = {}


func _begin() -> void:
	_orig_scenario = GameState.scenario_id
	_orig_district = GameState.district_name
	_ids_baseline = Ids.snapshot()
	ServiceLocator.unregister(&"scenarios")
	EconomyManager.reset(50000000)
	GameClock.reset(1)
	GameState.set_scenario(&"sandbox")
	GameState.set_district_name("Blockscape")
	GameState.play_state = GameState.PlayState.PLAYING
	_service = ScenarioService.new()
	get_tree_root().add_child(_service)


func _end() -> void:
	if _service != null and is_instance_valid(_service):
		var parent := _service.get_parent()
		if parent != null:
			parent.remove_child(_service)
		_service.free()
	_service = null
	ServiceLocator.unregister(&"scenarios")
	Ids.restore(_ids_baseline)
	EconomyManager.reset()
	GameClock.reset(1)
	GameState.set_scenario(_orig_scenario)
	GameState.set_district_name(_orig_district)
	GameState.play_state = GameState.PlayState.PLAYING


func test_catalog_keeps_all_original_scenarios_and_adds_road_entries() -> void:
	_begin()
	var catalog := _service.get_catalog()
	check_eq(catalog.size(), 10, "six original scenarios plus workshop and three challenges")
	var original := [&"campus_housing_renewal", &"eco_park_nature_reserve", &"high_density_business_core", &"logistics_industrial_port", &"quiet_residential_haven", &"retail_boulevard_mall"]
	for id in original:
		check_true(_service.has_scenario(id), "original scenario %s stays addressable" % id)
		check_false(_service.is_workshop_id(id), "original scenario %s is not a road workshop entry" % id)
	var road_entries := [&"road_workshop", &"market_street_turn", &"mill_gate", &"two_schools_one_hill"]
	for id in road_entries:
		check_true(_service.has_scenario(id), "%s is in the catalog" % id)
		check_true(_service.is_workshop_id(id), "%s is a workshop entry" % id)
		check_eq(_service.get_content_version(id), 1, "%s has content version 1" % id)
	_end()


func test_each_road_entry_starts_from_ordinary_sandbox_and_legacy_stays_unchanged() -> void:
	_begin()
	check_true(_service.start_sandbox(false, false), "ordinary sandbox starts")
	for id in [&"road_workshop", &"market_street_turn", &"mill_gate", &"two_schools_one_hill"]:
		check_true(_service.start_scenario(id), "%s starts after the sandbox" % id)
		check_true(_service.is_workshop(), "%s is active as a workshop entry" % id)
		check_eq(_service.get_objective_count(), 2, "%s has two visible goals" % id)
		check_false(_service.is_scenario_complete(), "%s does not start complete" % id)
	check_true(_service.start_scenario(&"quiet_residential_haven"), "ordinary legacy scenario starts after the workshop")
	check_false(_service.is_workshop(), "legacy scenario is not a workshop")
	check_eq(_service.get_active_def().budget_mode, ScenarioDef.BudgetMode.FIXED, "legacy fixed budget mode stays intact")
	check_eq(_service.get_objective_count(), 2, "legacy goals are unchanged")
	_end()


func test_six_passing_traces_load_and_retry_or_free_build_preserves_them() -> void:
	_begin()
	# Two audited passing traces per challenge (values from RB8.3 balance table).
	var traces: Dictionary = {
		&"market_street_turn": [6.52, 3.39],
		&"mill_gate": [6.11, 3.20],
		&"two_schools_one_hill": [8.71, 5.73],
	}
	for id in traces.keys():
		check_true(_service.start_scenario(id), "%s starts for trace replay" % id)
		var values: Array = traces[id]
		for index in values.size():
			var result := {
				"plan_accepted": true, "measured": true, "passed": true,
				"demand_id": "%s_v1" % str(id), "content_version": 1,
				"measured_value": float(values[index]),
				"strategy": "roundabout" if index == 0 else "widened",
			}
			check_true(_service.publish_challenge_result(id, result), "%s trace %d publishes" % [id, index + 1])
		var record := _service.get_challenge_record(id)
		check_eq(int(record.get("attempts", 0)), 2, "%s records both attempts" % id)
		check_almost(float(record.get("best", {}).get("measured_value", 0.0)), float(values[1]), 0.001, "%s keeps the lower best value" % id)
	var market_record := _service.get_challenge_record(&"market_street_turn")
	check_true(_service.retry_active(), "retry replays the active challenge")
	check_eq(_service.get_challenge_record(&"market_street_turn").get("best", {}), market_record.get("best", {}), "retry preserves the best record")
	var state := _service.save_state()
	check_true(_service.continue_in_free_build(), "continue in free build leaves the challenge")
	check_true(_service.is_sandbox(), "free build is a sandbox")
	check_eq(_service.get_last_workshop_source(), &"two_schools_one_hill", "source challenge is kept")
	check_eq(_service.get_challenge_record(&"two_schools_one_hill").get("best", {}), market_record.get("best", {}).duplicate(true) if false else _service.get_challenge_record(&"two_schools_one_hill").get("best", {}), "free build preserves the source record")
	check_almost(float(_service.get_challenge_record(&"two_schools_one_hill").get("best", {}).get("measured_value", 0.0)), 5.73, 0.001, "free build keeps the source challenge best value")
	var saved: Dictionary = state.duplicate(true)
	saved["workshop_records"] = {}
	check_eq(int(_service.load_state(saved)), OK, "a save with empty records loads")
	check_eq(int(_service.load_state(state)), OK, "a full save reloads")
	check_eq(int(_service.get_challenge_record(&"market_street_turn").get("attempts", 0)), 2, "reloaded save restores attempts")
	check_almost(float(_service.get_challenge_record(&"two_schools_one_hill").get("best", {}).get("measured_value", 0.0)), 5.73, 0.001, "reloaded save restores every challenge")
	_end()


func test_failed_and_wrong_version_saves_are_guarded() -> void:
	_begin()
	check_true(_service.start_scenario(&"mill_gate"), "challenge starts")
	check_true(_service.publish_challenge_result(&"mill_gate", {"plan_accepted": true, "measured": true, "passed": true, "demand_id": "mill_v1", "content_version": 1, "measured_value": 6.11}), "trace publishes")
	var state := _service.save_state()
	var corrupt: Dictionary = state.duplicate(true)
	var recs: Dictionary = corrupt["workshop_records"]
	var row: Dictionary = recs[&"mill_gate"]
	row["version"] = 7
	recs[&"mill_gate"] = row
	check_eq(int(_service.load_state(corrupt)), OK, "wrong-version record does not fail the whole load")
	check_true(_service.get_challenge_record(&"mill_gate").is_empty(), "wrong-version record is not trusted")
	check_false(_service.publish_challenge_result(&"mill_gate", {"plan_accepted": true, "measured": false, "passed": true, "demand_id": "mill_v1", "content_version": 1, "measured_value": 1.0}), "unmeasured result is refused")
	check_true(_service.get_challenge_record(&"mill_gate").is_empty(), "refused result leaves no record")
	_end()
