extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM5.4: what the minimap costs in the 300-building district. Args: cost | frame | shot.

var view: Control
var _t0 := 0
var _draw_ms := 0.0


func run() -> void:
	await start_sandbox()
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	var placed := 0
	for lot in lots():
		if placed < 300 and build_on(lot, custom(placed)) != null:
			placed += 1
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	await frames(90)
	var focus := lane.registry.get_all()[0].transform.origin
	var close := rts_path(focus, 25.0, 12.0, 90.0)
	var high := rts_path(Vector3.ZERO, 50.0, 220.0, 60.0)
	view = main.find_children("*", "MiniMapView", true, false)[0]
	print("INFO buildings %d lots %d roads %d" % [placed, parcels.get_count(), RoadService.get_segments().size()])
	match arg(1, "cost"):
		"frame":
			for round in 2:
				await _count("close, moving", close)
				await _count("district, moving", high)
		"shot":
			high.call(0.3)
			await frames(60)
			var image := get_tree().root.get_texture().get_image()
			var rect := Rect2i(view.get_global_rect().grow(4))
			var scale := Vector2(image.get_size()) / get_tree().root.get_visible_rect().size
			image = image.get_region(Rect2i(Vector2i(Vector2(rect.position) * scale), Vector2i(Vector2(rect.size) * scale)))
			image.save_png(out_dir.path_join(arg(2, "map") + ".png"))
		"hills":
			var pad := func(c: Vector2, half: float, y: float) -> void:
				TerrainService.apply_grading(PackedVector2Array([c + Vector2(-half, -half), c + Vector2(half, -half),
					c + Vector2(half, half), c + Vector2(-half, half)]), y)
			pad.call(Vector2(-90, -60), 70.0, 12.0)
			pad.call(Vector2(80, 40), 60.0, 18.0)
			pad.call(Vector2(0, 120), 45.0, 23.0)
			await frames(60)
			print("INFO contour segments %d" % ((view.call("get_contours") as PackedVector2Array).size() / 2))
			await _cost(close, "terrain changing", func(i: int) -> void:
				if i % 10 == 0:
					pad.call(Vector2(-90, 90), 30.0, 6.0 + float(i % 20) * 0.5))
		_:
			await _cost(close, "camera moving", Callable())
			await _cost(func(_t: float) -> void: pass, "at rest", Callable())
			var all := lane.registry.get_all()
			var victim: BuildingInstance = all[5]
			var home := victim.transform
			await _cost(close, "world changing", func(i: int) -> void:
				if i % 30 == 0:
					victim.transform = home.translated(Vector3((i / 30) % 2 * 3.0, 0, 0))
					victim.revision += 1)


func _cost(step: Callable, label: String, change: Callable) -> void:
	var a := Control.new()
	var b := Control.new()
	view.get_parent().add_child(a)
	view.get_parent().add_child(b)
	a.top_level = true
	b.top_level = true
	a.draw.connect(func() -> void: _t0 = Time.get_ticks_usec())
	b.draw.connect(func() -> void: _draw_ms = (Time.get_ticks_usec() - _t0) / 1000.0)
	view.set_process(false)
	step.call(0.0)
	for i in 30:
		view.call("advance", 1.0 / 60.0)
		await RenderingServer.frame_post_draw
	var spent: Array[float] = []
	var update: Array[float] = []
	var draw: Array[float] = []
	var redraws: int = view.call("get_redraw_count")
	for i in 300:
		step.call(i / 300.0)
		if change.is_valid():
			change.call(i)
		await get_tree().process_frame
		_draw_ms = 0.0
		a.queue_redraw()
		var from := Time.get_ticks_usec()
		view.call("advance", 1.0 / 60.0)
		var adv := (Time.get_ticks_usec() - from) / 1000.0
		b.queue_redraw()
		await RenderingServer.frame_post_draw
		update.append(adv)
		draw.append(_draw_ms)
		spent.append(adv + _draw_ms)
	print("RESULT minimap | %s | per frame p50 %.2f p95 %.2f max %.2f ms | over 4 ms: %d of 300 | update max %.2f draw max %.2f | redraws %d" % [
		label, pct(spent, 0.5), pct(spent, 0.95), pct(spent, 1.0),
		spent.filter(func(ms: float) -> bool: return ms > 4.0).size(), pct(update, 1.0), pct(draw, 1.0),
		int(view.call("get_redraw_count")) - redraws])
	view.set_process(true)
	a.queue_free()
	b.queue_free()


func _count(label: String, step: Callable) -> void:
	step.call(0.0)
	await drawn(40)
	var spent: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 300:
		step.call(i / 300.0)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		spent.append((now - last) / 1000.0)
		last = now
	print("RESULT frame | %s | p50 %.1f p95 %.1f max %.1f | over 30 ms: %d of 300" % [label, pct(spent, 0.5), pct(spent, 0.95), pct(spent, 1.0),
		spent.filter(func(ms: float) -> bool: return ms > 30.0).size()])
