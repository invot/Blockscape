extends "res://tests/TestCase.gd"
## Community earthworks (`SiteGrading`): a built community grades the ground. Streets get
## smooth profiles within their grade and level cross-sections; lots get a level pad a
## driveway can reach from the street; ground outside the area and under existing roads is
## left alone; undo puts the ground back without wiping later terrain edits.

const START_BALANCE := 10_000_000
const QUOTE_CENTS := 100_000
const SPACING := 0.78125
const TOLERANCE := 0.02

static var BOUNDARY := PackedVector2Array([
	Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0), Vector2(0.0, 100.0),
])
static var LOT := PackedVector2Array([
	Vector2(40.0, 26.0), Vector2(55.0, 26.0), Vector2(55.0, 60.0), Vector2(40.0, 60.0),
])


class RefusingParcels extends RefCounted:
	func register_batch(_parcels: Array) -> bool:
		return false

	func register_batch_deferred(_parcels: Array) -> bool:
		return false

	func announce_batch(_ids: Array) -> void:
		pass

	func remove_batch_deferred(_ids: Array) -> Array[ZoneParcel]:
		return []

	func remove_batch(_ids: Array) -> Array[ZoneParcel]:
		return []

	func get_parcel(_id: StringName) -> ZoneParcel:
		return null

	func get_parcels() -> Array[ZoneParcel]:
		return []

	func get_revision() -> int:
		return 0


# --- pure maths ---------------------------------------------------------------

func _patch(origin: Vector2, size: Vector2, ground: Callable) -> Dictionary:
	var width := int(ceil(size.x / SPACING)) + 1
	var height := int(ceil(size.y / SPACING)) + 1
	var heights := PackedFloat32Array()
	heights.resize(width * height)
	for row in height:
		for column in width:
			var p := origin + Vector2(column, row) * SPACING
			heights[row * width + column] = float(ground.call(p.x, p.y))
	return {
		"rect": Rect2i(0, 0, width, height), "origin": origin, "spacing": SPACING,
		"width": width, "height": height, "heights": heights,
	}


func _at(patch: Dictionary, heights: PackedFloat32Array, x: float, z: float) -> float:
	var origin: Vector2 = patch["origin"]
	var column := clampi(int(round((x - origin.x) / SPACING)), 0, int(patch["width"]) - 1)
	var row := clampi(int(round((z - origin.y) / SPACING)), 0, int(patch["height"]) - 1)
	return heights[row * int(patch["width"]) + column]


func _street_site(ground_points: PackedVector2Array, lots: Array = [], existing := false) -> Dictionary:
	var a := ground_points[0]
	var b := ground_points[ground_points.size() - 1]
	return {
		"boundary": BOUNDARY,
		"nodes": {&"n0": {"pos": a, "fixed": false}, &"n1": {"pos": b, "fixed": false}},
		"edges": [{
			"key": &"g:h", "a": &"n0", "b": &"n1", "class": &"local", "half_width": 6.0,
			"points": ground_points, "existing": existing,
		}],
		"lots": lots,
	}


func _gentle_bumps(x: float, _z: float) -> float:
	return 5.0 + 0.03 * x + 1.2 * sin(x / 5.0)


func _cross_slope(x: float, z: float) -> float:
	return 5.0 + 0.02 * x + 0.15 * z


func _steep_lot(x: float, z: float) -> float:
	return 5.0 + 0.01 * x + 0.2 * z


func _gentle_lot(x: float, z: float) -> float:
	return 5.0 + 0.01 * x + 0.02 * z


func _road_and_lot(x: float, z: float) -> float:
	return 5.0 + 0.06 * z + 1.0 * sin(x / 7.0)


func test_street_profile_keeps_its_grade_and_meets_both_nodes() -> void:
	var points := PackedVector2Array([Vector2(10.0, 50.0), Vector2(90.0, 50.0)])
	var patch := _patch(Vector2(-10.0, 20.0), Vector2(120.0, 60.0), _gentle_bumps)
	var result := SiteGrading.grade(_street_site(points), patch)
	var profile: Dictionary = result["profiles"][&"g:h"]
	var stations: PackedFloat32Array = profile["stations"]
	var heights: PackedFloat32Array = profile["heights"]
	var worst := 0.0
	var worst_near_ends := 0.0
	var length := float(profile["length"])
	for i in heights.size() - 1:
		var grade := absf(heights[i + 1] - heights[i]) / (stations[i + 1] - stations[i])
		worst = maxf(worst, grade)
		if stations[i + 1] <= 4.0 or stations[i] >= length - 4.0:
			worst_near_ends = maxf(worst_near_ends, grade)
	check_lt(worst, SiteGrading.CLASS_GRADES[&"local"] + 0.002, "no stretch is steeper than a local street's 8 %")
	check_lt(worst_near_ends, SiteGrading.JUNCTION_GRADE + 0.002, "the street is nearly flat where it meets a node")
	var ground := SiteGrading.Lattice.new(patch)
	var bumps := 0.0
	var smooth := 0.0
	for i in range(1, heights.size() - 1):
		var x := 10.0 + stations[i]
		var g0 := ground.sample(x - 2.0, 50.0)
		var g1 := ground.sample(x, 50.0)
		var g2 := ground.sample(x + 2.0, 50.0)
		bumps += absf(g0 - 2.0 * g1 + g2)
		smooth += absf(heights[i - 1] - 2.0 * heights[i] + heights[i + 1])
	check_lt(smooth, bumps * 0.25, "the profile is far smoother than the ground it crosses")
	var start_ground := 0.0
	for k in 9:
		var offset := Vector2.ZERO if k == 0 else Vector2.from_angle(TAU * float(k - 1) / 8.0) * SiteGrading.NODE_RADIUS_M
		start_ground += ground.sample(10.0 + offset.x, 50.0 + offset.y)
	check_almost(heights[0], start_ground / 9.0, 0.001, "the street starts at the mean ground of its node")


func test_a_street_too_steep_for_its_grade_steepens_evenly() -> void:
	var steep := func(x: float, _z: float) -> float: return 2.0 + 0.2 * x
	var points := PackedVector2Array([Vector2(10.0, 50.0), Vector2(90.0, 50.0)])
	var patch := _patch(Vector2(-10.0, 20.0), Vector2(120.0, 60.0), steep)
	var profile: Dictionary = SiteGrading.grade(_street_site(points), patch)["profiles"][&"g:h"]
	var heights: PackedFloat32Array = profile["heights"]
	var stations: PackedFloat32Array = profile["stations"]
	var rising := true
	var worst := 0.0
	for i in heights.size() - 1:
		rising = rising and heights[i + 1] >= heights[i] - 0.0001
		worst = maxf(worst, (heights[i + 1] - heights[i]) / (stations[i + 1] - stations[i]))
	check_true(rising, "a street up a hill never dips on the way")
	check_lt(worst, 0.2 * 1.6, "it climbs no steeper than it has to")
	check_almost(heights[0], 2.0 + 0.2 * 10.0, 0.05, "it still starts at its lower node")
	check_almost(heights[heights.size() - 1], 2.0 + 0.2 * 90.0, 0.05, "and ends at its upper node")


func test_a_street_is_level_from_one_edge_to_the_other() -> void:
	var points := PackedVector2Array([Vector2(10.0, 50.0), Vector2(90.0, 50.0)])
	var patch := _patch(Vector2(-10.0, 20.0), Vector2(120.0, 60.0), _cross_slope)
	var heights: PackedFloat32Array = SiteGrading.grade(_street_site(points), patch)["heights"]
	for x in [25.0, 50.0, 75.0]:
		var low := INF
		var high := -INF
		for z in [45.0, 47.0, 50.0, 53.0, 55.0]:
			var h := _at(patch, heights, x, z)
			low = minf(low, h)
			high = maxf(high, h)
		check_lt(high - low, TOLERANCE, "the street is level across its width at x=%d" % int(x))
	var outside := _at(patch, heights, -8.0, 22.0)
	check_almost(outside, _at(patch, patch["heights"], -8.0, 22.0), 0.0001, "ground well outside the area is untouched")


func test_a_lot_is_levelled_to_a_pad_its_driveway_can_reach() -> void:
	var points := PackedVector2Array([Vector2(10.0, 20.0), Vector2(90.0, 20.0)])
	var lot := {"key": &"lot", "polygon": LOT, "access_edge": &"g:h", "setback_m": 7.6}
	for ground in [_steep_lot, _gentle_lot]:
		var patch := _patch(Vector2(-10.0, -10.0), Vector2(120.0, 90.0), ground)
		var result := SiteGrading.grade(_street_site(points, [lot]), patch)
		var heights: PackedFloat32Array = result["heights"]
		var profile: Dictionary = result["profiles"][&"g:h"]
		var pad := float(result["pads"][&"lot"])
		var street := SiteGrading.profile_height(profile, 47.5 - 10.0)
		check_lt(absf(pad - street), SiteGrading.DRIVEWAY_GRADE * 7.6 + SiteGrading.DRIVEWAY_LIP_M + 0.001,
			"the pad is within a drivable rise of the street")
		var low := INF
		var high := -INF
		for x in [44.0, 47.5, 51.0]:
			for z in [38.0, 46.0, 55.0]:
				var h := _at(patch, heights, x, z)
				low = minf(low, h)
				high = maxf(high, h)
		check_lt(high - low, TOLERANCE, "the lot behind its front yard is one level pad")
		check_almost((low + high) * 0.5, pad, TOLERANCE, "and that pad is the one reported")
		var front := _at(patch, heights, 47.5, 26.5)
		check_lt(absf(front - street), 0.35, "the front yard starts at sidewalk height")
	var gentle := _patch(Vector2(-10.0, -10.0), Vector2(120.0, 90.0), _gentle_lot)
	var natural_mean := 0.0
	var samples := 0
	for x in range(41, 55):
		for z in range(27, 60):
			natural_mean += _gentle_lot(float(x), float(z))
			samples += 1
	natural_mean /= float(samples)
	var gentle_pad := float(SiteGrading.grade(_street_site(points, [lot]), gentle)["pads"][&"lot"])
	check_almost(gentle_pad, natural_mean, 0.05, "on gentle ground the pad is the lot's own mean height")


func test_existing_roads_and_neighbours_keep_their_ground() -> void:
	var points := PackedVector2Array([Vector2(10.0, 50.0), Vector2(90.0, 50.0)])
	var patch := _patch(Vector2(-10.0, 20.0), Vector2(120.0, 60.0), _gentle_bumps)
	var adopted: Dictionary = SiteGrading.grade(_street_site(points, [], true), patch)
	check_false(bool(adopted["changed"]), "an adopted road is not regraded")
	var locked := [{"a": Vector2(-20.0, 30.0), "b": Vector2(120.0, 30.0), "half_width": 4.0}]
	var graded: PackedFloat32Array = SiteGrading.grade(_street_site(points), patch, locked)["heights"]
	for x in [30.0, 50.0, 70.0]:
		check_almost(_at(patch, graded, x, 30.0), _at(patch, patch["heights"], x, 30.0), 0.0001,
			"a neighbouring road's corridor keeps today's ground at x=%d" % int(x))


# --- terrain facade -------------------------------------------------------------

func _canvas(ground: Callable) -> TerrainCanvas:
	var canvas := TerrainCanvas.new()
	canvas.configure(TerrainConfig.new(), false)
	var size := canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(size * size)
	for row in size:
		for column in size:
			var p := canvas.pixel_to_world(float(column), float(row))
			values[row * size + column] = float(ground.call(p.x, p.y))
	canvas.set_height_region(Rect2i(0, 0, size, size), values)
	return canvas


func test_undoing_a_height_patch_keeps_later_edits() -> void:
	var canvas := _canvas(_gentle_bumps)
	TerrainService.register_canvas(canvas)
	var patch := TerrainService.read_height_patch(Rect2(10.0, 10.0, 20.0, 20.0))
	check_false(patch.is_empty(), "a patch reads from the live map")
	var raised: PackedFloat32Array = (patch["heights"] as PackedFloat32Array).duplicate()
	for index in raised.size():
		raised[index] += 1.0
	var token: Variant = TerrainService.write_height_patch(patch, raised)
	check_true(token != null, "writing a changed patch returns an undo token")
	check_almost(TerrainService.get_height_at(20.0, 20.0), _gentle_bumps(20.0, 20.0) + 1.0, 0.01, "the write landed")
	var pixel := canvas.world_to_pixel(20.0, 20.0)
	var spot := canvas.pixel_to_world(round(pixel.x), round(pixel.y))
	canvas.set_height_at(spot.x, spot.y, 30.0)
	var restored := TerrainService.undo_height_patch(token)
	check_eq(restored, raised.size() - 1, "every pixel but the one edited afterwards goes back")
	check_almost(TerrainService.get_height_at(15.0, 15.0), _gentle_bumps(15.0, 15.0), 0.01, "untouched ground is restored")
	check_almost(canvas.get_height_at(spot.x, spot.y), 30.0, 0.01, "the later edit survives the undo")
	check_eq(TerrainService.redo_height_patch(token), raised.size() - 1, "redo writes the same pixels again")
	TerrainService.unregister_canvas(canvas)
	canvas.free()


# --- the commit -----------------------------------------------------------------

var _net: RoadNetwork = null
var _planner: RoadBatchPlanner = null
var _parcels: ParcelManager = null
var _registry: CommunityRegistry = null
var _canvas_node: TerrainCanvas = null
var _ids_before: Dictionary = {}
var _previous_batch: Object = null
var _previous_parcels: Object = null


func _begin() -> void:
	_ids_before = Ids.snapshot()
	Ids.reset()
	GridManager.reset()
	EconomyManager.reset(START_BALANCE)
	CommandStack.clear()
	_previous_batch = ServiceLocator.get_service(&"road_batch")
	_previous_parcels = ServiceLocator.get_service(&"parcels")
	_net = RoadNetwork.new()
	get_tree_root().add_child(_net)
	RoadService.set_network(_net)
	_planner = RoadBatchPlanner.new(_net, RoadProfileLibrary.new(false))
	ServiceLocator.register(&"road_batch", _planner)
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	_registry = CommunityRegistry.new()
	get_tree_root().add_child(_registry)
	_canvas_node = _canvas(_road_and_lot)
	TerrainService.register_canvas(_canvas_node)


func _end() -> void:
	ServiceLocator.unregister(&"road_batch", _planner)
	ServiceLocator.unregister(&"parcels")
	if _previous_batch != null:
		ServiceLocator.register(&"road_batch", _previous_batch)
	if _previous_parcels != null:
		ServiceLocator.register(&"parcels", _previous_parcels)
	for node in [_net, _parcels, _registry]:
		if node != null and is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.free()
	RoadService.set_network(null)
	TerrainService.unregister_canvas(_canvas_node)
	_canvas_node.free()
	CommandStack.clear()
	Ids.restore(_ids_before)


func _plan() -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"community_grading"
	plan.name = "Graded"
	for index in BOUNDARY.size():
		var edge := CommunityEdge.new()
		edge.start = BOUNDARY[index]
		edge.end = BOUNDARY[(index + 1) % BOUNDARY.size()]
		plan.edges.append(edge)
	plan.sanitise()
	return plan


func _evaluation() -> Dictionary:
	var node := func(key: StringName, x: float, z: float) -> Dictionary:
		return {"key": key, "pos": Vector2(x, z), "kind": &"junction", "entry_id": &"",
			"external_node_id": &"", "pinned": false}
	return {
		"ok": true,
		"revision": 3,
		"boundary": BOUNDARY,
		"edge_rows": [],
		"entries": [{
			"id": &"entry_0", "mode": &"road", "linked": true,
			"pos": Vector2(0.0, 20.0), "external_node_id": &"seg_external",
		}],
		"street_graph": {
			"version": 1,
			"nodes": [node.call(&"n0", 10.0, 20.0), node.call(&"n1", 90.0, 20.0)],
			"edges": [{
				"key": &"g:h", "a": &"n0", "b": &"n1", "class": &"local", "profile_id": &"street",
				"is_curve": false, "bulge": 0.0,
				"points": PackedVector2Array([Vector2(10.0, 20.0), Vector2(90.0, 20.0)]),
				"half_width": 6.0, "source": &"generated", "existing_segment_id": &"",
			}],
			"issues": [],
		},
		"blocks": [{"key": &"block_0", "polygon": LOT, "holes": [], "alley": false}],
		"lots": [{
			"key": &"block_0/lot_0", "block_key": &"block_0", "kind": &"lot", "polygon": LOT,
			"frontage_m": 15.0, "depth_m": 34.0, "area_m2": 510.0,
			"frontage_edge": &"g:h", "access_edge": &"g:h", "garage": &"front",
			"setbacks_m": Vector3(7.6, 1.5, 6.1), "zone": 0, "pinned": false,
			"frontage_stretches": [{"edge_key": &"g:h", "kind": &"local", "length_m": 15.0}],
			"issues": [],
		}],
		"paths": [],
		"counts": {"lots": 1, "homes": 1, "street_m": 80.0},
		"quote": {"items": [{"label": "Roads", "cents": QUOTE_CENTS}], "total_cents": QUOTE_CENTS, "revision": 3},
		"orphaned_overrides": [],
		"issues": [],
	}


func _world() -> Dictionary:
	return {
		"bounds": Rect2(-200.0, -200.0, 400.0, 400.0), "plan_id": &"community_grading",
		"lot_width_m": 15.2, "lot_depth_m": 33.5, "communities": [], "community_polygons": [],
		"parcel_polygons": [], "parcel_ids": [], "exclude_parcel_ids": [],
	}


func _command(prepared: Dictionary) -> CommunityCommitCommand:
	var command := CommunityCommitCommand.new()
	command.plan = prepared.get("plan") as CommunityPlan
	command.prepared = prepared
	command.registry = _registry
	return command


func test_building_a_community_grades_its_streets_and_lots() -> void:
	_begin()
	var before := _canvas_node.get_height_bytes()
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation(), _world())
	check_true(bool(prepared.get("ok", false)), "the fixture plan prepares: %s" % prepared.get("reason", ""))
	check_false((prepared.get("site", {}) as Dictionary).is_empty(), "prepare stages the site for grading")
	var started := Time.get_ticks_msec()
	check_true(CommandStack.commit(_command(prepared)), "the commit succeeds")
	var elapsed := Time.get_ticks_msec() - started
	check_lt(float(elapsed), 5000.0, "grading a small community takes well under a few seconds")
	var after := _canvas_node.get_height_bytes()
	check_true(after != before, "building the community moved the ground")

	for x in [20.0, 40.0, 60.0, 80.0]:
		var low := INF
		var high := -INF
		for z in [15.5, 18.0, 20.0, 22.0, 24.5]:
			var h := _canvas_node.get_height_at(x, z)
			low = minf(low, h)
			high = maxf(high, h)
		check_lt(high - low, 0.05, "the street is level across at x=%d" % int(x))
	var previous := _canvas_node.get_height_at(12.0, 20.0)
	var steepest := 0.0
	for step in range(1, 39):
		var x := 12.0 + 2.0 * float(step)
		var h := _canvas_node.get_height_at(x, 20.0)
		steepest = maxf(steepest, absf(h - previous) / 2.0)
		previous = h
	check_lt(steepest, 0.09, "the built street never climbs faster than its grade")
	var pad_low := INF
	var pad_high := -INF
	for x in [44.0, 47.5, 51.0]:
		for z in [40.0, 48.0, 55.0]:
			var h := _canvas_node.get_height_at(x, z)
			pad_low = minf(pad_low, h)
			pad_high = maxf(pad_high, h)
	check_lt(pad_high - pad_low, 0.05, "the lot is a level pad")
	var street := _canvas_node.get_height_at(47.5, 20.0)
	check_lt(absf((pad_low + pad_high) * 0.5 - street), SiteGrading.DRIVEWAY_GRADE * 7.6 + 0.1,
		"the pad is a drivable rise from the street in front of it")
	check_almost(_canvas_node.get_height_at(-30.0, 50.0), _road_and_lot(-30.0, 50.0), 0.01,
		"ground outside the community is untouched")

	check_true(CommandStack.undo(), "undo removes the community")
	check_eq(_canvas_node.get_height_bytes(), before, "undo puts the ground back exactly")
	check_true(CommandStack.redo(), "redo rebuilds it")
	check_eq(_canvas_node.get_height_bytes(), after, "redo grades the same ground again")
	_end()


func test_undo_keeps_terrain_edits_made_after_the_commit() -> void:
	_begin()
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation(), _world())
	check_true(CommandStack.commit(_command(prepared)), "the commit succeeds")
	var pixel := _canvas_node.world_to_pixel(47.5, 48.0)
	var spot := _canvas_node.pixel_to_world(round(pixel.x), round(pixel.y))
	_canvas_node.set_height_at(spot.x, spot.y, 40.0)
	check_true(CommandStack.undo(), "undo removes the community")
	check_almost(_canvas_node.get_height_at(spot.x, spot.y), 40.0, 0.01, "the later edit survives the undo")
	check_almost(_canvas_node.get_height_at(30.0, 20.0), _road_and_lot(30.0, 20.0), 0.01, "the rest of the ground is back")
	_end()


func test_a_refused_commit_leaves_the_ground_alone() -> void:
	_begin()
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.register(&"parcels", RefusingParcels.new())
	var before := _canvas_node.get_height_bytes()
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation(), _world())
	check_false(CommandStack.commit(_command(prepared)), "a refused parcel batch fails the commit")
	check_eq(_canvas_node.get_height_bytes(), before, "the ground is exactly as it was")
	_end()


# --- hand-drawn roads and lots --------------------------------------------------

func _hills(x: float, z: float) -> float:
	return 5.0 + 0.05 * x + 1.0 * sin(x / 7.0) + 0.02 * z


func _ground_point(x: float, z: float) -> Vector3:
	return Vector3(x, _canvas_node.get_height_at(x, z), z)


func _begin_hills() -> void:
	_begin()
	TerrainService.unregister_canvas(_canvas_node)
	_canvas_node.free()
	_canvas_node = _canvas(_hills)
	TerrainService.register_canvas(_canvas_node)


func _draw_road(a: Vector2, b: Vector2) -> RoadCommand:
	var profile := RoadProfileLibrary.new(false).get_profile(&"street")
	var plan := _net.plan_placement(&"", _ground_point(a.x, a.y), _ground_point(b.x, b.y), profile)
	var command := RoadCommand.new(_net, plan)
	check_true(CommandStack.commit(command), "the road is built")
	return command


func _steepest(z: float, from_x: float, to_x: float) -> float:
	var worst := 0.0
	var x := from_x
	while x + 2.0 <= to_x:
		worst = maxf(worst, absf(_canvas_node.get_height_at(x + 2.0, z) - _canvas_node.get_height_at(x, z)) / 2.0)
		x += 2.0
	return worst


func test_a_hand_drawn_road_grades_its_ground_and_undoes() -> void:
	_begin_hills()
	var before := _canvas_node.get_height_bytes()
	check_true(_steepest(20.0, 0.0, 80.0) > 0.12, "the fixture ground is too rough to drive as it is")
	_draw_road(Vector2(0.0, 20.0), Vector2(80.0, 20.0))
	var graded := _canvas_node.get_height_bytes()
	check_true(graded != before, "drawing the road moved the ground")
	check_lt(_steepest(20.0, 2.0, 78.0), 0.09, "the road has a drivable grade")
	check_lt(absf(_canvas_node.get_height_at(40.0, 14.0) - _canvas_node.get_height_at(40.0, 26.0)), 0.05, "and is level across")
	var segment := _net.get_segments()[0]
	var middle := segment.sample_point(segment.get_length() * 0.5)
	check_almost(middle.y, _canvas_node.get_height_at(middle.x, middle.z), 0.3, "the road rests on the new ground, not where the old was")
	check_true(CommandStack.undo(), "undo removes the road")
	check_eq(_canvas_node.get_height_bytes(), before, "and puts the ground back exactly")
	check_true(CommandStack.redo(), "redo builds it again")
	check_eq(_canvas_node.get_height_bytes(), graded, "on the same graded ground")
	_end()


func test_a_new_road_leaves_an_existing_road_at_its_height() -> void:
	_begin_hills()
	_draw_road(Vector2(0.0, 20.0), Vector2(80.0, 20.0))
	var first: Array[float] = []
	for x in [20.0, 30.0, 50.0, 60.0]:
		first.append(_canvas_node.get_height_at(x, 20.0))
	_draw_road(Vector2(40.0, -40.0), Vector2(40.0, 80.0))
	var index := 0
	for x in [20.0, 30.0, 50.0, 60.0]:
		check_almost(_canvas_node.get_height_at(x, 20.0), first[index], 0.02, "the first road is unmoved at x=%d" % int(x))
		index += 1
	var meet := _canvas_node.get_height_at(40.0, 20.0)
	check_lt(absf(_canvas_node.get_height_at(40.0, 30.0) - meet), 1.1, "the new road arrives at the old one's height")
	_end()


func test_a_lot_laid_by_hand_gets_a_level_pad_beside_its_road() -> void:
	_begin_hills()
	_parcels.enforce_communities = false
	_draw_road(Vector2(0.0, 20.0), Vector2(80.0, 20.0))
	var before := _canvas_node.get_height_bytes()
	var parcel := ZoneParcel.new()
	parcel.id = &"lot_hand"
	parcel.assign_polygon(LOT, 0.0)
	var command := ZoneCommand.create(_parcels, parcel)
	check_true(CommandStack.commit(command), "the lot is placed")
	var low := INF
	var high := -INF
	for x in [44.0, 47.5, 51.0]:
		for z in [40.0, 48.0, 55.0]:
			var h := _canvas_node.get_height_at(x, z)
			low = minf(low, h)
			high = maxf(high, h)
	check_lt(high - low, 0.05, "the lot is a level pad")
	var street := _canvas_node.get_height_at(47.5, 20.0)
	check_lt(absf((low + high) * 0.5 - street), SiteGrading.DRIVEWAY_GRADE * SiteGrading.DEFAULT_SETBACK_M + 0.2,
		"within a driveway's reach of the road")
	check_true(CommandStack.undo(), "undo removes the lot")
	check_eq(_canvas_node.get_height_bytes(), before, "and puts the ground back")
	_end()
