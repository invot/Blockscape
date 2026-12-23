extends "property.gd"
## saves.gd write  : run on a copy of the wave-start tag; builds four lone buildings and saves
## saves.gd read   : this tree opens that save, must keep every byte of the buildings, then edits
## saves.gd broken : damaged properties are refused and the file and the city stay as they are

const OLD := &"bm35-old"


func run() -> void:
	EventBus.transaction_posted.connect(func(cents: int, _why: String) -> void: bills.append(cents))
	match arg(1):
		"read": await _read()
		"broken": await _broken()


func _path(slot: StringName) -> String:
	return SaveSlots.path_for(slot)


func _read() -> void:
	LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", OLD)
	await start_main()
	GameClock.set_speed(0)
	await frames(30)
	var file := load(_path(OLD)) as SaveGame
	var rows: Array = file.sections[&"buildings"]["instances"]
	check(rows.size() == 4 and lane.registry.get_count() == 4, "a save from before Wave 3 opens with its %d buildings" % rows.size())
	check(not (rows[0] as Dictionary).has("primary_id"), "it was written without primary_id")
	check(_canon(lane.registry.save_state()) == _canon(file.sections[&"buildings"]), "saving it again writes the same buildings, key for key")
	check(_canon(parcels.save_state()) == _canon(file.sections[&"parcels"]), "and the same lots")
	check(EconomyManager.get_balance_cents() == int(file.sections[&"economy"]["balance_cents"]), "and the same money")
	await look(lane.registry.get_all()[0].transform.origin, 60.0)
	await shot("s1_old_save")
	# Give an old house a garage.
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(100_000_000)
	var made := false
	for home in lane.registry.get_all():
		if made:
			break
		var lot := parcels.get_parcel(home.parcel_id)
		for along in range(-14, 15, 2):
			for side in range(-8, 9, 4):
				if made:
					continue
				var part := fresh_part(shell("Shed", 3, 3, 1, &"cottage"), lot, Vector2(along, side), "shed")
				part["primary_id"] = home.id
				part["registry"] = lane.registry
				part["terrain"] = TerrainService
				var quote := accept(part)
				if not bool(quote["can_apply"]):
					continue
				var before := state()
				bills.clear()
				made = CommandStack.commit(BuildingProperty.command(part))
				if made:
					check(lane.registry.get_property(home.id).size() == 2, "an old house takes a shed")
					await did("shed for an old house", before, 0, int(quote["charge_cents"]))
	check(made, "a shed was placed")


func _broken() -> void:
	await start_sandbox(false)
	await frames(10)
	var good := load(_path(SLOT)) as SaveGame
	var rows: Array = good.sections[&"buildings"]["instances"]
	var garage := -1
	var house := -1
	for i in rows.size():
		if str(rows[i].get("primary_id", "")) != "":
			garage = i
	for i in rows.size():
		if str(rows[i]["id"]) == str(rows[garage]["primary_id"]):
			house = i
	var other := ""
	for row: Dictionary in rows:
		if str(row.get("primary_id", "")) == "" and row["id"] != rows[house]["id"]:
			other = str(row["id"])
	var cases := {
		"a garage whose house is missing": func(list: Array) -> void: list.remove_at(house),
		"a garage that names a house nobody knows": func(list: Array) -> void: list[garage]["primary_id"] = "bld_zz",
		"a garage that names a house on another lot": func(list: Array) -> void: list[garage]["primary_id"] = other,
		"a garage that names itself": func(list: Array) -> void: list[garage]["primary_id"] = list[garage]["id"],
		"a garage that claims to be a house": func(list: Array) -> void: list[garage].erase("primary_id"),
	}
	var before := state()
	var number := 0
	for what: String in cases:
		# A slot of its own each time: SaveService trusts a path it wrote in this session.
		number += 1
		var slot := StringName("bm35-broken-%d" % number)
		var game := good.duplicate(true) as SaveGame
		game.sections = bytes_to_var(var_to_bytes(good.sections))
		(cases[what] as Callable).call(game.sections[&"buildings"]["instances"])
		var path := _path(slot)
		ResourceSaver.save(game, path)
		var bytes := FileAccess.get_file_as_bytes(path)
		var said: Array = []
		var hear := func(notice: Dictionary) -> void: said.append(str(notice.get("text", "")))
		EventBus.notice_posted.connect(hear)
		var result := SaveService.load_slot(slot)
		EventBus.notice_posted.disconnect(hear)
		check(result != OK, "%s is refused (%d): %s" % [what, result, said])
		same(before, "%s: the city on screen is untouched" % what)
		check(FileAccess.get_file_as_bytes(path) == bytes, "%s: the file is untouched" % what)
		SaveService.save_slot(slot)
		var kept := false
		for name in DirAccess.get_files_at(path.get_base_dir()):
			kept = kept or FileAccess.get_file_as_bytes(path.get_base_dir().path_join(name)) == bytes
		check(kept, "%s: saving over it keeps the old file somewhere" % what)
		for name in DirAccess.get_files_at(path.get_base_dir()):
			if name.contains("broken"):
				DirAccess.remove_absolute(path.get_base_dir().path_join(name))
	# Rows in another order are fine.
	var game := good.duplicate(true) as SaveGame
	game.sections = bytes_to_var(var_to_bytes(good.sections))
	(game.sections[&"buildings"]["instances"] as Array).reverse()
	check(SaveService.apply_save(game) == OK and lane.registry.get_count() == rows.size(), "garages listed before their houses load")
	await frames(30)
