extends SceneTree
## Windowed CP3.5 probe: open the real planner with `P`, load a fixture plan and walk
## all six steps at 1280x720, capturing one PNG per step and checking the bottom panel
## never covers the district bar or the minimap.
##
##   "$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp35_probe.gd
##
## A `-s` script compiles before the autoload globals are in scope, so the body is
## loaded by path once `_initialize()` runs (same reason the CP1.5 probe does it).

const BODY_PATH := "res://ui/community/dev/cp35_probe_body.gd"


func _initialize() -> void:
	var script := load(BODY_PATH) as GDScript
	if script == null or not script.can_instantiate():
		print("CP35 PROBE FAIL: %s did not compile" % BODY_PATH)
		quit(1)
		return
	var body := Node.new()
	body.name = "Cp35Probe"
	body.set_script(script)
	root.add_child(body)
