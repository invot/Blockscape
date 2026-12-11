extends SceneTree
## CP4.5 follow-up - windowed entry point. A `-s` script compiles before the autoload
## globals exist, so it only mounts the body once `_initialize()` runs.
##
##   "$(bash scripts/godot.sh)" --path . -s \
##     res://agent-runs/community-planner/wave-4/evidence/cp45_window_probe.gd
##
## Evidence lands in `agent-runs/community-planner/wave-4/evidence/`.

const BODY_PATH := "res://agent-runs/community-planner/wave-4/evidence/cp45_window_probe_body.gd"


func _initialize() -> void:
	var script := load(BODY_PATH) as GDScript
	if script == null or not script.can_instantiate():
		print("PROBE FAIL: %s did not compile" % BODY_PATH)
		quit(1)
		return
	var body := Node.new()
	body.name = "CP45Probe"
	body.set_script(script)
	root.add_child(body)
