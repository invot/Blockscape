extends "res://tests/TestCase.gd"
## CP5.1 (lane P) - revise and delete committed communities, drafts and protection.
##
## Real services throughout: lane R's `RoadBatchPlanner` on a real `RoadNetwork`
## (registered as `&"road_batch"`), a real `ParcelManager` (`&"parcels"`), a real
## `CommunityRegistry`, the real `EconomyManager` and `CommandStack`. Evaluations are
## fixture dictionaries with `PlanEvaluator.evaluate()`'s shape, so the diff, the charge,
## the road batch and the parcel batches are exercised without a worker thread.
##
## Covered (CP5.1 prompt): a street moved away from a built lot charges only the new
## length; a reshaped built lot is blocked with the building named; a street under a
## building is blocked too; undo restores the original plan, ids and parcels exactly and
## redo reproduces them; delete is refused with a building and exact with none; adopted
## existing roads survive both; a draft round-trips through save/load and resumes; the
## inspect target's rows and actions are correct; CommunityRoot answers the overview's
## `edit_community` / `delete_community` / `resume_draft` bus ids; the session routes a
## committed plan's commit through the revise command; a stale world refuses the revision.

static var BOUNDARY := PackedVector2Array([
	Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0), Vector2(0.0, 100.0),
])
static var LOT_RECT := PackedVector2Array([
	Vector2(60.0, 60.0), Vector2(70.0, 60.0), Vector2(70.0, 90.0), Vector2(60.0, 90.0),
])
static var LOT_RECT_SECOND := PackedVector2Array([
	Vector2(70.0, 60.0), Vector2(80.0, 60.0), Vector2(80.0, 90.0), Vector2(70.0, 90.0),
])
static var LOT_RESHAPED := PackedVector2Array([
	Vector2(60.0, 60.0), Vector2(70.0, 60.0), Vector2(70.0, 85.0), Vector2(60.0, 85.0),
])
const START_BALANCE := 10_000_000
const QUOTE_CENTS := 100_000


## One placed building, enough for the `&"buildings"` registry queries the session uses.
class FakeBuilding extends RefCounted:
	var id: StringName = &"bld_1"
	var parcel_id: StringName = &""
	var footprint := PackedVector2Array()
	var display := "Cedar House"

	func get_inspect_title() -> String:
		return display

	func get_footprint_world() -> PackedVector2Array:
		return footprint


class FakeBuildings extends RefCounted:
	var rows: Array = []

	func get_all() -> Array:
		return rows

	func get_instance(id: StringName) -> Object:
		for raw in rows:
			if raw is FakeBuilding and (raw as FakeBuilding).id == id:
				return raw
		return null

	func get_revision() -> int:
		return 0


## A synchronous pipeline whose answer is chosen by the plan's seed, so one session can
## evaluate "the committed plan" and "the revision" without a worker thread.
class StubPipeline extends RefCounted:
	var by_seed: Dictionary = {}
	var latest: Dictionary = {}

	func submit(snapshot: Dictionary) -> int:
		latest = _result_for(snapshot)
		return int(snapshot.get("revision", 0))

	func evaluate_now(snapshot: Dictionary) -> Dictionary:
		latest = _result_for(snapshot)
		return latest

	func get_latest() -> Dictionary:
		return latest

	func _result_for(snapshot: Dictionary) -> Dictionary:
		var params: Dictionary = snapshot.get("params", {}) if snapshot.get("params", {}) is Dictionary else {}
		var result: Dictionary = by_seed.get(int(params.get("seed", 0)), {}).duplicate(true)
		if result.is_empty():
			result = by_seed.get(0, {}).duplicate(true)
		result["revision"] = int(snapshot.get("revision", 0))
		return result


# --- harness ----------------------------------------------------------------

var _ids_before: Dictionary = {}
var _net: RoadNetwork = null
var _planner: RoadBatchPlanner = null
var _parcels: ParcelManager = null
var _registry: CommunityRegistry = null
var _previous_batch: Object = null
var _previous_parcels: Object = null
var _previous_buildings: Object = null


func _begin() -> void:
	_ids_before = Ids.snapshot()
	Ids.reset()
	GridManager.reset()
	EconomyManager.reset(START_BALANCE)
	CommandStack.clear()
	RoadService.set_network(null)
	_previous_batch = ServiceLocator.get_service(&"road_batch")
	_previous_parcels = ServiceLocator.get_service(&"parcels")
	_previous_buildings = ServiceLocator.get_service(&"buildings")
	_net = RoadNetwork.new()
	get_tree_root().add_child(_net)
	RoadService.set_network(_net)
	_planner = RoadBatchPlanner.new(_net, RoadProfileLibrary.new(false))
	ServiceLocator.register(&"road_batch", _planner)
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	_registry = CommunityRegistry.new()
	get_tree_root().add_child(_registry)


func _end() -> void:
	ServiceLocator.unregister(&"road_batch", _planner)
	ServiceLocator.unregister(&"parcels", _parcels)
	ServiceLocator.unregister(&"buildings")
	if _previous_batch != null:
		ServiceLocator.register(&"road_batch", _previous_batch)
	if _previous_parcels != null:
		ServiceLocator.register(&"parcels", _previous_parcels)
	if _previous_buildings != null:
		ServiceLocator.register(&"buildings", _previous_buildings)
	_dispose(_net)
	_dispose(_parcels)
	_dispose(_registry)
	RoadService.set_network(null)
	CommandStack.clear()
	Ids.restore(_ids_before)


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


# --- fixtures ---------------------------------------------------------------

func _plan() -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"community_test"
	plan.name = "Test"
	for index in BOUNDARY.size():
		var edge := CommunityEdge.new()
		edge.start = BOUNDARY[index]
		edge.end = BOUNDARY[(index + 1) % BOUNDARY.size()]
		plan.edges.append(edge)
	plan.params.lot_width_m = 15.2
	plan.params.lot_depth_m = 33.5
	plan.sanitise()
	return plan


func _node(key: StringName, x: float, z: float) -> Dictionary:
	return {
		"key": key, "pos": Vector2(x, z), "kind": &"junction",
		"entry_id": &"", "external_node_id": &"", "pinned": false,
	}


func _edge(
	key: StringName, a: StringName, a_pos: Vector2, b: StringName, b_pos: Vector2,
	profile_id: StringName = &"street"
) -> Dictionary:
	return {
		"key": key, "a": a, "b": b, "class": &"local", "profile_id": profile_id,
		"is_curve": false, "bulge": 0.0,
		"points": PackedVector2Array([a_pos, b_pos]),
		"half_width": 6.0, "source": &"generated", "existing_segment_id": &"",
	}


## The base graph: one east-west leg and one north-south leg meeting at n0.
func _graph() -> Dictionary:
	return {
		"version": 1,
		"nodes": [
			_node(&"n0", 20.0, 20.0),
			_node(&"n1", 60.0, 20.0),
			_node(&"n2", 20.0, 60.0),
		],
		"edges": [
			_edge(&"g:h", &"n0", Vector2(20, 20), &"n1", Vector2(60, 20)),
			_edge(&"g:v", &"n0", Vector2(20, 20), &"n2", Vector2(20, 60)),
		],
		"issues": [],
	}


## The revision graph: `g:h` is gone and `g:h2` runs 10 m south, clear of everything.
func _moved_graph() -> Dictionary:
	return {
		"version": 1,
		"nodes": [
			_node(&"n0", 20.0, 20.0),
			_node(&"n1", 60.0, 20.0),
			_node(&"n2", 20.0, 60.0),
			_node(&"n4", 30.0, 30.0),
			_node(&"n5", 60.0, 30.0),
		],
		"edges": [
			_edge(&"g:v", &"n0", Vector2(20, 20), &"n2", Vector2(20, 60)),
			_edge(&"g:h2", &"n4", Vector2(30, 30), &"n5", Vector2(60, 30)),
		],
		"issues": [],
	}


func _block() -> Dictionary:
	return {"key": &"block_0", "polygon": LOT_RECT, "holes": [], "alley": false}


func _lot(polygon: PackedVector2Array = LOT_RECT, frontage: StringName = &"g:h") -> Dictionary:
	return {
		"key": &"block_0/lot_0",
		"block_key": &"block_0",
		"kind": &"lot",
		"polygon": polygon,
		"frontage_m": 10.0,
		"depth_m": 30.0,
		"area_m2": absf(Geom2D.signed_area(polygon)),
		"frontage_edge": frontage,
		"access_edge": frontage,
		"garage": &"front",
		"setbacks_m": Vector3(7.6, 1.5, 6.1),
		"zone": 0,
		"pinned": false,
		"frontage_stretches": [{"edge_key": frontage, "kind": &"local", "length_m": 10.0}],
		"issues": [],
	}


func _evaluation(extra: Dictionary = {}) -> Dictionary:
	var out := {
		"ok": true,
		"revision": 11,
		"boundary": BOUNDARY,
		"edge_rows": [],
		"entries": [{
			"id": &"entry_0", "mode": &"road", "linked": true,
			"pos": Vector2(0.0, 50.0), "external_node_id": &"seg_external",
		}],
		"street_graph": _graph(),
		"blocks": [_block()],
		"lots": [_lot()],
		"paths": [],
		"counts": {"lots": 1, "homes": 1, "street_m": 40.0},
		"quote": {
			"items": [{"label": "Roads", "cents": QUOTE_CENTS}],
			"total_cents": QUOTE_CENTS,
			"revision": 11,
		},
		"orphaned_overrides": [],
		"issues": [],
	}
	for key in extra.keys():
		out[key] = extra[key]
	return out


func _moved_evaluation() -> Dictionary:
	return _evaluation({
		"street_graph": _moved_graph(),
		"lots": [_lot(LOT_RECT, &"g:h2")],
		"counts": {"lots": 1, "homes": 1, "street_m": 70.0},
	})


func _reshaped_evaluation() -> Dictionary:
	return _evaluation({
		"lots": [_lot(LOT_RESHAPED)],
	})


func _world(extra: Dictionary = {}) -> Dictionary:
	var out := {
		"bounds": Rect2(-200.0, -200.0, 400.0, 400.0),
		"plan_id": &"community_test",
		"lot_width_m": 15.2,
		"lot_depth_m": 33.5,
		"communities": [],
		"community_polygons": [],
		"parcel_polygons": [],
		"parcel_ids": [],
		"exclude_parcel_ids": [],
	}
	for key in extra.keys():
		out[key] = extra[key]
	return out


func _context(buildings: Array = [], built_lots: Dictionary = {}) -> Dictionary:
	return {"snapshot": {}, "buildings": buildings, "built_lots": built_lots}


# --- helpers ----------------------------------------------------------------

func _commit_base() -> Dictionary:
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation(), _world())
	var command := CommunityCommitCommand.new()
	command.plan = prepared.get("plan") as CommunityPlan
	command.prepared = prepared
	command.registry = _registry
	var committed := CommandStack.commit(command)
	return {"ok": committed, "plan": prepared.get("plan") as CommunityPlan, "prepared": prepared}


func _revise_command(
	plan: CommunityPlan, diff: Dictionary, graph: Dictionary, expected: Dictionary
) -> CommunityReviseCommand:
	var command := CommunityReviseCommand.new()
	command.plan = plan
	command.previous_plan = plan.duplicate_plan()
	command.diff = diff
	command.graph = graph
	command.expected = expected
	command.registry = _registry
	return command


func _capture() -> String:
	return var_to_str(_net.capture_state())


## `{String(key): "sorted,ids"}` — typed vs untyped id arrays compare equal.
func _normal_ids(map: Dictionary) -> Dictionary:
	var out := {}
	for key in map.keys():
		var value: Variant = map[key]
		var ids: Array = value if value is Array else [value]
		var names: Array = []
		for raw in ids:
			names.append(String(raw))
		names.sort()
		out[String(key)] = ",".join(names)
	return out


func _segment_ids() -> Array[String]:
	var out: Array[String] = []
	for segment in _net.get_segments():
		out.append(String(segment.id))
	out.sort()
	return out


func _parcel_ids() -> Array[String]:
	var out: Array[String] = []
	for parcel in _parcels.get_parcels():
		out.append(String(parcel.id))
	out.sort()
	return out


func _parcel_polygons() -> Dictionary:
	var out := {}
	for parcel in _parcels.get_parcels():
		out[String(parcel.id)] = parcel.get_polygon()
	return out


func _has_issue(issues: Array, code: StringName) -> bool:
	for raw in issues:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("code", &""))) == code:
			return true
	return false


func _first_issue(issues: Array, code: StringName) -> Dictionary:
	for raw in issues:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("code", &""))) == code:
			return raw
	return {}


# --- revision ---------------------------------------------------------------

func test_moving_a_street_away_charges_only_the_new_length() -> void:
	_begin()
	var base := _commit_base()
	check_true(bool(base["ok"]), "the base community commits")
	var plan: CommunityPlan = base["plan"]
	var balance_after_base := EconomyManager.get_balance_cents()
	var old_maps := CommunityTransaction.plan_key_maps(plan)
	var old_segments := _segment_ids()

	var diff := PlanDiff.diff(_evaluation(), _moved_evaluation(), old_maps, _context())
	check_true(bool(diff.get("ok", false)), "the revision diff is valid")
	var counts: Dictionary = diff.get("counts", {})
	check_eq(int(counts.get("streets_added", 0)), 1, "one new street")
	check_eq(int(counts.get("streets_removed", 0)), 1, "one street removed")
	check_eq(int(counts.get("lots_added", 0)), 0, "no lot was added")
	check_eq(int(counts.get("lots_reshaped", 0)), 0, "no lot was reshaped")

	var new_edge: Dictionary = (_moved_graph()["edges"] as Array)[1]
	var expected := QuoteEstimator.quote({
		"street_graph": {"nodes": [], "edges": [new_edge]},
		"lots": [],
	}, {})
	var full := QuoteEstimator.quote(_moved_evaluation(), {})
	check_eq(int(diff.get("charge_cents", 0)), int(expected.get("total_cents", 0)), "the charge is the new street's own cost")
	check_lt(float(diff.get("charge_cents", 0)), float(full.get("total_cents", 0)), "and not a full rebuild of the community")

	var command := _revise_command(plan, diff, _moved_graph(), CommunityTransaction.current_revisions())
	check_true(CommandStack.commit(command), "the revision commits")
	check_eq(EconomyManager.get_balance_cents(), balance_after_base - int(diff.get("charge_cents", 0)), "only the new work was charged")
	check_eq(CommandStack.get_undo_count(), 2, "the revision is its own undo entry")
	check_eq(command.cost_cents, -int(diff.get("charge_cents", 0)), "cost_cents records the revision charge")

	var segments := _segment_ids()
	check_false(segments.has(String((old_maps["segments"] as Dictionary)[&"g:h"][0])), "the moved street's old segments are gone")
	check_true(plan.key_to_segment_ids.has(&"g:h2"), "the new street is mapped")
	check_false(plan.key_to_segment_ids.has(&"g:h"), "the old key is gone from the plan")
	check_eq(hash_of(plan.key_to_segment_ids[&"g:v"]), hash_of((old_maps["segments"] as Dictionary)[&"g:v"]), "the untouched street keeps its ids")
	check_eq(_parcel_ids().size(), 1, "the untouched lot is still there")
	_end()


func test_undo_and_redo_restore_the_plan_ids_and_parcels_exactly() -> void:
	_begin()
	var base := _commit_base()
	var plan: CommunityPlan = base["plan"]
	var maps_before := CommunityTransaction.plan_key_maps(plan)
	var road_before := _capture()
	var parcels_before := _parcel_polygons()
	var registry_before := hash_of(_registry.save_state())
	var balance_before := EconomyManager.get_balance_cents()

	var diff := PlanDiff.diff(_evaluation(), _moved_evaluation(), maps_before, _context())
	var command := _revise_command(plan, diff, _moved_graph(), CommunityTransaction.current_revisions())
	check_true(CommandStack.commit(command), "the revision commits: %s" % command.get_last_refusal())
	var road_after := _capture()
	var parcels_after := _parcel_polygons()
	var balance_after := EconomyManager.get_balance_cents()
	check_ne(road_after, road_before, "the roads changed")

	check_true(CommandStack.undo(), "the revision undoes: %s" % command.get_last_refusal())
	check_eq(_capture(), road_before, "the road graph is byte-identical, ids included")
	check_eq(hash_of(_parcel_polygons()), hash_of(parcels_before), "the parcels are identical")
	check_eq(hash_of(_registry.save_state()), registry_before, "the registry is identical")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "the charge was refunded")
	check_eq(_normal_ids(plan.key_to_segment_ids), _normal_ids(maps_before["segments"]), "the plan maps are back")
	check_true(plan.is_committed, "the plan is still a committed community")

	check_true(CommandStack.redo(), "the revision redoes")
	check_eq(_capture(), road_after, "redo restores the same road graph")
	check_eq(hash_of(_parcel_polygons()), hash_of(parcels_after), "and the same parcels")
	check_eq(EconomyManager.get_balance_cents(), balance_after, "and charges the same again")
	_end()


func test_reshaping_a_built_lot_is_blocked_with_the_building_named() -> void:
	_begin()
	var base := _commit_base()
	var plan: CommunityPlan = base["plan"]
	var parcel_id := _parcels.get_parcels()[0].id
	_parcels.assign_building(parcel_id, &"bld_1", true)
	var buildings := [{
		"id": &"bld_1", "name": "Cedar House", "parcel_id": parcel_id, "footprint": LOT_RECT,
	}]
	var built_lots := {String(parcel_id): ["Cedar House"]}
	var maps := CommunityTransaction.plan_key_maps(plan)
	var road_before := _capture()
	var balance_before := EconomyManager.get_balance_cents()

	var diff := PlanDiff.diff(_evaluation(), _reshaped_evaluation(), maps, _context(buildings, built_lots))
	check_false(bool(diff.get("ok", false)), "the reshaped built lot blocks the revision")
	var issue := _first_issue(diff.get("issues", []), &"lot_holds_building")
	check_false(issue.is_empty(), "the blocking issue is raised")
	check_true(str(issue.get("reason", "")).contains("Cedar House"), "the reason names the building")
	check_eq(str((issue.get("fix", {}) as Dictionary).get("action", &"")), "select_item", "it carries a Focus fix")
	check_eq(int(diff.get("charge_cents", 0)), 0, "a blocked revision prices nothing")

	var command := _revise_command(plan, diff, _reshaped_evaluation()["street_graph"], CommunityTransaction.current_revisions())
	check_false(CommandStack.commit(command), "the command refuses")
	check_true(str(command.get_last_refusal()).contains("Cedar House"), "the refusal names the building")
	check_eq(_capture(), road_before, "nothing was built")
	check_eq(_parcel_polygons()[String(parcel_id)], LOT_RECT, "the lot kept its shape")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "nothing was charged")
	check_eq(CommandStack.get_undo_count(), 1, "no entry was pushed")
	_end()


func test_moving_a_street_under_a_building_is_blocked() -> void:
	_begin()
	var base := _commit_base()
	var plan: CommunityPlan = base["plan"]
	var footprint := PackedVector2Array([
		Vector2(35.0, 15.0), Vector2(45.0, 15.0), Vector2(45.0, 25.0), Vector2(35.0, 25.0),
	])
	var buildings := [{
		"id": &"bld_2", "name": "Mill House", "parcel_id": &"", "footprint": footprint,
	}]
	var diff := PlanDiff.diff(
		_evaluation(), _moved_evaluation(), CommunityTransaction.plan_key_maps(plan),
		_context(buildings)
	)
	check_false(bool(diff.get("ok", false)), "the street with a building on it blocks the revision")
	var issue := _first_issue(diff.get("issues", []), &"street_holds_building")
	check_false(issue.is_empty(), "the street issue is raised")
	check_true(str(issue.get("reason", "")).contains("Mill House"), "it names the building")
	var command := _revise_command(plan, diff, _moved_graph(), CommunityTransaction.current_revisions())
	check_false(CommandStack.commit(command), "the command refuses")
	check_eq(_segment_ids().size(), 2, "the streets are untouched")
	_end()


func test_stale_world_refuses_the_revision() -> void:
	_begin()
	var base := _commit_base()
	var plan: CommunityPlan = base["plan"]
	var diff := PlanDiff.diff(_evaluation(), _moved_evaluation(), CommunityTransaction.plan_key_maps(plan), _context())
	var expected := CommunityTransaction.current_revisions()
	var command := _revise_command(plan, diff, _moved_graph(), expected)
	# A road edit between the quote and the accept moves the world revision.
	var node := _net.add_node(Vector3(150.0, 0.0, 150.0))
	var other := _net.add_node(Vector3(170.0, 0.0, 150.0))
	_net.add_segment(node.id, other.id, RoadProfileLibrary.new(false).get_profile(&"street"))
	var balance := EconomyManager.get_balance_cents()
	var segments := _segment_ids()
	check_false(command.execute(), "a stale revision is refused")
	check_true(str(command.get_last_refusal()).length() > 0, "with a reason")
	check_eq(EconomyManager.get_balance_cents(), balance, "nothing was charged")
	check_eq(_segment_ids(), segments, "nothing was built")
	_end()


# --- delete -----------------------------------------------------------------

func test_delete_is_refused_with_a_building_and_exact_without() -> void:
	_begin()
	var base := _commit_base()
	var plan: CommunityPlan = base["plan"]
	var parcel_id := _parcels.get_parcels()[0].id
	_parcels.assign_building(parcel_id, &"bld_1", true)
	var fake := FakeBuildings.new()
	var building := FakeBuilding.new()
	building.parcel_id = parcel_id
	fake.rows = [building]
	ServiceLocator.register(&"buildings", fake)

	var refused := DeleteCommunityCommand.new()
	refused.plan = plan
	refused.registry = _registry
	check_false(CommandStack.commit(refused), "delete is refused while a lot holds a building")
	check_true(str(refused.get_last_refusal()).contains("Cedar House"), "the refusal names the building")
	check_eq(_registry.count(), 1, "the community is still there")
	check_eq(_segment_ids().size(), 2, "no street was removed")

	check_true(_parcels.release_building(parcel_id, &"bld_1"), "the building is unlinked for the clean case")
	var road_before := _capture()
	var parcels_before := _parcel_polygons()
	var registry_before := hash_of(_registry.save_state())
	var command := DeleteCommunityCommand.new()
	command.plan = plan
	command.registry = _registry
	check_true(CommandStack.commit(command), "the delete commits")
	check_eq(_registry.count(), 0, "the registry entry is gone")
	check_eq(_parcels.get_count(), 0, "every lot is gone")
	check_eq(_net.get_segments().size(), 0, "every street is gone")
	check_eq(CommandStack.get_undo_count(), 2, "one delete is one undo entry")

	check_true(CommandStack.undo(), "the delete undoes")
	check_eq(_capture(), road_before, "the road graph is exactly back, ids included")
	check_eq(hash_of(_parcel_polygons()), hash_of(parcels_before), "the parcels are exactly back")
	check_eq(hash_of(_registry.save_state()), registry_before, "the registry is exactly back")
	check_true(CommandStack.redo(), "the delete redoes")
	check_eq(_registry.count(), 0, "and removes the community again")
	_end()


func test_adopted_existing_roads_survive_revise_and_delete() -> void:
	_begin()
	# A road the community adopts, already on the network before its commit.
	var a := _net.add_node(Vector3(80.0, 0.0, 10.0), &"node_adopt_a")
	var b := _net.add_node(Vector3(80.0, 0.0, 90.0), &"node_adopt_b")
	var profile := RoadProfileLibrary.new(false).get_profile(&"street")
	_net.add_segment(a.id, b.id, profile, PackedVector3Array([a.position, b.position]), &"seg_adopt")
	var evaluation := _evaluation()
	var adopted := _edge(&"g:ext", &"n_ext_a", Vector2(80, 10), &"n_ext_b", Vector2(80, 90))
	adopted["source"] = &"existing"
	adopted["existing_segment_id"] = &"seg_adopt"
	(evaluation["street_graph"] as Dictionary)["edges"].append(adopted)
	var prepared := CommunityTransaction.prepare(_plan(), evaluation, _world())
	var commit := CommunityCommitCommand.new()
	commit.plan = prepared.get("plan") as CommunityPlan
	commit.prepared = prepared
	commit.registry = _registry
	check_true(CommandStack.commit(commit), "the base community commits with an adopted road")
	var plan: CommunityPlan = prepared.get("plan") as CommunityPlan
	check_true(plan.key_to_segment_ids.has(&"g:ext"), "the adopted road is in the plan")
	check_eq(str(plan.key_to_segment_ids.get(&"g:ext", [])[0] if plan.key_to_segment_ids.has(&"g:ext") else ""), "seg_adopt", "and maps to the existing segment")

	var previous := evaluation
	var next := _moved_evaluation()
	var next_graph: Dictionary = next["street_graph"]
	(next_graph["edges"] as Array).append(adopted)
	var diff := PlanDiff.diff(previous, next, CommunityTransaction.plan_key_maps(plan), _context())
	var command := _revise_command(plan, diff, next_graph, CommunityTransaction.current_revisions())
	check_true(CommandStack.commit(command), "the revision commits: %s" % command.get_last_refusal())
	check_true(_net.get_segment(&"seg_adopt") != null, "the adopted road survives the revision")
	check_true(plan.key_to_segment_ids.has(&"g:ext"), "and keeps its mapping")
	check_eq(_segment_ids().size(), 3, "two generated streets plus the adopted one")

	var delete := DeleteCommunityCommand.new()
	delete.plan = plan
	delete.registry = _registry
	delete.keep_segment_ids = [&"seg_adopt"]
	check_true(CommandStack.commit(delete), "the delete commits")
	check_true(_net.get_segment(&"seg_adopt") != null, "the adopted road survives the delete")
	check_eq(_net.get_segments().size(), 1, "only the adopted road is left")
	check_true(CommandStack.undo(), "the delete undoes")
	check_eq(_segment_ids().size(), 3, "the community's streets come back")
	_end()


# --- drafts and inspect -----------------------------------------------------

func test_draft_round_trips_through_save_and_load_and_resumes() -> void:
	_begin()
	var plan := _plan()
	plan.id = &"draft_test"
	plan.name = "Mill Creek"
	check_true(_registry.add_draft(plan), "the draft is kept")
	var saved := _registry.save_state()
	var loaded := CommunityRegistry.new()
	get_tree_root().add_child(loaded)
	check_eq(loaded.load_state(saved.duplicate(true)), OK, "the save loads")
	var drafts := loaded.get_drafts()
	check_eq(drafts.size(), 1, "one draft survived save and load")
	check_eq(drafts[0].id, &"draft_test", "with its id")
	check_true(drafts[0].is_draft, "and its draft flag")

	var session := CommunityPlannerSession.new()
	session.setup(loaded)
	check_true(session.load_plan(drafts[0].to_save_dict()), "Resume reopens the draft")
	check_eq(session.plan.id, &"draft_test", "the resumed plan is the draft")
	check_eq(session.plan.name, "Mill Creek", "with its name")
	check_false(session.is_revision(), "a draft is not a revision")
	session.teardown()
	_dispose(loaded)
	_end()


func test_inspect_target_rows_and_actions() -> void:
	_begin()
	var base := _commit_base()
	var plan: CommunityPlan = base["plan"]
	var parcel_id := _parcels.get_parcels()[0].id
	_parcels.assign_building(parcel_id, &"bld_1", true)
	var target := CommunityInspectTarget.for_plan(plan, _registry)
	check_true(target != null, "the target is built")
	check_eq(target.get_inspect_kind(), &"community", "it reports the community kind")
	check_eq(target.get_inspect_title(), "Test", "with the plan's name")
	var rows := target.get_inspect_rows()
	check_eq(rows.size(), 4, "four rows")
	var labels: Array[String] = []
	for row in rows:
		labels.append(str(row.get("label", "")))
	var want: Array[String] = ["Lots", "Built", "Area", "Streets"]
	check_eq(labels, want, "lots, built, area, streets")
	check_eq(str(rows[0].get("value", "")), "1", "one lot")
	check_eq(str(rows[1].get("value", "")), "1", "one built lot")
	check_eq(str(rows[2].get("value", "")), "10,000 m²", "the boundary area")
	check_eq(str(rows[3].get("value", "")), "2", "two committed streets")
	var actions := target.get_inspect_actions()
	check_eq(actions.size(), 2, "two actions")
	check_eq(str(actions[0].get("id", &"")), "edit_community", "Edit")
	check_eq(str(actions[1].get("id", &"")), "delete_community", "Delete")

	var parcel := _parcels.get_parcel(parcel_id)
	var from_lot := CommunityInspectTarget.from_parcel(parcel, _registry)
	check_true(from_lot != null, "a community lot exposes its community")
	check_eq(from_lot.get_community_id() if from_lot != null else &"", plan.id, "the right community")
	check_true(CommunityInspectTarget.from_parcel(ZoneParcel.new(), _registry) == null, "an ordinary lot exposes nothing")
	_end()


# --- root lifecycle ---------------------------------------------------------

func test_root_answers_edit_delete_and_resume_actions() -> void:
	_begin()
	var base := _commit_base()
	var plan: CommunityPlan = base["plan"]
	_registry.remove(plan.id)
	var root := CommunityRoot.new()
	get_tree_root().add_child(root)
	check_true(root.registry.add(plan), "the root's registry holds the community")

	EventBus.action_requested.emit(StringName("edit_community:%s" % plan.id), null)
	check_true(root.session.is_active(), "edit_community opens the planner")
	check_eq(root.session.plan.id, plan.id, "on the committed plan")
	check_true(root.session.is_revision(), "as a revision")
	check_eq(root.session.get_planner_snapshot().get("is_revision", false), true, "the snapshot says revision")
	root.session.request_close()

	EventBus.action_requested.emit(StringName("delete_community:%s" % plan.id), null)
	check_eq(root.registry.count(), 0, "delete_community removes the community")
	check_eq(CommandStack.get_undo_count(), 2, "delete_community is an undoable command")

	EventBus.action_requested.emit(&"edit_community:nope", null)
	check_false(root.session.is_active(), "an unknown id is a clean refusal")

	var draft := _plan()
	draft.id = &"draft_root"
	draft.name = "Draft Row"
	check_true(root.registry.add_draft(draft), "a draft is kept")
	EventBus.action_requested.emit(&"resume_draft:draft_root", null)
	check_true(root.session.is_active(), "resume_draft reopens the planner")
	check_eq(root.session.plan.id, &"draft_root", "on the draft")

	_dispose(root)
	_end()


# --- session revision routing ------------------------------------------------

func test_session_routes_a_committed_commit_through_the_revise_command() -> void:
	_begin()
	var base := _commit_base()
	var plan: CommunityPlan = base["plan"]
	var pipeline := StubPipeline.new()
	pipeline.by_seed = {0: _evaluation(), 7: _moved_evaluation()}
	var session := CommunityPlannerSession.new()
	session.setup(_registry)
	session.set_pipeline(pipeline)
	check_true(session.open_revision(plan), "the committed plan opens as a revision")
	session.plan.params.seed = 7
	session.active = true
	var balance := EconomyManager.get_balance_cents()

	check_true(session.request_planner_action(&"commit", {}), "Commit opens the revision confirm: %s" % session.get_last_commit_refusal())
	var confirm := session.get_commit_confirm()
	var charge := int(confirm.get("total_cents", 0))
	var snapshot := session.build_preview_snapshot()
	var new_edge: Dictionary = (_moved_graph()["edges"] as Array)[1]
	var expected := QuoteEstimator.quote({
		"street_graph": {"nodes": [], "edges": [new_edge]}, "lots": [],
	}, snapshot)
	check_eq(charge, int(expected.get("total_cents", 0)), "the confirm quotes the new street only")
	check_lt(float(charge), float(QuoteEstimator.quote(_moved_evaluation(), snapshot).get("total_cents", 0)), "not the whole plan")
	check_true(session.request_planner_action(&"confirm_commit", {
		"quote_revision": int(confirm.get("quote_revision", -1)),
	}), "the confirmation commits")
	check_eq(EconomyManager.get_balance_cents(), balance - charge, "the revision charge was applied")
	check_eq(CommandStack.get_undo_count(), 2, "one revision entry")
	check_eq(_registry.count(), 1, "the registry entry was replaced, not duplicated")
	check_eq(_registry.get_community(plan.id).key_to_segment_ids.has(&"g:h2"), true, "the stored plan carries the new street")
	check_false(session.is_active(), "the planner closes after the revision")
	session.teardown()
	_end()


func test_session_refuses_to_reshape_a_built_lot() -> void:
	_begin()
	var base := _commit_base()
	var plan: CommunityPlan = base["plan"]
	var parcel_id := _parcels.get_parcels()[0].id
	_parcels.assign_building(parcel_id, &"bld_1", true)
	var fake := FakeBuildings.new()
	var building := FakeBuilding.new()
	building.parcel_id = parcel_id
	building.footprint = LOT_RECT
	fake.rows = [building]
	ServiceLocator.register(&"buildings", fake)
	var pipeline := StubPipeline.new()
	pipeline.by_seed = {0: _evaluation(), 7: _reshaped_evaluation()}
	var session := CommunityPlannerSession.new()
	session.setup(_registry)
	session.set_pipeline(pipeline)
	check_true(session.open_revision(plan), "the committed plan opens as a revision")
	session.plan.params.seed = 7
	session.active = true

	check_false(session.request_planner_action(&"commit", {}), "the confirm is refused")
	check_true(str(session.get_last_commit_refusal()).contains("Cedar House"), "naming the building")
	check_eq(_parcel_polygons()[String(parcel_id)], LOT_RECT, "the built lot kept its shape")
	check_eq(_registry.count(), 1, "the registry is untouched")
	session.teardown()
	_end()


# --- follow-up: map normalisation and occupied-id protection -----------------

## Historical saves stored one **scalar** id per plan key (`{key: "parcel_3"}`), which the
## map writer used to drop. A scalar now reads and writes as the canonical one-element
## list, and a canonical array is unchanged by a round trip.
func test_historical_scalar_key_maps_normalise_on_load_and_save() -> void:
	_begin()
	var plan := _plan()
	plan.key_to_parcel_ids = {&"block_0/lot_0": &"parcel_old"}
	plan.key_to_segment_ids = {&"g:h": "seg_old"}
	plan.key_to_node_ids = {&"g:h": &"node_old"}
	var data := plan.to_save_dict()
	check_eq(str(data["key_to_parcel_ids"]["block_0/lot_0"]), "[\"parcel_old\"]", "a scalar parcel map saves as an id array")
	check_eq(str(data["key_to_segment_ids"]["g:h"]), "[\"seg_old\"]", "a String scalar saves as an id array")
	check_eq(str(data["key_to_node_ids"]["g:h"]), "[\"node_old\"]", "a StringName scalar saves as an id array")

	var loaded := CommunityPlan.from_save_dict(data)
	check_true(loaded.key_to_parcel_ids.get(&"block_0/lot_0", []) is Array, "a scalar map reads back as an array")
	check_eq(String(loaded.key_to_parcel_ids[&"block_0/lot_0"][0]), "parcel_old", "with the parcel id preserved")
	check_eq(String(loaded.key_to_segment_ids[&"g:h"][0]), "seg_old", "and the segment id")
	check_eq(hash_of(loaded.to_save_dict()), hash_of(data), "save -> load -> save is byte-identical")

	var canonical := _plan()
	canonical.key_to_parcel_ids = {&"block_0/lot_0": [&"parcel_a", &"parcel_b"]}
	var raw := canonical.to_save_dict()
	check_eq(str(raw["key_to_parcel_ids"]["block_0/lot_0"]), "[\"parcel_a\", \"parcel_b\"]", "a canonical array keeps both ids")
	var again := CommunityPlan.from_save_dict(raw)
	check_eq(again.key_to_parcel_ids[&"block_0/lot_0"].size(), 2, "and reads back with both")
	check_eq(hash_of(again.to_save_dict()), hash_of(raw), "canonical arrays survive the round trip exactly")
	_end()


## A subdivision that adds a lot charges that lot and nothing else; undo removes it and
## redo brings it back under the same id.
func test_adding_a_lot_charges_the_lot_and_undo_restores_the_original() -> void:
	_begin()
	var base := _commit_base()
	check_true(bool(base["ok"]), "the base community commits")
	var plan: CommunityPlan = base["plan"]
	var first_id := String(plan.key_to_parcel_ids[&"block_0/lot_0"][0])
	var second := _lot(LOT_RECT_SECOND, &"g:h")
	second["key"] = &"block_0/lot_1"
	var next := _evaluation({"lots": [_lot(), second]})
	var maps := CommunityTransaction.plan_key_maps(plan)
	var diff := PlanDiff.diff(_evaluation(), next, maps, _context())
	check_true(bool(diff.get("ok", false)), "adding a lot is a valid revision: %s" % str(diff.get("reason", "")))
	check_eq(((diff.get("lots", {}) as Dictionary).get("added", []) as Array).size(), 1, "one lot is added")
	check_true(int(diff.get("charge_cents", 0)) > 0, "the new lot is charged")

	var command := _revise_command(plan, diff, _graph(), CommunityTransaction.current_revisions())
	check_true(CommandStack.commit(command), "the revision commits: %s" % command.get_last_refusal())
	check_eq(_parcel_ids().size(), 2, "the new lot is registered")
	var second_id := String(plan.key_to_parcel_ids[&"block_0/lot_1"][0])
	check_ne(second_id, first_id, "under a fresh id")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE - QUOTE_CENTS - int(diff.get("charge_cents", 0)),
		"and only the lot was charged")

	check_true(CommandStack.undo(), "the revision undoes")
	check_eq(_parcel_ids(), [first_id], "undo removes the new lot and keeps the first")
	check_eq(_normal_ids(_registry.get_community(plan.id).key_to_parcel_ids), _normal_ids(maps["parcels"]),
		"and restores the plan's lot map")

	check_true(CommandStack.redo(), "the revision redoes")
	check_eq(String(plan.key_to_parcel_ids[&"block_0/lot_1"][0]), second_id, "redo brings the same lot id back")
	check_eq(_parcel_ids().size(), 2, "with both parcels present")
	_end()


## A built lot whose street moved keeps its attributes-only change on the **same parcel**:
## the id is the building's link, so removing and re-registering it would orphan the house.
func test_occupied_parcel_keeps_its_id_on_an_attribute_revision() -> void:
	_begin()
	var base := _commit_base()
	check_true(bool(base["ok"]), "the base community commits")
	var plan: CommunityPlan = base["plan"]
	var parcel_id: StringName = _parcels.get_parcels()[0].id
	check_true(_parcels.assign_building(parcel_id, &"bld_1", true), "a building is placed on the lot")
	var zone_before := int(_parcels.get_parcel(parcel_id).zone)
	var footprint := PackedVector2Array([
		Vector2(40, 48), Vector2(48, 48), Vector2(48, 56), Vector2(40, 56),
	])
	var buildings := [{"id": &"bld_1", "name": "Cedar House", "parcel_id": parcel_id, "footprint": footprint}]
	var built_lots := {String(parcel_id): ["Cedar House"]}
	var maps := CommunityTransaction.plan_key_maps(plan)

	var next := _moved_evaluation()
	((next.get("lots", []) as Array)[0] as Dictionary)["zone"] = 1
	var diff := PlanDiff.diff(_evaluation(), next, maps, _context(buildings, built_lots))
	check_true(bool(diff.get("ok", false)), "an attribute-only revision is allowed: %s" % str(diff.get("reason", "")))
	check_eq(((diff.get("lots", {}) as Dictionary).get("attributes", []) as Array).size(), 1, "the lot is an attribute change")
	check_eq(((diff.get("lots", {}) as Dictionary).get("reshaped", []) as Array).size(), 0, "its shape is untouched")

	var command := _revise_command(plan, diff, _moved_graph(), CommunityTransaction.current_revisions())
	check_true(CommandStack.commit(command), "the revision commits: %s" % command.get_last_refusal())
	check_eq(_parcel_ids().size(), 1, "there is still exactly one parcel")
	check_eq(String(_parcel_ids()[0]), String(parcel_id), "the built lot kept its parcel id")
	var revised := _parcels.get_parcel(parcel_id)
	check_true(revised.get_building_ids().has(&"bld_1"), "the building link survived")
	check_ne(int(revised.zone), zone_before, "the attribute changed")
	check_eq(String(plan.key_to_parcel_ids[&"block_0/lot_0"][0]), String(parcel_id), "the plan still maps the key to that id")
	var revised_zone := int(revised.zone)

	check_true(CommandStack.undo(), "the revision undoes")
	check_eq(String(_parcel_ids()[0]), String(parcel_id), "undo keeps the same occupied parcel")
	check_eq(int(_parcels.get_parcel(parcel_id).zone), zone_before, "and restores the old attributes")
	check_true(_parcels.get_parcel(parcel_id).get_building_ids().has(&"bld_1"), "with the building still linked")

	check_true(CommandStack.redo(), "the revision redoes")
	check_eq(String(_parcel_ids()[0]), String(parcel_id), "redo keeps the same occupied parcel")
	check_eq(int(_parcels.get_parcel(parcel_id).zone), revised_zone, "with the revised attributes")
	_end()


# --- review-fix: delete redo, notification coherence, CP5.4 milestones -------

## A building can be placed while the deletion is undone. The redo must re-check the
## occupants **before any write** and leave roads, lots, registry and treasury untouched.
func test_delete_redo_refuses_when_a_building_appeared_after_undo() -> void:
	_begin()
	var base := _commit_base()
	check_true(bool(base["ok"]), "the base community commits")
	var plan: CommunityPlan = base["plan"]
	var parcel_id: StringName = _parcels.get_parcels()[0].id
	var command := DeleteCommunityCommand.new()
	command.plan = plan
	command.registry = _registry
	check_true(CommandStack.commit(command), "the delete commits: %s" % command.get_last_refusal())
	check_eq(_registry.count(), 0, "the community is gone")
	check_true(CommandStack.undo(), "the delete undoes")
	check_eq(_registry.count(), 1, "the community is back")
	check_true(_parcels.assign_building(parcel_id, &"bld_redo", true), "a building is placed after undo")

	var road_before := _capture()
	var parcel_before := _parcel_polygons()
	var registry_before := hash_of(_registry.save_state())
	var balance_before := EconomyManager.get_balance_cents()
	check_false(command.redo(), "the direct redo refuses")
	check_true(str(command.get_last_refusal()).contains("bld_redo"),
		"the refusal names the building (got '%s')" % command.get_last_refusal())
	check_false(str(command.get_last_refusal()).contains("world changed"), "and keeps the specific reason")
	check_eq(_capture(), road_before, "no road was written")
	check_eq(hash_of(_parcel_polygons()), hash_of(parcel_before), "no lot was written")
	check_eq(hash_of(_registry.save_state()), registry_before, "the registry was not touched")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "the treasury was not touched")
	check_false(CommandStack.redo(), "the stack redo refuses too")
	check_eq(_registry.count(), 1, "and the community is still there")

	check_true(_parcels.release_building(parcel_id, &"bld_redo"), "the building is released")
	check_true(CommandStack.redo(), "with no occupant the redo is allowed again")
	check_eq(_registry.count(), 0, "the community is deleted")
	check_true(_parcels.get_parcels().is_empty(), "and its lots are gone")
	_end()


## A deletion is announced once and only once: listeners hear each lot removal at undo and
## at redo, and each restoration at undo, however the command is driven.
func test_delete_announces_every_parcel_removal_and_restoration_once() -> void:
	_begin()
	var base := _commit_base()
	check_true(bool(base["ok"]), "the base community commits")
	var plan: CommunityPlan = base["plan"]
	var removed: Array[StringName] = []
	var added: Array[StringName] = []
	var on_removed := func(id: StringName) -> void: removed.append(id)
	var on_added := func(id: StringName) -> void: added.append(id)
	_parcels.parcel_removed.connect(on_removed)
	_parcels.parcel_added.connect(on_added)
	var command := DeleteCommunityCommand.new()
	command.plan = plan
	command.registry = _registry

	check_true(command.execute(), "the direct delete succeeds")
	check_eq(removed.size(), 1, "the direct delete announces its lot removal once")
	check_eq(added.size(), 0, "and announces no addition")
	removed.clear()
	added.clear()
	check_true(command.undo(), "the direct undo restores")
	check_eq(added.size(), 1, "undo announces the restored lot once")
	check_eq(removed.size(), 0, "and announces no removal")
	removed.clear()
	added.clear()
	check_true(command.redo(), "the direct redo deletes again")
	check_eq(removed.size(), 1, "the redo announces the removal once")
	check_eq(added.size(), 0, "and no addition")
	_parcels.parcel_removed.disconnect(on_removed)
	_parcels.parcel_added.disconnect(on_added)
	_end()


## A revision's parcel changes are announced once each, in one publication point, and the
## adopted road ids stay the same through revise, undo and redo.
func test_revise_announces_changes_once_and_keeps_adopted_segment_ids() -> void:
	_begin()
	var base := _commit_base()
	check_true(bool(base["ok"]), "the base community commits")
	var plan: CommunityPlan = base["plan"]
	var second := _lot(LOT_RECT_SECOND, &"g:h")
	second["key"] = &"block_0/lot_1"
	var next := _evaluation({"lots": [_lot(), second]})
	var diff := PlanDiff.diff(_evaluation(), next, CommunityTransaction.plan_key_maps(plan), _context())
	check_true(bool(diff.get("ok", false)), "adding a lot is a valid revision: %s" % str(diff.get("reason", "")))
	var command := _revise_command(plan, diff, _graph(), CommunityTransaction.current_revisions())
	var segments_before := _segment_ids()
	var removed: Array[StringName] = []
	var added: Array[StringName] = []
	var on_removed := func(id: StringName) -> void: removed.append(id)
	var on_added := func(id: StringName) -> void: added.append(id)
	_parcels.parcel_removed.connect(on_removed)
	_parcels.parcel_added.connect(on_added)

	check_true(CommandStack.commit(command), "the revision commits: %s" % command.get_last_refusal())
	check_eq(added.size(), 1, "the new lot is announced once")
	check_eq(removed.size(), 0, "nothing is announced as removed")
	var second_id := String(plan.key_to_parcel_ids[&"block_0/lot_1"][0])
	removed.clear()
	added.clear()
	check_true(CommandStack.undo(), "the revision undoes")
	check_eq(removed.size(), 1, "undo announces the new lot's removal once")
	check_eq(String(removed[0]), second_id, "for the id it added")
	check_eq(_segment_ids(), segments_before, "undo leaves the generated segment ids alone")
	removed.clear()
	added.clear()
	check_true(CommandStack.redo(), "the revision redoes")
	check_eq(added.size(), 1, "redo announces the lot again once")
	check_eq(String(added[0]), second_id, "under the same parcel id")
	check_eq(_segment_ids(), segments_before, "and the same segment ids")
	_parcels.parcel_removed.disconnect(on_removed)
	_parcels.parcel_added.disconnect(on_added)
	_end()


## CP5.4's additive milestones come from the authored plan: absent on a fresh plan, set
## by the real action, cleared by undo, and true again when the plan is reopened.
func test_snapshot_milestones_follow_authored_steps_undo_and_reopen() -> void:
	_begin()
	var session := CommunityPlannerSession.new()
	session.setup(_registry)
	session.set_pipeline(StubPipeline.new())
	session.active = true
	var fresh := session.get_planner_snapshot()
	check_eq(fresh.get("area_closed"), false, "a fresh plan has no closed area")
	check_eq(fresh.get("entry_accepted"), false, "and no accepted entry")
	check_eq(fresh.get("pattern_chosen"), false, "and no chosen pattern")

	check_true(session.request_planner_action(&"select_pattern", {"pattern": "courts"}),
		"choosing a pattern succeeds: %s" % session.get_last_refusal())
	check_eq(session.get_planner_snapshot().get("pattern_chosen"), true, "the pattern milestone is set")
	check_true(session.undo(), "the pick undoes")
	check_eq(session.get_planner_snapshot().get("pattern_chosen"), false, "the milestone follows the undo")
	check_true(session.redo(), "the pick redoes")
	check_eq(session.get_planner_snapshot().get("pattern_chosen"), true, "and comes back")

	var authored := _plan()
	var entry := EntryNode.new()
	entry.id = &"entry_authored"
	entry.edge_index = 0
	entry.t_along_edge = 0.5
	authored.entries.append(entry)
	authored.is_committed = false
	check_true(session.load_plan(authored.to_save_dict()), "the authored plan reopens")
	var reopened := session.get_planner_snapshot()
	check_eq(reopened.get("area_closed"), true, "the closed boundary is reported")
	check_eq(reopened.get("entry_accepted"), true, "the authored entry is reported")
	check_eq(reopened.get("pattern_chosen"), true, "a reopened plan keeps its authored pattern")
	session.teardown()
	_end()


# --- waveguide: live site snapping, pairing and metadata (CP4.2 handoff) -----

func _boundary_rows(points: PackedVector2Array) -> Array:
	var rows: Array = []
	for index in points.size():
		var edge := CommunityEdge.new()
		edge.start = points[index]
		edge.end = points[(index + 1) % points.size()]
		rows.append(edge.to_dict())
	return rows


func _shifted_boundary(dx: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in BOUNDARY:
		out.append(point + Vector2(dx, 0.0))
	return out


## A drawn boundary within the weld radius is snapped onto the live neighbour during the
## edit itself, so the plan stores the neighbour's exact points (not an approximation).
func test_session_snaps_a_drawn_boundary_to_a_live_neighbour_exactly() -> void:
	_begin()
	var neighbour := _plan()
	neighbour.id = &"community_neighbour"
	neighbour.name = "Neighbour"
	check_true(_registry.add(neighbour), "the neighbour is in the registry")
	ServiceLocator.register(&"communities", _registry)
	var session := CommunityPlannerSession.new()
	session.setup(_registry)
	session.active = true
	var drawn := _shifted_boundary(100.4)
	check_true(session.apply_edit({"kind": &"set_edges", "edges": _boundary_rows(drawn)}, "draw"),
		"the boundary is drawn: %s" % session.get_last_refusal())
	var edges := session.plan.edges
	check_eq(edges.size(), 4, "four edges")
	check_eq(edges[3].start, Vector2(100.0, 100.0), "the shared corner is the neighbour's vertex, exactly")
	check_eq(edges[3].end, Vector2(100.0, 0.0), "and so is the other one")
	check_eq(edges[2].end, Vector2(100.0, 100.0), "the preceding edge ends on the same point")
	check_eq(edges[0].start, Vector2(100.0, 0.0), "the ring closes exactly")
	check_eq(edges[0].end, Vector2(200.4, 0.0), "far vertices are untouched")

	var site := session.get_site_metadata()
	check_eq(site.get("ok"), true, "the site reports a usable snap")
	check_eq(int((site.get("neighbours", {}) as Dictionary).get("welded_count", 0)), 2, "two vertices welded")
	check_eq(float((site.get("neighbours", {}) as Dictionary).get("overlap_after_m2", -1.0)), 0.0, "no shared area remains")
	check_eq(site.get("boundary"), PackedVector2Array([
		Vector2(100.0, 0.0), Vector2(200.4, 0.0), Vector2(200.4, 100.0), Vector2(100.0, 100.0),
	]), "the published snapped boundary is exact")
	check_true(session.get_planner_snapshot().has("site"), "the snapshot publishes the site metadata")
	check_eq(var_to_str(session.get_site_metadata()), var_to_str(session.get_site_metadata()),
		"the same plan and world give byte-identical metadata")
	session.teardown()
	ServiceLocator.unregister(&"communities")
	_end()


## Two entries facing each other across a shared edge are paired live, and that pairing is
## what the generator receives on its entry rows (the plan file is not rewritten).
func test_session_pairs_entries_and_publishes_them_to_the_pipeline() -> void:
	_begin()
	var neighbour := _plan()
	neighbour.id = &"community_neighbour"
	var neighbour_entry := EntryNode.new()
	neighbour_entry.id = &"entry_neighbour"
	neighbour_entry.edge_index = 1
	neighbour_entry.t_along_edge = 0.5
	neighbour.entries.append(neighbour_entry)
	check_true(_registry.add(neighbour), "the neighbour is in the registry")
	ServiceLocator.register(&"communities", _registry)

	var own := _plan()
	own.id = &"community_own"
	for edge in own.edges:
		edge.start += Vector2(100.0, 0.0)
		edge.end += Vector2(100.0, 0.0)
	var own_entry := EntryNode.new()
	own_entry.id = &"entry_own"
	own_entry.edge_index = 3
	own_entry.t_along_edge = 0.5
	own.entries.append(own_entry)
	var session := CommunityPlannerSession.new()
	session.setup(_registry)
	check_true(session.load_plan(own.to_save_dict()), "the drawn plan opens")
	session.active = true

	var site := session.get_site_metadata()
	var pairs: Array = site.get("pairs", [])
	check_eq(pairs.size(), 1, "one pair for the two facing entries")
	var pair: Dictionary = pairs[0]
	check_eq(String(pair.get("a_id", "")), "entry_own", "the pair names our entry")
	check_eq(String(pair.get("b_id", "")), "entry_neighbour", "and the neighbour's")
	check_eq(float(pair.get("distance", -1.0)), 0.0, "both anchors are the same exact point")
	var pair_id := StringName(str(pair.get("pair_id", "")))
	check_true(pair_id != &"", "the pair has an id")
	var own_row: Dictionary = (site.get("entries", []) as Array)[0]
	check_eq(StringName(str(own_row.get("pair_id", ""))), pair_id, "our site row carries it")
	check_eq(session.plan.entries[0].pair_id, pair_id, "the plan's entry now carries the pair id")

	var preview := session.build_preview_snapshot()
	check_true(preview.has("site"), "the generator snapshot carries the site")
	var rows: Array = preview.get("entries", [])
	check_eq(rows.size(), 1, "one entry row")
	check_eq(StringName(str((rows[0] as Dictionary).get("pair_id", ""))), pair_id,
		"the generator receives the pair id")
	var links: Array = (site.get("links", {}) as Dictionary).get("links", [])
	check_eq(links.size(), 1, "the entry is resolved even with no road")
	check_true(((site.get("links", {}) as Dictionary).get("unlinked", []) as Array).has(&"entry_own"),
		"and is reported as unlinked with an advisory")
	check_eq(var_to_str(session.get_site_metadata()), var_to_str(session.get_site_metadata()),
		"pairing is deterministic")
	session.teardown()
	ServiceLocator.unregister(&"communities")
	_end()
