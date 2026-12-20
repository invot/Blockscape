extends "res://tests/TestCase.gd"
## UX1.1 — game menu and save safety (PLAN §2, §3.2, §3.4).
##
## Drives HUDRoot with a fake SaveService state so no test touches the player's
## real save slots: the game menu and its clock pause, the shared unsaved-changes
## prompt, window-close safety, the Load list with a two-step Delete, the title
## screen's Continue/Load… visibility, and Main's LOAD slot branch.

const VIEWPORT := Vector2(1280, 720)
const HUD_SCENE := "res://ui/HUDRoot.tscn"
const TITLE_SCENE := "res://scenes/TitleScreen.tscn"

var _hud: HUDRoot = null
var _notices: Array = []
var _toasts: Array[String] = []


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
	var hide_saved_rows := false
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
		if not hide_saved_rows:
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


func _row(slot: StringName, label: String, district: String, unix: int, autosave: bool) -> Dictionary:
	return {
		"slot": slot,
		"label": label,
		"district": district,
		"modified_unix": unix,
		"autosave": autosave,
	}


# --- game menu --------------------------------------------------------------


func test_open_game_menu_pauses_clock_and_restores_speed() -> void:
	_reset_core()
	GameClock.reset(2)
	var hud := _make_hud(FakeSaveService.new())
	if hud == null:
		return
	EventBus.action_requested.emit(&"open_game_menu", null)
	var modal := hud.get_modal_host()
	check_true(modal.is_open(), "open_game_menu opens the game menu")
	check_eq(modal.get_modal_id(), &"game_menu", "the modal is the game menu")
	check_eq(GameClock.get_speed_index(), 0, "the clock pauses while the menu is open")
	check_eq(modal.get_title_text(), "Game menu", "the card is titled Game menu")

	var labels: Array[String] = []
	for node in modal.get_action_buttons():
		var button := node as Button
		if button != null:
			labels.append(button.text)
	check_eq(
		labels,
		["Resume", "Save", "Save as new", "Load…", "Settings", "Quit to menu", "Quit to desktop"],
		"the menu offers the seven required buttons in order"
	)

	var resume := _modal_button(modal, &"resume")
	check_true(resume != null, "Resume is a button")
	if resume != null:
		resume.pressed.emit()
	check_false(modal.is_open(), "Resume closes the menu")
	check_eq(GameClock.get_speed_index(), 2, "closing restores the previous speed")

	EventBus.action_requested.emit(&"open_game_menu", null)
	check_true(modal.is_open(), "the menu opens again")
	check_eq(GameClock.get_speed_index(), 0, "the clock pauses again")
	var esc := InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	modal._unhandled_input(esc)
	check_false(modal.is_open(), "Esc closes the menu")
	check_eq(GameClock.get_speed_index(), 2, "Esc restores the previous speed")

	# Settings closes the menu and switches mode.
	EventBus.action_requested.emit(&"open_game_menu", null)
	_press_modal(modal, &"settings")
	check_false(modal.is_open(), "Settings closes the menu")
	check_eq(GameState.mode, GameState.Mode.SETTINGS, "Settings switches to Settings mode")
	check_eq(GameClock.get_speed_index(), 2, "leaving through Settings restores the speed")
	_free_hud()


func test_game_menu_save_and_save_as_new_post_notices() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.current = &""
	var hud := _make_hud(fake)
	if hud == null:
		return
	_start_notices()
	EventBus.action_requested.emit(&"open_game_menu", null)
	var modal := hud.get_modal_host()

	_press_modal(modal, &"save")
	check_eq(fake.saves, [&"save-1"], "Save with no current slot writes the next free slot")
	check_eq(_notices.size(), 1, "Save posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 0, "the save notice is info")
		check_eq(
			str(_notices[0].get("text", "")),
			"Saved to %s" % fake.label_for(&"save-1"),
			"the save notice names the slot label"
		)

	_notices.clear()
	_press_modal(modal, &"save")
	check_eq(fake.saves, [&"save-1", &"save-1"], "a second Save overwrites the current slot")

	_notices.clear()
	_press_modal(modal, &"save_as")
	check_eq(fake.saves, [&"save-1", &"save-1", &"save-2"], "Save as new picks the next free slot")
	if _notices.size() == 1:
		check_eq(
			str(_notices[0].get("text", "")),
			"Saved to %s" % fake.label_for(&"save-2"),
			"Save as new names the new slot label"
		)
	else:
		check_true(false, "Save as new posts one notice")

	_notices.clear()
	fake.fail_save = true
	_press_modal(modal, &"save")
	check_eq(_notices.size(), 1, "a failed save posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 2, "the failure notice is an error")
		check_eq(
			str(_notices[0].get("text", "")),
			"Could not save. Your previous save is unchanged.",
			"the failure notice uses the required words"
		)
	_stop_notices()
	modal.close()
	_free_hud()


func test_load_with_no_saves_shows_the_empty_message() -> void:
	_reset_core()
	var hud := _make_hud(FakeSaveService.new())
	if hud == null:
		return
	EventBus.action_requested.emit(&"open_game_menu", null)
	var modal := hud.get_modal_host()
	_press_modal(modal, &"load")
	check_eq(modal.get_modal_id(), &"load_list", "Load… opens the list even when empty")
	var panel := hud.get_save_list_panel()
	check_true(panel != null, "the save list panel is mounted")
	if panel != null:
		check_eq(panel.get_row_count(), 0, "no rows with no saves")
		check_eq(panel.get_empty_text(), "No saved games yet.", "the empty list says No saved games yet.")
		check_true(panel.is_empty_state_visible(), "the empty message is shown")
	modal.close()
	_free_hud()


# --- unsaved-changes prompt -------------------------------------------------


func test_confirm_discard_prompt_paths() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	var hud := _make_hud(fake)
	if hud == null:
		return
	var modal := hud.get_modal_host()
	var ran := [0]
	var then := func() -> void:
		ran[0] += 1

	fake.dirty = false
	hud.confirm_discard(then)
	check_eq(ran[0], 1, "a clean session runs then at once")
	check_false(modal.is_open(), "a clean session shows no prompt")

	fake.dirty = true
	ran[0] = 0
	hud.confirm_discard(then)
	check_true(modal.is_open(), "a dirty session asks before continuing")
	check_eq(modal.get_modal_id(), &"confirm_discard", "the prompt is the shared confirm modal")
	check_eq(
		modal.get_body_lines(),
		["You have unsaved changes. Save before you continue?"],
		"the prompt uses the exact question"
	)
	var confirm_labels: Array[String] = []
	for node in modal.get_action_buttons():
		var button := node as Button
		if button != null:
			confirm_labels.append(button.text)
	check_eq(confirm_labels, ["Save", "Don't save", "Cancel"], "Save, Don't save and Cancel")
	_press_modal(modal, &"cancel")
	check_eq(ran[0], 0, "Cancel runs nothing")
	check_false(modal.is_open(), "Cancel closes the prompt")

	hud.confirm_discard(then)
	_press_modal(modal, &"discard")
	check_eq(ran[0], 1, "Don't save runs then")
	check_false(modal.is_open(), "Don't save closes the prompt")

	# Save success writes the current slot and continues.
	fake.dirty = true
	fake.current = &"save-7"
	fake.saves.clear()
	ran[0] = 0
	_start_notices()
	hud.confirm_discard(then)
	_press_modal(modal, &"save")
	check_eq(fake.saves, [&"save-7"], "Save writes the current slot")
	check_eq(ran[0], 1, "Save continues only after a successful save")
	check_false(modal.is_open(), "a successful Save closes the prompt")
	check_eq(_notices.size(), 1, "a successful Save posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 0, "the notice is info")
		check_eq(str(_notices[0].get("text", "")), "Saved to %s" % fake.label_for(&"save-7"), "Saved to label")

	# Save failure does not continue.
	_notices.clear()
	fake.dirty = true
	fake.fail_save = true
	fake.saves.clear()
	ran[0] = 0
	hud.confirm_discard(then)
	_press_modal(modal, &"save")
	check_eq(fake.saves, [&"save-7"], "Save still tried the current slot")
	check_eq(ran[0], 0, "a failed Save does not run then")
	check_eq(_notices.size(), 1, "a failed Save posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 2, "the failure notice is an error")
		check_eq(
			str(_notices[0].get("text", "")),
			"Could not save. Your previous save is unchanged.",
			"the failure notice uses the required words"
		)
	modal.close()

	# Empty or autosave current slot picks next_free_slot.
	_notices.clear()
	fake.fail_save = false
	fake.dirty = true
	fake.current = SaveService.AUTOSAVE_SLOT
	fake.saves.clear()
	ran[0] = 0
	var expected_free := fake.next_free_slot()
	hud.confirm_discard(then)
	_press_modal(modal, &"save")
	check_eq(fake.saves, [expected_free], "Save from the autosave slot writes the next free slot")
	check_eq(ran[0], 1, "and continues")
	_stop_notices()
	_free_hud()


func test_settings_quit_and_load_route_through_the_prompt() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.rows = [_row(&"save-1", "Riverside — 2026-12-18 12:00", "Riverside", 1766068800, false)]
	fake.dirty = true
	var hud := _make_hud(fake)
	if hud == null:
		return
	var modal := hud.get_modal_host()
	hud.get_flyout().action_requested.emit(SaveService.GAME_ACTION_QUIT_MENU)
	check_true(modal.is_open(), "Settings > Quit to menu asks when dirty")
	check_eq(modal.get_modal_id(), &"confirm_discard", "through the shared prompt")
	_press_modal(modal, &"cancel")
	check_false(modal.is_open(), "Cancel closes the prompt")
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "Settings stays open on Cancel")

	fake.dirty = false
	hud.get_flyout().action_requested.emit(SaveService.GAME_ACTION_QUIT_MENU)
	check_false(modal.is_open(), "Settings > Quit to menu does not ask when clean")
	check_true(hud.is_inside_tree(), "the headless guard keeps the district open")

	_start_notices()
	hud.get_flyout().action_requested.emit(SaveService.GAME_ACTION_LOAD)
	check_eq(fake.loads, [&"save-1"], "Settings > Load loads the newest slot when clean")
	check_eq(_notices.size(), 1, "Load posts one notice")
	if _notices.size() == 1:
		check_eq(str(_notices[0].get("text", "")), "Game loaded", "the load notice")
	_stop_notices()
	_free_hud()


# --- window close -----------------------------------------------------------


func test_window_close_goes_through_prompt_and_restores_auto_accept_quit() -> void:
	_reset_core()
	var tree := Engine.get_main_loop() as SceneTree
	var fake := FakeSaveService.new()
	fake.dirty = true
	var hud := _make_hud(fake)
	if hud == null or tree == null:
		return
	var modal := hud.get_modal_host()
	check_false(tree.auto_accept_quit, "auto_accept_quit is false while the district HUD is live")

	hud.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check_true(modal.is_open(), "a dirty window close asks first")
	check_eq(modal.get_modal_id(), &"confirm_discard", "the close request uses the shared prompt")
	_press_modal(modal, &"cancel")
	check_false(modal.is_open(), "Cancel keeps the district open")
	check_false(tree.auto_accept_quit, "the HUD still owns the close request")

	fake.dirty = false
	hud.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check_false(modal.is_open(), "a clean window close does not ask")
	check_true(hud.is_inside_tree(), "the headless guard keeps the test runner alive")

	_free_hud()
	check_true(tree.auto_accept_quit, "auto_accept_quit is restored when the HUD leaves the tree")


# --- load list --------------------------------------------------------------


func test_load_list_matches_slots_and_delete_asks_first() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.rows = [
		_row(&"save-2", "Riverside — 2026-12-18 14:05", "Riverside", 1766076300, false),
		_row(&"autosave", "Autosave", "Riverside", 1766072700, true),
	]
	fake.current = &"save-2"
	var hud := _make_hud(fake)
	if hud == null:
		return
	EventBus.action_requested.emit(&"open_game_menu", null)
	var modal := hud.get_modal_host()
	_press_modal(modal, &"load")
	check_true(modal.is_open(), "Load… opens a modal")
	check_eq(modal.get_modal_id(), &"load_list", "the Load list modal")
	var panel := hud.get_save_list_panel()
	check_true(panel != null, "the save list panel is mounted")
	if panel == null:
		modal.close()
		_free_hud()
		return

	check_eq(panel.get_row_count(), 2, "one row per slot")
	check_eq(panel.get_slot_order(), [&"save-2", &"autosave"], "rows match list_slots() newest first")
	check_eq(panel.get_row_label(&"save-2"), "Riverside — 2026-12-18 14:05", "the named row shows the label")
	check_eq(panel.get_row_detail(&"save-2"), "", "a named row does not repeat its district and time below the label")
	check_eq(panel.get_row_label(&"autosave"), "Autosave", "the autosave row shows its label")
	var auto_detail := panel.get_row_detail(&"autosave")
	check_true(auto_detail.contains("Riverside"), "the autosave row shows the district")
	check_true(
		auto_detail.contains(SaveListPanel.format_time(1766072700)),
		"the autosave row shows the local save time"
	)
	# Every row still shows its district and time across the list: a named row through
	# its label (once), the autosave row through its label and detail line.
	check_true(panel.get_row_label(&"save-2").contains("Riverside"), "the named label carries the district")
	check_true(
		panel.get_row_label(&"save-2").contains("2026-12-18 14:05"),
		"the named label carries the save time"
	)

	var delete_button := panel.get_delete_button(&"save-2")
	check_true(delete_button != null, "the row has a Delete button")
	check_true(panel.get_load_button(&"save-2") != null, "the row has a Load button")
	if delete_button != null:
		delete_button.pressed.emit()
		check_true(panel.is_confirming(), "Delete asks first")
		check_true(fake.deleted.is_empty(), "nothing is deleted before the confirm press")
		check_eq(panel.get_slot_order(), [&"save-2", &"autosave"], "the row stays listed while asking")
		var confirm := panel.get_confirm_button()
		check_true(confirm != null, "the confirm button is shown")
		if confirm != null:
			confirm.pressed.emit()
			check_eq(fake.deleted, [&"save-2"], "confirming deletes the slot")
			check_eq(panel.get_slot_order(), [&"autosave"], "the list refreshes to list_slots()")
			check_false(panel.is_confirming(), "the confirm state clears")

	# The Autosave row shows no detail line while its delete-confirm row is up.
	var auto_delete := panel.get_delete_button(&"autosave")
	check_true(auto_delete != null, "the autosave row has a Delete button")
	if auto_delete != null:
		auto_delete.pressed.emit()
		check_eq(panel.get_pending_delete(), &"autosave", "the autosave row asks before deleting")
		check_eq(panel.get_row_detail(&"autosave"), "", "the autosave row shows no detail while asking")
		var cancel := panel.get_cancel_button()
		check_true(cancel != null, "the confirm row has a Cancel button")
		if cancel != null:
			cancel.pressed.emit()
		check_false(panel.is_confirming(), "Cancel clears the confirm state")
		check_true(
			panel.get_row_detail(&"autosave").contains("Riverside"),
			"Cancel restores the autosave detail line"
		)

	# Choosing Load with a clean session loads at once and closes the list.
	fake.dirty = false
	fake.loads.clear()
	var load_button := panel.get_load_button(&"autosave")
	check_true(load_button != null, "the remaining row has a Load button")
	if load_button != null:
		load_button.pressed.emit()
	check_eq(fake.loads, [&"autosave"], "Load loads that slot")
	check_false(modal.is_open(), "the list closes after loading")

	# Choosing Load with unsaved work asks first.
	fake.dirty = true
	fake.loads.clear()
	EventBus.action_requested.emit(&"open_game_menu", null)
	_press_modal(modal, &"load")
	var panel2 := hud.get_save_list_panel()
	check_true(panel2 != null, "the list reopens")
	if panel2 != null:
		var load2 := panel2.get_load_button(&"autosave")
		if load2 != null:
			load2.pressed.emit()
		check_eq(modal.get_modal_id(), &"confirm_discard", "Load asks before discarding unsaved changes")
		check_true(fake.loads.is_empty(), "nothing loads while the prompt is open")
		_press_modal(modal, &"discard")
		check_eq(fake.loads, [&"autosave"], "Don't save loads the chosen slot")
	_free_hud()


# --- title screen -----------------------------------------------------------


func test_title_screen_continue_and_load_are_hidden_with_no_saves_and_shown_with_one() -> void:
	_reset_core()
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var packed := load(TITLE_SCENE) as PackedScene
	check_true(packed != null, "TitleScreen.tscn loads")
	if packed == null:
		return

	var empty_fake := FakeSaveService.new()
	var title := packed.instantiate() as TitleScreen
	title.save_service_override = empty_fake
	root.add_child(title)
	var continue_empty := title.get_button(&"continue")
	var load_empty := title.get_button(&"load")
	check_true(continue_empty != null, "the title screen has a Continue button")
	check_true(load_empty != null, "the title screen has a Load… button")
	if continue_empty != null:
		check_false(continue_empty.visible, "Continue is hidden with no saves")
		check_eq(continue_empty.text, "Continue", "the button is named Continue")
	if load_empty != null:
		check_false(load_empty.visible, "Load… is hidden with no saves")
		check_eq(load_empty.text, "Load…", "the button is named Load…")
	title.free()

	var fake := FakeSaveService.new()
	fake.rows = [_row(&"autosave", "Autosave", "Riverside", 1766072700, true)]
	var title2 := packed.instantiate() as TitleScreen
	title2.save_service_override = fake
	root.add_child(title2)
	var continue_button := title2.get_button(&"continue")
	var load_button := title2.get_button(&"load")
	check_true(continue_button != null and continue_button.visible, "Continue is shown with one save")
	check_true(load_button != null and load_button.visible, "Load… is shown with one save")
	check_false(continue_button != null and continue_button.disabled, "Continue is not disabled")
	check_false(load_button != null and load_button.disabled, "Load… is not disabled")
	if continue_button != null:
		check_eq(continue_button.tooltip_text, "Autosave", "Continue's tooltip is the newest save label")
	title2.toggle_save_list()
	var panel := title2.get_save_list_panel()
	check_true(panel != null and panel.get_row_count() == 1, "Load… shows the same save list")
	if panel != null:
		check_eq(panel.get_slot_order(), [&"autosave"], "with the newest slot row")
	title2.free()

	LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", &"autosave")
	var taken := LaunchOptions.take()
	check_eq(int(taken.get("kind", -1)), LaunchOptions.Kind.LOAD, "LaunchOptions keeps the LOAD kind")
	check_eq(StringName(str(taken.get("slot", ""))), &"autosave", "LaunchOptions carries the chosen slot")
	LaunchOptions.reset()


# --- Main LOAD branch -------------------------------------------------------


func test_main_load_branch_uses_the_chosen_slot_and_posts_a_notice_on_failure() -> void:
	_reset_core()
	var slot := session_slot("ux11_load")
	var missing := session_slot("ux11_missing")
	SaveSlots.delete_slot(slot)
	SaveSlots.delete_slot(missing)
	check_eq(SaveService.save_slot(slot), OK, "a real save writes")
	var main := Main.new()
	_start_notices()
	main._apply_launch({"kind": LaunchOptions.Kind.LOAD, "slot": slot})
	check_eq(SaveService.get_current_slot(), slot, "Main's LOAD branch calls load_slot(slot)")
	check_true(_notices.is_empty(), "a successful load posts no failure notice")

	_notices.clear()
	main._apply_launch({"kind": LaunchOptions.Kind.LOAD, "slot": missing})
	check_eq(_notices.size(), 1, "a failed load posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 2, "the failure notice is an error")
		check_eq(
			str(_notices[0].get("text", "")),
			"No saved game could be loaded. Try another save or start a new game.",
			"the failure notice names the next step"
		)
	_stop_notices()
	main.free()
	SaveSlots.delete_slot(slot)
	_reset_core()


# --- Settings > Game Save (ISSUE-1) ----------------------------------------


func test_settings_save_writes_the_named_slot_and_posts_the_notice() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.current = &""
	var hud := _make_hud(fake)
	if hud == null:
		return
	var modal := hud.get_modal_host()
	_start_notices()

	# Clean district, no current slot: writes next_free_slot, not the autosave file.
	hud.get_flyout().action_requested.emit(SaveService.GAME_ACTION_SAVE)
	check_eq(fake.saves, [&"save-1"], "Settings > Game Save writes the next free named slot")
	check_false(fake.saves.has(SaveService.AUTOSAVE_SLOT), "Settings > Game Save never writes the autosave slot")
	check_true(fake.request_game_actions.is_empty(), "Settings > Game Save never calls request_game_action")
	check_eq(fake.autosave_writes, 0, "Settings > Game Save never calls save_to")
	check_eq(_notices.size(), 1, "Settings > Save posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 0, "the Settings save notice is info")
		check_eq(str(_notices[0].get("text", "")), "Saved to %s" % fake.label_for(&"save-1"), "Saved to <label>")
		check_ne(str(_notices[0].get("text", "")), "Game saved", "the legacy Game saved wording is gone")

	# Dirty district with a current named slot: writes that slot.
	_notices.clear()
	fake.dirty = true
	fake.current = &"save-1"
	hud.get_flyout().action_requested.emit(SaveService.GAME_ACTION_SAVE)
	check_eq(fake.saves, [&"save-1", &"save-1"], "a dirty Settings Save updates the current named slot")
	check_false(fake.dirty, "a successful save clears the dirty flag")
	check_eq(_notices.size(), 1, "a dirty Settings Save posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 0, "the dirty Settings save notice is info")
		check_eq(str(_notices[0].get("text", "")), "Saved to %s" % fake.label_for(&"save-1"), "the notice names the current slot label")
	check_false(modal.is_open(), "Settings > Save opens no modal")

	# Current slot is the autosave slot: picks next_free_slot instead.
	_notices.clear()
	fake.dirty = true
	fake.current = SaveService.AUTOSAVE_SLOT
	fake.saves.clear()
	hud.get_flyout().action_requested.emit(SaveService.GAME_ACTION_SAVE)
	check_eq(fake.saves, [&"save-2"], "Save from the autosave slot writes the next free named slot")
	check_false(fake.saves.has(SaveService.AUTOSAVE_SLOT), "the autosave slot stays untouched")
	check_eq(_notices.size(), 1, "Save from the autosave slot posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 0, "the autosave-to-named notice is info")

	# Failure: exact failure text, severity 2.
	_notices.clear()
	fake.dirty = true
	fake.current = &"save-1"
	fake.fail_save = true
	hud.get_flyout().action_requested.emit(SaveService.GAME_ACTION_SAVE)
	check_eq(_notices.size(), 1, "a failed Settings Save posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 2, "the failure notice is an error")
		check_eq(
			str(_notices[0].get("text", "")),
			"Could not save. Your previous save is unchanged.",
			"the failure notice uses the required words"
		)
	for notice in _notices:
		check_ne(str((notice as Dictionary).get("text", "")), "Game saved", "no notice says Game saved")
	check_true(fake.request_game_actions.is_empty(), "no Settings Save path calls request_game_action")
	_stop_notices()
	_free_hud()


# --- frozen action ids on the bus (ISSUE-2) ---------------------------------


func test_bus_load_runs_through_the_prompt() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.rows = [
		_row(&"save-2", "Riverside — 2026-12-18 14:05", "Riverside", 1766076300, false),
		_row(&"save-1", "Riverside — 2026-12-18 12:00", "Riverside", 1766068800, false),
	]
	fake.current = &"save-1"
	fake.dirty = true
	var hud := _make_hud(fake)
	if hud == null:
		return
	var modal := hud.get_modal_host()
	_start_notices()

	# Dirty: the prompt opens first and nothing loads while it waits.
	EventBus.action_requested.emit(&"load", null)
	check_true(modal.is_open(), "bus load asks when the district is dirty")
	check_eq(modal.get_modal_id(), &"confirm_discard", "bus load uses the shared prompt")
	check_true(fake.loads.is_empty(), "nothing loads while the prompt is open")
	check_true(hud.is_inside_tree(), "the district stays current")
	_press_modal(modal, &"cancel")
	check_false(modal.is_open(), "Cancel closes the prompt")
	check_true(fake.loads.is_empty(), "Cancel loads nothing")
	check_eq(fake.current, &"save-1", "Cancel keeps the district")

	# Don't save loads the newest slot.
	fake.dirty = true
	EventBus.action_requested.emit(&"load", null)
	_press_modal(modal, &"discard")
	check_eq(fake.loads, [&"save-2"], "Don't save loads the newest slot")
	check_eq(_notices.size(), 1, "a successful load posts one notice")
	if _notices.size() == 1:
		check_eq(str(_notices[0].get("text", "")), "Game loaded", "the load notice")

	# Save writes the current slot, then loads only on success.
	_notices.clear()
	fake.loads.clear()
	fake.saves.clear()
	fake.dirty = true
	fake.current = &"save-1"
	EventBus.action_requested.emit(&"load", null)
	_press_modal(modal, &"save")
	check_eq(fake.saves, [&"save-1"], "prompt Save writes the current slot")
	check_eq(fake.loads, [&"save-2"], "and then loads the newest slot")
	check_false(modal.is_open(), "a successful Save closes the prompt")

	# A failed Save does not load and keeps the prompt open.
	fake.loads.clear()
	fake.saves.clear()
	fake.dirty = true
	fake.fail_save = true
	fake.current = &"save-1"
	EventBus.action_requested.emit(&"load", null)
	_press_modal(modal, &"save")
	check_eq(fake.saves, [&"save-1"], "the failed Save still tried the current slot")
	check_true(fake.loads.is_empty(), "a failed Save does not load")
	check_true(modal.is_open(), "a failed Save keeps the district and the prompt")
	_press_modal(modal, &"cancel")
	_stop_notices()
	_free_hud()

	# Clean: the newest slot loads at once.
	_reset_core()
	var clean_fake := FakeSaveService.new()
	clean_fake.rows = [
		_row(&"save-2", "Riverside — 2026-12-18 14:05", "Riverside", 1766076300, false),
	]
	var hud2 := _make_hud(clean_fake)
	if hud2 == null:
		return
	_start_notices()
	EventBus.action_requested.emit(&"load", null)
	check_false(hud2.get_modal_host().is_open(), "a clean bus load opens no prompt")
	check_eq(clean_fake.loads, [&"save-2"], "a clean bus load loads the newest slot at once")

	# Empty list: the warning notice instead of a prompt.
	_notices.clear()
	var empty_fake := FakeSaveService.new()
	hud2.save_service_override = empty_fake
	EventBus.action_requested.emit(&"load", null)
	check_true(empty_fake.loads.is_empty(), "no slot loads when the list is empty")
	check_eq(_notices.size(), 1, "an empty list posts one notice")
	if _notices.size() == 1:
		check_eq(str(_notices[0].get("text", "")), "No saved games yet.", "the empty load warning")
		check_eq(int(_notices[0].get("severity", -1)), 1, "and it is a warning")
	_stop_notices()
	_free_hud()


func test_bus_save_and_save_as_write_named_slots() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.current = &""
	var hud := _make_hud(fake)
	if hud == null:
		return
	_start_notices()

	EventBus.action_requested.emit(&"save", null)
	check_eq(fake.saves, [&"save-1"], "bus save writes the next free named slot")
	check_false(fake.saves.has(SaveService.AUTOSAVE_SLOT), "bus save never writes the autosave slot")
	check_eq(_notices.size(), 1, "bus save posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 0, "the bus save notice is info")
		check_eq(str(_notices[0].get("text", "")), "Saved to %s" % fake.label_for(&"save-1"), "Saved to <label>")

	_notices.clear()
	fake.current = &"save-1"
	EventBus.action_requested.emit(&"save", null)
	check_eq(fake.saves, [&"save-1", &"save-1"], "bus save updates the current named slot")

	_notices.clear()
	EventBus.action_requested.emit(&"save_as", null)
	check_eq(fake.saves, [&"save-1", &"save-1", &"save-2"], "bus save_as writes the next free slot")
	check_eq(_notices.size(), 1, "bus save_as posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 0, "the bus save_as notice is info")
		check_eq(str(_notices[0].get("text", "")), "Saved to %s" % fake.label_for(&"save-2"), "save_as Saved to <label>")

	for notice in _notices:
		check_ne(str((notice as Dictionary).get("text", "")), "Game saved", "no bus save notice says Game saved")
	check_true(fake.request_game_actions.is_empty(), "the HUD answered the save ids, not SaveService.request_game_action")
	check_true(_save_service_on_bus(), "SaveService keeps its bus listener while the HUD is live")
	check_true(SaveService.player_actions_owned_by_hud, "the HUD owns the player save, load and quit ids while live")
	_stop_notices()
	_free_hud()
	check_true(_save_service_on_bus(), "freeing the HUD leaves SaveService on the bus")
	check_false(SaveService.player_actions_owned_by_hud, "freeing the HUD hands the bus ids back to SaveService")


func test_bus_quit_ids_run_through_the_prompt_and_headless_guard() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.dirty = true
	var hud := _make_hud(fake)
	if hud == null:
		return
	var modal := hud.get_modal_host()
	_start_toasts()
	for raw_id in [&"quit_menu", &"quit_desktop"]:
		var action_id := StringName(str(raw_id))
		fake.dirty = true
		EventBus.action_requested.emit(action_id, null)
		check_true(modal.is_open(), "bus %s asks when the district is dirty" % action_id)
		check_eq(modal.get_modal_id(), &"confirm_discard", "%s uses the shared prompt" % action_id)
		_press_modal(modal, &"cancel")
		check_false(modal.is_open(), "%s Cancel closes the prompt" % action_id)
		check_true(hud.is_inside_tree(), "%s Cancel keeps the district" % action_id)
		check_true(_toasts.is_empty(), "%s Cancel posts no quit toast" % action_id)

		fake.dirty = false
		EventBus.action_requested.emit(action_id, null)
		check_false(modal.is_open(), "a clean bus %s opens no prompt" % action_id)
		check_eq(
			_toasts,
			[HUDRoot.QUIT_HEADLESS_TEXT],
			"clean bus %s answers with the headless guard" % action_id
		)
		check_true(hud.is_inside_tree(), "clean bus %s does not quit the test runner" % action_id)
		_toasts.clear()
	_stop_toasts()
	_free_hud()


func test_bus_save_is_owned_by_hud_without_detaching_save_service() -> void:
	_reset_core()
	var slot := session_slot("ux11_bus_save")
	SaveSlots.delete_slot(slot)
	check_eq(SaveService.save_slot(slot), OK, "prepares a real named slot")
	SaveService.mark_clean()
	var autosave_path := SaveSlots.path_for(SaveService.AUTOSAVE_SLOT)
	var had_autosave := FileAccess.file_exists(autosave_path)
	var autosave_backup := FileAccess.get_file_as_bytes(autosave_path) if had_autosave else PackedByteArray()
	var autosave_time := FileAccess.get_modified_time(autosave_path) if had_autosave else 0

	var hud := _make_hud()
	if hud == null:
		SaveSlots.delete_slot(slot)
		return
	check_true(_save_service_on_bus(), "SaveService keeps its bus listener while the HUD is live")
	check_true(SaveService.player_actions_owned_by_hud, "the HUD owns the player save, load and quit ids")
	_start_notices()
	EventBus.action_requested.emit(&"save", null)
	check_eq(SaveService.get_current_slot(), slot, "bus save with the real autoload writes the current named slot")
	check_eq(_notices.size(), 1, "bus save posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 0, "the real bus save notice is info")
		var text := str(_notices[0].get("text", ""))
		check_true(text.begins_with("Saved to "), "the real bus save notice names a slot label")
		check_false(text.contains(String(slot)), "the notice never shows the internal slot id")
		check_ne(text, "Game saved", "the notice is not the legacy words")
	_stop_notices()
	_free_hud()
	check_true(_save_service_on_bus(), "SaveService keeps its bus listener after the HUD leaves")
	check_false(SaveService.player_actions_owned_by_hud, "freeing the HUD hands the bus ids back to SaveService")

	# A named-slot save never touches the autosave file.
	if had_autosave:
		check_eq(FileAccess.get_file_as_bytes(autosave_path), autosave_backup, "the autosave file is unchanged")
		check_eq(FileAccess.get_modified_time(autosave_path), autosave_time, "the autosave file time is unchanged")
	else:
		check_false(FileAccess.file_exists(autosave_path), "no autosave file is created")
	SaveService.delete_slot(slot)
	_reset_core()


# --- label fallback (ISSUE-4) and load failure text (ISSUE-5) ---------------


func test_label_fallback_never_shows_the_slot_id() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.hide_saved_rows = true
	fake.current = &""
	var hud := _make_hud(fake)
	if hud == null:
		return
	_start_notices()

	EventBus.action_requested.emit(&"save", null)
	check_eq(fake.saves, [&"save-1"], "the save wrote the named slot")
	check_eq(_notices.size(), 1, "the save posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 0, "the fallback notice is info")
		check_eq(str(_notices[0].get("text", "")), "Saved to your game", "an unlisted slot uses the plain fallback label")
		check_false(str(_notices[0].get("text", "")).contains("save-"), "the notice contains no internal slot id")

	# A matching row with an empty label uses the same fallback.
	_notices.clear()
	fake.hide_saved_rows = false
	fake.rows = [_row(&"save-9", "", "Riverside", 1766068800, false)]
	fake.current = &"save-9"
	hud.get_flyout().action_requested.emit(SaveService.GAME_ACTION_SAVE)
	check_eq(_notices.size(), 1, "the save posts one notice")
	if _notices.size() == 1:
		check_eq(str(_notices[0].get("text", "")), "Saved to your game", "a row with no label uses the plain fallback label")
		check_false(str(_notices[0].get("text", "")).contains("save-"), "the notice contains no internal slot id")

	# The autosave slot keeps its plain label.
	check_eq(hud._label_for_slot(SaveService.AUTOSAVE_SLOT), "Autosave", "the autosave slot label stays Autosave")
	_stop_notices()
	_free_hud()


func test_failed_row_delete_posts_an_error_notice() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.rows = [_row(&"save-1", "Riverside — 2026-12-18 12:00", "Riverside", 1766068800, false)]
	fake.fail_delete = true
	var hud := _make_hud(fake)
	if hud == null:
		return
	_start_notices()
	EventBus.action_requested.emit(&"open_game_menu", null)
	var modal := hud.get_modal_host()
	_press_modal(modal, &"load")
	var panel := hud.get_save_list_panel()
	check_true(panel != null, "the Load list is open")
	if panel != null:
		var delete_button := panel.get_delete_button(&"save-1")
		check_true(delete_button != null, "the row has a Delete button")
		if delete_button != null:
			delete_button.pressed.emit()
		var confirm := panel.get_confirm_button()
		check_true(confirm != null, "the confirm button is shown")
		if confirm != null:
			confirm.pressed.emit()
		check_eq(fake.deleted, [&"save-1"], "the failed delete was tried")
		check_eq(_notices.size(), 1, "a failed delete posts one notice")
		if _notices.size() == 1:
			check_eq(int(_notices[0].get("severity", -1)), 2, "the delete failure is an error")
			var text := str(_notices[0].get("text", ""))
			check_eq(text, HUDRoot.DELETE_FAILED_TEXT, "the delete failure posts the shared error text")
			check_true(text.contains("then try again"), "the delete failure names the next step")
		check_eq(panel.get_row_count(), 1, "the row stays listed after a failed delete")
	_stop_notices()
	_free_hud()

	# The title screen's Load… list posts the same error notice and keeps the row.
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var packed := load(TITLE_SCENE) as PackedScene
	check_true(packed != null, "TitleScreen.tscn loads")
	if packed == null:
		return
	var title_fake := FakeSaveService.new()
	title_fake.rows = [_row(&"save-1", "Riverside — 2026-12-18 12:00", "Riverside", 1766068800, false)]
	title_fake.fail_delete = true
	var title := packed.instantiate() as TitleScreen
	title.save_service_override = title_fake
	root.add_child(title)
	title.toggle_save_list()
	var title_panel := title.get_save_list_panel()
	check_true(title_panel != null and title_panel.get_row_count() == 1, "the title Load list shows the row")
	_start_notices()
	if title_panel != null:
		var title_delete := title_panel.get_delete_button(&"save-1")
		check_true(title_delete != null, "the title row has a Delete button")
		if title_delete != null:
			title_delete.pressed.emit()
		var title_confirm := title_panel.get_confirm_button()
		check_true(title_confirm != null, "the title confirm button is shown")
		if title_confirm != null:
			title_confirm.pressed.emit()
		check_eq(title_fake.deleted, [&"save-1"], "the title failed delete was tried")
		check_eq(_notices.size(), 1, "a failed title delete posts one notice")
		if _notices.size() == 1:
			check_eq(int(_notices[0].get("severity", -1)), 2, "the title delete failure is an error")
			check_eq(
				str(_notices[0].get("text", "")),
				HUDRoot.DELETE_FAILED_TEXT,
				"the title delete failure posts the shared error text"
			)
		check_eq(title_panel.get_row_count(), 1, "the title row stays listed after a failed delete")
	_stop_notices()
	title.free()


func test_load_failure_notice_names_the_next_step() -> void:
	_reset_core()
	var fake := FakeSaveService.new()
	fake.rows = [_row(&"save-1", "Riverside — 2026-12-18 12:00", "Riverside", 1766068800, false)]
	fake.fail_load = true
	var hud := _make_hud(fake)
	if hud == null:
		return
	var expected := "Could not load that save. Your district is unchanged. Try another save or start a new game."
	_start_notices()

	# Settings > Game / bus load failure (clean district loads at once and fails).
	EventBus.action_requested.emit(&"load", null)
	check_eq(fake.loads, [&"save-1"], "the load was tried")
	check_eq(_notices.size(), 1, "the failed load posts one notice")
	if _notices.size() == 1:
		check_eq(int(_notices[0].get("severity", -1)), 2, "the load failure is an error")
		check_eq(str(_notices[0].get("text", "")), expected, "the load failure names the next step")
		check_true(str(_notices[0].get("text", "")).contains("Try another save"), "the message says to try another save")

	# The Load list's row Load failure posts the same words.
	_notices.clear()
	fake.dirty = false
	EventBus.action_requested.emit(&"open_game_menu", null)
	var modal := hud.get_modal_host()
	_press_modal(modal, &"load")
	var panel := hud.get_save_list_panel()
	check_true(panel != null, "the Load list is open")
	if panel != null:
		var load_button := panel.get_load_button(&"save-1")
		check_true(load_button != null, "the row has a Load button")
		if load_button != null:
			load_button.pressed.emit()
		check_eq(fake.loads, [&"save-1", &"save-1"], "the row load was tried")
		check_eq(_notices.size(), 1, "the row load failure posts one notice")
		if _notices.size() == 1:
			check_eq(str(_notices[0].get("text", "")), expected, "the row load failure uses the same next-step text")
			check_eq(int(_notices[0].get("severity", -1)), 2, "the row load failure is an error")
	_stop_notices()
	_free_hud()


# --- helpers ----------------------------------------------------------------


func _reset_core() -> void:
	_free_hud()
	LaunchOptions.reset()
	SelectionService.clear_selection()
	SelectionService.clear_hover()
	CommandStack.clear()
	ToolService.deactivate()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameClock.reset(1)
	_grid_reset()
	SaveService.mark_clean()


func _grid_reset() -> void:
	GridManager.reset()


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
	_stop_notices()
	_stop_toasts()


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
	_notices.append(notice.duplicate())


func _start_notices() -> void:
	_notices.clear()
	if not EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.connect(_on_notice)


func _stop_notices() -> void:
	if EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.disconnect(_on_notice)


func _on_toast(_severity: int, message: String) -> void:
	_toasts.append(message)


func _start_toasts() -> void:
	_toasts.clear()
	if not EventBus.toast.is_connected(_on_toast):
		EventBus.toast.connect(_on_toast)


func _stop_toasts() -> void:
	if EventBus.toast.is_connected(_on_toast):
		EventBus.toast.disconnect(_on_toast)


func _save_service_on_bus() -> bool:
	for connection in EventBus.action_requested.get_connections():
		var callable: Callable = connection["callable"]
		if callable.get_object() == SaveService:
			return true
	return false
