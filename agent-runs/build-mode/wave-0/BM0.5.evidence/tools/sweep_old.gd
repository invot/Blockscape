extends Node
## Second-entrance sweep. args: script, biome, seed, layouts. Clicks through the session with
## the HUD and overlay live, then inspects every polygon the overlay really draped.
var main: Control
var session: Object
var rng := RandomNumberGenerator.new()
var beat := 0
var current := ""
var last: Dictionary = {}
var done := false
var thread := Thread.new()

func say(t: String) -> void:
	print("[%d] %s" % [Time.get_ticks_msec(), t])

func _ready() -> void:
	thread.start(_watch)
	_run.call_deferred()

func _watch() -> void:
	while not done:
		OS.delay_msec(250)
		if beat > 0 and Time.get_ticks_msec() - beat > 15000:
			print("HANG ", current)
			var a := OS.get_cmdline_user_args()
			var f := FileAccess.open((a[0] as String).get_base_dir() + "/hang_%s_%s.txt" % [a[1], a[2]], FileAccess.WRITE)
			f.store_string(var_to_str({"label": current, "snapshot": last}))
			f.close()
			OS.kill(OS.get_process_id())

func frames(n: int) -> void:
	for i in n:
		beat = Time.get_ticks_msec()
		await get_tree().process_frame

func ground(p: Vector2) -> Dictionary:
	return {"hit": true, "position": Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y), "normal": Vector3.UP}

func button(p: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	session.handle_pointer(e, ground(p))

func motion(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	session.handle_pointer(e, ground(p))

func settle() -> int:
	var t0 := Time.get_ticks_msec()
	last = session.build_preview_snapshot()
	await frames(2)
	while session.get_pipeline().has_pending():
		await frames(1)
		if Time.get_ticks_msec() - t0 > 20000:
			say("PENDING>20s " + current)
			return -1
	await frames(3)
	return Time.get_ticks_msec() - t0

func overlays() -> Array:
	return get_tree().root.find_children("*", "Node3D", true, false).filter(func(n: Node) -> bool: return n is PlanOverlay)

var found := 0
var fills := 0
## Swap in the counting drape under the overlay's own key, and read what it saw so far.
func inspect() -> void:
	var o: Object = session.get("_overlay") if session.get("_overlay") != null else (overlays()[0] if not overlays().is_empty() else null)
	if o == null: return
	var d: Object = o.get_drape()
	if d == null: return
	if d.get_script().resource_path.ends_with("TerrainDrape.gd"):
		o._drape = load((OS.get_cmdline_user_args()[0] as String).get_base_dir() + "/old_edge.gd").new(d._sample, d.step, d.origin, d._size)
		return
	fills = maxi(fills, d._fills.size())
	if "hits" in d and d.hits > 0:
		found += 1
		say("RUNAWAY %d %s %s" % [d.hits, d.example, current])
		d.hits = 0
		d.example = []

func _run() -> void:
	var a := OS.get_cmdline_user_args()
	rng.seed = int(a[2])
	LaunchOptions.sandbox_settings = {"scale": 1, "biome": a[1], "border": "road", "lot": Vector2(18, 28), "free": true}
	LaunchOptions.request(LaunchOptions.Kind.SANDBOX)
	main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(10)
	session = ServiceLocator.get_service(&"community_planner")
	var net := RoadService.get_network()
	var profile: Variant = (ServiceLocator.get_service(&"scenarios") as Object).call("_profile_for", &"avenue")
	var plan := net.plan_placement(&"", Vector3(-182, 0, -199), Vector3(-182, 0, 190.9), profile, false, 0.0, &"")
	say("west road ok=%s" % plan.get("ok", false))
	if plan.get("ok", false): net.apply_plan(plan)
	EventBus.action_requested.emit(&"tool:community_planner", null)
	await frames(5)
	var tries := 0
	var until := Time.get_ticks_msec() + int(a[3]) * 1000
	for layout in 99:
		if Time.get_ticks_msec() > until: break
		if not session.is_active():
			session.set_active(true)
			await frames(2)
		var w := rng.randf_range(90, 340)
		var h := rng.randf_range(80, 330)
		var x0: float = [-173.0, -174.0, -175.5, -170.0][rng.randi() % 4]
		var z1: float = [181.9, 183.0, 184.4, 180.0][rng.randi() % 4]
		var r := func(m: float) -> float: return rng.randf_range(-m, m)
		var j := 0.0 if rng.randf() < 0.3 else 6.0
		var c := [Vector2(x0, z1 - h + r.call(j)), Vector2(x0 + w, z1 - h + r.call(j)), Vector2(x0 + w + r.call(j), z1), Vector2(x0, z1)]
		for p in c:
			button(p, true); button(p, false)
			await frames(1)
		button(c[0], true); button(c[0], false)
		await frames(2)
		if not session.is_boundary_closed():
			say("not closed: %s" % session.get_last_refusal())
			session.request_planner_action(&"discard", {})
			continue
		var pattern: StringName = [&"grid", &"curving", &"courts", &"mixed"][rng.randi() % 4]
		session.request_planner_action(&"select_step", {"step": &"access"})
		var at := func() -> Vector2:
			var s := rng.randi() % 4
			return (c[s] as Vector2).lerp(c[(s + 1) % 4], rng.randf())
		var first: Vector2 = (c[2] as Vector2).lerp(c[3], rng.randf())
		current = "layout %d %s first %s c=%s" % [layout, pattern, first, c]
		button(first, true); button(first, false)
		await settle()
		session.request_planner_action(&"select_step", {"step": &"streets"})
		session.request_planner_action(&"select_pattern", {"pattern": pattern})
		await settle()
		inspect()
		session.request_planner_action(&"select_step", {"step": &"access"})
		await frames(2)
		for n in 4:
			var p: Vector2 = at.call()
			var before: int = session.get_plan().entries.size()
			current = "layout %d %s add second %s first=%s c=%s" % [layout, pattern, p, first, c]
			button(p, true); button(p, false)
			var took: int = await settle()
			tries += 1
			inspect()
			if took > 3000: say("SLOW %d %s" % [took, current])
			if session.get_plan().entries.size() > before:
				button(p, true)
				for s in 5:
					p = at.call() if rng.randf() < 0.3 else p + Vector2(r.call(12), r.call(12))
					current = "layout %d %s drag %s c=%s" % [layout, pattern, p, c]
					motion(p)
					last = session.build_preview_snapshot()
					await frames(1)
					inspect()
				button(p, false)
				await settle()
				inspect()
				session.undo(); session.undo()
				await settle()
		session.request_planner_action(&"discard", {})
		await frames(2)
	say("RESULT tries=%d fills=%d runaway=%d" % [tries, fills, found])
	done = true
	thread.wait_to_finish()
	get_tree().quit(0)
