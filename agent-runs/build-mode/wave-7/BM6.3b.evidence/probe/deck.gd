extends "res://agent-runs/build-mode/wave-6/BM6.3.evidence/probe/fence.gd"
## BM6.3b in the real window: a fence dragged through a deck and through its steps, one that
## ends at the deck, and the cost of the check while the mouse moves.

const PlatformSite := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(900_000_000)
	fences = ServiceLocator.get_service(&"fences")
	tool = main.find_children("*", "FenceTool", true, false)[0]
	camera = main.get_node("%RTSCamera3D")
	var told: Array = []
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: told.append(str(n.get("text"))))
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var lot := lots()[2]
	var plan := design("House with a deck", [[Rect2(0, 0, 10, 7), 0, 2, {}]])
	var session := BlockSession.new()
	session.plan = plan
	session.selected = int(plan.masses[0]["id"])
	check(session.request_action(&"add_attachment", {"preset": &"deck_raised"}), "a deck is added")
	check(session.request_action(&"set_attachment", {"id": session.selected_attachment, "key": "connection", "value": "stair"}), "with steps")
	check(session.request_action(&"set_attachment", {"id": session.selected_attachment, "key": "lift_m", "value": 0.8}), "a high floor")
	var shape := session.plan.platform(session.selected_attachment)
	var home := build_on(lot, session.plan)
	check(home != null, "the house stands")
	if home == null:
		return
	var all: Array = PlatformSite.outlines(home.blueprint, home.transform).values()
	var steps := PackedVector2Array()
	shape = BlockPlan.from_dict(home.blueprint.blocks).platforms()[0]
	if (shape["access"] as Dictionary).has("area"):
		steps = all.pop_back()
	# The whole floor: its pieces as one outline.
	var deck: PackedVector2Array = all[0]
	for i in range(1, all.size()):
		for piece: PackedVector2Array in all:
			deck = Geometry2D.convex_hull(deck + piece)
	deck.remove_at(deck.size() - 1)
	print("INFO pieces %d deck %s steps %s access %s" % [all.size(), deck, steps, shape["access"].get("kind", "none")])
	var middle := Vector2.ZERO
	for point in deck:
		middle += point / deck.size()
	var house := Vector2(home.transform.origin.x, home.transform.origin.z)
	var side := Vector2(home.transform.basis.x.x, home.transform.basis.x.z).normalized()
	var out := side.orthogonal() * signf(side.orthogonal().dot(middle - house))
	await look(middle + out * 2.0, atan2(out.x, out.y), 45.0, 14.0)
	await act(&"fence_pick:picket")
	check(ToolService.get_active_tool() == tool, "the fence tool is armed")
	var money := EconomyManager.get_balance_cents()
	var count := fences.get_fences().size()
	await drag([middle - side * 6.0 + out * 0.6, middle + side * 6.0 + out * 0.6], 0.0, "through_deck")
	check(fences.get_fences().size() == count and EconomyManager.get_balance_cents() == money, "through the deck: nothing built or charged")
	check(not told.is_empty() and "deck" in str(told.back()), "told: %s" % (told.back() if not told.is_empty() else "nothing"))
	await key(KEY_ESCAPE)
	await frames(4)
	if ToolService.get_active_tool() != tool:
		await act(&"fence_pick:picket")
	if not steps.is_empty():
		var foot := (steps[0] + steps[2]) * 0.5
		var away := (foot - middle).normalized()
		away = out if absf(away.dot(out)) > 0.7 else side * signf(away.dot(side))
		var along := away.orthogonal()
		told.clear()
		await drag([foot - along * 3.0 + away * 0.3, foot + along * 3.0 + away * 0.3], 0.0, "through_steps")
		check(fences.get_fences().size() == count and not told.is_empty(), "through the steps: %s" % (told.back() if not told.is_empty() else "nothing"))
		await act(&"fence_pick:picket")
	# To the open side of the deck without steps, let go a little short of its edge.
	told.clear()
	var rim := Vector2.INF
	for way: Vector2 in [side, -side]:
		var spot := middle
		while Geometry2D.is_point_in_polygon(spot, deck):
			spot += way * 0.02
		var clear := true
		for piece: PackedVector2Array in [steps]:
			clear = clear and (piece.size() < 3 or not Geometry2D.is_point_in_polygon(spot + way * 0.4, piece))
		clear = clear and lane.registry.query_at(spot + way * 0.4) == null
		if clear:
			rim = spot
			await drag([spot + way * 5.0, spot + way * 0.25], 0.0, "to_the_edge")
			break
	check(fences.get_fences().size() == count + 1, "a fence that meets the edge is built %s" % [told])
	if fences.get_fences().size() > count:
		var points: PackedVector2Array = fences.get_fences()[-1]["points"]
		check(minf(points[-1].distance_to(rim), points[0].distance_to(rim)) < 0.7, "it ends at the edge")
	await frames(20)
	await shot("at_the_edge")
	var spent: Array[float] = []
	tool._platforms.forget()
	for i in 200:
		var from := Time.get_ticks_usec()
		tool.refusal(PackedVector2Array([middle - side * 60.0, middle - side * 7.0]))
		spent.append((Time.get_ticks_usec() - from) / 1000.0)
	var first := spent[0]
	spent.sort()
	print("RESULT refusal beside the house: first %.2f, p50 %.3f, max %.2f ms" % [first, spent[100], spent[-1]])
