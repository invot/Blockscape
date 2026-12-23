extends "res://agent-runs/build-mode/wave-5/BM5.2.evidence/probe/real.gd"
## Frame times at eye level: bare lawn, seven crossing paths, bare again.


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	network = RoadService.get_network()
	quiet_window()
	camera = Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	camera.look_at_from_position(Vector3(12, canvas.get_height_at(12, 20) + 1.7, 20), Vector3(12, 0.5, 0))
	var hold := func(_t: float) -> void: pass
	await frames(200)
	await time_path("bare", hold, 300)
	for i in 7:
		lay([Vector2(0, -8 + i * 4), Vector2(12, -6 + i * 4), Vector2(24, -8 + i * 4)], PathSurfaces.IDS[i])
	await settle()
	await frames(200)
	await time_path("seven paths", hold, 300)
	for i in 7:
		CommandStack.undo()
	await settle()
	await frames(200)
	await time_path("bare again", hold, 300)
