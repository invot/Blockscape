extends SceneTree
## Scratch entry (review only): load the probe after autoloads are registered.
## `--headless -s` parses the entry before the autoloads exist, so the probe must
## not be a dependency of this script.

const PROBE_PATH := "res://dev/bc6_growth_compat_probe.gd"


func _initialize() -> void:
	await process_frame
	var script := load(PROBE_PATH) as GDScript
	if script == null:
		printerr("probe entry: cannot load ", PROBE_PATH)
		quit(2)
		return
	var probe: Node = script.new()
	if probe == null:
		printerr("probe entry: cannot instantiate ", PROBE_PATH)
		quit(2)
		return
	get_root().add_child(probe)
	await probe.get_tree().process_frame
	var code: Variant = probe.call("run_probe")
	get_root().remove_child(probe)
	probe.free()
	quit(int(code) if code is int else 0)
