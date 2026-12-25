extends "drags.gd"
## step.gd [nohud]: where one accepted step (a storey more or less) goes: every listener of the two
## signals of the session, the deferred rebuild, and the frame that draws it.


func spent(what: Callable) -> float:
	var started := Time.get_ticks_usec()
	what.call()
	return (Time.get_ticks_usec() - started) / 1000.0


func run() -> void:
	percent = 100
	await start_sandbox(true)
	quiet_window()
	await add_community(Rect2(-120, 40, 240, 140), Vector2(36, 44))
	await open_home(styled([[Rect2(0, 0, 12, 8), 0, 2, {}]]), lots())
	var parts := {}
	var note := func(key: String, ms: float) -> void:
		if not parts.has(key):
			parts[key] = [] as Array[float]
		parts[key].append(ms)
	var heard := {}
	for name: String in ["plan_changed", "changed"]:
		for one: Dictionary in session.get_signal_connection_list(name):
			var call: Callable = one["callable"]
			heard["%s > %s.%s" % [name, (call.get_object().get_script() as Script).resource_path.get_file() if call.get_object().get_script() != null else "?", call.get_method()]] = [name, call]
	for i in 13:
		for key: String in heard:
			session.disconnect(heard[key][0], heard[key][1])
		note.call("trial and commit, nobody listening", spent(func() -> void: session.set_mass(1, {"floors": 2 + i % 2})))
		for key: String in heard:
			if arg(1) == "nohud" and key.contains("hud"):
				session.connect(heard[key][0], heard[key][1])
				continue
			note.call(key, spent(heard[key][1]))
			session.connect(heard[key][0], heard[key][1])
		builder._rebuild_queued = true
		note.call("rebuild", spent(builder._rebuild))
		var began := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		note.call("rest of the frame", (Time.get_ticks_usec() - began) / 1000.0)
		for k in 3:
			began = Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			note.call("frame %d after" % (k + 1), (Time.get_ticks_usec() - began) / 1000.0)
		await drawn(30)
	for key: String in parts:
		print("RESULT step | %-60s p50 %6.1f max %6.1f" % [key, pct(parts[key], 0.5), parts[key].max()])
