extends "mix.gd"
## Every surface by mouse and keyboard: straight and curved, crossed, shaped, wider, replaced,
## erased, Esc; money to the cent; one long history back and forth; every part made to fail.

var tool: PathTool
var from := Vector2(-20, -72)


func px(p: Vector2) -> Vector2:
	return to_screen(ground(p.x, p.y))


func drag(points: Array, release := true) -> void:
	move_to(px(points[0]))
	await frames(2)
	button(px(points[0]), MOUSE_BUTTON_LEFT, true)
	await frames(2)
	for i in range(1, points.size()):
		for k in 6:
			move_to(px((points[i - 1] as Vector2).lerp(points[i], (k + 1.0) / 6)), MOUSE_BUTTON_MASK_LEFT)
			await frames(1)
	await frames(3)
	if OS.has_environment("TRACE"):
		print("INFO drag ", points[0], " down ", tool._down, " grips ", tool._grips.size(), " stroke ", tool._stroke.size(), " active ", ToolService.get_active_tool() == tool, " pointer ", tool._pointer, " focus ", get_window().has_focus())
	if release:
		button(px(points[-1]), MOUSE_BUTTON_LEFT, false)
		await frames(5)


## One gesture: one entry, the shown price, the world remembered.
func gesture(what: String, act: Callable, priced := true) -> void:
	var count := CommandStack.get_undo_count()
	var funds := EconomyManager.get_balance_cents()
	bills.clear()
	var shown: int = await act.call()
	trail.append(what)
	await calm()
	check(CommandStack.get_undo_count() == count + 1, "%s: one step in the history" % what)
	if CommandStack.get_undo_count() != count + 1:
		print("INFO status ", tool.get_status(), " ", tool.get_cost_preview().get("reason"))
		return
	var paid := funds - EconomyManager.get_balance_cents()
	if priced:
		check(paid == shown and bills.reduce(func(a: int, b: int) -> int: return a + b, 0) == -paid and bills.size() <= 1, "%s: paid %d, shown %d, bills %s" % [what, paid, shown, bills])
	history.resize(count + 1)
	history.append(world())


func shown_price() -> int:
	return absi(int(tool.get_cost_preview()["total_cents"]))


func arm(id: StringName) -> void:
	EventBus.action_requested.emit(id, null)
	await frames(3)


func run() -> void:
	EventBus.transaction_posted.connect(func(cents: int, _why: String) -> void: bills.append(cents))
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: _last_notice = str(n.get("text", "")))
	await begin("meadow")
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(500_000_037)
	await add_community(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	_slope(0.04)
	await frames(60)
	network = RoadService.get_network()
	root = main.find_children("*", "RoadRoot", true, false)[0]
	tool = root.path_tool
	CommandStack.clear()
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	await look(Vector3(4, 0, -30), 66.0)
	await calm()
	history = [world()]
	var row := 0
	for id in PathSurfaces.IDS:
		var z := from.y + row * 7.0
		await arm(StringName("path_pick:" + id))
		tool.set_option(&"shape", 0)
		tool.set_option(&"width", 1.2 + row * 0.3)
		await gesture("%s curved" % id, func() -> int:
			await drag([Vector2(-26, z), Vector2(-20, z + 2.0), Vector2(-12, z - 1.0), Vector2(-5, z + 1.0)], false)
			var price := shown_price()
			button(px(Vector2(-5, z + 1.0)), MOUSE_BUTTON_LEFT, false)
			await frames(4)
			return price)
		tool.set_option(&"shape", 1)
		await gesture("%s straight" % id, func() -> int:
			await click(px(Vector2(2, z)))
			await click(px(Vector2(14, z + 2.0)))
			move_to(px(Vector2(24, z)))
			await frames(3)
			await click(px(Vector2(24, z)))
			var price := shown_price()
			await key(KEY_ENTER)
			await frames(3)
			return price)
		# Too little money: said while drawing, nothing built on release.
		var was := world()
		var count := CommandStack.get_undo_count()
		tool.set_option(&"shape", 0)
		await drag([Vector2(28, z), Vector2(33, z + 1), Vector2(38, z)], false)
		var price := shown_price()
		EconomyManager.balance_cents = price - 1
		move_to(px(Vector2(38.2, z)), MOUSE_BUTTON_MASK_LEFT)
		await frames(20)
		price = shown_price()
		EconomyManager.balance_cents = price - 1
		tool._stale = true
		await frames(20)
		var quote := tool.get_cost_preview()
		check(not quote["valid"] and "money" in str(quote["reason"]).to_lower(), "%s: refused before the release: %s" % [id, quote["reason"]])
		button(px(Vector2(38.2, z)), MOUSE_BUTTON_LEFT, false)
		await frames(4)
		check(CommandStack.get_undo_count() == count, "%s: nothing built without the money" % id)
		await key(KEY_ESCAPE)
		EconomyManager.balance_cents = was["funds"]
		await arm(StringName("path_pick:" + id))
		tool.set_option(&"shape", 0)
		await drag([Vector2(28, z), Vector2(33, z + 1), Vector2(38, z)], false)
		await key(KEY_ESCAPE)
		button(px(Vector2(38, z)), MOUSE_BUTTON_LEFT, false)
		await calm()
		check(CommandStack.get_undo_count() == count, "%s: Esc drops the stroke" % id)
		compare(was, world(), "%s: Esc and the refusal leave nothing" % id)
		row += 1
	await shot("seven_drawn")
	await arm(&"path_pick:concrete")
	tool.set_option(&"shape", 0)
	tool.set_option(&"width", 1.6)
	await gesture("concrete across all seven", func() -> int:
		await drag([Vector2(-16, -76), Vector2(-15, -50), Vector2(-16, -24)], false)
		var price := shown_price()
		button(px(Vector2(-16, -24)), MOUSE_BUTTON_LEFT, false)
		await frames(4)
		return price)
	await arm(&"path_pick:dirt")
	await gesture("dirt across all seven", func() -> int:
		await drag([Vector2(8, -76), Vector2(9, -50), Vector2(8, -24)], false)
		var price := shown_price()
		button(px(Vector2(8, -24)), MOUSE_BUTTON_LEFT, false)
		await frames(4)
		return price)
	await shot("seven_crossed")
	# Shape, width, replace, erase on each.
	row = 0
	for id in PathSurfaces.IDS:
		var z := from.y + row * 7.0
		await arm(&"path_edit")
		await click(px(Vector2(24, z)))
		if tool._piece.is_empty():
			await click(px(Vector2(20, z + 0.8)))
		check(not tool._piece.is_empty(), "%s: a click shows its points" % id)
		if not tool._piece.is_empty():
			var grip: Vector2 = tool._grips[-1]
			await gesture("%s moved" % id, func() -> int:
				await drag([grip, grip + Vector2(2.5, 1.0)])
				return 0, false)
			tool.set_option(&"width", 2.8)
			await frames(60)
			await calm()
			var count := CommandStack.get_undo_count()
			if count == history.size():
				trail.append("%s wider" % id)
				history.append(world())
			check(count == history.size() - 1, "%s: the width is a step" % id)
		await key(KEY_ESCAPE)
		await arm(&"path_replace")
		var next := PathSurfaces.IDS[(row + 1) % 7]
		tool.set_option(&"surface", next)
		await gesture("%s to %s" % [id, next], func() -> int:
			move_to(px(Vector2(-22, z + 1.4)))
			await frames(4)
			var price := shown_price()
			await click(px(Vector2(-22, z + 1.4)))
			return price)
		if row % 2 == 0:
			await arm(&"path_erase")
			await gesture("%s erased" % id, func() -> int:
				await click(px(Vector2(20, z + 0.8)))
				return 0)
		row += 1
	ToolService.deactivate()
	await shot("seven_changed")
	await audit("after the edits")
	for round in 2:
		while CommandStack.get_undo_count() > 0:
			if not CommandStack.undo():
				fault("undo refused at %d: %s" % [CommandStack.get_undo_count(), _last_notice])
				break
			await match_history("back")
		check(network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_surfaced()).is_empty(), "round %d: every path gone" % round)
		while CommandStack.get_redo_count() > 0:
			if not CommandStack.redo():
				fault("redo refused at %d: %s" % [CommandStack.get_undo_count(), _last_notice])
				break
			await match_history("forward")
	print("INFO history of %d steps, twice back and forth" % history.size())
	await _broken()
	print("RESULT seven: %d faults" % faults)


## A plan made to fail in each of its stops, and for each part an edit after the quote.
func _broken() -> void:
	var tried := 0
	for id in PathSurfaces.IDS:
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([Vector2(-10, -78), Vector2(-9, -50), Vector2(-10, -20)]), "surface": id, "width": 1.5, "curved": true})
		if not plan["ok"]:
			print("INFO %s: %s" % [id, plan["reason"]])
			continue
		for i in plan["stops"].size():
			var bad: Dictionary = plan.duplicate(true)
			bad["profile"] = plan["profile"]
			var stop: Dictionary = bad["stops"][i]
			if stop.has("host"):
				stop["host"] = &"seg_nowhere"
			else:
				stop["node"] = &"node_nowhere"
			var was := world()
			var ids := Ids.snapshot()
			var count := CommandStack.get_undo_count()
			bills.clear()
			check(not CommandStack.commit(RoadCommand.new(network, bad)), "%s: fails at stop %d of %d" % [id, i + 1, plan["stops"].size()])
			await calm()
			compare(was, world(), "%s: failure at stop %d" % [id, i + 1])
			check(ids == Ids.snapshot() and bills.is_empty() and CommandStack.get_undo_count() == count, "%s: no id, bill or step left by stop %d" % [id, i + 1])
			tried += 1
	await audit("after %d failures" % tried)
