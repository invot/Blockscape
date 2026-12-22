extends "sweep_old.gd"
## Live session. mode dump: save a base snapshot. mode replay: click saved layouts for real.
func _click(p: Vector2) -> void:
	button(p, true); button(p, false)

func open(biome: String) -> void:
	LaunchOptions.sandbox_settings = {"scale": 1, "biome": biome, "border": "road", "lot": Vector2(18, 28), "free": true}
	LaunchOptions.request(LaunchOptions.Kind.SANDBOX)
	main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(10)
	session = ServiceLocator.get_service(&"community_planner")
	EventBus.action_requested.emit(&"tool:community_planner", null)
	await frames(5)

func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var dir := (a[0] as String).get_base_dir()
	await open(a[1]); inspect()
	var rows: Array = [[[Vector2(-140, 40), Vector2(20, 40), Vector2(20, 180), Vector2(-140, 180)], "curving", [[2, 0.5], [1, 0.4]]]]
	if a[2] == "replay":
		rows = []
		for index in range(3, a.size()):
			var s: Dictionary = str_to_var(FileAccess.get_file_as_string(dir + "/" + a[index]))
			rows.append([(s.edges as Array).map(func(e: Dictionary) -> Vector2: return e.start), s.params.pattern, (s.entries as Array).map(func(e: Dictionary) -> Array: return [int(e.edge_index), float(e.t_along_edge)])])
	for row in rows:
		if not session.is_active():
			session.set_active(true)
			await frames(2)
		var c: Array = row[0]
		current = str(row)
		for p in c: _click(p); await frames(1)
		_click(c[0])
		await frames(2)
		if not session.is_boundary_closed():
			say("not closed " + session.get_last_refusal())
			session.request_planner_action(&"discard", {})
			continue
		for step in 2:
			var e: Array = row[2][step]
			session.request_planner_action(&"select_step", {"step": &"access"})
			await frames(1)
			_click((c[e[0]] as Vector2).lerp(c[(e[0] + 1) % 4], e[1]))
			var ms: int = await settle()
			inspect()
			if step == 0:
				session.request_planner_action(&"select_step", {"step": &"streets"})
				session.request_planner_action(&"select_pattern", {"pattern": StringName(row[1])})
				await settle()
				inspect()
			say("entry %d: entries=%d lots=%d runaways=%d %d ms" % [step + 1, session.get_plan().entries.size(), session.get_preview_result().get("lots", []).size(), found, ms])
		if a[2] == "dump":
			var f := FileAccess.open(dir + "/live_%s.txt" % a[1], FileAccess.WRITE)
			f.store_string(var_to_str(session.build_preview_snapshot()))
		session.request_planner_action(&"discard", {})
		await frames(2)
	say("RESULT live replay layouts=%d runaway=%d mem_peak=%d MB" % [rows.size(), found, OS.get_static_memory_peak_usage() / 1048576])
	done = true
	thread.wait_to_finish()
	get_tree().quit(0)
