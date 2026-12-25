extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/speed.gd"
## Loading 300 houses. "make details|both" builds and saves the district; "read" loads it (KEEP the user folder),
## first as the player does, then section by section with the time each provider takes.


func run() -> void:
	await start_sandbox(true)
	if arg(1) == "make":
		EconomyManager.set_balance_cents(2_000_000_000)
		await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
		lane.registry._bulk_load = true
		var homes := 0
		for lot in lots():
			if homes < 300 and build_on(lot, house(homes)) != null:
				homes += 1
		lane.registry._bulk_load = false
		lane.registry._sync_bake()
		await drawn(30)
		check(SaveService.save_slot(&"many") == OK, "saved %d houses" % homes)
		return
	for turn in int(arg(2, "2")):
		var clock := Time.get_ticks_msec()
		check(SaveService.load_slot(&"many") == OK, "loaded")
		var called := Time.get_ticks_msec() - clock
		await RenderingServer.frame_post_draw
		var first := Time.get_ticks_msec() - clock
		await _settled()
		print("RESULT load %d ms, first picture after %d ms, all details after %d ms" % [called, first, Time.get_ticks_msec() - clock])
	if arg(3) != "sections":
		return
	var clock := Time.get_ticks_usec()
	var game := ResourceLoader.load("user://saves/many.res", "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	print("RESULT part | read the file %.0f ms" % ((Time.get_ticks_usec() - clock) / 1000.0))
	clock = Time.get_ticks_usec()
	SaveService._newer_sections(game)
	SaveService._district_problem(game)
	print("RESULT part | checks before %.0f ms" % ((Time.get_ticks_usec() - clock) / 1000.0))
	SaveService._restoring = true
	for id in SaveService._load_order(game.sections, SaveService._providers):
		var provider := SaveService.get_provider(id)
		if provider == null or not game.sections.has(id):
			continue
		clock = Time.get_ticks_usec()
		provider.load_state(game.sections[id])
		var spent := (Time.get_ticks_usec() - clock) / 1000.0
		if spent > 5.0:
			print("RESULT part | %s %.0f ms" % [id, spent])
	SaveService._restoring = false
	clock = Time.get_ticks_usec()
	CommandStack.clear()
	print("RESULT part | history cleared %.0f ms" % ((Time.get_ticks_usec() - clock) / 1000.0))
	clock = Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	print("RESULT part | first frame %.0f ms" % ((Time.get_ticks_usec() - clock) / 1000.0))


func _settled() -> void:
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	while lane.registry._details.is_processing():
		await RenderingServer.frame_post_draw
