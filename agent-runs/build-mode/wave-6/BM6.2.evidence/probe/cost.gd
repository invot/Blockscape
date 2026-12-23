extends "res://agent-runs/build-mode/wave-4/BM4.5.evidence/probe/ground.gd"
## What one new plan costs while a path is drawn in a built community. cost.gd


func run() -> void:
	await begin("meadow")
	await add_community(Rect2(-90, -90, 180, 170), Vector2(20, 30))
	await frames(120)
	var network: RoadNetwork = RoadService.get_network()
	for ends: Array in [["garden", 0.0, 9.0], ["park", 0.0, 60.0]]:
		var plan_ms := []
		var wrap_ms := []
		for i in 60:
			var from := Vector2(-160 + i * 0.05, 100) if ends[0] == "park" else Vector2(-30 + i * 0.05, -60)
			var start := Time.get_ticks_usec()
			var plan: Dictionary = PathPlan.stroke(network, {"grips": PackedVector2Array([from, from + Vector2(ends[1], ends[2])]), "surface": &"brick", "width": 1.6, "curved": false})
			var mid := Time.get_ticks_usec()
			plan_ms.append((mid - start) / 1000.0)
			if bool(plan["ok"]):
				LinkedEdit.preview(RoadCommand.new(network, plan).get_link_change())
				wrap_ms.append((Time.get_ticks_usec() - mid) / 1000.0)
			elif i == 0:
				print("INFO refused ", plan["reason"])
		for row: Array in [["plan", plan_ms], ["links", wrap_ms]]:
			var list: Array = row[1]
			list.sort()
			if not list.is_empty():
				print("INFO cost %s %s ms: middle %.2f, 95 %% %.2f, worst %.2f" % [ends[0], row[0], list[list.size() / 2], list[list.size() * 95 / 100], list[-1]])
	print("RESULT cost done")
