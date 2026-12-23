extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Which system takes the long frame after a new building beside a street in the 300-building district, and what roads take of it.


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
	var suspects: Array[Node] = [null]
	for child in root_children():
		suspects.append(child)
	var i := 0
	for suspect in suspects:
		var free := lots()
		if free.is_empty():
			break
		var mode := Node.PROCESS_MODE_INHERIT
		if suspect != null:
			mode = suspect.process_mode
			suspect.process_mode = Node.PROCESS_MODE_DISABLED
		build_on(free[i * 3 % free.size()], custom(300 + i))
		i += 1
		var most := 0.0
		var last := Time.get_ticks_usec()
		for f in 8:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			most = maxf(most, (now - last) / 1000.0)
			last = now
		if suspect != null:
			suspect.process_mode = mode
		print("RESULT longest frame %.0f ms without %s" % [most, suspect.get_path() if suspect != null else "nothing"])
		await frames(25)


func root_children() -> Array[Node]:
	var world := RoadService.get_tree().root.find_children("*", "RoadRoot", true, false)[0].get_parent()
	var out: Array[Node] = []
	for child in world.get_children():
		out.append(child)
		if child.get_child_count() < 12:
			out.append_array(child.get_children().filter(func(node: Node) -> bool: return node.get_script() != null))
	return out
