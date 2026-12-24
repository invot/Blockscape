extends "plants.gd"
## Every drop-down of the porch, trellis and plant cards opened by a click at 100 and 150 %:
## the list must stay open and must not lie over its own button. Args: UI scale.

func run() -> void:
	percent = int(arg(1, "150"))
	await start_sandbox(false)
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	await frames(20)
	var seen_menus := 0
	var above := 0
	for tab: Variant in panel().tabs:
		await press(panel().tabs[tab][0], "tab %s" % tab)
		for menu: OptionButton in panel().find_children("*", "OptionButton", true, false):
			if not menu.is_visible_in_tree():
				continue
			if menu.disabled:
				print("INFO %s %s is switched off" % [tab, menu.get_parent().name])
				continue
			await seen(menu)
			await click(menu.get_global_rect().get_center())
			await frames(12)
			var popup := menu.get_popup()
			var button_at := menu.get_screen_transform() * Rect2(Vector2.ZERO, menu.size)
			var list := Rect2(Vector2(popup.position), Vector2(popup.size))
			check(popup.visible and not list.intersects(button_at.grow(-2.0)), "%s %s: list %s button %s" % [tab, menu.get_parent().name, list, button_at])
			seen_menus += 1
			above += int(list.position.y < button_at.position.y)
			if list.position.y < button_at.position.y:
				await shot("menu_above_%d" % percent)
			popup.hide()
			await frames(5)
	# The wall's own opening list, and any other of the inspector, scrolled to the card's end.
	session.select_attachment(0)
	await view(-1.45, 0.25, 17.0, Vector3(0, 2, 3))
	await _pick_bay(Vector3i(0, 0, 1), 3)
	await press_text("Surface")
	await press(hud._tabs[&"exterior"][0], "Exterior tab")
	for menu: OptionButton in hud._inspector.find_children("*", "OptionButton", true, false):
		if not menu.is_visible_in_tree() or menu.disabled:
			continue
		await seen(menu)
		await click(menu.get_global_rect().get_center())
		await frames(12)
		var popup := menu.get_popup()
		var button_at := menu.get_screen_transform() * Rect2(Vector2.ZERO, menu.size)
		var list := Rect2(Vector2(popup.position), Vector2(popup.size))
		check(popup.visible and not list.intersects(button_at.grow(-2.0)), "wall: list %s button %s, screen %s" % [list, button_at, get_viewport().get_visible_rect().size])
		seen_menus += 1
		above += int(list.position.y < button_at.position.y)
		await shot("menu_wall_%d" % percent)
		popup.hide()
	print("RESULT menus %d, opened above %d, faults %d" % [seen_menus, above, faults])
