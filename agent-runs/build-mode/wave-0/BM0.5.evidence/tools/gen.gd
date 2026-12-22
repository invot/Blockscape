extends Node
## Fuzz the real session's generator. args: script, seed, count, log.
var rng := RandomNumberGenerator.new()
var out: FileAccess
var beat := 0
var current := ""
var last: Dictionary = {}
var done := false
var thread: Thread
var session: Object

func say(t: String) -> void:
	out.store_line(t)
	out.flush()

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	rng.seed = int(args[1])
	out = FileAccess.open(args[3], FileAccess.WRITE)
	thread = Thread.new()
	thread.start(_watch)
	_run.call_deferred()

func _watch() -> void:
	while not done:
		OS.delay_msec(500)
		if beat > 0 and Time.get_ticks_msec() - beat > 20000:
			print("HANG ", current)
			var f := FileAccess.open(str(OS.get_cmdline_user_args()[3]) + ".stall", FileAccess.WRITE)
			f.store_string(var_to_str(last))
			f.close()
			OS.kill(OS.get_process_id())

func polygon() -> Array[Vector2]:
	var points: Array[Vector2] = []
	var kind := rng.randi() % 4
	var w := rng.randf_range(40, 360)
	var h := rng.randf_range(40, 300)
	var left := rng.randf_range(-198, 198 - w)
	var top := rng.randf_range(-198, 198 - h)
	if rng.randf() < 0.45:
		top = [181.0, 186.0, 190.9, 198.0][rng.randi() % 4] - h
		top = maxf(top, -198.0)
	if kind == 0:
		points = [Vector2(left, top), Vector2(left + w, top), Vector2(left + w, top + h), Vector2(left, top + h)]
	elif kind == 1:
		var skew := rng.randf_range(-40, 40)
		points = [Vector2(left, top), Vector2(left + w, top + rng.randf_range(-20, 20)), Vector2(left + w + skew, top + h), Vector2(left + skew, top + h + rng.randf_range(-20, 20))]
	else:
		var n := rng.randi_range(3, 8)
		var c := Vector2(left + w * 0.5, top + h * 0.5)
		for i in n:
			var a := TAU * (i + rng.randf_range(-0.3, 0.3)) / n
			var r := rng.randf_range(0.4, 1.0)
			points.append(c + Vector2(cos(a) * w * 0.5 * r, sin(a) * h * 0.5 * r))
	return points

## The trigger of the old runaway: a draped outline or triangle edge whose midpoint
## rounds back onto one of its ends.
func runaway_edges(result: Dictionary) -> int:
	var found := 0
	var layers: GDScript = load("res://systems/community/preview/OverlayLayers.gd")
	var polygons: Array = []
	for lot in result.get("lots", []):
		polygons.append(lot.get("polygon", PackedVector2Array()))
	for zone in result.get("zones", []):
		polygons.append(zone.get("polygon", PackedVector2Array()))
	for edge in (result.get("street_graph", {}) as Dictionary).get("edges", []):
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		if points.size() >= 2:
			polygons.append(BlockExtractor.band_polygon(points, maxf(float(edge.get("half_width", 3.0)), 0.5)))
	for raw in polygons:
		var ccw: PackedVector2Array = layers._without_collinear(Geom2D.to_ccw(raw))
		var tris := Geom2D.triangulate(ccw)
		var bad := false
		for i in range(0, tris.size() - 2, 3):
			for k in 3:
				var p := ccw[tris[i + k]]
				var q := ccw[tris[i + (k + 1) % 3]]
				var m := (p + q) * 0.5
				if m == p or m == q:
					bad = true
		if bad:
			found += 1
	return found


func _run() -> void:
	LaunchOptions.sandbox_settings = {"scale": 1, "biome": ["meadow", "highlands"][rng.randi() % 2], "border": "road", "lot": Vector2(18, 28), "free": true}
	LaunchOptions.request(LaunchOptions.Kind.SANDBOX)
	var main: Control = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 10:
		await get_tree().process_frame
	session = ServiceLocator.get_service(&"community_planner")
	EventBus.action_requested.emit(&"tool:community_planner", null)
	await get_tree().process_frame
	var until := Time.get_ticks_msec() + int(OS.get_cmdline_user_args()[2]) * 1000
	for index in 9999:
		if Time.get_ticks_msec() > until: break
		var plan := CommunityPlan.new()
		var points := polygon()
		for i in points.size():
			var edge := CommunityEdge.new()
			edge.start = points[i]
			edge.end = points[(i + 1) % points.size()]
			if rng.randf() < 0.08:
				edge.bulge_h = rng.randf_range(-20, 20)
				edge.curve_t = rng.randf_range(0.15, 0.85)
			plan.edges.append(edge)
		plan.sanitise()
		var rows: Array = []
		for i in rng.randi_range(1, 6):
			rows.append({"id": "entry_%d" % (i + 1), "edge_index": rng.randi() % points.size(), "t_along_edge": [0.0, 1.0, rng.randf(), rng.randf(), rng.randf(), 0.5][rng.randi() % 6], "mode": 0 if rng.randf() < 0.8 else rng.randi() % 3})
		var snap := plan.to_snapshot()
		snap["entries"] = rows
		session.request_planner_action(&"discard", {})
		if not session.is_active():
			session.set_active(true)
		if not session.request_planner_action(&"load_plan", {"plan": snap}):
			continue
		var pattern: StringName = PlanParams.PATTERNS[rng.randi() % 4]
		session.request_planner_action(&"select_step", {"step": &"streets"})
		session.request_planner_action(&"select_pattern", {"pattern": pattern})
		for param in [["lot_width_m", rng.randf_range(9.1, 36.5)], ["lot_depth_m", rng.randf_range(15.2, 60.9)], ["block_length_m", rng.randf_range(60, 240)], ["curviness", rng.randf()], ["rear_alleys", rng.randf() < 0.2], ["perimeter_street", rng.randf() < 0.2]]:
			if rng.randf() < 0.4:
				session.request_planner_action(&"set_param", {"key": StringName(param[0]), "value": param[1]})
		current = "#%d pattern=%s entries=%d points=%s" % [index, pattern, rows.size(), points]
		last = session.build_preview_snapshot()
		beat = Time.get_ticks_msec()
		var started := Time.get_ticks_msec()
		session.evaluate_preview_now()
		var took := Time.get_ticks_msec() - started
		var result: Dictionary = session.get_preview_result()
		say("%d ms lots=%d %s" % [took, (result.get("lots", []) as Array).size(), current])
		var bad := runaway_edges(result)
		if false:
			say("RUNAWAY %d polygons in #%d" % [bad, index])
		if took > 4000:
			var f := FileAccess.open(str(OS.get_cmdline_user_args()[3]) + ".slow%d" % index, FileAccess.WRITE)
			f.store_string(var_to_str(last))
		if rng.randf() < 0.15:
			current = "commit of " + current
			say(current)
			beat = Time.get_ticks_msec()
			started = Time.get_ticks_msec()
			session.request_planner_action(&"select_step", {"step": &"review"})
			session.request_planner_action(&"commit", {})
			session.request_planner_action(&"confirm_commit", session.get_commit_confirm())
			say("COMMIT %d ms '%s'" % [Time.get_ticks_msec() - started, session.get_last_commit_refusal()])
			beat = Time.get_ticks_msec()
			CommandStack.undo()
		beat = 0
		await get_tree().process_frame
	print("RESULT DONE")
	say("DONE")
	done = true
	thread.wait_to_finish()
	get_tree().quit(0)
