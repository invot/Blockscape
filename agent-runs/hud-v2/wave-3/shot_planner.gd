extends SceneTree
## HV3.1 windowed probe: boots scenes/Main.tscn, opens the planner with P, loads the
## grid preset plan into the real session, picks a step, then saves the viewport.
##   "$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s res://agent-runs/hud-v2/wave-3/shot_planner.gd -- OUT.png [step] [commit]

var _root: Control = null
var _frames := 0
var _out := "user://shot.png"
var _step := "review"
var _commit := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	if args.size() > 1:
		_step = args[1]
	_commit = args.size() > 2 and args[2] == "commit"
	_root = (load("res://scenes/Main.tscn") as PackedScene).instantiate() as Control
	root.add_child(_root)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	_frames += 1
	if _frames == 8:
		root.get_node("GameState").call("set_mode", 0)
		var key := InputEventKey.new()
		key.physical_keycode = KEY_P
		key.keycode = KEY_P
		key.pressed = true
		root.push_input(key)
	if _frames == 14:
		var session: Object = root.get_node("ServiceLocator").call("get_service", &"community_planner")
		var plan: Dictionary = load("res://systems/community/generation/PresetLibrary.gd").call("plan_snapshot", &"alley_grid")
		print("plan keys ", plan.size()); print("load ", session.call("request_planner_action", &"load_plan", {"plan": plan}), " active=", session.get("active"), " why=", session.call("get_last_refusal"))
		print("step ", session.call("request_planner_action", &"select_step", {"step": StringName(_step)}))
	if _frames == 24 and _commit:
		var host: Object = root.get_node("ServiceLocator").call("get_service", &"community_planner_hud")
		var hud: Object = host.call("get_hud")
		var card: Object = hud.call("get_review_card")
		for index in int(card.call("get_group_count")):
			card.call("get_group_check", index).set("button_pressed", true)
		card.call("get_commit_button").emit_signal("pressed")
	if _frames == 44:
		var image := root.get_texture().get_image()
		print("SHOT ", _out, " ", image.save_png(_out))
		_root.free()
		quit(0)
