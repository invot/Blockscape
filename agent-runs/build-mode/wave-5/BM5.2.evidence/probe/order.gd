extends SceneTree
## Runs the named suites in the given order: order.gd -- test_a.gd test_b.gd


func _initialize() -> void:
	await process_frame
	for name in OS.get_cmdline_user_args():
		var suite: Object = (load("res://tests/" + name) as GDScript).new()
		var result: Dictionary = suite.run_all()
		print("ORDER %s: %d assertions, %d failures" % [name, result["assertions"], (result["failures"] as Array).size()])
		await process_frame
	quit(0)
