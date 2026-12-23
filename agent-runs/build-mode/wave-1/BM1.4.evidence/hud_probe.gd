extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM1.4 toolbar in the real window. Run through run.sh; args: <tag>.

var tag := ""


func run() -> void:
	tag = arg(1, "720")
	await start_sandbox(false)
	print("INFO window %s canvas %s" % [DisplayServer.window_get_size(), get_tree().root.get_visible_rect().size])
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(90_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	var free := lots()
	var built := build_on(free[0], cottage())
	lane.open_builder(built)
	var builder := lane.get_builder()
	var hud := BlockBuilderHud.find_registered()
	await frames(40)
	var session := builder.session
	session.select_mass(0)
	await frames(10)
	_report("empty", hud)
	await shot("%s_1_empty" % tag)

	session.select_mass(1)
	await frames(10)
	_report("selected", hud)
	await shot("%s_2_selected" % tag)

	# A drag the plan refuses: pull the main block's side far out.
	var from := handle_at(builder, 3)
	var way := handle_at(builder, 1).direction_to(from)
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	var at := from
	for i in range(1, 30):
		at = from - way * 25.0 * i
		if at.x < 8 or at.y < 8 or at.x > get_tree().root.get_visible_rect().size.x - 8:
			break
		move_to(at, MOUSE_BUTTON_MASK_LEFT, -way * 25.0)
		await frames(1)
		if hud._blocked.visible:
			break
	await frames(6)
	check(not session.get_snapshot().is_empty(), "drag live")
	print("INFO gesture %s blocked=%s '%s'" % [builder.get("session").get("gesture"), hud._blocked.visible, hud._info.text])
	await shot("%s_3_drag" % tag)
	await key(KEY_ESCAPE)
	button(at, MOUSE_BUTTON_LEFT, false)
	await frames(5)

	session.select_mass(1)
	session.set_mass(1, {"floors": 3})
	hud.show_tab(&"exterior")
	hud._name_edit.grab_focus()
	await frames(90)
	await shot("%s_4_edited" % tag)
	hud._name_edit.release_focus()

	await key(KEY_ESCAPE)
	await key(KEY_ESCAPE)
	builder.request_close()
	await frames(10)
	print("INFO closed open=%s" % builder.is_open())
	if builder.is_open():
		builder.close()
	lane.open_builder(built)
	await frames(40)
	print("INFO reopened recovery=%s" % builder.session.get_snapshot().get("recovery", {}))
	builder.session.select_mass(1)
	hud.show_tab(&"finish")
	await frames(10)
	_report("reopened", hud)
	await shot("%s_5_recovered" % tag)

	# Integrated: a drag released over the panel, orbit, undo, redo, a cancelled
	# second gesture, one Apply, one charge, one undo.
	session = builder.session
	var before := session.plan.to_dict()
	var side := handle_at(builder, 3)
	var target := hud._inspector.get_global_rect().get_center()
	move_to(side)
	await frames(2)
	button(side, MOUSE_BUTTON_LEFT, true)
	for i in range(1, 9):
		move_to(side.lerp(target, i / 8.0), MOUSE_BUTTON_MASK_LEFT, (target - side) / 8.0)
		await frames(1)
	print("INFO over panel: held=%s alpha=%.2f info='%s'" % [session.gesture.get("held", false), hud._inspector.modulate.a, hud._info.text])
	await shot("%s_6_over_panel" % tag)
	button(target, MOUSE_BUTTON_LEFT, false)
	await frames(6)
	check(hud._inspector.modulate.a == 1.0 and not hud._blocked.visible, "release over the panel restores it")
	var view := get_tree().root.get_visible_rect().size
	var spot := view * Vector2(0.3, 0.3)
	move_to(spot)
	button(spot, MOUSE_BUTTON_MIDDLE, true)
	move_to(spot + Vector2(80, 0), MOUSE_BUTTON_MASK_MIDDLE, Vector2(80, 0))
	await frames(2)
	button(spot + Vector2(80, 0), MOUSE_BUTTON_MIDDLE, false)
	await frames(5)
	var edited := session.plan.to_dict()
	if edited != before:
		await key(KEY_Z, true)
		check(session.plan.to_dict() == before, "one undo returns the drag")
		await key(KEY_Y, true)
		check(session.plan.to_dict() == edited, "one redo restores it")
	else:
		print("INFO the drag over the panel changed nothing")
	side = handle_at(builder, 1)
	move_to(side)
	await frames(2)
	button(side, MOUSE_BUTTON_LEFT, true)
	move_to(side + Vector2(60, 0), MOUSE_BUTTON_MASK_LEFT, Vector2(60, 0))
	await frames(2)
	await key(KEY_ESCAPE)
	button(side + Vector2(60, 0), MOUSE_BUTTON_LEFT, false)
	check(session.plan.to_dict() == edited, "Esc cancels the second gesture")
	await key(KEY_Z, true) # back to the design that fits the lot
	await frames(10)
	var funds := EconomyManager.get_balance_cents()
	var steps := CommandStack.get_undo_count()
	var charge := int(session.site_status.get("charge_cents", 0))
	await press_button("Apply changes")
	if builder.is_open() and builder.session.get_snapshot().get("can_build", false):
		print("INFO first press said: ", (hud._message.get_node("Text") as Label).text)
		await shot("%s_7_warning" % tag)
		await press_button("Apply changes")
	await frames(20)
	check(CommandStack.get_undo_count() == steps + 1, "one Apply is one district step")
	check(EconomyManager.get_balance_cents() == funds - charge, "charged %d once (quoted %d)" % [funds - EconomyManager.get_balance_cents(), charge])
	CommandStack.undo()
	await frames(10)
	check(EconomyManager.get_balance_cents() == funds, "one district undo refunds it")


func _report(label: String, hud: BlockBuilderHud) -> void:
	var view := get_tree().root.get_visible_rect().size
	for panel: Control in [hud._top_panel, hud._tool_panel, hud._inspector, hud._status_panel]:
		if panel.visible:
			var rect := panel.get_global_rect()
			check(Rect2(Vector2.ZERO, view).grow(0.5).encloses(rect), "%s %s inside %s: %s" % [label, panel.name, view, rect])
	for pair: Array in [[hud._top_panel, hud._tool_panel], [hud._tool_panel, hud._status_panel], [hud._top_panel, hud._inspector], [hud._status_panel, hud._inspector], [hud._top_panel, hud._status_panel]]:
		if pair[0].visible and pair[1].visible:
			check(not (pair[0] as Control).get_global_rect().intersects((pair[1] as Control).get_global_rect()), "%s no overlap %s / %s" % [label, pair[0].get_global_rect(), pair[1].get_global_rect()])
