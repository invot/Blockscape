extends "res://agent-runs/build-mode/wave-7/BM6.2b.evidence/probe/people.gd"
## BM11.5: ticks.gd old|new [porches]: 300 houses, 1,200 people, ten garden paths laid one after
## the other; every crowd tick in the 1.5 s after each. One crowd per run: they share caches.


func run() -> void:
	rng.seed = 5
	var homes := await district(300)
	for own in main.find_children("*", "CrowdRenderer", true, false):
		own.auto_update = false
		own.visible = false
	var tester: Object = Rig.new()
	service = tester._spawn_sim(1200)
	tester._add_walkers(service, 1200)
	var table := service.get_table()
	var spots := PackedVector2Array()
	for home in homes:
		spots.append(parcels.parcel_at(Vector2(home.transform.origin.x, home.transform.origin.z)).get_centroid())
	for agent in 1200:
		table.set_plan_position(agent, spots[agent % spots.size()])
	rig.set_view(ground(0, 0), 0.0, 60.0, 60.0)
	await frames(30)
	var made := load((get_script() as GDScript).resource_path.get_base_dir() + "/old/old_renderer.gd") if arg(1) == "old" else CrowdRenderer
	var one: Node3D = made.new()
	one.auto_update = false
	main.get_node("%WorldViewport").add_child(one)
	one.setup(1200)
	one.set_service(service)
	one.set_camera(rig if rig is Camera3D else rig.find_children("*", "Camera3D", true, false)[0])
	var slots: Object = one._slots
	var calm_ticks: Array[float] = []
	for tick in 1200:
		for agent in range(tick % 10, 1200, 10):
			if rng.randf() < 0.004:
				table.set_plan_position(agent, spots[rng.randi() % spots.size()])
		var began := Time.get_ticks_usec()
		one.sample_now()
		if tick >= 600:
			calm_ticks.append((Time.get_ticks_usec() - began) / 1000.0)
		if tick % 10 == 0:
			await get_tree().process_frame
	print("RESULT %s calm | p50 %.2f p95 %.2f max %.2f ms" % [arg(1), pct(calm_ticks, 0.5), pct(calm_ticks, 0.95), pct(calm_ticks, 1.0)])
	var edits: Array[float] = []
	var firsts: Array[float] = []
	for i in 10:
		var home: BuildingInstance = homes.slice(100 + i * 10).filter(func(h: BuildingInstance) -> bool: return not PathDoors.of(h).is_empty())[0]
		var door: Dictionary = PathDoors.of(home)[0]
		var at: Vector2 = door["at"] + door["normal"] * 0.05
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([at, at + door["normal"] * 3.0]), "width": 1.2, "curved": false, "surface": &"brick", "edge": &""})
		if plan["ok"]:
			CommandStack.commit(RoadCommand.new(network, plan))
		else:
			print("INFO refused ", plan.get("reason"))
		await frames(3)
		var row: Array[float] = []
		for k in 30:
			var began := Time.get_ticks_usec()
			one.sample_now()
			row.append(snappedf((Time.get_ticks_usec() - began) / 1000.0, 0.1))
			await get_tree().process_frame
		edits.append_array(row)
		firsts.append_array(row.slice(0, 12))
		print("INFO edit %d %s" % [i, row])
	print("RESULT %s 30 ticks after an edit | p50 %.2f p95 %.2f max %.2f ms" % [arg(1), pct(edits, 0.5), pct(edits, 0.95), pct(edits, 1.0)])
	print("RESULT %s 12 ticks after an edit | p50 %.2f p95 %.2f max %.2f ms" % [arg(1), pct(firsts, 0.5), pct(firsts, 0.95), pct(firsts, 1.0)])
