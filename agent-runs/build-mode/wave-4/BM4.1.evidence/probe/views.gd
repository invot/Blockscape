extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Looks and frame times.  run.sh <scratch> views.gd <case> [tag]
## Cases: lawn, lots, painted, water

var camera: Camera3D
var plants: LandscapePlants


func run() -> void:
	var name := arg(1)
	await start_sandbox()
	(ServiceLocator.get_service(&"environment") as EnvironmentService).set_quality(&"high")
	plants = main.find_children("LandscapePlants", "", true, false)[0]
	var world: SubViewport = main.get_node("%WorldViewport")
	camera = Camera3D.new()
	camera.far = 2000
	world.add_child(camera)
	if name == "lots":
		await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
		for lot in lots().slice(0, 6):
			build_on(lot, cottage())
	elif name == "painted":
		await paint_cover(Rect2(-60, -60, 50, 50), TerrainBrush.Mix.FLOWERS)
		await paint_cover(Rect2(-5, -60, 60, 60), TerrainBrush.Mix.WOODLAND)
	elif name == "water":
		var tool: TerrainTool = main.find_children("TerrainBrushTool", "", true, false)[0]
		tool.set_option(&"mode", "Lake")
		tool.begin_stroke(Vector2(0, -40))
		tool.commit()
	camera.make_current()
	for node in main.find_children("*", "ZoneOverlayMesh", true, false) + main.find_children("*", "CommunityOverlay", true, false) + main.find_children("HUDRoot", "", true, false):
		node.visible = false
	await frames(30)
	var h := func(x: float, z: float) -> float: return TerrainService.get_height_at(x, z)
	var views := []
	match name:
		"lawn":
			views = [["eye", Vector3(0, h.call(0, 14) + 1.6, 14), Vector3(0, h.call(0, 0) + 0.3, 0)],
				["down", Vector3(3, h.call(3, 5) + 1.5, 5), Vector3(3, h.call(3, 3), 3)],
				["builder", Vector3(0, h.call(0, 0) + 14, 26), Vector3(0, h.call(0, 0), 0)],
				["high", Vector3(0, 60, 75), Vector3.ZERO],
				["district", Vector3(0, 190, 230), Vector3.ZERO]]
		"lots":
			var home := lane.registry.get_all()[0]
			var c := home.transform.origin
			views = [["grass", c + Vector3(9, 1.0, 13), c + Vector3(0, 1.0, 0)],
				["yard", c + Vector3(14, 9, 18), c], ["side", c + Vector3(-9, 1.5, 9), c + Vector3(0, 0.6, 0)],
				["street", c + Vector3(30, 40, 50), c]]
		"painted":
			views = [["flowers", Vector3(-35, h.call(-35, -5) + 1.6, -5), Vector3(-35, h.call(-35, -20), -20)],
				["wood", Vector3(25, h.call(25, 5) + 1.6, 5), Vector3(25, h.call(25, -20) + 2, -20)],
				["above", Vector3(0, 45, 30), Vector3(0, 0, -30)]]
		"water":
			views = [["bank", Vector3(0, h.call(0, 2) + 2.0, 2), Vector3(0, 0, -20)], ["above", Vector3(0, 30, 20), Vector3(0, 0, -35)]]
	for view: Array in views:
		camera.look_at_from_position(view[1], view[2])
		await frames(4)
		var waited := 0
		while not plants.cover.is_settled() and waited < 400:
			await frames(1)
			waited += 1
		await frames(40)
		print("INFO %s settled after %d frames %s" % [view[0], waited, plants.cover.get_stats()])
		get_tree().root.get_texture().get_image().get_region(Rect2i(500, 380, 640, 360)).save_png("%s/%s_%s_crop.png" % [out_dir, name, view[0]])
		await shot("%s_%s%s" % [name, view[0], arg(2)])
