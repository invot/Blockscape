extends "base.gd"
## speed.gd district <0|1> : 300 houses, with 1 each has a covered porch and a raised deck
## speed.gd drag : a 6-floor house resized, against a wraparound porch pulled and its house resized

const Edits := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformEdits.gd")


func with_porch(plan: BlockPlan, which: Array) -> BlockPlan:
	for one: Array in which:
		var why := []
		var made: Array[int] = []
		var hit: Dictionary = Edits.Rules.best_wall(plan, Edits.Rules.preset(one[0]), {}, 1, why)
		if hit.is_empty() or not Edits.add(plan, one[0], hit, Rect2(), why, made):
			continue
		Edits.set_values(plan, made[0], {"depth_m": one[1]})
	return plan


func run() -> void:
	percent = 100
	await start_sandbox(true)
	quiet_window()
	if arg(1) == "drag":
		await drags()
		return
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	var placed := 0
	var wearing := 0
	for lot in lots():
		if placed >= 300:
			break
		var plan := custom(placed)
		if arg(2) == "1":
			with_porch(plan, [[&"porch_covered", 1.5], [&"deck_raised", 2.0]])
		var there := build_on(lot, plan)
		if there == null and arg(2) == "1":
			there = build_on(lot, custom(placed))
		if there != null:
			placed += 1
			wearing += (there.blueprint.blocks.get("attachments", []) as Array).size()
	lane.registry._bulk_load = false
	var began := Time.get_ticks_msec()
	lane.registry._sync_bake()
	print("RESULT %d houses, %d porches and decks, full rebake %d ms" % [placed, wearing, Time.get_ticks_msec() - began])
	await frames(60)
	var focus := lane.registry.get_all()[0].transform.origin
	for round in 2:
		await time_path("porches %s close" % arg(2), rts_path(focus, 25.0, 12.0, 90.0))
		await time_path("porches %s district" % arg(2), rts_path(Vector3.ZERO, 50.0, 220.0, 60.0))
	began = Time.get_ticks_msec()
	check(SaveService.save_slot(&"speed") == OK, "saved")
	var saved := Time.get_ticks_msec() - began
	began = Time.get_ticks_msec()
	check(SaveService.load_slot(&"speed") == OK, "loaded")
	print("RESULT save %d ms, load %d ms, file %d kB" % [saved, Time.get_ticks_msec() - began, _size()])
	memory("porches " + arg(2))


func _size() -> int:
	var most := 0
	for folder: String in ["user://", "user://saves/"]:
		for name in DirAccess.get_files_at(folder):
			if name.contains("speed"):
				most = maxi(most, FileAccess.get_file_as_bytes(folder + name).size())
	return most / 1024


func drags() -> void:
	await add_community(Rect2(-120, 40, 240, 140), Vector2(36, 44))
	var spots := lots()
	for one: Array in [["2 floors", 2, []], ["6 floors", 6, []], ["2 floors, wraparound", 2, [[&"porch_wrap", 2.0]]]]:
		var lot: ZoneParcel = spots.pop_front()
		home_id = build_on(lot, with_porch(styled([[Rect2(0, 0, 12, 8), 0, one[1], {}]]), one[2])).id
		open(lot.id)
		await frames(60)
		session.select_mass(1)
		await view(0.6, 0.42, 32.0, Vector3(6, 2, 4))
		await time_drag("house, " + one[0], builder)
		if not one[2].is_empty():
			session.select_attachment(int(session.plan.attachments[0]["id"]))
			await frames(5)
			await pull_depth()
			var plan := session.plan.duplicate_plan()
			for with in [true, false]:
				if not with:
					plan.attachments = []
					plan.rebuild_cells()
				var clock := Time.get_ticks_usec()
				for i in 20:
					plan.place_platforms()
					plan.platforms()
				var solve := (Time.get_ticks_usec() - clock) / 20000.0
				clock = Time.get_ticks_usec()
				for i in 20:
					BlockMeshBuilder.build(plan, Vector2.ZERO)
				print("RESULT porch %s: solving %.1f ms, mesh %.1f ms" % [with, solve, (Time.get_ticks_usec() - clock) / 20000.0])
		await leave()


func pull_depth() -> void:
	var from := Vector2.ZERO
	var way := Vector2.ZERO
	for handle: Dictionary in builder._handles:
		if handle.get("edit") == "depth":
			from = at_plan(handle["at"])
			way = (at_plan(handle["at"] + Vector3(handle["out"].x, 0, handle["out"].y)) - from).normalized()
	move_to(from)
	await drawn(3)
	button(from, MOUSE_BUTTON_LEFT, true)
	var handler: Array[float] = []
	var whole: Array[float] = []
	for i in 240:
		var was := builder._preview_key
		var started := Time.get_ticks_usec()
		move_to(from + way * (absf(fmod(i * 4.0, 160.0) - 80.0) + 4.0), MOUSE_BUTTON_MASK_LEFT)
		var handled := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		if builder._preview_key != was:
			handler.append((handled - started) / 1000.0)
			whole.append((Time.get_ticks_usec() - started) / 1000.0)
	button(from + way * 20.0, MOUSE_BUTTON_LEFT, false)
	await drawn(3)
	print("RESULT preview | porch depth | input-to-visible p50 %.2f p95 %.2f ms | handler p50 %.2f p95 %.2f | samples %d" % [pct(whole, 0.5), pct(whole, 0.95), pct(handler, 0.5), pct(handler, 0.95), whole.size()])
