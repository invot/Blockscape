extends "gate.gd"
## A house with an automatic, a changed, a locked and a closed door moved to another lot, with a
## fence it came through. moved.gd <seed>

func run() -> void:
	await setup(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	dice.seed = int(arg(1, "1"))
	var free := lots()
	var home := build_on(free[1 + dice.randi() % 3], design("House", [[Rect2(0, 0, 16, 8), 0, 2, {"roof": "gable"}]]))
	var c := Vector2(home.transform.origin.x, home.transform.origin.z)
	var ring := home.get_footprint_world()
	var long := 0
	for i in ring.size():
		if ring[i].distance_to(ring[(i + 1) % ring.size()]) > 15.0:
			var m := (ring[i] + ring[(i + 1) % ring.size()]) * 0.5
			if long == 0 or m.distance_to(c) > 0.0:
				long = i + 1
	var a := ring[long - 1]
	var b := ring[long % ring.size()]
	var n := (b - a).normalized().orthogonal()
	n = n if n.dot(a - c) > 0 else -n
	CommandStack.clear()
	var line := PackedVector2Array([a + n * 3.5, b + n * 3.5])
	if fencer.refusal(line).is_empty():
		CommandStack.commit(fences.build_fence(&"picket", 1.0, line))
	for share: float in [0.12, 0.37, 0.62, 0.87]:
		var foot := a.lerp(b, share)
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([foot + n * 6, foot + n * 0.05]), "width": 1.1, "curved": false, "surface": &"brick", "edge": &""})
		check(plan["ok"] and CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(network, plan))), "a path to %.2f %s" % [share, plan.get("reason", "")])
	await calm()
	var rows: Array = homes_links.get_links(home.id)
	print("INFO doors ", brief(rows))
	check(rows.size() == 4, "four doors")
	check(homes_links.link_action(home.id, int(rows[1]["id"]), &"customize", {"width_m": float(rows[1]["width_m"]) + 0.3}), "one changed")
	check(homes_links.link_action(home.id, int(rows[2]["id"]), &"lock"), "one locked")
	check(homes_links.link_action(home.id, int(rows[3]["id"]), &"disable"), "one closed")
	await calm()
	print("INFO before ", brief(homes_links.get_links(home.id)))
	var bare := home.get_footprint_world()
	await open_book()
	for way in 2:
		var goal: ZoneParcel = null
		for lot in lots():
			if lot.get_building_ids().is_empty() and lot.id != home.parcel_id and (goal == null or dice.randf() < 0.4):
				goal = lot
		var target := goal.get_centroid()
		var move := {"kind": &"relocate", "building_id": home.id, "transform": Transform3D(home.transform.basis, ground(target.x, target.y)), "parcel_id": goal.id, "from_parcel_id": home.parcel_id, "registry": lane.registry, "terrain": TerrainService}
		var offer := accept(move)
		if not bool(offer["can_apply"]):
			print("INFO move refused ", offer.get("reason"))
			continue
		var command := BuildingProperty.command(move)
		var price := -command.cost_cents
		check(CommandStack.commit(command), "moved %s" % _last_notice)
		await book("moved %d" % way, price)
		home = lane.registry.get_instance(home.id)
		var now: Array = homes_links.get_links(home.id)
		print("INFO after ", brief(now))
		check(now.filter(func(r: Dictionary) -> bool: return str(r["state"]) == "auto").is_empty(), "no automatic door came along")
		check(now.filter(func(r: Dictionary) -> bool: return str(r["state"]) in ["custom", "locked"]).size() == 2, "the changed and the locked door came along")
		if way == 0:
			for path in network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_path() and s.profile.is_surfaced()):
				CommandStack.commit(LinkedEdit.wrap(RemoveRoadCommand.new(network, path.id)))
				await book("an old path gone")
			print("INFO without the paths ", brief(homes_links.get_links(home.id)))
	await travel(2)
	var end := world()
	check(SaveService.save_slot(&"moved") == OK and SaveService.load_slot(&"moved") == OK, "saved and loaded")
	await frames(60)
	parts()
	network = RoadService.get_network()
	bind()
	await calm()
	compare(end, world(), "after a load")
	print("RESULT moved %s, faults %d" % [arg(1), faults])
