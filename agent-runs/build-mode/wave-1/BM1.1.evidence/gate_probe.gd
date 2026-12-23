extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM1.1 final gate, Wave 1. Synthetic input in the real window, one process per phase
## so a restart is a real one: make, edit, apply, break, switch, lost, title.

const SLOT := &"bm11gate"
const OTHER := &"bm11other"


func run() -> void:
	await call("_" + arg(1))


func _load(slot: StringName = SLOT) -> void:
	LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", slot)
	await start_main()
	await frames(30)
	GameClock.set_speed(0)


func _house(index: int = 0) -> BuildingInstance:
	return lane.registry.get_all()[index]


func _standing(index: int = 0) -> String:
	return BuildDraftStore.digest({"b": _house(index).blueprint.to_dict(), "t": _house(index).transform})


func _open(index: int = 0) -> BlockBuilder:
	EventBus.action_requested.emit(&"edit_shell", _house(index))
	await frames(20)
	return lane.get_builder()


func _drag(from: Vector2, to: Vector2, index: int, release: bool = true) -> void:
	move_to(from)
	await frames(2)
	button(from, index, true)
	for i in range(1, 11):
		move_to(from.lerp(to, i / 10.0), 1 << (index - 1), (to - from) / 10.0)
		await frames(1)
	if release:
		button(to, index, false)
	await frames(4)


func _plan(builder: BlockBuilder) -> Dictionary:
	return builder.session.plan.to_dict()


func _make() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(90_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	var free := lots()
	build_on(free[0], suburban())
	build_on(free[4], suburban())
	check(lane.registry.get_count() == 2 and SaveService.save_slot(SLOT) == OK, "first district saved, two houses")
	# Same content, same ids and same name under another identity.
	GameState.district_uid = ""
	check(SaveService.save_slot(OTHER) == OK, "a twin district saved")


func _edit() -> void:
	await _load()
	var city := _standing()
	var funds := EconomyManager.get_balance_cents()
	var builder := await _open()
	var session := builder.session
	var start := _plan(builder)
	# The free side: the other one runs into the garage and is refused.
	var side := handle_at(builder, 3)
	var out := handle_at(builder, 1).direction_to(side)

	# Out over the left toolbar and back again, one unbroken drag.
	button(side, MOUSE_BUTTON_LEFT, true)
	for at: Vector2 in [side + Vector2(30, 0), Vector2(400, 450), Vector2(60, 450), Vector2(60, 300), side + out * 40, side + out * 70]:
		move_to(at, MOUSE_BUTTON_MASK_LEFT, Vector2(5, 0))
		await frames(3)
		if at.x == 60 and at.y == 450:
			await shot("1_drag_over_toolbar")
	button(side + out * 70, MOUSE_BUTTON_LEFT, false)
	await frames(4)
	check(session._undo.size() == 1 and _plan(builder) != start and not builder.has_held_gesture(), "a drag across the toolbar and back is one step")
	check(session.tool == &"select", "and presses no tool on the way")
	await _drag(handle_at(builder, 4), handle_at(builder, 4) + Vector2(0, -90), MOUSE_BUTTON_LEFT)
	var edited := _plan(builder)
	check(session._undo.size() == 2, "a second drag is a second step")

	var yaw := builder.yaw
	await _drag(Vector2(620, 560), Vector2(860, 560), MOUSE_BUTTON_MIDDLE)
	check(absf(rad_to_deg(builder.yaw - yaw) - 60.0) < 0.5 and _plan(builder) == edited, "orbit turns the view and edits nothing")
	await shot("2_after_orbit")
	await key(KEY_Z, true)
	await key(KEY_Z, true)
	check(_plan(builder) == start, "two undos")
	await key(KEY_Z, true, true)
	await key(KEY_Z, true, true)
	check(_plan(builder) == edited, "two redos")

	# Undo once, then cancel a new gesture: redo must survive it.
	await key(KEY_Z, true)
	var middle := _plan(builder)
	await _drag(handle_at(builder, 1), handle_at(builder, 1) + Vector2(90, 20), MOUSE_BUTTON_LEFT, false)
	await key(KEY_Z, true)
	check(builder.has_held_gesture() and session._undo.size() == 1, "Ctrl+Z waits while a drag is held")
	await key(KEY_ESCAPE)
	button(Vector2(900, 400), MOUSE_BUTTON_LEFT, false)
	await frames(3)
	check(builder.is_open() and _plan(builder) == middle and session._redo.size() == 1, "Esc cancels the second gesture; redo is still there")
	await key(KEY_Z, true, true)
	check(_plan(builder) == edited, "and works")

	builder.request_close()
	await frames(10)
	await shot("3_left_build")
	check(not builder.is_open() and _standing() == city and EconomyManager.get_balance_cents() == funds and not CommandStack.can_undo(), "leaving Build changes nothing in the city")
	builder = await _open()
	check(builder.session.recovery["state"] == &"restored" and _plan(builder) == edited, "returning finds the work")
	# Quit at once after one more step, before the one-second write.
	await _drag(handle_at(builder, 3), handle_at(builder, 3) + Vector2(-70, 0), MOUSE_BUTTON_LEFT)
	print("INFO draft state at quit: ", builder.session.draft_state)
	print("INFO digest ", BuildDraftStore.digest(_plan(builder)))


## Restart, restore, Apply, undo; arg 2 = "free" for unlimited funds.
func _apply() -> void:
	var free := arg(2) == "free"
	await _load()
	EconomyManager.is_infinite_funds = free
	var city := _standing()
	var funds := EconomyManager.get_balance_cents()
	var posted: Array[int] = []
	EventBus.transaction_posted.connect(func(cents: int, _why: String) -> void: posted.append(cents))
	var builder := await _open()
	print("INFO digest ", BuildDraftStore.digest(_plan(builder)), " recovery ", builder.session.recovery["state"])
	check(builder.session.recovery["state"] == &"restored" and _standing() == city and posted.is_empty(), "restored after a restart, nothing applied or charged")
	if not free:
		await shot("4_restored")
	var work := builder.session.to_payload()
	for i in 3:
		if builder.is_open():
			await key(KEY_ENTER)
	await key(KEY_ENTER)
	await frames(10)
	print("INFO posted ", posted)
	var paid := 0 if free else -posted[0] if posted.size() > 0 else -1
	check(not builder.is_open() and _standing() != city, "Apply reshapes the house")
	check(posted.size() == 1 and posted[0] < 0 and EconomyManager.get_balance_cents() == funds - paid, "one charge")
	check(CommandStack.get_undo_count() == 1, "one city undo entry")
	await shot("5_applied" + ("_free" if free else ""))
	for i in 4:
		await key(KEY_Z, true, false, i > 0) # held
	check(_standing() == city and EconomyManager.get_balance_cents() == funds, "undo restores the house and every cent")
	check(posted.size() == 2 and posted[1] == -posted[0] and CommandStack.get_undo_count() == 0, "held undo refunds once")
	if not free:
		# Put the work back for the unlimited run.
		var drafts := ServiceLocator.get_service(&"build_drafts") as BuildDraftStore
		check(drafts.list().is_empty(), "no draft is left after Apply")
		drafts.put(&"blocks", "instance:%s" % _house().id, work, BlockDraftBook.instance_digest(_house()))


func _break() -> void:
	await _load()
	var city := _standing()
	var builder := await _open()
	var session := builder.session
	var start := _plan(builder)
	# Real focus loss: another window of this process takes the focus mid-drag.
	get_tree().root.gui_embed_subwindows = false
	var other := Window.new()
	other.size = Vector2i(200, 120)
	other.position = Vector2i(60, 60)
	other.visible = false
	add_child(other)
	for index: int in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
		get_tree().root.grab_focus()
		await frames(10)
		var had := get_tree().root.has_focus()
		await _drag(handle_at(builder, 1), handle_at(builder, 1) + Vector2(80, 10), index, false)
		var held := builder.has_held_gesture()
		other.show()
		other.grab_focus()
		await frames(15)
		print("INFO button %d focus before %s after %s held %s" % [index, had, get_tree().root.has_focus(), held])
		check(held and not builder.has_held_gesture() and _plan(builder) == start, "button %d: focus loss ends it" % index)
		other.hide()
		button(Vector2(900, 400), index, false)
		await frames(3)
	get_tree().root.grab_focus()
	check(_plan(builder) == start and session._undo.is_empty(), "late releases do nothing")

	# Esc, one level at a time.
	await key(KEY_T)
	var levels: Array[bool] = [session.templates_open]
	await key(KEY_ESCAPE)
	levels.append(not session.templates_open and builder.is_open())
	session.request_action(&"set_tool", {"value": &"box"})
	await _drag(Vector2(700, 640), Vector2(820, 700), MOUSE_BUTTON_LEFT, false)
	levels.append(builder.has_held_gesture())
	await key(KEY_ESCAPE)
	levels.append(not builder.has_held_gesture() and session.tool == &"box")
	button(Vector2(820, 700), MOUSE_BUTTON_LEFT, false)
	await key(KEY_ESCAPE)
	levels.append(session.tool == &"select" and builder.is_open())
	if session.selected == 0:
		session.select_mass(1)
	await key(KEY_ESCAPE)
	levels.append(session.selected == 0 and builder.is_open())
	await key(KEY_ESCAPE)
	levels.append(not builder.is_open())
	print("INFO builder Esc levels ", levels)
	check(not levels.has(false) and _plan(builder) == start, "builder Esc: shelf, gesture, tool, selection, close")

	# District: held gesture, then tool, then selection, then the game menu.
	var controller: InteractionController = ServiceLocator.get_service(&"interaction")
	SelectionService.set_selection(null)
	EventBus.action_requested.emit(&"tool:terrain_raise", null)
	await frames(5)
	if ToolService.get_active_tool() == null:
		lane.activate_place_tool(_house().blueprint)
	var tool := ToolService.get_active_tool()
	print("INFO district tool ", tool.tool_id if tool != null else &"none")
	await _drag(Vector2(800, 300), Vector2(900, 330), MOUSE_BUTTON_MIDDLE, false)
	var orbiting := controller.has_held_gesture()
	await key(KEY_ESCAPE)
	check(orbiting and not controller.has_held_gesture() and ToolService.get_active_tool() == tool, "district Esc ends the held orbit and keeps the tool")
	button(Vector2(900, 330), MOUSE_BUTTON_MIDDLE, false)
	for i in 3:
		if ToolService.get_active_tool() != null:
			await key(KEY_ESCAPE)
	check(ToolService.get_active_tool() == null and GameState.play_state != GameState.PlayState.MODAL, "then the tool")
	SelectionService.set_selection(_house())
	await key(KEY_ESCAPE)
	check(SelectionService.get_selected() == null, "then the selection")
	await key(KEY_ESCAPE)
	await frames(5)
	check(GameState.play_state == GameState.PlayState.MODAL, "then the game menu opens")
	await shot("6_menu")
	await key(KEY_ESCAPE)
	await frames(10)
	check(GameState.play_state != GameState.PlayState.MODAL, "and closes")

	# Rapid open and close, with a step in between, on both houses.
	for i in 12:
		EventBus.action_requested.emit(&"edit_shell", _house(i % 2))
		if i % 3 == 0:
			await frames(1)
		lane.get_builder().session.set_mass(1, {"floors": 1 + i % 3})
		if i % 2 == 0:
			lane.get_builder().request_close()
	lane.get_builder().request_close()
	await frames(5)
	var drafts := ServiceLocator.get_service(&"build_drafts") as BuildDraftStore
	print("INFO drafts after rapid use ", drafts.list().size())
	check(not lane.get_builder().is_open() and _standing() == city and not CommandStack.can_undo() and drafts.list().size() <= 2, "rapid open and close leaves the city alone and one draft per house")
	check(not (main.get_node("%WorldViewport") as SubViewport).gui_disable_input and main.get_node("%HUD").visible, "and the district takes input again")

	# Demolish the second house; its draft must turn up as a free design.
	builder = await _open(1)
	builder.session.set_mass(1, {"floors": 5})
	builder.request_close()
	var gone := _house(1)
	EventBus.action_requested.emit(&"demolish", gone)
	await frames(5)
	builder = await _open(0)
	var rows := builder.session.list_designs().filter(func(row: Dictionary) -> bool: return row["group"] == "Unfinished")
	print("INFO unfinished ", rows)
	check(rows.size() == 1, "the demolished house's draft is on the shelf")
	builder.session.request_action(&"toggle_templates")
	await frames(30)
	await shot("7_unfinished_shelf")
	builder.session.request_action(&"toggle_templates")
	builder.request_close()
	CommandStack.undo()
	await frames(5)
	builder = await _open(1)
	check(lane.registry.has(gone.id) and int(builder.session.plan.masses[0]["floors"]) == 5, "undoing the demolition brings house and draft back together")
	builder.request_close()


## Load the twin district inside the same Main while the builder is open with work.
func _switch() -> void:
	await _load()
	var builder := await _open()
	builder.session.set_mass(1, {"floors": 4})
	var first := GameState.district_uid
	var mine := _plan(builder)
	check(SaveService.load_slot(OTHER) == OK and GameState.district_uid != first, "the twin district loads with Build open")
	await frames(90)
	var drafts := ServiceLocator.get_service(&"build_drafts") as BuildDraftStore
	var subject := "instance:%s" % _house().id
	check(drafts.fetch(&"blocks", subject).is_empty(), "nothing was written into the twin")
	check(drafts.fetch(&"blocks", subject, first).get("payload", {}).get("plan") == mine, "the work is with its own district")
	var city := _standing()
	check(not builder.is_open(), "Build closed with the district it belonged to")
	await key(KEY_ENTER)
	await key(KEY_ENTER)
	await frames(5)
	print("INFO Enter after the switch changed the twin: ", _standing() != city, " undo ", CommandStack.get_undo_count())
	check(_standing() == city, "Apply from the old district cannot change the new one")
	builder.close()
	builder = await _open()
	check(not builder.session.dirty, "the twin's house opens clean")
	builder.close()
	SaveService.load_slot(SLOT)
	await frames(10)
	builder = await _open()
	check(_plan(builder) == mine, "the first district still has the work")
	builder.close()


## A sandbox that is never saved: a free design, then gone.
func _lost() -> void:
	await start_sandbox(false)
	EventBus.action_requested.emit(&"edit_shell", null)
	await frames(20)
	var builder := lane.get_builder()
	builder.session.plan.name = "Lost tower"
	builder.session.set_mass(1, {"floors": 6})
	await frames(3)
	check(builder.session.mode == &"new", "a free design in an unsaved sandbox")


func _title() -> void:
	var title: Control = (load("res://scenes/TitleScreen.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(title)
	await frames(60)
	var text: String = title.get_button(&"builder").text
	print("INFO title button: ", text)
	check(text == "Build · 1 unfinished", "the title says a design is waiting")
	await shot("8_title")
	title.queue_free()
	await frames(2)
	LaunchOptions.request(LaunchOptions.Kind.BUILDER)
	await start_main()
	await frames(20)
	var session := lane.get_builder().session
	var rows := session.list_designs().filter(func(row: Dictionary) -> bool: return row["group"] == "Unfinished")
	check(rows.size() == 1 and rows[0]["name"] == "Lost tower", "it is on the title builder's shelf")
	session.request_action(&"toggle_templates")
	await frames(30)
	await shot("9_title_shelf")
	check(session.load_design(rows[0]["id"]) and int(session.plan.masses[0]["floors"]) == 6, "and opens")


## Quit to menu from an unsaved sandbox with Build open, all in one process.
func _menu() -> void:
	await start_sandbox(false)
	EventBus.action_requested.emit(&"edit_shell", null)
	await frames(20)
	lane.get_builder().session.set_mass(1, {"floors": 3})
	LaunchOptions.go_to_title(get_tree())
	await frames(90)
	var title := get_tree().current_scene as TitleScreen
	var text := title.get_button(&"builder").text if title != null else ""
	print("INFO title button: ", text)
	check(text.begins_with("Build · "), "quitting to the menu offers the work at once")
