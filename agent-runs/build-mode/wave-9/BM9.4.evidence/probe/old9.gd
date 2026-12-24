extends "res://agent-runs/build-mode/wave-9/BM9.1.evidence/probe/personal.gd"
## A Wave 9 city and design saved before BM9.1's repair, opened now. old9.gd <slot or "design">


func run() -> void:
	percent = 100
	await start_sandbox(false)
	if arg(1) == "design":
		await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
		var made: BuildingBlueprint = BlueprintLibrary.list_user()[0]
		var raw := made.blocks.duplicate(true)
		var plan := BlockPlan.from_blueprint(made)
		check(plan.to_dict().get("details") == raw["details"] and plan.to_dict().get("detail_rules") == raw["detail_rules"], "rows and rules read and written unchanged")
		check(plan.compile(&"x").calculate_base_cost() == made.calculate_base_cost(), "same price")
		var house := build_on(lots()[2], plan)
		check(house != null and house.blueprint.blocks["details"] == raw["details"], "built with the same rows")
		print("INFO rows ", lane.registry._details.get_details(house.id).filter(func(e: Dictionary) -> bool: return not e["id"] is String).map(func(e: Dictionary) -> String: return "%s %s %s" % [e["item"], e["state"], e["status"]]))
		print("RESULT old9 faults %d" % faults)
		return
	check(SaveService.load_slot(StringName(arg(1))) == OK, "loaded")
	await frames(60)
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	while lane.registry._details.is_processing():
		await frames(5)
	var money := EconomyManager.get_balance_cents()
	var was := {}
	var free := 0
	var own := {}
	for house: BuildingInstance in lane.registry.get_all():
		was[house.id] = house.blueprint.blocks.duplicate(true)
		if was.size() <= 60:
			var again := BlockPlan.from_dict(house.blueprint.blocks).compile(house.blueprint.id)
			again.name = house.blueprint.name
			var quote := LiveLotQuote.compute({"kind": &"revision", "building_id": house.id, "blueprint": again, "registry": lane.registry, "terrain": TerrainService})
			if int(quote.get("charge_cents", 0)) != 0 or again.calculate_base_cost() != house.blueprint.calculate_base_cost():
				print("INFO not free: %s charge %s price %d now %d plan same %s" % [house.id, quote.get("charge_cents"), house.blueprint.calculate_base_cost(), again.calculate_base_cost(), again.blocks == house.blueprint.blocks])
				if free == was.size() - 1 or was.size() < 4:
					for k: Variant in again.blocks:
						if again.blocks[k] != house.blueprint.blocks.get(k):
							print("INFO not free, %s: %s | now %s" % [k, str(house.blueprint.blocks.get(k)).left(900), str(again.blocks[k]).left(900)])
			free += int(int(quote.get("charge_cents", 0)) == 0 and again.calculate_base_cost() == house.blueprint.calculate_base_cost())
		if not (house.blueprint.blocks.get("details", []) as Array).is_empty():
			home_id = house.id
			for e: Dictionary in lane.registry._details.get_details(house.id):
				if not e["id"] is String:
					own["%s %s" % [e["id"], e["item"]]] = "%s %s %s" % [e["state"], e["status"], (e["box"] as AABB).position]
	print("INFO %d houses, %d pieces, balance %d, own %s" % [was.size(), lane.registry._details.count(), money, own])
	check(free == mini(was.size(), 60), "%d cost nothing to open and apply again" % free)
	check(SaveService.save_slot(&"again") == OK and SaveService.load_slot(&"again") == OK, "saved and loaded")
	await frames(60)
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	check(EconomyManager.get_balance_cents() == money, "the same balance")
	check(lane.registry.get_all().all(func(h: BuildingInstance) -> bool: return h.blueprint.blocks == was[h.id]), "the same plans")
	if home() != null:
		await far_look(home().transform.origin + Vector3(0, 1.5, 0), 0.45 + PI * 0.5, 16.0, 5.0)
		await shot("old9")
	print("RESULT old9 faults %d" % faults)
