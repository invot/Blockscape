extends "base.gd"
## How gentle a slope already covers a porch or deck floor with lawn. Args: 100, fall.

func run() -> void:
	percent = 100
	await start_sandbox(true)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var fall := float(arg(2, "0.02"))
	var lot := lots()[2]
	slope(fall, lot)
	await frames(60)
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	for side in [0, 2]:
		await view(0.45 if side == 0 else PI + 0.45, 0.3, 20.0, Vector3(5, 1.2, 0 if side == 0 else 7))
		for preset: StringName in [&"porch_open", &"porch_covered", &"porch_wrap", &"deck_patio", &"deck_raised", &"deck_stepped"]:
			var start := session.plan.to_dict()
			session.request_action(&"set_attachment_tool", {"preset": preset})
			await frames(3)
			await click(at_plan(Vector3(5.4, 1.5, 0 if side == 0 else 7)))
			await frames(12)
			var id := session.selected_attachment
			var shape: Dictionary = session.plan.platform(id)
			if shape.is_empty():
				print("BURY %.2f side %d %s not placed" % [fall, side, preset])
				key(KEY_ESCAPE)
				continue
			var under := 0
			var all := 0
			for piece in BlockPlan.PlatformLayout.pieces(shape):
				var rect: Rect2 = piece["rect"]
				for i in 12:
					for k in 12:
						all += 1
						var over := BlockPlan.PlatformLayout.ground_at(session.plan, rect.position + rect.size * Vector2(i + 0.5, k + 0.5) / 12.0) - BlockPlan.PlatformLayout.tier_y(shape, piece["tier"])
						under += 1 if over > 0.0 else 0
			print("BURY %.2f side %d dir %d %s covered %d %% cents %d %s" % [fall, side, shape["dir"], preset, 100 * under / all, shape["cents"], issues_of(id)])
			if preset in [&"porch_open", &"deck_raised"]:
				session.select_attachment(0)
				await frames(20)
				await shot("b_%s_%d_%s" % [arg(2), side, preset])
			for i in 6:
				if session.plan.to_dict() == start:
					break
				key(KEY_Z, true)
				await frames(4)
	print("RESULT burial faults %d" % faults)
