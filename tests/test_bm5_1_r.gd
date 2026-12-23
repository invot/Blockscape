extends "res://tests/TestCase.gd"
## BM5.1: pedestrian paths in the road graph, the ribbons other lanes read, one charge and
## one undo per stroke, and streets that are only rebuilt where something changed.

const DIRT := PathSurfaces.DIRT
const GRAVEL := PathSurfaces.GRAVEL
const BRICK := PathSurfaces.BRICK
const CONCRETE := PathSurfaces.CONCRETE
const BOARDWALK := PathSurfaces.BOARDWALK

var _network: RoadNetwork
var _ribbons: PathRibbons
var _canvas: TerrainCanvas
var _old: Dictionary = {}
var _areas: Array[Rect2] = []


## `ground` (x, z) -> height; none is a flat lawn at 0.
func _begin(ground: Callable = Callable()) -> void:
	_old = {"network": RoadService.get_network(), "district": GridManager.district_settings(), "canvas": TerrainService.get_canvas(),
		"cents": EconomyManager.get_balance_cents(), "services": {}}
	for key: StringName in [&"path_surfaces", &"buildings", &"parcels"]:
		_old["services"][key] = ServiceLocator.get_service(key)
		if _old["services"][key] != null:
			ServiceLocator.unregister(key, _old["services"][key])
	GridManager.configure_district({})
	_canvas = TerrainCanvas.new()
	_canvas.auto_flush = false
	_canvas.configure(null, false)
	_shape(ground if ground.is_valid() else func(_x: float, _z: float) -> float: return 0.0)
	TerrainService.register_canvas(_canvas)
	_network = RoadNetwork.new()
	RoadService.set_network(_network)
	_ribbons = PathRibbons.new()
	_ribbons.setup(_network)
	ServiceLocator.register(&"path_surfaces", _ribbons)
	EventBus.road_network_changed.connect(_ribbons.refresh)
	_areas.clear()
	_ribbons.surfaces_changed.connect(func(area: Rect2) -> void: _areas.append(area))
	EconomyManager.credit(100000000, "test")


func _end() -> void:
	EventBus.road_network_changed.disconnect(_ribbons.refresh)
	ServiceLocator.unregister(&"path_surfaces", _ribbons)
	_ribbons.close()
	TerrainService.unregister_canvas(_canvas)
	_canvas.free()
	if is_instance_valid(_old["canvas"]):
		TerrainService.register_canvas(_old["canvas"])
	RoadService.set_network(_old["network"] if is_instance_valid(_old["network"]) else null)
	for key: StringName in _old["services"]:
		if is_instance_valid(_old["services"][key]):
			ServiceLocator.register(key, _old["services"][key])
	GridManager.configure_district(_old["district"])
	var over: int = EconomyManager.get_balance_cents() - int(_old["cents"])
	if over > 0:
		EconomyManager.deduct(over, "test")
	elif over < 0:
		EconomyManager.credit(-over, "test")


func _shape(ground: Callable) -> void:
	var side := _canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(side * side)
	for z in side:
		for x in side:
			var at := _canvas.pixel_to_world(x, z)
			values[z * side + x] = ground.call(at.x, at.y)
	_canvas.set_height_region(Rect2i(0, 0, side, side), values)


func _plan(grips: PackedVector2Array, surface: StringName, more := {}) -> Dictionary:
	var request := {"grips": grips, "surface": surface, "width": 1.6, "curved": false}
	request.merge(more, true)
	return PathPlan.stroke(_network, request)


## Draw a path; returns the command, or null when it was refused.
func _draw(grips: PackedVector2Array, surface: StringName, more := {}) -> RoadCommand:
	var plan := _plan(grips, surface, more)
	if not plan["ok"]:
		return null
	var command := RoadCommand.new(_network, plan)
	return command if command.execute() else null


func _street(from: Vector2, to: Vector2) -> RoadSegment:
	var a := _network.add_node(Vector3(from.x, TerrainService.get_height_at(from.x, from.y), from.y))
	var b := _network.add_node(Vector3(to.x, TerrainService.get_height_at(to.x, to.y), to.y))
	return _network.add_segment(a.id, b.id, RoadProfileLibrary.new().get_profile(&"street"))


func _rows(surface := &"") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in _ribbons.get_ribbons(GridManager.get_bounds()):
		if surface.is_empty() or row["surface"] == surface:
			out.append(row)
	return out


func _line(values: Array) -> PackedVector2Array:
	return PackedVector2Array(values)


# --- ribbons -------------------------------------------------------------------


func test_every_surface_gives_one_ribbon_at_its_own_height() -> void:
	_begin()
	var z := -60.0
	for id in PathSurfaces.IDS:
		check_true(_draw(_line([Vector2(-60, z), Vector2(-40, z)]), id) != null, "%s is laid" % id)
		z += 6.0
	check_eq(_rows().size(), 7, "one row per path")
	for row in _rows():
		var points: PackedVector2Array = row["points"]
		var middle := points.size() / 2
		var offset := float(PathSurfaces.row(row["surface"])["offset_m"])
		check_almost(row["offsets"][middle], offset, 0.0005, "%s offset" % row["surface"])
		check_eq(row["half_widths"].size(), points.size(), "a width per point")
		check_eq(row["offsets"].size(), points.size(), "an offset per point")
		check_almost(row["half_widths"][middle], 0.8, 0.001, "half width")
		check_eq(row["level_y"].size(), points.size() if row["surface"] == BOARDWALK else 0, "only the deck is level")
		for i in range(1, points.size()):
			check_true(points[i].distance_to(points[i - 1]) <= 0.5001, "at most half a metre apart")
		check_true(row["closed_start"] and row["closed_end"], "both ends are free")
		check_almost(_canvas.get_height_at(points[middle].x, points[middle].y), 0.0, 0.0001, "the stored ground stays")
	_end()


func test_a_public_path_stops_at_the_sidewalk_and_ramps_to_it() -> void:
	_begin()
	_street(Vector2(-40, 0), Vector2(40, 0))
	check_true(_draw(_line([Vector2(0, 0), Vector2(0, 30)]), CONCRETE) != null, "laid from the street")
	var rows := _rows(CONCRETE)
	check_eq(rows.size(), 1, "one row")
	var points: PackedVector2Array = rows[0]["points"]
	var edge := _network.get_segments()[0].get_total_width() * 0.5
	var first := points[0].y < points[-1].y
	var near := points[0] if first else points[-1]
	check_almost(near.y, edge, 0.03, "ends at the outer edge of the sidewalk")
	var walk := _ribbons.surface_height_at(Vector2(near.x, edge - 0.1))
	check_almost(walk, 0.03 + 0.15 + 0.06, 0.001, "height of the sidewalk")
	check_almost(rows[0]["offsets"][0 if first else -1], walk, 0.001, "the slab meets it")
	var at := PathShape.lengths(points)
	for i in range(1, points.size()):
		var slope := absf(rows[0]["offsets"][i] - rows[0]["offsets"][i - 1]) / (at[i] - at[i - 1])
		check_true(slope <= 0.1255, "no steeper than 1:8")
	check_true(is_nan(_ribbons.surface_height_at(Vector2(0, 20))), "no street out there")
	check_almost(_ribbons.surface_height_at(Vector2(20, 0)), 0.09, 0.001, "asphalt")
	# Both answers are there at once.
	_canvas.relief.follow()
	check_almost(_canvas.get_surface_height_at(0, 20), 0.06, 0.002, "feet stand on the slab")
	check_almost(_canvas.get_surface_height_at(20, edge - 0.5), walk, 0.002, "and on the sidewalk")
	_end()


func test_where_paths_cross_the_weaker_one_follows_the_stronger() -> void:
	_begin()
	_draw(_line([Vector2(-10, 0), Vector2(10, 0)]), BRICK)
	_draw(_line([Vector2(0, -10), Vector2(0, 10)]), CONCRETE)
	_draw(_line([Vector2(5, -10), Vector2(5, 10)]), DIRT)
	for row in _rows():
		var points: PackedVector2Array = row["points"]
		for i in points.size():
			var on_concrete := absf(points[i].x) < 0.79
			if row["surface"] == BRICK and on_concrete:
				check_almost(row["offsets"][i], 0.06, 0.001, "brick reaches the slab")
			elif row["surface"] == DIRT and absf(points[i].y) < 0.79:
				check_almost(row["offsets"][i], 0.0, 0.001, "no dip below the brick")
			elif row["surface"] == CONCRETE:
				check_almost(row["offsets"][i], 0.06, 0.001, "the slab stays")
	_canvas.relief.follow()
	check_almost(_canvas.get_surface_height_at(0, 0), 0.06, 0.002, "top at the crossing")
	check_almost(_canvas.get_surface_height_at(5, 0), 0.04, 0.002, "brick over earth")
	_end()


func test_a_boardwalk_is_level_across_and_clear_of_a_slope() -> void:
	_begin(func(x: float, z: float) -> float: return 3.0 + clampf(0.12 * z + 0.05 * x, -2.0, 2.0))
	check_true(_draw(_line([Vector2(-10, 0), Vector2(10, 0)]), BOARDWALK, {"width": 2.0}) != null, "laid across the slope")
	var row := _rows(BOARDWALK)[0]
	var points: PackedVector2Array = row["points"]
	for i in range(8, points.size() - 8):
		var top: float = row["level_y"][i]
		for side: float in [-1.0, 0.0, 1.0]:
			var ground := _canvas.get_grade_at(points[i].x, points[i].y + side)
			check_true(top - ground >= 0.095, "clear of the ground")
		check_almost(row["offsets"][i], top - _canvas.get_grade_at(points[i].x, points[i].y), 0.001, "offset agrees")
	check_almost(row["offsets"][0], PathRibbons.DECK_END_M, 0.001, "a low step at the end")
	_end()


func test_ribbons_follow_the_change_and_nothing_else() -> void:
	_begin()
	_draw(_line([Vector2(-60, 0), Vector2(-40, 0)]), BRICK)
	_draw(_line([Vector2(40, 0), Vector2(60, 0)]), GRAVEL)
	var far := _rows(BRICK)[0]
	var before := _ribbons.get_revision()
	_areas.clear()
	var command := _draw(_line([Vector2(50, -10), Vector2(50, 10)]), CONCRETE)
	check_eq(_areas.size(), 1, "one signal per stroke")
	check_true(_areas[0].has_point(Vector2(50, 9)) and not _areas[0].has_point(Vector2(-50, 0)), "only there")
	check_true(is_same(_rows(BRICK)[0], far), "the other row is the same object")
	check_eq(_ribbons.get_revision(), before + 1, "one revision")
	command.undo()
	check_eq(_rows().size(), 2, "gone at once")
	check_eq(_rows(GRAVEL)[0]["points"].size(), 41, "the crossed path is whole again")
	_end()


# --- streets are rebuilt where something changed ---------------------------------


## name -> everything a mesh consists of, to compare two ways of building the roads.
func _picture(root: RoadRoot) -> Dictionary:
	var out := {}
	for child: MeshInstance3D in root.meshes.get_children():
		var parts := []
		for name: StringName in [&"cross_start_from_m", &"cross_end_to_m"]:
			# Never set reads as null until the shader was first used, then as its default.
			var value: Variant = child.get_instance_shader_parameter(name)
			out["%s/%s" % [child.name, name]] = -1.0 if value == null else float(value)
		for i in child.mesh.get_surface_count():
			var arrays := child.mesh.surface_get_arrays(i)
			parts.append_array([child.mesh.surface_get_name(i), arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX]])
			# The texture may start a hair elsewhere after a street was cut.
			var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2] if arrays[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
			out["%s/%d" % [child.name, i]] = uv[0].y if not uv.is_empty() else 0.0
		out[String(child.name)] = hash(parts)
	return out


func _same_as_from_scratch(root: RoadRoot, what: String) -> void:
	var kept := _picture(root)
	var aprons := root._aprons.duplicate()
	var raises := root._raises.duplicate()
	root._rebuild()
	var fresh := _picture(root)
	check_eq(kept.size(), fresh.size(), "%s: as many meshes" % what)
	for name: String in fresh:
		if fresh[name] is float:
			check_almost(kept.get(name, INF), fresh[name], RoadRefresh.UV_SLACK_M + 0.001, "%s: texture of %s" % [what, name])
		else:
			check_eq(kept.get(name), fresh[name], "%s: %s" % [what, name])
	for pair: Array in [[aprons, root._aprons, "apron"], [raises, root._raises, "raise"]]:
		check_eq(pair[0].size(), pair[1].size(), "%s: %ss" % [what, pair[2]])
		for id: StringName in pair[1]:
			check_eq(pair[0].get(id), pair[1][id], "%s: %s of %s" % [what, pair[2], id])


func test_roads_rebuilt_in_part_look_like_roads_rebuilt_whole() -> void:
	_begin(func(x: float, z: float) -> float: return 3.0 + sin(x * 0.05) + cos(z * 0.07))
	# The scene brings a service of its own.
	ServiceLocator.unregister(&"path_surfaces", _ribbons)
	EventBus.road_network_changed.disconnect(_ribbons.refresh)
	var root: RoadRoot = load("res://systems/roads/RoadRoot.tscn").instantiate()
	get_tree_root().add_child(root)
	var kept := [_network, _ribbons]
	_network = root.network
	_street(Vector2(-90, 0), Vector2(90, 0))
	var long := _network.get_segments()[0].id
	_same_as_from_scratch(root, "one street")
	_network.split_segment(long, Vector2(0, 0))
	var middle := _network.find_node_within(Vector2.ZERO, 1.0)
	var south := _network.add_node(Vector3(0, 3, 80))
	_network.add_segment(middle.id, south.id, RoadProfileLibrary.new().get_profile(&"street"))
	_same_as_from_scratch(root, "a junction")
	var a := _network.add_node(Vector3(-60, 3, -60))
	var b := _network.add_node(Vector3(-60, 3, -20))
	var far := _network.add_segment(a.id, b.id, RoadProfileLibrary.new().get_profile(&"street"))
	_same_as_from_scratch(root, "a street of its own")
	check_true(root._refresh.last_segments > 0, "built something")

	# The ground beside a street, then the ground below it.
	var before := _picture(root)
	root._on_terrain_edited(Rect2(-40, 14, 10, 10))
	root._rebuild_deferred()
	check_eq(root._refresh.last_segments + root._refresh.last_nodes, 0, "nothing to do beside a street")
	check_eq(_picture(root), before, "nothing changed")
	_shape(func(x: float, z: float) -> float: return 3.0 + sin(x * 0.05) + cos(z * 0.07) + 1.5 * exp(-Vector2(x + 60, z + 40).length_squared() / 60.0))
	root._on_terrain_edited(Rect2(-80, -60, 40, 40))
	root._rebuild_deferred()
	check_true(root._refresh.last_segments >= 1 and root._refresh.last_segments < _network.get_segment_count(), "only the street on the mound")
	_same_as_from_scratch(root, "a mound")

	# A path to the street leaves the other streets alone.
	var plan := PathPlan.stroke(_network, {"grips": _line([Vector2(40, 0), Vector2(40, 40)]), "surface": BRICK, "width": 1.6, "curved": false})
	check_true(plan["ok"], str(plan["reason"]))
	var command := RoadCommand.new(_network, plan)
	var alone: Node = root._segment_instances[far.id]
	check_true(command.execute(), "laid")
	check_true(is_same(root._segment_instances[far.id], alone), "a street elsewhere keeps its mesh")
	_same_as_from_scratch(root, "a path")
	root._paths.finish()
	check_eq(root._paths.get_child_count(), 1, "one path node")
	command.undo()
	_same_as_from_scratch(root, "undo")
	check_eq(root._paths.get_child_count(), 0, "no path node")
	_network.remove_segment(far.id, true)
	_same_as_from_scratch(root, "removal")
	root.free()
	_network = kept[0]
	_ribbons = kept[1]
	RoadService.set_network(_network)
	ServiceLocator.register(&"path_surfaces", _ribbons)
	EventBus.road_network_changed.connect(_ribbons.refresh)
	_end()


# --- the graph, money and undo -----------------------------------------------------


func _wave(count: int, reach := 1.5) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in count:
		out.append(Vector2(i * 5.0 - 20.0, reach if i % 2 else -reach))
	return out


func test_one_stroke_is_one_charge_and_one_undo() -> void:
	_begin()
	_street(Vector2(-60, -30), Vector2(60, -30))
	_draw(_line([Vector2(-20, 0), Vector2(20, 0)]), GRAVEL)
	var state := _network.capture_state()
	var cents := EconomyManager.get_balance_cents()
	var plan := _plan(_line([Vector2(0, -30), Vector2(3, 5), Vector2(0, 30)]), BRICK, {"curved": true})
	check_true(plan["ok"], str(plan["reason"]))
	var command := RoadCommand.new(_network, plan)
	check_true(command.execute(), "laid across a path and into a street")
	check_eq(EconomyManager.get_balance_cents(), cents - int(plan["charge_cents"]), "the quote is the charge")
	check_true(int(plan["charge_cents"]) > 0, "it costs something")
	var after := _network.capture_state()
	var path_id: StringName = _rows(BRICK)[0]["path_id"]
	check_eq(PathPlan.pieces_of(_network, path_id).size(), 2, "two pieces, one path id")
	for segment in _network.get_segments():
		for id: StringName in [segment.start_node_id, segment.end_node_id]:
			var node := _network.get_road_node(id)
			check_true(node != null and node.segment_ids.has(segment.id), "every end is a node that knows it")
	check_true(command.undo(), "undone")
	check_eq(canonical_value(_network.capture_state()), canonical_value(state), "the graph is back")
	check_eq(EconomyManager.get_balance_cents(), cents, "the money is back")
	check_true(command.execute(), "again")
	check_eq(canonical_value(_network.capture_state()), canonical_value(after), "redo gives the same ids")
	_end()


func test_a_redo_without_money_is_refused() -> void:
	_begin()
	var command := _draw(_line([Vector2(0, 0), Vector2(20, 0)]), CONCRETE)
	command.undo()
	var state := _network.capture_state()
	var cents := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(5)
	check_false(command.execute(), "refused")
	check_eq(EconomyManager.get_balance_cents(), 5, "nothing taken")
	check_eq(canonical_value(_network.capture_state()), canonical_value(state), "nothing built")
	EconomyManager.set_balance_cents(cents)
	check_true(command.execute(), "with money it works")
	_end()


func test_a_late_failure_gives_its_ids_back() -> void:
	_begin()
	_draw(_line([Vector2(-20, 0), Vector2(20, 0)]), GRAVEL)
	var plan := _plan(_line([Vector2(0, -10), Vector2(0, 10)]), BRICK)
	(plan["stops"] as Array)[-1] = {"node": &"node_that_is_gone", "d": 20.0}
	var state := _network.capture_state()
	var ids := Ids.snapshot()
	var cents := EconomyManager.get_balance_cents()
	check_false(RoadCommand.new(_network, plan).execute(), "refused half way")
	check_eq(Ids.snapshot(), ids, "no id is used up")
	check_eq(canonical_value(_network.capture_state()), canonical_value(state), "the graph is back")
	check_eq(EconomyManager.get_balance_cents(), cents, "nothing charged")
	_end()


func test_another_surface_keeps_every_point() -> void:
	_begin()
	_draw(_wave(8), DIRT, {"curved": true, "widths": PackedFloat32Array([1.0, 2.0, 1.0, 3.0, 1.0, 1.0, 2.0, 1.0])})
	_draw(_line([Vector2(0, -10), Vector2(0, 10)]), GRAVEL)
	var path_id: StringName = _rows(DIRT)[0]["path_id"]
	var before := PathPlan.pieces_of(_network, path_id)
	check_eq(before.size(), 2, "cut by the other path")
	var shape := before.map(func(piece: RoadSegment) -> Array: return [piece.id, piece.control_points, piece.widths, piece.handles, piece.start_node_id, piece.end_node_id])
	for id in PathSurfaces.IDS:
		var plan := PathPlan.replace(_network, path_id, id, &"")
		if id == DIRT:
			check_false(plan["ok"], "nothing to do")
			continue
		check_true(RoadCommand.new(_network, plan).execute(), "now %s" % id)
		var now := PathPlan.pieces_of(_network, path_id)
		check_eq(now.map(func(piece: RoadSegment) -> Array: return [piece.id, piece.control_points, piece.widths, piece.handles, piece.start_node_id, piece.end_node_id]), shape, "same line")
		check_true(now.all(func(piece: RoadSegment) -> bool: return piece.profile.surface == id), "every piece")
	for x in range(-10, 11):
		check_almost(_canvas.get_height_at(x, 0.0), 0.0, 0.0001, "the ground never moved")
	_end()


func test_acute_turns_and_widths_give_a_clean_line() -> void:
	_begin()
	var grips := _line([Vector2(0, 0), Vector2(20, 0), Vector2(2, 4), Vector2(20, 9)])
	for curved: bool in [true, false]:
		var built := PathShape.build(grips, PackedFloat32Array([0.6, 3.0, 1.0, 6.0]), curved)
		var points: PackedVector2Array = built["points"]
		var handles: PackedInt32Array = built["handles"]
		for i in grips.size():
			check_eq(points[handles[i]], grips[i], "through every point")
		check_true(StreetZones.bounds(grips).grow(3.0).encloses(StreetZones.bounds(points)), "no overshoot")
		for i in range(1, points.size()):
			check_true(points[i].distance_to(points[i - 1]) > 0.001, "no doubled point")
		var widths: PackedFloat32Array = built["widths"]
		for width in widths:
			check_true(width >= 0.6 - 0.001 and width <= 6.001, "between the widths set")
	check_true(_draw(grips, BRICK, {"curved": true, "widths": PackedFloat32Array([0.6, 3.0, 1.0, 6.0])}) != null, "and it can be built")
	check_almost(_rows(BRICK)[0]["half_widths"][-1], 3.0, 0.001, "the width set at the end")
	_end()


func test_points_can_be_moved_and_a_crossing_keeps_the_shape() -> void:
	_begin()
	_draw(_wave(6), BRICK, {"curved": true})
	var piece := _network.get_segments()[0]
	var id := piece.id
	var grips := PackedVector2Array()
	for index in PathShape.handles_of(piece):
		grips.append(Vector2(piece.control_points[index].x, piece.control_points[index].z))
	check_eq(grips, _wave(6), "the points the player set")
	grips[2] += Vector2(0, 4)
	var plan := _plan(grips, BRICK, {"curved": true, "piece": id})
	check_true(plan["ok"], str(plan["reason"]))
	var command := RoadCommand.new(_network, plan)
	check_true(command.execute(), "moved")
	check_true(_network.get_segment(id) != null, "it keeps its id")
	check_eq(_network.get_segment_count(), 1, "still one piece")
	var line := PathShape.flat(_network.get_segment(id).control_points)
	_draw(_line([Vector2(2, -12), Vector2(2, 12)]), GRAVEL)
	var path_id: StringName = _rows(BRICK)[0]["path_id"]
	for part in PathPlan.pieces_of(_network, path_id):
		for point in PathShape.flat(part.control_points):
			check_true(float(PathShape.nearest(line, point)["distance"]) < 0.002, "the crossing left the course alone")
	_end()


# --- old paths and saves --------------------------------------------------------------


func test_an_old_path_keeps_its_look_price_and_save() -> void:
	_begin()
	var profile := RoadProfileLibrary.new().get_profile(&"walkway")
	var cents := profile.cost_per_meter_cents
	check_false(profile.to_dict().has("surface") or profile.to_dict().has("edge"), "nothing new is saved")
	var again := RoadProfile.from_dict(profile.to_dict())
	again.recompute_cost()
	check_eq(again.cost_per_meter_cents, cents, "the old price")
	check_eq(again.surface, &"", "no surface")
	var a := _network.add_node(Vector3(-10, 0, 0))
	var b := _network.add_node(Vector3(10, 0, 0))
	var old := _network.add_segment(a.id, b.id, profile)
	check_eq(old.path_id, old.id, "its path id is its segment id")
	var state := _network.capture_state()
	check_eq((state["segments"][0] as Dictionary).keys(), ["id", "a", "b", "curve", "points", "profile", "markings", "speed"], "the old keys only")
	_network.apply_state(state)
	var row := _rows()[0]
	check_eq(row["surface"], &"", "a legacy row")
	check_almost(row["level_y"][5], 0.03 + 0.15 + 0.06, 0.001, "at the height it is drawn")
	_end()


func test_what_a_save_brings_never_breaks_a_load() -> void:
	_begin()
	_draw(_wave(5), BOARDWALK, {"curved": true, "widths": PackedFloat32Array([1, 2, 1, 2, 1])})
	var state := _network.capture_state()
	_network.apply_state(state.duplicate(true))
	check_eq(canonical_value(_network.capture_state()), canonical_value(state), "saved and loaded alike")
	var strange := state.duplicate(true)
	strange["segments"][0]["profile"]["surface"] = "lava"
	_network.apply_state(strange)
	check_eq(_network.get_segments()[0].profile.surface, &"lava", "an unknown surface is kept")
	check_eq(_rows()[0]["surface"], &"", "and shown as an old path")
	strange["segments"][0]["profile"] = {}
	_network.apply_state(strange)
	check_eq(_network.get_segment_count(), 1, "a piece without a profile loads")
	check_eq(_rows().size(), 0, "and shows nothing")
	_end()


# --- lots, doors, driveways --------------------------------------------------------------


func _with_lots(rects: Array[Rect2]) -> ParcelManager:
	var parcels := ParcelManager.new()
	get_tree_root().add_child(parcels)
	for i in rects.size():
		var lot := ZoneParcel.new()
		lot.id = StringName("parcel_t%d" % i)
		var box := rects[i]
		lot.assign_polygon(_line([box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]), 0.0)
		check_true(parcels.add_parcel(lot), "a lot")
	return parcels


## A house of 8 x 8 m with a door in the middle of its south side (towards -z).
func _with_house(at: Vector2) -> BuildingRegistry:
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var floor_one := FloorData.new()
	var corners := [Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4)]
	for i in 4:
		var wall := WallSegment.new()
		wall.start_pt = corners[i]
		wall.end_pt = corners[(i + 1) % 4]
		if i == 0:
			wall.openings.append({"kind": "door", "t": 0.5, "width": 1.0, "height": 2.1, "sill": 0.0})
		floor_one.walls.append(wall)
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"bp_bm51"
	blueprint.floors.append(floor_one)
	var home := BuildingInstance.new()
	home.id = &"bld_bm51"
	home.blueprint = blueprint
	home.blueprint_id = blueprint.id
	home.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, 0, at.y))
	check_true(registry.add(home), "a house")
	return registry


func test_a_path_on_a_lot_is_private_and_no_frontage() -> void:
	_begin()
	_street(Vector2(-60, 0), Vector2(60, 0))
	var street := _network.get_segments()[0].id
	var parcels := _with_lots([Rect2(-10, 10, 20, 30), Rect2(10, 10, 20, 30)])
	var command := _draw(_line([Vector2(0, 0), Vector2(0, 20)]), BRICK)
	check_true(command != null, "from the street to the lot")
	var path: RoadSegment = null
	for segment in _network.get_segments():
		if segment.profile.is_path():
			path = segment
	check_eq(path.lot_id, &"parcel_t0", "private to its lot")
	check_true(_network.get_segment(street) != null, "the street is not split")
	check_eq(_network.query_edges_in_rect(Rect2(-5, 12, 10, 5)).size(), 0, "no frontage")
	check_eq(_network.nearest_segment(Vector2(0, 15), 5.0).get("segment_id", &""), path.id, "but it can be found")
	check_almost(_rows(BRICK)[0]["offsets"][0], _ribbons.surface_height_at(Vector2(0, _network.get_segment(street).get_total_width() * 0.5 - 0.1)), 0.002, "level with the sidewalk")
	for plan: Dictionary in [_plan(_line([Vector2(-5, 20), Vector2(15, 20)]), BRICK), _plan(_line([Vector2(-5, 5.5), Vector2(-5, 45)]), BRICK)]:
		check_false(plan["ok"], "two lots, or right through one")
		check_true(str(plan["reason"]).ends_with(".") and str(plan["reason"]).contains("lot"), "said in a sentence: %s" % plan["reason"])
	parcels.free()
	_end()


func test_a_path_leads_to_a_door_and_stops_at_a_wall() -> void:
	_begin()
	var parcels := _with_lots([Rect2(-20, 0, 40, 40)])
	var registry := _with_house(Vector2(0, 20))
	var doors := PathDoors.near(Vector2(0, 15), 2.0)
	check_eq(doors.size(), 1, "one door")
	check_almost((doors[0]["at"] as Vector2).distance_to(Vector2(0, 16)), 0.0, 0.01, "where it is drawn")
	check_true((doors[0]["normal"] as Vector2).dot(Vector2(0, -1)) > 0.99, "looking out")
	check_false(PathDoors.is_reached(doors[0]["at"]), "no path yet")
	check_true(_draw(_line([Vector2(0, 5), Vector2(0, 17)]), BRICK) != null, "up to the wall")
	check_true(PathDoors.is_reached(doors[0]["at"]), "now one leads there")
	check_almost(_rows(BRICK)[0]["points"][-1].y, 16.0, 0.03, "it stops at the wall")
	check_false(_plan(_line([Vector2(-10, 20), Vector2(10, 20)]), BRICK)["ok"], "never through a house")
	# A house built over a path covers it and gives it back.
	_draw(_line([Vector2(-15, 32), Vector2(15, 32)]), CONCRETE)
	check_eq(_rows(CONCRETE).size(), 1, "whole")
	var home: BuildingInstance = registry.get_all()[0]
	registry.remove(home.id)
	home.transform.origin.z = 32.0
	registry.add(home)
	EventBus.building_placed.emit(home.id)
	check_eq(_rows(CONCRETE).size(), 2, "left out below the house")
	check_eq(_network.get_segment_count(), 2, "still in the graph")
	registry.remove(home.id)
	EventBus.building_removed.emit(home.id)
	check_eq(_rows(CONCRETE).size(), 1, "whole again")
	registry.shutdown()
	registry.free()
	parcels.free()
	_end()


func test_a_driveway_keeps_its_curb_when_a_path_cuts_the_street() -> void:
	_begin()
	var street := _street(Vector2(-60, 0), Vector2(60, 0))
	var made := RoadService.prepare_driveway_connection({"point": Vector2(20, street.get_total_width() * 0.5), "segment_id": street.id, "side": 1, "width_m": 3.0})
	check_true(made["ok"], str(made["reason"]))
	check_true(RoadService.apply_curb_plan(made["plan"])["ok"], "a driveway")
	var before := RoadService.get_curb_plans()
	check_false(_plan(_line([Vector2(20, 0), Vector2(20, 30)]), BRICK)["ok"], "not in the driveway itself")
	var command := _draw(_line([Vector2(-20, 0), Vector2(-20, 30)]), BRICK)
	check_true(command != null, "a path elsewhere on that street")
	check_eq(RoadService.get_curb_plan_count(), 1, "the driveway is still there")
	var plan := RoadService.get_curb_plans()[0]
	var host := _network.get_segment(StringName(str(plan["segment_id"])))
	check_true(host != null, "on a street that exists")
	if host != null:
		var middle := StreetZones.bounds(DrivewayCurbPlan.apron_polygon(host, plan)).get_center()
		check_almost(middle.x, 20.0, 0.05, "in the same place")
	command.undo()
	check_eq(canonical_value(RoadService.get_curb_plans()), canonical_value(before), "undo gives back the same plan")
	command.execute()
	check_eq(RoadService.get_curb_plan_count(), 1, "and redo keeps it")
	RoadService.clear_curb_plans()
	_end()


# --- the tool ------------------------------------------------------------------------------


var _tool: PathTool


func _take_tool() -> void:
	CommandStack.clear()
	_tool = PathTool.new()
	get_tree_root().add_child(_tool)
	_tool.setup(_network, null)


func _drop_tool() -> void:
	ToolService.deactivate()
	_tool.free()
	CommandStack.clear()


func _press(at: Vector2, down: bool, more := {}) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.double_click = more.get("double", false)
	event.shift_pressed = more.get("shift", false)
	_tool.handle_pointer(event, {"hit": true, "position": Vector3(at.x, 0, at.y)})


func _move(at: Vector2, shift := false) -> void:
	var event := InputEventMouseMotion.new()
	event.shift_pressed = shift
	_tool.handle_pointer(event, {"hit": true, "position": Vector3(at.x, 0, at.y)})


func _drag(points: PackedVector2Array, shift := false) -> void:
	_press(points[0], true, {"shift": shift})
	for i in range(1, points.size()):
		for k in 8:
			_move(points[i - 1].lerp(points[i], (k + 1) / 8.0), shift)
	_press(points[-1], false, {"shift": shift})


func test_the_tool_draws_edits_replaces_and_erases() -> void:
	_begin()
	_take_tool()
	check_false(_tool.handle_action(&"path_bridge"), "the footbridge stays with the road tool")
	check_true(_tool.handle_action(&"path_pick:gravel"), "picked")
	check_true(is_same(ToolService.get_active_tool(), _tool), "armed")
	check_eq(_tool.get_status()["surface"], GRAVEL, "gravel")
	check_almost(_tool.get_status()["width_m"], 1.4, 0.001, "at its usual width")

	# One drag is one path and one step.
	_press(Vector2(-10, 0), true)
	_move(Vector2(-5, 1))
	_move(Vector2(0, 0))
	_move(Vector2(10, 0))
	var status := _tool.get_status()
	check_true(float(status["length_m"]) > 19.0 and str(status["reason"]).is_empty(), "the readout is fresh")
	var quote: Dictionary = _tool.get_cost_preview()
	check_true(quote["valid"] and quote["total_cents"] < 0, "with a price")
	check_eq(_network.get_segment_count(), 0, "nothing built yet")
	var cents := EconomyManager.get_balance_cents()
	_press(Vector2(10, 0), false)
	check_eq(_network.get_segment_count(), 1, "built on release")
	check_eq(EconomyManager.get_balance_cents() - cents, quote["total_cents"], "at the price shown")
	check_false(_tool.is_armed(), "ready for the next")

	# Clicks set corners; a double-click ends the line.
	_tool.set_option(&"shape", 1)
	for at: Vector2 in [Vector2(0, 20), Vector2(10, 20), Vector2(10, 30)]:
		_press(at, true)
		_press(at, false)
	check_true(_tool.is_armed(), "open line")
	_press(Vector2(10, 30), true, {"double": true})
	_press(Vector2(10, 30), false)
	check_eq(_network.get_segment_count(), 2, "one more path")
	check_eq(PathShape.handles_of(_network.get_segments()[1]).size(), 3, "three points")

	# Edit: move a corner, then widen it with the slider, each one step.
	_tool.handle_action(&"path_edit")
	_press(Vector2(5, 20), true)
	_press(Vector2(5, 20), false)
	check_eq(_tool.get_status()["points"], 3, "its points")
	var piece := _network.get_segments()[1].id
	_drag(_line([Vector2(10, 20), Vector2(14, 18)]))
	var moved := _network.get_segment(piece)
	check_true(moved != null and PathShape.flat(moved.control_points).has(Vector2(14, 18)), "the corner moved")
	check_eq(_tool.get_status()["point"], 1, "and stays selected")
	_tool.set_option(&"width", 2.6)
	_tool.set_option(&"width", 3.0)
	_tool._process(1.0)
	check_almost(PathShape.widths_of(_network.get_segment(piece))[PathShape.handles_of(_network.get_segment(piece))[1]], 3.0, 0.001, "wider there")
	check_true(CommandStack.undo(), "one undo")
	check_almost(_tool.get_status()["width_m"], 1.4, 0.001, "the slider was one step")
	CommandStack.undo()
	check_true(PathShape.flat(_network.get_segment(piece).control_points).has(Vector2(10, 20)), "and the drag one")
	# Esc gives the held point back.
	_press(Vector2(10, 20), true)
	_move(Vector2(16, 16))
	_tool.cancel()
	check_true(PathShape.flat(_network.get_segment(piece).control_points).has(Vector2(10, 20)), "nothing changed")

	_tool.handle_action(&"path_replace")
	_tool.set_option(&"surface", BRICK)
	_press(Vector2(5, 20), true)
	_press(Vector2(5, 20), false)
	check_eq(_network.get_segment(piece).profile.surface, BRICK, "replaced")
	_tool.handle_action(&"path_erase")
	_press(Vector2(5, 20), true)
	_press(Vector2(5, 20), false)
	check_true(_network.get_segment(piece) == null, "erased")
	check_true(CommandStack.undo(), "undo")
	check_eq(_network.get_segment(piece).profile.surface, BRICK, "back")
	_drop_tool()
	_end()


func test_the_price_shown_is_the_price_charged() -> void:
	_begin()
	_take_tool()
	_tool.handle_action(&"path_pick:brick")
	var row := 0
	for shape: int in [0, 1]:
		_tool.set_option(&"shape", shape)
		for shift: bool in [false, true]:
			row += 1
			var z := row * 12.0 - 40.0
			_press(Vector2(-14.3, z + 0.4), true, {"shift": shift})
			for at: Vector2 in [Vector2(-9, z + 2), Vector2(0, z - 1.3), Vector2(8.2, z + 0.7), Vector2(13.63, z + 0.37)]:
				_move(at, shift)
			var quote := _tool.get_cost_preview()
			var cents := EconomyManager.get_balance_cents()
			_press(Vector2(13.63, z + 0.37), false, {"shift": shift})
			check_eq(_network.get_segment_count(), row, "built")
			check_eq(EconomyManager.get_balance_cents() - cents, quote["total_cents"], "shape %d, shift %s" % [shape, shift])
	_drop_tool()
	_end()


func test_the_tool_says_why_and_charges_nothing() -> void:
	_begin()
	_take_tool()
	var said: Array[String] = []
	var hear := func(notice: Dictionary) -> void: said.append(str(notice["text"]))
	EventBus.notice_posted.connect(hear)
	_tool.handle_action(&"path_pick:concrete")
	var cents := EconomyManager.get_balance_cents()
	_drag(_line([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(2, 10), Vector2(2, -8)]))
	check_eq(_network.get_segment_count(), 0, "a line across itself")
	check_eq(said.size(), 1, "one notice")
	check_eq(EconomyManager.get_balance_cents(), cents, "nothing charged")
	EconomyManager.set_balance_cents(10)
	_press(Vector2(0, 0), true)
	_move(Vector2(20, 0))
	check_true(str(_tool.get_status()["reason"]).begins_with("Not enough money"), "said before the release")
	var quote := _tool.get_cost_preview()
	check_false(quote["valid"] or quote["affordable"], "the bar shows the reason of a quote that is not valid")
	check_true(int(quote["total_cents"]) < -10, "and still the price")
	_press(Vector2(20, 0), false)
	check_eq(_network.get_segment_count(), 0, "not built")
	EconomyManager.set_balance_cents(cents)
	EventBus.notice_posted.disconnect(hear)
	_drop_tool()
	_end()


# --- the community fill follows the ground ---------------------------------------------


func _overlay(parcels: ParcelManager, draft := PackedVector2Array()) -> CommunityOverlay:
	var out := CommunityOverlay.new()
	out.manager = parcels
	get_tree_root().add_child(out)
	if not draft.is_empty():
		out.set_draft(draft, true)
	out._process(0.0)
	return out


## Everything an overlay has sent to the graphics card, fills and lines.
func _drawn(overlay: CommunityOverlay) -> Array:
	var out := []
	for fill in overlay._fills:
		for key: Vector2i in fill["tiles"]:
			var mesh: ArrayMesh = fill["tiles"][key]["mesh"]
			var arrays := mesh.surface_get_arrays(0)
			out.append([fill["polygon"], key, arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_COLOR]])
	if overlay._mesh.mesh.get_surface_count() > 0:
		out.append(overlay._mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	return out


## Raise the ground in a rect and tell the overlay as EventBus would. Returns the rect.
func _raise(overlay: CommunityOverlay, area: Rect2, by: float) -> void:
	var z := area.position.y
	while z <= area.end.y:
		var x := area.position.x
		while x <= area.end.x:
			_canvas.set_height_at(x, z, _canvas.get_height_at(x, z) + by * (1.0 + 0.3 * sin(x + z)))
			x += 0.5
		z += 0.5
	overlay._on_terrain_edited(area)
	overlay._process(0.0)


func _same_as_full(overlay: CommunityOverlay, parcels: ParcelManager, draft: PackedVector2Array, what: String) -> void:
	var full := _overlay(parcels, draft)
	check_true(_drawn(overlay) == _drawn(full), "partial equals full: %s" % what)
	full.free()


func test_the_community_fill_follows_the_ground_piece_by_piece() -> void:
	var mode := GameState.mode
	_begin(func(x: float, z: float) -> float: return 1.5 + sin(x * 0.11) + cos(z * 0.07))
	GameState.mode = GameState.Mode.BUILD
	var parcels := ParcelManager.new()
	get_tree_root().add_child(parcels)
	# Two side by side on a slanted border, and a draft over both.
	var left := parcels.add_community(_line([Vector2(-80, -40), Vector2(0.3, -40), Vector2(7.7, 41), Vector2(-83, 37)]))
	parcels.add_community(_line([Vector2(0.3, -40), Vector2(70, -44), Vector2(75, 40), Vector2(7.7, 41)]))
	check_eq(parcels.get_community_count(), 2, "two communities")
	var draft := _line([Vector2(-20, -60), Vector2(22, -61), Vector2(18, -20), Vector2(-21, -22)])
	var overlay := _overlay(parcels, draft)
	check_eq(overlay._fills.size(), 3, "three fills")
	var start := _drawn(overlay)

	var sent := [0]
	for fill in overlay._fills:
		for tile: Dictionary in fill["tiles"].values():
			(tile["mesh"] as ArrayMesh).changed.connect(func() -> void: sent[0] += 1)
	_raise(overlay, Rect2(-150, -150, 20, 20), 2.0)
	check_eq(sent[0], 0, "an edit outside sends nothing")
	check_false(overlay.is_processing() and not overlay._edited.is_empty(), "and waits for nothing")
	_same_as_full(overlay, parcels, draft, "edit outside")
	var before := _heights()
	for spot: Array in [[Rect2(-50, 0, 9, 7), "inside one"], [Rect2(-4, -30, 14, 12), "both and the draft"], [Rect2(60, 30, 40, 40), "a corner"], [Rect2(0.3, -5.2, 0.4, 0.4), "smaller than a quad"]]:
		_raise(overlay, spot[0], 0.8)
		_same_as_full(overlay, parcels, draft, spot[1])
	check_true(sent[0] > 0, "the tiles there were sent")
	check_false(_drawn(overlay) == start, "the picture did change")

	# Undo puts the old heights back and announces the same places, here in one frame.
	_put_heights(before)
	for area: Rect2 in [Rect2(-50, 0, 9, 7), Rect2(-4, -30, 14, 12), Rect2(60, 30, 40, 40), Rect2(0.3, -5.2, 0.4, 0.4)]:
		overlay._on_terrain_edited(area)
	overlay._process(0.0)
	check_true(_drawn(overlay) == start, "undo gives the first picture")

	# A new boundary, then an edit where only the new one reaches; both also in one frame.
	parcels.remove_community(left)
	parcels.add_community(_line([Vector2(-80, 45), Vector2(60, 45), Vector2(55, 90), Vector2(-83, 88)]))
	_raise(overlay, Rect2(-40, 70, 10, 10), 1.0)
	_same_as_full(overlay, parcels, draft, "boundary and ground in one frame")
	_raise(overlay, Rect2(-10, 80, 12, 14), -0.6)
	_same_as_full(overlay, parcels, draft, "inside the new boundary")
	overlay.set_draft(PackedVector2Array(), false)
	_raise(overlay, Rect2(-10, -58, 12, 14), -0.6)
	_same_as_full(overlay, parcels, PackedVector2Array(), "no draft")
	overlay.free()
	parcels.free()
	GameState.mode = mode
	_end()


func _heights() -> PackedFloat32Array:
	var size := _canvas.get_resolution()
	return _canvas.get_height_region(Rect2i(0, 0, size, size))


func _put_heights(values: PackedFloat32Array) -> void:
	var size := _canvas.get_resolution()
	_canvas.set_height_region(Rect2i(0, 0, size, size), values)


func test_the_garden_leaves_a_door_to_the_players_path() -> void:
	_begin()
	_street(Vector2(-60, 0), Vector2(60, 0))
	var parcels := _with_lots([Rect2(-15, 8, 30, 32)])
	var registry := _with_house(Vector2(0, 28))
	var garden: Node3D = preload("res://systems/zoning/LotGardens.gd").new()
	garden.manager = parcels
	garden._registry = registry
	garden._layout(parcels.get_parcels()[0])
	check_eq(garden._paths.size(), 1, "the garden's own way to the door")
	var front: Vector2 = garden._front
	_draw(_line([Vector2(-12, 10), Vector2(-12, 36)]), GRAVEL)
	garden._layout(parcels.get_parcels()[0])
	check_eq(garden._paths.size(), 1, "a path elsewhere on the lot changes nothing")
	check_eq(garden._front, front, "nor which way the house looks")
	check_false(garden._on_land(Vector2(-12, 20), 0.2), "nothing is planted on it")
	check_true(garden._on_land(Vector2(-9, 20), 0.2), "but beside it")
	_draw(_line([Vector2(0, 0), Vector2(0, 24)]), BRICK)
	garden._batches.clear()
	garden._layout(parcels.get_parcels()[0])
	check_eq(garden._paths.size(), 0, "the player's path is the way in")
	check_false(garden._batches.keys().any(func(key: String) -> bool: return key.ends_with("/path")), "no stones under it")
	check_eq(garden._front, front, "the front stays the front")
	garden.free()
	registry.shutdown()
	registry.free()
	parcels.free()
	_end()


func test_people_walk_at_the_height_that_is_drawn() -> void:
	_begin(func(x: float, _z: float) -> float: return 1.0 + x * 0.02)
	_draw(_line([Vector2(-20, 0), Vector2(20, 0)]), BRICK)
	var graph := SidewalkGraph.new()
	graph.build(_network.get_nodes(), _network.get_segments())
	check_true(graph.get_point_count() > 2, "the path is walkable")
	for id in graph.get_node_ids():
		var at := graph.get_node_position(id)
		check_almost(at.y, TerrainService.get_surface_height_at(at.x, at.z), 0.001, "no curb below the feet")
	_end()


func test_a_street_is_found_near_a_point_as_along_its_whole_length() -> void:
	_begin(func(x: float, z: float) -> float: return 2.0 + sin(x * 0.05) + cos(z * 0.07))
	var street := RoadProfileLibrary.new().get_profile(&"street")
	var a := _network.add_node(Vector3(-90, 2, -30))
	var b := _network.add_node(Vector3(80, 2, 50))
	# A bend that comes back near itself.
	_network.add_segment(a.id, b.id, street, PackedVector3Array([a.position, Vector3(40, 2, -60), Vector3(70, 2, -10), Vector3(-10, 2, 10), b.position]))
	_street(Vector2(-100, 70), Vector2(100, 71))
	var heights := StreetHeights.new(_network)
	var on := 0
	var wrong := 0
	for segment in _network.get_segments():
		var row := heights._segment(segment.id)
		for z in range(-90, 95, 1):
			for x in range(-105, 105, 2):
				var point := Vector2(x + 0.31, z + 0.17)
				var place := PathShape.nearest(row["line"], point)
				var found := StreetHeights._nearest(row, point)
				if float(place["distance"]) <= float(row["half"]) + 0.001:
					on += 1
					wrong += 1 if found != int(place["index"]) else 0
				else:
					wrong += 1 if found != -1 else 0
	check_true(on > 1000, "many points on streets: %d" % on)
	check_eq(wrong, 0, "the same piece everywhere")
	_end()


# --- what is worked out bit by bit equals a district just loaded ---------------------------


func test_a_street_is_crossed_between_its_sidewalks() -> void:
	_begin()
	for kind: StringName in [&"street", &"alley"]:
		var a := _network.add_node(Vector3(0, 0, -60))
		var b := _network.add_node(Vector3(0, 0, 60))
		var street := _network.add_segment(a.id, b.id, RoadProfileLibrary.new().get_profile(kind))
		var half := street.get_total_width() * 0.5
		for start: float in [half + 5.0, half + 0.6, half - 0.5, half - 1.2, half - 2.5, 1.2, 0.5]:
			for slant: float in [0.0, 0.5, 3.0]:
				for end: float in [half + 6.0, half - 0.4]:
					var what := "%s from %.1f to %.1f m, slant %.1f" % [kind, start, end, slant]
					var plan := _plan(_line([Vector2(-start, 0), Vector2(end, slant)]), BRICK)
					if start < half and end < half:
						# From sidewalk to sidewalk only: nothing of it would be seen (BM6.2).
						check_eq(plan["reason"], "Draw the path beside the street, not on it.", what)
						continue
					check_true(plan["ok"], "%s: %s" % [what, plan["reason"]])
					var command := RoadCommand.new(_network, plan)
					check_true(command.execute(), "%s: built as shown" % what)
					var streets := _network.get_segments().filter(func(s: RoadSegment) -> bool: return not s.profile.is_path())
					check_eq(streets.size(), 2, "%s: the street is cut once" % what)
					for row in _rows(BRICK):
						for point: Vector2 in row["points"]:
							check_true(absf(point.x) > half - 0.03, "%s: nothing on the street" % what)
					command.undo()
		_network.remove_segment(street.id, true)
	# Out and back over one place: said at once, not on release.
	_street(Vector2(0, -60), Vector2(0, 60))
	var loop := _plan(_line([Vector2(12, 0), Vector2(-12, 0.6), Vector2(-12, 1.0), Vector2(12, 1.6)]), BRICK)
	check_false(loop["ok"], "twice in one place")
	check_true(str(loop["reason"]).contains("twice"), str(loop["reason"]))
	_end()


func test_no_path_runs_through_water() -> void:
	# A lake of 12 m in the middle of a lawn.
	_begin(func(x: float, z: float) -> float: return -1.0 if Vector2(x, z).length() < 6.0 else 1.0)
	for id in PathSurfaces.IDS:
		var plan := _plan(_line([Vector2(-30, 0), Vector2(30, 0)]), id)
		check_false(plan["ok"], "%s straight through" % id)
		check_true(str(plan["reason"]).contains("water"), "and why")
	check_false(_plan(_line([Vector2(-30, 7.0), Vector2(30, 7.0)]), BRICK, {"width": 5.0})["ok"], "nor with one side in it")
	check_true(_plan(_line([Vector2(-30, 12), Vector2(30, 12)]), BRICK)["ok"], "past it")
	_end()


## Rows that are not what a district just loaded would have, as text.
func _unlike_fresh(ribbons: PathRibbons, network: RoadNetwork) -> String:
	var fresh := PathRibbons.new()
	fresh.setup(network)
	var out := ""
	for segment in network.get_segments():
		if not segment.profile.is_path():
			continue
		var live := ribbons.rows_of(segment.id)
		var want := fresh.rows_of(segment.id)
		if live.size() != want.size():
			out += "%s %s: %d rows, not %d. " % [segment.id, segment.profile.surface, live.size(), want.size()]
			continue
		for i in want.size():
			if live[i]["print"] != want[i]["print"]:
				var most := 0.0
				for k in mini(live[i]["offsets"].size(), want[i]["offsets"].size()):
					most = maxf(most, absf(live[i]["offsets"][k] - want[i]["offsets"][k]))
				out += "%s %s row %d off by %.4f. " % [segment.id, segment.profile.surface, i, most]
	fresh.close()
	return out


func test_a_weaker_surface_takes_its_crossings_along() -> void:
	_begin()
	_draw(_line([Vector2(-20, 0), Vector2(20, 0)]), BOARDWALK)
	_draw(_line([Vector2(0, -10), Vector2(0, 10)]), BRICK)
	for surface: StringName in [GRAVEL, BOARDWALK, DIRT, CONCRETE, BRICK]:
		var path := _network.get_segments().filter(func(s: RoadSegment) -> bool: return absf(s.control_points[0].z - s.control_points[-1].z) < 0.1)[0] as RoadSegment
		var plan := PathPlan.replace(_network, path.path_id, surface, &"")
		check_true(plan["ok"] and RoadCommand.new(_network, plan).execute(), "now %s" % surface)
		check_eq(_unlike_fresh(_ribbons, _network), "", "after %s" % surface)
	_end()


func test_a_house_that_moves_away_closes_its_hole() -> void:
	_begin()
	var registry := _with_house(Vector2(0, 0))
	registry.move(&"bld_bm51", Transform3D(Basis.IDENTITY, Vector3(0, 0, 40)))
	_draw(_line([Vector2(-20, 0), Vector2(20, 0)]), CONCRETE)
	for z: float in [0.0, 40.0, 1.0]:
		registry.move(&"bld_bm51", Transform3D(Basis.IDENTITY, Vector3(0, 0, z)))
		EventBus.stack_changed.emit(true, false) # as every command and undo does
		check_eq(_rows().size(), 1 if z == 40.0 else 2, "house at %d m" % int(z))
		check_eq(_unlike_fresh(_ribbons, _network), "", "as when loaded")
	registry.shutdown()
	registry.free()
	_end()


func test_two_pieces_of_a_street_end_at_one_height() -> void:
	_begin(func(x: float, z: float) -> float: return 3.0 + 0.03 * x + 0.02 * z + 0.3 * sin(x * 0.4 + z * 0.3))
	var root := _with_root()
	_street(Vector2(-60, -30), Vector2(60, 25))
	for x: float in [-20.0, 7.0]:
		var plan := PathPlan.stroke(_network, {"grips": _line([Vector2(x, -40), Vector2(x + 3, 40)]), "surface": GRAVEL, "width": 1.6, "curved": false})
		check_true(plan["ok"] and RoadCommand.new(_network, plan).execute(), "a path cuts the street")
	var joints := 0
	for node in _network.get_nodes():
		var arms := StreetZones.arms(_network, node)
		if arms.size() != 2:
			continue
		joints += 1
		var ends := []
		for arm in arms:
			# The corners of the asphalt at the cut, from the mesh itself.
			var mesh := (root._segment_instances[arm.id] as MeshInstance3D).mesh
			var top := -INF
			for i in mesh.get_surface_count():
				if mesh.surface_get_name(i) != RoadMeshBuilder.SURFACE_ASPHALT:
					continue
				for corner: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
					if absf((Vector2(corner.x, corner.z) - node.get_position_2d()).dot(PathShape.flat(PackedVector3Array([arm.sample_tangent(0.0)]))[0])) < 0.01:
						top = maxf(top, corner.y)
			ends.append(top)
		check_true(ends[0] > 0.0, "found the cut")
		check_almost(ends[0], ends[1], 0.0002, "no slit in the asphalt")
		var side := arms[0].sample_tangent(0.0)
		var along := Vector2(side.x, side.z).normalized()
		check_almost(root.ribbons.surface_height_at(node.get_position_2d() + along * 0.005), root.ribbons.surface_height_at(node.get_position_2d() - along * 0.005), 0.001, "nor in the heights")
	check_eq(joints, 2, "two cuts")
	_same_as_from_scratch(root, "cut on a slope")
	_without_root(root)
	_end()


## The scene with its own network and ribbons in place of the bare ones.
func _with_root() -> RoadRoot:
	ServiceLocator.unregister(&"path_surfaces", _ribbons)
	EventBus.road_network_changed.disconnect(_ribbons.refresh)
	var root: RoadRoot = load("res://systems/roads/RoadRoot.tscn").instantiate()
	get_tree_root().add_child(root)
	root.set_meta(&"kept", [_network, _ribbons])
	_network = root.network
	return root


func _without_root(root: RoadRoot) -> void:
	var kept: Array = root.get_meta(&"kept")
	root.free()
	_network = kept[0]
	_ribbons = kept[1]
	RoadService.set_network(_network)
	ServiceLocator.register(&"path_surfaces", _ribbons)
	EventBus.road_network_changed.connect(_ribbons.refresh)


func test_a_path_that_goes_while_its_mesh_is_made_leaves_nothing() -> void:
	_begin()
	var root := _with_root()
	for i in 5:
		var plan := PathPlan.stroke(_network, {"grips": _line([Vector2(-20, i * 4), Vector2(20, i * 4)]), "surface": BRICK, "width": 1.6})
		var command := RoadCommand.new(_network, plan)
		check_true(command.execute(), "laid")
		root._paths._process(0.0) # a worker starts
		if i < 4:
			command.undo()
	root._paths.finish()
	check_false(root._paths.is_busy(), "all done")
	check_eq(root._paths.get_child_count(), 1, "only the last one is drawn")
	_without_root(root)
	_end()


## Anything in any order, undone and done again: the ribbons are always the ones a district
## just loaded would have, and so are the roads.
func test_random_edits_leave_what_a_reload_would_give() -> void:
	# BM51_SEEDS="1 30" searches wider.
	var span := OS.get_environment("BM51_SEEDS").split_floats(" ") if OS.has_environment("BM51_SEEDS") else PackedFloat64Array([1, 2])
	for seed_value: int in range(int(span[0]), int(span[1]) + 1):
		_begin(func(x: float, z: float) -> float: return 3.0 + 0.6 * sin(x * 0.06) + 0.5 * cos(z * 0.08))
		var root := _with_root()
		var registry := _with_house(Vector2(0, -80))
		_street(Vector2(-95, 0), Vector2(95, 10))
		_street(Vector2(-30, -95), Vector2(-28, -20))
		var dice := RandomNumberGenerator.new()
		dice.seed = seed_value
		var history: Array[Array] = [] # [undo, redo]
		var at := 0
		var built := 0
		for step in 50:
			var kind: String = ["path", "path", "path", "path", "path", "deck", "replace", "replace", "edit", "erase", "street", "house", "house", "land", "undo", "undo", "redo"][dice.randi() % 17]
			var what := "seed %d, step %d, %s" % [seed_value, step, kind]
			var paths := _network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_surfaced())
			var some: RoadSegment = paths[dice.randi() % paths.size()] if not paths.is_empty() else null
			var command: EditorCommand = null
			var pair := []
			match kind:
				"path", "deck":
					var start := Vector2(dice.randf_range(-60, 60), dice.randf_range(-40, 40))
					var grips := _line([start])
					var way := Vector2.from_angle(dice.randf() * TAU)
					var widths := PackedFloat32Array([dice.randf_range(0.8, 3.0)])
					for i in dice.randi_range(1, 3):
						way = way.rotated(dice.randf_range(-0.8, 0.8))
						grips.append(grips[-1] + way * dice.randf_range(4, 22))
						widths.append(dice.randf_range(0.8, 3.0))
					var plan := PathPlan.stroke(_network, {"grips": grips, "widths": widths, "curved": dice.randf() < 0.5,
						"surface": BOARDWALK if kind == "deck" else PathSurfaces.IDS[dice.randi() % 7]})
					if plan["ok"]:
						command = RoadCommand.new(_network, plan)
				"replace":
					if some != null:
						var plan := PathPlan.replace(_network, some.path_id, PathSurfaces.IDS[dice.randi() % 7], &"")
						if plan["ok"]:
							command = RoadCommand.new(_network, plan)
				"edit":
					if some != null:
						var grips := PackedVector2Array()
						for index in PathShape.handles_of(some):
							grips.append(PathShape.flat(some.control_points)[index] + Vector2(dice.randf_range(-2, 2), dice.randf_range(-2, 2)))
						var plan := PathPlan.stroke(_network, {"grips": grips, "width": 1.5, "curved": some.is_curve, "surface": some.profile.surface, "piece": some.id})
						if plan["ok"]:
							command = RoadCommand.new(_network, plan)
				"erase":
					if some != null:
						command = RemoveRoadCommand.new(_network, some.id)
				"street":
					var from := Vector2(dice.randf_range(-80, 80), dice.randf_range(-80, 80))
					var to := from + Vector2.from_angle(dice.randf() * TAU) * dice.randf_range(20, 60)
					var plan := _network.plan_placement(&"", PathPlan._ground(from), PathPlan._ground(to),
						RoadProfileLibrary.new().get_profile([&"street", &"alley", &"walkway"][dice.randi() % 3]), false, 0.0)
					if plan["ok"] and RoadClearance.plan_problem(plan, _network).is_empty():
						command = RoadCommand.new(_network, plan)
				"house":
					var was: Transform3D = registry.get_instance(&"bld_bm51").transform
					var spot := Transform3D(Basis(Vector3.UP, dice.randf()), Vector3(dice.randf_range(-40, 40), 3, dice.randf_range(-30, 30)))
					if some != null and dice.randf() < 0.7:
						var m := some.sample_point(some.get_length() * 0.5)
						spot.origin = m
					pair = [func() -> void: registry.move(&"bld_bm51", was), func() -> void: registry.move(&"bld_bm51", spot)]
					pair[1].call()
				"land":
					var middle := Vector2i(dice.randi_range(60, _canvas.get_resolution() - 80), dice.randi_range(60, _canvas.get_resolution() - 80))
					var spot := Rect2i(middle, Vector2i(14, 14))
					var before := _canvas.get_height_region(spot)
					var after := before.duplicate()
					var by := dice.randf_range(-0.4, 0.8)
					for i in after.size():
						after[i] += by * sin(PI * (i % 14) / 13.0) * sin(PI * (i / 14) / 13.0)
					pair = [_canvas.set_height_region.bind(spot, before), _canvas.set_height_region.bind(spot, after)]
					pair[1].call()
				"undo", "redo":
					for i in dice.randi_range(1, 4):
						if (at if kind == "undo" else history.size() - at) == 0:
							break
						at -= 1 if kind == "undo" else 0
						history[at][0 if kind == "undo" else 1].call()
						at += 1 if kind == "redo" else 0
						_frame(root)
						check_eq(_unlike_fresh(root.ribbons, _network), "", what)
			if command != null:
				check_true(command.execute(), "%s: what was offered is carried out" % what)
				pair = [command.undo, command.execute, command] # a Callable alone would not keep it
				built += 1
			if not pair.is_empty():
				history.resize(at)
				history.append(pair)
				at += 1
			_frame(root)
			var off := _unlike_fresh(root.ribbons, _network)
			check_eq(off, "", what)
			if step % 10 == 9:
				_same_as_from_scratch(root, what)
			if not off.is_empty():
				break
		check_true(built > 10, "seed %d built %d things" % [seed_value, built])
		while at > 0:
			at -= 1
			history[at][0].call()
		_frame(root)
		check_eq(root.ribbons.get_ribbons(GridManager.get_bounds()).size(), 0, "all undone")
		_same_as_from_scratch(root, "all undone")
		registry.shutdown()
		registry.free()
		_without_root(root)
		_end()


## What a frame of the game does after an edit.
func _frame(root: RoadRoot) -> void:
	TerrainService._process(0.0)
	if root._rebuild_queued:
		root._rebuild_deferred()
	root._paths._process(0.0)
