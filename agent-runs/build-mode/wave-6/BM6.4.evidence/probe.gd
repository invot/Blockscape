extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM6.4 in the window, against the real services: tags while a path is drawn, the
## cards of the house and the gate, and the builder's openings. Args: UI scale.

var percent := 100
var ground := 0.0


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	var lot := lots()[2]
	var house := build_on(lot, cottage())
	check(house != null, "a house stands")
	if house == null:
		return
	var at := Vector2(house.transform.origin.x, house.transform.origin.z)
	ground = house.transform.origin.y
	var street: Dictionary = RoadService.get_network().nearest_street(at, 60.0)
	print("INFO street ", street)
	var near: Vector2 = street.get("point", at + Vector2(0, 14))
	var toward := (near - at).normalized()
	var front := near - toward * 9.0
	var side := toward.orthogonal()
	var fences: Object = ServiceLocator.get_service(&"fences")
	var fence: EditorCommand = fences.call(&"build_fence", &"picket", 1.0,
		PackedVector2Array([front - side * 8.0, front + side * 8.0]))
	check(fence != null and CommandStack.commit(fence), "a fence stands")
	var rig: Object = get_tree().root.get_camera_3d()
	var camera: Camera3D = WorldRefs.current.camera
	camera.call(&"set_view", Vector3(at.x, house.transform.origin.y, (at.y + near.y) * 0.5), 180.0, 55.0, 30.0)
	await frames(90)
	await _stroke(near - toward * 1.5, at + toward * 3.0)
	await _cards(house, fences)
	await _automatic(house, fences)
	await _offer()
	await _blocking(house, fences)
	await _drawer()
	await _builder(house, lot.id)


func _screen(point: Vector2) -> Vector2:
	var refs := WorldRefs.current
	var raw := refs.camera.unproject_position(Vector3(point.x, ground, point.y))
	return raw * get_tree().root.get_visible_rect().size / Vector2(refs.world_viewport.size)


func _stroke(from: Vector2, to: Vector2) -> void:
	EventBus.action_requested.emit(&"path_pick:brick", null)
	await frames(20)
	var a := _screen(from)
	var b := _screen(to)
	move_to(a)
	await frames(3)
	button(a, MOUSE_BUTTON_LEFT, true)
	await frames(3)
	for i in 8:
		move_to(a.lerp(b, (i + 1) / 8.0), MOUSE_BUTTON_MASK_LEFT)
		await frames(4)
	await frames(30)
	var preview := ServiceLocator.get_service(&"link_preview")
	var seen: Dictionary = ToolService.get_active_tool().call(&"get_link_preview")
	print("INFO preview rows ", seen.get("rows", []).map(func(r: Dictionary) -> Array: return [r.get("change"), r.get("kind"), r.get("position")]), " issues ", seen.get("issues", []).size())
	print("INFO tags ", preview.call(&"get_tag_texts"))
	check(not (preview.call(&"get_tag_texts") as Array).is_empty(), "the stroke is tagged")
	await shot("stroke_%d" % percent)
	button(b, MOUSE_BUTTON_LEFT, false)
	await frames(60)
	ToolService.deactivate()
	await frames(20)


func _cards(house: BuildingInstance, fences: Object) -> void:
	var instance: BuildingInstance = lane.registry.get_instance(house.id)
	SelectionService.set_selection(instance)
	await frames(30)
	print("INFO house links ", ServiceLocator.get_service(&"building_links").call(&"get_links", house.id))
	await shot("house_%d" % percent)
	print("INFO fences ", fences.call(&"get_fences"), " service ", ServiceLocator.get_service(&"fence_links"))
	for record: Dictionary in fences.call(&"get_fences"):
		for row: Dictionary in fences.call(&"get_links", record["id"]):
			var handle: Object = fences.call(&"query_at", Vector2(row["position"].x, row["position"].z))
			print("INFO gate ", row, " handle ", handle)
			if handle != null:
				SelectionService.set_selection(handle)
				await frames(30)
				await shot("gate_%d" % percent)
				var card: InspectorCard = get_tree().root.find_children("*", "HUDRoot", true, false)[0].get_inspector()
				(card.get_link_list().find_child("lock", true, false) as Button).pressed.emit()
				await frames(20)
				check(not fences.call(&"link_action", record["id"], row["id"], &"variant", "arch"), "a locked gate refuses")
				await frames(30)
				await shot("locked_%d" % percent)
				CommandStack.undo()
				await frames(20)
				check(card.get_link_list().find_child("lock", true, false) != null, "undo unlocks on the card")
				return
	check(false, "a gate to select")


func _builder(house: BuildingInstance, lot_id: StringName) -> void:
	SelectionService.clear_selection()
	lane.open_builder(lane.registry.get_instance(house.id), lot_id)
	await frames(90)
	await shot("builder_%d" % percent)
	var session: BlockSession = BlockBuilderHud.find_registered()._session
	var picked := false
	for cell: Vector3i in session.plan.cells:
		for dir in 4:
			var place := session.plan.place_of(cell, dir)
			if not picked and cell.y == 0 and place.get("face", -1) == 0 and place.get("sid", 0) == 1 \
					and not session.plan.has(cell + Vector3i(BlockPlan.DIRS[dir].x, 0, BlockPlan.DIRS[dir].y)):
				session.select_surface(cell, dir)
				await frames(20)
				picked = not (session.get_snapshot().get("opening", {}) as Dictionary).is_empty() \
						and int(session.get_snapshot()["opening"].get("link_id", 0)) == 0
	print("INFO opening ", session.get_snapshot().get("opening"))
	await shot("wall_%d" % percent)


class Refusing:
	extends RefCounted
	var real: Object
	func preview_links(change: Dictionary) -> Dictionary:
		var out: Dictionary = real.call(&"preview_links", change)
		out["issues"].append({"severity": &"blocking", "text": "No room for a gate here.",
			"remedy": "Lead the path elsewhere.", "focus": out["rows"][0]["position"] if not out["rows"].is_empty() else Vector3.ZERO})
		return out
	func stage_links(change: Dictionary) -> Array[EditorCommand]:
		return real.call(&"stage_links", change)


func _card() -> InspectorCard:
	return get_tree().root.find_children("*", "HUDRoot", true, false)[0].get_inspector()


func _press(id: String) -> bool:
	var button := _card().get_link_list().find_child(id, true, false) as Button
	if button == null or not button.is_visible_in_tree():
		return false
	await click(button.get_global_rect().get_center())
	await frames(20)
	return true


func _states(service: StringName, id: StringName) -> Array:
	return ServiceLocator.get_service(service).call(&"get_links", id).map(func(r: Dictionary) -> String: return r["state"])


## Disable automatic and Restore automatic, clicked with the mouse.
func _automatic(house: BuildingInstance, fences: Object) -> void:
	var fence_id: StringName = fences.call(&"get_fences")[0]["id"]
	for part: Array in [["house", &"building_links", house.id], ["gate", &"fence_links", fence_id]]:
		if part[0] == "house":
			SelectionService.set_selection(lane.registry.get_instance(house.id))
		else:
			var row: Dictionary = fences.call(&"get_links", fence_id)[0]
			SelectionService.set_selection(fences.call(&"query_at", Vector2(row["position"].x, row["position"].z)))
		await frames(30)
		check(await _press("disable"), "%s: Disable automatic is there" % part[0])
		check(_states(part[1], part[2]) == ["off"], "%s: turned off %s" % [part[0], _states(part[1], part[2])])
		await shot("%s_off_%d" % [part[0], percent])
		check(await _press("restore"), "%s: Restore automatic is there" % part[0])
		check(_states(part[1], part[2]) == ["auto"], "%s: automatic again %s" % [part[0], _states(part[1], part[2])])
		SelectionService.clear_selection()
		await frames(10)


func _frame_lot(lot: ZoneParcel) -> Array[Vector2]:
	var at := lot.get_centroid()
	var near: Vector2 = RoadService.get_network().nearest_street(at, 60.0).get("point", at + Vector2(0, 14))
	WorldRefs.current.camera.call(&"set_view", Vector3(at.x, ground, (at.y + near.y) * 0.5), 180.0 if near.y < at.y else 0.0, 55.0, 30.0)
	return [at, near]


## A house whose front the player chose himself gets a suggestion, and Accept takes it.
func _offer() -> void:
	var lot := lots()[6]
	var session := BlockSession.new()
	session.plan = cottage()
	for cell: Vector3i in session.plan.cells:
		for dir in 4:
			if cell.y == 0 and not session.plan.has(cell + Vector3i(BlockPlan.DIRS[dir].x, 0, BlockPlan.DIRS[dir].y)):
				var mass := session.plan.mass_of(cell)
				if not mass.has("faces"):
					mass["faces"] = {}
				mass["faces"][session.plan.face_key(cell, dir)] = "window"
	var house := build_on(lot, session.plan)
	check(house != null, "a house with windows all round")
	if house == null:
		return
	var spots := _frame_lot(lot)
	var at := Vector2(house.transform.origin.x, house.transform.origin.z)
	var toward := (spots[1] - at).normalized()
	await frames(90)
	await _draw(spots[1] - toward * 1.5, at + toward * 3.0, "offer_stroke")
	print("INFO offer links ", _states(&"building_links", house.id))
	SelectionService.set_selection(lane.registry.get_instance(house.id))
	await frames(30)
	await shot("offer_%d" % percent)
	check(await _press("accept"), "Accept is there")
	check(not _states(&"building_links", house.id).is_empty() and not "offer" in _states(&"building_links", house.id),
		"accepted %s" % [_states(&"building_links", house.id)])
	await shot("accepted_%d" % percent)
	SelectionService.clear_selection()
	await frames(10)


## No provider of this wave refuses a path, so one is put in to show the blocking tag.
func _blocking(house: BuildingInstance, fences: Object) -> void:
	var lot := lots()[9]
	var spots := _frame_lot(lot)
	var toward := (spots[1] - spots[0]).normalized()
	var across := spots[1] - toward * 9.0
	var side := toward.orthogonal()
	var fence: EditorCommand = fences.call(&"build_fence", &"brick", 1.4,
		PackedVector2Array([across - side * 7.0, across + side * 7.0]))
	check(fence != null and CommandStack.commit(fence), "a second fence")
	var refusing := Refusing.new()
	refusing.real = ServiceLocator.get_service(&"fence_links")
	ServiceLocator.register(&"fence_links", refusing)
	await frames(60)
	var balance := EconomyManager.get_balance_cents()
	await _draw(spots[1] - toward * 1.5, spots[0], "blocked")
	check(EconomyManager.get_balance_cents() == balance, "a blocked stroke charges nothing")
	ServiceLocator.register(&"fence_links", refusing.real)


func _draw(from: Vector2, to: Vector2, shot_name: String) -> void:
	EventBus.action_requested.emit(&"path_pick:brick", null)
	await frames(20)
	var a := _screen(from)
	var b := _screen(to)
	move_to(a)
	await frames(3)
	button(a, MOUSE_BUTTON_LEFT, true)
	await frames(3)
	for i in 8:
		move_to(a.lerp(b, (i + 1) / 8.0), MOUSE_BUTTON_MASK_LEFT)
		await frames(4)
	await frames(30)
	print("INFO %s tags " % shot_name, ServiceLocator.get_service(&"link_preview").call(&"get_tag_texts"))
	await shot("%s_%d" % [shot_name, percent])
	button(b, MOUSE_BUTTON_LEFT, false)
	await frames(60)
	ToolService.deactivate()
	await frames(20)


func _drawer() -> void:
	var drawer: FlyoutDrawer = get_tree().root.find_children("*", "HUDRoot", true, false)[0].get_flyout()
	drawer.open_with(&"build")
	await frames(20)
	drawer.select_tab(&"fences")
	await frames(40)
	await shot("drawer_%d" % percent)
	# A wide window, where the categories are columns and not a picker.
	get_window().size = Vector2i(1920, 1080)
	await frames(60)
	drawer.open_with(&"build")
	await frames(20)
	drawer.select_tab(&"fences")
	await frames(60)
	print("INFO window ", get_window().size)
	await shot("drawer_wide_%d" % percent)
	var pictured := 0
	for tile: ToolTile in drawer.find_children("*", "ToolTile", true, false):
		if String(tile.id).begins_with("fence:") and tile.has_node("Swatch"):
			pictured += 1
	check(pictured == 5, "five fence pictures in the drawer (%d)" % pictured)
	# Page to the last tiles with the drawer's own arrow.
	get_window().size = Vector2i(1280, 720)
	await frames(60)
	for page in 3:
		for scroll: ScrollContainer in drawer.find_children("*", "ScrollContainer", true, false):
			if scroll.is_visible_in_tree() and scroll.find_children("*", "ToolTile", true, false).size() > 4:
				if page > 0:
					scroll.scroll_horizontal += int(scroll.size.x)
		await frames(20)
		await shot("drawer_page%d_%d" % [page, percent])
