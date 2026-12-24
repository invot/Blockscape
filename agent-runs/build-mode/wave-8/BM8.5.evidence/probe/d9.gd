extends "plants.gd"
## D9: a saved design with a planted porch opened from the shelf on another lot, by the buttons:
## does it open inside the lot, and can it be built as it is? Args: 100, porch depth in metres.


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	var free := lots()
	var lot := free[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	var porch := session.selected_attachment
	session.request_action(&"set_attachment", {"values": {"cover": "pergola", "depth_m": float(arg(2, "2.4"))}})
	session.request_action(&"add_climber", {"species": "wisteria"})
	await grown()
	print("INFO on its own lot: ", session.site_status, " depth ", session.plan.platform(porch)["depth"], " plants ", spots())
	var design_was := session.plan.to_dict()
	await press_text("Save")
	await frames(40)
	check(BlueprintLibrary.list_user().size() == 1, "saved as a design")
	await leave()
	for n: int in [4, 7]:
		var goal := free[n]
		builder = lane.open_builder(null, goal.id)
		session = builder.session
		hud = BlockBuilderHud.find_registered()
		front = builder.yaw - 0.6
		await frames(40)
		await press_text("Templates")
		await frames(60)
		for b: Button in hud._shelf_list.find_children("*", "Button", true, false):
			if b.text.begins_with("Gate house"):
				await seen(b)
				await click(b.get_global_rect().get_center())
				break
		await frames(60)
		await grown()
		await view(0.5, 0.6, 30.0, Vector3(5, 1.0, 1))
		await shot("d9_%d" % n)
		var status := session.site_status
		print("INFO lot %d: %s, on screen %s, button '%s' disabled %s" % [n, status, on_screen(["lot line", "street"]), hud._primary.text, hud._primary.disabled])
		check(session.plan.attachments.size() == 1 and spots().size() == 1 and spots()[0][3] == ClimberRules.OK, "it opens with porch and plant")
		check(status.get("status") == &"ok", "lot %d: inside the lot as it opens" % n)
		var ids := lane.registry.get_all().size()
		var money := funds()
		for i in 2:
			if lane.registry.get_all().size() == ids and not hud._primary.disabled:
				await click(hud._primary.get_global_rect().get_center())
				await frames(40)
		check(lane.registry.get_all().size() == ids + 1, "lot %d: built as it is" % n)
		await leave()
		if lane.registry.get_all().size() == ids + 1:
			var made := lane.registry.get_all()[-1]
			await grown()
			clean("in the city", town(made.id)[0])
			var paid := money - funds()
			key(KEY_Z, true)
			await frames(20)
			check(funds() == money and lane.registry.get_all().size() == ids, "undone, %d back" % paid)
	print("RESULT d9 faults %d" % faults)
