extends "res://agent-runs/build-mode/wave-11/BM11.3.evidence/probe/district.gd"
## A flower meadow and a wood, at eye level, from the usual height and from far away.
## meadow.gd <shots|quiet>: pictures as well, or numbers only.


func run() -> void:
	await start_sandbox(true)
	quiet_window()
	camera = main.get_node("%RTSCamera3D")
	plants = main.find_children("*", "LandscapePlants", true, false)[0]
	canvas = TerrainService.get_canvas()
	await paint_cover(Rect2(-150, -120, 140, 200), TerrainBrush.Mix.WOODLAND)
	await paint_cover(Rect2(10, -120, 140, 200), TerrainBrush.Mix.FLOWERS)
	await frames(200)
	for scene: Array in [["wood", Vector2(-80, -20)], ["edge", Vector2(-4, -20)], ["meadow", Vector2(80, -20)]]:
		var at: Vector2 = scene[1]
		var spot := Vector3(at.x, TerrainService.get_height_at(at.x, at.y), at.y)
		for view: Array in [["eye", 6.0, 9.0], ["usual", 35.0, 45.0], ["far", 50.0, 180.0]]:
			await time_path("%s %s" % [scene[0], view[0]], rts_path(spot, view[1], view[2], 90.0), 200)
			info()
			if arg(1) == "shots":
				for turn: float in [20.0, 80.0]:
					camera.set_view(spot, turn, view[1], view[2])
					await frames(40)
					await shot("%s_%s_%d" % [scene[0], view[0], turn])
