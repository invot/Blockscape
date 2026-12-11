extends SceneTree
## Entry point for the CP5.4 windowed proof. A `-s` script is compiled before the
## autoload globals are in scope, so it only loads the body once `_initialize()` runs.
##
##   "$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp54_probe.gd
##
## Evidence lands in agent-runs/community-planner/wave-5/evidence/.

const BODY_PATH := "res://ui/community/dev/cp54_probe_body.gd"


func _initialize() -> void:
	var script := load(BODY_PATH) as GDScript
	if script == null or not script.can_instantiate():
		print("PROBE FAIL: %s did not compile" % BODY_PATH)
		quit(1)
		return
	var body := Node.new()
	body.name = "CP54Probe"
	body.set_script(script)
	root.add_child(body)
