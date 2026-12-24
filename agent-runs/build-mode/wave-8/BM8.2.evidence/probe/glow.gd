extends "res://agent-runs/build-mode/wave-6/BM6.3.evidence/probe/fence.gd"
## glow.gd as_is|clamped : climbers on a fence in the district; "clamped" patches BM8.3's shader in memory only.
var LOOK: Shader = load("res://assets/build-mode/climbers/climber.gdshader")


func run() -> void:
	await start_sandbox(true)
	camera = main.get_node("%RTSCamera3D")
	fences = ServiceLocator.get_service(&"fences")
	var store: ClimberStore = ServiceLocator.get_service(&"climbers")
	if arg(1) == "clamped":
		LOOK.code = LOOK.code.replace("pow(base, vec3(2.2))", "pow(max(base, vec3(0.0)), vec3(2.2))")
	CommandStack.commit(fences.build_fence(&"picket", 1.6, PackedVector2Array([Vector2(-8, 0), Vector2(8, 0)])))
	await frames(10)
	var on: Dictionary = fences.get_climb_surfaces_near(Rect2(-1, -1, 2, 2))[0]
	var n := 0
	for species: String in ["ivy", "rose", "clematis", "honeysuckle", "wisteria", "grape"]:
		CommandStack.commit(store.plant(species, ClimberRules.host_on(on, 1.5 + n * 2.6)))
		n += 1
	await frames(120)
	for far: Array in [[9.0, "near"], [22.0, "middle"]]:
		for yaw: float in [0.0, 180.0]:
			await look(Vector2.ZERO, yaw, 20.0, far[0])
			await drawn(3)
			var image := get_tree().root.get_texture().get_image()
			var white := 0
			for y in range(100, image.get_height() - 220, 2):
				for x in range(0, image.get_width(), 2):
					var c := image.get_pixel(x, y)
					white += int(c.r > 0.985 and c.g > 0.985 and c.b > 0.985)
			print("RESULT %s %s yaw %d: white %d" % [arg(1), far[1], yaw, white])
			await shot("glow_%s_%s_%d" % [arg(1), far[1], yaw])
