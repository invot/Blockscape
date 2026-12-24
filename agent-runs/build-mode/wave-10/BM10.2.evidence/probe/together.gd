extends "res://agent-runs/build-mode/wave-5/BM5.2.evidence/probe/real.gd"
## The acceptance: one breeze over a tile border and a vine while paused; paint flowers, cancel,
## change the light, resume. Gravel path and fence dust. Nothing of the game's state moves.
var eye: Camera3D
var events: Array[Dictionary] = []


func small() -> Image:
	await drawn(1)
	return get_tree().root.get_texture().get_image()


func keep(name: String) -> void:
	var image: Image = await small()
	image.resize(1120, 630, Image.INTERPOLATE_LANCZOS)
	image.save_jpg("%s/%s.jpg" % [out_dir, name], 0.82)


func light(image: Image) -> float:
	var copy := image.duplicate() as Image
	copy.resize(32, 18, Image.INTERPOLATE_BILINEAR)
	copy.convert(Image.FORMAT_L8)
	var sum := 0
	for v in copy.get_data():
		sum += v
	return sum / 576.0


func moved(a: Image, b: Image, area: Rect2i) -> float:
	var p := a.get_region(area)
	var q := b.get_region(area)
	p.convert(Image.FORMAT_L8)
	q.convert(Image.FORMAT_L8)
	var x := p.get_data()
	var y := q.get_data()
	var sum := 0
	for i in x.size():
		sum += absi(x[i] - y[i])
	return float(sum) / x.size()


func state() -> String:
	var all := GameState.save_state()
	return "%s | %s %s %s %s | %s | speed %s" % [hash(var_to_str(all)), GameClock.get_hour(), GameClock.get_day(), GameClock.get_month(), GameClock.get_year(),
		EconomyManager.get_balance_cents(), GameClock.speed_index]


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	network = main.find_children("*", "RoadRoot", true, false)[0].network
	var wind := ServiceLocator.get_service(&"environment") as EnvironmentService
	var stage := ServiceLocator.get_service(&"presentation") as PresentationService
	stage.feedback_posted.connect(func(event: Dictionary) -> void: events.append(event))
	var plants := main.find_children("LandscapePlants", "", true, false)[0] as LandscapePlants
	var tool := main.find_children("TerrainBrushTool", "", true, false)[0] as TerrainTool
	var puffs := main.find_children("GroundPuffs", "", true, false)[0] as GroundPuffs
	var world: SubViewport = main.get_node("%WorldViewport")
	eye = Camera3D.new()
	world.add_child(eye)
	eye.make_current()
	main.find_children("HUDRoot", "", true, false)[0].visible = false
	# The camera looks along x = 0, a border of planting tiles.
	eye.look_at_from_position(Vector3(0, 2.6, -47), Vector3(0, 0.6, -58))
	await frames(120)
	check(lay([Vector2(-7, -52), Vector2(-2, -53.5), Vector2(6, -52)], &"gravel"), "gravel path laid")
	await frames(14)
	await keep("together_path_dust")
	await get_tree().create_timer(1.0).timeout
	var fences: FenceField = ServiceLocator.get_service(&"fences")
	var store: ClimberStore = ServiceLocator.get_service(&"climbers")
	for x: float in [-5.0, 1.0]:
		check(CommandStack.commit(fences.build_fence(&"cedar", 2.0, PackedVector2Array([Vector2(x, -57), Vector2(x + 5, -57)]))), "fence built")
		if x < 0.0:
			await frames(14)
			await keep("together_fence_dust")
	fences.draw_now()
	var i := 0
	for fence in fences.get_fences():
		for on: Dictionary in fences.get_climb_surfaces(fence["id"]):
			if (on["out"] as Vector3).z > 0.0:
				check(CommandStack.commit(store.plant(["wisteria", "ivy"][i % 2], ClimberRules.host_on(on, 2.5), {"coverage": 1.0, "maturity": 1.0, "density": 0.8})), "climber planted")
				i += 1
	tool.set_option(&"mode", "Mixed planting")
	tool.set_option(&"radius", 4.0)
	tool.begin_stroke(Vector2(0, -54.5))
	tool.commit()
	await get_tree().create_timer(3.0).timeout
	print("INFO events ", events.map(func(e: Dictionary) -> String: return "%s/%s/%s/%s" % [e["source"], e["verb"], e["phase"], e["material"]]))
	tool.set_option(&"radius", 3.0)
	EventBus.action_requested.emit(&"tool:select", null)
	tool._preview(Vector2.INF)
	await get_tree().create_timer(2.0).timeout
	var then := state()
	# The same wind on both sides of the border, while the district is paused.
	wind.set_process(false)
	wind._phase = Vector4(1.0, 2.0, 3.0, 4.0)
	wind.advance(0.0)
	await frames(30)
	var first: Image = await small()
	await keep("together_day")
	for step in 5:
		wind.advance(0.1)
	await frames(3)
	var later: Image = await small()
	var size := first.get_size()
	var half := Rect2i(0, size.y / 3, size.x / 2, size.y * 2 / 3)
	print("RESULT half a second of wind moves: left of the border %.2f, right %.2f, vines %.2f, sky %.2f (mean change of 255)" % [moved(first, later, half),
		moved(first, later, Rect2i(size.x / 2, size.y / 3, size.x / 2, size.y * 2 / 3)), moved(first, later, Rect2i(size.x / 3, size.y * 2 / 5, size.x / 3, size.y / 6)), moved(first, later, Rect2i(0, 0, size.x, size.y / 5))])
	# Light: fade to night in small steps; no step may jump.
	for look: StringName in [&"golden", &"night", &"live"]:
		var last := light(await small())
		var biggest := 0.0
		var from := last
		stage.show_look(look)
		stage.set_process(false)
		for step in 14:
			stage.advance(0.05)
			stage.set_process(false)
			await frames(1)
			var now := light(await small())
			biggest = maxf(biggest, absf(now - last))
			last = now
		print("RESULT light to %s: %.1f -> %.1f, largest step %.1f" % [look, from, last, biggest])
		if look != &"live":
			tool.begin_stroke(Vector2(-3, -50))
			tool.commit()
			await frames(16)
			await keep("together_%s" % look)
			CommandStack.undo()
			await get_tree().create_timer(1.3).timeout
	# Paint and cancel, under the live light again.
	tool.begin_stroke(Vector2(4, -51))
	await frames(6)
	var during: Image = await small()
	tool.cancel()
	tool._preview(Vector2.INF)
	check(events[-1]["phase"] == &"cancelled", "the cancel is told")
	await frames(3)
	check(not plants.is_growing(), "nothing is left growing")
	await get_tree().create_timer(2.0).timeout
	wind._phase = Vector4(1.0, 2.0, 3.0, 4.0)
	wind.advance(0.0)
	await frames(30)
	var again: Image = await small()
	print("RESULT picture before and after paint, cancel and light: %.3f (while painting %.3f)" % [moved(first, again, Rect2i(0, size.y / 3, size.x, size.y * 2 / 3)), moved(first, during, Rect2i(0, size.y / 3, size.x, size.y * 2 / 3))])
	check(state() == then, "clock, money and saved state are the same")
	print("INFO ", then, "  now  ", state())
	wind.set_process(true)
	GameClock.set_speed(1)
	var gust := wind.gust_at(Vector2.ZERO)
	await get_tree().create_timer(1.0).timeout
	check(wind.gust_at(Vector2.ZERO) != gust, "the wind goes on after resuming")
