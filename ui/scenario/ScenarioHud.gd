class_name ScenarioHud
extends Control
## The scenario lane's HUD surface: a goals panel under the view panel with a
## progress bar and the numbers per goal, the scenario brief card that opens when a
## scenario starts, a picker for the six content scenarios and the sandbox, and the
## completion modal. It reads the service through ServiceLocator only (no systems
## import), so a missing service hides everything instead of breaking the HUD.
##
## The brief card is scenario-only (a sandbox never shows it) and holds the play
## state while it is open, with the same pause-holding rule as the completion modal.
## The service is duck-typed: a test registers a fake under the same key and drives
## the panel and the brief without a live district. When the service exposes the
## scenario_started signal the brief opens on it; a fake without the signal falls
## back to the active-definition change, so both paths behave the same.
##
## Notices (PLAN §3.1): a goal completion, a scenario completion and a broken
## no-industrial constraint post one notice each (severity 0 or 1). A notice the
## service already sent as EventBus.toast in the same moment is not repeated.

const SERVICE_KEY := &"scenarios"
const SANDBOX_ID := &"sandbox"
const REFRESH_SECONDS := 0.2
const PANEL_POS := Vector2(12.0, 62.0)
const PANEL_MIN_WIDTH := 470.0
const PICKER_WIDTH := 520.0
const BRIEF_WIDTH := 520.0
const INDUSTRIAL_ZONE := 3 ## Mirrors ZoneParcel.Zone.INDUSTRIAL; read duck-typed.
const CONSTRAINT_NO_INDUSTRIAL_TEXT := (
	"This scenario doesn't allow industrial lots. Remove the industrial lots to meet the scenario rules."
)
## How long a service toast suppresses the identical HUD notice, in ms.
const TOAST_DEDUPE_MSEC := 1500

var _panel: PanelContainer = null
var _title: Label = null
var _summary: Label = null
var _rows_box: VBoxContainer = null
var _row_labels: Array[Label] = []
var _brief_button: Button = null
var _workshop_button: Button = null
var _retry_button: Button = null
var _hint_button: Button = null
var _hint_label: Label = null
var _hint_text := ""
var _hint_open: Dictionary = {}

var _guide: HBoxContainer
var _next: Button
var _dismissed := false
var _step := 0
var _picker: Control = null
var _picker_list: VBoxContainer = null
var _picker_ids: Array[StringName] = []
var _infinite_funds: CheckBox = null
var _generated_terrain: CheckBox = null

var _brief: Control = null
var _brief_title: Label = null
var _brief_story: Label = null
var _brief_goals_heading: Label = null
var _brief_goals_box: VBoxContainer = null
var _brief_rules_heading: Label = null
var _brief_rules_box: VBoxContainer = null
var _start_button: Button = null
var _brief_open_for: StringName = &""
var _brief_goal_texts: Array[String] = []
var _brief_constraint_texts: Array[String] = []

var _completion: Control = null
var _completion_title: Label = null
var _completion_body: Label = null
var _completion_retry_button: Button = null
var _completion_edit_button: Button = null
var _completion_keep_button: Button = null

## Goal rows in display order (closest to done first).
var _goal_entries: Array[Dictionary] = []
var _goal_views: Array[Dictionary] = []
var _rows_shape_signature := ""
var _active_signature := ""
var _completion_seen := ""
var _refresh_accum := 0.0

## Brief / notice state.
var _bound_service: Object = null
var _service_announces_start := false
var _brief_requested_id: StringName = &""
var _completed_seen: Dictionary = {}
var _notices_baseline_pending := false
var _constraint_warned: Dictionary = {}
var _constraint_revision := -1
var _recent_toasts: Array[Dictionary] = []

## Mirrors ModalHost: the completion modal and the brief card hold the play state
## while open, so the camera and a live tool stand down. If a ModalHost sheet was
## already open, the sheet owns the pause and this surface does not touch it.
var _previous_play_state := GameState.PlayState.PLAYING
var _holds_play_state := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_panel()
	_build_picker()
	_build_brief()
	_build_completion()
	if not EventBus.toast.is_connected(_on_service_toast):
		EventBus.toast.connect(_on_service_toast)
	refresh()


func _exit_tree() -> void:
	if _bound_service != null and is_instance_valid(_bound_service):
		if _bound_service.has_signal("scenario_started") and _bound_service.is_connected(
			"scenario_started", _on_scenario_started
		):
			_bound_service.disconnect("scenario_started", _on_scenario_started)
	_bound_service = null
	if EventBus.toast.is_connected(_on_service_toast):
		EventBus.toast.disconnect(_on_service_toast)
	if _holds_play_state and GameState.play_state == GameState.PlayState.MODAL:
		if not _another_modal_is_open():
			GameState.play_state = _previous_play_state
	_holds_play_state = false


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
	_bind_service(service)
	if service == null or not service.has_method("get_active_def"):
		_hide_for_missing_service()
		return
	var def: Variant = service.call("get_active_def")
	# HUD v2 §8.2: the goals panel shows only while a district has a scenario
	# definition; a sandbox has no goals and keeps its short build guide.
	_panel.visible = def != null
	var def_id := ""
	var def_name := ""
	var is_stub := false
	var def_object: Object = null
	if def != null:
		def_object = def
		def_id = str(_def_field(def_object, &"id", &""))
		def_name = str(_def_field(def_object, &"name", ""))
		is_stub = bool(_def_field(def_object, &"stub", false))
	var signature := "%s|%s" % [def_id, def_name]
	var new_run := signature != _active_signature
	if new_run:
		_active_signature = signature
		_completion_seen = ""
		_rows_shape_signature = ""
		_goal_entries.clear()
		_goal_views.clear()
		_clear_goal_children()
		_completed_seen.clear()
		_notices_baseline_pending = def_object != null and def_id != "" and def_id != SANDBOX_ID
		_constraint_warned.clear()
		_constraint_revision = -1
		# Only our own modal may restore the play state; a ModalHost sheet that is
		# open at the same time keeps its pause.
		if is_completion_open():
			_close_completion()

	var is_scenario := def_object != null and def_id != "" and def_id != SANDBOX_ID
	_brief_button.visible = is_scenario
	var road_entry := false
	if service.has_method("is_workshop_id"):
		road_entry = bool(service.call("is_workshop_id", StringName(def_id)))
	_retry_button.visible = is_scenario and road_entry
	if _workshop_button != null:
		var has_workshop := true
		if service.has_method("has_scenario"):
			has_workshop = bool(service.call("has_scenario", &"road_workshop"))
		_workshop_button.visible = has_workshop
	var wants_brief := false
	if is_scenario:
		if _brief_requested_id == StringName(def_id):
			wants_brief = true
		elif new_run and not _service_announces_start:
			wants_brief = true
	if wants_brief:
		_brief_requested_id = &""
		if not is_brief_open() or _brief_open_for != StringName(def_id):
			_show_brief(def_object, def_id)
	else:
		if _brief_requested_id != &"" and new_run:
			_brief_requested_id = &""
		if new_run and is_brief_open():
			_close_brief()

	var total := int(service.call("get_objective_count"))
	var done := int(service.call("get_completed_count"))
	if def == null:
		_title.text = "Sandbox"
		_summary.text = "No scenario running"
	else:
		_title.text = def_name
		if total <= 0:
			_summary.text = "No goals yet" if is_stub else "No goals"
		else:
			_summary.text = "%d / %d goals complete" % [done, total]

	var rows_value: Variant = service.call("get_objective_rows")
	var rows: Array = rows_value if rows_value is Array else []
	_set_rows(rows, _objectives_by_id(def_object))
	_update_sandbox_guide(def_id)
	_announce_goal_transitions(rows)
	_check_constraint_notice(def_object, def_id)

	if def != null and total > 0 and bool(service.call("is_scenario_complete")):
		if _completion_seen != def_id:
			_completion_seen = def_id
			_open_completion(service, def_name)
			_post_scenario_complete_notice(def_name)


func get_title_text() -> String:
	return _title.text if _title != null else ""


func get_summary_text() -> String:
	return _summary.text if _summary != null else ""


func get_objective_texts() -> Array[String]:
	var texts: Array[String] = []
	for entry in _goal_entries:
		texts.append("%s — %s" % [str(entry.get("label", "")), str(entry.get("numbers", ""))])
	return texts


func is_panel_visible() -> bool:
	return _panel != null and _panel.visible


func is_completion_open() -> bool:
	return _completion != null and _completion.visible


func get_completion_title() -> String:
	return _completion_title.text if _completion_title != null else ""


func dismiss_completion() -> void:
	_close_completion()


# --- brief card -------------------------------------------------------------


func is_brief_open() -> bool:
	return _brief != null and _brief.visible


func get_brief_title() -> String:
	return _brief_title.text if _brief_title != null else ""


func get_brief_text() -> String:
	return _brief_story.text if _brief_story != null else ""


func get_brief_goal_texts() -> Array[String]:
	return _brief_goal_texts.duplicate()


func get_brief_constraint_texts() -> Array[String]:
	return _brief_constraint_texts.duplicate()


func get_start_button() -> Button:
	return _start_button


func get_brief_button() -> Button:
	return _brief_button


## Reopen the brief card for the active scenario. A sandbox has no brief.
func open_brief() -> void:
	var service := _service()
	if service == null or not service.has_method("get_active_def"):
		return
	var def: Variant = service.call("get_active_def")
	if def == null:
		return
	var def_object: Object = def
	var def_id := str(_def_field(def_object, &"id", &""))
	if def_id == "" or def_id == SANDBOX_ID:
		return
	_show_brief(def_object, def_id)


func _unhandled_input(event: InputEvent) -> void:
	if is_brief_open() and event.is_action_pressed("ui_cancel"):
		dismiss_brief()
		get_viewport().set_input_as_handled()


## The Start button: close the brief and give the pause back.
func dismiss_brief() -> void:
	_close_brief()


func get_hint_button() -> Button:
	return _hint_button


func get_hint_text() -> String:
	return _hint_text


func get_hint_label() -> Label:
	return _hint_label


func is_hint_open() -> bool:
	return _hint_label != null and _hint_label.visible


## Toggle the optional one-step hint for the open challenge brief.
func toggle_hint() -> void:
	if _brief_open_for == &"" or _hint_text.strip_edges().is_empty():
		return
	var next := not bool(_hint_open.get(_brief_open_for, false))
	_hint_open[_brief_open_for] = next
	if _hint_label != null:
		_hint_label.visible = next
	if _hint_button != null:
		_hint_button.text = "Hide hint" if next else "Show hint"


func get_retry_button() -> Button:
	return _retry_button


func get_workshop_button() -> Button:
	return _workshop_button


func get_completion_retry_button() -> Button:
	return _completion_retry_button


func get_completion_edit_button() -> Button:
	return _completion_edit_button


func get_completion_keep_button() -> Button:
	return _completion_keep_button


## Restart the active challenge through its owner; records stay in the service.
func retry_scenario() -> bool:
	var service := _service()
	if service == null:
		return false
	var ok := false
	if service.has_method("retry_active"):
		ok = bool(service.call("retry_active"))
	else:
		var def: Variant = service.call("get_active_def") if service.has_method("get_active_def") else null
		if def != null and service.has_method("start_scenario"):
			ok = bool(service.call("start_scenario", StringName(str(_def_field(def, &"id", "")))))
	if ok:
		_close_completion()
		_completion_seen = ""
		_active_signature = ""
		var fresh: Variant = service.call("get_active_def") if service.has_method("get_active_def") else null
		_brief_requested_id = StringName(str(_def_field(fresh, &"id", "")))
		refresh()
	return ok


## Edit again keeps the district and closes the win card.
func edit_again() -> void:
	_close_completion()
	_completion_seen = ""


## Continue in free build through the scenario owner; source record stays.
func keep_in_free_build() -> bool:
	var service := _service()
	if service == null:
		return false
	var ok := false
	if service.has_method("continue_in_free_build"):
		ok = bool(service.call("continue_in_free_build"))
	elif service.has_method("start_sandbox"):
		ok = bool(service.call("start_sandbox", false, false))
	if ok:
		_close_completion()
		_completion_seen = ""
		_active_signature = ""
		refresh()
	return ok


# --- goals panel getters ----------------------------------------------------


func get_goal_labels() -> Array[String]:
	var out: Array[String] = []
	for entry in _goal_entries:
		out.append(str(entry.get("label", "")))
	return out


func get_goal_numbers() -> Array[String]:
	var out: Array[String] = []
	for entry in _goal_entries:
		out.append(str(entry.get("numbers", "")))
	return out


func get_goal_tooltips() -> Array[String]:
	var out: Array[String] = []
	for entry in _goal_entries:
		out.append(str(entry.get("tooltip", "")))
	return out


func get_goal_progress_values() -> Array[float]:
	var out: Array[float] = []
	for entry in _goal_entries:
		out.append(float(entry.get("progress", 0.0)))
	return out


func get_goal_bars() -> Array[ProgressBar]:
	var out: Array[ProgressBar] = []
	for view in _goal_views:
		var bar: Variant = view.get("bar")
		if bar is ProgressBar:
			out.append(bar as ProgressBar)
	return out


func get_goal_row_count() -> int:
	return _goal_entries.size()


func _close_brief() -> void:
	if _brief != null:
		_brief.visible = false
	_brief_open_for = &""
	_release_pause()


# --- pause-holding rule (shared with the completion modal) ------------------


func _owns_pause_surface() -> bool:
	return is_completion_open() or is_brief_open()


func _take_pause() -> void:
	if GameState.play_state == GameState.PlayState.MODAL:
		return
	_previous_play_state = GameState.play_state
	GameState.play_state = GameState.PlayState.MODAL
	_holds_play_state = true


func _release_pause() -> void:
	if _owns_pause_surface():
		return
	# Only give back the pause this surface itself took, and only while nobody else
	# holds it. A ModalHost sheet opened on top sets MODAL again; restoring PLAYING
	# here would clear that sheet's pause (B7).
	if _holds_play_state and GameState.play_state == GameState.PlayState.MODAL:
		if not _another_modal_is_open():
			GameState.play_state = _previous_play_state
	_holds_play_state = false


func _close_completion() -> void:
	if _completion != null:
		_completion.visible = false
	_release_pause()


## True when a modal sheet elsewhere in the HUD is open. ModalHost is lane H's file
## and editing it is not this lane's job, so the slot is found duck-typed: it is the
## node that answers both get_modal_id() and is_open(). A flyout drawer has is_open()
## alone and is not a pause holder.
func _another_modal_is_open() -> bool:
	if not is_inside_tree():
		return false
	return _find_open_modal(get_tree().root)


## A visible brief or completion modal must own the pause. When a ModalHost sheet
## that opened first closes underneath it, the sheet restores PLAYING; take the
## pause back on the next refresh, so the camera and the tools never run behind a
## card the player sees.
func _rehold_pause_if_needed() -> void:
	if not _owns_pause_surface() or _holds_play_state:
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


func _hide_for_missing_service() -> void:
	if _panel != null:
		_panel.visible = false
	if _picker != null:
		_picker.visible = false
	if is_brief_open():
		_close_brief()
	if is_completion_open():
		_close_completion()
	_active_signature = ""
	_brief_requested_id = &""
	_rows_shape_signature = ""
	_goal_entries.clear()
	_goal_views.clear()
	_clear_goal_children()


# --- service binding and notices -------------------------------------------


func _bind_service(service: Object) -> void:
	if service == _bound_service and (service == null or is_instance_valid(service)):
		return
	if _bound_service != null and is_instance_valid(_bound_service):
		if _bound_service.has_signal("scenario_started") and _bound_service.is_connected(
			"scenario_started", _on_scenario_started
		):
			_bound_service.disconnect("scenario_started", _on_scenario_started)
	_bound_service = service
	_service_announces_start = service != null and service.has_signal("scenario_started")
	if _service_announces_start:
		if not service.is_connected("scenario_started", _on_scenario_started):
			service.connect("scenario_started", _on_scenario_started)


func _on_scenario_started(scenario_id: StringName) -> void:
	# A real start is a new run even when the same scenario id was already active.
	_active_signature = ""
	_completion_seen = ""
	_brief_requested_id = scenario_id if scenario_id != SANDBOX_ID else &""
	if scenario_id == SANDBOX_ID and is_brief_open():
		_close_brief()
	refresh()


func _on_service_toast(_severity: int, message: String) -> void:
	_recent_toasts.append({"text": message, "msec": Time.get_ticks_msec()})
	while _recent_toasts.size() > 12:
		_recent_toasts.pop_front()


func _recent_toast(text: String) -> bool:
	var now := Time.get_ticks_msec()
	for raw in _recent_toasts:
		var row: Dictionary = raw
		if str(row.get("text", "")) == text and now - int(row.get("msec", 0)) <= TOAST_DEDUPE_MSEC:
			return true
	return false


func _announce_goal_transitions(rows: Array) -> void:
	for index in rows.size():
		var raw: Variant = rows[index]
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var key := str(row.get("id", row.get("label", index)))
		if key == "":
			key = str(index)
		if bool(row.get("completed", false)) and not _completed_seen.has(key):
			_completed_seen[key] = true
			if not _notices_baseline_pending:
				_post_goal_complete_notice(str(row.get("label", "")))
	if not rows.is_empty():
		_notices_baseline_pending = false


func _post_goal_complete_notice(label: String) -> void:
	if label.is_empty():
		return
	# ScenarioService already sends "Goal complete: <label>." as a toast; do not
	# repeat the same event when that toast is already on screen.
	if _recent_toast("Goal complete: %s." % label):
		return
	EventBus.notice_posted.emit({"text": "Goal complete: %s." % label, "severity": 0})


func _post_scenario_complete_notice(def_name: String) -> void:
	var text := "Scenario complete: %s." % def_name
	if _recent_toast(text):
		return
	EventBus.notice_posted.emit({"text": text, "severity": 0})


## The one enforced constraint (no_industrial) raises a severity-1 notice with the
## offending lot as the focus point when the player zones an industrial lot.
func _check_constraint_notice(def_object: Object, def_id: String) -> void:
	if def_object == null or def_id == "" or def_id == SANDBOX_ID:
		return
	var constraints_value: Variant = _def_field(def_object, &"constraints", {})
	if not (constraints_value is Dictionary):
		return
	var constraints: Dictionary = constraints_value
	if not bool(constraints.get("no_industrial", false)):
		return
	var parcels_service: Object = ServiceLocator.get_service(&"parcels")
	if parcels_service == null or not parcels_service.has_method("get_parcels"):
		return
	if parcels_service.has_method("get_revision"):
		var revision := int(parcels_service.call("get_revision"))
		if revision == _constraint_revision:
			return
		_constraint_revision = revision
	var rows_value: Variant = parcels_service.call("get_parcels")
	if not (rows_value is Array):
		return
	var first: Object = null
	var found: Array[String] = []
	for raw in rows_value as Array:
		var parcel: Object = raw as Object
		if parcel == null:
			continue
		var zone_value: Variant = parcel.get(&"zone")
		if zone_value == null or int(zone_value) != INDUSTRIAL_ZONE:
			continue
		var key := "%s:%s" % [def_id, str(parcel.get(&"id"))]
		found.append(key)
		if first == null and not _constraint_warned.has(key):
			first = parcel
	for key in found:
		_constraint_warned[key] = true
	if first == null:
		return
	if _recent_toast(CONSTRAINT_NO_INDUSTRIAL_TEXT):
		return
	var notice := {"text": CONSTRAINT_NO_INDUSTRIAL_TEXT, "severity": 1}
	var focus: Variant = _parcel_focus(first)
	if focus is Vector3:
		notice["focus"] = focus
	EventBus.notice_posted.emit(notice)


func _parcel_focus(parcel: Object) -> Variant:
	if parcel == null or not parcel.has_method("get_polygon"):
		return null
	var polygon: Variant = parcel.call("get_polygon")
	if not (polygon is PackedVector2Array):
		return null
	var points: PackedVector2Array = polygon
	if points.is_empty():
		return null
	var sum := Vector2.ZERO
	for point in points:
		sum += point
	var center := sum / float(points.size())
	return Vector3(center.x, 0.0, center.y)


# --- picker -----------------------------------------------------------------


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
		_active_signature = ""
		_brief_requested_id = scenario_id if scenario_id != SANDBOX_ID else &""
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
		_active_signature = ""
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
				"Goals: %d / %d complete"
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
			lines.append("Goals: none")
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
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 10)
	_panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	# Name and status on the left, the Brief and picker buttons on the right.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)

	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", -3)
	names.custom_minimum_size = Vector2(160.0, 0.0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(names)
	_title = _make_label(names, 13, true)
	_summary = _make_label(names, 11, false)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	actions.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head.add_child(actions)

	_retry_button = Button.new()
	_retry_button.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
	_retry_button.name = "RetryButton"
	_retry_button.text = "Retry"
	_retry_button.tooltip_text = "Restart this challenge and keep its best record."
	_retry_button.focus_mode = Control.FOCUS_NONE
	_retry_button.theme_type_variation = &"PillButton"
	_retry_button.visible = false
	_retry_button.pressed.connect(retry_scenario)
	actions.add_child(_retry_button)

	_brief_button = Button.new()
	_brief_button.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
	_brief_button.name = "BriefButton"
	_brief_button.text = "Brief"
	_brief_button.tooltip_text = "Show this scenario's brief and goals again."
	_brief_button.focus_mode = Control.FOCUS_NONE
	_brief_button.theme_type_variation = &"PillButton"
	_brief_button.visible = false
	_brief_button.pressed.connect(open_brief)
	actions.add_child(_brief_button)

	_workshop_button = Button.new()
	_workshop_button.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
	_workshop_button.name = "RoadWorkshopButton"
	_workshop_button.text = "Road Workshop"
	_workshop_button.tooltip_text = "Open the free Road Workshop."
	_workshop_button.focus_mode = Control.FOCUS_NONE
	_workshop_button.theme_type_variation = &"PillButton"
	_workshop_button.visible = false
	_workshop_button.pressed.connect(func() -> void: start_scenario_from_picker(&"road_workshop"))
	actions.add_child(_workshop_button)

	var choose := Button.new()
	choose.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
	choose.text = "Scenarios"
	choose.focus_mode = Control.FOCUS_NONE
	choose.theme_type_variation = &"PillButton"
	choose.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	choose.pressed.connect(open_picker)
	actions.add_child(choose)

	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 4)
	box.add_child(_rows_box)
	_guide = HBoxContainer.new()
	_guide.hide()
	box.add_child(_guide)
	_next = Button.new()
	_next.name = "NextBuild"
	_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_next.custom_minimum_size.y = Tokens.HIT_SIZE
	_next.pressed.connect(_start_step)
	_guide.add_child(_next)
	var dismiss := Button.new()
	dismiss.custom_minimum_size = Vector2.ONE * Tokens.HIT_SIZE
	dismiss.text = "Hide"
	dismiss.tooltip_text = "Hide building tips for this session"
	dismiss.pressed.connect(_dismiss_guide)
	_guide.add_child(dismiss)


var _guide_allowed := true


## False while another card already tells a new player what to do first.
func set_guide_allowed(value: bool) -> void:
	if _guide_allowed == value:
		return
	_guide_allowed = value
	refresh()


func _dismiss_guide() -> void:
	_dismissed = true
	refresh()


func _update_sandbox_guide(id: String) -> void:
	var sandbox := id == "sandbox" and GridManager.lot_size != Vector2.ZERO
	var active := ToolService.get_active_tool()
	var planning := active != null and active.tool_id == &"community_planner"
	var show_steps := sandbox and not planning and _guide_allowed and not _dismissed and WorldRead.building_count() == 0
	if _guide.visible != show_steps:
		_guide.visible = show_steps
		_panel.reset_size.call_deferred()
	if not sandbox:
		return
	if not show_steps:
		_summary.text = "%d m  ·  %s" % [GridManager.district_size, GridManager.biome.capitalize()]
		return
	_step = 0 if WorldRead.community_count() == 0 else 1
	_summary.text = "Streets and lots fill the area" if _step == 0 else "Choose a design for a vacant lot"
	_next.text = "New community" if _step == 0 else "Lot designs"


func _start_step() -> void:
	if _step == 0:
		EventBus.action_requested.emit(&"planner:setup", null)
	else:
		GameState.set_mode(GameState.Mode.BUILD)
	refresh()


func _make_label(parent: Node, font_size: int, strong: bool) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	if strong:
		label.add_theme_color_override("font_color", Color(0.05, 0.12, 0.22, 1.0))
	else:
		label.add_theme_color_override("font_color", Color(0.20, 0.28, 0.38, 1.0))
	parent.add_child(label)
	return label


# --- goals rows -------------------------------------------------------------


func _objectives_by_id(def_object: Object) -> Dictionary:
	var out: Dictionary = {}
	if def_object == null:
		return out
	var value: Variant = _def_field(def_object, &"objectives", [])
	if not (value is Array):
		return out
	for raw in value as Array:
		var objective := raw as ScenarioObjective
		if objective != null:
			out[str(objective.id)] = objective
	return out


func _set_rows(rows: Array, objectives: Dictionary) -> void:
	var entries: Array[Dictionary] = []
	for index in rows.size():
		var raw: Variant = rows[index]
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var key := str(row.get("id", row.get("label", index)))
		if key == "":
			key = str(index)
		var objective: ScenarioObjective = objectives.get(str(row.get("id", "")), null) as ScenarioObjective
		var progress := clampf(float(row.get("progress", 0.0)), 0.0, 1.0)
		var completed := bool(row.get("completed", false))
		entries.append({
			"key": key,
			"index": index,
			"label": str(row.get("label", "")),
			"numbers": _goal_numbers(row, objective, progress, completed),
			"tooltip": _goal_tooltip(objective),
			"progress": progress,
			"completed": completed,
			"sort_key": 1.0 if completed else progress,
		})
	entries.sort_custom(_sort_goals)
	_goal_entries = entries

	var shape := ""
	for entry in entries:
		shape += "%s|%s|%s\n" % [
			str(entry.get("key", "")),
			str(entry.get("label", "")),
			str(entry.get("tooltip", "")),
		]
	if shape != _rows_shape_signature:
		_rows_shape_signature = shape
		_rebuild_goal_rows(entries)
	_apply_goal_values(entries)


## Closest to done first; ties keep the definition order.
func _sort_goals(a: Dictionary, b: Dictionary) -> bool:
	var ka := float(a.get("sort_key", 0.0))
	var kb := float(b.get("sort_key", 0.0))
	if not is_equal_approx(ka, kb):
		return ka > kb
	return int(a.get("index", 0)) < int(b.get("index", 0))


func _clear_goal_children() -> void:
	if _rows_box == null:
		return
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		# Removed from the tree first: free at once so repeated refreshes in a
		# synchronous test run do not pile up orphaned rows in the message queue.
		child.free()
	_row_labels.clear()


func _rebuild_goal_rows(entries: Array[Dictionary]) -> void:
	_clear_goal_children()
	_goal_views.clear()
	for entry in entries:
		var row_panel := PanelContainer.new()
		row_panel.name = "Goal_%s" % str(entry.get("key", ""))
		row_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		row_panel.tooltip_text = str(entry.get("tooltip", ""))
		row_panel.add_theme_stylebox_override("panel", _goal_row_style())
		_rows_box.add_child(row_panel)

		var column := VBoxContainer.new()
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override("separation", 4)
		row_panel.add_child(column)

		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_theme_constant_override("separation", 8)
		column.add_child(top)

		var label := Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", 11)
		label.add_theme_color_override("font_color", Tokens.TEXT_900)
		top.add_child(label)

		var numbers := Label.new()
		numbers.mouse_filter = Control.MOUSE_FILTER_IGNORE
		numbers.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		numbers.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		numbers.add_theme_font_size_override("font_size", 11)
		numbers.add_theme_color_override("font_color", Tokens.TEXT_500)
		top.add_child(numbers)

		var bar := ProgressBar.new()
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.show_percentage = false
		bar.min_value = 0.0
		bar.max_value = 100.0
		bar.custom_minimum_size = Vector2(0.0, 8.0)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var track := StyleBoxFlat.new()
		track.bg_color = Tokens.PEARL_200
		track.set_corner_radius_all(4)
		track.set_content_margin_all(0)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Tokens.BLUE_500
		fill.set_corner_radius_all(4)
		fill.set_content_margin_all(0)
		bar.add_theme_stylebox_override("background", track)
		bar.add_theme_stylebox_override("fill", fill)
		column.add_child(bar)

		_row_labels.append(label)
		_goal_views.append({
			"key": str(entry.get("key", "")),
			"row": row_panel,
			"label": label,
			"numbers": numbers,
			"bar": bar,
			"fill": fill,
		})


func _apply_goal_values(entries: Array[Dictionary]) -> void:
	var count := mini(entries.size(), _goal_views.size())
	for i in count:
		var entry: Dictionary = entries[i]
		var view: Dictionary = _goal_views[i]
		var label: Label = view.get("label") as Label
		if label != null:
			label.text = str(entry.get("label", ""))
		var numbers: Label = view.get("numbers") as Label
		if numbers != null:
			numbers.text = str(entry.get("numbers", ""))
		var bar: ProgressBar = view.get("bar") as ProgressBar
		if bar != null:
			bar.value = clampf(float(entry.get("progress", 0.0)), 0.0, 1.0) * 100.0
		var fill: StyleBoxFlat = view.get("fill") as StyleBoxFlat
		if fill != null:
			fill.bg_color = Tokens.GREEN_500 if bool(entry.get("completed", false)) else Tokens.BLUE_500


func _goal_row_style() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(1.0, 1.0, 1.0, 0.62)
	box.set_corner_radius_all(Tokens.R_SM)
	box.border_color = Tokens.LINE
	box.set_border_width_all(1)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 5
	box.content_margin_bottom = 6
	return box


# --- goal text helpers ------------------------------------------------------


func _goal_numbers(
	row: Dictionary, objective: ScenarioObjective, progress: float, completed: bool
) -> String:
	if objective == null:
		return "%d%%" % int(round(progress * 100.0))
	match objective.kind:
		ScenarioObjective.Kind.COUNT:
			var target := maxi(objective.count, 1)
			var current := target if completed else int(round(progress * float(target)))
			return "%d / %d %s" % [current, objective.count, _count_noun(objective)]
		ScenarioObjective.Kind.BUDGET, ScenarioObjective.Kind.METRIC:
			if objective.required_days > 0:
				var held := objective.required_days if completed else int(
					round(progress * float(objective.required_days))
				)
				return "%d / %d %s" % [
					clampi(held, 0, objective.required_days),
					objective.required_days,
					"day" if objective.required_days == 1 else "days",
				]
			return "%d%%" % int(round(progress * 100.0))
		ScenarioObjective.Kind.PRESERVE:
			var kept := 1 if (completed or progress >= 0.5) else 0
			return "%d / 1 lot kept" % kept
	return "%d%%" % int(round(progress * 100.0))


func _count_noun(objective: ScenarioObjective) -> String:
	if objective.use_tag != &"":
		match String(objective.use_tag):
			"residential":
				return "homes"
			"commercial":
				return "shops"
			"civic":
				return "civic buildings"
			"industrial":
				return "industrial buildings"
			_:
				return "buildings"
	match objective.zone:
		0:
			return "residential lots"
		1:
			return "commercial lots"
		2:
			return "civic lots"
		3:
			return "industrial lots"
		4:
			return "park lots"
	return "lots"


func _zone_word(zone: int) -> String:
	match zone:
		0:
			return "residential"
		1:
			return "commercial"
		2:
			return "civic"
		3:
			return "industrial"
		4:
			return "park"
	return ""


func _format_number(value: float) -> String:
	if is_equal_approx(value, round(value)):
		return str(int(round(value)))
	return "%.1f" % value


func _goal_tooltip(objective: ScenarioObjective) -> String:
	if objective == null:
		return "Counts your progress toward this goal."
	match objective.kind:
		ScenarioObjective.Kind.COUNT:
			if objective.use_tag != &"":
				match String(objective.use_tag):
					"residential":
						return "Counts each home you build on a lot."
					"commercial":
						return "Counts each shop or office you build on a lot."
					"civic":
						return "Counts each civic building you build on a lot."
					"industrial":
						return "Counts each industrial building you build on a lot."
				return "Counts each building of this type you build on a lot."
			var word := _zone_word(objective.zone)
			if word.is_empty():
				return "Counts each lot you zone for this goal."
			if objective.min_area_m2 > 0.0:
				return "Counts each %s lot of at least %d m² you zone." % [
					word, int(round(objective.min_area_m2))
				]
			return "Counts each %s lot you zone." % word
		ScenarioObjective.Kind.PRESERVE:
			return "Counts while this lot keeps its starting outline and zone."
		ScenarioObjective.Kind.BUDGET:
			if objective.required_days > 0:
				return "Counts each full day the treasury stays at or above the target."
			return "Counts once the treasury reaches the target."
		ScenarioObjective.Kind.METRIC:
			var side := "below" if objective.comparison == ScenarioObjective.Comparison.AT_MOST else "above"
			if objective.required_days > 0:
				return "Counts each full day the district average stays at or %s the target." % side
			return "Counts once the district average is at or %s the target." % side
	return "Counts your progress toward this goal."


func _goal_target_text(objective: ScenarioObjective) -> String:
	match objective.kind:
		ScenarioObjective.Kind.COUNT:
			return "%d %s" % [objective.count, _count_noun(objective)]
		ScenarioObjective.Kind.PRESERVE:
			return "lot unchanged"
		ScenarioObjective.Kind.BUDGET:
			var money := HudFormat.format_money_whole(int(round(objective.threshold)))
			if objective.required_days > 0:
				return "%s for %d %s" % [
					money, objective.required_days, "day" if objective.required_days == 1 else "days"
				]
			return money
		ScenarioObjective.Kind.METRIC:
			var direction := "at most" if objective.comparison == ScenarioObjective.Comparison.AT_MOST else "at least"
			var text := "%s %s" % [direction, _format_number(objective.threshold)]
			if not objective.unit.is_empty():
				text += " %s" % objective.unit
			if objective.required_days > 0:
				text += " for %d %s" % [
					objective.required_days, "day" if objective.required_days == 1 else "days"
				]
			return text
	return ""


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
		var prefix := ""
		if service.has_method("is_workshop_id") and bool(service.call("is_workshop_id", scenario_id)):
			prefix = "Road workshop — " if scenario_id == &"road_workshop" else "Traffic challenge — "
		label.text = "%s%s%s" % [
			prefix,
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


# --- brief card -------------------------------------------------------------


func _build_brief() -> void:
	_brief = Control.new()
	_brief.name = "ScenarioBrief"
	_brief.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_brief.visible = false
	_brief.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_brief)

	_brief.add_child(_shade())
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_brief.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(BRIEF_WIDTH, 0.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 20)
	panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	_brief_title = _make_label(box, 20, true)
	_brief_story = _make_label(box, 13, false)

	_brief_goals_heading = _make_label(box, 11, true)
	_brief_goals_heading.text = "Goals"
	_brief_goals_box = VBoxContainer.new()
	_brief_goals_box.add_theme_constant_override("separation", 4)
	box.add_child(_brief_goals_box)

	_brief_rules_heading = _make_label(box, 11, true)
	_brief_rules_heading.text = "Rules"
	_brief_rules_box = VBoxContainer.new()
	_brief_rules_box.add_theme_constant_override("separation", 2)
	box.add_child(_brief_rules_box)

	_hint_button = Button.new()
	_hint_button.name = "HintButton"
	_hint_button.text = "Show hint"
	_hint_button.focus_mode = Control.FOCUS_NONE
	_hint_button.pressed.connect(toggle_hint)
	box.add_child(_hint_button)
	_hint_label = _make_label(box, 12, false)
	_hint_label.name = "HintText"
	_hint_label.visible = false
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_start_button = Button.new()
	_start_button.name = "StartButton"
	_start_button.text = "Start"
	_start_button.focus_mode = Control.FOCUS_NONE
	_start_button.theme_type_variation = &"PrimaryButton"
	_start_button.custom_minimum_size = Vector2(120.0, 36.0)
	_start_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	_start_button.pressed.connect(dismiss_brief)
	box.add_child(_start_button)


func _show_brief(def_object: Object, def_id: String) -> void:
	var def_name := str(_def_field(def_object, &"name", ""))
	var story := str(_def_field(def_object, &"brief", ""))
	_brief_title.text = def_name
	_brief_story.text = story
	_brief_story.visible = not story.strip_edges().is_empty()

	for child in _brief_goals_box.get_children():
		_brief_goals_box.remove_child(child)
		child.free()
	_brief_goal_texts.clear()
	var objectives := _def_objectives(def_object)
	if objectives.is_empty():
		var empty_label := _make_label(_brief_goals_box, 12, false)
		empty_label.text = "This scenario has no goals."
	else:
		for objective in objectives:
			var target := _goal_target_text(objective)
			var line := "• %s" % objective.label
			if not target.is_empty():
				line = "• %s — %s" % [objective.label, target]
			var goal_label := _make_label(_brief_goals_box, 12, false)
			goal_label.text = line
			_brief_goal_texts.append(line)

	for child in _brief_rules_box.get_children():
		_brief_rules_box.remove_child(child)
		child.free()
	_brief_constraint_texts.clear()
	var constraints_value: Variant = _def_field(def_object, &"constraints", {})
	var constraint_lines: Array[String] = []
	if constraints_value is Dictionary:
		constraint_lines = _constraint_lines(constraints_value as Dictionary)
	_brief_rules_heading.visible = not constraint_lines.is_empty()
	_brief_rules_box.visible = not constraint_lines.is_empty()
	for line in constraint_lines:
		var rule_label := _make_label(_brief_rules_box, 12, false)
		rule_label.text = "• %s" % line
		_brief_constraint_texts.append(line)

	_hint_text = ""
	if constraints_value is Dictionary:
		_hint_text = str((constraints_value as Dictionary).get("hint", ""))
	var has_hint := not _hint_text.strip_edges().is_empty()
	if _hint_button != null:
		_hint_button.visible = has_hint
		_hint_button.text = "Hide hint" if bool(_hint_open.get(StringName(def_id), false)) else "Show hint"
	if _hint_label != null:
		_hint_label.text = _hint_text
		_hint_label.visible = has_hint and bool(_hint_open.get(StringName(def_id), false))
	_brief_open_for = StringName(def_id)
	_brief.visible = true
	_take_pause()


func _def_objectives(def_object: Object) -> Array[ScenarioObjective]:
	var out: Array[ScenarioObjective] = []
	if def_object == null:
		return out
	var value: Variant = _def_field(def_object, &"objectives", [])
	if not (value is Array):
		return out
	for raw in value as Array:
		var objective := raw as ScenarioObjective
		if objective != null:
			out.append(objective)
	return out


## The rules shown on the brief. Only constraints the game enforces are listed.
func _constraint_lines(constraints: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	if bool(constraints.get("no_industrial", false)):
		lines.append("No industrial zones")
	var no_fill: Variant = constraints.get("no_auto_fill", [])
	if no_fill is Array and not (no_fill as Array).is_empty():
		var names: Array[String] = []
		for zone_name in no_fill as Array:
			names.append(str(zone_name).capitalize())
		lines.append("%s lots do not fill themselves" % " and ".join(names))
	return lines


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

	_completion_retry_button = Button.new()
	_completion_retry_button.name = "CompletionRetry"
	_completion_retry_button.text = "Retry"
	_completion_retry_button.focus_mode = Control.FOCUS_NONE
	_completion_retry_button.pressed.connect(retry_scenario)
	box.add_child(_completion_retry_button)
	_completion_edit_button = Button.new()
	_completion_edit_button.name = "CompletionEditAgain"
	_completion_edit_button.text = "Edit again"
	_completion_edit_button.focus_mode = Control.FOCUS_NONE
	_completion_edit_button.pressed.connect(edit_again)
	box.add_child(_completion_edit_button)
	_completion_keep_button = Button.new()
	_completion_keep_button.name = "CompletionKeepFreeBuild"
	_completion_keep_button.text = "Keep in free build"
	_completion_keep_button.focus_mode = Control.FOCUS_NONE
	_completion_keep_button.pressed.connect(keep_in_free_build)
	box.add_child(_completion_keep_button)
	var continue_button := Button.new()
	continue_button.text = "Continue"
	continue_button.focus_mode = Control.FOCUS_NONE
	continue_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	continue_button.pressed.connect(dismiss_completion)
	box.add_child(continue_button)


func _open_completion(service: Object, def_name: String) -> void:
	_take_pause()
	_completion_title.text = "Scenario complete"
	var summary := ""
	if service.has_method("get_summary_lines"):
		var lines: Array = service.call("get_summary_lines")
		var parts := PackedStringArray()
		for line in lines:
			parts.append(str(line))
		summary = "\n".join(parts)
	_completion_body.text = "%s\n\nAll goals are complete.\n\n%s" % [def_name, summary]
	_completion.visible = true


func _shade() -> ColorRect:
	var shade := ColorRect.new()
	shade.color = Color(10.0 / 255.0, 34.0 / 255.0, 64.0 / 255.0, 0.32)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return shade


func _service() -> Object:
	return ServiceLocator.get_service(SERVICE_KEY)


## Read a property from a duck-typed definition or object without assuming the
## concrete class: a fake definition with a subset of the fields is valid.
static func _def_field(object: Object, key: StringName, fallback: Variant) -> Variant:
	if object == null:
		return fallback
	for info in object.get_property_list():
		if StringName(str(info.get("name", ""))) == key:
			return object.get(key)
	return fallback
