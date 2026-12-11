extends SceneTree
## Entry point for the CP5.4 follow-up windowed proof (real mounted session).
##
##   "$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp54_followup_probe.gd

const BODY_PATH := "res://ui/community/dev/cp54_followup_probe_body.gd"


func _initialize() -> void:
	var script := load(BODY_PATH) as GDScript
	if script == null or not script.can_instantiate():
		print("PROBE FAIL: %s did not compile" % BODY_PATH)
		quit(1)
		return
	var body := Node.new()
	body.name = "CP54FollowupProbe"
	body.set_script(script)
	root.add_child(body)
