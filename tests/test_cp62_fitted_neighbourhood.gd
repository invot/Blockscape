extends "res://tests/TestCase.gd"
## Fitted neighbourhoods: lots fill the drawn area and match in size, every street is part
## of one network, and that network is joined to the road outside when it is built.
##
## The layout half runs `PlanEvaluator` alone. The build half commits through the real
## session, HUD host, road network and parcel manager, beside a real avenue.

const LOT_FIT := preload("res://systems/building_editor/SandboxLotFit.gd")
const PATTERNS: Array[StringName] = [&"grid", &"curving", &"courts", &"mixed"]
const AVENUE_Z := 70.0

var _root: CommunityRoot = null
var _hud: CommunityPlannerHudHost = null
var _net: RoadNetwork = null
var _planner: RoadBatchPlanner = null
var _parcels: ParcelManager = null
var _previous_batch: Object = null
var _previous_parcels: Object = null
var _ids_before: Dictionary = {}


# --- layout ------------------------------------------------------------------


func test_lots_fill_the_area_and_match_in_size() -> void:
	# [width, depth, largest allowed spread of lot areas on a grid]
	for size in [[160.0, 105.0, 0.15], [90.0, 75.0, 0.15], [120.0, 100.0, 0.15], [240.0, 180.0, 0.15]]:
		for pattern in PATTERNS:
			var label := "%dx%d %s" % [int(size[0]), int(size[1]), pattern]
			var result := _evaluate(_rectangle(size[0], size[1], pattern))
			var areas := PackedFloat32Array()
			var commons := 0.0
			for raw in result.get("lots", []) as Array:
				var lot: Dictionary = raw
				if StringName(lot["kind"]) == &"lot":
					areas.append(float(lot["area_m2"]))
					check_true(StringName(lot["frontage_edge"]) != &"", "%s: %s has a street" % [label, lot["key"]])
				else:
					commons += float(lot["area_m2"])
			check_true(areas.size() >= 8, "%s: makes lots (got %d)" % [label, areas.size()])
			var area := float(size[0]) * float(size[1])
			check_true(commons <= area * 0.01, "%s: nothing is left over (%.0f m²)" % [label, commons])
			var total := 0.0
			for value in areas:
				total += value
			check_true(total >= area * 0.6, "%s: lots take the land the streets do not (%.0f%%)" % [label, total / area * 100.0])
			if pattern == &"grid":
				check_true(_spread(areas) <= float(size[2]), "%s: the lots match (spread %.2f)" % [label, _spread(areas)])
			check_true(ValidationGates.blocking(result.get("issues", []) as Array).is_empty(),
				"%s: nothing blocks the build" % label)


func test_every_street_is_one_network_from_the_entrance() -> void:
	for pattern in PATTERNS:
		for size in [[160.0, 105.0], [90.0, 75.0], [240.0, 180.0]]:
			var label := "%dx%d %s" % [int(size[0]), int(size[1]), pattern]
			var graph: Dictionary = _evaluate(_rectangle(size[0], size[1], pattern)).get("street_graph", {})
			var links := {}
			for raw in graph["edges"] as Array:
				var edge: Dictionary = raw
				links[edge["a"]] = (links.get(edge["a"], []) as Array) + [edge["b"]]
				links[edge["b"]] = (links.get(edge["b"], []) as Array) + [edge["a"]]
			var start: StringName = &""
			for raw in graph["nodes"] as Array:
				if StringName((raw as Dictionary)["kind"]) == &"entry":
					start = (raw as Dictionary)["key"]
			check_true(start != &"", "%s: has an entrance" % label)
			var seen := {start: true}
			var open: Array = [start]
			while not open.is_empty():
				for next in links.get(open.pop_back(), []) as Array:
					if not seen.has(next):
						seen[next] = true
						open.append(next)
			check_eq(seen.size(), (graph["nodes"] as Array).size(), "%s: every street is reached" % label)
			# A street that just stops must have somewhere to turn round.
			for raw in graph["nodes"] as Array:
				var node: Dictionary = raw
				if (links.get(node["key"], []) as Array).size() == 1:
					check_true(StringName(node["kind"]) in [&"entry", &"bulb"],
						"%s: dead end %s has a turning head" % [label, node["key"]])


## Several entrances used to fall back to a tangle of diagonal streets.
func test_any_set_of_entrances_still_gives_clean_streets() -> void:
	for spots in [[[2, 0.08], [2, 0.42], [2, 0.78]], [[2, 0.5], [2, 0.6], [1, 0.1]],
			[[0, 0.5], [1, 0.5], [2, 0.5], [3, 0.5]], [[2, 0.48], [2, 0.5], [2, 0.52]]]:
		for pattern in PATTERNS:
			var plan := _rectangle(160.0, 105.0, pattern)
			plan.entries.clear()
			for index in spots.size():
				var entry := EntryNode.new()
				entry.id = StringName("e%d" % index)
				entry.edge_index = int(spots[index][0])
				entry.t_along_edge = float(spots[index][1])
				entry.mode = EntryNode.Mode.ROAD
				plan.entries.append(entry)
			var label := "%s %s" % [pattern, spots]
			var result := _evaluate(plan)
			check_true(ValidationGates.blocking(ValidationGates.run(result, {}) + (result["issues"] as Array)).is_empty(),
				"%s: nothing blocks the build" % label)
			var commons := 0.0
			for raw in result["lots"] as Array:
				if StringName((raw as Dictionary)["kind"]) == &"commons":
					commons += float((raw as Dictionary)["area_m2"])
			check_true(commons <= 160.0 * 105.0 * 0.06, "%s: lots fill the area (%.0f m² left)" % [label, commons])


func test_a_road_alongside_suggests_one_entrance_in_the_middle() -> void:
	var edges: Array = []
	for edge in _rectangle(160.0, 105.0, &"grid").edges:
		edges.append(edge.to_dict())
	var roads: Array = []
	for x in [-195.0, -130.0, -65.0, 0.0, 65.0, 130.0]:
		roads.append({"a": Vector2(x, 65.0), "b": Vector2(x + 65.0, 65.0), "segment_id": StringName("s%d" % int(x))})
	var found := EntrySuggest.suggest(edges, {"road_edges": roads})
	check_eq(found.size(), 1, "one entrance for one stretch of road (%s)" % [found])
	if found.size() == 1:
		check_true((found[0]["point"] as Vector2).distance_to(Vector2(0.0, 52.5)) < 3.0, "in the middle of it")


func test_accepting_every_suggestion_gives_each_entrance_its_own_id() -> void:
	_begin()
	var profile := RoadProfileLibrary.new(false).get_profile(&"avenue")
	var previous: RoadNode = null
	for x in 7:
		var node := _net.add_node(Vector3(-300.0 + 100.0 * x, 0.0, AVENUE_Z))
		if previous != null:
			_net.add_segment(previous.id, node.id, profile)
		previous = node
	var plan := _rectangle(400.0, 105.0, &"grid")
	plan.entries.clear()
	check_true(_open(plan), "the plan opens")
	_root.session.request_planner_action(&"select_step", {"step": &"access"})
	_root.session.request_planner_action(&"set_param", {"key": &"accept_suggestions", "value": true})
	var ids := {}
	for entry in _root.session.plan.entries:
		ids[entry.id] = true
	check_true(ids.size() >= 2, "a long road offers several entrances (%d)" % ids.size())
	check_eq(ids.size(), _root.session.plan.entries.size(), "and no two share an id")
	_end()
	var shared := _rectangle(160.0, 105.0, &"grid")
	var twin := EntryNode.new()
	twin.id = &"entry_road"
	twin.edge_index = 0
	shared.entries.append(twin)
	shared.sanitise()
	check_true(shared.entries[0].id != shared.entries[1].id, "a saved plan with a shared id is repaired")


func test_a_bike_path_never_moves_a_street_or_crosses_a_lot() -> void:
	var plain := _rectangle(160.0, 120.0, &"mixed")
	var with_paths := _rectangle(160.0, 120.0, &"mixed")
	for spec in [[&"bike", 1, EntryNode.Mode.BIKE], [&"walk", 3, EntryNode.Mode.WALK]]:
		var entry := EntryNode.new()
		entry.id = spec[0]
		entry.edge_index = spec[1]
		entry.t_along_edge = 0.5
		entry.mode = spec[2]
		with_paths.entries.append(entry)
	var base := _street_nodes(_evaluate(plain))
	var result := _evaluate(with_paths)
	var after := _street_nodes(result)
	for key in base:
		check_true(after.has(key) and (after[key] as Vector2).distance_to(base[key]) < 0.01, "street node %s stays put" % key)
	for raw in (result["street_graph"] as Dictionary)["edges"] as Array:
		var edge: Dictionary = raw
		if not StringName(edge["class"]) in [&"bike", &"walk"]:
			continue
		for point in edge["points"] as PackedVector2Array:
			for row in result["lots"] as Array:
				if StringName((row as Dictionary)["kind"]) == &"lot":
					check_false(_deep_inside(point, (row as Dictionary)["polygon"]), "path %s stays off %s" % [edge["key"], (row as Dictionary)["key"]])


# --- build -------------------------------------------------------------------


func test_building_joins_the_road_outside_and_undo_takes_it_back() -> void:
	_begin()
	var profile := RoadProfileLibrary.new(false).get_profile(&"avenue")
	var west := _net.add_node(Vector3(-200.0, 0.0, AVENUE_Z))
	var east := _net.add_node(Vector3(200.0, 0.0, AVENUE_Z))
	_net.add_segment(west.id, east.id, profile)
	var plan := _rectangle(160.0, 105.0, &"grid")
	check_true(_open(plan), "the plan opens")
	var built := _commit()
	check_true(bool(built["ok"]), "it builds: %s" % built["reason"])
	if not bool(built["ok"]):
		_end()
		return
	check_true(_reaches(west.id, east.id), "the avenue is still whole")
	var id := _root.session.plan.id
	var streets := _root.registry.get_community(id).key_to_segment_ids
	var joined := 0
	for raw in streets.values():
		for segment_id in (raw if raw is Array else [raw]):
			var segment := _net.get_segment(StringName(segment_id))
			check_true(segment != null, "street %s is built" % segment_id)
			if segment != null and _reaches(west.id, segment.start_node_id):
				joined += 1
	check_true(joined > 0, "the new streets join the avenue")
	check_eq(joined, _segment_total(streets), "every one of them can be driven to from the avenue")

	# Opening it again must not mistake its own streets for roads that were already there.
	EventBus.action_requested.emit(StringName("edit_community:%s" % id), null)
	check_true(_root.session.is_revision(), "it opens for changes")
	var again := _evaluate_session()
	var kept := 0
	for raw in (again.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		if StringName((raw as Dictionary).get("source", &"")) == &"existing":
			kept += 1
	check_eq(kept, 0, "its own streets are not treated as someone else's road")
	check_eq(int(_root.session.get_quote()["total_cents"]), 0, "nothing changed yet, so nothing is owed")
	_root.session.set_active(false)

	check_true(CommandStack.undo(), "the build undoes")
	check_eq(_root.registry.count(), 0, "the community is gone")
	for raw in streets.values():
		for segment_id in (raw if raw is Array else [raw]):
			check_true(_net.get_segment(StringName(segment_id)) == null, "street %s is gone" % segment_id)
	check_true(CommandStack.redo(), "and redoes")
	check_eq(_root.registry.count(), 1, "the community is back")
	_end()


## The south row backs onto the avenue. Its houses still face the street inside.
func test_every_building_faces_a_street_inside_the_community() -> void:
	_begin()
	var profile := RoadProfileLibrary.new(false).get_profile(&"avenue")
	var west := _net.add_node(Vector3(-200.0, 0.0, AVENUE_Z))
	var east := _net.add_node(Vector3(200.0, 0.0, AVENUE_Z))
	_net.add_segment(west.id, east.id, profile)
	check_true(_open(_rectangle(160.0, 105.0, &"grid")), "the plan opens")
	check_true(bool(_commit()["ok"]), "it builds")
	var inside := {}
	for raw in _root.registry.get_community(_root.session.plan.id).key_to_segment_ids.values():
		for segment_id in (raw if raw is Array else [raw]):
			inside[StringName(segment_id)] = true
	var house := StockBlueprints.find(&"stock_cottage")
	check_true(house != null, "the cottage design loads")
	var door_side := LotAccessOrientation.front_local(house)
	var lots := _parcels.get_parcels()
	check_true(lots.size() > 10, "there are lots to check")
	for parcel in lots:
		var outward := parcel.frontage_dir.normalized()
		var front := parcel.get_centroid()
		while Geom2D.point_in_polygon(front, parcel.get_polygon()):
			front += outward * 0.5
		var street := _net.nearest_segment(front, 18.0)
		check_true(
			not street.is_empty() and inside.has(StringName(street["segment_id"])),
			"%s faces a street of its own community" % parcel.lot_key
		)
		check_false(
			LOT_FIT.propose(parcel, LOT_FIT.design_bounds(house), true, _net).is_empty(),
			"%s has room for a cottage" % parcel.lot_key
		)
		var turn := LotAccessOrientation.orient(parcel, house)
		var door := Basis(Vector3.UP, float(turn["rotation_y"])) * Vector3(door_side.x, 0.0, door_side.y)
		check_true(Vector2(door.x, door.z).dot(outward) > 0.99, "%s: the front door faces that street" % parcel.lot_key)
	_end()


func test_a_small_grid_area_builds() -> void:
	_begin()
	check_true(_open(_rectangle(90.0, 75.0, &"grid")), "the plan opens")
	var built := _commit()
	check_true(bool(built["ok"]), "90 x 75 m builds first time: %s" % built["reason"])
	_end()


func test_a_turning_head_survives_save_and_load() -> void:
	var net := RoadNetwork.new()
	var a := net.add_node(Vector3.ZERO)
	var b := net.add_node(Vector3(40.0, 0.0, 0.0))
	net.add_segment(a.id, b.id, RoadProfileLibrary.new(false).get_profile(&"street"))
	b.turnaround_m = 12.6
	var state: Dictionary = net.save_state()
	var other := RoadNetwork.new()
	other.load_state(state)
	check_almost(other.get_road_node(b.id).turnaround_m, 12.6, 0.001, "the turning head comes back")
	check_almost(other.get_road_node(a.id).turnaround_m, 0.0, 0.001, "and a plain end stays plain")
	net.free()
	other.free()


# --- helpers -----------------------------------------------------------------


func _evaluate(plan: CommunityPlan) -> Dictionary:
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	return PlanEvaluator.evaluate(snapshot)


func _evaluate_session() -> Dictionary:
	return _root.session.evaluate_preview_now()


func _spread(areas: PackedFloat32Array) -> float:
	var mean := 0.0
	for value in areas:
		mean += value / float(areas.size())
	var variance := 0.0
	for value in areas:
		variance += (value - mean) * (value - mean) / float(areas.size())
	return sqrt(variance) / maxf(mean, 0.001)


func _street_nodes(result: Dictionary) -> Dictionary:
	var out := {}
	for raw in (result["street_graph"] as Dictionary)["nodes"] as Array:
		var node: Dictionary = raw
		if String(node["key"]).begins_with("n:mixed"):
			out[node["key"]] = node["pos"]
	return out


func _deep_inside(point: Vector2, polygon: PackedVector2Array) -> bool:
	return Geom2D.point_in_polygon(point, polygon) and StreetGraph.polygon_clearance(point, polygon) > 0.1


func _segment_total(streets: Dictionary) -> int:
	var total := 0
	for raw in streets.values():
		total += (raw as Array).size() if raw is Array else 1
	return total


func _reaches(from_id: StringName, to_id: StringName) -> bool:
	var seen := {from_id: true}
	var open: Array[StringName] = [from_id]
	while not open.is_empty():
		var at: StringName = open.pop_back()
		for segment in _net.get_segments():
			var next: StringName = &""
			if segment.start_node_id == at:
				next = segment.end_node_id
			elif segment.end_node_id == at:
				next = segment.start_node_id
			if next != &"" and not seen.has(next):
				seen[next] = true
				open.append(next)
	return seen.has(to_id)


func _rectangle(width: float, depth: float, pattern: StringName) -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"cp62"
	plan.name = "Fitted"
	var corners := [
		Vector2(-width * 0.5, -depth * 0.5), Vector2(width * 0.5, -depth * 0.5),
		Vector2(width * 0.5, depth * 0.5), Vector2(-width * 0.5, depth * 0.5),
	]
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		plan.edges.append(edge)
	var entry := EntryNode.new()
	entry.id = &"entry_road"
	entry.edge_index = 2
	entry.t_along_edge = 0.5
	entry.mode = EntryNode.Mode.ROAD
	plan.entries.append(entry)
	plan.params.pattern = pattern
	plan.params.seed = 9
	plan.sanitise()
	return plan


func _begin() -> void:
	_ids_before = Ids.snapshot()
	Ids.reset()
	GridManager.reset()
	EconomyManager.reset(500_000_000)
	CommandStack.clear()
	GameState.set_mode(GameState.Mode.COMMUNITY)
	_previous_batch = ServiceLocator.get_service(&"road_batch")
	_previous_parcels = ServiceLocator.get_service(&"parcels")
	_net = RoadNetwork.new()
	get_tree_root().add_child(_net)
	RoadService.set_network(_net)
	_planner = RoadBatchPlanner.new(_net, RoadProfileLibrary.new(false))
	ServiceLocator.register(&"road_batch", _planner)
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	_root = CommunityRoot.new()
	get_tree_root().add_child(_root)
	_hud = CommunityPlannerHudHost.new()
	get_tree_root().add_child(_hud)
	_hud.bind_session(_root.session)
	EventBus.action_requested.emit(&"tool:community_planner", null)
	_root.session.set_active(true)


func _end() -> void:
	_hud.unbind_session()
	for node: Node in [_hud, _root]:
		node.get_parent().remove_child(node)
		node.free()
	ServiceLocator.unregister(&"road_batch", _planner)
	ServiceLocator.unregister(&"parcels", _parcels)
	for node: Node in [_parcels, _net]:
		node.get_parent().remove_child(node)
		node.free()
	if _previous_batch != null:
		ServiceLocator.register(&"road_batch", _previous_batch)
	if _previous_parcels != null:
		ServiceLocator.register(&"parcels", _previous_parcels)
	RoadService.set_network(null)
	CommandStack.clear()
	Ids.restore(_ids_before)


func _open(plan: CommunityPlan) -> bool:
	var loaded := _root.session.load_plan(plan.to_save_dict())
	_root.session.set_active(true)
	return loaded


func _commit() -> Dictionary:
	if not _hud.submit(&"commit"):
		return {"ok": false, "reason": _root.session.get_last_commit_refusal()}
	var confirm := _root.session.get_commit_confirm()
	var ok := _hud.submit(&"confirm_commit", {"quote_revision": int(confirm.get("quote_revision", -1))})
	return {"ok": ok, "reason": "" if ok else _root.session.get_last_commit_refusal()}
