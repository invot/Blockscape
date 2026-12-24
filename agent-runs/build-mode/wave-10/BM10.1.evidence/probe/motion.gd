extends "res://agent-runs/build-mode/wave-9/BM9.1.evidence/probe/personal.gd"
## BM10.1: the frames after a step as strips, sharp pixels against the settled picture, and what
## a step and a drag cost. Run with wave-9/BM9.4.evidence/probe/run.sh style: see run.sh here.

var heard := []


func grab() -> Image:
	return get_tree().root.get_texture().get_image()


## The next frames side by side, then the settled one.
func strip(name: String, count := 12) -> void:
	var pictures := []
	for i in count:
		await RenderingServer.frame_post_draw
		pictures.append(grab())
	check(not builder._motion.is_moving(), "%s: over after %d frames" % [name, count])
	await drawn(4)
	pictures.append(grab())
	pictures = pictures.slice(0, 7) + [pictures[-2], pictures[-1]]
	var last: Image = pictures[-1]
	var before: Image = pictures[-2]
	var differ := 0
	for y in range(200, 700, 5):
		for x in range(450, 1150, 5):
			if absf(last.get_pixel(x, y).get_luminance() - before.get_pixel(x, y).get_luminance()) > 0.08:
				differ += 1
	print("INFO %s: %d of 14000 samples still change after the motion" % [name, differ])
	var sheet := Image.create(1280, 2 * 240, false, Image.FORMAT_RGB8)
	for i in 8:
		var part: Image = pictures[i if i < 7 else 8].get_region(Rect2i(480, 200, 640, 480))
		part.convert(Image.FORMAT_RGB8)
		part.resize(320, 240, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(part, Rect2i(0, 0, 320, 240), Vector2i((i % 4) * 320, (i / 4) * 240))
	sheet.save_jpg("%s/%s.jpg" % [out_dir, name], 0.85)


func median(values: Array) -> float:
	values.sort()
	return values[values.size() / 2]


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(36, 44))
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 9, 7), 0, 2, {}]], &"suburban")).id
	ServiceLocator.get_service(&"presentation").feedback_posted.connect(func(e: Dictionary) -> void: heard.append("%s %s %s %.2f" % [e["verb"], e["phase"], e["material"], e["strength"]]))
	open(lot.id)
	await frames(90)
	await view(0.5, 0.35, 24.0, Vector3(4.5, 3.0, 2))
	session.set_mass(1, {"floors": 3})
	await strip("1_raise")
	key(KEY_Z, true)
	await strip("2_undo_raise")
	session.request_action(&"choose", {"field": &"wall", "value": "bm_lap_sky", "scope": &"building"})
	await strip("3_repaint")
	check(session.cycle_face(Vector3i(1, 1, 0), 0) or session.cycle_face(Vector3i(0, 1, 0), 0), "another window")
	await strip("4_windows")
	session.set_mass(1, {"roof": "hip"})
	await strip("5_roof")
	session.add_mass(&"box", Rect2(9, 0, 5, 6), 0)
	await strip("6_wing")
	key(KEY_DELETE)
	await strip("7_wing_removed")
	session.select_mass(1)
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	await strip("8_porch")
	print("INFO heard ", heard)

	# With the mouse: the top handle up a storey, let go, then Esc in the next drag.
	heard.clear()
	session.select_mass(1)
	await frames(20)
	var top := Vector2.INF
	for handle: Dictionary in builder._handles:
		if handle["kind"] == &"top":
			top = builder.camera.unproject_position(builder._world(handle["at"])) / builder._stretch()
	check(top != Vector2.INF, "a handle on top")
	var floors := int(session.selected_mass()["floors"])
	await drag(top, top + Vector2(0, -90))
	check(int(session.selected_mass()["floors"]) > floors, "raised with the mouse")
	print("INFO drag heard ", heard)
	heard.clear()
	await frames(20)

	# What it costs. Median of 15.
	quiet_window()
	await drawn(30)
	var took := {"mesh": [], "mesh with pieces": [], "compare": [], "copies": [], "trial of a drag": [], "whole step": []}
	var low := session.plan.duplicate_plan()
	var high := session.trial_mass(1, {"floors": floors + 2})
	for i in 15:
		var records := []
		for plan: BlockPlan in [low, high]:
			var clock := Time.get_ticks_usec()
			BlockMeshBuilder.build_on_ground(plan, [] as Array[PackedVector2Array])
			took["mesh"].append((Time.get_ticks_usec() - clock) / 1000.0)
			var keep: Array = [null]
			clock = Time.get_ticks_usec()
			BlockMeshBuilder.build_on_ground(plan, [] as Array[PackedVector2Array], keep)
			took["mesh with pieces"].append((Time.get_ticks_usec() - clock) / 1000.0)
			records.append(BlockBuilder.PieceDiff.record(plan, keep[0], 0, 0))
		var clock := Time.get_ticks_usec()
		var change := BlockBuilder.PieceDiff.between(records[0], records[1], false)
		took["compare"].append((Time.get_ticks_usec() - clock) / 1000.0)
		clock = Time.get_ticks_usec()
		builder._motion.play(builder._model, records[0]["sink"], records[1]["sink"], change, 0.17)
		took["copies"].append((Time.get_ticks_usec() - clock) / 1000.0)
		builder._motion.finish()
		clock = Time.get_ticks_usec()
		builder._show_trial(high)
		took["trial of a drag"].append((Time.get_ticks_usec() - clock) / 1000.0)
		builder._show_trial(null)
		await drawn(1)
	took["whole step, no motion"] = []
	for i in 30:
		(ServiceLocator.get_service(&"environment") as EnvironmentService)._reduced = i >= 15
		var clock := Time.get_ticks_usec()
		session.set_mass(1, {"floors": floors + 1 + i % 2})
		await RenderingServer.frame_post_draw
		took["whole step" if i < 15 else "whole step, no motion"].append((Time.get_ticks_usec() - clock) / 1000.0)
		await drawn(20)
	(ServiceLocator.get_service(&"environment") as EnvironmentService)._reduced = false
	for name: String in took:
		print("RESULT %s %.2f ms" % [name, median(took[name])])
	var slow: Array[float] = []
	for i in 10:
		session.set_mass(1, {"floors": floors + 1 + i % 2})
		await RenderingServer.frame_post_draw
		while builder._motion.is_moving():
			var clock := Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			slow.append((Time.get_ticks_usec() - clock) / 1000.0)
	print("RESULT frames while moving: %d, p50 %.1f p95 %.1f" % [slow.size(), pct(slow, 0.5), pct(slow, 0.95)])

	# Rapid keys, then away.
	for i in 30:
		key(KEY_Z, true, i % 3 == 0)
		await frames(1)
	session.set_mass(1, {"floors": 2 + int(session.selected_mass().get("floors", 1)) % 3})
	await leave()
	check(builder == null or not is_instance_valid(builder) or builder._motion.shown() == 0, "nothing left behind")
	check(ServiceLocator.get_service(&"presentation").get_host() != builder, "the district has the camera again")
	await drawn(10)
	await shot("9_city_after")
	print("RESULT motion faults %d" % faults)
