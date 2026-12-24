extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/people.gd"
## The side edges of a district at the waterfront, meadow and highlands.


func run() -> void:
	LaunchOptions.sandbox_settings = {"scale": 1, "biome": arg(1, "meadow"), "border": "water", "lot": Vector2(18, 28), "free": true}
	LaunchOptions.request(LaunchOptions.Kind.SANDBOX)
	await start_main()
	GameClock.set_speed(0)
	await frames(120)
	(main.get_node("%HUD") as CanvasLayer).visible = false
	camera = main.get_node("%RTSCamera3D")
	camera.set_process(false)
	for spot: Array in [["corner", Vector3(290, 70, 290), Vector3(170, 0, 90)], ["close", Vector3(225, 9, 60), Vector3(200, 0, 10)], ["north", Vector3(240, 40, -260), Vector3(150, 0, -170)], ["sea", Vector3(150, 25, 260), Vector3(205, 0, 150)]]:
		camera.global_position = spot[1]
		camera.look_at(spot[2])
		await frames(20)
		await shot("shore_%s_%s" % [arg(1, "meadow"), spot[0]])
	print("RESULT shore faults %d" % faults)
