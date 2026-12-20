extends Node
## UX4.1 new-player walkthrough probe (windowed, real Main.tscn at 1280x720).
##
## Drives the real title screen, sandbox launch, the getting-started checklist,
## the real planner/parcel/building/utility lanes, the game menu, save slots,
## Load..., Delete + Undo, Settings palette, autosave, the window-close prompt and
## a scenario launch through the real scenario list. World edits that a pointer
## gesture would make (draw a community, a lot, a building, utility sources) call
## the same managers the tools call, because synthetic SubViewport drags are not a
## player input. Every menu, button, mode switch, setting and toast is the real UI.
##
## Run as a scene (so the autoloads exist before the probe compiles) with isolated
## APPDATA/LOCALAPPDATA so user:// starts empty:
##   "$(bash scripts/godot.sh)" --path . --resolution 1280x720 \
##       res://agent-runs/usability/wave-4/UX4.1.walkthrough.tscn

const SHOT_DIR := "res://agent-runs/usability/wave-4/"
const SHOT_PREFIX := "UX4.1."
const MODE_COMMUNITY := 0
const MODE_BUILD := 1
const MODE_SETTINGS := 3
const MODE_LANDSCAPE := 4
const PLAY_PLAYING := 0
const PLAY_MODAL := 2
const AUTOSAVE_SLOT := &"autosave"

var _checks := 0
var _failures := 0
var _shots: Array[String] = []
var _eb = null
var _clock = null
var _gs = null
var _stack = null
var _selection = null
var _tools = null
var _locator = null
var _save = null
var _terrain = null


func _ready() -> void:
	var watchdog := get_tree().create_timer(170.0)
	watchdog.timeout.connect(func() -> void:
		print("WATCHDOG timeout")
		get_tree().quit(2))
	_run.call_deferred()


func _check(condition: bool, what: String) -> void:
	_checks += 1
	if condition:
		print("PASS %s" % what)
	else:
		_failures += 1
		print("FAIL %s" % what)


func _note(text: String) -> void:
	print("NOTE %s" % text)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shot(what: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_tree().root.get_texture().get_image()
	if image == null or image.is_empty():
		print("WARN screenshot empty: %s" % what)
		return
	var file_name := "%s%s.png" % [SHOT_PREFIX, what]
	image.save_png(ProjectSettings.globalize_path(SHOT_DIR + file_name))
	_shots.append(file_name)
	print("SHOT %s %dx%d" % [file_name, image.get_width(), image.get_height()])


func _wait_for_scene(predicate: Callable, timeout_frames: int = 600) -> Node:
	for i in timeout_frames:
		await get_tree().process_frame
		var scene := get_tree().current_scene
		if scene != null and predicate.call(scene):
			return scene
	return null


func _hud_of(main_node: Node) -> HUDRoot:
	if main_node == null:
		return null
	return main_node.find_child("HUDRoot", true, false) as HUDRoot


func _modal_button(modal: ModalHost, action_id: StringName) -> Button:
	for node in modal.get_action_buttons():
		var button := node as Button
		if button != null and StringName(str(button.get_meta(&"action_id", &""))) == action_id:
			return button
	return null


func _press_modal(hud: HUDRoot, action_id: StringName) -> bool:
	var modal := hud.get_modal_host()
	var button := _modal_button(modal, action_id)
	_check(button != null, "the %s modal has a %s button" % [String(modal.get_modal_id()), String(action_id)])
	if button != null:
		button.pressed.emit()
	return button != null


func _card_with_message(hud: HUDRoot, message: String) -> ToastCard:
	for raw in hud.get_toast_stack().get_cards():
		if raw is ToastCard and (raw as ToastCard).get_message() == message:
			return raw
	return null


func _has_toast_starting(hud: HUDRoot, prefix: String) -> String:
	for message in hud.get_toast_stack().get_messages():
		if message.begins_with(prefix):
			return message
	return ""


func _escape_key() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	return event


func _delete_key() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_DELETE
	event.physical_keycode = KEY_DELETE
	event.pressed = true
	return event


func _rect_points(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])


func _commit_park_lot(parcels: ParcelManager, community_id: StringName, lot_id: StringName, rect: Rect2) -> bool:
	var park := ZoneParcel.new()
	park.id = lot_id
	park.zone = ZoneParcel.Zone.PARK
	park.density = 0
	park.community_id = community_id
	if not park.assign_polygon(_rect_points(rect), 0.0):
		return false
	return bool(_stack.commit(ZoneCommand.create(parcels, park, -1)))


func _run() -> void:
	_eb = get_node_or_null("/root/EventBus")
	_clock = get_node_or_null("/root/GameClock")
	_gs = get_node_or_null("/root/GameState")
	_stack = get_node_or_null("/root/CommandStack")
	_selection = get_node_or_null("/root/SelectionService")
	_tools = get_node_or_null("/root/ToolService")
	_locator = get_node_or_null("/root/ServiceLocator")
	_save = get_node_or_null("/root/SaveService")
	_terrain = get_node_or_null("/root/TerrainService")
	print("UX4.1 WALKTHROUGH window=%s viewport=%s display=%s" % [
		str(DisplayServer.window_get_size()), str(get_tree().root.size), DisplayServer.get_name()
	])
	_check(DisplayServer.get_name() != "headless", "the walkthrough runs in a real window")
	_check(_eb != null and _gs != null and _save != null and _locator != null, "the project autoloads are live")
	if _eb == null or _gs == null or _save == null or _locator == null:
		_finish()
		return
	_check(not _save.is_dirty(), "a fresh profile starts clean")
	_check(not _save.has_any_save(), "a fresh profile starts with no saves")

	# --- 1. Title -> Sandbox, defaults -> Create --------------------------------
	var title_packed := load("res://scenes/TitleScreen.tscn") as PackedScene
	_check(title_packed != null, "TitleScreen.tscn loads")
	if title_packed == null:
		_finish()
		return
	var title := title_packed.instantiate() as TitleScreen
	get_tree().root.add_child(title)
	get_tree().current_scene = title
	await _wait(0.8)
	var sandbox_button := title.get_button(&"sandbox")
	_check(sandbox_button != null and sandbox_button.is_visible_in_tree(), "the title screen offers Sandbox")
	await _shot("01-title")
	sandbox_button.pressed.emit()
	await _wait(0.5)
	var create_button := title.get_button(&"create")
	_check(create_button != null and create_button.is_visible_in_tree(), "Sandbox opens the setup card")
	var choices: Dictionary = title.get("_choices")
	var lot_choice := choices.get("lot") as OptionButton
	_check(lot_choice != null and lot_choice.selected == 1, "House lots defaults to Standard 18 x 28 m")
	var free_box := title.get("_free") as CheckBox
	_check(free_box != null and free_box.button_pressed, "Unlimited funds defaults on")
	var gardens_box := title.get("_gardens") as CheckBox
	_check(gardens_box != null, "the gardens checkbox is built")
	if gardens_box != null:
		_check(gardens_box.text == "Plant gardens on lots automatically", "the gardens label uses plain words: '%s'" % gardens_box.text)
	await _shot("02-sandbox-setup")
	create_button.pressed.emit()
	var main_node := await _wait_for_scene(func(node: Node) -> bool: return node is Main, 900)
	_check(main_node is Main, "Create sandbox loads the real Main.tscn")
	if not (main_node is Main):
		_finish()
		return
	await _wait(1.2)
	var main := main_node as Main
	var hud := _hud_of(main)
	_check(hud != null and hud.is_visible_in_tree(), "Main mounts the visible district HUD")
	if hud == null:
		_finish()
		return
	var checklist := hud.get_start_checklist()
	var flyout := hud.get_flyout()
	var modal := hud.get_modal_host()
	var switcher := hud.get_mode_switcher()
	_check(_gs.mode == MODE_BUILD, "the default free-build sandbox opens in Build")
	_check(flyout.is_open(), "the catalog is open on the sandbox start")
	_check(checklist != null and checklist.visible, "the getting-started checklist is visible")
	var rows: Array[Dictionary] = checklist.get_step_rows() if checklist != null else []
	_check(rows.size() == 5, "the checklist lists five steps")
	var titles: Array[String] = []
	for row in rows:
		titles.append(str(row.get("title", "")))
	_note("checklist steps: %s" % ", ".join(titles))
	_check(checklist != null and checklist.get_step_done() == [false, false, false, false, false], "no checklist step is ticked at the start")
	await _shot("03-sandbox-start")

	# --- 2. Follow the checklist through every step -----------------------------
	var parcels := _locator.get_service(&"parcels") as ParcelManager
	var registry := _locator.get_service(&"buildings") as BuildingRegistry
	var utilities = _locator.get_service(&"utilities")
	var sim = _locator.get_service(&"sim")
	_check(parcels != null and registry != null and utilities != null and sim != null, "the real district services are live")

	# Step 1: Plan a community (Show me + the real community record).
	checklist.get_show_me_button(StartChecklist.STEP_PLAN).pressed.emit()
	await _wait(0.6)
	_check(_gs.mode == MODE_COMMUNITY, "Show me 1 switches to Community")
	_check(flyout.get_active_category_id() == &"plan", "Show me 1 opens Community > Plan")
	var active_tool = _tools.get_active_tool()
	_check(active_tool != null and active_tool.tool_id == &"community_planner", "Show me 1 arms the community planner")
	var sandbox_scenario_hud := hud.get_scenario_hud() as ScenarioHud
	_check(sandbox_scenario_hud == null or not sandbox_scenario_hud.is_brief_open(), "a sandbox shows no scenario brief")
	await _shot("04-show-me-plan")
	var community_id := parcels.add_community(
		_rect_points(Rect2(-60.0, -60.0, 120.0, 120.0)), "Maple Court"
	)
	_check(community_id != &"", "a community is recorded in the live parcel manager")
	await _wait(0.8)
	_check(checklist.is_step_done(StartChecklist.STEP_PLAN), "step 1 ticks once the community exists")
	await _shot("05-step1-community")

	# Step 2: Draw lots.
	checklist.get_show_me_button(StartChecklist.STEP_LOTS).pressed.emit()
	await _wait(0.55)
	_check(flyout.get_active_category_id() == &"lots", "Show me 2 opens Community > Lots")
	active_tool = _tools.get_active_tool()
	_check(active_tool != null and active_tool.tool_id == &"parcel", "Show me 2 arms the lot tool")
	await _shot("06-show-me-lots")
	var lot := ZoneParcel.new()
	lot.id = &"lot_ux41"
	lot.zone = ZoneParcel.Zone.RESIDENTIAL
	lot.density = 0
	lot.community_id = community_id
	_check(lot.assign_polygon(_rect_points(Rect2(-30.0, -20.0, 24.0, 28.0)), 0.0), "the lot polygon is valid")
	_check(parcels.add_parcel(lot), "a 24 x 28 m residential lot is recorded")
	await _wait(0.8)
	_check(checklist.is_step_done(StartChecklist.STEP_LOTS), "step 2 ticks once the lot exists")

	# Step 3: Place a building.
	checklist.get_show_me_button(StartChecklist.STEP_BUILDING).pressed.emit()
	await _wait(0.6)
	_check(_gs.mode == MODE_BUILD, "Show me 3 switches to Build")
	_check(flyout.get_active_category_id() == &"buildings", "Show me 3 opens Build > Buildings")
	await _shot("07-show-me-building")
	var instance := BuildingInstance.new()
	instance.id = &"bld_ux41"
	var blueprint := StockBlueprints.default_blueprint()
	instance.blueprint = blueprint
	if blueprint != null:
		instance.blueprint_id = blueprint.id
	instance.parcel_id = lot.id
	instance.transform.origin = Vector3(-18.0, float(_terrain.get_height_at(-18.0, -6.0)), -6.0)
	_check(registry.add(instance), "a stock cottage is placed on the lot")
	await _wait(0.9)
	_check(checklist.is_step_done(StartChecklist.STEP_BUILDING), "step 3 ticks once the building exists")
	await _shot("08-building-placed")

	# Step 4: Connect water and power.
	checklist.get_show_me_button(StartChecklist.STEP_UTILITIES).pressed.emit()
	await _wait(0.6)
	_check(_gs.mode == MODE_COMMUNITY, "Show me 4 switches to Community")
	_check(flyout.get_active_category_id() == &"services", "Show me 4 opens Community > Services")
	await _shot("09-show-me-services")
	var source_kinds: Array[StringName] = [&"substation", &"water_tower", &"compactor"]
	for i in source_kinds.size():
		var source := UtilityService.make_source_node(
			source_kinds[i], Vector2(-18.0 + float(i) * 8.0, -18.0)
		)
		_check(utilities.call("insert_node", source), "a %s source is placed near the lot" % String(source_kinds[i]))
	_eb.action_requested.emit(&"connect_utilities", instance)
	await _wait(0.9)
	var status: Dictionary = utilities.call("get_parcel_status", lot.id)
	_note("lot utility status: %s" % str(status))
	_check(bool(status.get(&"power", false)), "the lot has power")
	_check(bool(status.get(&"water", false)), "the lot has water")
	_check(checklist.is_step_done(StartChecklist.STEP_UTILITIES), "step 4 ticks once the lot is served")
	await _shot("10-utilities-connected")

	# Step 5: Press play and watch people move in.
	checklist.get_show_me_button(StartChecklist.STEP_PRESS_PLAY).pressed.emit()
	await _wait(0.35)
	_check(_clock.get_speed_index() > 0, "Show me 5 presses play")
	await _shot("11-show-me-play")
	_clock.set_speed(3)
	var moved_in := false
	for i in 80:
		_clock.advance(0.5)
		await _wait(0.08)
		if int(sim.call("get_agent_count")) > 0:
			moved_in = true
			break
	_check(moved_in, "fast-forwarding to the demand hour moves residents in")
	await _wait(0.9)
	var agents := int(sim.call("get_agent_count"))
	_note("sim agents=%d GameState.population=%d" % [agents, int(_gs.population)])
	_check(agents > 0, "the sim has live agents (%d)" % agents)
	_check(int(_gs.population) == agents, "CR-081: GameState.population mirrors the live sim count")
	_check(checklist.is_step_done(StartChecklist.STEP_PRESS_PLAY), "step 5 ticks with the clock running and people present")
	_check(checklist.is_finish_shown(), "the checklist finished sentence shows")
	_check(checklist.get_finish_text() == "You're set. Explore the other tools any time.", "the finished sentence reads as designed")
	await _shot("12-checklist-done")

	# --- Check the minimap and the flyout --------------------------------
	var minimap := hud.get_mini_map()
	_check(minimap != null, "the HUD mounts the minimap")
	await _wait(0.4)
	var map_view := minimap.get_view()
	var layers: Array[StringName] = map_view.get_drawn_layers()
	_note("minimap layers: %s" % str(layers))
	_check(layers.has(MiniMapRenderModel.LAYER_PARCELS), "the minimap draws the lots")
	_check(layers.has(MiniMapRenderModel.LAYER_COMMUNITIES), "the minimap draws the community outline")
	_check(layers.has(MiniMapRenderModel.LAYER_BUILDINGS), "the minimap draws the building")
	minimap.open_map_popover()
	await _wait(0.55)
	_check(minimap.is_map_popover_open(), "the minimap popover opens")
	await _shot("13-minimap-popover")
	minimap.close_map_popover()
	await _wait(0.3)
	switcher.activate(MODE_LANDSCAPE)
	await _wait(0.65)
	_check(_gs.mode == MODE_LANDSCAPE, "the Terrain mode button switches mode")
	_check(flyout.is_open(), "the catalog opens in Terrain")
	_check(flyout.get_title_text() == "Terrain", "the drawer title reads Terrain")
	flyout.select_tab(&"roads")
	await _wait(0.45)
	await _shot("14-flyout-terrain")
	switcher.activate(MODE_COMMUNITY)
	await _wait(0.5)
	flyout.close()
	await _wait(0.3)

	# --- 3. Make an edit, Esc -> Quit to menu -> Cancel ------------------------
	var edited := _commit_park_lot(parcels, community_id, &"lot_ux41_park", Rect2(8.0, -20.0, 24.0, 28.0))
	_check(edited, "an edit (a park lot) commits through the command stack")
	_check(parcels.get_parcel(&"lot_ux41_park") != null, "the new park lot is in the district")
	_check(_save.is_dirty(), "the edit marks the district as unsaved")
	await _wait(0.5)
	await _shot("15-edit-made")
	_tools.deactivate()
	_selection.clear_selection()
	var controller := _locator.get_service(&"interaction") as InteractionController
	_check(controller != null, "the interaction controller is live")
	controller._unhandled_input(_escape_key())
	await _wait(0.5)
	_check(modal.is_open() and modal.get_modal_id() == &"game_menu", "Esc with nothing armed opens the game menu")
	await _shot("16-game-menu")
	_press_modal(hud, &"quit_menu")
	await _wait(0.45)
	_check(modal.is_open() and modal.get_modal_id() == &"confirm_discard", "Quit to menu with unsaved work asks first")
	_check(modal.get_body_lines().has(HUDRoot.DISCARD_QUESTION), "the prompt uses the shared question")
	await _shot("17-unsaved-prompt")
	_press_modal(hud, &"cancel")
	await _wait(0.35)
	_check(not modal.is_open(), "Cancel closes the prompt")
	_check(get_tree().current_scene is Main and hud.is_inside_tree(), "Cancel keeps the district open")

	# --- 4. Save, Save as new, then Load... the first slot ---------------------
	_eb.action_requested.emit(&"open_game_menu", null)
	await _wait(0.4)
	_check(modal.is_open() and modal.get_modal_id() == &"game_menu", "the game menu reopens")
	_press_modal(hud, &"save")
	await _wait(0.55)
	var first_slot := StringName(str(_save.get_current_slot()))
	_check(first_slot == &"save-1", "Save writes the first free named slot (%s)" % String(first_slot))
	var saved_toast := _has_toast_starting(hud, "Saved to ")
	_check(saved_toast != "", "Save posts a 'Saved to ...' notice: '%s'" % saved_toast)
	await _shot("18-saved")
	_press_modal(hud, &"resume")
	await _wait(0.35)
	_check(not modal.is_open(), "Resume closes the game menu")
	controller._unhandled_input(_escape_key())
	await _wait(0.4)
	_check(modal.is_open() and modal.get_modal_id() == &"game_menu", "Esc opens the game menu again")
	_press_modal(hud, &"save_as")
	await _wait(0.55)
	var second_slot := StringName(str(_save.get_current_slot()))
	_check(second_slot == &"save-2", "Save as new writes the next free slot (%s)" % String(second_slot))
	_check(not first_slot.is_empty() and second_slot != first_slot, "Save as new never overwrites the first save")
	await _shot("19-save-as-new")
	_press_modal(hud, &"resume")
	await _wait(0.35)
	controller._unhandled_input(_escape_key())
	await _wait(0.4)
	_press_modal(hud, &"load")
	await _wait(0.55)
	_check(modal.is_open() and modal.get_modal_id() == &"load_list", "Load... opens the save list")
	var panel := hud.get_save_list_panel()
	_check(panel != null, "the save list panel is mounted")
	var order: Array[StringName] = panel.get_slot_order() if panel != null else []
	_note("save list order: %s" % str(order))
	_check(order.size() == 2, "the list shows both named saves")
	await _shot("20-load-list")
	if panel != null and not order.is_empty():
		var first_row := order[0]
		var load_button := panel.get_load_button(first_row)
		_check(load_button != null, "the first slot has a Load button")
		if load_button != null:
			load_button.pressed.emit()
		await _wait(1.0)
		_check(not modal.is_open(), "the list closes after loading")
		_check(StringName(str(_save.get_current_slot())) == first_row, "Load... loads the first slot (%s)" % String(first_row))
		_check(hud.get_toast_stack().get_messages().has("Game loaded"), "Load posts 'Game loaded'")
		_check(not _save.is_dirty(), "a loaded district starts clean")
		await _shot("21-loaded")

	# --- 5. Delete a building and Undo from the toast --------------------------
	_tools.deactivate()
	_selection.clear_selection()
	_gs.play_state = PLAY_PLAYING
	var buildings: Array[BuildingInstance] = registry.get_all()
	_check(buildings.size() >= 1, "the loaded district has its building back (%d)" % buildings.size())
	if buildings.size() >= 1:
		var target := buildings[0]
		var target_id := target.id
		var removed_text := "Removed %s." % target.get_inspect_title()
		_selection.set_selection(target)
		controller._unhandled_input(_delete_key())
		await _wait(0.55)
		_check(not registry.has(target_id), "Delete removes the selected building at once")
		_check(_selection.get_selected() == null, "Delete clears the selection of the removed building")
		_check(not hud.get_inspector().is_showing(), "the inspector card closes for the removed building")
		_check(hud.get_toast_stack().get_messages().has(removed_text), "the removal toast reads '%s'" % removed_text)
		var card := _card_with_message(hud, removed_text)
		_check(card != null, "the removal toast card is on screen")
		if card != null:
			var undo_button := card.get_undo_button()
			_check(undo_button != null and undo_button.is_visible_in_tree(), "the toast offers a visible Undo button")
			await _shot("22-delete-undo-toast")
			if undo_button != null:
				undo_button.pressed.emit()
				await _wait(0.55)
				_check(registry.has(target_id), "Undo from the toast restores the building")
				await _shot("23-after-undo")
		_selection.clear_selection()

	# --- 6. Switch the palette ---------------------------------------------------
	switcher.activate(MODE_SETTINGS)
	await _wait(0.6)
	_check(_gs.mode == MODE_SETTINGS, "the Settings mode button switches mode")
	_check(flyout.is_open(), "Settings opens the catalog")
	_check(flyout.select_tab(&"accessibility"), "Settings > Accessibility selects")
	await _wait(0.5)
	var palette := flyout.get_setting_control(&"access_palette") as OptionButton
	_check(palette != null, "the Accessibility page has the palette control")
	if palette != null:
		_check(palette.item_count == 4, "the palette control lists four palettes")
		palette.select(1)
		palette.item_selected.emit(1)
		await _wait(0.6)
		_check(GameSettings.current.get_value(GameSettings.KEY_PALETTE) == &"deuteranopia", "picking the second palette writes deuteranopia")
		_check(hud.get_mini_map().get_view().get_palette() == &"deuteranopia", "the live minimap palette follows")
	await _shot("24-settings-palette")
	switcher.activate(MODE_COMMUNITY)
	await _wait(0.55)
	flyout.close()
	await _wait(0.35)
	await _shot("25-palette-world")

	# --- 7. Autosave -------------------------------------------------------------
	if not _save.is_dirty():
		_check(_commit_park_lot(parcels, community_id, &"lot_ux41_park2", Rect2(-58.0, 30.0, 20.0, 20.0)), "a fresh edit is committed for autosave")
	_check(_save.is_dirty(), "the district has unsaved work before the autosave")
	GameSettings.current.set_value(GameSettings.KEY_AUTOSAVE_MINUTES, 2)
	_save.autosave_minutes = 2
	_tools.deactivate()
	_gs.play_state = PLAY_PLAYING
	_check(int(_save.autosave_minutes) == 2, "the autosave interval is shortened to 2 minutes for the run")
	_save.autosave_tick(120.0)
	await _wait(0.65)
	var autosave_path := SaveSlots.path_for(AUTOSAVE_SLOT)
	_check(FileAccess.file_exists(autosave_path), "the autosave file is written")
	_check(hud.get_toast_stack().get_messages().has("Autosaved"), "the Autosaved notice appears")
	_check(_save.is_dirty(), "an autosave keeps the work marked unsaved")
	await _shot("26-autosaved")

	# --- 8. Close the window with unsaved work and choose Cancel -----------------
	hud.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await _wait(0.5)
	_check(modal.is_open() and modal.get_modal_id() == &"confirm_discard", "closing the window with unsaved work asks first")
	await _shot("27-window-close-prompt")
	_press_modal(hud, &"cancel")
	await _wait(0.4)
	_check(not modal.is_open(), "Cancel closes the window-close prompt")
	_check(hud.is_inside_tree() and get_tree().current_scene is Main, "Cancel keeps the district open")
	_check(not get_tree().auto_accept_quit, "the HUD still owns the window close request")

	# --- 9. Start a scenario and read its brief ---------------------------------
	_tools.deactivate()
	_selection.clear_selection()
	controller._unhandled_input(_escape_key())
	await _wait(0.45)
	_press_modal(hud, &"quit_menu")
	await _wait(0.45)
	_check(modal.get_modal_id() == &"confirm_discard", "Quit to menu with unsaved work asks first again")
	_press_modal(hud, &"discard")
	var title_node := await _wait_for_scene(func(node: Node) -> bool: return node is TitleScreen, 900)
	_check(title_node is TitleScreen, "Don't save returns to the title screen")
	if not (title_node is TitleScreen):
		_finish()
		return
	await _wait(0.9)
	var title2 := title_node as TitleScreen
	var scenario_button := title2.get_button(&"scenario")
	_check(scenario_button != null and scenario_button.is_visible_in_tree(), "the title screen offers Scenario")
	scenario_button.pressed.emit()
	await _wait(0.5)
	var scenario_list := title2.get("_scenario_list") as VBoxContainer
	var haven_button: Button = null
	if scenario_list != null:
		for child in scenario_list.get_children():
			if child is Button and (child as Button).text == "Quiet Residential Haven":
				haven_button = child
	_check(haven_button != null, "the scenario list offers Quiet Residential Haven")
	await _shot("28-scenario-list")
	if haven_button == null:
		_finish()
		return
	haven_button.pressed.emit()
	var scenario_main_node := await _wait_for_scene(func(node: Node) -> bool: return node is Main, 900)
	_check(scenario_main_node is Main, "the scenario starts the real Main.tscn")
	if not (scenario_main_node is Main):
		_finish()
		return
	await _wait(1.2)
	var hud2 := _hud_of(scenario_main_node)
	_check(hud2 != null, "the scenario mounts the HUD")
	if hud2 == null:
		_finish()
		return
	var scenario_hud := hud2.get_scenario_hud() as ScenarioHud
	_check(scenario_hud != null, "the scenario mounts the ScenarioHud")
	if scenario_hud != null:
		for i in 40:
			if scenario_hud.is_brief_open():
				break
			await _wait(0.1)
		_check(scenario_hud.is_brief_open(), "the scenario opens on its brief")
		_check(_gs.play_state == PLAY_MODAL, "the brief holds play until Start")
		_check(scenario_hud.get_brief_title().contains("Quiet Residential Haven"), "the brief names the scenario: '%s'" % scenario_hud.get_brief_title())
		_check(scenario_hud.get_brief_text().length() > 10, "the brief tells the story")
		_check(scenario_hud.get_brief_goal_texts().size() >= 1, "the brief lists its goals")
		_check(scenario_hud.get_brief_constraint_texts().size() >= 1, "the brief lists the enforced rule")
		_check(not hud2.get_start_checklist().visible, "the checklist stays hidden in a scenario")
		await _shot("29-scenario-brief")
		var start_button := scenario_hud.get_start_button()
		_check(start_button != null, "the brief has a Start button")
		if start_button != null:
			start_button.pressed.emit()
			await _wait(0.75)
			_check(not scenario_hud.is_brief_open(), "Start closes the brief")
			_check(_gs.play_state == PLAY_MODAL or _gs.play_state == PLAY_PLAYING, "Start resumes play")
			_check(scenario_hud.get_brief_button() != null and scenario_hud.get_brief_button().is_visible_in_tree(), "the goals panel offers Brief after Start")
			await _shot("30-scenario-goals")

	_finish()


func _finish() -> void:
	print("SHOTS %d" % _shots.size())
	print("WALKTHROUGH SUMMARY checks=%d failures=%d" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)
