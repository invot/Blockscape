extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/people.gd"
## Retired: works the design out without its place in the city. Use real.gd and pathway.gd.
## Garden paths drawn with the mouse, along the front through the tables and up to the door.


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(2_000_000_000)
	camera = main.get_node("%RTSCamera3D")
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	tool = main.find_children("*", "FenceTool", true, false)[0]
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text")))
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var paths: PathTool = main.find_children("*", "PathTool", true, false)[0]
	var done := 0
	for lot in lots():
		if done == 3:
			break
		var house := build_on(lot, styled(KINDS[[0, 3, 2][done]]))
		if house == null:
			continue
		# Back from the street, so that there is a front garden.
		house.transform.origin -= Vector3(lot.frontage_dir.x, 0, lot.frontage_dir.y) * 3.0
		lane.registry._sync_bake()
		await frames(30)
		var before := measure("before a path", house, lot)
		var w: float = BlockPlan.from_dict(house.blueprint.blocks).masses[0]["w"]
		for turn in 2:
			var at := World.place(house.transform, house.blueprint.footprint_centroid())
			var ends := [Vector3(-1.5, 0, -1.2), Vector3(w + 1.5, 0, -1.2)] if turn == 0 else [Vector3(w * 0.25, 0, -4.5), Vector3(w * 0.25, 0, -0.6)]
			var line := ends.map(func(p: Vector3) -> Vector2: return Vector2((at * p).x, (at * p).z))
			camera.set_process(true)
			camera.set_physics_process(true)
			await look((line[0] + line[1]) * 0.5, 0.0 if lot.frontage_dir.y > 0 else 180.0, 55.0, 22.0)
			await act(&"path_pick:brick")
			paths.set_option(&"shape", 0)
			paths.set_option(&"width", 1.3)
			paths.set_option(&"snap", false)
			await drag(line)
			ToolService.deactivate()
			await frames(60)
			var bad := measure("path %d drawn" % turn, house, lot)
			check(bad <= before, "house %d, path %d: %d items on a path or the sidewalk" % [done, turn, bad])
			await see("path_%d_%d" % [done, turn], house, lot)
		done += 1
	print("RESULT paths faults %d" % faults)
