extends SceneTree
## Entry point for the CP1.5 windowed probe. A `-s` script is compiled before the
## autoload globals are in scope, so it only loads the body once `_initialize()` runs
## (where ServiceLocator and EconomyManager exist) and never names a HUD class itself.
##
##   "$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/planner_hud_probe.gd

const BODY_PATH := "res://ui/community/dev/planner_hud_probe_body.gd"


func _initialize() -> void:
	var script := load(BODY_PATH) as GDScript
	if script == null or not script.can_instantiate():
		# A body that failed to compile never runs, and nothing would ever quit the
		# tree; fail loudly instead of hanging a windowed run.
		print("PROBE FAIL: %s did not compile" % BODY_PATH)
		quit(1)
		return
	var body := Node.new()
	body.name = "PlannerHudProbe"
	body.set_script(script)
	root.add_child(body)
