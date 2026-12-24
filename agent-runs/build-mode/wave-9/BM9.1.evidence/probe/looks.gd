extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
## Generated details on the other kinds of buildings, in the city.


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(2_000_000_000)
	var free := lots()
	var n := 0
	for spec: Array in [[&"commercial", 12.0, 9.0, 2, &"commercial", "shop"], [&"commercial", 12.0, 9.0, 2, &"commercial", "cafe"], [&"urban", 14.0, 10.0, 5, &"residential", ""],
			[&"contemporary", 12.0, 9.0, 5, &"commercial", ""], [&"industrial", 16.0, 12.0, 1, &"industrial", ""], [&"victorian", 9.0, 8.0, 2, &"residential", ""]]:
		n += 1
		var plan := styled([[Rect2(0, 0, spec[1], spec[2]), 0, spec[3], {}]], spec[0])
		plan.use_tag = spec[4]
		plan.set_detail_rules(DetailRules.with_rules(DetailRules.rules(0.8), {"set": spec[5]}))
		var house := build_on(free[n * 2], plan)
		if house == null:
			check(false, "%s is built" % [spec])
			continue
		await frames(20)
		var at: Transform3D = preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd").place(house.transform, house.blueprint.footprint_centroid())
		var camera: Camera3D = main.get_node("%RTSCamera3D")
		camera.set_process(false)
		camera.set_physics_process(false)
		camera.global_position = at * Vector3(spec[1] * 0.5 + 5.0, 3.6, -9.0 - spec[3])
		camera.look_at(at * Vector3(spec[1] * 0.5, 1.8 + spec[3] * 0.5, 0))
		await frames(20)
		await shot("k%d_%s%s" % [n, spec[0], "_" + spec[5]])
