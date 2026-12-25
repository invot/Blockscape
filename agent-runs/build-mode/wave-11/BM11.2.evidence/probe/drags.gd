extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/speed.gd"
## drags.gd [all | short]: held drags, whole steps and memory, on the buildings of the release matrix.
## Runs in both checkouts. handler = the work of one pointer motion that showed something new;
## visible = until the end of the frame that drew it.


func grip_of(word: String) -> Array:
	for handle: Dictionary in builder._handles:
		if handle.get("edit") == word or handle["kind"] == StringName(word):
			var out: Vector3 = Vector3.UP if word == "top" else Vector3(handle["out"].x, 0, handle["out"].y)
			if word == "side" and absf(out.x) < 0.5:
				continue
			var from := at_plan(handle["at"])
			return [from, (at_plan(handle["at"] + out) - from).normalized()]
	return []


func hold(tag: String, word: String, count: int = 160, reach: float = 80.0) -> void:
	await drawn(5)
	var grip := grip_of(word)
	if grip.is_empty():
		check(false, "%s: a handle %s" % [tag, word])
		return
	var steps := session._undo.size()
	move_to(grip[0])
	await drawn(3)
	button(grip[0], MOUSE_BUTTON_LEFT, true)
	var handler: Array[float] = []
	var whole: Array[float] = []
	for i in count:
		var was := builder._preview_key
		var started := Time.get_ticks_usec()
		move_to(grip[0] + grip[1] * (absf(fmod(i * 4.0, reach * 2.0) - reach) + 8.0), MOUSE_BUTTON_MASK_LEFT)
		var handled := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		if builder._preview_key != was:
			handler.append((handled - started) / 1000.0)
			whole.append((Time.get_ticks_usec() - started) / 1000.0)
	key(KEY_ESCAPE)
	button(grip[0], MOUSE_BUTTON_LEFT, false)
	await drawn(5)
	check(session._undo.size() == steps, "%s: a cancelled drag leaves no step" % tag) if session._undo.size() != steps else null
	print("RESULT drag | %s | visible p50 %.1f p95 %.1f max %.1f | handler p50 %.1f p95 %.1f | n %d" % [tag, pct(whole, 0.5), pct(whole, 0.95), whole.max() if not whole.is_empty() else -1.0, pct(handler, 0.5), pct(handler, 0.95), whole.size()])


## One accepted step by an action: until the call is back, and until the picture has it.
func steps(tag: String, act: Callable) -> void:
	var call_ms: Array[float] = []
	var whole: Array[float] = []
	for i in 13:
		var started := Time.get_ticks_usec()
		act.call(i)
		var back := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		if i > 0:
			call_ms.append((back - started) / 1000.0)
			whole.append((Time.get_ticks_usec() - started) / 1000.0)
		await drawn(16)
	print("RESULT step | %s | visible p50 %.1f p95 %.1f max %.1f | call p50 %.1f | n %d" % [tag, pct(whole, 0.5), pct(whole, 0.95), whole.max(), pct(call_ms, 0.5), whole.size()])


func open_home(plan: BlockPlan, spots: Array) -> void:
	var lot: ZoneParcel = spots.pop_front()
	home_id = build_on(lot, plan).id
	open(lot.id)
	await frames(60)
	session.select_mass(1)
	await view(0.6, 0.42, 32.0, Vector3(6, 2, 4))


func run() -> void:
	percent = 100
	var short := arg(1) == "short"
	await start_sandbox(true)
	quiet_window()
	await add_community(Rect2(-120, 40, 240, 140), Vector2(36, 44))
	var spots := lots()
	await open_home(styled([[Rect2(0, 0, 12, 8), 0, 2, {}]]), spots)
	await hold("house 2 floors, side", "side")
	await hold("house 2 floors, storey", "top", 160, 120.0)
	await steps("house, storey", func(i: int) -> void: session.set_mass(1, {"floors": 2 + i % 2}))
	if not short:
		await steps("house, repaint", func(i: int) -> void: session.request_action(&"choose", {"field": &"wall", "value": ["bm_lap_sky", "bm_lap_mist"][i % 2], "scope": &"building"}))
		session.request_action(&"set_detail_rules", {"on": true})
		await hold("house with details, storey", "top", 160, 120.0)
		await steps("house with details, storey", func(i: int) -> void: session.set_mass(1, {"floors": 2 + i % 2}))
	await leave()
	for one: Array in [[&"porch_covered", 2.0], [&"porch_wrap", 2.0]]:
		await open_home(with_porch(styled([[Rect2(0, 0, 12, 8), 0, 2, {}]]), [one]), spots)
		session.select_attachment(int(session.plan.attachments[0]["id"]))
		await hold("%s, depth" % one[0], "depth")
		if not short:
			session.select_mass(1)
			await hold("%s, side of the house" % one[0], "side")
		await leave()
	if short:
		return
	await open_home(styled([[Rect2(0, 0, 12, 8), 0, 6, {}]]), spots)
	await hold("house 6 floors, side", "side")
	await leave()
	for one: Array in [["cottage", cottage()], ["apartment", apartment()], ["mixed roofs", complex_property()]]:
		await open_home(one[1], spots)
		await hold("%s, side" % one[0], "side")
		await hold("%s, storey" % one[0], "top", 160, 120.0)
		await leave()
	# A dense session: sixty edits, then back and forth.
	await open_home(complex_property(), spots)
	for i in 60:
		session.set_mass(1, {"w": 12.0 + (0.5 if i % 2 == 0 else -0.5), "floors": 2 + i % 3})
		await frames(1)
	var target := session.plan.to_dict()
	for word: String in ["undo", "redo"]:
		var times: Array[float] = []
		for i in 60:
			var was := builder._model.mesh
			var started := Time.get_ticks_usec()
			session.undo() if word == "undo" else session.redo()
			await RenderingServer.frame_post_draw
			if builder._model.mesh != was:
				times.append((Time.get_ticks_usec() - started) / 1000.0)
		print("RESULT history | %s | visible p50 %.1f p95 %.1f max %.1f | n %d" % [word, pct(times, 0.5), pct(times, 0.95), times.max(), times.size()])
	check(session.plan.to_dict() == target, "60 back and 60 forth give the same plan")
	await leave()
	memory("drags")
