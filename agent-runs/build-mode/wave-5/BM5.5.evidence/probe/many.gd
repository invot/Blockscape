extends "mix.gd"
## Many paths: 0, then about 60, then about 200 drawn over the district; frames from the eye,
## the builder's distance and high up, one more path, one erased, one brush stroke, a load.


func run() -> void:
	await begin("meadow")
	await add_community(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	await frames(60)
	network = RoadService.get_network()
	root = main.find_children("*", "RoadRoot", true, false)[0]
	quiet_window()
	CommandStack.clear()
	dice.seed = 5
	var total := 0.0
	var made := 0
	for wanted: int in [0, 60, 200]:
		var worst := 0.0
		var spent := 0.0
		var before := made
		for k in 1500:
			if made >= wanted:
				break
			var a := Vector2(dice.randf_range(-185, 185), dice.randf_range(-185, 10))
			var way := Vector2.from_angle(dice.randf() * TAU)
			var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([a, a + way * 10, a + way.rotated(0.4) * 22]), "width": 1.6, "surface": PathSurfaces.IDS[made % 7], "curved": true})
			if not plan["ok"]:
				continue
			var from := Time.get_ticks_usec()
			if not CommandStack.commit(RoadCommand.new(network, plan)):
				continue
			var ms := (Time.get_ticks_usec() - from) / 1000.0
			spent += ms
			worst = maxf(worst, ms)
			total += plan["length_m"]
			made += 1
			await frames(1)
		if made > before:
			print("RESULT many | %d paths, %.0f m, %d pieces | commit mean %.1f, worst %.1f ms" % [made, total, network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_surfaced()).size(), spent / (made - before), worst])
		while root._paths.is_busy() or TerrainService.get_canvas().has_dirty_chunks():
			await frames(5)
		await frames(120)
		await time_path("%d paths, low" % made, rts_path(ground(0, -80), 12.0, 10.0, 90.0))
		await time_path("%d paths, builder" % made, rts_path(ground(0, -80), 40.0, 45.0, 90.0))
		await time_path("%d paths, district" % made, rts_path(ground(0, -40), 50.0, 200.0, 60.0))
	var from := Time.get_ticks_usec()
	stroke("Raise", Vector2(-20, -100), Vector2(20, -60))
	print("RESULT many | brush stroke over paths, all of it %.0f ms" % ((Time.get_ticks_usec() - from) / 1000.0))
	await time_path("frames after the brush", func(_t: float) -> void: pass, 60)
	SaveService.save_slot(&"gate-many")
	from = Time.get_ticks_usec()
	SaveService.load_slot(&"gate-many")
	print("RESULT many | load with %d paths %.0f ms" % [made, (Time.get_ticks_usec() - from) / 1000.0])
	memory("many paths")
