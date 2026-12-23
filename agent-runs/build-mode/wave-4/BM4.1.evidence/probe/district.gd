extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Who pays for the long frames of the 300 building district?  run.sh <scratch> district.gd


func run() -> void:
	await start_sandbox()
	(ServiceLocator.get_service(&"environment") as EnvironmentService).set_quality(&"high")
	quiet_window()
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	var placed := 0
	for lot in lots():
		if placed < 300 and build_on(lot, custom(placed)) != null:
			placed += 1
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	await frames(60)
	var plants: LandscapePlants = main.find_children("LandscapePlants", "", true, false)[0]
	var gardens: Node = main.find_children("LotGardens", "", true, false)[0] if not main.find_children("LotGardens", "", true, false).is_empty() else null
	print("INFO buildings %d, gardens node %s, cover %s" % [placed, gardens, plants.cover.get_stats()])
	var focus := lane.registry.get_all()[0].transform.origin
	# Called by hand instead of by the engine, so each can be timed.
	var parts := {"cover": plants.cover, "plants": plants, "gardens": gardens}
	for part: Node in parts.values():
		part.set_process(false)
	var spent := {"cover": 0.0, "plants": 0.0, "gardens": 0.0}
	var worst := spent.duplicate()
	var timed := func(step: Callable) -> Callable:
		return func(t: float) -> void:
			step.call(t)
			for id: String in parts:
				var from := Time.get_ticks_usec()
				parts[id]._process(0.016)
				var ms := (Time.get_ticks_usec() - from) / 1000.0
				spent[id] += ms / 200.0
				worst[id] = maxf(worst[id], ms)
	for round in 2:
		var path := rts_path(focus, 25.0, 12.0, 90.0)
		plants.cover.visible = true
		var built := plants.cover.rebuilt
		await _close("all, by hand", timed.call(path))
		print("RESULT mean ms per frame %s | worst %s | tiles built %d | %s" % [spent, worst, plants.cover.rebuilt - built, plants.cover.get_stats()])
		for id: String in spent:
			spent[id] = 0.0
			worst[id] = 0.0
		await _close("cover drawn, nothing processed", path)
		plants.cover.visible = false
		await _close("cover hidden, nothing processed", path)


func _close(label: String, step: Callable) -> void:
	step.call(0.0)
	await drawn(60)
	var spent: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 200:
		step.call(i / 200.0)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		spent.append((now - last) / 1000.0)
		last = now
	var slow := spent.filter(func(ms: float) -> bool: return ms > 30.0).size()
	var sum := 0.0
	for ms in spent:
		sum += ms
	print("RESULT %s | mean %.1f p50 %.1f max %.1f | frames over 30 ms: %d of 200 | script process %.1f ms" % [label, sum / 200.0,
		pct(spent, 0.5), pct(spent, 1.0), slow, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
