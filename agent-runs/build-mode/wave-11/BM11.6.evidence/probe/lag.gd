extends "ui.gd"
## Cost of one pointer step in a district with 300 houses. lag.gd <tag>

func p(values: Array[float], share: float) -> float:
	values.sort()
	return values[int((values.size() - 1) * share)]


## Work of the step itself, and the frame it falls in.
func steps(name: String, points: PackedVector2Array, held := false) -> void:
	var work: Array[float] = []
	var frame: Array[float] = []
	for q in points:
		var event := InputEventMouseMotion.new()
		event.position = px(q)
		event.global_position = event.position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
		var began := Time.get_ticks_usec()
		get_tree().root.push_input(event, true)
		work.append((Time.get_ticks_usec() - began) / 1000.0)
		await get_tree().process_frame
		frame.append((Time.get_ticks_usec() - began) / 1000.0)
	at = points[-1]
	print("RESULT %s: step ms p50 %.2f p95 %.2f max %.2f | frame ms p50 %.2f p95 %.2f max %.2f" % [name,
		p(work, 0.5), p(work, 0.95), p(work, 1.0), p(frame, 0.5), p(frame, 0.95), p(frame, 1.0)])


func line(a: Vector2, b: Vector2, count := 120) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in count:
		out.append(a.lerp(b, float(i) / count))
	return out


func run() -> void:
	await begin()
	quiet_window()
	EconomyManager.set_balance_cents(90_000_000_000)
	await add_community(Rect2(-190, -190, 380, 330), Vector2(11, 20), 160.0)
	var homes := 0
	lane.registry._bulk_load = true
	for lot in lots():
		if homes < 300 and build_on(lot, custom(homes)) != null:
			homes += 1
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	var profile := RoadProfileLibrary.new().get_profile(&"street")
	for ends: Array in [[Vector3(-100, 0, 165), Vector3(0, 0, 165)], [Vector3(0, 0, 165), Vector3(100, 0, 165)]]:
		var from := net.find_node_within(Vector2(ends[0].x, ends[0].z), 0.5)
		print("INFO road ", CommandStack.commit(RoadCommand.new(net, net.plan_placement(from.id if from != null else &"", ends[0], ends[1], profile))))
	await frames(120)
	print("RESULT houses %d, roads %d" % [homes, net.get_segment_count()])
	await aim(Vector2(0, 150), 0.0, 50.0, 130.0)
	ToolService.activate_tool(road)
	road.set_option(&"mode", 0)
	await steps("start marker", line(Vector2(-60, 150), Vector2(60, 168)))
	road.set_option(&"mode", RoadTool.MOVE_END)
	await steps("nodes, nothing held", line(Vector2(-60, 150), Vector2(110, 168)))
	for grip: Array in [["loose end", Vector2(-100, 165), Vector2(-90, 178)], ["shared node", Vector2(0, 165), Vector2(8, 176)]]:
		# The road plan keeps the view it was opened with.
		ToolService.deactivate()
		await aim(grip[1], 0.0, 50.0, 130.0)
		ToolService.activate_tool(road)
		road.set_option(&"mode", RoadTool.MOVE_END)
		await hover(grip[1])
		press(grip[1], true)
		await frames(2)
		await steps(grip[0], line(grip[1], grip[2]), true)
		print("INFO held ", road.is_armed(), " ", road.get_cost_preview()["reason"])
		road.cancel()
		press(at, false)
		await frames(3)
	if tag.ends_with("moves"):
		return
	# Raise beside a street of the community, held for four seconds.
	var street: RoadSegment = null
	for segment in net.get_segments():
		if not segment.is_private() and segment.get_start_position().z < 100.0 and segment.get_length() > 100.0:
			street = segment
	var beside := street.sample_point(street.get_length() * 0.5) + street.sample_tangent(street.get_length() * 0.5).cross(Vector3.UP) * 9.0
	var free := Vector2(0, 153) # open ground beside the new road
	for spot: Array in [["raise beside the new road", free], ["raise beside a street with houses", Vector2(beside.x, beside.z)]]:
		await aim(spot[1], 0.0, 50.0, 90.0)
		EventBus.action_requested.emit(&"tool:terrain_brush", null)
		ToolService.set_option(&"mode", "Raise")
		await hover(spot[1])
		press(spot[1], true)
		var frame: Array[float] = []
		var last := Time.get_ticks_usec()
		while frame.size() < 150:
			await get_tree().process_frame
			frame.append((Time.get_ticks_usec() - last) / 1000.0)
			last = Time.get_ticks_usec()
		press(spot[1], false)
		var after: Array[float] = []
		for i in 6:
			await get_tree().process_frame
			after.append((Time.get_ticks_usec() - last) / 1000.0)
			last = Time.get_ticks_usec()
		print("RESULT %s: frame ms p50 %.1f p95 %.1f max %.1f, end of the stroke max %.1f" % [spot[0], p(frame, 0.5), p(frame, 0.95), p(frame, 1.0), p(after, 1.0)])
		CommandStack.undo()
		await frames(20)
	ToolService.deactivate()


## Where the time of a held step goes.
