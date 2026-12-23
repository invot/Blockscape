extends "res://agent-runs/build-mode/wave-5/BM5.5.evidence/probe/mix.gd"
## The frames after the first path of a full district, and after the ones that follow. Runs in the
## Wave 5 tree too. first.gd <brick|gravel...> : 300 houses, no fences.

func run() -> void:
	await start_sandbox()
	quiet_window()
	parts()
	root = main.find_children("*", "RoadRoot", true, false)[0]
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	network = RoadService.get_network()
	lane.registry._bulk_load = true
	var homes: Array[BuildingInstance] = []
	for lot in lots():
		if homes.size() < 300:
			var home := build_on(lot, custom(homes.size()))
			if home != null:
				homes.append(home)
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	await calm()
	await frames(120)
	var wrap: GDScript = load("res://core/build_mode/bm6_5_c/LinkedEdit.gd") if ResourceLoader.exists("res://core/build_mode/bm6_5_c/LinkedEdit.gd") else null
	print("INFO houses %d, linked %s" % [homes.size(), wrap != null])
	var out := []
	for round in 8:
		var home: BuildingInstance = homes[[21, 21, 21, 60, 61, 150, 151, 220][round]]
		var ring: PackedVector2Array = home.get_footprint_world()
		var c := Vector2(home.transform.origin.x, home.transform.origin.z)
		var n: Vector2 = (ring[1] - ring[0]).normalized().orthogonal()
		n = n if n.dot((ring[0] + ring[1]) * 0.5 - c) > 0 else -n
		var foot: Vector2 = ring[0].lerp(ring[1], 0.4)
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([foot + n * 2.6, foot + n * 0.05]), "width": 1.2, "curved": false, "surface": StringName(arg(1, "brick")) if round != 2 else &"flagstone", "edge": &""})
		if not plan["ok"]:
			print("INFO no path: ", plan["reason"])
			continue
		var command: EditorCommand = RoadCommand.new(network, plan)
		if wrap != null:
			command = wrap.wrap(command)
		var from := Time.get_ticks_usec()
		var ok := CommandStack.commit(command)
		var commit_ms := (Time.get_ticks_usec() - from) / 1000.0
		var rows := []
		for i in 12:
			var f := Time.get_ticks_usec()
			await get_tree().process_frame
			rows.append(int((Time.get_ticks_usec() - f) / 1000.0))
		print("INFO release %d %s commit %.0f ms, frames %s" % [round, ok, commit_ms, rows])
		out.append(rows.max())
		await calm()
		CommandStack.undo()
		await calm()
	print("RESULT worst frame after each release ", out)
