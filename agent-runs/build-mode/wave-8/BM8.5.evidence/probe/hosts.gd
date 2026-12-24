extends "plants.gd"
## Hosts that move, go and come back, in the running city: a planted house relocated, bulldozed,
## undone; a planted fence moved, erased, undone, replaced; both load orders; hosts that are gone
## for good in the save; a planted house copied and mirrored in the builder; a trellis on a fence line.

var fences: FenceField
var store: ClimberStore
var climbs: ClimberView


func strip_button(text: String) -> void:
	for b: Button in main.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and (b.text == text or b.tooltip_text.begins_with(text)):
			await click(b.get_global_rect().get_center())
			await frames(12)
			return
	check(false, "city button %s" % text)


func city_click(at: Vector3) -> void:
	move_to(to_screen(at))
	await frames(12)
	await click(to_screen(at))
	await frames(30)


func services() -> void:
	fences = ServiceLocator.get_service(&"fences")
	store = ServiceLocator.get_service(&"climbers")
	climbs = ServiceLocator.get_service(&"climber_view")
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]


## Leaves of every fence plant with its place: {id: [facts, position]}.
func on_fences() -> Dictionary:
	var out := {}
	for row in store.get_plants():
		var drawn_now := nodes(climbs.bed_of(row["id"]))
		out[row["id"]] = [facts(drawn_now[0]), (drawn_now[0] as Node3D).global_transform.origin.snappedf(0.001)] if not drawn_now.is_empty() else []
	return out


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	services()
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text")))
	var free := lots()
	var lot := free[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	var porch := session.selected_attachment
	session.request_action(&"set_attachment", {"key": "cover", "value": "pergola"})
	session.request_action(&"add_climber", {"species": "clematis"})
	session.select_attachment(0)
	session.select_surface(Vector3i(session.plan.cells.keys().filter(func(c: Vector3i) -> bool: return c.y == 0 and session.plan.shows_wall(c, 3))[0]), 3)
	await frames(5)
	session.request_action(&"add_climber", {"species": "ivy"})
	await grown()
	print("INFO planted ", spots())
	check(session.plan.climbers.size() == 2, "a clematis on a porch post and an ivy on the wall")
	var draft_was := draft()
	for i in 2:
		if home().blueprint.blocks.get("climbers", []).is_empty():
			await click(hud._primary.get_global_rect().get_center())
			await frames(40)
	await leave()
	await grown()
	var stood := town()
	var blocks: Dictionary = home().blueprint.blocks.duplicate(true)
	var money := funds()
	check(stood[0] == draft_was, "applied: the city has the draft's leaves")

	# Relocated by its button and a click; undone.
	var spot := home().transform.origin + Vector3(0, 3, 0)
	await far_look(spot, atan2(lot.frontage_dir.x, -lot.frontage_dir.y) + 0.4, 34.0, 26.0)
	await strip_button("Select")
	await city_click(spot)
	await strip_button("Relocate")
	var goal := free[3]
	var c := goal.get_centroid()
	var at := Vector3(c.x, TerrainService.get_height_at(c.x, c.y), c.y)
	await far_look(at, atan2(goal.frontage_dir.x, -goal.frontage_dir.y) + 0.4, 34.0, 26.0)
	await city_click(at)
	await grown()
	check(home().parcel_id == goal.id, "relocated by a click")
	var there := town()
	print("INFO placement moved by ", (there[1] as Transform3D).origin - (stood[1] as Transform3D).origin if there[1] != null else "nothing drawn")
	check(there[0] == stood[0] and there[1] != stood[1] and everywhere() == 2, "the same leaves at the new place, none left behind (%d)" % everywhere())
	await shot("h_moved")
	key(KEY_Z, true)
	await frames(30)
	await grown()
	check(town() == stood and everywhere() == 2 and funds() == money, "undo: back in place")

	# Bulldozed by a click; undone.
	await far_look(spot, atan2(lot.frontage_dir.x, -lot.frontage_dir.y) + 0.4, 24.0, 12.0)
	await strip_button("Bulldoze")
	await city_click(spot)
	check(home() == null and everywhere() == 0, "bulldozed, no plants left hanging (%d)" % everywhere())
	key(KEY_Z, true)
	await frames(30)
	await grown()
	check(home() != null and home().blueprint.blocks == blocks and town() == stood and funds() == money, "undo: the house with the same plants, the same money")
	key(KEY_ESCAPE)
	ToolService.deactivate()

	# A fence in another garden: two plants, one on each side.
	var g := free[4].get_centroid()
	var side := free[4].frontage_dir.orthogonal()
	CommandStack.commit(fences.build_fence(&"picket", 1.4, PackedVector2Array([g - side * 4.0, g + side * 4.0])))
	fences.draw_now()
	var fence: StringName = fences.get_fences()[0]["id"]
	var surfaces := fences.get_climb_surfaces(fence)
	print("INFO fence surfaces ", surfaces.map(func(s: Dictionary) -> String: return "%s %s" % [s["key"], s["size"]]))
	CommandStack.commit(store.plant("rose", ClimberRules.host_on(surfaces[0], 2.5)))
	CommandStack.commit(store.plant("ivy", ClimberRules.host_on(surfaces[-1], 5.0)))
	await grown()
	await frames(20)
	var on := on_fences()
	check(on.size() == 2 and on.values().all(func(v: Array) -> bool: return not v.is_empty()), "two plants on a fence")
	money = funds()
	# Erased and undone.
	CommandStack.commit(fences.remove_fence(fence))
	await frames(10)
	check(store.lost().size() == 2 and on_fences().values().all(func(v: Array) -> bool: return v.is_empty()), "fence gone: both wait, none drawn")
	key(KEY_Z, true)
	await frames(20)
	await grown()
	check(on_fences() == on and store.lost().is_empty() and funds() == money, "undo: both exactly as they were")
	# Taken away, and a new one put 0.2 m beside it: a moved fence.
	CommandStack.commit(fences.remove_fence(fence))
	var aside := free[4].frontage_dir * 0.2
	CommandStack.commit(fences.build_fence(&"cedar", 1.8, PackedVector2Array([g - side * 4.0 + aside, g + side * 4.0 + aside])))
	fences.draw_now()
	await grown()
	await frames(20)
	print("INFO moved fence ", store.get_plants().map(func(r: Dictionary) -> String: return "%s %s %s" % [r["species"], store.spot_of(r["id"]).get("status"), store.spot_of(r["id"]).get("key")]))
	check(store.lost().is_empty(), "a fence put 0.2 m beside it takes both")
	for i in 3:
		key(KEY_Z, true)
		await frames(15)
	await grown()
	var plan_now := fences.get_fences()
	print("INFO after three undos ", plan_now.map(func(f: Dictionary) -> String: return "%s %s" % [f["id"], f["kind"]]), " plants ", store.get_plants().size())
	while fences.get_fences().is_empty() or fences.get_fences()[0]["id"] != fence or store.get_plants().size() < 2:
		if not CommandStack.can_redo():
			break
		key(KEY_Z, true, true)
		await frames(15)
	await grown()
	check(on_fences() == on, "back at the first fence, the same leaves")

	# Loaded in the game's order, then the two sections the other way round.
	stood = town()
	check(SaveService.save_slot(&"hosts") == OK and SaveService.load_slot(&"hosts") == OK, "saved and loaded")
	await frames(60)
	services()
	await grown()
	check(town() == stood and on_fences() == on and everywhere() == 4, "the same plants after loading")
	var fence_state := fences.save_state()
	var plant_state := store.save_state()
	for order: String in ["plants first", "fences first"]:
		store.load_state(ClimberStore.new().save_state())
		fences.load_state(FenceField.new().save_state())
		await frames(5)
		if order == "plants first":
			store.load_state(plant_state)
			await frames(3)
			fences.load_state(fence_state)
		else:
			fences.load_state(fence_state)
			await frames(3)
			store.load_state(plant_state)
		await frames(20)
		await grown()
		check(on_fences() == on and store.lost().is_empty(), "%s: the same plants" % order)
	# A save whose fence is really gone, and a house whose porch is.
	fences.load_state(FenceField.new().save_state())
	await frames(20)
	check(store.lost().size() == 2 and store.get_plants().size() == 2, "a save without the fence: both wait")
	print("INFO lost ", store.lost())
	check(SaveService.save_slot(&"lost") == OK and SaveService.load_slot(&"lost") == OK, "saved and loaded without it")
	await frames(60)
	services()
	check(store.lost().size() == 2, "still both listed")
	fences.load_state(fence_state)
	await frames(20)
	await grown()
	check(on_fences() == on, "and they grow again when it is there")

	# In the builder: the porch deleted with the key, applied, loaded, and put back.
	open(lot.id)
	await frames(60)
	session.select_mass(0)
	for i in session.plan.climbers.size():
		print("INFO status ", session.plan.climbers[i]["species"], " ", session.plan.plants()[i]["spot"]["status"])
	var before := session.plan.to_dict()
	var kept_rows: Array = session.plan.attachments.duplicate(true)
	await reselect(porch)
	key(KEY_DELETE)
	await frames(20)
	await grown()
	print("INFO porch gone ", spots(), " issues ", session.site_status)
	var gone: Array = session.plan.plants().filter(func(p: Dictionary) -> bool: return p["spot"]["status"] == ClimberRules.LOST)
	check(session.plan.climbers.size() == 2 and gone.size() == 1, "the clematis stays in the design and waits")
	money = funds()
	await press(hud._primary, "Apply")
	await frames(40)
	print("INFO paid %d, climber cents %s" % [money - funds(), home().blueprint.blocks.get("climber_cents")])
	check(home().blueprint.blocks.get("climber_cents") == ClimberRules.ROOT_CENTS, "the one that waits costs nothing")
	await leave()
	check(SaveService.save_slot(&"porchless") == OK and SaveService.load_slot(&"porchless") == OK, "saved and loaded")
	await frames(60)
	services()
	await grown()
	check(town()[0].size() == 1 and home().blueprint.blocks["climbers"].size() == 2, "one drawn, two kept")
	open(lot.id)
	await frames(60)
	session.select_climber(int(gone[0]["row"]["id"]))
	await frames(20)
	await shot("h_waiting")
	print("INFO card ", on_screen(["Was on", "gone", "support", "No charge"]))
	await leave()

	# A copy of the planted house, and a mirrored one.
	open(lot.id)
	await frames(60)
	for one: Array in [[&"mirror", {"axis": "x"}], [&"mirror", {"axis": "z"}], [&"mirror", {"axis": "x", "copy": true}], [&"duplicate_mass", {"dir": 1}]]:
		var here := session.plan.to_dict()
		session.select_mass(1)
		var ok := session.request_action(one[0], one[1])
		await grown()
		check(ok and session.plan.to_dict() != here, "%s %s" % one)
		print("INFO %s: %s" % [one, spots()])
		clean(str(one), draft())
		await view(0.45, 0.35, 28.0, Vector3(6, 1.5, 2))
		await shot("h_%s_%s%s" % [one[0], one[1].get("axis", ""), "_copy" if one[1].has("copy") else ""])
		key(KEY_Z, true)
		await frames(20)
		check(session.plan.to_dict() == here, "undone")
	await leave()

	# A fence in this garden; a trellis put down near it from the builder.
	var at_home := home().transform
	var ahead := Vector3(lot.frontage_dir.x, 0, lot.frontage_dir.y)
	var across := Vector3(-ahead.z, 0, ahead.x)
	var line := at_home.origin - ahead * 9.0
	var slant := across.rotated(Vector3.UP, 0.3)
	var a := line - slant * 4.0
	var b := line + slant * 4.0
	var had := fences.get_fences().size()
	CommandStack.commit(fences.build_fence(&"picket", 1.4, PackedVector2Array([Vector2(a.x, a.z), Vector2(b.x, b.z)])))
	fences.draw_now()
	check(fences.get_fences().size() == had + 1, "a slanting fence behind the house")
	open(lot.id)
	await frames(60)
	await view(PI + 0.4, 0.6, 22.0, Vector3(5, 1.0, 12))
	print("INFO fences near ", session.fences_near(Vector3(5, 0, 12), 20.0))
	session.request_action(&"set_attachment_tool", {"preset": &"trellis_wall"})
	await frames(5)
	var o: Vector3 = builder._world(Vector3.ZERO)
	var there_at := line + ahead * 0.6 - o
	var beside := Vector3(there_at.dot(builder._world(Vector3.RIGHT) - o), 0, there_at.dot(builder._world(Vector3.BACK) - o))
	await click(at_plan(Vector3(beside.x, 0, beside.z)))
	await frames(20)
	var made := session.selected_attachment
	var shape := session.plan.platform(made)
	check(made != 0 and shape.get("type") == "trellis", "a trellis beside the fence, on %s" % shape.get("kind"))
	if made != 0:
		var run: Vector3 = (builder._world((shape["frame"] as Transform3D) * Vector3.RIGHT) - builder._world((shape["frame"] as Transform3D).origin)).normalized()
		check(absf(run.dot(slant)) > 0.999, "it stands along the fence (%.1f degrees off)" % rad_to_deg(acos(minf(1.0, absf(run.dot(slant))))))
		await shot("h_beside_fence")
	print("RESULT hosts faults %d" % faults)
