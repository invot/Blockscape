extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Can a refused district be opened again? Works on a COPY, given as an absolute path, and writes only
## to user:// (a scratch APPDATA). refused.gd <copy.res> [lots|without]:
## lots gives every building without a lot one of its own, without leaves those buildings out.


func run() -> void:
	var path := arg(1)
	check(path.contains("scratchpad"), "a copy in the scratch folder")
	if not path.contains("scratchpad"):
		return
	await start_sandbox(false)
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text")))
	var game := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	print("INFO save version ", game.save_version, ", upgrade ", SaveMigration.upgrade(game, SaveService.SAVE_VERSION))
	for id: Variant in game.sections:
		var section: Variant = game.sections[id]
		print("INFO section %s v%d: %s" % [id, game.get_provider_version(id), (section as Dictionary).keys().map(func(k: Variant) -> String: return "%s%s" % [k, "[%d]" % section[k].size() if section[k] is Array else ""]) if section is Dictionary else type_string(typeof(section))])
	print("INFO plain load: ", SaveService.load_from(path))
	var zoning: Dictionary = game.sections[&"parcels"]
	var box := Rect2()
	for lot: Dictionary in zoning["parcels"]:
		var around := ZoneGeom.bounds(lot["polygon"])
		box = around if not box.has_area() else box.merge(around)
		print("INFO lot %s community '%s' %s buildings %s" % [lot["id"], lot.get("community_id", ""), around, lot.get("building_ids", [])])
	for row: Dictionary in game.sections[&"buildings"]["instances"]:
		print("INFO building %s on %s primary '%s'" % [row.get("id"), row.get("parcel_id"), row.get("primary_id", "")])
	print("INFO lots reach over ", box, " of the map ", GridManager.get_bounds())
	print("INFO a lot row: ", zoning["parcels"][3])
	var homes: Array = game.sections[&"buildings"]["instances"]
	var taken: Array = (zoning["parcels"] as Array).map(func(l: Dictionary) -> PackedVector2Array: return l["polygon"])
	var made: Array[Dictionary] = []
	for row: Dictionary in homes:
		var home := BuildingInstance.from_dict(row)
		if home.parcel_id != &"":
			continue
		var foot := ZoneGeom.bounds(home.get_footprint_world())
		var near := foot.grow(1.0).intersection(GridManager.get_bounds())
		var poly := PackedVector2Array([near.position, Vector2(near.end.x, near.position.y), near.end, Vector2(near.position.x, near.end.y)])
		var hits := taken.filter(func(t: PackedVector2Array) -> bool: return not Geometry2D.intersect_polygons(t, poly).is_empty()).size()
		print("INFO %s stands at %s, a lot 1 m around it meets %d others" % [home.id, foot, hits])
		taken.append(poly)
		box = box.merge(near)
		var lot: Dictionary = (zoning["parcels"][3] as Dictionary).duplicate(true)
		lot["id"] = "parcel_r%d" % made.size()
		lot["polygon"] = poly
		lot["building_ids"] = [String(home.id)]
		made.append({"lot": lot, "home": String(home.id)})
	# One community around every lot, in the copy's own data; nothing else changes.
	var r := box.grow(6.0).intersection(GridManager.get_bounds())
	var fixed := game.duplicate(true) as SaveGame
	(fixed.sections[&"parcels"] as Dictionary)["communities"] = [{"id": &"community_recovered", "name": "Recovered", "polygon": PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])}]
	if arg(2) == "lots":
		for row in made:
			(fixed.sections[&"parcels"]["parcels"] as Array).append(row["lot"])
			for home: Dictionary in fixed.sections[&"buildings"]["instances"]:
				if str(home["id"]) == row["home"]:
					home["parcel_id"] = row["lot"]["id"]
	elif arg(2) == "without":
		fixed.sections[&"buildings"]["instances"] = (fixed.sections[&"buildings"]["instances"] as Array).filter(func(h: Dictionary) -> bool: return str(h.get("parcel_id", "")) != "")
	fixed.sections.erase(&"utilities") # empty, and this build has no such service: it alone makes a load report a failure
	var said: String = lane.registry.district_load_problem(fixed.sections)
	print("RESULT with one community around the lots: ", "accepted" if said.is_empty() else said)
	var code := SaveService.apply_save(fixed)
	await frames(90)
	print("RESULT load %d: %d lots, %d buildings, %d streets, %d cents" % [code, parcels.get_parcels().size(), lane.registry.get_all().size(), RoadService.get_segments().size(), EconomyManager.get_balance_cents()])
	if code == OK:
		check(SaveService.save_slot(&"recovered") == OK and SaveService.load_slot(&"recovered") == OK, "saved under a new name and opened again")
		await frames(60)
		check(lane.registry.get_all().size() == (fixed.sections[&"buildings"]["instances"] as Array).size(), "every building of the repaired copy is back")
