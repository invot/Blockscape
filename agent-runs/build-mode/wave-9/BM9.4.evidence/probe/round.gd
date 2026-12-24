extends "res://agent-runs/build-mode/wave-9/BM9.1.evidence/probe/personal.gd"
## The wave's round trip with the HUD's buttons, on a building that stands. Money to the cent.
## round.gd <UI scale>


func names(states: Array) -> Array:
	return session.plan.details().filter(func(e: Dictionary) -> bool: return e["state"] in states).map(func(e: Dictionary) -> String: return "%s %s" % [e["id"], e["item"]])


func price() -> int:
	return session.plan.compile(&"p").calculate_base_cost()


func inside() -> Array:
	# Items inside each other.
	var out := []
	var all := session.plan.details()
	for i in all.size():
		for j in range(i + 1, all.size()):
			for a: AABB in all[i].get("boxes", []):
				for b: AABB in all[j].get("boxes", []):
					if a.grow(-0.02).intersects(b.grow(-0.02)):
						out.append("%s in %s" % [all[i]["item"], all[j]["item"]])
	return out


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	EconomyManager.set_balance_cents(50_000_000)
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 9, 7), 0, 2, {}]], &"cottage")).id
	var bare: int = home().blueprint.calculate_base_cost()
	open(lot.id)
	await frames(90)
	check(session.plan.details().is_empty(), "an undecorated house has no details")
	await view(0.45, 0.32, 17.0, Vector3(4.5, 1.8, 0))
	var card: Control = hud._decor_card
	await press(hud._decor_button, "Decor")
	await press(card.tab_buttons[&"building"], "This building")
	await press(card.automatic, "Automatic details")
	await frames(30)
	check(session.plan.details().size() > 5, "switched on: %d details" % session.plan.details().size())
	check(price() == bare, "automatic details are free")
	var slide: Rect2 = card.density.get_global_rect()
	await seen(card.density)
	slide = card.density.get_global_rect()
	var few := session.plan.details().size()
	await click(slide.position + Vector2(slide.size.x * 0.97, slide.size.y * 0.5))
	await frames(20)
	check(session.plan.details().size() > few, "the slider: %d to %d" % [few, session.plan.details().size()])
	print("INFO inside each other ", inside())
	await shot("r1_on_%d" % percent)

	# One automatic item locked, one detached, one removed, by the card's buttons.
	var detail: Control = hud._detail_card
	var locked := pick_auto(["window_box"])
	session.select_detail(locked["id"])
	await frames(10)
	await press(detail.buttons["lock"], "Lock")
	var pot := pick_auto(["pot_round", "planter_box"])
	session.select_detail(pot["id"])
	await frames(10)
	await press(detail.buttons["detach"], "Detach")
	var gone := pick_auto(["light_lantern", "hanging_basket"])
	session.select_detail(gone["id"])
	await frames(10)
	await press(detail.buttons["remove"], "Remove")
	check(price() == bare, "none of the three costs anything")
	print("INFO kept %s removed %s" % [names(["locked", "detached"]), DetailRules.slot_key(gone["slot"])])

	# A chair bought and copied.
	session.select_detail(0)
	if not card.visible:
		await press(hud._decor_button, "Decor again")
	await press(card.tab_buttons[&"items"], "Items")
	await press(card.tiles["all:chair_bistro"], "Bistro chair")
	await press(card.add_button, "Place it for me")
	key(KEY_ESCAPE)
	await frames(10)
	var chairs := func() -> Array: return session.plan.detail_rows.filter(func(r: Dictionary) -> bool: return r["state"] == "placed")
	check(chairs.call().size() == 1, "a chair bought")
	var each := int(chairs.call()[0]["cents"])
	check(price() == bare + each, "it costs its %d cents" % each)
	session.select_detail(int(chairs.call()[0]["id"]))
	await frames(10)
	await press(detail.buttons["duplicate"], "Copy")
	check(chairs.call().size() == 2 and price() == bare + 2 * each, "two chairs, twice the price")
	var mine: Array = session.plan.detail_rows.duplicate(true)
	await shot("r2_mine_%d" % percent)

	# Shuffle by its key, twice.
	session.select_detail(0)
	for i in 2:
		session.select_mass(0)
		key(KEY_X)
		await frames(30)
	check(session.plan.detail_rows == mine, "shuffled twice, the rows are as they were")

	# Another roof and a section beside it, the player's own things stay.
	var cents := funds()
	var said := int(BlockLotSite.status(LiveLotQuote.compute(BlockLotSite.request(session, session.blueprint(), lane.registry)))["charge_cents"])
	await press(hud._primary, "Apply changes")
	await frames(60)
	check(cents - funds() == said, "charged what the quote says: %d and %d" % [cents - funds(), said])
	check(home().blueprint.blocks.has(DetailRules.KEY) and home().blueprint.blocks.has(DetailRules.KEY_RULES) and home().blueprint.blocks.has(DetailRules.KEY_CENTS), "saved under the contract's keys")
	var strange := home().blueprint.blocks.keys().filter(func(k: Variant) -> bool: return str(k).contains("deco") and str(k) != "decor")
	check(strange.is_empty() and not var_to_str(home().blueprint.blocks).contains("deco:"), "no other keys %s" % [strange])
	check(home().blueprint.blocks[DetailRules.KEY].size() == mine.size(), "only the player's %d rows are saved" % mine.size())
	var built: Dictionary = home().blueprint.blocks.duplicate(true)
	await leave()
	key(KEY_Z, true)
	await frames(30)
	check(funds() == cents, "Ctrl+Z in the city gives it all back")
	key(KEY_Z, true, true)
	await frames(30)
	check(cents - funds() == said and home().blueprint.blocks == built, "Ctrl+Shift+Z: the same again")

	# Saved in My designs, built twice elsewhere, one changed.
	open(lot.id)
	await frames(60)
	session.select_mass(0)
	for b: Button in hud.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text == "Save":
			await press(b, "Save")
			break
	await frames(60)
	await shot("r3_saved_%d" % percent)
	var kept: Array = BlueprintLibrary.list_user().filter(func(b: BuildingBlueprint) -> bool: return not (b.blocks.get(DetailRules.KEY, []) as Array).is_empty())
	check(kept.size() == 1, "one design in My designs with its details")
	await leave()
	if kept.size() == 1:
		var made: Array[BuildingInstance] = []
		for n in [6, 9]:
			var copy := build_on(lots()[n], BlockPlan.from_dict(kept[0].blocks.duplicate(true)))
			check(copy != null, "built from it")
			made.append(copy)
		check(made[0].blueprint.blocks[DetailRules.KEY] == made[1].blueprint.blocks[DetailRules.KEY], "both with the player's rows")
		var other: Dictionary = made[1].blueprint.blocks.duplicate(true)
		var first := home_id
		home_id = made[0].id
		open(made[0].parcel_id)
		await frames(60)
		session.select_detail(int((made[0].blueprint.blocks[DetailRules.KEY] as Array).filter(func(r: Dictionary) -> bool: return r["state"] == "placed")[0]["id"]))
		await frames(10)
		var had := funds()
		await press(hud._detail_card.buttons["remove"], "Remove a chair of the first")
		await press(hud._primary, "Apply")
		await frames(60)
		print("INFO taking a bought chair away gives back %d of %d" % [funds() - had, each])
		await leave()
		check(made[1].blueprint.blocks == other and home().blueprint.blocks[DetailRules.KEY].size() == mine.size() - 1, "the other copy is as it was")
		home_id = first
		check(home().blueprint.blocks == built, "and so is the original")

	# An item this build doesn't have.
	var strangers: BuildingBlueprint = home().blueprint.duplicate(true) if home().blueprint is Resource else home().blueprint
	var blocks: Dictionary = built.duplicate(true)
	for row: Dictionary in blocks[DetailRules.KEY]:
		if row["state"] == "placed":
			row["item"] = "gnome_of_next_year"
			break
	var plan := BlockPlan.from_dict(blocks)
	var there := build_on(lots()[12], plan)
	check(there != null, "a design with an unknown item can be built")
	if there != null:
		check(there.blueprint.calculate_base_cost() == home().blueprint.calculate_base_cost(), "at its saved price")
		home_id = there.id
		open(there.parcel_id)
		await frames(60)
		check(session.plan.details().filter(func(e: Dictionary) -> bool: return str(e["status"]) == "missing").size() == 1, "it is listed as missing")
		await press(hud._decor_button, "Decor")
		await press(hud._decor_card.tab_buttons[&"building"], "This building")
		await shot("r4_missing_%d" % percent)
		session.request_action(&"choose", {"field": &"wall", "value": "bm_lap_sky", "scope": &"building"})
		await frames(20)
		check(not hud._primary.disabled, "Apply is not blocked")
		await press(hud._primary, "Apply")
		await frames(60)
		check(var_to_str(home().blueprint.blocks).contains("gnome_of_next_year") and str(home().blueprint.blocks).contains("bm_lap_sky"), "repainted, the row kept")
		await leave()

	# The library in another order.
	var before := []
	for i in 6:
		before.append(_said(i))
	var catalogue := BlockSession.Details.Catalog
	var turned := {}
	var ids: Array = catalogue.by_id().keys()
	ids.reverse()
	for id: String in ids:
		turned[id] = catalogue.by_id()[id]
	catalogue._items = turned
	var after := []
	for i in 6:
		after.append(_said(i))
	check(before == after and str(before[0]).length() > 200, "the same details whatever the order of the library")
	print("RESULT round %d faults %d" % [percent, faults])


func _said(i: int) -> String:
	var plan := styled([[Rect2(0, 0, 9 + i, 7), 0, 2, {}]], [&"cottage", &"commercial", &"victorian", &"civic", &"industrial", &"suburban"][i])
	plan.use_tag = [&"residential", &"commercial", &"residential", &"civic", &"industrial", &"residential"][i]
	plan.set_detail_rules(DetailRules.rules(1.0))
	var lines := plan.details().map(func(e: Dictionary) -> String: return "%s %s %s" % [e["id"], e["item"], e["parts"]])
	lines.sort()
	return "\n".join(lines)
