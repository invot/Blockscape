extends "res://agent-runs/build-mode/wave-5/BM5.2.evidence/probe/real.gd"
## Houses on every other lot of a community: crowns of the empty lots against their walls, undo.

const Gardens := preload("res://systems/zoning/LotGardens.gd")


func pieces() -> Array:
	var out := []
	for batch: Dictionary in (main.find_children("LotGardens", "", true, false)[0].get("_placed") as Dictionary).values():
		for pose: Transform3D in batch["transforms"]:
			out.append([batch["kind"], pose])
	return out


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	await add_community(Rect2(-120, 40, 240, 130), Vector2(16, 26))
	await frames(240)
	var bare := pieces()
	var from := CommandStack.get_undo_count()
	var all := lots()
	var built := {}
	for i in range(0, all.size(), 2):
		var home := build_on(all[i], suburban() if i % 4 == 0 else cottage())
		if home != null:
			built[all[i].id] = home
	await frames(300)
	var now := pieces()
	var count := func(rows: Array) -> Array:
		var trees := 0
		var over := 0
		for row: Array in rows:
			if not row[0] in ["oak", "maple", "copper", "blossom", "fir"]:
				continue
			var at := Vector2(row[1].origin.x, row[1].origin.z)
			var lot: ZoneParcel = parcels.parcel_at(at)
			if lot == null or built.has(lot.id):
				continue
			trees += 1
			for home: BuildingInstance in built.values():
				var wall := home.get_aabb()
				if at.distance_to(at.clamp(wall.position, wall.end)) < Gardens.crown_radius(row[0]) * row[1].basis.get_scale().x:
					over += 1
					break
		return [trees, over]
	print("RESULT %d houses; trees on empty lots and crowns over a wall: garden as before the houses %s, now %s" % [built.size(), count.call(bare), count.call(now)])
	check(count.call(now)[1] == 0, "no crown of an empty lot over a neighbour's wall")
	camera = Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	await photo("garden_neighbours", Vector3(0, 32, 40), Vector3(0, 0, 90))
	while CommandStack.get_undo_count() > from:
		CommandStack.undo()
	await frames(300)
	check(pieces() == bare, "undo brings every garden piece back")
