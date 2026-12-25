extends "res://tests/acceptance/landscape_smoke.gd"
## Matched views for judging car proportions on streets, avenues and side roads.
## Run using -- --dev, optionally with --before for a baseline capture.

func _render() -> void:
	root.size = Vector2i(1440, 900)
	main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	tools = root.get_node("ToolService")
	bus = root.get_node("EventBus")
	await process_frame
	root.get_node("GameState").set_mode(4)
	root.get_node("EconomyManager").is_infinite_funds = true
	root.get_node("GameClock").set_speed(0)
	var models := load("res://systems/roads/VehicleModels.gd") as GDScript
	for i in models.MODELS.size():
		print(models.MODELS[i], " ", models.mesh(i).get_aabb().size)
	_place(&"road_pick:street", Vector2(-100,0), Vector2(100,0))
	_place(&"road_pick:avenue", Vector2(-100,-42), Vector2(100,-42))
	_place(&"road_pick:street_narrow", Vector2(-100,36), Vector2(100,36))
	_place(&"road_pick:street", Vector2(25,-81), Vector2(25,65))
	tools.deactivate()
	var network = root.get_node("RoadService").get_network()
	var traffic = network.get_parent()._traffic
	traffic._elapsed = 5.0
	traffic._process(0)
	var suffix := "_before" if OS.get_cmdline_user_args().has("--before") else ""
	for view in [["street",Vector3(-49,0,0),-24,43,21],["district",Vector3(-17,0,-2),18,59,86],
			["junction",Vector3(22,0,-23),33,55,45]]:
		main.camera.set_view(view[1],view[2],view[3],view[4])
		for i in 6:
			await RenderingServer.frame_post_draw
		var shot: Image = main.world_viewport.get_texture().get_image()
		if shot.save_png("res://shots/scale_%s%s.png" % [view[0], suffix]) != OK:
			quit(1)
			return
	quit(0)
