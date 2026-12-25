extends "ui.gd"
## What the marks cost with 300 houses: every hover and every step of a growing marquee.

func run() -> void:
	await begin()
	EconomyManager.set_balance_cents(2_000_000_000)
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	for lot in lots():
		if houses.size() < 300:
			var one := build_on(lot, custom(houses.size()))
			if one != null:
				houses.append(one)
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	print("RESULT %d houses, %d roads" % [houses.size(), RoadService.get_segments().size()])
	await frames(200)
	await mode(GameState.Mode.BUILD)
	await strip(&"demolish")
	await aim(Vector2.ZERO, 25.0, 55.0, 300.0)
	var tool: DemolishTool = ToolService.get_active_tool()
	for round in 2:
		var times: Array[float] = []
		var resting: Array[float] = []
		for i in 400:
			var p := Vector2(-150 + (i % 40) * 7.5, -150 + (i / 40) * 30.0)
			var event := InputEventMouseMotion.new()
			event.position = px(p)
			var hit := {"hit": true, "position": Vector3(p.x, 0, p.y), "screen": px(p)}
			var clock := Time.get_ticks_usec()
			tool.handle_pointer(event, hit)
			times.append((Time.get_ticks_usec() - clock) / 1000.0)
			clock = Time.get_ticks_usec()
			tool.handle_pointer(event, hit)
			resting.append((Time.get_ticks_usec() - clock) / 1000.0)
			if i % 20 == 0:
				await frames(1)
		resting.sort()
		print("RESULT the same thing again: p50 %.2f worst %.2f ms" % [pct(resting, 0.5), resting[-1]])
		times.sort()
		print("RESULT hover, pass %d: p50 %.2f p95 %.2f worst %.2f ms" % [round, pct(times, 0.5), pct(times, 0.95), times[-1]])
	tool.set_option(&"gesture", 1)
	var steps: Array[float] = []
	var most := 0
	for i in 60:
		var reach := 5.0 + i * 3.0
		var clock := Time.get_ticks_usec()
		tool._held_at = -1000
		tool.set_marquee_polygon(PackedVector2Array([Vector2(-reach, -reach), Vector2(reach, -reach), Vector2(reach, reach), Vector2(-reach, reach)]))
		steps.append((Time.get_ticks_usec() - clock) / 1000.0)
		if steps[-1] > 60.0 and most < 100:
			print("INFO slow look ", steps[-1], " things ", tool.get_removal_targets().size(), " waiting ", ghost_waiting())
		most = maxi(most, tool.get_removal_targets().size())
		await frames(1)
	print("RESULT marquee looks %s" % [steps.map(func(t: float) -> String: return "%.1f" % t)])
	print("RESULT most marked %d" % most)
	await picture("f_marquee_300")


func ghost_waiting() -> int:
	var marks := main.find_children("*", "RemovalHighlight", true, false)
	return marks[0]._waiting.size() if not marks.is_empty() else -1
