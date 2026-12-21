extends "res://tests/TestCase.gd"
## Lane B gates (P1.4, skills/05 §8): money, purity, openings, welding, roofs,
## JSON refusal, placement undo, slabs, registry persistence, the library and the
## studio scene. Every fixture is built here; no test reads a lane A asset.

const STUDIO_SCENE := "res://systems/building_editor/BuildingStudio.tscn"


## A plane tilted in X, for the grading/slope cases (BuildingSitePrep samples it).
class FakeSlope extends Node:
	var gradient := 0.0

	func get_height_at(x: float, _z: float) -> float:
		return x * gradient


## Records the two CR-012 facade calls PlaceBuildingCommand makes.
class FakeGradingTerrain extends Node:
	var applied: Array = []
	var undone: Array = []

	func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant:
		applied.append({"footprint": footprint, "target_y": target_y})
		return 7

	func undo_grading(token: Variant) -> void:
		undone.append(token)


## A flat, registered-looking terrain with a real heightmap for the pad clearance.
class ClearanceTerrain extends Node:
	var canvas: TerrainCanvas

	func get_height_at(x: float, z: float) -> float:
		return canvas.get_height_at(x, z)

	func get_canvas() -> TerrainCanvas:
		return canvas


# --- fixtures ---------------------------------------------------------------


func _opening(kind: String, t: float, width: float, height: float, sill: float) -> Dictionary:
	return {"kind": kind, "t": t, "width": width, "height": height, "sill": sill}


## 15 x 10 m, one storey at 3.2 m, brand brick, flat roof, 2 doors and 8 windows.
## The hand-computed price is asserted in test_box_cost_matches_the_hand_worked_bill.
func _box_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"test_box"
	blueprint.name = "Test Box"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"

	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, 15.0, 10.0), &"brick", 0.2)
	var south := floor.walls[0] as WallSegment
	var east := floor.walls[1] as WallSegment
	var north := floor.walls[2] as WallSegment
	var west := floor.walls[3] as WallSegment
	south.openings.append(_opening("door", 0.25, 0.9, 2.1, 0.0))
	south.openings.append(_opening("door", 0.75, 0.9, 2.1, 0.0))
	south.openings.append(_opening("window", 0.1, 1.2, 1.2, 1.0))
	south.openings.append(_opening("window", 0.9, 1.2, 1.2, 1.0))
	east.openings.append(_opening("window", 0.3, 1.2, 1.2, 1.0))
	east.openings.append(_opening("window", 0.7, 1.2, 1.2, 1.0))
	north.openings.append(_opening("window", 0.3, 1.2, 1.2, 1.0))
	north.openings.append(_opening("window", 0.7, 1.2, 1.2, 1.0))
	west.openings.append(_opening("window", 0.3, 1.2, 1.2, 1.0))
	west.openings.append(_opening("window", 0.7, 1.2, 1.2, 1.0))
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


## Closed rectangle, no openings, chosen roof type.
func _rect_blueprint(width: float, depth: float, roof: int) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"test_rect_%d_%d" % [int(width), int(depth)]
	blueprint.name = "Test Rect"
	blueprint.roof_type = roof
	blueprint.facade_material_id = &"brick"
	var floor := FloorData.new()
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, width, depth), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


## Concave L: 8 x 4 bottom strip plus 4 x 4 upper-left = 48 m².
func _l_blueprint(roof: int) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"test_l_shape"
	blueprint.name = "Test L"
	blueprint.roof_type = roof
	blueprint.facade_material_id = &"brick"
	var floor := FloorData.new()
	floor.ceiling_height = 3.2
	var corners: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(8.0, 0.0),
		Vector2(8.0, 4.0),
		Vector2(4.0, 4.0),
		Vector2(4.0, 8.0),
		Vector2(0.0, 8.0),
	]
	for i in corners.size():
		floor.add_wall(corners[i], corners[(i + 1) % corners.size()], &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


func _find_studio_tile(node: Node) -> ToolTile:
	var tile := node as ToolTile
	if tile != null and tile.id == &"studio":
		return tile
	for child in node.get_children():
		var found := _find_studio_tile(child)
		if found != null:
			return found
	return null


func _instance(blueprint: BuildingBlueprint, id: StringName, centre: Vector2) -> BuildingInstance:
	var instance := BuildingInstance.new()
	instance.id = id
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(centre.x, 0.0, centre.y))
	return instance


# --- 1. costs ---------------------------------------------------------------


func test_box_cost_matches_the_hand_worked_bill() -> void:
	var blueprint := _box_blueprint()
	# walls    50 m x 3.2 m = 160 m² x §185 = 2,960,000
	# slabs    15 x 10 = 150 m² x §120 = 1,800,000
	# roof     flat 150 m² x §90 = 1,350,000
	# openings 2 x §450 + 8 x §280 = 314,000
	# base     150 m² x 1 storey x §85 = 1,275,000
	# subtotal 7,699,000 x brick 1.15 = 8,853,850 -> rounded 8,853,900
	check_almost(blueprint.wall_area_total(), 160.0, 0.001, "160 m² of wall face")
	check_almost(blueprint.footprint_area(), 150.0, 0.001, "150 m² footprint")
	check_eq(blueprint.opening_count("door"), 2, "two doors")
	check_eq(blueprint.opening_count("window"), 8, "eight windows")
	check_eq(blueprint.calculate_base_cost(), 8_853_900, "box shell to the cent")


func test_cost_is_pure() -> void:
	var blueprint := _box_blueprint()
	var before := JSON.stringify(blueprint.to_dict())
	var slab_before := blueprint.floors[0].slab_polygon.duplicate()
	var first := blueprint.calculate_base_cost()
	var second := blueprint.calculate_base_cost()
	check_eq(first, second, "same blueprint, same price")
	check_eq(JSON.stringify(blueprint.to_dict()), before, "costing does not mutate the blueprint")
	check_eq(blueprint.floors[0].slab_polygon, slab_before, "the cached slab polygon is untouched")
	check_eq(blueprint.floors[0].walls.size(), 4, "no wall was added or removed")
	check_eq(blueprint.floors[0].opening_count(), 10, "opening list unchanged")


func test_arc_length_is_charged_not_the_chord() -> void:
	var straight := BuildingBlueprint.new()
	straight.id = &"test_straight_wall"
	straight.name = "Straight"
	straight.facade_material_id = &"brick"
	var straight_floor := FloorData.new()
	straight_floor.ceiling_height = 3.2
	var wall := straight_floor.add_wall(Vector2.ZERO, Vector2(10.0, 0.0))
	straight.floors.append(straight_floor)
	var straight_cost := straight.calculate_base_cost()

	var curved := BuildingBlueprint.new()
	curved.id = &"test_arc_wall"
	curved.name = "Curved"
	curved.facade_material_id = &"brick"
	var curved_floor := FloorData.new()
	curved_floor.ceiling_height = 3.2
	var arc := curved_floor.add_wall(Vector2.ZERO, Vector2(10.0, 0.0))
	arc.arc_bulge = 0.25
	arc.kind = WallSegment.Kind.ARC
	curved.floors.append(curved_floor)
	check_true(arc.validate(), "the arc wall is legal")
	check_almost(arc.chord_length(), 10.0, 0.0001, "chord is 10 m")
	check_almost(arc.length(), 11.5911, 0.01, "analytic arc length ~11.59 m")
	check_true(curved.calculate_base_cost() > straight_cost, "a curve costs more than its chord")
	check_almost(wall.length(), 10.0, 0.0001, "the straight wall is still 10 m")


# --- 2. openings ------------------------------------------------------------


func test_one_window_splits_the_face_into_eight_quads() -> void:
	var wall := WallSegment.new()
	wall.set_endpoints(Vector2.ZERO, Vector2(6.0, 0.0))
	wall.height = 3.2
	wall.thickness = 0.2
	wall.openings.append(_opening("window", 0.5, 1.2, 1.2, 1.0))
	check_eq(WallMeshBuilder.face_quad_count(wall), WallMeshBuilder.QUADS_PER_OPENING_FACE, "8 quads on the face")
	check_eq(WallMeshBuilder.QUADS_PER_OPENING_FACE, 8, "3 x 3 split minus the hole")

	var floor := FloorData.new()
	floor.ceiling_height = 3.2
	floor.walls.append(wall)
	var mesh := WallMeshBuilder.build(floor)
	check_eq(mesh.get_surface_count(), 1, "one material, one surface")
	var arrays := mesh.surface_get_arrays(0)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	check_eq(indices.size(), 19 * 6, "19 quads = 38 triangles = 114 indices")
	check_eq(vertices.size(), normals.size(), "a normal per vertex")
	check_eq(indices.size() / 3, 38, "38 triangles")

	var seen: Dictionary = {}
	var duplicates := 0
	for i in vertices.size():
		var key := "%s|%s" % [vertices[i], normals[i]]
		if seen.has(key):
			duplicates += 1
		seen[key] = true
	check_eq(duplicates, 0, "no duplicate (position, normal) vertex")
	check_eq(seen.size(), vertices.size(), "every vertex is unique")


func test_floor_without_openings_has_no_hole() -> void:
	var wall := WallSegment.new()
	wall.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	wall.height = 3.0
	check_eq(WallMeshBuilder.face_quad_count(wall), 1, "a plain wall face is one quad")


func test_wall_endpoints_snap_to_the_structural_grid() -> void:
	var wall := WallSegment.new()
	wall.set_endpoints(Vector2(0.13, 0.06), Vector2(4.37, 3.18))
	check_false(wall.validate(), "the unsnapped wall is off the 0.25 m grid")
	wall.snap_endpoints()
	check_eq(wall.start_pt, Vector2(0.25, 0.0), "start lands on the 0.25 m grid")
	check_eq(wall.end_pt, Vector2(4.25, 3.25), "end lands on the 0.25 m grid")
	check_true(wall.validate(), "the snapped wall validates")


func test_floor_refuses_a_wall_taller_than_its_storey() -> void:
	var floor := FloorData.new()
	floor.ceiling_height = 3.0
	floor.rect_walls(Rect2(0.0, 0.0, 4.0, 4.0))
	check_true(floor.validate(), "matching walls validate")
	floor.walls[0].height = 4.0
	check_false(floor.validate(), "a wall above the ceiling is invalid")


# --- 3. slabs and welding ---------------------------------------------------


func test_slab_walks_the_outer_face_around_a_t_junction() -> void:
	var floor := FloorData.new()
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, 10.0, 8.0))
	floor.add_wall(Vector2(5.0, 0.0), Vector2(5.0, 8.0))
	var polygon := floor.compute_slab_polygon()
	check_true(polygon.size() >= 4, "the outer boundary is a loop")
	check_almost(floor.footprint_area(), 80.0, 0.001, "10 x 8 outer face, partition excluded")
	floor.rebuild_slab()
	check_eq(floor.slab_polygon, polygon, "rebuild_slab stores the same loop")
	var blueprint := BuildingBlueprint.new()
	blueprint.floors.append(floor)
	check_eq(blueprint.get_floor_slab(0), polygon, "the cached loop is the read path")
	check_almost(FloorData.new().footprint_area(), 0.0, 0.0001, "an empty floor has no slab")


func test_open_wall_graph_has_no_slab() -> void:
	var floor := FloorData.new()
	floor.add_wall(Vector2.ZERO, Vector2(5.0, 0.0))
	floor.add_wall(Vector2(5.0, 0.0), Vector2(5.0, 5.0))
	floor.add_wall(Vector2(5.0, 5.0), Vector2(0.0, 5.0))
	check_true(floor.compute_slab_polygon().is_empty(), "a dangling end yields no slab")
	check_false(floor.rebuild_slab(), "rebuild reports the open shell")


func test_l_shape_slab_is_the_concave_outline() -> void:
	var blueprint := _l_blueprint(BuildingBlueprint.RoofType.FLAT)
	var polygon := blueprint.compute_footprint_polygon()
	check_eq(polygon.size(), 6, "six corners")
	check_almost(blueprint.footprint_area(), 48.0, 0.001, "32 + 16 = 48 m²")
	check_false(blueprint.is_footprint_convex(), "the L is concave")


func test_in_place_wall_edit_invalidates_the_slab_cache() -> void:
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var floor := blueprint.floors[0]
	var south := floor.walls[0] as WallSegment
	var east := floor.walls[1] as WallSegment
	var north := floor.walls[2] as WallSegment
	check_almost(blueprint.footprint_area(), 80.0, 0.001, "the box starts 10 x 8")
	south.end_pt = Vector2(12.0, 0.0)
	east.start_pt = Vector2(12.0, 0.0)
	east.end_pt = Vector2(12.0, 8.0)
	north.start_pt = Vector2(12.0, 8.0)
	check_almost(blueprint.footprint_area(), 96.0, 0.001, "a direct wall edit is priced on the next read")
	check_almost(_concrete_top_area(BuildingShellBuilder.build_mesh(blueprint)), 96.0, 0.001, "a direct wall edit is meshed on the next read")
	check_true(floor.rebuild_slab(), "the rebuilt snapshot closes")
	check_almost(blueprint.footprint_area(), 96.0, 0.001, "the rebuilt snapshot still prices 96 m²")


func test_legacy_serialized_slab_is_not_trusted_without_walls() -> void:
	var floor := FloorData.new()
	floor.slab_polygon = PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(4.0, 0.0), Vector2(4.0, 4.0), Vector2(0.0, 4.0),
	])
	check_false(floor.is_slab_current(), "a serialized slab with no wall source is stale")
	var blueprint := BuildingBlueprint.new()
	blueprint.floors.append(floor)
	check_true(blueprint.get_floor_slab(0).is_empty(), "the walk with no walls is empty")


func test_slab_cache_follows_an_arc_edit() -> void:
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var floor := blueprint.floors[0]
	var cached := blueprint.get_floor_slab(0)
	(floor.walls[0] as WallSegment).arc_bulge = 0.15
	var curved := blueprint.get_floor_slab(0)
	check_false(curved == cached, "an arc edit invalidates the cached loop")
	check_almost(blueprint.footprint_area(), floor.footprint_area(), 0.001, "the priced loop matches the direct walk")


func test_slab_cache_follows_add_and_remove() -> void:
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var floor := blueprint.floors[0]
	floor.walls.remove_at(3)
	check_true(blueprint.get_floor_slab(0).is_empty(), "an open shell is no longer priced from the cache")
	floor.add_wall(Vector2(0.0, 8.0), Vector2(0.0, 0.0), &"brick", 0.2)
	check_almost(blueprint.footprint_area(), 80.0, 0.001, "closing the shell prices the full box again")


func test_a_dirty_wall_edit_is_repaired_by_the_mesh_and_price_reads() -> void:
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var floor := blueprint.floors[0]
	var before_mesh := BuildingShellBuilder.build_mesh(blueprint)
	check_almost(_concrete_top_area(before_mesh), 80.0, 0.001, "the starting slab top is 10 x 8")
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var cached_before := registry.get_mesh_for(blueprint)
	check_false(floor.is_slab_dirty(), "a rebuilt floor starts clean")

	_widen_floor_to_12(floor)
	check_true(floor.is_slab_dirty(), "a wall setter marks the floor dirty")
	check_false(floor.is_slab_current(), "a dirty slab is not current")
	var after_mesh := BuildingShellBuilder.build_mesh(blueprint)
	check_almost(_concrete_top_area(after_mesh), 96.0, 0.001, "the mesh top slab is the new 12 x 8, not the old 10 x 8")
	check_false(floor.is_slab_dirty(), "the mesh read repaired the dirty cache")
	check_true(floor.is_slab_current(), "the repaired slab is current")
	check_eq(blueprint.calculate_base_cost(), 5_980_000, "the price uses the same repaired slab")
	var cached_after := registry.get_mesh_for(blueprint)
	check_true(cached_after != cached_before, "the registry mesh key follows the wall edit")
	check_almost(_concrete_top_area(cached_after), 96.0, 0.001, "the registry mesh is the new slab")
	registry.shutdown()
	registry.free()


func test_commit_wall_edit_rebuilds_and_clears_dirty() -> void:
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var floor := blueprint.floors[0]
	var before_slab := floor.slab_polygon.duplicate()
	_widen_floor_to_12(floor)
	check_true(floor.is_slab_dirty(), "the edit is dirty before the commit")
	check_true(floor.commit_wall_edit(), "the edit commit rebuilds the closed shell")
	check_false(floor.is_slab_dirty(), "the commit clears the dirty flag")
	check_true(floor.is_slab_current(), "the committed slab is current")
	check_almost(absf(Geom2D.signed_area(floor.slab_polygon)), 96.0, 0.001, "the committed slab is 12 x 8")
	check_false(floor.slab_polygon == before_slab, "the cached loop is not the old box")
	check_eq(blueprint.calculate_base_cost(), 5_980_000, "the price uses the committed slab")
	check_almost(_concrete_top_area(BuildingShellBuilder.build_mesh(blueprint)), 96.0, 0.001, "the committed mesh slab is 12 x 8")
	floor.invalidate_slab()
	check_true(floor.is_slab_dirty(), "invalidate_slab marks a clean slab stale")
	check_true(floor.commit_wall_edit(), "a second commit rebuilds it")
	check_false(floor.is_slab_dirty(), "the second commit clears the flag")


func test_set_arc_bulge_marks_the_slab_dirty() -> void:
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var floor := blueprint.floors[0]
	var wall := floor.walls[0] as WallSegment
	wall.set_arc_bulge(0.15)
	check_true(floor.is_slab_dirty(), "the arc edit setter marks the slab dirty")
	check_false(floor.is_slab_current(), "the arc edit is not current")
	check_true(floor.ensure_slab_current(), "the closed arc shell rebuilds")
	check_false(floor.is_slab_dirty(), "the read clears the arc dirty flag")
	check_almost(blueprint.footprint_area(), floor.footprint_area(), 0.001, "the arc slab matches the direct walk")


func test_snap_endpoints_marks_the_slab_dirty() -> void:
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var floor := blueprint.floors[0]
	var wall := floor.walls[0] as WallSegment
	wall.start_pt = Vector2(0.03, 0.02)
	check_false(floor.is_slab_dirty(), "a raw field write alone leaves the flag alone")
	wall.snap_endpoints()
	check_eq(wall.start_pt, Vector2.ZERO, "the endpoint snaps to the grid")
	check_true(floor.is_slab_dirty(), "snap_endpoints marks the slab dirty")
	floor.ensure_slab_current()
	check_false(floor.is_slab_dirty(), "the read repairs the snapped wall")
	check_almost(absf(Geom2D.signed_area(floor.slab_polygon)), 80.0, 0.001, "the snapped box keeps its 80 m² slab")


func test_add_and_remove_wall_mark_the_slab_dirty() -> void:
	var floor := FloorData.new()
	floor.rect_walls(Rect2(0.0, 0.0, 10.0, 8.0))
	floor.rebuild_slab()
	check_false(floor.is_slab_dirty(), "a rebuilt floor starts clean")
	var partition := floor.add_wall(Vector2(5.0, 0.0), Vector2(5.0, 8.0))
	check_true(floor.is_slab_dirty(), "a new wall marks the slab dirty")
	check_true(floor.remove_wall(partition), "remove_wall removes the partition")
	check_true(floor.is_slab_dirty(), "a removed wall marks the slab dirty")
	check_true(floor.commit_wall_edit(), "the commit rebuilds the outer loop")
	check_almost(absf(Geom2D.signed_area(floor.slab_polygon)), 80.0, 0.001, "the partition never changes the outer face")
	partition.set_endpoints(Vector2(5.0, 0.0), Vector2(5.0, 4.0))
	check_false(floor.is_slab_dirty(), "a removed wall stops marking the slab")


func test_a_cloned_floor_tracks_wall_edits() -> void:
	var floor := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT).floors[0]
	var copy := floor.clone()
	var wall := copy.walls[0] as WallSegment
	wall.set_endpoints(wall.start_pt, Vector2(12.0, 0.0))
	check_true(copy.is_slab_dirty(), "a cloned floor tracks its own walls")
	check_false(floor.is_slab_dirty(), "the source floor is not marked by the copy's edit")


func test_a_duplicated_blueprint_tracks_wall_edits() -> void:
	var source := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var copy := source.duplicate_blueprint()
	var wall := copy.floors[0].walls[0] as WallSegment
	wall.set_endpoints(wall.start_pt, Vector2(12.0, 0.0))
	check_true(copy.floors[0].is_slab_dirty(), "a duplicated studio blueprint tracks its own walls")
	check_false(source.floors[0].is_slab_dirty(), "editing the copy leaves the source floor clean")


func test_a_loaded_blueprint_tracks_and_meshes_a_wall_edit() -> void:
	var source := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var loaded := BuildingBlueprint.from_json(source.to_json())
	check_true(loaded != null, "the blueprint round-trips")
	var floor := loaded.floors[0]
	check_false(floor.is_slab_dirty(), "a loaded floor starts clean")
	_widen_floor_to_12(floor)
	check_true(floor.is_slab_dirty(), "a loaded floor tracks its wall setter")
	var mesh := BuildingShellBuilder.build_mesh(loaded)
	check_almost(_concrete_top_area(mesh), 96.0, 0.001, "the loaded mesh uses the edited slab")
	check_false(floor.is_slab_dirty(), "the loaded mesh read repaired the cache")
	check_eq(loaded.calculate_base_cost(), 5_980_000, "the loaded price uses the edited slab")
	check_almost(_concrete_top_area(BuildingShellBuilder.build_mesh(loaded)), 96.0, 0.001, "the repaired loaded mesh keeps the new slab")


func test_empty_upper_floor_inherits_the_footprint() -> void:
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var upper := FloorData.new()
	upper.floor_index = 1
	upper.ceiling_height = 3.0
	blueprint.floors.append(upper)
	blueprint.rebuild_slabs()
	check_true(upper.slab_polygon.is_empty(), "an empty upper floor has no slab of its own")
	check_eq(blueprint.get_floor_slab(1), blueprint.get_floor_slab(0), "an empty upper floor inherits floor 0")


func test_open_upper_floor_does_not_inherit_the_footprint() -> void:
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var upper := FloorData.new()
	upper.floor_index = 1
	upper.ceiling_height = 3.0
	upper.add_wall(Vector2(0.0, 0.0), Vector2(10.0, 0.0))
	blueprint.floors.append(upper)
	blueprint.rebuild_slabs()
	check_true(blueprint.get_floor_slab(1).is_empty(), "a partially walled upper floor is not priced as a full slab")


func test_endpoints_within_012_metres_weld() -> void:
	var floor := FloorData.new()
	floor.ceiling_height = 3.2
	var first := floor.add_wall(Vector2(0.0, 0.0), Vector2(10.0, 0.0))
	var second := floor.add_wall(Vector2(10.1, 0.05), Vector2(10.0, 8.0))
	check_true(second.start_pt.distance_to(first.end_pt) <= FloorData.WELD_TOLERANCE, "offset is inside tolerance")
	floor.rebuild_slab()
	check_false(floor.is_slab_dirty(), "a rebuilt floor starts clean")
	check_eq(floor.weld_endpoints(FloorData.WELD_TOLERANCE), 1, "one endpoint welded")
	check_true(floor.is_slab_dirty(), "welding marks the slab dirty")
	check_eq(second.start_pt, first.end_pt, "the corner is now one shared point")
	check_eq(floor.weld_endpoints(), 0, "welding is idempotent")

	second.start_pt = Vector2(10.25, 0.05)
	check_eq(floor.weld_endpoints(FloorData.WELD_TOLERANCE), 0, "a 0.25 m gap is not welded")
	check_ne(second.start_pt, first.end_pt, "the far endpoint stays where the user put it")


# --- 4. roofs ---------------------------------------------------------------


func test_gable_rides_the_long_axis_on_a_10_by_20() -> void:
	var blueprint := _rect_blueprint(20.0, 10.0, BuildingBlueprint.RoofType.GABLE)
	check_almost(blueprint.footprint_area(), 200.0, 0.001, "20 x 10 footprint")
	check_eq(blueprint.effective_roof_type_name(), &"GABLE", "the cost table id is the enum key")
	check_true(blueprint.is_footprint_convex(), "the rectangle is convex")

	var ridge := RoofGenerator.gable_ridge(blueprint.compute_footprint_polygon())
	check_eq(ridge.size(), 2, "one ridge segment")
	check_almost(ridge[0].y, 5.0, 0.001, "ridge sits at mid-depth")
	check_almost(ridge[1].y, 5.0, 0.001, "both ridge ends are at mid-depth")
	check_almost(ridge[0].distance_to(ridge[1]), 20.0, 0.001, "ridge runs the 20 m axis")

	check_eq(blueprint.effective_roof_type(), BuildingBlueprint.RoofType.GABLE, "gable is built")
	check_almost(BuildingCosts.roof_area(blueprint), 200.0 / cos(deg_to_rad(30.0)), 0.001, "area = footprint / cos 30")

	var mesh := RoofGenerator.build(blueprint)
	check_true(mesh.get_surface_count() >= 1, "the roof mesh has geometry")
	var planes: Dictionary = {}
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size() - 2, 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			var normal := (b - a).cross(c - a).normalized()
			if absf(normal.y) <= 0.1:
				continue
			planes[Vector3(snappedf(normal.x, 0.01), snappedf(normal.y, 0.01), snappedf(normal.z, 0.01))] = true
	check_eq(planes.size(), 2, "exactly two slope planes")


func test_concave_footprint_falls_back_to_flat_with_one_toast() -> void:
	RoofGenerator.clear_warning_cache()
	var blueprint := _l_blueprint(BuildingBlueprint.RoofType.GABLE)
	check_false(blueprint.is_footprint_convex(), "fixture is concave")
	check_eq(blueprint.effective_roof_type(), BuildingBlueprint.RoofType.FLAT, "data resolves the fallback")

	var messages: Array[String] = []
	var collector := func(_severity: int, message: String) -> void:
		messages.append(message)
	EventBus.toast.connect(collector)
	check_eq(RoofGenerator.effective_roof_type(blueprint), BuildingBlueprint.RoofType.FLAT, "generator resolves it too")
	var mesh := RoofGenerator.build(blueprint)
	check_true(mesh.get_surface_count() >= 1, "the flat fallback still builds")
	RoofGenerator.build(blueprint)
	check_eq(messages.size(), 1, "exactly one toast, however often the roof is rebuilt")
	EventBus.toast.disconnect(collector)
	RoofGenerator.clear_warning_cache()


func test_parapet_works_on_a_concave_footprint() -> void:
	var blueprint := _l_blueprint(BuildingBlueprint.RoofType.PARAPET)
	check_eq(blueprint.effective_roof_type(), BuildingBlueprint.RoofType.PARAPET, "a parapet needs no convexity")
	var mesh := RoofGenerator.build(blueprint)
	check_true(mesh.get_surface_count() >= 1, "parapet geometry exists")
	check_eq(RoofGenerator.effective_roof_type(blueprint), BuildingBlueprint.RoofType.PARAPET, "no fallback toast")


# --- 5. blueprint JSON ------------------------------------------------------


func test_json_round_trip_keeps_types_and_prices() -> void:
	var blueprint := _box_blueprint()
	var text := blueprint.to_json()
	var loaded := BuildingBlueprint.from_json(text)
	check_true(loaded != null, "the shared JSON imports")
	if loaded == null:
		return
	check_eq(loaded.id, blueprint.id, "id survives")
	check_eq(typeof(loaded.save_version), TYPE_INT, "save_version is an int after JSON")
	check_eq(typeof(loaded.floors[0].floor_index), TYPE_INT, "floor_index is an int")
	check_eq(typeof(loaded.floors[0].walls[0].openings[0]["t"]), TYPE_FLOAT, "opening t is a float")
	check_eq(loaded.floors[0].walls.size(), 4, "four walls")
	check_eq(loaded.floors[0].opening_count(), 10, "ten openings")
	check_eq(loaded.calculate_base_cost(), 8_853_900, "the imported shell costs the same")
	check_eq(JSON.stringify(loaded.to_dict()), JSON.stringify(blueprint.to_dict()), "dict round-trip is lossless")


func test_json_refuses_every_kind_of_corruption() -> void:
	var blueprint := _box_blueprint()

	var bad_height := blueprint.to_dict()
	bad_height["floors"][0]["ceiling_height"] = 99.0
	check_true(BuildingBlueprint.from_dict(bad_height) == null, "out-of-range storey height is refused")

	var bad_roof := blueprint.to_dict()
	bad_roof["roof_type"] = "PYRAMID"
	check_true(BuildingBlueprint.from_dict(bad_roof) == null, "an unknown roof enum is refused")

	var bad_opening := blueprint.to_dict()
	bad_opening["floors"][0]["walls"][0]["openings"][0]["t"] = 1.5
	check_true(BuildingBlueprint.from_dict(bad_opening) == null, "an out-of-range opening is refused")

	var bad_point := blueprint.to_dict()
	bad_point["floors"][0]["walls"][0]["start"] = "oops"
	check_true(BuildingBlueprint.from_dict(bad_point) == null, "a non-array point is refused")

	var bad_version := blueprint.to_dict()
	bad_version["save_version"] = 99
	check_true(BuildingBlueprint.from_dict(bad_version) == null, "a future save version is refused")

	check_true(BuildingBlueprint.from_json("{not json") == null, "garbage JSON is refused")
	check_true(BuildingBlueprint.from_json("[]") == null, "a JSON array is refused")
	check_true(BuildingInstance.from_dict({}) == null, "an empty instance is refused")


func test_off_grid_wall_endpoints_are_refused_at_the_blueprint_boundary() -> void:
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	check_true(blueprint.validate(), "the starting shell sits on the 0.25 m grid")
	var wall := blueprint.floors[0].walls[0] as WallSegment
	wall.start_pt = Vector2(0.06, 0.0)
	check_false(wall.is_on_structural_grid(), "the moved endpoint is off grid")
	check_false(wall.validate(), "the off-grid wall is invalid")
	check_false(blueprint.validate(), "an off-grid endpoint invalidates the blueprint")

	var data := blueprint.to_dict()
	check_true(BuildingBlueprint.from_dict(data) == null, "an imported dict with an off-grid wall is refused")
	check_true(BuildingBlueprint.from_json(JSON.stringify(data)) == null, "an imported JSON with an off-grid wall is refused")
	check_eq(blueprint.to_json(), "", "saving the off-grid blueprint to JSON is refused")
	check_eq(BlueprintLibrary.export_json(blueprint), "", "exporting the off-grid blueprint is refused")
	check_eq(BlueprintLibrary.save_user(blueprint), ERR_INVALID_DATA, "saving the off-grid blueprint to the library is refused")

	check_true(BlueprintLibrary.ensure_user_dir(), "the user library directory exists")
	var off_grid_path := "user://blueprints/test_off_grid.tres"
	check_eq(ResourceSaver.save(blueprint, off_grid_path), OK, "write a foreign off-grid .tres")
	check_true(BlueprintLibrary.load_blueprint(&"test_off_grid") == null, "an off-grid .tres is refused on load")
	check_eq(DirAccess.remove_absolute(off_grid_path), OK, "remove the temporary off-grid .tres")

	wall.snap_endpoints()
	check_true(wall.is_on_structural_grid(), "snapping puts the endpoint back on the grid")
	check_true(blueprint.validate(), "the snapped shell validates")
	var restored := BuildingBlueprint.from_json(blueprint.to_json())
	check_true(restored != null, "the snapped shell imports")
	if restored != null:
		check_eq(restored.floors[0].walls[0].start_pt, Vector2.ZERO, "the imported endpoint is on the grid")


# --- 6. placement + undo ----------------------------------------------------


func test_place_command_charges_and_undo_restores_the_treasury() -> void:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _box_blueprint()
	var instance := _instance(blueprint, &"bld_test_place", Vector2(60.0, 60.0))
	var placement := {
		"cost": {
			"base_cents": 1_000,
			"grading_cents": 200,
			"demolition_cents": 0,
			"total_cents": 1_200,
		},
		"replaced": [],
	}
	var original := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(10_000)

	var command := PlaceBuildingCommand.new(registry, instance, placement)
	check_eq(command.total_cents, 1_200, "the command records the quoted total")
	check_true(command.execute(), "execute succeeds")
	check_eq(EconomyManager.get_balance_cents(), 8_800, "execute spends the recorded total")
	check_true(registry.has(&"bld_test_place"), "the instance is in the registry")

	check_true(command.undo(), "undo succeeds")
	check_eq(EconomyManager.get_balance_cents(), 10_000, "undo refunds to the cent")
	check_false(registry.has(&"bld_test_place"), "undo removes the instance")
	check_eq(registry.get_count(), 0, "nothing is left behind")
	check_false(command.undo(), "a second undo is refused")

	EconomyManager.set_balance_cents(original)
	registry.shutdown()
	registry.free()


func test_place_command_levels_and_restores_the_pad() -> void:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _box_blueprint()
	var instance := _instance(blueprint, &"bld_test_grading", Vector2(60.0, 60.0))
	var placement := {
		"cost": {"base_cents": 1_000, "grading_cents": 200, "demolition_cents": 0, "total_cents": 1_200},
		"replaced": [],
	}
	var fake := FakeGradingTerrain.new()
	var original := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(10_000)
	var command := PlaceBuildingCommand.new(registry, instance, placement)
	command.terrain = fake
	check_true(command.execute(), "execute succeeds")
	check_eq(fake.applied.size(), 1, "the pad is levelled once")
	if not fake.applied.is_empty():
		var call: Dictionary = fake.applied[0]
		check_eq(float(call["target_y"]), instance.get_base_y(), "the pad targets the building base")
		check_eq((call["footprint"] as PackedVector2Array).size(), 4, "the world footprint is levelled")
	check_true(command.undo(), "undo succeeds")
	check_eq(fake.undone.size(), 1, "one grading token is restored")
	if not fake.undone.is_empty():
		check_eq(int(fake.undone[0]), 7, "undo restores the applied token")
	EconomyManager.set_balance_cents(original)
	fake.free()
	registry.shutdown()
	registry.free()


func test_place_command_refuses_when_the_treasury_is_short() -> void:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _box_blueprint()
	var instance := _instance(blueprint, &"bld_test_poor", Vector2(80.0, 80.0))
	var placement := {"cost": {"base_cents": 5_000, "total_cents": 5_000}, "replaced": []}
	var original := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(500)
	var messages: Array[String] = []
	var collector := func(_severity: int, message: String) -> void:
		messages.append(message)
	var notice_collector := func(notice: Dictionary) -> void:
		messages.append(str(notice.get("text", "")))
	EventBus.toast.connect(collector)
	EventBus.notice_posted.connect(notice_collector)

	var command := PlaceBuildingCommand.new(registry, instance, placement)
	check_false(command.execute(), "an unaffordable placement is refused")
	check_eq(EconomyManager.get_balance_cents(), 500, "the treasury is untouched")
	check_false(registry.has(&"bld_test_poor"), "nothing was placed")
	check_eq(messages.size(), 1, "the refusal explains itself once")

	EventBus.toast.disconnect(collector)
	EventBus.notice_posted.disconnect(notice_collector)
	EconomyManager.set_balance_cents(original)
	registry.shutdown()
	registry.free()


func test_placer_refuses_a_pad_inside_the_grading_halo() -> void:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _box_blueprint()
	check_true(registry.add(_instance(blueprint, &"halo_neighbour", Vector2.ZERO)), "the neighbour is registered")
	var config := TerrainConfig.new()
	config.resolution = 129
	config.mesh_grid = 32
	config.chunk_count = 8
	var canvas := TerrainCanvas.new()
	canvas.configure(config, false)
	var terrain := ClearanceTerrain.new()
	terrain.canvas = canvas
	var original := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(50_000_000)
	var placer := BuildingPlacer.new(registry, terrain)
	var close := placer.compute(blueprint, Vector2(0.0, 10.5), 0.0, false, false)
	check_false(bool(close.get("valid", true)), "a 0.5 m gap is refused")
	check_eq(close.get("reason_id", &""), &"overlap", "the refusal names the clearance")
	var far := placer.compute(blueprint, Vector2(0.0, 21.0), 0.0, false, false)
	check_eq(far.get("reason_id", &""), BuildingPlacer.REASON_OK, "a clear site still places")
	EconomyManager.set_balance_cents(original)
	terrain.free()
	canvas.free()
	registry.shutdown()
	registry.free()


func test_placer_reports_overlap_and_prices_the_replacement() -> void:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _box_blueprint()
	check_true(registry.add(_instance(blueprint, &"bld_blocker", Vector2(40.0, 40.0))), "blocker placed")
	var placer := BuildingPlacer.new(registry)

	var free_result := placer.compute(blueprint, Vector2(100.0, 100.0), 0.0, false, false)
	check_true(bool(free_result["valid"]), "clear ground is buildable")
	check_eq(free_result["reason_id"], BuildingPlacer.REASON_OK, "reason is ok")
	check_true(bool(free_result["affordable"]), "the default treasury affords it")

	var overlap := placer.compute(blueprint, Vector2(40.5, 40.0), 0.0, false, false)
	check_false(bool(overlap["valid"]), "overlap is refused")
	check_eq(overlap["reason_id"], &"overlap", "refusal names the overlap")

	var replace := placer.compute(blueprint, Vector2(40.5, 40.0), 0.0, false, true)
	check_true(bool(replace["valid"]), "replacement is allowed")
	check_eq((replace["replaced"] as Array).size(), 1, "one blocker is replaced")
	check_true(int((replace["cost"] as Dictionary)["demolition_cents"]) > 0, "replacement bills demolition")

	var outside := placer.compute(blueprint, Vector2(1000.0, 1000.0), 0.0, false, false)
	check_eq(outside["reason_id"], &"bounds", "outside the district is refused")

	check_eq(placer.compute(null, Vector2.ZERO)["reason_id"], &"no_blueprint", "no blueprint is refused")
	var open_floor := BuildingBlueprint.new()
	open_floor.id = &"test_open"
	open_floor.name = "Open"
	var one_wall := FloorData.new()
	one_wall.add_wall(Vector2.ZERO, Vector2(5.0, 0.0))
	open_floor.floors.append(one_wall)
	check_eq(placer.compute(open_floor, Vector2.ZERO)["reason_id"], &"no_slab", "an open shell is refused")

	registry.shutdown()
	registry.free()


# --- 7. registry persistence ------------------------------------------------


func test_registry_indexes_saves_and_reloads() -> void:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _box_blueprint()
	check_true(registry.add(_instance(blueprint, &"bld_saved", Vector2(20.0, 20.0))), "add succeeds")
	check_false(registry.add(_instance(blueprint, &"bld_saved", Vector2(30.0, 30.0))), "duplicate ids are refused")

	var overlap := PackedVector2Array([
		Vector2(15.0, 15.0), Vector2(25.0, 15.0), Vector2(25.0, 25.0), Vector2(15.0, 25.0),
	])
	check_eq(registry.overlaps_polygon(overlap).size(), 1, "the grid finds the overlapping shell")
	var far := PackedVector2Array([
		Vector2(100.0, 100.0), Vector2(110.0, 100.0), Vector2(110.0, 110.0), Vector2(100.0, 110.0),
	])
	check_eq(registry.overlaps_polygon(far).size(), 0, "far away overlaps nothing")
	check_true(registry.query_at(Vector2(20.0, 20.0)) != null, "point query hits the centre")
	check_true(registry.query_at(Vector2(120.0, 120.0)) == null, "point query misses empty ground")

	var state := registry.save_state()
	check_eq(int(state.get("save_version", 0)), BuildingRegistry.SAVE_VERSION, "state carries the version")
	var loaded := BuildingRegistry.new()
	check_eq(loaded.load_state(state), OK, "load accepts the state")
	check_eq(loaded.get_count(), 1, "one instance restored")
	var restored := loaded.get_instance(&"bld_saved")
	check_true(restored != null, "restored by id")
	if restored != null:
		check_eq(restored.blueprint.calculate_base_cost(), 8_853_900, "the embedded blueprint still prices")
		check_eq(restored.transform.origin, Vector3(20.0, 0.0, 20.0), "transform survives")

	check_eq(loaded.load_state({"instances": [{"garbage": true}]}), OK, "malformed entries are skipped, not fatal")
	check_eq(loaded.get_count(), 0, "the bad entry loaded nothing")

	loaded.free()
	registry.shutdown()
	registry.free()


func test_registry_save_skips_an_off_grid_instance() -> void:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _rect_blueprint(10.0, 8.0, BuildingBlueprint.RoofType.FLAT)
	var instance := _instance(blueprint, &"bld_off_grid", Vector2.ZERO)
	check_true(registry.add(instance), "the on-grid shell is placed")
	(blueprint.floors[0].walls[0] as WallSegment).start_pt = Vector2(0.06, 0.0)
	check_false(instance.is_valid(), "the placed shell is now off grid")
	var state := registry.save_state()
	check_eq((state.get("instances", []) as Array).size(), 0, "an off-grid instance is not serialized")

	var loaded := BuildingRegistry.new()
	check_eq(loaded.load_state(state), OK, "the empty state loads")
	check_eq(loaded.get_count(), 0, "no off-grid shell is restored")
	loaded.free()
	registry.shutdown()
	registry.free()


# --- 8. library -------------------------------------------------------------


func test_library_saves_and_loads_a_tres() -> void:
	var blueprint := _box_blueprint()
	blueprint.id = &"test_library_box"
	blueprint.name = "Library Box"
	check_eq(BlueprintLibrary.save_user(blueprint), OK, "save to user://blueprints")
	check_true(FileAccess.file_exists("user://blueprints/test_library_box.tres"), "the .tres exists")

	var loaded := BlueprintLibrary.load_blueprint(&"test_library_box")
	check_true(loaded != null, "load by id")
	if loaded != null:
		check_eq(loaded.name, "Library Box", "name survives")
		check_eq(loaded.calculate_base_cost(), 8_853_900, "the stored shell still prices")
		check_eq(JSON.stringify(loaded.to_dict()), JSON.stringify(blueprint.to_dict()), "the .tres round-trip is lossless")

	var stock := BlueprintLibrary.list_stock()
	check_true(stock.size() >= 2, "stock library is never empty")
	var ids: Array[StringName] = []
	for entry in stock:
		ids.append(entry.id)
		check_true(entry.validate(), "%s is valid" % entry.id)
	check_true(ids.has(StockBlueprints.TERRACE_ID), "the terrace is listed")
	check_true(ids.has(StockBlueprints.SHOP_ID), "the shop is listed")

	check_eq(BlueprintLibrary.delete_user(&"test_library_box"), OK, "delete the user copy")
	check_false(FileAccess.file_exists("user://blueprints/test_library_box.tres"), "the file is gone")


# --- 9. tool + ghost --------------------------------------------------------


func test_place_tool_previews_and_moves_the_ghost() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var host := Node3D.new()
	root.add_child(host)
	var blueprint := _box_blueprint()
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var tool := PlaceBuildingTool.new(blueprint, registry, host)
	tool.activate()
	check_true(tool.ghost != null, "activate builds the ghost")
	if tool.ghost != null:
		check_eq(tool.ghost.get_child_count(), 2, "ghost has a body and a footprint outline")
		var body := tool.ghost.get_node_or_null("Body") as MeshInstance3D
		check_true(body != null and body.mesh != null, "the ghost carries the shell mesh")
		if body != null:
			var material := body.material_override as ShaderMaterial
			check_true(material != null and material.shader != null, "the shared ghost shader loads")
			check_eq(
				body.cast_shadow,
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"a translucent preview casts no shadow"
			)
			check_true(
				body.mesh == registry.get_mesh_for(blueprint),
				"the ghost reuses the registry's cached shell mesh"
			)
		var outline := tool.ghost.get_node_or_null("Footprint") as MeshInstance3D
		check_true(outline != null, "the footprint outline exists")
		if outline != null:
			check_eq(
				outline.cast_shadow,
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"the outline casts no shadow either"
			)

	check_eq(tool.get_option_specs().size(), 3, "snap, rotation and replace options")
	tool.set_option(&"rotation", 90.0)
	check_almost(rad_to_deg(tool.rotation_rad), 90.0, 0.001, "the rotation option applies")
	tool.set_option(&"snap_mode", "Freeform")

	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(400.0, 300.0)
	var consumed := tool.handle_pointer(motion, {"hit": true, "position": Vector3(60.0, 0.0, 60.0)})
	check_true(consumed, "the tool consumes a hover over ground")
	check_false(tool.placement.is_empty(), "hovering produces a placement")
	if not tool.placement.is_empty():
		check_true(bool(tool.placement["valid"]), "clear ground previews as valid")
		var transform: Transform3D = tool.placement["transform"]
		check_almost(transform.origin.x, 60.0, 0.001, "the ghost sits under the pointer")
		var preview := tool.get_cost_preview()
		check_eq(int(preview["total_cents"]), blueprint.calculate_base_cost(), "the preview quotes the pure cost")
		check_eq((preview["items"] as Array).size(), 1, "a flat clear site has one line item")
	check_false(tool.is_armed(), "a hover is not a drag")

	tool.handle_pointer(motion, {"hit": false})
	check_true(tool.placement.is_empty(), "leaving the ground clears the preview")
	tool.deactivate()
	check_true(tool.ghost == null, "deactivate drops the ghost")
	tool.free()
	registry.shutdown()
	registry.free()
	host.free()


func test_tool_raycasts_through_the_world_camera_when_no_hit_is_supplied() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var packed := load("res://scenes/Main.tscn") as PackedScene
	check_true(packed != null, "Main.tscn loads")
	if packed == null:
		return
	var main := packed.instantiate() as Control
	check_true(main != null, "Main.tscn instantiates")
	if main == null:
		return
	root.add_child(main)

	var refs := WorldRefs.current
	check_true(refs != null, "WorldRefs is live")
	var lane: BuildingRoot = null
	for node in main.find_children("*", "Node3D", true, false):
		if node is BuildingRoot:
			lane = node as BuildingRoot
			break
	check_true(lane != null, "Main installed the building lane root")
	if refs == null or lane == null:
		main.free()
		return
	var camera := refs.world_viewport.get_camera_3d()
	check_true(camera != null, "the world viewport has a camera")
	if camera == null:
		main.free()
		return
	if camera.has_method("snap_to_target"):
		camera.call("snap_to_target")

	var tool := PlaceBuildingTool.new(_box_blueprint(), lane.registry, lane)
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(refs.world_viewport.size) * 0.5
	# Deliberately no "hit" key: the tool must raycast for itself (pipeline step 1).
	var consumed := tool.handle_pointer(motion, {})
	check_true(consumed, "the tool consumes the pointer")
	check_false(tool.placement.is_empty(), "the camera ray produced a placement")
	if not tool.placement.is_empty():
		var anchor: Vector2 = tool.placement["anchor"]
		check_almost(anchor.x, 0.0, 3.0, "the centre ray lands at the focus X")
		check_almost(anchor.y, 0.0, 3.0, "the centre ray lands at the focus Z")
		check_false(bool(tool.placement["valid"]), "raycasting on the map cannot bypass lot ownership")
	tool.free()
	main.free()


# --- 10. studio + lane root -------------------------------------------------


func test_studio_scene_opens_prices_and_closes() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var packed := load(STUDIO_SCENE) as PackedScene
	check_true(packed != null, "studio scene loads")
	if packed == null:
		return
	var studio := packed.instantiate() as BuildingStudio
	check_true(studio != null, "studio scene has the BuildingStudio script")
	if studio == null:
		return
	root.add_child(studio)
	check_false(studio.is_open(), "the studio starts closed")

	var blueprint := _box_blueprint()
	var speed_before := GameClock.get_speed_index()
	studio.open(blueprint)
	check_true(studio.is_open(), "open() shows the builder")
	check_eq(studio.get_cost_text(), EconomyManager.format_cents(blueprint.calculate_base_cost()), "the counter shows the live price")
	check_eq(GameClock.get_speed_index(), 0, "the clock pauses while building")
	var model := studio.get_node_or_null("ViewportHost/StudioViewport/StudioWorld/ModelRoot")
	check_true(model != null, "the model root exists")
	if model != null:
		# The Studio draws the shell and the roof as two nodes: the story mesh from
		# ExteriorAssembly and RoofGenerator.build() over the top story, the same
		# generator a placed building uses. The split is deliberate; isolation and
		# cutaway hide the roof with the story above the active one.
		check_eq(model.get_child_count(), 2, "the shell and its roof are drawn")
		var shell := model.get_node_or_null("StoryMesh1") as MeshInstance3D
		check_true(shell != null, "one story mesh is named StoryMesh1")
		var roof := model.get_node_or_null(BuildingStudio.ROOF_NODE) as MeshInstance3D
		check_true(roof != null, "the chosen roof is drawn as %s" % BuildingStudio.ROOF_NODE)
		if shell != null:
			check_true(shell.mesh != null and shell.mesh.get_surface_count() > 0, "the shell has geometry")
			check_true(shell.visible, "the only story is shown")
			if shell.mesh != null:
				var shell_box := shell.mesh.get_aabb()
				check_almost(shell_box.size.x, 15.0, 0.5, "the shell spans the 15 m lot side")
				check_almost(shell_box.size.z, 10.0, 0.5, "the shell spans the 10 m lot side")
				check_almost(shell_box.end.y, 3.2, 0.1, "the shell is one 3.2 m storey")
		if roof != null:
			check_true(roof.mesh != null and roof.mesh.get_surface_count() > 0, "the roof has geometry")
			check_true(shell == null or roof.mesh != shell.mesh, "the roof is its own mesh, not the shell")
			check_true(roof.visible, "the top story keeps its roof")
			check_almost(roof.transparency, 0.0, 0.001, "the top story's roof is opaque")
			if roof.mesh != null:
				var roof_box := roof.mesh.get_aabb()
				check_almost(roof_box.position.y, 3.2, 0.4, "the roof sits at the storey top, not on the ground")
				check_almost(roof_box.size.x, 15.0, 0.5, "the roof covers the shell plan")
				check_almost(roof_box.size.z, 10.0, 0.5, "the roof covers the shell plan")
	check_true(studio.get_blueprint() != null, "the studio holds a private blueprint")
	if studio.get_blueprint() != null:
		check_false(studio.get_blueprint() == blueprint, "the studio edits a duplicate, not the source")

	studio.close()
	check_false(studio.is_open(), "close() hides it")
	check_eq(GameClock.get_speed_index(), speed_before, "the clock speed is restored")
	if model != null:
		check_eq(model.get_child_count(), 0, "close() drops the shell and the roof")
	studio.free()


func test_lane_root_registers_and_releases_the_registry() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var packed := load("res://systems/building_editor/BuildingRoot.tscn") as PackedScene
	check_true(packed != null, "BuildingRoot.tscn loads")
	if packed == null:
		return
	var host := Node3D.new()
	root.add_child(host)
	var lane := packed.instantiate() as BuildingRoot
	check_true(lane != null, "the lane root scene instantiates")
	if lane == null:
		host.free()
		return
	host.add_child(lane)
	check_true(lane.registry != null, "the lane root builds its registry")
	check_eq(ServiceLocator.get_service(&"buildings"), lane.registry, "the registry is the buildings service")
	check_true(SaveService.has_provider(&"buildings"), "the registry is a save provider")

	lane.free()
	host.free()
	check_true(ServiceLocator.get_service(&"buildings") == null, "freeing the lane releases the service")
	check_false(SaveService.has_provider(&"buildings"), "and the save provider")


# --- 11. replacement undo --------------------------------------------------


func test_replaced_buildings_come_back_silently_on_undo() -> void:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _box_blueprint()
	var blocker := _instance(blueprint, &"bld_old", Vector2(25.0, 25.0))
	check_true(registry.add(blocker), "the old shell is on the map")

	var replacement := _instance(blueprint, &"bld_new", Vector2(25.5, 25.0))
	var placement := {
		"cost": {"base_cents": 1_000, "grading_cents": 0, "demolition_cents": 300, "total_cents": 1_300},
		"replaced": [blocker],
	}
	var original := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(5_000)
	var placed_ids: Array[StringName] = []
	var on_placed := func(id: StringName) -> void:
		placed_ids.append(id)
	EventBus.building_placed.connect(on_placed)

	var command := PlaceBuildingCommand.new(registry, replacement, placement)
	check_true(command.execute(), "the replacement executes")
	check_false(registry.has(&"bld_old"), "the old shell is gone")
	check_true(registry.has(&"bld_new"), "the new shell is in its place")
	check_eq(EconomyManager.get_balance_cents(), 3_700, "the total including demolition is charged")

	check_true(command.undo(), "undo executes")
	check_true(registry.has(&"bld_old"), "the replaced shell is restored")
	check_false(registry.has(&"bld_new"), "the replacement is gone")
	check_true(registry.get_instance(&"bld_old") == blocker, "the same instance object comes back")
	check_eq(EconomyManager.get_balance_cents(), 5_000, "the whole total is refunded")
	check_eq(placed_ids.size(), 1, "undo announces no second placement")
	if placed_ids.size() == 1:
		check_eq(placed_ids[0], &"bld_new", "only the original placement was announced")

	EventBus.building_placed.disconnect(on_placed)
	EconomyManager.set_balance_cents(original)
	registry.shutdown()
	registry.free()


# --- 12. studio lifecycle --------------------------------------------------


func test_studio_pauses_hides_the_hud_and_adds_a_floor() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		check_true(false, "the test runs inside a SceneTree")
		return

	var fake_main := Control.new()
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	fake_main.add_child(hud)
	hud.owner = fake_main
	hud.unique_name_in_owner = true
	root.add_child(fake_main)
	var previous_scene := tree.current_scene
	tree.current_scene = fake_main

	var packed := load(STUDIO_SCENE) as PackedScene
	var studio := packed.instantiate() as BuildingStudio
	root.add_child(studio)
	var source := _box_blueprint()
	var speed_before := GameClock.get_speed_index()
	var cost_before := EconomyManager.format_cents(source.calculate_base_cost())
	studio.open(source)

	check_false(hud.visible, "the district HUD is hidden while building")
	check_eq(GameClock.get_speed_index(), 0, "the clock pauses while building")
	check_true(studio.get_blueprint() != null and studio.get_blueprint() != source, "the studio edits a duplicate")
	check_eq(studio.get_blueprint().floors.size(), 1, "the duplicate starts with one floor")
	check_eq(studio.get_cost_text(), cost_before, "the counter shows the source price")

	var add_floor: Button = null
	for node in studio.find_children("*", "Button", true, false):
		if node is Button and (node as Button).text == "Add floor":
			add_floor = node as Button
			break
	check_true(add_floor != null, "the panel has an Add floor button")
	if add_floor != null:
		add_floor.pressed.emit()
		check_eq(studio.get_blueprint().floors.size(), 2, "the button adds a storey")
		check_almost(
			studio.get_blueprint().floors[1].ceiling_height,
			BuildingStudio.DEFAULT_NEW_FLOOR_HEIGHT,
			0.001,
			"the new storey uses the default height"
		)
		check_ne(studio.get_cost_text(), cost_before, "the live counter rises with the floor")

	studio.close()
	check_true(hud.visible, "the HUD is restored on close")
	check_eq(GameClock.get_speed_index(), speed_before, "the clock speed is restored on close")
	check_eq(source.floors.size(), 1, "the source blueprint was never edited")

	studio.free()
	tree.current_scene = previous_scene
	fake_main.free()


func test_the_building_inspector_lists_the_edit_shell_action() -> void:
	var actions := _instance(_box_blueprint(), &"bld_actions", Vector2.ZERO).get_inspect_actions()
	var ids: Array[StringName] = []
	for action in actions:
		if action is Dictionary:
			ids.append(StringName(str((action as Dictionary).get("id", ""))))
	check_true(ids.has(&"edit_shell"), "the inspector lists Edit Shell in Builder")
	check_true(ids.has(&"relocate"), "the inspector lists Relocate")


func test_edit_shell_action_opens_the_studio() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var fake_main := Control.new()
	root.add_child(fake_main)
	var previous_scene := tree.current_scene
	tree.current_scene = fake_main
	var host := Node3D.new()
	root.add_child(host)
	var lane := BuildingRoot.new()
	host.add_child(lane)

	var blueprint := _box_blueprint()
	EventBus.action_requested.emit(&"edit_shell", null)
	var layer := fake_main.get_node_or_null("BuildingStudioLayer")
	check_true(layer != null, "edit_shell opens the studio layer on the main scene")
	var studio: BuildingStudio = null
	if layer != null and layer.get_child_count() > 0:
		studio = layer.get_child(0) as BuildingStudio
		check_true(studio != null and studio.is_open(), "a null target opens a new shell")
		if studio != null:
			check_true(studio.get_blueprint() != null, "the new shell has a blueprint")
			studio.close()

	EventBus.action_requested.emit(&"edit_shell", _instance(blueprint, &"bld_edit", Vector2.ZERO))
	check_true(layer != null and layer.get_child_count() == 1, "the one studio layer is reused")
	if layer != null and layer.get_child_count() > 0:
		studio = layer.get_child(0) as BuildingStudio
		check_true(studio != null and studio.is_open(), "the studio is open on the selected shell")
		if studio != null:
			check_eq(studio.get_blueprint().name, blueprint.name, "the selected shell is the one edited")
			studio.close()

	EventBus.action_requested.emit(&"edit_shell", RefCounted.new())
	check_false(studio != null and studio.is_open(), "a non-building target is ignored")

	# B2: relocate is lane B's now. An instance the registry does not own is refused,
	# and either way the studio must not open a second time for it.
	EventBus.action_requested.emit(&"relocate", _instance(blueprint, &"bld_move", Vector2.ZERO))
	check_eq(layer.get_child_count() if layer != null else 0, 1, "relocate opens no studio")

	lane.free()
	host.free()
	tree.current_scene = previous_scene
	fake_main.free()


func test_the_studio_tile_opens_a_new_shell_end_to_end() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var fake_main := Control.new()
	root.add_child(fake_main)
	var previous_scene := tree.current_scene
	tree.current_scene = fake_main
	var hud := load("res://ui/HUDRoot.tscn").instantiate() as HUDRoot
	check_true(hud != null, "the HUD scene loads")
	if hud == null:
		tree.current_scene = previous_scene
		fake_main.free()
		return
	fake_main.add_child(hud)
	hud.layout_for_size(Vector2(1280, 720))
	var host := Node3D.new()
	root.add_child(host)
	var lane := BuildingRoot.new()
	host.add_child(lane)

	var flyout := hud.get_flyout()
	flyout.open_with(&"build")
	# HUD v2 (HV2.1): Build > Buildings > My designs, once a lot exists.
	flyout.set_tree(FlyoutContent.tree_for(&"build", {"community_count": 1, "parcel_count": 1}))
	flyout.select_tab(&"my_designs")
	var tile := _find_studio_tile(flyout)
	check_true(tile != null, "the Build sheet has the Studio tile")
	if tile != null:
		tile.pressed.emit(tile.id)
	check_false(flyout.is_open(), "the sheet closes for the studio")
	var layer := fake_main.get_node_or_null("BuildingStudioLayer")
	check_true(layer != null, "the studio layer opens on the main scene")
	var studio: BuildingStudio = null
	if layer != null and layer.get_child_count() > 0:
		studio = layer.get_child(0) as BuildingStudio
	check_true(studio != null and studio.is_open(), "the studio opens from the Build sheet")
	if studio != null:
		check_true(studio.get_blueprint() != null, "the launched shell has a blueprint")
		studio.close()

	lane.free()
	host.free()
	hud.free()
	tree.current_scene = previous_scene
	fake_main.free()


func test_studio_save_and_place_hands_off_a_duplicate() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var packed := load(STUDIO_SCENE) as PackedScene
	var studio := packed.instantiate() as BuildingStudio
	root.add_child(studio)
	var source := _box_blueprint()
	source.id = &"test_studio_handoff"
	source.name = "Handoff Box"

	var handed: Array[BuildingBlueprint] = []
	var collector := func(blueprint: BuildingBlueprint) -> void:
		handed.append(blueprint)
	studio.place_requested.connect(collector)
	studio.open(source)
	studio.save_and_place()

	check_eq(handed.size(), 1, "Save & Place emits exactly one blueprint")
	if handed.size() == 1:
		check_true(handed[0] != source, "the handoff is a duplicate, not the studio's document")
		check_eq(handed[0].calculate_base_cost(), source.calculate_base_cost(), "the handoff prices the same shell")
	check_false(studio.is_open(), "Save & Place closes the studio")
	check_true(
		FileAccess.file_exists("user://blueprints/test_studio_handoff.tres"),
		"Save & Place also writes the library copy"
	)

	studio.place_requested.disconnect(collector)
	BlueprintLibrary.delete_user(&"test_studio_handoff")
	studio.free()


# --- 13. hip, mansard, slopes ----------------------------------------------


func test_hip_and_mansard_build_without_downward_faces() -> void:
	var hip_blueprint := _rect_blueprint(10.0, 10.0, BuildingBlueprint.RoofType.HIP)
	var hip_mesh := RoofGenerator.build(hip_blueprint)
	check_true(hip_mesh.get_surface_count() >= 1, "hip geometry exists")
	check_true(_triangle_count(hip_mesh) >= 4, "a hip on a square is four or more triangles")
	check_eq(_downward_triangles(hip_mesh), 0, "no hip triangle faces down")

	var mansard_blueprint := _rect_blueprint(20.0, 10.0, BuildingBlueprint.RoofType.MANSARD)
	var mansard_mesh := RoofGenerator.build(mansard_blueprint)
	check_true(mansard_mesh.get_surface_count() >= 1, "mansard geometry exists")
	check_true(_triangle_count(mansard_mesh) >= 8, "a mansard has two bands of geometry")
	check_eq(_downward_triangles(mansard_mesh), 0, "no mansard triangle faces down")


func test_slope_grading_is_quoted_and_steep_ground_is_refused() -> void:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _box_blueprint()

	var gentle := FakeSlope.new()
	gentle.gradient = 0.05
	var gentle_placer := BuildingPlacer.new(registry, gentle)
	var gentle_result := gentle_placer.compute(blueprint, Vector2.ZERO, 0.0, false, false)
	check_true(bool(gentle_result["valid"]), "a 7.5 % slope is buildable")
	var gentle_cost: Dictionary = gentle_result["cost"]
	check_true(int(gentle_cost["grading_cents"]) > 0, "earthworks are quoted on a slope")
	check_eq(
		int(gentle_cost["total_cents"]),
		int(gentle_cost["base_cents"]) + int(gentle_cost["grading_cents"]),
		"total = base + grading"
	)

	var steep := FakeSlope.new()
	steep.gradient = 0.30
	var steep_placer := BuildingPlacer.new(registry, steep)
	var steep_result := steep_placer.compute(blueprint, Vector2.ZERO, 0.0, false, false)
	check_false(bool(steep_result["valid"]), "a 45 % slope is refused")
	check_eq(steep_result["reason_id"], &"steep", "the refusal names the slope")
	check_true(
		int((steep_result["cost"] as Dictionary)["grading_cents"]) > 0,
		"the options bar can still show what levelling would cost"
	)

	gentle.free()
	steep.free()
	registry.shutdown()
	registry.free()


# --- 14. drag vs click ------------------------------------------------------


func test_tool_drag_rotates_without_committing_and_a_click_charges() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var host := Node3D.new()
	root.add_child(host)
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _box_blueprint()
	var tool := PlaceBuildingTool.new(blueprint, registry, host)
	tool.activate()

	var original := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(50_000_000)
	CommandStack.clear()
	var hit := {"hit": true, "position": Vector3(60.0, 0.0, 60.0)}

	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = Vector2(400.0, 300.0)
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(440.0, 300.0)
	drag.relative = Vector2(40.0, 0.0)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(440.0, 300.0)

	tool.handle_pointer(down, hit)
	tool.handle_pointer(drag, hit)
	check_true(tool.is_armed(), "a drag past the threshold arms the tool")
	check_eq(CommandStack.get_undo_count(), 0, "a drag commits nothing")
	tool.handle_pointer(release, hit)
	check_false(tool.is_armed(), "release disarms")
	check_eq(registry.get_count(), 0, "a drag places nothing")
	check_eq(EconomyManager.get_balance_cents(), 50_000_000, "a drag spends nothing")

	var click_down := InputEventMouseButton.new()
	click_down.button_index = MOUSE_BUTTON_LEFT
	click_down.pressed = true
	click_down.position = Vector2(400.0, 300.0)
	var click_up := InputEventMouseButton.new()
	click_up.button_index = MOUSE_BUTTON_LEFT
	click_up.pressed = false
	click_up.position = Vector2(402.0, 300.0)
	tool.handle_pointer(click_down, hit)
	var quoted: Dictionary = tool.placement.get("cost", {})
	tool.handle_pointer(click_up, hit)
	check_eq(registry.get_count(), 1, "a click places exactly one shell")
	check_eq(CommandStack.get_undo_count(), 1, "a click pushes one command")
	check_eq(
		50_000_000 - EconomyManager.get_balance_cents(),
		int(quoted.get("total_cents", -1)),
		"the charge equals the quote"
	)

	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(registry.get_count(), 0, "undo removes the shell")
	check_eq(EconomyManager.get_balance_cents(), 50_000_000, "undo restores the treasury")

	CommandStack.clear()
	EconomyManager.set_balance_cents(original)
	tool.free()
	registry.shutdown()
	registry.free()
	host.free()


# --- 15. relocate (B2) ------------------------------------------------------


func test_relocate_arms_the_placement_tool_with_the_same_shell_and_rotation() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	ToolService.deactivate()
	var host := Node3D.new()
	root.add_child(host)
	var lane := BuildingRoot.new()
	host.add_child(lane)
	var blueprint := _box_blueprint()
	var instance := _instance(blueprint, &"bld_rotated", Vector2(60.0, 60.0))
	instance.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(90.0)), Vector3(60.0, 0.0, 60.0))
	check_true(lane.registry.add(instance), "the building is placed first")
	CommandStack.clear()

	EventBus.action_requested.emit(&"relocate", instance)
	var tool := _armed_placement_tool()
	check_true(tool != null, "Relocate arms the placement tool")
	if tool != null:
		check_eq(tool.blueprint, blueprint, "with the building's own blueprint")
		check_true(tool.is_relocating(), "in relocate mode")
		check_eq(String(tool.relocating_id), "bld_rotated", "for this instance")
		check_almost(tool.rotation_rad, deg_to_rad(90.0), 0.001, "and its current rotation")
	check_eq(lane.registry.get_count(), 1, "the building has not moved: relocate is a preview")
	check_eq(CommandStack.get_undo_count(), 0, "and nothing is on the undo stack")

	# Esc deactivates an unarmed tool (InteractionController._escape); the shell stays.
	ToolService.deactivate()
	check_almost(instance.transform.origin.x, 60.0, 0.001, "Esc leaves the building where it was")
	check_eq(lane.registry.get_count(), 1, "and in the registry")

	CommandStack.clear()
	lane.free()
	host.free()


func test_relocating_moves_the_building_as_one_undoable_command() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	ToolService.deactivate()
	var host := Node3D.new()
	root.add_child(host)
	var lane := BuildingRoot.new()
	host.add_child(lane)
	var blueprint := _box_blueprint()
	var instance := _instance(blueprint, &"bld_moved", Vector2(60.0, 60.0))
	check_true(lane.registry.add(instance), "the building is placed first")
	var original_balance := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(50_000_000)
	CommandStack.clear()

	EventBus.action_requested.emit(&"relocate", instance)
	var tool := _armed_placement_tool()
	if tool == null:
		check_true(false, "Relocate arms the placement tool")
		EconomyManager.set_balance_cents(original_balance)
		lane.free()
		host.free()
		return

	# The building's own footprint must not veto the move it is making.
	var here := {"hit": true, "position": Vector3(60.0, 0.0, 60.0), "normal": Vector3.UP}
	tool.handle_pointer(_left_button(true), here)
	check_true(bool(tool.placement.get("valid", false)), "the placer ignores the mover's own footprint")
	tool.cancel()

	var there := {"hit": true, "position": Vector3(20.0, 0.0, 20.0), "normal": Vector3.UP}
	tool.handle_pointer(_left_button(true), there)
	check_true(bool(tool.placement.get("valid", false)), "the destination is buildable")
	var cost: Dictionary = tool.placement.get("cost", {})
	var quote: Dictionary = tool.get_cost_preview()
	var total := int(quote.get("total_cents", -1))
	check_eq(
		total,
		int(cost.get("grading_cents", 0)) + int(cost.get("demolition_cents", 0)),
		"a move charges the new site, never the shell again"
	)
	var shell_rows := 0
	for item in quote.get("items", []):
		if item is Dictionary and String((item as Dictionary).get("label", "")) == "Shell":
			shell_rows += 1
	check_eq(shell_rows, 0, "the quote has no Shell row for a move")
	tool.handle_pointer(_left_button(false), there)

	check_eq(CommandStack.get_undo_count(), 1, "one move is one undo entry")
	check_eq(lane.registry.get_count(), 1, "the move neither adds nor removes a building")
	check_true(lane.registry.get_instance(&"bld_moved") == instance, "the registry kept the same instance")
	check_almost(instance.transform.origin.x, 20.0, 0.001, "the building is at the new site (x)")
	check_almost(instance.transform.origin.z, 20.0, 0.001, "the building is at the new site (z)")
	check_eq(EconomyManager.get_balance_cents(), 50_000_000 - total, "the charge equals the quote")
	check_true(_armed_placement_tool() == null, "the move ends the relocate session")

	check_true(CommandStack.undo(), "undo succeeds")
	check_almost(instance.transform.origin.x, 60.0, 0.001, "undo puts the building back (x)")
	check_almost(instance.transform.origin.z, 60.0, 0.001, "undo puts the building back (z)")
	check_eq(EconomyManager.get_balance_cents(), 50_000_000, "undo refunds exactly the charge")
	check_eq(CommandStack.get_undo_count(), 0, "and pops the one entry")

	# Redo must reuse the origin captured before the first execute, not the target the
	# building now sits at; a later undo has to land back at 60,60.
	check_true(CommandStack.redo(), "redo succeeds")
	check_almost(instance.transform.origin.x, 20.0, 0.001, "redo moves the building again (x)")
	check_almost(instance.transform.origin.z, 20.0, 0.001, "redo moves the building again (z)")
	check_eq(EconomyManager.get_balance_cents(), 50_000_000 - total, "redo charges the same total")
	check_true(CommandStack.undo(), "the redo undoes back")
	check_almost(instance.transform.origin.x, 60.0, 0.001, "the origin survived the redo (x)")
	check_almost(instance.transform.origin.z, 60.0, 0.001, "the origin survived the redo (z)")
	check_eq(EconomyManager.get_balance_cents(), 50_000_000, "and refunds exactly once")

	CommandStack.clear()
	EconomyManager.set_balance_cents(original_balance)
	lane.free()
	host.free()


# --- helpers ----------------------------------------------------------------


## The armed tool, read defensively: ToolService.get_active_tool() passes a freed
## slot through its typed return, which aborts the test method instead of failing an
## assertion (filed as CR-025). Validating the slot as a Variant keeps the failure
## visible.
func _armed_placement_tool() -> PlaceBuildingTool:
	var active: Variant = ToolService.get("_active")
	if active == null or not is_instance_valid(active):
		return null
	if not (active is PlaceBuildingTool):
		return null
	return active as PlaceBuildingTool


func _left_button(pressed: bool, at: Vector2 = Vector2.ZERO) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at
	event.global_position = at
	return event


func _triangle_count(mesh: ArrayMesh) -> int:
	var total := 0
	for surface in mesh.get_surface_count():
		var indices: PackedInt32Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX]
		total += indices.size() / 3
	return total


## Count triangles whose front face points down. Godot renders the side opposite
## the right-hand cross, so `Geom2D.face_normal_y` (the negated cross) is the face
## normal; a visible top face has a right-hand cross.y < 0, not > 0.
func _downward_triangles(mesh: ArrayMesh) -> int:
	var down := 0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size() - 2, 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			if Geom2D.face_normal_y(a, b, c) < -0.001:
				down += 1
	return down


## The same 10 x 8 -> 12 x 8 three-wall widening used by the slab edit tests.
func _widen_floor_to_12(floor: FloorData) -> void:
	var south := floor.walls[0] as WallSegment
	var east := floor.walls[1] as WallSegment
	var north := floor.walls[2] as WallSegment
	south.set_endpoints(Vector2(0.0, 0.0), Vector2(12.0, 0.0))
	east.set_endpoints(Vector2(12.0, 0.0), Vector2(12.0, 8.0))
	north.set_endpoints(Vector2(12.0, 8.0), Vector2(0.0, 8.0))


## Top area of the concrete slab surface, isolated from the wider wall mesh.
func _concrete_top_area(mesh: ArrayMesh) -> float:
	var concrete := BuildingMaterials.get_material(&"concrete")
	var total := 0.0
	for surface in mesh.get_surface_count():
		if mesh.surface_get_material(surface) != concrete:
			continue
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size() - 2, 3):
			var ia := indices[i]
			var ib := indices[i + 1]
			var ic := indices[i + 2]
			if normals[ia].y < 0.99:
				continue
			total += (vertices[ib] - vertices[ia]).cross(vertices[ic] - vertices[ia]).length() * 0.5
	return total


## The placer's zone veto is duck-typed on `zone_allows_use`; that method was missing
## from ParcelManager, so the check silently never fired. Drive it with a real registry.
func test_placer_refuses_a_use_the_lot_does_not_allow() -> void:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var parcels := ParcelManager.new()
	var lot := ZoneParcel.new()
	lot.id = &"lot_industrial"
	lot.zone = ZoneParcel.Zone.INDUSTRIAL
	var outline := PackedVector2Array([
		Vector2(-50.0, -50.0), Vector2(50.0, -50.0), Vector2(50.0, 50.0), Vector2(-50.0, 50.0),
	])
	check_true(lot.assign_polygon(outline, 0.0), "the industrial lot outline is valid")
	check_true(parcels.add_parcel(lot), "the industrial lot is registered")

	var placer := BuildingPlacer.new(registry, null, null, parcels)
	var on_lot := placer.compute(_box_blueprint(), Vector2.ZERO, 0.0, false, false)
	check_false(bool(on_lot.get("valid", true)), "a residential shell is refused on an industrial lot")
	check_eq(on_lot.get("reason_id", &""), &"zone", "the refusal names the zone")

	var off_lot := placer.compute(_box_blueprint(), Vector2(150.0, 150.0), 0.0, false, false)
	check_eq(off_lot.get("reason_id", &""), BuildingPlacer.REASON_OK, "unzoned ground still builds")

	parcels.free()
	registry.shutdown()
	registry.free()
