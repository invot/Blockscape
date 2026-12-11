extends "res://tests/TestCase.gd"
## CP4.1 (lane P) - validation gates and the one atomic commit command.
##
## Every test runs against a REAL `RoadNetwork` (registered as lane R's `&"road_batch"`),
## a REAL `ParcelManager` (registered as `&"parcels"`), a REAL `CommunityRegistry` and the
## real `EconomyManager` autoload. The evaluator is a fixture dictionary with the same
## shape `PlanEvaluator.evaluate()` returns, so the gates, the quote, the parcel payload
## and the road batch rows are exercised without a worker thread.
##
## Covered (CP4.1 prompt): commit charges exactly the quote; one CommandStack entry;
## undo restores segment/node ids counts, parcels, registry and treasury; redo reproduces
## the same ids; insufficient funds refuses with nothing changed; a failure injected at
## register_batch rolls the roads back; a road placed after quoting makes commit refuse
## and the new quote differs; every gate has a failing fixture; a mismatched
## quote_revision is refused.

static var BOUNDARY := PackedVector2Array([
	Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0), Vector2(0.0, 100.0),
])
## The one fixture lot: 10 x 30 m, exactly covering its block.
static var LOT_RECT := PackedVector2Array([
	Vector2(60.0, 60.0), Vector2(70.0, 60.0), Vector2(70.0, 90.0), Vector2(60.0, 90.0),
])
const START_BALANCE := 10_000_000
const QUOTE_CENTS := 100_000


## A parcel service that refuses every batch, to prove the road half rolls back. It
## advertises the deferred staging API, like the real manager, so the injected failure
## happens inside a commit that has not announced anything yet.
class RefusingParcels extends RefCounted:
	var remove_calls := 0

	func register_batch(_parcels: Array) -> bool:
		return false

	func register_batch_deferred(_parcels: Array) -> bool:
		return false

	func announce_batch(_ids: Array) -> void:
		pass

	func remove_batch_deferred(_ids: Array) -> Array[ZoneParcel]:
		remove_calls += 1
		return []

	func remove_batch(_ids: Array) -> Array[ZoneParcel]:
		remove_calls += 1
		return []

	func get_parcel(_id: StringName) -> ZoneParcel:
		return null

	func get_parcels() -> Array[ZoneParcel]:
		return []

	func get_revision() -> int:
		return 0


## The command's re-prepare seam: hands back whatever dictionary was staged.
class PreparedSource extends RefCounted:
	var next: Dictionary = {}

	func take() -> Dictionary:
		return next


## A synchronous pipeline for the session test.
class StubPipeline extends RefCounted:
	var evaluation: Dictionary = {}
	var latest: Dictionary = {}

	func submit(snapshot: Dictionary) -> int:
		latest = evaluation.duplicate(true)
		latest["revision"] = int(snapshot.get("revision", 0))
		return int(latest["revision"])

	func evaluate_now(_snapshot: Dictionary) -> Dictionary:
		latest = evaluation.duplicate(true)
		return latest

	func get_latest() -> Dictionary:
		return latest


# --- harness ----------------------------------------------------------------

var _ids_before: Dictionary = {}
var _net: RoadNetwork = null
var _planner: RoadBatchPlanner = null
var _parcels: ParcelManager = null
var _registry: CommunityRegistry = null
var _previous_batch: Object = null
var _previous_parcels: Object = null
var _parcel_events := 0
var _road_events := 0
var _fund_events := 0
var _signal_log: Array[String] = []
## The world as the first observer saw it, recorded by whichever listener ran first.
var _first_seen: Dictionary = {}


func _begin() -> void:
	_ids_before = Ids.snapshot()
	Ids.reset()
	GridManager.reset()
	EconomyManager.reset(START_BALANCE)
	CommandStack.clear()
	RoadService.set_network(null)
	_previous_batch = ServiceLocator.get_service(&"road_batch")
	_previous_parcels = ServiceLocator.get_service(&"parcels")
	_net = RoadNetwork.new()
	get_tree_root().add_child(_net)
	RoadService.set_network(_net)
	_planner = RoadBatchPlanner.new(_net, RoadProfileLibrary.new(false))
	ServiceLocator.register(&"road_batch", _planner)
	_parcels = ParcelManager.new()
	# `_ready()` registers itself as `&"parcels"` (CP2.4).
	get_tree_root().add_child(_parcels)
	_registry = CommunityRegistry.new()
	get_tree_root().add_child(_registry)
	_parcel_events = 0
	_road_events = 0
	_fund_events = 0
	_signal_log = []
	_first_seen = {}
	if not EventBus.parcel_changed.is_connected(_count_parcel):
		EventBus.parcel_changed.connect(_count_parcel)
	if not EventBus.road_network_changed.is_connected(_count_road):
		EventBus.road_network_changed.connect(_count_road)
	if not EventBus.funds_changed.is_connected(_count_funds):
		EventBus.funds_changed.connect(_count_funds)


func _end() -> void:
	if EventBus.parcel_changed.is_connected(_count_parcel):
		EventBus.parcel_changed.disconnect(_count_parcel)
	if EventBus.road_network_changed.is_connected(_count_road):
		EventBus.road_network_changed.disconnect(_count_road)
	if EventBus.funds_changed.is_connected(_count_funds):
		EventBus.funds_changed.disconnect(_count_funds)
	ServiceLocator.unregister(&"road_batch", _planner)
	ServiceLocator.unregister(&"parcels", _parcels)
	# A test may have replaced the manager with a refusing fake; clear it either way.
	ServiceLocator.unregister(&"parcels")
	if _previous_batch != null:
		ServiceLocator.register(&"road_batch", _previous_batch)
	if _previous_parcels != null:
		ServiceLocator.register(&"parcels", _previous_parcels)
	_dispose(_net)
	_dispose(_parcels)
	_dispose(_registry)
	RoadService.set_network(null)
	CommandStack.clear()
	Ids.restore(_ids_before)


func _count_parcel(_id: StringName) -> void:
	_parcel_events += 1
	_note_signal(&"parcel")


func _count_road() -> void:
	_road_events += 1
	_note_signal(&"road")


func _count_funds(_balance: int, _delta: int) -> void:
	_fund_events += 1
	_note_signal(&"funds")


## Record what the world looked like the first time any listener ran, so a test can
## assert no observer ever saw a half-built community.
func _note_signal(kind: StringName) -> void:
	_signal_log.append(String(kind))
	if not _first_seen.is_empty():
		return
	_first_seen = {
		"kind": String(kind),
		"segments": _net.get_segments().size() if _net != null else -1,
		"nodes": _net.get_nodes().size() if _net != null else -1,
		"parcels": _parcels.get_count() if _parcels != null else -1,
		"registry": _registry.count() if _registry != null else -1,
		"balance": EconomyManager.get_balance_cents(),
	}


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
	is_curve: bool = false, bulge: float = 0.0, profile_id: StringName = &"street"
) -> Dictionary:
	return {
		"key": key, "a": a, "b": b, "class": &"local", "profile_id": profile_id,
		"is_curve": is_curve, "bulge": bulge,
		"points": PackedVector2Array([a_pos, b_pos]),
		"half_width": 6.0, "source": &"generated", "existing_segment_id": &"",
	}


## Two street legs meeting at 90° at n0, well inside the boundary.
func _graph() -> Dictionary:
	return {
		"version": 1,
		"nodes": [
			_node(&"n0", 20.0, 20.0),
			_node(&"n1", 40.0, 20.0),
			_node(&"n2", 20.0, 40.0),
		],
		"edges": [
			_edge(&"g:h", &"n0", Vector2(20, 20), &"n1", Vector2(40, 20)),
			_edge(&"g:v", &"n0", Vector2(20, 20), &"n2", Vector2(20, 40)),
		],
		"issues": [],
	}


func _block() -> Dictionary:
	return {"key": &"block_0", "polygon": LOT_RECT, "holes": [], "alley": false}


func _lot() -> Dictionary:
	return {
		"key": &"block_0/lot_0",
		"block_key": &"block_0",
		"kind": &"lot",
		"polygon": LOT_RECT,
		"frontage_m": 10.0,
		"depth_m": 30.0,
		"area_m2": 300.0,
		"frontage_edge": &"g:h",
		"access_edge": &"g:h",
		"garage": &"front",
		"setbacks_m": Vector3(7.6, 1.5, 6.1),
		"zone": 0,
		"pinned": false,
		"frontage_stretches": [{"edge_key": &"g:h", "kind": &"local", "length_m": 10.0}],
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


func _command(prepared: Dictionary, source: PreparedSource = null) -> CommunityCommitCommand:
	var command := CommunityCommitCommand.new()
	command.plan = prepared.get("plan") as CommunityPlan
	command.prepared = prepared
	command.registry = _registry
	if source != null:
		command.prepare_callable = Callable(source, "take")
	return command


func _has(issues: Array, code: StringName) -> bool:
	for raw in issues:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("code", &""))) == code:
			return true
	return false


func _severity(issues: Array, code: StringName) -> StringName:
	for raw in issues:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("code", &""))) == code:
			return StringName(str((raw as Dictionary).get("severity", &"")))
	return &""


func _node_ids() -> Array[String]:
	var out: Array[String] = []
	for node in _net.get_nodes():
		out.append(String(node.id))
	out.sort()
	return out


func _segment_ids() -> Array[String]:
	var out: Array[String] = []
	for segment in _net.get_segments():
		out.append(String(segment.id))
	out.sort()
	return out


# --- prepare ----------------------------------------------------------------

func test_prepare_builds_the_quote_gates_and_payload() -> void:
	_begin()
	var plan := _plan()
	plan.id = &""
	var ids_before := Ids.snapshot()
	var prepared := CommunityTransaction.prepare(plan, _evaluation(), _world())

	check_true(bool(prepared.get("ok", false)), "the fixture plan is committable")
	check_eq(int((prepared.get("quote", {}) as Dictionary).get("total_cents", 0)), QUOTE_CENTS, "the quote is the evaluator's")
	check_eq((prepared.get("issues", []) as Array).size(), 0, "the fixture raises no issue")
	check_eq((prepared.get("road_edges", []) as Array).size(), 2, "both street legs are batch rows")
	check_eq(((prepared.get("road_edges", []) as Array)[0] as Dictionary).get("nodes", []).size(), 3, "the node table rides with every row")
	var rows: Array = prepared.get("parcels", [])
	check_eq(rows.size(), 1, "the one lot becomes one parcel row")
	var row: Dictionary = rows[0]
	check_eq(row.get("lot_key", &""), &"block_0/lot_0", "the plan key is kept")
	check_eq(row.get("garage", &""), &"front", "the garage choice is carried")
	check_eq(row.get("setbacks_m", Vector3.ZERO), Vector3(7.6, 1.5, 6.1), "the setbacks are carried")
	var frontage_dir: Vector2 = row.get("frontage_dir", Vector2.ZERO)
	check_almost(frontage_dir.length(), 1.0, 0.001, "the frontage normal is unit length")
	var centroid := Vector2.ZERO
	for point in LOT_RECT:
		centroid += point
	centroid /= float(LOT_RECT.size())
	var toward_edge := Vector2(30.0, 20.0) - centroid
	check_true(frontage_dir.dot(toward_edge) > 0.0, "the frontage normal points at its street")
	check_eq((prepared.get("entry", {}) as Dictionary).get("id", &""), &"entry_0", "the road entry is reported")
	check_true((prepared.get("revisions", {}) as Dictionary).has("terrain"), "the terrain revision is recorded")

	# The review-fix: staging allocates nothing and leaves the draft id empty.
	check_eq(plan.id, &"", "prepare() does not stamp an id on the draft")
	check_eq(Ids.snapshot(), ids_before, "prepare() moves no id counter")
	check_eq(CommandStack.get_undo_count(), 0, "prepare() commits nothing")
	check_eq(_parcels.get_count(), 0, "prepare() registers no lot")

	# And the accepted execution turns the row into the real parcel.
	check_true(CommandStack.commit(_command(prepared)), "the prepared rows commit")
	var parcel: ZoneParcel = _parcels.get_parcels()[0]
	check_true(String(parcel.id).begins_with("parcel_"), "the parcel gets an Ids.next(&\"parcel\") id on commit")
	check_true(String(plan.id).begins_with("community_"), "the plan gets its id on commit")
	check_eq(parcel.community_id, plan.id, "the parcel names its community")
	check_eq(parcel.lot_key, &"block_0/lot_0", "the registered parcel keeps the plan key")
	_end()


# --- commit -----------------------------------------------------------------

func test_commit_charges_the_quote_once_and_is_one_entry() -> void:
	_begin()
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation(), _world())
	var command := _command(prepared)
	var committed := CommandStack.commit(command)

	check_true(committed, "the commit command succeeds")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE - QUOTE_CENTS, "exactly the quote was charged")
	check_eq(command.cost_cents, -QUOTE_CENTS, "cost_cents records the spend")
	check_eq(CommandStack.get_undo_count(), 1, "one community is one undo entry")
	check_eq(_net.get_nodes().size(), 3, "three road nodes were built")
	check_eq(_net.get_segments().size(), 2, "two road segments were built")
	check_eq(_parcels.get_count(), 1, "the lot is registered")
	check_eq(_registry.count(), 1, "the plan is committed in the registry")
	var stored: CommunityPlan = _registry.get_community(&"community_test")
	check_true(stored != null, "the registry stores the plan")
	check_true(stored.is_committed, "the stored plan is marked committed")
	check_true(stored.key_to_segment_ids.size() > 0, "the stored plan carries its segment ids")
	check_true((prepared.get("plan") as CommunityPlan).is_committed, "the session's plan is marked committed")
	var lot: ZoneParcel = _parcels.get_parcels()[0]
	check_eq(lot.community_id, &"community_test", "the lot is a community lot")
	check_eq(_parcels.community_parcels(&"community_test").size(), 1, "the community owns exactly one lot")
	check_eq(_parcel_events, 1, "one parcel_changed for one lot")
	_end()


func test_undo_restores_exactly_and_redo_reproduces_ids() -> void:
	_begin()
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation(), _world())
	check_true(CommandStack.commit(_command(prepared)), "the commit succeeds")
	var nodes_after := _node_ids()
	var segments_after := _segment_ids()
	var parcel_after := String(_parcels.get_parcels()[0].id)
	var state_after := var_to_str(_net.capture_state())

	check_true(CommandStack.undo(), "one undo reverses the community")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE, "the treasury is restored to the cent")
	check_eq(_net.get_nodes().size(), 0, "every road node is gone")
	check_eq(_net.get_segments().size(), 0, "every road segment is gone")
	check_eq(_parcels.get_count(), 0, "every parcel is gone")
	check_eq(_registry.count(), 0, "the plan left the registry")
	check_false((prepared.get("plan") as CommunityPlan).is_committed, "the plan is uncommitted again")
	check_false(CommandStack.undo(), "a second undo does nothing")

	check_true(CommandStack.redo(), "one redo rebuilds the community")
	check_eq(_node_ids(), nodes_after, "redo reproduces the same node ids")
	check_eq(_segment_ids(), segments_after, "redo reproduces the same segment ids")
	check_eq(String(_parcels.get_parcels()[0].id), parcel_after, "redo reproduces the same parcel id")
	check_eq(var_to_str(_net.capture_state()), state_after, "redo reproduces the same road graph")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE - QUOTE_CENTS, "redo charges the same quote once")
	check_eq(CommandStack.get_undo_count(), 1, "redo leaves one undo entry")
	_end()


func test_insufficient_funds_refuses_with_nothing_changed() -> void:
	_begin()
	EconomyManager.reset(50_000)
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation(), _world())
	var command := _command(prepared)
	check_false(CommandStack.commit(command), "a short treasury refuses the commit")
	check_true(command.get_last_refusal().contains("Not enough funds"), "the refusal names the funds")
	check_eq(EconomyManager.get_balance_cents(), 50_000, "the treasury is untouched")
	check_eq(_net.get_segments().size(), 0, "no road was built")
	check_eq(_parcels.get_count(), 0, "no parcel was registered")
	check_eq(_registry.count(), 0, "nothing entered the registry")
	check_eq(CommandStack.get_undo_count(), 0, "a refused command is not pushed")
	_end()


func test_failed_parcel_batch_rolls_the_roads_back() -> void:
	_begin()
	var refusing := RefusingParcels.new()
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.register(&"parcels", refusing)
	var before := var_to_str(_net.capture_state())
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation(), _world())
	var command := _command(prepared)
	check_false(CommandStack.commit(command), "a refused parcel batch fails the commit")
	check_eq(var_to_str(_net.capture_state()), before, "the road graph is restored exactly")
	check_eq(_net.get_segments().size(), 0, "no road segment survives")
	check_eq(_registry.count(), 0, "nothing entered the registry")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE, "nothing was charged")
	check_eq(_parcel_events, 0, "no half-world parcel signal was emitted")
	check_eq(refusing.remove_calls, 0, "the rollback used no parcel removal (nothing was added)")
	check_eq(CommandStack.get_undo_count(), 0, "the refused command is not pushed")
	_end()


func test_stale_quote_refuses_and_the_new_quote_differs() -> void:
	_begin()
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation(), _world())
	# A road appears after the quote was taken: the road revision moves.
	_net.add_node(Vector3(5.0, 0.0, 5.0))
	check_true(RoadService.get_revision() != int((prepared.get("revisions", {}) as Dictionary).get("roads", -1)), "the world moved")
	var re_quoted := _evaluation({
		"quote": {
			"items": [{"label": "Roads", "cents": QUOTE_CENTS + 50_000}],
			"total_cents": QUOTE_CENTS + 50_000,
			"revision": 12,
		},
	})
	re_quoted["revision"] = 12
	var source := PreparedSource.new()
	source.next = CommunityTransaction.prepare(_plan(), re_quoted, _world())
	check_eq(int((source.next.get("quote", {}) as Dictionary).get("total_cents", 0)), QUOTE_CENTS + 50_000, "the new quote differs")
	var command := _command(prepared, source)
	check_false(CommandStack.commit(command), "a changed quote is refused")
	check_true(command.get_last_refusal().contains("changed"), "the refusal asks for a new confirmation")
	check_eq(_parcels.get_count(), 0, "no parcel was written")
	check_eq(_registry.count(), 0, "no community was stored")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE, "nothing was charged")
	check_eq(_net.get_segments().size(), 0, "no street was built")
	_end()


# --- gates ------------------------------------------------------------------

func test_each_gate_reports_its_fixture() -> void:
	_begin()
	var small := _evaluation({
		"boundary": PackedVector2Array([
			Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10),
		]),
	})
	var issues := ValidationGates.run(small, _world())
	check_true(_has(issues, &"area_too_small"), "Gate 1: a 100 m² area is blocking")
	check_eq(_severity(issues, &"area_too_small"), &"blocking", "Gate 1 severity is blocking")

	var crossing := _evaluation({
		"boundary": PackedVector2Array([
			Vector2(0, 0), Vector2(100, 100), Vector2(100, 0), Vector2(0, 100),
		]),
	})
	check_true(_has(ValidationGates.run(crossing, _world()), &"boundary_not_simple"), "Gate 1: a crossing area is blocking")

	var outside := _evaluation({})
	check_true(
		_has(ValidationGates.run(outside, _world({"bounds": Rect2(0, 0, 50, 50)})), &"out_of_bounds"),
		"Gate 1: an area outside the district is blocking"
	)
	var overlapping := _evaluation({})
	check_true(
		_has(ValidationGates.run(overlapping, _world({
			"communities": [{"id": &"other", "name": "Other", "polygon": BOUNDARY}],
		})), &"overlaps_community"),
		"Gate 1: a community overlap is blocking"
	)
	check_false(
		_has(ValidationGates.run(overlapping, _world({
			"plan_id": &"other",
			"communities": [{"id": &"other", "name": "Other", "polygon": BOUNDARY}],
		})), &"overlaps_community"),
		"Gate 1: a revision does not overlap itself"
	)
	var parcel_overlap := _evaluation({})
	check_true(
		_has(ValidationGates.run(parcel_overlap, _world({
			"parcel_polygons": [BOUNDARY], "parcel_ids": [&"parcel_1"],
		})), &"overlaps_parcel"),
		"Gate 1: an existing lot is blocking"
	)
	check_true(
		_has(ValidationGates.run(_evaluation({}), _world({"lot_depth_m": 60.0})), &"area_too_thin"),
		"Gate 1: a thin area is advisory"
	)
	check_eq(_severity(ValidationGates.run(_evaluation({}), _world({"lot_depth_m": 60.0})), &"area_too_thin"), &"advisory", "thin area severity")

	var no_entry := _evaluation({"entries": []})
	check_true(_has(ValidationGates.run(no_entry, _world()), &"no_road_entry"), "Gate 2: no road entry is blocking")
	check_eq(_severity(ValidationGates.run(no_entry, _world()), &"no_road_entry"), &"blocking", "no entry severity")
	var unlinked := _evaluation({"entries": [{"id": &"e1", "mode": &"road", "linked": false}]})
	check_true(_has(ValidationGates.run(unlinked, _world()), &"entry_unlinked"), "Gate 2: an unlinked entry is advisory")
	check_eq(_severity(ValidationGates.run(unlinked, _world()), &"entry_unlinked"), &"advisory", "unlinked entry severity")

	var acute := _graph()
	(acute["edges"] as Array).append(_edge(&"g:acute", &"n1", Vector2(40, 20), &"n3", Vector2(30, 25)))
	(acute["nodes"] as Array).append(_node(&"n3", 30.0, 25.0))
	check_true(
		_has(ValidationGates.run(_evaluation({"street_graph": acute}), _world()), &"junction_too_acute"),
		"Gate 3: an under-45° junction is blocking"
	)
	var tight := _graph()
	tight["edges"] = [_edge(&"g:c", &"n0", Vector2(20, 20), &"n1", Vector2(40, 20), true, 2.0)]
	tight["nodes"] = [_node(&"n0", 20.0, 20.0), _node(&"n1", 40.0, 20.0)]
	check_true(
		_has(ValidationGates.run(_evaluation({"street_graph": tight}), _world()), &"street_radius_tight"),
		"Gate 3: a tight street radius is blocking"
	)

	var bare_block := _evaluation({"blocks": [{"key": &"block_0", "polygon": PackedVector2Array([
		Vector2(60, 60), Vector2(70, 60), Vector2(70, 95), Vector2(60, 95),
	]), "holes": [], "alley": false}]})
	check_true(_has(ValidationGates.run(bare_block, _world()), &"coverage_incomplete"), "Gate 4: an uncovered block is blocking")
	var empty_block := _evaluation({"lots": [], "blocks": [
		{"key": &"block_1", "polygon": LOT_RECT, "holes": [], "alley": false},
	]})
	check_true(
		_has(ValidationGates.run(empty_block, _world()), &"coverage_incomplete"),
		"Gate 4: a buildable block with zero lots is blocking"
	)
	var zone_lot := _lot()
	zone_lot["block_key"] = &""
	zone_lot["kind"] = &"commons"
	check_false(
		_has(ValidationGates.run(_evaluation({
			"lots": [zone_lot],
			"blocks": [{"key": &"block_1", "polygon": LOT_RECT, "holes": [], "alley": false}],
		}), _world()), &"coverage_incomplete"),
		"Gate 4: a carved zone block with its own items is not a false blocker"
	)
	var sliver := _evaluation({"lots": [], "blocks": [{
		"key": &"block_2", "holes": [], "alley": false,
		"polygon": PackedVector2Array([
			Vector2(0, 0), Vector2(0.4, 0), Vector2(0.4, 0.4), Vector2(0, 0.4),
		]),
	}]})
	check_false(
		_has(ValidationGates.run(sliver, _world()), &"coverage_incomplete"),
		"Gate 4: a sub-square-metre sliver is not an unbuilt block"
	)
	var narrow := _lot()
	narrow["frontage_m"] = 5.0
	check_true(
		_has(ValidationGates.run(_evaluation({"lots": [narrow]}), _world()), &"lot_too_narrow"),
		"Gate 4: a narrow lot is reported"
	)
	check_eq(
		_severity(ValidationGates.run(_evaluation({"lots": [narrow]}), _world()), &"lot_too_narrow"),
		&"advisory",
		"Gate 4: a narrow lot is advisory (the shipped generator always has remnants)"
	)
	var tiny := _lot()
	tiny["area_m2"] = 50.0
	check_true(
		_has(ValidationGates.run(_evaluation({"lots": [tiny]}), _world()), &"lot_too_small"),
		"Gate 4: a tiny lot is reported"
	)
	check_eq(
		_severity(ValidationGates.run(_evaluation({"lots": [tiny]}), _world()), &"lot_too_small"),
		&"advisory",
		"Gate 4: a tiny lot is advisory"
	)
	var alley_only := _lot()
	alley_only["frontage_stretches"] = [{"edge_key": &"g:v", "kind": &"alley", "length_m": 10.0}]
	check_true(
		_has(ValidationGates.run(_evaluation({"lots": [alley_only]}), _world()), &"lot_alley_only"),
		"Gate 4: an alley-only lot is advisory"
	)
	check_eq(
		_severity(ValidationGates.run(_evaluation({"lots": [alley_only]}), _world()), &"lot_alley_only"),
		&"advisory", "alley-only severity"
	)
	check_true(
		_has(ValidationGates.run(_evaluation({"orphaned_overrides": [{"key": &"block_0/lot_9"}]}), _world()), &"override_orphaned"),
		"Gate 4: an orphaned override is advisory"
	)
	_end()


# --- session ----------------------------------------------------------------

## A blocking gate refuses commit through the real session, and the snapshot the HUD
## reads already says `can_commit: false` with the blocking code listed.
func test_session_gate_refusal_and_fix_routing() -> void:
	_begin()
	var session := CommunityPlannerSession.new()
	session.setup(_registry, _plan())
	var pipeline := StubPipeline.new()
	pipeline.evaluation = _evaluation({"entries": []})
	session.set_pipeline(pipeline)
	session.set_active(true)

	check_false(session.can_commit(), "a blocking gate keeps Commit disabled")
	check_false(session.request_planner_action(&"commit", {}), "commit refuses a gate failure")
	check_true(session.get_last_commit_refusal().contains("road entry"), "the refusal names the gate")
	check_eq(_registry.count(), 0, "nothing was committed")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE, "nothing was charged")

	# An advisory-only plan commits, and its issue carries a working fix descriptor.
	var alley_only := _lot()
	alley_only["frontage_stretches"] = [{"edge_key": &"g:v", "kind": &"alley", "length_m": 10.0}]
	pipeline.evaluation = _evaluation({"lots": [alley_only]})
	# HUD v2 step gate: Review needs one accepted entry on the plan.
	session.apply_edit(
		{"kind": &"set_entries", "entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]},
		"Entry"
	)
	session.request_planner_action(&"select_step", {"step": &"review"})
	check_true(session.request_planner_action(&"commit", {}), "an advisory does not block commit")
	check_true(session.request_planner_action(&"fix_issue", {
		"code": &"lot_alley_only", "target_key": &"block_0/lot_0",
	}), "fix_issue accepts a gate descriptor")
	check_eq(session.get_step(), &"lots", "the fix routed to the Lots step")
	check_eq(StringName(str(session.selection.get("key", &""))), &"block_0/lot_0", "the fix selected the lot")
	check_false(session.request_planner_action(&"fix_issue", {"code": &"no_such_issue"}), "an unknown issue refuses")
	var presets: Array = session.get_planner_snapshot()["presets"]
	check_true(presets is Array, "the snapshot always publishes a presets list")
	check_false(session.request_planner_action(&"apply_preset", {"id": &"no_such_preset"}), "an unknown preset refuses cleanly")
	if ResourceLoader.exists("res://systems/community/generation/PresetLibrary.gd") and not presets.is_empty():
		var preset_id := StringName(str((presets[0] as Dictionary).get("id", &"")))
		check_true(
			session.request_planner_action(&"apply_preset", {"id": preset_id}),
			"CP4.5's first preset applies through the session"
		)
		check_true(session.get_plan().is_closed(), "an applied preset is a closed plan")
	session.teardown()
	_end()


func test_session_commit_requires_the_matching_quote_revision() -> void:
	_begin()
	var session := CommunityPlannerSession.new()
	session.setup(_registry, _plan())
	var pipeline := StubPipeline.new()
	pipeline.evaluation = _evaluation()
	session.set_pipeline(pipeline)
	session.set_active(true)
	# HUD v2 step gate: Review needs one accepted entry.
	check_true(session.apply_edit({"kind": &"set_entries", "entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]}, "Entry"), "an entry is accepted")

	check_true(session.request_planner_action(&"commit", {}), "commit opens the confirm")
	var confirm := session.get_commit_confirm()
	check_eq(int(confirm.get("quote_revision", -1)), 11, "the confirm names the quote revision")
	check_eq(int(confirm.get("total_cents", 0)), QUOTE_CENTS, "the confirm shows the quote")
	check_eq(int(confirm.get("balance_after_cents", 0)), START_BALANCE - QUOTE_CENTS, "the confirm shows the balance after")
	check_eq(session.get_step(), &"review", "commit opens the Review step")

	check_false(
		session.request_planner_action(&"confirm_commit", {"quote_revision": 12}),
		"a mismatched quote_revision is refused"
	)
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE, "the refusal charged nothing")
	check_eq(_registry.count(), 0, "the refusal stored nothing")
	check_eq(CommandStack.get_undo_count(), 0, "the refusal pushed nothing")

	check_true(session.request_planner_action(&"commit", {}), "the confirm can be opened again")
	check_true(
		session.request_planner_action(&"confirm_commit", {"quote_revision": 11}),
		"the matching quote_revision commits"
	)
	check_false(session.is_active(), "a committed community closes the planner")
	check_true(session.get_plan().is_committed, "the plan is marked committed")
	check_eq(_registry.count(), 1, "the registry holds the community")
	check_eq(_parcels.community_parcels(&"community_test").size(), 1, "the community owns its lot")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE - QUOTE_CENTS, "the commit charged the quote")
	check_eq(CommandStack.get_undo_count(), 1, "the commit is one undo entry")
	session.teardown()
	_end()


# --- review-fix: staging, publication order, adopted roads -------------------

## Opening, re-quoting and refusing a confirm must not advance `Ids` and must not stamp
## an id on the draft: allocation belongs to the accepted execution only.
func test_cancelled_and_rejected_quotes_burn_no_ids_and_leave_the_draft() -> void:
	_begin()
	var plan := _plan()
	plan.id = &""
	var session := CommunityPlannerSession.new()
	session.setup(_registry, plan)
	var pipeline := StubPipeline.new()
	pipeline.evaluation = _evaluation()
	session.set_pipeline(pipeline)
	session.set_active(true)
	var ids_before := Ids.snapshot()

	check_true(session.request_planner_action(&"commit", {}), "the confirm opens")
	check_eq(Ids.snapshot(), ids_before, "opening the confirm allocates no id")
	check_eq(plan.id, &"", "opening the confirm does not stamp the draft")
	check_false(plan.is_committed, "opening the confirm does not commit the draft")

	check_false(
		session.request_planner_action(&"confirm_commit", {"quote_revision": 99}),
		"a mismatched quote is refused"
	)
	check_eq(Ids.snapshot(), ids_before, "the refused quote burns no id")
	check_eq(plan.id, &"", "the refused quote leaves the draft id empty")
	check_eq(_registry.count(), 0, "the refused quote stores nothing")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE, "the refused quote charges nothing")

	check_true(session.request_planner_action(&"commit", {}), "the confirm can be opened again")
	check_eq(Ids.snapshot(), ids_before, "re-quoting allocates no id")
	check_eq(int((session.get_commit_confirm() as Dictionary).get("quote_revision", -1)), 11, "the new quote is the current one")

	# A gate refusal on the same draft is the third path that must not allocate.
	pipeline.evaluation = _evaluation({"entries": []})
	check_false(session.request_planner_action(&"commit", {}), "a gate failure refuses the confirm")
	check_eq(Ids.snapshot(), ids_before, "a refused plan burns no id")
	check_eq(plan.id, &"", "a refused plan leaves the draft id empty")
	session.teardown()
	_end()


## The first listener to run after a commit already sees roads, lots, registry and
## treasury finished; the parcel and road announcements come after it.
func test_the_first_observer_sees_the_whole_committed_state() -> void:
	_begin()
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation(), _world())
	check_true(CommandStack.commit(_command(prepared)), "the commit succeeds")

	check_eq(String(_first_seen.get("kind", "")), "funds", "the treasury is the first thing published")
	check_eq(int(_first_seen.get("segments", -1)), 2, "the first observer sees both streets")
	check_eq(int(_first_seen.get("nodes", -1)), 3, "the first observer sees every node")
	check_eq(int(_first_seen.get("parcels", -1)), 1, "the first observer sees the lot")
	check_eq(int(_first_seen.get("registry", -1)), 1, "the first observer sees the community")
	check_eq(int(_first_seen.get("balance", -1)), START_BALANCE - QUOTE_CENTS, "the first observer sees the charge")
	check_eq(_signal_log.size() > 1, true, "the lot and road announcements follow")
	check_eq(_signal_log[0], "funds", "funds_changed leads the publication order")
	check_true(_signal_log.has("parcel"), "the parcel is announced")
	check_true(_signal_log.has("road"), "the road graph is announced once")
	_end()


## A failure after the roads are built: nothing was announced, the graph is byte-equal,
## the allocator is back, and the draft still has no id.
func test_failure_after_roads_emits_nothing_and_restores_the_allocator() -> void:
	_begin()
	var refusing := RefusingParcels.new()
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.register(&"parcels", refusing)
	var ids_before := Ids.snapshot()
	var before := var_to_str(_net.capture_state())
	var plan := _plan()
	plan.id = &""
	check_true(bool(CommunityTransaction.prepare(plan, _evaluation(), _world()).get("ok", false)), "the quote is valid")
	var prepared := CommunityTransaction.prepare(plan, _evaluation(), _world())
	var command := _command(prepared)
	check_false(CommandStack.commit(command), "the failed lot batch fails the commit")

	check_eq(var_to_str(_net.capture_state()), before, "the road graph is restored exactly")
	check_eq(Ids.snapshot(), ids_before, "the ids this attempt allocated are back")
	check_eq(plan.id, &"", "the draft id is back to empty")
	check_eq(_parcel_events, 0, "no listener saw a parcel change")
	check_eq(_road_events, 0, "no listener saw the road graph change")
	check_eq(_fund_events, 0, "no listener saw the treasury change")
	check_eq(_signal_log.size(), 0, "the failed commit published nothing at all")
	check_eq(_registry.count(), 0, "nothing entered the registry")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE, "nothing was charged")
	check_eq(CommandStack.get_undo_count(), 0, "a refused command is not pushed")
	_end()


## CP4.2 handoff: an adopted road is mapped to the segment already on the network, is
## never rebuilt and is never charged.
func test_adopted_roads_are_mapped_not_rebuilt_or_charged() -> void:
	_begin()
	var profile := RoadProfileLibrary.new(false).get_profile(&"street")
	var placement := _net.plan_placement(&"", Vector3(0.0, 0.0, 80.0), Vector3(40.0, 0.0, 80.0), profile, false, 0.0)
	check_true(bool(placement.get("ok", false)), "the adopted road is seeded on the network")
	_net.apply_plan(placement)
	check_eq(_net.get_segments().size(), 1, "one adopted segment exists before the commit")
	var adopted_id := _net.get_segments()[0].id
	var adopted_points := var_to_str(_net.get_segment(adopted_id).control_points)
	_parcel_events = 0
	_road_events = 0
	_fund_events = 0
	_signal_log = []
	_first_seen = {}

	var graph := _graph()
	(graph["edges"] as Array).append({
		"key": &"g:ext", "a": &"e0", "b": &"e1", "class": &"local", "profile_id": &"street",
		"is_curve": false, "bulge": 0.0,
		"points": PackedVector2Array([Vector2(0.0, 80.0), Vector2(40.0, 80.0)]),
		"source": &"existing", "existing_segment_id": adopted_id,
		"a_pos": Vector2(0.0, 80.0), "b_pos": Vector2(40.0, 80.0),
	})
	var prepared := CommunityTransaction.prepare(_plan(), _evaluation({"street_graph": graph}), _world())
	check_true(bool(prepared.get("ok", false)), "a plan with an adopted road is committable")
	var rows: Array = prepared.get("road_edges", [])
	check_eq(rows.size(), 3, "the adopted edge rides in the batch")
	var existing_rows := 0
	for raw in rows:
		if bool((raw as Dictionary).get("existing", false)):
			existing_rows += 1
	check_eq(existing_rows, 1, "exactly one row is marked existing")

	check_true(CommandStack.commit(_command(prepared)), "the commit with an adopted road succeeds")
	check_eq(_net.get_segments().size(), 3, "the adopted segment is not rebuilt (2 new + 1 adopted)")
	check_eq(var_to_str(_net.get_segment(adopted_id).control_points), adopted_points, "the adopted segment is untouched")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE - QUOTE_CENTS, "only the quote is charged")
	var stored: CommunityPlan = _registry.get_community(&"community_test")
	var mapped: Variant = stored.key_to_segment_ids.get("g:ext", [])
	check_true(mapped is Array and (mapped as Array).size() == 1, "the adopted key maps to one segment")
	if mapped is Array and not (mapped as Array).is_empty():
		check_eq(StringName(str((mapped as Array)[0])), adopted_id, "the adopted key maps to the existing segment")
	_end()


## The standalone APIs keep their observability: `register_batch()` and `apply()` still
## announce, and only the deferred variants stay quiet.
func test_standalone_road_and_parcel_apis_still_announce() -> void:
	_begin()
	var first := ZoneParcel.new()
	first.id = Ids.next(&"parcel")
	first.assign_polygon(PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10),
	]), 0.0)
	check_true(_parcels.register_batch([first]), "register_batch accepts the lot")
	check_eq(_parcel_events, 1, "register_batch announces one lot")

	var second := ZoneParcel.new()
	second.id = Ids.next(&"parcel")
	second.assign_polygon(PackedVector2Array([
		Vector2(20, 0), Vector2(30, 0), Vector2(30, 10), Vector2(20, 10),
	]), 0.0)
	check_true(_parcels.register_batch_deferred([second]), "register_batch_deferred accepts the lot")
	check_eq(_parcel_events, 1, "the deferred staging announces nothing")
	check_eq(_parcels.get_count(), 2, "the deferred staging still registers the row")
	_parcels.announce_batch([second.id])
	check_eq(_parcel_events, 2, "announce_batch publishes the staged row")
	_parcels.remove_batch_deferred([second.id])
	check_eq(_parcel_events, 2, "remove_batch_deferred publishes nothing")
	check_eq(_parcels.get_count(), 1, "remove_batch_deferred still removes the row")

	var rows: Array = CommunityTransaction._road_edges(_graph())
	check_true(bool(_planner.apply(rows).get("ok", false)), "the plain apply builds the batch")
	check_eq(_road_events, 1, "the plain apply announces the graph once")
	var state := _net.capture_state()
	check_true(_planner.revert(state), "the plain revert restores the graph")
	_end()


# --- CP4.4 handoff: keep_draft closes on success, stays open on refusal ------

func test_accepted_keep_draft_closes_and_refused_keep_draft_stays_open() -> void:
	_begin()
	var session := CommunityPlannerSession.new()
	session.setup(_registry, _plan())
	session.set_active(true)
	session.dirty = true

	check_true(session.request_planner_action(&"keep_draft", {}), "an accepted keep_draft succeeds")
	check_false(session.is_active(), "an accepted keep_draft closes the planner")
	check_eq(_registry.get_drafts().size(), 1, "the draft was stored")
	check_eq(_registry.get_drafts()[0].id, session.get_plan().id, "the stored draft is the plan's")
	check_true(session.get_plan().id != &"", "the stored draft carries an id")

	# A second session with nothing to save: the keep is refused and the planner stays
	# open, so the player can keep editing.
	var fresh := CommunityPlannerSession.new()
	fresh.setup(_registry, _plan())
	fresh.set_active(true)
	fresh.dirty = false
	check_false(fresh.request_planner_action(&"keep_draft", {}), "a keep with nothing to save is refused")
	check_true(fresh.is_active(), "a refused keep_draft leaves the planner open")
	check_eq(_registry.get_drafts().size(), 1, "a refused keep_draft stores nothing")
	fresh.teardown()
	session.teardown()
	_end()


# --- CP4.5 handoff: a preset merges into the open plan -----------------------

## A preset applied to a drawn plan must not wipe the player's authored zones or pinned
## lot records, and one undo must restore the previous preset's zone set.
func test_preset_merge_keeps_zones_and_pins_through_undo() -> void:
	_begin()
	if not ResourceLoader.exists("res://systems/community/generation/PresetLibrary.gd"):
		check_true(true, "the preset library is not installed in this checkout")
		_end()
		return
	var town := PresetLibrary.plan_snapshot(&"town_centre")
	check_true(not town.is_empty(), "town_centre has a starting snapshot")
	var session := CommunityPlannerSession.new()
	session.setup(_registry, null)
	var pipeline := StubPipeline.new()
	pipeline.evaluation = _evaluation()
	session.set_pipeline(pipeline)
	session.set_active(true)
	check_true(session.load_plan(town), "the preset snapshot loads")
	var plan := session.get_plan()
	var zones_before := plan.zones.size()
	check_eq(zones_before, 2, "town_centre authors two zones")
	plan.overrides.append({"kind": "pin", "key": "block_0/lot_0", "pinned": true})
	var pins_before := plan.overrides.size()

	check_true(
		session.request_planner_action(&"apply_preset", {"id": &"garden_suburb"}),
		"a second preset applies to the open plan"
	)
	plan = session.get_plan()
	check_true(plan.is_closed(), "the boundary is not replaced")
	check_true(plan.zones.size() >= zones_before, "the authored zones survive the merge")
	check_eq(plan.overrides.size(), pins_before, "the pin record survives the merge")
	check_true(session.can_undo(), "the preset is one undo entry")

	check_true(session.undo(), "undo reverses the preset merge")
	plan = session.get_plan()
	check_eq(plan.zones.size(), zones_before, "undo restores the authored zone set")
	check_eq(plan.overrides.size(), pins_before, "undo keeps the pinned lot")
	check_false(session.can_undo(), "one undo was the whole preset")
	session.teardown()

	# No drawn plan: the same intent still loads the canonical starting snapshot.
	var fresh := CommunityPlannerSession.new()
	fresh.setup(_registry, null)
	fresh.set_pipeline(pipeline)
	fresh.set_active(true)
	check_true(
		fresh.request_planner_action(&"apply_preset", {"id": &"garden_suburb"}),
		"a preset applies to an empty session as a starting plan"
	)
	check_true(fresh.get_plan().is_closed(), "the starting plan carries the canonical boundary")
	check_eq(fresh.get_plan().edges.size(), 4, "the starting plan is the 160 x 120 fixture")
	fresh.teardown()
	_end()


# --- CP5.5 Bug 2 handoff: Gate 4 reads the DESIGN §6.4 coverage slack -------

## One block item: the shared `_lot()` row with its own ring and the matching area.
func _coverage_lot(key: StringName, polygon: PackedVector2Array, kind: StringName = &"lot") -> Dictionary:
	var lot := _lot()
	lot["key"] = key
	lot["kind"] = kind
	lot["polygon"] = polygon
	lot["area_m2"] = absf(Geom2D.signed_area(polygon))
	return lot


func _coverage_blocking(issues: Array, key: StringName) -> bool:
	for raw in ValidationGates.blocking(issues):
		if raw is Dictionary and StringName(str((raw as Dictionary).get("target_key", &""))) == key:
			return true
	return false


func _coverage_reason(issues: Array, code: StringName) -> String:
	for raw in issues:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("code", &""))) == code:
			return str((raw as Dictionary).get("reason", ""))
	return ""


## DESIGN §6.4 lets the items sum to the block within 0.5 %. A 0.05 m strip left by
## clipping a wedge on the 0.05 m lot grid is 0.5 m² of a 300 m² block (0.17 %): that is
## geometry noise the invariant allows, not untyped land, so it must not refuse a plan
## the player just previewed (CP5.5 Bug 2).
func test_gate_four_tolerates_a_float_grid_gap_within_the_design_slack() -> void:
	_begin()
	var strip := _coverage_lot(&"block_0/lot_0", PackedVector2Array([
		Vector2(60.0, 60.0), Vector2(70.0, 60.0), Vector2(70.0, 89.95), Vector2(60.0, 89.95),
	]))
	var issues := ValidationGates.run(_evaluation({"lots": [strip]}), _world())
	check_false(_has(issues, &"coverage_incomplete"), "a 0.17 % gap is inside the DESIGN slack")
	check_false(_coverage_blocking(issues, &"block_0"), "it raises no blocking issue for the block")
	var coverage := LotTiler.check_coverage(_block(), [strip])
	check_false(bool(coverage["ok"]), "the kernel still reports the leftover piece")
	check_almost(float(coverage["area_error_ratio"]), 0.001667, 0.0005, "and the gap is 0.17 %")
	_end()


## The same slack must not launder untyped land: an item whose `kind` is empty (or a
## non-DESIGN kind) is a schema mistake, not float noise, and blocks at any size.
func test_gate_four_fails_closed_on_untyped_kind_items_at_any_size() -> void:
	_begin()
	var typed := _coverage_lot(&"block_0/lot_0", PackedVector2Array([
		Vector2(60.0, 60.0), Vector2(70.0, 60.0), Vector2(70.0, 89.98), Vector2(60.0, 89.98),
	]))
	var untyped := _coverage_lot(&"block_0/commons_1", PackedVector2Array([
		Vector2(60.0, 89.98), Vector2(70.0, 89.98), Vector2(70.0, 90.0), Vector2(60.0, 90.0),
	]), &"")
	var issues := ValidationGates.run(_evaluation({"lots": [typed, untyped]}), _world())
	check_true(_has(issues, &"coverage_incomplete"), "a 0.2 m² untyped item blocks (0.07 % of the block)")
	check_eq(_severity(issues, &"coverage_incomplete"), &"blocking", "the untyped finding is blocking")
	check_true(_coverage_reason(issues, &"coverage_incomplete").contains("untyped"), "the reason names the untyped area")

	var unknown := _coverage_lot(&"block_0/commons_1", PackedVector2Array([
		Vector2(60.0, 89.98), Vector2(70.0, 89.98), Vector2(70.0, 90.0), Vector2(60.0, 90.0),
	]), &"parking")
	var unknown_issues := ValidationGates.run(_evaluation({"lots": [typed, unknown]}), _world())
	check_true(_has(unknown_issues, &"coverage_incomplete"), "a non-DESIGN kind blocks even when small")
	check_true(_coverage_reason(unknown_issues, &"coverage_incomplete").contains("parking"), "the reason names the kind")
	_end()


## The slack is the DESIGN number, not a blanket ignore: release scenario 2's measured
## 2.1 % alley gap still refuses the commit with the ratio named.
func test_gate_four_blocks_a_gap_beyond_the_design_slack() -> void:
	_begin()
	var short_lot := _coverage_lot(&"block_0/lot_0", PackedVector2Array([
		Vector2(60.0, 60.0), Vector2(70.0, 60.0), Vector2(70.0, 89.37), Vector2(60.0, 89.37),
	]))
	var issues := ValidationGates.run(_evaluation({"lots": [short_lot]}), _world())
	check_true(_has(issues, &"coverage_incomplete"), "a 2.1 % gap still refuses the commit")
	check_eq(_severity(issues, &"coverage_incomplete"), &"blocking", "the 2.1 % gap is blocking")
	check_true(_coverage_reason(issues, &"coverage_incomplete").contains("2.1%"), "the reason reports the measured ratio")
	_end()


## Outside occupancy and overlaps are not area-tolerance questions: a tab outside the
## block (0.03 % of its area) and a 0.4 m² overlap both stay blocking while the summed
## area is inside the slack, so neither can hide behind it.
func test_gate_four_keeps_outside_and_overlap_blocking_within_the_slack() -> void:
	_begin()
	var full := _coverage_lot(&"block_0/lot_0", LOT_RECT)
	var tab := _coverage_lot(&"block_0/commons_1", PackedVector2Array([
		Vector2(70.0, 60.0), Vector2(70.1, 60.0), Vector2(70.1, 61.0), Vector2(70.0, 61.0),
	]), &"commons")
	var outside := ValidationGates.run(_evaluation({"lots": [full, tab]}), _world())
	check_almost(float(LotTiler.check_coverage(_block(), [full, tab])["area_error_ratio"]), 0.000333, 0.00001, "the tab is 0.03 % of the block")
	check_true(_has(outside, &"coverage_incomplete"), "a small lot tab outside the block is blocking")
	check_true(_coverage_reason(outside, &"coverage_incomplete").contains("outside"), "the reason names the outside area")

	var first := _coverage_lot(&"block_0/lot_0", PackedVector2Array([
		Vector2(60.0, 60.0), Vector2(70.0, 60.0), Vector2(70.0, 75.02), Vector2(60.0, 75.02),
	]))
	var second := _coverage_lot(&"block_0/lot_1", PackedVector2Array([
		Vector2(60.0, 74.98), Vector2(70.0, 74.98), Vector2(70.0, 90.0), Vector2(60.0, 90.0),
	]))
	var overlap := ValidationGates.run(_evaluation({"lots": [first, second]}), _world())
	check_true(_has(overlap, &"coverage_incomplete"), "a 0.4 m² overlap is blocking")
	check_true(_coverage_reason(overlap, &"coverage_incomplete").contains("overlapping"), "the reason names the overlap")
	_end()
