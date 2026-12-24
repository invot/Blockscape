extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/round.gd"
## A bench put by the mouse on the lawn, over the lot line and on the sidewalk, then Apply.


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(50_000_000)
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 9, 7), 0, 2, {}]], &"cottage")).id
	open(lot.id)
	await frames(90)
	await view(0.3, 0.75, 26.0, Vector3(4.5, 0, -4))
	var world := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd").place(home().transform, home().blueprint.footprint_centroid())
	for z in range(3, 12):
		var p := world * Vector3(7.0, 0, -z)
		var past := AttachmentRules.past_lot(PackedVector2Array([Vector2(p.x - 0.1, p.z - 0.1), Vector2(p.x + 0.1, p.z - 0.1), Vector2(p.x + 0.1, p.z + 0.1), Vector2(p.x - 0.1, p.z + 0.1)]), lot.polygon)
		var had := session.plan.detail_rows.size()
		session.request_action(&"set_detail_tool", {"item": "bench"})
		var at := at_plan(Vector3(7.0, 0.05, -z))
		move_to(at)
		await frames(10)
		await click(at)
		key(KEY_ESCAPE)
		await frames(10)
		var made := session.plan.detail_rows.size() > had
		var status := BlockLotSite.status(LiveLotQuote.compute(BlockLotSite.request(session, session.blueprint(), lane.registry)))
		print("INFO %d m out, %.2f m past the lot: placed %s, status %s '%s', apply %s" % [z, past, made, status["status"], status["text"], not hud._primary.disabled])
		if past > 1.0:
			await shot("bench")
			if made:
				await press(hud._primary, "Apply")
				await frames(60)
				check((home().blueprint.blocks.get("details", []) as Array).is_empty(), "a bench outside the lot is not applied")
			break
		if made:
			key(KEY_Z, true)
			await frames(15)
	print("RESULT byhand faults %d" % faults)
