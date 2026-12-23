extends "gate.gd"
## A whole life of path, fence and house by mouse and keys. life.gd <percent>

func run() -> void:
	await setup()
	hud.get_settings().set_ui_scale(int(arg(1, "100")))
	var lot: ZoneParcel = null
	for item in lots():
		if absf(item.get_centroid().x) < 60.0 and absf(item.frontage_dir.y) > 0.9:
			lot = item
			break
	var house := build_on(lot, design("House", [[Rect2(0, 0, 12, 7), 0, 2, {"roof": "gable"}]]))
	check(house != null, "a house")
	GameState.set_mode(GameState.Mode.BUILD)
	await frames(30)
	var out := lot.frontage_dir
	var side := out.orthogonal()
	var middle := Vector2(house.transform.origin.x, house.transform.origin.z)
	var face := 0.0
	for p in house.get_footprint_world():
		face = maxf(face, (p - middle).dot(-out))
	var wall := middle - out * face
	var line := wall - out * 4.5
	var yaw := 0.0 if out.y < 0 else 180.0
	await aim(wall - out * 2.5, yaw, 45.0, 24.0)
	await open_book()
	# fence
	await act(&"fence_pick:cedar")
	fencer.set_option(&"snap", false)
	await pull([line - side * 8, line + side * 8])
	await book("fence", shown)
	check(shown > 0 and fences.get_fences().size() == 1, "a fence, shown %d" % shown)
	var fence: StringName = fences.get_fences()[0]["id"]
	# path
	await act(&"path_pick:brick")
	paths.set_option(&"shape", 1)
	paths.set_option(&"width", 1.2)
	paths.set_option(&"snap", false)
	var from := line - out * 3.0
	await pull([from, wall - out * 0.05], 0.0, "life_1_drawing_%s" % arg(1, "100"))
	await book("path", shown)
	report("path", fence, house)
	check(homes_links.get_links(house.id).size() == 1 and fences.get_links(fence).size() == 1, "one door, one gate")
	# wider, by the knobs at both ends
	await act(&"path_edit")
	paths.set_option(&"snap", false)
	await click(px((from + wall) * 0.5 - out * 0.3))
	check(not String(paths._piece).is_empty(), "the path is in hand")
	# a click on the line puts a point there, so it counts as nothing until it moves
	print("INFO points ", paths._grips.size(), " steps ", CommandStack.get_undo_count())
	if CommandStack.get_undo_count() == steps.size():
		await book("point added", shown)
	for i in paths._grips.size():
		var knob: Vector2 = paths._side(i, 1)
		var grip: Vector2 = paths._grips[i]
		await pull([knob, grip + (knob - grip).normalized() * 1.25])
		await book("wider %d" % i, shown)
	report("wider", fence, house)
	check(str(homes_links.get_links(house.id)[0]["kind"]) == "double", "double doors from 2.0 m")
	await shot("life_2_wider_%s" % arg(1, "100"))
	ToolService.deactivate()
	# lock, with the mouse
	await pick_house(house, middle)
	await shot("life_3_card_%s" % arg(1, "100"))
	check(await press("lock"), "Lock")
	await book("lock door", 0)
	await shot("life_4_locked_%s" % arg(1, "100"))
	# move the end of the path along the wall
	await act(&"path_edit")
	paths.set_option(&"snap", false)
	await click(px((from + wall) * 0.5 + out * 0.6))
	var last := 0
	for i in paths._grips.size():
		if paths._grips[i].distance_to(wall) < paths._grips[last].distance_to(wall):
			last = i
	await pull([paths._grips[last], paths._grips[last] + side * 3.5])
	await book("end moved", shown)
	report("moved", fence, house)
	ToolService.deactivate()
	var rows: Array = homes_links.get_links(house.id)
	check(rows.size() == 2 and str(rows[0]["state"]) == "locked" and str(rows[1]["state"]) == "offer", "locked stays, another is suggested")
	await pick_house(house, middle)
	check(await press("accept"), "Accept")
	await book("accept")
	report("accepted", fence, house)
	check(await press("unlock"), "Unlock")
	await book("unlock")
	report("unlocked", fence, house)
	if await press("disable"):
		await book("disable door")
		report("off", fence, house)
		check(await press("restore"), "Restore automatic")
		await book("restore door")
		report("restored", fence, house)
	# the gate: select it, change it to an arch, lock, unlock, disable, restore
	SelectionService.clear_selection()
	var gate: Dictionary = fences.get_links(fence)[0]
	var spot := Vector2(gate["position"].x, gate["position"].z)
	await click(px(spot, 0.7))
	await frames(20)
	check(SelectionService.get_selected() is FenceHandle, "a click picks the gate, got %s" % SelectionService.get_selected())
	for verb in ["variant", "lock"]:
		if verb == "variant":
			var menu := card().get_link_list().find_child("variant", true, false) as MenuButton
			check(menu != null, "Change variant on the gate")
			if menu == null:
				continue
			await click(menu.get_global_rect().get_center())
			await frames(5)
			check(menu.get_popup().visible, "its list opens")
			menu.get_popup().id_pressed.emit(1)
			menu.get_popup().hide()
			await frames(5)
		else:
			check(await press(verb), verb)
		await book("gate %s" % verb, 0)
	report("gate", fence, house)
	check(await press("unlock"), "unlock gate")
	await book("gate unlock", 0)
	if await press("disable"):
		await book("gate disable", 0)
		report("gate off", fence, house)
		await shot("life_5_gate_off_%s" % arg(1, "100"))
	if await press("restore"):
		await book("gate restore", 0)
		report("gate back", fence, house)
	SelectionService.clear_selection()
	# another surface
	await act(&"path_replace")
	paths.set_option(&"surface", &"boardwalk")
	move_to(px(from + out * 0.6))
	await frames(4)
	shown = -int(paths.get_cost_preview()["total_cents"])
	await click(px(from + out * 0.6))
	await book("replace", shown)
	# erase a section of the fence with Bulldoze, then the path, then the rest
	await act(&"erase_pick:fences")
	await click(px(line - side * 6.5, 0.6))
	await book("one section", 0)
	report("section", fence, house)
	await act(&"erase_pick:paths")
	await click(px(from + out * 0.6))
	await book("path erased", 0)
	report("no path", fence, house)
	await shot("life_6_no_path_%s" % arg(1, "100"))
	ToolService.deactivate()
	# the fence whole, then the house, with Delete
	await click(px(line + side * 5.5, 0.6))
	await frames(10)
	print("INFO picked ", SelectionService.get_selected())
	await key(KEY_DELETE)
	await frames(10)
	print("INFO fences left ", fences.get_fences().size(), " notice ", _last_notice)
	await book("fence by Delete", 0, CommandStack.get_undo_count() - steps.size() + 1)
	await pick_house(house, middle)
	await key(KEY_DELETE)
	await frames(10)
	check(lane.registry.get_all().is_empty(), "the house is gone")
	await book("house by Delete", 0)
	await travel(2)
	await shot("life_7_end_%s" % arg(1, "100"))
	print("RESULT life %d steps, faults %d" % [steps.size() - 1, faults])


func pick_house(house: BuildingInstance, middle: Vector2) -> void:
	ToolService.deactivate()
	SelectionService.clear_selection()
	await click(px(middle, 3.0))
	await frames(20)
	check(SelectionService.get_selected() == lane.registry.get_instance(house.id), "a click picks the house, got %s" % SelectionService.get_selected())


func report(what: String, fence: StringName, house: BuildingInstance) -> void:
	print("INFO %s | doors %s | gates %s" % [what, brief(homes_links.get_links(house.id)), brief(fences.get_links(fence))])
