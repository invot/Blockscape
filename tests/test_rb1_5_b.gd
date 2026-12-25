extends "res://tests/TestCase.gd"
## Validate real art and geometry through authoring, ghost, bake and restored blueprint.

const Recipes := preload("res://assets/road_building/SurfaceRecipes.gd")


func _plan(angle: String, hand: String, ev: int) -> Dictionary:
	return SitePlan.normalize({"items": [{
		"kind": "parking", "item_id": "row", "position": Vector2(0, 12),
		"controls": {"angle": angle, "hand": hand, "ev": ev, "stalls": 4,
			"accessible": 1, "material": "brick"},
	}]})


func _pages(mesh: ArrayMesh) -> Dictionary:
	var pages := {}
	if mesh == null:
		return pages
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i)
		if mat == null or not mat.has_meta("recipe_key"):
			continue
		var key: String = mat.get_meta("recipe_key")
		check_eq((mat as ShaderMaterial).get_shader_parameter("page"), Recipes.resolve(key).texture, key)
		var arrays := mesh.surface_get_arrays(i)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		check_eq(vertices.size(), uv.size(), "every vertex has a UV")
		var corners := {}
		for j in vertices.size():
			var v := vertices[j]
			var point := Vector2(v.x, v.z).snapped(Vector2.ONE * 0.001)
			if not corners.has(point):
				corners[point] = []
			corners[point].append(uv[j])
		pages[key] = corners
	return pages


func test_mixed_rows_and_access() -> void:
	for variant: Array in [["45", "left", "45_left"], ["45", "right", "45_right"],
			["90", "left", "90"], ["60", "left", "45_left"]]:
		var plan := _plan(variant[0], variant[1], 2)
		var preview := SitePlan.preview(plan)
		var details: Dictionary = preview.items[0].world.details
		check_eq(details.stalls.size(), 4, "EV and accessible bays included exactly once")
		check_eq(details.access_aisles.size(), 1, "separate access polygon")
		var regular := SitePlan.preview(_plan(variant[0], variant[1], 0))
		check_true(preview.cost.total_cents > 0, "positive integer-cent quote")
		check_eq(preview.cost, regular.cost, "changing paint does not charge again")
		var mesh := SitePreview.build_mesh(preview)
		var pages := _pages(mesh)
		check_eq(pages.size(), 5, "three stall types, access hatch and aisle")
		check_true(pages.has("hatch") and pages.has("aisle"), "dedicated access and drive pages")
		check_eq(mesh.surface_get_material(0).get_meta("finish"), &"brick", "finish retained")
		for row: Dictionary in details.stalls:
			var kind := "accessible" if row.accessible else ("ev" if row.ev else "standard")
			var key := "stall_%s_%s" % [variant[2], kind]
			check_true(pages.has(key), key)
			check_almost(SiteGeom.overlap_area(row.polygon, details.access_aisles[0].polygon),
				0.0, 0.001, "no parking on access hatch")
			check_almost(SiteGeom.overlap_area(row.polygon, details.aisle), 0.0, 0.001, "aisle stays clear")
			var corners: Dictionary = pages.get(key, {})
			var uv := PackedVector2Array()
			for p: Vector2 in row.polygon:
				var choices: Array = corners.get(p.snapped(Vector2.ONE * 0.001), [])
				var best := Vector2(-1, -1)
				# Adjacent same-type stalls have distinct UVs at a common corner.
				for candidate: Vector2 in choices:
					if best.x < 0 or (candidate.x > best.x) == (uv.size() in [0, 3]):
						best = candidate
				uv.append(best)
			check_true(uv[0].x > uv[1].x and uv[3].x > uv[2].x, "positive handedness")
			check_true(uv[0].y == 1 and uv[1].y == 1 and uv[2].y == 0 and uv[3].y == 0,
				"symbol faces both mouth vertices")
		var all_ev := _pages(SitePreview.build_mesh(SitePlan.preview(_plan(variant[0], variant[1], 4))))
		check_true(all_ev.has("stall_%s_accessible_ev" % variant[2]), "combined EV glyph")


func test_template_ghost_district_reload() -> void:
	for variant: Array in [["45", "left"], ["45", "right"], ["90", "left"]]:
		var plan := _plan(variant[0], variant[1], 2)
		var draft := {"title": "Row", "stories": [{"story_id": "main", "height": 3.0,
			"blocks": [{"block_id": "shell", "rect": Rect2(-2, -2, 4, 4)}]}],
			"options": {"lot_id": "lot_60x100", "id": "row_building"},
			"features": {"site": SitePlan.to_dict(plan)}}
		var result := ExteriorAssembly.assemble(draft)
		check_true(result.compiled, "template compiles")
		var expected := _pages(SitePreview.build_mesh(SitePlan.preview(plan)))
		check_eq(_pages(result.mesh), expected, "assembled template preserves clipped UVs")
		var bp: BuildingBlueprint = result.blueprint
		var ghost := BuildingGhost.new()
		ghost.setup(null, bp)
		check_eq(_pages(ghost.get_node("Site").mesh), expected, "ghost keeps art outside shell tint")
		ghost.free()
		var district := RuntimeBakeDistrict.new()
		district.setup(null, {"collision_enabled": false, "occluders": false})
		district.set_entries([{"blueprint": bp, "id": &"placed", "transform": Transform3D.IDENTITY}])
		var actual := {}
		for node in district.get_multimesh_nodes():
			actual.merge(_pages(node.multimesh.mesh))
		check_eq(actual, expected, "placed district")
		district.free()
		var path := "user://rb15-%s.res" % OS.get_process_id()
		check_eq(ResourceSaver.save(bp, path), OK, "scratch save")
		var restored := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as BuildingBlueprint
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		check_eq(_pages(RuntimeBake.build(restored).get_group_mesh(&"site")), expected, "reload")
		check_eq(restored.calculate_base_cost(), bp.calculate_base_cost(), "price round trip")
