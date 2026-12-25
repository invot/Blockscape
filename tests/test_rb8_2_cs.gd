extends "res://tests/TestCase.gd"
## RB8.2 C/S + RB8.4 H: catalog content, versioned records, retry/free-build flow,
## menu entry, picker discovery and dismissible hints.

var _service: ScenarioService = null
var _hud: ScenarioHud = null
var _orig_scenario := &"sandbox"
var _orig_district := "Blockscape"
var _nodes: Array[Node] = []


class FakeDef:
	extends RefCounted
	var id: StringName = &""
	var name: String = ""
	var brief: String = ""
	var stub := false
	var constraints: Dictionary = {}
	var objectives: Array = []


class FakeService:
	extends RefCounted
	signal scenario_started(scenario_id: StringName)
	var def: Object = null
	var rows: Array = []
	var complete := false
	var catalog: Array = []
	var started: Array[StringName] = []
	var retried := 0
	var free_build_calls := 0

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
		var lines: Array[String] = ["Scenario: fake"]
		return lines

	func has_scenario(id: StringName) -> bool:
		return _find(id) != null

	func is_workshop_id(id: StringName) -> bool:
		return id in [&"road_workshop", &"market_street_turn", &"mill_gate", &"two_schools_one_hill"]

	func start_scenario(id: StringName) -> bool:
		started.append(id)
		var found := _find(id)
		if found == null:
			return false
		def = found
		complete = false
		rows = []
		scenario_started.emit(id)
		return true

	func retry_active() -> bool:
		retried += 1
		complete = false
		rows = []
		return def != null

	func continue_in_free_build() -> bool:
		free_build_calls += 1
		var sandbox := FakeDef.new()
		sandbox.id = &"sandbox"
		sandbox.name = "Sandbox"
		sandbox.brief = "Free build."
		def = sandbox
		rows = []
		complete = false
		return true

	func start_sandbox(_infinite: bool, _terrain: bool) -> bool:
		return continue_in_free_build()

	func _find(id: StringName) -> Object:
		for raw in catalog:
			var item: Object = raw
			if str(item.get("id")) == String(id):
				return item
		return null


func _begin_service() -> void:
	_orig_scenario = GameState.scenario_id
	_orig_district = GameState.district_name
	ServiceLocator.unregister(&"scenarios")
	_service = ScenarioService.new()
	get_tree_root().add_child(_service)
	_nodes.append(_service)
	GameState.set_scenario(&"sandbox")


func _end_all() -> void:
	for node in _nodes:
		if node != null and is_instance_valid(node):
			var parent := node.get_parent()
			if parent != null:
				parent.remove_child(node)
			node.free()
	_nodes.clear()
	_hud = null
	_service = null
	ServiceLocator.unregister(&"scenarios")
	GameState.set_scenario(_orig_scenario)
	GameState.set_district_name(_orig_district)
	GameState.play_state = GameState.PlayState.PLAYING


func test_records_and_drafts_are_isolated_by_challenge_and_version() -> void:
	_begin_service()
	var market := &"market_street_turn"
	var mill := &"mill_gate"
	check_true(_service.is_workshop_id(market), "market is a workshop entry")
	check_eq(_service.get_content_version(market), 1, "content version reads from the file")
	var good := {"plan_accepted": true, "measured": true, "passed": true, "demand_id": "market_v1", "content_version": 1, "measured_value": 6.5}
	check_false(_service.publish_challenge_result(market, {"passed": true}), "missing accepted/measured fields cannot publish a win")
	check_true(_service.get_challenge_record(market).is_empty(), "rejected result leaves no record")
	var wrong_version := good.duplicate(true)
	wrong_version["content_version"] = 99
	check_false(_service.publish_challenge_result(market, wrong_version), "wrong content version cannot publish")
	var unmeasured := good.duplicate(true)
	unmeasured["measured"] = false
	check_false(_service.publish_challenge_result(market, unmeasured), "unmeasured result cannot publish")
	check_true(_service.publish_challenge_result(market, good), "accepted and measured result publishes")
	var record := _service.get_challenge_record(market)
	check_almost(float(record.get("best", {}).get("measured_value", 0.0)), 6.5, 0.001, "best value stored")
	check_true(_service.get_challenge_record(mill).is_empty(), "the other challenge stays isolated")
	var better := good.duplicate(true)
	better["measured_value"] = 4.2
	check_true(_service.publish_challenge_result(market, better), "a better passing result publishes")
	var worse := good.duplicate(true)
	worse["measured_value"] = 6.8
	check_true(_service.publish_challenge_result(market, worse), "a worse passing result still counts as an attempt")
	record = _service.get_challenge_record(market)
	check_almost(float(record.get("best", {}).get("measured_value", 0.0)), 4.2, 0.001, "best record keeps the lower value")
	check_eq(int(record.get("attempts", 0)), 3, "all three valid attempts count")
	check_true(_service.save_challenge_draft(market, {"roads": ["seg_draft"]}, {"note": "midway"}), "draft saves")
	check_true(_service.get_challenge_draft(mill).is_empty(), "draft is isolated by challenge")
	var state := _service.save_state()
	check_true(state.has("workshop_records"), "save section holds records")
	check_true(state.has("workshop_drafts"), "save section holds drafts")
	check_eq(int(_service.get_save_version()), 2, "provider section is versioned")
	check_true(_service.migrate_state(1, state) is Dictionary, "version 1 sections pass through")
	# Corrupt one record's version and one draft; a loaded save must ignore both.
	var saved: Dictionary = state.duplicate(true)
	var recs: Dictionary = saved["workshop_records"]
	var row: Dictionary = recs[market]
	row["version"] = 99
	recs[market] = row
	var drafts: Dictionary = saved["workshop_drafts"]
	var drow: Dictionary = drafts[market]
	drow["version"] = 99
	drafts[market] = drow
	check_eq(int(_service.load_state(saved)), OK, "corrupt-version save still loads safely")
	check_true(_service.get_challenge_record(market).is_empty(), "wrong-version result is discarded")
	check_true(_service.get_challenge_draft(market).is_empty(), "wrong-version draft is discarded")
	check_eq(int(_service.load_state(state)), OK, "matching-version save loads")
	check_almost(float(_service.get_challenge_record(market).get("best", {}).get("measured_value", 0.0)), 4.2, 0.001, "matching result comes back")
	check_false(_service.get_challenge_draft(market).is_empty(), "matching draft comes back")
	_end_all()


func test_retry_and_free_build_preserve_the_source_record() -> void:
	_begin_service()
	EconomyManager.reset(60000000)
	GameState.set_scenario(&"sandbox")
	check_true(_service.start_scenario(&"road_workshop"), "road workshop starts from the ordinary sandbox")
	check_true(_service.is_workshop(), "workshop is active")
	check_true(_service.save_challenge_draft(&"road_workshop", {"step": 2}), "draft saves while playing")
	check_true(_service.publish_challenge_result(&"road_workshop", {"plan_accepted": true, "measured": true, "passed": true, "demand_id": "ws", "content_version": 1, "measured_value": 1.0}), "workshop result saves")
	check_true(_service.retry_active(), "retry restarts the active challenge")
	check_true(_service.is_workshop(), "retry stays in the challenge")
	check_false(_service.get_challenge_record(&"road_workshop").is_empty(), "retry keeps the best record")
	check_false(_service.get_challenge_draft(&"road_workshop").is_empty(), "retry keeps the draft")
	check_true(_service.continue_in_free_build(), "continue in free build switches to sandbox")
	check_true(_service.is_sandbox(), "free build is a sandbox")
	check_eq(_service.get_last_workshop_source(), &"road_workshop", "free build remembers its source")
	check_false(_service.get_challenge_record(&"road_workshop").is_empty(), "free build preserves the source record")
	check_false(_service.get_challenge_draft(&"road_workshop").is_empty(), "free build preserves the draft")
	# A legacy scenario still starts in its own mode after the workshop.
	check_true(_service.start_scenario(&"quiet_residential_haven"), "legacy scenario still starts")
	check_false(_service.is_workshop(), "legacy scenario is not a workshop")
	check_eq(_service.get_active_def().budget_mode, ScenarioDef.BudgetMode.FIXED, "legacy budget mode is intact")
	_end_all()


func _fake_catalog() -> Array:
	var out: Array = []
	for row in [[&"road_workshop", "Road Workshop", "Try roads."], [&"market_street_turn", "Market Street Turn", "Fix the market queue."], [&"mill_gate", "Mill Gate", "Fix the mill gate."], [&"two_schools_one_hill", "Two Schools, One Hill", "Fix the hill road."]]:
		var def := FakeDef.new()
		def.id = row[0]
		def.name = row[1]
		def.brief = row[2]
		if def.id == &"market_street_turn":
			def.constraints = {"hint": "Try a roundabout on the centre junction."}
		out.append(def)
	return out


func test_menu_entry_picker_hint_and_retry_flow_through_the_owner() -> void:
	_begin_service()
	var fake := FakeService.new()
	fake.catalog = _fake_catalog()
	ServiceLocator.register(&"scenarios", fake)
	var packed := load("res://ui/scenario/ScenarioHud.tscn") as PackedScene
	check_true(packed != null, "scenario HUD scene loads")
	if packed == null:
		_end_all()
		return
	_hud = packed.instantiate() as ScenarioHud
	get_tree_root().add_child(_hud)
	_hud.refresh()
	check_true(_hud.get_workshop_button() != null and _hud.get_workshop_button().visible, "Road Workshop menu entry is visible")
	_hud.get_workshop_button().pressed.emit()
	check_eq(fake.started, [&"road_workshop"] as Array[StringName], "Road Workshop button starts the workshop")
	_hud.open_picker()
	check_eq(_hud.get_picker_scenario_ids().size(), 4, "picker lists the workshop and three traffic challenges")
	check_true(_hud.get_picker_scenario_ids().has(&"market_street_turn"), "traffic challenges are discoverable")
	check_true(_hud.start_scenario_from_picker(&"market_street_turn"), "challenge starts from the picker")
	check_true(_hud.is_brief_open(), "challenge brief opens")
	check_true(_hud.get_hint_button().visible, "optional hint control is offered")
	check_true(_hud.get_hint_text().contains("roundabout"), "hint text comes from the content file")
	check_false(_hud.is_hint_open(), "hint starts closed")
	_hud.toggle_hint()
	check_true(_hud.is_hint_open(), "hint opens on request")
	_hud.toggle_hint()
	check_false(_hud.is_hint_open(), "hint can be dismissed")
	_hud.toggle_hint()
	check_true(_hud.is_hint_open(), "hint can be replayed")
	_hud.dismiss_brief()
	fake.rows = [{"id": &"flow", "label": "Keep delay low", "progress": 1.0, "completed": true}]
	fake.complete = true
	_hud.refresh()
	check_true(_hud.is_completion_open(), "win opens the completion card")
	check_true(_hud.get_completion_retry_button() != null, "Retry button exists")
	check_true(_hud.get_completion_edit_button() != null, "Edit again button exists")
	check_true(_hud.get_completion_keep_button() != null, "Keep in free build button exists")
	_hud.get_completion_retry_button().pressed.emit()
	check_eq(fake.retried, 1, "Retry goes through the scenario owner")
	check_false(_hud.is_completion_open(), "Retry closes the completion card")
	fake.complete = true
	_hud.refresh()
	_hud.get_completion_edit_button().pressed.emit()
	check_false(_hud.is_completion_open(), "Edit again closes the card and keeps the district")
	check_eq(str(fake.get_active_def().get("id")), "market_street_turn", "Edit again stays in the challenge")
	fake.complete = true
	_hud.refresh()
	_hud.get_completion_keep_button().pressed.emit()
	check_eq(fake.free_build_calls, 1, "Keep in free build goes through the scenario owner")
	check_eq(str(fake.get_active_def().get("id")), "sandbox", "Keep in free build lands in the sandbox")
	_end_all()
