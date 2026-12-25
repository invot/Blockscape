extends "res://agent-runs/build-mode/wave-11/BM11.3.evidence/probe/district.gd"
## What a quicker rebuild could break: gravel borders, steps, roots on a slope, grass at a wall,
## right after a stroke and once it has settled. Then the camera backs away half a metre a frame:
## the largest change of one frame, for popping.

var network: RoadNetwork
var eye: Camera3D


func photo(name: String, from: Vector3, at: Vector3, wait := 90) -> void:
	from.y += canvas.get_height_at(from.x, from.z)
	at.y += canvas.get_height_at(at.x, at.z)
	eye.look_at_from_position(from, at)
	await frames(wait)
	picture(1280).save_jpg("%s/%s.jpg" % [OS.get_environment("BM_OUT"), name], 0.85)
	print("RESULT shot ", name)


func picture(wide: int) -> Image:
	var out: Image = (main.get_node("%WorldViewport") as SubViewport).get_texture().get_image()
	out.resize(wide, wide * out.get_height() / out.get_width())
	return out


func lay(grips: Array, surface: StringName, width := 1.4) -> void:
	var plan := PathPlan.stroke(network, {"grips": PackedVector2Array(grips), "surface": surface, "width": width, "curved": true})
	check(plan["ok"] and CommandStack.commit(RoadCommand.new(network, plan)), "laid %s %s" % [surface, plan.get("reason", "")])


func run() -> void:
	await start_sandbox(true)
	quiet_window()
	canvas = TerrainService.get_canvas()
	network = RoadService.get_network()
	plants = main.find_children("*", "LandscapePlants", true, false)[0]
	var side := canvas.get_resolution()
	var heights := PackedFloat32Array()
	heights.resize(side * side)
	for i in heights.size():
		var at := canvas.pixel_to_world(i % side, i / side)
		heights[i] = 16.0 + 3.0 * sin(at.x * 0.06) + clampf(at.y * 0.12, -4.0, 4.0)
	canvas.set_height_region(Rect2i(0, 0, side, side), heights)
	canvas.flush_all()
	await add_community(Rect2(40, -60, 120, 110), Vector2(16, 26))
	var lot := lots()[0]
	var house := build_on(lot, custom(0))
	await paint_cover(Rect2(-110, -90, 140, 180), TerrainBrush.Mix.FLOWERS)
	await paint_cover(Rect2(-110, -90, 60, 180), TerrainBrush.Mix.WOODLAND)
	lay([Vector2(-20, -30), Vector2(-14, -8), Vector2(-22, 20)], &"gravel")
	lay([Vector2(-4, -24), Vector2(0, 0), Vector2(-4, 24)], &"stepping")
	lay([Vector2(-70, -20), Vector2(-62, 0), Vector2(-70, 24)], &"dirt")
	eye = Camera3D.new()
	eye.far = 2000
	eye.fov = 45
	main.get_node("%WorldViewport").add_child(eye)
	eye.make_current()
	await frames(150)
	await photo("gravel", Vector3(-12, 1.6, 2), Vector3(-16, 0, -10))
	await photo("steps", Vector3(3, 1.6, 12), Vector3(-1, 0, 0))
	await photo("roots", Vector3(-62, 1.4, 6), Vector3(-72, 0.3, -6))
	var mid := house.transform.origin
	await photo("wall", Vector3(mid.x + 7, 2.2, mid.z + 11), Vector3(mid.x, 0.5, mid.z))
	# A stroke over path and flowers with the real tool, seen at once and later.
	var tool := TerrainTool.new()
	tool.set_canvas(canvas)
	tool.set_option(&"mode", TerrainBrush.MODE_LABELS[TerrainBrush.Mode.RAISE])
	tool.set_option(&"radius", 9.0)
	tool.set_option(&"strength", 1.0)
	eye.look_at_from_position(Vector3(-4, canvas.get_height_at(-4, 14) + 5.0, 14), Vector3(-16, canvas.get_height_at(-16, -6), -6))
	await frames(60)
	tool.begin_stroke(Vector2(-16, -6))
	for i in 30:
		tool.tick_stroke(1.0 / 30.0)
		await frames(1)
	tool.commit()
	await photo("raised_at_once", Vector3(-4, 5, 14), Vector3(-16, 0, -6), 4)
	await photo("raised_later", Vector3(-4, 5, 14), Vector3(-16, 0, -6), 150)
	CommandStack.undo()
	tool.free()
	await frames(120)
	for scene: Array in [["wood", Vector2(-80, 0)], ["flowers", Vector2(-10, 0)]]:
		var at := Vector3(scene[1].x, canvas.get_height_at(scene[1].x, scene[1].y), scene[1].y)
		var before: Image = null
		var whole: Array[float] = []
		var spot: Array[float] = []
		for i in 280:
			var away := 10.0 + i * 0.5
			eye.look_at_from_position(at + Vector3(away * 0.3, away * 0.35 + 2.0, away), at)
			await frames(1)
			var now := picture(480)
			now.convert(Image.FORMAT_RGB8)
			if before != null:
				whole.append(now.compute_image_metrics(before, false)["mean"])
				var a := now.duplicate() as Image
				var b := before.duplicate() as Image
				a.resize(32, 18, Image.INTERPOLATE_LANCZOS)
				b.resize(32, 18, Image.INTERPOLATE_LANCZOS)
				spot.append(a.compute_image_metrics(b, false)["max"])
			before = now
		print("RESULT backing away from %s: change of one frame, whole picture p50 %.2f p95 %.2f max %.2f; one spot p50 %.1f p95 %.1f max %.1f (of 255)" % [scene[0], p(whole, 0.5), p(whole, 0.95), p(whole, 1.0), p(spot, 0.5), p(spot, 0.95), p(spot, 1.0)])
	print("RESULT finished")
