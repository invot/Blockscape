extends "res://tests/TestCase.gd"
## UX3.3: scenario brief and goals (F21).
##
## Covers, against a fake scenario service: a scenario start opens the centred brief
## with name, story, every goal with its target and the enforced rule, and holds the
## play state; Start resumes play; the goals panel lists each goal with a progress
## bar and numeric progress, closest to done first, with a one-sentence hover
## explanation; the Brief button reopens the card; the sandbox never shows a brief;
## a goal completion posts a notice; a broken no-industrial rule posts a severity-1
## notice with a world focus; and a missing service hides everything.

var _hud: ScenarioHud = null
var _service: FakeScenarioService = null
var _notices: Array = []


class FakeScenarioDef:
	extends RefCounted
	var id: StringName = &""
	var name: String = ""
	var brief: String = ""
	var stub := false
	var constraints: Dictionary = {}
	var objectives: Array = []


class FakeScenarioService:
	extends RefCounted
	signal scenario_started(scenario_id: StringName)

	var def: Object = null
	var rows: Array = []
	var complete := false
	var catalog: Array = []
	var started: Array[StringName] = []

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
		var lines: Array[String] = ["Scenario: %s" % (str(def.get("name")) if def != null else "none")]
		return lines

	func start_scenario(scenario_id: StringName) -> bool:
		started.append(scenario_id)
		var catalog_def := _find_def(scenario_id)
		if catalog_def == null:
			return false
		def = catalog_def
		complete = false
		rows = []
		scenario_started.emit(scenario_id)
		return true

	func start_sandbox(_infinite_funds: bool, _generated_terrain: bool) -> bool:
		var sandbox := FakeScenarioDef.new()
		sandbox.id = &"sandbox"
		sandbox.name = "Sandbox"
		sandbox.brief = "Free build: no goals."
		def = sandbox
		rows = []
		complete = false
		return true

	func _find_def(scenario_id: StringName) -> Object:
		for raw in catalog:
			var def_object: Object = raw
			if def_object != null and StringName(str(def_object.get("id"))) == scenario_id:
				return def_object
		return null


class FakeParcelsService:
	extends RefCounted
	var parcels: Array = []
	var revision := 0

	func get_parcels() -> Array:
		return parcels

	func get_revision() -> int:
		return revision


class FakeParcel:
	extends RefCounted
	var id: StringName = &"parcel_1"
	var zone: int = 3
	var polygon := PackedVector2Array()

	func get_polygon() -> PackedVector2Array:
		return polygon


func _begin() -> void:
	_notices.clear()
	ServiceLocator.unregister(&"scenarios")
	ServiceLocator.unregister(&"parcels")
	GameState.play_state = GameState.PlayState.PLAYING
	GameClock.reset(1)
	if not EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.connect(_on_notice)


func _end() -> void:
	if EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.disconnect(_on_notice)
	if _hud != null and is_instance_valid(_hud):
		var parent := _hud.get_parent()
		if parent != null:
			parent.remove_child(_hud)
		_hud.free()
	_hud = null
	ServiceLocator.unregister(&"scenarios")
	ServiceLocator.unregister(&"parcels")
	GameState.play_state = GameState.PlayState.PLAYING
	GameClock.reset(1)
	_notices.clear()


func _on_notice(notice: Dictionary) -> void:
	_notices.append(notice)


func _objective(
	id: StringName, label: String, kind: int, count_value: int = 1,
	zone_value: int = -1, use_tag_value: StringName = &"",
	threshold_value: float = 0.0, required_days_value: int = 0,
	comparison_value: int = 0, unit_value: String = ""
) -> ScenarioObjective:
	var objective := ScenarioObjective.new()
	objective.id = id
	objective.label = label
	objective.kind = kind as ScenarioObjective.Kind
	objective.count = count_value
	objective.zone = zone_value
	objective.use_tag = use_tag_value
	objective.threshold = threshold_value
	objective.required_days = required_days_value
	objective.comparison = comparison_value as ScenarioObjective.Comparison
	objective.unit = unit_value
	if kind == ScenarioObjective.Kind.PRESERVE:
		objective.parcel_id = &"parcel_heritage"
	return objective


func _haven_def() -> FakeScenarioDef:
	var def := FakeScenarioDef.new()
	def.id = &"haven_probe"
	def.name = "Haven Probe"
	def.brief = "Build a calm neighbourhood with homes, parks and a treasury to match."
	def.constraints = {"no_industrial": true}
	def.objectives = [
		_objective(
			&"homes", "Add 60 homes", ScenarioObjective.Kind.COUNT, 60, 0, &"residential"
		),
		_objective(&"parks", "Zone 2 parks", ScenarioObjective.Kind.COUNT, 2, 4),
		_objective(&"hall", "Keep the old hall", ScenarioObjective.Kind.PRESERVE),
		_objective(
			&"budget", "Stay solvent", ScenarioObjective.Kind.BUDGET, 1, -1, &"",
			12000000.0, 3
		),
	]
	return def


func _rows() -> Array:
	return [
		{"id": &"homes", "label": "Add 60 homes", "progress": 41.0 / 60.0, "completed": false},
		{"id": &"parks", "label": "Zone 2 parks", "progress": 0.5, "completed": false},
		{"id": &"hall", "label": "Keep the old hall", "progress": 0.0, "completed": false},
		{"id": &"budget", "label": "Stay solvent", "progress": 1.0 / 3.0, "completed": false},
	]


func _start_fake() -> FakeScenarioService:
	var service := FakeScenarioService.new()
	var def := _haven_def()
	service.catalog = [def]
	service.def = null
	service.rows = []
	ServiceLocator.register(&"scenarios", service)
	_service = service
	var packed := load("res://ui/scenario/ScenarioHud.tscn") as PackedScene
	check_true(packed != null, "the scenario HUD scene loads")
	if packed != null:
		_hud = packed.instantiate() as ScenarioHud
		get_tree_root().add_child(_hud)
		_hud.refresh()
	check_true(_hud != null, "the scenario HUD mounts")
	return service


# --- required behaviours ----------------------------------------------------


func test_starting_a_scenario_shows_the_brief_and_pauses() -> void:
	_begin()
	var service := _start_fake()
	if _hud == null:
		_end()
		return
	check_false(_hud.is_brief_open(), "no brief before a scenario starts")
	check_true(service.start_scenario(&"haven_probe"), "the scenario starts")
	_hud.refresh()
	check_true(_hud.is_brief_open(), "the brief card opens on start")
	check_eq(_hud.get_brief_title(), "Haven Probe", "the card names the scenario")
	check_true(_hud.get_brief_text().contains("calm neighbourhood"), "the card tells the story")
	var goals := _hud.get_brief_goal_texts()
	check_eq(goals.size(), 4, "one line per goal")
	for goal in goals:
		check_true(goal.contains("•"), "each goal is a line: %s" % goal)
	if goals.size() >= 4:
		check_true(goals[0].contains("60 homes"), "the home goal names its target: %s" % goals[0])
		check_true(goals[1].contains("2 park lots"), "the park goal names its target: %s" % goals[1])
		check_true(goals[2].contains("lot unchanged"), "the guard goal names its target: %s" % goals[2])
		check_true(goals[3].contains("3 days"), "the budget goal names its target: %s" % goals[3])
	var rules := _hud.get_brief_constraint_texts()
	check_eq(rules.size(), 1, "the one enforced rule is listed")
	if rules.size() == 1:
		check_eq(rules[0], "No industrial zones", "the rule is in player words")
	check_eq(GameState.play_state, GameState.PlayState.MODAL, "the brief holds the pause")
	_end()


func test_start_button_resumes_play() -> void:
	_begin()
	var service := _start_fake()
	if _hud == null:
		_end()
		return
	service.start_scenario(&"haven_probe")
	_hud.refresh()
	check_true(_hud.is_brief_open(), "the brief is open")
	var start := _hud.get_start_button()
	check_true(start != null and start.text == "Start", "the card has a Start button")
	if start != null:
		start.pressed.emit()
	check_false(_hud.is_brief_open(), "Start closes the brief")
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "and play resumes")
	_end()


func test_goals_panel_lists_numeric_progress_closest_to_done_first() -> void:
	_begin()
	var service := _start_fake()
	if _hud == null:
		_end()
		return
	service.start_scenario(&"haven_probe")
	service.rows = _rows()
	_hud.refresh()
	_hud.dismiss_brief()
	check_true(_hud.is_panel_visible(), "the goals panel shows after Start")
	check_eq(_hud.get_title_text(), "Haven Probe", "the panel names the scenario")
	check_eq(_hud.get_summary_text(), "0 / 4 goals complete", "the panel counts goals")
	var labels := _hud.get_goal_labels()
	check_eq(
		labels,
		["Add 60 homes", "Zone 2 parks", "Stay solvent", "Keep the old hall"],
		"the goal closest to done is first"
	)
	var numbers := _hud.get_goal_numbers()
	check_eq(numbers.size(), 4, "each goal has numbers")
	if numbers.size() == 4:
		check_eq(numbers[0], "41 / 60 homes", "the count goal shows current and target")
		check_eq(numbers[1], "1 / 2 park lots", "the park goal shows current and target")
		check_eq(numbers[2], "1 / 3 days", "the budget hold shows days held")
		check_eq(numbers[3], "0 / 1 lot kept", "the guard shows whether the lot is kept")
	var bars := _hud.get_goal_bars()
	check_eq(bars.size(), 4, "each goal has a progress bar")
	if bars.size() == 4:
		check_almost(bars[0].value, 41.0 / 60.0 * 100.0, 0.5, "the bar tracks the goal progress")
		check_false(bars[0].show_percentage, "the bar has no repeated percentage label")
	var tips := _hud.get_goal_tooltips()
	check_eq(tips.size(), 4, "each goal has a hover explanation")
	for tip in tips:
		check_true(not tip.is_empty(), "the hover explanation is present")
		check_true(tip.ends_with("."), "it is one sentence: %s" % tip)
	if tips.size() >= 4:
		check_eq(tips[0], "Counts each home you build on a lot.", "the home rule explains what counts")
		check_eq(tips[1], "Counts each park lot you zone.", "the park rule explains what counts")
		check_eq(tips[2], "Counts each full day the treasury stays at or above the target.", "budget rule")
		check_eq(tips[3], "Counts while this lot keeps its starting outline and zone.", "guard rule")
	# Reordering: a completed goal moves to the top.
	service.rows = [
		{"id": &"homes", "label": "Add 60 homes", "progress": 0.2, "completed": false},
		{"id": &"parks", "label": "Zone 2 parks", "progress": 1.0, "completed": true},
		{"id": &"hall", "label": "Keep the old hall", "progress": 0.0, "completed": false},
		{"id": &"budget", "label": "Stay solvent", "progress": 0.0, "completed": false},
	]
	_hud.refresh()
	var reordered := _hud.get_goal_labels()
	check_eq(reordered[0], "Zone 2 parks", "the done goal sorts first")
	_end()


func test_brief_button_reopens_the_card() -> void:
	_begin()
	var service := _start_fake()
	if _hud == null:
		_end()
		return
	service.start_scenario(&"haven_probe")
	service.rows = _rows()
	_hud.refresh()
	_hud.dismiss_brief()
	check_false(_hud.is_brief_open(), "the brief starts closed after Start")
	var button := _hud.get_brief_button()
	check_true(button != null and button.visible, "the panel has a visible Brief button")
	if button == null:
		_end()
		return
	check_eq(button.text, "Brief", "it reads Brief")
	button.pressed.emit()
	check_true(_hud.is_brief_open(), "Brief reopens the card")
	check_eq(_hud.get_brief_title(), "Haven Probe", "with the scenario name")
	check_eq(_hud.get_brief_goal_texts().size(), 4, "and every goal")
	check_eq(GameState.play_state, GameState.PlayState.MODAL, "the reopened brief pauses again")
	_hud.dismiss_brief()
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "and Start resumes again")
	_end()


func test_the_sandbox_never_shows_a_brief() -> void:
	_begin()
	var service := _start_fake()
	if _hud == null:
		_end()
		return
	check_true(service.start_sandbox(false, true), "the sandbox starts")
	_hud.refresh()
	check_false(_hud.is_brief_open(), "a sandbox shows no brief")
	check_false(_hud.get_brief_button().visible, "and no Brief button")
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "the sandbox is not paused")
	_hud.open_brief()
	check_false(_hud.is_brief_open(), "open_brief is a no-op in a sandbox")
	_end()


func test_goal_completion_posts_a_notice() -> void:
	_begin()
	var service := _start_fake()
	if _hud == null:
		_end()
		return
	service.start_scenario(&"haven_probe")
	service.rows = _rows()
	_hud.refresh()
	_hud.dismiss_brief()
	_notices.clear()
	check_true(_notices.is_empty(), "no notice while nothing completes")
	service.rows = [
		{"id": &"homes", "label": "Add 60 homes", "progress": 1.0, "completed": true},
		{"id": &"parks", "label": "Zone 2 parks", "progress": 0.5, "completed": false},
		{"id": &"hall", "label": "Keep the old hall", "progress": 0.0, "completed": false},
		{"id": &"budget", "label": "Stay solvent", "progress": 0.0, "completed": false},
	]
	_hud.refresh()
	var found := false
	for raw in _notices:
		var notice: Dictionary = raw
		if int(notice.get("severity", -1)) == 0 and str(notice.get("text", "")).contains("Add 60 homes"):
			found = true
			check_true(str(notice.get("text", "")).begins_with("Goal complete:"), "a goal notice")
	check_true(found, "completing a goal posts a severity-0 notice")
	_end()


# --- extra coverage ---------------------------------------------------------


func test_missing_service_hides_everything() -> void:
	_begin()
	var service := _start_fake()
	if _hud == null:
		_end()
		return
	service.start_scenario(&"haven_probe")
	_hud.refresh()
	check_true(_hud.is_brief_open(), "the brief is open")
	ServiceLocator.unregister(&"scenarios")
	_hud.refresh()
	check_false(_hud.is_panel_visible(), "the panel hides with no service")
	check_false(_hud.is_brief_open(), "the brief hides with no service")
	check_false(_hud.is_completion_open(), "the completion modal hides with no service")
	check_false(_hud.is_picker_open(), "the picker hides with no service")
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "the pause is given back")
	_end()


func test_breaking_the_no_industrial_rule_posts_a_notice_with_focus() -> void:
	_begin()
	var parcels := FakeParcelsService.new()
	ServiceLocator.register(&"parcels", parcels)
	var service := _start_fake()
	if _hud == null:
		_end()
		return
	service.start_scenario(&"haven_probe")
	_hud.refresh()
	_hud.dismiss_brief()
	_notices.clear()
	var parcel := FakeParcel.new()
	parcel.id = &"parcel_ind"
	parcel.zone = 3
	parcel.polygon = PackedVector2Array([
		Vector2(10.0, 20.0), Vector2(30.0, 20.0), Vector2(30.0, 40.0), Vector2(10.0, 40.0)
	])
	parcels.parcels = [parcel]
	parcels.revision = 1
	_hud.refresh()
	var found := false
	for raw in _notices:
		var notice: Dictionary = raw
		if int(notice.get("severity", -1)) == 1:
			found = true
			check_true(str(notice.get("text", "")).contains("industrial"), "the rule is named")
			check_true(notice.has("focus"), "the notice focuses the offending lot")
			if notice.has("focus"):
				var focus: Vector3 = notice["focus"]
				check_almost(focus.x, 20.0, 0.01, "focus x is the lot centre")
				check_almost(focus.z, 30.0, 0.01, "focus z is the lot centre")
	check_true(found, "an industrial lot in a no-industrial scenario posts a warning")
	_end()


func test_a_service_toast_suppresses_the_duplicate_notice() -> void:
	_begin()
	var service := _start_fake()
	if _hud == null:
		_end()
		return
	service.start_scenario(&"haven_probe")
	service.rows = _rows()
	_hud.refresh()
	_hud.dismiss_brief()
	_notices.clear()
	# The shipped service sends this toast before the panel's next poll.
	EventBus.toast.emit(0, "Goal complete: Add 60 homes.")
	service.rows = [
		{"id": &"homes", "label": "Add 60 homes", "progress": 1.0, "completed": true},
		{"id": &"parks", "label": "Zone 2 parks", "progress": 0.5, "completed": false},
	]
	_hud.refresh()
	var duplicate := false
	for raw in _notices:
		var notice: Dictionary = raw
		if str(notice.get("text", "")).contains("Add 60 homes"):
			duplicate = true
	check_false(duplicate, "no second notice when the service toast was just posted")
	_end()
