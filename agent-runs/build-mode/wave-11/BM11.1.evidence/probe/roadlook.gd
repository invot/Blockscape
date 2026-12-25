extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## The road look on a plane that falls 0, 3 or 8 %: straight with parking, T, cross, slanted arm, curve, dead
## end, by day and at night. roadlook.gd <fall in %> [views, with commas]. Runs in the tree of the earlier look too (disk path).
## The other shapes (roundabout, ring, one-way, bridge) and the search for ground above the road: BM11.8 views.gd.


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(900_000_000)
	var fall := float(arg(1, "0")) / 100.0
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var size := canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(size * size)
	for z in size:
		for x in size:
			var p := canvas.pixel_to_world(x, z)
			values[z * size + x] = 14.0 + p.x * fall
	canvas.set_height_region(Rect2i(0, 0, size, size), values)
	canvas.flush_all()
	await frames(30)
	var net := RoadService.get_network()
	var library := RoadProfileLibrary.new(false)
	for row: Array in [[Vector2(-90, 0), Vector2(90, 0), &"street", 0.0], [Vector2(-30, 0), Vector2(-30, -60), &"street", 0.0], [Vector2(40, -55), Vector2(40, 60), &"street", 0.0],
			[Vector2(0, 0), Vector2(-45, 55), &"street", 0.0], [Vector2(90, 0), Vector2(125, 50), &"street", -10.0], [Vector2(-100, -80), Vector2(90, -80), &"avenue", 0.0]]:
		var ends := []
		for k in 2:
			ends.append(Vector3(row[k].x, TerrainService.get_height_at(row[k].x, row[k].y), row[k].y))
		var from: StringName = &"" # a road that starts at another's end takes that end, as a click there does
		for node in net.get_nodes():
			if node.position.distance_to(ends[0]) < 0.5:
				from = node.id
		var plan := net.plan_placement(from, ends[0], ends[1], library.get_profile(row[2]), row[3] != 0.0, row[3])
		if not plan["ok"] or not CommandStack.commit(RoadCommand.new(net, plan)):
			check(false, "road %s: %s" % [row, plan.get("reason", "")])
	print("INFO segments ", net.get_segment_count())
	await frames(60)
	for node in main.find_children("*", "HUDRoot", true, false):
		node.hide()
	var rig: RTSCamera3D = main.get_node("%RTSCamera3D")
	rig.set_view(Vector3(65, 14, 0), 20, 40, 22)
	await frames(60)
	var stage: Object = ServiceLocator.get_service(&"presentation")
	for look: String in ["day", "night"]:
		if look == "night":
			if stage == null:
				break
			stage.call("show_look", &"night", true)
			await frames(60)
		for view: Array in [["straight", 65, 0, 0, 50, 24], ["t", -30, -2, 30, 48, 34], ["cross", 40, 0, 25, 48, 36], ["slant", 0, 2, 200, 50, 34], ["curve", 105, 22, 30, 50, 40], ["deadend", -45, 52, 40, 35, 22], ["avenue", -30, -80, 20, 45, 30], ["joint", 90, 1, 20, 50, 24], ["short", -14, 0, 20, 55, 17]]:
			if not arg(2).is_empty() and not str(view[0]) in arg(2).split(","):
				continue
			if look == "night" and not view[0] in ["cross", "avenue"]:
				continue
			rig.set_view(Vector3(view[1], TerrainService.get_height_at(view[1], view[2]), view[2]), view[3], view[4], view[5])
			await frames(12)
			await shot("look_%s_%s_%s_%s" % [OS.get_environment("LOOK"), arg(1, "0"), look, view[0]])
