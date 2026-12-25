extends "load.gd"
## One house built among 300, undone and redone, with the Build drawer open: the call and the frame after it.


func run() -> void:
	await start_sandbox(true)
	check(SaveService.load_slot(&"many") == OK, "loaded")
	await _settled()
	EconomyManager.set_balance_cents(2_000_000_000)
	GameState.set_mode(GameState.Mode.BUILD)
	quiet_window()
	await drawn(60)
	var hud: Object = main.find_children("*", "HUDRoot", true, false)[0]
	var tiles: ScrollRow = hud.call("_drawer_tiles") if hud.has_method("_drawer_tiles") else null
	var rebuilt := [0]
	if tiles != null:
		tiles.child_entered_tree.connect(func(_n: Node) -> void: rebuilt[0] += 1)
		for box in tiles.find_children("*", "HBoxContainer", true, false):
			box.child_entered_tree.connect(func(_n: Node) -> void: rebuilt[0] += 1)
	var spent := {"build": [], "undo": [], "redo": []}
	for i in 8:
		var before: int = costs[2]
		if build_on(lots()[0], house(400 + i)) == null:
			continue
		(spent["build"] as Array).append([float(costs[2] - before), await _frame()])
		await drawn(20)
		for step in ["undo", "redo"]:
			var clock := Time.get_ticks_usec()
			CommandStack.call(step)
			var call_ms := (Time.get_ticks_usec() - clock) / 1000.0
			(spent[step] as Array).append([call_ms, await _frame()])
			await drawn(20)
	print("RESULT step | drawer nodes built during all steps: %d" % rebuilt[0])
	for step: String in spent:
		var calls: Array[float] = []
		var frames_after: Array[float] = []
		for row: Array in spent[step]:
			calls.append(row[0])
			frames_after.append(row[1])
		print("RESULT step | %s | call p50 %.0f max %.0f ms | frame after p50 %.0f max %.0f ms | %d times" % [step, pct(calls, 0.5), pct(calls, 1.0), pct(frames_after, 0.5), pct(frames_after, 1.0), calls.size()])


func _frame() -> float:
	var clock := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	return (Time.get_ticks_usec() - clock) / 1000.0
