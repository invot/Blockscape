extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM1.2 in the real window, one phase per process so a restart is a real one:
## make -> edit -> recover, and title. Synthetic input through the root window.

const SLOT := &"bm12"


func run() -> void:
	match arg(1):
		"make": await _make()
		"edit": await _edit()
		"recover": await _recover()
		"title": await _title()


func _load() -> void:
	LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", SLOT)
	await start_main()
	await frames(30)
	GameClock.set_speed(0)


func _standing() -> String:
	var instance: BuildingInstance = lane.registry.get_all()[0]
	return BuildDraftStore.digest({"b": instance.blueprint.to_dict(), "t": instance.transform})


func _make() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(90_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	build_on(lots()[0], suburban())
	check(SaveService.save_slot(SLOT) == OK, "district saved")


func _open() -> BlockBuilder:
	EventBus.action_requested.emit(&"edit_shell", lane.registry.get_all()[0])
	await frames(20)
	return lane.get_builder()


func _drag(builder: BlockBuilder, dir: int, way: Vector2, release: bool, index: int = MOUSE_BUTTON_LEFT) -> Vector2:
	var from := handle_at(builder, dir) if dir >= 0 else Vector2(620, 560)
	move_to(from)
	await frames(2)
	button(from, index, true)
	for i in range(1, 9):
		move_to(from + way * i / 8.0, 1 << (index - 1), way / 8.0)
		await frames(1)
	if release:
		button(from + way, index, false)
	await frames(4)
	return from + way


func _edit() -> void:
	await _load()
	var before := _standing()
	var funds := EconomyManager.get_balance_cents()
	var builder := await _open()
	var session := builder.session
	check(builder.is_in_district() and not session.dirty, "the standing house opens in the district, unchanged")
	await key(KEY_ENTER)
	check(builder.is_open() and not CommandStack.can_undo(), "Enter with nothing changed does nothing")

	var plan := session.plan.to_dict()
	await _drag(builder, 4, Vector2(0, -90), false)
	await shot("1_held_drag")
	builder.get_window().focus_exited.emit()
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(3)
	check(not builder.has_held_gesture() and session.plan.to_dict() == plan, "focus loss takes the held drag back")
	button(Vector2(800, 300), MOUSE_BUTTON_LEFT, false)
	await frames(2)
	check(session.plan.to_dict() == plan, "the late release changes nothing")

	var end := await _drag(builder, 4, Vector2(0, -90), true)
	check(session.plan.to_dict() != plan and session._undo.size() == 1, "one drag, one step")
	var yaw := builder.yaw
	await _drag(builder, -1, Vector2(200, 0), true, MOUSE_BUTTON_MIDDLE)
	check(absf(rad_to_deg(builder.yaw - yaw) - 50.0) < 0.5, "middle drag orbits 0.25 degrees a pixel")
	yaw = builder.yaw
	var target := builder.target
	await _drag(builder, -1, Vector2(120, 40), true, MOUSE_BUTTON_RIGHT)
	check(is_equal_approx(builder.yaw, yaw) and not builder.target.is_equal_approx(target), "right drag pans")
	await key(KEY_HOME)
	for i in 6:
		await key(KEY_Z, true, false, i > 0)
	check(session.plan.to_dict() == plan, "holding Ctrl+Z returns to the standing house and stops")
	for i in 6:
		await key(KEY_Z, true, true, i > 0)
	check(session.plan.to_dict() != plan, "holding Ctrl+Shift+Z goes forward again")
	await _drag(builder, 1, Vector2(80, 0), false)
	await key(KEY_ESCAPE)
	button(end, MOUSE_BUTTON_LEFT, false)
	check(builder.is_open() and session._undo.size() == 1, "Esc cancels a second gesture only")

	# Release over a real toolbar: the left tool column.
	var bar := Vector2(60, 450)
	await _drag(builder, 1, bar - handle_at(builder, 1), true)
	check(not builder.has_held_gesture(), "a drag released over the toolbar ends")
	while session._undo.size() > 1:
		session.undo()
	await frames(90)
	print("INFO draft state after a second: ", session.draft_state)
	await key(KEY_F)
	await shot("2_edited")
	builder.request_close()
	await frames(10)
	await shot("3_left_build")
	check(not builder.is_open(), "Build closed at the first press")
	check(_standing() == before and EconomyManager.get_balance_cents() == funds and not CommandStack.can_undo(), "house, funds and city history unchanged")


func _recover() -> void:
	await _load()
	var before := _standing()
	var funds := EconomyManager.get_balance_cents()
	var builder := await _open()
	var session := builder.session
	print("INFO recovery: ", session.recovery)
	check(session.recovery["state"] == &"restored" and session.dirty, "the draft is back after a real restart")
	check(_standing() == before and EconomyManager.get_balance_cents() == funds, "and nothing is applied or charged")
	await shot("4_recovered")
	await key(KEY_ENTER)
	if builder.is_open():
		print("INFO first press said: ", session.site_status)
		await key(KEY_ENTER)
	await frames(10)
	check(not builder.is_open() and _standing() != before, "Apply reshapes the house")
	print("INFO charged %d cents" % (funds - EconomyManager.get_balance_cents()))
	check(CommandStack.get_undo_count() == 1, "one city transaction")
	await shot("5_applied")
	await key(KEY_Z, true)
	check(_standing() == before and EconomyManager.get_balance_cents() == funds and CommandStack.get_undo_count() == 0, "one undo restores house and funds")
	builder = await _open()
	check(not builder.session.dirty, "no draft is left")
	builder.close()


func _title() -> void:
	LaunchOptions.request(LaunchOptions.Kind.BUILDER)
	await start_main()
	await frames(20)
	var builder := lane.get_builder()
	var session := builder.session
	print("INFO title recovery: ", session.recovery)
	if arg(2) == "again":
		check(session.recovery["state"] == &"restored" and int(session.plan.masses[0]["floors"]) == 2, "the title builder finds its draft")
		return
	session.set_mass(1, {"floors": 2})
	await key(KEY_ENTER)
	await shot("6_title_enter")
	check(DirAccess.get_files_at(BlueprintLibrary.USER_DIR).is_empty(), "Enter saves no design")
	check(builder.is_open(), "and stays open")
