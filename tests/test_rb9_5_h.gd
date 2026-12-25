extends "res://tests/TestCase.gd"
## RB9.5 H: first-use and visual clarity on the released scenario HUD. Entry,
## goals, optional hint, win actions and the free-build continuation read in words,
## not color alone.

var _hud: ScenarioHud = null
var _hud_nodes: Array[Node] = []


class UiDef:
	extends RefCounted
	var id: StringName = &""
	var name: String = ""
	var brief: String = ""
	var stub := false
	var constraints: Dictionary = {}
	var objectives: Array = []


class UiService:
	extends RefCounted
	signal scenario_started(scenario_id: StringName)
	var def: Object = null
	var rows: Array = []
	var complete := false
	var catalog: Array = []
	var retried := 0
	var free_build := 0

	func get_active_def() -> Object:
		return def

	func get_objective_count() -> int:
		return rows.size()

	func get_completed_count() -> int:
		var n := 0
		for raw in rows:
			if bool((raw as Dictionary).get("completed", false)):
				n += 1
		return n

	func get_objective_rows() -> Array:
		return rows

	func is_scenario_complete() -> bool:
		return complete

	func get_catalog() -> Array:
		return catalog

	func get_summary_lines() -> Array[String]:
		var lines: Array[String] = ["Scenario: clarity"]
		return lines

	func has_scenario(id: StringName) -> bool:
		for raw in catalog:
			if str((raw as Object).get("id")) == String(id):
				return true
		return false

	func is_workshop_id(id: StringName) -> bool:
		return id in [&"road_workshop", &"market_street_turn", &"mill_gate", &"two_schools_one_hill"]

	func start_scenario(id: StringName) -> bool:
		for raw in catalog:
			var item: Object = raw
			if str(item.get("id")) == String(id):
				def = item
				rows = []
				complete = false
				scenario_started.emit(id)
				return true
		return false

	func retry_active() -> bool:
		retried += 1
		complete = false
		rows = []
		return true

	func continue_in_free_build() -> bool:
		free_build += 1
		var sandbox := UiDef.new()
		sandbox.id = &"sandbox"
		sandbox.name = "Sandbox"
		sandbox.brief = "Free build."
		def = sandbox
		rows = []
		complete = false
		return true

	func start_sandbox(_infinite: bool, _terrain: bool) -> bool:
		return continue_in_free_build()


func _catalog() -> Array:
	var out: Array = []
	for row in [[&"road_workshop", "Road Workshop", "Try any road edit without zoning gates."], [&"market_street_turn", "Market Street Turn", "Clear the market queue."], [&"mill_gate", "Mill Gate", "Fix the mill gate."], [&"two_schools_one_hill", "Two Schools, One Hill", "Fix the hill road."]]:
		var d := UiDef.new()
		d.id = row[0]
		d.name = row[1]
		d.brief = row[2]
		if d.id == &"market_street_turn":
			d.constraints = {"hint": "Try a roundabout on the centre junction."}
		out.append(d)
	return out


func _begin() -> UiService:
	var service := UiService.new()
	service.catalog = _catalog()
	ServiceLocator.unregister(&"scenarios")
	ServiceLocator.register(&"scenarios", service)
	GameState.play_state = GameState.PlayState.PLAYING
	var packed := load("res://ui/scenario/ScenarioHud.tscn") as PackedScene
	_hud = packed.instantiate() as ScenarioHud
	get_tree_root().add_child(_hud)
	_hud_nodes.append(_hud)
	_hud.refresh()
	return service


func _end(service: UiService) -> void:
	for node in _hud_nodes:
		if node != null and is_instance_valid(node):
			var parent := node.get_parent()
			if parent != null:
				parent.remove_child(node)
			node.free()
	_hud_nodes.clear()
	_hud = null
	ServiceLocator.unregister(&"scenarios", service)
	GameState.play_state = GameState.PlayState.PLAYING


func test_first_use_entry_uses_words_and_reaches_road_workshop() -> void:
	var service := _begin()
	var workshop := _hud.get_workshop_button()
	check_true(workshop != null and workshop.visible, "Road Workshop entry is visible on first use")
	check_eq(workshop.text, "Road Workshop", "entry names the workshop in words")
	check_true(_hud.get_brief_button().text == "Brief", "brief action has a readable label")
	_hud.open_picker()
	check_true(_hud.is_picker_open(), "challenge picker opens")
	check_eq(_hud.get_picker_scenario_ids().size(), 4, "catalog-shaped picker lists all four road entries")
	check_true(_hud.start_scenario_from_picker(&"market_street_turn"), "challenge starts from picker")
	check_true(_hud.is_brief_open(), "challenge brief opens")
	check_eq(_hud.get_brief_title(), "Market Street Turn", "brief names the challenge")
	check_true(_hud.get_brief_text().contains("market queue"), "brief states the problem in plain words")
	check_eq(_hud.get_start_button().text, "Start", "brief primary action says Start")
	_end(service)


func test_hint_is_optional_readable_and_replayable() -> void:
	var service := _begin()
	check_true(service.start_scenario(&"market_street_turn"), "challenge starts")
	_hud.refresh()
	check_true(_hud.is_brief_open(), "brief shows")
	var hint_button := _hud.get_hint_button()
	check_true(hint_button != null and hint_button.visible, "hint control is offered")
	check_eq(hint_button.text, "Show hint", "hint starts as an optional action")
	check_false(_hud.is_hint_open(), "hint text is hidden by default")
	check_true(_hud.get_hint_text().contains("roundabout"), "hint gives one concrete idea")
	hint_button.pressed.emit()
	check_true(_hud.is_hint_open(), "hint opens on press")
	check_eq(hint_button.text, "Hide hint", "open hint labels its dismiss action")
	check_true(_hud.get_hint_label().text.contains("roundabout"), "hint text is visible with words, not color only")
	hint_button.pressed.emit()
	check_false(_hud.is_hint_open(), "hint dismisses")
	check_eq(hint_button.text, "Show hint", "dismissed hint can be replayed")
	hint_button.pressed.emit()
	check_true(_hud.is_hint_open(), "hint replays")
	_hud.dismiss_brief()
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "Start resumes play")
	_end(service)


func test_win_card_actions_are_worded_and_free_build_hides_challenge_brief() -> void:
	var service := _begin()
	service.start_scenario(&"market_street_turn")
	service.rows = [{"id": &"flow", "label": "Keep measured junction delay at or below 7.0 s", "progress": 1.0, "completed": true}]
	service.complete = true
	_hud.refresh()
	check_true(_hud.is_completion_open(), "completion card opens")
	var retry := _hud.get_completion_retry_button()
	var edit := _hud.get_completion_edit_button()
	var keep := _hud.get_completion_keep_button()
	check_eq(retry.text, "Retry", "Retry is named in words")
	check_eq(edit.text, "Edit again", "Edit again is named in words")
	check_eq(keep.text, "Keep in free build", "free-build continuation is named in words")
	check_eq(_hud.get_retry_button().text, "Retry", "panel Retry action also reads in words")
	retry.pressed.emit()
	check_eq(service.retried, 1, "Retry goes through the scenario owner")
	service.complete = true
	_hud.refresh()
	keep.pressed.emit()
	check_eq(service.free_build, 1, "Keep in free build goes through the scenario owner")
	check_eq(str(service.get_active_def().get("id")), "sandbox", "free build lands in the sandbox")
	check_false(_hud.is_brief_open(), "sandbox never shows a challenge brief")
	_end(service)
