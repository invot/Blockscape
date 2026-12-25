extends "res://agent-runs/build-mode/wave-3/BM3.5.evidence/probe/property.gd"
## A property with residents through its whole life, in the running game.
## life.gd generated | hand | <scenario id>

const MINE := &"bm114-life"
var growth: DistrictBuildingGrowth
var sim: SimService


func run() -> void:
	EventBus.transaction_posted.connect(func(cents: int, _why: String) -> void: bills.append(cents))
	var mode := arg(1, "generated")
	EventBus.toast.connect(func(_s: int, text: String) -> void: print("INFO toast: ", text))
	match mode:
		"generated":
			await start_sandbox(false)
			await add_community(Rect2(-150, 20, 300, 160), Vector2(32, 40))
		"hand":
			await start_sandbox(false)
			await _draw_lots()
		_:
			LaunchOptions.request(LaunchOptions.Kind.SCENARIO, StringName(mode))
			await start_main()
			GameClock.set_speed(0)
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(900_000_037)
	growth = main.get_node("%World").find_children("*", "DistrictBuildingGrowth", true, false)[0]
	sim = ServiceLocator.get_service(&"sim")
	print("INFO %s: %d lots, %d buildings, %d communities" % [mode, parcels.get_count(), lane.registry.get_count(), parcels.get_community_count()])
	if parcels.get_count() == 0:
		check(false, "lots")
		return
	var free := _fitting()
	print("INFO lots that take the property: ", free.map(func(l: ZoneParcel) -> StringName: return l.id))
	if free.size() < 2:
		check(false, "two suitable lots")
		return
	# People first: they live on the lots before anything changes.
	sim.refresh_parcels()
	for i in 6:
		sim.run_demand_pass()
	check(sim.get_household_count() > 0, "%d households, %d people live here" % [sim.get_household_count(), sim.get_agent_count()])
	CommandStack.clear()
	var ours := free[0]
	var other := free[1]
	var home_of_people := people()
	var names := _names()

	# Refused where it may not stand, and nothing moves.
	await _no_harm(ours)

	# Build, with the warnings accepted.
	var request := estate(ours)
	var quote := accept(request)
	print("INFO accepted warnings: ", quote["codes"])
	var before := state()
	var steps := CommandStack.get_undo_count()
	bills.clear()
	check(CommandStack.commit(BuildingProperty.command(request)), "build")
	await did("build", before, steps, int(quote["charge_cents"]))
	var ids := parcels.get_buildings_for(ours.id)
	check(ids.size() == 3 and _occupied(ours.id) and not _occupied(other.id), "ours is taken by three buildings, the other lot is vacant")
	check(people() == home_of_people, "no extra households")
	await look(ours_at(ours))
	await shot("life_%s_built" % mode)

	# Growth fills vacant lots, but neither ours nor a second time.
	await _grow(ours.id, ids)

	# Move to the other lot.
	if _occupied(other.id):
		CommandStack.clear()
		for id in parcels.get_buildings_for(other.id):
			lane.registry.remove(id)
			parcels.release_building(other.id, id)
	var house := lane.registry.get_instance(ids[0])
	var spot := other.get_centroid() + Vector2(-8, 0).rotated(turn_of(other))
	var turned := Transform3D(Basis(Vector3.UP, turn_of(ours) - turn_of(other)) * house.transform.basis, ground(spot.x, spot.y))
	var move := {"kind": &"relocate", "building_id": house.id, "transform": turned,
		"parcel_id": other.id, "registry": lane.registry, "terrain": TerrainService}
	quote = accept(move)
	before = state()
	steps = CommandStack.get_undo_count()
	bills.clear()
	check(CommandStack.commit(BuildingProperty.command(move)), "move: %s" % quote["reason"])
	await did("move", before, steps, int(quote["charge_cents"]))
	check(parcels.get_buildings_for(other.id) == ids and not _occupied(ours.id), "the same ids on the destination, the source is vacant")
	check(people() == home_of_people, "nobody moved in or out")
	check(_names() == names, "lot and community ids are the same")

	# Save and load with the residents.
	var saved := state()
	var stood := _standing()
	check(SaveService.save_slot(MINE) == OK, "saved")
	check(SaveService.load_slot(MINE) == OK, "loaded")
	await frames(30)
	var now := state()
	saved.erase("ground")
	now.erase("ground")
	check(saved["funds"] == now["funds"] and stood == _standing(), "property and lots are the same after loading")
	check(people() == home_of_people and _names() == names, "residents, lots and communities too")
	ours = parcels.get_parcel(ours.id)
	other = parcels.get_parcel(other.id)
	check(lane.registry.get_property(ids[0]).size() == 3, "garage and shed still belong to the house")
	await _grow(other.id, ids)

	# Demolish with the lot's undo.
	CommandStack.clear()
	before = state()
	bills.clear()
	check(CommandStack.commit(BuildingProperty.demolish(lane.registry, lane.registry.get_instance(ids[0]))), "demolish")
	check(not _occupied(other.id) and parcels.get_parcel(other.id) != null, "the lot is vacant and still there")
	check(CommandStack.undo(), "undo")
	same(before, "demolish: undo is exact")
	check(CommandStack.redo() and CommandStack.undo(), "once more")
	same(before, "demolish: undo is exact again")
	check(people() == home_of_people and _names() == names, "residents and ids as before")
	if mode == "generated":
		await _revise(ids, other.id)
	SaveService.delete_slot(MINE)


func ours_at(lot: ZoneParcel) -> Vector3:
	return ground(lot.get_centroid().x, lot.get_centroid().y)


func _fitting() -> Array[ZoneParcel]:
	var out: Array[ZoneParcel] = []
	for lot in lots():
		if bool(accept(estate(lot))["can_apply"]):
			out.append(lot)
			if out.size() == 4:
				break
	return out


func people() -> Array:
	var out: Array = [sim.get_household_count(), sim.get_agent_count()]
	for i in parcels.get_count():
		out.append(sim.get_parcel_population(i))
	return out


func _names() -> Array:
	return [parcels.get_parcels().map(func(l: ZoneParcel) -> Array: return [l.id, l.community_id]),
		parcels.get_communities().map(func(c: Dictionary) -> StringName: return c["id"])]


func _standing() -> String:
	var rows := {}
	for one in lane.registry.get_all():
		rows[one.id] = [_canon(one.blueprint.to_dict()), one.transform, one.parcel_id, one.primary_id]
	var sites := {}
	for lot in parcels.get_parcels():
		sites[lot.id] = [lot.get_building_ids(), lot.get_protected_building_ids(), lot.is_locked(), lot.get_polygon(), lot.community_id]
	return _canon([rows, sites])


func _occupied(lot: StringName) -> bool:
	return not parcels.get_buildings_for(lot).is_empty()


func _no_harm(lot: ZoneParcel) -> void:
	var clean := state()
	var steps := CommandStack.get_undo_count()
	bills.clear()
	# The lot changed after the quote.
	var request := estate(lot)
	request["expected_parcel_revision"] = parcels.get_parcel_revision(lot.id)
	var quote := accept(request)
	check(quote["can_apply"], "a fresh proposal fits: %s" % quote["reason"])
	parcels.touch(lot.id)
	check(BuildingLotPolicy.CODE_STALE_TARGET in BuildingProperty.quote(request)["codes"], "the changed lot is noticed")
	check(not CommandStack.commit(BuildingProperty.command(request)), "a stale proposal is refused")
	# Across the lot line, on a taken lot and outside every community.
	request = estate(lot)
	request["parts"][0]["anchor"] += Vector2(0, 200)
	check(not accept(request)["can_apply"] and not CommandStack.commit(BuildingProperty.command(request)), "outside the lot: %s" % BuildingProperty.quote(request)["reason"])
	for taken in parcels.get_parcels():
		if taken.get_building_ids().is_empty():
			continue
		request = estate(taken)
		check(not accept(request)["can_apply"] and not CommandStack.commit(BuildingProperty.command(request)), "on a taken lot: %s" % BuildingProperty.quote(request)["reason"])
		break
	check(bills.is_empty() and CommandStack.get_undo_count() == steps, "no bill, no step")
	same(clean, "refusals change nothing")
	await frames(1)


func _grow(lot: StringName, ids: Array[StringName]) -> void:
	var added := 0
	for cycle in 6:
		added += int(growth.run_cycle(true).get("placed", 0))
	await frames(4)
	var doubled := parcels.get_parcels().filter(func(l: ZoneParcel) -> bool:
		return l.get_building_ids().filter(func(id: StringName) -> bool: return lane.registry.get_instance(id) != null and lane.registry.get_instance(id).primary_id == &"").size() > 1)
	check(parcels.get_buildings_for(lot) == ids and doubled.is_empty(), "growth placed %d, none beside our property, no lot with two houses (%s)" % [added, growth.get_last_summary().get("reason", "")])


## A community drawn by the player and three lots drawn in it, one of them slanted.
func _draw_lots() -> void:
	parcels.add_community(PackedVector2Array([Vector2(-140, 20), Vector2(140, 20), Vector2(140, 120), Vector2(-140, 120)]), "Drawn")
	for outline: Array in [[Vector2(-110, 40), Vector2(-66, 40), Vector2(-66, 84), Vector2(-110, 84)],
			[Vector2(-50, 40), Vector2(0, 44), Vector2(-2, 90), Vector2(-52, 86)], [Vector2(20, 40), Vector2(66, 40), Vector2(66, 84), Vector2(20, 84)]]:
		var lot := ZoneParcel.new()
		lot.id = Ids.next(&"parcel")
		lot.zone = ZoneParcel.Zone.RESIDENTIAL
		lot.assign_polygon(PackedVector2Array(outline), 0.0)
		lot.community_id = parcels.community_for_outline(lot.get_polygon())
		check(CommandStack.commit(ZoneCommand.create(parcels, lot)), "a lot is drawn")
	await frames(20)


## Change the plan of the community around the property.
func _revise(ids: Array[StringName], lot: StringName) -> void:
	var root: Node = main.find_children("*", "CommunityRoot", true, false)[0]
	var book: Object = ServiceLocator.get_service(&"communities")
	var plan: Object = book.call("get_communities")[0]
	var steps := CommandStack.get_undo_count()
	var before := _standing()
	check(root.call("edit_community", plan.get("id")), "the community opens for a revision")
	await frames(6)
	var session: Object = root.get("session")
	# First a change that would reshape built lots, then one that leaves them alone.
	for change: Array in [[&"lot_width_m", 26.0], [&"lot_width_m", 32.0], [&"auto_grow", false]]:
		session.request_planner_action(&"set_param", {"key": change[0], "value": change[1]})
		if change[0] == &"lot_width_m" and change[1] == 32.0:
			continue
		session.evaluate_preview_now()
		session.request_planner_action(&"select_step", {"step": &"review"})
		session.request_planner_action(&"commit", {})
		session.request_planner_action(&"confirm_commit", session.get_commit_confirm())
		await frames(20)
		var went := CommandStack.get_undo_count() > steps
		check(went == (change[0] == &"auto_grow"), "revision of %s: %s" % [change[0], "built" if went else "refused"])
		if not went:
			check(_standing() == before, "a refused revision changes nothing")
	var done := CommandStack.get_undo_count() > steps
	if session.is_active():
		session.set_active(false)
	await frames(5)
	var home := parcels.get_parcel(lot)
	check(home != null and home.get_building_ids() == ids and lane.registry.get_property(ids[0]).size() == 3, "the property keeps its lot through a revision")
	check(home != null and home.community_id == plan.get("id") or home.community_id in parcels.get_communities().map(func(c: Dictionary) -> StringName: return c["id"]), "and a community")
	if done:
		check(CommandStack.undo(), "undo of the revision")
		check(_standing() == before, "every lot and building is back")
