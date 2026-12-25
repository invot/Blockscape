extends "res://tests/TestCase.gd"
## BM11.3: what an edit of the ground, the plants or a fence redraws, and that nothing else
## follows from how it is drawn. Counts and geometry, no milliseconds.

const KEYS: Array[StringName] = [&"environment", &"ground_cover", &"climbers", &"climber_view", &"path_surfaces", &"fences", &"fence_links", &"buildings", &"parcels"]
const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")

var _canvas: TerrainCanvas
var _plants: LandscapePlants
var _tool: TerrainTool
var _fences: FenceField
var _wind: EnvironmentService
var _provider: Object
var _old := {}
var _moved: Array[Rect2] = []
var _painted: Array[Rect2] = []


func _begin() -> void:
	for id: StringName in Plants.CATALOG:
		for level in Plants.lods(id):
			Plants.mesh(id, 0, level)
	CommandStack.clear()
	_provider = SaveService.get_provider(FenceField.SAVE_KEY)
	_old = {"canvas": TerrainService.get_canvas(), "district": GridManager.district_settings(), "rich": EconomyManager.is_infinite_funds, "services": {}}
	for key in KEYS:
		_old["services"][key] = ServiceLocator.get_service(key)
		if _old["services"][key] != null:
			ServiceLocator.unregister(key, _old["services"][key])
	GridManager.configure_district({})
	EconomyManager.reset()
	EconomyManager.is_infinite_funds = true
	_wind = EnvironmentService.new()
	_wind.settings_path = "user://test_bm11_3_t.cfg"
	ServiceLocator.register(&"environment", _wind)
	_canvas = TerrainCanvas.new()
	_canvas.auto_flush = false
	_canvas.configure(null, false)
	var side := _canvas.get_resolution()
	var level := PackedFloat32Array()
	level.resize(side * side)
	level.fill(2.0)
	_canvas.set_height_region(Rect2i(0, 0, side, side), level)
	TerrainService.register_canvas(_canvas)
	get_tree_root().add_child(_canvas)
	_plants = LandscapePlants.new()
	_canvas.add_child(_plants)
	_plants.set_process(false)
	_plants.cover.set_process(false)
	_fences = FenceField.new()
	_canvas.add_child(_fences)
	_fences.setup()
	_fences.set_process(false)
	_tool = TerrainTool.new()
	_tool.set_canvas(_canvas)
	_moved = []
	_painted = []
	_canvas.heights_changed.connect(func(area: Rect2) -> void: _moved.append(area))
	_canvas.cover_changed.connect(func(area: Rect2) -> void: _painted.append(area))


func _end() -> void:
	CommandStack.clear()
	_tool.free()
	TerrainService.unregister_canvas(_canvas)
	_canvas.free()
	ServiceLocator.unregister(&"environment", _wind)
	_wind.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_bm11_3_t.cfg"))
	if is_instance_valid(_old["canvas"]):
		TerrainService.register_canvas(_old["canvas"])
	for key: StringName in _old["services"]:
		if is_instance_valid(_old["services"][key]):
			ServiceLocator.register(key, _old["services"][key])
	if is_instance_valid(_provider):
		SaveService.register_provider(FenceField.SAVE_KEY, _provider)
	GridManager.configure_district(_old["district"])
	EconomyManager.is_infinite_funds = _old["rich"]
	EconomyManager.reset()


func _stroke(mode: int, at: Vector2, radius: float) -> void:
	_tool.set_option(&"mode", TerrainBrush.MODE_LABELS[mode])
	_tool.set_option(&"radius", radius)
	_tool.set_option(&"strength", 1.0)
	_tool.begin_stroke(at)
	_tool.tick_stroke(1.0 / 30.0)


func _fence(from: Vector2, to: Vector2, kind := &"picket") -> StringName:
	var command := _fences.build_fence(kind, 1.2, PackedVector2Array([from, to]))
	check_true(CommandStack.commit(command), "a fence is built")
	return command.after[0]["id"]


func _paint(area: Rect2, mix_id: int) -> void:
	var from := Vector2i(_canvas.world_to_pixel(area.position.x, area.position.y).round())
	var to := Vector2i(_canvas.world_to_pixel(area.end.x, area.end.y).round())
	_canvas.cover.fill_rect(Rect2i(from, to - from), Color8(0, 0, 0, mix_id * 32 + 28))
	_canvas.paint_changed(Rect2i(from, to - from))


## The triangles of a mesh as a sorted list, so that their order does not count.
static func _triangles(meshes: Array) -> Array:
	var out := []
	for mesh: Mesh in meshes:
		var faces := mesh.get_faces()
		for i in range(0, faces.size(), 3):
			out.append(var_to_str([faces[i], faces[i + 1], faces[i + 2]]))
	out.sort()
	return out


func _drawn() -> Array:
	var out := []
	for node: MeshInstance3D in _fences._batches.get_children():
		if not node.is_queued_for_deletion():
			out.append(node.mesh)
	return out


# --- fences -------------------------------------------------------------------------


func test_fences_share_meshes_and_look_the_same() -> void:
	_begin()
	var ids: Array[StringName] = []
	for i in 40:
		var at := Vector2(-90 + (i % 8) * 24, -90 + (i / 8) * 40)
		ids.append(_fence(at, at + Vector2(9, i % 3), FenceCatalog.IDS[i % 5]))
	CommandStack.commit(_fences.place_gate(ids[0], 4.0, &"gate", 1.4))
	_fences.draw_now()
	var stats := _fences._batches.get_stats()
	check_eq(stats["fences"], 40, "every fence is drawn")
	check_true(stats["batches"] <= 9, "in few meshes: %d" % stats["batches"])
	check_true(stats["surfaces"] <= stats["batches"] * 7, "one surface per material: %d" % stats["surfaces"])
	var alone := ids.map(func(id: StringName) -> Mesh:
		return FenceMesh.build(_fences.peek(id), FenceField.holes_of(_fences.peek(id)), _fences._blocker(_fences.peek(id))))
	check_true(_triangles(_drawn()) == _triangles(alone), "the same triangles as fence by fence")
	var materials := {}
	for mesh: Mesh in _drawn():
		for s in mesh.get_surface_count():
			materials[mesh.surface_get_material(s)] = true
			check_eq((mesh.surface_get_arrays(s)[Mesh.ARRAY_NORMAL] as PackedVector3Array).size(),
				(mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), "a normal for every corner")
	check_eq(materials.size(), 7, "the seven materials of the five kinds")
	_end()


func test_an_edit_builds_one_mesh() -> void:
	_begin()
	var ids: Array[StringName] = []
	for i in 16:
		ids.append(_fence(Vector2(-150 + (i % 4) * 96, -150 + (i / 4) * 96), Vector2(-140 + (i % 4) * 96, -150 + (i / 4) * 96)))
	_fences.draw_now()
	var nodes := {}
	for node: MeshInstance3D in _fences._batches.get_children():
		nodes[node] = node.mesh
	check_true(nodes.size() > 4, "fences all over the district")
	CommandStack.commit(_fences.change_fence(ids[5], &"iron", 1.5))
	_fences.draw_now()
	var changed := nodes.keys().filter(func(node: MeshInstance3D) -> bool: return node.mesh != nodes[node])
	check_eq(changed.size(), 1, "one mesh is built again")
	CommandStack.commit(_fences.remove_fence(ids[5]))
	_fences.draw_now()
	check_eq(_fences.get_mesh(ids[5]), null, "a removed fence is gone")
	check_eq(_fences._batches.get_stats()["fences"], 15, "and only that one")
	CommandStack.undo()
	_fences.draw_now()
	var record := _fences.peek(ids[5])
	check_true(_fences.get_mesh(ids[5]).get_faces() == FenceMesh.build(record, FenceField.holes_of(record), _fences._blocker(record)).get_faces(), "undo brings it back")
	for id in ids:
		CommandStack.commit(_fences.remove_fence(id))
	_fences.draw_now()
	check_eq(_fences._batches.get_stats(), {"fences": 0, "batches": 0, "surfaces": 0, "corners": 0}, "nothing is kept of fences that are gone")
	_end()


## A mesh takes only so much, however many fences stand close together.
func test_a_full_mesh_starts_another() -> void:
	_begin()
	var batches: Variant = _fences.Batches.new()
	var corners := PackedVector3Array()
	corners.resize(batches.FULL / 2)
	for n in 5:
		batches.put(StringName("f%d" % n), &"picket", Vector2(1, 1), {"body": [corners, corners]})
	check_eq(batches._batches[Vector2i.ZERO].size(), 3, "two halves to a mesh")
	batches.drop(&"f0")
	batches.put(&"f5", &"picket", Vector2(2, 2), {"body": [corners, corners]})
	check_eq(batches._batches[Vector2i.ZERO].size(), 3, "the free room is used")
	batches.put(&"f1", &"picket", Vector2(500, 2), {"body": [corners, corners]})
	check_eq(batches._parts[&"f1"]["batch"].home, Vector2i(5, 0), "a fence that moved away changes its mesh")
	batches.free()
	_end()


func test_ground_that_stays_redraws_no_fence() -> void:
	_begin()
	var id := _fence(Vector2(-10, 0), Vector2(10, 0))
	_fences.draw_now()
	_stroke(TerrainBrush.Mode.RAISE, Vector2(0, 9), 9.0)
	_fences._on_terrain_edited(Rect2(-12, -3, 24, 24))
	check_true(_fences._dirty.is_empty(), "the brush came near, the ground under the fence did not move")
	_tool.cancel()
	_stroke(TerrainBrush.Mode.RAISE, Vector2(0, 2), 9.0)
	_fences._on_terrain_edited(Rect2(-12, -9, 24, 24))
	check_eq(_fences._dirty.keys(), [id], "now it did")
	_fences.draw_now()
	_tool.cancel()
	_fences._on_terrain_edited(Rect2(-12, -9, 24, 24))
	check_eq(_fences._dirty.keys(), [id], "and back")
	_end()


# --- strokes ------------------------------------------------------------------------


func test_a_commit_tells_nothing_twice() -> void:
	_begin()
	_stroke(TerrainBrush.Mode.RAISE, Vector2(30, 30), 8.0)
	var told := _moved.size()
	var revision := _canvas.get_revision()
	check_true(told > 0, "the stroke itself is told")
	check_true(_tool.commit(), "one step")
	check_eq([_moved.size(), _canvas.get_revision()], [told, revision], "committing changes nothing")
	var after := _canvas.get_height_bytes()
	CommandStack.undo()
	check_eq(_moved.size(), told + 1, "undo is told")
	check_ne(_canvas.get_height_bytes(), after, "and flattens the hill")
	CommandStack.redo()
	check_true(_canvas.get_height_bytes() == after, "redo is exact")
	_painted.clear()
	_stroke(TerrainBrush.Mode.WOODLAND, Vector2(-40, 30), 12.0)
	told = _painted.size()
	_tool.commit()
	check_eq(_painted.size(), told, "paint that is there already is not told either")
	CommandStack.undo()
	check_eq(_painted.size(), told + 1, "its undo is")
	_end()


func test_a_stroke_plants_only_its_tiles() -> void:
	_begin()
	_paint(Rect2(-190, -190, 380, 380), TerrainBrush.Mix.WOODLAND)
	while not _plants._dirty.is_empty():
		_plants._process(0.0)
	var nodes := _plants._tiles.duplicate()
	check_true(nodes.size() >= 64, "woods all over the district")
	_stroke(TerrainBrush.Mode.CLEARING, Vector2(24, 24), 10.0)
	check_eq(_plants._dirty.keys(), [Vector2i.ZERO], "one tile to plant again")
	_tool.commit()
	_plants._process(0.0)
	check_true(_plants._dirty.is_empty(), "planted")
	var changed := nodes.keys().filter(func(key: Vector2i) -> bool: return not is_same(nodes[key], _plants._tiles.get(key)))
	check_eq(changed, [Vector2i.ZERO], "the others stay as they are")
	_end()


## The place decides what grows. The graphics level, the camera and the order do not.
func test_plants_do_not_depend_on_the_picture() -> void:
	_begin()
	_paint(Rect2(-60, -60, 60, 120), TerrainBrush.Mix.WOODLAND)
	_paint(Rect2(0, -60, 60, 120), TerrainBrush.Mix.GARDEN)
	var before := {}
	for key: Vector2i in [Vector2i(-1, 0), Vector2i(0, 0), Vector2i(-2, -1)]:
		before[key] = _plants._scatter(key)
		check_false((before[key] as Dictionary).is_empty(), "something grows in %s" % key)
	var ground := _canvas.get_height_bytes()
	for level: StringName in [&"low", &"high"]:
		_wind.set_quality(level)
		for key: Vector2i in before:
			check_true(_plants._scatter(key) == before[key], "the same plants at %s" % level)
	check_true(_canvas.get_height_bytes() == ground, "and the same ground")
	_end()


func test_cover_changes_its_meshes_with_the_distance() -> void:
	_begin()
	var cover := _plants.cover
	cover.flush(Vector3(8, 4, 8))
	var tile: GroundCover.Tile = cover._tiles[Vector2i.ZERO]
	var spots := cover.get_tile_plants(Vector2i.ZERO).duplicate(true)
	check_false(tile.far, "near by the full plants")
	var near := tile.visuals.map(func(node: MultiMeshInstance3D) -> Mesh: return node.multimesh.mesh)
	cover._eye = Vector3(8, 40, 8)
	cover._thin_out(tile)
	check_true(tile.far, "from afar the light ones")
	for i in tile.visuals.size():
		var species: StringName = tile.visuals[i].get_meta(&"species")
		var data := tile.visuals[i].multimesh
		check_eq(data.mesh, CoverMeshes.far_mesh(species), "%s from afar" % species)
		check_eq(data.instance_count, (spots[species] as PackedFloat32Array).size() / CoverPlanter.STRIDE, "every %s is still there" % species)
	cover._eye = Vector3(8, 4, 8)
	cover._thin_out(tile)
	check_eq(tile.visuals.map(func(node: MultiMeshInstance3D) -> Mesh: return node.multimesh.mesh), near, "and back")
	check_true(cover.get_tile_plants(Vector2i.ZERO) == spots, "nothing moved")
	_end()


# --- light ---------------------------------------------------------------------------


## Leaves take their glow from the sun, so that it sets with it.
func test_no_plant_shines_by_itself() -> void:
	for path: String in ["vegetation/leaf", "vegetation/plant", "climbers/climber"]:
		var text := FileAccess.get_file_as_string("res://assets/build-mode/%s.gdshader" % path)
		check_false(text.contains("EMISSION"), "%s has no light of its own" % path)
		check_true(text.contains("LIGHT_IS_DIRECTIONAL"), "%s glows in the sun" % path)
