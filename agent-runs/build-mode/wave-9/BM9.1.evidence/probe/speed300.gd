extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## 300 different houses with generated details: the same views with the details shown and hidden, in turn.
## Args: rounds, "bare" for the same houses without details (loading and saving only).

const FAMILIES := [&"cottage", &"suburban", &"victorian", &"craftsman", &"brick", &"contemporary"]


func house(i: int) -> BlockPlan:
	var plan := custom(i)
	plan.decor = []
	plan.seed_value = i + 1
	BlockSession.Choices.set_family(plan, FAMILIES[i % FAMILIES.size()], {"scope": &"building", "part": 1, "surface": {}})
	if arg(2) != "bare":
		plan.set_detail_rules(DetailRules.rules())
	return plan


func run() -> void:
	await start_sandbox(true)
	quiet_window()
	EconomyManager.set_balance_cents(2_000_000_000)
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	var homes := 0
	for lot in lots():
		if homes < 300 and build_on(lot, house(homes)) != null:
			homes += 1
	lane.registry._bulk_load = false
	print("RESULT %d houses" % homes)
	var field: Node = lane.registry._details
	var clock := Time.get_ticks_msec()
	lane.registry._sync_bake()
	field = lane.registry._details
	print("RESULT sync of all %d ms" % (Time.get_ticks_msec() - clock))
	while field.is_processing():
		await RenderingServer.frame_post_draw
	print("RESULT all drawn after %d ms, %d designs, %d pieces" % [Time.get_ticks_msec() - clock, field.solved, field.count()])
	clock = Time.get_ticks_usec()
	field.sync(lane.registry._instances, {})
	print("RESULT another sync, nothing changed: %.2f ms" % ((Time.get_ticks_usec() - clock) / 1000.0))
	var one: StringName = lane.registry._order[150]
	clock = Time.get_ticks_usec()
	field.sync(lane.registry._instances, {one: true})
	print("RESULT hiding one house: %.2f ms" % ((Time.get_ticks_usec() - clock) / 1000.0))
	field.sync(lane.registry._instances, {})
	await drawn(120)
	check(SaveService.save_slot(&"three") == OK, "saved")
	for turn in 3:
		clock = Time.get_ticks_msec()
		check(SaveService.load_slot(&"three") == OK, "loaded")
		var called := Time.get_ticks_msec() - clock
		await RenderingServer.frame_post_draw
		var first := Time.get_ticks_msec() - clock
		lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
		var slow: Array[float] = []
		var count := 0
		while lane.registry._details.is_processing():
			var t := Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			slow.append((Time.get_ticks_usec() - t) / 1000.0)
			count += 1
		print("RESULT load %d ms, first picture after %d ms, all details after %d ms (%d frames, p50 %.1f p95 %.1f)" % [called, first, Time.get_ticks_msec() - clock, count, pct(slow, 0.5), pct(slow, 0.95)])
	if arg(2) == "bare":
		return
	await drawn(120)
	field = lane.registry._details
	print("RESULT pieces after loading %d" % field.count())
	var beside := Rect2(lane.registry.get_all()[150].get_aabb()).grow(3.0)
	for area: Rect2 in [beside, beside.grow(25.0), Rect2(5000, 5000, 10, 10)]:
		var known: int = field.solved
		clock = Time.get_ticks_usec()
		field._on_paths_changed(area)
		print("RESULT news of a path in %s m: %.2f ms, %d worked out again" % [area.size.round(), (Time.get_ticks_usec() - clock) / 1000.0, field.solved - known])
	clock = Time.get_ticks_usec()
	EventBus.road_network_changed.emit()
	print("RESULT road news without another street, everybody's work: %.2f ms" % ((Time.get_ticks_usec() - clock) / 1000.0))
	clock = Time.get_ticks_usec()
	field._on_streets_changed()
	print("RESULT the part of the details in it: %.2f ms" % ((Time.get_ticks_usec() - clock) / 1000.0))
	var focus: Vector3 = lane.registry.get_all()[0].transform.origin
	for round in int(arg(1, "3")):
		for shown: bool in [true, false]:
			field.visible = shown
			await drawn(30)
			await time_path("%s street" % ("details" if shown else "hidden"), rts_path(focus, 25.0, 12.0, 90.0))
			await time_path("%s middle" % ("details" if shown else "hidden"), rts_path(focus, 40.0, 60.0, 90.0))
			await time_path("%s district" % ("details" if shown else "hidden"), rts_path(Vector3.ZERO, 50.0, 220.0, 60.0))
	RenderingServer.render_loop_enabled = true
	field.visible = true
	rts_path(focus, 25.0, 12.0, 0.0).call(0.0)
	await shot("street")
	rts_path(focus, 40.0, 60.0, 0.0).call(0.0)
	await shot("middle")
