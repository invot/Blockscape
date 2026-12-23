extends "../../wave-3/BM3.3.evidence/scenario.gd"
## BM4.4 against the real services: brush values, plant detail, reduced motion,
## the info card giving way, and the drag readout with the pending price.
## Args: UI scale in percent.


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	var hud_root := get_tree().root.find_children("*", "HUDRoot", true, false)[0] as Control
	var drawer: FlyoutDrawer = hud_root.get_flyout()
	await _card(hud_root)
	await _brush(drawer)
	await _environment(drawer)
	await _drag()


func _card(hud_root: Control) -> void:
	SelectionService.set_selection(lots()[0])
	await frames(30)
	var card: InspectorCard = hud_root.get_inspector()
	check(card.visible, "the lot's card shows")
	await shot("card_%d" % percent)
	await _shift(true)
	check(not card.visible, "Shift hides it")
	await _shift(false)
	check(card.visible, "it returns")
	SelectionService.clear_selection()
	await frames(20)


func _shift(down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SHIFT
	event.physical_keycode = KEY_SHIFT
	event.pressed = down
	event.shift_pressed = down
	get_tree().root.push_input(event, true)
	await frames(10)


func _bar() -> Control:
	return get_tree().root.find_children("ToolOptionsBar", "", true, false)[0]


func _brush_tile(drawer: FlyoutDrawer, id: StringName, label: String) -> void:
	drawer.open_with(&"landscape")
	await frames(10)
	EventBus.action_requested.emit(&"tool:terrain_brush", null)
	await frames(5)
	ToolService.set_option(&"mode", label)
	await frames(20)


func _option(id: StringName) -> Variant:
	for spec: ToolOption in ToolService.get_active_tool().get_option_specs():
		if spec.id == id:
			return "%s %s" % [spec.label, spec.value]
	return "-"


func _brush(drawer: FlyoutDrawer) -> void:
	await _brush_tile(drawer, &"woodland", "Woodland")
	ToolService.set_option(&"radius", 20.0)
	ToolService.set_option(&"strength", 0.4)
	var at := get_tree().root.get_visible_rect().size * Vector2(0.5, 0.3)
	move_to(at)
	await frames(30)
	var bar := _bar()
	print("INFO brush woodland: %s, %s; bar visible %s rect %s" % [_option(&"radius"), _option(&"strength"), bar.visible, bar.call("get_bar_rect")])
	var options := bar.get_node("ToolSettings") as Button
	print("INFO summary '%s' at %s" % [options.text.replace("\n", " / "), options.get_global_rect()])
	await press(options)
	await frames(20)
	print("INFO options panel %s" % [bar.call("get_bar_rect")])
	await shot("brush_%d" % percent)
	for id: StringName in [&"radius", &"strength"]:
		var control: Control = bar.call("get_option_control", id)
		check(control != null and control.is_visible_in_tree() and get_tree().root.get_visible_rect().grow(0.5).encloses(control.get_global_rect()), "%s control reachable" % id)
	await press(options)
	await _brush_tile(drawer, &"raise", "Raise")
	print("INFO brush raise: %s, %s" % [_option(&"radius"), _option(&"strength")])
	await _brush_tile(drawer, &"woodland", "Woodland")
	print("INFO brush woodland again: %s, %s" % [_option(&"radius"), _option(&"strength")])
	check(_option(&"radius") == "Radius 20.0", "the planting radius is kept")
	move_to(at)
	await frames(5)
	button(at, MOUSE_BUTTON_LEFT, true)
	await frames(3)
	button(at, MOUSE_BUTTON_LEFT, false)
	await frames(60)
	ToolService.deactivate()
	drawer.close()
	await frames(10)


func _cover() -> Node:
	return ServiceLocator.get_service(&"ground_cover")


func _planted() -> int:
	return TerrainService.get_canvas().get_cover_image().get_data().hex_encode().hash() \
		if TerrainService.get_canvas().has_method("get_cover_image") else 0


func _environment(drawer: FlyoutDrawer) -> void:
	var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
	var cover := _cover()
	var camera := WorldRefs.current.camera as RTSCamera3D
	for i in 14:
		camera.zoom_by_at(0.8, get_tree().root.get_visible_rect().size * 0.5)
		await frames(3)
	await frames(60)
	check(environment != null and cover != null, "both services are there")
	cover.call("flush")
	await frames(30)
	var high: Dictionary = cover.call("get_stats")
	drawer.open_with(&"settings")
	await frames(10)
	drawer.select_tab(&"graphics")
	await frames(20)
	var near: Vector2i = GroundCover.tile_of(Vector2(camera.global_position.x, camera.global_position.z - 15.0))
	for tile: Vector2i in cover.get("_tiles").keys():
		if not (cover.call("get_tile_plants", tile) as Dictionary).is_empty():
			near = tile
			break
	var planting := var_to_str(cover.call("get_tile_plants", near))
	var quality := drawer.get_setting_control(&"graphics_plant_detail") as OptionButton
	check(quality != null and quality.selected == 2, "plant detail card reads High")
	var pages := 0
	while quality != null and not drawer._tiles.get_global_rect().grow(1.0).encloses(quality.get_global_rect()) and pages < 4:
		await press(drawer._scroll_forward)
		await frames(20)
		pages += 1
	await shot("detail_%d" % percent)
	button(quality.get_global_rect().get_center(), MOUSE_BUTTON_LEFT, true)
	await frames(10)
	var popup := quality.get_popup()
	check(popup.visible, "the list opens with a press")
	button(quality.get_global_rect().get_center(), MOUSE_BUTTON_LEFT, false)
	popup.hide()
	quality.select(0)
	quality.item_selected.emit(0)
	await frames(90)
	var low: Dictionary = cover.call("get_stats")
	print("INFO cover high %s\nINFO cover low %s" % [high, low])
	check(environment.get_quality() == &"low", "service holds low")
	check(low["drawn"] < high["drawn"], "fewer plants drawn")
	await shot("low_%d" % percent)
	environment.set_quality(&"high")
	await frames(90)
	var back: Dictionary = cover.call("get_stats")
	print("INFO cover back %s" % back)
	cover.call("flush")
	check(planting.length() > 4 and var_to_str(cover.call("get_tile_plants", near)) == planting, "the same plants after low and back (%d chars)" % planting.length())

	drawer.select_tab(&"accessibility")
	await frames(10)
	check(drawer.get_setting_control(&"access_reduced_motion") == null, "motion is not under Accessibility")
	drawer.select_tab(&"graphics")
	await frames(20)
	var still := drawer.get_setting_control(&"access_reduced_motion") as CheckButton
	pages = 0
	while still != null and not drawer._tiles.get_global_rect().grow(1.0).encloses(still.get_global_rect()) and pages < 4:
		await press(drawer._scroll_forward)
		await frames(20)
		pages += 1
	await shot("motion_%d" % percent)
	var clock := GameClock.speed_index
	await press(still)
	check(environment.is_reduced_motion(), "a click reduces motion")
	check(GameClock.speed_index == clock, "the game clock is untouched")
	await press(still)
	check(not environment.is_reduced_motion(), "a second click restores it")
	drawer.close()
	await frames(10)


func _drag() -> void:
	await _open(null, lots()[1].id)
	session.request_action(&"set_tool", {"value": &"select"})
	session.select_mass(int(session.plan.masses[0]["id"]))
	await frames(20)
	var area := BlockMass.area(session.plan.masses[0])
	var before := hud._cost.text
	var from := grip(&"side", 1)
	if from.x < 0:
		from = grip(&"side")
	await hold(from, from + Vector2(90, 30))
	read("resize")
	print("INFO price before '%s' held '%s %s' area was %s" % [before, hud._cost_caption.text, hud._cost.text, area])
	check(hud._cost.text != before, "the pending price follows the drag")
	check(not hud._readout.get_global_rect().has_point(from + Vector2(90, 30)), "readout is off the pointer")
	await shot("drag_%d" % percent)
	await key(KEY_ESCAPE)
	await release(from + Vector2(90, 30))
	check(hud._cost.text == before, "Esc restores the price")
	builder.close()
