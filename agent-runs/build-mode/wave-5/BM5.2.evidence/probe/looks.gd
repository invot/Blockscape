extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Earth and gravel ground from fixture ribbons, painted meadow beside them, pictures and times.
## Args: tag

const Tests := preload("res://tests/test_bm5_2_t.gd")

var camera: Camera3D
var canvas: TerrainCanvas


func photo(name: String, eye: Vector3, at: Vector3) -> void:
	eye.y = canvas.get_height_at(eye.x, eye.z) + eye.y
	at.y = canvas.get_height_at(at.x, at.z) + at.y
	camera.look_at_from_position(eye, at)
	await frames(100)
	var picture: Image = (main.get_node("%WorldViewport") as SubViewport).get_texture().get_image()
	picture.resize(1280, int(1280.0 * picture.get_height() / picture.get_width()))
	picture.save_jpg(OS.get_environment("BM_OUT") + "/%s.jpg" % name, 0.85)
	print("RESULT shot ", name)


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	var real := ServiceLocator.get_service(&"path_surfaces")
	if real != null:
		ServiceLocator.unregister(&"path_surfaces", real)
	var ribbons: Object = Tests.Ribbons.new()
	ServiceLocator.register(&"path_surfaces", ribbons)
	# The sandbox is flat: a side slope of 20 % in the west, bumps in the north.
	var side := canvas.get_resolution()
	var values := canvas.get_height_region(Rect2i(0, 0, side, side))
	for z in side:
		for x in side:
			var at := canvas.pixel_to_world(x, z)
			var hill := clampf((-10.0 - at.x) * 0.2, 0.0, 14.0)
			var bumps := (sin(at.x * 0.9) * cos(at.y * 0.8) * 0.25 + sin(at.x * 0.31 + at.y * 0.4) * 0.5) * smoothstep(20.0, 60.0, -at.y)
			values[z * side + x] += 2.0 + hill + bumps
	canvas.set_height_region(Rect2i(0, 0, side, side), values)
	canvas.flush_all()
	paint_cover(Rect2(-60, -60, 50, 50), TerrainBrush.Mix.FLOWERS)
	camera = Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	await frames(5)
	# `steep` is the bumpy place.
	var steep := Vector2(10, -80)
	var least := 1.0
	for z in range(-150, 151, 10):
		for x in range(-150, 151, 10):
			var up := canvas.get_normal_at(x, z).y
			least = minf(least, up)
	print("RESULT steepest %.1f %%" % (tan(acos(least)) * 100.0))
	var bend := func(at: Vector2) -> PackedVector2Array:
		var line := PackedVector2Array()
		for i in 41:
			var t := i / 40.0 * 24.0 - 12.0
			line.append(at + Vector2(t, sin(t * 0.35) * 2.5))
		return line
	var began := Time.get_ticks_usec()
	ribbons.put(&"path_1", &"dirt", bend.call(Vector2(20, 20)), 0.6)
	print("RESULT put a 26 m path: %.2f ms in the call" % ((Time.get_ticks_usec() - began) / 1000.0))
	ribbons.put(&"path_2", &"gravel", PackedVector2Array([Vector2(24, 8), Vector2(20, 34)]), 0.8)
	ribbons.put(&"path_3", &"dirt", bend.call(steep), 0.6)
	ribbons.put(&"path_4", &"gravel", PackedVector2Array([steep + Vector2(-5, -9), steep + Vector2(4, 9)]), 0.7)
	ribbons.put(&"path_5", &"dirt", bend.call(Vector2(-35, -35)), 0.6)
	ribbons.put(&"path_6", &"gravel", PackedVector2Array([Vector2(-40, -45), Vector2(-28, -25)]), 0.7)
	ribbons.put(&"path_7", &"dirt", PackedVector2Array([Vector2(12, 30), Vector2(28, 28)]), 0.8, {"edge": &"clean"})
	var worst := 0.0
	var count := 0
	while canvas.has_dirty_chunks() or count < 30:
		began = Time.get_ticks_usec()
		await frames(1)
		var took := (Time.get_ticks_usec() - began) / 1000.0
		if took > 25.0:
			print("INFO frame %d: %.0f ms, jobs %d, dirty %d" % [count, took, canvas._jobs.size(), canvas.get_dirty_count()])
		worst = maxf(worst, took)
		count += 1
	print("RESULT worst frame while building %.1f ms" % worst)
	for i in 3:
		began = Time.get_ticks_usec()
		var job := TerrainMeshBuilder.collect(canvas, 4, 4)
		var a := Time.get_ticks_usec()
		var arrays := TerrainMeshBuilder.compose(job)
		var b := Time.get_ticks_usec()
		TerrainMeshBuilder.to_mesh(arrays)
		print("RESULT chunk 4,4: collect %.1f compose %.1f mesh %.1f ms, %d triangles" % [(a - began) / 1000.0, (b - a) / 1000.0, (Time.get_ticks_usec() - b) / 1000.0, (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3])
	began = Time.get_ticks_usec()
	for i in 2000:
		TerrainService.get_surface_height_at(10 + (i % 50) * 0.4, 14 + (i / 50) * 0.3)
	print("RESULT walking height on paths %.1f us" % ((Time.get_ticks_usec() - began) / 2000.0))
	began = Time.get_ticks_usec()
	for i in 2000:
		TerrainService.get_surface_height_at(100 + (i % 50) * 0.4, 14 + (i / 50) * 0.3)
	print("RESULT walking height beside paths %.1f us" % ((Time.get_ticks_usec() - began) / 2000.0))
	await photo("eye_crossing", Vector3(14, 1.7, 26), Vector3(22, 0, 20))
	await photo("grazing", Vector3(9, 0.5, 19.5), Vector3(20, 0, 20))
	await photo("bumps", Vector3(steep.x - 8, 1.7, steep.y + 6), Vector3(steep.x, 0, steep.y))
	await photo("slope_meadow", Vector3(-43, 1.7, -28), Vector3(-34, 0, -36))
	await photo("builder", Vector3(20, 22, 45), Vector3(20, 0, 20))
	await photo("clean_edge", Vector3(13, 1.4, 33), Vector3(20, 0, 29))
	await photo("district", Vector3(20, 140, 120), Vector3(10, 0, 0))
	for id: StringName in ribbons.rows.keys():
		ribbons.drop(id)
	await photo("removed", Vector3(14, 1.7, 26), Vector3(22, 0, 20))
	# The same edit again in a settled scene, five times: what does one stroke cost?
	for round in 5:
		await frames(60)
		began = Time.get_ticks_usec()
		ribbons.put(&"path_1", &"dirt", bend.call(Vector2(20 + round, 20)), 0.6)
		var call := (Time.get_ticks_usec() - began) / 1000.0
		worst = 0.0
		count = 0
		while canvas.has_dirty_chunks() or count < 20:
			began = Time.get_ticks_usec()
			await frames(1)
			worst = maxf(worst, (Time.get_ticks_usec() - began) / 1000.0)
			count += 1
		print("RESULT settled edit: call %.2f ms, worst frame %.1f ms, picture after %d frames" % [call, worst, count])
