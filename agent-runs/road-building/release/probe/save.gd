extends "release_base.gd"
## Release closure: live windowed full-world save and load while people walk, with a road
## drawn by real pointer in the road plan first. Starts from the title screen.

func moving(seconds: float) -> int:
	var found := main.find_children("*", "CrowdRenderer", true, false)
	if found.is_empty():
		return 0
	var crowd: CrowdRenderer = found[0]
	var first := crowd._slots.position.duplicate()
	await get_tree().create_timer(seconds).timeout
	var moved := 0
	for i in mini(first.size(), crowd._slots.high_water):
		moved += int(first[i].distance_to(crowd._slots.position[i]) > 0.5)
	return moved


func run() -> void:
	tag = arg(1, "save")
	get_tree().change_scene_to_file("res://scenes/TitleScreen.tscn")
	await frames(90)
	check(await press_button("Sandbox"), "title: Sandbox by pointer")
	await frames(30)
	var title := get_tree().current_scene as TitleScreen
	if title != null:
		var free_box := title._free
		var free_rect := free_box.get_global_rect()
		await click(Vector2(free_rect.position.x + 12.0, free_rect.position.y + free_rect.size.y * 0.5))
		await frames(10)
		check(not free_box.button_pressed, "Unlimited funds is turned off by pointer")
	check(await press_button("Create sandbox"), "title: Create sandbox by pointer")
	check(await wait_scene("Main.tscn", 900), "the sandbox starts from the title")
	await frames(90)
	await grab()
	EconomyManager.set_balance_cents(900_000_000)
	GameClock.set_speed(0)
	check(not EconomyManager.is_infinite_funds, "the sandbox has a budget")

	# A lived-in district: 24 houses on real lots with streets, a fence, a gate and props.
	await town(24)
	check(lane.registry.get_all().size() == 24, "24 houses stand: %d" % lane.registry.get_all().size())
	await aim(Vector2(0, 100), 25.0, 52.0, 170.0)

	# A street drawn through the road plan with real pointer clicks.
	await aim(Vector2(0, -20), 0.0, 60.0, 160.0)
	check(await open_roads(), "Roads opens in the real HUD")
	check(await tap_type(), "a road type is chosen by pointer")
	await panel("Got it")
	await frames(10)
	check(ToolService.road_plan_active(), "the road plan is open")
	var segments_before := net.get_segment_count()
	var money_before := EconomyManager.get_balance_cents()
	check(await draw_street(Vector2(-50, -20), Vector2(50, -20)), "two pointer clicks draw a street")
	var quote := int(ToolService.road_plan_snapshot().get("cost_cents", 0))
	check(quote > 0, "the plan quotes a price: %d cents" % quote)
	# Wait out the "Community built" toast; it sits over the Apply plan button.
	var stack := hud.get_toast_stack()
	for i in 120:
		if stack.get_cards().is_empty():
			break
		await get_tree().create_timer(0.1).timeout
	check(stack.get_cards().is_empty(), "the community toast has gone before Apply")
	check(await panel("Apply"), "Apply by pointer")
	await frames(30)
	check(net.get_segment_count() > segments_before, "the street is built: %d segments" % net.get_segment_count())
	var paid := money_before - EconomyManager.get_balance_cents()
	print("INFO pay before %d quote %d after %d paid %d" % [money_before, quote, EconomyManager.get_balance_cents(), paid])
	check(paid == quote, "the street costs the quoted cents: quoted %d, paid %d" % [quote, paid])
	# Leave the road plan so the district clock runs again (the plan holds it paused).
	if ToolService.road_plan_active():
		await key(KEY_ESCAPE)
		await frames(15)
	check(not ToolService.road_plan_active(), "the road plan is left after Apply")
	await aim(Vector2(0, 80), 25.0, 52.0, 170.0)
	await frames(20)

	# People under way, then the game menu: Save as new, wait, Load, the row.
	# The clock starts at 00:26, so advance to the afternoon when people walk.
	var people := ServiceLocator.get_service(&"sim") as SimService
	GameClock.set_speed(3)
	GameClock.advance(45.0)
	await frames(20)
	var walking_before := await moving(4.0)
	check(people != null and people.get_agent_count() > 0 and walking_before > 0, "people walk before the save: %d people, %d moving" % [people.get_agent_count() if people != null else -1, walking_before])
	await picture("before")
	EventBus.action_requested.emit(&"open_game_menu", null)
	await frames(10)
	var had := world_state() # the menu holds the clock
	var road_state := str(net.capture_state())
	var ids := lane.registry.get_all().map(func(h: BuildingInstance) -> StringName: return h.id)
	check(await press_button("Save as new"), "the game menu saves a new slot")
	await frames(30)
	check(SaveService.list_slots().size() >= 1, "a save slot exists: %d" % SaveService.list_slots().size())
	GameClock.set_speed(3)
	await get_tree().create_timer(8.0).timeout
	await load_by_menu()
	compare(had, world_state(), "loaded mid-play with people under way")
	check(str(net.capture_state()) == road_state, "the road network is the same after the load")
	check(ids == lane.registry.get_all().map(func(h: BuildingInstance) -> StringName: return h.id), "the same houses are back")
	check(net.get_segment_count() > segments_before, "the new street came back: %d segments" % net.get_segment_count())
	await aim(Vector2(0, 80), 25.0, 52.0, 170.0)
	GameClock.set_speed(3)
	var walking_after := await moving(10.0)
	check(people != null and people.get_agent_count() > 0 and walking_after > 0, "people go on after the load: %d people, %d moving" % [people.get_agent_count() if people != null else -1, walking_after])
	await picture("after")
