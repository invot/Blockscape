extends Node
func _ready() -> void:
	_run.call_deferred()
func frames(n: int) -> void:
	for i in n: await get_tree().process_frame
func _run() -> void:
	var a := OS.get_cmdline_user_args()
	LaunchOptions.sandbox_settings = {"scale": 1, "biome": a[1], "border": a[2], "lot": Vector2(18, 28), "free": true}
	LaunchOptions.request(LaunchOptions.Kind.SANDBOX)
	var main: Control = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(20)
	if a.size() > 3:
		var state: Dictionary = GameClock.save_state()
		while GameClock.get_hour() != int(a[3]):
			state.game_ticks += 20
			state.speed_index = 1
			GameClock.load_state(state)
	print("RESULT hour ", GameClock.get_hour())
	GameClock.set_speed(0)
	var cam: RTSCamera3D = main.get_node("%RTSCamera3D")
	var views := {
		"start": [],
		"low": [Vector3(0, 0, 60), 25.0, 15.0, 90.0],
		"default": [Vector3(0, 0, 0), 0.0, 60.0, 350.0],
		"high": [Vector3(0, 0, 0), 0.0, 40.0, 500.0],
		"rotated": [Vector3(60, 0, -60), 135.0, 22.0, 140.0],
		"corner": [Vector3(150, 0, 150), -135.0, 25.0, 60.0],
	}
	for name in views:
		var v: Array = views[name]
		if not v.is_empty(): cam.set_view(v[0], v[1], v[2], v[3])
		await frames(30)
		await RenderingServer.frame_post_draw
		get_tree().root.get_texture().get_image().save_png("%s/shots/%s_%s_%s%s.png" % [a[0].get_base_dir(), a[1], a[2], name, "_h" + a[3] if a.size() > 3 else ""])
	get_tree().quit(0)
