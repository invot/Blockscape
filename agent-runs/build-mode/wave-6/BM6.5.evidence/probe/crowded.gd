extends "gate.gd"
## 300 houses; then with many fences and paths: the picture, what drawing a path costs per
## mouse move and on release, and loading. crowded.gd <fences>

func run() -> void:
	await start_sandbox()
	quiet_window()
	parts()
	bind()
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	network = RoadService.get_network()
	lane.registry._bulk_load = true
	var homes: Array[BuildingInstance] = []
	for lot in lots():
		if homes.size() < 300:
			var home := build_on(lot, custom(homes.size()))
			if home != null:
				homes.append(home)
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	await calm()
	print("INFO houses ", homes.size())
	if arg(2) != "why":
		await view_of("0 fences")
		await stroke_cost("0 fences", homes)
	var many := int(arg(1, "300"))
	var spent: Array[float] = []
	for home in homes.slice(0, many):
		var c := Vector2(home.transform.origin.x, home.transform.origin.z)
		var lot: ZoneParcel = parcels.parcel_at(c)
		if lot == null:
			continue
		var ring: PackedVector2Array = lot.get_polygon() if lot.has_method(&"get_polygon") else lot.polygon
		var inside := PackedVector2Array()
		for p: Vector2 in ring:
			inside.append(p.lerp(c, 0.12))
		inside.append(inside[0])
		var from := Time.get_ticks_usec()
		if fencer.refusal(inside).is_empty():
			CommandStack.commit(fences.build_fence(FenceCatalog.IDS[spent.size() % 5], 1.0, inside))
			spent.append((Time.get_ticks_usec() - from) / 1000.0)
	await calm()
	if arg(2) == "why":
		await why(homes)
		return
	var frames_after: Array[float] = []
	for i in 30:
		var from := Time.get_ticks_usec()
		await get_tree().process_frame
		frames_after.append((Time.get_ticks_usec() - from) / 1000.0)
	print("RESULT fences %d, each %.1f ms p50 %.1f p95" % [fences.get_fences().size(), pct(spent, 0.5), pct(spent, 0.95)])
	await view_of("%d fences" % fences.get_fences().size())
	await stroke_cost("%d fences" % fences.get_fences().size(), homes)
	await shot("crowded")
	CommandStack.clear()
	for i in 2:
		var from := Time.get_ticks_msec()
		var saved := SaveService.save_slot(&"crowded")
		var mid := Time.get_ticks_msec()
		var loaded := SaveService.load_slot(&"crowded")
		print("RESULT save %d ms, load %d ms (%d %d)" % [mid - from, Time.get_ticks_msec() - mid, saved, loaded])
		await frames(60)
	print("RESULT crowded done")


func view_of(what: String) -> void:
	await time_path("%s, close" % what, rts_path(ground(0, 0), 25.0, 14.0, 60.0))
	await time_path("%s, district" % what, rts_path(ground(0, 0), 50.0, 220.0, 60.0))


## The plan and its links as PathTool asks for them, along the back of twenty houses.
func stroke_cost(what: String, homes: Array[BuildingInstance]) -> void:
	var moves: Array[float] = []
	var drops: Array[float] = []
	var told := 0
	var after: Array[float] = []
	for home in homes.slice(0, 60):
		if drops.size() >= 15:
			break
		var c := Vector2(home.transform.origin.x, home.transform.origin.z)
		var ring: PackedVector2Array = home.get_footprint_world()
		var a: Vector2 = ring[0]
		var b: Vector2 = ring[1]
		var n: Vector2 = (b - a).normalized().orthogonal()
		n = n if n.dot((a + b) * 0.5 - c) > 0 else -n
		var plan := {}
		for i in 12:
			var foot: Vector2 = a.lerp(b, 0.2 + i * 0.05)
			var from := Time.get_ticks_usec()
			plan = PathPlan.stroke(network, {"grips": PackedVector2Array([foot + n * 2.6, foot + n * 0.05]), "width": 1.2, "curved": false, "surface": &"brick", "edge": &""})
			if plan["ok"]:
				var seen := LinkedEdit.preview(RoadCommand.new(network, plan).get_link_change())
				told += int(seen["changed"])
			moves.append((Time.get_ticks_usec() - from) / 1000.0)
			await frames(1)
		if not plan["ok"]:
			continue
		var from := Time.get_ticks_usec()
		if CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(network, plan))):
			drops.append((Time.get_ticks_usec() - from) / 1000.0)
			var worst := 0.0
			for i in 20:
				var f := Time.get_ticks_usec()
				await get_tree().process_frame
				worst = maxf(worst, (Time.get_ticks_usec() - f) / 1000.0)
			after.append(worst)
			CommandStack.undo()
			await calm()
	print("RESULT %s: a move p50 %.1f p95 %.1f max %.1f ms (%d with links) | release p50 %.1f max %.1f ms, worst frame after it %.1f ms, %d paths" % [what, pct(moves, 0.5), pct(moves, 0.95), pct(moves, 1.0), told, pct(drops, 0.5), pct(drops, 1.0), pct(after, 1.0), drops.size()])


## Which part of the game takes the long frame after a release.
func why(homes: Array[BuildingInstance]) -> void:
	var gardens: Node = main.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n.get_script() != null and (n.get_script() as Script).resource_path.ends_with("LotGardens.gd"))[0]
	for round in 6:
		var from := Time.get_ticks_usec()
		fences._find_cuts()
		var cuts := (Time.get_ticks_usec() - from) / 1000.0
		print("INFO cuts of %d fences %.1f ms, to draw again %d" % [fences.get_fences().size(), cuts, fences._dirty.size()])
	var home: BuildingInstance = homes[20 + 1]
	var ring: PackedVector2Array = home.get_footprint_world()
	var c := Vector2(home.transform.origin.x, home.transform.origin.z)
	var n: Vector2 = (ring[1] - ring[0]).normalized().orthogonal()
	n = n if n.dot((ring[0] + ring[1]) * 0.5 - c) > 0 else -n
	for round in 6:
		var foot: Vector2 = ring[0].lerp(ring[1], 0.3 + round * 0.05)
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([foot + n * 2.6, foot + n * 0.05]), "width": 1.2, "curved": false, "surface": &"brick", "edge": &""})
		if not plan["ok"]:
			print("INFO no path: ", plan["reason"])
			continue
		CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(network, plan)))
		for off in ["all on", "fences off", "gardens off"]:
			fences.set_process(off != "fences off")
			gardens.set_process(off != "gardens off")
			if off != "all on":
				CommandStack.undo()
				await calm()
				CommandStack.redo()
			var worst := 0.0
			var rows := []
			for i in 25:
				var f := Time.get_ticks_usec()
				await get_tree().process_frame
				rows.append(int((Time.get_ticks_usec() - f) / 1000.0))
				worst = maxf(worst, rows[-1])
			fences.set_process(true)
			gardens.set_process(true)
			print("INFO release %d, %s: dirty fences %d, worst %d ms, frames %s" % [round, off, fences._dirty.size(), worst, rows])
			await calm()
		CommandStack.undo()
		await calm()
	print("RESULT why done")
