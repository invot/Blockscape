extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## The puffs of six materials side by side, by day and in the evening, then with reduced motion.


func run() -> void:
	await start_sandbox()
	var wind := ServiceLocator.get_service(&"environment") as EnvironmentService
	var stage := ServiceLocator.get_service(&"presentation") as PresentationService
	var puffs := main.find_children("GroundPuffs", "", true, false)[0] as GroundPuffs
	var world: SubViewport = main.get_node("%WorldViewport")
	var eye := Camera3D.new()
	world.add_child(eye)
	eye.make_current()
	main.find_children("HUDRoot", "", true, false)[0].visible = false
	eye.look_at_from_position(Vector3(0, 3.0, -52), Vector3(0, 0.6, -60))
	await frames(100)
	for look: StringName in [&"live", &"evening", &"calm"]:
		if look == &"calm":
			wind.set_reduced_motion(true)
			stage.show_look(&"live", true)
		else:
			stage.show_look(look, true)
		await frames(5)
		for turn in 2: # the first one also compiles the shaders
			var had := puffs.emitted
			var x := -5.0
			for material: StringName in [&"gravel", &"dirt", &"cedar", &"flower", &"vegetation", &"brick"]:
				GroundEvents.post(&"plant", &"accepted", material, Vector3(x, TerrainService.get_height_at(x, -60), -60), 0.8, StringName("test_%s" % material), {"reach_m": 0.6})
				x += 2.0
			await get_tree().create_timer(0.28).timeout
			if turn == 1:
				await shot("puffs_%s" % look)
				print("INFO %s: %d particles" % [look, puffs.emitted - had])
			await get_tree().create_timer(1.6).timeout
	wind.set_reduced_motion(false)
