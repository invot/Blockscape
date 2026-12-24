extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## 300 houses, every one with a porch and two climbers (ivy on a wall, another on a porch post):
## the same views with the plants shown and hidden, in turn; and what surfaces() costs.
## Args: rounds, "bare" for the same houses without a plant (and no pictures of frames).

const KINDS := ["clematis", "honeysuckle", "wisteria", "rose", "grape"]


func planted(i: int) -> BlockPlan:
	var session := BlockSession.new()
	session.plan = custom(i)
	session.selected = int(session.plan.masses[0]["id"])
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	if arg(2) == "bare":
		return session.plan
	session.request_action(&"add_climber", {"species": KINDS[i % KINDS.size()]})
	session.select_attachment(0)
	for cell: Vector3i in session.plan.cells:
		if cell.y == 0 and session.plan.shows_wall(cell, 3):
			session.select_surface(cell, 3)
			break
	session.request_action(&"add_climber", {"species": "ivy"})
	return session.plan


func surfaces_cost() -> void:
	for one: Array in [["house 10x7, 2 floors", [[Rect2(0, 0, 10, 7), 0, 2, {}]]], ["block 40x20, 6 floors", [[Rect2(0, 0, 40, 20), 0, 6, {}]]],
			["tower block 40x40, 12 floors", [[Rect2(0, 0, 40, 40), 0, 12, {}]]],
			["12 parts, 4 floors", range(12).map(func(i: int) -> Array: return [Rect2((i % 4) * 10, (i / 4) * 10 + (i % 2) * 2, 10, 8), 0, 2 + i % 3, {}])]]:
		var plan := design("S", one[1])
		var id := plan.next_mass_id()
		var built: Array[float] = []
		var compiled: Array[float] = []
		var with: Array[float] = []
		for n in 9:
			plan._surfaces = null
			var t := Time.get_ticks_usec()
			var rows := plan.surfaces()
			built.append((Time.get_ticks_usec() - t) / 1000.0)
			plan.climbers = []
			plan.rebuild_cells()
			t = Time.get_ticks_usec()
			plan.compile(&"s")
			compiled.append((Time.get_ticks_usec() - t) / 1000.0)
			var wall := GrowthSurfaces.find(rows, "wall:1:0")
			plan.climbers = [ClimberRules.make(id, "ivy", ClimberRules.host_on(wall, 1.5), 4)]
			plan.rebuild_cells()
			t = Time.get_ticks_usec()
			plan.compile(&"s")
			with.append((Time.get_ticks_usec() - t) / 1000.0)
		print("RESULT surfaces | %s | %d rows p50 %.2f max %.2f ms | compile without plants p50 %.1f, with p50 %.1f ms" % [one[0], plan.surfaces().size(), pct(built, 0.5), pct(built, 1.0), pct(compiled, 0.5), pct(with, 0.5)])


func run() -> void:
	await start_sandbox(true)
	surfaces_cost()
	quiet_window()
	EconomyManager.set_balance_cents(2_000_000_000)
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	var homes := 0
	var clock := Time.get_ticks_msec()
	for lot in lots():
		if homes < 300 and build_on(lot, planted(homes)) != null:
			homes += 1
	print("RESULT %d houses made in %d ms" % [homes, Time.get_ticks_msec() - clock])
	lane.registry._bulk_load = false
	clock = Time.get_ticks_msec()
	lane.registry._sync_bake()
	print("RESULT sync of all %d ms" % (Time.get_ticks_msec() - clock))
	var frames_now: Array[float] = []
	while ClimberView.ensure().is_busy() or frames_now.size() < 30:
		var t := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		frames_now.append((Time.get_ticks_usec() - t) / 1000.0)
	print("RESULT %d frames until all is drawn after %d ms, %d grown" % [frames_now.size(), Time.get_ticks_msec() - clock, ClimberView.ensure().grown])
	print("RESULT the first six %s, the rest p50 %.1f p95 %.1f max %.1f ms" % [frames_now.slice(0, 6), pct(frames_now.slice(6), 0.5), pct(frames_now.slice(6), 0.95), pct(frames_now.slice(6), 1.0)])
	var count := 0
	for held: Dictionary in lane.registry._planted.values():
		var holder: Node = (held["node"] as Node).get_node_or_null(ClimberView.HOLDER)
		count += holder.get_child_count() if holder != null else 0
	print("RESULT plants drawn on houses: %d" % count)
	# One more house bought and one taken away in a full district.
	clock = Time.get_ticks_usec()
	lane.registry._sync_bake()
	print("RESULT another sync, nothing changed: %.1f ms" % ((Time.get_ticks_usec() - clock) / 1000.0))
	await drawn(120)
	check(SaveService.save_slot(&"three") == OK, "saved")
	for turn in 2:
		clock = Time.get_ticks_msec()
		check(SaveService.load_slot(&"three") == OK, "loaded")
		var called := Time.get_ticks_msec() - clock
		await RenderingServer.frame_post_draw
		var first := Time.get_ticks_msec() - clock
		while ClimberView.ensure().is_busy():
			await RenderingServer.frame_post_draw
		print("RESULT load %d ms, first picture after %d ms, all plants after %d ms" % [called, first, Time.get_ticks_msec() - clock])
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	await drawn(120)
	var focus: Vector3 = lane.registry.get_all()[0].transform.origin
	for round in int(arg(1, "3")):
		for shown: bool in [true, false]:
			for held: Dictionary in lane.registry._planted.values():
				(held["node"] as Node3D).visible = shown
			await drawn(30)
			await time_path("%s street" % ("plants" if shown else "hidden"), rts_path(focus, 25.0, 12.0, 90.0))
			await time_path("%s district" % ("plants" if shown else "hidden"), rts_path(Vector3.ZERO, 50.0, 220.0, 60.0))
