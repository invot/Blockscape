extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## How visible is a gust from high up? The wind is stepped by hand, all else stands still.
## run.sh <scratch> gusts.gd <before|after>
var camera: Camera3D


func run() -> void:
	await start_sandbox()
	var wind := ServiceLocator.get_service(&"environment") as EnvironmentService
	var tag := arg(1, "x")
	var world: SubViewport = main.get_node("%WorldViewport")
	camera = Camera3D.new()
	camera.far = 2000
	world.add_child(camera)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for lot in lots().slice(0, 6):
		build_on(lot, cottage())
	camera.make_current()
	for node in main.find_children("*", "ZoneOverlayMesh", true, false) + main.find_children("*", "CommunityOverlay", true, false) + main.find_children("HUDRoot", "", true, false):
		node.visible = false
	await frames(60)
	wind.set_process(false)
	for row: Array in [["low", 8.0, 14.0], ["mid", 60.0, 60.0], ["high", 140.0, 110.0], ["top", 260.0, 160.0]]:
		camera.look_at_from_position(Vector3(0, row[1], -90.0 + float(row[2])), Vector3(0, 0, -90.0))
		wind._phase = Vector4(1.0, 2.0, 3.0, 4.0)
		await frames(90)
		var lows: PackedFloat32Array = []
		var highs: PackedFloat32Array = []
		var total := 0.0
		var count := 0
		for i in 13: # 6.5 s of wind: one whole gust
			for k in 5:
				wind.advance(0.1)
			await frames(3)
			await drawn(1)
			var image := get_tree().root.get_texture().get_image()
			if i in [0, 6] and row[0] != "low":
				var small := image.duplicate() as Image
				small.resize(1120, 630, Image.INTERPOLATE_LANCZOS)
				small.save_jpg("%s/gust_%s_%s_%d.jpg" % [out_dir, tag, row[0], i], 0.82)
			image.resize(160, 90, Image.INTERPOLATE_BILINEAR)
			image.convert(Image.FORMAT_RGB8)
			var data := image.get_data()
			if lows.is_empty():
				lows.resize(160 * 90)
				lows.fill(999.0)
				highs.resize(160 * 90)
			for p in 160 * 90:
				var light := 0.3 * data[p * 3] + 0.59 * data[p * 3 + 1] + 0.11 * data[p * 3 + 2]
				lows[p] = minf(lows[p], light)
				highs[p] = maxf(highs[p], light)
				total += light
				count += 1
		var spans: Array[float] = []
		for y in range(25, 75):
			for x in range(30, 130):
				spans.append(highs[y * 160 + x] - lows[y * 160 + x])
		spans.sort()
		print("RESULT gust %s %s | brightness steps of 255: p50 %.1f p90 %.1f | mean picture %.2f" % [tag, row[0], spans[spans.size() / 2], spans[int(spans.size() * 0.9)], total / count])
