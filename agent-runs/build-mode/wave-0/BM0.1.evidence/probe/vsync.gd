extends "common.gd"
## Which present mode really runs unlocked on this machine.


func run() -> void:
	await start_sandbox()
	quiet_window()
	for again in 3:
		await time_path("drawn, not presented #%d" % again, rts_path(Vector3.ZERO, 50.0, 220.0, 60.0), 1000)
	get_tree().process_frame.disconnect(_pump)
	RenderingServer.render_loop_enabled = true
	print("INFO max_fps ", Engine.max_fps, " screen Hz ", DisplayServer.screen_get_refresh_rate())
	for mode: Array in [["disabled", DisplayServer.VSYNC_DISABLED, false], ["mailbox", DisplayServer.VSYNC_MAILBOX, false], ["disabled fullscreen", DisplayServer.VSYNC_DISABLED, true]]:
		if mode[2]:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
			await drawn(30)
		DisplayServer.window_set_vsync_mode(mode[1])
		for again in 2:
			await time_path("%s #%d" % [mode[0], again], rts_path(Vector3.ZERO, 50.0, 220.0, 60.0), 400)
