extends "res://tests/TestCase.gd"
## BM9.2: decoration items match their declared footprint and origin, keep their triangle
## budgets and tint regions, and each collection fits a small and a large facade.

const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
const SCALE := Vector3.ONE


func _small() -> Dictionary:
	return {"width": 5.0, "height": 3.2, "door": Rect2(2.0, 0.0, 1.0, 2.15),
		"windows": [Rect2(0.55, 0.95, 0.9, 1.1), Rect2(3.55, 0.95, 0.9, 1.1)]}


func _large() -> Dictionary:
	var windows: Array = []
	for x: float in [0.9, 3.1, 7.9, 10.1]:
		windows.append(Rect2(x, 0.95, 1.0, 1.2))
	for x: float in [0.9, 3.1, 5.5, 7.9, 10.1]:
		windows.append(Rect2(x, 3.9, 1.0, 1.2))
	return {"width": 12.0, "height": 6.0, "door": Rect2(5.45, 0.0, 1.1, 2.2), "windows": windows}


func test_metadata_matches_meshes() -> void:
	check_true(Decor.ids().size() >= 35, "a full catalogue")
	for id in Decor.ids():
		var info := Decor.info(id)
		var declared := Decor.box(id)
		for level in Decor.LEVELS:
			var mesh := Decor.mesh(id, level)
			var what := "%s lod %d" % [id, level]
			check_true(mesh != null and mesh.get_surface_count() == 1, what + " is one surface")
			if mesh == null:
				continue
			var triangles := mesh.surface_get_array_index_len(0) / 3
			check_true(triangles > 0 and triangles <= (600 if level == 0 else 150), "%s fits its budget (%d)" % [what, triangles])
			var box := mesh.get_aabb()
			# Level 1 may drop a thin part, but never grows.
			check_true(declared.grow(0.012).encloses(box), "%s stays inside its footprint: %s in %s" % [what, box, declared])
			if level == 0:
				check_true(box.grow(0.03).encloses(declared), "%s fills its footprint: %s of %s" % [what, box, declared])
			check_true(mesh == Decor.mesh(id, level), what + " is shared")
		var mount: StringName = info.mount
		if mount == &"ground" or mount == &"roof":
			check_almost(declared.position.y, 0.0, 0.001, "%s stands on its origin" % id)
			check_almost(declared.get_center().x, 0.0, 0.001, "%s is centred" % id)
			check_almost(declared.get_center().z, 0.0, 0.001, "%s is centred in depth" % id)
		elif mount != &"shutter":
			check_almost(declared.position.z, 0.0, 0.001, "%s starts at the wall" % id)
			check_almost(declared.get_center().x, 0.0, 0.001, "%s is centred on the wall" % id)
		check_eq(info.footprint, Rect2(declared.position.x, declared.position.z, declared.size.x, declared.size.z), "%s footprint" % id)
		check_false(info.collections.is_empty(), "%s belongs to a collection" % id)


func test_tint_regions() -> void:
	for id in Decor.ids():
		var info := Decor.info(id)
		var arrays := Decor.mesh(id).surface_get_arrays(0)
		var regions := {}
		for value: Vector2 in arrays[Mesh.ARRAY_TEX_UV2]:
			regions[int(value.x)] = true
		for i in info.slots.size():
			check_true(regions.has(i + 1), "%s paints its %s region" % [id, info.slots[i].id])
		for region: int in regions:
			check_true(region <= info.slots.size(), "%s has no unnamed region %d" % [id, region])
	var first: StringName = Decor.info(&"pot_round").slots[0].id
	var red := Decor.material(&"pot_round", {first: Color.RED})
	check_eq(red.get_shader_parameter(&"tint_1"), Color.RED, "the chosen colour is used")
	check_true(red == Decor.material(&"pot_round", {String(first): Color.RED}), "materials are shared per colour")
	check_true(red != Decor.material(&"pot_round"), "another colour is another material")


func test_batches_and_prices() -> void:
	var batch := Decor.instanced_material()
	check_true(batch == Decor.instanced_material() and batch.get_shader_parameter(&"instanced") == true, "one batch material")
	check_true(batch.shader == Decor.material(&"drum").shader, "the builder's shader")
	for id in Decor.ids():
		var info := Decor.info(id)
		check_true(info.cents is int and info.cents > 0 and info.gen == 1, "%s has a price and a version" % id)
		check_true(info.stands in [&"ground", &"wall", &"roof"] and info.sets == info.collections, "%s says where it stands" % id)
		check_true(info.tris == Decor.mesh(id).surface_get_array_index_len(0) / 3, "%s counts its triangles" % id)
		var arrays := Decor.mesh(id).surface_get_arrays(0)
		check_true(arrays[Mesh.ARRAY_COLOR] == null and arrays[Mesh.ARRAY_CUSTOM0].size() == arrays[Mesh.ARRAY_VERTEX].size() * 3,
			"%s leaves the vertex colour to the batch" % id)
		var tints := Decor.tints(id)
		check_eq(tints.size(), 2, "%s has two tints" % id)
		check_eq(tints[0], info.slots[0].color, "%s first tint" % id)
		if info.slots.size() > 1:
			check_eq(tints[1], info.slots[1].color, "%s second tint" % id)


func test_numbers_and_missing() -> void:
	check_almost(Decor.box(&"house_number", SCALE, "100").size.x, Decor.mesh(&"house_number", 0, "100").get_aabb().size.x, 0.001, "the plate grows with its digits")
	check_eq(Decor.mesh(&"house_number", 0, "??"), Decor.mesh(&"house_number"), "unreadable text falls back")
	check_ne(Decor.mesh(&"house_number", 0, "13"), Decor.mesh(&"house_number", 0, "31"), "numbers differ")
	check_true(Decor.mesh(&"nothing") == null and Decor.material(&"nothing") == null, "unknown id draws nothing")
	check_true(Decor.info(&"nothing").is_empty() and Decor.collection(&"nothing").is_empty(), "unknown id has no data")
	check_eq([Decor.level_for(5.0), Decor.level_for(50.0), Decor.level_for(300.0)], [0, 1, -1], "distance levels")


func test_collections() -> void:
	check_eq(Decor.collections().size(), 6, "six collections")
	for set_id in Decor.collections():
		var data := Decor.collection(set_id)
		for id: StringName in data.items:
			for slot: Dictionary in Decor.info(id).slots:
				check_true(data.colours.has(slot.id), "%s colours %s" % [set_id, slot.id])
		for facade: Dictionary in [_small(), _large()]:
			_check_arrangement(set_id, facade)
		check_true(Decor.arrange(set_id, _large()).size() > Decor.arrange(set_id, _small()).size(), "%s: a large front holds more" % set_id)
		check_eq(Decor.arrange(set_id, _large()), Decor.arrange(set_id, _large()), "%s is deterministic" % set_id)


func _check_arrangement(set_id: StringName, facade: Dictionary) -> void:
	var what := "%s on %.0f m" % [set_id, facade.width]
	var rows := Decor.arrange(set_id, facade)
	check_true(rows.size() >= 6, "%s has things (%d)" % [what, rows.size()])
	var walk := Decor.keep_clear(facade)
	var door: Rect2 = facade.door
	check_true(walk.size.x > door.size.x and walk.size.z >= 2.0, what + " keeps a walk to the door")
	var taken: Array[AABB] = []
	var slots := {}
	for row in rows:
		var name := "%s %s" % [what, row.slot]
		check_true(row.id in Decor.collection(set_id).items, name + " is of this collection")
		check_false(slots.has(row.slot), name + " has a slot name of its own")
		slots[row.slot] = true
		var info := Decor.info(row.id)
		var scale: Vector3 = row.scale
		check_true(scale.x >= info.scale_x.x - 0.001 and scale.x <= info.scale_x.y + 0.001, name + " width scale")
		check_true(scale.y >= info.scale_y.x - 0.001 and scale.y <= info.scale_y.y + 0.001, name + " height scale")
		var local := Decor.box(row.id, scale, row.text)
		var there := AABB(local.position + row.position, local.size)
		check_true(there.position.x >= -0.001 and there.end.x <= facade.width + 0.001, name + " is on the front")
		check_true(there.position.z >= -0.001 and there.position.y >= -0.001, name + " is not buried")
		check_false(there.intersects(walk), name + " keeps the walk clear")
		if info.mount == &"ground":
			check_almost(row.position.y, 0.0, 0.001, name + " stands on the ground")
		if there.position.z < 0.3:
			var face := Rect2(there.position.x, there.position.y, there.size.x, there.size.y)
			for hole: Rect2 in facade.windows + [door]:
				check_false(face.intersects(hole.grow(-0.01)), name + " leaves doors and windows open")
		for other in taken:
			check_false(there.intersects(other), name + " stands in nothing else")
		taken.append(there)
