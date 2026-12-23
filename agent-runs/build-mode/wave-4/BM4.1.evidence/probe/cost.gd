extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Frame cost with and without the ground cover.  run.sh <scratch> cost.gd <bare|woodland|street> [low|medium|high]


func run() -> void:
	var name := arg(1)
	await start_sandbox()
	var environment: EnvironmentService = ServiceLocator.get_service(&"environment")
	if arg(2) != "":
		environment.set_quality(StringName(arg(2)))
	var plants: LandscapePlants = main.find_children("LandscapePlants", "", true, false)[0]
	var centre := Vector3.ZERO
	if name == "woodland":
		await paint_cover(Rect2(-192, -192, 384, 384), TerrainBrush.Mix.WOODLAND)
	elif name == "street":
		await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
		for lot in lots().slice(0, 20):
			build_on(lot, cottage())
		centre = lane.registry.get_all()[4].transform.origin
	await frames(60)
	quiet_window()
	var world: SubViewport = main.get_node("%WorldViewport")
	var camera := Camera3D.new()
	camera.far = 2000
	world.add_child(camera)
	camera.make_current()
	var h := TerrainService.get_height_at(centre.x, centre.z)
	for view: Array in [["eye", 1.7, 14.0], ["builder", 14.0, 26.0], ["district", 190.0, 230.0]]:
		for shown: bool in [false, true]:
			plants.cover.visible = shown
			var orbit := func(t: float) -> void:
				var a := t * PI * 0.5
				camera.look_at_from_position(centre + Vector3(sin(a) * view[2], h + view[1], cos(a) * view[2]), centre + Vector3.UP * (h + 0.5))
			await time_path("%s %s %s" % [name, view[0], "cover" if shown else "none"], orbit, 300)
	# Panning fast across the district: tiles come and go all the time.
	plants.cover.visible = true
	var before := plants.cover.rebuilt
	await time_path("%s pan" % name, func(t: float) -> void:
		var x := lerpf(-150.0, 150.0, t)
		camera.look_at_from_position(Vector3(x, 12, 20), Vector3(x + 5, 0, -10)), 300)
	print("INFO tiles built during the pan ", plants.cover.rebuilt - before)
	memory(name)
