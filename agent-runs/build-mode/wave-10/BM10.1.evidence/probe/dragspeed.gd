extends "res://agent-runs/build-mode/wave-9/BM9.1.evidence/probe/personal.gd"
## Frame times while a porch and a storey are dragged, motion on and off in turn, three rounds.
## Every drag starts in the frame after a step, while that step's motion still runs.


func handle_of(word: String) -> Array:
	for handle: Dictionary in builder._handles:
		if handle.get("edit") == word or handle["kind"] == StringName(word):
			var out: Vector3 = Vector3.UP if word == "top" else Vector3(handle["out"].x, 0, handle["out"].y)
			var from := at_plan(handle["at"])
			return [from, (at_plan(handle["at"] + out) - from).normalized()]
	return []


func pull(word: String, step: Callable, into: Array) -> void:
	step.call()
	await RenderingServer.frame_post_draw
	var grip := handle_of(word)
	if grip.is_empty():
		check(false, "a handle: " + word)
		return
	var moving := builder._motion.is_moving()
	move_to(grip[0])
	button(grip[0], MOUSE_BUTTON_LEFT, true)
	for i in 80:
		var started := Time.get_ticks_usec()
		var was := builder._preview_key
		move_to(grip[0] + grip[1] * (absf(fmod(i * 4.0, 160.0) - 80.0) + 8.0), MOUSE_BUTTON_MASK_LEFT)
		await RenderingServer.frame_post_draw
		if builder._preview_key != was: # only frames that showed something new
			into.append((Time.get_ticks_usec() - started) / 1000.0)
	key(KEY_ESCAPE)
	button(grip[0], MOUSE_BUTTON_LEFT, false)
	await drawn(10)
	into.append(-1.0 if moving else -2.0)


func run() -> void:
	percent = 100
	await start_sandbox(false)
	quiet_window()
	await add_community(Rect2(-120, 40, 240, 140), Vector2(36, 44))
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 12, 8), 0, 2, {}]])).id
	open(lot.id)
	await frames(90)
	await view(0.4, 0.5, 26.0, Vector3(6, 1, 0))
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	await frames(30)
	var porch := session.selected_attachment
	var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
	for turn in 3:
		for off in [false, true]:
			environment._reduced = off
			var porches := []
			var storeys := []
			await pull("depth", func() -> void:
				session.select_attachment(0)
				session.set_mass(1, {"pitch": 30.0 + turn * 2 + int(off)})
				session.select_attachment(porch), porches)
			await pull("top", func() -> void:
				session.select_mass(1)
				session.set_mass(1, {"pitch": 40.0 + turn * 2 + int(off)}), storeys)
			for row: Array in [["porch", porches], ["storey", storeys]]:
				var mark: Variant = row[1].pop_back()
				var times: Array[float] = []
				times.assign(row[1])
				if times.is_empty():
					check(false, "%s moved" % row[0])
					continue
				print("RESULT %s, motion %s: %d frames, p50 %.1f p95 %.1f max %.1f, began in a motion %s" % [row[0], "off" if off else "on", times.size(), pct(times, 0.5), pct(times, 0.95), times.max(), mark == -1.0])
	environment._reduced = false
	print("RESULT dragspeed faults %d" % faults)
