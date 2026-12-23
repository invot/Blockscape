extends "res://agent-runs/build-mode/wave-5/BM5.2.evidence/probe/real.gd"
## One walker of the real crowd crosses every surface, then climbs from dirt and from gravel
## to a raised sidewalk. Drawn feet against the exact surface every tick, and pictures.

const Rig := preload("res://tests/test_sim_tier_b.gd")

var service: SimService
var crowd: CrowdRenderer
var agent := -1


func walk(name: String, from: Vector2, to: Vector2, stops: Dictionary) -> void:
	var length := from.distance_to(to)
	var steps := ceili(length / 0.0675)
	var worst := 0.0
	var worst_at := Vector2.ZERO
	var wrong := 0
	var tiles: Array[Image] = []
	var names := []
	service.get_table().set_plan_position(agent, from)
	for i in 1500: # get there first
		crowd.sample_now()
		crowd.render_now(1.0)
		var here := crowd.get_world_position_of(agent)
		if Vector2(here.x, here.z).distance_to(from) < 0.02:
			break
	crowd.sample_now()
	crowd.render_now(1.0)
	var first := crowd.get_world_position_of(agent)
	check(Vector2(first.x, first.z).distance_to(from) < 0.02, "%s: the walker is at the start" % name)
	for i in steps + 60:
		service.get_table().set_plan_position(agent, from.lerp(to, minf(float(i) / steps, 1.0)))
		crowd.sample_now()
		crowd.render_now(1.0)
		var feet := crowd.get_world_position_of(agent)
		var at := Vector2(feet.x, feet.z)
		var gap := feet.y - TerrainService.get_surface_height_at(at.x, at.y)
		if absf(gap) > absf(worst):
			worst = gap
			worst_at = at
		wrong += int(absf(gap) > 0.02)
		for stop: String in stops:
			if not names.has(stop) and at.distance_to(stops[stop]) < 0.05:
				names.append(stop)
				var side := (to - from).normalized().orthogonal()
				var eye := feet + Vector3(side.x * 2.6, 0.75, side.y * 2.6)
				camera.look_at_from_position(eye, feet + Vector3(0, 0.45, 0))
				await frames(8)
				var tile: Image = (main.get_node("%WorldViewport") as SubViewport).get_texture().get_image()
				tile.resize(424, 424 * tile.get_height() / tile.get_width())
				tiles.append(tile)
	var end := crowd.get_world_position_of(agent)
	check(Vector2(end.x, end.z).distance_to(to) < 0.05, "%s: and got to the end" % name)
	print("RESULT %s: feet off by more than 2 cm in %d of %d ticks, worst %.3f m at %s; standing at the end %.4f m off; stops %s" % [
		name, wrong, steps + 60, worst, worst_at, end.y - TerrainService.get_surface_height_at(end.x, end.z), names])
	if tiles.is_empty():
		return
	var size := tiles[0].get_size()
	var rows := ceili(tiles.size() / 3.0)
	var sheet := Image.create(size.x * 3, size.y * rows, false, tiles[0].get_format())
	for i in tiles.size():
		sheet.blit_rect(tiles[i], Rect2i(Vector2i.ZERO, size), Vector2i(i % 3 * size.x, i / 3 * size.y))
	sheet.save_jpg(OS.get_environment("BM_OUT") + "/walker_%s.jpg" % name, 0.85)


## A standing walker while the camera moves 5 m: does he stay where he is?
func _slide() -> void:
	var old := GDScript.new()
	old.source_code = FileAccess.get_file_as_string(OS.get_environment("BM_OLD")).replace("class_name CrowdRenderer\n", "").replace("class_name CrowdRenderer\r\n", "")
	old.reload()
	for name: String in ["committed", "now"]:
		var one: Node3D = old.new() if name == "committed" else CrowdRenderer.new()
		one.auto_update = false
		main.get_node("%WorldViewport").add_child(one)
		one.setup(8)
		one.set_service(service)
		one.set_camera(camera)
		camera.global_position = Vector3(10, 4, 4)
		for i in 5:
			one.sample_now()
			one.render_now(1.0)
		var before: Vector3 = one.get_world_position_of(agent)
		camera.global_position += Vector3(5, 0, 0)
		one.sample_now()
		one.render_now(1.0)
		print("RESULT standing walker, camera moved 5 m, %s: he moved %.2f m" % [name, before.distance_to(one.get_world_position_of(agent))])
		one.free()


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	network = RoadService.get_network()
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	var stops := {}
	for i in 7:
		lay([Vector2(-6, -8 + i * 4), Vector2(18, -8 + i * 4)], PathSurfaces.IDS[i])
		stops[String(PathSurfaces.IDS[i])] = Vector2(6, -8 + i * 4)
	lay([Vector2(30, 40), Vector2(30, 68)], PathSurfaces.DIRT)
	lay([Vector2(34, 40), Vector2(34, 68)], PathSurfaces.GRAVEL)
	await settle()
	camera = Camera3D.new()
	camera.far = 2000
	camera.fov = 45
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	var rig: Object = Rig.new()
	service = rig._spawn_sim(8)
	agent = rig._add_walkers(service, 1)[0]
	crowd = CrowdRenderer.new()
	crowd.auto_update = false
	main.get_node("%WorldViewport").add_child(crowd)
	crowd.setup(8)
	crowd.set_service(service)
	crowd.set_camera(camera)
	camera.look_at_from_position(Vector3(10, 4, 4), Vector3(6, 0, 4))
	_slide()
	camera.look_at_from_position(Vector3(10, 4, 4), Vector3(6, 0, 4))
	await walk("surfaces", Vector2(6, -11), Vector2(6, 19), stops)
	for row: Array in [["dirt_kerb", 30.0], ["gravel_kerb", 34.0]]:
		camera.look_at_from_position(Vector3(row[1] + 5, 4, 58), Vector3(row[1], 0, 59))
		var kerb := {}
		for z: float in [58.0, 59.6, 59.9, 60.1, 60.3, 61.0]:
			kerb["z %.1f" % z] = Vector2(row[1], z)
		await walk(row[0], Vector2(row[1], 56), Vector2(row[1], 61.5), kerb)
