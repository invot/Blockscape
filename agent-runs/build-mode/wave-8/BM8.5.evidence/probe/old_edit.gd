extends "plants.gd"
## A house of a Wave 7 save (made by old.gd make) gets its first plant and loses it again, by the
## buttons: price, undo, redo and removal to the cent.

func run() -> void:
	percent = 100
	await start_sandbox(false)
	check(SaveService.load_slot(&"old") == OK, "the old city loads")
	await frames(60)
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	var done := 0
	for one: BuildingInstance in lane.registry.get_all():
		if done == 4:
			break
		var kinds := (one.blueprint.blocks.get("attachments", []) as Array).map(func(r: Dictionary) -> String: return str(r["type"]))
		if not "porch" in kinds:
			continue
		home_id = one.id
		var blocks: Dictionary = home().blueprint.blocks.duplicate(true)
		var money := funds()
		open(one.parcel_id)
		await frames(60)
		check(not session.has_changes(), "%s opens unchanged" % home_id)
		var porch := 0
		for row: Dictionary in session.plan.attachments:
			if str(row["type"]) == "porch":
				porch = int(row["id"])
		session.select_attachment(porch)
		await frames(10)
		var card := await garden(&"climbers")
		await press(card.species_buttons["ivy"], "Ivy")
		var post := GrowthSurfaces.find(session.plan.surfaces(), "post:%d:0" % porch)
		if post.is_empty():
			print("INFO %s has no post tall enough" % home_id)
			key(KEY_ESCAPE)
			await leave()
			continue
		done += 1
		var middle := GrowthSurfaces.at(post, Vector2(0.08, 1.2))
		await view(0.4, 0.15, 8.0, middle)
		await click(at_plan(middle))
		await grown()
		key(KEY_ESCAPE)
		await frames(10)
		if session.plan.climbers.is_empty():
			await shot("e_missed_%s" % home_id)
			check(false, "%s: a click on the post plants" % home_id)
			await leave()
			continue
		await press(hud._primary, "Apply")
		await frames(40)
		await leave()
		var paid := money - funds()
		check(paid == ClimberRules.ROOT_CENTS, "%s: paid %d" % [home_id, paid])
		key(KEY_Z, true)
		await frames(20)
		check(funds() == money and home().blueprint.blocks == blocks, "%s: undone, to the cent" % home_id)
		key(KEY_Z, true, true)
		await frames(20)
		check(funds() == money - paid and home().blueprint.blocks.has("climbers"), "%s: redone" % home_id)
		open(one.parcel_id)
		await frames(60)
		session.select_climber(int(session.plan.climbers[0]["id"]))
		await frames(15)
		await press(hud._climber.remove_button, "Remove")
		await press(hud._primary, "Apply")
		await frames(40)
		await leave()
		var after: Dictionary = home().blueprint.blocks.duplicate(true)
		check(not after.has("climbers") and not after.has("climber_cents") and home().blueprint.calculate_base_cost() == BlockPlan.from_dict(blocks).compile(&"x").calculate_base_cost(), "%s: removed, no trace, the old price" % home_id)
		print("INFO after removing, funds against the start: ", funds() - money)
	check(done > 0, "%d houses tried" % done)
	print("RESULT old_edit faults %d" % faults)
