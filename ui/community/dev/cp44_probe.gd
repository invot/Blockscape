extends SceneTree
## Entry point for the CP4.4 windowed proof at 720p. A `-s` script is compiled before
## the autoload globals are in scope, so it only loads the body once `_initialize()`
## runs and never names a HUD class itself.
##
##   "$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp44_probe.gd
##
## Bounded: the body captures its evidence, prints PASS/FAIL and returns a non-zero
## code on a failed check. Evidence lands in
## `agent-runs/community-planner/wave-4/evidence/`.

const BODY_PATH := "res://ui/community/dev/cp44_probe_body.gd"


func _initialize() -> void:
	var script := load(BODY_PATH) as GDScript
	if script == null or not script.can_instantiate():
		print("PROBE FAIL: %s did not compile" % BODY_PATH)
		quit(1)
		return
	var body := Node.new()
	body.name = "CP44Probe"
	body.set_script(script)
	root.add_child(body)
