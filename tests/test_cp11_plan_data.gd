extends "res://tests/TestCase.gd"
## CP1.1: community plan data model and save format (DESIGN.md §5.1, §6.1, §6.3,
## §6.5-§6.7, §12).
##
## These tests are the contract later planner prompts code against: defaults and
## clamps, plain snapshots, save round-trips that tolerate missing and unknown keys,
## duplicate independence, deterministic keys, a monotonic manual counter and the
## PlanRecords table.

const KIND_COUNT := 23


# --- edges and entries ------------------------------------------------------

func test_community_edge_defaults_and_clamping() -> void:
	var edge := CommunityEdge.new()
	check_eq(edge.curve_t, 0.5, "the default apex sits at the chord midpoint")
	check_eq(edge.bulge_h, 0.0, "a new edge is straight")

	edge.curve_t = 0.05
	edge.bulge_h = 0.2
	edge.sanitise()
	check_almost(edge.curve_t, 0.15, 0.0001, "curve_t clamps up to 0.15")
	check_eq(edge.bulge_h, 0.0, "a 0.2 m bulge snaps straight")

	edge.bulge_h = 0.25
	edge.sanitise()
	check_almost(edge.bulge_h, 0.25, 0.0001, "0.25 m is already a real arc")

	edge.curve_t = 2.0
	edge.bulge_h = NAN
	edge.sanitise()
	check_almost(edge.curve_t, 0.85, 0.0001, "curve_t clamps down to 0.85")
	check_eq(edge.bulge_h, 0.0, "a non-finite bulge resets to straight")

	var restored := CommunityEdge.from_dict({"start": Vector2(1, 2), "end": Vector2(5, 2)})
	check_eq(restored.start, Vector2(1, 2), "missing keys default while present ones load")
	check_almost(restored.get_length(), 4.0, 0.0001, "get_length is the chord length")


func test_handle_sanitise_snaps_while_stored_edges_keep_shallow_bulges() -> void:
	var handle := CommunityEdge.new()
	handle.bulge_h = 0.2
	handle.sanitise()
	check_eq(handle.bulge_h, 0.0, "an authored handle below 0.25 m still snaps straight")
	handle.bulge_h = 0.2499
	handle.sanitise()
	check_eq(handle.bulge_h, 0.0, "an authored handle just under 0.25 m still snaps")
	handle.bulge_h = 0.25
	handle.sanitise()
	check_almost(handle.bulge_h, 0.25, 0.000001, "an authored handle at 0.25 m is a real arc")

	var stored := CommunityEdge.new()
	stored.bulge_h = 0.2
	stored.sanitise_stored()
	check_almost(stored.bulge_h, 0.2, 0.000001, "stored sanitisation keeps a finite shallow bulge")
	stored.bulge_h = -0.05
	stored.sanitise_stored()
	check_almost(stored.bulge_h, -0.05, 0.000001, "a shallow inward bulge is kept too")

	stored.bulge_h = NAN
	stored.curve_t = 9.0
	stored.sanitise_stored()
	check_eq(stored.bulge_h, 0.0, "stored sanitisation still resets a non-finite bulge")
	check_almost(stored.curve_t, CommunityEdge.CURVE_T_MAX, 0.000001, "stored sanitisation still clamps curve_t")

	var plan := _square_plan()
	plan.edges[0].bulge_h = 0.1
	plan.zones[0].edges[0].bulge_h = -0.07
	plan.sanitise()
	check_almost(plan.edges[0].bulge_h, 0.1, 0.000001, "plan sanitisation keeps a stored shallow bulge")
	check_almost(plan.zones[0].edges[0].bulge_h, -0.07, 0.000001, "zone sanitisation keeps a stored shallow bulge")


func test_small_derived_bulge_survives_snapshot_save_and_load() -> void:
	# CP1.2 splits a bi-arc exactly and stores each sub-arc's true sagitta, which can be
	# shallower than the 0.25 m HANDLE snap. That bulge is real geometry, not a new handle.
	var plan := _square_plan()
	plan.edges[0].bulge_h = 0.08
	plan.edges[0].curve_t = 0.5
	plan.zones[0].edges[0].bulge_h = -0.12

	var snapshot := plan.to_snapshot()
	check_almost(float(snapshot["edges"][0]["bulge_h"]), 0.08, 0.000001, "a derived 0.08 m bulge reaches the snapshot")
	var restored := CommunityPlan.from_snapshot(snapshot)
	check_almost(restored.edges[0].bulge_h, 0.08, 0.000001, "snapshot load keeps a shallow derived bulge")
	check_almost(restored.zones[0].edges[0].bulge_h, -0.12, 0.000001, "zone snapshot load keeps a shallow derived bulge")
	check_eq(restored.to_snapshot(), snapshot, "the snapshot round-trip is still identity")

	var save := plan.to_save_dict()
	var loaded := CommunityPlan.from_save_dict(save)
	check_almost(loaded.edges[0].bulge_h, 0.08, 0.000001, "save/load keeps a shallow derived bulge")
	check_almost(loaded.zones[0].edges[0].bulge_h, -0.12, 0.000001, "save/load keeps a shallow zone bulge")
	check_eq(loaded.to_save_dict(), save, "a shallow derived bulge is byte-stable across a save")

	var direct := CommunityEdge.from_dict({
		"start": Vector2.ZERO, "end": Vector2(10, 0), "curve_t": 0.5, "bulge_h": 0.05,
	})
	check_almost(direct.bulge_h, 0.05, 0.000001, "from_dict keeps a finite shallow bulge")
	var malformed := CommunityEdge.from_dict({
		"start": Vector2.ZERO, "end": Vector2(10, 0), "curve_t": 0.02, "bulge_h": NAN,
	})
	check_eq(malformed.bulge_h, 0.0, "from_dict still resets a non-finite stored bulge")
	check_almost(malformed.curve_t, CommunityEdge.CURVE_T_MIN, 0.000001, "from_dict still clamps a stored curve_t")


func test_entry_node_defaults_and_clamping() -> void:
	var entry := EntryNode.new()
	check_eq(entry.mode, EntryNode.Mode.ROAD, "a new entry is a road entry")
	check_eq(entry.t_along_edge, 0.5, "a new entry sits mid-edge")
	check_eq(entry.external_kind, &"", "a new entry is unlinked")
	check_false(entry.is_linked(), "an unlinked entry reports so for Gate 2")

	entry.t_along_edge = -3.0
	entry.edge_index = -2
	entry.external_kind = &"bogus"
	entry.external_id = &"x"
	entry.sanitise()
	check_eq(entry.t_along_edge, 0.0, "t_along_edge clamps to 0")
	check_eq(entry.edge_index, 0, "edge_index cannot go negative")
	check_eq(entry.external_kind, &"", "an unknown link kind is dropped")
	check_eq(entry.external_id, &"", "dropping the kind drops the id too")

	entry.t_along_edge = 2.0
	entry.sanitise()
	check_eq(entry.t_along_edge, 1.0, "t_along_edge clamps to 1")

	var restored := EntryNode.from_dict({"id": "e2", "mode": 1, "t_along_edge": 0.25})
	check_eq(restored.id, &"e2", "an entry id survives a dict round-trip")
	check_eq(restored.mode, EntryNode.Mode.BIKE, "the mode enum survives a dict round-trip")


# --- PlanParams -------------------------------------------------------------

func test_plan_params_defaults_match_design_6_1() -> void:
	var params := PlanParams.new()
	check_eq(params.pattern, &"grid", "pattern default")
	check_eq(params.seed, 1, "seed default")
	check_true(params.is_grid_angle_auto(), "grid angle defaults to auto")
	check_eq(params.block_length_m, 120.0, "block length default")
	check_eq(params.lot_width_m, 15.2, "lot width default (50 ft)")
	check_eq(params.lot_depth_m, 33.5, "lot depth default (110 ft)")
	check_eq(params.curviness, 0.35, "curviness default")
	check_eq(params.collector_profile, &"avenue", "collector profile default")
	check_eq(params.local_profile, &"street", "local profile default")
	check_eq(params.alley_profile, &"alley", "alley profile default")
	check_false(params.rear_alleys, "rear alleys default off")
	check_false(params.perimeter_street, "perimeter street default off")
	check_eq(params.setbacks_m, Vector3(7.6, 1.5, 6.1), "setback default (25/5/20 ft)")
	check_eq(params.garage, &"front", "garage default")
	check_true(params.greenway, "greenway default on")
	check_eq(PlanParams.KEYS.size(), 15, "§6.1 has fifteen keys")


func test_plan_params_clamps_every_key() -> void:
	var params := PlanParams.new()
	params.pattern = &"blob"
	params.seed = -7
	params.grid_angle_deg = 300.0
	params.block_length_m = 5.0
	params.lot_width_m = 100.0
	params.lot_depth_m = 1.0
	params.curviness = 4.0
	params.collector_profile = &""
	params.local_profile = &""
	params.alley_profile = &""
	params.setbacks_m = Vector3(1.0, 99.0, 0.0)
	params.garage = &"teleport"
	params.sanitise()
	check_eq(params.pattern, &"grid", "an unknown pattern falls back to grid")
	check_eq(params.seed, -7, "seed has no range: any int is legal")
	check_eq(params.grid_angle_deg, 180.0, "grid angle clamps to 180")
	check_eq(params.block_length_m, 60.0, "block length clamps to 60")
	check_eq(params.lot_width_m, 36.5, "lot width clamps to 36.5")
	check_eq(params.lot_depth_m, 15.2, "lot depth clamps to 15.2")
	check_eq(params.curviness, 1.0, "curviness clamps to 1")
	check_eq(params.collector_profile, &"avenue", "an empty collector profile resets")
	check_eq(params.local_profile, &"street", "an empty local profile resets")
	check_eq(params.alley_profile, &"alley", "an empty alley profile resets")
	check_almost(params.setbacks_m.x, 6.1, 0.0001, "front setback clamps to 6.1")
	check_almost(params.setbacks_m.y, 3.0, 0.0001, "side setback clamps to 3.0")
	check_almost(params.setbacks_m.z, 4.6, 0.0001, "rear setback clamps to 4.6")
	check_eq(params.garage, &"front", "an unknown garage falls back to front")

	params.grid_angle_deg = -5.0
	params.block_length_m = 900.0
	params.sanitise()
	check_eq(params.grid_angle_deg, PlanParams.AUTO_GRID_ANGLE, "a negative angle means auto")
	check_eq(params.block_length_m, 240.0, "block length clamps to 240")


func test_plan_params_defaults_sit_inside_their_ranges() -> void:
	var params := PlanParams.new()
	var defaults := params.to_dict()
	var ranges := PlanParams.param_ranges()
	var setback_defaults := {
		"setbacks_front_m": params.setbacks_m.x,
		"setbacks_side_m": params.setbacks_m.y,
		"setbacks_rear_m": params.setbacks_m.z,
	}
	for key in defaults.keys():
		if key != "setbacks_m":
			check_true(ranges.has(key), "%s has a documented range" % key)
			var range_value: Variant = ranges.get(key, [])
			var value: Variant = defaults[key]
			if key == "grid_angle_deg":
				check_eq(float(value), PlanParams.AUTO_GRID_ANGLE, "grid angle defaults to the auto sentinel")
				continue
			if value is float or value is int:
				var bounds: Array = range_value if range_value is Array else []
				if bounds.size() == 2:
					check_true(
						float(value) >= float(bounds[0]) and float(value) <= float(bounds[1]),
						"%s default %s sits in its range" % [key, value]
					)
				else:
					check_eq(bounds.size(), 0, "%s is unconstrained (no [min, max])" % key)
			elif value is StringName:
				check_true((range_value as Array).has(value), "%s default is an allowed value" % key)
	for key in setback_defaults.keys():
		var range_value: Array = ranges[key]
		check_true(
			setback_defaults[key] >= float(range_value[0]) and setback_defaults[key] <= float(range_value[1]),
			"%s default sits in its range" % key
		)


func test_plan_params_round_trip_and_tolerance() -> void:
	var params := PlanParams.new()
	params.pattern = &"curving"
	params.seed = 42
	params.grid_angle_deg = 37.5
	params.lot_width_m = 18.0
	params.rear_alleys = true
	params.setbacks_m = Vector3(8.0, 2.0, 5.0)
	params.garage = &"rear_alley"
	params.sanitise()
	check_eq(PlanParams.from_dict(params.to_dict()).to_dict(), params.to_dict(), "params round-trip through plain data")

	var empty := PlanParams.from_dict({})
	check_eq(empty.to_dict(), PlanParams.default_dict(), "an empty dict loads the defaults")

	var unknown := PlanParams.new().to_dict()
	unknown["warp_factor"] = 9
	var tolerated := PlanParams.from_dict(unknown)
	check_eq(tolerated.to_dict(), PlanParams.default_dict(), "unknown keys are ignored")


# --- snapshot and save ------------------------------------------------------

func test_snapshot_is_plain_data() -> void:
	var plan := _square_plan()
	var snapshot := plan.to_snapshot()
	check_eq(_first_object(snapshot, "snapshot"), "", "no Object or Resource anywhere in a snapshot")
	check_true(snapshot["edges"][0]["start"] is Vector2, "edges keep plain Vector2 handles")
	check_true(snapshot["params"] is Dictionary, "params are a plain Dictionary")
	check_eq(_first_object(plan.duplicate_plan().to_snapshot(), "duplicate"), "", "a duplicate's snapshot is plain too")


func test_snapshot_enforces_plain_data_in_malformed_nested_input() -> void:
	var plan := _square_plan()
	var node := Node.new()
	var zone_params: Dictionary = plan.zones[0].params
	zone_params["anchors"] = {"a": Vector2(3, 4), "b": Vector3(1, 2, 3)}
	zone_params["layers"] = [{"centre": Vector2(9, 9)}, "label", 3]
	zone_params["shape"] = PackedVector2Array([Vector2.ZERO, Vector2(4, 0), Vector2(4, 3)])
	zone_params["bad_object"] = CommunityEdge.new()
	zone_params["bad_callable"] = Callable(self, "_first_impure")
	zone_params["bad_rid"] = RID()
	zone_params["bad_signal"] = node.tree_exited
	zone_params["bad_nested"] = [{"deeper": CommunityEdge.new()}, [Callable(self, "_first_impure")]]
	zone_params[CommunityEdge.new()] = "object keyed"
	zone_params[Vector2(1, 1)] = "vector keyed"
	plan.overrides.append({
		"kind": &"set_param",
		"key": &"lot_width_m",
		"value": 18.0,
		"meta": {"note": {"deep": true}, "tags": ["kept"], "payload": CommunityEdge.new()},
	})

	var snapshot := plan.to_snapshot()
	check_eq(_first_impure(snapshot, "snapshot"), "", "no Object, Callable, Signal or RID survives anywhere")
	var params: Dictionary = snapshot["zones"][0]["params"]
	check_eq(params["anchors"]["a"], Vector2(3, 4), "a nested Vector2 survives")
	check_eq(params["anchors"]["b"], Vector3(1, 2, 3), "a nested Vector3 survives")
	check_eq((params["layers"] as Array)[0]["centre"], Vector2(9, 9), "a vector inside an array survives")
	check_true(
		params["shape"] is PackedVector2Array and (params["shape"] as PackedVector2Array).size() == 3,
		"a packed polygon survives as packed data, not discarded"
	)
	check_true(params.has(Vector2(1, 1)), "a supported vector key survives")
	check_eq(params[Vector2(1, 1)], "vector keyed", "a supported vector key keeps its value")
	check_true(params.has("bad_object") and params["bad_object"] == null, "an Object value becomes null and keeps its key")
	check_true(params.has("bad_callable") and params["bad_callable"] == null, "a Callable becomes null")
	check_true(params.has("bad_signal") and params["bad_signal"] == null, "a Signal becomes null")
	check_true(params.has("bad_rid") and params["bad_rid"] == null, "an RID becomes null")
	check_eq((params["bad_nested"] as Array)[1][0], null, "a Callable deep inside an array becomes null")
	var meta: Dictionary = (snapshot["overrides"] as Array)[2]["meta"]
	check_eq(meta["tags"], ["kept"], "supported override metadata survives")
	check_eq(meta["note"], {"deep": true}, "nested override metadata survives")
	check_true(meta.has("payload") and meta["payload"] == null, "an Object in override metadata becomes null")
	check_true(PlanParams.is_plain_value(Vector2.ONE) and not PlanParams.is_plain_value(CommunityEdge.new()), "is_plain_value classifies plain and impure values")
	var restored := CommunityPlan.from_snapshot(snapshot)
	check_eq(restored.to_snapshot(), snapshot, "a sanitised snapshot round-trips unchanged")
	node.free()


func test_snapshot_and_duplicate_are_independent_copies() -> void:
	var plan := _square_plan()
	var zone_params: Dictionary = plan.zones[0].params
	zone_params["anchors"] = {"a": Vector2(3, 4)}
	zone_params["layers"] = [{"centre": Vector2(9, 9)}]
	plan.overrides.append({
		"kind": &"set_param",
		"key": &"lot_width_m",
		"value": 18.0,
		"meta": {"tags": ["kept"]},
	})

	var snapshot := plan.to_snapshot()
	var snap_params: Dictionary = snapshot["zones"][0]["params"]
	(snap_params["anchors"] as Dictionary)["a"] = Vector2(99, 99)
	((snap_params["layers"] as Array)[0] as Dictionary)["centre"] = Vector2.ZERO
	var snap_meta: Dictionary = (snapshot["overrides"] as Array)[2]["meta"]
	(snap_meta["tags"] as Array).append("mutated")
	check_eq(zone_params["anchors"]["a"], Vector2(3, 4), "mutating the snapshot leaves the plan's params alone")
	check_eq((zone_params["layers"] as Array)[0]["centre"], Vector2(9, 9), "mutating the snapshot leaves nested arrays alone")
	check_eq((plan.overrides[2] as Dictionary)["meta"]["tags"], ["kept"], "mutating the snapshot leaves override metadata alone")

	var earlier := plan.to_snapshot()
	zone_params["anchors"]["a"] = Vector2(7, 7)
	((zone_params["layers"] as Array)[0] as Dictionary)["centre"] = Vector2(1, 1)
	check_eq((earlier["zones"][0]["params"] as Dictionary)["anchors"]["a"], Vector2(3, 4), "mutating the plan leaves an earlier snapshot alone")

	var copy := plan.duplicate_plan()
	(copy.zones[0].params["anchors"] as Dictionary)["a"] = Vector2.ZERO
	((copy.zones[0].params["layers"] as Array)[0] as Dictionary)["centre"] = Vector2.ZERO
	((copy.overrides[2] as Dictionary)["meta"]["tags"] as Array).append("copy")
	check_eq(zone_params["anchors"]["a"], Vector2(7, 7), "the duplicate's nested params are independent")
	check_eq((zone_params["layers"] as Array)[0]["centre"], Vector2(1, 1), "the duplicate's nested arrays are independent")
	check_eq((plan.overrides[2] as Dictionary)["meta"]["tags"], ["kept"], "the duplicate's override metadata is independent")


func test_snapshot_round_trip_is_exact() -> void:
	var plan := _square_plan()
	var snapshot := plan.to_snapshot()
	var restored := CommunityPlan.from_snapshot(snapshot)
	check_eq(restored.to_snapshot(), snapshot, "snapshot -> plan -> snapshot is identity")
	check_true(restored.is_closed(), "the restored boundary is still closed")
	check_eq(restored.overrides.size(), 2, "override records survive the round-trip")
	check_eq(
		restored.key_to_segment_ids[&"g:local:1"],
		plan.key_to_segment_ids[&"g:local:1"],
		"key-to-id maps survive with every id in order"
	)


func test_save_round_trip_and_version() -> void:
	var plan := _square_plan()
	var save := plan.to_save_dict()
	check_eq(int(save["version"]), 1, "a save carries version 1")
	var restored := CommunityPlan.from_save_dict(save)
	check_eq(CommunityPlan.last_warnings.size(), 0, "a complete save warns nothing")
	check_eq(restored.to_save_dict(), save, "save -> plan -> save is identity")
	check_eq(restored.name, "Test Community", "the plan name survives")
	check_true(restored.is_closed(), "the saved boundary is closed on load")
	check_eq(restored.manual_counter, 4, "the manual counter survives")


func test_second_save_round_trip_keeps_every_id_and_counter() -> void:
	var plan := _square_plan()
	var first_save := plan.to_save_dict()
	var restored := CommunityPlan.from_save_dict(first_save)
	check_eq(CommunityPlan.last_warnings.size(), 0, "the first load of a complete save warns nothing")
	var second_save := restored.to_save_dict()
	check_eq(second_save, first_save, "a second save is identical to the first")

	var twice := CommunityPlan.from_save_dict(second_save)
	check_eq(CommunityPlan.last_warnings.size(), 0, "the second load of a complete save warns nothing")
	check_eq(twice.to_save_dict(), first_save, "two save/load passes stay byte-stable")

	for map_key in ["key_to_segment_ids", "key_to_node_ids", "key_to_parcel_ids"]:
		var first_map: Dictionary = first_save[map_key]
		var twice_map: Dictionary = twice.to_save_dict()[map_key]
		check_eq(twice_map, first_map, "%s survives two loads" % map_key)
		check_true(first_map.size() >= 2, "%s retains multiple plan keys" % map_key)
		for key in first_map.keys():
			var ids: Array = first_map[key]
			check_true(ids.size() >= 2, "%s/%s retains multiple ids" % [map_key, str(key)])
			check_eq(twice_map[key] if twice_map.has(key) else [], ids, "%s/%s keeps its id list after two loads" % [map_key, str(key)])

	check_eq(twice.manual_counter, plan.manual_counter, "the manual counter survives two save/load passes")
	check_eq(
		CommunityKeys.next_manual_key(twice),
		CommunityKeys.manual(plan.manual_counter + 1),
		"the allocator continues from the loaded counter, not from zero"
	)


func test_from_save_dict_tolerates_missing_keys_once() -> void:
	var restored := CommunityPlan.from_save_dict({"version": 1})
	check_eq(CommunityPlan.last_warnings.size(), 1, "a save with only a version warns once")
	check_true(CommunityPlan.last_warnings[0].contains("missing"), "the warning names the problem")
	check_eq(restored.params.lot_width_m, 15.2, "missing params load as defaults")
	check_eq(restored.edges.size(), 0, "a missing boundary loads empty")
	check_eq(restored.manual_counter, 0, "a missing counter starts at zero")


func test_from_save_dict_ignores_unknown_keys_once() -> void:
	var save := _square_plan().to_save_dict()
	save["future_key"] = {"anything": true}
	var restored := CommunityPlan.from_save_dict(save)
	check_eq(CommunityPlan.last_warnings.size(), 1, "one unknown key warns once")
	check_true(CommunityPlan.last_warnings[0].contains("future_key"), "the warning names the key")
	check_eq(restored.edges.size(), 4, "the known boundary still loads")


func test_duplicate_plan_is_independent() -> void:
	var plan := _square_plan()
	var before := plan.to_snapshot()
	var copy := plan.duplicate_plan()
	check_eq(copy.to_snapshot(), before, "the copy begins equal")

	copy.name = "Copy"
	copy.edges[0].start = Vector2(999, 999)
	copy.params.lot_width_m = 30.0
	copy.params.setbacks_m = Vector3(9.0, 3.0, 7.0)
	copy.zones[0].params["lot_width_m"] = 99.0
	copy.overrides.append({"kind": &"set_name", "name": "Copy"})
	copy.key_to_parcel_ids[&"g:block:1"] = _names([&"parcel_1"])
	check_eq(plan.to_snapshot(), before, "editing the copy leaves the original untouched")


func test_is_closed_requires_three_chained_edges() -> void:
	var plan := _square_plan()
	check_true(plan.is_closed(), "four chained edges close the boundary")

	var two := CommunityPlan.new()
	var a := CommunityEdge.new()
	a.start = Vector2.ZERO
	a.end = Vector2(10, 0)
	var b := CommunityEdge.new()
	b.start = Vector2(10, 0)
	b.end = Vector2.ZERO
	two.edges.append(a)
	two.edges.append(b)
	check_false(two.is_closed(), "two edges cannot enclose an area even when chained")

	var triangle := CommunityPlan.new()
	var t0 := CommunityEdge.new()
	t0.start = Vector2.ZERO
	t0.end = Vector2(10, 0)
	var t1 := CommunityEdge.new()
	t1.start = Vector2(10, 0)
	t1.end = Vector2(5, 10)
	var t2 := CommunityEdge.new()
	t2.start = Vector2(5, 10)
	t2.end = Vector2.ZERO
	triangle.edges.append(t0)
	triangle.edges.append(t1)
	triangle.edges.append(t2)
	check_true(triangle.is_closed(), "three chained edges are closed")

	var open_plan := _square_plan()
	open_plan.edges[2].end = Vector2(2, 2)
	check_false(open_plan.is_closed(), "a 2 m gap at the seam is not closed")


# --- keys -------------------------------------------------------------------

func test_generated_keys_are_deterministic() -> void:
	check_eq(CommunityKeys.generated(&"grid", ["r3", "c2"]), &"g:grid:r3:c2", "the documented example")
	check_eq(
		CommunityKeys.generated(&"grid", ["r3", "c2"]),
		CommunityKeys.generated(&"grid", ["r3", "c2"]),
		"equal input gives an equal key"
	)
	check_ne(
		CommunityKeys.generated(&"grid", ["r3", "c3"]),
		CommunityKeys.generated(&"grid", ["r3", "c2"]),
		"a different cell gives a different key"
	)
	check_eq(CommunityKeys.generated(&"collector", []), &"g:collector", "an empty part list still keys")
	check_eq(CommunityKeys.generated(&"grid", ["a:b"]), &"g:grid:a_b", "a ':' inside a part cannot split a key")
	check_true(CommunityKeys.is_generated(&"g:grid:r3:c2"), "a generated key is recognised")
	check_false(CommunityKeys.is_manual(&"g:grid:r3:c2"), "a generated key is not manual")


func test_manual_counter_is_monotonic_across_save_and_load() -> void:
	var plan := CommunityPlan.new()
	check_eq(CommunityKeys.next_manual_key(plan), &"m:1", "the first manual key is m:1")
	check_eq(CommunityKeys.next_manual_key(plan), &"m:2", "the second is m:2")
	check_eq(CommunityKeys.next_manual_key(plan), &"m:3", "the third is m:3")
	check_true(CommunityKeys.is_manual(&"m:3"), "a manual key is recognised")

	var restored := CommunityPlan.from_save_dict(plan.to_save_dict())
	check_eq(restored.manual_counter, 3, "the counter survives save and load")
	check_eq(CommunityKeys.next_manual_key(restored), &"m:4", "a loaded plan never reuses a key")

	var copy := restored.duplicate_plan()
	check_eq(CommunityKeys.next_manual_key(copy), &"m:5", "a duplicate continues the sequence")
	check_eq(restored.manual_counter, 4, "the duplicate's counter is independent")

	check_eq(CommunityKeys.next_manual_key(null), &"", "a null plan is refused, not crashed")


# --- records ----------------------------------------------------------------

func test_plan_records_accept_every_kind() -> void:
	var records := _valid_records()
	check_eq(records.size(), KIND_COUNT, "the fixture covers every §6.6 kind")
	check_eq(PlanRecords.kinds().size(), KIND_COUNT, "PlanRecords knows every §6.6 kind")
	for record in records:
		var kind: StringName = record["kind"]
		check_true(PlanRecords.is_known(kind), "%s is a known kind" % kind)
		check_eq(PlanRecords.validate(record), "", "valid record %s" % kind)


func test_plan_records_reject_malformed_records_with_a_reason() -> void:
	var cases: Array[Array] = [
		[{}, "kind"],
		[{"kind": &"teleport"}, "unknown"],
		[{"kind": &"move_node", "key": &"g:1"}, "pos"],
		[{"kind": &"move_node", "key": &"g:1", "pos": "there"}, "pos"],
		[{"kind": &"delete_edge", "key": &""}, "empty"],
		[_add_edge({"is_curve": "yes"}), "is_curve"],
		[_add_edge({"class": &"hyperloop"}), "class"],
		[_add_edge({"profile_id": &""}), "profile_id"],
		[{"kind": &"set_edge_curve", "key": &"e1", "bulge": NAN}, "bulge"],
		[{"kind": &"pin_station", "block_key": &"b", "edge_key": &"e", "t": 1.5, "kind_after": &"lot"}, "t"],
		[{"kind": &"move_station", "block_key": &"b", "index": -1, "edge_key": &"e", "t": 0.5}, "index"],
		[{"kind": &"place_lot", "block_key": &"b", "edge_key": &"e", "t_center": 0.5, "width": 0.0}, "width"],
		[{"kind": &"freeform_lot", "block_key": &"b", "polygon": PackedVector2Array([Vector2.ZERO, Vector2.ONE])}, "polygon"],
		[{"kind": &"merge_lots", "block_key": &"b", "lot_a": &"l1", "lot_b": &"l1"}, "differ"],
		[{"kind": &"split_lot", "block_key": &"b", "lot_key": &"l", "parts": []}, "parts"],
		[{"kind": &"split_lot", "block_key": &"b", "lot_key": &"l", "parts": [0.0]}, "(0, 1)"],
		[_add_gap({"t0": 0.4}), "t1"],
		[_add_gap({"gap_kind": &"lava"}), "gap_kind"],
		[{"kind": &"set_block_alley", "block_key": &"b", "on": "yes"}, "on"],
		[{"kind": &"set_lot_garage", "lot_key": &"l", "garage": &"helicopter"}, "garage"],
		[{"kind": &"set_block_depth", "block_key": &"b", "depth_m": -1.0}, "depth_m"],
		[{"kind": &"set_zone", "key": &"z", "category": 9}, "category"],
		[{"kind": &"set_param", "key": &"warp_factor", "value": 1.0}, "parameter"],
		[{"kind": &"set_param", "key": &"lot_width_m", "value": CommunityEdge.new()}, "Object"],
		[{"kind": &"set_name", "name": ""}, "name"],
	]
	for case in cases:
		var reason := PlanRecords.validate(case[0])
		check_true(not reason.is_empty(), "malformed record is rejected: %s" % str(case[0]))
		check_true(reason.contains(String(case[1])), "the reason names '%s': %s" % [case[1], reason])
	check_eq(PlanRecords.validate({"kind": &"split_lot", "block_key": &"b", "lot_key": &"l", "parts": [0.5]}), "", "one cut inside (0, 1) is valid")


# --- zones and costs --------------------------------------------------------

func test_zone_defaults_sit_inside_their_ranges() -> void:
	for category in range(CustomZonePlan.Category.size()):
		var defaults := CustomZonePlan.default_params(category)
		var ranges := CustomZonePlan.param_ranges(category)
		check_true(not defaults.is_empty(), "%s has defaults" % CustomZonePlan.category_name(category))
		check_eq(defaults.size(), ranges.size(), "%s: every default has a range" % CustomZonePlan.category_name(category))
		for key in defaults.keys():
			check_true(ranges.has(key), "%s: '%s' has a range" % [CustomZonePlan.category_name(category), key])
			if not ranges.has(key):
				continue
			var range_value: Variant = ranges[key]
			var value: Variant = defaults[key]
			if value is float or value is int:
				check_true(range_value is Array and (range_value as Array).size() == 2, "'%s' has a [min, max]" % key)
				if range_value is Array and (range_value as Array).size() == 2:
					var bounds: Array = range_value
					check_true(
						float(value) >= float(bounds[0]) and float(value) <= float(bounds[1]),
						"%s: '%s' default %s sits in range" % [CustomZonePlan.category_name(category), key, value]
					)
			elif value is StringName:
				check_true((range_value as Array).has(value), "'%s' default is an allowed value" % key)


func test_zone_values_match_zone_parcel() -> void:
	check_eq(CustomZonePlan.zone_value(CustomZonePlan.Category.RESIDENTIAL), ZoneParcel.Zone.RESIDENTIAL, "residential value")
	check_eq(CustomZonePlan.zone_value(CustomZonePlan.Category.COMMERCIAL), ZoneParcel.Zone.COMMERCIAL, "commercial value")
	check_eq(CustomZonePlan.zone_value(CustomZonePlan.Category.PARK), ZoneParcel.Zone.PARK, "park value")
	check_eq(CustomZonePlan.zone_value(CustomZonePlan.Category.CIVIC), ZoneParcel.Zone.CIVIC, "civic value")
	check_eq(CustomZonePlan.zone_value(99), ZoneParcel.Zone.RESIDENTIAL, "an unknown category falls back to residential")


func test_zone_ranges_are_metric() -> void:
	var residential := CustomZonePlan.param_ranges(CustomZonePlan.Category.RESIDENTIAL)
	check_almost(float(residential["lot_width_m"][0]), 9.1, 0.001, "30 ft converts to 9.1 m")
	check_almost(float(residential["lot_width_m"][1]), 36.5, 0.001, "120 ft converts to 36.5 m")
	check_almost(float(residential["lot_depth_m"][0]), 15.2, 0.001, "50 ft converts to 15.2 m")
	var civic := CustomZonePlan.param_ranges(CustomZonePlan.Category.CIVIC)
	check_almost(float(civic["parking_ratio"][0]), 2.5, 0.001, "civic parking ratio min is 2.5 stalls / 100 m²")
	check_almost(float(civic["parking_ratio"][1]), 6.0, 0.001, "civic parking ratio max is 6.0 stalls / 100 m²")
	var park := CustomZonePlan.param_ranges(CustomZonePlan.Category.PARK)
	check_almost(float(park["canopy_pct"][1]), 0.85, 0.001, "canopy max is 85 %")


func test_costs_are_calibrated_against_road_profiles() -> void:
	var street := RoadProfile.new()
	street.sanitise()
	street.recompute_cost()
	var street_cents := street.get_cost_cents(1000.0)
	check_true(street_cents > 0, "the street profile prices a kilometre")

	var walkway := RoadProfile.new()
	walkway.kind = RoadProfile.Kind.WALKWAY
	walkway.sidewalk_l = 1.6
	walkway.sidewalk_r = 1.6
	walkway.sanitise()
	walkway.recompute_cost()
	check_eq(walkway.get_cost_cents(1.0), CommunityCosts.PATH_CENTS_PER_M, "a path metre costs what the walkway profile charges")

	for value in [
		CommunityCosts.BASE_LOT_SURVEY_CENTS,
		CommunityCosts.JUNCTION_CENTS,
		CommunityCosts.TRENCH_CENTS_PER_M,
		CommunityCosts.EARTHWORK_CENTS_PER_M3,
		CommunityCosts.PATH_CENTS_PER_M,
	]:
		check_true(value is int and value > 0, "every CommunityCosts constant is positive int cents: %s" % value)

	# A typical 120-lot plan: 1 km of local street, 20 junctions, 200 m of path.
	var lots := 120
	var street_m := 1000.0
	var junctions := 20
	var path_m := 200
	var cut_volume := int(round(street.get_total_width() * street_m * 0.3))
	var total := (
		lots * CommunityCosts.BASE_LOT_SURVEY_CENTS
		+ street_cents
		+ junctions * CommunityCosts.JUNCTION_CENTS
		+ int(street_m) * CommunityCosts.TRENCH_CENTS_PER_M
		+ cut_volume * CommunityCosts.EARTHWORK_CENTS_PER_M3
		+ path_m * CommunityCosts.PATH_CENTS_PER_M
	)
	check_true(total >= street_cents, "a planner plan never quotes below its own streets")
	check_true(total < street_cents * 4, "a 120-lot plan stays the same order as building its streets by hand (%d c)" % total)


# --- fixtures ---------------------------------------------------------------

func _square_plan() -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"com_test"
	plan.name = "Test Community"
	plan.is_draft = true
	var corners: Array[Vector2] = [
		Vector2(0, 0), Vector2(100, 0), Vector2(100, 80), Vector2(0, 80),
	]
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		if index == 1:
			edge.bulge_h = 4.0
		edge.sanitise()
		plan.edges.append(edge)

	var entry := EntryNode.new()
	entry.id = &"entry_1"
	entry.edge_index = 0
	entry.t_along_edge = 0.4
	entry.mode = EntryNode.Mode.ROAD
	entry.external_kind = &"segment"
	entry.external_id = &"seg_1"
	plan.entries.append(entry)

	var zone := CustomZonePlan.new()
	zone.key = &"g:zone:1"
	zone.category = CustomZonePlan.Category.PARK
	var zone_edge := CommunityEdge.new()
	zone_edge.start = Vector2(10, 10)
	zone_edge.end = Vector2(40, 10)
	zone_edge.sanitise()
	zone.edges.append(zone_edge)
	zone.params = CustomZonePlan.default_params(zone.category)
	zone.params["amenities"] = [&"playground"]
	plan.zones.append(zone)

	plan.params.pattern = &"curving"
	plan.params.seed = 7
	plan.params.lot_width_m = 18.0
	plan.params.setbacks_m = Vector3(8.0, 2.0, 5.0)
	plan.params.sanitise()

	plan.overrides.append({"kind": &"set_param", "key": &"lot_width_m", "value": 18.0})
	plan.overrides.append({
		"kind": &"pin_station", "block_key": &"b1", "edge_key": &"e1",
		"t": 0.25, "kind_after": &"lot",
	})
	plan.manual_counter = 4

	# Every committed map carries several keys and several ids per key, so a save that
	# flattened or deduplicated an id array cannot pass the round-trip by accident.
	plan.key_to_segment_ids[&"g:local:1"] = _names([&"seg_1a", &"seg_1b", &"seg_1c"])
	plan.key_to_segment_ids[&"g:collector:1"] = _names([&"seg_2a", &"seg_2b"])
	plan.key_to_node_ids[&"g:local:1"] = _names([&"node_1", &"node_2"])
	plan.key_to_node_ids[&"g:collector:1"] = _names([&"node_3", &"node_4"])
	plan.key_to_parcel_ids[&"g:block:1"] = _names([&"parcel_1", &"parcel_2", &"parcel_3"])
	plan.key_to_parcel_ids[&"g:block:2"] = _names([&"parcel_4", &"parcel_5"])
	return plan


func _valid_records() -> Array[Dictionary]:
	var polygon := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	var records: Array[Dictionary] = [
		{"kind": &"move_node", "key": &"g:node:1", "pos": Vector2(1, 2)},
		{"kind": &"delete_edge", "key": &"g:edge:1"},
		_add_edge({}),
		{"kind": &"set_edge_profile", "key": &"g:edge:1", "class": &"collector", "profile_id": &"avenue"},
		{"kind": &"set_edge_curve", "key": &"g:edge:1", "bulge": 3.0},
		{"kind": &"pin_station", "block_key": &"b1", "edge_key": &"e1", "t": 0.5, "kind_after": &"lot"},
		{"kind": &"unpin_station", "block_key": &"b1", "edge_key": &"e1", "t": 0.5},
		{"kind": &"move_station", "block_key": &"b1", "index": 2, "edge_key": &"e1", "t": 0.25},
		{"kind": &"place_lot", "block_key": &"b1", "edge_key": &"e1", "t_center": 0.5, "width": 20.0},
		{"kind": &"freeform_lot", "block_key": &"b1", "polygon": polygon},
		{"kind": &"merge_lots", "block_key": &"b1", "lot_a": &"l1", "lot_b": &"l2"},
		{"kind": &"split_lot", "block_key": &"b1", "lot_key": &"l1", "parts": [0.5]},
		{"kind": &"add_gap", "block_key": &"b1", "edge_key": &"e1", "t0": 0.1, "t1": 0.2, "gap_kind": &"green"},
		{"kind": &"remove_gap", "block_key": &"b1", "gap_key": &"g:gap:1"},
		{"kind": &"set_block_alley", "block_key": &"b1", "on": true},
		{"kind": &"set_lot_garage", "lot_key": &"g:lot:1", "garage": &"rear_alley"},
		{"kind": &"set_block_depth", "block_key": &"b1", "depth_m": 30.0},
		{"kind": &"set_edges", "edges": []},
		{"kind": &"set_entries", "entries": []},
		{"kind": &"set_zone", "key": &"g:zone:1", "category": CustomZonePlan.Category.PARK},
		{"kind": &"remove_zone", "key": &"g:zone:1"},
		{"kind": &"set_param", "key": &"lot_width_m", "value": 16.0},
		{"kind": &"set_name", "name": "North Quarter"},
	]
	return records


func _add_edge(overrides: Dictionary) -> Dictionary:
	var record := {
		"kind": &"add_edge",
		"key": &"g:edge:2",
		"a": &"g:node:1",
		"b": &"g:node:2",
		"class": &"local",
		"profile_id": &"street",
		"is_curve": false,
		"bulge": 0.0,
	}
	for key in overrides.keys():
		record[key] = overrides[key]
	return record


func _add_gap(overrides: Dictionary) -> Dictionary:
	var record := {
		"kind": &"add_gap",
		"block_key": &"b1",
		"edge_key": &"e1",
		"t0": 0.1,
		"t1": 0.3,
		"gap_kind": &"green",
	}
	for key in overrides.keys():
		record[key] = overrides[key]
	return record


func _names(values: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for value in values:
		out.append(StringName(str(value)))
	return out


## The first non-plain node in `value` as a path, or "" when the whole tree — keys
## included — is snapshot-safe (no Object, Callable, Signal, RID or non-plain value).
func _first_impure(value: Variant, path: String) -> String:
	var kind := typeof(value)
	if kind == TYPE_OBJECT or kind == TYPE_CALLABLE or kind == TYPE_SIGNAL or kind == TYPE_RID:
		return path
	if (
		not value is Dictionary
		and not value is Array
		and not PlanParams.is_packed_array(value)
		and not PlanParams.is_plain_value(value)
	):
		return "%s (%s)" % [path, type_string(kind)]
	if value is Dictionary:
		var source: Dictionary = value
		for key in source.keys():
			var key_impure := _first_impure(key, "%s.<key>" % path)
			if not key_impure.is_empty():
				return key_impure
			var found := _first_impure(source[key], "%s.%s" % [path, str(key)])
			if not found.is_empty():
				return found
	elif value is Array:
		var rows: Array = value
		for index in rows.size():
			var found_index := _first_impure(rows[index], "%s[%d]" % [path, index])
			if not found_index.is_empty():
				return found_index
	return ""


## The first Object in `value` as a path, or "" when the tree is plain data.
func _first_object(value: Variant, path: String) -> String:
	if value is Object:
		return path
	if value is Dictionary:
		var source: Dictionary = value
		for key in source.keys():
			var found := _first_object(source[key], "%s.%s" % [path, str(key)])
			if not found.is_empty():
				return found
	elif value is Array:
		var rows: Array = value
		for index in rows.size():
			var found_index := _first_object(rows[index], "%s[%d]" % [path, index])
			if not found_index.is_empty():
				return found_index
	return ""
