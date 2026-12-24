extends "base.gd"
## Refusals and hosts through the real builder and Apply, and moving on a slope. Args: 100, fall.

func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	var free := lots()
	var lot := free[2]
	slope(float(arg(2, "-0.05")), lot)
	await frames(60)
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	_start = session.plan.to_dict()

	# 1 Past the lot line, by the depth handle; the Apply button is really pressed.
	await view(0.5, 0.75, 30.0, Vector3(5, 1.5, -2))
	await place(&"porch_open", Vector3(5.4, 1.5, 0))
	var id := session.selected_attachment
	var out := Vector2.ZERO
	var from := Vector2.ZERO
	for handle: Dictionary in builder._handles:
		if handle.get("edit") == "depth":
			from = at_plan(handle["at"])
			out = at_plan(handle["at"] + Vector3(handle["out"].x, 0, handle["out"].y) * 9.0)
	check(from != Vector2.ZERO, "depth handle")
	await drag(from, out, "c_past_drag")
	say(id)
	await try_apply("past the lot")
	await shot("c_past_refused")
	await back()

	# 2 No support, too long a span, blocked door.
	for one: Array in [[&"deck_upper", {"depth_m": 4.0, "columns": "none"}, "no support"], [&"balcony_plain", {"depth_m": 3.5, "columns": "none"}, "long brackets"], [&"deck_upper", {"lift_m": -1.4}, "over a door"]]:
		await place(one[0], Vector3(5.4, 4.6 if one[0] != &"porch_open" else 1.5, 0))
		id = session.selected_attachment
		if id == 0:
			print("INFO %s: not placed: %s" % [one[2], session.get_snapshot().get("message", "")])
			continue
		for field: String in one[1]:
			session.request_action(&"set_attachment", {"key": field, "value": one[1][field]})
		await frames(15)
		print("INFO %s: %s row %s" % [one[2], issues_of(id), session.plan.platform(id)["row"]["params"]])
		if issues_of(id).any(func(t: String) -> bool: return t.contains("/blocking")):
			await try_apply(one[2])
		await back()

	# 3 The part goes away under a porch and a balcony; a wall goes when a part covers it.
	await leave()
	lot = free[4]
	home_id = build_on(lot, styled([[Rect2(0, 0, 6, 10), 0, 2, {}], [Rect2(6, 4, 7, 6), 0, 1, {}]])).id
	open(lot.id)
	await frames(60)
	_start = session.plan.to_dict()
	await view(0.6, 0.5, 28.0, Vector3(6, 1.5, 3))
	await place(&"porch_covered", Vector3(9.5, 1.5, 4))
	id = session.selected_attachment
	await place(&"balcony_plain", Vector3(3.0, 4.6, 0))
	var other := session.selected_attachment
	check(id != 0 and other != 0 and id != other, "porch on the wing, balcony on the house")
	for part: Array in [[Vector3(3, 1.5, 0), other, "house"], [Vector3(12.6, 2.2, 4), id, "wing"]]:
		var all := session.plan.to_dict()
		session.select_attachment(0)
		session.select_mass(0)
		await click(at_plan(part[0]))
		await frames(10)
		print("INFO selected part ", session.selected)
		key(KEY_DELETE)
		await frames(25)
		print("INFO %s deleted: parts %d attachments %s" % [part[2], session.plan.masses.size(), session.plan.platforms().map(func(s: Dictionary) -> Array: return [s["id"], s["status"], (s["issues"] as Array).map(func(i: Dictionary) -> String: return "%s: %s %s" % [i["code"], i["reason"], i["remedy"]])])])
		check(session.plan.platform(part[1]).get("status") == AttachmentRules.LOST, "it is lost, not gone or moved")
		await frames(15)
		print("INFO status ", session.site_status, " price of the lost one ", session.plan.platform(part[1]).get("cents"))
		await shot("c_%s_gone" % part[2])
		key(KEY_Z, true)
		await frames(10)
		check(session.plan.to_dict() == all, "one Ctrl+Z brings it back")
	await back()

	# 4 An inside corner and a deck of its own on the lawn.
	await view(0.6, 0.6, 28.0, Vector3(7, 1.5, 3))
	for spot: Array in [[&"porch_covered", Vector3(8.5, 1.5, 4)], [&"porch_wrap", Vector3(8.5, 1.5, 4)], [&"deck_raised", Vector3(8.5, 1.5, 4)]]:
		await place(spot[0], spot[1])
		id = session.selected_attachment
		say(id)
		print("INFO corner %s faces %s" % [spot[0], session.plan.platform(id).get("faces", [])])
		session.select_attachment(0)
		await frames(10)
		await shot("c_corner_%s" % spot[0])
		await back()
	session.request_action(&"set_attachment_tool", {"preset": &"deck_raised"})
	await view(PI + 0.4, 0.9, 30.0, Vector3(6, 0.5, 14))
	await drag(at_plan(Vector3(3, 0, 15)), at_plan(Vector3(7, 0, 18)))
	id = session.selected_attachment
	check(id != 0 and session.plan.platform(id)["kind"] == AttachmentRules.GROUND, "a deck of its own")
	say(id)
	print("INFO own deck ", issues_of(id))
	await view(0.5, 0.45, 30.0, Vector3(6, 1.5, 3))
	await place(&"porch_covered", Vector3(3.0, 1.5, 0))
	await place(&"balcony_plain", Vector3(3.0, 4.6, 0))
	await view(0.5, 0.45, 32.0, Vector3(6, 1.5, 5))
	await shot("c_corner_house")

	# 5 Applied, relocated on the slope, undone to the cent.
	var money := funds()
	await try_apply("house with porch, balcony and own deck", true)
	await leave()
	await moves(lot)
	print("RESULT cases faults %d" % faults)


func moves(lot: ZoneParcel) -> void:
	var house := home()
	check(rows_of(home_id).size() == 3, "three stand here")
	var goal: ZoneParcel = null
	for other in lots():
		if absf(other.get_centroid().y - lot.get_centroid().y) > 20.0:
			goal = other
			break
	var target := goal.get_centroid()
	var before := house.blueprint.blocks.duplicate(true)
	var cost_before := house.blueprint.calculate_base_cost()
	var turned := Basis(Vector3.UP, atan2(goal.frontage_dir.x, goal.frontage_dir.y) - atan2(lot.frontage_dir.x, lot.frontage_dir.y)) * house.transform.basis
	var move := {"kind": &"relocate", "building_id": house.id, "transform": Transform3D(turned, Vector3(target.x, TerrainService.get_height_at(target.x, target.y), target.y)), "parcel_id": goal.id, "from_parcel_id": house.parcel_id, "registry": lane.registry, "terrain": TerrainService}
	var offer := LiveLotQuote.compute(move)
	var known: Array = offer.get("issues", []).map(func(i: Dictionary) -> StringName: return StringName(str(i.get("code", ""))))
	move["acknowledged"] = known
	offer = LiveLotQuote.compute(move)
	print("INFO move offer apply %s charge %s reason %s" % [offer.get("can_apply"), offer.get("charge_cents"), offer.get("reason")])
	var was := funds()
	var command: EditorCommand = BuildingProperty.command(move)
	var ok := CommandStack.commit(command)
	await frames(30)
	check(ok, "moved")
	if ok:
		var after := home().blueprint.blocks
		print("INFO moved: paid %d, worth %d -> %d, ground changed %s" % [was - funds(), cost_before, home().blueprint.calculate_base_cost(), after.get("attachment_ground") != before.get("attachment_ground")])
		check(was - funds() == int(offer["charge_cents"]), "paid what was said")
		check(after["attachments"] == before["attachments"], "all three came along")
		await far_look(home().transform.origin + Vector3(0, 1.5, 0), atan2(goal.frontage_dir.x, -goal.frontage_dir.y) + 0.5, 20.0, 8.0)
		await shot("c_moved")
		key(KEY_Z, true)
		await frames(20)
		check(funds() == was and home().blueprint.blocks == before, "undone to the cent (%d)" % (funds() - was))
	# As a template on another slope.
	var copy := home().blueprint.duplicate_deep() if home().blueprint.has_method("duplicate_deep") else home().blueprint.duplicate(true)
	copy.id = &"copy_of_it"
	var placer: BuildingPlacer = lane.placer if "placer" in lane else null
	print("INFO placer ", placer)
	var plan := BlockPlan.from_dict(copy.blocks)
	var spots := lots()
	var third := build_on(spots[spots.size() / 2], plan)
	check(third != null and third.blueprint.blocks["attachments"].size() == 3, "the copy stands on another slope")
	if third != null:
		print("INFO copy worth ", third.blueprint.calculate_base_cost(), " original ", cost_before)


func place(preset: StringName, at: Vector3) -> void:
	session.select_attachment(0)
	session.request_action(&"set_attachment_tool", {"preset": preset})
	await frames(4)
	var had: int = session.plan.attachments.size()
	await click(at_plan(at))
	await frames(12)
	var id := session.selected_attachment if session.plan.attachments.size() > had else 0
	if session.tool == &"attach":
		session.request_action(&"set_tool", {"value": &"build"})
	await reselect(id)


## Undo until the draft is what stands in the city.
func back() -> void:
	for i in 40:
		if session.plan.to_dict() == _start:
			return
		key(KEY_Z, true)
		await frames(4)
	check(false, "undone back to the standing house")


var _start := {}


## Press Apply; `works` says whether it may.
func try_apply(what: String, works := false) -> void:
	await frames(20)
	var money := funds()
	var was := home().blueprint.blocks.duplicate(true)
	var count := CommandStack.get_undo_count()
	print("INFO %s: button '%s' disabled %s; status %s" % [what, hud._primary.text, hud._primary.disabled, session.site_status])
	for i in 2:
		if not hud._primary.disabled and home().blueprint.blocks == was:
			await click(hud._primary.get_global_rect().get_center())
			await frames(40)
	if works:
		check(home().blueprint.blocks != was and funds() < money, "%s: applied for %d" % [what, money - funds()])
	else:
		check(home().blueprint.blocks == was and funds() == money and CommandStack.get_undo_count() == count, "%s: nothing built, nothing paid" % what)
