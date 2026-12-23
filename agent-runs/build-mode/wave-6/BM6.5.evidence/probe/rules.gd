extends "gate.gd"
## The plan's cases for BM6.1 to BM6.4 in the window, strokes with the mouse. rules.gd

var house: BuildingInstance
var out := Vector2.UP
var side := Vector2.RIGHT
var middle := Vector2.ZERO
var wall := Vector2.ZERO
var lot: ZoneParcel


func run() -> void:
	await setup(Rect2(-90, -90, 180, 170), Vector2(26, 34))
	for item in lots():
		if absf(item.get_centroid().x) < 60.0 and absf(item.frontage_dir.y) > 0.9:
			lot = item
			break
	house = build_on(lot, design("House", [[Rect2(0, 0, 14, 7), 0, 2, {"roof": "gable"}]]))
	out = lot.frontage_dir
	side = out.orthogonal()
	middle = Vector2(house.transform.origin.x, house.transform.origin.z)
	var face := 0.0
	for p in house.get_footprint_world():
		face = maxf(face, (p - middle).dot(-out))
	wall = middle - out * face
	await aim(wall - out * 4.0, 0.0 if out.y < 0 else 180.0, 55.0, 26.0)
	await open_book()
	await widths()
	await misses()
	await two_paths()
	await curve()
	await missing()
	await travel()
	await windows()
	print("RESULT rules, faults %d" % faults)


func at(s: float, away: float) -> Vector2:
	return wall + side * s - out * away


func draw_path(points: Array, width: float, curved := false) -> String:
	await act(&"path_pick:brick")
	paths.set_option(&"shape", 0 if curved else 1)
	paths.set_option(&"width", width)
	paths.set_option(&"snap", false)
	_last_notice = ""
	var had := CommandStack.get_undo_count()
	await pull(points)
	ToolService.deactivate()
	if CommandStack.get_undo_count() == had:
		return _last_notice
	await book("path %s" % [width], shown)
	return ""


func draw_fence(points: Array, what: StringName = &"picket") -> StringName:
	await act(StringName("fence_pick:" + what))
	fencer.set_option(&"snap", false)
	var before := fences.get_fences().size()
	await pull(points, 0.0, "", 4 if points.size() > 3 else 8)
	ToolService.deactivate()
	if fences.get_fences().size() == before:
		check(false, "fence refused: " + _last_notice)
		return &""
	await book("fence", shown)
	return fences.get_fences()[-1]["id"]


func doors() -> Array:
	return homes_links.get_links(house.id)


func kinds() -> String:
	return ",".join(doors().map(func(r: Dictionary) -> String: return "%s:%s" % [r["kind"], r["state"]]))


func widths() -> void:
	await draw_path([at(1.0, 7), at(1.0, 0.05)], 1.2)
	await act(&"path_edit")
	await click(px(at(1.0, 3.0)))
	paths._point = -1
	var seen := {}
	for way in [[1.9, 2.0, 2.1, 2.9, 3.0, 3.1], [3.0, 2.9, 2.1, 2.0, 1.9, 1.2]]:
		for width: float in way:
			paths._point = -1
			paths.set_option(&"width", width)
			await frames(40)
			var got := str(doors()[0]["kind"]) if doors().size() == 1 else kinds()
			await book("width %.1f" % width)
			check(not seen.has(width) or seen[width] == got, "width %.1f gives %s both ways" % [width, got])
			seen[width] = got
	print("INFO thresholds ", seen)
	check(seen[1.9] == "door" and seen[2.0] == "double" and seen[2.9] == "double" and seen[3.0] == "arch", "door, double from 2.0, arch from 3.0")
	await act(&"erase_pick:paths")
	await click(px(at(1.0, 5.0)))
	await book("erase", 0)
	ToolService.deactivate()
	check(doors().is_empty(), "no path, no link")


func misses() -> void:
	# Ends 1.0 m, 1.6 m before the wall; runs beside it.
	for row: Array in [[1.0, true], [1.6, false]]:
		await draw_path([at(-3.0, 7), at(-3.0, row[0])], 1.2)
		check(doors().is_empty() != row[1], "a path that ends %.1f m before the wall: %s" % [row[0], kinds()])
		CommandStack.undo(); steps.pop_back(); names.pop_back(); CommandStack._redo.clear()
		heard.clear()
	await draw_path([at(-6.0, 1.0), at(6.0, 1.0)], 1.0)
	check(doors().is_empty(), "a path along the wall makes no door: %s" % kinds())
	CommandStack.undo(); steps.pop_back(); names.pop_back(); CommandStack._redo.clear()
	heard.clear()
	var fence := await draw_fence([at(-7, 5), at(7, 5)])
	await draw_path([at(-6.0, 5.9), at(6.0, 5.9)], 1.2)
	check(fences.get_links(fence).is_empty(), "a path beside the fence opens nothing %s" % brief(fences.get_links(fence)))
	await draw_path([at(3.0, 8.0), at(3.0, 5.9)], 1.2)
	print("INFO into the first path, short of the fence: ", brief(fences.get_links(fence)))
	await shot("rules_beside")


func two_paths() -> void:
	var fence: StringName = fences.get_fences()[0]["id"]
	await act(&"erase_pick:paths")
	for spot in [at(-4, 5.9), at(3.0, 7.4), at(5, 5.9)]:
		var had := CommandStack.get_undo_count()
		await click(px(spot))
		if CommandStack.get_undo_count() > had:
			await book("clear", 0)
	ToolService.deactivate()
	check(not RoadService.get_segments().any(func(s: RoadSegment) -> bool: return s.profile.is_path() and s.profile.is_surfaced()), "all paths erased")
	await draw_path([at(-3.0, 8), at(-3.0, 0.05)], 1.2)
	await draw_path([at(-1.4, 8), at(-1.4, 0.05)], 1.2)
	print("INFO two paths side by side: gates ", brief(fences.get_links(fence)), " | doors ", brief(doors()))
	var gates := fences.get_links(fence)
	check(gates.size() == 1 and (gates[0]["sources"] as Array).size() == 2, "two near paths share one gate")
	await shot("rules_two_paths")
	await act(&"erase_pick:paths")
	await click(px(at(-1.4, 7)))
	await book("erase one", 0)
	ToolService.deactivate()
	gates = fences.get_links(fence)
	print("INFO one left: gates ", brief(gates), " | doors ", brief(doors()))
	check(gates.size() == 1 and (gates[0]["sources"] as Array).size() == 1 and float(gates[0]["width_m"]) < 1.7, "the gate shrinks to the path that is left")


func curve() -> void:
	# A bow that one straight path crosses twice.
	var bow: Array = []
	for i in 13:
		var a := PI * i / 12.0
		bow.append(at(4.2 - cos(a) * 2.2, 7.0 + sin(a) * 2.6))
	var fence := await draw_fence(bow, &"iron")
	await draw_path([at(0.6, 8.2), at(7.4, 8.2)], 1.0)
	var gates := fences.get_links(fence)
	print("INFO bow crossed: ", brief(gates))
	check(gates.size() == 2, "two gates in the bow")
	await shot("rules_bow")
	if gates.size() == 2:
		await act(&"path_edit")
		paths.set_option(&"snap", false)
		await click(px(at(1.4, 8.2)))
		for i in range(paths._grips.size() - 1, -1, -1):
			await pull([paths._grips[i], paths._grips[i] - out * -0.9])
			await book("bow path moved %d" % i, shown)
		ToolService.deactivate()
		print("INFO bow path moved: ", brief(fences.get_links(fence)))
		check(fences.get_links(fence).map(func(r: Dictionary) -> int: return r["id"]) == [1, 2], "both keep their ids")
	var before := fences.get_fence(fence)
	await act(&"erase_pick:fences")
	await click(px(at(4.2, 9.55), 0.5))
	await book("one span", 0)
	ToolService.deactivate()
	print("INFO one span: ", brief(fences.get_links(fence)))
	check(fences.get_links(fence).size() == 3 and fences.get_fence(fence)["points"] == before["points"], "one span out, the line untouched")
	await shot("rules_span")


func missing() -> void:
	var row: Dictionary = doors()[0]
	var gates := fences.get_links(fences.get_fences()[0]["id"])
	await pick()
	check(await press("lock"), "lock the door")
	await book("lock")
	SelectionService.clear_selection() # the card lies over the path
	await act(&"erase_pick:paths")
	await click(px(at(-3.0, 7)))
	await book("erase the locked door's path", 0)
	ToolService.deactivate()
	print("INFO source gone: ", brief(doors()))
	check(doors().size() == 1 and str(doors()[0]["state"]) == "locked" and (doors()[0]["sources"] as Array).is_empty(), "the locked door stays without a path")
	await pick()
	await shot("rules_source_gone")
	check(await press("unlock"), "unlock")
	await book("unlock without a path")
	print("INFO unlocked: ", brief(doors()))


func pick() -> void:
	SelectionService.clear_selection()
	await click(px(middle, 3.0))
	await frames(20)


func windows() -> void:
	SelectionService.clear_selection()
	EventBus.action_requested.emit(&"edit_shell", lane.registry.get_instance(house.id))
	await frames(60)
	var builder: BlockBuilder = lane.get_builder()
	var session := builder.session
	session.message_posted.connect(func(text: String, _s: int = 0) -> void: print("INFO says ", text))
	var row0: Array[Vector4i] = []
	var row1: Array[Vector4i] = []
	var door := session.plan.auto_door()
	for cell: Vector3i in session.plan.cells:
		if session.plan.shows_wall(cell, 2) and session.plan.detail_at(cell, 2, door) in [&"window", &"tall"]:
			(row0 if cell.y == 0 else row1).append(Vector4i(cell.x, cell.y, cell.z, 2))
	row0.sort()
	row1.sort()
	print("INFO windows below ", row0.size(), " above ", row1.size())
	builder.yaw = 0.25 + PI
	# upstairs: nothing to step out on
	session.select_surface(Vector3i(row1[1].x, row1[1].y, row1[1].z), 2)
	await frames(10)
	print("INFO upstairs ", session.get_snapshot().get("opening"))
	var undo := session._undo.size()
	check(not session.request_action(&"lower_opening") and session._undo.size() == undo, "upstairs without access: refused")
	# mismatched neighbours
	session.request_action(&"set_scope", {"value": &"surface"})
	session.select_surface(Vector3i(row0[1].x, 0, row0[1].z), 2)
	session.request_action(&"choose", {"field": &"detail", "value": &"round", "scope": &"surface"})
	session.select_surface(Vector3i(row0[0].x, 0, row0[0].z), 2)
	await frames(10)
	print("INFO mismatched ", session.get_snapshot().get("opening"))
	undo = session._undo.size()
	check(not session.request_action(&"join_windows", {"count": 2}) and session._undo.size() == undo, "a round and a square window do not join")
	await shot("rules_mismatched")
	print("INFO buttons ", _texts())
	# close with Escape and see that the house is as it was
	session.request_action(&"close")
	await frames(20)


func _texts() -> Array:
	var said := []
	for node in get_tree().root.find_children("*", "Button", true, false):
		if (node as Button).is_visible_in_tree() and not (node as Button).text.is_empty():
			said.append((node as Button).text + ("(off)" if (node as Button).disabled else ""))
	return said
