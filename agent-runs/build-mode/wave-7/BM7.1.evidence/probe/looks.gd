extends "walk.gd"
## Every preset on a house on a slope, one picture sheet; then how long a drag takes.
## Args: tag, `back` as in walk.gd.

const Rules := preload("res://systems/building_editor/build_mode/bm7_1_b/Platforms.gd")
const EACH := Vector2i(640, 400)


func run() -> void:
	tag = arg(1, "looks")
	await start_sandbox(true)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var lot := lots()[2]
	slope(lot)
	await frames(60)
	var home := build_on(lot, house())
	open(home.id, lot.id)
	await frames(90)
	var sheets: Array[Image] = []
	for i in 2:
		var sheet := Image.create_empty(EACH.x * 2, EACH.y * 4, false, Image.FORMAT_RGB8)
		sheets.append(sheet)
	var flat := false
	for i in Rules.PRESETS.size():
		var preset: Dictionary = Rules.PRESETS[i]
		if preset.has("roof") != flat:
			flat = preset.has("roof")
			session.request_action(&"select_mass", {"value": 1})
			session.request_action(&"choose", {"field": &"roof", "value": &"flat" if flat else &"gable", "scope": &"building"})
		check(session.request_action(&"add_attachment", {"preset": preset["id"]}), str(preset["id"]))
		var shape := session.plan.platform(session.selected_attachment)
		say(session.selected_attachment)
		session.select_attachment(0)
		await view([0.6, PI * 0.5 + 0.7, PI + 0.6, -0.9][int(shape["dir"])], 0.5 if flat else 0.3, 17.0)
		await drawn(3)
		var image := get_tree().root.get_texture().get_image()
		image.convert(Image.FORMAT_RGB8)
		var middle := Vector2i(image.get_width() * 9 / 20, image.get_height() / 2)
		var cut := Vector2i(image.get_height() * 72 / 100 * EACH.x / EACH.y, image.get_height() * 72 / 100)
		image = image.get_region(Rect2i(middle - cut / 2, cut))
		image.resize(EACH.x, EACH.y, Image.INTERPOLATE_LANCZOS)
		sheets[i / 8].blit_rect(image, Rect2i(Vector2i.ZERO, EACH), Vector2i(i % 8 % 2, i % 8 / 2) * EACH)
		session.undo()
		await frames(3)
	for i in 2:
		sheets[i].save_jpg("%s/%s_presets_%d.jpg" % [out_dir, tag, i], 0.85)
	await speed()


## A side of a covered wraparound porch dragged to and fro: work in the handler, and frame times.
func speed() -> void:
	session.request_action(&"add_attachment", {"preset": &"porch_wrap"})
	await view(0.6, 0.42, 25.0)
	await frames(30)
	var from := Vector2.ZERO
	var way := Vector2.ZERO
	for handle: Dictionary in builder._handles:
		if handle.get("edit") == "depth":
			from = at_plan(handle["at"])
			way = (at_plan(handle["at"] + Vector3(handle["out"].x, 0, handle["out"].y)) - from).normalized()
	move_to(from)
	await frames(3)
	button(from, MOUSE_BUTTON_LEFT, true)
	var handler: Array[float] = []
	var whole: Array[float] = []
	for i in 160:
		var was := builder._preview_key
		var started := Time.get_ticks_usec()
		move_to(from + way * (absf(fmod(i * 4.0, 160.0) - 80.0) + 4.0), MOUSE_BUTTON_MASK_LEFT)
		var handled := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		if builder._preview_key != was:
			handler.append((handled - started) / 1000.0)
			whole.append((Time.get_ticks_usec() - started) / 1000.0)
	button(from + way * 20.0, MOUSE_BUTTON_LEFT, false)
	handler.sort()
	whole.sort()
	print("RESULT drag steps %d handler p50 %.1f p95 %.1f ms, to the picture p50 %.1f p95 %.1f ms" % [handler.size(), handler[handler.size() / 2],
		handler[handler.size() * 95 / 100], whole[whole.size() / 2], whole[whole.size() * 95 / 100]])
	var clock := Time.get_ticks_usec()
	for i in 20:
		session.trial_platform({"id": session.selected_attachment, "edit": "depth", "metres": 0.25 * (i % 4), "step": 0.25})
	var trial := (Time.get_ticks_usec() - clock) / 20000.0
	var plan := session.trial_platform({"id": session.selected_attachment, "edit": "depth", "metres": 0.5, "step": 0.25})
	clock = Time.get_ticks_usec()
	for i in 10:
		BlockMeshBuilder.build(plan, Vector2.ZERO)
	var mesh := (Time.get_ticks_usec() - clock) / 10000.0
	plan.attachments = []
	plan.rebuild_cells()
	clock = Time.get_ticks_usec()
	for i in 10:
		BlockMeshBuilder.build(plan, Vector2.ZERO)
	print("RESULT trial %.1f ms, mesh %.1f ms, mesh without the porch %.1f ms" % [trial, mesh, (Time.get_ticks_usec() - clock) / 10000.0])
