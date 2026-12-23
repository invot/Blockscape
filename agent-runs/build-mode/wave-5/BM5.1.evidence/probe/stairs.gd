extends "res://agent-runs/build-mode/wave-5/BM5.1.evidence/probe/looks.gd"
## Houses on sloping lots, whose entrances get steps, and a path from each door to the street.


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	network = RoadService.get_network()
	var side := canvas.get_resolution()
	var heights := canvas.get_height_region(Rect2i(0, 0, side, side))
	for z in side:
		for x in side:
			var p := canvas.pixel_to_world(x, z)
			heights[z * side + x] += 6.0 * smoothstep(40.0, 130.0, p.x) * smoothstep(20.0, 60.0, p.y) * smoothstep(185.0, 150.0, p.y)
	canvas.set_height_region(Rect2i(0, 0, side, side), heights)
	await frames(60)
	await add_community(Rect2(60, 60, 100, 90), Vector2(18, 28))
	camera = Camera3D.new()
	camera.fov = 45
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	var free := lots()
	var n := 0
	for family: StringName in [&"brownstone", &"victorian", &"craftsman", &"townhouse", &"cottage"]:
		var maker := BlockSession.new()
		maker.new_building()
		maker.plan.seed_value = 7
		if not maker.request_action(&"set_family", {"value": family, "scope": &"building"}):
			print("INFO no family ", family)
			continue
		maker.set_mass(1, {"w": 8.0, "d": 7.0, "floors": 2})
		var home: BuildingInstance = null
		while home == null and not free.is_empty():
			home = build_on(free.pop_front(), maker.plan)
		if home == null:
			break
		await frames(60)
		var door: Dictionary = PathDoors.of(home)[0]
		var at: Vector2 = door["at"]
		var out: Vector2 = door["normal"]
		var street := network.nearest_street(at, 60.0)
		check(lay([at, at + out * 3.0, street["point"]], &"brick", {"width": 1.4, "curved": false}), "path to the %s" % family)
		await frames(120)
		var eye := at + out * 4.5 + out.orthogonal() * 3.5
		await photo("stairs_%s" % family, Vector3(eye.x, 2.2, eye.y), Vector3(at.x + out.x, 0.3, at.y + out.y))
		n += 1
		if n == 3:
			break
	print("INFO houses looked at ", n)
