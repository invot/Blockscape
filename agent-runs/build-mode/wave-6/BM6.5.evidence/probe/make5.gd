extends "res://agent-runs/build-mode/wave-5/BM5.5.evidence/probe/mix.gd"
## Runs in the Wave 5 tree: houses, a path to each and some across lots, saved as "wave5".

func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(90_000_000)
	parts()
	await add_community(Rect2(-90, 20, 180, 150), Vector2(26, 34), 80.0)
	network = RoadService.get_network()
	var free := lots()
	for i in 5:
		var house := build_on(free[i * 3], design("House", [[Rect2(0, 0, 12, 8), 0, 2, {"roof": "gable"}]]))
		if house == null:
			continue
		var c := Vector2(house.transform.origin.x, house.transform.origin.z)
		var ring := house.get_footprint_world()
		var foot := ring[0].lerp(ring[1], 0.3)
		var out := (foot - c).normalized()
		var n := (ring[1] - ring[0]).normalized().orthogonal()
		n = n if n.dot(out) > 0 else -n
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([foot + n * 7, foot + n * 0.05]), "width": 1.4, "curved": false, "surface": &"brick", "edge": &""})
		print("INFO house %d path %s" % [i, plan["ok"] and CommandStack.commit(RoadCommand.new(network, plan))])
	await calm()
	var out := world()
	print("INFO saved ", SaveService.save_slot(&"wave5"))
	FileAccess.open("user://wave5.txt", FileAccess.WRITE).store_string(var_to_str({"funds": out["funds"], "graph": _canon(out["graph"]), "walk": out["walk"], "curbs": out["curbs"]}))
	print("RESULT made")
