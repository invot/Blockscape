extends "res://tests/TestCase.gd"
## BM5.5: one path id, one table of surfaces, one charge and one undo. A path edit is
## replayed over a real terrain with real planting, and everything it touched is compared
## with how it was: ground, graph, plants, id supply and money.

const EYE := Vector3(0, 6, 0)

var _holder: Node3D
var _canvas: TerrainCanvas
var _cover: GroundCover
var _network: RoadNetwork
var _old := {}


func _begin() -> void:
	_old = {"network": RoadService.get_network(), "ids": Ids.snapshot(),
		"canvas": TerrainService.get_canvas(), "district": GridManager.district_settings(),
		"funds": EconomyManager.is_infinite_funds}
	for key: StringName in [&"buildings", &"parcels", &"ground_cover"]:
		_old[key] = ServiceLocator.get_service(key)
		if _old[key] != null:
			ServiceLocator.unregister(key, _old[key])
	Ids.reset()
	GridManager.configure_district({})
	EconomyManager.reset()
	EconomyManager.is_infinite_funds = false
	CommandStack.clear()
	_network = RoadNetwork.new()
	RoadService.set_network(_network)
	_canvas = TerrainCanvas.new()
	_canvas.configure(null, false)
	_canvas.generate_landscape(TerrainCanvas.LANDSCAPE_SEED, false)
	TerrainService.register_canvas(_canvas)
	_holder = Node3D.new()
	get_tree_root().add_child(_holder)
	_cover = GroundCover.new()
	_cover.canvas = _canvas
	_holder.add_child(_cover)
	_cover.set_process(false)


func _end() -> void:
	CommandStack.clear()
	_holder.free()
	TerrainService.unregister_canvas(_canvas)
	_canvas.free()
	RoadService.set_network(_old["network"] if is_instance_valid(_old["network"]) else null)
	_network.free()
	if is_instance_valid(_old["canvas"]):
		TerrainService.register_canvas(_old["canvas"])
	for key: StringName in [&"buildings", &"parcels", &"ground_cover"]:
		if is_instance_valid(_old[key]):
			ServiceLocator.register(key, _old[key])
	GridManager.configure_district(_old["district"])
	EconomyManager.reset()
	EconomyManager.is_infinite_funds = _old["funds"]
	Ids.restore(_old["ids"])


func _ground(x: float, z: float) -> Vector3:
	return Vector3(x, TerrainService.get_height_at(x, z), z)


func _path_profile() -> RoadProfile:
	return RoadProfileLibrary.new(false).get_profile(&"walkway").copy()


func _plan(from: Vector2, to: Vector2) -> Dictionary:
	return _network.plan_placement(&"", _ground(from.x, from.y), _ground(to.x, to.y), _path_profile())


## Everything a path edit can touch, as it is now.
func _world() -> Dictionary:
	_canvas.protection.update()
	_cover.flush(EYE)
	var plants := {}
	for x in range(-2, 2):
		for z in range(-2, 2):
			plants[Vector2i(x, z)] = _cover.get_tile_plants(Vector2i(x, z)).duplicate(true)
	var side := _canvas.get_resolution()
	return {
		"ground": _canvas.get_region_bytes(Rect2i(0, 0, side, side)),
		"graph": _network.capture_state(),
		"plants": plants,
		"money": EconomyManager.get_balance_cents(),
	}


func _check_same(got: Dictionary, want: Dictionary, when: String) -> void:
	check_true(got["ground"] == want["ground"], "%s: the ground is byte for byte the same" % when)
	check_eq(first_difference(got["graph"], want["graph"], "graph"), "", "%s: same graph and ids" % when)
	check_true(got["plants"] == want["plants"], "%s: the same plants stand" % when)
	check_eq(got["money"], want["money"], "%s: same balance" % when)


# --- the table --------------------------------------------------------------

func test_every_surface_has_a_complete_row_in_the_planned_range() -> void:
	var ranges := {
		PathSurfaces.DIRT: [-0.06, -0.03], PathSurfaces.GRAVEL: [0.0, 0.02],
		PathSurfaces.BRICK: [0.03, 0.05], PathSurfaces.CONCRETE: [0.04, 0.08],
		PathSurfaces.FLAGSTONE: [0.02, 0.05], PathSurfaces.BOARDWALK: [0.10, 0.35],
		PathSurfaces.STEPPING_STONES: [0.02, 0.04],
	}
	check_eq(PathSurfaces.IDS.size(), 7, "seven surfaces")
	check_eq(PathSurfaces.ROWS.size(), 7, "and no row that is not offered")
	var ranks := {}
	for id in PathSurfaces.IDS:
		var row := PathSurfaces.row(id)
		var limits: Array = ranges[id]
		var offset := float(row["offset_m"])
		check_true(offset >= limits[0] and offset <= limits[1], "%s: %.3f m is in the plan's range" % [id, offset])
		check_true(row["cents_per_m2"] is int and row["cents_per_m2"] > 0, "%s has a price in cents" % id)
		check_false((row["edges"] as Array).is_empty(), "%s has an edge" % id)
		check_true(row["width_m"] >= PathSurfaces.WIDTH_MIN_M and row["width_m"] <= PathSurfaces.WIDTH_MAX_M,
			"%s starts at a legal width" % id)
		ranks[row["rank"]] = true
	check_eq(ranks.size(), 7, "no two surfaces share a rank")


func test_unknown_and_legacy_surfaces_are_plain_paths() -> void:
	for id: StringName in [PathSurfaces.LEGACY, &"marble_from_the_future"]:
		check_false(PathSurfaces.has(id), "'%s' has no row" % id)
		check_eq(PathSurfaces.label(id), "Path", "'%s' has a name" % id)
		check_eq(PathSurfaces.cost_cents(id, 10.0), 0, "'%s' keeps the profile's price" % id)
		check_eq(PathSurfaces.edge_or_default(id, &"x"), &"x", "'%s' keeps its stored edge" % id)
		check_true(PathSurfaces.covers(id, &"seg_9", PathSurfaces.DIRT, &"path_1"), "'%s' is a raised slab: dirt does not cover it" % id)
	check_eq(PathSurfaces.edge_or_default(PathSurfaces.GRAVEL, PathSurfaces.EDGE_BORDER),
		PathSurfaces.EDGE_SOFT, "gravel never gets a border")


func test_the_cross_section_ends_where_it_should() -> void:
	for id in PathSurfaces.IDS:
		var reach := 0.8 + float(PathSurfaces.row(id)["feather_m"])
		check_almost(PathSurfaces.cross_weight(id, 0.0, 0.8), 1.0, 0.0001, "%s: full in the middle" % id)
		check_almost(PathSurfaces.cross_weight(id, reach + 0.001, 0.8), 0.0, 0.0001, "%s: gone outside" % id)
		check_almost(PathSurfaces.cross_weight(id, 0.5, 0.8), PathSurfaces.cross_weight(id, -0.5, 0.8),
			0.0001, "%s: both sides alike" % id)
		check_almost(PathSurfaces.cross_weight(id, 0.0, 0.0), 0.0, 0.0001, "%s: no width, no path" % id)
		var last := 1.0
		for step in 60:
			var weight := PathSurfaces.cross_weight(id, reach * step / 59.0, 0.8)
			check_true(weight <= last + 0.0001, "%s: never rises towards the edge" % id)
			if PathSurfaces.is_drawn_by_terrain(id):
				check_lt(last - weight, 0.06, "%s: no step in the slope" % id)
			last = weight


func test_one_path_wins_a_crossing_whatever_the_order() -> void:
	for a in PathSurfaces.IDS:
		for b in PathSurfaces.IDS:
			check_ne(PathSurfaces.covers(a, &"path_2", b, &"path_9"),
				PathSurfaces.covers(b, &"path_9", a, &"path_2"), "%s against %s has one winner" % [a, b])
	check_true(PathSurfaces.covers(&"brick", &"path_9", &"brick", &"path_10"), "the older path wins between equals")
	check_true(PathSurfaces.covers(&"brick", &"path_9", &"dirt", &"path_1"), "paving covers dirt, however old")


# --- one step ---------------------------------------------------------------

func test_a_crossing_and_its_undo_restore_everything() -> void:
	_begin()
	var start := _world()
	check_true(CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(-12, 3), Vector2(12, 3)))), "first path")
	var one := _world()
	check_true(one["ground"] == start["ground"], "a path leaves the stored ground alone")
	check_true(one["plants"] != start["plants"], "plants make room for it")
	var plan := _plan(Vector2(2, -12), Vector2(2, 14))
	var charge := int(plan["charge_cents"])
	check_true(CommandStack.commit(RoadCommand.new(_network, plan)), "second path across the first")
	var two := _world()
	check_eq(_network.get_segment_count(), 4, "four pieces meet at the crossing")
	check_eq(one["money"] - two["money"], charge, "charged once, exactly as quoted")
	check_eq(CommandStack.get_undo_count(), 2, "two gestures, two steps")
	check_true(two["ground"] == start["ground"], "still the original ground")

	for round in 3:
		check_true(CommandStack.undo(), "undo the crossing")
		_check_same(_world(), one, "crossing undone, round %d" % round)
		check_true(CommandStack.redo(), "redo the crossing")
		_check_same(_world(), two, "crossing redone, round %d" % round)
	CommandStack.undo()
	CommandStack.undo()
	_check_same(_world(), start, "both undone")
	_end()


func test_an_undone_id_is_not_given_to_another_path() -> void:
	_begin()
	CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(-12, 3), Vector2(12, 3))))
	var gone := _network.get_segments()[0].id
	CommandStack.undo()
	CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(-12, 8), Vector2(12, 8))))
	check_ne(_network.get_segments()[0].id, gone, "a new path has a new id")
	_end()


func test_a_replacement_is_one_step_and_moves_nothing() -> void:
	_begin()
	CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(-12, 3), Vector2(12, 3))))
	var before := _world()
	var segment := _network.get_segments()[0]
	var points := segment.control_points.duplicate()
	var wider := _path_profile()
	wider.sidewalk_l = 2.0
	wider.sidewalk_r = 2.0
	wider.recompute_cost()
	var length := segment.get_length()
	var extra := wider.get_cost_cents(length) - segment.profile.get_cost_cents(length)
	check_true(CommandStack.commit(RoadCommand.new(_network, {
		"ok": true, "replace_profile": true, "edited_id": segment.id,
		"source_revision": _network.get_revision(), "profile": wider,
		"length_m": length, "charge_cents": extra,
	})), "replaced")
	var after := _world()
	var changed := _network.get_segments()[0]
	check_eq(changed.id, segment.id, "the piece keeps its id")
	check_true(changed.control_points == points, "no control point moved")
	check_eq(before["money"] - after["money"], extra, "only the difference is paid")
	check_true(after["ground"] == before["ground"], "nothing sinks")
	check_true(CommandStack.undo(), "one undo")
	_check_same(_world(), before, "replacement undone")
	_end()


func test_a_refusal_changes_nothing_at_all() -> void:
	_begin()
	CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(-12, 3), Vector2(12, 3))))
	var before := _world()
	var ids := Ids.snapshot()
	var steps := CommandStack.get_undo_count()
	var plan := _plan(Vector2(2, -12), Vector2(2, 14))
	check_true(plan["ok"], "a good plan, planned without taking an id")
	EconomyManager.deduct(EconomyManager.get_balance_cents() - 1, "test")
	before["money"] = 1
	check_false(CommandStack.commit(RoadCommand.new(_network, plan)), "no money, no path")
	_check_same(_world(), before, "refused for money")
	check_eq(Ids.snapshot(), ids, "no id was used up")
	check_false(CommandStack.commit(RoadCommand.new(_network, {"ok": false, "reason": "x"})), "a bad plan")
	_check_same(_world(), before, "refused plan")
	check_eq(CommandStack.get_undo_count(), steps, "a refusal is no step")
	_end()


func test_erasing_one_piece_is_free_and_reversible() -> void:
	_begin()
	CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(-12, 3), Vector2(12, 3))))
	CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(2, -12), Vector2(2, 14))))
	var before := _world()
	var gone := _network.get_segments()[0].id
	check_true(CommandStack.commit(RemoveRoadCommand.new(_network, gone)), "erased")
	var after := _world()
	check_eq(_network.get_segment_count(), 3, "the other three pieces stay")
	check_true(_network.get_segment(gone) == null, "the piece is gone")
	check_eq(after["money"], before["money"], "no charge, no refund")
	check_true(after["ground"] == before["ground"], "the ground was never changed")
	CommandStack.undo()
	_check_same(_world(), before, "erasure undone")
	_end()


func test_a_failed_group_takes_its_path_back() -> void:
	_begin()
	var before := _world()
	CommandStack.begin_group(&"path_and_more")
	check_true(CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(-12, 3), Vector2(12, 3)))), "path stands")
	check_false(CommandStack.commit(EditorCommand.new(&"refuses")), "the next part refuses")
	CommandStack.end_group()
	_check_same(_world(), before, "group rolled back")
	check_eq(CommandStack.get_undo_count(), 0, "and left no step")
	_end()


# --- saves ------------------------------------------------------------------

func test_a_district_without_profile_metadata_loads() -> void:
	_begin()
	CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(-12, 3), Vector2(12, 3))))
	var state := _network.capture_state().duplicate(true)
	var row: Dictionary = state["segments"][0]
	var id := StringName(row["id"])
	for missing: Variant in [null, {}, {"id": "walkway", "kind": RoadProfile.Kind.WALKWAY}]:
		if missing == null:
			row.erase("profile")
		else:
			row["profile"] = missing
		check_eq(RoadService.load_state(state.duplicate(true)), OK, "loads with profile %s" % str(missing))
		var segment := _network.get_segment(id)
		check_true(segment != null, "the piece is there")
		if segment == null:
			continue
		check_almost(segment.get_length(), 24.0, 0.5, "with its line")
		RoadService.query_edges_in_rect(Rect2(-50, -50, 100, 100))
		RoadService.nearest_segment(Vector2(0, 3))
		check_eq(_network.capture_state()["segments"].size(), 1, "and can be saved again")
	_end()


func test_ids_go_on_after_a_load() -> void:
	_begin()
	CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(-12, 3), Vector2(12, 3))))
	var state := _network.capture_state()
	var known := _network.get_segments()[0].id
	Ids.reset()
	RoadService.load_state(state)
	CommandStack.commit(RoadCommand.new(_network, _plan(Vector2(-12, 8), Vector2(12, 8))))
	check_eq(_network.get_segment_count(), 2, "two paths")
	check_true(_network.get_segment(known) != null, "the loaded one was not overwritten")
	_end()


# --- with the real path provider --------------------------------------------

## _begin() plus the ribbons of the road graph, as RoadRoot publishes them.
func _provide() -> PathRibbons:
	_begin()
	_old["paths"] = ServiceLocator.get_service(&"path_surfaces")
	if _old["paths"] != null:
		ServiceLocator.unregister(&"path_surfaces", _old["paths"])
	var ribbons := PathRibbons.new()
	ribbons.setup(_network)
	ServiceLocator.register(&"path_surfaces", ribbons)
	EventBus.road_network_changed.connect(ribbons.refresh)
	return ribbons


func _withdraw(ribbons: PathRibbons) -> void:
	CommandStack.clear()
	EventBus.road_network_changed.disconnect(ribbons.refresh)
	ServiceLocator.unregister(&"path_surfaces", ribbons)
	ribbons.close()
	if is_instance_valid(_old["paths"]):
		ServiceLocator.register(&"path_surfaces", _old["paths"])
	_end()


func _stroke(surface: StringName, grips: Array) -> Dictionary:
	return PathPlan.stroke(_network, {"grips": PackedVector2Array(grips), "surface": surface, "width": 1.6, "curved": true})


func _walked() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for z in range(-16, 17, 2):
		for x in range(-16, 17, 2):
			out.append(TerrainService.get_surface_height_at(x + 0.3, z + 0.1))
	return out


func test_all_surfaces_crossed_go_back_and_forth_exactly() -> void:
	var ribbons := _provide()
	var worlds := [_world()]
	var walks := [_walked()]
	for i in PathSurfaces.IDS.size():
		var z := -12.0 + i * 4.0
		var plan := _stroke(PathSurfaces.IDS[i], [Vector2(-14, z), Vector2(0, z + 1.0), Vector2(14, z)])
		var funds := EconomyManager.get_balance_cents()
		check_true(CommandStack.commit(RoadCommand.new(_network, plan)), "%s drawn" % PathSurfaces.IDS[i])
		check_eq(funds - EconomyManager.get_balance_cents(), int(plan["charge_cents"]), "%s: charged what was quoted" % PathSurfaces.IDS[i])
		worlds.append(_world())
		walks.append(_walked())
	check_true(CommandStack.commit(RoadCommand.new(_network, _stroke(PathSurfaces.CONCRETE, [Vector2(-5, -15), Vector2(-4, 15)]))), "one across all")
	worlds.append(_world())
	walks.append(_walked())
	check_true(CommandStack.commit(RemoveRoadCommand.new(_network, _network.get_segments()[0].id)), "one piece erased")
	worlds.append(_world())
	walks.append(_walked())
	for round in 2:
		while CommandStack.get_undo_count() > 0:
			CommandStack.undo()
			_check_same(_world(), worlds[CommandStack.get_undo_count()], "undo %d" % CommandStack.get_undo_count())
			check_true(_walked() == walks[CommandStack.get_undo_count()], "walked as before")
		while CommandStack.get_redo_count() > 0:
			CommandStack.redo()
			_check_same(_world(), worlds[CommandStack.get_undo_count()], "redo %d" % CommandStack.get_undo_count())
			check_true(_walked() == walks[CommandStack.get_undo_count()], "walked as before")
	_withdraw(ribbons)


func test_a_path_may_fail_at_any_of_its_crossings() -> void:
	var ribbons := _provide()
	for i in 3:
		CommandStack.commit(RoadCommand.new(_network, _stroke([PathSurfaces.DIRT, PathSurfaces.BRICK, PathSurfaces.BOARDWALK][i],
			[Vector2(-14, -8.0 + i * 8.0), Vector2(14, -8.0 + i * 8.0)])))
	var before := _world()
	var walk := _walked()
	var ids := Ids.snapshot()
	var plan := _stroke(PathSurfaces.FLAGSTONE, [Vector2(0, -15), Vector2(1, 15)])
	check_eq(plan["stops"].size(), 5, "two ends and three crossings")
	for i in plan["stops"].size():
		var broken := plan.duplicate(true)
		broken["profile"] = plan["profile"]
		broken["stops"][i]["host" if broken["stops"][i].has("host") else "node"] = &"nowhere"
		check_false(CommandStack.commit(RoadCommand.new(_network, broken)), "fails at stop %d" % i)
		_check_same(_world(), before, "failed at stop %d" % i)
		check_true(_walked() == walk, "walked as before")
		check_eq(Ids.snapshot(), ids, "no id used up")
	check_eq(CommandStack.get_undo_count(), 3, "failures are no steps")
	plan = _stroke(PathSurfaces.FLAGSTONE, [Vector2(0, -15), Vector2(1, 15)])
	check_true(CommandStack.commit(RoadCommand.new(_network, plan)), "asked again, it goes through")
	_withdraw(ribbons)


func test_a_loaded_network_loads_a_second_time_unchanged() -> void:
	var ribbons := _provide()
	CommandStack.commit(RoadCommand.new(_network, _stroke(PathSurfaces.BRICK, [Vector2(-14, 0), Vector2(14, 2)])))
	CommandStack.commit(RoadCommand.new(_network, _stroke(PathSurfaces.GRAVEL, [Vector2(0, -14), Vector2(2, 14)])))
	var state := _network.capture_state().duplicate(true)
	var walk := _walked()
	for i in 2:
		check_eq(RoadService.load_state(state.duplicate(true)), OK, "load %d" % (i + 1))
		ribbons.refresh()
		check_eq(first_difference(_network.capture_state(), state, "graph"), "", "same graph after load %d" % (i + 1))
		check_true(_walked() == walk, "same heights after load %d" % (i + 1))
	_withdraw(ribbons)
