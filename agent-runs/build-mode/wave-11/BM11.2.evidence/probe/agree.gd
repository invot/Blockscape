extends "stage.gd"
## agree.gd: does the readout of a held move say the same as Apply once it is let go?


func run() -> void:
	percent = 100
	await start_sandbox(true)
	quiet_window()
	await add_community(Rect2(-120, 40, 240, 140), Vector2(20, 30))
	var spots := lots()
	var same := 0
	var early := []
	var late := []
	for n in 3:
		await open_home(styled([[Rect2(0, 0, 10, 8), 0, 2, {}]]), spots)
		for axis in 2:
			for i in range(-16, 17):
				var by := Vector2.ZERO
				by[axis] = i * 0.5
				if i == 0:
					continue
				var why := []
				var trial := session.trial_move([1] as Array[int], by, false, why)
				if trial == null:
					continue
				builder._show_trial(trial)
				var held: bool = builder._trial_past > AttachmentRules.LOT_TOLERANCE_M
				var past := builder._trial_past
				session.commit_trial(trial)
				await frames(4)
				var text := str(session.site_status.get("text", ""))
				var refused := text.contains("whole design must fit")
				if held == refused:
					same += 1
				elif held:
					early.append("%s %.2f '%s'" % [by, past, text])
				else:
					late.append("%s %.2f '%s'" % [by, past, text])
				session.request_action(&"undo")
				await frames(2)
		await leave()
	print("RESULT same %d, only held %s, only let go %s" % [same, early, late])
