extends "res://agent-runs/build-mode/wave-5/BM5.2.evidence/probe/real.gd"
## What one height question costs on streets.


func cost(name: String, ask: Callable) -> void:
	for round in 2:
		var began := Time.get_ticks_usec()
		for z in 60:
			for x in 40:
				ask.call(-60 + x * 3.0 + 0.37, -45 + z * 1.5)
		print("RESULT %s, round %d: %.2f us" % [name, round, (Time.get_ticks_usec() - began) / 2400.0])


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	await add_community(Rect2(-120, -20, 240, 100), Vector2(18, 28))
	var relief := canvas.relief
	cost("nothing", func(_x: float, _z: float) -> void: pass)
	cost("get_height_at", func(x: float, z: float) -> void: canvas.get_height_at(x, z))
	cost("grade", func(x: float, z: float) -> void: canvas.get_grade_at(x, z))
	cost("is_stepped", func(x: float, z: float) -> void: relief.is_stepped(Vector2(x, z)))
	cost("street", func(x: float, z: float) -> void: relief._source.surface_height_at(Vector2(x, z)))
	cost("surface", func(x: float, z: float) -> void: canvas.get_surface_height_at(x, z))
	cost("crowd near", func(x: float, z: float) -> void: relief.crowd_height_at(Vector2(x, z), true))
	cost("crowd far", func(x: float, z: float) -> void: relief.crowd_height_at(Vector2(x, z), false))
	network = RoadService.get_network()
	for i in 7:
		lay([Vector2(-20, -90 + i * 4), Vector2(0, -88 + i * 4), Vector2(20, -90 + i * 4)], PathSurfaces.IDS[i])
	await settle()
	var wrong := 0
	var asked := 0
	var off := 0
	for z in 800:
		for x in 640:
			var at := Vector2(-128 + x * 0.4 + 0.13, -100 + z * 0.25 + 0.07)
			var exact := canvas.get_surface_height_at(at.x, at.y)
			asked += 1
			wrong += 1 if absf(relief.crowd_height_at(at, true) - exact) > 0.0001 else 0
			if z % 8 == 0 and absf(relief.crowd_height_at(at, false) - exact) > 0.03:
				off += 1
	print("RESULT %d places: near differs from exact at %d; far is over 3 cm off at %d of %d" % [asked, wrong, off, asked / 8])
	var seen := {}
	for z in 60:
		for x in 40:
			var p := Vector2(-60 + x * 3.0 + 0.37, -45 + z * 1.5)
			var key := "street" if not is_nan(relief._source.surface_height_at(p)) else ("stepped" if relief.is_stepped(p) else "plain")
			seen[key] = int(seen.get(key, 0)) + 1
	print("RESULT places: ", seen)
	for i in 3:
		await frames(1)
		print("INFO revisions ", TerrainService.get_revision(), " ", RoadService.get_revision(), " ", relief.revision)
