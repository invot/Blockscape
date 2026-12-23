extends "res://tests/TestCase.gd"
## BM5.2: dips and walking heights below paths, the finely divided ground, planting beside
## paths, and that nothing of it stays when a path goes.

const DIRT := PathSurfaces.DIRT
const GRAVEL := PathSurfaces.GRAVEL
const BRICK := PathSurfaces.BRICK


## Lane R's service, played by a list of rows.
class Ribbons:
	extends RefCounted
	signal surfaces_changed(area: Rect2)
	var rows: Dictionary = {}
	var street := NAN

	func get_ribbons(area: Rect2) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for row: Dictionary in rows.values():
			if area.intersects(ProtectionMap.bounds_of(row["points"]).grow(2.0)):
				out.append(row)
		return out

	func surface_height_at(_point: Vector2) -> float:
		return street

	func put(id: StringName, surface: StringName, points: PackedVector2Array, half := 0.8, more := {}) -> void:
		var line := PackedVector2Array([points[0]])
		for i in range(1, points.size()):
			var cuts := ceili(points[i - 1].distance_to(points[i]) / 0.5)
			for k in range(1, cuts + 1):
				line.append(points[i - 1].lerp(points[i], float(k) / cuts))
		var halves := PackedFloat32Array()
		var offsets := PackedFloat32Array()
		halves.resize(line.size())
		offsets.resize(line.size())
		halves.fill(half)
		offsets.fill(float(PathSurfaces.row(surface).get("offset_m", 0.0)))
		var row := {"path_id": id, "piece_id": StringName("seg_%s" % id), "lot_id": &"", "surface": surface, "edge": &"",
			"points": line, "half_widths": halves, "offsets": offsets, "level_y": PackedFloat32Array(), "revision": 1}
		row.merge(more, true)
		var area := ProtectionMap.bounds_of(line).grow(2.0)
		if rows.has(id):
			area = area.merge(ProtectionMap.bounds_of(rows[id]["points"]).grow(2.0))
		rows[id] = row
		surfaces_changed.emit(area)

	func drop(id: StringName) -> void:
		var area := ProtectionMap.bounds_of(rows[id]["points"]).grow(2.0)
		rows.erase(id)
		surfaces_changed.emit(area)


var _canvas: TerrainCanvas
var _ribbons: Ribbons
var _old: Dictionary = {}


## `ground` (x, z) -> height; none leaves the rolling landscape.
func _begin(ground: Callable = Callable(), meshes := false) -> void:
	_old = {"paths": ServiceLocator.get_service(&"path_surfaces"), "buildings": ServiceLocator.get_service(&"buildings"),
		"network": RoadService.get_network(), "district": GridManager.district_settings(), "canvas": TerrainService.get_canvas()}
	for key: StringName in [&"path_surfaces", &"buildings"]:
		if ServiceLocator.get_service(key) != null:
			ServiceLocator.unregister(key, ServiceLocator.get_service(key))
	GridManager.configure_district({})
	RoadService.set_network(null)
	_canvas = TerrainCanvas.new()
	_canvas.auto_flush = false
	_canvas.configure(null, false)
	if ground.is_valid():
		var side := _canvas.get_resolution()
		var values := PackedFloat32Array()
		values.resize(side * side)
		for z in side:
			for x in side:
				var at := _canvas.pixel_to_world(x, z)
				values[z * side + x] = ground.call(at.x, at.y)
		_canvas.set_height_region(Rect2i(0, 0, side, side), values)
	else:
		_canvas.generate_landscape(TerrainCanvas.LANDSCAPE_SEED, false)
	if meshes:
		_canvas._build_chunks()
	_ribbons = Ribbons.new()
	ServiceLocator.register(&"path_surfaces", _ribbons)
	_canvas.relief.follow()


func _end() -> void:
	ServiceLocator.unregister(&"path_surfaces", _ribbons)
	_canvas.free()
	RoadService.set_network(_old["network"] if is_instance_valid(_old["network"]) else null)
	if is_instance_valid(_old["paths"]):
		ServiceLocator.register(&"path_surfaces", _old["paths"])
	if is_instance_valid(_old["buildings"]):
		ServiceLocator.register(&"buildings", _old["buildings"])
	GridManager.configure_district(_old["district"])


func _flat(_x: float, _z: float) -> float:
	return 5.0


func _slope(x: float, z: float) -> float:
	return 8.0 + x * 0.1 + z * 0.04


func _line(ax: float, az: float, bx: float, bz: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(ax, az), Vector2(bx, bz)])


## Everything a player could see or walk on in a strip: heights as text-free numbers.
func _profile() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in 240:
		var at := Vector2(-6.0 + (i % 40) * 0.3, -3.0 + (i / 40) * 1.1)
		out.append(_canvas.get_drawn_height_at(at.x, at.y))
		out.append(_canvas.get_surface_height_at(at.x, at.y))
	return out


func _chunk_bytes(x: int, z: int) -> PackedByteArray:
	return var_to_bytes(TerrainMeshBuilder.compose(TerrainMeshBuilder.collect(_canvas, x, z)))


func test_dirt_dips_at_the_centre_and_nowhere_outside_on_flat_and_sloped_ground() -> void:
	for ground: Callable in [_flat, _slope]:
		_begin(ground)
		var before := _canvas.get_height_bytes()
		_ribbons.put(&"path_1", DIRT, _line(-10, 0, 10, 0))
		for x: float in [-6.0, 0.3, 4.1]:
			var grade := _canvas.get_grade_at(x, 0.0)
			check_almost(grade, ground.call(x, 0.0), 0.0005, "an even slope is drawn as it is stored")
			check_almost(_canvas.get_surface_height_at(x, 0.0), grade - 0.045, 0.0005, "the centre lies 4.5 cm down")
			check_almost(_canvas.get_drawn_height_at(x, 0.0), grade - 0.045, 0.002, "the triangles show the same")
			for side: float in [-1.0, 1.0]:
				var edge := _canvas.get_grade_at(x, side * 0.8) - _canvas.get_surface_height_at(x, side * 0.8)
				check_true(edge > 0.004 and edge < 0.03, "the side is a shallow shoulder (%.4f)" % edge)
				check_eq(_canvas.get_drawn_height_at(x, side * 1.5), _canvas.get_grade_at(x, side * 1.5), "outside nothing moves")
		check_eq(_canvas.get_height_bytes(), before, "the stored grade is never written")
		_end()


func test_narrow_path_reaches_its_full_depth_wherever_it_lies() -> void:
	_begin()
	var worst := 1.0
	for i in 24:
		var angle := i * 0.27
		var from := Vector2(-40 + i * 3.1, 20 + i * 0.37)
		_ribbons.put(&"path_1", DIRT, PackedVector2Array([from, from + Vector2.from_angle(angle) * 8.0]), 0.3)
		var middle := from + Vector2.from_angle(angle) * 4.1
		worst = minf(worst, (_canvas.get_grade_at(middle.x, middle.y) - _canvas.get_drawn_height_at(middle.x, middle.y)) / 0.045)
	check_true(worst > 0.8, "a path of 0.6 m keeps its depth in the picture (%.2f)" % worst)
	_end()


func test_walking_height_agrees_with_the_picture() -> void:
	_begin()
	_ribbons.put(&"path_1", DIRT, PackedVector2Array([Vector2(-10, 0), Vector2(0, 2), Vector2(7, -5)]))
	_ribbons.put(&"path_2", GRAVEL, _line(-3, -8, 4, 9))
	var worst := 0.0
	for i in 2000:
		var at := Vector2(-11 + (i % 50) * 0.4, -8 + (i / 50) * 0.41)
		worst = maxf(worst, absf(_canvas.get_surface_height_at(at.x, at.y) - _canvas.get_drawn_height_at(at.x, at.y)))
	check_lt(worst, 0.004, "feet stand on the drawn ground")
	_end()


func test_ten_replacements_sink_nothing_and_removal_restores_everything() -> void:
	_begin(Callable(), true)
	var stored := _canvas.get_height_bytes()
	var clean := _profile()
	var clean_chunk := _chunk_bytes(3, 3)
	_ribbons.put(&"path_1", DIRT, _line(-10, 0, 10, 1))
	var first := _profile()
	var first_chunk := _chunk_bytes(3, 3)
	check_ne(first, clean, "the path shows")
	for i in 10:
		_ribbons.put(&"path_1", [GRAVEL, BRICK, DIRT][i % 3], _line(-10, 0, 10, 1), 0.6 + 0.1 * i)
		_ribbons.put(&"path_1", DIRT, _line(-10, 0, 10, 1))
	check_eq(_profile(), first, "after ten replacements the path is as deep as after one")
	check_eq(_chunk_bytes(3, 3), first_chunk, "and the mesh is the same")
	_ribbons.drop(&"path_1")
	check_eq(_profile(), clean, "without the path the ground is the old one")
	check_eq(_chunk_bytes(3, 3), clean_chunk, "and so is the mesh, to the byte")
	check_eq(_canvas.get_height_bytes(), stored, "the stored grade never changed")
	_end()


func test_removing_one_of_two_crossing_paths_leaves_the_other() -> void:
	_begin()
	_ribbons.put(&"path_1", DIRT, _line(-10, 0, 10, 0))
	var alone := _profile()
	_ribbons.put(&"path_2", DIRT, _line(0, -10, 0, 10))
	check_almost(_canvas.get_grade_at(0, 0) - _canvas.get_surface_height_at(0, 0), 0.045, 0.0005, "a crossing is not dug twice")
	var both := _profile()
	_ribbons.drop(&"path_2")
	check_eq(_profile(), alone, "the first path is untouched")
	_ribbons.put(&"path_2", DIRT, _line(0, -10, 0, 10))
	check_eq(_profile(), both, "undoing the removal brings the crossing back")
	_end()


func test_crossings_do_not_depend_on_the_order_of_drawing() -> void:
	var seen: Array[PackedFloat32Array] = []
	for order: Array in [[0, 1, 2], [2, 0, 1], [1, 2, 0]]:
		_begin()
		for i: int in order:
			match i:
				0: _ribbons.put(&"path_1", DIRT, _line(-10, 0, 10, 0))
				1: _ribbons.put(&"path_2", GRAVEL, _line(-1, -10, 1, 10))
				2: _ribbons.put(&"path_3", BRICK, _line(-8, -3, 8, 3))
		seen.append(_profile())
		_end()
	check_eq(seen[0], seen[1], "same ground")
	check_eq(seen[0], seen[2], "same ground")


## The fixture of BM5.5: brick over dirt at the origin, flat and on a 10 % slope.
func test_paving_wins_over_a_dip_and_stands_on_grade() -> void:
	for ground: Callable in [_flat, _slope]:
		_begin(ground)
		_ribbons.put(&"path_1", BRICK, _line(-6, 0, 6, 0))
		_ribbons.put(&"path_2", DIRT, _line(0, -6, 0, 6))
		check_almost(_canvas.get_surface_height_at(0, 0) - _canvas.get_grade_at(0, 0), 0.04, 0.0005, "the crossing is brick, not the sum")
		check_almost(_canvas.get_drawn_height_at(0, 0), _canvas.get_grade_at(0, 0), 0.0005, "no hollow below the bricks")
		check_almost(_canvas.get_surface_height_at(3, 0.7) - _canvas.get_grade_at(3, 0.7), 0.04, 0.0005, "level to its side")
		check_eq(_canvas.get_surface_height_at(3, 0.9), _canvas.get_grade_at(3, 0.9), "and ends there")
		check_eq(_canvas.get_surface_height_at(6.3, 0), _canvas.get_grade_at(6.3, 0), "it ends square")
		check_almost(_canvas.get_surface_height_at(0, 3) - _canvas.get_grade_at(0, 3), -0.045, 0.0005, "the dirt goes on beyond")
		_end()


func test_level_paths_streets_and_bridges() -> void:
	_begin(_slope)
	var level := PackedFloat32Array()
	level.resize(25)
	level.fill(20.0)
	_ribbons.put(&"path_1", PathSurfaces.BOARDWALK, _line(-6, 0, 6, 0), 0.8, {"level_y": level})
	check_almost(_canvas.get_surface_height_at(1, 0.5), 20.0, 0.0001, "a boardwalk is flat from side to side")
	_ribbons.put(&"path_2", DIRT, _line(-6, 6, 6, 6), 0.8, {"bridge": true})
	check_eq(_canvas.get_drawn_height_at(0, 6), _canvas.get_grade_at(0, 6), "nothing is dug below a bridge")
	_ribbons.street = 30.0
	check_eq(_canvas.get_surface_height_at(50, 50), 30.0, "a sidewalk carries its walkers")
	_end()


func test_streets_and_buildings_stay_level() -> void:
	_begin(_flat)
	var network := RoadNetwork.new()
	RoadService.set_network(network)
	var a := network.add_node(Vector3(0, 5, -20))
	var b := network.add_node(Vector3(0, 5, 20))
	var street := network.add_segment(a.id, b.id, RoadProfile.new())
	_canvas.protection.update()
	var half: float = street.get_total_width() * 0.5
	_ribbons.put(&"path_1", DIRT, _line(-20, 0, 20, 0))
	check_eq(_canvas.get_drawn_height_at(half - 0.5, 0), 5.0, "no dip under the street")
	check_true(_canvas.relief.offset_at(Vector2(half + 0.02, 0)) > -0.002, "the kerb stands on level ground")
	check_almost(_canvas.relief.offset_at(Vector2(half + 0.6, 0)), -0.045, 0.0005, "the path is whole again behind it")
	RoadService.set_network(null)
	_canvas.protection.update()
	check_almost(_canvas.relief.offset_at(Vector2.ZERO), -0.045, 0.0005, "without the street the path goes through")
	network.free()
	_end()


## Every edge of the ground is shared by two triangles that use the same two points, or lies
## on the border of the chunks looked at. That leaves no gap and no point halfway along an edge.
func test_no_seams_inside_and_between_chunks() -> void:
	_begin()
	# Along and across the border of four chunks at the origin.
	_ribbons.put(&"path_1", DIRT, PackedVector2Array([Vector2(-9, 0.2), Vector2(3, -0.3), Vector2(8, 6)]))
	_ribbons.put(&"path_2", GRAVEL, _line(0.4, -9, -0.6, 9))
	var edges := {}
	var area := 0.0
	var facing_down := 0
	for chunk: Vector2i in [Vector2i(3, 3), Vector2i(4, 3), Vector2i(3, 4), Vector2i(4, 4)]:
		var arrays := TerrainMeshBuilder.compose(TerrainMeshBuilder.collect(_canvas, chunk.x, chunk.y))
		var origin := _canvas.get_chunk_origin(chunk.x, chunk.y)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			if normals[indices[i]].y < 0.1:
				continue # a skirt
			var corners: Array[Vector3] = []
			for k in 3:
				var p := points[indices[i + k]]
				corners.append(Vector3(origin.x + p.x, p.y, origin.y + p.z))
			if not Geom2D.faces_up(corners[0], corners[1], corners[2]):
				facing_down += 1
			area += absf((corners[1].x - corners[0].x) * (corners[2].z - corners[0].z) - (corners[2].x - corners[0].x) * (corners[1].z - corners[0].z)) * 0.5
			for k in 3:
				var p := corners[k]
				var q := corners[(k + 1) % 3]
				var from := "%.4f/%.4f/%.5f" % [p.x, p.z, p.y]
				var to := "%.4f/%.4f/%.5f" % [q.x, q.z, q.y]
				var key := from + ">" + to if from < to else to + ">" + from
				edges[key] = int(edges.get(key, 0)) + 1
	var open := 0
	for key: String in edges:
		var numbers := key.replace(">", "/").split_floats("/")
		var on_border := false
		for axis in 2:
			if absf(absf(numbers[axis]) - 50.0) < 0.001 and absf(numbers[axis] - numbers[axis + 3]) < 0.001:
				on_border = true
		if edges[key] != (1 if on_border else 2):
			open += 1
	check_eq(open, 0, "every edge has exactly two triangles")
	check_eq(facing_down, 0, "all face up")
	check_almost(area, 10000.0, 0.05, "the four chunks are covered once")
	_end()


func test_no_skirt_stands_up_out_of_a_dip() -> void:
	_begin(_flat)
	_ribbons.put(&"path_1", DIRT, _line(-6, 1, 6, 1))
	for chunk: Vector2i in [Vector2i(3, 4), Vector2i(4, 4)]:
		var arrays := TerrainMeshBuilder.compose(TerrainMeshBuilder.collect(_canvas, chunk.x, chunk.y))
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var used := {}
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			used[i] = true
		var high := -INF
		for i: int in used:
			var at := points[i] + Vector3(_canvas.get_chunk_origin(chunk.x, chunk.y).x, 0, _canvas.get_chunk_origin(chunk.x, chunk.y).y)
			if absf(at.x) < 0.001 and absf(at.z - 1.0) < 0.35:
				high = maxf(high, at.y)
		check_lt(high, 4.956, "nothing above the floor of the path on the chunk border")
	_end()


func test_chunks_with_paths_are_built_in_the_background() -> void:
	_begin(Callable(), true)
	var holder := Node3D.new()
	get_tree_root().add_child(holder)
	holder.add_child(_canvas)
	_canvas.set_process(false)
	_canvas._dirty_chunks.clear()
	_ribbons.put(&"path_1", DIRT, _line(-10, 2, 10, 2))
	check_eq(_canvas.get_dirty_count(), 4, "only the chunks the path can reach")
	var old := _canvas.get_chunk_node(4, 4).mesh
	while not _canvas._dirty_chunks.is_empty():
		_canvas.flush_dirty(true)
	check_true(_canvas.has_dirty_chunks(), "still under way")
	while _canvas.has_dirty_chunks():
		_canvas._collect_jobs()
		OS.delay_msec(2)
	var mesh := _canvas.get_chunk_node(4, 4).mesh as ArrayMesh
	check_ne(mesh, old, "a new mesh is in place")
	check_true(mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_CUSTOM0 != 0, "with the reach of the path for the shader")
	_ribbons.drop(&"path_1")
	_canvas.flush_dirty(true)
	_canvas.flush_all()
	check_false(_canvas.has_dirty_chunks(), "nothing is left over")
	holder.remove_child(_canvas)
	holder.free()
	_end()


func test_planting_keeps_its_fringe_and_comes_back() -> void:
	_begin(_flat)
	var holder := Node3D.new()
	get_tree_root().add_child(holder)
	var cover := GroundCover.new()
	cover.canvas = _canvas
	holder.add_child(cover)
	cover.set_process(false)
	var eye := Vector3(8, 7, 8)
	cover.flush(eye)
	var before := cover.get_tile_plants(Vector2i.ZERO).duplicate(true)
	_ribbons.put(&"path_1", GRAVEL, _line(0, 8, 16, 8), 0.7)
	cover.flush(eye)
	var inside := 0
	var fringe := 0
	var now := cover.get_tile_plants(Vector2i.ZERO)
	for species: StringName in now:
		var buffer: PackedFloat32Array = now[species]
		for i in range(0, buffer.size(), CoverPlanter.STRIDE):
			var away := absf(buffer[i + 11] - 8.0)
			inside += 1 if away < 0.65 else 0
			fringe += 1 if away > 0.75 and away < 1.2 else 0
	check_eq(inside, 0, "nothing grows on the gravel")
	check_true(fringe > 0, "plants stand along its side")
	_ribbons.drop(&"path_1")
	cover.flush(eye)
	check_eq(cover.get_tile_plants(Vector2i.ZERO), before, "the same plants return")
	check_true(_canvas.relief.planting().is_empty(), "no clearance is left")
	holder.free()
	_end()


func test_services_answer_through_the_facade() -> void:
	_begin(_flat)
	var other := TerrainService.get_canvas()
	TerrainService.register_canvas(_canvas)
	_ribbons.put(&"path_1", DIRT, _line(-10, 0, 10, 0))
	check_almost(TerrainService.get_height_at(0, 0), 5.0, 0.0001, "stored grade")
	check_almost(TerrainService.get_surface_height_at(0, 0), 4.955, 0.0005, "walking height")
	check_almost(TerrainService.get_drawn_height_at(0, 0), 4.955, 0.002, "drawn height")
	var painted := TerrainService.get_cover_revision()
	var heights := TerrainService.get_revision()
	_canvas.paint_changed(Rect2i(0, 0, 4, 4))
	check_eq(TerrainService.get_cover_revision(), painted + 1, "painting counts")
	check_eq(TerrainService.get_revision(), heights, "and is no change of height")
	TerrainService.unregister_canvas(_canvas)
	if other != null:
		TerrainService.register_canvas(other)
	check_eq(TerrainService.get_surface_height_at(0, 0) if other == null else 0.0, 0.0, "no canvas, no height")
	_end()


func test_an_old_save_without_paths_builds_the_same_ground() -> void:
	_begin()
	_ribbons.put(&"path_1", DIRT, _line(-10, 0, 10, 0))
	var state := _canvas.save_state()
	check_false("path" in str(state.keys()), "no path data in a save")
	var copy := TerrainCanvas.new()
	copy.auto_flush = false
	check_eq(copy.load_state(state), OK, "it loads")
	check_eq(copy.get_height_bytes(), _canvas.get_height_bytes(), "with the original grade")
	copy.free()
	_end()


func test_a_standing_walker_follows_the_path_below_him() -> void:
	_begin(_flat)
	var other := TerrainService.get_canvas()
	TerrainService.register_canvas(_canvas)
	var service := SimService.new()
	service.configure(8, 8)
	get_tree_root().add_child(service)
	var anchors := ParcelAnchors.new()
	anchors.add_parcel(Vector2.ZERO, 8, 60.0, 1.0)
	anchors.add_parcel(Vector2(40, 0), 8, 60.0, 1.0)
	service.use_parcel_anchors(anchors)
	var ids := Ids.snapshot()
	var agent := service.add_agent(service.add_household(0, 1), 0, 1, ScheduleTable.AgeGroup.ADULT, 1, 1000)
	service.get_table().set_plan_position(agent, Vector2.ZERO)
	Ids.restore(ids)
	var camera := Camera3D.new()
	get_tree_root().add_child(camera)
	camera.global_position = Vector3(0, 10, 5)
	var crowd := CrowdRenderer.new()
	crowd.auto_update = false
	get_tree_root().add_child(crowd)
	crowd.setup(8)
	crowd.set_service(service)
	crowd.set_camera(camera)
	var settle := func() -> float:
		for i in CrowdRenderer.GROUND_INTERVAL_TICKS + 1:
			crowd.sample_now()
			crowd.render_now(1.0)
		return crowd.get_world_position_of(agent).y
	check_almost(settle.call(), 5.0, 0.001, "on the grass")
	_ribbons.put(&"path_1", BRICK, _line(-6, 0, 6, 0))
	check_almost(settle.call(), 5.04, 0.001, "on the bricks laid below him")
	_ribbons.put(&"path_1", DIRT, _line(-6, 0, 6, 0))
	check_almost(settle.call(), 4.955, 0.001, "down in the worn path")
	_ribbons.drop(&"path_1")
	check_almost(settle.call(), 5.0, 0.001, "and back")
	for node: Node in [crowd, camera, service]:
		node.free()
	TerrainService.unregister_canvas(_canvas)
	if other != null:
		TerrainService.register_canvas(other)
	_end()


## The camera flies, near and far, over one who stands and one who walks, then while the game
## is paused. Nobody may be carried along, vanish, or keep the detail of the old distance.
func test_the_camera_never_carries_a_walker_along() -> void:
	_begin(_flat)
	var other := TerrainService.get_canvas()
	TerrainService.register_canvas(_canvas)
	var service := SimService.new()
	service.configure(8, 8)
	get_tree_root().add_child(service)
	var anchors := ParcelAnchors.new()
	anchors.add_parcel(Vector2.ZERO, 8, 60.0, 1.0)
	anchors.add_parcel(Vector2(40, 0), 8, 60.0, 1.0)
	service.use_parcel_anchors(anchors)
	var ids := Ids.snapshot()
	var table := service.get_table()
	var stands := service.add_agent(service.add_household(0, 1), 0, 1, ScheduleTable.AgeGroup.ADULT, 1, 1000)
	var walks := service.add_agent(service.add_household(0, 1), 0, 1, ScheduleTable.AgeGroup.ADULT, 1, 1000)
	table.set_plan_position(stands, Vector2.ZERO)
	table.set_plan_position(walks, Vector2(0, 3))
	Ids.restore(ids)
	var camera := Camera3D.new()
	get_tree_root().add_child(camera)
	var crowd := CrowdRenderer.new()
	crowd.auto_update = false
	get_tree_root().add_child(crowd)
	crowd.setup(8)
	crowd.set_service(service)
	crowd.set_camera(camera)
	camera.global_position = Vector3(0, 7, 9)
	crowd.sample_now()
	crowd.render_now(1.0)
	var home := crowd.get_world_position_of(stands)
	check_true(home.is_equal_approx(Vector3(0, 5, 0)), "he stands at his place")

	var last := crowd.get_world_position_of(walks)
	var strayed := 0.0
	var jumped := 0.0
	var turned := 0.0
	var steps := 0.0
	for tick in 60:
		camera.global_position += Vector3(1.5, 0.3, -0.7)
		table.set_plan_position(walks, Vector2((tick + 1) * 0.05, 3))
		crowd.sample_now()
		for alpha: float in [0.0, 0.5, 1.0]:
			crowd.render_now(alpha)
			strayed = maxf(strayed, crowd.get_world_position_of(stands).distance_to(home))
			var now := crowd.get_world_position_of(walks)
			jumped = maxf(jumped, now.distance_to(last))
			turned = maxf(turned, absf(now.z - 3.0))
			steps += now.distance_to(last)
			last = now
	check_almost(strayed, 0.0, 0.0001, "who stands stays, while the camera flies 100 m")
	check_true(jumped < 0.06, "who walks takes his own steps only")
	check_almost(turned, 0.0, 0.0001, "on his own line")
	check_almost(steps, 3.0, 0.06, "all the way")

	for row: Array in [[9.0, 0], [70.0, 1], [150.0, 2], [240.0, 2], [100.0, 1], [9.0, 0]]:
		camera.global_position = Vector3(0, 7, row[0])
		crowd.sample_now()
		crowd.render_now(0.0)
		check_eq(crowd.get_bucket_of(stands) % CrowdRenderer.LOD_COUNT, row[1], "detail at %d m" % row[0])
		check_almost(crowd.get_world_position_of(stands).distance_to(home), 0.0, 0.0001, "in place at %d m" % row[0])

	# Paused in the middle of a walk: no tick comes, only frames.
	table.set_plan_position(walks, Vector2(20, 3))
	crowd.sample_now()
	crowd.render_now(1.0)
	var halted := crowd.get_world_position_of(walks)
	var frame := crowd.get_walk_frame_of(walks)
	var plan := [table.plan_x.duplicate(), table.plan_z.duplicate()]
	var speed := GameClock.get_speed_index()
	GameClock.set_speed(0)
	crowd.auto_update = true
	for row: Array in [[9.0, 0], [70.0, 1], [150.0, 2], [9.0, 0]]:
		camera.global_position = Vector3(3, 7, row[0])
		crowd.notification(Node.NOTIFICATION_PHYSICS_PROCESS)
		check_eq(crowd.get_bucket_of(stands) % CrowdRenderer.LOD_COUNT, row[1], "paused: detail at %d m" % row[0])
		check_almost(crowd.get_world_position_of(stands).distance_to(home), 0.0, 0.0001, "paused: he stays, %d m" % row[0])
		check_almost(crowd.get_world_position_of(walks).distance_to(halted), 0.0, 0.0001, "paused: the other halts, %d m" % row[0])
	check_eq(crowd.get_walk_frame_of(walks), frame, "paused in his step")
	check_true(plan == [table.plan_x, table.plan_z], "the simulation is not touched")
	crowd.auto_update = false
	GameClock.set_speed(speed)
	crowd.sample_now()
	crowd.render_now(0.0)
	check_almost(crowd.get_world_position_of(walks).distance_to(halted), 0.0, 0.0001, "he goes on from where he halted")
	crowd.render_now(1.0)
	check_true(crowd.get_world_position_of(walks).x > halted.x, "and walks")
	for node: Node in [crowd, camera, service]:
		node.free()
	TerrainService.unregister_canvas(_canvas)
	if other != null:
		TerrainService.register_canvas(other)
	_end()


## The real provider of lane R on a real network: drawn, crossed, replaced, taken away.
func test_with_the_ribbons_of_the_road_graph() -> void:
	_begin(_slope)
	var other := TerrainService.get_canvas()
	TerrainService.register_canvas(_canvas)
	ServiceLocator.unregister(&"path_surfaces", _ribbons)
	var network := RoadNetwork.new()
	RoadService.set_network(network)
	var ribbons := PathRibbons.new()
	ribbons.setup(network)
	ServiceLocator.register(&"path_surfaces", ribbons)
	_canvas.relief.follow()
	var clean := _profile()
	var segments: Array[RoadSegment] = []
	for ends: Array in [[Vector3(-10, 0, 0), Vector3(10, 0, 0), DIRT], [Vector3(-8, 0, -12), Vector3(-8, 0, 12), GRAVEL]]:
		var profile := RoadProfile.new()
		profile.kind = RoadProfile.Kind.WALKWAY
		profile.surface = ends[2]
		profile.sidewalk_l = 0.8
		profile.sidewalk_r = 0.8
		segments.append(network.add_segment(network.add_node(ends[0]).id, network.add_node(ends[1]).id, profile))
		ribbons.refresh()
	_canvas.protection.update()
	check_almost(TerrainService.get_surface_height_at(2, 0) - _canvas.get_grade_at(2, 0), -0.045, 0.001, "the dirt path is dug")
	check_almost(TerrainService.get_surface_height_at(-8, 6) - _canvas.get_grade_at(-8, 6), 0.012, 0.001, "the gravel lies on top")
	check_almost(TerrainService.get_surface_height_at(-8, 0) - _canvas.get_grade_at(-8, 0), 0.012, 0.002, "gravel wins at the crossing")
	check_eq(TerrainProtection.value_at(_canvas.protection.brush, _canvas, Vector2.ZERO), 1, "the brush leaves the path alone")
	check_eq(TerrainProtection.value_at(_canvas.protection.planting, _canvas, Vector2.ZERO), 0, "no hard strip for planting")
	check_true(_canvas.relief.clears(Vector2(0, 0.5), 0.0, 0.5), "the path itself keeps plants away")
	check_false(_canvas.relief.clears(Vector2(0, 1.1), 0.0, 0.5), "not beside it")
	for segment in segments:
		network.remove_segment(segment.id)
	ribbons.refresh()
	check_eq(_profile(), clean, "nothing is left")
	ServiceLocator.unregister(&"path_surfaces", ribbons)
	ribbons.close()
	RoadService.set_network(null)
	network.free()
	ServiceLocator.register(&"path_surfaces", _ribbons)
	TerrainService.unregister_canvas(_canvas)
	if other != null:
		TerrainService.register_canvas(other)
	_end()


func test_nothing_grows_through_hard_surfaces() -> void:
	_begin(_flat)
	for surface: StringName in [PathSurfaces.STEPPING_STONES, PathSurfaces.FLAGSTONE, BRICK, PathSurfaces.CONCRETE]:
		_ribbons.put(&"path_1", surface, _line(-6, 0, 6, 0))
		for chance: float in [0.0, 0.5, 0.99]:
			check_true(_canvas.relief.clears(Vector2(0, 0.75), 0.0, chance), "%s keeps every plant off" % surface)
		var row: Dictionary = (_canvas.relief.planting()[&"path_1"] as Array)[0]
		check_true(float(row["half_width"]) >= 0.8 + CoverPlanter.RASTER_CELL * 0.5 - 0.001, "%s is bare up to its rim" % surface)
		check_almost(row["wear"], 1.0, 0.001, "and wholly")
	_end()


## An empty lot beside houses: only the trees whose crown would touch a neighbour's wall give
## way. Everything else stays, and all of it returns when the houses go.
func test_trees_of_an_empty_lot_keep_off_the_neighbours_walls() -> void:
	var stage: Object = load("res://tests/test_bm4_1_t.gd").new()
	stage._begin(false)
	var manager := ParcelManager.new()
	stage._street(Vector3(-190, 0, 70), Vector3(190, 0, 70))
	for i in 12:
		var lot := ZoneParcel.new()
		lot.id = StringName("beside_%d" % i)
		check_true(lot.assign_polygon(stage._box(-150 + i * 18, 80, 18, 28)) and manager.add_parcel(lot), "lot")
	var gardens: Node3D = load("res://systems/zoning/LotGardens.gd").new()
	gardens.set("manager", manager)
	stage._holder.add_child(gardens)
	gardens.set_process(false)
	var bare: Array = stage._pieces(gardens)
	var trees: Array = stage._trees_of(gardens)
	var walls: Array[Rect2] = []
	for i in range(0, 12, 2):
		var home: BuildingInstance = stage._house(StringName("wall_%d" % i), Vector3(-141 + i * 18, 0, 94), PI / 2.0, 20.0 if i % 4 == 0 else 8.0)
		home.transform.origin.x += 5.2 # close to the empty lot in the east
		stage._registry.add(home)
		walls.append(home.get_aabb())
	stage._pieces(gardens)
	var now: Array = stage._trees_of(gardens)
	var empty := func(tree: Array) -> bool: return floori((tree[0].x + 150) / 18.0) % 2 == 1
	var reaches := func(tree: Array) -> bool:
		return walls.any(func(wall: Rect2) -> bool: return tree[0].distance_to(tree[0].clamp(wall.position, wall.end)) < tree[1])
	var gone := 0
	for tree: Array in trees.filter(empty):
		if not now.has(tree):
			gone += 1
			var near := walls.any(func(wall: Rect2) -> bool:
				return tree[0].distance_to(tree[0].clamp(wall.position, wall.end)) < tree[1] + 0.3 + 0.3)
			check_true(near, "only a tree at a wall gives way: %s" % [tree])
	check_true(gone > 0, "some trees stood too close: %d" % gone)
	for tree: Array in now.filter(empty):
		check_true(trees.has(tree), "no tree moved")
		check_false(reaches.call(tree), "no crown over the neighbour's wall: %s" % [tree])
	for i in range(0, 12, 2):
		stage._registry.remove(StringName("wall_%d" % i))
	check_eq(stage._pieces(gardens), bare, "the houses gone, every piece is back")
	gardens.free()
	manager.free()
	stage._end()


## The crowd's quick answer against the exact one, on paths and on plain ground.
func test_the_crowds_quick_height_is_the_exact_one() -> void:
	_begin(_slope)
	_ribbons.put(&"path_1", DIRT, _line(-10, 0, 10, 0))
	_ribbons.put(&"path_2", BRICK, _line(0, -10, 0, 10))
	for z in range(-30, 31):
		for x in range(-30, 31):
			var at := Vector2(x, z) * 0.4 + Vector2(0.03, 0.07)
			var exact := _canvas.get_surface_height_at(at.x, at.y)
			if absf(_canvas.relief.crowd_height_at(at, true) - exact) > 0.0001 or absf(_canvas.relief.crowd_height_at(at, false) - exact) > 0.0001:
				check_true(false, "differs at %s" % at)
	check_almost(_canvas.relief.crowd_height_at(Vector2(5, 0), false) - _canvas.get_grade_at(5, 0), -0.045, 0.001, "in the worn middle")
	_ribbons.drop(&"path_1")
	check_almost(_canvas.relief.crowd_height_at(Vector2(5, 0), false), _canvas.get_grade_at(5, 0), 0.0001, "and not a tick longer")
	_end()
