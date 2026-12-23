extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM5.4: the path choices in Terrain, Build and the block builder, and the drag
## readout, at 100 % and 150 % UI scale.


func run() -> void:
	await start_sandbox()
	await add_community(Rect2(-90, -90, 180, 170), Vector2(12, 20), 80.0)
	var hud: HUDRoot = main.find_children("*", "HUDRoot", true, false)[0]
	for percent: int in [100, 150]:
		hud.get_settings().set_ui_scale(percent)
		await frames(20)
		for mode: Array in [["terrain", GameState.Mode.LANDSCAPE], ["build", GameState.Mode.BUILD]]:
			GameState.set_mode(GameState.Mode.COMMUNITY)
			await frames(5)
			GameState.set_mode(mode[1])
			await frames(10)
			print("INFO %s paths tab %s" % [mode[0], hud.get_flyout().select_tab(&"paths")])
			await frames(40)
			await _save("%s_%d" % [mode[0], percent])
		GameState.set_mode(GameState.Mode.BUILD)
		EventBus.action_requested.emit(&"edit_shell", null)
		await frames(40)
		var builder: BlockBuilderHud = BlockBuilderHud.find_registered()
		check(builder != null and builder.visible, "block builder opened")
		if builder == null:
			continue
		await _save("builder_%d" % percent)
		builder.call("_toggle_paths")
		await frames(10)
		await _save("palette_%d" % percent)
		var room: Vector2 = (builder.get("_root") as Control).size
		builder.call("_on_gesture", {"held": true, "kind": &"resize", "ok": true, "at": room * Vector2(0.45, 0.86),
			"size": Vector2(9.5, 7.0), "delta": Vector2(1.5, 1.0), "floors": 2, "cost_cents": 1850000,
			"cost_delta_cents": 220000, "guides": [1]})
		await frames(5)
		var readout: Control = builder.get("_readout")
		var status: Control = builder.get("_status_panel")
		check(not readout.get_global_rect().intersects(status.get_global_rect()), "readout clear of the status panel at %d %%: %s / %s" % [percent, readout.get_global_rect(), status.get_global_rect()])
		await _save("readout_%d" % percent)
		builder.call("_on_gesture", {})
		builder.call("_choose_path", &"path_pick:brick")
		await frames(30)
		check(BlockBuilderHud.find_registered() == null or not BlockBuilderHud.find_registered().visible, "the design closed")
		var tool := ToolService.get_active_tool()
		print("INFO armed tool %s" % (str(tool.tool_id) if tool != null else "none"))
		await _save("after_pick_%d" % percent)
	hud.get_settings().set_ui_scale(100)


func _save(name: String) -> void:
	await drawn(3)
	var image := get_tree().root.get_texture().get_image()
	if image.get_width() > 1280:
		image.resize(1280, image.get_height() * 1280 / image.get_width())
	image.save_png(out_dir.path_join(name + ".png"))
