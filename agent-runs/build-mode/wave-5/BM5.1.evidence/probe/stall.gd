extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## The stall after a new building beside a street in the 300-building district, and what roads take of it.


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
	var root: Node = main.find_children("*", "RoadRoot", true, false)[0]
	print("INFO buildings %d segments %d nodes %d" % [lane.registry.get_count(), RoadService.get_segments().size(), RoadService.get_nodes().size()])
	EventBus.terrain_edited.connect(func(rect: Rect2) -> void: print("INFO terrain_edited ", rect))
	for i in 3:
		var from := Time.get_ticks_usec()
		root.call("_rebuild")
		var all := (Time.get_ticks_usec() - from) / 1000.0
		from = Time.get_ticks_usec()
		root.get("_traffic").rebuild(root.get("network"), root.get("_aprons"))
		print("RESULT full road rebuild %.0f ms, of it traffic %.0f ms" % [all, (Time.get_ticks_usec() - from) / 1000.0])
	for i in 4:
		var free := lots()
		if free.is_empty():
			break
		var from := Time.get_ticks_usec()
		var home := build_on(free[i * 3 % free.size()], custom(300 + i))
		var spent := (Time.get_ticks_usec() - from) / 1000.0
		var rows: Array[String] = []
		var last := Time.get_ticks_usec()
		for f in 12:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			rows.append("%.0f" % ((now - last) / 1000.0))
			last = now
		print("RESULT stall | building %s | place %.0f ms | frames after: %s ms" % [home != null, spent, " ".join(rows)])
		await frames(30)
	compare("after the placements")
	for i in 2:
		CommandStack.undo()
		await frames(20)
		compare("after undo %d" % (i + 1))


## The overlay as it stands against a fresh one, and against the triangles of the old code
## (OLD_OVERLAY = path of CommunityOverlay.gd before Wave 5).
func compare(when: String) -> void:
	var live: CommunityOverlay = main.find_children("*", "CommunityOverlay", true, false)[0]
	var full := CommunityOverlay.new()
	full.manager = live.manager
	add_child(full)
	full._process(0.0)
	var same := live._fills.size() == full._fills.size()
	var count := 0
	for i in live._fills.size():
		for key: Vector2i in live._fills[i]["tiles"]:
			var a: Array = (live._fills[i]["tiles"][key]["mesh"] as ArrayMesh).surface_get_arrays(0)
			var b: Array = (full._fills[i]["tiles"][key]["mesh"] as ArrayMesh).surface_get_arrays(0)
			same = same and a == b
			count += (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	check(same and count > 0, "overlay equals a full re-cut %s: %d vertices" % [when, count])
	if not OS.get_environment("OLD_OVERLAY").is_empty():
		var script := GDScript.new()
		script.source_code = FileAccess.get_file_as_string(OS.get_environment("OLD_OVERLAY")).replace("class_name CommunityOverlay\n", "").replace("class_name CommunityOverlay\r\n", "")
		script.reload()
		var old: Node3D = script.new()
		var was := {}
		for fill in live._fills:
			for vertex: Vector3 in old.call("_fill_triangles", fill["polygon"]):
				was[vertex] = true
			for tile: Dictionary in fill["tiles"].values():
				for vertex: Vector3 in tile["vertices"]:
					if not was.has(vertex):
						same = false
		check(same and not was.is_empty(), "and has the old code's points, %d" % was.size())
		old.free()
	full.free()
