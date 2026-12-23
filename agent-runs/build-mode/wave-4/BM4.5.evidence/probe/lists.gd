extends "settings.gd"
## Through Input, as the system does it: a popup ignores the release of the click that opened it
## only if Input knows the button is down.
## lists.gd <percent> : a plain click (100 ms) on every drop-down of Settings > Graphics


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	var drawer: FlyoutDrawer = (get_tree().root.find_children("*", "HUDRoot", true, false)[0]).get_flyout()
	drawer.open_with(&"settings")
	await frames(10)
	drawer.select_tab(&"graphics")
	await frames(20)
	for list: OptionButton in drawer._tiles.find_children("*", "OptionButton", true, false):
		for hold: float in [0.03, 0.1, 0.2]:
			await _reach(drawer, list)
			list.select(list.item_count - 1)
			var before := list.selected
			var at := list.get_global_rect().get_center()
			move_to(at)
			await frames(5)
			_press(at, true)
			await get_tree().create_timer(hold).timeout
			_press(at, false)
			await frames(20)
			var popup := list.get_popup()
			print("INFO %s, %d ms: list %s at %s, was %d now %d" % [list.get_item_text(0), hold * 1000, "open" if popup.visible else "SHUT", Rect2(popup.position, popup.size), before, list.selected])
			popup.hide()
			await frames(10)


func _press(at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	event.position = get_tree().root.get_final_transform() * at
	event.global_position = event.position
	Input.parse_input_event(event)
	Input.flush_buffered_events()
