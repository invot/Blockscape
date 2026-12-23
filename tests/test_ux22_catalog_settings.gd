extends "res://tests/TestCase.gd"
## UX2.2 — catalog names, the Controls page and the new settings (PLAN §3.3, F8, F18–F20).
##
## Pure tree assertions across every mode and three contexts (empty sandbox, one
## community with no lots, populated district), the road and lot duplicate homes,
## the Camera/Accessibility settings and Game autosave, the GameSettings round trip
## (throwaway settings path), the grouped Controls page and its InputMap keys, and
## the no-repeated-label rule.

const MODES: Array[StringName] = [&"build", &"community", &"landscape", &"settings"]


# --- contexts -------------------------------------------------------------------------


func _empty_context() -> Dictionary:
	return {"community_count": 0, "parcel_count": 0}


func _one_community_context() -> Dictionary:
	return {
		"community_count": 1,
		"parcel_count": 0,
		"community_overviews": [{"id": &"c1", "name": "Maple Court", "summary": "No lots yet", "is_draft": false}],
	}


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


# --- helpers --------------------------------------------------------------------------


func _category(tree: Array, id: StringName) -> Dictionary:
	for raw in tree:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("id", ""))) == id:
			return raw as Dictionary
	return {}


func _category_ids(tree: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in tree:
		if raw is Dictionary:
			out.append(StringName(str((raw as Dictionary).get("id", ""))))
	return out


func _row_by_id(rows: Array, id: StringName) -> Dictionary:
	for raw in rows:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("id", ""))) == id:
			return raw as Dictionary
	return {}


func _row_by_title(rows: Array, title: String) -> Dictionary:
	for raw in rows:
		if raw is Dictionary and str((raw as Dictionary).get("title", "")) == title:
			return raw as Dictionary
	return {}


func _group(groups: Array, id: StringName) -> Dictionary:
	for raw in groups:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("id", ""))) == id:
			return raw as Dictionary
	return {}


## Player-visible strings in a tree: every string value except the internal id and
## action fields (internal ids stay unchanged, e.g. `landscape_bulldoze`).
func _visible_strings(value: Variant, out: Array[String]) -> void:
	if value is String or value is StringName:
		out.append(str(value))
	elif value is Dictionary:
		var dictionary: Dictionary = value
		for key in dictionary.keys():
			if str(key) == "id" or str(key) == "action":
				continue
			_visible_strings(dictionary[key], out)
	elif value is Array:
		for item in value as Array:
			_visible_strings(item, out)


func _input_map_primary_key(action: StringName) -> String:
	if not InputMap.has_action(action):
		return ""
	var events := InputMap.action_get_events(action)
	if events.is_empty():
		return ""
	var event: InputEvent = events[0]
	if event is InputEventKey:
		var key := event as InputEventKey
		var code := key.keycode if key.keycode != 0 else key.physical_keycode
		return OS.get_keycode_string(code)
	return ""


func _remove_settings_file(path: String) -> void:
	var directory := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# --- names --------------------------------------------------------------------------


func test_no_tree_label_contains_terraform_or_landscape() -> void:
	check_eq(FlyoutContent.mode_label_for(&"landscape"), "Terrain", "the Landscape mode reads Terrain in the catalog")
	var contexts: Array[Dictionary] = [_empty_context(), _one_community_context(), _populated_context()]
	for context in contexts:
		for mode in MODES:
			var tree := FlyoutContent.tree_for(mode, context)
			var texts: Array[String] = []
			_visible_strings(tree, texts)
			for text in texts:
				var lower := text.to_lower()
				check_false(lower.contains("terraform"), "%s tree: '%s' does not say Terraform" % [mode, text])
				check_false(lower.contains("landscape"), "%s tree: '%s' does not say Landscape" % [mode, text])
	for mode in MODES:
		var tabs := FlyoutContent.tabs_for(mode, _populated_context())
		var texts: Array[String] = []
		_visible_strings(tabs, texts)
		for text in texts:
			var lower := text.to_lower()
			check_false(lower.contains("terraform"), "%s tabs: '%s' does not say Terraform" % [mode, text])
			check_false(lower.contains("landscape"), "%s tabs: '%s' does not say Landscape" % [mode, text])
	check_false(str(ConfigSchemas.terrain().get("title", "")).to_lower().contains("terraform"), "the terrain sheet is not called Terraform")


# --- duplicate homes (F8) ------------------------------------------------------------


func test_roads_and_lots_have_one_home_and_tooltips_name_where_they_go() -> void:
	var context := _populated_context()
	var terrain := FlyoutContent.tree_for(&"landscape", context)
	var terrain_roads := _category(terrain, &"roads")
	check_false(terrain_roads.is_empty(), "Terrain > Roads stays the home of open-land roads")
	var terrain_thumbs: Array = (terrain_roads.get("items", []) as Array).filter(
		func(row: Variant) -> bool:
			return row is Dictionary and StringName(str((row as Dictionary).get("kind", ""))) == &"road_thumb"
	)
	check_eq(terrain_thumbs.size(), 4, "Terrain > Roads offers each road type")
	for raw in terrain_thumbs:
		var row: Dictionary = raw
		var description := str(row.get("description", "")).to_lower()
		check_true(description.contains("open land"), "Terrain road tooltip says open land: %s" % str(row.get("label", "")))
		check_true(StringName(str(row.get("action", ""))).begins_with(FlyoutContent.ROAD_PICK_PREFIX), "Terrain road tile still picks its variant")

	var community := FlyoutContent.tree_for(&"community", context)
	var streets := _category(community, &"streets")
	check_false((streets.get("subs", []) as Array).is_empty(), "Community > Streets stays the in-community entry")
	var community_thumbs := 0
	for raw_sub in streets.get("subs", []) as Array:
		for raw in (raw_sub as Dictionary).get("items", []) as Array:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			if StringName(str(row.get("kind", ""))) != &"road_thumb":
				continue
			community_thumbs += 1
			check_true(str(row.get("description", "")).to_lower().contains("community"), "Community street tooltip says inside this community: %s" % str(row.get("label", "")))
	check_eq(community_thumbs, 4, "Community > Streets offers each road type")

	var community_lots := _category(community, &"lots")
	check_eq(str(community_lots.get("label", "")), "Lots", "Community > Lots is the home of lots")
	check_eq(community_lots.get("items", []).size(), 3, "Community > Lots holds Place lot, Erase and Lot rules")
	for raw in community_lots.get("items", []) as Array:
		var description := str((raw as Dictionary).get("description", ""))
		check_false(description.contains("Find lots in Community > Lots"), "the home does not point at itself")

	var normal := FlyoutContent.tree_for(&"build", context)
	check_true(_category(normal, &"lots").is_empty(), "Build hides Lots outside the free-build sandbox")
	var sandbox := context.duplicate(true)
	sandbox["free_build"] = true
	var build := FlyoutContent.tree_for(&"build", sandbox)
	check_false(_category_ids(build).has(&"lots"), "fixed-size lots still belong to Community")


# --- gating --------------------------------------------------------------------------


func test_every_gated_category_still_has_a_reason_and_a_cta() -> void:
	var contexts: Array[Dictionary] = [_empty_context(), _one_community_context(), _populated_context()]
	for context in contexts:
		for mode in MODES:
			for raw in FlyoutContent.tree_for(mode, context):
				var category: Dictionary = raw
				if bool(category.get("enabled", true)):
					continue
				var where := "%s / %s" % [mode, category.get("id", "")]
				check_true(str(category.get("disabled_reason", "")).strip_edges() != "", "%s says why" % where)
				var cta: Dictionary = category.get("cta", {})
				check_true(str(cta.get("label", "")).strip_edges() != "", "%s offers a step" % where)
				check_true(str(cta.get("action", "")).begins_with(FlyoutContent.GOTO_PREFIX), "%s offers a goto" % where)
	var empty := _empty_context()
	for raw in FlyoutContent.tree_for(&"community", empty):
		var category: Dictionary = raw
		var is_plan := StringName(str(category.get("id", ""))) == &"plan"
		check_eq(bool(category.get("enabled", true)), is_plan, "empty: only Community > Plan is live (%s)" % category.get("id", ""))
		if not is_plan:
			check_eq(str(category.get("disabled_reason", "")), FlyoutContent.NEED_COMMUNITY, "empty: the community gate keeps its reason")
			check_eq(StringName(str((category.get("cta", {}) as Dictionary).get("action", ""))), FlyoutContent.GOTO_PLAN, "empty: the community gate keeps its goto")
	for raw in FlyoutContent.tree_for(&"build", _one_community_context()):
		var category: Dictionary = raw
		check_eq(str(category.get("disabled_reason", "")), FlyoutContent.BUILD_NEEDS_LOT, "one community: Build waits for a lot")
		check_eq(StringName(str((category.get("cta", {}) as Dictionary).get("action", ""))), FlyoutContent.GOTO_LOTS, "one community: Build offers Community > Lots")


# --- settings tree -------------------------------------------------------------------


func test_settings_has_camera_accessibility_and_game_autosave() -> void:
	var tree := FlyoutContent.tree_for(&"settings", _populated_context())
	check_eq(
		_category_ids(tree),
		[&"game", &"graphics", &"sound", &"music", &"difficulty", &"controls", &"camera", &"accessibility"] as Array[StringName],
		"Settings categories"
	)
	var camera := _category(tree, &"camera")
	var accessibility := _category(tree, &"accessibility")
	check_false(camera.is_empty(), "Camera category exists")
	check_false(accessibility.is_empty(), "Accessibility category exists")
	check_eq((camera.get("items", []) as Array).size(), 6, "Camera has six controls")
	check_eq((accessibility.get("items", []) as Array).size(), 2, "Accessibility has two cards; the tips card also brings tips back")

	var covered: Array[StringName] = []
	for raw in camera.get("items", []) as Array:
		var row: Dictionary = raw
		var control_id := StringName(str(row.get("id", "")))
		# The two pivot switches (BM3.3) are stored by BuilderPivotSettings instead.
		if BuilderPivotSettings.KEYS.has(control_id):
			continue
		var key := FlyoutContent.setting_key_for(control_id)
		check_ne(key, &"", "Camera row %s maps to a §3.3 key" % control_id)
		if key != &"":
			covered.append(key)
	for raw in accessibility.get("items", []) as Array:
		var row: Dictionary = raw
		var control_id := StringName(str(row.get("id", "")))
		if control_id == &"access_show_tips":
			var actions: Array = row.get("actions", []) as Array
			check_eq(actions.size(), 1, "one button on the tips card")
			if actions.size() == 1:
				check_eq(StringName(str((actions[0] as Dictionary).get("id", ""))), FlyoutContent.SETTING_RESET_TIPS, "the button is the resettips action")
				check_eq(str((actions[0] as Dictionary).get("label", "")), "Show tips again", "the button reads Show tips again")
			covered.append(GameSettings.KEY_TIPS_SEEN)
		var key := FlyoutContent.setting_key_for(control_id)
		check_ne(key, &"", "Accessibility row %s maps to a §3.3 key" % control_id)
		if key != &"":
			covered.append(key)
	var game := _category(tree, &"game")
	var autosave := _row_by_id(game.get("items", []) as Array, &"game_autosave")
	check_false(autosave.is_empty(), "Game has autosave next to Save and quit")
	if not autosave.is_empty():
		covered.append(FlyoutContent.setting_key_for(&"game_autosave"))
	for key in GameSettings.FROZEN_KEYS:
		check_true(covered.has(key), "Settings reaches %s" % String(key))
	check_eq(str(autosave.get("title", "")), "Autosave", "the card is titled Autosave")
	check_eq(
		autosave.get("options", []),
		["Off", "2 minutes", "5 minutes", "10 minutes"],
		"Autosave offers Off, 2, 5 and 10 minutes"
	)
	var save_row := _row_by_title(game.get("items", []) as Array, "Save and quit")
	check_false(save_row.is_empty(), "the Save and quit card stays")
	var action_ids: Array[StringName] = []
	for raw in save_row.get("actions", []) as Array:
		action_ids.append(StringName(str((raw as Dictionary).get("id", ""))))
	for wanted in [&"save", &"load", &"quit_menu", &"quit_desktop"]:
		check_true(action_ids.has(wanted), "Save and quit still offers %s" % wanted)


func test_each_control_round_trips_through_game_settings() -> void:
	var path := session_dir("ux22_settings") + "/settings.cfg"
	_remove_settings_file(path)
	var old_autosave := SaveService.autosave_minutes
	var settings := GameSettings.new()
	settings.settings_path = path
	check_eq(settings.load_settings(), OK, "a throwaway settings file loads")

	var changes: Array = [
		[&"camera_edge_pan", false, GameSettings.KEY_EDGE_PAN, false],
		[&"camera_pan_speed", 3, GameSettings.KEY_PAN_SPEED, 150],
		[&"camera_zoom_speed", 1, GameSettings.KEY_ZOOM_SPEED, 75],
		[&"camera_invert_orbit", true, GameSettings.KEY_INVERT_ORBIT, true],
		[&"game_autosave", 0, GameSettings.KEY_AUTOSAVE_MINUTES, 0],
		[&"access_show_tips", false, GameSettings.KEY_SHOW_TIPS, false],
		[&"access_palette", 1, GameSettings.KEY_PALETTE, &"deuteranopia"],
	]
	for raw_case in changes:
		var case: Array = raw_case
		var control_id := StringName(str(case[0]))
		var raw: Variant = case[1]
		var key := StringName(str(case[2]))
		var expected: Variant = case[3]
		check_eq(FlyoutContent.setting_key_for(control_id), key, "%s maps to %s" % [control_id, String(key)])
		check_true(FlyoutContent.apply_setting_control(control_id, raw, settings), "%s accepts its control value" % control_id)
		check_eq(settings.get_value(key), expected, "%s writes through GameSettings.set_value()" % control_id)

	# The rows reflect get_value() when the sheet reopens.
	var prefs := FlyoutContent.settings_values(settings)
	check_false(prefs.is_empty(), "settings_values reads every §3.3 key")
	var reopened := FlyoutContent.tree_for(&"settings", {"prefs": prefs})
	var camera := _category(reopened, &"camera")
	check_eq(_row_by_id(camera.get("items", []) as Array, &"camera_edge_pan").get("current", true), false, "edge pan row reflects off")
	check_eq(int(_row_by_id(camera.get("items", []) as Array, &"camera_pan_speed").get("current", -1)), 3, "pan speed row reflects 150 %")
	check_eq(int(_row_by_id(camera.get("items", []) as Array, &"camera_zoom_speed").get("current", -1)), 1, "zoom speed row reflects 75 %")
	check_eq(_row_by_id(camera.get("items", []) as Array, &"camera_invert_orbit").get("current", false), true, "invert orbit row reflects on")
	var game := _category(reopened, &"game")
	check_eq(int(_row_by_id(game.get("items", []) as Array, &"game_autosave").get("current", -1)), 0, "autosave row reflects Off")
	var accessibility := _category(reopened, &"accessibility")
	check_eq(int(_row_by_id(accessibility.get("items", []) as Array, &"access_palette").get("current", -1)), 1, "palette row reflects deuteranopia")
	check_eq(_row_by_id(accessibility.get("items", []) as Array, &"access_show_tips").get("current", true), false, "show tips row reflects off")

	# Out-of-table values are refused and leave the stored value alone.
	var before_pan: Variant = settings.get_value(GameSettings.KEY_PAN_SPEED)
	check_false(FlyoutContent.apply_setting_control(&"camera_pan_speed", 99, settings), "an unknown option index is refused")
	check_false(FlyoutContent.apply_setting_control(&"camera_edge_pan", "yes", settings), "a non-bool check value is refused")
	check_false(FlyoutContent.apply_setting_control(&"access_palette", 9, settings), "an unknown palette index is refused")
	check_false(FlyoutContent.apply_setting_control(&"unknown_control", true, settings), "an unknown control id is refused")
	check_eq(settings.get_value(GameSettings.KEY_PAN_SPEED), before_pan, "a refused value changes nothing")

	# Show tips again clears tips_seen and turns tips back on.
	check_true(settings.set_value(GameSettings.KEY_SHOW_TIPS, false), "tips turn off")
	check_true(settings.set_value(GameSettings.KEY_TIPS_SEEN, PackedStringArray(["planner:draw_area"])), "a tip is marked seen")
	check_true(FlyoutContent.handle_setting_action(FlyoutContent.SETTING_RESET_TIPS, settings), "Show tips again is handled")
	check_eq(settings.get_value(GameSettings.KEY_SHOW_TIPS), true, "Show tips again turns tips back on")
	check_eq(settings.get_value(GameSettings.KEY_TIPS_SEEN), PackedStringArray(), "Show tips again clears the seen tips")
	check_false(FlyoutContent.handle_setting_action(&"save", settings), "an unrelated action is not handled")

	settings.free()
	SaveService.autosave_minutes = old_autosave
	_remove_settings_file(path)


func test_the_settings_drawer_renders_the_new_controls_and_emits_changes() -> void:
	var root := get_tree_root()
	if root == null:
		return
	var drawer := FlyoutDrawer.new()
	root.add_child(drawer)
	drawer.set_panel_rect(Rect2(Vector2(300, 560), Vector2(780, 156)))
	drawer.open_with(&"settings")
	drawer.set_tree(FlyoutContent.tree_for(&"settings", {"prefs": {}}))
	check_true(drawer.select_tab(&"camera"), "Camera selects in the drawer")
	check_eq(drawer.get_row_ids().size(), 6, "six Camera controls render")
	var edge := drawer.get_setting_control(&"camera_edge_pan") as CheckButton
	check_true(edge != null, "Edge pan renders a check control")
	if edge != null:
		check_true(edge.button_pressed, "the default is on")
		var seen: Array = []
		var record := func(id: StringName, value: Variant) -> void:
			seen.append([id, value])
		drawer.setting_changed.connect(record)
		edge.button_pressed = false
		drawer.setting_changed.disconnect(record)
		check_eq(seen.size(), 1, "a toggle emits setting_changed once")
		var found := false
		for entry in seen:
			var pair: Array = entry
			if StringName(str(pair[0])) == &"camera_edge_pan" and pair[1] == false:
				found = true
		check_true(found, "with the control id and its new bool")
	var pan := drawer.get_setting_control(&"camera_pan_speed") as OptionButton
	check_true(pan != null, "Pan speed renders an option control")
	if pan != null:
		check_eq(pan.item_count, 5, "five pan speeds offered")
	check_true(drawer.select_tab(&"accessibility"), "Accessibility selects in the drawer")
	var palette := drawer.get_setting_control(&"access_palette") as OptionButton
	check_true(palette != null, "Colour palette renders an option control")
	if palette != null:
		check_eq(palette.item_count, 4, "four palettes offered")
	check_true(drawer.get_action_button(FlyoutContent.SETTING_RESET_TIPS) != null, "Show tips again renders in Accessibility")
	check_true(drawer.select_tab(&"game"), "Game selects in the drawer")
	var autosave := drawer.get_setting_control(&"game_autosave") as OptionButton
	check_true(autosave != null, "Autosave renders an option control")
	if autosave != null:
		check_eq(autosave.item_count, 4, "four autosave intervals offered")
	drawer.free()


## UX2.2 follow-up: mount the shipped HUD and drive the real drawer controls, the
## real Show tips again button and the category column scrollbar.
func test_hud_setting_wiring_reset_tips_and_category_scrollbar() -> void:
	var root := get_tree_root()
	if root == null:
		return
	var packed := load("res://ui/HUDRoot.tscn") as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return
	var hud := packed.instantiate() as HUDRoot
	root.add_child(hud)
	hud.layout_for_size(Vector2(1600, 900))
	# The HUD scene owns the live GameSettings node that sets the static current.
	var settings: GameSettings = GameSettings.current
	check_true(settings != null and is_instance_valid(settings), "the HUD mounts the live GameSettings")
	if settings == null or not is_instance_valid(settings):
		_free_ux22_hud(hud)
		return
	var saved := {
		GameSettings.KEY_PALETTE: settings.get_value(GameSettings.KEY_PALETTE),
		GameSettings.KEY_AUTOSAVE_MINUTES: settings.get_value(GameSettings.KEY_AUTOSAVE_MINUTES),
		GameSettings.KEY_SHOW_TIPS: settings.get_value(GameSettings.KEY_SHOW_TIPS),
		GameSettings.KEY_TIPS_SEEN: settings.get_value(GameSettings.KEY_TIPS_SEEN),
		GameSettings.KEY_EDGE_PAN: settings.get_value(GameSettings.KEY_EDGE_PAN),
	}
	var saved_autosave := SaveService.autosave_minutes
	# Start from a tips-off, tips-seen sheet, as after a first play session.
	settings.set_value(GameSettings.KEY_SHOW_TIPS, false)
	settings.set_value(GameSettings.KEY_TIPS_SEEN, PackedStringArray(["planner:draw_area"]))
	GameState.set_mode(GameState.Mode.SETTINGS)
	var flyout := hud.get_flyout()
	check_true(flyout.is_open(), "Settings mode opens the flyout")

	# The 8-category Settings column overflows its band: its thumb must be visible.
	var column := flyout.get_category_column()
	check_true(column.get_entry_ids().has(&"accessibility"), "Accessibility is in the category column")
	var bar := column.get_v_scroll_bar()
	# All eight choices fit in two rows without precision scrolling.
	var list := column.get_child(0) as Control
	check_true(list != null and list.get_combined_minimum_size().y <= Tokens.CONTENT_BAND_H, "Settings fits the two-row band")
	for index in column.get_entry_count():
		var target := column.get_row(index).get_combined_minimum_size()
		check_true(target.x >= 44 and target.y >= 44, "every Settings category is a full target")
	check_eq(column.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_AUTO, "the column shows its scrollbar when entries overflow")
	check_true(bar.custom_minimum_size.x >= 6.0, "the scrollbar thumb is wide enough to see")
	var grabber := bar.get_theme_stylebox("grabber") as StyleBoxFlat
	check_true(grabber != null and grabber.bg_color.a > 0.5, "the scrollbar thumb has a visible colour")
	check_true(bar.get_theme_stylebox("scroll") is StyleBoxFlat, "the track draws without theme arrows")
	check_true(flyout.select_tab(&"accessibility"), "Accessibility selects in the shipped drawer")
	check_eq(column.get_selected_id(), &"accessibility", "the last category selects even below the fold")

	# HUDRoot routes the drawer's setting_changed to GameSettings (UX2.2).
	var palette := flyout.get_setting_control(&"access_palette") as OptionButton
	check_true(palette != null, "the HUD renders the palette option")
	if palette != null:
		palette.select(1)
		palette.item_selected.emit(1)
		check_eq(settings.get_value(GameSettings.KEY_PALETTE), &"deuteranopia", "the HUD palette control writes GameSettings")
		check_eq(OverlayCatalog.active_palette(), &"deuteranopia", "and the live overlay palette follows")

	# Show tips again: the action path plus the visible switch right after reset.
	var tips_switch := flyout.get_setting_control(&"access_show_tips") as CheckButton
	check_true(tips_switch != null, "the HUD renders the Show tips switch")
	if tips_switch != null:
		check_false(tips_switch.button_pressed, "the switch starts off")
		var reset_button := flyout.get_action_button(FlyoutContent.SETTING_RESET_TIPS)
		check_true(reset_button != null, "the HUD renders the Show tips again button")
		if reset_button != null:
			reset_button.pressed.emit()
			check_eq(settings.get_value(GameSettings.KEY_SHOW_TIPS), true, "Show tips again turns tips on")
			check_eq(settings.get_value(GameSettings.KEY_TIPS_SEEN), PackedStringArray(), "Show tips again clears the seen tips")
			check_true(tips_switch.button_pressed, "the visible switch flips on without reopening the sheet")

	flyout.select_tab(&"game")
	var autosave := flyout.get_setting_control(&"game_autosave") as OptionButton
	check_true(autosave != null, "the HUD renders the autosave option")
	if autosave != null:
		autosave.select(1)
		autosave.item_selected.emit(1)
		check_eq(settings.get_value(GameSettings.KEY_AUTOSAVE_MINUTES), 2, "the HUD autosave control writes GameSettings")
		check_eq(SaveService.autosave_minutes, 2, "and pushes the interval to SaveService")

	flyout.select_tab(&"camera")
	var edge := flyout.get_setting_control(&"camera_edge_pan") as CheckButton
	check_true(edge != null, "the HUD renders the Edge pan switch")
	if edge != null:
		var was_on := edge.button_pressed
		edge.button_pressed = not was_on
		check_eq(settings.get_value(GameSettings.KEY_EDGE_PAN), not was_on, "the HUD camera switch writes GameSettings")

	GameState.set_mode(GameState.Mode.COMMUNITY)
	_restore_ux22_settings(settings, saved, saved_autosave)
	_free_ux22_hud(hud)


## CR-083: both Accessibility cards, and the Show tips again button, sit inside the
## catalog band. A narrow row stacks compact cards; 1920 and 2560 keep the full ones.
func test_accessibility_cards_fit_the_band_at_every_width() -> void:
	var root := get_tree_root()
	if root == null:
		return
	var packed := load("res://ui/HUDRoot.tscn") as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return
	var hud := packed.instantiate() as HUDRoot
	root.add_child(hud)
	GameState.set_mode(GameState.Mode.SETTINGS)
	var flyout := hud.get_flyout()
	var full_widths: Array[float] = []
	# 1280 again at the end: a wide layout must not leave the cards unstacked.
	for viewport: Vector2 in [Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080), Vector2(2560, 1440), Vector2(1280, 720)]:
		hud.layout_for_size(viewport)
		check_true(flyout.select_tab(&"accessibility"), "Accessibility selects at %s" % viewport)
		_sort_now(flyout)
		var button := flyout.get_action_button(FlyoutContent.SETTING_RESET_TIPS)
		var scroller: Node = button
		while scroller != null and not scroller is ScrollRow:
			scroller = scroller.get_parent()
		check_true(scroller != null, "the cards live in the tile row at %s" % viewport)
		if scroller == null:
			continue
		var band := (scroller as ScrollRow).get_global_rect().grow(0.5)
		check_true(band.size.x > 100.0, "the band is laid out at %s" % viewport)
		check_true(band.encloses(button.get_global_rect()), "Show tips again is inside the band at %s" % viewport)
		var widths: Array[float] = []
		for card: SettingCard in (scroller as ScrollRow).get_row().get_children():
			check_true(band.encloses(card.get_global_rect()), "%s is inside the band at %s" % [card.get_title_text(), viewport])
			check_eq(card.is_compact(), viewport.x < 1920.0, "%s is compact only on a narrow row at %s" % [card.get_title_text(), viewport])
			widths.append(card.size.x)
		check_eq(widths.size(), 2, "two cards at %s" % viewport)
		if viewport.x == 1920.0:
			full_widths = widths
		elif viewport.x == 2560.0:
			check_eq(widths, full_widths, "the full card widths match at 1920 and 2560")
	GameState.set_mode(GameState.Mode.COMMUNITY)
	_free_ux22_hud(hud)


## Containers sort on a later frame; a test runs inside one. Parents go first, and a
## few passes let a width that changes a child's minimum settle.
func _sort_now(node: Node) -> void:
	for pass_index in 4:
		_sort_tree(node)


func _sort_tree(node: Node) -> void:
	if node is Container:
		node.notification(Container.NOTIFICATION_SORT_CHILDREN)
	for child in node.get_children():
		_sort_tree(child)


func _restore_ux22_settings(settings: GameSettings, saved: Dictionary, autosave_minutes: int) -> void:
	for key in saved.keys():
		settings.set_value(key, saved[key])
	SaveService.autosave_minutes = autosave_minutes


func _free_ux22_hud(hud: HUDRoot) -> void:
	if hud != null and is_instance_valid(hud):
		hud.free()
	var pool := BuildingPoolHost.find_registered()
	if pool != null and is_instance_valid(pool):
		ServiceLocator.unregister(BuildingPoolHost.SERVICE_KEY, pool)
		if not pool.is_queued_for_deletion():
			pool.free()


# --- controls page (F20) -------------------------------------------------------------


func test_controls_page_has_every_group_and_mode_keys_match_input_map() -> void:
	var groups := FlyoutContent.controls_groups()
	var labels: Array[String] = []
	for raw in groups:
		labels.append(str((raw as Dictionary).get("label", "")))
	check_eq(labels, ["Camera", "Modes", "Editing", "Planner", "Studio"] as Array[String], "five control groups in order")

	var rows := FlyoutContent.controls_rows()
	check_true(rows.size() >= 5, "the Controls page has rows")
	var titles: Array[String] = []
	for raw in rows:
		var row: Dictionary = raw
		check_eq(StringName(str(row.get("kind", ""))), &"list", "each controls row is a dense read-only list")
		if row.has("title"):
			titles.append(str(row["title"]))
	check_eq(titles, ["Camera", "Modes", "Editing", "Planner", "Studio"] as Array[String], "every group has one caption")

	var modes := _group(groups, &"modes")
	check_false(modes.is_empty(), "Modes group exists")
	var mode_rows: Array = modes.get("rows", []) as Array
	var found_keys: Dictionary = {}
	var keys: Array[String] = []
	var actions: Array[String] = []
	for raw in groups:
		for row_raw in (raw as Dictionary).get("rows", []) as Array:
			var row: Dictionary = row_raw
			keys.append(str(row.get("key", "")))
			actions.append(str(row.get("action", "")))
	for raw in mode_rows:
		var row: Dictionary = raw
		var action_text := str(row.get("action", ""))
		for mode_id in [&"landscape", &"build", &"community", &"settings"]:
			if action_text == FlyoutContent.mode_label_for(mode_id):
				found_keys[mode_id] = str(row.get("key", ""))
	check_eq(str(found_keys.get(&"landscape", "")), "1", "Terrain is key 1")
	check_eq(str(found_keys.get(&"build", "")), "2", "Build is key 2")
	check_eq(str(found_keys.get(&"community", "")), "3", "Community is key 3")
	check_eq(str(found_keys.get(&"settings", "")), "4", "Settings is key 4")
	for pair in [[&"landscape", &"mode_landscape"], [&"build", &"mode_build"], [&"community", &"mode_community"], [&"settings", &"mode_settings"]]:
		var mode_id: StringName = pair[0]
		var action_name: StringName = pair[1]
		check_eq(str(found_keys.get(mode_id, "")), _input_map_primary_key(action_name), "%s key matches InputMap %s" % [String(mode_id), String(action_name)])
	check_true(keys.has(_input_map_primary_key(&"mode_cycle")), "Modes lists the cycle key from InputMap")
	check_true(keys.has(_input_map_primary_key(&"mode_build_last")), "Modes lists the Build key from InputMap")

	for token in ["Right mouse drag", "Right click", "R", "P", "Enter", "Shift", "Ctrl", ", / .", "[ / ]", "Escape", "Backspace"]:
		check_true(keys.has(token), "Controls lists %s" % token)
	check_eq(keys.has("F12"), OS.is_debug_build(), "F12 appears in developer builds only")
	var p_row: Dictionary = {}
	for raw in mode_rows:
		if str((raw as Dictionary).get("key", "")) == "P":
			p_row = raw as Dictionary
	check_false(p_row.is_empty(), "Modes lists P")
	var p_action := str(p_row.get("action", "")).to_lower()
	check_true(p_action.contains("planner") and p_action.contains("road profile"), "P names the planner and the road profile")


# --- the user's no-repeat rule -------------------------------------------------------


func test_no_label_repeats_its_parent_for_every_mode_and_context() -> void:
	var contexts: Dictionary = {
		"empty sandbox": _empty_context(),
		"one community, no lots": _one_community_context(),
		"populated district": _populated_context(),
	}
	for name in contexts:
		for mode in MODES:
			var tree := FlyoutContent.tree_for(mode, contexts[name])
			var mode_label := FlyoutContent.mode_label_for(mode)
			check_true(tree.size() > 0, "%s / %s: the catalog is not empty" % [name, mode_label])
			for pair in CatalogTree.label_pairs(tree, mode_label):
				var parent_label := str(pair[0]).strip_edges().to_lower()
				var child_label := str(pair[1]).strip_edges().to_lower()
				if parent_label == "" or child_label == "":
					continue
				check_ne(child_label, parent_label, "%s / %s: '%s' does not repeat its parent" % [name, mode_label, pair[1]])
			for raw in tree:
				var category: Dictionary = raw
				var label := str(category.get("label", "")).strip_edges().to_lower()
				var subs: Array = category.get("subs", []) as Array
				check_ne(subs.size(), 1, "%s / %s / %s: no level with one child" % [name, mode, category.get("id", "")])
				check_false(
					not subs.is_empty() and not (category.get("items", []) as Array).is_empty(),
					"%s / %s / %s: subs or items, never both" % [name, mode, category.get("id", "")]
				)
				for raw_sub in subs:
					var sub: Dictionary = raw_sub
					check_true((sub.get("items", []) as Array).size() > 0, "%s / %s / %s: no empty sub" % [name, mode, sub.get("id", "")])
					for item in sub.get("items", []) as Array:
						if label == "":
							continue
						check_ne(CatalogTree.item_label(item).strip_edges().to_lower(), label, "%s / %s: an item does not repeat its category" % [name, mode_label])
				for item in category.get("items", []) as Array:
					if label == "":
						continue
					check_ne(CatalogTree.item_label(item).strip_edges().to_lower(), label, "%s / %s: an item does not repeat its category" % [name, mode_label])
