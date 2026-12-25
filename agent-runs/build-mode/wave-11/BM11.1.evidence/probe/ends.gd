extends "play.gd"
## Can a player lay two road ends on one spot without joining them? A road, applied; then a second one
## from its end by mouse: exactly on it, a little beside it, with Shift held, and with Free on; and one to it.


var first := 0


func twins() -> Array:
	var out := []
	var all := net.get_nodes()
	for i in all.size():
		for j in range(i + 1, all.size()):
			if all[i].position.distance_to(all[j].position) < 2.0:
				out.append("%s %s" % [all[i].position, all[j].position])
	return out


func spot(p: Vector2, shift: bool) -> void:
	await go(p, false, 4)
	await hover(p, false, shift)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = px(p)
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		event.pressed = down
		event.shift_pressed = shift
		get_tree().root.push_input(event, true)
		await frames(3)


func draw(from: Vector2, to: Vector2, shift: bool, free: bool) -> void:
	await aim(Vector2(10, 0), 0.0, 60.0, 170.0)
	if GameState.mode != GameState.Mode.LANDSCAPE or not hud.get_flyout().is_visible_in_tree():
		await mode(GameState.Mode.LANDSCAPE)
	await tap("Roads")
	for node: Control in hud.get_flyout().find_children("*", "RoadThumbTile", true, false):
		if node.is_visible_in_tree():
			await click(node.get_global_rect().get_center())
			break
	await frames(12)
	await panel("Got it")
	if free:
		await panel("Free")
	await spot(from, shift)
	await spot(to, shift)
	await key(KEY_ENTER)
	await frames(6)
	print("INFO plan ", ToolService.road_plan_snapshot().get("spans"), " ", ToolService.road_plan_snapshot().get("items", []).size(), " dirty ", ToolService.road_plan_snapshot().get("dirty"))
	if not await panel("Apply"):
		print("INFO refused: ", ToolService.road_plan_snapshot().get("reason"))
		await panel("Discard")
	await frames(20)


func run() -> void:
	await begin()
	await draw(Vector2(-40, 0), Vector2(30, 0), false, false)
	first = net.get_segment_count()
	check(EconomyManager.get_balance_cents() < 900_000_000, "a first road")
	for one: Array in [["on it", 0.0, false, false], ["0.4 m beside", 0.4, false, false], ["1.5 m beside", 1.5, false, false], ["on it, Shift", 0.0, true, false], ["0.5 m beside, Shift", 0.5, true, false], ["0.5 m beside, Free", 0.5, false, true]]:
		for turned in [false, true]:
			var steps := CommandStack.get_undo_count()
			var end := Vector2(30 + one[1], 0)
			var other := Vector2(8, -36)
			await draw(other if turned else end, end if turned else other, one[2], one[3])
			var bad := twins()
			print("RESULT %s, %s: roads %d, ends on one spot %s" % [one[0], "drawn to it" if turned else "drawn from it", net.get_segment_count(), bad])
			check(bad.is_empty() and net.get_segment_count() == first + 1, "%s: joined" % one[0])
			if not bad.is_empty() or one[0] == "on it":
				await picture("ends_%s_%s" % [str(one[0]).validate_filename().replace(" ", "_"), turned])
			while CommandStack.get_undo_count() > steps:
				await key(KEY_Z, true)
				await frames(8)
