extends Node
## Wave 8 windowed acceptance board: Road Workshop menu entry, traffic challenge
## discovery, challenge brief with optional hint, and retry / edit / free-build win actions.

const OUT_DIR := "agent-runs/road-building/wave-8/RB8.1.evidence"

var _failures: Array[String] = []
var _hud: ScenarioHud = null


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
		var lines: Array[String] = ["Scenario: board"]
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


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + OUT_DIR))
	var layer := CanvasLayer.new()
	add_child(layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.06, 0.11, 0.17, 1.0)
	backdrop.size = Vector2(1280, 720)
	layer.add_child(backdrop)
	for row in [["sky", Rect2(0, 0, 1280, 210), Color(0.22, 0.38, 0.52)], ["land", Rect2(0, 210, 1280, 510), Color(0.16, 0.28, 0.2)], ["road", Rect2(0, 410, 1280, 56), Color(0.14, 0.15, 0.17)]]:
		var band := ColorRect.new()
		band.position = (row[1] as Rect2).position
		band.size = (row[1] as Rect2).size
		band.color = row[2]
		layer.add_child(band)

	var service := BoardService.new()
	for row in [[&"road_workshop", "Road Workshop", "Free road workshop: try bends, widened lanes, junctions and timed traffic tests without zoning or growth gates."], [&"market_street_turn", "Market Street Turn", "A busy market street needs a turn lane, a signal change or a small ring so the morning queue clears."], [&"mill_gate", "Mill Gate", "A mill gate junction chokes the valley road. Fix the crossing without losing the mill heritage lot."], [&"two_schools_one_hill", "Two Schools, One Hill", "Two schools share one hill road. Balance the peak between the direct climb and a gentler bypass."]]:
		var def := BoardDef.new()
		def.id = row[0]
		def.name = row[1]
		def.brief = row[2]
		if def.id == &"market_street_turn":
			def.constraints = {"hint": "Try a roundabout on the centre junction, or widen Market Street to two lanes each way."}
		service.catalog.append(def)
	ServiceLocator.register(&"scenarios", service)
	_hud = (load("res://ui/scenario/ScenarioHud.tscn") as PackedScene).instantiate() as ScenarioHud
	layer.add_child(_hud)
	_hud.refresh()
	await get_tree().process_frame
	_check(_hud.get_workshop_button() != null and _hud.get_workshop_button().visible, "Road Workshop menu entry is visible")
	_hud.start_scenario_from_picker(&"road_workshop")
	_check(service.def != null and str(service.def.get("id")) == "road_workshop", "Road Workshop starts")
	_check(_hud.get_retry_button().visible, "workshop shows instant Retry")
	_hud.get_retry_button().pressed.emit()
	_check(service.retried == 1, "Retry calls the scenario owner")
	_hud.dismiss_brief()
	_hud.open_picker()
	await get_tree().process_frame
	_check(_hud.get_picker_scenario_ids().size() == 4, "picker lists workshop and three traffic challenges")
	await _shot("01-workshop-picker")

	_hud.start_scenario_from_picker(&"market_street_turn")
	await get_tree().process_frame
	_check(_hud.is_brief_open(), "challenge brief opens")
	_check(_hud.get_hint_button().visible, "optional hint button is shown")
	_hud.toggle_hint()
	check_hint_text()
	await _shot("02-challenge-hint")
	_hud.toggle_hint()
	_check(not _hud.is_hint_open(), "hint dismisses")
	_hud.toggle_hint()
	_check(_hud.is_hint_open(), "hint replays")
	_hud.dismiss_brief()
	service.rows = [{"id": &"flow", "label": "Keep measured junction delay at or below 7.0 s", "progress": 1.0, "completed": true}]
	service.complete = true
	_hud.refresh()
	await get_tree().process_frame
	_check(_hud.is_completion_open(), "win opens the completion card")
	_check(_hud.get_completion_retry_button() != null and _hud.get_completion_edit_button() != null and _hud.get_completion_keep_button() != null, "Retry, Edit again and Keep in free build actions exist")
	await _shot("03-win-actions")
	_hud.get_completion_edit_button().pressed.emit()
	_check(not _hud.is_completion_open(), "Edit again closes the card")
	service.complete = true
	_hud.refresh()
	_hud.get_completion_keep_button().pressed.emit()
	_check(service.free_build == 1, "Keep in free build calls the owner")
	var file := FileAccess.open(ProjectSettings.globalize_path("res://%s/windowed.txt" % OUT_DIR), FileAccess.WRITE)
	if file != null:
		file.store_line("RB8 windowed board failures: %s" % str(_failures))
		file.close()
	ServiceLocator.unregister(&"scenarios", service)
	print("RB8 window failures ", _failures)
	for item in _failures:
		print("  FAIL ", item)
	get_tree().quit(0 if _failures.is_empty() else 1)


func check_hint_text() -> void:
	_check(_hud.is_hint_open(), "hint opens on request")
	_check(_hud.get_hint_text().contains("roundabout"), "hint text names a one-step idea")
	_check(_hud.get_hint_label() != null and _hud.get_hint_label().text.contains("roundabout"), "hint label renders the hint")
