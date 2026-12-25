extends Node
## Wave 9 windowed release board: real catalog compatibility, six passing traces
## through the real ScenarioService, save/load/retry/free-build, then the released
## HUD picker, challenge brief hint and win actions.

const OUT_DIR := "agent-runs/road-building/wave-9/RB9.1.evidence"

var _failures: Array[String] = []


class BoardDef:
	extends RefCounted
	var id: StringName = &""
	var name: String = ""
	var brief: String = ""
	var stub := false
	var constraints: Dictionary = {}
	var objectives: Array = []


class BoardService:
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
		var lines: Array[String] = ["Scenario: release board"]
		return lines

	func has_scenario(id: StringName) -> bool:
		return _find(id) != null

	func is_workshop_id(id: StringName) -> bool:
		return id in [&"road_workshop", &"market_street_turn", &"mill_gate", &"two_schools_one_hill"]

	func start_scenario(id: StringName) -> bool:
		var found := _find(id)
		if found == null:
			return false
		def = found
		rows = []
		complete = false
		scenario_started.emit(id)
		return true

	func retry_active() -> bool:
		retried += 1
		rows = []
		complete = false
		return def != null

	func continue_in_free_build() -> bool:
		free_build += 1
		var sandbox := BoardDef.new()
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


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image != null:
		image.save_png(ProjectSettings.globalize_path("res://%s/%s.png" % [OUT_DIR, shot_name]))


func _release_save_and_traces() -> void:
	GameState.set_scenario(&"sandbox")
	ServiceLocator.unregister(&"scenarios")
	var real := ScenarioService.new()
	add_child(real)
	_check(real.get_catalog().size() == 10, "catalog loads all ten entries")
	for id in [&"campus_housing_renewal", &"eco_park_nature_reserve", &"high_density_business_core", &"logistics_industrial_port", &"quiet_residential_haven", &"retail_boulevard_mall"]:
		_check(real.has_scenario(id), "original scenario %s stays" % str(id))
	var traces := {
		&"market_street_turn": [6.52, 3.39],
		&"mill_gate": [6.11, 3.20],
		&"two_schools_one_hill": [8.71, 5.73],
	}
	for id in traces.keys():
		_check(real.start_scenario(id), "%s starts" % str(id))
		for value in traces[id]:
			_check(real.publish_challenge_result(id, {"plan_accepted": true, "measured": true, "passed": true, "demand_id": "%s_v1" % str(id), "content_version": 1, "measured_value": float(value)}), "%s trace publishes" % str(id))
		_check(int(real.get_challenge_record(id).get("attempts", 0)) == 2, "%s stores two traces" % str(id))
	var state := real.save_state()
	_check(real.retry_active(), "retry works on the active challenge")
	_check(real.continue_in_free_build(), "free build starts")
	_check(real.is_sandbox(), "free build is a sandbox")
	_check(real.load_state(state) == OK, "release save reloads")
	_check(real.get_challenge_record(&"two_schools_one_hill").get("best", {}).get("measured_value", 0.0) == 5.73, "reloaded best trace matches")
	remove_child(real)
	real.free()
	ServiceLocator.unregister(&"scenarios")
	GameState.set_scenario(&"sandbox")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + OUT_DIR))
	_release_save_and_traces()
	var layer := CanvasLayer.new()
	add_child(layer)
	for row in [[Rect2(0, 0, 1280, 210), Color(0.22, 0.38, 0.52)], [Rect2(0, 210, 1280, 510), Color(0.16, 0.28, 0.2)], [Rect2(0, 410, 1280, 56), Color(0.14, 0.15, 0.17)]]:
		var band := ColorRect.new()
		band.position = (row[0] as Rect2).position
		band.size = (row[0] as Rect2).size
		band.color = row[1]
		layer.add_child(band)

	var service := BoardService.new()
	for row in [[&"road_workshop", "Road Workshop", "Free road workshop: try bends, widened lanes, junctions and timed traffic tests without zoning or growth gates."], [&"market_street_turn", "Market Street Turn", "A busy market street needs a turn lane, a signal change or a small ring so the morning queue clears."], [&"mill_gate", "Mill Gate", "A mill gate junction chokes the valley road. Fix the crossing without losing the mill heritage lot."], [&"two_schools_one_hill", "Two Schools, One Hill", "Two schools share one hill road. Balance the peak between the direct climb and a gentler bypass."], [&"quiet_residential_haven", "Quiet Residential Haven", "An ordinary scenario from the original six stays unchanged."]]:
		var def := BoardDef.new()
		def.id = row[0]
		def.name = row[1]
		def.brief = row[2]
		if def.id == &"market_street_turn":
			def.constraints = {"hint": "Try a roundabout on the centre junction, or widen Market Street to two lanes each way."}
		service.catalog.append(def)
	ServiceLocator.register(&"scenarios", service)
	var hud := (load("res://ui/scenario/ScenarioHud.tscn") as PackedScene).instantiate() as ScenarioHud
	layer.add_child(hud)
	hud.refresh()
	await get_tree().process_frame
	_check(hud.get_workshop_button() != null and hud.get_workshop_button().visible, "Road Workshop entry is visible")
	hud.open_picker()
	await get_tree().process_frame
	_check(hud.get_picker_scenario_ids().size() == 5, "picker lists road entries and the ordinary scenario")
	await _shot("01-release-picker")
	hud.start_scenario_from_picker(&"market_street_turn")
	await get_tree().process_frame
	_check(hud.is_brief_open(), "challenge brief opens")
	hud.toggle_hint()
	_check(hud.is_hint_open() and hud.get_hint_text().contains("roundabout"), "hint opens and names a concrete idea")
	await _shot("02-challenge-hint")
	hud.dismiss_brief()
	service.rows = [{"id": &"flow", "label": "Keep measured junction delay at or below 7.0 s", "progress": 1.0, "completed": true}]
	service.complete = true
	hud.refresh()
	await get_tree().process_frame
	_check(hud.is_completion_open(), "completion card opens")
	_check(hud.get_completion_retry_button().text == "Retry" and hud.get_completion_edit_button().text == "Edit again" and hud.get_completion_keep_button().text == "Keep in free build", "win actions read in words")
	await _shot("03-win-actions")
	hud.get_completion_keep_button().pressed.emit()
	await get_tree().process_frame
	_check(service.free_build == 1 and str(service.get_active_def().get("id")) == "sandbox", "Keep in free build reaches sandbox")
	await _shot("04-free-build")
	var file := FileAccess.open(ProjectSettings.globalize_path("res://%s/windowed.txt" % OUT_DIR), FileAccess.WRITE)
	if file != null:
		file.store_line("RB9 windowed board failures: %s" % str(_failures))
		file.close()
	ServiceLocator.unregister(&"scenarios", service)
	print("RB9 window failures ", _failures)
	for item in _failures:
		print("  FAIL ", item)
	get_tree().quit(0 if _failures.is_empty() else 1)
