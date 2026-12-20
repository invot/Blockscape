extends "res://tests/TestCase.gd"
## UX4.1 release gate (usability pack wave 4): the end-state invariants that every
## wave reports proposed and the close-out will hold the build to.
##
## Covers: no player-visible string in ui/ or scenes/ (and no notice or toast from a
## scripted main flow) says Terraform, Landscape, "coming in", "not connected yet",
## "not available yet", "not ready", "registry" or carries an "(error N)" code; every
## way to leave unsaved work goes through the Save / Don't save / Cancel prompt;
## Delete is one press with an Undo toast that restores the building; Esc with
## nothing armed opens the game menu; the planner Commit needs no ticks; every
## chrome button with an action names its InputMap key; every frozen §3.3 setting is
## reachable from Settings and round-trips; the HV4.1 structural invariants hold; and
## the wave 1-3 contract resolutions (CR-078, CR-080, CR-081) stay in place.

const VIEWPORT := Vector2(1280, 720)
const HUD_SCENE := "res://ui/HUDRoot.tscn"
const MODES: Array[StringName] = [&"build", &"community", &"landscape", &"settings"]
const MODE_ACTIONS := [&"mode_landscape", &"mode_build", &"mode_community", &"mode_settings"]
const MODE_LABELS: Array[String] = ["Terrain", "Build", "Community", "Settings"]
const BANNED_EXACT: Array[String] = ["Terraform", "Landscape"]
const BANNED_LOWER: Array[String] = [
	"coming in",
	"not connected yet",
	"not available yet",
	"not ready",
	"registry",
]
const ADULT := ScheduleTable.AgeGroup.ADULT

var _hud: HUDRoot = null
var _captured: Array[String] = []
var _captured_notices: Array[Dictionary] = []
var _error_re: RegEx = null


class FakeSaveService extends RefCounted:
	var dirty := false
	var rows: Array = []
	var current: StringName = &""
	var saves: Array[StringName] = []
	var loads: Array[StringName] = []
	var deleted: Array[StringName] = []
	var fail_save := false
	var fail_load := false
	var fail_delete := false
	var request_game_actions: Array[StringName] = []
	var autosave_writes := 0

	func is_dirty() -> bool:
		return dirty

	func list_slots() -> Array:
		return rows.duplicate(true)

	func get_current_slot() -> StringName:
		return current

	func next_free_slot() -> StringName:
		var index := 1
		while _has(StringName("save-%d" % index)):
			index += 1
		return StringName("save-%d" % index)

	func save_slot(slot: StringName) -> Error:
		saves.append(slot)
		if fail_save:
			return ERR_CANT_CREATE
		var new_row := {
			"slot": slot,
			"label": label_for(slot),
			"district": "Test District",
			"modified_unix": 1766068800,
			"autosave": slot == SaveService.AUTOSAVE_SLOT,
		}
		var kept: Array = []
		for raw in rows:
			if raw is Dictionary and StringName(str((raw as Dictionary).get("slot", ""))) != slot:
				kept.append(raw)
		kept.push_front(new_row)
		rows = kept
		current = slot
		dirty = false
		return OK

	func request_game_action(action_id: StringName, _path: String = "") -> bool:
		request_game_actions.append(action_id)
		return false

	func save_to(_path: String = "") -> Error:
		autosave_writes += 1
		return OK

	func load_slot(slot: StringName) -> Error:
		loads.append(slot)
		if fail_load or not _has(slot):
			return ERR_FILE_NOT_FOUND
		current = slot
		dirty = false
		return OK

	func delete_slot(slot: StringName) -> Error:
		deleted.append(slot)
		if fail_delete:
			return ERR_CANT_CREATE
		var kept: Array = []
		for raw in rows:
			if raw is Dictionary and StringName(str((raw as Dictionary).get("slot", ""))) != slot:
				kept.append(raw)
		rows = kept
		if current == slot:
			current = &""
		return OK

	func label_for(slot: StringName) -> String:
		if slot == SaveService.AUTOSAVE_SLOT:
			return "Autosave"
		for raw in rows:
			if raw is Dictionary and StringName(str((raw as Dictionary).get("slot", ""))) == slot:
				return str((raw as Dictionary).get("label", ""))
		return "Test District — 2026-12-18 12:00"

	func _has(slot: StringName) -> bool:
		for raw in rows:
			if raw is Dictionary and StringName(str((raw as Dictionary).get("slot", ""))) == slot:
				return true
		return false


class FakePlannerSession extends RefCounted:
	signal planner_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []

	func get_planner_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_planner_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		match action:
			&"select_step":
				snapshot["step"] = payload.get("step", snapshot.get("step", &"area"))
			&"commit":
				var quote: Dictionary = snapshot.get("quote", {}) if snapshot.get("quote", {}) is Dictionary else {}
				var total := int(quote.get("total_cents", 0))
				snapshot["commit_confirm"] = {
					"items": (quote.get("items", []) as Array).duplicate(true),
					"advisory_groups": PlannerReviewCard.group_issues(snapshot.get("issues", [])),
					"total_cents": total,
					"balance_after_cents": 10_000_000 - total,
					"quote_revision": int(quote.get("revision", 1)),
				}
			&"confirm_commit":
				snapshot["commit_confirm"] = {}
			_:
				pass
		planner_state_changed.emit()
		return true


# --- language rules --------------------------------------------------------------


func test_no_player_visible_string_in_ui_or_scenes_breaks_the_language_rules() -> void:
	var files: Array[String] = []
	_scan_dir("res://ui", files)
	_scan_dir("res://scenes", files)
	check_true(files.size() > 100, "the scan walks the ui/ and scenes/ trees (%d files)" % files.size())
	var strings := 0
	var violations: Array[String] = []
	for path in files:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			continue
		var text := file.get_as_text()
		file.close()
		for literal in _literal_strings(text):
			strings += 1
			var hit := _banned_hit(literal)
			if hit != "":
				violations.append("%s: '%s' (%s)" % [path, literal.replace("\n", " "), hit])
	check_true(strings > 1000, "the scan reads string literals (%d)" % strings)
	check_true(
		violations.is_empty(),
		"no player-visible string breaks the word rules: %s" % ", ".join(violations)
	)


func test_notices_and_toasts_from_main_flows_never_break_the_language_rules() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.rows = [
		_row(&"save-1", "Riverside — 2026-12-18 12:00", "Riverside", 1766068800, false),
		_row(SaveService.AUTOSAVE_SLOT, "Autosave", "Riverside", 1766072700, true),
	]
	var hud := _make_hud(fake)
	if hud == null:
		return
	var modal := hud.get_modal_host()
	_start_capture()

	# Save success and failure.
	fake.current = &"save-1"
	EventBus.action_requested.emit(&"save", null)
	fake.fail_save = true
	EventBus.action_requested.emit(&"save", null)
	fake.fail_save = false

	# Clean quits answer with the headless guard toast.
	fake.dirty = false
	EventBus.action_requested.emit(&"quit_menu", null)
	EventBus.action_requested.emit(&"quit_desktop", null)

	# Load success on the bus.
	fake.loads.clear()
	EventBus.action_requested.emit(&"load", null)
	check_true(fake.loads.size() >= 1, "the clean load reached the save service")

	# Load failure through the game menu's Load list.
	fake.fail_load = true
	EventBus.action_requested.emit(&"open_game_menu", null)
	_press_modal(modal, &"load")
	var panel := hud.get_save_list_panel()
	check_true(panel != null, "the Load list opens")
	if panel != null:
		var load_button := panel.get_load_button(&"save-1")
		check_true(load_button != null, "the Load list has a Load button")
		if load_button != null:
			load_button.pressed.emit()
	fake.fail_load = false
	modal.close()

	# Delete failure through the Load list's two-step Delete.
	fake.fail_delete = true
	EventBus.action_requested.emit(&"open_game_menu", null)
	_press_modal(modal, &"load")
	var panel2 := hud.get_save_list_panel()
	check_true(panel2 != null, "the Load list reopens")
	if panel2 != null:
		var delete_button := panel2.get_delete_button(&"save-1")
		check_true(delete_button != null, "the Load list has a Delete button")
		if delete_button != null:
			delete_button.pressed.emit()
			var confirm := panel2.get_confirm_button()
			if confirm != null:
				confirm.pressed.emit()
	modal.close()
	fake.fail_delete = false

	# Quit with unsaved changes: Don't save runs the headless guard toast.
	fake.dirty = true
	EventBus.action_requested.emit(&"quit_desktop", null)
	check_eq(modal.get_modal_id(), &"confirm_discard", "the dirty quit asks first")
	_press_modal(modal, &"discard")
	fake.dirty = false

	_stop_capture()
	check_true(_captured.size() >= 6, "the main flows produced notices and toasts (%d)" % _captured.size())
	for text in _captured:
		check_true(not text.strip_edges().is_empty(), "every notice and toast has text")
		var hit := _banned_hit(text)
		check_eq(hit, "", "main-flow message breaks the word rules: '%s'" % text)
	# No unfinished-feature wording hides in the other main-flow labels either.
	for text in _captured_notices:
		var hit := _banned_hit(str(text.get("text", "")))
		check_eq(hit, "", "notice dictionary text breaks the word rules: '%s'" % str(text.get("text", "")))
	_free_hud()


# --- unsaved work ----------------------------------------------------------------


func test_every_way_to_leave_unsaved_work_goes_through_the_prompt() -> void:
	_reset_core()
	check_false(SaveService.player_actions_owned_by_hud, "SaveService owns the bus ids with no HUD")
	var fake := FakeSaveService.new()
	fake.rows = [_row(&"save-1", "Riverside — 2026-12-18 12:00", "Riverside", 1766068800, false)]
	fake.current = &"save-1"
	var hud := _make_hud(fake)
	if hud == null:
		return
	check_true(SaveService.player_actions_owned_by_hud, "the live HUD owns the player save, load and quit ids")
	var modal := hud.get_modal_host()
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		check_false(tree.auto_accept_quit, "the live HUD owns the window close request")

	for action_id: StringName in [&"quit_menu", &"quit_desktop", &"load"]:
		fake.dirty = true
		fake.loads.clear()
		fake.request_game_actions.clear()
		EventBus.action_requested.emit(action_id, null)
		check_true(modal.is_open(), "%s with unsaved changes asks first" % String(action_id))
		check_eq(modal.get_modal_id(), &"confirm_discard", "%s uses the shared prompt" % String(action_id))
		check_true(modal.get_body_lines().has(HUDRoot.DISCARD_QUESTION), "%s shows the shared question" % String(action_id))
		var labels: Array[String] = []
		for node in modal.get_action_buttons():
			var button := node as Button
			if button != null:
				labels.append(button.text)
		check_eq(labels, ["Save", "Don't save", "Cancel"], "%s offers Save, Don't save and Cancel" % String(action_id))
		check_true(fake.loads.is_empty(), "%s loads nothing before the player answers" % String(action_id))
		check_true(fake.request_game_actions.is_empty(), "%s quits nothing before the player answers" % String(action_id))
		_press_modal(modal, &"cancel")
		check_false(modal.is_open(), "%s Cancel closes the prompt" % String(action_id))
		check_true(hud.is_inside_tree(), "%s Cancel keeps the district open" % String(action_id))
		check_true(fake.dirty, "%s Cancel keeps the work unsaved" % String(action_id))

	# The window close button uses the same prompt and Cancel keeps the window.
	fake.dirty = true
	hud.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check_true(modal.is_open(), "a dirty window close asks first")
	check_eq(modal.get_modal_id(), &"confirm_discard", "the window close uses the shared prompt")
	_press_modal(modal, &"cancel")
	check_false(modal.is_open(), "Cancel closes the window-close prompt")
	check_true(hud.is_inside_tree(), "Cancel keeps the district open")

	# Save on the prompt writes the current slot, then continues.
	fake.dirty = true
	fake.saves.clear()
	EventBus.action_requested.emit(&"quit_menu", null)
	_press_modal(modal, &"save")
	check_eq(fake.saves, [&"save-1"], "Save writes the current named slot before quitting")
	check_false(modal.is_open(), "the prompt closes after the save")
	check_true(hud.is_inside_tree(), "a headless quit keeps the test runner alive")

	_free_hud()
	check_false(SaveService.player_actions_owned_by_hud, "freeing the HUD hands the bus ids back to SaveService")
	if tree != null:
		check_true(tree.auto_accept_quit, "auto_accept_quit is restored when the HUD leaves the tree")


# --- delete is one press and undoable ----------------------------------------------


func test_delete_is_one_press_and_the_toast_undo_restores_the_building() -> void:
	_reset_core()
	var root := get_tree_root()
	if root == null:
		return
	var world := Node3D.new()
	root.add_child(world)
	var building_root := BuildingRoot.new()
	world.add_child(building_root)
	check_true(building_root.registry != null, "the building lane mounts its registry")
	var blueprint := StockBlueprints.default_blueprint()
	var instance := BuildingInstance.new()
	instance.id = &"bld_ux41_release"
	instance.blueprint = blueprint
	instance.transform.origin = Vector3(6.0, 0.0, -3.0)
	check_true(building_root.registry.add(instance), "a real building joins the registry")
	var notices: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		notices.append(notice.duplicate())
	EventBus.notice_posted.connect(on_notice)
	CommandStack.clear()
	var controller := _controller()
	var hud := _make_hud(FakeSaveService.new())
	if hud == null:
		EventBus.notice_posted.disconnect(on_notice)
		controller.free()
		building_root.free()
		world.free()
		return
	SelectionService.set_selection(instance)
	var title := instance.get_inspect_title()
	var expected := "Removed %s." % title

	check_true(controller.request_demolish_selection(), "one Delete removes the selected building at once")
	check_false(building_root.registry.has(instance.id), "the building is gone")
	check_false(hud.get_modal_host().is_open(), "no confirm dialog stands between Delete and the removal")
	check_true(SelectionService.get_selected() == null, "the removed building is no longer selected")
	check_false(hud.get_inspector().is_showing(), "the inspector card closes for the removed building")
	check_eq(notices.size(), 1, "one notice is posted")
	if notices.size() == 1:
		check_eq(str(notices[0].get("text", "")), expected, "the notice names the removed building")
		check_eq(notices[0].get("undo"), true, "the notice offers Undo")
	var card: ToastCard = null
	for raw in hud.get_toast_stack().get_cards():
		if raw is ToastCard and (raw as ToastCard).get_message() == expected:
			card = raw
	check_true(card != null, "the removal toast is on screen")
	if card != null:
		var undo_button := card.get_undo_button()
		check_true(undo_button != null, "the toast has an Undo button")
		if undo_button != null:
			undo_button.pressed.emit()
	check_true(building_root.registry.has(instance.id), "the toast Undo puts the building back")
	check_false(building_root.registry.has(instance.id) == false, "the building is restored under its own id")

	EventBus.notice_posted.disconnect(on_notice)
	SelectionService.clear_selection()
	CommandStack.clear()
	controller.free()
	_free_hud()
	building_root.free()
	world.free()


# --- Esc opens the game menu -------------------------------------------------------


func test_escape_with_nothing_armed_opens_the_game_menu() -> void:
	_reset_core()
	var controller := _controller()
	var hud := _make_hud(FakeSaveService.new())
	if hud == null:
		controller.free()
		return
	var modal := hud.get_modal_host()
	ToolService.deactivate()
	SelectionService.clear_selection()
	GameState.play_state = GameState.PlayState.PLAYING

	controller._unhandled_input(_escape_key())
	check_true(modal.is_open(), "Esc with nothing armed opens the game menu")
	check_eq(modal.get_modal_id(), &"game_menu", "the modal is the game menu")
	var resume := _modal_button(modal, &"resume")
	check_true(resume != null, "the game menu has Resume")
	if resume != null:
		resume.pressed.emit()
	check_false(modal.is_open(), "Resume closes the game menu")

	controller.free()
	_free_hud()


# --- planner Commit needs no ticks -------------------------------------------------


func test_commit_with_advisory_groups_needs_no_ticks() -> void:
	_reset_core()
	var root := get_tree_root()
	if root == null:
		return
	var host := CommunityPlannerHudHost.new()
	host.name = "CommunityPlannerHud"
	root.add_child(host)
	var fake := FakePlannerSession.new()
	fake.snapshot = _planner_snapshot()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	check_true(hud != null, "the planner HUD builds")
	if hud != null:
		hud.layout_for_size(VIEWPORT)
		var commit := hud.get_commit_button()
		check_true(commit != null, "the planner has a Commit button")
		if commit != null:
			check_false(commit.disabled, "Commit is live with advisory groups and no tick")
		var card := hud.get_review_card()
		check_true(card != null, "the review card builds")
		if card != null:
			check_eq(card.find_children("*", "CheckBox", true, false).size(), 0, "the review card has no tick box")
			check_false(card.get_commit_button().disabled, "the card Commit is live with no tick")
			for text in card.get_texts():
				check_false(text.to_lower().contains("acknowledge"), "no acknowledgement control text remains: '%s'" % text)
		if commit != null:
			commit.pressed.emit()
			check_true(hud.is_modal_open(), "Commit opens the confirm dialog")
			var lines := hud.get_modal_line_texts()
			check_eq(lines.size(), 1, "the confirm dialog is one sentence")
			check_eq(hud.get_advisory_checkbox_count(), 0, "no per-group tick boxes in the dialog")
			check_true(hud.get_acknowledge_all_checkbox() == null, "no acknowledge-all box in the dialog")
			check_true(hud.is_modal_confirm_enabled(), "Confirm is live without any tick")
			var confirm := hud.get_modal_confirm_button()
			check_true(confirm != null, "the dialog has a Confirm button")
			if confirm != null:
				confirm.pressed.emit()
			var confirmed := false
			for request in fake.requests:
				if StringName(str(request.get("action", ""))) == &"confirm_commit":
					confirmed = true
			check_true(confirmed, "Confirm commits with one press and no tick")
	ServiceLocator.unregister(CommunityPlannerHudHost.SERVICE_KEY, host)
	host.free()


# --- chrome buttons name their keys -------------------------------------------------


func test_every_chrome_button_with_an_action_names_its_key() -> void:
	_reset_core()
	var hud := _make_hud(FakeSaveService.new())
	if hud == null:
		return
	var icons: Array = []
	for node in hud.find_children("*", "", true, false):
		if _matches_type(node, "IconButton"):
			icons.append(node)
	check_true(icons.size() >= 10, "the chrome has its icon buttons (%d)" % icons.size())
	for raw in icons:
		var button := raw as BaseButton
		check_true(
			button != null and not button.tooltip_text.strip_edges().is_empty(),
			"icon button '%s' has a tooltip" % (str(button.name) if button != null else "?")
		)

	var strip := hud.get_tool_strip()
	var view := hud.get_view_panel()
	var money := hud.get_money_panel()
	var view_buttons := view.get_view_buttons()
	check_eq(view_buttons.size(), 4, "four view buttons")
	var mapped: Array = [
		[strip.get_undo_button(), &"undo", "Undo"],
		[strip.get_redo_button(), &"redo", "Redo"],
		[strip.get_grid_button(), &"grid_snap_toggle", "Grid snap"],
		[money.get_play_button(), &"pause", "Pause"],
		[view_buttons[0], &"camera_zoom_in", "Zoom in"],
		[view_buttons[1], &"camera_zoom_out", "Zoom out"],
		[view_buttons[2], &"rotate_45", "Rotate 45°"],
		[view_buttons[3], &"camera_frame", "Frame selection"],
	]
	for entry in mapped:
		var button := entry[0] as IconButton
		var action: StringName = entry[1]
		var label := String(entry[2])
		var key := _expected_key(action)
		check_true(not key.is_empty(), "%s is bound in InputMap" % action)
		check_true(button != null, "%s button exists" % label)
		if button == null:
			continue
		check_eq(button.tooltip_text, "%s (%s)" % [label, key], "%s names its key" % label)
		check_true(button.tooltip_text.contains(key), "%s includes its InputMap key" % label)

	var switcher := hud.get_mode_switcher()
	for i in MODE_ACTIONS.size():
		var button := switcher.get_button(int(GameState.MODE_ORDER[i]))
		check_true(button != null, "mode button %d exists" % i)
		if button == null:
			continue
		var key := _expected_key(MODE_ACTIONS[i])
		check_true(not key.is_empty(), "%s is bound in InputMap" % MODE_ACTIONS[i])
		check_eq(button.get_label_text(), MODE_LABELS[i], "mode %d label" % i)
		check_eq(button.tooltip_text, "%s (%s)" % [MODE_LABELS[i], key], "mode tooltip names its key")
	switcher.set_compact(true)
	for i in MODE_ACTIONS.size():
		var button := switcher.get_button(int(GameState.MODE_ORDER[i]))
		var key := _expected_key(MODE_ACTIONS[i])
		if button != null:
			check_eq(button.tooltip_text, "%s (%s)" % [MODE_LABELS[i], key], "compact mode tooltip names its key")
	_free_hud()


# --- every frozen setting reachable and round-trips -------------------------------


func test_every_frozen_setting_is_reachable_and_round_trips() -> void:
	var path := session_dir("ux41_settings") + "/settings.cfg"
	_remove_file(path)
	var settings := GameSettings.new()
	settings.settings_path = path
	check_eq(settings.load_settings(), OK, "a throwaway settings file loads")

	var prefs := FlyoutContent.settings_values(settings)
	var tree := FlyoutContent.tree_for(&"settings", {"prefs": prefs})
	var covered: Array[StringName] = []
	for raw_category in tree:
		var items: Array = (raw_category as Dictionary).get("items", []) as Array
		for raw_item in items:
			var item: Dictionary = raw_item
			var control_id := StringName(str(item.get("id", "")))
			if control_id == &"access_reset_tips":
				var actions: Array = item.get("actions", []) as Array
				for raw_action in actions:
					if StringName(str((raw_action as Dictionary).get("id", ""))) == FlyoutContent.SETTING_RESET_TIPS:
						covered.append(GameSettings.KEY_TIPS_SEEN)
				continue
			var key := FlyoutContent.setting_key_for(control_id)
			if key != &"":
				covered.append(key)
	for key in GameSettings.FROZEN_KEYS:
		check_true(covered.has(key), "Settings reaches %s" % String(key))

	# Every allowed value of every control writes through GameSettings and reads back.
	for raw_case in [
		[&"camera_edge_pan", GameSettings.KEY_EDGE_PAN],
		[&"camera_invert_orbit", GameSettings.KEY_INVERT_ORBIT],
		[&"access_show_tips", GameSettings.KEY_SHOW_TIPS],
	]:
		var control_id: StringName = raw_case[0]
		var key: StringName = raw_case[1]
		for flag in [true, false]:
			check_true(FlyoutContent.apply_setting_control(control_id, flag, settings), "%s accepts %s" % [control_id, str(flag)])
			check_eq(settings.get_value(key), flag, "%s round-trips %s" % [control_id, str(flag)])
	for raw_case in [
		[&"camera_pan_speed", GameSettings.KEY_PAN_SPEED],
		[&"camera_zoom_speed", GameSettings.KEY_ZOOM_SPEED],
		[&"game_autosave", GameSettings.KEY_AUTOSAVE_MINUTES],
		[&"access_palette", GameSettings.KEY_PALETTE],
	]:
		var control_id: StringName = raw_case[0]
		var key: StringName = raw_case[1]
		var options := FlyoutContent.setting_options(control_id)
		check_true(options.size() >= 4, "%s has its option list" % control_id)
		for index in options.size():
			check_true(FlyoutContent.apply_setting_control(control_id, index, settings), "%s accepts option %d" % [control_id, index])
			check_eq(settings.get_value(key), options[index], "%s option %d round-trips" % [control_id, index])
	# The reopened sheet shows the stored values.
	var reopened := FlyoutContent.settings_values(settings)
	for key in GameSettings.FROZEN_KEYS:
		check_eq(reopened.get(key), settings.get_value(key), "the reopened sheet reads %s" % String(key))

	# Show tips again clears tips_seen and turns tips back on.
	check_true(settings.set_value(GameSettings.KEY_SHOW_TIPS, false), "tips can be hidden")
	check_true(settings.set_value(GameSettings.KEY_TIPS_SEEN, PackedStringArray(["planner:draw_area"])), "seen tips are stored")
	check_true(FlyoutContent.handle_setting_action(FlyoutContent.SETTING_RESET_TIPS, settings), "Show tips again is handled")
	check_eq(settings.get_value(GameSettings.KEY_SHOW_TIPS), true, "Show tips again turns tips on")
	check_eq((settings.get_value(GameSettings.KEY_TIPS_SEEN) as PackedStringArray).size(), 0, "Show tips again clears seen tips")

	_remove_file(path)
	settings.free()


# --- HV4.1 structural invariants ---------------------------------------------------


func test_hv41_release_invariants_still_hold() -> void:
	var script := load("res://tests/test_hv41_release.gd") as GDScript
	check_true(script != null, "the HV4.1 release invariant suite loads")
	if script != null:
		var suite: Variant = script.new()
		var result: Dictionary = suite.run_all()
		check_true(int(result.get("assertions", 0)) > 0, "the HV4.1 suite runs its checks")
		var failures: Array = result.get("failures", []) as Array
		check_eq(failures.size(), 0, "the HV4.1 release invariants hold: %s" % str(failures))

	# The three core structural rules, directly over every mode and context.
	var contexts := {
		"empty sandbox": {"community_count": 0, "parcel_count": 0},
		"one community, no lots": {
			"community_count": 1,
			"parcel_count": 0,
			"community_overviews": [{"id": &"c1", "name": "Maple Court", "summary": "No lots yet", "is_draft": false}],
		},
		"populated district": _populated_context(),
	}
	for name in contexts:
		for mode in MODES:
			var tree := FlyoutContent.tree_for(mode, contexts[name])
			check_true(tree.size() > 0, "%s / %s: the catalog is not empty" % [name, String(mode)])
			for pair in CatalogTree.label_pairs(tree, FlyoutContent.mode_label_for(mode)):
				var parent := str(pair[0]).strip_edges().to_lower()
				var child := str(pair[1]).strip_edges().to_lower()
				if parent != "" and child != "":
					check_ne(child, parent, "%s / %s: '%s' does not repeat its parent" % [name, String(mode), pair[1]])
			for raw_category in tree:
				var category: Dictionary = raw_category
				var subs: Array = category.get("subs", []) as Array
				check_ne(subs.size(), 1, "%s / %s / %s: no level with one child" % [name, String(mode), category.get("id", "")])
				for raw_sub in subs:
					check_true(((raw_sub as Dictionary).get("items", []) as Array).size() > 0, "%s / %s: no empty sub" % [name, String(mode)])
	check_true(true, "no label repeats and no single-child level is drawn")


# --- wave 1-3 contract resolutions -------------------------------------------------


func test_wave_contract_resolutions_stay_in_place() -> void:
	_reset_core()
	check_false(SaveService.player_actions_owned_by_hud, "CR-078: SaveService owns the bus ids with no HUD")
	var hud := _make_hud(FakeSaveService.new())
	if hud != null:
		check_true(SaveService.player_actions_owned_by_hud, "CR-078: the live HUD owns the player ids")
		_free_hud()
	check_false(SaveService.player_actions_owned_by_hud, "CR-078: the flag clears when the HUD leaves")
	check_eq(FlyoutContent.GOTO_SERVICES, &"catalog:goto:community/services", "CR-080: the goto constant path")
	var utility_step: Dictionary = StartChecklist.STEPS[3]
	check_eq(utility_step.get("goto"), FlyoutContent.GOTO_SERVICES, "CR-080: step 4 uses the goto constant")
	check_eq(StringName(str(utility_step.get("id", ""))), &"connect_utilities", "CR-080: step 4 is the utilities step")


func test_sim_population_mirrors_into_game_state() -> void:
	var root := get_tree_root()
	if root == null:
		return
	GameState.set_population(0)
	var sim := SimService.new()
	root.add_child(sim)
	sim.configure(8, 8)
	var household := sim.add_household(0, 1)
	check_true(household >= 0, "a household joins the sim")
	var first := sim.add_agent(household, 0, 1, ADULT, 1, 700)
	check_true(first >= 0, "an agent moves in")
	check_eq(GameState.population, sim.get_agent_count(), "CR-081: GameState.population follows the live sim count")
	check_eq(GameState.population, 1, "CR-081: one agent is counted")
	var second := sim.add_agent(household, 0, 1, ADULT, 1, 701)
	check_true(second >= 0, "a second agent moves in")
	check_eq(GameState.population, 2, "CR-081: the population grows with the sim")
	check_true(sim.remove_agent(first), "an agent moves out")
	check_eq(GameState.population, sim.get_agent_count(), "CR-081: the population drops with the sim")
	check_eq(GameState.population, 1, "CR-081: one agent remains")
	sim.free()
	GameState.set_population(0)


# --- helpers -----------------------------------------------------------------------


func _reset_core() -> void:
	_free_hud()
	_stop_capture()
	LaunchOptions.reset()
	SelectionService.clear_selection()
	SelectionService.clear_hover()
	CommandStack.clear()
	ToolService.deactivate()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameState.district_name = "Blockscape"
	GameState.scenario_id = &"sandbox"
	GameClock.reset(1)
	GridManager.reset()
	EconomyManager.reset()
	SaveService.mark_clean()


func _row(slot: StringName, label: String, district: String, unix: int, autosave: bool) -> Dictionary:
	return {
		"slot": slot,
		"label": label,
		"district": district,
		"modified_unix": unix,
		"autosave": autosave,
	}


func _make_hud(fake: Object = null) -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return null
	var packed := load(HUD_SCENE) as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return null
	var hud := packed.instantiate() as HUDRoot
	hud.save_service_override = fake
	root.add_child(hud)
	hud.layout_for_size(VIEWPORT)
	_hud = hud
	return hud


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.free()
	_hud = null
	_stop_capture()


func _modal_button(modal: ModalHost, action_id: StringName) -> Button:
	for node in modal.get_action_buttons():
		var button := node as Button
		if button != null and StringName(str(button.get_meta(&"action_id", &""))) == action_id:
			return button
	return null


func _press_modal(modal: ModalHost, action_id: StringName) -> void:
	var button := _modal_button(modal, action_id)
	check_true(button != null, "the modal has a %s button" % String(action_id))
	if button != null:
		button.pressed.emit()


func _on_notice(notice: Dictionary) -> void:
	_captured_notices.append(notice.duplicate())
	_captured.append(str(notice.get("text", "")))


func _on_toast(_severity: int, message: String) -> void:
	_captured.append(message)


func _start_capture() -> void:
	_captured.clear()
	_captured_notices.clear()
	if not EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.connect(_on_notice)
	if not EventBus.toast.is_connected(_on_toast):
		EventBus.toast.connect(_on_toast)


func _stop_capture() -> void:
	if EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.disconnect(_on_notice)
	if EventBus.toast.is_connected(_on_toast):
		EventBus.toast.disconnect(_on_toast)


func _hit(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0, z), "normal": Vector3.UP}


func _controller() -> InteractionController:
	var controller := InteractionController.new()
	get_tree_root().add_child(controller)
	controller.ground_hit_provider = func(_screen: Vector2) -> Dictionary:
		return _hit(0.0, 0.0)
	return controller


func _escape_key() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	return event


func _matches_type(node: Node, type_name: String) -> bool:
	if node.is_class(type_name):
		return true
	var script := node.get_script() as Script
	while script != null:
		if String(script.get_global_name()) == type_name:
			return true
		script = script.get_base_script()
	return false


func _expected_key(action: StringName) -> String:
	if not InputMap.has_action(action):
		return ""
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			var key := event as InputEventKey
			var code := key.keycode if key.keycode != 0 else key.physical_keycode
			if code == 0:
				continue
			var prefix := ""
			if key.ctrl_pressed:
				prefix += "Ctrl+"
			if key.alt_pressed:
				prefix += "Alt+"
			if key.shift_pressed:
				prefix += "Shift+"
			return prefix + OS.get_keycode_string(code)
		if event is InputEventMouseButton:
			match (event as InputEventMouseButton).button_index:
				MOUSE_BUTTON_WHEEL_UP:
					return "Wheel up"
				MOUSE_BUTTON_WHEEL_DOWN:
					return "Wheel down"
	return ""


func _error_code_re() -> RegEx:
	if _error_re == null:
		_error_re = RegEx.new()
		_error_re.compile("\\(error\\s*[0-9]+\\)")
	return _error_re


func _banned_hit(text: String) -> String:
	for word in BANNED_EXACT:
		if text.contains(word):
			return word
	var lowered := text.to_lower()
	for phrase in BANNED_LOWER:
		if lowered.contains(phrase):
			return phrase
	if _error_code_re().search(text) != null:
		return "(error N)"
	return ""


## Every file under `path`, skipping `dev/` probe scripts (not player-facing).
func _scan_dir(path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var full := path.path_join(entry)
		if dir.current_is_dir():
			if entry != "dev":
				_scan_dir(full, out)
		elif entry.ends_with(".gd") or entry.ends_with(".tscn"):
			out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()


## String literals in a GDScript or .tscn file, with comments skipped.
func _literal_strings(text: String) -> Array[String]:
	var out: Array[String] = []
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "#":
			var eol := text.find("\n", i)
			i = n if eol < 0 else eol + 1
			continue
		if ch == "\"" or ch == "'":
			if ch == "\"" and text.substr(i, 3) == "\"\"\"":
				var end3 := text.find("\"\"\"", i + 3)
				if end3 < 0:
					end3 = n
				out.append(text.substr(i + 3, end3 - i - 3))
				i = end3 + 3
				continue
			var quote := ch
			i += 1
			var buf := ""
			while i < n:
				var c := text[i]
				if c == "\\" and i + 1 < n:
					buf += text[i + 1]
					i += 2
					continue
				if c == quote:
					i += 1
					break
				buf += c
				i += 1
			out.append(buf)
			continue
		i += 1
	return out


func _remove_file(path: String) -> void:
	var directory := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _populated_context() -> Dictionary:
	var presets: Array = []
	for preset in PresetLibrary.catalog():
		var row: Dictionary = preset
		presets.append({
			"id": row.get("id", &""),
			"label": str(row.get("label", "")),
			"description": str(row.get("description", "")),
		})
	return {
		"community_count": 2,
		"parcel_count": 31,
		"building_types": [&"house", &"apartment", &"shop", &"school"],
		"planner_presets": presets,
		"community_overviews": [
			{"id": &"c1", "name": "Maple Court", "summary": "31 lots", "is_draft": false},
			{"id": &"c2", "name": "Elm Rise", "summary": "Draft", "is_draft": true},
		],
		"road_picker": [
			{"id": &"street", "type": "Street", "width_label": "Standard"},
			{"id": &"avenue", "type": "Avenue", "width_label": "Wide"},
			{"id": &"alley", "type": "Alley", "width_label": "Shared"},
			{"id": &"walkway", "type": "Footpath", "width_label": "Wide"},
		],
		"zones": [{"id": "residential", "count": 4, "area_m2": 2400.0}],
	}


## The real session snapshot shape with advisory groups and no blocking issue.
func _planner_snapshot() -> Dictionary:
	return {
		"active": true,
		"step": &"review",
		"steps": [
			{"id": &"area", "label": "Area", "enabled": true, "done": true},
			{"id": &"access", "label": "Access", "enabled": true, "done": true},
			{"id": &"streets", "label": "Streets", "enabled": true, "done": true},
			{"id": &"lots", "label": "Lots", "enabled": true, "done": false},
			{"id": &"gaps_alleys", "label": "Gaps & Alleys", "enabled": true, "done": false},
			{"id": &"zones", "label": "Zones", "enabled": true, "done": false},
		],
		"step_options": [
			{"id": &"area_shape", "label": "Shape", "kind": 1, "value": "polygon",
				"options": ["polygon", "rectangle", "circle"]},
		],
		"params": {"area_shape": "polygon"},
		"counts": {"lots": 24, "homes": 24, "street_m": 640.0, "area_m2": 31000.0},
		"quote": {
			"items": [
				{"label": "Streets", "cents": 600_058},
				{"label": "Lot survey", "cents": 105_500},
			],
			"total_cents": 705_558,
			"revision": 3,
		},
		"issues": [
			{"code": &"lot_too_narrow", "severity": &"advisory", "reason": "A lot is 7.2 m wide.",
				"group": &"narrow", "group_label": "Lots narrower than the zone allows",
				"focus": Vector2(10, 10)},
			{"code": &"lot_too_narrow", "severity": &"advisory", "reason": "A lot is 6.9 m wide.",
				"group": &"narrow", "group_label": "Lots narrower than the zone allows",
				"focus": Vector2(30, 10)},
			{"code": &"lot_no_frontage", "severity": &"advisory", "reason": "A lot has no street frontage.",
				"group": &"frontage", "group_label": "Lots without street frontage",
				"focus": Vector2(50, 40)},
			{"code": &"steep_grade", "severity": &"advisory", "reason": "One street crosses a 12% grade.",
				"group": &"grade", "group_label": "Streets on a steep grade",
				"focus": Vector2(70, 20)},
		],
		"commit_confirm": {
			"items": [
				{"label": "Streets", "cents": 600_058},
				{"label": "Lot survey", "cents": 105_500},
			],
			"advisory_groups": [
				{"label": "Streets on a steep grade", "count": 1},
			],
			"total_cents": 705_558,
			"balance_after_cents": 9_294_442,
			"quote_revision": 3,
		},
		"can_undo": true, "can_redo": false, "can_commit": true, "dirty": true,
	}
