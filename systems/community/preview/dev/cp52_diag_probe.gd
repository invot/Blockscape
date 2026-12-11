extends SceneTree
## Entry point for the CP5.2 diagnostic probe. A `-s` script compiles before the autoloads
## exist, so the body is loaded after `_initialize()` runs.
##
##   "$(bash scripts/godot.sh)" --path . -s res://systems/community/preview/dev/cp52_diag_probe.gd

const BODY_PATH := "res://systems/community/preview/dev/cp52_diag_probe_body.gd"


func _initialize() -> void:
	var script := load(BODY_PATH) as GDScript
	if script == null or not script.can_instantiate():
		print("DIAG FAIL: body did not compile")
		quit(1)
		return
	var body := Node.new()
	body.name = "CP52DiagProbe"
	body.set_script(script)
	root.add_child(body)
