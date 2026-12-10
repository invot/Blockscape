extends "res://tests/TestCase.gd"
## BC4.2 — feature mesh resolution and construction quote.
##
## Acceptance fixture: a two-storey courtyard ring (four blocks, a 6 x 6 m hole),
## two explicit roof pieces (gable north wing, parapet south wing), one controlled
## window on the upper south facade, a linked upper story, a porch attachment and
## a driveway apron. The suite checks resolved extents, that the slab stops at the
## courtyard, material slot resolution, repeatable costs and signatures, the saved
## blueprint reproducing the preview mesh, and an older authoring-free shell.

const EPSILON := 0.01
const RING_AREA := 104.0
const STORY_HEIGHT := 3.0

var _serial := 0


func _id(tag: String) -> StringName:
	_serial += 1
	return StringName("bp_bc42_%s_%d_%d" % [tag, OS.get_process_id(), _serial])


# --- fixtures ----------------------------------------------------------------


## A 10 x 14 m ring around a 6 x 6 m courtyard, centred on the plan origin.
func _blocks() -> Array:
	return [
		{"block_id": "block_north", "rect": Rect2(-5.0, -7.0, 10.0, 4.0)},
		{"block_id": "block_south", "rect": Rect2(-5.0, 3.0, 10.0, 4.0)},
		{"block_id": "block_west", "rect": Rect2(-5.0, -3.0, 2.0, 6.0)},
		{"block_id": "block_east", "rect": Rect2(3.0, -3.0, 2.0, 6.0)},
	]


## A window on the outer south face (block side 2), centred on the 10 m edge.
func _window_row() -> Dictionary:
	return {
		"opening_id": "open_south",
		"kind": "window",
		"family": "residential",
		"anchor": {
			"source": "block_south",
			"source_kind": "block",
			"side": 2,
			"t": 0.5,
			"face": "outward",
			"offset_m": 0.0,
			"witness": {"start": [-5.0, 7.0], "end": [5.0, 7.0], "length": 10.0},
		},
		"width": 1.4,
		"height": 1.2,
		"sill": 1.0,
		"depth": 0.09,
		"trim": "trim_flat_90",
		"frame": "frame_timber",
		"glass": "glass_clear",
		"state": "placed",
		"outcome": "kept",
		"reason": "",
		"reason_code": "",
	}


func _porch() -> Dictionary:
	var placement := ExteriorDetails.make_placement(
		&"porch", &"story_lower", &"slab", Vector2(0.0, 7.0), &"block_south"
	)
	if placement == null:
		return {}
	placement.width = 3.0
	placement.depth = 1.5
	placement.elevation_offset = 0.0
	placement.params["connection"] = "none"
	return placement.to_dict()


func _roofs() -> Array:
	return [
		{
			"piece_id": "roof_north",
			"profile": "gable",
			"outline": PackedVector2Array([Vector2(-5.0, -7.0), Vector2(5.0, -7.0), Vector2(5.0, -3.0), Vector2(-5.0, -3.0)]),
			"handles": {"pitch_deg": 30.0, "overhang": 0.4},
			"slots": {"roof": "roof", "trim": "trim"},
		},
		{
			"piece_id": "roof_south",
			"profile": "parapet",
			"outline": PackedVector2Array([Vector2(-5.0, 3.0), Vector2(5.0, 3.0), Vector2(5.0, 7.0), Vector2(-5.0, 7.0)]),
			"handles": {"parapet_height": 0.9, "overhang": 0.2},
			"slots": {"roof": "roof", "coping": "trim"},
		},
	]


## A 4 m apron from the south facade to the frontage, stored primitive-only.
func _site_feature() -> Dictionary:
	var item := SiteCatalog.make_item(&"driveway", Vector2.ZERO, 0.0, {
		"item_id": &"site_apron",
		"points": PackedVector2Array([
			Vector2(0.0, 7.0),
			Vector2(0.0, 14.5),
		]),
		"controls": {"width_m": 4.0},
	})
	var plan := SitePlan.normalize({"title": "Courtyard apron", "items": [item]})
	return SitePlan.to_dict(plan)


func _story(index: int, with_opening: bool) -> Dictionary:
	var features: Dictionary = {}
	if with_opening:
		features["openings"] = [_window_row()]
	else:
		features["details"] = [_porch()]
	var story := {
		"story_id": "story_lower" if index == 0 else "story_upper",
		"height": STORY_HEIGHT,
		"blocks": _blocks(),
		"components": [],
		"features": features,
	}
	if index > 0:
		story["stack_id"] = "story_lower"
	return story


func _draft() -> Dictionary:
	return {
		"title": "BC4.2 courtyard",
		"stories": [_story(0, false), _story(1, true)],
		"features": {"roofs": _roofs(), "site": _site_feature()},
		"options": {
			"roof": "GABLE",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"thickness": 0.2,
			"id": String(_id("shell")),
		},
	}


func _assemble() -> Dictionary:
	return ExteriorAssembly.assemble(_draft())


# --- mesh helpers ------------------------------------------------------------


func _triangle_count(mesh: ArrayMesh) -> int:
	var total := 0
	if mesh == null:
		return total
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		total += indices.size() / 3
	return total


## Upward-facing area per material. MeshSurfaceSet stores correct normals even
## when the geometric winding is flipped, so the normal is the reliable sign.
func _up_area(mesh: ArrayMesh, material: Material) -> float:
	var total := 0.0
	if mesh == null:
		return total
	for surface in mesh.get_surface_count():
		if mesh.surface_get_material(surface) != material:
			continue
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size() - 2, 3):
			var ia := indices[i]
			if normals[ia].y < 0.99:
				continue
			var ib := indices[i + 1]
			var ic := indices[i + 2]
			total += (vertices[ib] - vertices[ia]).cross(vertices[ic] - vertices[ia]).length() * 0.5
	return total


func _aabb(mesh: ArrayMesh) -> AABB:
	var box := AABB()
	var first := true
	if mesh == null:
		return box
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for point in vertices:
			if first:
				box = AABB(point, Vector3.ZERO)
				first = false
			else:
				box = box.expand(point)
	return box


func _building_aabb(result: Dictionary) -> AABB:
	var box := AABB()
	var first := true
	var groups: Dictionary = result.get("groups", {})
	for raw in groups.get("items", []) as Array:
		if not (raw is Dictionary):
			continue
		var group: Dictionary = raw
		if StringName(str(group.get("id", &""))) == &"site":
			continue
		var mesh := group.get("mesh", null) as ArrayMesh
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var part := _aabb(mesh)
		if first:
			box = part
			first = false
		else:
			box = box.merge(part)
	return box


func _group(result: Dictionary, group_id: StringName) -> Dictionary:
	var groups: Dictionary = result.get("groups", {})
	for raw in groups.get("items", []) as Array:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("id", &""))) == group_id:
			return raw as Dictionary
	return {}


func _group_triangles(result: Dictionary, skip: Array[StringName] = []) -> int:
	var total := 0
	var groups: Dictionary = result.get("groups", {})
	for raw in groups.get("items", []) as Array:
		if not (raw is Dictionary):
			continue
		var group: Dictionary = raw
		if skip.has(StringName(str(group.get("id", &"")))):
			continue
		total += int(group.get("triangle_count", 0))
	return total


# --- acceptance --------------------------------------------------------------


func test_courtyard_two_roofs_and_attachments_resolve() -> void:
	var result := _assemble()
	check_true(bool(result.get("compiled", false)), "the fixture assembles")
	check_false(bool(result.get("blocking", true)),
		"the fixture is saveable: %s" % ExteriorAssembly.first_blocking_reason(result))
	check_true(bool(result.get("can_save", false)), "the fixture can be saved and placed")
	check_true(int(result.get("estimated_cents", 0)) > 0, "the fixture is quoted")

	var blueprint: BuildingBlueprint = result.get("blueprint", null)
	check_true(blueprint != null and blueprint.has_authoring(), "the result carries an authored blueprint")
	if blueprint == null:
		return
	check_eq(blueprint.storeys(), 2, "two linked storeys")
	check_eq(blueprint.opening_count("window"), 1, "the controlled window reached a FloorData wall")
	check_almost(blueprint.total_height(), 6.0, 0.0001, "two 3 m storeys")
	check_eq(blueprint.calculate_base_cost(), int(result.get("estimated_cents", 0)),
		"the saved blueprint quotes what the preview quoted")
	check_true(int(blueprint.authoring.get("feature_cents", 0)) > 0,
		"the resolved feature total is stored for placement")
	var net_areas := BuildingCosts.stored_net_slab_areas(blueprint)
	check_eq(net_areas.size(), 2, "both storeys carry a net slab area")
	if net_areas.size() == 2:
		check_almost(net_areas[0], RING_AREA, 0.001, "floor 0 prices the 104 m² ring")
		check_almost(net_areas[1], RING_AREA, 0.001, "floor 1 prices the 104 m² ring")
	check_almost(BuildingCosts.roof_area(blueprint),
		140.0 / cos(deg_to_rad(30.0)), 0.001,
		"the legacy allowance follows the outline the legacy roof draws")
	# The 6 x 6 m hole is 36 m² per storey: two slabs 864 000 + two-storey
	# foundation 612 000 = 1 476 000 x 1.15. The legacy copy keeps the old
	# polygon estimate, so the delta is what the void used to cost.
	var legacy_ring := blueprint.duplicate_blueprint()
	legacy_ring.authoring.erase(BuildingCosts.NET_SLAB_AREAS_KEY)
	var hole_area := 36.0
	var expected_delta: float = (
		hole_area * 2.0 * float(BuildingCosts.SLAB_PER_M2)
		+ hole_area * 2.0 * float(BuildingCosts.FOUNDATION_PER_M2)
	) * 1.15
	var ring_delta := BuildingCosts.shell_cost(legacy_ring) - BuildingCosts.shell_cost(blueprint)
	check_almost(float(ring_delta), expected_delta, 100.0,
		"the 6 x 6 courtyard stops billing slab, foundation and gable allowance")

	var groups: Dictionary = result.get("groups", {})
	check_eq(int(groups.get("version", 0)), ExteriorAssembly.GROUP_VERSION, "the group payload is versioned")
	var items: Array = groups.get("items", [])
	check_eq(items.size(), 6, "six named groups")
	var expected: Array[StringName] = [
		&"shell", &"roofs", &"facade", &"details", &"site", &"massing",
	]
	for index in mini(items.size(), expected.size()):
		check_eq(StringName(str((items[index] as Dictionary).get("id", &""))), expected[index],
			"group %d keeps its stable id" % index)
	for raw in items:
		var group: Dictionary = raw
		check_true(group.get("mesh", null) is ArrayMesh, "%s publishes an ArrayMesh" % str(group.get("id")))
		check_true(int(group.get("version", 0)) >= 0, "%s keeps an uninstanced mesh" % str(group.get("id")))

	var shell := _group(result, &"shell")
	var roofs := _group(result, &"roofs")
	var facade := _group(result, &"facade")
	var details := _group(result, &"details")
	var site := _group(result, &"site")
	check_true(int(shell.get("triangle_count", 0)) > 0, "the shell has triangles")
	check_true(int(roofs.get("triangle_count", 0)) > 0, "the roofs have triangles")
	check_true(int(facade.get("triangle_count", 0)) > 0, "the facade panels have triangles")
	check_true(int(details.get("triangle_count", 0)) > 0, "the porch has triangles")
	check_true(int(site.get("triangle_count", 0)) > 0, "the site apron has triangles")

	# The slab is the ring, not the ring plus its courtyard. Two storeys at
	# 104 m² each must total 208 m² of upward concrete.
	var concrete := BuildingMaterials.get_material(&"concrete")
	var slab_area := _up_area(shell.get("mesh", null) as ArrayMesh, concrete)
	check_almost(slab_area, RING_AREA * 2.0, 0.5,
		"the slab stops at the 6 x 6 m courtyard")

	var shell_box := _aabb(shell.get("mesh", null) as ArrayMesh)
	check_almost(shell_box.size.x, 10.2, 0.2, "the shell is 10 m wide plus its 0.2 m wall faces")
	check_almost(shell_box.size.z, 14.0, 0.2, "the shell is 14 m deep")
	check_true(shell_box.position.y >= -0.3 and shell_box.end.y <= 6.01,
		"the shell sits between the slab underside and 6 m")
	check_true(_aabb(roofs.get("mesh", null) as ArrayMesh).end.y > 6.1,
		"the roof pieces rise above the top storey")
	check_true(_aabb(site.get("mesh", null) as ArrayMesh).end.z > 10.0,
		"the site apron extends past the building")

	var features: Dictionary = result.get("features", {})
	var roof_summary: Dictionary = features.get("roofs", {})
	check_eq(int(roof_summary.get("piece_count", 0)), 2, "two roof pieces were built")
	check_eq(int(roof_summary.get("cents", -1)), 0,
		"the shell allowance covers both pieces exactly once")
	var profiles: Array = roof_summary.get("profiles", [])
	check_true(profiles.has(&"gable"), "the north wing is gabled")
	check_true(profiles.has(&"parapet"), "the south wing is a parapet")
	var facade_summary: Dictionary = features.get("facade", {})
	check_eq(int(facade_summary.get("openings", 0)), 1, "one opening is placed")
	check_true(int(facade_summary.get("panels", 0)) > 0, "the opening publishes panels")
	check_eq(int((features.get("details", {}) as Dictionary).get("placements", 0)), 1,
		"one porch attachment")
	check_eq(int((features.get("site", {}) as Dictionary).get("items", 0)), 1,
		"one site item")
	check_true(int((features.get("massing", {}) as Dictionary).get("stack_count", 0)) >= 1,
		"the upper storey is linked to the lower one")

	var authored_stories: Array = blueprint.authoring.get("stories", [])
	check_true(authored_stories.size() == 2, "both stories are stored")
	if authored_stories.size() == 2:
		check_eq(str((authored_stories[1] as Dictionary).get("stack_id", "")), "story_lower",
			"the link survives authoring")
	var merged := result.get("mesh", null) as ArrayMesh
	check_eq(_triangle_count(merged), _group_triangles(result),
		"the merged fallback holds every group triangle")


func test_saved_blueprint_rebuilds_the_preview_building_mesh() -> void:
	var result := _assemble()
	var blueprint: BuildingBlueprint = result.get("blueprint", null)
	if blueprint == null:
		check_true(false, "the fixture produced a blueprint")
		return
	var expected := _group_triangles(result, [&"site"])
	var saved := BuildingShellBuilder.build_mesh(blueprint)
	check_eq(_triangle_count(saved), expected, "the saved shell rebuilds the preview building triangles")
	var saved_box := _aabb(saved)
	var preview_box := _building_aabb(result)
	check_almost(saved_box.size.x, preview_box.size.x, EPSILON, "the saved shell keeps the preview width")
	check_almost(saved_box.size.z, preview_box.size.z, EPSILON, "the saved shell keeps the preview depth")
	check_almost(saved_box.position.y, preview_box.position.y, EPSILON, "the saved shell keeps its base")

	var text := blueprint.to_json()
	check_true(not text.is_empty(), "the resolved blueprint writes JSON")
	var loaded := BuildingBlueprint.from_json(text)
	check_true(loaded != null, "the resolved blueprint reads back")
	if loaded == null:
		return
	check_true(loaded.has_authoring(), "the loaded shell keeps its authoring")
	check_eq(loaded.opening_count("window"), 1, "the loaded shell keeps the window")
	check_eq(loaded.storeys(), 2, "the loaded shell keeps both storeys")
	check_eq(loaded.calculate_base_cost(), int(result.get("estimated_cents", 0)),
		"the loaded shell keeps the resolved price")
	var loaded_mesh := BuildingShellBuilder.build_mesh(loaded)
	check_eq(_triangle_count(loaded_mesh), expected, "the loaded shell rebuilds the same triangles")
	check_eq(StringName(str(loaded.roof_type)), StringName(str(blueprint.roof_type)),
		"the loaded shell keeps its legacy roof option")


func test_costs_and_signature_are_repeatable() -> void:
	var draft := _draft()
	var first := ExteriorAssembly.assemble(draft)
	var second := ExteriorAssembly.assemble(draft)
	check_eq(int(first.get("estimated_cents", -1)), int(second.get("estimated_cents", -2)),
		"the same draft quotes the same cents")
	check_eq(int(first.get("signature", 0)), int(second.get("signature", 1)),
		"the same draft has the same assembly signature")
	check_eq(first.get("breakdown", {}), second.get("breakdown", {}),
		"the cost breakdown is stable")
	check_eq(_group_triangles(first), _group_triangles(second),
		"the same draft has the same triangle count")
	check_eq(_triangle_count(first.get("mesh", null) as ArrayMesh),
		_triangle_count(second.get("mesh", null) as ArrayMesh),
		"the merged fallback is deterministic")
	check_true(int(first.get("estimated_cents", 0)) > 0, "the fixture is charged")

	var changed: Dictionary = draft.duplicate(true)
	var roof_rows: Array = changed["features"]["roofs"]
	roof_rows[0] = (roof_rows[0] as Dictionary).duplicate(true)
	(roof_rows[0] as Dictionary)["profile"] = "hip"
	var third := ExteriorAssembly.assemble(changed)
	check_ne(int(first.get("signature", 0)), int(third.get("signature", 0)),
		"a roof profile change changes the signature")
	check_true(int(third.get("estimated_cents", -1)) >= 0, "the changed roof still quotes cents")


func test_an_older_authoring_free_shell_still_meshes() -> void:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = _id("legacy")
	blueprint.name = "Legacy shell"
	blueprint.roof_type = BuildingBlueprint.RoofType.GABLE
	blueprint.facade_material_id = &"brick"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.0
	floor.rect_walls(Rect2(0.0, 0.0, 10.0, 6.0), &"brick", 0.2)
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	check_false(blueprint.has_authoring(), "the legacy fixture has no authoring")
	check_true(blueprint.validate(), "the legacy fixture is a valid blueprint")
	var mesh := BuildingShellBuilder.build_mesh(blueprint)
	check_true(_triangle_count(mesh) > 0, "the legacy shell still meshes")
	check_true(BuildingCosts.calculate(blueprint) > 0, "the legacy shell still prices")
	check_almost(_aabb(mesh).size.x, 10.2, 0.2, "the legacy shell keeps its width")


func test_material_slots_resolve_to_the_palette() -> void:
	check_eq(BuildingMaterials.slot_material(&"glass", &"brick"), &"glass", "glass stays glass")
	check_eq(BuildingMaterials.slot_material(&"frame", &"brick"), &"trim", "a frame is trim")
	check_eq(BuildingMaterials.slot_material(&"coping", &"render"), &"trim", "coping is trim")
	check_eq(BuildingMaterials.slot_material(&"wall_field", &"render"), &"render",
		"a wall field falls back to its finish")
	var result := _assemble()
	var groups: Dictionary = result.get("groups", {})
	for raw in groups.get("items", []) as Array:
		if not (raw is Dictionary):
			continue
		var group: Dictionary = raw
		for raw_id in group.get("material_ids", []) as Array:
			check_true(BuildingMaterials.IDS.has(StringName(str(raw_id))),
				"%s uses a palette material" % str(group.get("id")))
	var shell_ids: Array = _group(result, &"shell").get("material_ids", [])
	check_true(shell_ids.has(&"concrete"), "the shell carries its slab material")
	check_true(shell_ids.has(&"brick"), "the shell carries its wall material")
	var facade_ids: Array = _group(result, &"facade").get("material_ids", [])
	check_true(facade_ids.has(&"glass"), "the window resolves glass")
	check_true(facade_ids.has(&"trim"), "the window frame resolves trim")


func test_malformed_roof_rows_report_instead_of_crashing() -> void:
	var draft := _draft()
	draft["features"]["roofs"] = [{"piece_id": "broken_roof", "profile": "gable"}]
	var result := ExteriorAssembly.assemble(draft)
	check_true(bool(result.get("compiled", false)), "a malformed roof does not abort assembly")
	var found := false
	for raw in result.get("issues", []) as Array:
		if raw is Dictionary:
			var reason := str((raw as Dictionary).get("reason", ""))
			if reason.begins_with("Roofs:"):
				found = true
	check_true(found, "the roof issue is named with its feature label")


## CR-055: a triangle whose geometric cross points up is a back face in Godot,
## because the front face is the negated right-hand cross. Every roof surface the
## shared accumulator emits must therefore have cross.y <= 0 when it is seen from
## above. A stale helper once counted the old convention; this test pins the
## corrected rule at the product seam.
func test_roof_surfaces_use_the_corrected_front_face() -> void:
	var expected: Dictionary = {
		BuildingBlueprint.RoofType.FLAT: "flat",
		BuildingBlueprint.RoofType.GABLE: "gable",
		BuildingBlueprint.RoofType.HIP: "hip",
		BuildingBlueprint.RoofType.MANSARD: "mansard",
		BuildingBlueprint.RoofType.PARAPET: "parapet",
	}
	for roof_type in expected.keys():
		var blueprint := BuildingBlueprint.new()
		blueprint.id = _id("roof")
		blueprint.name = "Roof winding"
		blueprint.roof_type = roof_type
		blueprint.facade_material_id = &"brick"
		var floor := FloorData.new()
		floor.floor_index = 0
		floor.ceiling_height = 3.0
		floor.rect_walls(Rect2(0.0, 0.0, 10.0, 6.0), &"brick", 0.2)
		blueprint.floors.append(floor)
		blueprint.rebuild_slabs()
		var mesh := RoofGenerator.build(blueprint)
		check_true(_triangle_count(mesh) > 0, "%s roof has triangles" % str(expected[roof_type]))
		check_eq(_faces_away_from_above(mesh), 0,
			"%s roof has no triangle facing away from above" % str(expected[roof_type]))


func _faces_away_from_above(mesh: ArrayMesh) -> int:
	var count := 0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size() - 2, 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			if (b - a).cross(c - a).y > 0.001:
				count += 1
	return count


# --- quote corrections -------------------------------------------------------


## 10 x 10 m ring around a 6 x 4 m courtyard: 100 m² of outline, 76 m² built.
func _net_ring_draft() -> Dictionary:
	return {
		"title": "BC4.2 net ring",
		"stories": [{
			"story_id": "story_lower",
			"height": STORY_HEIGHT,
			"blocks": [
				{"block_id": "block_north", "rect": Rect2(-5.0, -5.0, 10.0, 3.0)},
				{"block_id": "block_south", "rect": Rect2(-5.0, 2.0, 10.0, 3.0)},
				{"block_id": "block_west", "rect": Rect2(-5.0, -2.0, 2.0, 4.0)},
				{"block_id": "block_east", "rect": Rect2(3.0, -2.0, 2.0, 4.0)},
			],
			"components": [],
			"features": {},
		}],
		"features": {},
		"options": {
			"roof": "FLAT",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"thickness": 0.2,
			"id": String(_id("net_ring")),
		},
	}


## One 10 x 10 m block with a flat option roof and one 100 m² parapet piece.
func _parapet_draft() -> Dictionary:
	return {
		"title": "BC4.2 parapet over flat",
		"stories": [{
			"story_id": "story_lower",
			"height": STORY_HEIGHT,
			"blocks": [{"block_id": "block_box", "rect": Rect2(-5.0, -5.0, 10.0, 10.0)}],
			"components": [],
			"features": {},
		}],
		"features": {"roofs": [{
			"piece_id": "roof_parapet",
			"profile": "parapet",
			"outline": PackedVector2Array([
				Vector2(-5.0, -5.0), Vector2(5.0, -5.0), Vector2(5.0, 5.0), Vector2(-5.0, 5.0),
			]),
			"handles": {"parapet_height": 0.9, "overhang": 0.0},
			"slots": {"roof": "roof", "coping": "trim"},
		}]},
		"options": {
			"roof": "FLAT",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"thickness": 0.2,
			"id": String(_id("parapet")),
		},
	}


func test_priced_slab_and_foundation_use_the_net_courtyard_area() -> void:
	var result := ExteriorAssembly.assemble(_net_ring_draft())
	var blueprint: BuildingBlueprint = result.get("blueprint", null)
	check_true(blueprint != null and not bool(result.get("blocking", true)),
		"the 10 x 10 ring with a 4 x 4 courtyard assembles")
	if blueprint == null:
		return
	var areas := BuildingCosts.stored_net_slab_areas(blueprint)
	check_eq(areas.size(), 1, "the assembly stores one net area per storey")
	if areas.size() == 1:
		check_almost(areas[0], 76.0, 0.001, "the priced slab is 100 m² minus the 24 m² hole")
	check_almost(BuildingCosts.roof_area(blueprint), 100.0, 0.001,
		"the legacy flat allowance follows the drawn 100 m² outline")
	check_eq(blueprint.calculate_base_cost(), int(result.get("estimated_cents", 0)),
		"the saved shell quotes what the preview quoted")

	# The same geometry without the record is the old estimate. The hole is 24 m²:
	# slab 288 000 + foundation 204 000 = 492 000 x 1.15.
	var legacy := blueprint.duplicate_blueprint()
	legacy.authoring.erase(BuildingCosts.NET_SLAB_AREAS_KEY)
	check_true(BuildingCosts.stored_net_slab_areas(legacy).is_empty(),
		"a shell without the record falls back to the polygon")
	var delta := BuildingCosts.shell_cost(legacy) - BuildingCosts.shell_cost(blueprint)
	check_almost(float(delta), 565_800.0, 100.0,
		"the courtyard stops billing its slab and foundation (delta %d)" % delta)


func test_parapet_over_a_flat_shell_bills_only_its_excess() -> void:
	var result := ExteriorAssembly.assemble(_parapet_draft())
	var blueprint: BuildingBlueprint = result.get("blueprint", null)
	check_true(blueprint != null and not bool(result.get("blocking", true)),
		"the parapet over a flat shell assembles")
	if blueprint == null:
		return
	var features: Dictionary = result.get("features", {})
	var roofs: Dictionary = features.get("roofs", {})
	check_eq(int(roofs.get("cents", -1)), 230_000,
		"100 m² parapet at 11 000 over the 9 000 flat allowance, x1.15")
	check_eq(int(blueprint.authoring.get("feature_cents", -1)), 230_000,
		"the saved shell carries the parapet excess once")
	check_eq(blueprint.calculate_base_cost(), int(result.get("estimated_cents", 0)),
		"shell plus excess equals the estimate")
	check_eq(BuildingCosts.shell_cost(blueprint) + 230_000,
		int(result.get("estimated_cents", 0)),
		"the parapet is added to the shell exactly once")


func test_saved_placement_and_reopened_quotes_agree() -> void:
	var result := ExteriorAssembly.assemble(_parapet_draft())
	var blueprint: BuildingBlueprint = result.get("blueprint", null)
	if blueprint == null:
		check_true(false, "the fixture produced a blueprint")
		return
	var estimate := int(result.get("estimated_cents", 0))
	var loaded := BuildingBlueprint.from_json(blueprint.to_json())
	check_true(loaded != null, "the parapet shell reads back from JSON")
	if loaded == null:
		return
	check_eq(loaded.calculate_base_cost(), estimate, "the saved shell bills the same cents")
	check_eq(loaded.authoring.get("net_slab_areas_m2"), blueprint.authoring.get("net_slab_areas_m2"),
		"the net slab areas survive the save")
	check_eq(int(loaded.authoring.get("feature_cents", -1)), 230_000,
		"the roof excess survives the save")

	check_eq(BlueprintLibrary.save_user(loaded), OK, "the parapet shell saves to the library")
	var stored := BlueprintLibrary.load_blueprint(loaded.id)
	check_true(stored != null, "the .tres loads")
	if stored != null:
		check_eq(stored.calculate_base_cost(), estimate, "the .tres bills the same cents")
	check_eq(BlueprintLibrary.delete_user(loaded.id), OK, "the temporary .tres is removed")

	var reopened := ExteriorAssembly.assemble(ExteriorAssembly.snapshot_from_blueprint(loaded))
	check_eq(int(reopened.get("estimated_cents", -1)), estimate,
		"the reopened Studio draft quotes the same")
	var reopened_roofs: Dictionary = (reopened.get("features", {}) as Dictionary).get("roofs", {})
	check_eq(int(reopened_roofs.get("cents", -1)), 230_000,
		"the reopened draft bills the excess once, not twice")

	var root := get_tree_root()
	check_true(root != null, "the test tree is live")
	if root != null:
		var packed := load("res://systems/building_editor/BuildingStudio.tscn") as PackedScene
		check_true(packed != null, "the Studio scene loads")
		if packed != null:
			var studio := packed.instantiate() as BuildingStudio
			check_true(studio != null, "the Studio scene has the BuildingStudio script")
			if studio != null:
				root.add_child(studio)
				studio.open(loaded)
				check_eq(studio.get_cost_text(), EconomyManager.format_cents(estimate),
					"the real Studio opens the saved shell at the same price")
				studio.free()

	var registry := BuildingRegistry.new()
	registry.setup(null)
	var placer := BuildingPlacer.new(registry)
	var placement := placer.compute(loaded, Vector2(60.0, 60.0), 0.0, false, false)
	var cost: Dictionary = placement.get("cost", {})
	check_eq(int(cost.get("base_cents", -1)), estimate, "placement quotes the saved price")
	registry.shutdown()
	registry.free()


# --- 20-storey tower persistence ---------------------------------------------


## A 12 x 8 m block on 20 linked storeys with a flat roof, one window, one
## finish, one awning and one site apron. The draft is built through the real
## ExteriorDraft API: one block, then 19 Duplicate Story operations.
func _tower_draft() -> Dictionary:
	var draft := ExteriorDraft.new()
	draft.set_title("BC4.2 twenty-storey tower")
	# A new draft already owns its first story; use it instead of adding a blank one.
	var first := draft.get_active_story_id()
	var block_id := draft.add_block(first, Rect2(-6.0, -4.0, 12.0, 8.0))
	var copies_ok := true
	for i in 19:
		var ids := draft.get_story_ids()
		var top := StringName(str(ids[ids.size() - 1]))
		if String(draft.duplicate_story(top)).is_empty():
			copies_ok = false
	check_true(copies_ok, "19 Duplicate Story operations reach 20 floors")
	check_eq(draft.get_story_count(), 20, "the draft stops at 20 stories")
	var ids_after := draft.get_story_ids()
	var top_id := StringName(str(ids_after[ids_after.size() - 1]))
	check_true(String(draft.duplicate_story(top_id)).is_empty(),
		"a 21st story is refused by the draft")

	var snapshot := draft.capture()
	var top_index := snapshot.stories.size() - 1
	var top: Dictionary = snapshot.stories[top_index]
	var top_block: Dictionary = (top["blocks"] as Array)[0]
	var top_block_id := StringName(str(top_block["block_id"]))
	var anchor := {
		"source": String(top_block_id),
		"source_kind": "block",
		"side": 2,
		"t": 0.5,
		"face": "outward",
	}
	var window_result := FacadeOpenings.add(top, {"kind": "window", "anchor": anchor})
	check_true(bool(window_result.get("ok", false)), "the top storey takes a window")
	var paint_result := FacadeFinishes.paint(top, {
		"slot": &"wall_field", "finish_id": &"timber_board", "scope": &"story",
	})
	check_true(bool(paint_result.get("ok", false)), "the top storey takes a finish")
	# An awning, not a porch: a porch on storey 20 would need a 297-step stair
	# and block the shell, which is correct for a ground-anchored porch.
	var awning := ExteriorDetails.make_placement(
		&"awning", top_id, &"wall", Vector2(0.0, 4.0), top_block_id
	)
	check_true(awning != null, "the awning resolves against the top storey")
	var features: Dictionary = top["features"]
	features["openings"] = window_result.get("rows", [])
	features["finishes"] = paint_result.get("rows", [])
	if awning != null:
		features["details"] = [awning.to_dict()]
	top["features"] = features
	snapshot.features = {
		"roofs": [{
			"piece_id": "roof_flat",
			"profile": "flat",
			"outline": PackedVector2Array([
				Vector2(-6.0, -4.0), Vector2(6.0, -4.0), Vector2(6.0, 4.0), Vector2(-6.0, 4.0),
			]),
			"handles": {"overhang": 0.2},
			"slots": {"roof": "roof"},
		}],
		"site": _tower_site_feature(),
	}
	check_true(draft.restore(snapshot), "the real draft accepts the populated tower")
	var captured := draft.capture()
	return {
		"title": captured.title,
		"stories": captured.stories,
		"features": captured.features,
		"options": {
			"roof": "FLAT",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"thickness": 0.2,
			"id": String(_id("tower20")),
		},
	}


## A plain tower draft with `floor_count` linked 12 x 8 storeys and no features.
## Used for the real 12-storey save that was legal under the old floor bound.
func _low_tower_draft(floor_count: int) -> Dictionary:
	var draft := ExteriorDraft.new()
	draft.set_title("BC4.2 %d-storey tower" % floor_count)
	draft.add_block(draft.get_active_story_id(), Rect2(-6.0, -4.0, 12.0, 8.0))
	for i in floor_count - 1:
		var ids := draft.get_story_ids()
		var top := StringName(str(ids[ids.size() - 1]))
		if String(draft.duplicate_story(top)).is_empty():
			break
	var captured := draft.capture()
	return {
		"title": captured.title,
		"stories": captured.stories,
		"features": captured.features,
		"options": {
			"roof": "FLAT",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"thickness": 0.2,
			"id": String(_id("tower12")),
		},
	}


func _tower_site_feature() -> Dictionary:
	var item := SiteCatalog.make_item(&"driveway", Vector2.ZERO, 0.0, {
		"item_id": &"site_tower_apron",
		"points": PackedVector2Array([
			Vector2(0.0, 4.0),
			Vector2(0.0, 10.0),
		]),
		"controls": {"width_m": 4.0},
	})
	var plan := SitePlan.normalize({"title": "Tower apron", "items": [item]})
	return SitePlan.to_dict(plan)


func test_twenty_storey_studio_draft_saves_and_reopens() -> void:
	var result := ExteriorAssembly.assemble(_tower_draft())
	check_true(bool(result.get("compiled", false)), "the 20-storey tower assembles")
	check_false(bool(result.get("blocking", true)),
		"the 20-storey tower is saveable: %s" % ExteriorAssembly.first_blocking_reason(result))
	var blueprint: BuildingBlueprint = result.get("blueprint", null)
	if blueprint == null:
		check_true(false, "the 20-storey tower produced a blueprint")
		return
	var estimate := int(result.get("estimated_cents", 0))
	check_true(estimate > 0, "the 20-storey tower is quoted")
	check_eq(blueprint.storeys(), 20, "all 20 floors reach the blueprint")
	check_true(blueprint.validate(), "the 20-storey authored shell validates")
	check_eq((blueprint.authoring.get("stories", []) as Array).size(), 20,
		"all 20 stories are authored")
	var authored_top: Dictionary = (blueprint.authoring.get("stories", []) as Array)[19]
	var authored_features: Dictionary = authored_top.get("features", {})
	check_eq((authored_features.get("openings", []) as Array).size(), 1,
		"the top opening survives assembly")
	check_eq((authored_features.get("finishes", []) as Array).size(), 1,
		"the top finish survives assembly")
	check_eq((authored_features.get("details", []) as Array).size(), 1,
		"the awning survives assembly")
	var draft_features: Dictionary = blueprint.authoring.get("features", {})
	check_eq((draft_features.get("roofs", []) as Array).size(), 1,
		"the flat roof survives assembly")
	check_true(draft_features.get("site", null) is Dictionary, "the site plan survives assembly")

	var round_trip := BuildingBlueprint.from_json(blueprint.to_json())
	check_true(round_trip != null, "the 20-storey shell serialises and reads back")
	if round_trip != null:
		check_eq(round_trip.storeys(), 20, "the serial round trip keeps 20 floors")
		check_eq((round_trip.authoring.get("stories", []) as Array).size(), 20,
			"the serial round trip keeps all 20 stories")
		check_eq(round_trip.calculate_base_cost(), estimate,
			"the serial round trip keeps the quote")
		var round_features: Dictionary = (
			(round_trip.authoring.get("stories", []) as Array)[19] as Dictionary
		).get("features", {})
		check_eq((round_features.get("openings", []) as Array).size(), 1,
			"the serial round trip keeps the opening")

	var root := get_tree_root()
	check_true(root != null, "the test tree is live")
	if root == null:
		return
	var packed := load("res://systems/building_editor/BuildingStudio.tscn") as PackedScene
	check_true(packed != null, "the Studio scene loads")
	if packed == null:
		return
	var studio := packed.instantiate() as BuildingStudio
	check_true(studio != null, "the Studio has its script")
	if studio == null:
		return
	root.add_child(studio)
	studio.open(blueprint)
	check_eq(studio.get_cost_text(), EconomyManager.format_cents(estimate),
		"the real Studio opens the 20-storey shell at the same price")
	var session := studio.get_session()
	check_true(session != null and session.save_to_library(),
		"Save to Library accepts the 20-storey shell")
	var saved_id: StringName = session.blueprint.id if session != null else &""
	studio.free()

	var stored := BlueprintLibrary.load_blueprint(saved_id)
	check_true(stored != null, "the 20-storey .tres loads from the library")
	if stored != null:
		check_eq(stored.storeys(), 20, "the stored shell keeps 20 floors")
		check_eq(stored.calculate_base_cost(), estimate, "the stored shell keeps the quote")
		var stored_features: Dictionary = (
			(stored.authoring.get("stories", []) as Array)[19] as Dictionary
		).get("features", {})
		check_eq((stored_features.get("openings", []) as Array).size(), 1,
			"the stored shell keeps the opening")
		check_eq((stored_features.get("finishes", []) as Array).size(), 1,
			"the stored shell keeps the finish")
		check_eq((stored_features.get("details", []) as Array).size(), 1,
			"the stored shell keeps the awning")
		var stored_draft_features: Dictionary = stored.authoring.get("features", {})
		check_eq((stored_draft_features.get("roofs", []) as Array).size(), 1,
			"the stored shell keeps the roof")
		check_true(stored_draft_features.get("site", null) is Dictionary,
			"the stored shell keeps the site plan")
		var reopened := packed.instantiate() as BuildingStudio
		if reopened != null:
			root.add_child(reopened)
			reopened.open(stored)
			check_eq(reopened.get_cost_text(), EconomyManager.format_cents(estimate),
				"the reopened Studio keeps the same quote")
			var reopened_session := reopened.get_session()
			check_true(reopened_session != null and reopened_session.blueprint != null,
				"the reopened Studio has a live session")
			if reopened_session != null and reopened_session.blueprint != null:
				check_eq(reopened_session.blueprint.storeys(), 20,
					"the reopened Studio holds all 20 floors")
				var reopened_top: Dictionary = (
					reopened_session.blueprint.authoring.get("stories", []) as Array
				)[19]
				var reopened_features: Dictionary = reopened_top.get("features", {})
				check_eq((reopened_features.get("openings", []) as Array).size(), 1,
					"the reopened Studio holds the opening")
				check_eq((reopened_features.get("finishes", []) as Array).size(), 1,
					"the reopened Studio holds the finish")
				check_eq((reopened_features.get("details", []) as Array).size(), 1,
					"the reopened Studio holds the awning")
				var reopened_draft: Dictionary = reopened_session.blueprint.authoring.get(
					"features", {}
				)
				check_eq((reopened_draft.get("roofs", []) as Array).size(), 1,
					"the reopened Studio holds the roof")
				check_true(reopened_draft.get("site", null) is Dictionary,
					"the reopened Studio holds the site plan")
			reopened.free()
	check_eq(BlueprintLibrary.delete_user(saved_id), OK, "the temporary tower .tres is removed")

	# The intended upper bound still refuses a 21st floor.
	var over := blueprint.duplicate_blueprint()
	over.floors.append(over.floors[0])
	check_eq(over.storeys(), 21, "the refusal fixture has 21 floors")
	check_false(over.validate(), "a 21st floor fails validation")
	check_true(over.to_json().is_empty(), "a 21-storey shell does not serialise")
	check_true(BuildingBlueprint.from_dict(over.to_dict()) == null,
		"from_dict refuses 21 floors")

	# A real 12-storey authored save: the old floor bound, built through the same
	# draft path instead of truncating the 20-storey shell.
	var old_result := ExteriorAssembly.assemble(_low_tower_draft(12))
	var old: BuildingBlueprint = old_result.get("blueprint", null)
	check_true(old != null and not bool(old_result.get("blocking", true)),
		"a 12-storey authored tower still assembles")
	if old != null:
		var old_estimate := int(old_result.get("estimated_cents", 0))
		check_eq(old.storeys(), 12, "the old save has 12 real floors")
		check_eq((old.authoring.get("stories", []) as Array).size(), 12,
			"the old save has 12 authored stories")
		check_true(old.validate(), "a 12-floor authored save still validates")
		var old_loaded := BuildingBlueprint.from_json(old.to_json())
		check_true(old_loaded != null, "a 12-floor authored save still reads back")
		if old_loaded != null:
			check_eq(old_loaded.storeys(), 12, "the old save keeps its 12 floors")
			check_eq(old_loaded.calculate_base_cost(), old_estimate,
				"the old save keeps its quote")

	# The v1 legacy path (no authoring) also keeps a 12-floor value.
	var legacy := BuildingBlueprint.new()
	legacy.id = _id("legacy12")
	legacy.name = "Legacy twelve"
	legacy.roof_type = BuildingBlueprint.RoofType.FLAT
	legacy.facade_material_id = &"brick"
	for i in 12:
		var floor := FloorData.new()
		floor.floor_index = i
		floor.ceiling_height = 3.0
		floor.rect_walls(Rect2(0.0, 0.0, 10.0, 6.0), &"brick", 0.2)
		legacy.floors.append(floor)
	legacy.rebuild_slabs()
	check_true(legacy.validate(), "a 12-floor legacy save validates")
	var legacy_loaded := BuildingBlueprint.from_json(legacy.to_json())
	check_true(legacy_loaded != null and legacy_loaded.storeys() == 12,
		"a 12-floor legacy save still reads back")
	if legacy_loaded != null:
		check_false(legacy_loaded.has_authoring(), "the legacy save stays legacy")
		check_eq(legacy_loaded.calculate_base_cost(), legacy.calculate_base_cost(),
			"the legacy save keeps its quote")
