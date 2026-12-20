extends "res://tests/TestCase.gd"
## UX2.1 readable chrome: the mode reads Terrain everywhere in the chrome, every
## icon button names itself and its InputMap key, the status meters show a number
## and toggle their overlay on click, the clock is body size and the HV1.1 regions
## still dock without overlap at the three acceptance sizes.

const SIZES: Array[Vector2] = [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]
const METER_OVERLAYS: Array[StringName] = [&"land_value", &"safety", &"education", &"pollution", &"grids"]
const METER_LABELS: Array[String] = ["Land value", "Safety", "Education", "Pollution", "Grids"]
const MODE_ACTIONS := [&"mode_landscape", &"mode_build", &"mode_community", &"mode_settings"]
const MODE_LABELS: Array[String] = ["Terrain", "Build", "Community", "Settings"]

var _hud: HUDRoot = null


class FakeOverlay:
	extends RefCounted
	var group: StringName = &"info"
	var overlay_label := ""

	func _init(p_group: StringName, p_label: String) -> void:
		group = p_group
		overlay_label = p_label

	func get_overlay_group() -> StringName:
		return group

	func get_overlay_label() -> String:
		return overlay_label

	func get_heatmap() -> Texture2D:
		return null


func test_no_visible_chrome_string_says_terraform_or_landscape() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var strings: Array[String] = _chrome_strings(hud)
	# The drawer title for every mode, including the landscape mode's "Terrain".
	var flyout := hud.get_flyout()
	for mode in GameState.MODE_ORDER:
		flyout.open_with(GameState.get_mode_name(int(mode)))
		strings.append(flyout.get_title_text())
	# The district overview names the active mode too.
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	hud.get_view_panel().get_district_button().pressed.emit()
	strings.append_array(hud.get_modal_host().get_body_lines())
	hud.get_modal_host().close()
	flyout.open_with(&"community")
	# The terrain button itself reads Terrain.
	var switcher := hud.get_mode_switcher()
	var terrain := switcher.get_button(GameState.Mode.LANDSCAPE)
	check_true(terrain != null, "the Terrain mode button exists")
	if terrain != null:
		check_eq(terrain.get_label_text(), "Terrain", "the landscape mode reads Terrain on its button")
	strings.append(ModeSwitcherModule.label_for(GameState.Mode.LANDSCAPE))
	check_true(strings.size() > 0, "the chrome exposes text")
	for text in strings:
		var lowered := text.to_lower()
		check_false(lowered.contains("terraform"), "no chrome string says Terraform: '%s'" % text)
		check_false(lowered.contains("landscape"), "no chrome string says Landscape: '%s'" % text)
	_free_hud()


func test_every_icon_button_has_a_tooltip_and_its_inputmap_key() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var icons: Array = []
	for panel in _chrome_panels(hud):
		_collect_icon_buttons(panel, icons)
	check_true(icons.size() >= 10, "the chrome has its icon buttons (%d)" % icons.size())
	for raw in icons:
		var button := raw as IconButton
		check_true(button != null and not button.tooltip_text.strip_edges().is_empty(),
			"icon button '%s' has a tooltip" % (button.name if button != null else "?"))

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
		[view_buttons[2], &"camera_yaw_left", "Rotate 45°"],
		[view_buttons[3], &"camera_frame", "Frame selection"],
	]
	for entry in mapped:
		var button := entry[0] as IconButton
		var action: StringName = entry[1]
		var label := String(entry[2])
		var key := _expected_key(action)
		check_true(not key.is_empty(), "%s is bound in InputMap" % action)
		check_eq(button.tooltip_text, "%s (%s)" % [label, key], "%s names its key" % label)
		check_true(button.tooltip_text.contains(key), "%s includes its InputMap key" % label)

	# Mode buttons name themselves and their key in full and compact rows.
	var switcher := hud.get_mode_switcher()
	for i in MODE_ACTIONS.size():
		var button := switcher.get_button(int(GameState.MODE_ORDER[i]))
		check_true(button != null, "mode button %d exists" % i)
		if button == null:
			continue
		var key := _expected_key(MODE_ACTIONS[i])
		check_true(not key.is_empty(), "%s is bound in InputMap" % MODE_ACTIONS[i])
		check_eq(button.get_label_text(), MODE_LABELS[i], "mode %d label" % i)
		check_eq(button.tooltip_text, "%s (%s)" % [MODE_LABELS[i], key], "mode tooltip in the full row")
	switcher.set_compact(true)
	for i in MODE_ACTIONS.size():
		var button := switcher.get_button(int(GameState.MODE_ORDER[i]))
		var key := _expected_key(MODE_ACTIONS[i])
		check_eq(button.tooltip_text, "%s (%s)" % [MODE_LABELS[i], key], "mode tooltip in the compact row")
	switcher.set_compact(false)

	# Tool strip: short labels at 1920 px, icons with tooltips at 1280 px.
	hud.layout_for_size(Vector2(1920, 1080))
	check_true(strip.are_labels_visible(), "1920 px shows the tool strip labels")
	var captions: Array[String] = []
	for id: StringName in [&"select", &"eyedropper", &"demolish"]:
		var tool_button := strip.get_tool_button(id)
		check_true(tool_button.is_caption_visible(), "%s shows its label at 1920" % id)
		captions.append(tool_button.get_caption_text())
		check_false(tool_button.tooltip_text.strip_edges().is_empty(), "%s keeps its tooltip" % id)
	check_eq(captions, ["Select", "Sample", "Bulldoze"], "the three short tool labels")
	hud.layout_for_size(Vector2(1280, 720))
	check_false(strip.are_labels_visible(), "1280 px collapses the tool strip to icons")
	for id: StringName in [&"select", &"eyedropper", &"demolish"]:
		var tool_button := strip.get_tool_button(id)
		check_false(tool_button.is_caption_visible(), "%s hides its label at 1280" % id)
		check_false(tool_button.tooltip_text.strip_edges().is_empty(), "%s still has its tooltip" % id)
	check_eq(strip.get_tool_button(&"demolish").tooltip_text, "Bulldoze", "an action-less tool keeps its plain name")
	_free_hud()


func test_meters_show_numbers_that_match_their_values() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var vitals := hud.get_vitals()
	vitals.auto_feed = false
	for text in vitals.get_value_texts():
		check_eq(text, "—", "a meter with no reading shows a dash")

	# An empty district: no residents, so every meter reads "—" and says why.
	vitals.apply_reading({"values": [0.0, 0.0, 0.0, 0.0, 0.0], "residents": 0, "available": true})
	for text in vitals.get_value_texts():
		check_eq(text, "—", "no residents reads as a dash")
	var empty_tips := vitals.get_tooltip_texts()
	check_true(empty_tips[0].contains("no residents"), "the Happy tooltip says there are no residents")
	for tip in empty_tips:
		check_true(tip.contains("Rises"), "every meter tooltip says what raises it: '%s'" % tip)

	# A real reading: the numbers match the animated meter values.
	var reading := {"values": [0.72, 0.5, 0.38, 0.9, 1.0], "residents": 12, "available": true}
	vitals.apply_reading(reading)
	vitals.advance_meters(1.0)
	var texts := vitals.get_value_texts()
	var meters := vitals.get_meters()
	check_eq(texts, ["72%", "50%", "38%", "90%", "100%"], "the meter numbers are the reading in percent")
	for i in meters.size():
		check_eq(texts[i], "%d%%" % roundi(meters[i].value * 100.0), "meter %d number matches its value" % i)
	var tips := vitals.get_tooltip_texts()
	check_eq(tips[0].get_slice("\n", 0), "Happy · 72%", "the Happy tooltip starts with its reading")
	check_true(tips[2].contains("school and a library"), "the School tooltip names its real inputs")
	check_true(tips[3].contains("industry and busy roads"), "the Green tooltip names its real inputs")
	check_true(tips[4].contains("water network"), "the Water tooltip names its real inputs")

	# The number shows the reading at once while the pips animate to it.
	vitals.set_vitals([0.5, 0.5, 0.5, 0.5, 0.5])
	vitals.advance_meters(0.11)
	check_true(vitals.is_animating(), "the pips are still animating")
	for i in meters.size():
		check_eq(vitals.get_value_texts()[i], "50%", "meter %d number shows the reading" % i)
		check_eq(vitals.get_value_texts()[i], "%d%%" % roundi(vitals.get_targets()[i] * 100.0),
			"meter %d number matches its target value" % i)
	_free_hud()


func test_a_meter_click_toggles_its_overlay_through_overlay_service() -> void:
	_reset_core()
	var saved_provider: Array = []
	var saved_active: Array[bool] = []
	for i in METER_OVERLAYS.size():
		var id := METER_OVERLAYS[i]
		saved_provider.append(OverlayService.get_provider(id))
		saved_active.append(OverlayService.is_active(id))
		OverlayService.set_overlay(id, false)
		var group: StringName = &"grids" if id == &"grids" else &"info"
		OverlayService.register_provider(id, FakeOverlay.new(group, METER_LABELS[i]))
	var hud := _make_hud()
	if hud == null:
		_restore_overlays(saved_provider, saved_active)
		return
	var vitals := hud.get_vitals()
	vitals.auto_feed = false
	var toggled: Array = []
	var listener := func(id: StringName, enabled: bool) -> void: toggled.append([id, enabled])
	EventBus.overlay_toggled.connect(listener)
	var rows := vitals.get_meter_rows()
	check_eq(rows.size(), 5, "one clickable row per meter")
	for i in rows.size():
		var expected := METER_OVERLAYS[i]
		check_eq(vitals.overlay_id_for_meter(i), expected, "meter %d maps to %s" % [i, expected])
		for id in METER_OVERLAYS:
			OverlayService.set_overlay(id, false)
		toggled.clear()
		rows[i].pressed.emit()
		check_true(OverlayService.is_active(expected), "clicking meter %d turns on %s" % [i, expected])
		var found := false
		for entry in toggled:
			if StringName(entry[0]) == expected and bool(entry[1]):
				found = true
		check_true(found, "the overlay signal fired for %s" % expected)
		check_true(rows[i].button_pressed, "meter %d shows its overlay as on" % i)
		# A second click turns the same overlay off again.
		rows[i].pressed.emit()
		check_false(OverlayService.is_active(expected), "clicking meter %d again turns %s off" % [i, expected])
		check_false(rows[i].button_pressed, "meter %d shows its overlay as off" % i)

	# The view panel names the overlay the Happy meter switched on.
	OverlayService.set_overlay(&"land_value", false)
	rows[0].pressed.emit()
	check_eq(hud.get_view_panel().get_overlay_label(), "Land value", "the view panel shows the opened overlay")
	rows[0].pressed.emit()
	EventBus.overlay_toggled.disconnect(listener)
	_free_hud()
	_restore_overlays(saved_provider, saved_active)


func test_meter_tooltip_says_show_or_hide_with_the_overlay_state() -> void:
	_reset_core()
	var saved_provider: Array = []
	var saved_active: Array[bool] = []
	for i in METER_OVERLAYS.size():
		var id := METER_OVERLAYS[i]
		saved_provider.append(OverlayService.get_provider(id))
		saved_active.append(OverlayService.is_active(id))
		OverlayService.set_overlay(id, false)
		var group: StringName = &"grids" if id == &"grids" else &"info"
		OverlayService.register_provider(id, FakeOverlay.new(group, METER_LABELS[i]))
	var hud := _make_hud()
	if hud == null:
		_restore_overlays(saved_provider, saved_active)
		return
	var vitals := hud.get_vitals()
	vitals.auto_feed = false
	var rows := vitals.get_meter_rows()
	check_true(vitals.get_tooltip_texts()[0].ends_with("Click to show the Land value overlay."), "an off overlay offers to show it")
	rows[0].pressed.emit()
	check_true(OverlayService.is_active(&"land_value"), "the first click opens Land value")
	check_true(vitals.get_tooltip_texts()[0].ends_with("Click to hide the Land value overlay."), "the open overlay says a click hides it")
	check_false(vitals.get_tooltip_texts()[0].contains("Click to show"), "and no longer says show")
	rows[0].pressed.emit()
	check_true(vitals.get_tooltip_texts()[0].ends_with("Click to show the Land value overlay."), "closing it offers to show it again")
	# A toggle from anywhere else (picker, strip, event) refreshes the same tooltip.
	OverlayService.set_overlay(&"safety", true)
	check_true(vitals.get_tooltip_texts()[1].ends_with("Click to hide the Safety overlay."), "a remote toggle refreshes the meter tooltip")
	OverlayService.set_overlay(&"safety", false)
	check_true(vitals.get_tooltip_texts()[1].ends_with("Click to show the Safety overlay."), "and refreshes it again when it closes")
	_free_hud()
	_restore_overlays(saved_provider, saved_active)


func test_a_meter_without_a_provider_has_no_clickable_look() -> void:
	_reset_core()
	var saved_provider: Array = []
	var saved_active: Array[bool] = []
	for i in METER_OVERLAYS.size():
		var id := METER_OVERLAYS[i]
		saved_provider.append(OverlayService.get_provider(id))
		saved_active.append(OverlayService.is_active(id))
		OverlayService.set_overlay(id, false)
		OverlayService.unregister_provider(id)
	var hud := _make_hud()
	if hud == null:
		_restore_overlays(saved_provider, saved_active)
		return
	var vitals := hud.get_vitals()
	vitals.auto_feed = false
	var rows := vitals.get_meter_rows()
	check_eq(rows.size(), 5, "all five meters stay visible without providers")
	for i in rows.size():
		var row := rows[i]
		check_eq(row.mouse_default_cursor_shape, Control.CURSOR_ARROW, "meter %d has an arrow cursor, not a pointing hand" % i)
		var hover := row.get_theme_stylebox("hover") as StyleBoxFlat
		check_true(hover != null and hover.bg_color.a == 0.0, "meter %d has no hover fill" % i)
		check_false(vitals.get_tooltip_texts()[i].contains("Click to "), "meter %d does not promise a click" % i)
		row.pressed.emit()
		check_false(row.button_pressed, "pressing meter %d does nothing" % i)
		check_false(OverlayService.is_active(METER_OVERLAYS[i]), "and turns no overlay on" % i)
	# A provider that registers later brings the clickable look back on the next feed.
	OverlayService.register_provider(&"land_value", FakeOverlay.new(&"info", "Land value"))
	vitals.auto_feed = true
	vitals.advance(1.0)
	vitals.auto_feed = false
	check_eq(rows[0].mouse_default_cursor_shape, Control.CURSOR_POINTING_HAND, "a live provider restores the pointing hand")
	var live_hover := rows[0].get_theme_stylebox("hover") as StyleBoxFlat
	check_true(live_hover != null and live_hover.bg_color.a > 0.0, "and the hover fill")
	check_true(vitals.get_tooltip_texts()[0].ends_with("Click to show the Land value overlay."), "and the click line")
	check_eq(rows[1].mouse_default_cursor_shape, Control.CURSOR_ARROW, "a meter still without a provider stays plain")
	rows[0].pressed.emit()
	check_true(OverlayService.is_active(&"land_value"), "the restored meter toggles its overlay")
	# Losing the provider while its overlay is on also clears the look and the press.
	OverlayService.unregister_provider(&"land_value")
	check_eq(rows[0].mouse_default_cursor_shape, Control.CURSOR_ARROW, "a removed provider clears the pointing hand")
	var gone_hover := rows[0].get_theme_stylebox("hover") as StyleBoxFlat
	check_true(gone_hover != null and gone_hover.bg_color.a == 0.0, "and the hover fill")
	check_false(rows[0].button_pressed, "and the pressed state")
	check_false(vitals.get_tooltip_texts()[0].contains("Click to "), "and the click line")
	_free_hud()
	OverlayService.unregister_provider(&"land_value")
	_restore_overlays(saved_provider, saved_active)


func test_regions_and_clock_hold_at_three_resolutions() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	for viewport in SIZES:
		hud.size = viewport
		hud.layout_for_size(viewport)
		var view := hud.get_view_panel()
		var strip := hud.get_tool_strip()
		var money := hud.get_money_panel()
		var left := hud.get_bottom_bar()
		var status := hud.get_status_panel()
		var catalog := hud.get_catalog_rect()
		check_eq(view.position, Vector2.ZERO, "view panel top-left at %s" % viewport)
		check_almost(money.position.x + money.size.x, viewport.x, 0.5, "money top-right at %s" % viewport)
		check_almost(money.position.y, 0.0, 0.5, "money on the top edge at %s" % viewport)
		check_almost(strip.position.x + strip.size.x * 0.5, viewport.x * 0.5, 1.0, "strip centred at %s" % viewport)
		check_almost(left.position.x, 0.0, 0.5, "map block on the left edge at %s" % viewport)
		check_almost(left.position.y + left.size.y, viewport.y, 0.5, "map block on the bottom edge at %s" % viewport)
		check_almost(left.size.y, float(Tokens.BOTTOM_PANEL_H), 0.5, "bottom panel one height at %s" % viewport)
		check_almost(status.position.x + status.size.x, viewport.x, 0.5, "status block on the right edge at %s" % viewport)
		check_almost(status.size.y, float(Tokens.BOTTOM_PANEL_H), 0.5, "status block one height at %s" % viewport)
		check_almost(catalog.position.x, left.size.x, 0.5, "catalog starts at the map block at %s" % viewport)
		check_almost(catalog.end.x, status.position.x, 0.5, "catalog ends at the status block at %s" % viewport)
		check_true(catalog.size.x > 300.0, "catalog keeps room at %s" % viewport)
		check_eq(strip.are_labels_visible(), viewport.x >= ToolStrip.LABELS_MIN_WIDTH,
			"tool strip labels follow the width at %s" % viewport)
		var rects := {
			"view": Rect2(view.position, view.size),
			"strip": Rect2(strip.position, strip.size),
			"money": Rect2(money.position, money.size),
			"left": Rect2(left.position, left.size),
			"status": Rect2(status.position, status.size),
		}
		var names: Array = rects.keys()
		for i in names.size():
			var a: Rect2 = rects[names[i]]
			check_true(a.position.x >= -0.5 and a.position.y >= -0.5
				and a.end.x <= viewport.x + 0.5 and a.end.y <= viewport.y + 0.5,
				"%s stays on screen at %s" % [names[i], viewport])
			for j in range(i + 1, names.size()):
				var b: Rect2 = rects[names[j]]
				check_false(a.grow(-0.5).intersects(b.grow(-0.5)),
					"%s and %s do not overlap at %s" % [names[i], names[j], viewport])

	# F17: the date and day/time lines are at least body size, readable at 1280.
	var money_panel := hud.get_money_panel()
	var date_label := money_panel.get_date_label()
	var time_label := money_panel.get_time_label()
	check_true(date_label != null and time_label != null, "the money panel exposes its clock labels")
	if date_label != null and time_label != null:
		check_true(date_label.get_theme_font_size("font_size") >= Tokens.FS_BODY, "the date is at least body size")
		check_true(time_label.get_theme_font_size("font_size") >= Tokens.FS_BODY, "the time is at least body size")
		check_true(date_label.text.strip_edges().length() > 0, "the date is shown")
		check_true(time_label.text.strip_edges().length() > 0, "the time is shown")
		check_true(date_label.is_visible_in_tree() and time_label.is_visible_in_tree(), "the clock is visible")
	_free_hud()


# --- helpers ------------------------------------------------------------------

## Every visible text and tooltip of the chrome panels, except the catalog body
## (FlyoutContent owns its names; UX2.2). The drawer title is collected too.
func _chrome_strings(hud: HUDRoot) -> Array[String]:
	var out: Array[String] = []
	for panel in _chrome_panels(hud):
		if panel == hud.get_flyout():
			continue
		_collect_control_strings(panel, out)
	out.append(hud.get_flyout().get_title_text())
	return out


func _collect_control_strings(node: Node, out: Array[String]) -> void:
	for child in node.get_children():
		var control := child as Control
		if control is Label:
			out.append((control as Label).text)
		elif control is ModeButton:
			out.append((control as ModeButton).get_label_text())
			out.append(control.tooltip_text)
		elif control is Button:
			out.append((control as Button).text)
			out.append(control.tooltip_text)
		elif control != null:
			out.append(control.tooltip_text)
		_collect_control_strings(child, out)


func _chrome_panels(hud: HUDRoot) -> Array[Control]:
	return [
		hud.get_view_panel(), hud.get_tool_strip(), hud.get_money_panel(),
		hud.get_status_panel(), hud.get_bottom_bar(), hud.get_flyout(),
		hud.get_modal_host(), hud.get_increment_popover(), hud.get_toast_stack(),
	]


func _collect_icon_buttons(node: Node, out: Array) -> void:
	for child in node.get_children():
		if _matches_type(child, "IconButton"):
			out.append(child)
		_collect_icon_buttons(child, out)


func _matches_type(node: Node, type_name: String) -> bool:
	if node.is_class(type_name):
		return true
	var script := node.get_script() as Script
	while script != null:
		if String(script.get_global_name()) == type_name:
			return true
		script = script.get_base_script()
	return false


## The first key or mouse control of an InputMap action, in player words. Read
## independently of ShortcutText so the test proves the tooltip follows InputMap.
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


func _restore_overlays(saved_provider: Array, saved_active: Array[bool]) -> void:
	for i in METER_OVERLAYS.size():
		var id := METER_OVERLAYS[i]
		OverlayService.set_overlay(id, false)
		var previous: Variant = saved_provider[i]
		if previous != null and is_instance_valid(previous):
			OverlayService.register_provider(id, previous)
			if bool(saved_active[i]):
				OverlayService.set_overlay(id, true)
		else:
			OverlayService.unregister_provider(id)


func _reset_core() -> void:
	_free_hud()
	CommandStack.clear()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.COMMUNITY)
	# The strip width follows the district name; never inherit a scenario's name
	# from an earlier test in the same process.
	GameState.district_name = "Blockscape"
	GameState.scenario_id = &"sandbox"
	GameClock.reset(1)
	GridManager.reset()
	EconomyManager.reset()


func _make_hud() -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		return null
	var packed := load("res://ui/HUDRoot.tscn") as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return null
	var hud := packed.instantiate() as HUDRoot
	root.add_child(hud)
	hud.layout_for_size(Vector2(1280, 720))
	_hud = hud
	return hud


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.free()
	_hud = null
