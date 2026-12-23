extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## saves.gd write (old tree) : painted cover and a house, saved, with a digest beside it
## saves.gd read             : opened by this tree, compared key for key, saved again
## saves.gd user             : every save in the throwaway folder (a copy of the player's)

const SLOT := &"gate-old"


func run() -> void:
	match arg(1):
		"write": await _write()
		"read": await _read()
		"user": await _user()


func _canon(value: Variant) -> String:
	if value is Dictionary:
		var rows := PackedStringArray()
		for k: Variant in value:
			rows.append(str(k) + "=" + _canon(value[k]))
		rows.sort()
		return "{%s}" % ",".join(rows)
	if value is Array:
		var items := PackedStringArray()
		for item: Variant in value:
			items.append(_canon(item))
		return "[%s]" % ",".join(items)
	return var_to_str(value)


func sections() -> Dictionary:
	return {"terrain": TerrainService.get_canvas().save_state(), "buildings": lane.registry.save_state(), "parcels": parcels.save_state()}


## Painted trees with their places.
func trees() -> Array:
	var out := []
	var plants: Node = main.find_children("LandscapePlants", "", true, false)[0]
	for key: Vector2i in plants.get("_tiles"):
		var holder: Node = plants.get("_tiles")[key]
		if holder == null:
			continue
		var seen := {}
		for node in holder.find_children("*", "MultiMeshInstance3D", true, false):
			var mesh := (node as MultiMeshInstance3D).multimesh
			for i in mesh.instance_count:
				seen[mesh.get_instance_transform(i).origin.snapped(Vector3(0.05, 100, 0.05))] = true
		out.append_array(seen.keys())
	return out


func _write() -> void:
	await start_sandbox()
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	build_on(lots()[0], cottage())
	for row: Array in [[Rect2(-100, -100, 60, 60), 1], [Rect2(-30, -100, 40, 60), 4], [Rect2(20, -100, 40, 60), 3], [Rect2(70, -100, 40, 60), 2], [Rect2(-100, -30, 60, 40), 5]]:
		await paint_cover(row[0], row[1])
	print("INFO saved ", SaveService.save_slot(SLOT))
	var file := FileAccess.open(out_dir + "/old_save.txt", FileAccess.WRITE)
	file.store_string(var_to_str({"sections": sections(), "trees": trees()}))


func _read() -> void:
	LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", SLOT)
	await start_main()
	GameClock.set_speed(0)
	await frames(200)
	var old: Dictionary = str_to_var(FileAccess.get_file_as_string(out_dir + "/old_save.txt"))
	var now := sections()
	for name: String in now:
		check(_canon(now[name]) == _canon(old["sections"][name]), "old save: %s is the same, key for key" % name)
	var here := {}
	for p: Vector3 in trees():
		here[p] = true
	var kept := (old["trees"] as Array).filter(func(p: Vector3) -> bool: return here.has(p)).size()
	print("INFO painted plants: %d before, %d now, %d in the same place" % [old["trees"].size(), here.size(), kept])
	var camera := main.get_node("%RTSCamera3D") as RTSCamera3D
	camera.set_view(Vector3(-20, 0, -50), 20.0, 45.0, 110.0)
	await frames(120)
	await shot("old_save")
	check(SaveService.save_slot(SLOT) == OK, "saved again")
	check(_canon(sections()["terrain"]) == _canon(old["sections"]["terrain"]), "terrain and paint still the same")


func _user() -> void:
	await start_sandbox()
	var names := DirAccess.get_files_at("user://saves")
	for name in names:
		if not name.ends_with(".res"):
			continue
		var path := "user://saves/" + name
		var bytes := FileAccess.get_file_as_bytes(path)
		var result := SaveService.load_from(path)
		await frames(20)
		print("INFO %s (%d bytes): %s, buildings %d, lots %d, file untouched %s" % [name, bytes.size(), error_string(result), lane.registry.get_count(), parcels.get_count(), FileAccess.get_file_as_bytes(path) == bytes])
	await shot("user_last")
