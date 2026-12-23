extends "gate.gd"
## The eraser pulled fast against slow over the same way: round corners, over gates and doorways,
## on a slope, with other things beside. fast.gd

func run() -> void:
	await setup(Rect2())
	_slope(0.05)
	await frames(60)
	for scene in ["corner", "gates", "crossing fences", "through a path", "all things"]:
		CommandStack.clear()
		var line := PackedVector2Array([Vector2(-14, 4), Vector2(0, -6), Vector2(13, 5)])
		CommandStack.commit(fences.build_fence(&"picket", 1.0, line))
		var id: StringName = fences.get_fences()[-1]["id"]
		CommandStack.commit(fences.build_fence(&"iron", 1.2, PackedVector2Array([Vector2(-14, 9), Vector2(0, 0.5), Vector2(13, 10)]))) # stays
		var other: StringName = fences.get_fences()[-1]["id"]
		if scene == "gates":
			CommandStack.commit(fences.place_gate(id, 6.0, &"gate", 1.2))
			CommandStack.commit(fences.place_gate(id, 24.0, &"arch", 1.4))
			CommandStack.commit(fences.erase_span(FenceHandle.make(fences, id, 20.0)))
		if scene == "crossing fences":
			CommandStack.commit(fences.build_fence(&"stone_wall", 0.9, PackedVector2Array([Vector2(6, -8), Vector2(6, 3)])))
		if scene == "through a path" or scene == "all things":
			var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([Vector2(-7, -8), Vector2(-7, 14)]), "width": 1.4, "curved": false, "surface": &"brick", "edge": &""})
			CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(network, plan)))
		await calm()
		print("INFO %s: gates %s" % [scene, fences.get_links(id).map(func(r: Dictionary) -> String: return "%s %s" % [r["state"], r["kind"]])])
		await aim(Vector2(0, 0), 0.0, 60.0, 34.0)
		var before := world()
		var count := CommandStack.get_undo_count()
		var slow: Dictionary = {}
		var first := {}
		for each: int in [60, 7, 2, 1]:
			await act(&"erase_pick:" + ("all" if scene == "all things" else "fences"))
			await pull([Vector2(-13.8, 3.86), Vector2(0, -6), Vector2(12.8, 4.83)], 0.4, "fast_%s_%d" % [scene.replace(" ", "_"), each] if each == 1 else "", each)
			await calm()
			var after := world()
			check(CommandStack.get_undo_count() == count + 1, "%s in %d: one step" % [scene, each])
			check(fences.has_fence(other), "%s in %d: the fence beside stays" % [scene, each])
			print("INFO %s in %d moves a leg: fences left %d, of the pulled one %s" % [scene, each, fences.get_fences().size(), "nothing" if not fences.has_fence(id) else str(FenceField.holes_of(fences.peek(id)).map(func(h: Dictionary) -> String: return "%.1f-%.1f %s" % [h["from_m"], h["to_m"], h["form"]]))])
			ToolService.deactivate()
			if slow.is_empty():
				slow = after
			else:
				compare(slow, after, "%s: %d moves a leg against 60" % [scene, each])
			while CommandStack.get_undo_count() > count:
				CommandStack.undo()
			await calm()
			compare(before, world(), "%s in %d: undone" % [scene, each])
		while CommandStack.get_undo_count() > 0:
			CommandStack.undo()
		await calm()
	# The view moves while the button is held: nothing between the two places may go.
	CommandStack.commit(fences.build_fence(&"picket", 1.0, PackedVector2Array([Vector2(-14, 0), Vector2(14, 0)])))
	var id: StringName = fences.get_fences()[-1]["id"]
	await calm()
	await aim(Vector2(0, 0), 0.0, 60.0, 34.0)
	await act(&"erase_pick:fences")
	move_to(px(Vector2(-12, 0), 0.4))
	await frames(3)
	button(px(Vector2(-12, 0), 0.4), MOUSE_BUTTON_LEFT, true)
	await frames(2)
	rig.set_view(ground(9, 0), 0.0, 60.0, 34.0)
	await frames(20)
	move_to(px(Vector2(12, 0), 0.4), MOUSE_BUTTON_MASK_LEFT)
	await frames(2)
	button(px(Vector2(12, 0), 0.4), MOUSE_BUTTON_LEFT, false)
	await calm()
	print("INFO view moved in the pull: ", FenceField.holes_of(fences.peek(id)) if fences.has_fence(id) else "all gone")
	check(fences.has_fence(id), "the middle stays when the view moved")
	print("RESULT fast, faults %d" % faults)
