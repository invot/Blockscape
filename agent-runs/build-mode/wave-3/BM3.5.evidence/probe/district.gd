extends "property.gd"
## Final gate of Wave 3, a district of 300 different buildings.
## district.gd speed    = one building change of every kind, open Build, drag
## district.gd gestures = cancelled placement angle, held copies and bulldoze drags that end early


func run() -> void:
	EventBus.transaction_posted.connect(func(cents: int, _why: String) -> void: bills.append(cents))
	match arg(1):
		"speed": await _speed()
		"gestures": await _gestures()


## Milliseconds of the call itself and of the longest frame in the second after it.
func clock(what: String, act: Callable) -> void:
	await drawn(20)
	var began := Time.get_ticks_usec()
	var ok: Variant = act.call()
	var called := (Time.get_ticks_usec() - began) / 1000.0
	var worst := 0.0
	var last := Time.get_ticks_usec()
	var first := 0.0
	for i in 40:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if i == 0:
			first = (now - began) / 1000.0
		else:
			worst = maxf(worst, (now - last) / 1000.0)
		last = now
	print("RESULT change | %s | call %.0f ms, on screen after %.0f ms, longest later frame %.0f ms%s" % [what, called, first, worst, "" if ok else " REFUSED"])
	check(ok and first < 500.0 and worst < 500.0, "%s stays under half a second" % what)


func _speed() -> void:
	await start_sandbox()
	quiet_window()
	environment()
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	var placed := 0
	for lot in lots():
		if placed < 300 and build_on(lot, custom(placed)) != null:
			placed += 1
	lane.registry._bulk_load = false
	var began := Time.get_ticks_msec()
	lane.registry._sync_bake()
	print("RESULT bake | the first bake of %d buildings %d ms" % [placed, Time.get_ticks_msec() - began])
	EconomyManager.is_infinite_funds = true
	await look(Vector3.ZERO, 200.0)
	await frames(60)
	var all := lane.registry.get_all()
	var one: BuildingInstance = all[150]
	for i in 3:
		var s := BlockSession.new()
		s.load_blueprint(one.blueprint.duplicate_blueprint())
		s.set_mass(s.plan.masses[0]["id"], {"floors": 2 + i % 2, "paint": ["red", "blue", "green"][i]}) if not s.plan.masses.is_empty() else s.plan.to_masses()
		s.request_action(&"set_family", {"value": [&"cottage", &"brick", &"urban"][i], "scope": &"building"})
		var request := {"kind": &"revision", "building_id": one.id, "blueprint": s.plan.compile(StringName("speed_%d" % i)), "parcel_id": one.parcel_id,
			"registry": lane.registry, "terrain": TerrainService}
		var quote := accept(request)
		if not bool(quote["can_apply"]):
			print("INFO change %d refused: %s" % [i, quote["reason"]])
		var asked := Time.get_ticks_usec()
		BuildingProperty.quote(request)
		print("INFO one quote %.0f ms" % ((Time.get_ticks_usec() - asked) / 1000.0))
		await clock("edit %d of a building" % (i + 1), func() -> bool: return CommandStack.commit(BuildingProperty.command(request)))
	await clock("undo", func() -> bool: return CommandStack.undo())
	await clock("redo", func() -> bool: return CommandStack.redo())
	await clock("demolish", func() -> bool: return CommandStack.commit(BuildingProperty.demolish(lane.registry, all[40])))
	await clock("undo the demolition", func() -> bool: return CommandStack.undo())
	var free := lots()
	if not free.is_empty():
		await clock("a new building", func() -> bool: return build_on(free[0], custom(999)) != null)
	asked_mask()
	await shot("d1_district")
	var opening := Time.get_ticks_usec()
	var builder := lane.open_builder(one)
	var called := (Time.get_ticks_usec() - opening) / 1000.0
	await RenderingServer.frame_post_draw
	print("RESULT open | call %.0f ms, on screen after %.0f ms" % [called, (Time.get_ticks_usec() - opening) / 1000.0])
	await frames(30)
	builder.pitch = 0.45
	builder.distance = 34.0
	builder._aim()
	builder._update_hover()
	await frames(3)
	await time_drag("district", builder, 120)
	# Build here, as the player does it.
	builder.session.set_mass(builder.session.selected if builder.session.selected != 0 else 1, {"floors": 2})
	await frames(20)
	began = Time.get_ticks_usec()
	await key(KEY_ENTER)
	if builder.is_open():
		await key(KEY_ENTER)
	print("RESULT build here | %.0f ms with its frames, closed %s, %s" % [(Time.get_ticks_usec() - began) / 1000.0, not builder.is_open(), builder.session.site_status.get("text", "")])


## The known cost behind a new building (Wave 0 handoff, section 3; BM4.1).
func asked_mask() -> void:
	var began := Time.get_ticks_usec()
	TerrainProtection.build_mask(TerrainService.get_canvas())
	print("RESULT mask | TerrainProtection.build_mask alone %.0f ms" % ((Time.get_ticks_usec() - began) / 1000.0))


func _gestures() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(900_000_037)
	await add_community(Rect2(-150, 20, 300, 160), Vector2(32, 40))
	var free := big_lots()
	var request := estate(free[0])
	accept(request)
	check(CommandStack.commit(BuildingProperty.command(request)), "a property to work on")
	var house: BuildingInstance = lane.registry.get_all()[0]

	# Turning while the button is held, then calling it off.
	await look(ground(free[1].get_centroid().x, free[1].get_centroid().y), 40.0)
	var c := free[1].get_centroid()
	# Lots decide the angle of a new building, so only moving one turns by hand.
	EventBus.action_requested.emit(&"relocate", house)
	await frames(4)
	var tool := ToolService.get_active_tool() as PlaceBuildingTool
	check(tool != null, "a placement is armed")
	if tool != null:
		for how: String in ["Esc", "right click", "focus loss"]:
			var at := to_screen(ground(c.x, c.y))
			move_to(at)
			await frames(4)
			var angle := tool.rotation_rad
			var count := lane.registry.get_count()
			button(at, MOUSE_BUTTON_LEFT, true)
			for i in range(1, 9):
				move_to(at + Vector2(14, 6) * i, 1, Vector2(14, 6))
				await frames(1)
			var turned := tool.rotation_rad
			match how:
				"Esc": await key(KEY_ESCAPE)
				"right click":
					button(at + Vector2(112, 48), MOUSE_BUTTON_RIGHT, true)
					button(at + Vector2(112, 48), MOUSE_BUTTON_RIGHT, false)
				"focus loss": get_tree().root.propagate_notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
			await frames(3)
			button(at + Vector2(112, 48), MOUSE_BUTTON_LEFT, false)
			await frames(3)
			check(not is_equal_approx(turned, angle) and is_equal_approx(tool.rotation_rad, angle) and lane.registry.get_count() == count,
				"%s calls the turn off: %.2f, held %.2f, then %.2f; nothing placed" % [how, angle, turned, tool.rotation_rad])
			if ToolService.get_active_tool() != tool:
				print("INFO %s also put the tool away" % how)
				EventBus.action_requested.emit(&"relocate", house)
				await frames(3)
				tool = ToolService.get_active_tool() as PlaceBuildingTool
		ToolService.deactivate()

	# A Ctrl copy of the property called off by Esc, by focus loss and by dropping it on the road.
	await look(house.transform.origin, 60.0)
	for how: String in ["Esc", "focus loss"]:
		SelectionService.clear_selection()
		await frames(20)
		var before := state()
		var steps := CommandStack.get_undo_count()
		var from := to_screen(house.transform.origin + Vector3(0, 1, 0))
		ctrl_mouse(from, null, 0)
		await frames(2)
		ctrl_mouse(from, true, 1)
		for i in range(1, 9):
			ctrl_mouse(from + Vector2(25, 4) * i, null, 1)
			await frames(1)
		var held := ToolService.get_active_tool() != null
		if how == "Esc":
			await key(KEY_ESCAPE)
		else:
			get_tree().root.propagate_notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
		await frames(2)
		ctrl_mouse(from + Vector2(200, 32), false, 0)
		await frames(4)
		check(held and state() == before and CommandStack.get_undo_count() == steps, "%s calls a held copy of the property off" % how)
		ToolService.deactivate()

	# Bulldoze across all three, then lose the window before letting go.
	for how: String in ["focus loss", "right click", "let go"]:
		var before := state()
		var steps := CommandStack.get_undo_count()
		bills.clear()
		EventBus.action_requested.emit(&"tool:demolish", null)
		await frames(4)
		var stops: Array[Vector2] = []
		for one in lane.registry.get_property(house.id):
			stops.append(to_screen(one.transform.origin))
		stops.reverse()
		move_to(stops[0])
		await frames(2)
		button(stops[0], MOUSE_BUTTON_LEFT, true)
		for i in range(1, stops.size()):
			for k in range(1, 7):
				move_to(stops[i - 1].lerp(stops[i], k / 6.0), 1, Vector2(5, 0))
				await frames(1)
		var gone := lane.registry.get_count()
		match how:
			"focus loss": get_tree().root.propagate_notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
			"right click":
				button(stops[-1], MOUSE_BUTTON_RIGHT, true)
				button(stops[-1], MOUSE_BUTTON_RIGHT, false)
		await frames(2)
		button(stops[-1], MOUSE_BUTTON_LEFT, false)
		await frames(4)
		print("INFO bulldoze drag, %s: %d buildings while held, %d after, steps %d to %d, bills %s" % [how, gone, lane.registry.get_count(), steps, CommandStack.get_undo_count(), bills])
		if how == "let go":
			check(lane.registry.get_count() == 0 and CommandStack.get_undo_count() == steps + 1, "the whole drag is one step")
			await key(KEY_Z, true)
			same(before, "one undo brings the property back")
		else:
			check(gone < 3 and state() == before and CommandStack.get_undo_count() == steps, "%s takes the bulldoze drag back" % how)
			if state() != before:
				print("INFO  differs: ", differ(before, state()))
				while CommandStack.get_undo_count() > steps:
					CommandStack.undo()
		ToolService.deactivate()
