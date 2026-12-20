extends "res://tests/TestCase.gd"
## UX0.1 usability seams (PLAN §3.1-§3.4): EventBus notices/settings, the ToastStack
## notice bridge, SaveService slots and autosave, GameSettings keys and palettes,
## the dirty seam, and the Main scenario fallback notice.

const TEST_TAG := "ux01"

const EXPECTED_PALETTE_KEYS: Array[StringName] = [
	&"residential", &"commercial", &"civic", &"park", &"ramp_low", &"ramp_mid", &"ramp_high",
]


class CountingCommand extends EditorCommand:
	func _init() -> void:
		super(&"ux01_probe", 0)

	func execute() -> bool:
		return true

	func undo() -> bool:
		return true


class ArmedProbeTool extends ToolBase:
	var armed := false

	func _init(p_armed: bool = false) -> void:
		tool_id = &"ux01_probe_tool"
		display_name = "Probe"
		armed = p_armed

	func is_armed() -> bool:
		return armed


class FakeScenarioService extends RefCounted:
	var started: Array[StringName] = []
	var sandboxes := 0

	func start_scenario(id: StringName) -> bool:
		started.append(id)
		return false

	func start_sandbox(_free: bool, _highlands: bool) -> void:
		sandboxes += 1
		var tree := Engine.get_main_loop() as SceneTree
		if tree == null:
			return
		var state := tree.root.get_node_or_null("GameState")
		if state != null:
			state.call("set_scenario", &"sandbox")
			state.call("set_mode", state.get("Mode").LANDSCAPE)

	func ensure_edge_avenue() -> void:
		pass


# --- EventBus -----------------------------------------------------------------


func test_eventbus_has_the_new_signals_with_frozen_signatures() -> void:
	check_true(EventBus.has_signal("notice_posted"), "notice_posted exists")
	check_true(EventBus.has_signal("setting_changed"), "setting_changed exists")

	var notice_args := _signal_args("notice_posted")
	check_eq(notice_args.size(), 1, "notice_posted takes one argument")
	if notice_args.size() == 1:
		check_eq(str(notice_args[0].get("name", "")), "notice", "notice_posted argument name")
		check_eq(int(notice_args[0].get("type", -1)), TYPE_DICTIONARY, "notice_posted argument is a Dictionary")

	var change_args := _signal_args("setting_changed")
	check_eq(change_args.size(), 2, "setting_changed takes two arguments")
	if change_args.size() == 2:
		check_eq(str(change_args[0].get("name", "")), "key", "setting_changed first argument name")
		check_eq(int(change_args[0].get("type", -1)), TYPE_STRING_NAME, "setting_changed key is a StringName")
		check_eq(str(change_args[1].get("name", "")), "value", "setting_changed second argument name")

	var received: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		received.append(notice)
	var on_change := func(key: StringName, value: Variant) -> void:
		received.append([key, value])
	EventBus.notice_posted.connect(on_notice)
	EventBus.setting_changed.connect(on_change)
	EventBus.notice_posted.emit({"text": "probe"})
	EventBus.setting_changed.emit(&"access/palette", &"standard")
	EventBus.notice_posted.disconnect(on_notice)
	EventBus.setting_changed.disconnect(on_change)
	check_eq(received.size(), 2, "both signals deliver their frozen argument types")


func test_notice_bridge_pushes_a_toast_with_the_right_severity() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "no tree root")
		return
	var stack := ToastStack.new()
	stack.size = Vector2(320, 400)
	root.add_child(stack)
	check_eq(stack.get_toast_count(), 0, "stack starts empty")

	EventBus.notice_posted.emit({"text": "Hello"})
	check_eq(stack.get_toast_count(), 1, "a notice becomes a toast")
	check_eq(stack.get_messages(), ["Hello"], "the notice text is shown")
	if stack.get_toast_count() == 1:
		check_eq(stack.get_cards()[0].severity, 0, "missing severity defaults to info")
		check_eq(stack.get_cards()[0].get_tone_color(), Tokens.BLUE_500, "info tone")

	EventBus.notice_posted.emit({"text": "Careful", "severity": 1})
	EventBus.notice_posted.emit({"text": "Broken", "severity": 2})
	check_eq(stack.get_toast_count(), 3, "three notices fit")
	check_eq(stack.get_messages(), ["Hello", "Careful", "Broken"], "notices keep their order")
	if stack.get_toast_count() == 3:
		check_eq(stack.get_cards()[1].severity, 1, "warning severity reaches the card")
		check_eq(stack.get_cards()[1].get_tone_color(), Tokens.GOLD_500, "warning tone")
		check_eq(stack.get_cards()[2].severity, 2, "error severity reaches the card")
		check_eq(stack.get_cards()[2].get_tone_color(), Tokens.RED_500, "error tone")

	# The existing toast signal still works beside the bridge.
	EventBus.toast.emit(1, "plain")
	check_eq(stack.get_messages(), ["Careful", "Broken", "plain"], "the oldest toast is dropped at the cap")
	stack.free()


# --- SaveService slots --------------------------------------------------------


func test_list_slots_returns_rows_newest_first_and_labels_autosave() -> void:
	var autosave_backup := _read_autosave_backup()
	var old_district := GameState.district_name
	var slot_old := _slot("list_old")
	var slot_new := _slot("list_new")
	_cleanup_slots([slot_old, slot_new])
	SaveSlots.delete_slot(SaveService.AUTOSAVE_SLOT)
	GameState.district_name = "UX01 District"

	check_eq(SaveService.save_slot(slot_old), OK, "the older slot writes")
	OS.delay_msec(1100)
	check_eq(SaveService.save_slot(slot_new), OK, "the newer slot writes")
	check_eq(SaveService.autosave(), OK, "the autosave slot writes")
	check_true(SaveService.has_any_save(), "has_any_save is true after a save")

	var rows := SaveService.list_slots()
	var old_row: Variant = _find_row(rows, slot_old)
	var new_row: Variant = _find_row(rows, slot_new)
	var auto_row: Variant = _find_row(rows, SaveService.AUTOSAVE_SLOT)
	check_true(old_row != null, "the older named slot is listed")
	check_true(new_row != null, "the newer named slot is listed")
	check_true(auto_row != null, "the autosave slot is listed")
	for row_name in ["old", "new", "autosave"]:
		var row: Variant = old_row if row_name == "old" else (new_row if row_name == "new" else auto_row)
		if row == null:
			continue
		var dictionary := row as Dictionary
		for key in ["slot", "label", "district", "modified_unix", "autosave"]:
			check_true(dictionary.has(key), "%s row has key %s" % [row_name, key])
		check_true(dictionary.get("slot") is StringName, "%s row slot is a StringName" % row_name)
		check_true(dictionary.get("label") is String, "%s row label is a String" % row_name)
		check_true(dictionary.get("district") is String, "%s row district is a String" % row_name)
		check_true(dictionary.get("modified_unix") is int, "%s row modified_unix is an int" % row_name)
		check_true(dictionary.get("autosave") is bool, "%s row autosave is a bool" % row_name)

	if old_row != null:
		check_eq(old_row.get("district"), "UX01 District", "the district header is read")
		check_false(bool(old_row.get("autosave", true)), "a named slot is not marked autosave")
		check_true(String(old_row.get("label", "")).contains("UX01 District"), "the label carries the district name")
		check_true(
			String(old_row.get("label", "")).ends_with(_local_save_time_text(int(old_row.get("modified_unix", 0)))),
			"the older label ends with the local save time"
		)
	if new_row != null:
		check_eq(new_row.get("district"), "UX01 District", "the newer row reads its header too")
		check_true(int(new_row.get("modified_unix", 0)) >= int(old_row.get("modified_unix", 0)) if old_row != null else false, "modified times are ordered")
		check_true(
			String(new_row.get("label", "")).trim_suffix(" (2)").ends_with(_local_save_time_text(int(new_row.get("modified_unix", 0)))),
			"the newer label ends with the local save time"
		)
	if auto_row != null:
		check_eq(auto_row.get("label"), "Autosave", "the autosave row label is Autosave")
		check_true(bool(auto_row.get("autosave", false)), "the autosave row is marked autosave")
		check_eq(auto_row.get("slot"), SaveService.AUTOSAVE_SLOT, "the autosave row slot is AUTOSAVE_SLOT")
	if old_row != null and new_row != null:
		check_true(rows.find(new_row) < rows.find(old_row), "newest row comes first")

	GameState.district_name = old_district
	_cleanup_slots([slot_old, slot_new])
	_restore_autosave(autosave_backup)


func test_next_free_slot_skips_used_names() -> void:
	var first := SaveService.next_free_slot()
	check_true(SaveSlots.is_valid_slot(first), "the first free name is a valid slot")
	check_true(String(first).begins_with("save-"), "next_free_slot uses the save-N pattern")
	check_false(FileAccess.file_exists(SaveSlots.path_for(first)), "the first free slot has no file")
	check_eq(SaveService.save_slot(first), OK, "the first free slot writes")

	var second := SaveService.next_free_slot()
	check_ne(second, first, "the used name is skipped")
	check_true(SaveSlots.is_valid_slot(second), "the second free name is valid")
	check_false(FileAccess.file_exists(SaveSlots.path_for(second)), "the second free slot has no file")
	check_eq(SaveService.save_slot(second), OK, "the second free slot writes")

	var third := SaveService.next_free_slot()
	check_ne(third, first, "the third name skips the first")
	check_ne(third, second, "the third name skips the second")
	check_false(FileAccess.file_exists(SaveSlots.path_for(third)), "the third free slot has no file")

	_cleanup_slots([first, second])


func test_save_as_action_writes_a_new_slot() -> void:
	var expected := SaveService.next_free_slot()
	var events: Array = []
	var record := func(ok: bool) -> void:
		events.append(ok)
	EventBus.save_completed.connect(record)
	EventBus.action_requested.emit(&"save_as", null)
	EventBus.save_completed.disconnect(record)

	check_eq(events, [true], "save_as emits save_completed(true) once")
	check_true(FileAccess.file_exists(SaveSlots.path_for(expected)), "save_as wrote the next free slot")
	check_eq(SaveService.get_current_slot(), expected, "the new slot becomes the current slot")
	var after := SaveService.next_free_slot()
	check_ne(after, expected, "save_as used the free name")

	_cleanup_slots([expected])


func test_delete_slot_removes_the_file() -> void:
	var slot := _slot("delete")
	_cleanup_slots([slot])
	check_eq(SaveService.save_slot(slot), OK, "the slot writes before the delete")
	var path := SaveSlots.path_for(slot)
	check_true(FileAccess.file_exists(path), "the file exists before delete")
	check_eq(SaveService.delete_slot(slot), OK, "delete_slot removes it")
	check_false(FileAccess.file_exists(path), "the file is gone")
	check_eq(SaveService.delete_slot(slot), ERR_FILE_NOT_FOUND, "deleting a missing slot reports not found")
	check_eq(SaveService.delete_slot(&""), ERR_INVALID_PARAMETER, "an invalid slot name is refused")
	check_eq(SaveService.delete_slot(&"../escape"), ERR_INVALID_PARAMETER, "a traversal is refused")


func test_get_current_slot_follows_save_and_load() -> void:
	var slot_a := _slot("cur_a")
	var slot_b := _slot("cur_b")
	_cleanup_slots([slot_a, slot_b])

	check_eq(SaveService.save_slot(slot_a), OK, "slot A writes")
	check_eq(SaveService.get_current_slot(), slot_a, "current slot follows save_slot(A)")
	check_eq(SaveService.save_slot(slot_b), OK, "slot B writes")
	check_eq(SaveService.get_current_slot(), slot_b, "current slot follows save_slot(B)")
	check_eq(SaveService.load_slot(slot_a), OK, "slot A loads")
	check_eq(SaveService.get_current_slot(), slot_a, "current slot follows load_slot(A)")
	check_eq(SaveService.delete_slot(slot_a), OK, "deleting the current slot")
	check_eq(SaveService.get_current_slot(), &"", "deleting the current slot clears it")

	# ISSUE-1: autosave never changes the current slot.
	var autosave_backup := _read_autosave_backup()
	check_eq(SaveService.autosave(), OK, "an autosave writes from a new game")
	check_eq(SaveService.get_current_slot(), &"", "an autosave leaves a new game's current slot empty")
	check_eq(SaveService.save_slot(slot_b), OK, "slot B writes again before the autosave")
	check_eq(SaveService.get_current_slot(), slot_b, "the current slot is slot B again")
	check_eq(SaveService.autosave(), OK, "an autosave writes after a named save")
	check_eq(SaveService.get_current_slot(), slot_b, "an autosave keeps the named current slot")
	check_eq(SaveService.delete_slot(slot_b), OK, "slot B deletes after the autosave")
	check_eq(SaveService.get_current_slot(), &"", "deleting the current slot clears it after an autosave")

	check_eq(SaveService.save_to(SaveService.DEFAULT_PATH), OK, "save_to(default) writes the autosave file")
	check_eq(SaveService.get_current_slot(), SaveService.AUTOSAVE_SLOT, "save_to(default) sets the current slot to autosave")
	check_eq(SaveService.AUTOSAVE_SLOT, SaveSlots.DEFAULT_SLOT, "AUTOSAVE_SLOT equals SaveSlots.DEFAULT_SLOT")
	check_eq(SaveService.load_from(SaveService.DEFAULT_PATH), OK, "load_from(default) reads it back")
	check_eq(SaveService.get_current_slot(), SaveService.AUTOSAVE_SLOT, "load_from(default) sets the current slot to autosave")
	_restore_autosave(autosave_backup)


func test_is_dirty_turns_true_on_commit_and_false_after_save_or_load() -> void:
	CommandStack.clear()
	SaveService.mark_clean()
	check_false(SaveService.is_dirty(), "mark_clean makes the session clean")
	check_true(CommandStack.commit(CountingCommand.new()), "a command commits")
	check_true(SaveService.is_dirty(), "the first committed command makes the session dirty")

	var slot := _slot("dirty")
	_cleanup_slots([slot])
	check_eq(SaveService.save_slot(slot), OK, "a save writes")
	check_false(SaveService.is_dirty(), "a successful save clears the dirty flag")
	check_true(CommandStack.commit(CountingCommand.new()), "another command commits")
	check_true(SaveService.is_dirty(), "a later command makes the session dirty again")
	check_eq(SaveService.load_slot(slot), OK, "the slot loads")
	check_false(SaveService.is_dirty(), "a successful load clears the dirty flag")

	CommandStack.clear()
	SaveService.mark_clean()
	SaveService.delete_slot(slot)


# --- autosave -----------------------------------------------------------------


func test_autosave_hook_writes_only_when_dirty_playing_and_unarmed() -> void:
	var autosave_backup := _read_autosave_backup()
	var old_minutes := SaveService.autosave_minutes
	var old_play_state := GameState.play_state
	SaveSlots.delete_slot(SaveService.AUTOSAVE_SLOT)
	ToolService.deactivate()
	CommandStack.clear()
	SaveService.mark_clean()
	SaveService.autosave_minutes = 2
	GameState.play_state = GameState.PlayState.PLAYING
	var keep_slot := _slot("autosave_keep")
	_cleanup_slots([keep_slot])

	# Not dirty: the full interval does nothing.
	SaveService.autosave_tick(120.0)
	check_false(FileAccess.file_exists(SaveService.DEFAULT_PATH), "a clean session never autosaves")

	# ISSUE-1: a named save before the autosave stays the current slot.
	check_eq(SaveService.save_slot(keep_slot), OK, "a named slot writes before the autosave")
	check_eq(SaveService.get_current_slot(), keep_slot, "the named slot is current before the autosave")

	var notices: Array = []
	var saves: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		notices.append(notice.duplicate())
	var on_save := func(ok: bool) -> void:
		saves.append(ok)
	EventBus.notice_posted.connect(on_notice)
	EventBus.save_completed.connect(on_save)

	check_true(CommandStack.commit(CountingCommand.new()), "an edit marks the session dirty")
	SaveService.autosave_tick(119.0)
	check_false(FileAccess.file_exists(SaveService.DEFAULT_PATH), "one second short of 2 minutes does not autosave")

	# Not PLAYING: the tick is skipped and the count restarts.
	GameState.play_state = GameState.PlayState.MODAL
	SaveService.autosave_tick(120.0)
	check_false(FileAccess.file_exists(SaveService.DEFAULT_PATH), "a modal state never autosaves")
	GameState.play_state = GameState.PlayState.PLAYING

	# An armed tool skips ticks and keeps the time already counted.
	var tool := ArmedProbeTool.new(true)
	var root := get_tree_root()
	if root != null:
		root.add_child(tool)
	ToolService.activate_tool(tool)
	SaveService.autosave_tick(120.0)
	check_false(FileAccess.file_exists(SaveService.DEFAULT_PATH), "an armed tool skips the autosave tick")
	check_true(notices.is_empty(), "no notice while the tool is armed")

	tool.armed = false
	SaveService.autosave_tick(60.0)
	check_false(FileAccess.file_exists(SaveService.DEFAULT_PATH), "60 s is not enough yet")
	tool.armed = true
	SaveService.autosave_tick(60.0)
	check_false(FileAccess.file_exists(SaveService.DEFAULT_PATH), "an armed tick is skipped, not counted")
	tool.armed = false
	SaveService.autosave_tick(60.0)
	check_true(FileAccess.file_exists(SaveService.DEFAULT_PATH), "the accumulated 120 s triggers the autosave")
	check_true(SaveService.is_dirty(), "autosave does not clear the dirty flag")
	check_eq(notices.size(), 1, "a successful autosave posts one notice")
	if notices.size() == 1:
		check_eq(str(notices[0].get("text", "")), "Autosaved", "the notice text is Autosaved")
		check_eq(int(notices[0].get("severity", -1)), 0, "the notice is info")
	check_eq(saves, [true], "autosave emits save_completed(true)")
	check_eq(SaveService.get_current_slot(), keep_slot, "autosave keeps the named current slot")

	# Any positive minute value works: 1 minute writes at 60 s.
	ToolService.deactivate()
	SaveSlots.delete_slot(SaveService.AUTOSAVE_SLOT)
	SaveService.autosave_minutes = 1
	SaveService.autosave_tick(59.0)
	check_false(FileAccess.file_exists(SaveService.DEFAULT_PATH), "59 s does not autosave at 1 minute")
	SaveService.autosave_tick(1.0)
	check_true(FileAccess.file_exists(SaveService.DEFAULT_PATH), "60 s autosaves at 1 minute")

	EventBus.notice_posted.disconnect(on_notice)
	EventBus.save_completed.disconnect(on_save)
	if is_instance_valid(tool):
		tool.free()
	ToolService.deactivate()
	CommandStack.clear()
	SaveService.mark_clean()
	SaveService.autosave_minutes = old_minutes
	GameState.play_state = old_play_state
	_cleanup_slots([keep_slot])
	_restore_autosave(autosave_backup)


func test_autosave_off_never_writes() -> void:
	var autosave_backup := _read_autosave_backup()
	var old_minutes := SaveService.autosave_minutes
	var old_play_state := GameState.play_state
	SaveSlots.delete_slot(SaveService.AUTOSAVE_SLOT)
	ToolService.deactivate()
	CommandStack.clear()
	SaveService.mark_clean()
	SaveService.autosave_minutes = 0
	GameState.play_state = GameState.PlayState.PLAYING
	check_true(CommandStack.commit(CountingCommand.new()), "an edit marks the session dirty")

	var notices: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		notices.append(notice.duplicate())
	EventBus.notice_posted.connect(on_notice)
	SaveService.autosave_tick(600.0)
	SaveService.autosave_tick(600.0)
	EventBus.notice_posted.disconnect(on_notice)

	check_false(FileAccess.file_exists(SaveService.DEFAULT_PATH), "autosave_minutes = 0 never writes")
	check_true(notices.is_empty(), "autosave_minutes = 0 posts no notice")
	check_true(SaveService.is_dirty(), "the edit stays dirty")

	CommandStack.clear()
	SaveService.mark_clean()
	SaveService.autosave_minutes = old_minutes
	GameState.play_state = old_play_state
	_restore_autosave(autosave_backup)


# --- GameSettings -------------------------------------------------------------


func test_settings_keys_round_trip_reject_and_emit() -> void:
	var path := session_dir("ux01_settings") + "/settings.cfg"
	_prepare_settings_file(path)
	var old_save_minutes := SaveService.autosave_minutes
	var emitted: Array = []
	var on_change := func(key: StringName, value: Variant) -> void:
		emitted.append([key, value])
	EventBus.setting_changed.connect(on_change)

	var settings := GameSettings.new()
	settings.settings_path = path
	check_eq(settings.load_settings(), OK, "a missing settings file loads with defaults")
	check_eq(emitted.size(), GameSettings.FROZEN_KEYS.size(), "load emits setting_changed once per key")
	for key in GameSettings.FROZEN_KEYS:
		check_eq(_count_key(emitted, key), 1, "load emits setting_changed once for %s" % String(key))
	check_eq(settings.get_value(&"controls/edge_pan"), true, "default edge_pan")
	check_eq(settings.get_value(&"controls/pan_speed"), 100, "default pan_speed")
	check_eq(settings.get_value(&"controls/zoom_speed"), 100, "default zoom_speed")
	check_eq(settings.get_value(&"controls/invert_orbit"), false, "default invert_orbit")
	check_eq(settings.get_value(&"game/autosave_minutes"), 5, "default autosave_minutes")
	check_eq(settings.get_value(&"game/show_tips"), true, "default show_tips")
	check_eq(settings.get_value(&"game/tips_seen"), PackedStringArray(), "default tips_seen")
	check_eq(settings.get_value(&"access/palette"), &"standard", "default palette")
	check_eq(SaveService.autosave_minutes, 5, "load pushes autosave_minutes into SaveService")
	emitted.clear()

	var changes := {
		&"controls/edge_pan": false,
		&"controls/pan_speed": 150,
		&"controls/zoom_speed": 50,
		&"controls/invert_orbit": true,
		&"game/autosave_minutes": 2,
		&"game/show_tips": false,
		&"game/tips_seen": PackedStringArray(["planner:draw_area", "start:plan"]),
		&"access/palette": &"deuteranopia",
	}
	for key in GameSettings.FROZEN_KEYS:
		emitted.clear()
		var want: Variant = changes[key]
		check_true(settings.set_value(key, want), "set_value accepts %s" % String(key))
		check_eq(settings.get_value(key), want, "%s returns the stored value" % String(key))
		check_eq(emitted.size(), 1, "%s emits setting_changed once" % String(key))
		if emitted.size() == 1:
			check_eq(StringName(str(emitted[0][0])), key, "%s emit carries the key" % String(key))
			check_eq(emitted[0][1], want, "%s emit carries the value" % String(key))
	check_eq(SaveService.autosave_minutes, 2, "set_value pushes autosave_minutes into SaveService")

	emitted.clear()
	var bad_cases: Array = [
		[&"controls/edge_pan", 1],
		[&"controls/pan_speed", 80],
		[&"controls/pan_speed", "100"],
		[&"controls/zoom_speed", 0],
		[&"controls/invert_orbit", "yes"],
		[&"game/autosave_minutes", 3],
		[&"game/autosave_minutes", 1],
		[&"game/show_tips", 0],
		[&"game/tips_seen", "start:plan"],
		[&"access/palette", &"rainbow"],
		[&"access/palette", 3],
		[&"unknown/key", true],
	]
	for case in bad_cases:
		var key_name: StringName = case[0]
		var before: Variant = settings.get_value(key_name)
		check_false(
			settings.set_value(key_name, case[1]),
			"set_value rejects %s=%s" % [String(key_name), str(case[1])]
		)
		check_eq(settings.get_value(key_name), before, "a rejected value keeps %s unchanged" % String(key_name))
	check_true(emitted.is_empty(), "a rejected value emits nothing")
	check_eq(SaveService.autosave_minutes, 2, "a rejected autosave interval leaves SaveService unchanged")

	settings.free()
	var restored := GameSettings.new()
	restored.settings_path = path
	emitted.clear()
	check_eq(restored.load_settings(), OK, "the settings file reads back")
	check_eq(emitted.size(), GameSettings.FROZEN_KEYS.size(), "reload emits every key once")
	for key in GameSettings.FROZEN_KEYS:
		check_eq(restored.get_value(key), changes[key], "%s survives settings.cfg" % String(key))
	check_eq(SaveService.autosave_minutes, 2, "reload pushes the stored autosave interval")

	var config := ConfigFile.new()
	check_eq(config.load(path), OK, "the settings file is valid ConfigFile")
	check_eq(config.get_value("controls", "edge_pan", null), false, "[controls] edge_pan is stored")
	check_eq(config.get_value("game", "autosave_minutes", -1), 2, "[game] autosave_minutes is stored")
	check_eq(String(config.get_value("access", "palette", "")), "deuteranopia", "[access] palette is stored")

	config.set_value("music", "volume", 0.42)
	check_eq(config.save(path), OK, "an unrelated section is added")
	check_true(restored.set_value(&"controls/pan_speed", 200), "a later change saves")
	var after := ConfigFile.new()
	check_eq(after.load(path), OK, "the merged settings file loads")
	check_almost(float(after.get_value("music", "volume", 0.0)), 0.42, 0.001, "unrelated section survives")

	EventBus.setting_changed.disconnect(on_change)
	SaveService.autosave_minutes = old_save_minutes
	restored.free()
	_remove_settings_file(path)


func test_reset_tips_works() -> void:
	var path := session_dir("ux01_settings") + "/tips.cfg"
	_prepare_settings_file(path)
	var emitted: Array = []
	var on_change := func(key: StringName, value: Variant) -> void:
		emitted.append([key, value])
	var settings := GameSettings.new()
	settings.settings_path = path
	settings.load_settings()
	check_true(settings.set_value(&"game/show_tips", false), "tips can be turned off")
	check_true(settings.set_value(&"game/tips_seen", PackedStringArray(["planner:draw_area", "start:plan"])), "tips can be marked seen")

	emitted.clear()
	EventBus.setting_changed.connect(on_change)
	settings.reset_tips()
	EventBus.setting_changed.disconnect(on_change)
	check_eq(settings.get_value(&"game/show_tips"), true, "reset_tips turns tips on")
	check_eq(settings.get_value(&"game/tips_seen"), PackedStringArray(), "reset_tips clears the seen ids")
	check_eq(_count_key(emitted, &"game/show_tips"), 1, "reset_tips emits show_tips")
	check_eq(_count_key(emitted, &"game/tips_seen"), 1, "reset_tips emits tips_seen")
	settings.free()

	var restored := GameSettings.new()
	restored.settings_path = path
	restored.load_settings()
	check_eq(restored.get_value(&"game/show_tips"), true, "reset tips survive a reload")
	check_eq(restored.get_value(&"game/tips_seen"), PackedStringArray(), "cleared seen ids survive a reload")
	restored.free()
	_remove_settings_file(path)


func test_palette_colors_returns_all_seven_keys_for_all_four_palettes() -> void:
	var palettes: Array[StringName] = [&"standard", &"deuteranopia", &"protanopia", &"tritanopia"]
	var standard := GameSettings.palette_colors(&"standard")
	check_eq(standard.size(), 7, "the standard palette has seven keys")
	check_eq(standard.get(&"residential"), Color("a9c6e8"), "standard residential from WorldRead.ZONE_COLORS")
	check_eq(standard.get(&"commercial"), Color("e8d3a0"), "standard commercial from WorldRead.ZONE_COLORS")
	check_eq(standard.get(&"civic"), Color("c9d4e0"), "standard civic from WorldRead.ZONE_COLORS")
	check_eq(standard.get(&"park"), Color("b7dcb9"), "standard park from WorldRead.ZONE_COLORS")
	check_eq(standard.get(&"ramp_low"), Color("3fae6b"), "standard ramp_low from UtilityOverlay.COLOR_OK")
	check_eq(standard.get(&"ramp_mid"), Color("e0a32e"), "standard ramp_mid from UtilityOverlay.COLOR_STRAINED")
	check_eq(standard.get(&"ramp_high"), Color("d1495b"), "standard ramp_high from UtilityOverlay.COLOR_OUT")

	for palette in palettes:
		var colors := GameSettings.palette_colors(palette)
		check_eq(colors.size(), 7, "%s has seven keys" % String(palette))
		var distinct: Array[Color] = []
		for key in EXPECTED_PALETTE_KEYS:
			check_true(colors.has(key), "%s has key %s" % [String(palette), String(key)])
			var value: Variant = colors.get(key)
			check_true(value is Color, "%s.%s is a Color" % [String(palette), String(key)])
			if value is Color:
				if not distinct.has(value):
					distinct.append(value)
		check_eq(distinct.size(), 7, "%s keeps all seven colours distinct" % String(palette))

	for palette in [&"deuteranopia", &"protanopia", &"tritanopia"]:
		var colors := GameSettings.palette_colors(palette)
		for key in EXPECTED_PALETTE_KEYS:
			check_ne(colors.get(key), standard.get(key), "%s differs from standard at %s" % [String(palette), String(key)])


# --- Main scenario fallback ---------------------------------------------------


func test_scenario_load_failure_posts_a_warning_notice() -> void:
	var previous_scenarios: Object = ServiceLocator.get_service(&"scenarios")
	var fake := FakeScenarioService.new()
	ServiceLocator.register(&"scenarios", fake)
	var old_scenario := GameState.scenario_id
	var old_mode := GameState.mode

	var notices: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		notices.append(notice.duplicate())
	EventBus.notice_posted.connect(on_notice)
	var main := Main.new()
	main._apply_launch({"kind": LaunchOptions.Kind.SCENARIO, "scenario_id": &"missing_scenario"})
	EventBus.notice_posted.disconnect(on_notice)
	main.free()

	check_eq(fake.started.size(), 1, "start_scenario was asked once")
	check_eq(fake.sandboxes, 1, "the sandbox fallback opened")
	check_eq(notices.size(), 1, "one fallback notice is posted")
	if notices.size() == 1:
		check_eq(
			str(notices[0].get("text", "")),
			"That scenario could not be loaded, so a sandbox opened instead.",
			"the fallback notice text"
		)
		check_eq(int(notices[0].get("severity", -1)), 1, "the fallback notice is a warning")

	ServiceLocator.unregister(&"scenarios", fake)
	if previous_scenarios != null:
		ServiceLocator.register(&"scenarios", previous_scenarios)
	GameState.set_scenario(old_scenario)
	GameState.set_mode(old_mode)
	CommandStack.clear()
	SaveService.mark_clean()


# --- helpers ------------------------------------------------------------------


func _signal_args(signal_name: String) -> Array:
	for entry in EventBus.get_signal_list():
		if str(entry.get("name", "")) == signal_name:
			var args: Variant = entry.get("args", [])
			if args is Array:
				return args as Array
	return []


func _slot(tag: String) -> StringName:
	return session_slot("%s_%s" % [TEST_TAG, tag])


func _find_row(rows: Array[Dictionary], slot: StringName) -> Variant:
	for row in rows:
		if StringName(str(row.get("slot", ""))) == slot:
			return row
	return null


func _cleanup_slots(slots: Array) -> void:
	for raw in slots:
		SaveSlots.delete_slot(StringName(str(raw)))


func _read_autosave_backup() -> Dictionary:
	var path := SaveSlots.path_for(SaveService.AUTOSAVE_SLOT)
	var exists := FileAccess.file_exists(path)
	var bytes := FileAccess.get_file_as_bytes(path) if exists else PackedByteArray()
	return {"exists": exists, "bytes": bytes}


func _restore_autosave(backup: Dictionary) -> void:
	var path := SaveSlots.path_for(SaveService.AUTOSAVE_SLOT)
	if bool(backup.get("exists", false)):
		SaveSlots.ensure_parent(path)
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_buffer(backup.get("bytes", PackedByteArray()))
			file.close()
	else:
		SaveSlots.delete_slot(SaveService.AUTOSAVE_SLOT)


func _local_save_time_text(unix: int) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var text := Time.get_datetime_string_from_unix_time(unix + bias * 60, true)
	return text.substr(0, 16) if text.length() >= 16 else text


func _count_key(events: Array, key: StringName) -> int:
	var count := 0
	for event in events:
		if StringName(str(event[0])) == key:
			count += 1
	return count


func _prepare_settings_file(path: String) -> void:
	var directory := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	_remove_settings_file(path)


func _remove_settings_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
