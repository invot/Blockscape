extends "res://agent-runs/build-mode/wave-4/BM4.5.evidence/probe/saves.gd"
## oldsave.gd write (tree of tag build-mode-wave-5-start) | read (this tree). A community, a
## house, painted cover, an old footpath crossing a slope. Same throwaway folder: KEEP.


func _heights() -> Array:
	var out := []
	for z in range(-95, 100, 3):
		for x in range(-95, 100, 3):
			out.append(snappedf(TerrainService.get_height_at(x, z), 0.0001))
	return out


func _roads() -> Array:
	var out := []
	for segment in RoadService.get_segments():
		out.append([String(segment.id), segment.control_points, segment.profile.kind, segment.get_total_width()])
	return out


func _pieces() -> Array:
	var gardens: Node = main.find_children("LotGardens", "", true, false)[0]
	var out := []
	for batch: Dictionary in (gardens.get("_placed") as Dictionary).values():
		for pose: Transform3D in batch["transforms"]:
			out.append("%s %s" % [batch["kind"], pose.origin.snapped(Vector3(0.01, 100, 0.01))])
	out.sort()
	return out


func _write() -> void:
	await start_sandbox()
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	build_on(lots()[0], cottage())
	await paint_cover(Rect2(-100, -100, 60, 60), 1)
	var network := RoadService.get_network()
	var profile := RoadProfileLibrary.new(false).get_profile(&"walkway")
	print("INFO old footpath profile: ", profile)
	var line := PackedVector3Array()
	for p: Vector2 in [Vector2(-20, 0), Vector2(0, 8), Vector2(25, 0)]:
		line.append(Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y))
	network.add_segment(network.add_node(line[0]).id, network.add_node(line[2]).id, profile, line)
	await frames(200)
	print("INFO saved ", SaveService.save_slot(SLOT))
	var file := FileAccess.open(out_dir + "/old_save.txt", FileAccess.WRITE)
	file.store_string(var_to_str({"sections": sections(), "trees": trees(), "heights": _heights(), "roads": _roads(), "pieces": _pieces()}))
	await _look("before")


func _read() -> void:
	await super()
	var old: Dictionary = str_to_var(FileAccess.get_file_as_string(out_dir + "/old_save.txt"))
	var worst := 0.0
	var differ := 0
	var fresh := _heights()
	for i in fresh.size():
		worst = maxf(worst, absf(fresh[i] - old["heights"][i]))
		differ += int(fresh[i] != old["heights"][i])
	print("INFO heights: %d of %d differ, by at most %.7f m" % [differ, fresh.size(), worst])
	check(worst < 0.00001, "every sampled height is the same (within the rounding of the text file)")
	var roads := _roads()
	check(roads.size() == old["roads"].size(), "%d roads and paths" % old["roads"].size())
	for i in maxi(roads.size(), old["roads"].size()):
		var a: Array = roads[i] if i < roads.size() else []
		var b: Array = old["roads"][i] if i < old["roads"].size() else []
		var same: bool = a.size() == b.size() and a[0] == b[0] and a[2] == b[2] and is_equal_approx(a[3], b[3]) and a[1].size() == b[1].size()
		if same:
			for k in a[1].size():
				same = same and (a[1][k] as Vector3).distance_to(b[1][k]) < 0.0001
		check(same, "road %s is the same" % [b[0] if not b.is_empty() else "?"])
		if not same:
			print("INFO road differs: now %s | before %s" % [a, b])
	var now := _pieces()
	var lost := (old["pieces"] as Array).filter(func(row: String) -> bool: return not now.has(row))
	var new_ones := now.filter(func(row: String) -> bool: return not old["pieces"].has(row))
	print("INFO garden pieces %d before, %d now; gone %s; new %s" % [old["pieces"].size(), now.size(), lost, new_ones])
	await _look("now")


func _look(tag: String) -> void:
	var camera := Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	for view: Array in [["walk", Vector3(-12, 2.2, 14), Vector3(2, 0, 5)], ["town", Vector3(0, 40, 40), Vector3(0, 0, 90)]]:
		var eye: Vector3 = view[1]
		var to: Vector3 = view[2]
		eye.y += TerrainService.get_height_at(eye.x, eye.z)
		to.y += TerrainService.get_height_at(to.x, to.z)
		camera.look_at_from_position(eye, to)
		await frames(150)
		await shot("old_%s_%s" % [view[0], tag])
