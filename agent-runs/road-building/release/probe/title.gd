extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Release closure: real pointer click-through on the title screen and the route from
## the title menu into Road Workshop (Scenario list -> Road Workshop -> brief -> Start).


func wheel(at: Vector2, down: bool = true) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
		event.pressed = pressed
		event.position = at
		event.global_position = at
		event.factor = 1.0
		get_tree().root.push_input(event, true)
	await frames(4)


func wait_scene(suffix: String, limit: int = 900) -> bool:
	for i in limit:
		var scene := get_tree().current_scene
		if scene != null and scene.scene_file_path.ends_with(suffix):
			return true
		await get_tree().process_frame
	return false


func run() -> void:
	var tag := arg(1, "title")
	get_tree().change_scene_to_file("res://scenes/TitleScreen.tscn")
	await frames(90)
	var title := get_tree().current_scene as TitleScreen
	check(title != null, "the title screen opens")
	if title == null:
		return
	await drawn(4)
	await shot("%s_menu" % tag)
	print("INFO title size %s window %s" % [title.size, get_tree().root.size])
	check(title.get_button(&"sandbox") != null and title.get_button(&"sandbox").is_visible_in_tree(), "Sandbox button shows")
	check(title.get_button(&"scenario") != null and title.get_button(&"scenario").is_visible_in_tree(), "Scenario button shows")
	check(not title.get_button(&"continue").is_visible_in_tree() and not title.get_button(&"load").is_visible_in_tree(), "fresh title hides Continue and Load")

	# 1. A click on the open backdrop does nothing.
	var far := Vector2(title.size.x * 0.82, title.size.y * 0.55)
	check(not title._menu.get_global_rect().has_point(far), "the backdrop test point is outside the menu")
	await click(far)
	await frames(12)
	check(get_tree().current_scene == title, "a backdrop click keeps the title screen")
	check(title._menu.visible and not title._setup.visible and not title._scenario_panel.visible and not title._save_panel.visible, "a backdrop click opens no panel")

	# 2. A click on the frame of the title menu does nothing.
	await click(title._menu.get_global_rect().position + Vector2(5, 5))
	await frames(12)
	check(get_tree().current_scene == title and title._menu.visible and not title._setup.visible and not title._scenario_panel.visible, "the menu frame swallows the click")

	# 3. Sandbox setup opens once; its frame swallows clicks; Back returns.
	await click(title.get_button(&"sandbox").get_global_rect().get_center())
	await frames(20)
	check(title._setup.visible and not title._menu.visible and get_tree().current_scene == title, "Sandbox opens the setup card")
	await click(title._setup.get_global_rect().position + Vector2(6, 6))
	await frames(12)
	check(title._setup.visible and get_tree().current_scene == title, "the setup frame swallows the click")
	await click(title.get_button(&"back").get_global_rect().get_center())
	await frames(20)
	check(title._menu.visible and not title._setup.visible and not title._scenario_panel.visible, "Back returns to the menu")

	# 4. One click toggles the scenario list exactly once, and a click on its frame does not fall through.
	await click(title.get_button(&"scenario").get_global_rect().get_center())
	await frames(25)
	check(title._scenario_panel.visible and not title._save_panel.visible and not title._setup.visible, "one click opens the scenario list")
	check(get_tree().current_scene == title, "opening the list stays on the title")
	var rows := title._scenario_list.find_children("*", "Button", true, false)
	check(rows.size() >= 10, "the list shows all %d scenarios" % rows.size())
	await click(title._scenario_panel.get_global_rect().position + Vector2(title._scenario_panel.size.x - 6, 6))
	await frames(12)
	check(get_tree().current_scene == title and title._scenario_panel.visible, "the scenario frame swallows the click")
	await shot("%s_scenarios" % tag)
	await click(title.get_button(&"scenario").get_global_rect().get_center())
	await frames(25)
	check(not title._scenario_panel.visible and get_tree().current_scene == title, "a second click closes the list exactly once")

	# 5. Real pointer route: Scenario -> Road Workshop -> brief -> Start.
	await click(title.get_button(&"scenario").get_global_rect().get_center())
	await frames(25)
	rows = title._scenario_list.find_children("*", "Button", true, false)
	var workshop: Button = null
	for raw in rows:
		var b := raw as Button
		if b.text == "Road Workshop":
			workshop = b
			break
	check(workshop != null, "the list names Road Workshop")
	if workshop == null:
		return
	var scroll := title._scenario_panel.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer
	var scroll_rect := scroll.get_global_rect()
	var turns := 0
	while not scroll_rect.has_point(workshop.get_global_rect().get_center()) and turns < 16:
		await wheel(scroll_rect.get_center(), true)
		turns += 1
	check(scroll_rect.has_point(workshop.get_global_rect().get_center()), "the Road Workshop row scrolls into view (%d wheel steps)" % turns)
	await shot("%s_scenarios_scrolled" % tag)
	await click(workshop.get_global_rect().get_center())
	check(await wait_scene("Main.tscn"), "one click on Road Workshop starts Main")
	await frames(120)
	main = get_tree().current_scene as Control
	await drawn(3)
	var scenario_hud := (main.find_children("*", "ScenarioHud", true, false)[0] as ScenarioHud) if not main.find_children("*", "ScenarioHud", true, false).is_empty() else null
	check(scenario_hud != null, "the scenario HUD is mounted")
	for i in 240:
		if scenario_hud != null and scenario_hud.is_brief_open():
			break
		await get_tree().process_frame
	check(scenario_hud != null and scenario_hud.is_brief_open(), "the Road Workshop brief opens")
	check(scenario_hud != null and scenario_hud.get_brief_title().contains("Road Workshop"), "the brief names Road Workshop")
	var service := ServiceLocator.get_service(&"scenarios") as ScenarioService
	check(service != null and service.get_active_def() != null and service.get_active_def().id == &"road_workshop", "Road Workshop is the active scenario")
	check(GameState.scenario_id == &"road_workshop", "GameState names Road Workshop")
	check(EconomyManager.get_balance_cents() == 60_000_000, "the workshop starts with its 60,000,000 cent budget")
	await shot("%s_brief" % tag)
	var start_button := scenario_hud.get_start_button()
	check(start_button != null and start_button.is_visible_in_tree(), "the brief has a Start button")
	if start_button != null:
		await click(start_button.get_global_rect().get_center())
		await frames(40)
		check(not scenario_hud.is_brief_open(), "Start closes the brief")
		check(get_tree().current_scene == main and GameState.scenario_id == &"road_workshop", "Start stays in Road Workshop once")
		check(RoadService.get_network().get_segment_count() >= 1, "the workshop has its starting roads: %d" % RoadService.get_network().get_segment_count())
		check(not ToolService.road_plan_active() and ToolService.get_active_tool() == null, "the title click leaves no road plan or tool armed")
		await drawn(3)
		await shot("%s_workshop" % tag)
