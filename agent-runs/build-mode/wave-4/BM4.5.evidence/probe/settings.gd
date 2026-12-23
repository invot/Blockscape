extends "res://agent-runs/build-mode/wave-4/BM4.4.evidence/nature.gd"
## settings.gd <percent> set | back   : plant detail and motion by pointer, then after a restart


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	var service: EnvironmentService = ServiceLocator.get_service(&"environment")
	var drawer: FlyoutDrawer = (get_tree().root.find_children("*", "HUDRoot", true, false)[0]).get_flyout()
	if arg(2) == "back":
		check(service.get_quality() == &"low" and service.is_reduced_motion(), "kept after a restart: %s, reduced %s" % [service.get_quality(), service.is_reduced_motion()])
	else:
		check(service.get_quality() == EnvironmentService.DEFAULT_QUALITY and not service.is_reduced_motion(), "first start: %s, full motion" % service.get_quality())
		await _apart(drawer)
	drawer.open_with(&"settings")
	await frames(10)
	drawer.select_tab(&"graphics")
	await frames(20)
	var detail := drawer.get_setting_control(&"graphics_plant_detail") as OptionButton
	var motion := drawer.get_setting_control(&"access_reduced_motion") as CheckButton
	check(detail.get_item_text(detail.selected).to_lower() == String(service.get_quality()), "the card reads %s" % detail.get_item_text(detail.selected))
	check(motion.button_pressed == service.is_reduced_motion(), "the motion card agrees")
	if arg(2) == "back":
		await shot("settings_back_%d" % percent)
		return
	await _reach(drawer, detail)
	button(detail.get_global_rect().get_center(), MOUSE_BUTTON_LEFT, true)
	await frames(3)
	button(detail.get_global_rect().get_center(), MOUSE_BUTTON_LEFT, false)
	await frames(10)
	var popup := detail.get_popup()
	var onscreen := Rect2(popup.position, popup.size)
	check(popup.visible and get_tree().root.get_visible_rect().grow(1).encloses(onscreen), "the list is open and on screen %s" % onscreen)
	await shot("settings_list_%d" % percent)
	# Up to Low and Enter, as a player with a keyboard does.
	popup.set_focused_item(0)
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.physical_keycode = KEY_ENTER
	enter.pressed = true
	popup.push_input(enter)
	await frames(30)
	check(service.get_quality() == &"low", "Low chosen from the list: %s" % service.get_quality())
	popup.hide()
	await _reach(drawer, motion)
	await press(motion)
	check(service.is_reduced_motion(), "a click reduces motion")
	await frames(60)


func _reach(drawer: FlyoutDrawer, control: Control) -> void:
	for i in 5:
		if drawer._tiles.get_global_rect().grow(1.0).encloses(control.get_global_rect()):
			return
		await press(drawer._scroll_forward)
		await frames(20)
	check(false, "the card can be scrolled into view")


## Sculpt strength and planting density are two values.
func _apart(drawer: FlyoutDrawer) -> void:
	await _brush_tile(drawer, &"raise", "Raise")
	ToolService.set_option(&"strength", 0.8)
	var sculpt: Variant = _option(&"strength")
	await _brush_tile(drawer, &"woodland", "Woodland")
	ToolService.set_option(&"strength", 0.3)
	var plant: Variant = _option(&"strength")
	await _brush_tile(drawer, &"raise", "Raise")
	var again: Variant = _option(&"strength")
	await _brush_tile(drawer, &"woodland", "Woodland")
	check(again == sculpt and _option(&"strength") == plant and sculpt != plant, "apart: '%s' and '%s'" % [sculpt, plant])
	ToolService.deactivate()
	drawer.close()
	await frames(10)
