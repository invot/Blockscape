extends "res://tests/TestCase.gd"
## BM6.2: what walls, fences and doors learn about paths, garden paths in the walking
## network, communities over paths, and the ground under a street that crosses a path.

const DIRT := PathSurfaces.DIRT
const BRICK := PathSurfaces.BRICK
const CONCRETE := PathSurfaces.CONCRETE
const EVERYWHERE := Rect2(-200, -200, 400, 400)

var _network: RoadNetwork
var _ribbons: PathRibbons
var _canvas: TerrainCanvas
var _parcels: ParcelManager
var _registry: BuildingRegistry
var _tool: PathTool
var _old: Dictionary = {}


## `ground` (x, z) -> height; none is a flat lawn at 0.
func _begin(ground: Callable = Callable()) -> void:
	_old = {"network": RoadService.get_network(), "district": GridManager.district_settings(), "canvas": TerrainService.get_canvas(),
		"cents": EconomyManager.get_balance_cents(), "services": {}}
	for key: StringName in [&"path_surfaces", &"buildings", &"parcels", &"communities"]:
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
	EconomyManager.credit(100000000, "test")


func _end() -> void:
	EventBus.road_network_changed.disconnect(_ribbons.refresh)
	if _registry != null:
		_registry.shutdown()
		_registry.free()
		_registry = null
	if _parcels != null:
		_parcels.free()
		_parcels = null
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


func _plan(points: Array, surface: StringName, more := {}) -> Dictionary:
	var request := {"grips": PackedVector2Array(points), "surface": surface, "width": 1.6, "curved": false}
	request.merge(more, true)
	return PathPlan.stroke(_network, request)


## Draw a path; returns its id, or "" when it was refused.
func _draw(points: Array, surface := BRICK, more := {}) -> StringName:
	var known := {}
	for segment in _network.get_segments():
		known[segment.path_id] = true
	var plan := _plan(points, surface, more)
	if not plan["ok"] or not RoadCommand.new(_network, plan).execute():
		return &""
	for segment in _network.get_segments():
		if not segment.path_id.is_empty() and not known.has(segment.path_id):
			return segment.path_id
	return &""


func _street(from: Vector2, to: Vector2) -> RoadSegment:
	var a := _network.add_node(Vector3(from.x, TerrainService.get_height_at(from.x, from.y), from.y))
	var b := _network.add_node(Vector3(to.x, TerrainService.get_height_at(to.x, to.y), to.y))
	return _network.add_segment(a.id, b.id, RoadProfileLibrary.new().get_profile(&"street"))


func _with_lots(rects: Array[Rect2]) -> void:
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	for i in rects.size():
		var lot := ZoneParcel.new()
		lot.id = StringName("parcel_t%d" % i)
		var box := rects[i]
		lot.assign_polygon(PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]), 0.0)
		check_true(_parcels.add_parcel(lot), "a lot")


## A house of 8 x 8 m with a door in the middle of its south side (towards -z).
func _with_house(at: Vector2) -> BuildingInstance:
	_registry = BuildingRegistry.new()
	_registry.setup(null)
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
	blueprint.id = &"bp_bm62"
	blueprint.floors.append(floor_one)
	var home := BuildingInstance.new()
	home.id = &"bld_bm62"
	home.blueprint = blueprint
	home.blueprint_id = blueprint.id
	home.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, 0, at.y))
	check_true(_registry.add(home), "a house")
	EventBus.building_placed.emit(home.id)
	return home


## The open ends, by "path_4:end"; a second one of that name (a gap) gets a number.
func _ends(change := {"area": EVERYWHERE}) -> Dictionary:
	var out := {}
	for row in _ribbons.get_path_ends(change):
		var name := "%s:%s" % [row["path_id"], row["port"]]
		out[name if not out.has(name) else name + "2"] = row
	return out


func _across(from: Vector2, to: Vector2, change := {"area": EVERYWHERE}) -> Array[Dictionary]:
	return _ribbons.get_path_crossings(change, PackedVector2Array([from, to]))


# --- contacts and crossings --------------------------------------------------------


func test_a_near_miss_a_tangent_and_a_crossing_of_a_fence() -> void:
	_begin()
	var id := _draw([Vector2(0, -10), Vector2(0, 10)])
	var rows := _across(Vector2(-5, 0), Vector2(5, 0))
	check_eq(rows.size(), 1, "one crossing")
	check_eq([rows[0]["source"], rows[0]["port"]], ["path:%s" % id, &"cross"], "right through")
	check_almost(rows[0]["from_m"], 4.2, 0.002, "from")
	check_almost(rows[0]["to_m"], 5.8, 0.002, "to")
	check_almost(rows[0]["at_m"], 5.0, 0.002, "middle")
	check_almost(rows[0]["angle_deg"], 90.0, 0.1, "straight")
	check_almost((rows[0]["point"] as Vector3).distance_to(Vector3(0, 0.04, 0)), 0.0, 0.002, "at walking height")
	check_eq(_across(Vector2(0.9, -5), Vector2(0.9, 5)).size(), 0, "a near miss is none")
	check_eq(_across(Vector2(0.7, -5), Vector2(0.7, 5)).size(), 0, "nor is a fence along its side")
	var slant := _across(Vector2(-5, -5), Vector2(5, 5))
	check_almost(slant[0]["angle_deg"], 45.0, 0.1, "slanting")
	check_almost(float(slant[0]["to_m"]) - float(slant[0]["from_m"]), 1.6 * sqrt(2.0) + 0.0, 0.01, "a slant needs more room")
	# A bow that touches the line in one point stays on its own side.
	_draw([Vector2(20, 10), Vector2(30, 0.0), Vector2(40, 10)], BRICK, {"curved": true})
	check_eq(_across(Vector2(20, 0), Vector2(40, 0)).size(), 0, "a tangent goes nowhere")
	check_eq(_across(Vector2(20, 0.2), Vector2(40, 0.2)).size(), 1, "a little further in it is one opening")
	check_eq(_across(Vector2(20, 5), Vector2(40, 5)).size(), 2, "and then two")
	_end()


func test_a_path_that_stops_at_a_fence_belongs_to_it() -> void:
	_begin()
	_draw([Vector2(0, -10), Vector2(0, -0.2)])
	var rows := _across(Vector2(-5, 0), Vector2(5, 0))
	check_eq(rows.size(), 1, "near enough")
	check_eq(rows[0]["port"], &"end", "it stops there")
	check_true((rows[0]["tangent"] as Vector2).dot(Vector2(0, 1)) > 0.99, "towards the fence")
	check_almost(rows[0]["from_m"], 4.2, 0.01, "as wide as the path")
	check_almost(rows[0]["to_m"], 5.8, 0.01, "as wide as the path")
	check_eq(_across(Vector2(-5, 0.3), Vector2(5, 0.3)).size(), 0, "too far away")
	check_eq(_across(Vector2(-5, -0.3), Vector2(5, -0.3))[0]["port"], &"end", "barely beyond it counts too")
	_end()


func test_two_paths_at_one_fence_in_any_order() -> void:
	_begin()
	var a := _draw([Vector2(-3, -10), Vector2(-3, 10)])
	var b := _draw([Vector2(3, 10), Vector2(3, 0.1)], DIRT, {"width": 2.0})
	var fence := PackedVector2Array([Vector2(-10, 0), Vector2(10, 0)])
	var all := {"area": EVERYWHERE}
	var rows := _ribbons.get_path_crossings(all, fence)
	check_eq(rows.map(func(row: Dictionary) -> StringName: return row["path_id"]), [a, b], "both, by path")
	check_eq([rows[0]["port"], rows[1]["port"]], [&"cross", &"end"], "one through, one up to it")
	_ribbons.get_path_ends({"area": Rect2(-20, -20, 10, 10)})
	_across(Vector2(3, -5), Vector2(3, 20))
	check_eq(_ribbons.get_path_crossings(all, fence), rows, "the same after other questions")
	fence.reverse()
	var back := _ribbons.get_path_crossings(all, fence)
	check_eq(back.map(func(row: Dictionary) -> String: return row["source"]),
		rows.map(func(row: Dictionary) -> String: return row["source"]), "the same from the other end")
	check_almost(back[0]["from_m"], 20.0 - float(rows[0]["to_m"]), 0.002, "measured from the other end")
	# The graph lists its segments in another order after a load.
	var state := _network.save_state()
	(state["segments"] as Array).reverse()
	(state["nodes"] as Array).reverse()
	_network.load_state(state)
	fence.reverse()
	check_eq(_ribbons.get_path_crossings(all, fence), rows, "whatever the order of the graph")
	_end()


func test_a_path_to_a_door_and_a_house_across_a_path() -> void:
	_begin()
	_with_lots([Rect2(-20, 0, 40, 40)])
	var home := _with_house(Vector2(0, 20))
	var id := _draw([Vector2(0, 5), Vector2(0, 17)])
	var ends := _ends()
	var end: Dictionary = ends["%s:end" % id]
	check_eq(ends.size(), 2, "two ends")
	check_eq([end["kind"], end["building_id"]], [&"wall", home.id], "it stops at the house")
	check_almost(_flat(end["point"]).distance_to(PathDoors.of(home)[0]["at"]), 0.0, 0.03, "at the door")
	check_true((end["tangent"] as Vector2).dot(Vector2(0, 1)) > 0.999, "towards the door")
	check_eq(ends["%s:start" % id]["kind"], &"open", "the other end is on the lawn")
	var wall := _across(Vector2(-4, 16), Vector2(4, 16))
	check_eq([wall.size(), wall[0]["port"]], [1, &"end"], "the wall finds it")
	# A second path to the same door takes nothing from the first.
	var second := _draw([Vector2(-8, 10), Vector2(0, 16)])
	ends = _ends()
	check_true(ends.has("%s:end" % id) and ends.has("%s:end" % second), "both lead to the door")
	# The same house over the middle of another path.
	var other := _draw([Vector2(-15, 32), Vector2(15, 32)], CONCRETE)
	home.transform.origin.z = 32.0
	_registry.remove(home.id)
	_registry.add(home)
	EventBus.building_placed.emit(home.id)
	check_eq(_ends().keys().filter(func(key: String) -> bool: return key.begins_with(String(other))).size(), 2, "its ends are its own two")
	var cut := _ends({"area": EVERYWHERE, "cuts": true})
	check_almost(cut["%s:end" % other]["point"].x, -4.0, 0.03, "with cuts: into the house")
	check_true(cut["%s:end" % other]["cut"], "marked")
	_end()


func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


func test_a_garden_path_at_the_street_and_a_joined_path_have_no_open_end() -> void:
	_begin()
	_street(Vector2(-60, 0), Vector2(60, 0))
	_with_lots([Rect2(-10, 6, 20, 30)])
	var id := _draw([Vector2(0, 0), Vector2(0, 20)])
	check_eq(_ends().keys(), ["%s:end" % id], "only the one in the garden")
	var other := _draw([Vector2(0, 14), Vector2(8, 14)])
	check_eq(_ends().keys(), ["%s:end" % id, "%s:end" % other], "none where it branches off")
	_end()


func test_ids_survive_a_crossing_an_edit_undo_and_a_load() -> void:
	_begin()
	var id := _draw([Vector2(-10, 0), Vector2(10, 0)])
	var other := _draw([Vector2(0, -10), Vector2(0, 10)])
	check_eq(_network.get_segment_count(), 4, "cut in four")
	check_eq(_across(Vector2(0.0, -5), Vector2(0.0, 5)).filter(func(row: Dictionary) -> bool: return row["path_id"] == id).size(), 1, "one row right at the cut")
	var before := _ends()
	check_eq(before.keys(), ["%s:end" % id, "%s:start" % id, "%s:end" % other, "%s:start" % other], "four ends")
	var piece := _piece_at(id, 5.0)
	var edit := RoadCommand.new(_network, _plan([Vector2(0, 0), Vector2(10, 4)], BRICK, {"piece": piece.id}))
	var change := edit.get_link_change()
	check_eq(change["paths"], [id], "only this path")
	check_true((change["area"] as Rect2).has_point(Vector2(10, 0)) and (change["area"] as Rect2).has_point(Vector2(10, 4)), "the old and the new place")
	check_almost((change["area"] as Rect2).position.x, -2.3, 0.01, "and not the rest of the path")
	var planned := _ends(change)
	check_almost(_flat(planned["%s:end" % id]["point"]).distance_to(Vector2(10, 4)), 0.0, 0.01, "as it would be")
	check_eq(_ends(), before, "but is not yet")
	check_true(edit.execute(), "moved")
	check_almost(_flat(_ends()["%s:end" % id]["point"]).distance_to(Vector2(10, 4)), 0.0, 0.01, "and is")
	edit.undo()
	check_eq(_ends(), before, "undone")
	_network.load_state(_network.save_state())
	check_eq(_ends(), before, "loaded")
	# Erase that piece.
	var erase := RemoveRoadCommand.new(_network, _piece_at(id, 5.0).id)
	check_eq(erase.get_link_change()["paths"], [id], "the erased one")
	check_eq(_across(Vector2(5, -2), Vector2(5, 2), erase.get_link_change()).size(), 0, "gone in the preview")
	check_eq(_across(Vector2(5, -2), Vector2(5, 2)).size(), 1, "still there")
	erase.execute()
	check_eq(_across(Vector2(5, -2), Vector2(5, 2)).size(), 0, "gone")
	erase.undo()
	check_eq(_ends(), before, "back")
	_end()


func _piece_at(id: StringName, x: float) -> RoadSegment:
	for piece in PathPlan.pieces_of(_network, id):
		if absf(piece.sample_point(piece.get_length() * 0.5).x - x) < 1.0:
			return piece
	return null


func test_a_piece_out_of_the_middle_leaves_two_paths_of_one_name() -> void:
	_begin()
	var id := _draw([Vector2(-15, 0), Vector2(15, 0)])
	RemoveRoadCommand.new(_network, _cut_at(id, -5, 5)).execute()
	var ends := _ends()
	check_eq(ends.keys().filter(func(key: String) -> bool: return key.begins_with(String(id))).size(), 2,
		"the new ends lie on the paths that cut it, so they are none")
	check_almost(minf(ends["%s:end" % id]["point"].x, ends["%s:start" % id]["point"].x), -15.0, 0.01, "one outer end")
	check_almost(maxf(ends["%s:end" % id]["point"].x, ends["%s:start" % id]["point"].x), 15.0, 0.01, "the other")
	_end()


## Cross a path twice; returns the piece between.
func _cut_at(id: StringName, a: float, b: float) -> StringName:
	_draw([Vector2(a, -5), Vector2(a, 5)])
	_draw([Vector2(b, -5), Vector2(b, 5)])
	return _piece_at(id, (a + b) * 0.5).id


# --- planned, held back, and done ----------------------------------------------------


func _press(at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	_tool.handle_pointer(event, {"hit": true, "position": Vector3(at.x, 0, at.y)})


func _move(from: Vector2, to: Vector2) -> void:
	for k in 8:
		var at := from.lerp(to, (k + 1) / 8.0)
		_tool.handle_pointer(InputEventMouseMotion.new(), {"hit": true, "position": Vector3(at.x, 0, at.y)})


func test_the_path_being_drawn_is_shown_and_writes_nothing() -> void:
	_begin()
	CommandStack.clear()
	var links := Links.new()
	links.ribbons = _ribbons
	ServiceLocator.register(&"fence_links", links)
	_tool = PathTool.new()
	get_tree_root().add_child(_tool)
	_tool.setup(_network, null)
	_tool.handle_action(&"path_pick:brick")
	_tool.set_option(&"snap", false)
	var state := _network.capture_state()
	var revisions := [_network.get_revision(), _ribbons.get_revision(), EconomyManager.get_balance_cents(), Ids.snapshot()]
	_press(Vector2(0, -8), true)
	_move(Vector2(0, -8), Vector2(0, 8))
	var rows: Array = _tool.get_link_preview()["rows"]
	check_eq(rows.size(), 1, "the stroke meets the fence")
	check_eq([rows[0]["source"], rows[0]["port"]], [LinkRules.PENDING, &"cross"], "as a path that is not there yet")
	check_eq(_across(Vector2(-5, 0), Vector2(5, 0)).size(), 0, "not for who asks for what is built")
	check_eq(int(_tool.get_cost_preview()["total_cents"]), -int(_tool._planned()["charge_cents"]) - 700, "the price of both")
	_tool.cancel()
	check_eq(_tool.get_link_preview(), {}, "gone after Esc")
	check_eq([_network.get_revision(), _ribbons.get_revision(), EconomyManager.get_balance_cents(), Ids.snapshot()], revisions, "nothing was written")
	check_eq(_network.capture_state(), state, "nothing at all")
	# Released: path and gate in one step, told once, with the same contacts.
	var heard := [0]
	var hear := func() -> void: heard[0] += 1
	EventBus.road_network_changed.connect(hear)
	_press(Vector2(0, -8), true)
	_move(Vector2(0, -8), Vector2(0, 8))
	_press(Vector2(0, 8), false)
	EventBus.road_network_changed.disconnect(hear)
	check_eq(heard[0], 1, "told once")
	check_eq(links.staged.size(), 1, "the fence was asked once")
	var got: Dictionary = links.staged[0][0]
	var want: Dictionary = rows[0]
	check_eq(got["source"], "path:%s" % _network.get_segments()[0].path_id, "now with its real name")
	for key: String in ["from_m", "to_m", "at_m", "width_m", "point", "tangent", "port"]:
		check_true(is_equal_approx(got[key], want[key]) if got[key] is float else got[key] == want[key], "the same %s as in the preview" % key)
	check_true(CommandStack.undo(), "one step back")
	check_eq(_network.capture_state(), state, "to where it was")
	check_false(CommandStack.can_undo(), "it was one step")
	check_eq(EconomyManager.get_balance_cents(), revisions[2], "all the money is back")
	check_true(CommandStack.redo(), "and again")
	# A gate that can't be built takes the path back with it.
	CommandStack.clear()
	state = _network.capture_state()
	links.fails = true
	var had := EconomyManager.get_balance_cents()
	_press(Vector2(3, -8), true)
	_move(Vector2(3, -8), Vector2(3, 8))
	_press(Vector2(3, 8), false)
	check_eq(_network.capture_state(), state, "nothing is left of the path")
	check_eq([EconomyManager.get_balance_cents(), CommandStack.can_undo()], [had, false], "nor of the price")
	ToolService.deactivate()
	_tool.free()
	CommandStack.clear()
	ServiceLocator.unregister(&"fence_links", links)
	_end()


## A fence from (-5, 0) to (5, 0) whose gates cost 7 each.
class Links extends RefCounted:
	const LINE := [Vector2(-5, 0), Vector2(5, 0)]
	var ribbons: PathRibbons
	var staged: Array = []
	var fails := false

	func preview_links(change: Dictionary) -> Dictionary:
		var rows: Array = ribbons.get_path_crossings(change, PackedVector2Array(LINE))
		var out := []
		for row: Dictionary in rows:
			var shown := row.duplicate()
			shown["change"] = &"added"
			out.append(shown)
		return {"rows": out, "charge_cents": rows.size() * 700, "issues": []}

	func stage_links(change: Dictionary) -> Array[EditorCommand]:
		var rows := ribbons.get_path_crossings(change, PackedVector2Array(LINE))
		staged.append(rows)
		var gate := Gate.new()
		gate.cost_cents = -700 * rows.size()
		gate.fails = fails
		return [gate] as Array[EditorCommand]


class Gate extends EditorCommand:
	var property_part := false
	var fails := false

	func execute() -> bool:
		return not fails

	func undo() -> bool:
		return true


func test_the_surface_under_a_point() -> void:
	_begin()
	_draw([Vector2(-10, 0), Vector2(10, 0)], DIRT)
	var top := _draw([Vector2(0, -10), Vector2(0, 10)], CONCRETE)
	var here: Dictionary = _ribbons.get_path_surface_at(Vector2(0.2, 0.1))
	check_eq([here["path_id"], here["surface"]], [top, CONCRETE], "the one on top")
	check_almost(here["height_m"], 0.06, 0.002, "its height")
	check_eq(_ribbons.get_path_surface_at(Vector2(5, 0.1))["surface"], DIRT, "the other")
	check_true(_ribbons.get_path_surface_at(Vector2(5, 5)).is_empty(), "lawn")
	_end()


# --- walking -----------------------------------------------------------------------


func test_people_walk_from_the_door_to_the_street_on_the_garden_path() -> void:
	_begin()
	var street := _street(Vector2(-60, 0), Vector2(60, 0))
	var edge := street.get_total_width() * 0.5
	_with_lots([Rect2(-10, edge, 20, 40), Rect2(20, edge, 20, 40)])
	_with_house(Vector2(0, 30))
	var graph := SidewalkGraph.new()
	graph.build(_network.get_nodes(), _network.get_segments())
	var before := graph.get_segment_node_ids(street.id)
	_draw([Vector2(3, 0), Vector2(4, 14), Vector2(0, 26)], BRICK, {"curved": true})
	graph.build(_network.get_nodes(), _network.get_segments())
	check_eq(graph.get_segment_node_ids(street.id), before, "the sidewalk keeps its ids")
	var walk := graph.find_path(Vector2(0, 26), Vector2(50, edge))
	check_true(walk.size() > 5, "there is a way")
	check_almost(_flat(walk[0]).distance_to(Vector2(0, 26)), 0.0, 0.1, "from the door")
	var path := PathShape.flat(_piece_of(BRICK).control_points)
	var last := 0
	for i in walk.size():
		if _flat(walk[i]).y > edge + 0.05:
			last = i
			check_true(float(PathShape.nearest(path, _flat(walk[i]))["distance"]) < 0.3, "on the path")
	check_true(last >= 4, "all the way through the garden")
	check_true(SidewalkGraph.polyline_length(walk) < 21.0 + 50.0, "without a detour")
	check_true(graph.find_path(Vector2(0, 26), Vector2(50, -edge)).is_empty(), "and nobody walks across the asphalt")
	# A branch and a path that leads nowhere.
	_draw([Vector2(4, 14), Vector2(8, 20)], DIRT)
	_draw([Vector2(25, 25), Vector2(35, 25)], CONCRETE)
	graph.build(_network.get_nodes(), _network.get_segments())
	check_true(graph.find_path(Vector2(8, 20), Vector2(50, edge)).size() > 4, "from the branch too")
	var out := graph.find_path(Vector2(30, 25), Vector2(-50, edge))
	check_true(out.size() > 5 and _flat(out[0]).y < 25.0, "a path to nowhere is no trap")
	check_true(graph.get_segment_node_ids(_piece_of(CONCRETE).id).size() > 2, "but it is in the network")
	_end()


func _piece_of(surface: StringName) -> RoadSegment:
	for segment in _network.get_segments():
		if segment.profile.surface == surface:
			return segment
	return null


func test_a_public_path_that_joins_nothing_says_so() -> void:
	_begin()
	var street := _street(Vector2(-60, 0), Vector2(60, 0))
	_draw([Vector2(0, 20), Vector2(30, 20)])
	var graph := SidewalkGraph.new()
	graph.build(_network.get_nodes(), _network.get_segments())
	var side := street.get_total_width() * 0.5
	check_true(graph.find_path(Vector2(30, 20), Vector2(50, side)).is_empty(), "no way to the street")
	_draw([Vector2(0, 20), Vector2(0, 0)])
	graph.build(_network.get_nodes(), _network.get_segments())
	check_true(graph.find_path(Vector2(30, 20), Vector2(50, side)).size() > 5, "now there is one")
	_end()


# --- where a path makes no sense, and what lies under one ---------------------------


func test_a_path_on_the_street_itself_is_refused_while_drawing() -> void:
	_begin()
	var half := _street(Vector2(-60, 0), Vector2(60, 0)).get_total_width() * 0.5
	var on_it := _plan([Vector2(0, -half + 0.4), Vector2(0, half - 0.4)], BRICK)
	check_eq(on_it["reason"], "Draw the path beside the street, not on it.", "sidewalk to sidewalk")
	check_eq(_plan([Vector2(-10, half - 0.5), Vector2(10, half - 0.5)], BRICK)["reason"], on_it["reason"], "along the sidewalk")
	check_true(_plan([Vector2(0, -half + 0.4), Vector2(0, half + 6)], BRICK)["ok"], "over the street and on")
	_with_lots([Rect2(-10, half, 20, 40)])
	_with_house(Vector2(0, half + 4.2))
	check_eq(_plan([Vector2(0, half + 0.2), Vector2(0, 0)], BRICK)["reason"], "This door is right at the sidewalk. It needs no path.", "a door at the sidewalk")
	check_eq(_plan([Vector2(8, half + 0.8), Vector2(8, 0)], BRICK)["reason"], "The sidewalk is right here. No path is needed.", "nearly there")
	_end()


func test_a_sidewalk_high_above_the_lot_gets_no_wall_of_a_path() -> void:
	# The street stands on a bank of 1.5 m with a slope of 1 m on each side.
	_begin(func(_x: float, z: float) -> float: return 1.5 * (1.0 - smoothstep(7.0, 8.0, absf(z))))
	var half := _street(Vector2(-60, 0), Vector2(60, 0)).get_total_width() * 0.5
	_with_lots([Rect2(-20, half, 40, 40)])
	var steep := _plan([Vector2(0, 0), Vector2(0, half + 4)], BRICK)
	check_false(steep["ok"], "too steep")
	check_true(str(steep["reason"]).begins_with("The sidewalk is 1.") and str(steep["reason"]).contains("above the ground"), "said with the height: %s" % steep["reason"])
	check_true(_plan([Vector2(0, 0), Vector2(0, half + 12)], BRICK)["ok"], "a longer path has room for a gentle way up")
	_end()
	_begin()
	_street(Vector2(-60, 0), Vector2(60, 0))
	_with_lots([Rect2(-20, half, 40, 40)])
	check_true(_plan([Vector2(0, 0), Vector2(0, half + 1.2)], BRICK)["ok"], "an ordinary curb takes the shortest path")
	_end()


func test_a_street_over_a_path_takes_the_ground_as_it_is() -> void:
	_begin(func(x: float, z: float) -> float: return sin(x * 0.06) * 2.0 + z * 0.05)
	var box := Rect2(-60, -60, 120, 120)
	_draw([Vector2(-20, 0), Vector2(20, 0)])
	var old := RoadProfileLibrary.new().get_profile(&"walkway")
	var a := _network.add_node(Vector3(-20, 0, 10))
	var b := _network.add_node(Vector3(20, 0, 10))
	_network.add_segment(a.id, b.id, old)
	check_eq(SiteGrading.existing_roads(box).size(), 0, "neither a path nor an old footpath holds the ground")
	_street(Vector2(-40, 30), Vector2(40, 30))
	check_true(SiteGrading.existing_roads(box).size() > 0, "a street does")
	_end()


func test_a_community_sees_streets_and_no_paths() -> void:
	_begin()
	var box := Rect2(-90, -90, 180, 180)
	_draw([Vector2(-20, 0), Vector2(20, 0)], CONCRETE)
	var old := RoadProfileLibrary.new().get_profile(&"walkway")
	var a := _network.add_node(Vector3(-20, 0, 10))
	var b := _network.add_node(Vector3(20, 0, 10))
	_network.add_segment(a.id, b.id, old)
	var seen := WorldSnapshot.build(box)
	check_eq([seen["road_edges"].size(), seen["road_nodes"].size()], [0, 0], "paths only: open land")
	var street := _street(Vector2(-40, 30), Vector2(40, 30))
	_draw([Vector2(0, 5), Vector2(0, 50)])
	seen = WorldSnapshot.build(box)
	check_true(seen["road_edges"].size() > 0, "the street is there")
	for row: Dictionary in seen["road_edges"]:
		check_false(_network.get_segment(row["segment_id"]).profile.is_path(), "and only the street")
	check_eq(seen["road_nodes"].size(), 3, "its two ends and the cut")
	check_true(_network.get_segment(street.id) == null, "which the path made")
	_end()


func test_the_round_end_of_a_street_on_a_slope_meets_the_street() -> void:
	for grade: float in [-0.07, 0.0, 0.03, 0.07]:
		for head_m: float in [0.0, 13.0]:
			_begin(func(x: float, z: float) -> float: return x * grade + z * grade * 0.5)
			var street := _street(Vector2(-40, 0), Vector2(40, 0))
			for end: float in [-40.0, 40.0]:
				var node := _network.get_road_node(street.start_node_id if end < 0.0 else street.end_node_id)
				node.turnaround_m = head_m
				var arms: Array[RoadSegment] = [street]
				var what := "grade %.2f, head %.0f m, end %.0f" % [grade, head_m, end]
				var built := RoadIntersectionBuilder.build(node, arms, RoadRoot.ground_sampler())
				_ribbons.heights.forget_all()
				var last := NAN
				for i in 60:
					# From the middle of the head into the street, 0.4 m a step.
					var p := Vector2(end - signf(end) * i * 0.4, 0.2)
					var h := _ribbons.heights.height_at(p)
					check_true(h > PathRibbons.grade_at(p), "%s: above the ground" % what)
					if i > 0:
						check_true(absf(h - last) < 0.1, "%s: no step at %.1f m (%.2f)" % [what, i * 0.4, h - last])
					last = h
				# What is drawn is what is stood on.
				for corner: Vector3 in (built["mesh"] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					var inside := Vector2(corner.x, corner.z).lerp(node.get_position_2d(), 0.002)
					var h := _ribbons.heights.height_at(inside)
					check_true(absf(h - corner.y) < 0.03, "%s: drawn %.2f, stood on %.2f" % [what, corner.y, h])
			_end()


func test_one_cent_short_is_said_in_cents() -> void:
	check_eq(RoadCommand._amounts(15850, 15820), ["§ 158.50", "§ 158.20"], "with cents")
	check_eq(RoadCommand._amounts(15850, 12020), ["§ 158", "§ 120"], "short otherwise")
