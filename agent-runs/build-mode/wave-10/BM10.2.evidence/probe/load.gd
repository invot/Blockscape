extends "res://agent-runs/build-mode/wave-8/BM8.2.evidence/probe/speed.gd"
## 300 houses with a bed and a climber each: draws and frame time with the additions of BM10.2
## and without them, in turns; then a planting stroke with and without growing in.


func run() -> void:
	await start_sandbox(true)
	quiet_window()
	fences = ServiceLocator.get_service(&"fences")
	camera = main.get_node("%RTSCamera3D")
	var wind := ServiceLocator.get_service(&"environment") as EnvironmentService
	var store: ClimberStore = ServiceLocator.get_service(&"climbers")
	var view: ClimberView = ServiceLocator.get_service(&"climber_view")
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	var homes: Array[ZoneParcel] = []
	for lot in lots():
		if homes.size() < 300 and build_on(lot, custom(homes.size())) != null:
			homes.append(lot)
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	await frames(120)
	var focus: Vector3 = lane.registry.get_all()[0].transform.origin
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var kinds := ["ivy", "rose", "clematis", "honeysuckle", "wisteria", "grape"]
	var before := canvas.cover.get_data()
	for i in homes.size():
		var out := homes[i].frontage_dir
		var side := out.orthogonal()
		var back := homes[i].get_centroid() - out * 6.5
		beds(canvas, back, 2.5)
		if not CommandStack.commit(fences.build_fence(&"picket", 1.6, PackedVector2Array([back - side * 3.0, back + side * 3.0]))):
			continue
		fences.draw_now()
		CommandStack.commit(store.plant(kinds[i % 6], ClimberRules.host_on(fences.get_climb_surfaces(fences.get_fences()[-1]["id"])[0], 3.0)))
	var side_px := canvas.get_resolution()
	var after := canvas.cover.get_data()
	canvas.cover.set_data(side_px, side_px, false, canvas.cover.get_format(), before)
	canvas.restore_cover(Rect2i(0, 0, side_px, side_px), after)
	while view.is_busy():
		await frames(1)
	await get_tree().create_timer(8.0).timeout
	var plants: LandscapePlants = main.find_children("*", "LandscapePlants", true, false)[0]
	check(not plants.is_growing(), "300 gardens restored at once do not grow in")
	var swinging: Array[MultiMeshInstance3D] = []
	for node: MultiMeshInstance3D in view.find_children("hang_*", "MultiMeshInstance3D", true, false):
		swinging.append(node)
	print("RESULT %d homes, %d climber nodes, %d of them hanging" % [homes.size(), view.find_children("*", "MultiMeshInstance3D", true, false).size(), swinging.size()])
	var twins := swinging.map(func(node: MultiMeshInstance3D) -> Material: return node.material_override)
	for round in 3:
		for with: bool in [false, true]:
			for i in swinging.size():
				swinging[i].material_override = twins[i]
				if not with:
					swinging[i].material_override = ClimberMesher._loose.find_key(twins[i])
			canvas.get_surface_material().set_shader_parameter(&"gust_afar", 0.10 if with else 0.0)
			await time_path("%s close" % ("with" if with else "without"), rts_path(focus, 25.0, 12.0, 90.0))
			await time_path("%s district" % ("with" if with else "without"), rts_path(Vector3.ZERO, 50.0, 220.0, 60.0))
	await look(Vector2(focus.x, focus.z), 0.0, 45.0, 45.0)
	var tool := main.find_children("TerrainBrushTool", "", true, false)[0] as TerrainTool
	tool.set_option(&"mode", "Mixed planting")
	for round in 3:
		for calm: bool in [true, false]:
			wind.set_reduced_motion(calm)
			await frames(60)
			tool.begin_stroke(Vector2(focus.x, focus.z))
			var times: Array[float] = []
			for i in 120:
				var start := Time.get_ticks_usec()
				tool._drag_to(Vector2(focus.x + sin(i * 0.05) * 25.0, focus.z + cos(i * 0.09) * 12.0))
				await RenderingServer.frame_post_draw
				times.append((Time.get_ticks_usec() - start) / 1000.0)
			tool.commit()
			for i in 60:
				var start := Time.get_ticks_usec()
				await RenderingServer.frame_post_draw
				times.append((Time.get_ticks_usec() - start) / 1000.0)
			print("RESULT stroke %s: p50 %.1f p95 %.1f max %.1f ms" % ["as before" if calm else "growing", p(times, 0.5), p(times, 0.95), p(times, 1.0)])
			CommandStack.undo()
			await frames(60)
	wind.set_reduced_motion(false)
