extends SceneTree
## Starts a body script (first argument) as a Node, once the autoloads exist.


func _initialize() -> void:
	var script := load(OS.get_cmdline_user_args()[0]) as GDScript
	if script == null or not script.can_instantiate():
		print("BOOT FAIL")
		quit(1)
		return
	var body := Node.new()
	body.name = "Probe"
	body.set_script(script)
	root.add_child(body)
