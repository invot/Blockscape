extends "res://agent-runs/build-mode/wave-6/BM6.3.evidence/probe/fence.gd"
## thin.gd: how much of a fence each species covers with its own settings, and close pictures of it.


func run() -> void:
	await start_sandbox(true)
	camera = main.get_node("%RTSCamera3D")
	fences = ServiceLocator.get_service(&"fences")
	var store: ClimberStore = ServiceLocator.get_service(&"climbers")
	var view: ClimberView = ServiceLocator.get_service(&"climber_view")
	var z := 0.0
	for kind: StringName in [&"picket", &"brick"]:
		CommandStack.commit(fences.build_fence(kind, 1.6, PackedVector2Array([Vector2(-9, z), Vector2(9, z)])))
		await frames(4)
		var on: Dictionary = fences.get_climb_surfaces_near(Rect2(-1, z - 1, 2, 2))[0]
		print("INFO %s side %s size %s supports %d outline %s clear %d cling %s thickness %s" % [kind, on["host"], on["size"], (on["supports"] as PackedVector2Array).size() / 2, on["outline"], (on["clear"] as Array).size(), on["cling"], on["thickness"]])
		var n := 0
		for species: String in ["ivy", "rose", "clematis", "honeysuckle", "wisteria", "grape"]:
			var row := ClimberRules.make("x", species, ClimberRules.host_on(on, 1.5 + n * 3.0), 77 + n)
			var spot := ClimberRules.locate(row, [on])
			var plant := ClimberRules.plant_of(row, spot)
			var sheet := ClimberSurface.lay_out(on, [on])
			var kinds := ClimberGrowth.habit(species)
			var bones := ClimberGrowth.skeleton(plant, sheet, kinds)
			var out := ClimberGrowth.dress(bones, plant)
			print("RESULT %s on %s: %s, places %d, leaves %d, blooms %d, tips %d, bounds %s, spacing %s reach %.2f plant %s" % [species, kind, bones["status"], (bones["spots"] as PackedVector2Array).size(),
				(out["leaves"] as PackedFloat32Array).size() / 8, (out["blooms"] as PackedFloat32Array).size() / 8, (out["tips"] as PackedFloat32Array).size() / 8, out.get("bounds"), kinds["spacing_m"], kinds["reach"], plant.get("maturity", "-")])
			var command := store.plant(species, ClimberRules.host_on(on, 1.5 + n * 3.0))
			if command != null:
				CommandStack.commit(command)
			n += 1
		while view.is_busy():
			await frames(1)
		z += 12.0
	await frames(60)
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	hud.visible = false
	for at: Array in [[Vector2(-4.5, 0), "picket_a"], [Vector2(4.5, 0), "picket_b"], [Vector2(-4.5, 12), "brick_a"], [Vector2(4.5, 12), "brick_b"]]:
		for yaw: float in [0.0, 180.0]:
			camera.set_process(false)
			camera.global_position = Vector3(at[0].x, TerrainService.get_height_at(at[0].x, at[0].y) + 1.8, at[0].y + (6.5 if yaw == 0.0 else -6.5))
			camera.look_at(Vector3(at[0].x, TerrainService.get_height_at(at[0].x, at[0].y) + 0.7, at[0].y))
			await frames(20)
			await shot("thin_%s_%d" % [at[1], yaw])
