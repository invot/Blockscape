extends "res://agent-runs/build-mode/wave-9/BM9.1.evidence/probe/speed300.gd"
## What it costs to work out the details of one design, over 60 different houses.


func run() -> void:
	var names := ["from_blueprint", "read walls", "read things", "list slots", "solve", "pieces"]
	var all := {}
	for name: String in names:
		all[name] = [] as Array[float]
	for i in 60:
		var blueprint := house(i).compile(&"x")
		var t := Time.get_ticks_usec()
		var plan := BlockPlan.from_blueprint(blueprint)
		all[names[0]].append((Time.get_ticks_usec() - t) / 1000.0)
		var site: RefCounted = plan.detail_site()
		for name: String in ["bays", "slots", "entries", "_boxes", "_kinds", "_owners", "_floors", "_by_wall", "_fronts", "_known"]:
			site.get(name).clear()
		var steps: Array[Callable] = [site._read_walls, site._read_things, site._list_slots, site._solve]
		for n in 4:
			t = Time.get_ticks_usec()
			steps[n].call()
			all[names[n + 1]].append((Time.get_ticks_usec() - t) / 1000.0)
		t = Time.get_ticks_usec()
		DetailLayoutView.pieces(plan)
		all[names[5]].append((Time.get_ticks_usec() - t) / 1000.0)
	for name: String in names:
		print("RESULT %s p50 %.2f p95 %.2f ms" % [name, pct(all[name], 0.5), pct(all[name], 0.95)])


const DetailLayoutView := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailView.gd")
