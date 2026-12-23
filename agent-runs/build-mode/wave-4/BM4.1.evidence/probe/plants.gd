extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Wave 0 plants.gd with the replant call of BM4.1.  run.sh <scratch> plants.gd <fixture>
## Fixtures: bare, meadow, woodland80, woodland. Also: edge_road, edge_water, edge_grass (screenshots).

const FIXTURES := {"bare": [Rect2(), 0], "meadow": [Rect2(-40, -40, 80, 80), TerrainBrush.Mix.FLOWERS],
	"woodland80": [Rect2(-40, -40, 80, 80), TerrainBrush.Mix.WOODLAND],
	"woodland": [Rect2(-192, -192, 384, 384), TerrainBrush.Mix.WOODLAND]}


func run() -> void:
	var name := arg(1)
	if name.begins_with("edge_"):
		await _edge(name.trim_prefix("edge_"))
		return
	await start_sandbox()
	(ServiceLocator.get_service(&"environment") as EnvironmentService).set_quality(&"high")
	environment()
	var row: Array = FIXTURES[name]
	if int(row[1]) != 0:
		await paint_cover(row[0], row[1])
	var plants: LandscapePlants = main.find_children("LandscapePlants", "", true, false)[0]
	await frames(60)
	plants.set_process(false)
	for i in 3:
		plants._construction_changed([GridManager.get_bounds()] as Array[Rect2])
		var spent: Array[float] = []
		while not plants._dirty.is_empty():
			var t := Time.get_ticks_usec()
			plants._process(0.0)
			spent.append((Time.get_ticks_usec() - t) / 1000.0)
		var total := 0.0
		for ms in spent:
			total += ms
		print("RESULT replant | %s | total %.1f ms over %d frames, worst %.1f" % [name, total, spent.size(), pct(spent, 1.0)])
	plants.set_process(true)
	quiet_window()
	var world: SubViewport = main.get_node("%WorldViewport")
	var camera := Camera3D.new()
	camera.far = 2000
	world.add_child(camera)
	camera.make_current()
	var h := TerrainService.get_height_at(0, 0)
	for view: Array in [["grass", Vector3(0, h + 1.7, 14), Vector3(0, h + 0.5, 0)], ["district", Vector3(0, 190, 230), Vector3.ZERO]]:
		camera.look_at_from_position(view[1], view[2])
		await time_path("%s %s" % [name, view[0]], func(_t: float) -> void: pass, 300)
		await shot("plants_%s_%s" % [name, view[0]])
	memory(name)


func _edge(border: String) -> void:
	LaunchOptions.sandbox_settings = {"scale": 1, "biome": "meadow", "border": border, "lot": Vector2(18, 28), "free": true}
	LaunchOptions.request(LaunchOptions.Kind.SANDBOX)
	await start_main()
	await frames(60)
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	for view: Array in [["south", Vector3(0, 0, 185), 0.0], ["corner", Vector3(185, 0, 185), 45.0]]:
		camera.set_view(view[1], view[2], 28.0, 60.0)
		await frames(30)
		await shot("edge_%s_%s" % [border, view[0]])
