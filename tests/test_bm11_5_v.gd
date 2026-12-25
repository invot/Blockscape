extends "res://tests/TestCase.gd"
## BM11.5: what MobilityService.get_walk_route() says about gates, paths, porches and steps, and
## that the people who are drawn go by it. The district is the one of BM6.2b's tests.

const BRICK := PathSurfaces.BRICK
const HOME := Vector2(0, 28)
const OTHER := Vector2(60, 24)

var _rig: Object
var _roads_at := -1


func _begin(ground := Callable()) -> void:
	CommandStack.clear()
	_rig = load("res://tests/test_bm6_2b_r.gd").new()
	_rig._begin(ground)
	_roads_at = -1
	_rig._mobility.set_refresh(func() -> void:
		if RoadService.get_revision() != _roads_at:
			_roads_at = RoadService.get_revision()
			_rig._graph.build(_rig._network.get_nodes(), _rig._network.get_segments()))
	_rig._street(Vector2(-90, 0), Vector2(90, 0))


func _end() -> void:
	CommandStack.clear()
	_rig._end()
	for text: String in _rig._failures:
		_failures.append("%s :: rig%s" % [_current, text])
	_assertions += _rig._assertions
	_rig = null


func _with_fences() -> FenceField:
	_rig._fences = FenceField.new()
	get_tree_root().add_child(_rig._fences)
	_rig._fences.setup()
	return _rig._fences


func _ask(from: Vector2, to: Vector2) -> Dictionary:
	return _rig._mobility.get_walk_route(from, to)


func _flat(route: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point: Vector3 in route["points"]:
		out.append(Vector2(point.x, point.z))
	return out


func _path(points: Array, more := {}) -> bool:
	var plan: Dictionary = _rig._plan(points, BRICK, more)
	return plan["ok"] and CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(_rig._network, plan)))


func _paths() -> Array:
	return _rig._network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_path())


## How often a walk goes through a standing piece of a fence.
func _through_fences(walk: PackedVector2Array, fences: FenceField) -> int:
	var out := 0
	for record in fences.get_fences():
		var points: PackedVector2Array = record["points"]
		var at := PathShape.lengths(points)
		for i in walk.size() - 1:
			for k in points.size() - 1:
				var hit: Variant = Geometry2D.segment_intersects_segment(walk[i], walk[i + 1], points[k], points[k + 1])
				if hit != null and not FenceField.holes_of(record).any(func(hole: Dictionary) -> bool:
						var m: float = at[k] + points[k].distance_to(hit)
						return m > float(hole["from_m"]) - 0.01 and m < float(hole["to_m"]) + 0.01):
					out += 1
	return out


func _gate_of(fences: FenceField) -> Vector2:
	var at: Vector3 = fences.get_links(fences.get_fences()[0]["id"])[0]["position"]
	return Vector2(at.x, at.z)


func _check_open(route: Dictionary, by: Vector2, what: String, fences: FenceField = null) -> void:
	check_true(route["reachable"] and route["blocked"] == &"", "%s: reachable: %s" % [what, route["blocked"]])
	var walk := _flat(route)
	if walk.is_empty():
		return
	check_true(_rig._through(walk, by, 0.7), "%s: by %s: %s" % [what, by, _rig._shown(walk)])
	check_almost(route["metres"], SidewalkGraph.polyline_length(route["points"]), 0.001, "%s: its length" % what)
	if fences != null:
		check_eq(_through_fences(walk, fences), 0, "%s: through no fence: %s" % [what, _rig._shown(walk)])


# --- gates and paths -------------------------------------------------------------------


## A garden closed all round: the gate of its path is the only way in.
func test_a_closed_garden_opens_and_shuts_with_its_path() -> void:
	_begin()
	var fences := _with_fences()
	_rig._with_house(HOME)
	_rig._with_house(OTHER)
	var ring := [Vector2(-12, 14), Vector2(12, 14), Vector2(12, 42), Vector2(-12, 42), Vector2(-12, 14)]
	check_true(CommandStack.commit(fences.build_fence(&"picket", 1.2, PackedVector2Array(ring))), "a fence all round")
	var shut := _ask(HOME, OTHER)
	check_eq([shut["reachable"], shut["blocked"], (shut["points"] as PackedVector3Array).size()], [false, &"start", 0], "no way out")
	var back := _ask(OTHER, HOME)
	check_eq([back["reachable"], back["blocked"]], [false, &"destination"], "and none in")
	var end := _flat(back)[-1]
	check_true(end.y < 14.0 and _through_fences(_flat(back), fences) == 0, "one gets as far as the sidewalk: %s" % end)

	check_true(_path([Vector2(-6, 0), Vector2(-6, 18), Vector2(0, 23.9)]), "a path")
	var first := _gate_of(fences)
	check_almost(first.x, -6.0, 0.3, "with a gate")
	_check_open(_ask(HOME, OTHER), first, "through the gate", fences)
	_check_open(_ask(OTHER, HOME), first, "and back", fences)

	var piece: RoadSegment = _paths()[0]
	check_true(_path([Vector2(6, 0), Vector2(6, 18), Vector2(0, 23.9)], {"piece": piece.id, "widths": PackedFloat32Array([1.6, 1.6, 1.6])}), "the path moves over")
	var second := _gate_of(fences)
	check_true(second.x > first.x + 5.0, "and its gate with it: %s" % second)
	_check_open(_ask(HOME, OTHER), second, "through the moved gate", fences)
	CommandStack.undo()
	_check_open(_ask(HOME, OTHER), first, "undone", fences)
	CommandStack.redo()

	for segment: RoadSegment in _paths():
		check_true(CommandStack.commit(LinkedEdit.wrap(RemoveRoadCommand.new(_rig._network, segment.id))), "the path is deleted")
	check_eq(_ask(HOME, OTHER)["blocked"], &"start", "shut again")
	while _paths().is_empty() and CommandStack.can_undo():
		CommandStack.undo()
	_check_open(_ask(HOME, OTHER), second, "restored", fences)

	# Saved without the gate and with it.
	var open := fences.save_state()
	var none: Array[Dictionary] = []
	fences.replace(fences.get_fences(), none, false)
	check_true(_ask(HOME, OTHER)["reachable"], "without a fence")
	check_eq(fences.load_state(bytes_to_var(var_to_bytes(open))), OK, "loaded")
	_check_open(_ask(HOME, OTHER), second, "after loading", fences)
	_end()


## A garden path that leads nowhere is no way out, and does not hide the real one.
func test_a_path_that_leads_nowhere() -> void:
	_begin()
	var fences := _with_fences()
	_rig._with_lots([Rect2(-20, 8, 40, 45)] as Array[Rect2])
	_rig._with_house(HOME)
	_rig._with_house(OTHER)
	check_true(_path([Vector2(0, 23.9), Vector2(-8, 20)]), "a path within the garden")
	_check_open(_ask(HOME, OTHER), Vector2(0, 24), "over the lawn from its end")
	check_true(CommandStack.commit(fences.build_fence(&"picket", 1.2, PackedVector2Array([Vector2(-14, 14), Vector2(14, 14), Vector2(14, 42), Vector2(-14, 42), Vector2(-14, 14)]))), "a fence all round")
	check_eq(_ask(HOME, OTHER)["blocked"], &"start", "the garden is shut")
	check_eq(_ask(Vector2(-7, 20.4), OTHER)["blocked"], &"start", "for one who stands on that path as well")
	check_true(_ask(HOME, Vector2(-8, 20))["reachable"], "within it one goes about")
	_end()


func test_a_far_gate_is_found() -> void:
	_begin()
	var fences := _with_fences()
	_rig._with_house(HOME)
	_rig._with_house(OTHER)
	var command := fences.build_fence(&"picket", 1.2, PackedVector2Array([Vector2(-60, 14), Vector2(12, 14), Vector2(12, 70), Vector2(-60, 70), Vector2(-60, 14)]))
	check_true(CommandStack.commit(command), "a large garden")
	check_eq(_ask(HOME, OTHER)["blocked"], &"start", "closed")
	check_true(CommandStack.commit(fences.place_gate(command.after[0]["id"], 6.0, &"arch", 1.4)), "a gate 54 m away")
	_check_open(_ask(HOME, OTHER), Vector2(-54, 14), "there", fences)
	_end()


# --- porches, steps, ramps, balconies ---------------------------------------------------


func test_a_porch_without_a_way_down() -> void:
	for way: String in ["none", "stair", "ramp"]:
		_begin()
		_rig._with_house(OTHER)
		var home: BuildingInstance = _rig._with_porch(HOME, {&"porch_open": {"connection": way, "full_width": true}})
		var rails: PackedVector2Array = PathDoors.porches(home)[0]["rails"]
		var out := _ask(HOME, OTHER)
		var into := _ask(OTHER, HOME)
		check_eq([out["reachable"], into["reachable"]], [way != "none", way != "none"], "%s: %s, %s" % [way, out["blocked"], into["blocked"]])
		for route: Dictionary in [out, into]:
			check_eq(_rig._crossed(_flat(route), rails), 0, "%s: through no rail" % way)
		if way == "none":
			check_eq([out["blocked"], into["blocked"]], [&"start", &"destination"], "said which end")
		else:
			var foot: Vector2 = PathDoors.porches(home)[0]["access"]["foot"]
			_check_open(out, foot, way)
			_check_open(into, foot, way)
		_end()


func test_steps_on_a_slope() -> void:
	_begin(func(x: float, z: float) -> float: return maxf(z - 8.0, 0.0) * 0.06 + x * 0.02)
	_rig._with_house(OTHER)
	var home: BuildingInstance = _rig._with_porch(HOME, {&"porch_covered": {"connection_side": "start"}})
	var foot: Vector2 = PathDoors.porches(home)[0]["access"]["foot"]
	var route := _ask(HOME, OTHER)
	_check_open(route, foot, "down the steps")
	for point: Vector3 in route["points"]:
		var at := Vector2(point.x, point.z)
		var floor_y := PlatformWays.floor_at(home.blueprint, home.transform, at)
		check_almost(point.y, TerrainService.get_surface_height_at(at.x, at.y) if is_nan(floor_y) else floor_y, 0.01, "stands on what is there at %s" % at)
	_end()


## A deck built over a standing path (BM11.4): nobody follows the path through its rails, and
## what is left of the path on both sides is still used.
func test_a_deck_over_a_path() -> void:
	_begin()
	_rig._with_house(OTHER)
	var line := [Vector2(20, 0), Vector2(20, 33), Vector2(-20, 33), Vector2(-20, 80)]
	check_true(_path(line), "a public path behind the house to be")
	var to := Vector2(-20, 79)
	check_true(_rig._through(_flat(_ask(OTHER, to)), Vector2(0, 33), 0.3), "along it")
	var home: BuildingInstance = _rig._with_porch(HOME, {&"deck_raised": {"width_m": 6.0, "depth_m": 4.0}})
	var rails := PackedVector2Array()
	for porch: Dictionary in PathDoors.porches(home):
		rails.append_array(porch["rails"])
	check_true(_rig._crossed(PackedVector2Array(line), rails) > 0, "the deck lies over it: %s" % rails)
	var route := _ask(OTHER, to)
	var walk := _flat(route)
	check_true(route["reachable"], "one still gets there: %s" % route["blocked"])
	check_eq(_rig._crossed(walk, rails), 0, "through no rail: %s" % _rig._shown(walk))
	check_eq(_rig._inside(walk, HOME), 0.0, "nor the house")
	_end()


func test_a_balcony_is_no_way_out() -> void:
	_begin()
	_rig._with_house(OTHER)
	var bare: BuildingInstance = _rig._with_porch(HOME, {})
	var before := _ask(HOME, OTHER)
	_rig._registry.remove(bare.id)
	var home: BuildingInstance = _rig._with_porch(HOME, {&"balcony_wide": {}})
	var rows := PathDoors.porches(home)
	check_true(rows.size() == 1 and int(rows[0]["level"]) == 1 and (rows[0]["access"] as Dictionary).is_empty(), "a balcony upstairs, nothing leads down")
	var after := _ask(HOME, OTHER)
	check_true(before["reachable"] and after["reachable"], "the front door stays the way out")
	check_eq(after["points"], before["points"], "the same way as without it")
	_end()


# --- streets ---------------------------------------------------------------------------


## Six shops wall to wall at the sidewalk, on both sides of a street with a crossing road.
func test_a_shopping_street() -> void:
	_begin()
	var half: float = _rig._network.get_segments()[0].get_total_width() * 0.5
	var shops := PackedVector2Array()
	for i in 6:
		shops.append(Vector2(-60 + i * 8.0, half + 4.4))
		_rig._with_house(shops[i])
	for i in 6:
		for k in range(i + 1, 6):
			var route := _ask(shops[i], shops[k])
			_check_open(route, shops[k] - Vector2(0, 4), "shop %d to %d" % [i, k])
			var walk := _flat(route)
			for other in 6:
				if other != i and other != k:
					check_eq(_rig._inside(walk, shops[other]), 0.0, "through no other shop: %s" % _rig._shown(walk))
			check_eq(_rig._on_asphalt(walk), Vector2.ZERO, "on the sidewalk")
	_end()


## Garden paths are for feet: cars never get one, the network that measures is unchanged.
func test_paths_are_not_for_cars() -> void:
	_begin()
	_rig._with_lots([Rect2(-15, 8, 30, 45)] as Array[Rect2])
	_rig._with_house(HOME)
	var lanes := LaneGraph.new()
	var nodes := func() -> int:
		lanes.build(_rig._network.get_nodes(), _rig._network.get_segments())
		return lanes.get_edge_count()
	var before: int = nodes.call()
	check_true(_path([Vector2(3, 0), Vector2(3, 18), Vector2(0, 23.9)]), "a path")
	var streets: int = _rig._network.get_segments().size() - _paths().size()
	check_eq(nodes.call(), before * streets, "lanes on streets only")
	for segment: RoadSegment in _paths():
		check_true(segment.is_private() and segment.profile.is_path(), "a private path")
	_end()


## The root answers for the edit of this very frame, and does the work once.
func test_an_edit_is_known_at_once() -> void:
	_begin()
	_rig._with_house(HOME)
	_rig._with_house(OTHER)
	ServiceLocator.unregister(&"mobility", _rig._mobility)
	var root := MobilityRoot.new()
	get_tree_root().add_child(root)
	var service := root.get_service()
	var graph := root.get_sidewalk_graph()
	check_true(service.get_walk_route(HOME, OTHER)["reachable"], "by the street")
	var revision := graph.get_revision()
	check_true(_path([Vector2(-6, 0), Vector2(-6, 18), Vector2(0, 23.9)]), "a path")
	var walk := _flat(service.get_walk_route(HOME, OTHER))
	check_true(_rig._through(walk, Vector2(-6, 14), 0.8) or _rig._through(walk, Vector2(-3, 21), 1.5), "along the new path: %s" % _rig._shown(walk))
	check_eq(graph.get_revision(), revision + 1, "one rebuild")
	root.call("_rebuild_deferred")
	check_eq(graph.get_revision(), revision + 1, "and no second one")
	for segment: RoadSegment in _rig._network.get_segments():
		CommandStack.commit(RemoveRoadCommand.new(_rig._network, segment.id))
	check_eq(service.get_walk_route(HOME, OTHER)["blocked"], &"no_way", "no street, no way")
	root.free()
	ServiceLocator.register(&"mobility", _rig._mobility)
	_end()


# --- the people who are drawn -----------------------------------------------------------


func _run(crowd: CrowdProjection, ticks: int, rails: PackedVector2Array, slot: int) -> int:
	var crossed := 0
	for i in ticks:
		var before := crowd.position[slot]
		crowd.advance(0.05)
		if i % 20 == 13:
			crowd.routes.finish()
		if before != crowd.position[slot]:
			crossed += _rig._crossed(PackedVector2Array([before, crowd.position[slot]]), rails)
	return crossed


func test_nobody_walks_through_the_rail() -> void:
	_begin()
	_rig._with_house(OTHER)
	var home: BuildingInstance = _rig._with_porch(HOME, {&"porch_open": {"connection": "none", "full_width": true}})
	var rails: PackedVector2Array = PathDoors.porches(home)[0]["rails"]
	_rig._mobility._refresh.call()
	var crowd := CrowdProjection.new()
	crowd.setup(4)
	var inside := crowd.bind(0, HOME, 0, 1.35)
	var outside := crowd.bind(1, OTHER, 0, 1.35)
	crowd.advance(0.05)
	crowd.routes.finish()
	crowd.set_plan(inside, OTHER)
	crowd.set_plan(outside, HOME)
	var crossed := _run(crowd, 1600, rails, outside)
	check_eq(crowd.position[inside], HOME, "he who can't get out stays in")
	var waits := crowd.position[outside]
	check_true(crossed == 0 and crowd.moved[outside] == 0.0 and waits.distance_to(HOME) < 25.0 and waits.y < 20.0, "the other waits outside: %s" % waits)
	var spots := {}
	for agent in range(8, 16):
		var side := 0.15 + 0.85 * float(posmod(agent * 53 + 7, 101)) / 100.0
		spots[_rig._walk(crowd.routes, OTHER, HOME, side)[-1].snappedf(0.25)] = true
	check_eq(_rig._walk(crowd.routes, waits, HOME, 0.5).size(), 1, "who waits is not sent closer again and again")
	check_true(spots.size() >= 6, "eight who wait do not stand on one spot: %s" % [spots.keys()])
	# He is called elsewhere, comes again, and then there are steps.
	crowd.set_plan(outside, OTHER)
	crossed = _run(crowd, 200, rails, outside)
	check_true(crowd.position[outside].distance_to(waits) > 5.0, "he goes on from there")
	crowd.set_plan(outside, HOME)
	_run(crowd, 1200, rails, outside)
	_rig._registry.remove(home.id)
	EventBus.building_removed.emit(home.id)
	home = _rig._with_porch(HOME, {&"porch_open": {"connection": "stair", "full_width": true}})
	rails = PathDoors.porches(home)[0]["rails"]
	crossed = _run(crowd, 2400, rails, outside)
	check_eq([crossed, crowd.position[outside].distance_to(HOME) < 0.1, crowd.position[inside].distance_to(OTHER) < 0.1], [0, true, true], "both set off by the steps")
	_end()


## After an edit those who stand where it was follow the ground, however long the line is.
func test_feet_follow_an_edit() -> void:
	_begin()
	var tier: Object = load("res://tests/test_sim_tier_b.gd").new()
	var service: SimService = tier._spawn_sim(400)
	var stage: Dictionary = tier._spawn_rig(service, 400, Vector3(0, 20, 0))
	var crowd: CrowdRenderer = stage["renderer"]
	var agents: Array = tier._add_walkers(service, 400)
	for i in agents.size():
		service.get_table().set_plan_position(agents[i], Vector2(-60 + (i % 40) * 3.0, 20.0 + i / 40 * 4.0))
	for tick in 60:
		crowd.sample_now()
	_rig._shape(func(x: float, _z: float) -> float: return 1.5 if x > 0.0 else 0.0)
	var most := 0
	for tick in 80:
		crowd.sample_now()
		most = maxi(most, crowd._line.size())
	check_true(crowd._line.is_empty(), "the line is gone, longest %d" % most)
	for slot in crowd._slots.high_water:
		var at := crowd._slots.position[slot]
		check_almost(crowd._slots.ground_y[slot], TerrainService.get_surface_height_at(at.x, at.y), 0.001, "on the new ground at %s" % at)
	# A path: only who stands there is asked for.
	check_true(_path([Vector2(-30, 24), Vector2(-10, 24)]), "a path under some")
	_rig._canvas.relief.follow()
	crowd.sample_now()
	check_true(not crowd._touched_ground.is_empty() and crowd._is_touched(Vector2(-20, 24)) and not crowd._is_touched(Vector2(40, 40)), "the place is known: %s" % [crowd._touched_ground])
	for tick in 30:
		crowd.sample_now()
	var raised := 0
	for slot in crowd._slots.high_water:
		var at := crowd._slots.position[slot]
		raised += int(absf(TerrainService.get_height_at(at.x, at.y) - crowd._slots.ground_y[slot]) > 0.02)
		check_almost(crowd._slots.ground_y[slot], TerrainService.get_surface_height_at(at.x, at.y), 0.001, "on the path or beside it at %s" % at)
	check_true(raised >= 5, "%d stand on it" % raised)
	tier._free_rig(stage)
	service.free()
	_end()
