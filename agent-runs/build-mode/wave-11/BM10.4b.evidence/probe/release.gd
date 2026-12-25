extends "repairs.gd"
## Price, reason, Apply, undo/redo and swatch ticks after a released drag, undo and redo:
## what the HUD shows against a second HUD painted from nothing.


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	lot = lots()[2]
	house = build_on(lot, design("Cottage", [[Rect2(0, 0, 9, 7), 0, 2, {}]]))
	await open()
	session.select_mass(1)
	builder.frame_building()
	await frames(20)
	var start := read("opened")
	var from: Vector2 = handle_at(builder, 1)
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	var to := from + Vector2(60, 0)
	for i in 8:
		move_to(from.lerp(to, (i + 1) / 8.0), MOUSE_BUTTON_MASK_LEFT, (to - from) / 8.0)
		await frames(3)
	button(to, MOUSE_BUTTON_LEFT, false)
	await frames(5)
	var released := read("released")
	check(released != start and released.apply and released.undo, "7: released: price, reason, Apply, undo are the new ones")
	session.request_action(&"undo")
	await frames(5)
	var undone := read("undone")
	check(not undone.apply and undone.redo and undone.price == start.price, "7: after undo as opened, redo on")
	session.request_action(&"redo")
	await frames(5)
	var redone := read("redone")
	check(redone.price == released.price and redone.apply and not redone.redo, "7: after redo as released")
	var colour := func() -> Array:
		var out: Array = []
		for id: StringName in hud._paint_buttons:
			if (hud._paint_buttons[id] as Button).get_theme_stylebox("normal").border_width_left > 1:
				out.append(id)
		return out
	var was: Array = colour.call()
	var other: StringName = &""
	for id: StringName in hud._paint_buttons:
		if not id in was:
			other = id
			break
	hud._set_part("paint", other)
	await frames(5)
	check(colour.call() == [other], "7: the chosen colour is ringed %s" % [colour.call()])
	session.request_action(&"undo")
	await frames(5)
	check(colour.call() == was, "7: undo puts the ring back %s %s" % [was, colour.call()])
	session.request_action(&"redo")
	await frames(5)
	check(colour.call() == [other], "7: redo rings it again")


func read(tag: String) -> Dictionary:
	var words: Array = []
	for label: Label in hud._status_panel.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			words.append(label.text)
	var apply: Button = null
	for one: Button in hud._top_panel.find_children("*", "Button", true, false):
		var text := one.text
		for label: Label in one.find_children("*", "Label", true, false):
			text += label.text
		if text.contains("Apply"):
			apply = one
	var out := {"price": "%s %s" % [hud._cost_caption.text, hud._cost.text], "status": words,
		"apply": apply != null and not apply.disabled, "undo": not hud._undo.disabled, "redo": not hud._redo.disabled}
	print("INFO %s %s" % [tag, out])
	return out
