extends SceneTree
## HUD v2 windowed screenshot harness: boots scenes/Main.tscn, optionally opens a mode's
## drawer and pushes a few toasts, then saves the viewport.
##   "$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s res://agent-runs/hud-v2/wave-1/shot.gd -- OUT.png [mode] [action]
## mode: build|community|landscape|settings|none ; action: toasts|picker|planner|none

var _root: Control = null
var _frames := 0
var _out := "user://shot.png"
var _mode := "none"
var _action := "none"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	if args.size() > 1:
		_mode = args[1]
	if args.size() > 2:
		_action = args[2]
	var packed := load("res://scenes/Main.tscn") as PackedScene
	_root = packed.instantiate() as Control
	root.add_child(_root)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	_frames += 1
	if _frames == 8:
		var state := root.get_node_or_null("GameState")
		var modes := {"build": 1, "community": 0, "landscape": 4, "settings": 3}
		if modes.has(_mode) and state != null:
			state.call("set_mode", modes[_mode])
		var bus := root.get_node_or_null("EventBus")
		if _action == "toasts" and bus != null:
			bus.emit_signal("toast", 0, "Community committed")
			bus.emit_signal("toast", 1, "Lot 12 is under the minimum width")
		if _action == "planner":
			var key := InputEventKey.new()
			key.physical_keycode = KEY_P
			key.keycode = KEY_P
			key.pressed = true
			root.push_input(key)
		if _action == "picker":
			var hud := _find_hud(_root)
			if hud != null:
				hud.call("get_view_panel").call("set_overlay_menu_open", true)
	if _frames == 40:
		var image := root.get_texture().get_image()
		print("SHOT ", _out, " ", image.save_png(_out))
		_root.free()
		quit(0)


func _find_hud(node: Node) -> Node:
	if node.get_script() != null and node.has_method("get_view_panel"):
		return node
	for child in node.get_children():
		var found := _find_hud(child)
		if found != null:
			return found
	return null
