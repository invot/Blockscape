extends SceneTree
## Entry point for the CP3.6 windowed integration proof. A `-s` script is compiled
## before the autoload globals are in scope, so it only loads the body once
## `_initialize()` runs (where ServiceLocator and GameState exist) and never names a
## HUD class itself.
##
##   "$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp36_probe.gd
##
## Bounded: the body quits on its own frame budget, prints PASS/FAIL and returns a
## non-zero code on a failed check. Evidence lands in
## `agent-runs/community-planner/wave-3/evidence/`.

const BODY_PATH := "res://ui/community/dev/cp36_probe_body.gd"


func _initialize() -> void:
	var script := load(BODY_PATH) as GDScript
	if script == null or not script.can_instantiate():
		print("PROBE FAIL: %s did not compile" % BODY_PATH)
		quit(1)
		return
	var body := Node.new()
	body.name = "CP36Probe"
	body.set_script(script)
	root.add_child(body)
