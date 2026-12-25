extends "res://agent-runs/build-mode/wave-2/BM2.1.evidence/gate.gd"
## A first building from the title screen by mouse and keys alone: box, storeys, roof, colour, undo, the
## finished look, saved; back at the title a scenario starts, by its button. Then the night look over lots.


func title_button(text: String) -> void:
	check(await press_button(text), "title: %s" % text)
	await frames(50)


func run() -> void:
	get_tree().change_scene_to_file("res://scenes/TitleScreen.tscn")
	await frames(60)
	await title_button("Build")
	main = get_tree().current_scene
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	var builder := lane.get_builder()
	var session := builder.session
	var hud := BlockBuilderHud.find_registered()
	check(builder.is_open() and session.standalone, "the builder opens from the title")
	await shot("a_1_open")
	print("INFO starts with parts ", session.plan.masses.map(func(m: Dictionary) -> Array: return [m["w"], m["d"], m["floors"], m["roof"]]))
	# A single box: the starter part goes, a box is drawn.
	await view_at(builder, 0.6, 0.6, 30.0, builder._world(Vector3(4, 1, 3)))
	await click(seen(builder, Vector3(4, 1.5, 0.0)))
	await key(KEY_B)
	var had := session.plan.masses.size()
	var edge := session.plan.bounds()
	await drag(seen(builder, Vector3(edge.end.x + 2.0, 0, edge.position.y)), seen(builder, Vector3(edge.end.x + 9.0, 0, edge.position.y + 7.0)))
	print("INFO hint '%s' parts %d" % [hud._hint.text, session.plan.masses.size()])
	check(session.plan.masses.size() == had + 1, "a box by one drag")
	await key(KEY_V)
	var box: Dictionary = session.selected_mass()
	check(not box.is_empty(), "the new box is selected")
	var plus: Button = hud._storeys.get_child(2)
	var floors := int(box.get("floors", 0))
	await click(plus.get_global_rect().get_center())
	check(int(session.selected_mass().get("floors", 0)) == floors + 1, "a storey more by click")
	var roof := str(session.selected_mass()["roof"])
	await key(KEY_R)
	check(str(session.selected_mass()["roof"]) != roof, "another roof by R")
	var paint := str(session.selected_mass().get("paint", ""))
	await key(KEY_4)
	check(str(session.selected_mass().get("paint", "")) != paint, "a colour by a number key")
	var made := session.plan.to_dict()
	await key(KEY_Z, true)
	check(session.plan.to_dict() != made, "undo")
	await key(KEY_Y, true)
	check(session.plan.to_dict() == made, "redo")
	await shot("a_2_box")
	await get_tree().create_timer(1.5).timeout
	await shot("a_3_finished")
	await key(KEY_S, true)
	await frames(10)
	check(session.saved_state() == &"saved", "saved with Ctrl+S")
	for i in 5:
		if get_tree().current_scene != null and get_tree().current_scene.scene_file_path.ends_with("TitleScreen.tscn"):
			break
		await key(KEY_ESCAPE)
		await frames(30)
	check(get_tree().current_scene.scene_file_path.ends_with("TitleScreen.tscn"), "Esc leads back to the title")
	await title_button("Scenario")
	await shot("a_4_scenarios")
	await first_scenario()
	await frames(120)
	main = get_tree().current_scene
	check(main.scene_file_path.ends_with("Main.tscn"), "the scenario starts")
	await shot("a_5_scenario")
	check(await press_button("Start"), "its brief closes by Start")
	await frames(30)
	var stage: Object = ServiceLocator.get_service(&"presentation")
	stage.call("show_look", &"night", true)
	await frames(60)
	await shot("a_6_night")


func first_scenario() -> void:
	var list: Node = get_tree().root.find_children("ScenarioList", "", true, false)[0]
	var one: Button = list.find_children("*", "Button", true, false)[0]
	print("INFO scenario ", one.text)
	await click(one.get_global_rect().get_center())
