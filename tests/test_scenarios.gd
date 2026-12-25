extends "res://tests/TestCase.gd"
## P5.1 - scenarios and objectives.
##
## Pins the objective predicates at their boundaries, the hold/guard state machine,
## seeded terrain reproducibility, the starting-layout path (including a scenario with
## zero roads), save/load of objective state mid-scenario, the ServiceLocator
## degradation path, and the ui/scenario panel against a fake service.

const SLOT := &"test_scenarios_slot"

## Economy and calendar are process-wide autoloads; every test puts them back.
var _original_scenario_id := &"sandbox"
var _original_district_name := "Blockscape"
var _state_captured := false
var _ids_baseline: Dictionary = {}
var _ids_captured := false

var _nodes: Array[Node] = []
var _parcels: ParcelManager = null
var _network: RoadNetwork = null
var _registry: BuildingRegistry = null
var _service: ScenarioService = null
var _metrics: FakeMetrics = null
var _sim: FakeSim = null


class FakeMetrics extends RefCounted:
	var fields: Dictionary = {}

	func get_field(id: StringName) -> PackedFloat32Array:
		return fields.get(id, PackedFloat32Array())


class FakeSim extends RefCounted:
	var configured: Object = null

	func configure_from_scenario(scenario: Object) -> bool:
		configured = scenario
		return scenario != null


## Charges its signed cost in execute() and refunds it in undo(), so the history test
## below can prove that a scenario start drops both directions, not just the entries.
class SpendCommand extends EditorCommand:
	func _init(cost: int = -5_000_000) -> void:
		super(&"test_spend", cost)

	func execute() -> bool:
		return EconomyManager.deduct(-cost_cents, "test spend")

	func undo() -> bool:
		return EconomyManager.credit(-cost_cents, "test spend")


## The UI contract, with no district behind it: proves the panel reads the service
## duck-typed and never imports a systems script.
class FakeScenarioService extends RefCounted:
	var def: Object = null
	var rows: Array = []
	var complete := false
	var catalog: Array = []
	var started: Array[StringName] = []
	var sandbox_calls: Array = []

	func get_active_def() -> Object:
		return def

	func get_objective_count() -> int:
		return rows.size()

	func get_completed_count() -> int:
		var count := 0
		for raw in rows:
			if bool((raw as Dictionary).get("completed", false)):
				count += 1
		return count

	func get_objective_rows() -> Array:
		return rows

	func is_scenario_complete() -> bool:
		return complete

	func get_catalog() -> Array:
		return catalog

	func get_summary_lines() -> Array[String]:
		var lines: Array[String] = ["Scenario: Fake Haven"]
		return lines

	func start_scenario(scenario_id: StringName) -> bool:
		started.append(scenario_id)
		return true

	func start_sandbox(infinite_funds: bool, generated_terrain: bool) -> bool:
		sandbox_calls.append([infinite_funds, generated_terrain])
		return true


func run_all() -> Dictionary:
	var before := Ids.snapshot()
	var result: Dictionary = super()
	Ids.restore(before)
	EconomyManager.reset()
	GameClock.reset(1)
	GameState.set_scenario(_original_scenario_id)
	GameState.set_district_name(_original_district_name)
	SaveSlots.delete_slot(SLOT)
	return result


# --- catalog and content ----------------------------------------------------


func test_catalog_loads_six_scenarios_three_tuned_and_three_stubs() -> void:
	var library := ScenarioLibrary.new()
	check_eq(library.load_all(), 10, "six original plus four road workshop/challenge files load")
	check_true(library.get_errors().is_empty(), "no content file is refused: %s" % ", ".join(library.get_errors()))
	var tuned := 0
	var stubs := 0
	var ids: Dictionary = {}
	for def in library.get_all():
		check_false(ids.has(def.id), "scenario id '%s' is unique" % def.id)
		ids[def.id] = true
		if def.stub:
			stubs += 1
		elif def.is_playable():
			tuned += 1
	check_eq(tuned, 7, "three original plus four road workshop challenges are playable")
	check_eq(stubs, 3, "the three original stubs stay stubs")
	for old_id in [&"campus_housing_renewal", &"eco_park_nature_reserve", &"high_density_business_core", &"logistics_industrial_port", &"quiet_residential_haven", &"retail_boulevard_mall"]:
		check_true(library.has_scenario(old_id), "original scenario %s remains" % old_id)
	var haven := library.get_def(&"quiet_residential_haven")
	check_true(haven != null, "Quiet Residential Haven is in the catalog")
	if haven != null:
		check_eq(haven.name, "Quiet Residential Haven", "its display name")
		check_eq(haven.objectives.size(), 2, "two quiet-haven objectives")
		check_false(haven.is_playable() == false, "it is playable")


func test_scenario_json_parses_every_authored_field() -> void:
	var library := ScenarioLibrary.new()
	library.load_all()
	var haven := library.get_def(&"quiet_residential_haven")
	check_true(haven != null, "the haven parses")
	if haven == null:
		return
	check_eq(haven.id, &"quiet_residential_haven", "id")
	check_eq(haven.seed, 1801, "seed")
	check_eq(haven.terrain_preset, &"rolling", "terrain preset")
	check_eq(haven.budget_mode, ScenarioDef.BudgetMode.FIXED, "fixed budget mode")
	check_eq(haven.starting_balance_cents, 18_000_000, "starting balance in cents")
	check_eq(int(haven.target_agents.get("visible", 0)), 200, "visible agent target")
	check_eq(int(haven.target_agents.get("statistical", 0)), 800, "statistical agent target")
	check_true(bool(haven.constraints.get("no_industrial", false)), "no_industrial constraint")
	check_eq(haven.roads.size(), 1, "one starting road")
	check_eq(haven.parcels.size(), 4, "four starting lots")
	check_eq(haven.buildings.size(), 2, "two starting buildings")
	var parks := haven.get_objective(&"haven_parks")
	check_true(parks != null, "the park objective exists")
	if parks != null:
		check_eq(parks.kind, ScenarioObjective.Kind.COUNT, "park objective is a count")
		check_eq(parks.zone, 4, "it counts park lots")
		check_eq(parks.count, 2, "two of them")
		check_almost(parks.min_area_m2, 900.0, 0.001, "minimum lot area")
	var calm := haven.get_objective(&"haven_calm")
	check_true(calm != null, "the calm objective exists")
	if calm != null:
		check_eq(calm.kind, ScenarioObjective.Kind.METRIC, "calm is a metric")
		check_eq(calm.metric, &"noise", "it reads noise")
		check_eq(calm.comparison, ScenarioObjective.Comparison.AT_MOST, "lower is better")
		check_almost(calm.threshold, 65.0, 0.001, "noise threshold")
		check_eq(calm.required_days, 1, "hold for one day")


## B6: a half-valid file is refused, never half-applied. A layout row the apply path
## would skip (or silently drop) fails validation instead of vanishing at start.
func test_bad_layout_rows_are_refused_not_half_loaded() -> void:
	var good := _scenario_dict({
		"roads": [{"profile": "street", "points": [[0, 0], [10, 0]]}],
		"parcels": [
			{"zone": "park", "density": 0, "polygon": [[0, 0], [10, 0], [10, 10]]},
		],
		"buildings": [{"center": [2, 2], "size": [4, 4], "storeys": 1}],
	})
	check_true(
		ScenarioLibrary.parse_def(JSON.stringify(good)) != null,
		"a complete layout row set is accepted"
	)

	var bad_layouts: Array[Dictionary] = [
		{"roads": [3]},
		{"roads": [{"profile": "street"}]},
		{"roads": [{"points": [[0, 0]]}]},
		{"roads": [{"points": [[0, "x"], [1, 1]]}]},
		{"roads": [{"points": [[0, 0], [1, 1]], "profile": 7}]},
		{"roads": 3},
		{"parcels": [{"polygon": [[0, 0], [1, 0]]}]},
		{"parcels": [{"polygon": [[0, 0], [1, 0], [1, 1]], "zone": "moon"}]},
		{"parcels": [{"polygon": [[0, 0], [1, 0], [1, 1]], "density": 9}]},
		{"buildings": [{"size": [4, 4]}]},
		{"buildings": [{"center": [0], "size": [4, 4]}]},
		{"buildings": [{"center": [0, 0], "storeys": 0}]},
	]
	for layouts in bad_layouts:
		var text := JSON.stringify(_scenario_dict(layouts))
		check_true(
			ScenarioLibrary.parse_def(text) == null,
			"a half-valid file is refused: %s" % JSON.stringify(layouts)
		)


func test_malformed_json_is_refused_not_half_loaded() -> void:
	check_true(ScenarioLibrary.parse_def("{not json") == null, "unparseable JSON is refused")
	check_true(ScenarioLibrary.parse_def("[]") == null, "a non-object is refused")
	var missing := ScenarioLibrary.parse_def("{\"id\":\"x\",\"name\":\"X\",\"brief\":\"b\"}")
	check_true(missing != null, "a minimal valid file parses")
	var bad_objective := ScenarioLibrary.parse_def(
		"{\"id\":\"x\",\"name\":\"X\",\"brief\":\"b\",\"objectives\":[{\"id\":\"o\",\"kind\":\"bogus\"}]}"
	)
	check_true(bad_objective == null, "an unknown objective kind refuses the whole file")
	var duplicate := ScenarioLibrary.parse_def(
		"{\"id\":\"x\",\"name\":\"X\",\"brief\":\"b\",\"objectives\":["
		+ "{\"id\":\"o\",\"kind\":\"count\",\"zone\":\"park\",\"count\":1,\"label\":\"a\"},"
		+ "{\"id\":\"o\",\"kind\":\"count\",\"zone\":\"park\",\"count\":1,\"label\":\"b\"}]}"
	)
	check_true(duplicate == null, "a duplicate objective id refuses the file")


# --- objective predicates ---------------------------------------------------


func test_metric_predicate_at_boundary_values() -> void:
	var at_least := _metric_objective(ScenarioObjective.Comparison.AT_LEAST, 60.0)
	check_false(at_least.predicate_met(59.999), "59.999 < 60 is not met")
	check_true(at_least.predicate_met(60.0), "exactly 60 is met")
	check_true(at_least.predicate_met(60.001), "60.001 is met")
	var at_most := _metric_objective(ScenarioObjective.Comparison.AT_MOST, 65.0)
	check_false(at_most.predicate_met(65.001), "65.001 > 65 is not met")
	check_true(at_most.predicate_met(65.0), "exactly 65 is met")
	check_true(at_most.predicate_met(64.999), "64.999 is met")
	check_false(at_least.predicate_met(NAN), "a non-finite value is never met")


func test_budget_predicate_at_boundary_values() -> void:
	var objective := ScenarioObjective.new()
	objective.id = &"budget"
	objective.kind = ScenarioObjective.Kind.BUDGET
	objective.label = "Budget"
	objective.threshold = 5_000_000.0
	check_false(objective.predicate_met(4_999_999.0), "one cent short is not met")
	check_true(objective.predicate_met(5_000_000.0), "exactly the threshold is met")
	check_true(objective.predicate_met(5_000_001.0), "one cent over is met")
	check_almost(objective.ratio(2_500_000.0), 0.5, 0.0001, "halfway progress")


func test_count_predicate_at_boundary_values() -> void:
	var objective := ScenarioObjective.new()
	objective.id = &"count"
	objective.kind = ScenarioObjective.Kind.COUNT
	objective.label = "Count"
	objective.zone = int(ZoneParcel.Zone.PARK)
	objective.count = 2
	check_false(objective.predicate_met(1.0), "one park is not two")
	check_true(objective.predicate_met(2.0), "exactly two is met")
	check_true(objective.predicate_met(3.0), "three is met")
	check_almost(objective.ratio(1.0), 0.5, 0.0001, "one of two is half")
	check_almost(objective.ratio(3.0), 1.0, 0.0001, "progress caps at 1")


func test_preserve_predicate_at_boundary_values() -> void:
	var objective := ScenarioObjective.new()
	objective.id = &"keep"
	objective.kind = ScenarioObjective.Kind.PRESERVE
	objective.label = "Keep"
	objective.parcel_id = &"parcel_heritage"
	check_false(objective.predicate_met(0.0), "a changed lot is not preserved")
	check_false(objective.predicate_met(0.49), "0.49 is not preserved")
	check_true(objective.predicate_met(0.5), "the preserved marker is met")
	check_true(objective.predicate_met(1.0), "1.0 is preserved")


# --- the tracker state machine ----------------------------------------------


## B3: a budget floor that is already true is not a goal until it has to hold.
func test_budget_hold_needs_the_required_days() -> void:
	var objective := ScenarioObjective.new()
	objective.id = &"budget"
	objective.kind = ScenarioObjective.Kind.BUDGET
	objective.label = "Stay solvent"
	objective.threshold = 10_000.0
	objective.required_days = 2
	var tracker := _tracker([objective])
	tracker.evaluate({&"budget": 20_000.0}, 0)
	check_false(tracker.is_complete(&"budget"), "a healthy balance is not two days")
	check_almost(tracker.progress_of(&"budget"), 0.0, 0.0001, "no day counted yet")
	tracker.evaluate({&"budget": 20_000.0}, 1)
	check_false(tracker.is_complete(&"budget"), "one day is not two")
	check_almost(tracker.progress_of(&"budget"), 0.5, 0.0001, "one of two days")
	tracker.evaluate({&"budget": 20_000.0}, 2)
	check_true(tracker.is_complete(&"budget"), "two good days complete the hold")
	tracker.evaluate({&"budget": 1_000.0}, 3)
	check_true(tracker.is_complete(&"budget"), "completion stays sticky after a bad day")
	check_almost(tracker.progress_of(&"budget"), 1.0, 0.0001, "and the meter stays full")


func test_metric_hold_needs_the_required_days() -> void:
	var objective := _metric_objective(ScenarioObjective.Comparison.AT_MOST, 65.0)
	objective.required_days = 2
	var tracker := _tracker([objective])
	var values: Dictionary = {&"metric": 60.0}
	tracker.evaluate(values, 0)
	check_false(tracker.is_complete(&"metric"), "day 0 is not enough for a 2-day hold")
	check_almost(tracker.progress_of(&"metric"), 0.0, 0.0001, "no day counted yet")
	tracker.evaluate(values, 1)
	check_false(tracker.is_complete(&"metric"), "one day is not two")
	check_almost(tracker.progress_of(&"metric"), 0.5, 0.0001, "one of two days")
	tracker.evaluate(values, 2)
	check_true(tracker.is_complete(&"metric"), "two good days complete the hold")
	check_almost(tracker.progress_of(&"metric"), 1.0, 0.0001, "progress is full")
	values[&"metric"] = 80.0
	tracker.evaluate(values, 3)
	check_true(tracker.is_complete(&"metric"), "completion is sticky after a bad day")
	check_eq(tracker.days_held(&"metric"), 0, "but the running streak is honest")


func test_a_bad_day_resets_the_streak_not_the_displayed_progress() -> void:
	var objective := _metric_objective(ScenarioObjective.Comparison.AT_MOST, 65.0)
	objective.required_days = 2
	var tracker := _tracker([objective])
	tracker.evaluate({&"metric": 60.0}, 0)
	tracker.evaluate({&"metric": 60.0}, 1)
	check_almost(tracker.progress_of(&"metric"), 0.5, 0.0001, "one good day")
	tracker.evaluate({&"metric": 80.0}, 1)
	check_eq(tracker.days_held(&"metric"), 0, "a bad value resets the streak")
	check_almost(tracker.progress_of(&"metric"), 0.5, 0.0001, "the meter does not go backwards")
	tracker.evaluate({&"metric": 60.0}, 2)
	check_false(tracker.is_complete(&"metric"), "a fresh one-day streak is not two days")
	check_almost(tracker.progress_of(&"metric"), 0.5, 0.0001, "still one of two")
	tracker.evaluate({&"metric": 60.0}, 3)
	check_true(tracker.is_complete(&"metric"), "two consecutive good days complete it")


func test_progress_is_monotone_for_cumulative_objectives() -> void:
	var budget := ScenarioObjective.new()
	budget.id = &"budget"
	budget.kind = ScenarioObjective.Kind.BUDGET
	budget.label = "Budget"
	budget.threshold = 10_000.0
	var tracker := _tracker([budget])
	tracker.evaluate({&"budget": 2_500.0}, 0)
	check_almost(tracker.progress_of(&"budget"), 0.25, 0.0001, "a quarter")
	tracker.evaluate({&"budget": 5_000.0}, 0)
	check_almost(tracker.progress_of(&"budget"), 0.5, 0.0001, "half")
	tracker.evaluate({&"budget": 1_000.0}, 0)
	check_almost(tracker.progress_of(&"budget"), 0.5, 0.0001, "a setback does not lower the meter")
	tracker.evaluate({&"budget": 10_000.0}, 0)
	check_true(tracker.is_complete(&"budget"), "reaching the target completes it")
	check_almost(tracker.progress_of(&"budget"), 1.0, 0.0001, "full")


func test_preserve_is_a_guard_until_the_other_objectives_are_done() -> void:
	var count := ScenarioObjective.new()
	count.id = &"count"
	count.kind = ScenarioObjective.Kind.COUNT
	count.label = "Homes"
	count.use_tag = &"residential"
	count.count = 1
	var keep := ScenarioObjective.new()
	keep.id = &"keep"
	keep.kind = ScenarioObjective.Kind.PRESERVE
	keep.label = "Heritage"
	keep.parcel_id = &"parcel_heritage"
	var tracker := _tracker([count, keep])
	tracker.evaluate({&"count": 0.0, &"keep": 1.0}, 0)
	check_false(tracker.is_complete(&"keep"), "a preserved lot alone does not finish the scenario")
	check_almost(tracker.progress_of(&"keep"), 1.0, 0.0001, "the guard shows its state")
	tracker.evaluate({&"count": 1.0, &"keep": 1.0}, 0)
	check_true(tracker.is_complete(&"keep"), "it completes when the other goals do")
	check_true(tracker.all_complete(), "and the scenario is complete")
	var broken := _tracker([count, keep])
	broken.evaluate({&"count": 1.0, &"keep": 0.0}, 0)
	check_false(broken.is_complete(&"keep"), "a changed lot never completes the guard")
	check_false(broken.all_complete(), "the scenario stays open")


## B4: a done preserve row keeps 100%, even after the lot is touched again.
func test_a_completed_preserve_row_keeps_full_progress() -> void:
	var count := ScenarioObjective.new()
	count.id = &"count"
	count.kind = ScenarioObjective.Kind.COUNT
	count.label = "Homes"
	count.use_tag = &"residential"
	count.count = 1
	var keep := ScenarioObjective.new()
	keep.id = &"keep"
	keep.kind = ScenarioObjective.Kind.PRESERVE
	keep.label = "Heritage"
	keep.parcel_id = &"parcel_heritage"
	var tracker := _tracker([count, keep])
	tracker.evaluate({&"count": 1.0, &"keep": 1.0}, 0)
	check_true(tracker.is_complete(&"keep"), "the guard completes with the other goals")
	tracker.evaluate({&"count": 1.0, &"keep": 0.0}, 0)
	check_true(tracker.is_complete(&"keep"), "a changed lot does not reopen a done row")
	check_almost(tracker.progress_of(&"keep"), 1.0, 0.0001, "and the row stays at 100%")
	var rows := tracker.get_rows()
	check_eq(rows.size(), 2, "two rows")
	if rows.size() == 2:
		check_almost(float(rows[1].get("progress", -1.0)), 1.0, 0.0001, "get_rows() agrees")


func test_a_tracker_with_no_objectives_is_never_complete() -> void:
	var empty: Array[ScenarioObjective] = []
	var tracker := ScenarioObjectiveTracker.new()
	tracker.setup(empty)
	check_eq(tracker.objective_count(), 0, "no objectives")
	check_false(tracker.all_complete(), "a stub cannot complete")
	check_true(tracker.evaluate({}, 0).is_empty(), "and evaluating it changes nothing")


# --- terrain ----------------------------------------------------------------


func test_seeded_terrain_is_reproducible() -> void:
	var first := TerrainPresetGenerator.build(&"rolling", 1234, 33)
	var second := TerrainPresetGenerator.build(&"rolling", 1234, 33)
	var other_seed := TerrainPresetGenerator.build(&"rolling", 1235, 33)
	check_eq(first.size(), 33 * 33, "33 x 33 samples")
	check_true(_same_values(first, second), "the same seed produces the same heightmap")
	check_false(_same_values(first, other_seed), "a different seed produces a different one")
	var hills := TerrainPresetGenerator.build(&"hills", 1234, 33)
	check_false(_same_values(first, hills), "the hills preset differs from rolling")
	var flat := TerrainPresetGenerator.build(&"flat", 1234, 17)
	var all_zero := true
	for value in flat:
		if value != 0.0:
			all_zero = false
			break
	check_true(all_zero, "the flat preset is exactly the ground plane")
	var in_range := true
	for value in hills:
		if value < TerrainConfig.MIN_HEIGHT or value > TerrainConfig.MAX_HEIGHT:
			in_range = false
			break
	check_true(in_range, "every generated height is inside the -8..80 m band")
	check_true(TerrainPresetGenerator.build(&"bogus", 1, 9).size() == 81, "an unknown preset falls back to flat")


# --- the service ------------------------------------------------------------


func test_starting_quiet_haven_applies_budget_layouts_and_agents() -> void:
	_begin()
	_build_world()
	check_true(_service.start_scenario(&"quiet_residential_haven"), "the haven starts")
	check_eq(GameState.scenario_id, &"quiet_residential_haven", "GameState names the scenario")
	check_eq(GameState.district_name, "Quiet Residential Haven", "and the district")
	check_eq(EconomyManager.get_balance_cents(), 18_000_000, "the budget lands to the cent")
	check_false(EconomyManager.is_infinite_funds, "fixed funds")
	check_eq(_parcels.get_count(), 4, "four starting lots")
	check_eq(_registry.get_count(), 2, "two starting buildings")
	check_eq(_network.get_segment_count(), 1, "one starting road")
	check_eq(_service.get_objective_count(), 2, "two objectives")
	check_eq(_service.get_completed_count(), 0, "none complete at turn one")
	check_true(_sim.configured != null, "the agent budget reached SimService (CR-034)")
	check_eq(_service.get_objective_progress(&"haven_parks"), 0.0, "no park yet")
	_end()


## B1: a scenario start replaces the district, so the old history must go. Otherwise
## redo replays an old-district command and charges the new treasury a second time.
func test_starting_a_scenario_clears_the_undo_history() -> void:
	_begin()
	_build_world()
	check_true(CommandStack.commit(SpendCommand.new()), "a spend command commits")
	check_true(CommandStack.can_undo(), "undo is available before the start")
	check_eq(
		EconomyManager.get_balance_cents(),
		EconomyManager.STARTING_BALANCE_CENTS - 5_000_000,
		"the spend landed"
	)
	check_true(_service.start_scenario(&"quiet_residential_haven"), "the scenario starts")
	check_false(CommandStack.can_undo(), "a scenario start drops the undo history")
	check_false(CommandStack.can_redo(), "and the redo history")
	var before := EconomyManager.get_balance_cents()
	check_false(CommandStack.undo(), "Ctrl+Z has nothing to undo")
	check_eq(EconomyManager.get_balance_cents(), before, "the treasury is unchanged by Ctrl+Z")
	check_eq(before, 18_000_000, "the scenario budget stands")
	_end()


func test_restarting_a_scenario_replaces_the_district() -> void:
	_begin()
	_build_world()
	_service.start_scenario(&"quiet_residential_haven")
	_add_park(&"parcel_test_park_1", Rect2(-140.0, -70.0, 40.0, 30.0))
	_service.evaluate_now()
	check_eq(_parcels.get_count(), 5, "the extra lot is there before the restart")
	check_true(_service.start_scenario(&"quiet_residential_haven"), "the scenario restarts")
	check_eq(_parcels.get_count(), 4, "the district is replaced, not doubled")
	check_eq(_registry.get_count(), 2, "the starting buildings are replaced")
	check_eq(_network.get_segment_count(), 1, "the starting roads are replaced")
	check_almost(_service.get_objective_progress(&"haven_parks"), 0.0, 0.0001, "progress starts over")
	_end()


func test_a_park_lot_ticks_the_count_objective() -> void:
	_begin()
	_build_world()
	_service.start_scenario(&"quiet_residential_haven")
	var reports: Array = []
	var on_update := func(id: StringName, progress: float) -> void:
		reports.append([id, progress])
	EventBus.objective_updated.connect(on_update)
	_add_park(&"parcel_test_park_small", Rect2(-170.0, -70.0, 20.0, 20.0))
	_service.evaluate_now()
	check_almost(
		_service.get_objective_progress(&"haven_parks"),
		0.0,
		0.0001,
		"a 400 m2 park is under the 900 m2 floor"
	)
	_add_park(&"parcel_test_park_1", Rect2(-140.0, -70.0, 40.0, 30.0))
	_service.evaluate_now()
	check_almost(_service.get_objective_progress(&"haven_parks"), 0.5, 0.0001, "one of two parks")
	_add_park(&"parcel_test_park_2", Rect2(-90.0, -70.0, 30.0, 30.0))
	_service.evaluate_now()
	check_almost(_service.get_objective_progress(&"haven_parks"), 1.0, 0.0001, "two of two")
	check_true(_service.is_objective_complete(&"haven_parks"), "the park objective completes")
	check_false(_service.is_scenario_complete(), "the noise hold still has to run")
	EventBus.objective_updated.disconnect(on_update)
	check_true(reports.size() >= 2, "progress reached the frozen bus signal")
	_end()


func test_objective_updated_is_emitted_only_on_a_change() -> void:
	_begin()
	_build_world()
	var events: Array = []
	var on_update := func(id: StringName, progress: float) -> void:
		events.append([id, progress])
	EventBus.objective_updated.connect(on_update)
	_service.start_scenario(&"quiet_residential_haven")
	check_eq(events.size(), 2, "start emits the initial state of both objectives")
	_service.evaluate_now()
	check_eq(events.size(), 2, "a no-op evaluation does not re-emit")
	_add_park(&"parcel_test_park_1", Rect2(-140.0, -70.0, 40.0, 30.0))
	_service.evaluate_now()
	check_eq(events.size(), 3, "one changed objective emits one update")
	EventBus.objective_updated.disconnect(on_update)
	_end()


func test_zero_road_scenario_loads() -> void:
	_begin()
	_build_world()
	check_true(_service.start_scenario(&"eco_park_nature_reserve"), "the stub starts")
	check_eq(_network.get_segment_count(), 0, "it has zero roads")
	check_eq(_parcels.get_count(), 0, "and nothing else")
	check_eq(_service.get_objective_count(), 0, "no objectives")
	check_eq(_service.get_objective_rows().size(), 0, "no rows")
	check_false(_service.is_scenario_complete(), "a stub is never complete")
	check_true(_service.get_active_def().stub, "it is flagged as a stub")
	_end()


func test_heritage_is_preserved_when_untouched_and_lost_when_rezoned() -> void:
	_begin()
	_build_world()
	_service.start_scenario(&"campus_housing_renewal")
	check_false(
		_service.is_objective_complete(&"keep_heritage"),
		"the guard waits for the other objectives"
	)
	_add_residential(&"bld_test_a", Vector2(-140.0, -25.0))
	_add_residential(&"bld_test_b", Vector2(-90.0, -25.0))
	_service.evaluate_now()
	check_eq(_service.get_objective_progress(&"renewal_homes"), 1.0, "four homes")
	check_false(
		_service.is_objective_complete(&"renewal_budget"),
		"the budget floor still has to hold for its days"
	)
	check_false(
		_service.is_objective_complete(&"keep_heritage"),
		"and the guard waits for that hold too"
	)
	# One game-day at 1x is 24 h x 200 ticks x 0.05 s = 240 real seconds.
	for _day in 3:
		GameClock.advance(240.0)
	check_eq(GameClock.get_day_index(), 3, "three days pass")
	check_true(_service.is_objective_complete(&"renewal_budget"), "the floor held for 3 days")
	check_true(_service.is_objective_complete(&"keep_heritage"), "the untouched lot is preserved")
	check_true(_service.is_scenario_complete(), "every objective is complete")
	_end()

	_begin()
	_build_world()
	_service.start_scenario(&"campus_housing_renewal")
	var heritage := _parcels.get_parcel(&"parcel_heritage")
	check_true(heritage != null, "the heritage lot exists")
	if heritage != null:
		heritage.zone = ZoneParcel.Zone.COMMERCIAL
		_parcels.touch(&"parcel_heritage")
	_add_residential(&"bld_test_c", Vector2(-140.0, -25.0))
	_add_residential(&"bld_test_d", Vector2(-90.0, -25.0))
	_service.evaluate_now()
	check_eq(_service.get_objective_progress(&"renewal_homes"), 1.0, "the homes are done")
	check_false(
		_service.is_objective_complete(&"keep_heritage"),
		"a rezoned heritage lot never completes the guard"
	)
	check_false(_service.is_scenario_complete(), "the scenario stays open")
	_end()


func test_save_and_load_restore_objective_state_mid_scenario() -> void:
	_begin()
	_build_world()
	_service.start_scenario(&"quiet_residential_haven")
	_add_park(&"parcel_test_park_1", Rect2(-140.0, -70.0, 40.0, 30.0))
	_service.evaluate_now()
	check_almost(_service.get_objective_progress(&"haven_parks"), 0.5, 0.0001, "half before the save")
	check_eq(SaveService.save_slot(SLOT), OK, "the mid-scenario save writes")
	_add_park(&"parcel_test_park_2", Rect2(-90.0, -70.0, 30.0, 30.0))
	_service.evaluate_now()
	check_almost(_service.get_objective_progress(&"haven_parks"), 1.0, 0.0001, "complete after it")
	check_eq(SaveService.load_slot(SLOT), OK, "the save loads")
	check_almost(
		_service.get_objective_progress(&"haven_parks"),
		0.5,
		0.0001,
		"the objective state is restored to the boundary"
	)
	check_false(_service.is_objective_complete(&"haven_parks"), "and is not complete again")
	check_eq(_service.get_active_def().id, &"quiet_residential_haven", "the scenario is restored")
	_end()


func test_sandbox_is_reachable_by_its_own_id() -> void:
	_begin()
	_build_world()
	check_true(_service.start_scenario(&"sandbox"), "--scenario=sandbox reaches the sandbox")
	check_eq(_service.get_active_def().id, &"sandbox", "the sandbox is active")
	check_eq(_service.get_objective_count(), 0, "with no objectives")
	check_false(EconomyManager.is_infinite_funds, "fixed funds by default")
	check_eq(_service.get_active_def().terrain_preset, &"rolling", "generated terrain by default")
	_end()


func test_sandbox_has_no_objectives_and_a_funds_toggle() -> void:
	_begin()
	_build_world()
	check_true(_service.start_sandbox(true, false), "infinite sandbox starts")
	check_eq(GameState.scenario_id, &"sandbox", "GameState is in sandbox")
	check_true(EconomyManager.is_infinite_funds, "infinite funds on")
	check_eq(_service.get_objective_count(), 0, "no objectives")
	check_false(_service.is_scenario_complete(), "and no completion")
	check_eq(_service.get_active_def().terrain_preset, &"flat", "empty terrain")
	check_true(_service.start_sandbox(false, true), "fixed sandbox starts")
	check_false(EconomyManager.is_infinite_funds, "fixed funds")
	check_eq(
		EconomyManager.get_balance_cents(),
		EconomyManager.STARTING_BALANCE_CENTS,
		"the standard starting balance"
	)
	check_eq(_service.get_active_def().terrain_preset, &"rolling", "generated terrain")
	_end()


## B3: no shipped objective is already complete when its scenario starts.
func test_no_objective_in_any_shipped_scenario_is_complete_at_start() -> void:
	_begin()
	_build_world()
	var started := 0
	for def in _service.get_catalog():
		if def.objectives.is_empty():
			continue
		check_true(_service.start_scenario(def.id), "scenario '%s' starts" % def.id)
		started += 1
		for row in _service.get_objective_rows():
			check_false(
				bool(row.get("completed", false)),
				"%s: '%s' starts incomplete" % [def.id, str(row.get("label", ""))]
			)
		check_eq(_service.get_completed_count(), 0, "%s: none complete at start" % def.id)
	check_eq(started, 7, "the three original and four road workshop scenarios were checked")
	_end()


## B2: a missing measurement is not a zero. An AT_MOST metric objective must hold its
## progress through a day rollover instead of completing on a fabricated 0 dB(A).
func test_missing_metric_data_never_completes_a_held_objective() -> void:
	_begin()
	_build_world(false)
	check_true(_service.start_scenario(&"quiet_residential_haven"), "the haven starts no metrics")
	check_false(_service.has_data(&"haven_calm"), "the noise objective has no data")
	check_almost(_service.get_objective_progress(&"haven_calm"), 0.0, 0.0001, "no progress")
	GameClock.advance(240.0)
	check_eq(GameClock.get_day_index(), 1, "the day rolled over")
	check_false(
		_service.is_objective_complete(&"haven_calm"),
		"a day with no measurement does not complete it"
	)
	check_almost(
		_service.get_objective_progress(&"haven_calm"), 0.0, 0.0001, "the meter holds at zero"
	)
	_end()

	_begin()
	_build_world(true)
	check_true(_service.start_scenario(&"quiet_residential_haven"), "the haven starts")
	check_false(_service.has_data(&"haven_calm"), "an empty metric field is no data")
	GameClock.advance(240.0)
	check_false(
		_service.is_objective_complete(&"haven_calm"),
		"an empty field does not complete it either"
	)
	check_almost(_service.get_objective_progress(&"haven_calm"), 0.0, 0.0001, "still zero")
	_end()


func test_the_service_degrades_without_the_world_services() -> void:
	_begin()
	var service := ScenarioService.new()
	get_tree_root().add_child(service)
	_nodes.append(service)
	check_true(service.start_scenario(&"quiet_residential_haven"), "it starts with no lanes present")
	check_eq(service.get_objective_count(), 2, "the objectives still exist")
	check_eq(service.get_objective_progress(&"haven_parks"), 0.0, "with zero observed parks")
	check_eq(service.get_progress_label(&"haven_parks"), "0%", "and an honest label")
	check_eq(EconomyManager.get_balance_cents(), 18_000_000, "the budget still applies")
	_end()


# --- the UI -----------------------------------------------------------------


func test_ui_panel_shows_scenario_rows_picker_and_completion() -> void:
	_begin()
	var fake := FakeScenarioService.new()
	var def := ScenarioDef.make_sandbox(false, false, 0)
	def.name = "Fake Haven"
	fake.def = def
	fake.rows = [{"id": &"park", "label": "Zone a park", "progress": 0.5, "completed": false}]
	fake.catalog = [def]
	ServiceLocator.register(&"scenarios", fake)

	var hud := _mount_hud()
	check_true(hud.is_panel_visible(), "the panel is visible with a service")
	check_eq(hud.get_title_text(), "Fake Haven", "the scenario name")
	check_eq(hud.get_summary_text(), "0 / 1 goals complete", "the progress summary")
	var texts := hud.get_objective_texts()
	check_eq(texts.size(), 1, "one objective row")
	if texts.size() == 1:
		check_true(texts[0].contains("50%"), "the row shows 50 percent: %s" % texts[0])

	hud.open_picker()
	check_true(hud.is_picker_open(), "the picker opens")
	check_eq(hud.get_picker_scenario_ids().size(), 1, "it lists one scenario")
	check_true(hud.start_scenario_from_picker(&"quiet_residential_haven"), "a start button works")
	check_eq(fake.started.size(), 1, "the fake service received the start")
	if fake.started.size() == 1:
		check_eq(fake.started[0], &"quiet_residential_haven", "with the right id")
	check_false(hud.is_picker_open(), "and the picker closes")

	fake.complete = true
	hud.refresh()
	check_true(hud.is_completion_open(), "completion opens the modal")
	check_eq(hud.get_completion_title(), "Scenario complete", "with a real title")
	check_eq(GameState.play_state, GameState.PlayState.MODAL, "the modal holds the play state")
	hud.dismiss_completion()
	check_false(hud.is_completion_open(), "Continue closes it")
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "and the play state comes back")

	_dispose(hud)
	ServiceLocator.unregister(&"scenarios", fake)
	_end()


## B7, order one: the completion modal opens first and a sheet opens on top. Dismissing
## the modal must not clear the sheet's pause.
func test_completion_dismiss_keeps_a_newer_sheet_pause() -> void:
	_begin()
	var fake := _complete_fake()
	ServiceLocator.register(&"scenarios", fake)
	var hud := _mount_hud()
	check_true(hud.is_completion_open(), "the completion modal is open")
	check_eq(GameState.play_state, GameState.PlayState.MODAL, "the scenario modal holds the pause")
	var sheet := ModalHost.new()
	get_tree_root().add_child(sheet)
	check_true(sheet.open(&"test_sheet", "Test sheet", ["Body"], []), "a sheet opens on top")
	hud.dismiss_completion()
	check_eq(GameState.play_state, GameState.PlayState.MODAL, "the open sheet keeps its pause")
	sheet.close()
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "closing the sheet restores play")
	_dispose(sheet)
	_dispose(hud)
	ServiceLocator.unregister(&"scenarios", fake)
	_end()


## B7, order two: a sheet is already open when the completion modal opens. The modal
## never took the pause, so dismissing it must leave the sheet in charge.
func test_completion_dismiss_after_an_earlier_sheet_keeps_its_pause() -> void:
	_begin()
	var fake := _complete_fake()
	ServiceLocator.register(&"scenarios", fake)
	var sheet := ModalHost.new()
	get_tree_root().add_child(sheet)
	check_true(sheet.open(&"test_sheet", "Test sheet", ["Body"], []), "the sheet opens first")
	check_eq(GameState.play_state, GameState.PlayState.MODAL, "the sheet holds the pause")
	var hud := _mount_hud()
	check_true(hud.is_completion_open(), "the completion modal opens above the sheet")
	hud.dismiss_completion()
	check_eq(GameState.play_state, GameState.PlayState.MODAL, "the earlier sheet keeps its pause")
	sheet.close()
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "closing the sheet restores play")
	_dispose(sheet)
	_dispose(hud)
	ServiceLocator.unregister(&"scenarios", fake)
	_end()


## B7, order three: a sheet opened first closes underneath the visible completion
## modal. The modal must take the pause back rather than let the camera run behind it.
func test_completion_retakes_the_pause_when_the_sheet_below_closes() -> void:
	_begin()
	var fake := _complete_fake()
	ServiceLocator.register(&"scenarios", fake)
	var sheet := ModalHost.new()
	get_tree_root().add_child(sheet)
	check_true(sheet.open(&"test_sheet", "Test sheet", ["Body"], []), "the sheet opens first")
	var hud := _mount_hud()
	check_true(hud.is_completion_open(), "the completion modal opens behind it")
	sheet.close()
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "the sheet gives the pause back")
	hud.refresh()
	check_eq(
		GameState.play_state,
		GameState.PlayState.MODAL,
		"the visible modal takes the pause back"
	)
	hud.dismiss_completion()
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "dismissing it gives the pause back")
	_dispose(sheet)
	_dispose(hud)
	ServiceLocator.unregister(&"scenarios", fake)
	_end()


func test_ui_degrades_without_a_service_and_builds_overview_lines() -> void:
	_begin()
	var hud := _mount_hud()
	check_false(hud.is_panel_visible(), "no service hides the panel")
	_dispose(hud)

	var fake := FakeScenarioService.new()
	var def := ScenarioDef.make_sandbox(false, false, 0)
	def.name = "Fake Haven"
	fake.def = def
	fake.rows = [{"id": &"park", "label": "Zone a park", "progress": 1.0, "completed": true}]
	var lines := ScenarioHud.build_overview_lines(fake)
	check_true(lines.size() >= 2, "the overview gets scenario and objective lines")
	if lines.size() >= 2:
		check_true(lines[0].contains("Fake Haven"), "the scenario line names it")
		check_true(lines[1].contains("1 / 1"), "the objective line counts it")
	check_true(ScenarioHud.build_overview_lines(null).is_empty(), "no service means no extra lines")
	_end()


# --- helpers ----------------------------------------------------------------


func _begin() -> void:
	if not _ids_captured:
		_ids_baseline = Ids.snapshot()
		_ids_captured = true
	Ids.restore(_ids_baseline)
	if not _state_captured:
		_original_scenario_id = GameState.scenario_id
		_original_district_name = GameState.district_name
		_state_captured = true
	CommandStack.clear()
	EconomyManager.reset()
	GameClock.reset(1)
	GameClock.set_speed(1)
	GameState.set_scenario(&"sandbox")
	GameState.set_district_name("Blockscape")
	GameState.play_state = GameState.PlayState.PLAYING
	RoadService.set_network(null)
	for key in [&"parcels", &"buildings", &"metrics", &"sim", &"scenarios"]:
		ServiceLocator.unregister(key)
	SaveService.unregister_provider(&"scenarios")
	SaveService.mark_clean()
	SaveSlots.ensure_parent(SaveSlots.path_for(SLOT))
	SaveSlots.delete_slot(SLOT)


func _end() -> void:
	for node in _nodes:
		if node != null and is_instance_valid(node):
			var parent := node.get_parent()
			if parent != null:
				parent.remove_child(node)
			node.free()
	_nodes.clear()
	_parcels = null
	_network = null
	_registry = null
	_service = null
	_metrics = null
	_sim = null
	for key in [&"parcels", &"buildings", &"metrics", &"sim", &"scenarios"]:
		ServiceLocator.unregister(key)
	RoadService.set_network(null)
	EconomyManager.reset()
	GameClock.reset(1)
	GameState.set_scenario(_original_scenario_id)
	GameState.set_district_name(_original_district_name)
	GameState.play_state = GameState.PlayState.PLAYING
	SaveSlots.delete_slot(SLOT)


func _build_world(with_fakes := true) -> void:
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	_nodes.append(_parcels)

	_network = RoadNetwork.new()
	get_tree_root().add_child(_network)
	_nodes.append(_network)
	RoadService.set_network(_network)

	_registry = BuildingRegistry.new()
	get_tree_root().add_child(_registry)
	_nodes.append(_registry)
	_registry.setup(null)

	if with_fakes:
		_metrics = FakeMetrics.new()
		ServiceLocator.register(&"metrics", _metrics)
		_sim = FakeSim.new()
		ServiceLocator.register(&"sim", _sim)

	_service = ScenarioService.new()
	get_tree_root().add_child(_service)
	_nodes.append(_service)


func _complete_fake() -> FakeScenarioService:
	var fake := FakeScenarioService.new()
	var def := ScenarioDef.make_sandbox(false, false, 0)
	def.name = "Fake Haven"
	fake.def = def
	fake.rows = [{"id": &"park", "label": "Zone a park", "progress": 1.0, "completed": true}]
	fake.complete = true
	return fake


## A loadable definition whose only variable part is its starting layouts, for the
## layout-row fuzz test.
func _scenario_dict(layouts: Dictionary) -> Dictionary:
	return {
		"id": "fuzz_scenario",
		"name": "Fuzz Scenario",
		"brief": "A fuzz fixture.",
		"stub": true,
		"seed": 1,
		"terrain": {"preset": "flat"},
		"budget": {"mode": "fixed", "starting_cents": 1000000},
		"target_agents": {"visible": 1, "statistical": 1},
		"constraints": {},
		"starting_layouts": layouts,
		"objectives": [],
	}


func _metric_objective(comparison: int, threshold: float) -> ScenarioObjective:
	var objective := ScenarioObjective.new()
	objective.id = &"metric"
	objective.kind = ScenarioObjective.Kind.METRIC
	objective.label = "Metric hold"
	objective.metric = &"noise"
	objective.comparison = comparison as ScenarioObjective.Comparison
	objective.threshold = threshold
	return objective


func _tracker(objectives: Array) -> ScenarioObjectiveTracker:
	var typed: Array[ScenarioObjective] = []
	for raw in objectives:
		var objective: ScenarioObjective = raw as ScenarioObjective
		if objective != null:
			typed.append(objective)
	var tracker := ScenarioObjectiveTracker.new()
	tracker.setup(typed)
	return tracker


func _add_park(parcel_id: StringName, rect: Rect2) -> void:
	var parcel := ZoneParcel.new()
	parcel.id = parcel_id
	parcel.zone = ZoneParcel.Zone.PARK
	parcel.density = 0
	check_true(parcel.assign_polygon(_rect_points(rect), 0.0), "the park outline is valid")
	check_true(_parcels.add_parcel(parcel), "the park lot registers: %s" % parcel_id)


func _add_residential(instance_id: StringName, center: Vector2) -> void:
	check_true(_registry.add(_box_instance(instance_id, center, &"residential")), "a test home places")


func _box_instance(instance_id: StringName, center: Vector2, use_tag: StringName) -> BuildingInstance:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = StringName("bp_%s" % String(instance_id))
	blueprint.name = "Test Box"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = use_tag
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, 12.0, 10.0), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	var instance := BuildingInstance.new()
	instance.id = instance_id
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(center.x, 0.0, center.y))
	return instance


func _rect_points(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		rect.position,
		rect.position + Vector2(rect.size.x, 0.0),
		rect.position + rect.size,
		rect.position + Vector2(0.0, rect.size.y),
	])


func _same_values(a: PackedFloat32Array, b: PackedFloat32Array) -> bool:
	if a.size() != b.size():
		return false
	for index in a.size():
		if a[index] != b[index]:
			return false
	return true


func _mount_hud() -> ScenarioHud:
	var packed := load("res://ui/scenario/ScenarioHud.tscn") as PackedScene
	check_true(packed != null, "the scenario HUD scene loads")
	if packed == null:
		return ScenarioHud.new()
	var hud := packed.instantiate() as ScenarioHud
	get_tree_root().add_child(hud)
	hud.refresh()
	return hud


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()
