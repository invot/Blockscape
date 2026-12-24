extends "gate_base.gd"
## The builder's stage without a district: motion, sound, looks, picture, and back to the title.


func run() -> void:
	percent = 100
	LaunchOptions.request(LaunchOptions.Kind.BUILDER)
	await start_main()
	stage = ServiceLocator.get_service(&"presentation")
	view_panel = get_tree().root.get_node_or_null("PhotoMode")
	var all := get_tree().root.find_children("*", "AudioHooks", true, false)
	check(not all.is_empty(), "sounds are there")
	hooks = all[0] if not all.is_empty() else null
	builder = lane.get_builder()
	await frames(60)
	check(builder != null and builder.is_open() and stage.get_host() == builder, "the builder drives")
	session = builder.session
	hud = BlockBuilderHud.find_registered()
	stage.feedback_posted.connect(func(e: Dictionary) -> void: events.append(e))
	get_tree().process_frame.connect(_listen)
	await hush()
	var top := Vector2.INF
	session.select_mass(int(session.plan.masses[0]["id"]))
	await frames(20)
	for handle: Dictionary in builder._handles:
		if handle["kind"] == &"top":
			top = builder.camera.unproject_position(builder._world(handle["at"])) / builder._stretch() + builder.global_position
	print("INFO top handle at %s of %s, bar to %s" % [top, builder.size, (hud._primary.get_parent() as Control).get_global_rect().end.y])
	if top.y < 90.0:
		for i in 8:
			button(Vector2(800, 500), MOUSE_BUTTON_WHEEL_DOWN, true)
			button(Vector2(800, 500), MOUSE_BUTTON_WHEEL_DOWN, false)
			await frames(3)
		await frames(40)
		for handle: Dictionary in builder._handles:
			if handle["kind"] == &"top":
				top = builder.camera.unproject_position(builder._world(handle["at"])) / builder._stretch() + builder.global_position
		print("INFO zoomed out: top handle at %s" % top)
	var floors := int(session.plan.masses[0]["floors"])
	await drag(top, top + Vector2(0, -90))
	check(int(session.plan.masses[0]["floors"]) > floors, "raised by the handle")
	await frames(60)
	print("INFO told %s sounds %s" % [told(), sounds()])
	check(sounds().filter(func(f: String) -> bool: return not f.begins_with("snap") and not f.begins_with("ui_")).size() == 1, "one building sound")
	check(not builder._motion.is_moving() and builder._motion.shown() == 0, "no copy left")
	await shot("stage_live")
	var eye := builder.view_state()
	var lights := light()
	var plan := str(session.plan.to_dict())
	await key(KEY_F9)
	view_panel = get_tree().root.get_node_or_null("PhotoMode")
	check(view_panel != null and view_panel.is_open(), "F9 opens the view")
	for look in ["golden", "night"]:
		await tap("Look_%s" % look)
		await frames(50)
		await shot("stage_%s" % look)
	await key(KEY_F12)
	await frames(30)
	check(pictures().size() == 1, "a picture: %s" % view_panel.get_message())
	await key(KEY_ESCAPE)
	await frames(20)
	var now := light()
	var off := lights.keys().filter(func(k: String) -> bool: return str(now.get(k)) != str(lights[k]))
	check(off.is_empty() and same_view(builder.view_state(), eye) and str(session.plan.to_dict()) == plan and stage.is_live(), "light, camera and design as before %s" % [off])
	# Out under an open night view, to the title.
	await key(KEY_F9)
	await tap("Look_night")
	session.request_action(&"close")
	await frames(120)
	print("INFO now at ", get_tree().current_scene)
	check(stage.is_live() and not stage.is_viewing() and stage.get_host() == null, "nothing of the view is left: look %s, host %s" % [stage.get_look(), stage.get_host()])
	check(not view_panel.is_open(), "the panel is closed")
	await key(KEY_F9)
	await frames(10)
	print("INFO F9 at the title: open %s, says '%s'" % [view_panel.is_open(), view_panel.get_message()])
	await shot("stage_title")
	print("RESULT stage faults %d" % faults)
