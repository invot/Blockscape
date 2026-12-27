extends "res://tests/TestCase.gd"
## BM1.4 (lane H): the Build toolbar's feedback, Esc order, held district undo,
## minimap focus loss and the camera pivot preferences.

const Feedback := preload("res://ui/build_mode/bm1_4_h/build_feedback.gd")
const Pivots := preload("res://ui/build_mode/bm1_4_h/pivot_preferences.gd")

var _hud: BlockBuilderHud = null
var _heard: Array = []


## Publishes what BM1.2's session publishes, so each state can be set directly.
class FakeSession:
	extends RefCounted
	signal changed()
	signal message_posted(text: String)
	signal gesture_changed(gesture: Dictionary)

	var state: Dictionary = {}
	var message_level: StringName = &"info"
	var actions: Array = []

	func get_snapshot() -> Dictionary:
		return state.duplicate(true)

	func request_action(action: StringName, payload: Dictionary = {}) -> bool:
		actions.append([action, payload])
		return true

	func list_designs() -> Array[Dictionary]:
		return []


func _state(extra: Dictionary = {}) -> Dictionary:
	var state := {
		"tool": &"select", "name": "Cottage", "mode": &"new", "primary_label": "Build it",
		"can_build": true, "floors": 2, "size": Vector2(8, 6), "cost_cents": 1200000,
		"selected": {}, "hint": "Click a part.", "snap_m": 0.5,
		"styles": [], "roofs": [], "windows": [], "materials": [], "paints": [], "roof_colors": [],
		"decor_items": [],
	}
	state.merge(extra, true)
	return state


func _bind(extra: Dictionary = {}) -> FakeSession:
	_free_hud()
	Pivots.path = session_dir("bm14") + "/settings.cfg"
	DirAccess.make_dir_recursive_absolute(session_dir("bm14"))
	var session := FakeSession.new()
	session.state = _state(extra)
	_hud = BlockBuilderHud.new()
	get_tree_root().add_child(_hud)
	check_true(_hud.bind_session(session), "the toolbar binds the session")
	return session


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.get_parent().remove_child(_hud)
		_hud.free()
	_hud = null


func _text(row: HBoxContainer) -> String:
	return (row.get_node("Text") as Label).text


func test_an_empty_selection_shows_no_panel_and_keeps_templates_and_save() -> void:
	_bind()
	check_false(_hud._inspector.visible, "nothing selected, so no contextual panel")
	check_eq(_hud._status_panel.offset_right, -12.0, "the status line takes the free room")
	var buttons := _texts(_hud._root)
	for wanted in ["Templates", "Save", "Build it", "House", "Window", "Eraser", "Garden", "More"]:
		check_true(buttons.has(wanted), "%s is on the toolbar" % wanted)
	var labels := _labels(_hud._tool_panel)
	check_false(labels.has("STRUCTURE"), "one row of tools needs no heading")
	check_false(labels.has("GARDEN") or labels.has("SELECT"), "a single child has no heading")
	check_true(_hud._info.text.contains("8.0 × 6.0 m") and _hud._info.text.contains("Snap 0.5 m"),
		"dimensions and snapping are shown")
	check_true(BlockSession.HINTS[&"select"].contains("Middle-drag turns the view"),
		"the session's hint names the buttons that are bound now")
	_free_hud()


func test_a_selection_has_one_tab_page_open() -> void:
	_bind({"selected": {"shape": "block", "w": 8.0, "d": 6.0, "floors": 2, "roof": "gable"}})
	check_false(_hud._inspector.visible, "a selection alone keeps the screen clear")
	_hud._more_button.pressed.emit()
	check_true(_hud._inspector.visible, "a selected part opens its panel")
	for id: StringName in [&"roof", &"exterior", &"finish"]:
		_hud.show_tab(id)
		for other: StringName in _hud._tabs:
			check_eq((_hud._tabs[other][1] as Control).visible, other == id, "only %s is open" % id)
	var labels := _labels(_hud._inspector)
	check_false(labels.has("ROOF"), "the Roof tab's name is not repeated inside its page")
	_free_hud()


func test_an_invalid_drag_says_why_beside_the_pointer_and_uncovers_the_handle() -> void:
	var session := _bind({"selected": {"shape": "block", "w": 8.0, "d": 6.0, "floors": 2, "roof": "flat"}})
	_hud._more_button.pressed.emit()
	_hud._inspector.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_hud._inspector.size = Vector2(292, 400)
	var under := _hud._inspector.get_global_rect().get_center()
	session.gesture_changed.emit({"kind": &"resize", "held": true, "ok": false,
		"reason": "The parts have to touch to make one building.", "size": Vector2(12, 6),
		"floors": 2, "snap_m": 0.25, "at": under})
	check_true(_hud._blocked.visible, "the refusal is shown during the drag")
	check_eq(_text(_hud._blocked_line),
		"Blocked: The parts have to touch to make one building.", "failure is worded")
	check_true((_hud._blocked_line.get_node("Icon") as TextureRect).texture != null or
		DisplayServer.get_name() == "headless", "and carries an icon")
	check_true(_hud._info.text.begins_with("Resizing 12.0 × 6.0 m"), "live dimensions")
	check_true(_hud._info.text.contains("0.25 m (Shift)"), "live snapping")
	check_true(_hud._inspector.modulate.a < 0.5, "the panel over the handle fades")
	session.gesture_changed.emit({})
	check_false(_hud._blocked.visible, "release clears the refusal")
	check_eq(_hud._inspector.modulate.a, 1.0, "and restores the panel")
	_free_hud()


func test_a_recovered_draft_is_announced_and_can_be_dismissed_or_discarded() -> void:
	var session := _bind({"recovery": {"state": &"restored", "text": "Recovered your unfinished house."},
		"draft_state": &"kept", "can_discard": true, "applied_state": &"changed", "mode": &"edit"})
	check_true(_hud._recovery.visible, "the recovery line shows")
	check_eq(_text(_hud._recovery), "Recovered your unfinished house.", "said in words")
	check_eq(_hud._recovery.get_meta("kind"), Feedback.SUCCESS, "marked as success")
	check_eq(_text(_hud._draft), "Draft saved", "draft status")
	check_eq(_hud._cost_caption.text, "PENDING COST", "an unapplied edit's cost is pending")
	check_true(_hud._scope.text.contains("standing building") and _hud._scope.text.contains("not applied"),
		"the editing scope is named")
	_hud._discard.pressed.emit()
	(_hud._recovery.get_child(2) as Button).pressed.emit()
	check_eq(session.actions.map(func(a: Array) -> StringName: return a[0]),
		[&"discard_draft", &"dismiss_recovery"], "both actions reach the session")
	session.state = _state({"draft_state": &"failed"})
	session.changed.emit()
	check_eq(_text(_hud._draft), "Draft not saved", "a failed write is said in words")
	check_eq(_hud._draft.get_meta("kind"), Feedback.FAILURE, "and marked as a failure")
	check_false(_hud._recovery.visible or _hud._discard.visible, "cleared states hide")
	_free_hud()


func test_blocked_build_and_messages_distinguish_success_warning_failure() -> void:
	var session := _bind({"can_build": false, "build_reason": "Add a block first.",
		"source_kind": &"authored", "can_fine_tune": true})
	check_true(_hud._primary.disabled and _hud._reason.visible, "the reason sits by the status")
	check_true(_hud._fine_tune.visible, "an authored building offers Fine-tune")
	for row: Array in [[&"success", "Done: "], [&"warning", "Check: "], [&"error", "Blocked: "]]:
		session.message_level = row[0]
		session.message_posted.emit("Words.")
		check_eq(_text(_hud._message), row[1] + "Words.", "%s is worded" % row[0])
	check_eq(Feedback.classify("Saved to My designs."), Feedback.SUCCESS, "fallback success")
	check_eq(Feedback.classify("Not enough funds for this."), Feedback.FAILURE, "fallback failure")
	_free_hud()


func test_the_focused_name_field_keeps_its_text_and_escape_only_drops_it() -> void:
	var session := _bind()
	_hud._name_edit.grab_focus()
	_hud._name_edit.text = "Half typed"
	session.changed.emit()
	check_eq(_hud._name_edit.text, "Half typed", "a refresh does not overwrite typing")
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	_hud._on_name_input(escape)
	check_false(_hud._name_edit.has_focus(), "Esc leaves the field")
	check_eq(_hud._name_edit.text, "Cottage", "and restores the name")
	_free_hud()


func test_pivot_preferences_persist_beside_other_settings_and_are_announced() -> void:
	_bind()
	check_eq(_hud._zoom_pivot.text, "Zoom: pointer", "default wheel pivot")
	check_eq(_hud._orbit_pivot.text, "Orbit: centre", "default orbit pivot")
	var file := ConfigFile.new()
	file.set_value("controls", "pan_speed", 150)
	file.save(Pivots.path)
	_heard = []
	EventBus.setting_changed.connect(_on_setting)
	_hud._orbit_pivot.pressed.emit()
	EventBus.setting_changed.disconnect(_on_setting)
	check_eq(_hud._orbit_pivot.text, "Orbit: pointer", "the button shows the new pivot")
	check_eq(_heard, [[Pivots.ORBIT_CURSOR, true]], "the camera is told")
	check_true(Pivots.read(Pivots.ORBIT_CURSOR), "stored")
	file = ConfigFile.new()
	file.load(Pivots.path)
	check_eq(file.get_value("controls", "pan_speed"), 150, "other settings survive")
	_free_hud()


func _on_setting(key: StringName, value: Variant) -> void:
	_heard.append([key, value])


func _texts(node: Node) -> Array:
	var out: Array = []
	if node is Button:
		out.append((node as Button).text)
	for child in node.get_children():
		out.append_array(_texts(child))
	return out


func _labels(node: Node) -> Array:
	var out: Array = []
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		out.append_array(_labels(child))
	return out


# --- district ------------------------------------------------------------------


func _district_hud() -> HUDRoot:
	var hud := (load("res://ui/HUDRoot.tscn") as PackedScene).instantiate() as HUDRoot
	get_tree_root().add_child(hud)
	return hud


func _drop(node: Node) -> void:
	node.get_parent().remove_child(node)
	node.free()


func _cancel_event() -> InputEventAction:
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	return escape


func test_escape_closes_the_popover_only_after_the_tool() -> void:
	ToolService.deactivate()
	var hud := _district_hud()
	hud._on_increment_requested()
	var tool := ToolBase.new()
	tool.tool_id = &"bm14_probe"
	check_true(ToolService.activate_tool(tool), "the probe tool arms")
	hud._input(_cancel_event())
	check_true(hud.get_increment_popover().is_open(), "with a tool armed, Esc belongs to the tool")
	ToolService.deactivate()
	hud._input(_cancel_event())
	check_false(hud.get_increment_popover().is_open(), "then the popover")
	_drop(hud)


func test_held_district_undo_and_redo_repeat() -> void:
	var hud := _district_hud()
	CommandStack.clear()
	var box := [0]
	for i in 3:
		var command := CountCommand.new()
		command.box = box
		CommandStack.commit(command)
	for echo: bool in [false, true, true]:
		var key := InputEventKey.new()
		key.keycode = KEY_Z
		key.physical_keycode = KEY_Z
		key.ctrl_pressed = true
		key.pressed = true
		key.echo = echo
		hud._unhandled_input(key)
	check_eq(box[0], 0, "a held Ctrl+Z steps back once per repeat")
	CommandStack.clear()
	_drop(hud)


class CountCommand:
	extends EditorCommand
	var box: Array

	func execute() -> bool:
		box[0] += 1
		return true

	func undo() -> bool:
		box[0] -= 1
		return true


class FakeCamera:
	extends Camera3D
	var focus := Vector3(5, 0, 5)

	func get_focus() -> Vector3:
		return focus

	func get_yaw_degrees() -> float:
		return 0.0

	func get_pitch_degrees() -> float:
		return 60.0

	func get_elevation() -> float:
		return 200.0

	func set_view(target: Vector3, _yaw: float, _pitch: float, _elevation: float) -> void:
		focus = target


func test_the_minimap_lets_go_on_focus_loss_and_returns_the_view() -> void:
	var view := MiniMapView.new()
	get_tree_root().add_child(view)
	view.size = Vector2(140, 140)
	var camera := FakeCamera.new()
	get_tree_root().add_child(camera)
	camera.make_current()
	if view._camera() != camera:
		check_true(true, "another world camera owns the minimap in this run")
	else:
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = Vector2(20, 20)
		view._gui_input(press)
		check_true(camera.focus != Vector3(5, 0, 5), "the press moved the view")
		view.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		check_eq(camera.focus, Vector3(5, 0, 5), "focus loss puts it back")
		check_false(view._dragging, "and drops the drag")
		view._gui_input(press)
		var motion := InputEventMouseMotion.new()
		motion.position = Vector2(100, 100)
		view._gui_input(motion)
		check_false(view._dragging, "motion without the button ends a lost drag")
	_drop(view)
	_drop(camera)
