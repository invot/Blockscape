extends "res://tests/TestCase.gd"
## CP6.1 (integrator) - ship the planner through its normal entry points.
##
## Four DESIGN §13 scenarios run through the real tree: `CommunityRoot` (its real
## `CommunityRegistry` + `CommunityPlannerSession`), the real HUD host and its intents,
## the real `RoadNetwork`/`RoadBatchPlanner`, the real `ParcelManager` and
## `EconomyManager`. Nothing below calls a command directly: a scenario commits by
## sending the same `commit` / `confirm_commit` intents the HUD sends.
##
## The two-owner save test compares each provider's own `save_state()` dictionary (not
## the envelope bytes): `CommunityRegistry` under `&"communities"` and the zoning
## community rows inside `ParcelManager`'s `&"parcels"` section. It asserts both come
## back populated, ids are the same `Ids.next()` ids, no duplicate plan/parcel/community
## appears, and an empty save invents nothing.

const START_BALANCE := 500_000_000
const PLAN_SHAPE_JUNCTION_DEG := 45.0
const S2_GRID_XS := [-100.0, -76.0, -4.0, 0.0, 4.0, 76.0, 100.0]
const S2_GRID_VERTICALS := [-76.0, -4.0, 4.0, 76.0]
const S2_GRID_YS := [-60.0, -36.0, 36.0, 60.0]

var _root: CommunityRoot = null
var _hud: CommunityPlannerHudHost = null
var _net: RoadNetwork = null
var _planner: RoadBatchPlanner = null
var _parcels: ParcelManager = null
var _previous_batch: Object = null
var _previous_parcels: Object = null
var _ids_before: Dictionary = {}


# --- harness ----------------------------------------------------------------


func _begin() -> void:
	_ids_before = Ids.snapshot()
	Ids.reset()
	GridManager.reset()
	EconomyManager.reset(START_BALANCE)
	CommandStack.clear()
	GameState.set_mode(GameState.Mode.COMMUNITY)
	RoadService.set_network(null)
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
	check_true(_hud.bind_session(_root.session), "the real HUD host binds the real session")
	# The normal entry point: Community mode, then the flyout tile's action.
	EventBus.action_requested.emit(&"tool:community_planner", null)
	check_true(_root.session.is_active(), "the planner arms through tool:community_planner")
	_root.session.set_active(true)


func _end() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.unbind_session()
		var parent := _hud.get_parent()
		if parent != null:
			parent.remove_child(_hud)
		_hud.free()
	if _root != null and is_instance_valid(_root):
		var parent := _root.get_parent()
		if parent != null:
			parent.remove_child(_root)
		_root.free()
	ServiceLocator.unregister(&"road_batch", _planner)
	if _parcels != null and is_instance_valid(_parcels):
		ServiceLocator.unregister(&"parcels", _parcels)
		var parent := _parcels.get_parent()
		if parent != null:
			parent.remove_child(_parcels)
		_parcels.free()
	if _net != null and is_instance_valid(_net):
		var parent := _net.get_parent()
		if parent != null:
			parent.remove_child(_net)
		_net.free()
	if _previous_batch != null:
		ServiceLocator.register(&"road_batch", _previous_batch)
	if _previous_parcels != null:
		ServiceLocator.register(&"parcels", _previous_parcels)
	RoadService.set_network(null)
	CommandStack.clear()
	Ids.restore(_ids_before)


func _open(plan: CommunityPlan) -> bool:
	var loaded := _root.session.load_plan(plan.to_save_dict())
	if not loaded:
		return false
	_root.session.set_active(true)
	if not _hud.is_bound():
		_hud.bind_session(_root.session)
	return loaded


func _commit_via_hud(label: String) -> Dictionary:
	if not _hud.submit(&"commit"):
		return {"ok": false, "reason": _root.session.get_last_commit_refusal()}
	var confirm := _root.session.get_commit_confirm()
	var revision := int(confirm.get("quote_revision", -1))
	var accepted := _hud.submit(&"confirm_commit", {"quote_revision": revision})
	return {
		"ok": accepted,
		"reason": _root.session.get_last_commit_refusal() if not accepted else "",
		"quote": int(confirm.get("total_cents", 0)),
	}


func _plan_id() -> StringName:
	return _root.session.plan.id if _root.session.plan != null else &""


func _snapshot_eval(plan: CommunityPlan) -> Dictionary:
	return PlanEvaluator.evaluate(plan.to_snapshot())


func _map_ids(map: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for key in map.keys():
		for value in map[key] as Array:
			out.append(str(value))
	return out


func _parcel_id_list() -> Array:
	var out: Array = []
	for parcel in _parcels.get_parcels():
		out.append(String(parcel.id))
	return out


func _unique(values: Array) -> bool:
	var seen := {}
	for value in values:
		if seen.has(value):
			return false
		seen[value] = true
	return true


# --- fixtures ---------------------------------------------------------------


func _rectangle(width: float, depth: float, pattern: StringName = &"grid",
		seed_value := 9, alleys := false) -> CommunityPlan:
	var plan := CommunityPlan.new()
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
	entry.edge_index = 0
	entry.t_along_edge = 0.5
	entry.mode = EntryNode.Mode.ROAD
	plan.entries.append(entry)
	plan.params.pattern = pattern
	plan.params.seed = seed_value
	plan.params.rear_alleys = alleys
	plan.sanitise()
	return plan


func _s2_node_key(point: Vector2) -> StringName:
	return StringName("m:node:%d_%d" % [int(round(point.x * 10.0)), int(round(point.y * 10.0))])


func _s2_street(key: StringName, a: StringName, a_pos: Vector2,
		b: StringName, b_pos: Vector2) -> Dictionary:
	return {
		"kind": &"add_edge", "key": key, "a": a, "b": b,
		"class": &"local", "profile_id": &"street", "is_curve": false, "bulge": 0.0,
		"a_pos": a_pos, "a_kind": &"junction", "b_pos": b_pos, "b_kind": &"junction",
	}


## S2-COMMIT's connected fixture: 200 x 120 m, one road entry, 25 drawn streets and
## every generated `g:` edge deleted. Two 60 x 60 m cells front a street on all sides.
func _s2_plan() -> CommunityPlan:
	var plan := _rectangle(200.0, 120.0, &"grid", 9, true)
	plan.id = &"cp61_scenario_2"
	plan.name = "Scenario 2"
	plan.params.greenway = false
	var base := _snapshot_eval(plan)
	var entry_key := &""
	for raw in (base.get("street_graph", {}) as Dictionary).get("nodes", []) as Array:
		var node: Dictionary = raw
		if StringName(str(node.get("kind", &""))) == &"entry":
			entry_key = StringName(str(node.get("key", &"")))
			break
	var records: Array[Dictionary] = []
	var index := 0
	for y in [-36.0, 36.0]:
		for i in S2_GRID_XS.size() - 1:
			var a := Vector2(S2_GRID_XS[i], y)
			var b := Vector2(S2_GRID_XS[i + 1], y)
			records.append(_s2_street(StringName("m:edge:%d" % index),
				_s2_node_key(a), a, _s2_node_key(b), b))
			index += 1
	for x in S2_GRID_VERTICALS:
		for i in S2_GRID_YS.size() - 1:
			var a := Vector2(x, S2_GRID_YS[i])
			var b := Vector2(x, S2_GRID_YS[i + 1])
			records.append(_s2_street(StringName("m:edge:%d" % index),
				_s2_node_key(a), a, _s2_node_key(b), b))
			index += 1
	records.append(_s2_street(StringName("m:edge:%d" % index), entry_key,
		Vector2(0.0, -60.0), _s2_node_key(Vector2(0.0, -36.0)), Vector2(0.0, -36.0)))
	for raw in (base.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		var edge: Dictionary = raw
		var key := StringName(str(edge.get("key", &"")))
		if String(key).begins_with("g:"):
			records.append({"kind": &"delete_edge", "key": key})
	plan.overrides.assign(records)
	return plan


func _zone_edges(rect: Rect2) -> Array:
	var corners := [
		rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y),
	]
	var rows: Array = []
	for index in corners.size():
		rows.append({
			"start": corners[index], "end": corners[(index + 1) % corners.size()],
			"curve_t": 0.5, "bulge_h": 0.0,
		})
	return rows


func _zone(key: StringName, category: int, rect: Rect2) -> CustomZonePlan:
	var zone := CustomZonePlan.new()
	zone.key = key
	zone.category = category as CustomZonePlan.Category
	for raw in _zone_edges(rect):
		zone.edges.append(CommunityEdge.from_dict(raw))
	zone.params = CustomZonePlan.default_params(category)
	if category == CustomZonePlan.Category.PARK:
		zone.params["trail_density"] = &"high"
	zone.sanitise()
	return zone


## RELEASE-FIXTURES' zoned S3: park + commercial inside one block, with the greenway.
func _s3_plan() -> CommunityPlan:
	var plan := _rectangle(160.0, 120.0, &"mixed", 13, false)
	plan.id = &"cp61_scenario_3"
	plan.name = "Scenario 3"
	plan.params.greenway = true
	plan.entries.clear()
	for spec in [[&"entry_road", 0, EntryNode.Mode.ROAD], [&"entry_bike", 1, EntryNode.Mode.BIKE],
			[&"entry_walk", 2, EntryNode.Mode.WALK]]:
		var entry := EntryNode.new()
		entry.id = spec[0]
		entry.edge_index = int(spec[1])
		entry.t_along_edge = 0.5
		entry.mode = spec[2]
		plan.entries.append(entry)
	plan.zones.append(_zone(&"zone_park", CustomZonePlan.Category.PARK,
		Rect2(Vector2(-78.0, -36.0), Vector2(30.0, 60.0))))
	plan.zones.append(_zone(&"zone_shops", CustomZonePlan.Category.COMMERCIAL,
		Rect2(Vector2(-30.0, -38.0), Vector2(60.0, 60.0))))
	plan.sanitise()
	return plan


# --- scenario 1 -------------------------------------------------------------


func test_scenario_one_normal_entry_commit_undo_redo() -> void:
	_begin()
	var points := PackedVector2Array([
		Vector2(-60.0, -40.0), Vector2(20.0, -55.0), Vector2(70.0, -5.0),
		Vector2(45.0, 55.0), Vector2(-50.0, 45.0),
	])
	var rows: Array = []
	for index in points.size():
		rows.append({
			"start": points[index], "end": points[(index + 1) % points.size()],
			"curve_t": 0.5, "bulge_h": 3.0 if index == 1 else 0.0,
		})
	check_true(_root.session.apply_edit({"kind": &"set_edges", "edges": rows}, "draw area"),
		"the normal Area gesture draws the five-point boundary: %s" % _root.session.get_last_refusal())
	check_true(_root.session.apply_edit({
		"kind": &"set_entries",
		"entries": [{"id": "entry_road", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}],
	}, "accept entry"), "the suggested road entry is accepted: %s" % _root.session.get_last_refusal())
	check_true(_root.session.request_planner_action(&"select_pattern", {"pattern": "courts"}),
		"the Curving/pattern card is chosen")
	check_true(_root.session.request_planner_action(&"set_param", {"key": "curviness", "value": 0.5}),
		"the advanced curviness slider is a plan option: %s" % _root.session.get_last_refusal())
	var snap := _root.session.get_planner_snapshot()
	check_eq(snap.get("pattern_chosen"), true, "the authored pattern milestone is published")
	check_true(_hud.get_hud().get_commit_button() != null, "the real HUD has its Commit control")

	var outcome := _commit_via_hud("scenario 1")
	check_true(bool(outcome.get("ok", false)), "scenario 1 commits through the HUD: %s" % str(outcome.get("reason", "")))
	if not bool(outcome.get("ok", false)):
		_end()
		return
	var total := int(outcome.get("quote", 0))
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE - total, "the treasury paid the HUD quote")
	var committed_count := _parcels.community_parcels(_plan_id()).size()
	check_true(committed_count > 0, "the commit registers lots")
	check_eq(CommandStack.get_undo_count(), 1, "one commit is one undo entry")
	check_true(CommandStack.undo(), "the global undo reverses the commit once")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE, "undo refunds the treasury")
	check_eq(_parcels.community_parcels(_plan_id()).size(), 0, "undo removes the parcels")
	check_eq(_net.get_segments().size(), 0, "undo removes the streets")
	check_true(CommandStack.redo(), "the global redo rebuilds the commit once")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE - total, "redo charges the same quote")
	check_eq(_parcels.community_parcels(_plan_id()).size(), committed_count, "redo restores the parcels")
	_end()


# --- scenario 2 -------------------------------------------------------------


func test_scenario_two_release_fixture_alleys_and_garages() -> void:
	_begin()
	var plan := _s2_plan()
	var evaluation := _snapshot_eval(plan)
	var alley_edges: Array[String] = []
	for raw in (evaluation.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		var edge: Dictionary = raw
		if StringName(str(edge.get("class", &""))) == &"alley":
			alley_edges.append(str(edge.get("key", &"")))
	check_true(alley_edges.size() >= 2,
		"scenario 2 carves two distinct alley edges (got %d)" % alley_edges.size())
	check_true(_min_angle(evaluation.get("street_graph", {})) >= PLAN_SHAPE_JUNCTION_DEG,
		"Gate 3 holds on the alley fixture")
	check_true(_open(plan), "the S2 fixture opens in the real session")
	# The normal session adds the live profile table, so its block band can differ from a
	# bare `PlanEvaluator.evaluate(plan.to_snapshot())`; compare the commit with what the
	# session actually previewed, never with the profile-less fixture.
	var session_eval := _root.session.evaluate_preview_now()
	print("CP6.1 S2 direct=%d/%d session=%d/%d" % [
		(evaluation.get("lots", []) as Array).size(),
		((evaluation.get("street_graph", {}) as Dictionary).get("edges", []) as Array).size(),
		(session_eval.get("lots", []) as Array).size(),
		((session_eval.get("street_graph", {}) as Dictionary).get("edges", []) as Array).size(),
	])
	var outcome := _commit_via_hud("scenario 2")
	check_true(bool(outcome.get("ok", false)),
		"scenario 2 commits through the HUD: %s" % str(outcome.get("reason", "")))
	if not bool(outcome.get("ok", false)):
		_end()
		return
	var lots := 0
	var rear := 0
	var wrong: Array[String] = []
	var planned := {}
	var expected_lots := 0
	for raw in session_eval.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &"lot"))) != &"lot":
			continue
		expected_lots += 1
		planned[StringName(str(lot.get("key", &"")))] = StringName(str(lot.get("garage", &"")))
	for parcel in _parcels.community_parcels(_plan_id()):
		lots += 1
		if parcel.garage == &"rear_alley":
			rear += 1
		if StringName(str(planned.get(parcel.lot_key, &"missing"))) != parcel.garage:
			wrong.append("%s plan=%s parcel=%s" % [
				str(parcel.lot_key), str(planned.get(parcel.lot_key, &"missing")), str(parcel.garage)])
	print("CP6.1 scenario 2: lots=%d rear_alley=%d wrong=%d" % [lots, rear, wrong.size()])
	check_eq(lots, expected_lots, "the connected S2 fixture commits every previewed lot")
	check_true(rear > 0, "the committed alley lots keep a rear-alley garage")
	check_eq(wrong.size(), 0, "every committed parcel keeps its evaluated garage: %s" % ", ".join(wrong))
	var stored := _root.registry.get_community(_plan_id())
	check_true(stored != null, "the committed plan is in the registry")
	if stored != null:
		check_true(stored.key_to_segment_ids.size() > 0, "the street id map is recorded")
		check_true(stored.key_to_parcel_ids.size() > 0, "the parcel id map is recorded")
		for raw in _map_ids(stored.key_to_segment_ids):
			check_true(_net.get_segment(StringName(str(raw))) != null,
				"committed street id %s resolves" % raw)
		for raw in _map_ids(stored.key_to_parcel_ids):
			check_true(_parcels.get_parcel(StringName(str(raw))) != null,
				"committed parcel id %s resolves" % raw)
	_end()


func _min_angle(graph: Dictionary) -> float:
	var departures := {}
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		for pair in [[points[0], points[mini(1, points.size() - 1)]],
				[points[points.size() - 1], points[maxi(0, points.size() - 2)]]]:
			var origin: Vector2 = pair[0]
			var target: Vector2 = pair[1]
			var direction := (target - origin).normalized()
			var node := StringName(str(edge.get("a", &""))) if pair[0] == points[0] else StringName(str(edge.get("b", &"")))
			if direction.length_squared() > 0.0:
				departures[node] = departures.get(node, []) + [direction]
	var worst := 180.0
	for key in departures.keys():
		var rows: Array = departures[key]
		for i in rows.size():
			for j in range(i + 1, rows.size()):
				worst = minf(worst, rad_to_deg(acos(clampf((rows[i] as Vector2).dot(rows[j] as Vector2), -1.0, 1.0))))
	return worst


# --- scenario 3 -------------------------------------------------------------


func test_scenario_three_zones_paths_commit_and_reload() -> void:
	_begin()
	var plan := _s3_plan()
	var evaluation := _snapshot_eval(plan)
	var zones := evaluation.get("zones", []) as Array
	check_eq(zones.size(), 2, "both custom zones resolve")
	var trails: Array[String] = []
	var paths := evaluation.get("paths", []) as Array
	for raw in paths:
		var path: Dictionary = raw
		if str(path.get("kind", "")).begins_with("trail") or str(path.get("key", "")).contains("/trail_"):
			trails.append(str(path.get("key", "")))
	check_true(trails.size() >= 2, "the park's loop trails reach result.paths (got %d)" % trails.size())
	var commercial := ZoneLayouts.layout(plan.zones[1].to_dict(),
		evaluation.get("street_graph", {}) as Dictionary)
	var parking := commercial.get("parking", []) as Array
	check_true(parking.size() >= 1, "the commercial layout produces a parking court")
	var park := ZoneLayouts.layout(plan.zones[0].to_dict(),
		evaluation.get("street_graph", {}) as Dictionary)
	check_true((park.get("paths", []) as Array).size() >= 3, "the park layout produces its trails and sidewalk")
	check_true(_min_angle(evaluation.get("street_graph", {})) >= PLAN_SHAPE_JUNCTION_DEG,
		"Gate 3 holds on the zoned fixture")
	check_true(_open(plan), "the zoned S3 fixture opens in the real session")
	var preview_snapshot := _root.session.build_preview_snapshot()
	var session_eval := _root.session.evaluate_preview_now()
	print("CP6.1 S3 quote direct=%d session=%d paths=%d" % [
		int((evaluation.get("quote", {}) as Dictionary).get("total_cents", 0)),
		int((session_eval.get("quote", {}) as Dictionary).get("total_cents", 0)),
		(session_eval.get("paths", []) as Array).size(),
	])
	var outcome := _commit_via_hud("scenario 3")
	check_true(bool(outcome.get("ok", false)),
		"scenario 3 commits through the HUD: %s" % str(outcome.get("reason", "")))
	if not bool(outcome.get("ok", false)):
		_end()
		return
	var total := int(outcome.get("quote", 0))
	var stored := _root.registry.get_community(_plan_id())
	check_true(stored != null, "the zoned community is stored")
	if stored == null:
		_end()
		return
	var segment_ids := _map_ids(stored.key_to_segment_ids)
	var parcel_ids := _map_ids(stored.key_to_parcel_ids)
	var before_registry := _root.registry.save_state()
	var before_parcels := _parcels.save_state()
	check_true((before_parcels.get("communities", []) as Array).size() >= 1,
		"the zoning provider writes its community row")
	check_true(not (before_registry.get("plans", []) as Array).is_empty(),
		"the community registry writes its plan")

	var game := SaveService.collect_save()
	_root.registry.clear()
	_parcels.clear()
	check_eq(SaveService.apply_save(game), OK, "the two-provider save applies cleanly")
	var reloaded := _root.registry.get_community(_plan_id())
	check_true(reloaded != null, "the plan survives the reload")
	if reloaded != null:
		check_eq(reloaded.to_snapshot().get("key_to_segment_ids", {}), stored.to_snapshot().get("key_to_segment_ids", {}),
			"the committed street map round trips")
		check_eq(reloaded.to_snapshot().get("key_to_parcel_ids", {}), stored.to_snapshot().get("key_to_parcel_ids", {}),
			"the committed parcel map round trips")
		# Requote the stored plan in isolation with the same profile/terrain the session
		# previewed. Loading it back into the live district would correctly treat its own
		# committed streets as adopted (and therefore free), which is a different question.
		var requote_snapshot := reloaded.to_snapshot()
		requote_snapshot["profile_table"] = preview_snapshot.get("profile_table", {})
		requote_snapshot["terrain_grid"] = preview_snapshot.get("terrain_grid", {})
		var requote := PlanEvaluator.evaluate(requote_snapshot)
		print("CP6.1 S3 reload quote=%d total=%d paths=%d zones=%d" % [
			int((requote.get("quote", {}) as Dictionary).get("total_cents", -1)), total,
			(requote.get("paths", []) as Array).size(), (requote.get("zones", []) as Array).size(),
		])
		check_eq(int((requote.get("quote", {}) as Dictionary).get("total_cents", -1)),
			total, "the reloaded plan quotes what was charged")
	check_eq(_map_ids(reloaded.key_to_segment_ids), segment_ids, "the same street ids reload")
	check_eq(_map_ids(reloaded.key_to_parcel_ids), parcel_ids, "the same parcel ids reload")
	for raw in segment_ids:
		check_true(_net.get_segment(StringName(raw)) != null, "reloaded street id %s resolves" % raw)
	for raw in parcel_ids:
		check_true(_parcels.get_parcel(StringName(raw)) != null, "reloaded parcel id %s resolves" % raw)
	check_eq((_parcels.get_communities() as Array).size(), 1, "the zoning community reloads once")
	_end()


# --- two-provider save ------------------------------------------------------


func test_two_provider_save_ids_duplicates_and_empty() -> void:
	_begin()
	check_true(_open(_rectangle(100.0, 80.0, &"grid", 7, false)), "the save fixture opens")
	var outcome := _commit_via_hud("save")
	check_true(bool(outcome.get("ok", false)), "the save fixture commits: %s" % str(outcome.get("reason", "")))
	if not bool(outcome.get("ok", false)):
		_end()
		return
	var plan_id := _plan_id()
	var segment_ids := _map_ids(_root.registry.get_community(plan_id).key_to_segment_ids)
	var parcel_ids := _map_ids(_root.registry.get_community(plan_id).key_to_parcel_ids)
	var before_communities := _root.registry.save_state()
	var before_parcels := _parcels.save_state()
	var game := SaveService.collect_save()
	check_false(game.get_section(&"communities").is_empty(), "the communities provider writes a section")
	check_false(game.get_section(&"parcels").is_empty(), "the parcels provider writes a section")
	_root.registry.clear()
	_parcels.clear()
	check_eq(SaveService.apply_save(game), OK, "both providers load the saved district")
	check_eq(_map_ids(_root.registry.get_community(plan_id).key_to_segment_ids), segment_ids,
		"no street id is re-issued or dropped")
	check_eq(_map_ids(_root.registry.get_community(plan_id).key_to_parcel_ids), parcel_ids,
		"no parcel id is re-issued or dropped")
	check_eq((_parcels.get_communities() as Array).size(), 1, "one zoning community, not a duplicate")
	check_true(_unique(_parcel_id_list()), "parcel ids are unique after the reload")
	check_eq(_root.registry.count(), 1, "one community plan, not a duplicate")
	check_eq(_root.registry.get_drafts().size(), 0, "no draft is invented")
	check_eq(_root.registry.save_state(), before_communities, "the communities payload is stable")
	check_eq(_parcels.save_state(), before_parcels, "the parcels payload is stable")
	# A save written before any community still loads under both providers and invents none.
	_root.registry.clear()
	_parcels.clear()
	var empty := SaveService.collect_save()
	check_eq(SaveService.apply_save(empty), OK, "the empty two-provider save applies cleanly")
	check_eq(_root.registry.count(), 0, "the empty save invents no plan")
	check_eq(_parcels.get_count(), 0, "the empty save invents no parcel")
	check_eq((_parcels.get_communities() as Array).size(), 0, "the empty save invents no community")
	_end()


# --- scenario 4 + drafts / overview ----------------------------------------


func test_scenario_four_neighbours_revision_protection_and_drafts() -> void:
	_begin()
	check_true(_open(_rectangle(140.0, 100.0, &"grid", 3, false)), "community A opens")
	var first := _commit_via_hud("A")
	check_true(bool(first.get("ok", false)), "community A commits: %s" % str(first.get("reason", "")))
	if not bool(first.get("ok", false)):
		_end()
		return
	var first_id := _plan_id()
	var first_lots := _parcels.community_parcels(first_id)
	var second_plan := _rectangle(100.0, 80.0, &"grid", 4, false)
	second_plan.id = &"cp61_neighbour"
	second_plan.name = "Neighbour"
	for edge in second_plan.edges:
		edge.start.x += 120.0
		edge.end.x += 120.0
	check_true(_open(second_plan), "the neighbour opens")
	var second := _commit_via_hud("B")
	check_true(bool(second.get("ok", false)),
		"the snapped neighbour commits: %s" % str(second.get("reason", "")))
	if not bool(second.get("ok", false)):
		_end()
		return
	check_eq(_root.registry.count(), 2, "two communities are stored, not one overwritten")
	check_eq((_parcels.get_communities() as Array).size(), 2, "both zoning community rows exist")

	# Reopen A as a revision through the overview action, change its seed and commit.
	EventBus.action_requested.emit(StringName("edit_community:%s" % first_id), null)
	check_true(_root.session.is_active() and _root.session.is_revision(),
		"edit_community opens A as a revision")
	var before_parcel_ids := _map_ids(_root.registry.get_community(first_id).key_to_parcel_ids)
	_root.session.plan.params.seed = 5
	var revised := _commit_via_hud("revise A")
	check_true(bool(revised.get("ok", false)),
		"A's revision commits: %s" % str(revised.get("reason", "")))
	if bool(revised.get("ok", false)):
		check_eq(_root.registry.count(), 2, "the revision replaces A, never duplicates it")
		var after := _root.registry.get_community(first_id)
		check_eq(_map_ids(after.key_to_parcel_ids), before_parcel_ids,
			"an unchanged lot keeps the same parcel id")

	# A built lot blocks delete; the refusal names the building and changes nothing.
	var built_id := first_lots[0].id if not first_lots.is_empty() else &""
	if built_id != &"":
		check_true(_parcels.assign_building(built_id, &"bld_cp61", true), "a building is placed on A's lot")
		EventBus.action_requested.emit(StringName("delete_community:%s" % first_id), null)
		check_eq(_root.registry.count(), 2, "delete is refused while a lot holds a building")
		check_true(_root.registry.has_community(first_id), "A is still in the registry")
		_parcels.release_building(built_id, &"bld_cp61")
	EventBus.action_requested.emit(StringName("delete_community:%s" % first_id), null)
	check_eq(_root.registry.count(), 1, "delete succeeds after the building is gone")
	check_true(CommandStack.undo(), "the delete undoes")
	check_eq(_root.registry.count(), 2, "undo restores A")
	check_eq((_parcels.get_communities() as Array).size(), 2, "undo restores A's zoning row")

	# Drafts: keep, list and resume through the overview's normal actions.
	var draft := _rectangle(60.0, 40.0, &"grid", 6, false)
	draft.id = &"cp61_draft"
	draft.name = "Draft Row"
	check_true(_root.registry.add_draft(draft), "a draft is kept")
	var rows := CommunityOverview.rows()
	var draft_rows: Array = []
	for row in rows:
		if bool((row as Dictionary).get("is_draft", false)):
			draft_rows.append(row)
	check_eq(draft_rows.size(), 1, "the overview lists the kept draft")
	EventBus.action_requested.emit(&"resume_draft:cp61_draft", null)
	check_true(_root.session.is_active(), "resume_draft reopens the planner")
	check_eq(_root.session.plan.id, &"cp61_draft", "on the draft")
	_end()


func test_pair_id_persists_through_save_and_load() -> void:
	_begin()
	var neighbour := _rectangle(100.0, 80.0, &"grid", 1, false)
	neighbour.id = &"cp61_pair_neighbour"
	var neighbour_entry := EntryNode.new()
	neighbour_entry.id = &"entry_neighbour"
	neighbour_entry.edge_index = 1
	neighbour_entry.t_along_edge = 0.5
	neighbour.entries.append(neighbour_entry)
	check_true(_root.registry.add(neighbour), "the neighbour is committed for site pairing")
	var own := _rectangle(100.0, 80.0, &"grid", 2, false)
	own.id = &"cp61_pair_own"
	for edge in own.edges:
		edge.start.x += 100.0
		edge.end.x += 100.0
	own.entries[0].edge_index = 3
	own.sanitise()
	check_true(_open(own), "the pairing plan opens")
	_root.session.set_active(true)
	var site := _root.session.get_site_metadata()
	var pairs := site.get("pairs", []) as Array
	check_eq(pairs.size(), 1, "the two facing entries pair")
	var pair_id := StringName(str((pairs[0] as Dictionary).get("pair_id", &"")))
	check_true(pair_id != &"", "the pair has an id")
	check_eq(_root.session.plan.entries[0].pair_id, pair_id, "the plan entry carries it")
	var paired := _root.session.plan.duplicate_plan()
	paired.is_committed = true
	check_true(_root.registry.add(paired), "the paired plan is committed for the save")
	var saved := _root.registry.save_state()
	var loaded := CommunityRegistry.new()
	get_tree_root().add_child(loaded)
	check_eq(loaded.load_state(saved.duplicate(true)), OK, "the plan with a pair loads")
	var stored := loaded.get_community(&"cp61_pair_own")
	check_true(stored != null, "the plan survives")
	if stored != null:
		check_eq(stored.entries[0].pair_id, pair_id, "the pair id survives save and load")
		check_eq(stored.to_snapshot().get("entries", [])[0].get("pair_id", ""), String(pair_id),
			"the plain snapshot publishes it")
	var parent := loaded.get_parent()
	if parent != null:
		parent.remove_child(loaded)
	loaded.free()
	_end()
