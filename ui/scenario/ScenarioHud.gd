class_name ScenarioHud
extends Control
## The scenario lane's HUD surface: a compact objectives panel under the district
## chip, a picker for the six content scenarios and the sandbox, and the completion
## modal. It reads the service through ServiceLocator only (no systems import), so a
## missing service hides the panel instead of breaking the HUD.
##
## The panel is deliberately lane-owned: the district chip and the District Overview
## modal are lane H chrome (skills/10 §1). Lane H mounts this scene from HUDRoot
## (CR-044, resolved), and objective completion is also announced through
## EventBus.toast so a build without the mount still tells the player.
##
## The service is duck-typed: a test registers a fake under the same key and drives
## the panel without a live district.

const SERVICE_KEY := &"scenarios"
const REFRESH_SECONDS := 0.2
const PANEL_POS := Vector2(12.0, 46.0)
const PANEL_MIN_WIDTH := 240.0
const PICKER_WIDTH := 520.0

var _panel: PanelContainer = null
var _title: Label = null
var _summary: Label = null
var _rows_box: VBoxContainer = null
var _row_labels: Array[Label] = []

var _guide: HBoxContainer
var _next: Button
var _dismissed := false
var _step := 0
var _picker: Control = null
var _picker_list: VBoxContainer = null
var _picker_ids: Array[StringName] = []
var _infinite_funds: CheckBox = null
var _generated_terrain: CheckBox = null

var _completion: Control = null
var _completion_title: Label = null
var _completion_body: Label = null

var _rows_signature := ""
var _active_signature := ""
var _completion_seen := ""
var _refresh_accum := 0.0
## Mirrors ModalHost: the completion modal holds the play state while it is open, so
## the camera and a live tool stand down. If a ModalHost sheet was already open, the
## sheet owns the pause and this modal does not touch it.
var _previous_play_state := GameState.PlayState.PLAYING
var _holds_play_state := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_panel()
	_build_picker()
	_build_completion()
	refresh()


func _process(delta: float) -> void:
	_refresh_accum += delta
	if _refresh_accum < REFRESH_SECONDS:
		return
	_refresh_accum = 0.0
	refresh()


# --- public surface ---------------------------------------------------------


func refresh() -> void:
	_rehold_pause_if_needed()
	var service := _service()
	if service == null or not service.has_method("get_active_def"):
		_panel.visible = false
		return
	var def: Variant = service.call("get_active_def")
	# HUD v2 §8.2: the card shows only while a scenario is running; a sandbox
	# district has nothing to track, and the overview modal still says "sandbox".
	_panel.visible = def != null
	var def_id := ""
	var def_name := ""
	var is_stub := false
	if def != null:
		var def_object: Object = def
		def_id = str(def_object.get("id"))
		def_name = str(def_object.get("name"))
		is_stub = bool(def_object.get("stub"))
	var signature := "%s|%s" % [def_id, def_name]
	if signature != _active_signature:
		_active_signature = signature
		_completion_seen = ""
		# Only our own modal may restore the play state; a ModalHost sheet that is
		# open at the same time keeps its pause.
		if is_completion_open():
			_close_completion()

	var total := int(service.call("get_objective_count"))
	var done := int(service.call("get_completed_count"))
	if def == null:
		_title.text = "Sandbox"
		_summary.text = "No scenario running"
	else:
		_title.text = def_name
		if total <= 0:
			_summary.text = "Stub scenario: no objectives" if is_stub else "No objectives"
		else:
			_summary.text = "%d / %d objectives complete" % [done, total]

	var rows: Array = service.call("get_objective_rows")
	_set_rows(rows)
	_update_sandbox_guide(def_id)

	if def != null and total > 0 and bool(service.call("is_scenario_complete")):
		if _completion_seen != def_id:
			_completion_seen = def_id
			_open_completion(service, def_name)


func get_title_text() -> String:
	return _title.text if _title != null else ""


func get_summary_text() -> String:
	return _summary.text if _summary != null else ""


func get_objective_texts() -> Array[String]:
	var texts: Array[String] = []
	for label in _row_labels:
		if is_instance_valid(label):
			texts.append(label.text)
	return texts


func is_panel_visible() -> bool:
	return _panel != null and _panel.visible


func is_completion_open() -> bool:
	return _completion != null and _completion.visible


func get_completion_title() -> String:
	return _completion_title.text if _completion_title != null else ""


func dismiss_completion() -> void:
	_close_completion()


func _close_completion() -> void:
	if _completion != null:
		_completion.visible = false
	# Only give back the pause this modal itself took, and only while nobody else
	# holds it. A ModalHost sheet opened on top sets MODAL again; restoring PLAYING
	# here would clear that sheet's pause (B7).
	if _holds_play_state and GameState.play_state == GameState.PlayState.MODAL:
		if not _another_modal_is_open():
			GameState.play_state = _previous_play_state
	_holds_play_state = false


## True when a modal sheet elsewhere in the HUD is open. ModalHost is lane H's file
## and editing it is not this lane's job, so the slot is found duck-typed: it is the
## node that answers both get_modal_id() and is_open(). A flyout drawer has is_open()
## alone and is not a pause holder.
func _another_modal_is_open() -> bool:
	if not is_inside_tree():
		return false
	return _find_open_modal(get_tree().root)


## A visible completion modal must own the pause. When a ModalHost sheet that opened
## first closes underneath it, the sheet restores PLAYING; take the pause back on the
## next refresh, so the camera and the tools never run behind a modal the player sees.
func _rehold_pause_if_needed() -> void:
	if not is_completion_open() or _holds_play_state:
		return
	if GameState.play_state != GameState.PlayState.PLAYING:
		return
	if _another_modal_is_open():
		return
	_previous_play_state = GameState.play_state
	GameState.play_state = GameState.PlayState.MODAL
	_holds_play_state = true


func _find_open_modal(node: Node) -> bool:
	if node != self and node.has_method("get_modal_id") and node.has_method("is_open"):
		if bool(node.call("is_open")):
			return true
	for child in node.get_children():
		if _find_open_modal(child):
			return true
	return false


func open_picker() -> void:
	var service := _service()
	if service == null:
		return
	_rebuild_picker(service)
	_picker.visible = true


func is_picker_open() -> bool:
	return _picker != null and _picker.visible


func get_picker_scenario_ids() -> Array[StringName]:
	return _picker_ids.duplicate()


func start_scenario_from_picker(scenario_id: StringName) -> bool:
	var service := _service()
	if service == null or not service.has_method("start_scenario"):
		return false
	var ok := bool(service.call("start_scenario", scenario_id))
	if ok:
		_picker.visible = false
		_completion_seen = ""
		refresh()
	return ok


func start_sandbox(infinite_funds: bool, generated_terrain: bool) -> bool:
	var service := _service()
	if service == null or not service.has_method("start_sandbox"):
		return false
	var ok := bool(service.call("start_sandbox", infinite_funds, generated_terrain))
	if ok:
		_picker.visible = false
		_completion_seen = ""
		refresh()
	return ok


## The District Overview body lines, for the CR-044 hook in HUDRoot. Static so the
## chrome can call it without holding a panel instance, and null-safe so an old build
## without the service still renders its four standard lines.
static func build_overview_lines(service: Object) -> Array[String]:
	var lines: Array[String] = []
	if service == null or not service.has_method("get_active_def"):
		return lines
	var def: Variant = service.call("get_active_def")
	if def == null:
		lines.append("Scenario: none")
		return lines
	var def_object: Object = def
	lines.append("Scenario: %s" % str(def_object.get("name")))
	if service.has_method("get_objective_count"):
		var total := int(service.call("get_objective_count"))
		if total > 0:
			lines.append(
				"Objectives: %d / %d complete"
				% [int(service.call("get_completed_count")), total]
			)
			if service.has_method("get_objective_rows"):
				var rows: Array = service.call("get_objective_rows")
				for raw in rows:
					var row: Dictionary = raw
					lines.append(
						"  %s - %d%%%s" % [
							str(row.get("label", "")),
							int(round(float(row.get("progress", 0.0)) * 100.0)),
							" (done)" if bool(row.get("completed", false)) else "",
						]
					)
		else:
			lines.append("Objectives: none")
	return lines


# --- panel ------------------------------------------------------------------


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.name = "ScenarioPanel"
	_panel.position = PANEL_POS
	_panel.custom_minimum_size = Vector2(PANEL_MIN_WIDTH, 0.0)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.visible = false
	add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	_panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	margin.add_child(box)

	# Name and status on the left, the picker button on the right: one line.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", -3)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(names)
	_title = _make_label(names, 13, true)
	_summary = _make_label(names, 11, false)

	var choose := Button.new()
	choose.text = "Scenarios"
	choose.focus_mode = Control.FOCUS_NONE
	choose.theme_type_variation = &"PillButton"
	choose.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	choose.pressed.connect(open_picker)
	head.add_child(choose)

	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 0)
	box.add_child(_rows_box)
	_guide = HBoxContainer.new()
	_guide.hide()
	box.add_child(_guide)
	_next = Button.new()
	_next.name = "NextBuild"
	_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_next.custom_minimum_size.y = 32
	_next.pressed.connect(_start_step)
	_guide.add_child(_next)
	var dismiss := Button.new()
	dismiss.text = "Hide"
	dismiss.tooltip_text = "Hide building tips for this session"
	dismiss.pressed.connect(_dismiss_guide)
	_guide.add_child(dismiss)


func _dismiss_guide() -> void:
	_dismissed = true
	refresh()


func _update_sandbox_guide(id: String) -> void:
	var sandbox := id == "sandbox" and GridManager.lot_size != Vector2.ZERO
	var show_steps := sandbox and not _dismissed and WorldRead.building_count() == 0
	if _guide.visible != show_steps:
		_guide.visible = show_steps
		_panel.reset_size.call_deferred()
	if not sandbox:
		return
	if not show_steps:
		_summary.text = "%d m  ·  %s" % [GridManager.district_size, GridManager.biome.capitalize()]
		return
	var active := ToolService.get_active_tool()
	var tool := active.tool_id if active != null else &""
	if WorldRead.parcel_count() > 0:
		_step = 2
		_summary.text = "Click inside your lot" if tool == &"place_building" else "Choose a home in Build"
		_next.text = "Place cottage"
	elif RoadService.get_segments().size() > (1 if GridManager.border == "road" else 0):
		_step = 1
		_summary.text = "Click or drag a row by the street" if tool == &"parcel" else "Give your house a lot"
		_next.text = "Place %d × %d m lot" % [GridManager.lot_size.x, GridManager.lot_size.y]
	else:
		_step = 0
		_summary.text = "Click start, then end" if tool == &"road" else "Start with a street"
		_next.text = "Draw residential street"


func _start_step() -> void:
	match _step:
		0:
			GameState.set_mode(GameState.Mode.LANDSCAPE)
			EventBus.action_requested.emit(&"road_pick:street_narrow", null)
		1:
			GameState.set_mode(GameState.Mode.COMMUNITY)
			EventBus.action_requested.emit(&"tool:parcel", null)
			var tool := ToolService.get_active_tool()
			if tool != null and tool.tool_id == &"parcel":
				ToolService.set_option(&"mode", "Stamp")
		2:
			GameState.set_mode(GameState.Mode.BUILD)
			EventBus.action_requested.emit(&"tool:place_building:stock_cottage", null)
	refresh()


func _make_label(parent: Node, font_size: int, strong: bool) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	if strong:
		label.add_theme_color_override("font_color", Color(0.05, 0.12, 0.22, 1.0))
	parent.add_child(label)
	return label


func _set_rows(rows: Array) -> void:
	var signature := ""
	for raw in rows:
		var row: Dictionary = raw
		signature += "%s|%.3f|%d\n" % [
			str(row.get("label", "")),
			float(row.get("progress", 0.0)),
			1 if bool(row.get("completed", false)) else 0,
		]
	if signature == _rows_signature:
		return
	_rows_signature = signature
	for label in _row_labels:
		if is_instance_valid(label):
			label.queue_free()
	_row_labels.clear()
	for raw in rows:
		var row: Dictionary = raw
		var label := Label.new()
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", 11)
		label.add_theme_color_override("font_color", Color(0.20, 0.28, 0.38, 1.0))
		label.text = "%s  -  %d%%%s" % [
			str(row.get("label", "")),
			int(round(clampf(float(row.get("progress", 0.0)), 0.0, 1.0) * 100.0)),
			" (done)" if bool(row.get("completed", false)) else "",
		]
		_rows_box.add_child(label)
		_row_labels.append(label)


# --- picker -----------------------------------------------------------------


func _build_picker() -> void:
	_picker = Control.new()
	_picker.name = "ScenarioPicker"
	_picker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picker.visible = false
	_picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_picker)

	_picker.add_child(_shade())
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(PICKER_WIDTH, 0.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 14)
	panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)

	var heading := _make_label(box, 16, true)
	heading.text = "Scenarios"
	_picker_list = VBoxContainer.new()
	_picker_list.add_theme_constant_override("separation", 4)
	box.add_child(_picker_list)

	var sandbox_row := HBoxContainer.new()
	sandbox_row.add_theme_constant_override("separation", 8)
	box.add_child(sandbox_row)
	_infinite_funds = CheckBox.new()
	_infinite_funds.text = "Infinite funds"
	_infinite_funds.focus_mode = Control.FOCUS_NONE
	sandbox_row.add_child(_infinite_funds)
	_generated_terrain = CheckBox.new()
	_generated_terrain.text = "Generated terrain"
	_generated_terrain.button_pressed = true
	_generated_terrain.focus_mode = Control.FOCUS_NONE
	sandbox_row.add_child(_generated_terrain)
	var sandbox_button := Button.new()
	sandbox_button.text = "Start sandbox"
	sandbox_button.focus_mode = Control.FOCUS_NONE
	sandbox_button.pressed.connect(_on_sandbox_pressed)
	sandbox_row.add_child(sandbox_button)

	var close := Button.new()
	close.text = "Close"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: _picker.visible = false)
	box.add_child(close)


func _rebuild_picker(service: Object) -> void:
	for child in _picker_list.get_children():
		child.queue_free()
	_picker_ids.clear()
	if not service.has_method("get_catalog"):
		return
	var catalog: Array = service.call("get_catalog")
	for raw in catalog:
		var def: Object = raw
		if def == null:
			continue
		var scenario_id := StringName(str(def.get("id")))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_picker_list.add_child(row)
		var label := Label.new()
		label.text = "%s%s" % [
			str(def.get("name")),
			" (stub)" if bool(def.get("stub")) else "",
		]
		label.tooltip_text = str(def.get("brief"))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(label)
		var button := Button.new()
		button.text = "Start"
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(start_scenario_from_picker.bind(scenario_id))
		row.add_child(button)
		_picker_ids.append(scenario_id)


func _on_sandbox_pressed() -> void:
	start_sandbox(_infinite_funds.button_pressed, _generated_terrain.button_pressed)


# --- completion modal -------------------------------------------------------


func _build_completion() -> void:
	_completion = Control.new()
	_completion.name = "ScenarioCompletion"
	_completion.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_completion.visible = false
	_completion.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_completion)

	_completion.add_child(_shade())
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_completion.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(PICKER_WIDTH, 0.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 16)
	panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)

	_completion_title = _make_label(box, 18, true)
	_completion_title.text = "Scenario complete"
	_completion_body = _make_label(box, 13, false)

	var continue_button := Button.new()
	continue_button.text = "Continue"
	continue_button.focus_mode = Control.FOCUS_NONE
	continue_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	continue_button.pressed.connect(dismiss_completion)
	box.add_child(continue_button)


func _open_completion(service: Object, def_name: String) -> void:
	if GameState.play_state != GameState.PlayState.MODAL:
		_previous_play_state = GameState.play_state
		GameState.play_state = GameState.PlayState.MODAL
		_holds_play_state = true
	else:
		_holds_play_state = false
	_completion_title.text = "Scenario complete"
	var summary := ""
	if service.has_method("get_summary_lines"):
		var lines: Array = service.call("get_summary_lines")
		var parts := PackedStringArray()
		for line in lines:
			parts.append(str(line))
		summary = "\n".join(parts)
	_completion_body.text = "%s\n\nAll objectives are complete.\n\n%s" % [def_name, summary]
	_completion.visible = true


func _shade() -> ColorRect:
	var shade := ColorRect.new()
	shade.color = Color(10.0 / 255.0, 34.0 / 255.0, 64.0 / 255.0, 0.32)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return shade


func _service() -> Object:
	return ServiceLocator.get_service(SERVICE_KEY)
