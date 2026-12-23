extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## load.gd make | time : a district of 200 houses without paths, saved by one tree and loaded
## by either, five times.


func run() -> void:
	await start_sandbox()
	if arg(1) == "make":
		await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
		lane.registry._bulk_load = true
		var placed := 0
		for lot in lots():
			if placed < 200 and build_on(lot, custom(placed)) != null:
				placed += 1
		lane.registry._bulk_load = false
		lane.registry._sync_bake()
		await frames(60)
		print("INFO saved ", SaveService.save_slot(&"gate-load"), " houses ", placed)
		return
	var rows := PackedStringArray()
	for i in 5:
		var from := Time.get_ticks_usec()
		var code := SaveService.load_slot(&"gate-load")
		var there := (Time.get_ticks_usec() - from) / 1000.0
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		rows.append("%d (first frames %d)%s" % [there, (Time.get_ticks_usec() - from) / 1000.0, "" if code == OK else " " + error_string(code)])
		await frames(60)
	print("RESULT load | ", ", ".join(rows), " ms")
