extends SceneTree
## Loads a body script (argument 1) as a Node once autoloads exist.

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var script := load(args[0]) as GDScript
	if script == null or not script.can_instantiate():
		print("BOOT FAIL: %s did not compile" % args[0])
		quit(1)
		return
	var body := Node.new()
	body.name = "Probe"
	body.set_script(script)
	root.add_child(body)
