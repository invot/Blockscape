extends "mix.gd"
## Saves with paths. keep.gd write | read | again | hurt | user
## A district with every surface, a garden path, a street cut by a path: written, read in a new
## process, opened twice, saved again; then the same file with its path data damaged.

const PLACE := &"gate-paths"


func run() -> void:
	match arg(1):
		"write": await _make_it()
		"read": await _read_it()
		"hurt": await _hurt()
		"user": await _user()


func _find() -> void:
	network = RoadService.get_network()
	root = main.find_children("*", "RoadRoot", true, false)[0]


func _make_it() -> void:
	await begin("meadow")
	_slope(0.03)
	await add_community(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	await frames(40)
	_find()
	for i in 7:
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([Vector2(-40, -75 + i * 6), Vector2(0, -73 + i * 6), Vector2(40, -75 + i * 6)]), "widths": PackedFloat32Array([1.0, 2.5, 1.4]), "surface": PathSurfaces.IDS[i], "curved": i % 2 == 0})
		check(plan["ok"] and CommandStack.commit(RoadCommand.new(network, plan)), "%s" % PathSurfaces.IDS[i])
	var over := PathPlan.stroke(network, {"grips": PackedVector2Array([Vector2(-10, -80), Vector2(-8, -30)]), "width": 1.6, "surface": &"concrete", "curved": false})
	check(over["ok"] and CommandStack.commit(RoadCommand.new(network, over)), "across all")
	var c := lots()[0].get_centroid()
	var garden := PathPlan.stroke(network, {"grips": PackedVector2Array([c, network.nearest_street(c, 80.0)["point"]]), "width": 1.4, "surface": &"flagstone", "curved": false})
	check(garden["ok"] and CommandStack.commit(RoadCommand.new(network, garden)), "a garden path")
	await calm()
	check(SaveService.save_slot(PLACE) == OK, "saved")
	var file := FileAccess.open(out_dir + "/paths_state.txt", FileAccess.WRITE)
	file.store_string(var_to_str(world()))
	file.close()


func _load_it() -> void:
	LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", PLACE)
	await start_main()
	GameClock.set_speed(0)
	await frames(120)
	parts()
	_find()
	await calm()


func _read_it() -> void:
	await _load_it()
	var want: Dictionary = str_to_var(FileAccess.get_file_as_string(out_dir + "/paths_state.txt"))
	compare(want, world(), "a new process")
	await audit("after the load")
	for i in 2:
		check(SaveService.load_slot(PLACE) == OK, "opened again, %d" % (i + 1))
		await frames(90)
		parts()
		_find()
		await calm()
		compare(want, world(), "opened again, %d" % (i + 1))
		await audit("opened again")
	check(SaveService.save_slot(PLACE) == OK and SaveService.load_slot(PLACE) == OK, "saved over and loaded")
	await frames(90)
	parts()
	_find()
	await calm()
	compare(want, world(), "saved again")
	# Go on building: a path and its undo.
	var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([Vector2(12, -80), Vector2(14, -28)]), "width": 1.6, "surface": &"boardwalk", "curved": false})
	check(plan["ok"] and CommandStack.commit(RoadCommand.new(network, plan)), "a new path over the loaded ones")
	await calm()
	CommandStack.undo()
	await calm()
	compare(want, world(), "new path undone")
	print("RESULT keep read: %d faults" % faults)


## Damage one thing at a time in a copy of the saved data.
func _hurt() -> void:
	await _load_it()
	var clean := network.capture_state().duplicate(true)
	var whole := SaveService.collect_save()
	print("INFO save is ", whole.get_class() if whole is Object else typeof(whole))
	var first := -1
	for i in clean["segments"].size():
		if clean["segments"][i].has("path_id") and clean["segments"][i].get("widths") != null:
			first = i
			break
	print("INFO a saved piece: ", str(clean["segments"][first]).left(500))
	var harm := {
		"no widths": func(r: Dictionary) -> void: r.erase("widths"),
		"too few widths": func(r: Dictionary) -> void: r["widths"] = PackedFloat32Array([2.0]),
		"NAN width": func(r: Dictionary) -> void: r["widths"] = PackedFloat32Array([NAN, INF, -4.0]),
		"widths are text": func(r: Dictionary) -> void: r["widths"] = "wide",
		"handles far away": func(r: Dictionary) -> void: r["handles"] = PackedInt32Array([-5, 900, 3]),
		"handles are a number": func(r: Dictionary) -> void: r["handles"] = 7,
		"path id is a number": func(r: Dictionary) -> void: r["path_id"] = 12,
		"no path id": func(r: Dictionary) -> void: r.erase("path_id"),
		"a lot that is gone": func(r: Dictionary) -> void: r["lot_id"] = "parcel_nowhere",
		"lot is a list": func(r: Dictionary) -> void: r["lot_id"] = [1],
		"surface unknown": func(r: Dictionary) -> void: r["profile"]["surface"] = "lava",
		"surface is a number": func(r: Dictionary) -> void: r["profile"]["surface"] = 3,
		"edge unknown": func(r: Dictionary) -> void: r["profile"]["edge"] = "gold",
		"no profile": func(r: Dictionary) -> void: r["profile"] = {},
		"one point": func(r: Dictionary) -> void: r["points" if r.has("points") else "control_points"] = [],
		"node is gone": func(r: Dictionary) -> void: r["a"] = "node_nowhere",
	}
	for what: String in harm:
		var state := clean.duplicate(true)
		(harm[what] as Callable).call(state["segments"][first])
		var result := RoadService.load_state(state)
		await calm()
		var ribs := root.ribbons.get_ribbons(GridManager.get_bounds())
		var bad := 0
		for row in ribs:
			for k in ["offsets", "half_widths"]:
				for v: float in row[k]:
					bad += int(not is_finite(v) or v < -50 or v > 50)
		var h := TerrainService.get_surface_height_at(0, -73)
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([Vector2(20, -80), Vector2(21, -30)]), "width": 1.6, "surface": &"brick", "curved": false})
		var built: bool = plan["ok"] and CommandStack.commit(RoadCommand.new(network, plan))
		await calm()
		if built:
			CommandStack.undo()
			await calm()
		var again := RoadService.load_state(network.capture_state().duplicate(true))
		await calm()
		check(bad == 0 and is_finite(h) and again == OK, "%s: load %s, %d of %d pieces, %d ribbons, bad numbers %d, new path %s, saved again %s" % [what, error_string(result), network.get_segment_count(), clean["segments"].size(), ribs.size(), bad, built, error_string(again)])
	check(RoadService.load_state(clean.duplicate(true)) == OK, "the clean one again")
	await calm()
	await audit("after all the damage")
	print("RESULT keep hurt: %d faults" % faults)


func _user() -> void:
	await start_sandbox()
	for name in DirAccess.get_files_at("user://saves"):
		if not name.ends_with(".res"):
			continue
		var path := "user://saves/" + name
		var bytes := FileAccess.get_file_as_bytes(path)
		var results := []
		for i in 2:
			results.append(error_string(SaveService.load_from(path)))
			await frames(20)
		parts()
		_find()
		await calm()
		if results[1] == "OK":
			await audit(name)
		print("INFO %s (%d bytes): %s, buildings %d, lots %d, roads %d, file untouched %s" % [name, bytes.size(), results, lane.registry.get_count(), parcels.get_count(), network.get_segment_count(), bytes == FileAccess.get_file_as_bytes(path)])
	print("RESULT keep user: %d faults" % faults)
