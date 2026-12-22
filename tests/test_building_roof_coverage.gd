extends "res://tests/TestCase.gd"
## Horizontal coverage detects both a floating full-footprint cap and exposed
## open storeys. Keep this independent of vertex ordering and triangle counts.


func _deck_area(mesh: ArrayMesh, y: float) -> float:
	var total := 0.0
	for index in mesh.get_surface_count():
		if mesh.surface_get_material(index) != BuildingMaterials.get_material(&"roof"):
			continue
		var arrays := mesh.surface_get_arrays(index)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			var a := points[indices[i]]
			var b := points[indices[i + 1]]
			var c := points[indices[i + 2]]
			if maxf(absf(a.y - y), maxf(absf(b.y - y), absf(c.y - y))) < 0.001:
				total += absf((b - a).cross(c - a).y) * 0.5
	return total


func test_tower_uses_its_actual_crown_and_all_three_terraces() -> void:
	var tower := BlueprintLibrary.load_blueprint(&"stock_highstreet_tower")
	# The catalog copy is drawn as blocks; this covers the shell renderer that
	# Studio designs and older saves still use.
	tower.blocks = {}
	var mesh := RoofGenerator.build(tower)
	var baked := RuntimeBake.build(tower)
	check_true(baked.material_ids.has(&"glazing"), "supplemental curtain wall survives the district bake")
	var roof := baked.get_group_mesh(&"roofs")
	check_true(roof != null, "the tower has a baked roof")
	for item in [mesh, roof]:
		if item == null:
			continue
		check_almost(_deck_area(item, tower.floor_base_y(2)), 480 - 224, 0.01, "podium terrace")
		check_almost(_deck_area(item, tower.floor_base_y(15)), 224 - 120, 0.01, "upper terrace")
		check_almost(_deck_area(item, tower.floor_base_y(18)), 120 - 64, 0.01, "crown terrace")
		check_almost(_deck_area(item, tower.total_height() + RoofGenerator.ROOF_LIFT), 64.0, 0.01, "8 m crown")


func test_sloped_setback_edges_and_partial_overhang() -> void:
	var design := BuildingBlueprint.new()
	var ground := FloorData.new()
	ground.rect_walls(Rect2(-5, -5, 10, 10))
	var upper := FloorData.new()
	upper.floor_index = 1
	var diamond := PackedVector2Array([Vector2(3, -4), Vector2(7, 0), Vector2(3, 4), Vector2(-1, 0)])
	for i in diamond.size():
		upper.add_wall(diamond[i], diamond[(i + 1) % diamond.size()])
	design.floors = [ground, upper]
	design.rebuild_slabs()
	var roof := RoofGenerator.build(design)
	# 32 m² diamond, 4 m² beyond the edge of the 100 m² base.
	check_almost(_deck_area(roof, ground.ceiling_height), 72.0, 0.01, "only the exposed ground roof is closed")
	check_almost(_deck_area(roof, design.total_height() + RoofGenerator.ROOF_LIFT), 32.0, 0.01, "entire offset upper storey")
