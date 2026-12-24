extends "base.gd"
## The ground and the money when a house with a levelled porch and deck is replaced, bulldozed, stripped,
## moved, saved as a template and loaded, by the city's own buttons where there is one. Args: 100, fall.

const Grade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")


func ground() -> PackedByteArray:
	return TerrainService.get_canvas().get_height_bytes()


func apart(a: PackedByteArray, b: PackedByteArray) -> String:
	if a == b:
		return "same"
	var x := a.to_float32_array()
	var y := b.to_float32_array()
	var count := 0
	var most := 0.0
	for i in x.size():
		if x[i] != y[i]:
			count += 1
			most = maxf(most, absf(x[i] - y[i]))
	return "%d points, up to %.3f m" % [count, most]


func house_plan() -> BlockPlan:
	return styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])


func city_click(at: Vector3) -> void:
	var spot := to_screen(at)
	move_to(spot)
	await frames(12)
	await click(spot)
	await frames(30)


func strip_button(text: String) -> void:
	for b: Button in main.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and (b.text == text or b.tooltip_text.begins_with(text)):
			await click(b.get_global_rect().get_center())
			await frames(12)
			return
	check(false, "city button %s" % text)


func add_decks() -> void:
	for spot: Array in [[&"porch_covered", 0], [&"deck_raised", 2]]:
		await view(0.4 if spot[1] == 0 else PI + 0.4, 0.5, 28.0, Vector3(5, 1.5, 3))
		session.select_attachment(0)
		session.request_action(&"set_attachment_tool", {"preset": spot[0]})
		await frames(5)
		await click(at_plan(Vector3(5.4, 1.5, 0.0 if spot[1] == 0 else 7.0)))
		await frames(15)
	if session.tool == &"attach":
		session.request_action(&"set_tool", {"value": &"build"})
	for one: Dictionary in session.plan.platforms():
		print("INFO  ", one["id"], " ", one["type"], " ", issues_of(one["id"]))


func apply_button() -> int:
	var was := funds()
	var old: Dictionary = home().blueprint.blocks
	await frames(20)
	for i in 2:
		if home().blueprint.blocks == old and not hud._primary.disabled:
			await click(hud._primary.get_global_rect().get_center())
			await frames(40)
	return was - funds()


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	var free := lots()
	var lot := free[2]
	slope(float(arg(2, "-0.05")), lot)
	await frames(60)
	home_id = build_on(lot, house_plan()).id
	await frames(20)
	var plain := ground() # the plain house's own pad stays when a house goes, as since Wave 6
	open(lot.id)
	await frames(60)
	await add_decks()
	await shot("s_draft")
	var paid := await apply_button()
	await leave()
	var decked := ground()
	var money := funds()
	var blocks: Dictionary = home().blueprint.blocks.duplicate(true)
	print("INFO applied for %d; record %s; ground: %s" % [paid, not Grade.record_of(home().blueprint).is_empty(), apart(plain, decked)])
	check(decked != plain, "the ground was levelled")
	var spot := home().transform.origin + Vector3(0, 3, 0)
	await far_look(spot, atan2(lot.frontage_dir.x, -lot.frontage_dir.y) + 0.4, 24.0, 12.0)
	await shot("s_decked")

	# 1 Bulldoze by the tool strip and a click, then Ctrl+Z.
	await strip_button("Bulldoze")
	await city_click(spot)
	check(home() == null, "bulldozed by a click")
	print("INFO bulldozed: ground against the plain house: ", apart(plain, ground()), "; money ", funds() - money)
	check(ground() == plain, "the ground is back")
	key(KEY_Z, true)
	await frames(20)
	check(home() != null and ground() == decked and funds() == money and home().blueprint.blocks == blocks, "undo brings house, ground and money back")
	key(KEY_ESCAPE)
	await frames(10)

	# 2 Another house in its place.
	var other := styled([[Rect2(0, 0, 8, 6), 0, 1, {}]])
	other.name = "Other house"
	var shell := BlockSession.new()
	shell.plan = other
	shell.design_id = &"swap_other"
	var blueprint := shell.blueprint()
	lane.activate_place_tool(blueprint)
	var tool: Object = ToolService.get_active_tool() if ToolService.has_method("get_active_tool") else lane.place_tool
	print("INFO placement options the player sees: ", tool.get_option_specs().map(func(o: ToolOption) -> String: return o.label))
	await city_click(home().transform.origin)
	print("INFO without 'replace': ", tool.placement.get("valid"), " ", tool.placement.get("reason"))
	check(home() != null and ground() == decked and funds() == money, "a lot with a house refuses another one")
	ToolService.deactivate()
	await frames(5)
	var request := {"kind": &"new", "blueprint": blueprint, "registry": lane.registry, "terrain": TerrainService, "parcel_id": lot.id, "replace_existing": true, "anchor": Vector2(home().transform.origin.x, home().transform.origin.z), "rotation": home().transform.basis.get_euler().y}
	var offer := LiveLotQuote.compute(request)
	request["acknowledged"] = offer.get("issues", []).map(func(i: Dictionary) -> StringName: return StringName(str(i.get("code", ""))))
	request["acknowledged_revision"] = int(offer.get("issue_revision", -1))
	offer = LiveLotQuote.compute(request)
	print("INFO replacement: apply %s charge %s reason '%s' items %s" % [offer.get("can_apply"), offer.get("charge_cents"), offer.get("reason"), offer.get("items")])
	check(not bool(offer.get("can_apply")), "a played district never replaces a house on its lot")
	# The rest of this step is out of a player's reach: Main always turns this rule on.
	parcels.enforce_communities = false
	offer = LiveLotQuote.compute(request)
	request["acknowledged"] = offer.get("issues", []).map(func(i: Dictionary) -> StringName: return StringName(str(i.get("code", ""))))
	request["acknowledged_revision"] = int(offer.get("issue_revision", -1))
	offer = LiveLotQuote.compute(request)
	print("INFO rule off: apply %s charge %s reason '%s'" % [offer.get("can_apply"), offer.get("charge_cents"), offer.get("reason")])
	var had := lane.registry.get_all().size()
	if CommandStack.commit(BuildingProperty.command(request)):
		await frames(30)
		var swapped := ground()
		check(home() == null and lane.registry.get_all().size() == had, "replaced")
		check(money - funds() == int(offer["charge_cents"]), "paid as quoted")
		print("INFO ground after replacing, against the plain house: ", apart(plain, swapped))
		await shot("s_replaced")
		key(KEY_Z, true)
		await frames(20)
		check(home() != null and ground() == decked and funds() == money and home().blueprint.blocks == blocks, "undo: house, ground and money to the cent")
	else:
		print("INFO replacement refused")
	parcels.enforce_communities = true
	CommandStack.commit(BuildingProperty.demolish(lane.registry, home()))
	await frames(20)
	check(ground() == plain, "undone, then bulldozed: the ground is back (%s)" % apart(plain, ground()))
	key(KEY_Z, true)
	await frames(20)
	check(ground() == decked and funds() == money, "and undone")

	# 3 Save as a design, start another house from it by the buttons.
	open(lot.id)
	await frames(60)
	await press_text("Save")
	await frames(40)
	print("INFO saved designs ", BlueprintLibrary.list_user().map(func(b: BuildingBlueprint) -> String: return b.name))
	await leave()
	var goal := free[4]
	builder = lane.open_builder(null, goal.id)
	session = builder.session
	hud = BlockBuilderHud.find_registered()
	front = builder.yaw - 0.6
	await frames(40)
	await press_text("Templates")
	await frames(60)
	await shot("s_shelf")
	var found := false
	for b: Button in hud._shelf_list.find_children("*", "Button", true, false):
		if b.text.begins_with("Gate house"):
			await seen(b)
			await click(b.get_global_rect().get_center())
			found = true
			break
	check(found, "the saved design is on the shelf")
	await frames(60)
	check(session.plan.attachments.size() == 2, "it opens with porch and deck")
	for one: Dictionary in session.plan.platforms():
		print("INFO  template ", one["id"], " ", one["type"], " ", one["status"], " ", issues_of(one["id"]))
	await shot("s_from_template")
	var before := ground()
	was_money = funds()
	var ids := lane.registry.get_all().map(func(i: BuildingInstance) -> StringName: return i.id)
	await frames(20)
	if session.site_status.get("status") != &"ok":
		await press_text("Center")
		await frames(30)
		print("INFO after Center: ", session.site_status)
		await view(0.5, 0.9, 30.0, Vector3(5, 1.5, 3))
		await drag(at_plan(Vector3(2.5, 1.5, 0)), at_plan(Vector3(2.5, 1.5, 3)))
		await frames(20)
		print("INFO after pulling the house 3 m back by the mouse: ", session.plan.masses[0]["rect"] if session.plan.masses[0].has("rect") else "", session.site_status)
	print("INFO button '", hud._primary.text, "' disabled ", hud._primary.disabled, " status ", session.site_status)
	for i in 2:
		if lane.registry.get_all().size() == ids.size():
			await click(hud._primary.get_global_rect().get_center())
			await frames(40)
	var second: BuildingInstance = null
	for one in lane.registry.get_all():
		if not ids.has(one.id):
			second = one
	check(second != null, "built from the shelf")
	if second != null:
		print("INFO second house paid ", was_money - funds(), " attachments ", (second.blueprint.blocks["attachments"] as Array).size(), " ground ", apart(before, ground()))
		await leave()
		key(KEY_Z, true)
		await frames(20)
		check(ground() == before and funds() == was_money, "undo: ground and money")

	# 4 Relocate by the inspector's button and a click on another lot.
	await leave()
	await far_look(spot, atan2(lot.frontage_dir.x, -lot.frontage_dir.y) + 0.4, 34.0, 26.0)
	await strip_button("Select")
	await city_click(spot)
	var pressed := false
	for b: Button in main.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text == "Relocate":
			await shot("s_inspector")
			await click(b.get_global_rect().get_center())
			pressed = true
			break
	check(pressed, "Relocate in the inspector")
	await frames(10)
	goal = free[3]
	var c := goal.get_centroid()
	var at := Vector3(c.x, TerrainService.get_height_at(c.x, c.y), c.y)
	await far_look(at, atan2(goal.frontage_dir.x, -goal.frontage_dir.y) + 0.4, 34.0, 26.0)
	move_to(to_screen(at))
	await frames(20)
	await shot("s_move_ghost")
	await click(to_screen(at))
	await frames(30)
	print("INFO moved to its lot: ", home().parcel_id == goal.id, " paid ", money - funds())
	if home().parcel_id != goal.id:
		key(KEY_Y)
		await frames(10)
		await click(to_screen(at))
		await frames(30)
	check(home().parcel_id == goal.id, "moved by a click")
	await shot("s_moved")
	var left := home().blueprint.blocks.duplicate(true)
	check(left["attachments"] == blocks["attachments"], "porch and deck came along")
	key(KEY_Z, true)
	await frames(20)
	check(home().parcel_id == lot.id and ground() == decked and funds() == money and home().blueprint.blocks == blocks, "undo: place, ground, money")
	key(KEY_Z, true, true)
	await frames(20)
	check(home().parcel_id == goal.id and home().blueprint.blocks == left, "redo")
	CommandStack.commit(BuildingProperty.demolish(lane.registry, home()))
	await frames(10)
	print("INFO moved then bulldozed, old lot and new lot against the plain house: ", apart(plain, ground()), " (the new pad stays)")
	key(KEY_Z, true)
	key(KEY_Z, true)
	await frames(20)

	# 5 Saved and loaded: heights, record; then bulldozed after loading.
	check(home().parcel_id == lot.id and ground() == decked, "back on its first lot (%s)" % apart(decked, ground()))
	var slot := await reload_city()
	if slot:
		check(ground() == decked, "ground the same after loading (%s)" % apart(decked, ground()))
		check(home() != null and home().blueprint.blocks == blocks, "house the same after loading")
		CommandStack.commit(BuildingProperty.demolish(lane.registry, home()))
		await frames(20)
		check(ground() == plain, "bulldozed after loading: the ground is back (%s)" % apart(plain, ground()))
		key(KEY_Z, true)
		await frames(20)

	# 6 The platforms taken off by the builder.
	open(lot.id)
	await frames(60)
	for id: int in session.plan.platforms().map(func(o: Dictionary) -> int: return o["id"]):
		await reselect(id)
		key(KEY_DELETE)
		await frames(15)
	check(session.plan.attachments.is_empty(), "both deleted in the draft")
	await apply_button()
	await leave()
	check(ground() == plain, "platforms removed: the ground is back (%s)" % apart(plain, ground()))
	print("RESULT swap faults %d" % faults)


var was_money := 0


func reload_city() -> bool:
	var ok: bool = SaveService.save_slot(&"swap") == OK and SaveService.load_slot(&"swap") == OK
	await frames(60)
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	check(ok, "saved and loaded")
	return ok
