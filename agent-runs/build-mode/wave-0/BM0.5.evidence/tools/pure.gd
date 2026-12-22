extends Node
## Pure evaluator + overlay build, no Main. args: script, mode(pairs|rand), seed, budget_s
var rng := RandomNumberGenerator.new()
var drape: TerrainDrape
var layers := {}
var n := 0
var bad := 0
var slow := 0

func _ready() -> void:
	_run.call_deferred()

func check(snap: Dictionary, label: String) -> int:
	n += 1
	var t := Time.get_ticks_msec()
	var r := PlanEvaluator.evaluate(snap.duplicate(true))
	var te := Time.get_ticks_msec() - t
	drape = load((OS.get_cmdline_user_args()[0] as String).get_base_dir() + "/count_drape.gd").new(func(x: float, z: float) -> float: return 6.0 * sin(x * 0.03) * cos(z * 0.04), 1.5625, Vector2(-200, -200), 257)
	t = Time.get_ticks_msec()
	OverlayLayers.build(r, {}, drape.callable(), &"")
	var td := Time.get_ticks_msec() - t
	var hits: int = drape.hits
	if hits > 0: print("RUNAWAY %d %s" % [hits, label])
	if te > 4000 or td > 2000:
		slow += 1
		print("SLOW eval=%d drape=%d %s" % [te, td, label])
		var f := FileAccess.open((OS.get_cmdline_user_args()[0] as String).get_base_dir() + "/slow_%d_%s.txt" % [n, OS.get_cmdline_user_args()[2]], FileAccess.WRITE)
		f.store_string(var_to_str(snap))
	if hits > 0:
		bad += 1
		var f := FileAccess.open((OS.get_cmdline_user_args()[0] as String).get_base_dir() + "/bad_%s_%d.txt" % [OS.get_cmdline_user_args()[2], bad], FileAccess.WRITE)
		f.store_string(var_to_str(snap))
	return hits

func _run() -> void:
	var a := OS.get_cmdline_user_args()
	rng.seed = int(a[2])
	var base: Dictionary = str_to_var(FileAccess.get_file_as_string((a[0] as String).get_base_dir() + "/live_highlands.txt"))
	var until := Time.get_ticks_msec() + int(a[3]) * 1000
	if a[1] == "pairs":
		print("keys ", base.keys(), " params ", base.params)
		check(base, "original")
		print("fills ", drape._fills.size(), " samples ", drape.get_sample_count())
		var es: Array = base.entries
		for i in es.size():
			for j in range(i, es.size()):
				if Time.get_ticks_msec() > until: break
				var s := base.duplicate(true)
				var rows: Array = [es[i].duplicate()]
				if i != j: rows.append(es[j].duplicate())
				s.entries = rows
				check(s, "entries %d,%d" % [i, j])
	else:
		while Time.get_ticks_msec() < until:
			var s := base.duplicate(true)
			var w := rng.randf_range(80, 340)
			var h := rng.randf_range(80, 330)
			var x0: float = [-173.0, -174.0, -175.5, -170.0][rng.randi() % 4]
			var z1: float = [181.9, 183.0, 184.4, 180.0][rng.randi() % 4]
			var c := [Vector2(x0, z1 - h), Vector2(x0 + w, z1 - h), Vector2(x0 + w, z1), Vector2(x0, z1)]
			if rng.randf() < 0.6:
				for i in 4: c[i] += Vector2(rng.randf_range(-5, 5), rng.randf_range(-5, 5))
			var edges: Array = []
			for i in 4:
				var e: Dictionary = (base.edges[0] as Dictionary).duplicate(true)
				e.start = c[i]; e.end = c[(i + 1) % 4]
				edges.append(e)
			s.edges = edges
			for k in ["boundary", "polygon"]: s.erase(k)
			var rows: Array = []
			for i in 2:
				var row: Dictionary = (base.entries[0] as Dictionary).duplicate(true)
				row.id = "entry_%d" % (i + 1)
				row.edge_index = rng.randi() % 4
				row.t_along_edge = [0.0, 1.0, rng.randf(), rng.randf()][rng.randi() % 4]
				rows.append(row)
			s.entries = rows
			if a[1] == "def":
				s.params = PlanParams.new().to_snapshot() if PlanParams.new().has_method("to_snapshot") else s.params
			s.params.pattern = ["grid", "curving", "courts", "mixed"][rng.randi() % 4]
			check(s, "%s c=%s e=%s" % [s.params.pattern, c, rows.map(func(r: Dictionary) -> Array: return [r.edge_index, r.t_along_edge])])
	print("RESULT n=%d runaway=%d slow=%d" % [n, bad, slow])
	get_tree().quit(0)
