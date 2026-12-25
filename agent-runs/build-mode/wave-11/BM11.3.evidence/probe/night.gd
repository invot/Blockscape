extends "res://agent-runs/build-mode/wave-11/BM11.3.evidence/probe/district.gd"
## Trees, shrubs, beds and climbers in the light of the day and of the looks, wind still.


func run() -> void:
	await start_sandbox(true)
	camera = main.get_node("%RTSCamera3D")
	canvas = TerrainService.get_canvas()
	fences = ServiceLocator.get_service(&"fences")
	(ServiceLocator.get_service(&"environment") as EnvironmentService).set_reduced_motion(true)
	await paint_cover(Rect2(-40, -40, 34, 40), TerrainBrush.Mix.WOODLAND)
	await paint_cover(Rect2(6, -40, 30, 34), TerrainBrush.Mix.FLOWERS)
	var store: ClimberStore = ServiceLocator.get_service(&"climbers")
	for i in 3:
		CommandStack.commit(fences.build_fence(&"cedar", 1.8, PackedVector2Array([Vector2(-12 + i * 8, 6), Vector2(-5 + i * 8, 6)])))
		fences.draw_now()
		CommandStack.commit(store.plant(["ivy", "rose", "grape"][i], ClimberRules.host_on(fences.get_climb_surfaces(fences.get_fences()[-1]["id"])[0], 3.0)))
	await frames(300)
	(main.get_node("%HUD") as CanvasLayer).visible = false
	var stage := ServiceLocator.get_service(&"presentation") as PresentationService
	for look_id: StringName in [&"live", &"golden", &"evening", &"night"]:
		stage.show_look(look_id, true)
		for view: Array in [["trees", Vector2(-10, -14), 30.0, 40.0], ["climbers", Vector2(-2, 6), 12.0, 14.0], ["far", Vector2(0, -20), 45.0, 170.0]]:
			await look(view[1], 190.0 if view[0] != "climbers" else 20.0, view[2], view[3])
			await frames(60)
			await shot("%s_%s" % [view[0], look_id])
