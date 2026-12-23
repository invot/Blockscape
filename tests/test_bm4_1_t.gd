extends "res://tests/TestCase.gd"
## BM4.1: ground cover, clearances, path mask and the incremental protection masks.

const EYE := Vector3(8, 6, 8)
const S := CoverPlanter.STRIDE
const Gardens := preload("res://systems/zoning/LotGardens.gd")

var _holder: Node3D
var _canvas: TerrainCanvas
var _cover: GroundCover
var _registry: BuildingRegistry
var _network: RoadNetwork
var _old := {}


## A rolling 400 m district with its own services. Meshes are not needed.
func _begin(rolling := true) -> void:
	_old = {"buildings": ServiceLocator.get_service(&"buildings"), "parcels": ServiceLocator.get_service(&"parcels"),
		"ground_cover": ServiceLocator.get_service(&"ground_cover"), "network": RoadService.get_network(),
		"district": GridManager.district_settings(), "funds": EconomyManager.is_infinite_funds}
	for key: String in ["buildings", "parcels", "ground_cover"]:
		if _old[key] != null:
			ServiceLocator.unregister(StringName(key), _old[key])
	GridManager.configure_district({})
	EconomyManager.is_infinite_funds = true
	CommandStack.clear()
	_network = RoadNetwork.new()
	RoadService.set_network(_network)
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	_canvas = TerrainCanvas.new()
	_canvas.configure(null, false)
	if rolling:
		_canvas.generate_landscape(TerrainCanvas.LANDSCAPE_SEED, false)
	_canvas.protection.update()
	_holder = Node3D.new()
	get_tree_root().add_child(_holder)
	_cover = GroundCover.new()
	_cover.canvas = _canvas
	_holder.add_child(_cover)
	_cover.set_process(false)


func _end() -> void:
	_holder.free()
	_canvas.free()
	_registry.shutdown()
	_registry.free()
	# An earlier test may have left a network behind that is freed by now.
	RoadService.set_network(_old["network"] if is_instance_valid(_old["network"]) else null)
	_network.free()
	for key: String in ["buildings", "parcels", "ground_cover"]:
		if is_instance_valid(_old[key]):
			ServiceLocator.register(StringName(key), _old[key])
	GridManager.configure_district(_old["district"])
	EconomyManager.is_infinite_funds = _old["funds"]
	CommandStack.clear()


func _house(id: StringName, at: Vector3, turn := 0.0, width := 8.0) -> BuildingInstance:
	var plan := BlockPlan.new()
	plan.massed = true
	plan.masses.append(BlockMass.make(Rect2(0, 0, width, 7), 0, 1, {}))
	plan.rebuild_cells()
	var session := BlockSession.new()
	session.plan = plan
	var placed := BuildingInstance.new()
	placed.id = id
	placed.blueprint = session.blueprint()
	placed.blueprint_id = placed.blueprint.id
	placed.transform = Transform3D(Basis(Vector3.UP, turn), at)
	return placed


func _street(a: Vector3, b: Vector3, middle: Array[Vector3] = []) -> RoadSegment:
	var points := PackedVector3Array()
	if not middle.is_empty():
		points.append(a)
		for p in middle:
			points.append(p)
		points.append(b)
	return _network.add_segment(_network.add_node(a).id, _network.add_node(b).id,
		RoadProfileLibrary.new(false).get_profile(&"street"), points)


## Every plant in range, for comparing two moments.
func _all() -> Dictionary:
	var out := {}
	for key: Vector2i in _cover._tiles:
		out[key] = _cover.get_tile_plants(key).duplicate(true)
	return out


func _points(plants: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for species: StringName in plants:
		var buffer: PackedFloat32Array = plants[species]
		for i in range(0, buffer.size(), S):
			out.append(Vector2(buffer[i + 3], buffer[i + 11]))
	return out


func _count_inside(outline: PackedVector2Array) -> int:
	var count := 0
	for key: Vector2i in _cover._tiles:
		for p in _points(_cover.get_tile_plants(key)):
			if Geometry2D.is_point_in_polygon(p, outline):
				count += 1
	return count


static func _box(x: float, z: float, w: float, d: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, z), Vector2(x + w, z), Vector2(x + w, z + d), Vector2(x, z + d)])


# --- protection masks ----------------------------------------------------------


## What the masks were before this wave: one point test per pixel.
func _reference(bridges_open: bool) -> PackedByteArray:
	var size := _canvas.get_resolution()
	var margin := _canvas.get_pixel_spacing()
	var out := PackedByteArray()
	out.resize(size * size)
	for instance in _registry.get_all():
		for grown in Geometry2D.offset_polygon(instance.get_footprint_world(), margin):
			for i in _pixels(ProtectionMap.bounds_of(grown)):
				if Geometry2D.is_point_in_polygon(_canvas.pixel_to_world(i % size, i / size), grown):
					out[i] = 1
	for segment in _network.get_segments():
		var line := segment.get_plan_polyline()
		var reach := segment.get_total_width() * 0.5 + margin
		var pairs := []
		if bridges_open and segment.is_bridge:
			var across := line[0].direction_to(line[-1]).orthogonal() * reach
			for end: Vector2 in [line[0], line[-1]]:
				pairs.append([end - across, end + across, margin + 1.0])
		else:
			for i in line.size() - 1:
				pairs.append([line[i], line[i + 1], reach])
		for pair: Array in pairs:
			var a: Vector2 = pair[0]
			var b: Vector2 = pair[1]
			for i in _pixels(Rect2(a, Vector2.ZERO).expand(b).grow(pair[2])):
				var p := _canvas.pixel_to_world(i % size, i / size)
				if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) <= pair[2]:
					out[i] = 1
	return out


func _pixels(box: Rect2) -> PackedInt32Array:
	var size := _canvas.get_resolution()
	var last := Vector2i.ONE * (size - 1)
	var from := Vector2i(_canvas.world_to_pixel(box.position.x, box.position.y).floor()).clamp(Vector2i.ZERO, last)
	var to := Vector2i(_canvas.world_to_pixel(box.end.x, box.end.y).ceil()).clamp(Vector2i.ZERO, last)
	var out := PackedInt32Array()
	for y in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			out.append(y * size + x)
	return out


func _different(a: PackedByteArray, b: PackedByteArray) -> int:
	if a.size() != b.size():
		return maxi(a.size(), b.size())
	var count := 0
	for i in a.size():
		if (a[i] != 0) != (b[i] != 0):
			count += 1
	return count


func test_masks_cover_the_same_ground_as_before() -> void:
	_begin(false)
	check_true(TerrainProtection.build_mask(_canvas).is_empty(), "nothing built, no mask")
	_street(Vector3(-90, 0, -60), Vector3(80, 0, -35))
	_street(Vector3(-70, 0, 60), Vector3(70, 0, 60), [Vector3(-20, 0, 90), Vector3(30, 0, 20)])
	var bridge := _street(Vector3(-120, 0, 0), Vector3(-60, 0, 20))
	bridge.is_bridge = true
	check_true(_registry.add(_house(&"a", Vector3(20, 0, 0), 0.4)), "house stands")
	# A straight run is now one capsule instead of one per metre: up to 2 mm of difference.
	check_lt(_different(TerrainProtection.build_mask(_canvas), _reference(false)), 6, "brush mask")
	check_lt(_different(TerrainProtection.water_mask(_canvas), _reference(true)), 6, "water mask")
	_end()


## A street with a turning circle at its far end, a side street and a corner.
func _circle_town() -> RoadNode:
	var profile := RoadProfileLibrary.new(false).get_profile(&"street")
	var west := _network.add_node(Vector3(-70, 0, 10))
	var fork := _network.add_node(Vector3(-20, 0, 10))
	var head := _network.add_node(Vector3(40, 0, 10))
	var bend := _network.add_node(Vector3(-20, 0, 70))
	var last := _network.add_node(Vector3(30, 0, 95))
	head.turnaround_m = profile.get_total_width() * 0.5 + 6.0
	for pair: Array in [[west, fork], [fork, head], [fork, bend], [bend, last]]:
		_network.add_segment(pair[0].id, pair[1].id, profile)
	return head


## Middles of all level triangles the road meshes really draw.
func _drawn_paving() -> PackedVector2Array:
	var meshes: Array[Mesh] = []
	for segment in _network.get_segments():
		meshes.append(RoadMeshBuilder.build(segment))
	for node in _network.get_nodes():
		var incident: Array[RoadSegment] = []
		for id in node.segment_ids:
			incident.append(_network.get_segment(id))
		if RoadIntersectionBuilder.needs_slab(node, incident):
			meshes.append(RoadIntersectionBuilder.build(node, incident)["mesh"])
	var out := PackedVector2Array()
	for mesh in meshes:
		var faces := mesh.get_faces()
		for i in range(0, faces.size(), 3):
			if absf((faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).normalized().y) > 0.9:
				var middle := (faces[i] + faces[i + 1] + faces[i + 2]) / 3.0
				out.append(Vector2(middle.x, middle.z))
	return out


func test_nothing_grows_on_anything_paved() -> void:
	_begin()
	var head := _circle_town()
	var paved := _drawn_paving()
	check_true(paved.size() > 200, "the meshes have paving: %d" % paved.size())
	var planting := TerrainProtection.planting_mask(_canvas)
	var brush := TerrainProtection.build_mask(_canvas)
	var water := TerrainProtection.water_mask(_canvas)
	var open := [0, 0, 0, 0]
	for p in paved:
		open[0] += int(TerrainProtection.value_at(planting, _canvas, p) != ProtectionMap.KEEP_CLEAR)
		open[1] += int(not TerrainProtection.covers(brush, _canvas, p))
		open[2] += int(not TerrainProtection.covers(water, _canvas, p))
		open[3] += int(not _canvas.protection.is_paved(p))
	check_eq(open, [0, 0, 0, 0], "every drawn triangle is in the plant, brush and water mask and in is_paved")
	for node in _network.get_nodes():
		_cover.flush(Vector3(node.position.x, 6, node.position.z))
		var on := 0
		for key: Vector2i in _cover._tiles:
			for p in _points(_cover.get_tile_plants(key)):
				if _canvas.protection.is_paved(p):
					on += 1
		check_eq(on, 0, "no plant on the paving around %s" % node.position)
	var rim := head.turnaround_m
	check_true(_canvas.protection.is_paved(Vector2(40, 10 + rim - 0.1)), "sidewalk of the circle")
	check_false(_canvas.protection.is_paved(Vector2(40, 10 + rim + 0.1)), "lawn beside it")
	check_true(_canvas.protection.is_paved(Vector2(40, 10 + rim + 0.5), 0.6), "within reach")
	_end()


func test_a_turning_circle_comes_changes_and_goes() -> void:
	_begin()
	var head := _circle_town()
	head.turnaround_m = 0.0
	var map := _canvas.protection
	map.update()
	var eye := Vector3(40, 6, 10)
	_cover.flush(eye)
	var masks := [map.brush.duplicate(), map.water.duplicate(), map.planting.duplicate()]
	var plants := _all()
	var street := _network.get_segment(head.segment_ids[0])
	for size: float in [street.get_total_width() * 0.5 + 5.0, street.get_total_width() * 0.5 + 8.0]:
		head.turnaround_m = size
		var areas := map.update()
		check_true(areas.size() >= 1 and areas.size() <= 2, "only the circle is redrawn: %d places" % areas.size())
		check_true(map.last_pixels < 6000, "not the district: %d pixels" % map.last_pixels)
		var fresh := ProtectionMap.new(_canvas)
		fresh.update()
		check_true([map.brush, map.water, map.planting] == [fresh.brush, fresh.water, fresh.planting], "as if drawn anew")
		_cover.flush(eye)
		check_true(_all() != plants, "plants made room")
	head.turnaround_m = 0.0
	map.update()
	_cover.flush(eye)
	check_true(masks == [map.brush, map.water, map.planting], "gone: every byte is back")
	check_true(_all() == plants, "and every plant")
	# A wider street moves its junctions too. Removing it clears both.
	var wide := street.profile.copy()
	wide.sidewalk_l += 1.0
	wide.sidewalk_r += 1.0
	street.profile = wide
	map.update()
	var anew := ProtectionMap.new(_canvas)
	anew.update()
	check_true(map.planting == anew.planting, "another profile")
	_network.remove_segment(street.id)
	map.update()
	anew = ProtectionMap.new(_canvas)
	anew.update()
	check_true([map.brush, map.water, map.planting] == [anew.brush, anew.water, anew.planting], "a removed road")
	check_false(map.is_paved(Vector2(40, 10)), "the dead end is lawn again")
	_end()


func test_a_junction_on_a_bridge_lets_water_through() -> void:
	_begin(false)
	_street(Vector3(-60, 0, 0), Vector3(0, 0, 0)).is_bridge = true
	var middle := _network.get_nodes()[1]
	for end: Vector3 in [Vector3(60, 0, 0), Vector3(0, 0, 60)]:
		_network.add_segment(middle.id, _network.add_node(end).id, RoadProfileLibrary.new(false).get_profile(&"street")).is_bridge = true
	_canvas.protection.update()
	var row: Dictionary = _canvas.protection.get_sources()[StringName("node:%s" % middle.id)]
	check_true(row["bridge"], "all arms are bridges")
	check_eq(TerrainProtection.value_at(TerrainProtection.planting_mask(_canvas), _canvas, Vector2(3, 3)), ProtectionMap.KEEP_CLEAR, "still paved")
	_end()


func test_an_edit_redraws_only_its_own_ground() -> void:
	_begin(false)
	for i in 5:
		_street(Vector3(-150, 0, -120 + i * 60), Vector3(150, 0, -110 + i * 60))
	for i in 12:
		_registry.add(_house(StringName("h%d" % i), Vector3(-120 + i * 20, 0, -85)))
	var map := _canvas.protection
	map.update()
	var before := [map.brush.duplicate(), map.water.duplicate(), map.planting.duplicate()]
	map.update()
	check_eq(map.last_pixels, 0, "nothing changed, nothing drawn")
	# Overlaps a street, so taking it away must bring that street's pixels back.
	var late := _house(&"late", Vector3(0, 0, -5))
	_registry.add(late)
	var areas := map.update()
	check_eq(areas.size(), 1, "one changed place")
	check_true(map.last_pixels > 0 and map.last_pixels < 900, "a few hundred pixels, not 263,169: %d" % map.last_pixels)
	check_true(map.planting != before[2], "the house is in the mask")
	_registry.detach(&"late") # no signal, as an undo does it
	map.update()
	check_true(before == [map.brush, map.water, map.planting], "taking it away restores every byte")
	_registry.restore(late)
	map.update()
	_registry.detach(&"late")
	_registry.restore(late)
	check_true(map.update().is_empty(), "undo and redo raise counters, not outlines")
	_end()


func test_a_built_lot_is_locked_for_the_brush_but_open_for_plants() -> void:
	_begin(false)
	var parcels := ParcelManager.new()
	ServiceLocator.register(&"parcels", parcels)
	var lot := ZoneParcel.new()
	lot.id = &"lot"
	check_true(lot.assign_polygon(_box(0, 0, 18, 28)) and parcels.add_parcel(lot), "lot")
	_registry.add(_house(&"home", Vector3(9, 0, 10)))
	_registry.add(_house(&"shed", Vector3(4, 0, 24), 0.0, 3.0))
	parcels.assign_building(&"lot", &"home")
	parcels.assign_building(&"lot", &"shed")
	var corner := Vector2(16.5, 26.5)
	var brush := TerrainProtection.build_mask(_canvas)
	var planting := TerrainProtection.planting_mask(_canvas)
	check_true(TerrainProtection.covers(brush, _canvas, corner), "the brush keeps off the garden")
	check_eq(TerrainProtection.value_at(planting, _canvas, corner), 0, "plants may stand there")
	for id: StringName in [&"home", &"shed"]:
		var walls := _registry.get_instance(id).get_footprint_world()
		var box := ProtectionMap.bounds_of(walls)
		check_eq(TerrainProtection.value_at(planting, _canvas, box.get_center()), ProtectionMap.KEEP_CLEAR, "not inside %s" % id)
		check_eq(TerrainProtection.value_at(planting, _canvas, Vector2(box.end.x + 1.5, box.get_center().y)),
			ProtectionMap.NO_TREES, "no crown against %s" % id)
	ServiceLocator.unregister(&"parcels", parcels)
	parcels.free()
	_end()


# --- what grows ----------------------------------------------------------------


func test_the_same_seed_grows_the_same_tile_and_another_does_not() -> void:
	_begin()
	var first := CoverPlanter.grow(_cover.site_for(Vector2i(2, 1)))
	check_true(_points(first).size() > 1200, "an ordinary lawn is dense: %d" % _points(first).size())
	check_true(CoverPlanter.grow(_cover.site_for(Vector2i(2, 1))) == first, "regenerated tile is identical")
	_cover.set_seed(77)
	check_true(CoverPlanter.grow(_cover.site_for(Vector2i(2, 1))) != first, "another seed, another lawn")
	_cover.set_seed(TerrainCanvas.LANDSCAPE_SEED)
	check_true(CoverPlanter.grow(_cover.site_for(Vector2i(2, 1))) == first, "and back again")
	# Two tiles never repeat each other's pattern.
	var here := {}
	for p in _points(first):
		here[Vector2i(((p - Vector2(32, 16)) * 50.0).round())] = true
	var shared := 0
	for p in _points(CoverPlanter.grow(_cover.site_for(Vector2i(3, 1)))):
		if here.has(Vector2i(((p - Vector2(48, 16)) * 50.0).round())):
			shared += 1
	check_lt(shared, 30, "no grid repetition")
	var species := {}
	for x in range(-4, 5):
		for z in range(-4, 5):
			for id: StringName in CoverPlanter.grow(_cover.site_for(Vector2i(x, z))):
				species[id] = true
	for id: StringName in [&"grass", &"tuft", &"tall", &"seed", &"clover", &"daisy", &"fern", &"weed", &"shrub", &"stone", &"pebble"]:
		check_true(species.has(id), "%s grows somewhere" % id)
	_end()


func test_ranks_are_sorted_and_thinning_is_smooth() -> void:
	_begin()
	var unsorted := 0
	for buffer: PackedFloat32Array in CoverPlanter.grow(_cover.site_for(Vector2i.ZERO)).values():
		for i in range(S, buffer.size(), S):
			if buffer[i + 12] < buffer[i + 12 - S]:
				unsorted += 1
	check_eq(unsorted, 0, "ranks in order")
	var last := 1.0
	for d in range(0, 100):
		var share := GroundCover.kept(d, 90.0, 1.0)
		check_true(share <= last and last - share < 0.04, "no step at %d m: %.3f to %.3f" % [d, last, share])
		last = share
	check_almost(last, 0.0, 0.0001, "nothing left at the end of the range")
	_end()


func test_quality_draws_less_of_the_same_plants() -> void:
	_begin()
	_cover.flush(EYE)
	var plants := _all()
	var high := int(_cover.get_stats()["drawn"])
	_cover.set_level(EnvironmentService.LEVELS[&"low"])
	_cover.flush(EYE)
	var low := int(_cover.get_stats()["drawn"])
	check_true(low > 0 and low * 2 < high, "low draws less: %d of %d" % [low, high])
	for key: Vector2i in _cover._tiles:
		if plants.has(key):
			check_true(_cover.get_tile_plants(key) == plants[key], "same plants in %s" % key)
	_end()


func test_a_slope_beside_water() -> void:
	_begin(false)
	# Level ground at 3 m, a 45 degree bank between x 6 and 11, a lake beyond. The drawn quads
	# are 1.5625 m wide, so the full slope starts at x 6.25 and the water at x 9.
	var size := _canvas.get_resolution()
	var heights := PackedFloat32Array()
	for z in size:
		for x in size:
			heights.append(clampf(3.0 - (_canvas.pixel_to_world(x, z).x - 6.0), -2.0, 3.0))
	_canvas.set_height_region(Rect2i(0, 0, size, size), heights)
	var counts := [0, 0, 0]
	var plants := CoverPlanter.grow(_cover.site_for(Vector2i.ZERO))
	var worst := 0.0
	for id: StringName in plants:
		var buffer: PackedFloat32Array = plants[id]
		for i in range(0, buffer.size(), S):
			var x := buffer[i + 3]
			counts[0 if x < 6.25 else 1 if x < 9.0 else 2] += 1
			worst = maxf(worst, absf(buffer[i + 7] + CoverPlanter.SINK - _canvas.get_height_at(x, buffer[i + 11])))
	check_true(counts[0] > 400, "grass on the level: %d" % counts[0])
	check_eq(counts[1], 0, "bare rock at 45 degrees")
	check_eq(counts[2], 0, "nothing under water")
	check_lt(worst, 0.35, "rooted in the drawn ground")
	_end()


# --- a brush across tiles ------------------------------------------------------


func test_a_stroke_across_tiles_and_its_undo() -> void:
	_begin()
	_cover.flush(EYE)
	var before := _all()
	var tool := TerrainTool.new()
	tool.set_canvas(_canvas)
	tool.set_option(&"mode", "Plaza")
	tool.set_option(&"radius", 5)
	check_true(tool.begin_stroke(Vector2(16, 8)), "stroke on the border of two tiles")
	check_true(tool.commit(), "applies")
	var built := _cover.rebuilt
	_cover.flush(EYE)
	var touched := _cover.rebuilt - built
	check_true(touched >= 2 and touched <= 6, "only tiles near the stroke are redone: %d" % touched)
	check_eq(_count_inside(_box(14, 6, 4, 4)), 0, "nothing grows through the paving")
	for key: Vector2i in [Vector2i(0, 0), Vector2i(1, 0)]:
		check_true(_cover.get_tile_plants(key) != before[key], "both sides of the border changed")
	check_true(CommandStack.undo(), "undo")
	_cover.flush(EYE)
	check_true(_all() == before, "every plant is back in its place")
	tool.free()
	_end()


func test_sculpt_strength_and_planting_density_are_apart() -> void:
	var tool := TerrainTool.new()
	var shown := func() -> Array:
		var option: ToolOption = tool.get_option_specs()[2]
		return [option.label, option.value]
	check_eq(shown.call(), ["Strength", 0.5], "the old default for sculpting")
	tool.set_option(&"strength", 0.8)
	tool.set_option(&"mode", "Woodland")
	check_eq(shown.call(), ["Density", 0.5], "the old default for planting")
	tool.set_option(&"strength", 0.4)
	tool.set_option(&"mode", "Raise")
	check_eq(shown.call(), ["Strength", 0.8], "sculpting kept its own")
	check_almost(tool.brush.strength, 0.8, 0.0001, "and the brush uses it")
	tool.set_option(&"mode", "Lower")
	check_eq(shown.call(), ["Strength", 0.8], "sculpt tools still share theirs")
	tool.set_option(&"mode", "Wildflowers")
	check_eq(shown.call(), ["Density", 0.4], "planting kept its own")
	tool.free()


# --- construction and clearances -----------------------------------------------


func test_a_building_hides_plants_and_undo_returns_them() -> void:
	_begin()
	_cover.flush(EYE)
	var before := _all()
	var built := _cover.rebuilt
	var house := _house(&"new", Vector3(8, 0, 8))
	_registry.add(house)
	_canvas.protection.update()
	_cover.flush(EYE)
	var touched := _cover.rebuilt - built
	check_true(touched >= 1 and touched <= 4, "only the tiles around the house: %d" % touched)
	var outline := house.get_footprint_world()
	check_eq(_count_inside(outline), 0, "nothing in the house")
	var close := 0
	for ring in Geometry2D.offset_polygon(outline, 0.5):
		close += _count_inside(ring)
	check_true(close > 15, "small plants stay along the wall: %d" % close)
	_registry.detach(&"new")
	_canvas.protection.update()
	_cover.flush(EYE)
	check_true(_all() == before, "exactly the same plants return")
	_end()


func test_temporary_clearance() -> void:
	_begin()
	_cover.flush(EYE)
	var before := _all()
	var shape := _box(12, 4, 8, 6) # across two tiles
	check_eq(_cover.set_clearance(&"draft", [shape]), 2, "two tiles touched")
	check_eq(_cover.set_clearance(&"draft", [shape]), 0, "the same shape again is free")
	var built := _cover.rebuilt
	_cover.flush(EYE)
	check_eq(_cover.rebuilt - built, 2, "two tiles redone")
	check_eq(_count_inside(shape), 0, "bare inside")
	check_true(_cover.is_cleared(Vector2(16, 7), 0.0), "inside")
	check_true(_cover.is_cleared(Vector2(21.5, 7), 1.6) and not _cover.is_cleared(Vector2(21.5, 7), 1.0), "reach is measured from the outline")
	# Outside the fringe not one float differs.
	var fringe := ProtectionMap.bounds_of(shape).grow(0.7)
	for key: Vector2i in [Vector2i(0, 0), Vector2i(1, 0)]:
		var now := {}
		for buffer: PackedFloat32Array in _cover.get_tile_plants(key).values():
			for i in range(0, buffer.size(), S):
				now[buffer.slice(i, i + S)] = true
		var missing := 0
		for buffer: PackedFloat32Array in before[key].values():
			for i in range(0, buffer.size(), S):
				if not fringe.has_point(Vector2(buffer[i + 3], buffer[i + 11])) and not now.has(buffer.slice(i, i + S)):
					missing += 1
		check_eq(missing, 0, "plants beyond the fringe are untouched")
	check_eq(_cover.set_clearance(&"draft", [_box(12, 4, 9, 6)]), 2, "the drag goes on")
	check_eq(_cover.clear_clearance(&"draft"), 2, "cancelled")
	check_eq(_cover.clear_clearance(&"draft"), 0, "once")
	_cover.flush(EYE)
	check_true(_all() == before, "cancel brings the lawn back exactly")
	_end()


func test_a_lifted_building_clears_nothing() -> void:
	_begin()
	_cover.flush(EYE)
	var before := _all()
	_registry.add(_house(&"new", Vector3(8, 0, 8)))
	_canvas.protection.update()
	_cover.flush(EYE)
	check_true(_all() != before, "standing")
	_cover.set_lifted(&"a", [&"new"])
	_cover.set_lifted(&"b", [&"new"])
	_cover.flush(EYE)
	check_true(_all() == before, "lifted: the lawn is whole")
	_cover.clear_lifted(&"a")
	_cover.flush(EYE)
	check_true(_all() == before, "still held by the other owner")
	_cover.clear_lifted(&"b")
	_cover.flush(EYE)
	check_true(_all() != before, "standing again")
	_end()


func test_the_path_mask_is_reversible_and_never_adds_up() -> void:
	_begin()
	_cover.flush(EYE)
	var before := _all()
	var bytes := [_canvas.get_height_bytes(), _canvas.cover.get_data(), TerrainProtection.build_mask(_canvas)]
	var line := PackedVector2Array([Vector2(2, 8), Vector2(14, 8)])
	_cover.set_paths(&"one", [{"points": line, "half_width": 0.6, "feather": 0.4}])
	_cover.flush(EYE)
	check_eq(_count_inside(_box(2.5, 7.55, 11, 0.9)), 0, "the path is bare")
	var alone := _all()
	_cover.set_paths(&"two", [{"points": line, "half_width": 0.6, "feather": 0.4}])
	_cover.flush(EYE)
	check_true(_all() == alone, "a second path in the same place changes nothing")
	_cover.clear_paths(&"one")
	_cover.clear_paths(&"two")
	_cover.set_paths(&"stones", [{"points": line, "half_width": 0.6, "feather": 0.0, "wear": 0.5}])
	_cover.flush(EYE)
	var left := _count_inside(_box(2.5, 7.55, 11, 0.9))
	check_true(left > 10, "stepping stones leave some grass: %d" % left)
	_cover.clear_paths(&"stones")
	_cover.flush(EYE)
	check_true(_all() == before, "all paths gone, all plants back")
	check_true(bytes == [_canvas.get_height_bytes(), _canvas.cover.get_data(), TerrainProtection.build_mask(_canvas)],
		"heights, paint and the brush lock never moved")
	_end()


func test_lawns_are_mown() -> void:
	_begin()
	_cover.set_lawns(&"lot", [_box(0, 0, 16, 16)])
	_cover.flush(EYE)
	var mown := _cover.get_tile_plants(Vector2i.ZERO)
	check_true(mown.has(&"turf") and not mown.has(&"grass") and not mown.has(&"tall") and not mown.has(&"shrub"), "short grass only")
	_cover.clear_lawns(&"lot")
	_cover.flush(EYE)
	check_false(_cover.get_tile_plants(Vector2i.ZERO).has(&"turf"), "wild again")
	_end()


func test_a_preview_stands_on_its_own() -> void:
	_begin()
	_registry.add(_house(&"new", Vector3(8, 0, 8)))
	_canvas.protection.update()
	var preview := GroundCover.new()
	preview.configure_preview(Rect2(0, 0, 32, 32), 1.5)
	_holder.add_child(preview)
	preview.set_process(false)
	preview.flush(Vector3(8, 4, 8))
	check_true(ServiceLocator.get_service(&"ground_cover") == _cover, "the district keeps the service")
	var plants := preview.get_tile_plants(Vector2i.ZERO)
	check_true(_points(plants).size() > 1200, "no roads or houses from the district")
	for buffer: PackedFloat32Array in plants.values():
		check_almost(buffer[7], 1.5 - CoverPlanter.SINK, 0.0001, "flat ground")
	check_true(preview.get_tile_plants(Vector2i(-1, 0)).is_empty(), "nothing outside its area")
	_end()


# --- painted plants and gardens ------------------------------------------------


func test_painted_plants_follow_construction_tile_by_tile() -> void:
	_begin()
	var color := Color(0, 0, 0, 0)
	color.a8 = TerrainBrush.Mix.WOODLAND * 32 + 31
	_canvas.cover.fill(color)
	var plants := LandscapePlants.new()
	plants.canvas = _canvas
	_canvas.protection.planting_changed.connect(plants._construction_changed)
	var keys := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-2, 1)]
	var before := {}
	for key: Vector2i in keys:
		before[key] = plants._scatter(key)
	var house := _house(&"new", Vector3(20, 0, 20))
	_registry.add(house)
	_canvas.protection.update()
	check_eq(plants._dirty.keys(), [Vector2i.ZERO], "only the tile under the house")
	var now := plants._scatter(Vector2i.ZERO)
	check_true(now != before[Vector2i.ZERO], "trees made room")
	var walls := house.get_footprint_world()
	var inside := 0
	var against := 0
	for species: String in now:
		for pose: Transform3D in now[species]:
			var p := Vector2(pose.origin.x, pose.origin.z)
			if Geometry2D.is_point_in_polygon(p, walls):
				inside += 1
			if species in LandscapePlants.TREES:
				for crown in Geometry2D.offset_polygon(walls, 1.6):
					if Geometry2D.is_point_in_polygon(p, crown):
						against += 1
	# Whatever is left stood there before, in the same place: nothing jumps aside.
	var moved := 0
	for species: String in now:
		for pose: Transform3D in now[species]:
			if not (before[Vector2i.ZERO].get(species, []) as Array).has(pose):
				moved += 1
	check_eq(moved, 0, "the other plants stay where they were")
	check_eq(inside, 0, "no plant in the house")
	check_eq(against, 0, "no trunk against the wall")
	check_true(plants._scatter(Vector2i(1, 0)) == before[Vector2i(1, 0)], "the neighbour tile is as it was")
	_registry.detach(&"new")
	_canvas.protection.update()
	check_true(plants._scatter(Vector2i.ZERO) == before[Vector2i.ZERO], "the same trees return")
	plants.free()
	_end()


func test_gardens_step_aside_for_a_draft() -> void:
	_begin(false)
	var manager := ParcelManager.new()
	var lot := ZoneParcel.new()
	lot.id = &"garden_probe"
	check_true(lot.assign_polygon(_box(80, 80, 18, 28)) and manager.add_parcel(lot), "lot")
	var gardens: Node3D = Gardens.new()
	gardens.set("manager", manager)
	_holder.add_child(gardens)
	gardens.set_process(false)
	for i in 20:
		gardens.call("_process", 0.0)
	var standing := _shown(gardens)
	check_true(standing > 5, "a garden stands: %d" % standing)
	_cover.set_clearance(&"draft", [_box(79, 79, 10, 30)])
	var during := _shown(gardens)
	check_true(during < standing and during > 0, "one half steps aside: %d of %d" % [during, standing])
	_cover.clear_clearance(&"draft")
	check_eq(_shown(gardens), standing, "and returns")
	gardens.free()
	manager.free()
	_end()


func test_garden_trees_keep_off_walls_and_the_way_in() -> void:
	_begin(false)
	var manager := ParcelManager.new()
	_street(Vector3(-190, 0, 70), Vector3(190, 0, 70))
	for i in 12:
		var lot := ZoneParcel.new()
		lot.id = StringName("crown_%d" % i)
		check_true(lot.assign_polygon(_box(-150 + i * 20, 80, 18, 28)) and manager.add_parcel(lot), "lot")
	var gardens: Node3D = Gardens.new()
	gardens.set("manager", manager)
	_holder.add_child(gardens)
	gardens.set_process(false)
	for i in 40:
		gardens.call("_process", 0.0)
	var empty := _trees_of(gardens)
	check_true(empty.size() >= 12, "empty lots have trees: %d" % empty.size())
	for i in range(0, 12, 2):
		_registry.add(_house(StringName("home_%d" % i), Vector3(-141 + i * 20, 0, 92)))
	for i in 40:
		gardens.call("_process", 0.0)
	var walls: Array[Rect2] = []
	for home in _registry.get_all():
		walls.append(ProtectionMap.bounds_of(home.get_footprint_world()))
	var over := 0
	var before_front := 0
	var lots := {}
	var now := _trees_of(gardens)
	for tree: Array in now:
		var p: Vector2 = tree[0]
		var i := floori((p.x + 150) / 20)
		if i % 2 != 0:
			check_true(empty.has(tree), "a lot without a building keeps its trees")
			continue
		lots[i] = true
		for wall in walls:
			if p.distance_to(p.clamp(wall.position, wall.end)) < tree[1]:
				over += 1
		for home in _registry.get_all():
			var wall := ProtectionMap.bounds_of(home.get_footprint_world())
			if p.y < wall.get_center().y and p.x > wall.position.x - tree[1] and p.x < wall.end.x + tree[1]:
				before_front += 1
	check_eq(over, 0, "no crown touches a wall")
	check_eq(before_front, 0, "no tree between a front and its street")
	check_true(lots.size() >= 4, "built lots still have trees: %d of 6" % lots.size())
	# The way in: the same rule for any path the lot has.
	gardens.set("_paths", [PackedVector2Array([Vector2(0, 0), Vector2(0, 10)])] as Array[PackedVector2Array])
	(gardens.get("_blocked") as Array).clear()
	(gardens.get("_fronts") as Array).clear()
	check_false(gardens.call("_crown_fits", Vector2(3, 5), 2.6), "crown above the walk")
	check_true(gardens.call("_crown_fits", Vector2(4, 5), 2.6), "clear of the walk")
	gardens.free()
	manager.free()
	_end()


func test_gardens_keep_off_a_turning_circle() -> void:
	_begin(false)
	var old_canvas := TerrainService.get_canvas()
	TerrainService.register_canvas(_canvas)
	var head := _circle_town()
	head.turnaround_m = 0.0
	var manager := ParcelManager.new()
	var rim := 10.0 + _network.get_segments()[1].get_total_width() * 0.5
	# Two lots at the dead end. The circle that comes later cuts into both.
	for i in 2:
		var lot := ZoneParcel.new()
		lot.id = StringName("circle_%d" % i)
		check_true(lot.assign_polygon(_box(22 + i * 18, rim, 18, 28)) and manager.add_parcel(lot), "lot")
	var gardens: Node3D = Gardens.new()
	gardens.set("manager", manager)
	_holder.add_child(gardens)
	gardens.set_process(false)
	var before := _pieces(gardens)
	head.turnaround_m = rim - 10.0 + 6.0
	gardens.set("_revision", [])
	var after := _pieces(gardens)
	var would := 0
	for piece: Array in before:
		would += int(_canvas.protection.is_paved(piece[1]))
	check_true(would > 0, "the old garden reached over the new paving: %d" % would)
	var on: Array = after.filter(func(piece: Array) -> bool: return _canvas.protection.is_paved(piece[1]))
	check_eq(on, [], "no piece on the paving")
	check_true(after.size() > 20, "the rest of the garden stands: %d" % after.size())
	# The way in ends at the sidewalk.
	gardens.set("_paving", _canvas.protection.paving_near(Rect2(20, 0, 40, 60)))
	var free: float = gardens.call("_free_run", Vector2(40, 40), Vector2(0, -1), 30.0)
	check_almost(free, 30.0 - head.turnaround_m, 0.06, "path stops at the rim of the circle")
	gardens.free()
	manager.free()
	TerrainService.unregister_canvas(_canvas)
	if old_canvas != null:
		TerrainService.register_canvas(old_canvas)
	_end()


## [kind, place] of everything in the gardens.
func _pieces(gardens: Node) -> Array:
	for i in 40:
		gardens.call("_process", 0.0)
	var out := []
	for batch: Dictionary in (gardens.get("_placed") as Dictionary).values():
		for pose: Transform3D in batch["transforms"]:
			out.append([batch["kind"], Vector2(pose.origin.x, pose.origin.z)])
	return out


## [place, crown radius] of every garden tree.
func _trees_of(gardens: Node) -> Array:
	var out := []
	for batch: Dictionary in (gardens.get("_placed") as Dictionary).values():
		if batch["kind"] in ["oak", "maple", "copper", "blossom", "fir"]:
			for pose: Transform3D in batch["transforms"]:
				out.append([Vector2(pose.origin.x, pose.origin.z), Gardens.crown_radius(batch["kind"]) * pose.basis.get_scale().x])
	return out


func _shown(gardens: Node) -> int:
	var count := 0
	for batch: Dictionary in (gardens.get("_placed") as Dictionary).values():
		count += int(batch["shown"])
	return count
