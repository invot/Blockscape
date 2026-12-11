extends SceneTree
## Entry point for the CP5.2 windowed evidence probe (not a gate).
##
##   "$(bash scripts/godot.sh)" --path . -s res://systems/community/preview/dev/cp52_feel_probe.gd
##
## `-s` scripts compile before the autoloads exist, so the body is loaded after `_initialize()`.

const BODY_PATH := "res://systems/community/preview/dev/cp52_feel_probe_body.gd"


func _initialize() -> void:
	var script := load(BODY_PATH) as GDScript
	if script == null or not script.can_instantiate():
		print("PROBE FAIL: %s did not compile" % BODY_PATH)
		quit(1)
		return
	var body := Node.new()
	body.name = "CP52FeelProbe"
	body.set_script(script)
	root.add_child(body)
