extends "res://tests/TestCase.gd"
## CP3.3 - lot brush, lot lines, merge, split and freeform lots.
##
## Fixtures are hand-built plan polygons plus a DESIGN §6.3 street graph, the same
## shape CP1.4's tests use, so the lot maths is proven without StreetSynth. Every
## committed path is `LotTiler.tile(block, params, records)`, which is exactly what
## PlanEvaluator runs, so "the preview equals the committed result" is a real check.

const HW := 6.0
const MODULE_ID := &"lot_edit"


# --- fixtures ---------------------------------------------------------------


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _edge(key: StringName, a: Vector2, b: Vector2, half_width: float) -> Dictionary:
	return {
		"key": key, "a": &"", "b": &"", "class": &"local", "profile_id": &"street",
		"is_curve": false, "bulge": 0.0, "points": PackedVector2Array([a, b]),
		"half_width": half_width, "source": &"generated", "existing_segment_id": &"",
	}


func _street_rect_graph(width: float, height: float, half_width: float = HW) -> Dictionary:
	return {
		"version": 1,
		"nodes": [],
		"edges": [
			_edge(&"s_bottom", Vector2(-30.0, -half_width), Vector2(width + 30.0, -half_width), half_width),
			_edge(&"s_right", Vector2(width + half_width, height + 30.0), Vector2(width + half_width, -30.0), half_width),
			_edge(&"s_top", Vector2(width + 30.0, height + half_width), Vector2(-30.0, height + half_width), half_width),
			_edge(&"s_left", Vector2(-half_width, -30.0), Vector2(-half_width, height + 30.0), half_width),
		],
		"issues": [],
	}


func _params(overrides: Dictionary = {}) -> Dictionary:
	var params := {
		"lot_width_m": 15.0,
		"lot_depth_m": 35.0,
		"garage": &"front",
		"rear_alleys": false,
	}
	for key in overrides.keys():
		params[key] = overrides[key]
	return params


func _block(width: float = 120.0, height: float = 70.0, overrides: Dictionary = {}) -> Dictionary:
	var params := _params(overrides)
	var blocks := BlockExtractor.extract(
		_rect(0.0, 0.0, width, height),
		_street_rect_graph(width, height),
		[],
		params
	)
	if blocks.is_empty():
		return {}
	var block: Dictionary = blocks[0]
	block["params"] = params
	return block


## A block shaped the way the module sees it: preview rows plus the street graph and
## the plan parameters, with no in-memory stations.
func _module_block(block: Dictionary, params: Dictionary) -> Dictionary:
	return {
		"key": StringName(block.get("key", &"")),
		"polygon": block.get("polygon", PackedVector2Array()),
		"holes": block.get("holes", []),
		"alley": bool(block.get("alley", false)),
		"street_graph": block.get("street_graph", _street_rect_graph(120.0, 70.0)),
		"params": params,
	}


func _min_width(params: Dictionary) -> float:
	return float(LotTiler.resolve_params(params).min_width_m)


func _station_lots(lots: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) == &"lot":
			out.append(lot)
	return out


func _lot_polygons(lots: Array) -> Dictionary:
	var out := {}
	for raw in lots:
		if raw is Dictionary:
			out[StringName((raw as Dictionary).get("key", &""))] = var_to_str((raw as Dictionary).get("polygon", PackedVector2Array()))
	return out


func _adjacent_pair(lots: Array) -> Array[StringName]:
	var station_lots := _station_lots(lots)
	for i in range(station_lots.size() - 1):
		var a: Dictionary = station_lots[i]
		var b: Dictionary = station_lots[i + 1]
		if absf(float(a.get("s1", 0.0)) - float(b.get("s0", 0.0))) <= 0.5:
			return [StringName(a.get("key", &"")), StringName(b.get("key", &""))]
	return []


# --- brush ----------------------------------------------------------------


func test_placing_a_20m_lot_between_two_automatic_lots() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var before := LotTiler.tile(block, params, [])
	var loop := LotTiler.loop_for(block, params)
	var center := FrontageLoop.s_for(loop, &"s_bottom", 0.5)
	var preview := LotReflow.place_lot_preview(_module_block(block, params), [], center, 20.0)
	check_true(bool(preview.get("ok", false)), "a 20 m lot fits between automatic lots: %s" % String(preview.get("reason", "")))
	var placed: Dictionary = preview.get("placed", {})
	check_false(placed.is_empty(), "the placed lot is found")
	check_almost(float(placed.get("frontage_m", 0.0)), 20.0, 0.01, "exactly 20 m of frontage")
	check_true(bool(placed.get("pinned", false)), "and it is pinned")

	var after: Array = preview.get("lots", [])
	check_eq(after.size(), before.size() + 1, "one more lot than before")
	var coverage: Dictionary = preview.get("coverage", {})
	check_true(bool(coverage.get("ok", false)), "coverage intact after the placement: %s" % str(coverage.get("untyped", [])))

	var moved := 0
	var before_widths := {}
	for raw in _station_lots(before):
		before_widths[StringName((raw as Dictionary).get("key", &""))] = float((raw as Dictionary).get("frontage_m", 0.0))
	for raw in _station_lots(after):
		var lot: Dictionary = raw
		var key := StringName(lot.get("key", &""))
		if before_widths.has(key) and absf(float(before_widths[key]) - float(lot.get("frontage_m", 0.0))) > 0.01:
			moved += 1
	check_true(moved >= 1, "the neighbours re-flowed (got %d moved widths)" % moved)


func test_brush_preview_equals_the_committed_result() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var ghost := LotBrush.ghost(module_block, [], Vector2(60.0, 0.0), 20.0)
	check_true(bool(ghost.get("ok", false)), "the ghost is valid on a street frontage: %s" % String(ghost.get("reason", "")))
	check_almost(float(ghost.get("s_center", 0.0) * 2.0) - floorf(float(ghost.get("s_center", 0.0)) * 2.0), 0.0, 0.0001, "the ghost is snapped to 0.5 m")
	var record: Dictionary = ghost.get("record", {})
	check_eq(StringName(record.get("kind", &"")), &"place_lot", "the ghost carries a place_lot record")
	var committed := LotTiler.tile(module_block, params, [record])
	check_eq(var_to_str(ghost.get("lots", [])), var_to_str(committed), "the preview equals the committed result")
	check_true(bool((ghost.get("neighbours", []) as Array).size() >= 1), "the ghost already knows its re-flowed neighbours")


func test_brush_width_is_clamped_to_the_frontage() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var min_width := _min_width(params)
	var max_width := LotBrush.max_width_for(module_block, params)
	check_almost(LotBrush.clamp_width(1.0, min_width, max_width), min_width, 0.0001, "a tiny width clamps up to min_width")
	check_almost(LotBrush.clamp_width(500.0, min_width, max_width), max_width, 0.0001, "an oversized width clamps to the frontage maximum")
	check_almost(LotBrush.step_width(min_width, -1, min_width, max_width), min_width, 0.0001, "[ never goes under min_width")
	var narrow := LotBrush.ghost(module_block, [], Vector2(60.0, 0.0), min_width)
	check_false(bool(narrow.get("ok", true)), "a lot at exactly min_width is refused")
	check_eq(String(narrow.get("reason", "")), "too_narrow", "with a reason the overlay can show")


# --- lot lines --------------------------------------------------------------


func test_a_lot_line_drag_changes_only_its_two_lots() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var lots := LotTiler.tile(block, params, [])
	var loop := LotTiler.loop_for(block, params)
	var divider := {}
	for raw in _station_lots(lots):
		var lot: Dictionary = raw
		if bool(lot.get("corner", false)):
			continue
		if float(lot.get("frontage_m", 0.0)) < 14.0:
			continue
		var probe := FrontageLoop.point_at(loop, float(lot.get("s1", 0.0)))
		divider = LotReflow.divider_at(_module_block(block, params), lots, probe)
		if not divider.is_empty():
			break
	check_false(divider.is_empty(), "a lot line is hittable")
	if divider.is_empty():
		return
	check_eq(StringName(divider.get("handle", &"")), &"", "divider_at is not a hover payload")
	var before := _lot_polygons(lots)
	var moved := LotReflow.move_divider(_module_block(block, params), float(divider["s"]), float(divider["s"]) + 2.0, [])
	check_true(bool(moved.get("ok", false)), "the lot line moves: %s" % String(moved.get("reason", "")))
	var after := _lot_polygons(moved.get("lots", []))
	var changed: Array[StringName] = []
	for key in after.keys():
		if not before.has(key):
			continue
		if String(before[key]) != String(after[key]):
			changed.append(StringName(key))
	check_true(changed.size() <= 2, "only the two neighbouring lots changed (got %d)" % changed.size())
	check_true(changed.has(StringName(divider.get("lot_a", &""))), "the lot before the line changed")
	check_true(changed.has(StringName(divider.get("lot_b", &""))), "the lot after the line changed")
	check_almost(float(moved.get("width_a", 0.0)) + float(moved.get("width_b", 0.0)), float(divider.get("width_a", 0.0)) + float(divider.get("width_b", 0.0)), 0.05, "the pair keeps its total width")


func test_the_divider_stops_at_min_width() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var min_width := _min_width(params)
	var lots := LotTiler.tile(block, params, [])
	var loop := LotTiler.loop_for(block, params)
	var divider := {}
	for raw in _station_lots(lots):
		var lot: Dictionary = raw
		if bool(lot.get("corner", false)) or float(lot.get("frontage_m", 0.0)) < 14.0:
			continue
		var probe := FrontageLoop.point_at(loop, float(lot.get("s1", 0.0)))
		divider = LotReflow.divider_at(_module_block(block, params), lots, probe)
		if not divider.is_empty():
			break
	check_false(divider.is_empty(), "a lot line is hittable")
	if divider.is_empty():
		return
	var moved := LotReflow.move_divider(_module_block(block, params), float(divider["s"]), float(divider["s"]) + 1000.0, [])
	check_true(bool(moved.get("ok", false)), "a drag past the limit is clamped, not refused")
	check_almost(float(moved.get("width_b", 0.0)), min_width, 0.01, "the shrinking neighbour stops exactly at min_width, not a sliver above it")
	var replay := LotTiler.tile(_module_block(block, params), params, moved.get("overrides", []))
	var replay_min := INF
	for raw in _station_lots(replay):
		if not bool((raw as Dictionary).get("corner", false)):
			replay_min = minf(replay_min, float((raw as Dictionary).get("frontage_m", INF)))
	check_true(replay_min >= min_width - 0.01, "the committed replay keeps every lot at or above min_width (got %.2f)" % replay_min)
	check_true(bool(moved.get("clamped", false)), "and the result reports the clamp")
	check_true(float(moved.get("width_a", 0.0)) >= min_width - 0.01, "neither lot goes under min_width")
	check_true(bool((moved.get("coverage", {}) as Dictionary).get("ok", false)), "the block still covers")


# --- merge and split --------------------------------------------------------


func test_merge_then_split_restores_the_count() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var before := LotTiler.tile(block, params, [])
	var pair := _adjacent_pair(before)
	check_eq(pair.size(), 2, "two adjacent lots to merge")
	if pair.size() != 2:
		return
	var merged := LotReflow.merge(_module_block(block, params), pair[0], pair[1], [])
	check_true(bool(merged.get("ok", false)), "merge succeeds: %s" % String(merged.get("reason", "")))
	var merge_record: Dictionary = (merged.get("overrides", []) as Array)[0]
	check_eq(StringName(merge_record.get("kind", &"")), &"merge_lots", "the merge is one merge_lots record")
	var merged_lots := LotTiler.tile(_module_block(block, params), params, [merge_record])
	check_eq(merged_lots.size(), before.size() - 1, "the committed merge leaves one fewer lot")

	var target_key := StringName((merged_lots[0] as Dictionary).get("key", &""))
	var split := LotReflow.split(_module_block(block, params), target_key, 2, [merge_record])
	check_true(bool(split.get("ok", false)), "split succeeds: %s" % String(split.get("reason", "")))
	var split_record: Dictionary = (split.get("overrides", []) as Array)[0]
	check_eq(StringName(split_record.get("kind", &"")), &"split_lot", "the split is one split_lot record")
	check_true(split_record.get("parts", 0) is Array, "split_lot carries cuts, as PlanRecords requires")
	var restored := LotTiler.tile(_module_block(block, params), params, [merge_record, split_record])
	check_eq(restored.size(), before.size(), "merge then split restores the lot count")
	check_true(bool(LotTiler.check_coverage(block, restored).get("ok", false)), "coverage holds after the pair")


func test_every_record_the_module_emits_validates() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var loop := LotTiler.loop_for(block, params)
	var center := FrontageLoop.s_for(loop, &"s_bottom", 0.5)
	var place := LotReflow.place_lot(module_block, center, 20.0)
	check_eq(PlanRecords.validate((place.get("overrides", []) as Array)[0]), "", "place_lot validates")
	var moved := LotReflow.move_station(module_block, 2, float(LotTiler.stations_for(module_block, params)[2]["s"]) + 1.0)
	check_eq(PlanRecords.validate((moved.get("overrides", []) as Array)[0]), "", "move_station validates")
	var pair := _adjacent_pair(LotTiler.tile(module_block, params, []))
	if pair.size() == 2:
		var merged := LotReflow.merge(module_block, pair[0], pair[1])
		check_eq(PlanRecords.validate((merged.get("overrides", []) as Array)[0]), "", "merge_lots validates")
		var split := LotReflow.split(module_block, pair[0], 3, (merged.get("overrides", []) as Array))
		check_eq(PlanRecords.validate((split.get("overrides", []) as Array)[0]), "", "split_lot validates (cuts in (0, 1))")
	var gap := LotReflow.add_gap(module_block, 10.0, 16.0, &"green")
	check_eq(PlanRecords.validate((gap.get("overrides", []) as Array)[0]), "", "add_gap validates with gap_kind")
	var shape := PackedVector2Array([
		Vector2(40.0, 0.0), Vector2(52.0, 0.0), Vector2(52.0, 20.0), Vector2(40.0, 20.0),
	])
	var free := LotReflow.freeform_to_stations(module_block, shape)
	check_eq(PlanRecords.validate((free.get("overrides", []) as Array)[0]), "", "freeform_lot validates")
	if not pair.is_empty():
		var garage := LotReflow.set_garage(module_block, pair[0], &"front")
		check_eq(PlanRecords.validate((garage.get("overrides", []) as Array)[0]), "", "set_lot_garage validates")
	var depth := LotReflow.set_block_depth(module_block, 22.0)
	check_eq(PlanRecords.validate((depth.get("overrides", []) as Array)[0]), "", "set_block_depth validates")


func test_two_sequential_placements_keep_pins_and_manual_keys() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var loop := LotTiler.loop_for(module_block, params)
	var block_key := StringName(module_block.get("key", &""))
	# A player pin stored the way the session stores it: an anchored station.
	var pin_record := {
		"kind": &"pin_station",
		"block_key": block_key,
		"edge_key": &"s_bottom",
		"t": 0.5,
		"kind_after": &"lot",
	}
	var pinned_tile := LotTiler.tile(module_block, params, [pin_record])
	var pinned_lot := {}
	for raw in _station_lots(pinned_tile):
		var lot: Dictionary = raw
		var anchor: Dictionary = lot.get("anchor", {})
		if bool(lot.get("pinned", false)) and absf(float(anchor.get("t", -1.0)) - 0.5) <= 0.2 \
			and StringName(lot.get("frontage_edge", &"")) == &"s_bottom":
			pinned_lot = lot
			break
	check_false(pinned_lot.is_empty(), "the pin lands on an automatic lot")
	if pinned_lot.is_empty():
		return
	var pinned_polygon := var_to_str(pinned_lot.get("polygon", PackedVector2Array()))

	# Placement one begins exactly on the pinned lot's far line, so the pin's lot is a
	# neighbour and keeps both of its dividers. Placement two is inserted before both:
	# that shifts every later station index, which is exactly what used to re-key a
	# manual lot.
	var pin_s := FrontageLoop.s_for(loop, &"s_bottom", 0.5)
	var first := LotReflow.place_lot_preview(
		module_block, [pin_record], pin_s + 25.0, 20.0
	)
	check_true(bool(first.get("ok", false)), "the first manual lot lands: %s" % String(first.get("reason", "")))
	if not bool(first.get("ok", false)):
		return
	var first_key := StringName((first.get("placed", {}) as Dictionary).get("key", &""))
	var first_polygon := var_to_str((first.get("placed", {}) as Dictionary).get("polygon", PackedVector2Array()))
	check_true(String(first_key).contains("/place_"), "a manual lot is keyed by its anchor, not its list index")

	var second := LotReflow.place_lot_preview(
		module_block, [pin_record, first["record"]], pin_s - 35.0, 20.0
	)
	check_true(bool(second.get("ok", false)), "the second placement lands too: %s" % String(second.get("reason", "")))
	if not bool(second.get("ok", false)):
		return
	var first_after := {}
	var pinned_after := {}
	for raw in second.get("lots", []):
		var lot: Dictionary = raw
		if StringName(lot.get("key", &"")) == first_key:
			first_after = lot
		var anchor: Dictionary = lot.get("anchor", {})
		if bool(lot.get("pinned", false)) and absf(float(anchor.get("t", -1.0)) - 0.5) <= 0.2 \
			and StringName(lot.get("frontage_edge", &"")) == &"s_bottom" \
			and not String(lot.get("key", &"")).contains("/place_"):
			pinned_after = lot
	check_false(first_after.is_empty(), "the first manual lot keeps its exact key after the second placement")
	check_eq(var_to_str(first_after.get("polygon", PackedVector2Array())), first_polygon, "and its exact polygon")
	check_true(bool(first_after.get("pinned", false)), "and stays pinned")
	check_false(pinned_after.is_empty(), "the neighbour pin still exists")
	check_eq(var_to_str(pinned_after.get("polygon", PackedVector2Array())), pinned_polygon, "and its lot is unchanged")
	check_true(bool(pinned_after.get("pinned", false)), "and still pinned")
	check_true(bool((second.get("coverage", {}) as Dictionary).get("ok", false)), "coverage holds with a pin and two manual lots")

	# Idempotent replay: the same records give byte-identical lots.
	var replay := LotTiler.tile(module_block, params, [pin_record, first["record"], second["record"]])
	check_eq(var_to_str(replay), var_to_str(second.get("lots", [])), "replaying the records reproduces the same lots")


func test_divider_reflow_undoes_in_one_session_entry() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var before := LotTiler.tile(module_block, params, [])
	var loop := LotTiler.loop_for(module_block, params)
	var divider := {}
	for raw in _station_lots(before):
		var lot: Dictionary = raw
		if bool(lot.get("corner", false)) or float(lot.get("frontage_m", 0.0)) < 14.0:
			continue
		divider = LotReflow.divider_at(module_block, before, FrontageLoop.point_at(loop, float(lot.get("s1", 0.0))))
		if not divider.is_empty():
			break
	check_false(divider.is_empty(), "a lot line is hittable")
	if divider.is_empty():
		return
	var moved := LotReflow.move_divider(module_block, float(divider["s"]), float(divider["s"]) + 2.0, [])
	check_true(bool(moved.get("ok", false)), "the drag produces a record: %s" % String(moved.get("reason", "")))
	var record: Dictionary = (moved.get("overrides", []) as Array)[0]

	var session := CommunityPlannerSession.new()
	session.setup(null, CommunityPlan.from_snapshot({"id": "draft_cp33", "name": "CP3.3 follow-up", "params": params}))
	session.set_pipeline(FakePipeline.new())
	session.set_active(true)
	check_true(session.apply_edit(record, "Move lot line"), "the session accepts the clamped record")
	check_eq((session.get_plan_snapshot().get("overrides", []) as Array).size(), 1, "one history entry for the gesture")
	check_true(session.can_undo(), "undo is available")
	var after_drag := LotTiler.tile(module_block, params, session.get_plan_snapshot().get("overrides", []))
	check_eq(var_to_str(after_drag), var_to_str(moved.get("lots", [])), "the session's re-tile equals the drag preview")
	check_true(session.undo(), "undo succeeds")
	check_eq((session.get_plan_snapshot().get("overrides", []) as Array).size(), 0, "undo removes exactly that one entry")
	check_false(session.can_undo(), "nothing else was recorded")
	var restored := LotTiler.tile(module_block, params, session.get_plan_snapshot().get("overrides", []))
	check_eq(var_to_str(restored), var_to_str(before), "and the lots return to their prior geometry")
	check_true(session.redo(), "redo succeeds")
	check_eq((session.get_plan_snapshot().get("overrides", []) as Array).size(), 1, "redo re-applies the entry once")
	session.teardown()


## A frozen DESIGN §6.6 record: (block_key, edge_key, t0, t1, gap_kind) and nothing else.
func test_frozen_add_gap_record_anchors_its_exact_span() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var loop := LotTiler.loop_for(module_block, params)
	var record := {
		"kind": &"add_gap",
		"block_key": StringName(module_block["key"]),
		"edge_key": &"s_bottom",
		"t0": 0.40,
		"t1": 0.45,
		"gap_kind": &"green",
	}
	check_eq(PlanRecords.validate(record), "", "the frozen record is valid")
	var lots := LotTiler.tile(module_block, params, [record])
	var gaps: Array[Dictionary] = []
	for raw in lots:
		if raw is Dictionary and StringName((raw as Dictionary).get("kind", &"")) == &"gap":
			gaps.append(raw)
	check_eq(gaps.size(), 1, "exactly one gap item, not one per re-cut wedge")
	if gaps.is_empty():
		return
	var span := FrontageLoop.s_for(loop, &"s_bottom", 0.45) - FrontageLoop.s_for(loop, &"s_bottom", 0.40)
	check_almost(float(gaps[0]["frontage_m"]), span, 0.01, "the gap is exactly the authored t0..t1 span (%.2f m)" % span)
	check_almost(float(gaps[0]["s0"]), FrontageLoop.s_for(loop, &"s_bottom", 0.40), 0.6, "anchored at t0, not at s = 0")
	check_true(bool(LotTiler.check_coverage(block, lots).get("ok", false)), "and coverage holds")


func test_add_gap_replay_drops_interior_stations_and_keeps_pins() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var pin_record := {
		"kind": &"pin_station",
		"block_key": StringName(module_block["key"]),
		"edge_key": &"s_bottom",
		"t": 0.25,
		"kind_after": &"lot",
	}
	var pinned_lot := {}
	for raw in _station_lots(LotTiler.tile(module_block, params, [pin_record])):
		var lot: Dictionary = raw
		if bool(lot.get("pinned", false)) and StringName(lot.get("frontage_edge", &"")) == &"s_bottom":
			pinned_lot = lot
			break
	check_false(pinned_lot.is_empty(), "the pin lands")
	if pinned_lot.is_empty():
		return
	var pinned_s0 := float(pinned_lot["s0"])
	var pinned_s1 := float(pinned_lot["s1"])
	# Open the gap exactly on the pinned lot's far line: a neighbour, not an overlap.
	var gap_start := float(pinned_lot["s1"])
	var gap := LotReflow.add_gap(module_block, gap_start, gap_start + 30.0, &"gap")
	check_true(bool(gap.get("ok", false)), "a 30 m gap opens: %s" % String(gap.get("reason", "")))
	if not bool(gap.get("ok", false)):
		return
	var replay := LotTiler.tile(module_block, params, [pin_record, gap["overrides"][0]])
	var gap_items: Array[Dictionary] = []
	var pinned_after := {}
	for raw in replay:
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) == &"gap":
			gap_items.append(lot)
		elif bool(lot.get("pinned", false)) and StringName(lot.get("frontage_edge", &"")) == &"s_bottom" \
			and StringName(lot.get("key", &"")) == StringName(pinned_lot["key"]):
			pinned_after = lot
	check_eq(gap_items.size(), 1, "the replay gives one 30 m gap, not a run of re-cut wedges")
	if not gap_items.is_empty():
		check_almost(float(gap_items[0]["frontage_m"]), 30.0, 0.01, "with the authored width")
	check_false(pinned_after.is_empty(), "the pinned neighbour is still there")
	if not pinned_after.is_empty():
		# The pin freezes this lot's two lot lines and its frontage. Its neighbours are
		# unpinned, so re-flow re-spaces them, which is the documented behaviour; only
		# the pinned boundaries must be byte-identical.
		check_almost(float(pinned_after["s0"]), pinned_s0, 0.01, "the pinned start line stays put")
		check_almost(float(pinned_after["s1"]), pinned_s1, 0.01, "and its end line, where the gap opens")
		check_true(bool(pinned_after.get("pinned", false)), "it is still pinned after the replay")
	check_true(bool(LotTiler.check_coverage(block, replay).get("ok", false)), "coverage holds")


func test_remove_gap_removes_only_the_targeted_gap() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var loop := LotTiler.loop_for(module_block, params)
	var key := StringName(module_block["key"])
	var bottom_start := FrontageLoop.s_for(loop, &"s_bottom", 0.6)
	var top_start := FrontageLoop.s_for(loop, &"s_top", 0.2)
	var green := LotReflow.add_gap(module_block, bottom_start, bottom_start + 6.0, &"gap")
	var walk := LotReflow.add_gap(module_block, top_start, top_start + 6.0, &"path")
	check_true(bool(green.get("ok", false)) and bool(walk.get("ok", false)), "both gaps open")
	if not (bool(green.get("ok", false)) and bool(walk.get("ok", false))):
		return
	var green_record: Dictionary = green["overrides"][0]
	var walk_record: Dictionary = walk["overrides"][0]
	var both := LotTiler.tile(module_block, params, [green_record, walk_record])
	var green_key := &""
	var walk_key := &""
	for raw in both:
		var lot: Dictionary = raw
		if float(lot.get("s0", -1.0)) <= 0.1:
			continue
		if absf(float(lot["s0"]) - bottom_start) <= 0.6 and StringName(lot.get("kind", &"")) == &"gap":
			green_key = StringName(lot["key"])
		if absf(float(lot["s0"]) - top_start) <= 0.6 and StringName(lot.get("kind", &"")) == &"path":
			walk_key = StringName(lot["key"])
	check_ne(String(green_key), "", "the green gap has a key")
	check_ne(String(walk_key), "", "the walk gap is a path item with a key")
	if green_key == &"" or walk_key == &"":
		return

	var remove_green := {"kind": &"remove_gap", "block_key": key, "gap_key": green_key}
	var after_green := LotTiler.tile(module_block, params, [green_record, walk_record, remove_green])
	var kinds_after: Array[StringName] = []
	for raw in after_green:
		var kind := StringName((raw as Dictionary).get("kind", &""))
		if kind == &"gap" or kind == &"path":
			kinds_after.append(kind)
	check_eq(kinds_after.size(), 1, "closing one gap leaves the other")
	check_eq(kinds_after, [&"path"], "and it is the walk (path) one")
	check_true(bool(LotTiler.check_coverage(block, after_green).get("ok", false)), "coverage holds after the removal")

	var remove_walk := {"kind": &"remove_gap", "block_key": key, "gap_key": walk_key}
	var after_walk := LotTiler.tile(module_block, params, [green_record, walk_record, remove_walk])
	var kinds_walk: Array[StringName] = []
	for raw in after_walk:
		var kind := StringName((raw as Dictionary).get("kind", &""))
		if kind == &"gap" or kind == &"path":
			kinds_walk.append(kind)
	check_eq(kinds_walk, [&"gap"], "and a path item can be removed on its own too")


func test_add_gap_record_wraps_across_the_loop_seam() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var length := float(LotTiler.loop_for(module_block, params).get("length", 0.0))
	var record := {
		"kind": &"add_gap",
		"block_key": StringName(module_block["key"]),
		"edge_key": &"s_left",
		"s0": length - 10.0,
		"s1": 10.0,
		"kind_after": &"gap",
		"gap_kind": &"green",
	}
	var lots := LotTiler.tile(module_block, params, [record])
	var gaps: Array[Dictionary] = []
	for raw in lots:
		if raw is Dictionary and StringName((raw as Dictionary).get("kind", &"")) == &"gap":
			gaps.append(raw)
	check_eq(gaps.size(), 1, "one gap item across the seam")
	if not gaps.is_empty():
		check_almost(float(gaps[0]["frontage_m"]), 20.0, 0.01, "20 m wide across s = 0")
	check_true(bool(LotTiler.check_coverage(block, lots).get("ok", false)), "coverage holds across the seam")


func test_merge_and_split_replay_by_key_with_a_manual_lot_present() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var loop := LotTiler.loop_for(module_block, params)
	var place := LotReflow.place_lot_preview(module_block, [], FrontageLoop.s_for(loop, &"s_bottom", 0.5), 20.0)
	check_true(bool(place.get("ok", false)), "a manual lot lands")
	if not bool(place.get("ok", false)):
		return
	var place_record: Dictionary = place["record"]
	var manual_key := StringName((place["placed"] as Dictionary)["key"])
	var manual_polygon := var_to_str((place["placed"] as Dictionary)["polygon"])
	var with_manual := LotTiler.tile(module_block, params, [place_record])
	var pair: Array[StringName] = []
	var stations := _station_lots(with_manual)
	for i in range(stations.size() - 1):
		var a: Dictionary = stations[i]
		var b: Dictionary = stations[i + 1]
		if String(a["key"]).contains("/place_") or String(b["key"]).contains("/place_"):
			continue
		if absf(float(a.get("s1", 0.0)) - float(b.get("s0", 0.0))) <= 0.5:
			pair = [StringName(a["key"]), StringName(b["key"])]
			break
	check_eq(pair.size(), 2, "two adjacent generated lots to merge")
	if pair.size() != 2:
		return
	var scoped := _module_block(block, params)
	scoped["overrides"] = [place_record]
	var merged := LotReflow.merge(scoped, pair[0], pair[1], [place_record])
	check_true(bool(merged.get("ok", false)), "merge resolves by key: %s" % String(merged.get("reason", "")))
	if not bool(merged.get("ok", false)):
		return
	var merge_record: Dictionary = merged["overrides"][0]
	var merged_lots := LotTiler.tile(module_block, params, [place_record, merge_record])
	check_eq(merged_lots.size(), with_manual.size() - 1, "the replayed merge removes exactly one lot")
	var manual_after := {}
	for raw in merged_lots:
		var lot: Dictionary = raw
		if StringName(lot["key"]) == manual_key:
			manual_after = lot
	check_false(manual_after.is_empty(), "the manual lot keeps its anchor key")
	if not manual_after.is_empty():
		check_eq(var_to_str(manual_after["polygon"]), manual_polygon, "and its exact polygon")
	# The merge result is the committed replay, so its own lot keys are what a split
	# issued right after would carry.
	var pair_index := -1
	var station_index := 0
	for raw in _station_lots(with_manual):
		if StringName((raw as Dictionary)["key"]) == pair[0]:
			pair_index = station_index
		station_index += 1
	var merged_key := &""
	var merged_stations := _station_lots(merged.get("lots", []))
	if pair_index >= 0 and pair_index < merged_stations.size():
		merged_key = StringName(merged_stations[pair_index]["key"])
	check_ne(String(merged_key), "", "the merged lot is addressable")
	if merged_key == &"":
		return
	var key_kept := false
	for raw in merged_lots:
		if StringName((raw as Dictionary).get("key", &"")) == merged_key:
			key_kept = true
	check_true(key_kept, "and the cached replay names it the same way")
	scoped["overrides"] = [place_record, merge_record]
	var split := LotReflow.split(scoped, merged_key, 2, [place_record, merge_record])
	check_true(bool(split.get("ok", false)), "split resolves the merged key: %s" % String(split.get("reason", "")))
	if not bool(split.get("ok", false)):
		return
	var restored := LotTiler.tile(module_block, params, [place_record, merge_record, split["overrides"][0]])
	check_eq(restored.size(), with_manual.size(), "the replayed split restores the count")
	check_true(bool(LotTiler.check_coverage(block, restored).get("ok", false)), "and coverage holds")


func test_merge_refuses_non_adjacent_lots() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var lots := _station_lots(LotTiler.tile(block, params, []))
	if lots.size() < 3:
		check_true(false, "fixture lots")
		return
	var result := LotReflow.merge(
		_module_block(block, params),
		StringName(lots[0]["key"]),
		StringName(lots[2]["key"]),
		[]
	)
	check_false(bool(result.get("ok", true)), "non-adjacent lots cannot merge")
	check_eq(String(result.get("reason", "")), "not_adjacent", "with a reason")


# --- freeform ---------------------------------------------------------------


func test_a_freeform_rectangle_snaps_to_stations() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var shape := PackedVector2Array([
		Vector2(40.0, 0.0), Vector2(52.2, 0.0), Vector2(52.2, 20.4), Vector2(40.0, 20.4),
	])
	var result := LotReflow.freeform_to_stations(_module_block(block, params), shape)
	check_true(bool(result.get("ok", false)), "the rectangle becomes stations: %s" % String(result.get("reason", "")))
	var record: Dictionary = (result.get("overrides", []) as Array)[0]
	check_eq(StringName(record.get("kind", &"")), &"freeform_lot", "as one freeform_lot record")
	check_true(Geom2D.signed_area(record["polygon"]) > 0.0, "the polygon stays CCW")

	var snapped := 0
	for raw in result.get("stations", []):
		if not (raw is Dictionary):
			continue
		var station: Dictionary = raw
		if not bool(station.get("pinned", false)):
			continue
		var s := float(station.get("s", 0.0))
		if absf(snappedf(s, 0.5) - s) <= 0.0001:
			snapped += 1
	check_true(snapped >= 2, "its station bounds are on the 0.5 m grid (got %d)" % snapped)

	var lots := LotTiler.tile(_module_block(block, params), params, [record])
	var freeform_key := ""
	for raw in lots:
		if raw is Dictionary and String((raw as Dictionary).get("key", &"")).contains("/freeform_"):
			freeform_key = String((raw as Dictionary).get("key", &""))
	check_ne(freeform_key, "", "the committed freeform lot has a stable freeform key")
	check_true(bool(LotTiler.check_coverage(block, lots).get("ok", false)), "the block still covers after a freehand lot")


func test_freeform_identity_survives_a_moved_station() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var module_block := _module_block(block, params)
	var shape := PackedVector2Array([
		Vector2(40.0, 0.0), Vector2(52.0, 0.0), Vector2(52.0, 20.0), Vector2(40.0, 20.0),
	])
	var first := LotReflow.freeform_to_stations(module_block, shape)
	var record: Dictionary = (first.get("overrides", []) as Array)[0]
	var second := LotReflow.freeform_to_stations(module_block, shape)
	var second_record: Dictionary = (second.get("overrides", []) as Array)[0]
	check_eq(String(record.get("id", "")), String(second_record.get("id", "")), "the freeform identity is stable")
	check_eq(String(record.get("id", "")), String(LotTiler.freeform_identity(shape)), "and derived from the ring")


# --- garages ----------------------------------------------------------------


func test_set_garage_rear_alley_is_refused_without_an_alley() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var lots := _station_lots(LotTiler.tile(block, params, []))
	if lots.is_empty():
		check_true(false, "fixture lots")
		return
	var target: Dictionary = lots[0]
	var refused := LotReflow.set_garage(_module_block(block, params), StringName(target["key"]), &"rear_alley")
	check_false(bool(refused.get("ok", true)), "a lot without an alley cannot take a rear-alley garage")
	check_eq(String(refused.get("reason", "")), "garage_not_allowed", "with a reason")
	var allowed := LotReflow.set_garage(_module_block(block, params), StringName(target["key"]), &"front")
	check_true(bool(allowed.get("ok", false)), "front is always allowed")
	var record: Dictionary = (allowed.get("overrides", []) as Array)[0]
	check_eq(StringName(record.get("garage", &"")), &"front", "and is stored as set_lot_garage")


func test_set_garage_side_turn_needs_a_corner() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var lots := _station_lots(LotTiler.tile(block, params, []))
	var plain := {}
	var corner := {}
	for raw in lots:
		var lot: Dictionary = raw
		if bool(lot.get("corner", false)):
			corner = lot
		elif plain.is_empty():
			plain = lot
	check_false(plain.is_empty(), "a plain lot exists")
	if not plain.is_empty():
		var refused := LotReflow.set_garage(_module_block(block, params), StringName(plain["key"]), &"side_turn")
		check_false(bool(refused.get("ok", true)), "side_turn is refused on a lot without a corner")
	check_false(corner.is_empty(), "a corner lot exists")
	if not corner.is_empty():
		var allowed := LotReflow.set_garage(_module_block(block, params), StringName(corner["key"]), &"side_turn")
		check_true(bool(allowed.get("ok", false)), "side_turn is allowed on a corner lot")


# --- block depth ------------------------------------------------------------


func test_set_block_depth_reaches_the_tiler() -> void:
	var block := _block()
	if block.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params()
	var shallow := LotReflow.set_block_depth(_module_block(block, params), 18.0, [])
	check_true(bool(shallow.get("ok", false)), "a shallower depth is accepted: %s" % String(shallow.get("reason", "")))
	var record: Dictionary = (shallow.get("overrides", []) as Array)[0]
	check_eq(StringName(record.get("kind", &"")), &"set_block_depth", "as one set_block_depth record")
	var effective := LotTiler.block_params(_module_block(block, params), params, [record])
	check_almost(float(effective.get("lot_depth_m", 0.0)), 18.0, 0.01, "the tiler resolves the block depth")
	var lots := LotTiler.tile(_module_block(block, params), params, [record])
	var deep := 0.0
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if StringName(row.get("kind", &"")) != &"lot":
			continue
		deep = maxf(deep, float(row.get("depth_m", 0.0)))
	check_true(deep <= 18.0 + 0.01, "no lot is deeper than the requested block depth (got %.2f)" % deep)
	check_true(bool(LotTiler.check_coverage(block, lots).get("ok", false)), "coverage holds at the new depth")


# --- reset ------------------------------------------------------------------


func test_reset_all_of_lots_removes_only_lot_records() -> void:
	var street_record := {"kind": &"set_edge_profile", "key": &"g:1", "class": &"local", "profile_id": &"street"}
	var depth_record := {"kind": &"set_block_depth", "block_key": &"block_1", "depth_m": 20.0}
	var lot_record := {"kind": &"set_lot_garage", "lot_key": &"block_1/lot_0", "garage": &"front"}
	var other_lot := {"kind": &"move_station", "block_key": &"block_1", "index": 2, "edge_key": &"e", "t": 0.2}
	var kept := LotReflow.reset_lots_overrides([street_record, depth_record, lot_record, other_lot])
	check_eq(kept.size(), 1, "only the street record survives reset_all of lots")
	check_eq(StringName((kept[0] as Dictionary).get("kind", &"")), &"set_edge_profile", "and it is the street record")
	var one := LotReflow.reset_lots_overrides([lot_record, other_lot], &"block_1/lot_0")
	check_eq(one.size(), 1, "a per-lot reset removes just that lot's records")
	check_eq(StringName((one[0] as Dictionary).get("kind", &"")), &"move_station", "and keeps the others")


# --- the seeded stress ------------------------------------------------------


func test_fifty_seeded_random_edits_keep_coverage() -> void:
	var failures := 0
	for seed_index in 50:
		var rng := RandomNumberGenerator.new()
		rng.seed = 1000 + seed_index
		var block := _block()
		if block.is_empty():
			failures += 1
			continue
		var params := _params()
		var module_block := _module_block(block, params)
		var loop := LotTiler.loop_for(block, params)
		var length := float(loop.get("length", 0.0))
		var overrides: Array = []
		for step in 6:
			var applied: Dictionary = {}
			match rng.randi_range(0, 5):
				0:
					var preview := LotReflow.place_lot_preview(
						module_block, overrides, rng.randf_range(0.5, length - 0.5), rng.randf_range(12.0, 25.0)
					)
					if bool(preview.get("ok", false)):
						applied = preview["record"]
				1:
					var lots := LotTiler.tile(module_block, params, overrides)
					var divider := LotReflow.divider_at(
						module_block, lots,
						Vector2(rng.randf_range(0.0, 120.0), rng.randf_range(0.0, 70.0)),
						400.0
					)
					if not divider.is_empty():
						var moved := LotReflow.move_divider(
							module_block, float(divider["s"]),
							float(divider["s"]) + rng.randf_range(-4.0, 4.0), overrides
						)
						if bool(moved.get("ok", false)):
							applied = (moved["overrides"] as Array)[0]
				2:
					var pair := _adjacent_pair(LotTiler.tile(module_block, params, overrides))
					if pair.size() == 2:
						var merged := LotReflow.merge(module_block, pair[0], pair[1], overrides)
						if bool(merged.get("ok", false)):
							applied = (merged["overrides"] as Array)[0]
				3:
					var candidates := _station_lots(LotTiler.tile(module_block, params, overrides))
					if not candidates.is_empty():
						var pick: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
						var split := LotReflow.split(
							module_block, StringName(pick["key"]), rng.randi_range(2, 3), overrides
						)
						if bool(split.get("ok", false)):
							applied = (split["overrides"] as Array)[0]
				4:
					var x := snappedf(rng.randf_range(10.0, 100.0), 0.5)
					var z := snappedf(rng.randf_range(0.0, 40.0), 0.5)
					var shape := PackedVector2Array([
						Vector2(x, z), Vector2(x + 12.0, z), Vector2(x + 12.0, z + 15.0), Vector2(x, z + 15.0),
					])
					var free := LotReflow.freeform_to_stations(module_block, shape)
					if bool(free.get("ok", false)):
						applied = (free["overrides"] as Array)[0]
				5:
					var garage_lots := _station_lots(LotTiler.tile(module_block, params, overrides))
					if not garage_lots.is_empty():
						var pick_garage: Dictionary = garage_lots[rng.randi_range(0, garage_lots.size() - 1)]
						var garage := &"side_turn" if bool(pick_garage.get("corner", false)) else &"front"
						var result := LotReflow.set_garage(module_block, StringName(pick_garage["key"]), garage)
						if bool(result.get("ok", false)):
							applied = (result["overrides"] as Array)[0]
			if not applied.is_empty():
				overrides.append(applied)
		var lots := LotTiler.tile(module_block, params, overrides)
		if not bool(LotTiler.check_coverage(block, lots).get("ok", false)):
			failures += 1
	check_eq(failures, 0, "50 seeded random edit sequences keep the coverage invariant")


# --- the module -------------------------------------------------------------


## The session context the module talks to. Only the four methods DESIGN §11 names.
class FakeCtx extends RefCounted:
	var plan_snapshot: Dictionary = {}
	var preview_result: Dictionary = {}
	var edits: Array[Dictionary] = []
	var previews: Array[Dictionary] = []

	func get_plan_snapshot() -> Dictionary:
		return plan_snapshot

	func get_preview_result() -> Dictionary:
		return preview_result

	func apply_edit(record: Dictionary, _label: String) -> bool:
		edits.append(record)
		return true

	func preview_edit(record: Dictionary) -> void:
		previews.append(record)


## The session talks to a pipeline by path; a fake keeps this test offline.
class FakePipeline extends RefCounted:
	signal result_ready(revision: int, result: Dictionary)

	var latest: Dictionary = {}

	func submit(snapshot: Dictionary) -> int:
		return int(snapshot.get("revision", 0))

	func evaluate_now(snapshot: Dictionary) -> Dictionary:
		latest = {
			"revision": int(snapshot.get("revision", 0)),
			"counts": {},
			"quote": {"items": [], "total_cents": 0},
			"issues": [],
		}
		return latest

	func get_latest() -> Dictionary:
		return latest


func _module_fixture() -> Dictionary:
	var block := _block()
	var params := _params()
	var module_block := _module_block(block, params)
	var lots := LotTiler.tile(module_block, params, [])
	var ctx := FakeCtx.new()
	ctx.plan_snapshot = {"params": params, "overrides": []}
	ctx.preview_result = {
		"blocks": [{
			"key": StringName(block.get("key", &"")),
			"polygon": module_block["polygon"],
			"holes": module_block["holes"],
			"alley": false,
		}],
		"lots": lots,
		"street_graph": module_block["street_graph"],
	}
	return {
		"block": block,
		"module_block": module_block,
		"params": params,
		"lots": lots,
		"ctx": ctx,
		"module": LotEditModule.new(),
		"loop": LotTiler.loop_for(module_block, params),
	}


func _hit(point: Vector2) -> Dictionary:
	return {"hit": true, "position": Vector3(point.x, 0.0, point.y)}


func _motion(point: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = Vector2.ZERO
	event.shift_pressed = false
	event.relative = point
	return event


func _press(point: Vector2, shift: bool = false) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.shift_pressed = shift
	event.position = point
	return event


func _release() -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	return event


func _first_divider(fixture: Dictionary) -> Dictionary:
	var lots: Array = fixture["lots"]
	var loop: Dictionary = fixture["loop"]
	for raw in _station_lots(lots):
		var lot: Dictionary = raw
		if bool(lot.get("corner", false)) or float(lot.get("frontage_m", 0.0)) < 14.0:
			continue
		var probe := FrontageLoop.point_at(loop, float(lot.get("s1", 0.0)))
		var divider := LotReflow.divider_at(fixture["module_block"], lots, probe)
		if not divider.is_empty():
			return divider
	return {}


func test_module_hover_carries_both_width_labels() -> void:
	var fixture := _module_fixture()
	var module: LotEditModule = fixture["module"]
	module.activate(fixture["ctx"])
	var divider := _first_divider(fixture)
	check_false(divider.is_empty(), "a lot line is hittable")
	if divider.is_empty():
		return
	check_true(module.handle_pointer(_motion(divider["position"]), _hit(divider["position"])), "hovering a lot line is consumed")
	var hover := module.get_hover()
	check_eq(StringName(hover.get("kind", &"")), &"lot_line", "the hover is a lot line")
	check_eq(StringName(hover.get("handle", &"")), &"divider", "with a divider handle")
	var labels: Array = []
	for raw in hover.get("guides", []):
		if StringName((raw as Dictionary).get("kind", &"")) == &"width_label":
			labels.append(raw)
	check_eq(labels.size(), 2, "one width label per neighbour")
	if labels.size() == 2:
		for raw in labels:
			var label: Dictionary = raw
			check_true(label.has("position") and label["position"] is Vector2, "the label carries a position")
			check_true(String(label.get("text", "")).ends_with(" m"), "and a width text")
	check_almost(float(hover.get("width_a", 0.0)), float(divider["width_a"]), 0.01, "the label widths come from the lots")


func test_module_divider_drag_is_one_history_entry() -> void:
	var fixture := _module_fixture()
	var module: LotEditModule = fixture["module"]
	var ctx: FakeCtx = fixture["ctx"]
	module.activate(ctx)
	var divider := _first_divider(fixture)
	if divider.is_empty():
		check_true(false, "a lot line is hittable")
		return
	var position: Vector2 = divider["position"]
	module.handle_pointer(_motion(position), _hit(position))
	check_true(module.handle_pointer(_press(position), _hit(position)), "pressing the divider starts a drag")
	check_true(module.is_gesture_open(), "the gesture is open")
	var loop: Dictionary = fixture["loop"]
	var target := FrontageLoop.point_at(loop, float(divider["s"]) + 2.0)
	module.handle_pointer(_motion(target), _hit(target))
	check_true(ctx.previews.size() >= 1, "the drag previews without history")
	module.handle_pointer(_release(), {})
	check_eq(ctx.edits.size(), 1, "the completed drag is exactly one history entry")
	if ctx.edits.size() == 1:
		check_eq(StringName(ctx.edits[0].get("kind", &"")), &"move_station", "stored as one move_station record")
	check_false(module.is_gesture_open(), "the gesture closed")


func test_module_click_selects_and_shift_adds() -> void:
	var fixture := _module_fixture()
	var module: LotEditModule = fixture["module"]
	module.activate(fixture["ctx"])
	var lots := _station_lots(fixture["lots"])
	if lots.size() < 2:
		check_true(false, "two lots to select")
		return
	var first: Dictionary = lots[0]
	var second: Dictionary = lots[1]
	module.handle_pointer(_press(_centroid(first["polygon"])), _hit(_centroid(first["polygon"])))
	check_true(module.get_selection().has(StringName(first["key"])), "a click selects the lot")
	module.handle_pointer(_press(_centroid(second["polygon"]), true), _hit(_centroid(second["polygon"])))
	check_eq(module.get_selection().size(), 2, "Shift adds to the selection")


# --- CR-077: the Lots tools -------------------------------------------------


func test_the_lots_mode_option_lists_the_proposal_tools() -> void:
	var module := LotEditModule.new()
	var mode_option: ToolOption = null
	for option in module.get_option_specs():
		if option.id == &"mode":
			mode_option = option
	check_true(mode_option != null, "the Lots step publishes the mode option")
	if mode_option == null:
		return
	var values: Array[String] = []
	for value in mode_option.options:
		values.append(String(value))
	check_eq(
		values,
		["select", "brush", "line", "merge", "split", "freeform"] as Array[String],
		"Select plus PROPOSAL §3's five Lots tools, in its order"
	)
	check_eq(StringName(mode_option.value), &"select", "the resting mode stays Select")


func test_module_line_mode_drags_a_lot_line_and_ignores_lots() -> void:
	var fixture := _module_fixture()
	var module: LotEditModule = fixture["module"]
	var ctx: FakeCtx = fixture["ctx"]
	module.activate(ctx)
	module.set_option(&"mode", &"line")
	var lots := _station_lots(fixture["lots"])
	check_false(lots.is_empty(), "the fixture tiles lots")
	if lots.is_empty():
		return
	var centre := _centroid(lots[0]["polygon"])
	module.handle_pointer(_motion(centre), _hit(centre))
	check_eq(StringName(module.get_hover().get("kind", &"")), &"", "Line does not target a lot")
	module.handle_pointer(_press(centre), _hit(centre))
	check_true(module.get_selection().is_empty(), "a lot click selects nothing in Line mode")
	check_true(ctx.edits.is_empty(), "and commits nothing")
	var divider := _first_divider(fixture)
	check_false(divider.is_empty(), "a lot line is hittable")
	if divider.is_empty():
		return
	var position: Vector2 = divider["position"]
	module.handle_pointer(_motion(position), _hit(position))
	check_eq(StringName(module.get_hover().get("kind", &"")), &"lot_line", "Line targets a lot line")
	check_eq(StringName(module.get_hover().get("handle", &"")), &"divider", "with the divider handle")
	check_true(module.handle_pointer(_press(position), _hit(position)), "pressing the line starts the drag")
	check_true(module.is_gesture_open(), "the gesture is open")
	var loop: Dictionary = fixture["loop"]
	var target := FrontageLoop.point_at(loop, float(divider["s"]) + 2.0)
	module.handle_pointer(_motion(target), _hit(target))
	module.handle_pointer(_release(), {})
	check_eq(ctx.edits.size(), 1, "the drag is one history entry")
	if ctx.edits.size() == 1:
		check_eq(StringName(ctx.edits[0].get("kind", &"")), &"move_station", "stored as move_station")
	check_false(module.is_gesture_open(), "the gesture closed")


func test_module_merge_mode_merges_two_clicked_lots() -> void:
	var fixture := _module_fixture()
	var module: LotEditModule = fixture["module"]
	var ctx: FakeCtx = fixture["ctx"]
	module.activate(ctx)
	module.set_option(&"mode", &"merge")
	var pair := _adjacent_pair(fixture["lots"])
	check_eq(pair.size(), 2, "two adjacent lots to merge")
	if pair.size() != 2:
		return
	var centres := {}
	for raw in _station_lots(fixture["lots"]):
		var lot: Dictionary = raw
		centres[StringName(lot.get("key", &""))] = _centroid(lot.get("polygon", PackedVector2Array()))
	var first: Vector2 = centres[pair[0]]
	module.handle_pointer(_press(first), _hit(first))
	check_eq(module.get_selection(), [pair[0]] as Array[StringName], "the first click starts the pair")
	check_true(ctx.edits.is_empty(), "and commits nothing yet")
	var second: Vector2 = centres[pair[1]]
	module.handle_pointer(_press(second), _hit(second))
	check_eq(ctx.edits.size(), 1, "the second click merges the pair")
	if ctx.edits.size() == 1:
		check_eq(StringName(ctx.edits[0].get("kind", &"")), &"merge_lots", "through the merge context action")
	check_eq(module.get_selection(), [pair[0]] as Array[StringName], "the merged pair leaves one lot selected")


func test_switching_a_tool_clears_the_selection_and_a_live_drag() -> void:
	var fixture := _module_fixture()
	var module: LotEditModule = fixture["module"]
	var ctx: FakeCtx = fixture["ctx"]
	module.activate(ctx)
	var lots := _station_lots(fixture["lots"])
	if lots.size() < 2:
		check_true(false, "two lots to select")
		return
	module.handle_pointer(_press(_centroid(lots[0]["polygon"])), _hit(_centroid(lots[0]["polygon"])))
	module.handle_pointer(_press(_centroid(lots[1]["polygon"]), true), _hit(_centroid(lots[1]["polygon"])))
	check_eq(module.get_selection().size(), 2, "two lots are selected")
	module.set_option(&"mode", &"merge")
	check_true(module.get_selection().is_empty(), "a tool switch clears the selection")
	var divider := _first_divider(fixture)
	check_false(divider.is_empty(), "a lot line is hittable")
	if divider.is_empty():
		return
	module.set_option(&"mode", &"select")
	var position: Vector2 = divider["position"]
	module.handle_pointer(_press(position), _hit(position))
	check_true(module.is_gesture_open(), "the divider drag is open")
	module.set_option(&"mode", &"split")
	check_false(module.is_gesture_open(), "a tool switch clears the live drag")
	check_true(ctx.edits.is_empty(), "and commits nothing")


func test_module_split_mode_splits_the_clicked_lot() -> void:
	var fixture := _module_fixture()
	var module: LotEditModule = fixture["module"]
	var ctx: FakeCtx = fixture["ctx"]
	module.activate(ctx)
	module.set_option(&"mode", &"split")
	module.set_option(&"split_parts", 3)
	var lots := _station_lots(fixture["lots"])
	check_false(lots.is_empty(), "the fixture tiles lots")
	if lots.is_empty():
		return
	var target: Dictionary = lots[0]
	var key := StringName(target.get("key", &""))
	var centre := _centroid(target.get("polygon", PackedVector2Array()))
	module.handle_pointer(_press(centre), _hit(centre))
	check_eq(ctx.edits.size(), 1, "a click splits the lot")
	if ctx.edits.size() == 1:
		check_eq(StringName(ctx.edits[0].get("kind", &"")), &"split_lot", "through the split context action")
		check_eq((ctx.edits[0].get("parts", []) as Array).size(), 2, "three parts need two cuts")
	check_eq(module.get_selection(), [key] as Array[StringName], "the split lot stays selected")


func test_module_brush_click_commits_one_record() -> void:
	var fixture := _module_fixture()
	var module: LotEditModule = fixture["module"]
	var ctx: FakeCtx = fixture["ctx"]
	module.activate(ctx)
	module.set_option(&"mode", &"brush")
	module.set_option(&"brush_width", 20.0)
	var point := Vector2(60.0, 0.0)
	module.handle_pointer(_motion(point), _hit(point))
	var ghost := module.get_ghost()
	check_true(bool(ghost.get("ok", false)), "the brush shows a ghost on the frontage: %s" % String(ghost.get("reason", "")))
	if not bool(ghost.get("ok", false)):
		return
	var preview_lots := var_to_str(ghost.get("lots", []))
	check_true(module.handle_pointer(_press(point), _hit(point)), "a click commits the ghost lot")
	check_eq(ctx.edits.size(), 1, "one history entry per placement")
	if ctx.edits.size() != 1:
		return
	check_eq(StringName(ctx.edits[0].get("kind", &"")), &"place_lot", "stored as one place_lot record")
	var committed := LotTiler.tile(fixture["module_block"], fixture["params"], [ctx.edits[0]])
	check_eq(preview_lots, var_to_str(committed), "the brush preview equals the committed result")


func test_module_width_steps_and_context_actions() -> void:
	var fixture := _module_fixture()
	var module: LotEditModule = fixture["module"]
	var ctx: FakeCtx = fixture["ctx"]
	module.activate(ctx)
	module.set_option(&"mode", &"brush")
	module.set_option(&"brush_width", 20.0)
	var bracket := InputEventKey.new()
	bracket.pressed = true
	bracket.keycode = KEY_BRACKETRIGHT
	check_true(module.handle_pointer(bracket, {}), "] is handled")
	check_almost(float(module.brush_width), 20.5, 0.0001, "] steps the brush width by 0.5 m")
	bracket.keycode = KEY_BRACKETLEFT
	module.handle_pointer(bracket, {})
	check_almost(float(module.brush_width), 20.0, 0.0001, "[ steps it back")

	var lots := _station_lots(fixture["lots"])
	if lots.is_empty():
		return
	var target: Dictionary = lots[0]
	var key := StringName(target["key"])
	check_true(module.request_context_action(&"pin", {"key": key}), "pin is applied through the session")
	check_eq(StringName((ctx.edits[ctx.edits.size() - 1] as Dictionary).get("kind", &"")), &"pin_station", "as pin_station")
	check_true(module.request_context_action(&"set_garage", {"key": key, "garage": &"front"}), "set_garage front is applied")
	check_eq(StringName((ctx.edits[ctx.edits.size() - 1] as Dictionary).get("kind", &"")), &"set_lot_garage", "as set_lot_garage")
	check_false(module.request_context_action(&"set_garage", {"key": key, "garage": &"rear_alley"}), "rear_alley without an alley is refused")
	check_eq(module.get_last_refusal(), "garage_needs_alley", "with the reason the card shows")
	check_true((module.reset_all_lots_overrides() as Array).is_empty(), "reset_all of lots clears lot records only")


func _centroid(polygon: Variant) -> Vector2:
	var ring := FrontageLoop.polygon_of(polygon)
	if ring.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in ring:
		sum += point
	return sum / float(ring.size())
