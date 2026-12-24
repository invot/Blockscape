extends "res://tests/TestCase.gd"
## BM6.2b: the people the player sees walk on paths, sidewalks and crossings and through gates.
## The simulation is not asked for anything new and does not change.

const DIRT := PathSurfaces.DIRT
const BRICK := PathSurfaces.BRICK
const CONCRETE := PathSurfaces.CONCRETE
const EVERYWHERE := Rect2(-200, -200, 400, 400)

var _network: RoadNetwork
var _ribbons: PathRibbons
var _canvas: TerrainCanvas
var _parcels: ParcelManager
var _registry: BuildingRegistry
var _graph: SidewalkGraph
var _mobility: MobilityService
var _fences: FenceField
var _old: Dictionary = {}


## `ground` (x, z) -> height; none is a flat lawn at 0.
func _begin(ground: Callable = Callable()) -> void:
	_old = {"network": RoadService.get_network(), "district": GridManager.district_settings(), "canvas": TerrainService.get_canvas(),
		"cents": EconomyManager.get_balance_cents(), "services": {}}
	for key: StringName in [&"path_surfaces", &"buildings", &"parcels", &"communities", &"mobility", &"fences", &"fence_links"]:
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
	_graph = SidewalkGraph.new()
	_mobility = MobilityService.new()
	_mobility.setup(_graph, LaneGraph.new(), TrafficSim.new())
	ServiceLocator.register(&"mobility", _mobility)


func _end() -> void:
	ServiceLocator.unregister(&"mobility", _mobility)
	_mobility.free()
	if _fences != null:
		_fences.free()
		_fences = null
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
	if _registry == null:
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
	home.id = StringName("bld_bm62_%d" % _registry.get_count())
	home.blueprint = blueprint
	home.blueprint_id = blueprint.id
	home.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, 0, at.y))
	check_true(_registry.add(home), "a house")
	EventBus.building_placed.emit(home.id)
	return home




# --- helpers -------------------------------------------------------------------------


## A net of the district as it is now.
func _net() -> WalkRoutes:
	_graph.build(_network.get_nodes(), _network.get_segments())
	var routes := WalkRoutes.new()
	routes.tick()
	routes.finish()
	check_true(routes.is_open() and routes.revision == 1, "there is a net")
	return routes


func _walk(routes: WalkRoutes, from: Vector2, to: Vector2, side := 0.0, rest := true) -> PackedVector2Array:
	routes.ask(3, 9, from, to, side, rest)
	routes.finish()
	var answers := routes.take(10)
	check_eq(answers.size(), 1, "one answer")
	check_eq([answers[0][0], answers[0][1]], [3, 9], "to the one who asked")
	return answers[0][2]


## Places every 0.2 m along a walk.
func _steps(walk: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in walk.size() - 1:
		var count := maxi(1, ceili(walk[i].distance_to(walk[i + 1]) / 0.2))
		for k in count:
			out.append(walk[i].lerp(walk[i + 1], float(k) / count))
	out.append(walk[-1])
	return out


## Metres of a walk on the asphalt of straight streets, and the farthest such place from `node`.
func _on_asphalt(walk: PackedVector2Array, node := Vector2.ZERO) -> Vector2:
	var out := Vector2.ZERO
	for place in _steps(walk):
		for segment in _network.get_segments():
			if segment.profile.is_path():
				continue
			var a := _flat(segment.control_points[0])
			var b := _flat(segment.control_points[-1])
			var half := segment.get_total_width() * 0.5 - segment.get_sidewalk_width()
			if place.distance_to(Geometry2D.get_closest_point_to_segment(place, a, b)) < half - 0.05 and (place - a).dot(place - b) < 0.0:
				out = Vector2(out.x + 0.2, maxf(out.y, place.distance_to(node)))
				break
	return out


func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


func _through(walk: PackedVector2Array, at: Vector2, reach := 0.7) -> bool:
	return Array(_steps(walk)).any(func(place: Vector2) -> bool: return place.distance_to(at) < reach)


## Metres of a walk under the roof of a house of 8 x 8 m.
func _inside(walk: PackedVector2Array, at: Vector2) -> float:
	return Array(_steps(walk)).filter(func(place: Vector2) -> bool: return Rect2(at - Vector2(3.9, 3.9), Vector2(7.8, 7.8)).has_point(place)).size() * 0.2


func _shown(walk: PackedVector2Array) -> String:
	return str(Array(walk).map(func(p: Vector2) -> Vector2: return p.snappedf(0.1)))


# --- walks --------------------------------------------------------------------------


func test_out_of_the_door_along_the_garden_path_and_the_sidewalk() -> void:
	_begin()
	var street := _street(Vector2(-80, 0), Vector2(80, 0))
	var edge := street.get_total_width() * 0.5
	var middle := edge - street.get_sidewalk_width() * 0.5
	_with_lots([Rect2(-10, edge, 20, 40), Rect2(30, edge, 20, 40)])
	_with_house(Vector2(0, 30))
	_with_house(Vector2(40, 24))
	_draw([Vector2(6, 0), Vector2(7, 14), Vector2(0, 25.9)], BRICK, {"curved": true})
	var walk := _walk(_net(), Vector2(0, 30), Vector2(40, 24))
	check_eq([walk[0], walk[-1]], [Vector2(0, 30), Vector2(40, 24)], "from house to house")
	check_true(_through(walk, Vector2(0, 26), 0.2) and _through(walk, Vector2(40, 20), 0.2), "through both doors: %s" % _shown(walk))
	var path: PackedVector2Array
	for segment in _network.get_segments():
		if segment.profile.is_path():
			path = PathShape.flat(segment.control_points)
	for place in _steps(walk):
		if place.x < 15.0 and place.y < 25.0 and place.y > edge:
			check_true(float(PathShape.nearest(path, place)["distance"]) < 0.4, "on the garden path at %s" % place)
		if place.x > 10.0 and place.x < 30.0:
			check_almost(place.y, middle, 0.1, "on the sidewalk")
	check_eq(_on_asphalt(walk), Vector2.ZERO, "never on the asphalt")
	_end()


func test_streets_are_crossed_where_the_crossing_is_painted() -> void:
	_begin()
	for tip: Vector2 in [Vector2(-90, 0), Vector2(90, 0), Vector2(0, -90), Vector2(0, 90)]:
		if tip.x < 0:
			_street(tip, Vector2.ZERO)
		else:
			var hub: StringName = _network.get_segments()[0].end_node_id
			var node := _network.add_node(Vector3(tip.x, 0, tip.y))
			_network.add_segment(hub, node.id, RoadProfileLibrary.new().get_profile(&"street"))
	var half := _network.get_segments()[0].get_total_width() * 0.5
	var routes := _net()
	var reach := RoadIntersectionBuilder.apron_reach(_network.get_road_node(_network.get_segments()[0].end_node_id), _network.get_segments())
	for row: Array in [[Vector2(half + 1, 40), Vector2(half + 40, 1 + half), 0], [Vector2(half + 1, 40), Vector2(-half - 1, 40), 1], [Vector2(half + 1, 40), Vector2(-half - 1, -40), 2]]:
		var walk := _walk(routes, row[0], row[1])
		var wet := _on_asphalt(walk)
		var width := (half - _network.get_segments()[0].get_sidewalk_width()) * 2.0
		check_almost(wet.x, width * int(row[2]), 1.0 * int(row[2]) + 0.01, "%d streets crossed: %s" % [row[2], _shown(walk)])
		check_true(wet.y < Vector2(reach + RoadRoot.CROSSWALK_DEPTH_M, half).length(), "at the junction: %.2f of %.2f, %s" % [wet.y, reach, _shown(walk)])
		for place in _steps(walk):
			check_true(place.length() > half - 2.5, "not over the middle: %s" % place)
	_end()


func test_a_path_over_the_street_and_round_a_dead_end() -> void:
	_begin()
	var street := _street(Vector2(-60, 0), Vector2(60, 0))
	var edge := street.get_total_width() * 0.5
	var round := _walk(_net(), Vector2(30, edge + 1), Vector2(30, -edge - 1))
	check_true(_through(round, Vector2(60 + edge - 1.5, 0), 1.0), "around the end: %s" % _shown(round))
	check_eq(_on_asphalt(round), Vector2.ZERO, "on its sidewalk")
	_draw([Vector2(0, 25), Vector2(0, -25)], CONCRETE)
	var over := _walk(_net(), Vector2(30, edge + 1), Vector2(30, -edge - 1))
	check_true(_through(over, Vector2.ZERO, 0.6), "now over the street where the path does: %s" % _shown(over))
	for place in _steps(over):
		check_true(place.x > -0.5, "and straight there")
	_end()


func test_gates_and_not_fences_or_houses() -> void:
	_begin()
	var edge := _street(Vector2(-80, 0), Vector2(80, 0)).get_total_width() * 0.5
	_fences = FenceField.new()
	get_tree_root().add_child(_fences)
	_fences.setup()
	_with_lots([Rect2(-20, edge, 40, 50)])
	_with_house(Vector2(0, 40))
	# Another house stands right in front of the door, a fence across the garden.
	_with_house(Vector2(0, 26))
	_draw([Vector2(-12, 0), Vector2(-12, 16)], BRICK)
	check_true(_fences.build_fence(&"picket", 1.2, PackedVector2Array([Vector2(-19, 13), Vector2(19, 13)])).execute(), "a fence")
	var gate := FenceField.holes_of(_fences.get_fences()[0])
	check_eq(gate.size(), 1, "with a gate where the path is")
	var routes := _net()
	var walk := _walk(routes, Vector2(0, 40), Vector2(60, edge))
	check_true(_through(walk, Vector2(-12, 13), 0.4), "through the gate: %s" % _shown(walk))
	check_eq(_inside(walk, Vector2(0, 26)), 0.0, "around the other house: %s" % _shown(walk))
	# No gate at all: a path is closed there, and he walks around the end of the fence.
	var record := _fences.get_fences()[0]
	record["links"] = []
	_fences.replace(_fences.get_fences(), [record] as Array[Dictionary], false)
	routes.finish()
	walk = _walk(routes, Vector2(0, 40), Vector2(60, edge))
	check_false(_through(walk, Vector2(-12, 13), 0.4), "not through the fence: %s" % _shown(walk))
	for i in walk.size() - 1:
		check_true(Geometry2D.segment_intersects_segment(walk[i], walk[i + 1], Vector2(-19, 13), Vector2(19, 13)) == null, "around its end: %s" % _shown(walk))
	_end()


func test_two_who_meet_keep_to_their_right() -> void:
	_begin()
	var edge := _street(Vector2(-80, 0), Vector2(80, 0)).get_total_width() * 0.5
	var routes := _net()
	var there := _walk(routes, Vector2(-50, edge), Vector2(50, edge), 1.0)
	var back := _walk(routes, Vector2(50, edge), Vector2(-50, edge), 1.0)
	var gap := there[2].y - back[2].y
	check_true(gap > 0.8 and gap < 2.0, "a step apart: %.2f %s" % [gap, _shown(there)])
	_end()


func test_without_a_way_people_walk_as_before() -> void:
	var projection := CrowdProjection.new()
	projection.setup(4)
	var slot := projection.bind(0, Vector2.ZERO, 0, 1.35)
	projection.set_plan(slot, Vector2(30, 40))
	for i in 20:
		projection.advance(0.05)
	check_almost(projection.position[slot].distance_to(Vector2.ZERO), 1.35, 0.001, "off at once")
	check_almost(projection.position[slot].angle(), Vector2(30, 40).angle(), 0.001, "and straight")


func test_nobody_is_left_waiting_when_the_last_street_goes() -> void:
	_begin()
	_street(Vector2(-80, 0), Vector2(80, 0))
	_graph.build(_network.get_nodes(), _network.get_segments())
	var crowd := CrowdProjection.new()
	crowd.setup(4)
	var walking := crowd.bind(0, Vector2(-60, 12), 0, 1.35)
	var waiting := crowd.bind(1, Vector2(-60, 14), 0, 1.35)
	crowd.advance(0.05)
	crowd.routes.finish()
	crowd.set_plan(walking, Vector2(60, 12))
	for i in 20:
		crowd.advance(0.05)
	crowd.routes.finish()
	crowd.advance(0.05)
	check_false(crowd.walk_of(walking).is_empty(), "one is on his way")
	crowd.set_plan(waiting, Vector2(60, 14))
	crowd.advance(0.05)
	_graph.build(_network.get_nodes(), [] as Array[RoadSegment])
	for i in 40:
		crowd.advance(0.05)
		OS.delay_msec(1)
	for slot: int in [walking, waiting]:
		check_true(crowd.walk_of(slot).is_empty() and crowd.moved[slot] > 0.0, "he walks straight on")
	_end()


func test_the_crowd_follows_and_an_edit_makes_nobody_jump() -> void:
	_begin()
	var street := _street(Vector2(-80, 0), Vector2(80, 0))
	var edge := street.get_total_width() * 0.5
	_with_lots([Rect2(-10, edge, 20, 40), Rect2(30, edge, 20, 40)])
	_with_house(Vector2(0, 30))
	_draw([Vector2(8, 0), Vector2(8, 22), Vector2(0, 25.9)], BRICK)
	_graph.build(_network.get_nodes(), _network.get_segments())
	var crowd := CrowdProjection.new()
	crowd.setup(8)
	var slot := crowd.bind(0, Vector2(0, 30), 0, 1.35)
	crowd.advance(0.05)
	crowd.routes.finish()
	# Tier A takes three steps to get there.
	for plan: Vector2 in [Vector2(14, 28), Vector2(28, 26), Vector2(40, 25)]:
		crowd.set_plan(slot, plan)
		for i in 10:
			crowd.advance(0.05)
			check_eq(crowd.position[slot], Vector2(0, 30), "he waits for the way")
	var erased := false
	var off := 0.0
	var ticks := 0
	while crowd.position[slot].distance_to(Vector2(40, 25)) > 0.1 and ticks < 3000:
		ticks += 1
		var before := crowd.position[slot]
		crowd.advance(0.05)
		check_true(before.distance_to(crowd.position[slot]) <= 1.35 * 0.05 + 0.0001, "one step at a time")
		var here := crowd.position[slot]
		if here.y < 20.0 and here.y > edge and here.x < 20.0:
			off = maxf(off, absf(here.x - 8.0))
		if not erased and here.y < 14.0:
			check_true(off < 0.7, "on the path: %.2f" % off)
			erased = true
			for segment in _network.get_segments():
				if segment.profile.is_path():
					check_true(RemoveRoadCommand.new(_network, segment.id).execute(), "erased under him")
			_graph.build(_network.get_nodes(), _network.get_segments())
		if ticks % 10 == 0:
			OS.delay_msec(2)
	check_true(erased and ticks < 1500, "there after %d ticks" % ticks)
	# Setting out again from there, he does not use what is gone.
	crowd.set_plan(slot, Vector2(0, 30))
	for i in 20:
		crowd.advance(0.05)
	crowd.routes.finish()
	crowd.advance(0.05)
	var walk := crowd.walk_of(slot)
	check_true(walk.size() > 2 and not _through(walk, Vector2(8, 18), 1.0), "home by the front lawn: %s" % _shown(walk))
	crowd.unbind(0)
	crowd.advance(0.05)
	check_true(crowd.walk_of(slot).is_empty(), "a freed slot has no walk")
	_end()


func test_the_simulation_measures_what_it_did() -> void:
	_begin()
	var edge := _street(Vector2(-80, 0), Vector2(80, 0)).get_total_width() * 0.5
	_draw([Vector2(0, 25), Vector2(0, -25)], CONCRETE)
	_graph.build(_network.get_nodes(), _network.get_segments())
	var ends := [Vector2(-60, edge), Vector2(50, -edge)]
	var before := [_mobility.get_route_length(ends[0], ends[1]), _graph.get_point_count(), _graph.get_edge_count()]
	var routes := _net()
	for i in 20:
		_walk(routes, ends[i % 2], Vector2(i, 20), 0.5, false)
	check_eq([_mobility.get_route_length(ends[0], ends[1]), _graph.get_point_count(), _graph.get_edge_count()], before, "the same graph")
	_end()


# --- porches and decks -----------------------------------------------------------------


const Edits := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformEdits.gd")
const DOWN := 0.6 ## the lawn below the ground floor


## The house of BM7.1's tests, 8 x 6 m with its front towards -z, and `presets` {preset: values}.
func _with_porch(at: Vector2, presets: Dictionary) -> BuildingInstance:
	if _registry == null:
		_registry = BuildingRegistry.new()
		_registry.setup(null)
	var plan := BlockPlan.new()
	var house := BlockMass.make(Rect2(0, 0, 8, 6), 0, 2)
	house["id"] = 1
	plan.masses.append(house)
	plan.massed = true
	plan.seed_value = 7
	plan.rebuild_cells()
	BlockSession.Choices.set_family(plan, &"suburban", {"scope": &"building", "part": 1, "surface": {}})
	plan.rebuild_cells()
	plan.attachment_ground = AttachmentRules.make_ground(Rect2(-12, -14, 32, 32), func(_point: Vector2) -> float: return -DOWN)
	for preset: StringName in presets:
		var session := BlockSession.new()
		session.plan = plan
		session.selected = 1
		check_true(session.request_action(&"add_attachment", {"preset": preset}), "add %s" % preset)
		plan = session.plan
		for key: String in presets[preset]:
			Edits.set_values(plan, session.selected_attachment, {key: presets[preset][key]})
	plan.place_platforms()
	var home := BuildingInstance.new()
	home.id = StringName("bld_bm62_%d" % _registry.get_count())
	home.blueprint = plan.compile(&"bp_porch")
	home.blueprint_id = home.blueprint.id
	home.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, DOWN, at.y))
	check_true(_registry.add(home), "a house with %s" % [presets.keys()])
	EventBus.building_placed.emit(home.id)
	return home


func _crossed(walk: PackedVector2Array, rails: PackedVector2Array) -> int:
	var out := 0
	for i in walk.size() - 1:
		for k in range(0, rails.size(), 2):
			if Geometry2D.segment_intersects_segment(walk[i], walk[i + 1], rails[k], rails[k + 1]) != null:
				out += 1
	return out


func test_people_use_the_steps_of_a_porch() -> void:
	for side: String in ["front", "start", "end"]:
		_begin()
		var street := _street(Vector2(-80, 0), Vector2(80, 0))
		var edge := street.get_total_width() * 0.5
		_with_lots([Rect2(-15, edge, 30, 40), Rect2(30, edge, 20, 40)])
		var home := _with_porch(Vector2(0, 28), {&"porch_covered": {"connection_side": side}})
		_with_house(Vector2(40, 24))
		var porch: Dictionary = PathDoors.porches(home)[0]
		var row: Dictionary = PathDoors.of(home).filter(func(door: Dictionary) -> bool: return door.has("way"))[0]
		var foot: Vector2 = row["at"]
		check_true(foot.distance_to(row["door"]) > 1.5, "%s: the foot, not the door" % side)
		check_eq(PathDoors.near(foot, 0.5).size(), 1, "%s: found from the lawn" % side)
		var routes := _net()
		for there: bool in [true, false]:
			var walk := _walk(routes, Vector2(0, 28) if there else Vector2(40, 24), Vector2(40, 24) if there else Vector2(0, 28))
			check_true(_through(walk, foot, 0.3) and _through(walk, row["door"], 0.3), "%s: down the steps: %s" % [side, _shown(walk)])
			check_eq(_crossed(walk, porch["rails"]), 0, "%s: through no rail" % side)
		# The feet are where the boards are.
		var way: PackedVector3Array = (porch["doors"] as Array).filter(func(door: Dictionary) -> bool: return door["open"])[0]["way"]
		for i in way.size() - 1:
			for part: float in [0.1, 0.5, 0.9]:
				var here := way[i].lerp(way[i + 1], part)
				check_almost(routes.floor_at(Vector2(here.x, here.z)), here.y, 0.2, "%s: on the floor or a step" % side)
		check_almost(routes.floor_at(row["door"] + (row["facing"] as Vector2) * 0.5), DOWN, 0.2, "%s: on the floor" % side)
		check_true(is_nan(routes.floor_at(Vector2(0, 28))) and is_nan(routes.floor_at(foot + (row["normal"] as Vector2) * 0.5)), "the lawn is the lawn")
		# A house that goes takes its floors along.
		var stamp := routes.get_floors_revision()
		_registry.remove(home.id)
		EventBus.building_removed.emit(home.id)
		for i in 40:
			routes.tick()
			routes.finish()
		check_true(is_nan(routes.floor_at(row["door"] + (row["facing"] as Vector2) * 0.5)) and routes.get_floors_revision() > stamp, "gone with the house")
		_end()


func test_the_drawn_crowd_stands_on_floor_and_steps() -> void:
	_begin()
	var edge := _street(Vector2(-80, 0), Vector2(80, 0)).get_total_width() * 0.5
	_with_lots([Rect2(-15, edge, 30, 40), Rect2(30, edge, 20, 40)])
	var home := _with_porch(Vector2(0, 28), {&"porch_covered": {"connection_side": "start"}})
	_with_house(Vector2(40, 24))
	_graph.build(_network.get_nodes(), _network.get_segments())
	var rig: Object = load("res://tests/test_sim_tier_b.gd").new()
	var service: SimService = rig._spawn_sim(4)
	var stage: Dictionary = rig._spawn_rig(service, 4, Vector3(0, 20, 0))
	var crowd: CrowdRenderer = stage["renderer"]
	var agent: int = rig._add_walkers(service, 1)[0]
	service.get_table().set_plan_position(agent, Vector2(0, 28))
	crowd.sample_now()
	crowd._slots.routes.finish()
	service.get_table().set_plan_position(agent, Vector2(40, 24))
	var on := 0
	for tick in 900:
		crowd.sample_now()
		if tick < 40:
			crowd._slots.routes.finish()
		var slot := 0
		var at := crowd._slots.position[slot]
		var floor_y := PlatformWays.floor_at(home.blueprint, home.transform, at)
		if not is_nan(floor_y):
			on += 1
			check_almost(crowd._slots.ground_y[slot], floor_y, 0.001, "on the boards at %s" % at)
		elif at.y < 20.0:
			check_almost(crowd._slots.ground_y[slot], TerrainService.get_surface_height_at(at.x, at.y), 0.25, "on the ground at %s" % at)
	check_true(on > 20, "he came over the porch: %d" % on)
	rig._free_rig(stage)
	service.free()
	_end()


## kind -> places of what LotGardens put; "walks" are those to the street.
func _garden(lot: int) -> Dictionary:
	var garden: Node3D = preload("res://systems/zoning/LotGardens.gd").new()
	garden.manager = _parcels
	garden._registry = _registry
	garden._layout(_parcels.get_parcels()[lot])
	var out := {"walks": garden._paths.filter(func(walk: PackedVector2Array) -> bool: return walk[1].y < walk[0].y)}
	for batch: Dictionary in garden._batches.values():
		var places: Array = out.get_or_add(batch["kind"], [])
		for pose: Transform3D in batch["transforms"]:
			places.append(Vector2(pose.origin.x, pose.origin.z))
	garden.free()
	return out


func test_the_garden_keeps_out_of_porches_and_decks() -> void:
	for side: String in ["front", "start"]:
		_begin()
		var edge := _street(Vector2(-60, 0), Vector2(60, 0)).get_total_width() * 0.5
		_with_lots([Rect2(-15, edge, 30, 36)])
		var bare := _with_porch(Vector2(0, edge + 12), {})
		var before := _garden(0)
		check_eq((before["walks"] as Array).size(), 1, "a way to the bare door")
		_registry.remove(bare.id)
		var home := _with_porch(Vector2(0, edge + 12), {&"porch_covered": {"connection_side": side, "depth_m": 2.4}, &"deck_raised": {"depth_m": 3.0}})
		var after := _garden(0)
		var foot: Vector2 = PathDoors.of(home).filter(func(door: Dictionary) -> bool: return door.has("way") and door["facing"].y < -0.5)[0]["at"]
		check_eq((after["walks"] as Array).size(), 1, "%s: one walk" % side)
		if not (after["walks"] as Array).is_empty():
			var walk: PackedVector2Array = after["walks"][0]
			check_true(walk[0].distance_to(foot) < 1.1, "%s: from the foot of the steps %s, not %s" % [side, foot, walk[0]])
			for porch: Dictionary in PathDoors.porches(home):
				check_eq(_crossed(walk, porch["rails"]), 0, "%s: through no rail" % side)
		for kind: String in after:
			if kind == "walks" or kind == "post":
				continue
			for spot: Vector2 in after[kind]:
				for porch: Dictionary in PathDoors.porches(home):
					for piece: Dictionary in porch["floors"]:
						check_false(Geometry2D.is_point_in_polygon(spot, piece["outline"]), "%s: a %s in the %s" % [side, kind, porch["type"]])
		check_eq((after.get("mailbox", []) as Array).filter(func(spot: Vector2) -> bool: return spot.y < edge + 5.0).size(), 1, "%s: still a mailbox by the street" % side)
		_end()


func test_a_path_ends_at_the_steps_or_is_refused() -> void:
	_begin()
	_with_lots([Rect2(-15, 8, 30, 44)])
	var home := _with_porch(Vector2(0, 28), {&"porch_covered": {}, &"deck_raised": {"depth_m": 3.0}})
	var rows := PathDoors.porches(home)
	var porch: Dictionary = rows.filter(func(row: Dictionary) -> bool: return row["type"] == "porch")[0]
	var deck: Dictionary = rows.filter(func(row: Dictionary) -> bool: return row["type"] == "deck")[0]
	var foot: Vector2 = porch["access"]["foot"]
	var on := StreetZones.bounds(deck["floors"][0]["outline"]).get_center()
	# Through the deck.
	var through := _plan([on - Vector2(12, 0), on + Vector2(12, 0)], BRICK)
	check_true(not through["ok"] and "deck" in str(through["reason"]), "through the deck: %s" % through.get("reason"))
	# Onto the floor from the side, where a rail stands.
	var shut := _plan([on - Vector2(12, 0), on], BRICK)
	check_true(not shut["ok"] and "steps" in str(shut["reason"]), "up to its rail: %s" % shut.get("reason"))
	# To the porch over its steps: cut at their foot.
	var up := _plan([foot - Vector2(0, 12), porch["access"]["top"] + Vector2(0, 0.6)], BRICK)
	check_true(up["ok"], "to the porch: %s" % up.get("reason"))
	if up["ok"]:
		check_true(RoadCommand.new(_network, up).execute(), "built")
		var line := PathShape.flat(_network.get_segments()[0].control_points)
		check_true(line[-1].distance_to(foot) < 0.5, "it ends at the foot: %s, %s" % [line[-1], foot])
		check_true(PathDoors.is_reached(PathDoors.near(foot, 0.5)[0]["at"]), "and reaches the door")
	# Beside the deck, and past a house without any, as before.
	var free := StreetZones.bounds(deck["rails"]).end.x + 3.5
	check_true(_plan([Vector2(free, 10), Vector2(free, 48)], BRICK)["ok"], "past it: %s" % _plan([Vector2(free, 10), Vector2(free, 48)], BRICK).get("reason"))
	_end()
