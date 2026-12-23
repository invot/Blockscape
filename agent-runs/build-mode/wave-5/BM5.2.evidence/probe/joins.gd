extends "res://agent-runs/build-mode/wave-5/BM5.2.evidence/probe/real.gd"
## Paths that meet a sidewalk and a house: heights along them and pictures. Then the terrain's
## saved state goes out and in again.


func walk(from: Vector2, to: Vector2, what: String) -> void:
	var worst := 0.0
	var where := Vector2.ZERO
	var last := NAN
	for i in 401:
		var p := from.lerp(to, i / 400.0)
		var h := TerrainService.get_surface_height_at(p.x, p.y)
		if not is_nan(last) and absf(h - last) > worst:
			worst = absf(h - last)
			where = p
		last = h
	print("RESULT walking %s: largest step in height %.3f m at %s" % [what, worst, where])


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	network = RoadService.get_network()
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	var house := build_on(lots()[4], cottage())
	await settle()
	camera = Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	lay([Vector2(30, 40), Vector2(30, 68)], PathSurfaces.DIRT)
	lay([Vector2(34, 40), Vector2(34, 68)], PathSurfaces.GRAVEL)
	lay([Vector2(38, 40), Vector2(38, 68)], PathSurfaces.CONCRETE)
	var door := Vector2(house.transform.origin.x, house.transform.origin.z)
	var out := house.transform.basis * Vector3(0, 0, -1)
	var ahead := Vector2(out.x, out.z)
	var side := ahead.orthogonal()
	print("INFO house at %s, front %s" % [door, ahead])
	lay([door + side * 14, door - side * 14], PathSurfaces.DIRT)
	await settle()
	await frames(60)
	walk(Vector2(30, 42), Vector2(30, 66), "dirt to the sidewalk")
	walk(Vector2(34, 42), Vector2(34, 66), "gravel to the sidewalk")
	walk(Vector2(38, 42), Vector2(38, 66), "concrete to the sidewalk")
	await photo("joins_sidewalk", Vector3(28, 1.7, 48), Vector3(35, 0, 58))
	var eye_at := door + side * 13 + ahead * 6
	await photo("joins_house", Vector3(eye_at.x, 5, eye_at.y), Vector3(door.x, 0.5, door.y))
	var before := print_of_ground()
	var kept := canvas.save_state()
	print("INFO saved terrain names paths: ", str(kept.keys()).contains("path"))
	canvas.load_state(kept)
	await settle()
	check(print_of_ground() == before, "the same ground after the terrain is loaded again")
