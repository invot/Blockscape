extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
## 100 mixed steps in the block builder by keys, buttons and the mouse; all the way back and forward by
## Ctrl+Z and Ctrl+Shift+Z, equal at every step; Apply, save, load, open again and edit. builder100.gd <seed>


func run() -> void:
	percent = 100
	var rng := RandomNumberGenerator.new()
	rng.seed = int(arg(1, "11"))
	await start_sandbox(false)
	EconomyManager.set_balance_cents(900_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(90)
	await view(0.5, 0.7, 34.0, Vector3(5, 1.5, 3))
	session.select_mass(1)
	await frames(10)
	var seen: Array[Dictionary] = [session.plan.to_dict()]
	var kinds := {}
	for i in 600:
		if seen.size() > 100:
			break
		if session.selected_mass().is_empty():
			session.select_mass(int(session.plan.masses[0]["id"]))
			await frames(4)
		var what: String = ["paint", "roof", "storeys", "shuffle", "pull", "copy", "delete"][rng.randi_range(0, 6)]
		match what:
			"paint":
				key(KEY_1 + rng.randi_range(0, 8))
			"roof":
				key(KEY_R)
			"storeys":
				if int(session.selected_mass()["floors"]) < 4 or rng.randf() < 0.5:
					await click((hud._storeys.get_child(rng.randi_range(1, 2)) as Control).get_global_rect().get_center())
			"shuffle":
				key(KEY_X)
			"pull":
				var side := rng.randi_range(0, 3)
				var from := handle_at(builder, side)
				if from.x > 0:
					await drag(from, from + (from - handle_at(builder, (side + 2) % 4)).normalized() * rng.randf_range(-25.0, 25.0))
			"copy":
				if session.plan.masses.size() < 3:
					key(KEY_D, true)
			"delete":
				if session.plan.masses.size() > 1:
					key(KEY_DELETE)
		await frames(4)
		if session.plan.to_dict() != seen[-1]:
			seen.append(session.plan.to_dict())
			kinds[what] = int(kinds.get(what, 0)) + 1
	print("INFO steps ", kinds)
	check(seen.size() == 101 and kinds.size() >= 6, "100 mixed steps (%d)" % (seen.size() - 1))
	await shot("b_100")
	var wrong := 0
	for at in range(seen.size() - 2, -1, -1):
		key(KEY_Z, true)
		await frames(3)
		wrong += int(session.plan.to_dict() != seen[at])
	check(wrong == 0, "back: %d plans differ" % wrong)
	wrong = 0
	for at in range(1, seen.size()):
		key(KEY_Z, true, true)
		await frames(3)
		wrong += int(session.plan.to_dict() != seen[at])
	check(wrong == 0, "forward: %d plans differ" % wrong)
	var taken := 0
	await frames(60)
	while not str(LiveLotQuote.compute(BlockLotSite.request(session, session.blueprint(), lane.registry)).get("reason", "")).is_empty() and taken < 100:
		if taken % 20 == 0:
			print("INFO does not fit: ", LiveLotQuote.compute(BlockLotSite.request(session, session.blueprint(), lane.registry)).get("reason"), " ", session.plan.masses.map(func(m: Dictionary) -> Array: return [m["x"], m["z"], m["w"], m["d"], m["floors"]]))
		key(KEY_Z, true)
		await frames(20)
		taken += 1
	print("INFO %d steps back until it fits the lot; the builder says %s" % [taken, session.site_status])
	# From what fits on: a colour and a storey, so that there is something to apply.
	session.select_mass(int(session.plan.masses[0]["id"]))
	key(KEY_5)
	await frames(6)
	await click((hud._storeys.get_child(2) as Control).get_global_rect().get_center())
	await frames(60)
	var cents := funds()
	for i in 2:
		if hud._primary.is_visible_in_tree() and funds() == cents:
			await press(hud._primary, "Apply")
			await frames(60)
	var made := home().blueprint.blocks.duplicate(true)
	check(funds() != cents, "applied, paid %d" % (cents - funds()))
	await leave()
	check(SaveService.save_slot(&"b") == OK and SaveService.load_slot(&"b") == OK, "saved and loaded")
	await frames(90)
	check(home().blueprint.blocks == made, "the same after loading")
	open(home().parcel_id)
	await frames(90)
	session.select_mass(int(session.plan.masses[0]["id"]))
	var before := session.plan.to_dict()
	key(KEY_R)
	await frames(10)
	check(session.plan.to_dict() != before, "it can be edited again")
	print("RESULT builder100 faults %d" % faults)
