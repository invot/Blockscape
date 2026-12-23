extends "res://agent-runs/build-mode/wave-5/BM5.2.evidence/probe/real.gd"
## One crowd tick, 1 200 walkers: the committed renderer (source in BM_OLD) against this one,
## in turns in the same run. Standing, then all moving.

const Rig := preload("res://tests/test_sim_tier_b.gd")


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	network = RoadService.get_network()
	if arg(1) == "street":
		await add_community(Rect2(-120, -20, 240, 100), Vector2(18, 28))
	for i in 7:
		lay([Vector2(-20, -8 + i * 4), Vector2(0, -6 + i * 4), Vector2(20, -8 + i * 4)], PathSurfaces.IDS[i])
	await settle()
	var old := GDScript.new()
	old.source_code = FileAccess.get_file_as_string(OS.get_environment("BM_OLD")).replace("class_name CrowdRenderer\n", "").replace("class_name CrowdRenderer\r\n", "")
	print("INFO old source compiles: ", old.reload() == OK)
	var rig: Object = Rig.new()
	var service: SimService = rig._spawn_sim(1200)
	rig._add_walkers(service, 1200)
	var view := Camera3D.new()
	get_tree().root.add_child(view)
	view.global_position = Vector3(0, 20, 10)
	var crowds := {}
	for name: String in ["committed", "now"]:
		var one: Node3D = old.new() if name == "committed" else CrowdRenderer.new()
		one.auto_update = false
		get_tree().root.add_child(one)
		one.setup(1200)
		one.set_service(service)
		one.set_camera(view)
		crowds[name] = one
	for moving: bool in [false, true]:
		var spent_on := {"committed": [] as Array[float], "now": [] as Array[float]}
		var drawing := {"committed": [] as Array[float], "now": [] as Array[float]}
		for tick in 240:
			if moving:
				for agent in 1200:
					service.get_table().set_plan_position(agent, rig._seat(agent) + Vector2(tick * 0.065, 0))
			for name: String in (["committed", "now"] if tick % 2 == 0 else ["now", "committed"]):
				var began := Time.get_ticks_usec()
				crowds[name].sample_now()
				if tick >= 40:
					spent_on[name].append((Time.get_ticks_usec() - began) / 1000.0)
				began = Time.get_ticks_usec()
				crowds[name].render_now(0.5)
				if tick >= 40:
					drawing[name].append((Time.get_ticks_usec() - began) / 1000.0)
		for name: String in spent_on:
			print("RESULT crowd tick | %s | %s | p50 %.2f p95 %.2f max %.2f ms" % ["moving" if moving else "standing", name,
				pct(spent_on[name], 0.5), pct(spent_on[name], 0.95), pct(spent_on[name], 1.0)])
			print("RESULT render_now | %s | %s | p50 %.2f p95 %.2f ms" % ["moving" if moving else "standing", name, pct(drawing[name], 0.5), pct(drawing[name], 0.95)])
