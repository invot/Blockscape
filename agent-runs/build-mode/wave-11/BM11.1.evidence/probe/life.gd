extends "play.gd"
## People under way, then the game menu: Save as new, Load, the row. The world is the same and people go on.
## life.gd <tag> [seconds]

func people() -> SimService:
	return ServiceLocator.get_service(&"sim") as SimService


func moving(seconds: float) -> int:
	var crowd: CrowdRenderer = main.find_children("*", "CrowdRenderer", true, false)[0]
	var first := crowd._slots.position.duplicate()
	await get_tree().create_timer(seconds).timeout
	var moved := 0
	for i in mini(first.size(), crowd._slots.high_water):
		moved += int(first[i].distance_to(crowd._slots.position[i]) > 0.5)
	return moved


func run() -> void:
	await begin()
	await town(24)
	await aim(Vector2(0, 110), 25.0, 48.0, 120.0)
	GameClock.set_speed(3)
	await get_tree().create_timer(float(arg(2, "45"))).timeout
	print("INFO people %d, walking %d, population %d" % [people().get_agent_count(), await moving(4.0), GameState.population])
	await picture("life_before")
	var had := world_state()
	var ids := lane.registry.get_all().map(func(h: BuildingInstance) -> StringName: return h.id)
	EventBus.action_requested.emit(&"open_game_menu", null)
	await frames(10)
	had = world_state() # the menu holds the clock
	check(await press_button("Save as new"), "the menu saves")
	await frames(30)
	GameClock.set_speed(3)
	await get_tree().create_timer(6.0).timeout
	await load_by_menu()
	compare(had, world_state(), "loaded with people under way")
	check(ids == lane.registry.get_all().map(func(h: BuildingInstance) -> StringName: return h.id), "the same houses")
	await aim(Vector2(0, 110), 25.0, 48.0, 120.0)
	GameClock.set_speed(3)
	var walking := await moving(12.0)
	check(people().get_agent_count() > 0 and walking > 0, "people go on: %d people, %d walking" % [people().get_agent_count(), walking])
	await picture("life_after")
