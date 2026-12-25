extends "play.gd"
## Moving in the road plan by mouse: a junction, a street's end and the end of a curve. For each the
## whole saved world and the money: Discard changes nothing, Apply is one step, Undo and Redo are exact.


func open_move() -> void:
	await aim(Vector2(10, 0), 0.0, 60.0, 190.0) # before the map opens: it takes its place from this view
	if not hud.get_flyout().is_visible_in_tree() or GameState.mode != GameState.Mode.LANDSCAPE:
		await mode(GameState.Mode.LANDSCAPE)
	await tap("Roads")
	check(await tap("Move"), "the Move tile")
	await panel("Got it")


func undo_key(redo := false) -> void:
	await key(KEY_Z, true, redo)
	await frames(12)


func run() -> void:
	await begin()
	var street := RoadProfileLibrary.new(false).get_profile(&"street")
	var c := func(p: Vector2) -> Vector3: return Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y)
	for row: Array in [[Vector2(-50, 0), Vector2(50, 0), false, 0.0], [Vector2(0, 0), Vector2(0, -45), false, 0.0], [Vector2(-50, 30), Vector2(-5, 52), true, 14.0]]:
		var plan := net.plan_placement(&"", c.call(row[0]), c.call(row[1]), street, row[2], row[3])
		check(plan["ok"] and CommandStack.commit(RoadCommand.new(net, plan)), "a road %s" % plan.get("reason", ""))
	await frames(30)
	await mode(GameState.Mode.LANDSCAPE)
	for one: Array in [["junction", Vector2(0, 0), Vector2(5, 12)], ["end", Vector2(50, 0), Vector2(58, 8)], ["curve end", Vector2(-5, 52), Vector2(8, 60)]]:
		var name: String = one[0]
		var had := world_state()
		var steps := CommandStack.get_undo_count()
		for last: String in ["Discard", "Apply"]:
			await open_move()
			if name == "junction" and last == "Discard":
				await go(one[1])
				await picture("plan_%s_hover" % name)
			press(one[1], false)
			await go(one[1])
			press(one[1], true)
			await frames(2)
			await go(one[2], true)
			await picture("plan_%s_%s_held" % [name.replace(" ", "_"), last])
			press(one[2], false)
			await frames(6)
			var plan := ToolService.road_plan_snapshot()
			check(plan.get("dirty", false), "%s: the drag is a draft" % name)
			print("INFO %s %s cost %s reason '%s'" % [name, last, plan.get("cost_cents"), plan.get("reason", "")])
			compare(had, world_state(), "%s: the draft" % name)
			check(await panel(last), "%s: %s by click" % [name, last])
			await frames(20)
			if last == "Discard":
				if ToolService.road_plan_snapshot().get("dirty", false):
					check(await panel("Discard"), "asked again")
					await frames(10)
				compare(had, world_state(), "%s: Discard" % name)
		check(CommandStack.get_undo_count() == steps + 1, "%s: Apply is one step (%d)" % [name, CommandStack.get_undo_count() - steps])
		var built := world_state()
		check(had != built, "%s: something was built" % name)
		await picture("plan_%s_built" % name.replace(" ", "_"))
		await undo_key()
		compare(had, world_state(), "%s: undo" % name)
		await undo_key(true)
		compare(built, world_state(), "%s: redo" % name)
