extends "gate.gd"
## The wave beside what stands there, strokes with the mouse. near.gd

func run() -> void:
	await setup(Rect2(-90, -90, 180, 170), Vector2(26, 34))
	GameState.set_mode(GameState.Mode.BUILD)
	if arg(1).is_empty() or arg(1) == "line_fence":
		await line_fence()
		await wipe()
	if arg(1).is_empty() or arg(1) == "corner":
		await corner()
		await wipe()
	if arg(1).is_empty() or arg(1) == "over":
		await over()
		await wipe()
	if arg(1).is_empty() or arg(1) == "high":
		await high()
		await wipe()
	if arg(1).is_empty() or arg(1) == "slope":
		await slope()
		await wipe()
	print("RESULT near, script faults %d" % faults)


func fence_by_mouse(points: Array, kind: StringName, snap: bool, what: String) -> StringName:
	await act(StringName("fence_pick:" + kind))
	fencer.set_option(&"snap", snap)
	_last_notice = ""
	var had := fences.get_fences().size()
	await pull(points)
	ToolService.deactivate()
	if fences.get_fences().size() == had:
		check(false, "%s refused: %s" % [what, _last_notice])
		return &""
	await book(what, shown)
	return fences.get_fences()[-1]["id"]


func path_by_mouse(points: Array, width: float, what: String) -> bool:
	await act(&"path_pick:brick")
	paths.set_option(&"shape", 1)
	paths.set_option(&"width", width)
	paths.set_option(&"snap", false)
	_last_notice = ""
	var had := CommandStack.get_undo_count()
	await pull(points)
	var quote := paths.get_cost_preview()
	ToolService.deactivate()
	if CommandStack.get_undo_count() == had:
		print("INFO %s not built: %s | %s" % [what, _last_notice, str(quote).left(200)])
		return false
	await book(what, shown)
	return true


## A line fence between two lots, against the automatic garden fence.
func line_fence() -> void:
	var lot: ZoneParcel = null
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	for item in lots():
		var ring := item.get_polygon() if item.has_method(&"get_polygon") else item.polygon
		if item.get_centroid().length() > 55.0:
			continue
		for i in ring.size():
			var p: Vector2 = ring[i]
			var q: Vector2 = ring[(i + 1) % ring.size()]
			if absf((q - p).normalized().dot(item.frontage_dir)) > 0.95 and p.distance_to(q) > 20.0 \
					and parcels.parcel_at((p + q) * 0.5 + (q - p).normalized().orthogonal() * 2.0) != null and parcels.parcel_at((p + q) * 0.5 - (q - p).normalized().orthogonal() * 2.0) != null:
				lot = item
				a = p
				b = q
	check(lot != null, "a lot with a side line")
	if lot == null:
		return
	var mid := (a + b) * 0.5
	await aim(mid, 25.0, 45.0, 34.0)
	await shot("near_line_before")
	await open_book()
	var t := (b - a).normalized()
	await fence_by_mouse([a + t * 3.0, b - t * 6.0], &"stone", true, "fence on the lot line")
	var record: Dictionary = fences.get_fences()[-1]
	var off := 0.0
	for p: Vector2 in record["points"]:
		off = maxf(off, absf((p - a).cross(t)))
	print("INFO drawn on the line, off by %.3f m" % off)
	await frames(60)
	await shot("near_line_after")
	var n := t.orthogonal()
	await path_by_mouse([mid - n * 3.0, mid + n * 3.0], 1.4, "path through the line fence")
	print("INFO gates ", brief(fences.get_links(record["id"])))
	check(fences.get_links(record["id"]).size() == 1, "one gate in the line")
	await frames(60)
	await shot("near_line_path")
	await travel()


## Around the corner of a corner lot, and a path from the sidewalk through it.
func corner() -> void:
	var lot: ZoneParcel = null
	var best := INF
	for item in lots():
		if item.get_centroid().length() < best and item.get_centroid().y < -10:
			best = item.get_centroid().length()
			lot = item
	var ring: PackedVector2Array = lot.get_polygon() if lot.has_method(&"get_polygon") else lot.polygon
	var c := lot.get_centroid()
	var front: Array = []
	for i in ring.size():
		if ((ring[i] + ring[(i + 1) % ring.size()]) * 0.5 - c).normalized().dot(lot.frontage_dir) > 0.9:
			front = [ring[i], ring[(i + 1) % ring.size()]]
	if front.is_empty():
		check(false, "no front")
		return
	var inside := -lot.frontage_dir * 0.7
	var t: Vector2 = (front[1] - front[0]).normalized()
	var p0: Vector2 = front[0] + inside + t * 0.7 + inside * 12.0
	var p1: Vector2 = front[0] + inside + t * 0.7
	var p2: Vector2 = front[1] + inside - t * 0.7
	await aim((front[0] + front[1]) * 0.5 + inside * 4, 200.0 if lot.frontage_dir.y > 0 else 20.0, 48.0, 32.0)
	await open_book()
	await fence_by_mouse([p0, p1], &"brick", false, "corner fence, side")
	await fence_by_mouse([p1, p2], &"brick", false, "corner fence, front")
	var id: StringName = fences.get_fences()[-1]["id"]
	var gate := p1.lerp(p2, 0.4)
	await path_by_mouse([gate + inside * 8, gate - inside * 2.4], 1.6, "path to the sidewalk")
	print("INFO front gates ", brief(fences.get_links(id)))
	await frames(60)
	await shot("near_corner")
	await travel()


## A street and then lots drawn over a path and a fence, on open land.
func over() -> void:
	var z := 118.0
	await aim(Vector2(0, z), 0.0, 60.0, 60.0)
	await open_book()
	var id := await fence_by_mouse([Vector2(-22, z + 6), Vector2(22, z + 6)], &"picket", false, "fence on open land")
	await path_by_mouse([Vector2(-22, z), Vector2(22, z)], 1.6, "path on open land")
	await path_by_mouse([Vector2(-12, z + 12), Vector2(-12, z - 6)], 1.6, "path through the fence")
	check(fences.get_links(id).size() == 1, "a gate")
	await act(&"road_pick:street")
	print("INFO street tool ", ToolService.get_active_tool())
	_last_notice = ""
	await pull([Vector2(6, z - 24), Vector2(6, z + 26)])
	print("INFO street said ", _last_notice)
	ToolService.deactivate()
	if CommandStack.get_undo_count() == steps.size():
		await book("street over a path and a fence")
	else:
		check(false, "street not built by the mouse")
	print("INFO after the street: ", brief(fences.get_links(id)), " fence line ", fences.get_fence(id)["points"])
	await frames(60)
	await shot("near_street_over")
	await act(&"erase_pick:paths")
	await click(px(Vector2(-12, z + 10)))
	await book("path erased beside the street")
	ToolService.deactivate()
	await travel()


## A sidewalk that stands high above the lawn.
func high() -> void:
	var z := 118.0
	await open_book()
	CommandStack.clear()
	var canvas := TerrainService.get_canvas()
	for k in int(arg(2, "3")):
		stroke("Raise", Vector2(-40, z - 30), Vector2(40, z - 30))
	await calm()
	var network := RoadService.get_network()
	var plan := network.plan_placement(&"", ground(-40, z - 30), ground(40, z - 30), RoadProfileLibrary.new(false).get_profile(&"street"), false, 0.0)
	print("INFO street on the bank ", plan["ok"], " ", plan.get("reason"))
	if plan["ok"]:
		CommandStack.commit(RoadCommand.new(network, plan))
	await calm()
	var half := RoadProfileLibrary.new(false).get_profile(&"street").get_total_width() * 0.5
	var heights := []
	for d: float in [0.0, half - 0.5, half + 0.5, half + 2, half + 4, half + 8, half + 14]:
		heights.append(snappedf(TerrainService.get_surface_height_at(0, z - 30 + d), 0.01))
	print("INFO profile from the street ", heights)
	await aim(Vector2(0, z - 18), 30.0, 40.0, 34.0)
	await open_book()
	for reach: float in [14.0, 8.0, 5.0, 3.0, 1.8]:
		_last_notice = ""
		var built := await path_by_mouse([Vector2(reach, z - 30 + half + reach), Vector2(reach, z - 30 + half - 0.6)], 1.4, "path up %.1f m" % reach)
		print("INFO path to the sidewalk from %.1f m: %s %s" % [reach, built, _last_notice])
		if not built:
			await shot("near_high_refused")
	await frames(40)
	await shot("near_high")
	await travel()


func slope() -> void:
	CommandStack.clear()
	_slope(0.09)
	await calm()
	await frames(60)
	var c := Vector2(0, 122)
	await aim(c, 20.0, 35.0, 30.0)
	await open_book()
	var id := await fence_by_mouse([c + Vector2(-10, 0), c + Vector2(10, 3)], &"picket", false, "fence on a slope")
	await fence_by_mouse([c + Vector2(-10, 6), c + Vector2(10, 9)], &"stone", false, "wall on a slope")
	await path_by_mouse([c + Vector2(0, -6), c + Vector2(2, 14)], 1.6, "path on a slope")
	print("INFO slope gates ", brief(fences.get_links(id)))
	await frames(60)
	await shot("near_slope")
	await travel()


func wipe() -> void:
	while CommandStack.get_undo_count() > 0:
		CommandStack.undo()
	CommandStack.clear()
	await calm()
