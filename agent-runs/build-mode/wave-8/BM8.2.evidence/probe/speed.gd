extends "res://agent-runs/build-mode/wave-6/BM6.3.evidence/probe/fence.gd"
## speed.gd: 300 houses, first without and then with a bed and a climber on a fence in each garden.


func beds(canvas: TerrainCanvas, at: Vector2, half: float) -> void:
	var a := Vector2i(canvas.world_to_pixel(at.x - half, at.y - half).round())
	var b := Vector2i(canvas.world_to_pixel(at.x + half, at.y + half).round())
	for y in range(a.y, b.y + 1):
		for x in range(a.x, b.x + 1):
			canvas.cover.set_pixel(x, y, Color8(0, 0, 0, TerrainBrush.Mix.GARDEN * 32 + 26))


func p(values: Array[float], share: float) -> float:
	values.sort()
	return values[int((values.size() - 1) * share)]


func run() -> void:
	await start_sandbox(true)
	quiet_window()
	fences = ServiceLocator.get_service(&"fences")
	camera = main.get_node("%RTSCamera3D")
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
	print("RESULT %d houses" % homes.size())
	for round in 2:
		await time_path("without close", rts_path(focus, 25.0, 12.0, 90.0))
		await time_path("without district", rts_path(Vector3.ZERO, 50.0, 220.0, 60.0))
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var kinds := ["ivy", "rose", "clematis", "honeysuckle", "wisteria", "grape"]
	var before := canvas.cover.get_data()
	var clock := Time.get_ticks_msec()
	for i in homes.size():
		var lot := homes[i]
		var out := lot.frontage_dir
		var side := out.orthogonal()
		var back := lot.get_centroid() - out * 6.5
		beds(canvas, back, 2.5)
		if not CommandStack.commit(fences.build_fence(&"picket", 1.6, PackedVector2Array([back - side * 3.0, back + side * 3.0]))):
			continue
		fences.draw_now()
		var on: Array[Dictionary] = fences.get_climb_surfaces(fences.get_fences()[-1]["id"])
		CommandStack.commit(store.plant(kinds[i % 6], ClimberRules.host_on(on[0], 3.0)))
	var side_px := canvas.get_resolution()
	var after := canvas.cover.get_data()
	canvas.cover.set_data(side_px, side_px, false, canvas.cover.get_format(), before)
	canvas.restore_cover(Rect2i(0, 0, side_px, side_px), after)
	var issued := Time.get_ticks_msec() - clock
	while view.is_busy():
		await frames(1)
	print("RESULT %d climbers issued %d ms, grown and drawn after %d ms, %d grown" % [store.get_plants().size(), issued, Time.get_ticks_msec() - clock, view.grown])
	await frames(180)
	print("RESULT idle: view processes %s, busy %s" % [view.is_processing(), view.is_busy()])
	for round in 0:
		await time_path("with close", rts_path(focus, 25.0, 12.0, 90.0))
		await time_path("with district", rts_path(Vector3.ZERO, 50.0, 220.0, 60.0))
	# What each layer costs: the same views with one of them hidden, twice in turn.
	var plants: LandscapePlants = main.find_children("*", "LandscapePlants", true, false)[0]
	var painted := canvas.cover.get_data()
	print("RESULT nodes in the climber view %d" % view.find_children("*", "MultiMeshInstance3D", true, false).size())
	for round in 2:
		for layer: String in ["all", "climbers", "fences", "beds"]:
			view.visible = layer != "climbers"
			fences.visible = layer != "fences"
			if layer == "beds":
				canvas.restore_cover(Rect2i(0, 0, side_px, side_px), before)
				await frames(180)
			await time_path("hidden %s close" % layer, rts_path(focus, 25.0, 12.0, 90.0))
			await time_path("hidden %s district" % layer, rts_path(Vector3.ZERO, 50.0, 220.0, 60.0))
			if layer == "beds":
				canvas.restore_cover(Rect2i(0, 0, side_px, side_px), painted)
				await frames(180)
	view.visible = true
	fences.visible = true
	await look(Vector2(focus.x, focus.z), 0.0, 45.0, 45.0)
	await time_path("brush view, no tool", func(_t: float) -> void: pass)
	# one brush stroke across four gardens, mouse held down, time to the visible frame
	ToolService.deactivate()
	EventBus.action_requested.emit(&"tool:terrain_brush", null)
	ToolService.set_option(&"mode", "Mixed planting")
	await look(Vector2(focus.x, focus.z), 0.0, 45.0, 45.0)
	var at := px(Vector2(focus.x, focus.z))
	button(at, MOUSE_BUTTON_LEFT, true)
	var times: Array[float] = []
	var hand: Array[float] = []
	for i in 200:
		var start := Time.get_ticks_usec()
		move_to(at + Vector2(sin(i * 0.05) * 420.0, cos(i * 0.09) * 180.0), MOUSE_BUTTON_MASK_LEFT)
		hand.append((Time.get_ticks_usec() - start) / 1000.0)
		await RenderingServer.frame_post_draw
		times.append((Time.get_ticks_usec() - start) / 1000.0)
	print("RESULT brush drag: frame p50 %.1f p95 %.1f max %.1f ms, handler p50 %.2f p95 %.2f" % [p(times, 0.5), p(times, 0.95), p(times, 1.0), p(hand, 0.5), p(hand, 0.95)])
	var start := Time.get_ticks_usec()
	button(at, MOUSE_BUTTON_LEFT, false)
	await RenderingServer.frame_post_draw
	print("RESULT brush release %.1f ms" % ((Time.get_ticks_usec() - start) / 1000.0))
	var slow: Array[float] = []
	for i in 60:
		start = Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		slow.append((Time.get_ticks_usec() - start) / 1000.0)
	print("RESULT the second after it: p50 %.1f max %.1f ms" % [p(slow, 0.5), p(slow, 1.0)])
