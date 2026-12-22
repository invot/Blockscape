extends SceneTree

func _initialize() -> void:
	await process_frame
	var path: String = OS.get_cmdline_user_args()[0]
	(load(path) as GDScript).new().run(root)
	quit(0)
