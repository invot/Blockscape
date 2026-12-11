extends SceneTree
## Launcher for the BC5 review probe. Autoload globals only exist after the first
## frame, so the probe is loaded then, never with -s directly.

func _initialize() -> void:
	await process_frame
	var probe: Node = load("res://review_probe/bc5_probe.gd").new()
	probe.setup(self)
	var code: int = await probe.run()
	probe.free()
	quit(code)
