extends Node
func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var dir := (a[0] as String).get_base_dir()
	var snap: Dictionary = str_to_var(FileAccess.get_file_as_string(dir + "/" + a[1]))
	var r := PlanEvaluator.evaluate(snap)
	var d: TerrainDrape = (TerrainDrape if a[2] == "new" else load(dir + "/old_edge.gd")).new(func(x: float, z: float) -> float: return 6.0 * sin(x * 0.03) * cos(z * 0.04), 1.5625, Vector2(-200, -200), 257)
	var t := Time.get_ticks_msec()
	OverlayLayers.build(r, {}, d.callable(), &"")
	print("RESULT %s drape %s: %d ms, peak memory %d MB" % [a[1], a[2], Time.get_ticks_msec() - t, OS.get_static_memory_peak_usage() / 1048576])
	get_tree().quit(0)
