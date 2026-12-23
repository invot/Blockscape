extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## The long frames of the 300-building district: how many, and what they follow. Also runs on the old tree.


func run() -> void:
	await start_sandbox()
	quiet_window()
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
	if arg(1) == "map":
		var view: Node = main.find_children("*", "MiniMapView", true, false)[0]
		for part: String in ["_state_signature", "refresh_world", "build_render_model"]:
			var spent: Array[float] = []
			for i in 60:
				close.call(i / 60.0)
				await frames(1)
				var from := Time.get_ticks_usec()
				if part == "build_render_model":
					view.call(part, view.get("size"))
				else:
					view.call(part)
				spent.append((Time.get_ticks_usec() - from) / 1000.0)
			print("RESULT frame minimap %s | p50 %.1f p95 %.1f ms" % [part, pct(spent, 0.5), pct(spent, 0.95)])
		return
	if arg(1) == "hud":
		await _hud(close)
		return
	for round in 3:
		await _count("close, moving", close)
		await _count("district, moving", high)
	close.call(0.3)
	await _count("close, at rest", func(_t: float) -> void: pass)
	high.call(0.3)
	await _count("district, at rest", func(_t: float) -> void: pass)
	# A plain camera without the RTS script behind it.
	var camera := Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	await _count("own camera, moving", func(t: float) -> void:
		camera.look_at_from_position(focus + Vector3(sin(t) * 20.0, 12, cos(t) * 20.0), focus))
	# Without the HUD, then without whole parts of the world.
	for node: Node in main.find_children("HUDRoot", "", true, false):
		(node as CanvasItem).visible = false
		node.process_mode = Node.PROCESS_MODE_DISABLED
	await _count("no HUD", close)
	for child in main.get_node("%World").get_children():
		if child is Node3D and (child as Node3D).visible and not child is Camera3D and not child is Light3D:
			(child as Node3D).visible = false
			var was := child.process_mode
			child.process_mode = Node.PROCESS_MODE_DISABLED
			await _count("no HUD, without " + str(child.name), close)
			(child as Node3D).visible = true
			child.process_mode = was


func _count(label: String, step: Callable) -> void:
	step.call(0.0)
	await drawn(40)
	var spent: Array[float] = []
	var cpu: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 300:
		step.call(i / 300.0)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		spent.append((now - last) / 1000.0)
		last = now
		cpu.append(RenderingServer.get_frame_setup_time_cpu() + RenderingServer.viewport_get_measured_render_time_cpu((main.get_node("%WorldViewport") as SubViewport).get_viewport_rid()))
	var sum := 0.0
	for ms in spent:
		sum += ms
	print("RESULT frame spikes | %s | mean %.1f p50 %.1f p95 %.1f max %.1f | over 30 ms: %d of 300 | render cpu p50 %.1f p95 %.1f" % [label, sum / 300.0, pct(spent, 0.5), pct(spent, 0.95), pct(spent, 1.0),
		spent.filter(func(ms: float) -> bool: return ms > 30.0).size(), pct(cpu, 0.5), pct(cpu, 0.95)])


## Which part of the HUD: each visible child of the root and its children switched off in turn.
func _hud(close: Callable) -> void:
	var hud: Node = main.find_children("HUDRoot", "", true, false)[0]
	await _count("whole HUD", close)
	var found: Array[Node] = [hud]
	for depth in 5:
		var best: Node = null
		for child in found[-1].get_children():
			if not child is CanvasItem and child.get_child_count() == 0 and child.get_script() == null:
				continue
			var was := child.process_mode
			var shown := child is CanvasItem and (child as CanvasItem).visible
			child.process_mode = Node.PROCESS_MODE_DISABLED
			if shown:
				(child as CanvasItem).visible = false
			var slow := await _slow(close)
			child.process_mode = was
			if shown:
				(child as CanvasItem).visible = true
			if slow < 25:
				print("INFO without %s: %d of 150 slow" % [hud.get_path_to(child), slow])
				best = child
		if best == null:
			break
		found.append(best)


func _slow(step: Callable) -> int:
	step.call(0.0)
	await drawn(20)
	var slow := 0
	var last := Time.get_ticks_usec()
	for i in 150:
		step.call(i / 300.0)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		slow += 1 if now - last > 30000 else 0
		last = now
	return slow
