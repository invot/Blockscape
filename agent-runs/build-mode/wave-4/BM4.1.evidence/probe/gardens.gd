extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Laying out and publishing every garden again after one change, 300 buildings.


func run() -> void:
	await start_sandbox()
	quiet_window()
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	var placed := 0
	for lot in lots():
		if placed < 300 and build_on(lot, custom(placed)) != null:
			placed += 1
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	await frames(90)
	var gardens: Node = main.find_children("LotGardens", "", true, false)[0]
	gardens.set_process(false)
	for round in 3:
		gardens.set("_revision", [])
		var spent: Array[float] = []
		var from := Time.get_ticks_usec()
		gardens._process(0.0)
		spent.append((Time.get_ticks_usec() - from) / 1000.0)
		while not (gardens.get("_todo") as Array).is_empty() or (gardens.get("_waiting") != null and not (gardens.get("_waiting") as Array).is_empty()):
			from = Time.get_ticks_usec()
			gardens._process(0.0)
			spent.append((Time.get_ticks_usec() - from) / 1000.0)
		var sum := 0.0
		for ms in spent:
			sum += ms
		await frames(2)
		print("RESULT gardens | %d lots | total %.1f ms over %d frames, last (publish) %.1f, worst %.1f | nodes %d" % [lots().size(), sum, spent.size(), spent[-1], pct(spent, 1.0), gardens.get_child_count()])
