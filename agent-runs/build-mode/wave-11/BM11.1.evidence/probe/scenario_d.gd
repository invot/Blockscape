extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/real.gd"
## Shops as wide as their lots, the clock running: nothing stands where people walk, entrances and ids are
## the same after a save and a load in the middle of it, and people go on.


func doors() -> Dictionary:
	var out := {}
	for home in lane.registry.get_all():
		out[home.id] = str(PathDoors.of(home))
	return out


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(2_000_000_000)
	camera = main.get_node("%RTSCamera3D")
	await add_community(Rect2(-120, 40, 240, 140), Vector2(12, 28))
	var shops: Array = []
	for lot in lots().slice(0, 34):
		var n := shops.size()
		var house: BuildingInstance = null
		for wide: float in [snappedf(ZoneGeom.bounds(lot.get_polygon()).size.x, 0.1), 11.0, 10.0]:
			if house == null:
				house = build_on(lot, styled([&"commercial", wide, 9.0, 2, &"commercial", "cafe" if n % 3 == 0 else "shop"] if n % 4 != 3 else [&"urban", wide, 9.0, 3, &"residential", ""]))
				if house != null and n < 3:
					print("INFO shop %d is %.1f m wide" % [n, wide])
		if house != null:
			shops.append([house, lot])
	await frames(200)
	await settled()
	var bad := audit("shops as wide as they may be")
	check(shops.size() > 20 and bad == 0, "%d shops, %d kinds of item in the way" % [shops.size(), bad])
	GameClock.set_speed(3)
	await get_tree().create_timer(float(arg(1, "30"))).timeout
	var sim: SimService = ServiceLocator.get_service(&"sim")
	print("INFO people ", sim.get_agent_count())
	await see("d_street", shops[3][0], shops[3][1])
	var had := doors()
	check(SaveService.save_slot(&"d") == OK and SaveService.load_slot(&"d") == OK, "saved and loaded with people under way")
	await frames(60)
	check(doors() == had, "ids and entrances the same (%d)" % had.size())
	GameClock.set_speed(3)
	var crowd: CrowdRenderer = main.find_children("*", "CrowdRenderer", true, false)[0]
	await get_tree().create_timer(2.0).timeout
	var first := crowd._slots.position.duplicate()
	await get_tree().create_timer(10.0).timeout
	var walking := 0
	for i in mini(first.size(), crowd._slots.high_water):
		walking += int(first[i].distance_to(crowd._slots.position[i]) > 0.5)
	sim = ServiceLocator.get_service(&"sim")
	check(walking > 0, "people go on: %d, walking %d" % [sim.get_agent_count(), walking])
	print("RESULT scenario_d faults %d" % faults)
