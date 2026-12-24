extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/people.gd"
## Every look in the city: a street from close by, the district from above, the horizon; and the
## same spot in `live` before and after.


func grab() -> Image:
	return main.get_tree().root.get_texture().get_image()


func mean_gap(a: Image, b: Image) -> float:
	a.resize(160, 90)
	b.resize(160, 90)
	var sum := 0.0
	for y in 90:
		for x in 160:
			var d := a.get_pixel(x, y) - b.get_pixel(x, y)
			sum += absf(d.r) + absf(d.g) + absf(d.b)
	return sum / (160 * 90 * 3)


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(2_000_000_000)
	GameClock.set_speed(0)
	camera = main.get_node("%RTSCamera3D")
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var free := lots()
	for n in free.size():
		build_on(free[n], styled(KINDS[n % KINDS.size()]))
	await frames(300)
	(main.get_node("%HUD") as CanvasLayer).visible = false
	camera.set_process(false)
	var stage := ServiceLocator.get_service(&"presentation") as PresentationService
	var spots := {
		"street": [Vector3(-30, 9, 128), Vector3(6, 3, 100)],
		"above": [Vector3(0, 110, 260), Vector3(0, 0, 95)],
		"horizon": [Vector3(0, 14, 190), Vector3(-60, 16, 60)],
	}
	var wanted := arg(1, "all")
	for spot: String in spots:
		if wanted != "all" and wanted != spot:
			continue
		camera.global_position = spots[spot][0]
		camera.look_at(spots[spot][1])
		await frames(30)
		# Clouds and plants move on: the same time without a look is what to compare with.
		var before := grab()
		await frames(480)
		var middle := grab()
		var drift := mean_gap(before, middle.duplicate())
		for id: StringName in PresentationService.LOOKS:
			stage.show_look(id)
			await frames(60)
			await shot("look_%s_%s" % [spot, id])
		stage.show_look(&"live")
		await frames(60)
		var gap_now := mean_gap(middle, grab())
		check(gap_now < drift * 1.5 + 0.0005, "%s: live again, mean difference %.5f, without looks %.5f" % [spot, gap_now, drift])
		stage.begin_view([main.get_node("%HUD")])
		stage.show_look(&"evening", true)
		stage.set_depth_of_field(0.8 if spot == "street" else 0.0, Vector3(-12, 3, 108))
		var took: Dictionary = await stage.capture()
		check(took["ok"], "%s: picture %s" % [spot, took])
		if took["ok"]:
			var picture := Image.load_from_file(took["path"])
			picture.save_jpg("%s/clean_%s.jpg" % [OS.get_environment("BM_OUT"), spot], 0.9)
		check(main.get_node("%Boundary").visible, "marks are back")
		stage.end_view()
		camera.set_process(false)
	print("RESULT looks faults %d" % faults)
