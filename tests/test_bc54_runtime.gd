extends "res://tests/TestCase.gd"
## BC5.4 — runtime bake: material-grouped surfaces, MultiMesh component batches,
## canonical cache reuse, invalidation, collision and safe occlusion.
##
## Fixtures are real assembly drafts: a grounded 4-storey tower of linked, identical
## stories with two windows per storey; the same tower with a painted pair of
## storeys (same geometry, different finish); and the BC4.2 courtyard ring for the
## occlusion rule. Every mesh assertion compares against ExteriorAssembly, which is
## what the Studio preview draws.

const STORY_HEIGHT := 3.0
const BLOCK_ID := "block_main"
const BLOCK_RECT := Rect2(-6.0, -5.0, 12.0, 10.0)
const COURTYARD_INSET := 3.0

var _serial := 0


func _id(tag: String) -> StringName:
	_serial += 1
	return StringName("bp_bc54_%s_%d_%d" % [tag, OS.get_process_id(), _serial])


# --- fixtures ----------------------------------------------------------------


func _window_row(index: int, t: float) -> Dictionary:
	var tag := roundi(t * 100.0)
	return {
		"opening_id": "open_%d_%d" % [index, tag],
		"kind": "window",
		"family": "residential",
		"anchor": {
			"source": BLOCK_ID,
			"source_kind": "block",
			"side": 2,
			"t": t,
			"face": "outward",
			"offset_m": 0.0,
			"witness": {"start": [-6.0, 5.0], "end": [6.0, 5.0], "length": 12.0},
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


func _paint_row(index: int) -> Dictionary:
	return {
		"paint_id": "paint_%d" % index,
		"slot": "wall_field",
		"finish_id": "timber_board",
		"scope": "story",
		"anchor": {},
		"face": "outward",
	}


## `painted_from` marks every storey at or above that index with a timber wall
## finish: the geometry stays identical, only the finish differs.
func _tower_draft(stories: int, painted_from: int = -1) -> Dictionary:
	var rows: Array = []
	for index in stories:
		var features: Dictionary = {
			"openings": [_window_row(index, 0.3), _window_row(index, 0.7)],
		}
		if painted_from >= 0 and index >= painted_from:
			features["finishes"] = [_paint_row(index)]
		var story := {
			"story_id": "story_%02d" % index,
			"height": STORY_HEIGHT,
			"blocks": [{"block_id": BLOCK_ID, "rect": BLOCK_RECT}],
			"components": [],
			"features": features,
		}
		if index > 0:
			story["stack_id"] = "story_00"
		rows.append(story)
	return {
		"title": "BC5.4 tower",
		"stories": rows,
		"features": {},
		"options": {
			"roof": "FLAT",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"thickness": 0.2,
			"id": String(_id("tower")),
		},
	}


## A 10 x 14 m ring around a 6 x 6 m courtyard, two linked storeys (BC4.2 shape).
func _courtyard_draft() -> Dictionary:
	var blocks: Array = [
		{"block_id": "block_north", "rect": Rect2(-5.0, -7.0, 10.0, 4.0)},
		{"block_id": "block_south", "rect": Rect2(-5.0, 3.0, 10.0, 4.0)},
		{"block_id": "block_west", "rect": Rect2(-5.0, -3.0, 2.0, 6.0)},
		{"block_id": "block_east", "rect": Rect2(3.0, -3.0, 2.0, 6.0)},
	]
	var rows: Array = []
	for index in 2:
		var story := {
			"story_id": "ring_%02d" % index,
			"height": STORY_HEIGHT,
			"blocks": blocks,
			"components": [],
			"features": {},
		}
		if index > 0:
			story["stack_id"] = "ring_00"
		rows.append(story)
	return {
		"title": "BC5.4 courtyard",
		"stories": rows,
		"features": {},
		"options": {
			"roof": "FLAT",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"thickness": 0.2,
			"id": String(_id("courtyard")),
		},
	}


func _assemble(draft: Dictionary) -> Dictionary:
	return ExteriorAssembly.assemble(draft)


func _bake(draft: Dictionary, options: Dictionary = {}) -> Dictionary:
	var result := _assemble(draft)
	var blueprint: BuildingBlueprint = result.get("blueprint", null) if result.has("blueprint") else null
	var asset := RuntimeBake.build(blueprint, options, result)
	return {"result": result, "blueprint": blueprint, "asset": asset}


func _tower_asset(options: Dictionary = {}) -> Dictionary:
	return _bake(_tower_draft(4), options)


# --- mesh helpers ------------------------------------------------------------


func _material_id(material: Variant) -> StringName:
	if material is Material:
		for key in BuildingMaterials.all().keys():
			if BuildingMaterials.all()[key] == material:
				return StringName(key)
	return &"concrete"


func _material_id_of(material: Variant, materials: Dictionary) -> StringName:
	if material is Material:
		for key in materials.keys():
			if materials[key] == material:
				return StringName(key)
	return &"concrete"


func _group_mesh_triangles(asset: RuntimeAsset, group_id: StringName) -> int:
	var mesh := asset.get_group_mesh(group_id)
	if mesh == null:
		return 0
	var count := 0
	for surface in mesh.get_surface_count():
		count += _surface_triangles(mesh, surface)
	return count


func _assembly_material_triangles(result: Dictionary) -> Dictionary:
	var out := {}
	var materials := BuildingMaterials.all()
	for raw in (result.get("groups", {}) as Dictionary).get("items", []) as Array:
		if not (raw is Dictionary):
			continue
		var mesh: ArrayMesh = (raw as Dictionary).get("mesh", null)
		if mesh == null:
			continue
		for surface in mesh.get_surface_count():
			var material_id := _material_id_of(mesh.surface_get_material(surface), materials)
			out[material_id] = int(out.get(material_id, 0)) + _surface_triangles(mesh, surface)
	return out


func _assembly_material_areas(result: Dictionary) -> Dictionary:
	var out := {}
	var materials := BuildingMaterials.all()
	for raw in (result.get("groups", {}) as Dictionary).get("items", []) as Array:
		if not (raw is Dictionary):
			continue
		var mesh: ArrayMesh = (raw as Dictionary).get("mesh", null)
		if mesh == null:
			continue
		for surface in mesh.get_surface_count():
			var material_id := _material_id_of(mesh.surface_get_material(surface), materials)
			out[material_id] = float(out.get(material_id, 0.0)) + _surface_area(mesh, surface)
	return out


func _asset_material_areas(asset: RuntimeAsset) -> Dictionary:
	var out := {}
	for group_id in asset.group_order:
		var mesh := asset.get_group_mesh(group_id)
		if mesh == null:
			continue
		for surface in mesh.get_surface_count():
			var material_id := _material_id(mesh.surface_get_material(surface))
			out[material_id] = float(out.get(material_id, 0.0)) + _surface_area(mesh, surface)
	for batch in asset.batches:
		if batch.mesh == null:
			continue
		for surface in batch.mesh.get_surface_count():
			var material_id := batch.primary_material()
			if batch.material_ids.size() == batch.mesh.get_surface_count():
				material_id = batch.material_ids[surface]
			if String(material_id).is_empty():
				continue
			out[material_id] = float(out.get(material_id, 0.0)) \
				+ _surface_area(batch.mesh, surface) * float(batch.count())
	return out


func _surface_triangles(mesh: ArrayMesh, surface: int) -> int:
	var arrays := mesh.surface_get_arrays(surface)
	var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
	if index_value is PackedInt32Array and not (index_value as PackedInt32Array).is_empty():
		return (index_value as PackedInt32Array).size() / 3
	var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
	if vertex_value is PackedVector3Array:
		return (vertex_value as PackedVector3Array).size() / 3
	return 0


func _surface_area(mesh: ArrayMesh, surface: int) -> float:
	var arrays := mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var total := 0.0
	var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
	if index_value is PackedInt32Array and not (index_value as PackedInt32Array).is_empty():
		var indices: PackedInt32Array = index_value
		for i in range(0, indices.size() - 2, 3):
			total += _triangle_area(vertices[indices[i]], vertices[indices[i + 1]], vertices[indices[i + 2]])
	else:
		for i in range(0, vertices.size() - 2, 3):
			total += _triangle_area(vertices[i], vertices[i + 1], vertices[i + 2])
	return total


func _mesh_area(mesh: ArrayMesh) -> float:
	var total := 0.0
	for surface in mesh.get_surface_count():
		total += _surface_area(mesh, surface)
	return total


func _triangle_area(a: Vector3, b: Vector3, c: Vector3) -> float:
	return (b - a).cross(c - a).length() * 0.5


func _assembled_bounds(result: Dictionary) -> AABB:
	var out := AABB()
	var first := true
	for raw in (result.get("groups", {}) as Dictionary).get("items", []) as Array:
		if not (raw is Dictionary):
			continue
		var mesh: ArrayMesh = (raw as Dictionary).get("mesh", null)
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		out = mesh.get_aabb() if first else out.merge(mesh.get_aabb())
		first = false
	return out


func _group_triangles(result: Dictionary) -> int:
	var total := 0
	for raw in (result.get("groups", {}) as Dictionary).get("items", []) as Array:
		if raw is Dictionary:
			var mesh: ArrayMesh = (raw as Dictionary).get("mesh", null)
			if mesh != null:
				total += RuntimeBatch.mesh_triangles(mesh)
	return total


func _shell_batches(asset: RuntimeAsset) -> Array[RuntimeBatch]:
	var out: Array[RuntimeBatch] = []
	for batch in asset.batches:
		if batch.kind == &"shell":
			out.append(batch)
	return out


func _facade_batches(asset: RuntimeAsset, material: StringName = &"") -> Array[RuntimeBatch]:
	var out: Array[RuntimeBatch] = []
	for batch in asset.batches:
		if batch.kind != &"facade":
			continue
		if not String(material).is_empty() and not batch.material_ids.has(material):
			continue
		out.append(batch)
	return out


# --- key ---------------------------------------------------------------------


func _scrambled(value: Variant) -> Variant:
	if value is Dictionary:
		var source: Dictionary = value
		var keys: Array = source.keys()
		keys.sort()
		keys.reverse()
		var out := {}
		for key in keys:
			out[key] = _scrambled(source[key])
		return out
	if value is Array:
		var rows: Array = []
		for row in value as Array:
			rows.append(_scrambled(row))
		return rows
	return value


func test_value_key_is_order_independent_and_survives_a_reload() -> void:
	var baked := _tower_asset()
	var blueprint: BuildingBlueprint = baked["blueprint"]
	if blueprint == null:
		check_true(false, "the tower fixture assembles")
		return
	var key := RuntimeBake.key_for(blueprint)
	check_eq(key, RuntimeBake.key_for(blueprint), "the same value answers the same key twice")
	check_eq(key.substr(0, 3), "rt1", "the key names its format")

	var scrambled := BuildingBlueprint.from_dict(_scrambled(blueprint.to_dict()))
	check_true(scrambled != null, "the scrambled value loads")
	if scrambled != null:
		check_eq(scrambled.to_dict(), blueprint.to_dict(), "the scrambled reload is the same value")
		check_eq(RuntimeBake.key_for(scrambled), key, "a reordered dictionary keeps the key")

	var folder := session_dir("bc54_key")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var path := folder.path_join("tower.tres")
	check_eq(ResourceSaver.save(blueprint, path), OK, "the blueprint saves as a Resource")
	var reloaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as BuildingBlueprint
	check_true(reloaded != null, "the Resource reloads")
	if reloaded != null:
		check_eq(RuntimeBake.key_for(reloaded), key, "a Resource reload keeps the key")
		# The old signature is not the cache key: it may differ across a reload, and
		# the canonical key above is the one the cache uses.
		check_eq(reloaded.to_dict(), blueprint.to_dict(), "the reload is the same value")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	check_ne(RuntimeBake.key_for(blueprint, {"material_params": {"palette": "warm"}}), key,
		"material parameters are part of the key")
	check_ne(RuntimeBake.key_for(blueprint, {"variant_id": "v2"}), key,
		"the selected variant is part of the key")


# --- grouping ----------------------------------------------------------------


func test_static_surfaces_group_by_material() -> void:
	var baked := _bake(_tower_draft(3, 2))
	var asset: RuntimeAsset = baked["asset"]
	check_true(asset.group_order.has(&"shell"), "the painted storey leaves a static shell group")
	check_true(asset.group_order.has(&"roofs"), "the assembly roof group is kept")
	var materials := BuildingMaterials.all()
	for group_id in asset.group_order:
		var mesh := asset.get_group_mesh(group_id)
		var seen := {}
		for surface in mesh.get_surface_count():
			var material_id := _material_id_of(mesh.surface_get_material(surface), materials)
			check_false(seen.has(material_id), "%s has one surface per material (%s)" % [group_id, material_id])
			seen[material_id] = true
		check_eq(seen.size(), mesh.get_surface_count(), "%s surfaces are material-distinct" % group_id)
	var shell := asset.get_group_mesh(&"shell")
	check_true(shell != null and shell.get_surface_count() > 0, "the static shell carries the unique storey")
	if shell != null:
		var ids: Array[StringName] = []
		for surface in shell.get_surface_count():
			ids.append(_material_id_of(shell.surface_get_material(surface), materials))
		check_true(ids.has(&"timber"), "the painted storey draws its timber finish")


func test_repeated_components_share_an_instance_group() -> void:
	var baked := _tower_asset()
	var asset: RuntimeAsset = baked["asset"]
	var shells := _shell_batches(asset)
	check_eq(shells.size(), 1, "four identical storeys form one shell batch")
	if shells.size() == 1:
		var shell_batch: RuntimeBatch = shells[0]
		check_eq(shell_batch.count(), 4, "the shell batch holds every storey")
		var heights: Array[float] = []
		for transform in shell_batch.transforms:
			heights.append(transform.origin.y)
		heights.sort()
		check_almost(heights[0], 0.0, 0.001, "the first storey sits on the ground")
		check_almost(heights[3], STORY_HEIGHT * 3.0, 0.001, "the top storey keeps its elevation")
		var unique := {}
		for transform in shell_batch.transforms:
			unique[transform] = true
		check_eq(unique.size(), 4, "every instance has its own transform")

	var glass := _facade_batches(asset, &"glass")
	check_eq(glass.size(), 1, "the same window pane on every storey shares one batch")
	if glass.size() == 1:
		check_eq(glass[0].count(), 8, "two windows on four storeys make eight glass instances")
		check_eq(glass[0].material_ids.size(), 1, "the glass batch is one material")
		check_eq(glass[0].primary_material(), &"glass", "the glass batch is glass only")
	for batch in asset.batches:
		check_true(batch.count() >= RuntimeBake.MIN_BATCH, "%s only exists as a group" % String(batch.geometry_key))
		check_true(batch.material_ids.size() >= 1, "a batch names its materials")
		check_true(batch.mesh != null and batch.mesh.get_surface_count() > 0, "a batch has a prototype mesh")
		# One opening panel is one quad, so a facade batch must be exactly one material.
		if batch.kind == &"facade":
			check_eq(batch.material_ids.size(), 1, "a facade batch is a single finish")
			check_eq(batch.material_triangles.size(), 1, "a facade batch counts one material")


## A rail on every linked storey: same placement, same length, different elevation.
func _rail_row(index: int) -> Dictionary:
	var placement := ExteriorDetails.make_placement(
		&"rail", StringName("story_%02d" % index), &"slab", Vector2(0.0, 5.0)
	)
	if placement == null:
		return {}
	placement.width = 4.0
	return placement.to_dict()


func _rail_tower_draft() -> Dictionary:
	var draft := _tower_draft(4)
	for index in (draft["stories"] as Array).size():
		var story: Dictionary = (draft["stories"] as Array)[index]
		var features: Dictionary = story["features"]
		var rail := _rail_row(index)
		if not rail.is_empty():
			features["details"] = [rail]
	return draft


func test_repeated_rails_share_an_instance_group() -> void:
	var baked := _bake(_rail_tower_draft())
	var asset: RuntimeAsset = baked["asset"]
	var rails: Array[RuntimeBatch] = []
	for batch in asset.batches:
		if batch.kind == &"details":
			rails.append(batch)
	check_eq(rails.size(), 1, "four identical rails form one details batch")
	if rails.size() == 1:
		check_eq(rails[0].count(), 4, "every storey's rail is an instance")
		var heights: Array[float] = []
		for transform in rails[0].transforms:
			heights.append(transform.origin.y)
		heights.sort()
		check_almost(heights[3] - heights[0], STORY_HEIGHT * 3.0, 0.01,
			"the rail instances differ by storey elevation")
	var result: Dictionary = baked["result"]
	check_eq(asset.expanded_triangle_count(), _group_triangles(result),
		"detail batching keeps every preview triangle")


func test_separate_finishes_never_share_a_batch() -> void:
	var baked := _bake(_tower_draft(4, 2))
	var asset: RuntimeAsset = baked["asset"]
	var shells := _shell_batches(asset)
	check_eq(shells.size(), 2, "two brick storeys and two timber storeys form two groups")
	if shells.size() == 2:
		var first: RuntimeBatch = shells[0]
		var second: RuntimeBatch = shells[1]
		check_eq(first.count(), 2, "the brick storeys share a group")
		check_eq(second.count(), 2, "the timber storeys share a group")
		check_ne(first.material_ids, second.material_ids, "the finishes are different")
		check_true(first.material_ids.has(&"brick"), "the unpainted group is brick")
		check_true(second.material_ids.has(&"timber"), "the painted group is timber")
		check_false(first.material_ids.has(&"timber"), "the brick group never carries the timber finish")
		check_false(second.material_ids.has(&"brick"), "the timber group never carries the brick finish")
	# The windows are unaffected by a wall repaint, so all four storeys still share.
	var glass := _facade_batches(asset, &"glass")
	check_eq(glass.size(), 1, "the window batches ignore the wall finish")
	if glass.size() == 1:
		check_eq(glass[0].count(), 8, "every storey's glass shares one group")


# --- invalidation ------------------------------------------------------------


func test_recompile_after_edit_invalidates_output() -> void:
	var cache := RuntimeBakeCache.new()
	var baked := _tower_asset()
	var blueprint: BuildingBlueprint = baked["blueprint"]
	if blueprint == null:
		check_true(false, "the tower fixture assembles")
		return
	var key_before := RuntimeBake.key_for(blueprint)
	var asset_before := cache.get_asset(blueprint)
	check_eq(asset_before.key, key_before, "the cache stores the current key")
	check_true(asset_before.material_ids.has(&"brick"), "the first bake uses the brick facade")

	blueprint.facade_material_id = &"render"
	var key_after := RuntimeBake.key_for(blueprint)
	check_ne(key_after, key_before, "an edit makes a new key")
	var asset_after := cache.get_asset(blueprint)
	check_ne(asset_after.generation, asset_before.generation, "the edit rebuilds instead of reusing")
	check_ne(asset_after.key, asset_before.key, "the rebuilt asset has its own key")
	check_true(asset_after.material_ids.has(&"render"), "the rebuilt asset draws the new finish")
	check_false(asset_after.material_ids.has(&"brick"), "the old finish is gone from the rebuilt asset")
	check_eq(cache.prune(blueprint.id, key_after), 1, "prune drops the stale entry")
	check_false(cache.has_key(key_before), "the old key is no longer reachable")
	check_eq(cache.invalidate_blueprint(blueprint.id), 1, "invalidate drops the rest")
	check_eq(cache.size(), 0, "the cache is empty after invalidation")

	var instance := RuntimeBakeInstance.new()
	var fresh := RuntimeBakeCache.new()
	instance.setup(fresh.get_asset(blueprint), blueprint, {})
	blueprint.facade_material_id = &"timber"
	check_true(instance.sync(fresh), "sync rebuilds after an edit")
	check_eq(instance.get_asset().key, fresh.key_for(blueprint), "the mount follows the cache")
	check_false(instance.sync(fresh), "sync does nothing when the value did not change")
	instance.free()


# --- equivalence -------------------------------------------------------------


func test_baked_extents_and_materials_match_the_preview() -> void:
	var baked := _tower_asset()
	var result: Dictionary = baked["result"]
	var asset: RuntimeAsset = baked["asset"]
	var preview_bounds := _assembled_bounds(result)
	var baked_bounds := asset.local_bounds()
	check_almost(baked_bounds.position.x, preview_bounds.position.x, 0.02, "the bake keeps the west extent")
	check_almost(baked_bounds.position.y, preview_bounds.position.y, 0.02, "the bake keeps its base")
	check_almost(baked_bounds.position.z, preview_bounds.position.z, 0.02, "the bake keeps the north extent")
	check_almost(baked_bounds.size.x, preview_bounds.size.x, 0.02, "the bake keeps the width")
	check_almost(baked_bounds.size.y, preview_bounds.size.y, 0.02, "the bake keeps the height")
	check_almost(baked_bounds.size.z, preview_bounds.size.z, 0.02, "the bake keeps the depth")

	check_eq(asset.expanded_triangle_count(), _group_triangles(result),
		"static plus batched triangles equal every preview group")
	var preview_triangles := _assembly_material_triangles(result)
	var baked_triangles := asset.material_triangles
	var preview_ids: Array = preview_triangles.keys()
	preview_ids.sort()
	var baked_ids: Array = baked_triangles.keys()
	baked_ids.sort()
	check_eq(baked_ids, preview_ids, "the bake draws every material the preview draws")
	for material_id in preview_ids:
		check_eq(int(baked_triangles.get(material_id, 0)), int(preview_triangles[material_id]),
			"%s keeps the preview triangle count" % material_id)

	var preview_areas := _assembly_material_areas(result)
	var baked_areas := _asset_material_areas(asset)
	for material_id in preview_ids:
		var expected := float(preview_areas.get(material_id, 0.0))
		check_almost(float(baked_areas.get(material_id, 0.0)), expected,
			maxf(0.05, expected * 0.0001), "%s keeps the preview area" % material_id)


func test_collision_covers_exactly_the_rendered_triangles() -> void:
	var baked := _tower_asset()
	var asset: RuntimeAsset = baked["asset"]
	var shape := asset.build_collision_shape()
	check_true(shape != null, "a concave collision shape is built")
	check_eq(asset.collision_triangle_count(), asset.expanded_triangle_count(),
		"collision faces equal rendered triangles")
	check_false(shape.backface_collision, "collision is one-sided, like the render")
	var again := asset.build_collision_shape()
	check_true(again == shape, "the shape is built once and shared")


## The site apron renders with the building but must not be part of its body.
func test_collision_excludes_the_detached_site() -> void:
	var draft := _courtyard_draft()
	var item := SiteCatalog.make_item(&"driveway", Vector2.ZERO, 0.0, {
		"item_id": &"bc54_apron",
		"points": PackedVector2Array([Vector2(0.0, 7.0), Vector2(0.0, 14.5)]),
		"controls": {"width_m": 4.0},
	})
	(draft["features"] as Dictionary)["site"] = SitePlan.to_dict(
		SitePlan.normalize({"title": "BC5.4 apron", "items": [item]}))
	var baked := _bake(draft)
	var asset: RuntimeAsset = baked["asset"]
	check_true(asset.group_order.has(&"site"), "the apron is its own group")
	check_true(asset.is_detached(&"site"), "the apron group is detached")
	var all_bounds := asset.local_bounds()
	var body_bounds := asset.local_bounds(&"site")
	check_true(all_bounds.size.z > body_bounds.size.z + 1.0,
		"the apron reaches past the shell in the rendered bounds")
	var shape := asset.build_collision_shape()
	var faces := shape.get_faces()
	check_true(faces.size() > 0, "the body still has faces")
	var low := faces[0]
	var high := faces[0]
	for point in faces:
		low = low.min(point)
		high = high.max(point)
	var collision_bounds := AABB(low, high - low)
	check_almost(collision_bounds.size.z, body_bounds.size.z, 0.02,
		"collision covers the shell depth, not the apron")
	check_almost(collision_bounds.size.x, body_bounds.size.x, 0.02,
		"collision covers the shell width")
	check_lt(collision_bounds.size.z, all_bounds.size.z - 1.0,
		"collision stops short of the detached apron")
	check_eq(asset.collision_triangle_count(), asset.expanded_triangle_count()
		- _group_mesh_triangles(asset, &"site"), "collision equals the body triangles")


# --- fallback ----------------------------------------------------------------


func _legacy_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = _id("legacy")
	blueprint.name = "Legacy shell"
	var floor_data := FloorData.new()
	floor_data.floor_index = 0
	floor_data.ceiling_height = STORY_HEIGHT
	floor_data.add_wall(Vector2(-5.0, -5.0), Vector2(5.0, -5.0), &"brick", 0.2)
	floor_data.add_wall(Vector2(5.0, -5.0), Vector2(5.0, 5.0), &"brick", 0.2)
	floor_data.add_wall(Vector2(5.0, 5.0), Vector2(-5.0, 5.0), &"brick", 0.2)
	floor_data.add_wall(Vector2(-5.0, 5.0), Vector2(-5.0, -5.0), &"brick", 0.2)
	floor_data.rebuild_slab()
	blueprint.floors.append(floor_data)
	return blueprint


func test_legacy_shell_keeps_the_existing_path() -> void:
	var blueprint := _legacy_blueprint()
	check_true(blueprint.validate(), "the legacy fixture is a valid shell")
	var asset := RuntimeBake.build(blueprint)
	check_eq(asset.mode, &"legacy_fallback", "a shell with no authoring record falls back")
	check_eq(asset.fallback_reason, "legacy_shell", "the fallback names its cause")
	check_eq(asset.batches.size(), 0, "a legacy shell is never batched")
	var expected := BuildingShellBuilder.build_mesh(blueprint)
	check_eq(asset.expanded_triangle_count(), RuntimeBatch.mesh_triangles(expected),
		"the fallback draws the existing shell triangles")
	var leftover := asset.local_bounds()
	var expected_box := expected.get_aabb()
	check_almost(leftover.size.x, expected_box.size.x, 0.01, "the fallback keeps the width")
	check_almost(leftover.size.y, expected_box.size.y, 0.01, "the fallback keeps the height")
	var shape := asset.build_collision_shape()
	check_eq(asset.collision_triangle_count(), asset.expanded_triangle_count(),
		"the fallback still has exact collision")


# --- occlusion ---------------------------------------------------------------


func test_occlusion_keeps_courtyards_and_windows_safe() -> void:
	var baked := _bake(_courtyard_draft())
	var asset: RuntimeAsset = baked["asset"]
	var boxes: Array = asset.occlusion.get("boxes", [])
	check_true(boxes.size() > 0, "a courtyard shell still gets occluders")
	var origin := Vector2.ZERO
	var result: Dictionary = baked["result"]
	var origin_value: Variant = (result.get("groups", {}) as Dictionary).get("origin", Vector2.ZERO)
	if origin_value is Vector2:
		origin = origin_value
	var courtyard := Rect2(-COURTYARD_INSET - origin.x, -COURTYARD_INSET - origin.y,
		COURTYARD_INSET * 2.0, COURTYARD_INSET * 2.0)
	for raw in boxes:
		var box: AABB = raw
		var plan := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		check_false(plan.intersects(courtyard), "no occluder covers the courtyard")
	# Windows sit on the outer wall plane. Every box is inset by more than the wall
	# thickness, so no box face can coincide with a window.
	var slab_bounds := Rect2(-5.0 - origin.x, -7.0 - origin.y, 10.0, 14.0)
	for raw in boxes:
		var box: AABB = raw
		var plan := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		check_true(slab_bounds.encloses(plan), "an occluder stays inside the shell outline")
		var distance := minf(
			minf(absf(plan.position.x - slab_bounds.position.x), absf(plan.end.x - slab_bounds.end.x)),
			minf(absf(plan.position.y - slab_bounds.position.y), absf(plan.end.y - slab_bounds.end.y))
		)
		check_true(distance >= 0.2, "an occluder is off the window plane")

	var solid := _tower_asset()
	var solid_boxes: Array = (solid["asset"] as RuntimeAsset).occlusion.get("boxes", [])
	check_true(solid_boxes.size() > 0, "a solid tower gets box occluders")
	check_eq(solid_boxes.size(), 1, "its four storeys stack into one occluder, not four")
	check_eq((solid_boxes[0] as AABB).size.y, STORY_HEIGHT * 4.0, "the merged box is the whole shell")
	check_eq((solid["asset"] as RuntimeAsset).occlusion.get("mode"), RuntimeOcclusion.MODE_SAFE_BANDS,
		"the default plan is the safe band mode")
	var off := _bake(_tower_draft(2), {"occlusion": "none"})
	check_eq((off["asset"] as RuntimeAsset).occlusion.get("boxes", []).size(), 0,
		"occlusion can be turned off")


## A hole-free L plan. Its notch is outside the building, so no occluder may cross it.
func _l_draft() -> Dictionary:
	var blocks: Array = [
		{"block_id": "block_wide", "rect": Rect2(-5.0, -5.0, 10.0, 4.0)},
		{"block_id": "block_tall", "rect": Rect2(-5.0, -1.0, 4.0, 4.0)},
	]
	var rows: Array = []
	for index in 2:
		var story := {
			"story_id": "el_%02d" % index,
			"height": STORY_HEIGHT,
			"blocks": blocks,
			"components": [],
			"features": {},
		}
		if index > 0:
			story["stack_id"] = "el_00"
		rows.append(story)
	return {
		"title": "BC5.4 L plan",
		"stories": rows,
		"features": {},
		"options": {
			"roof": "FLAT",
			"facade": "brick",
			"lot_id": "lot_60x100",
			"use_tag": "residential",
			"thickness": 0.2,
			"id": String(_id("ell")),
		},
	}


func test_occlusion_never_covers_a_concave_notch() -> void:
	var baked := _bake(_l_draft())
	var asset: RuntimeAsset = baked["asset"]
	var boxes: Array = asset.occlusion.get("boxes", [])
	check_true(boxes.size() > 0, "an L plan still gets occluders")
	var origin := Vector2.ZERO
	var origin_value: Variant = (baked["result"].get("groups", {}) as Dictionary).get("origin", Vector2.ZERO)
	if origin_value is Vector2:
		origin = origin_value
	# The missing quadrant of the L, in bake-local space.
	var notch := Rect2(1.0 - origin.x, -1.0 - origin.y, 4.0, 4.0)
	for raw in boxes:
		var box: AABB = raw
		var plan := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		check_false(plan.intersects(notch), "no occluder crosses the L notch")
		check_true(plan.size.x > 0.0 and plan.size.y > 0.0, "every box has a footprint")


# --- mount -------------------------------------------------------------------


func test_instance_mounts_batches_lod_and_collision() -> void:
	var baked := _tower_asset({"detail_cull": 120.0, "far_lod": false})
	var asset: RuntimeAsset = baked["asset"]
	var blueprint: BuildingBlueprint = baked["blueprint"]
	var instance := RuntimeBakeInstance.new()
	instance.setup(asset, blueprint, {})
	get_tree_root().add_child(instance)
	check_eq(instance.get_batch_nodes().size(), asset.batches.size(), "one MultiMesh node per batch")
	var total_instances := 0
	for node in instance.get_batch_nodes():
		check_true(node.multimesh != null, "the batch node has a MultiMesh")
		if node.multimesh != null:
			total_instances += node.multimesh.instance_count
	check_eq(total_instances, asset.batch_instances(), "every batch instance is mounted")
	check_true(instance.get_static_nodes().size() > 0, "the static groups are mounted")
	var shell_node: MeshInstance3D = null
	for node in instance.get_static_nodes():
		if str(node.name) == "Static_roofs":
			shell_node = node
	if shell_node != null:
		check_eq(shell_node.visibility_range_end, 0.0, "the shell never culls by distance")
	check_true(instance.get_collision_shape_node() != null, "the instance carries a collision shape")
	check_true(instance.get_collision_shape_node().shape is ConcavePolygonShape3D,
		"the collision shape is the exact trimesh")
	check_true(instance.get_occluder_nodes().size() > 0, "the instance carries safe occluders")
	check_eq(instance.get_far_nodes().size(), 0, "far LOD is opt-in")

	var far_baked := _tower_asset({"far_lod": true, "far_begin": 150.0, "far_end": 400.0})
	var far_instance := RuntimeBakeInstance.new()
	far_instance.setup(far_baked["asset"], far_baked["blueprint"], {})
	get_tree_root().add_child(far_instance)
	check_eq(far_instance.get_far_nodes().size(), 1, "far LOD adds one impostor")
	if far_instance.get_far_nodes().size() == 1:
		var far_node: MeshInstance3D = far_instance.get_far_nodes()[0]
		check_almost(far_node.visibility_range_begin, 150.0, 0.01, "the impostor starts at far_begin")
		check_almost(far_node.visibility_range_end, 400.0, 0.01, "the impostor ends at far_end")
	var far_stats := far_instance.stats()
	check_true(int(far_stats.get("draw_calls_estimate", 0)) > 0, "the mount estimates its draw calls")

	_dispose(far_instance)
	_dispose(instance)


func test_district_shares_one_multimesh_per_component() -> void:
	var baked := _tower_asset()
	var asset: RuntimeAsset = baked["asset"]
	var blueprint: BuildingBlueprint = baked["blueprint"]
	var cache := RuntimeBakeCache.new()
	var district := RuntimeBakeDistrict.new()
	district.setup(cache, {})
	var entries: Array = []
	for index in 5:
		entries.append({
			"id": StringName("bld_bc54_%d" % index),
			"blueprint": blueprint,
			"transform": Transform3D(Basis(), Vector3(float(index) * 30.0, 0.0, 0.0)),
			"revision": 0,
		})
	district.set_entries(entries)
	get_tree_root().add_child(district)
	var stats := district.stats()
	check_eq(int(stats.get("designs", 0)), 1, "five copies are one design")
	check_eq(int(stats.get("buildings", 0)), 5, "all five are mounted")
	check_eq(cache.stats().get("builds", 0), 1, "the asset is baked once")
	check_eq(int(cache.stats().get("builds", 0)) + int(cache.stats().get("hits", 0)), 5,
		"every copy is one lookup")
	check_eq(int(cache.stats().get("key_computations", 0)), 1,
		"the district hashes the shared design once, not once per mount")
	for node in district.get_multimesh_nodes():
		if str(node.name).begins_with("Batch_"):
			var batch := _batch_for_name(asset, str(node.name))
			if batch != null:
				check_eq(node.multimesh.instance_count, batch.count() * 5,
					"a batch instance group holds one set per building")
	check_eq(district.get_body_nodes().size(), 5, "collision stays per building")
	check_true(district.get_occluder_roots().size() >= 5, "occluders follow every copy")
	var unbaked_surfaces := BuildingShellBuilder.build_mesh(blueprint).get_surface_count()
	var unbaked_draws := unbaked_surfaces * 5
	check_lt(float(stats.get("draw_calls_estimate", 0)), float(unbaked_draws),
		"the district draws fewer times than five separate mounts")
	_dispose(district)


func _batch_for_name(asset: RuntimeAsset, node_name: String) -> RuntimeBatch:
	for batch in asset.batches:
		var suffix := String(batch.primary_material())
		if node_name.ends_with("_%s" % (suffix if not suffix.is_empty() else "mix")):
			return batch
	return null


# --- editor data -------------------------------------------------------------


func test_bake_does_not_mutate_editor_data() -> void:
	var draft := _tower_draft(4)
	var result := _assemble(draft)
	var blueprint: BuildingBlueprint = result.get("blueprint", null)
	if blueprint == null:
		check_true(false, "the tower fixture assembles")
		return
	var before := blueprint.to_dict()
	var before_draft := draft.duplicate(true)
	RuntimeBake.build(blueprint, {}, result)
	var cache := RuntimeBakeCache.new()
	cache.get_asset(blueprint)
	check_eq(count_differences(before, blueprint.to_dict(), "blueprint"), 0,
		"the bake leaves the blueprint value alone")
	var changed := first_difference(before_draft, draft, "draft")
	check_eq(changed, "", "the bake leaves the draft alone")
	check_eq(blueprint.facade_material_id, &"brick", "the facade is unchanged")


func test_cache_rehashes_only_when_the_revision_changes() -> void:
	var baked := _tower_asset()
	var blueprint: BuildingBlueprint = baked["blueprint"]
	if blueprint == null:
		check_true(false, "the tower fixture assembles")
		return
	var cache := RuntimeBakeCache.new()
	var first := cache.get_asset(blueprint, {}, {}, 3)
	var second := cache.get_asset(blueprint, {}, {}, 3)
	check_true(first == second, "an unchanged revision reuses the asset")
	check_eq(cache.stats().get("builds"), 1, "one build")
	check_eq(cache.stats().get("key_computations"), 1, "one canonical key for one revision")
	cache.get_asset(blueprint, {}, {}, 4)
	check_eq(cache.stats().get("key_computations"), 2, "a new revision rehashes the value")
	check_eq(cache.stats().get("builds"), 1, "an unchanged value still reuses the asset")
	cache.get_asset(blueprint, {"detail_cull": 90.0}, {}, 3)
	check_eq(cache.stats().get("key_computations"), 3, "different bake options rehash")
	check_eq(cache.stats().get("builds"), 2, "different bake options build a second asset")
	var before := int(cache.stats().get("key_computations", 0))
	cache.get_asset(blueprint)
	check_eq(cache.stats().get("key_computations"), before + 1,
		"with no revision the value is hashed every time")


# --- harness -----------------------------------------------------------------


func _dispose(node: Node) -> void:
	if node == null:
		return
	var root := get_tree_root()
	if root != null and node.get_parent() != null:
		node.get_parent().remove_child(node)
	node.free()
