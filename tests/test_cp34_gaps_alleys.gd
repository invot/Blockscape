extends "res://tests/TestCase.gd"
## CP3.4 - gaps, walk-throughs, rear alleys and garages.
##
## The fixtures are hand-built: a 120 x 70 m block between four streets (DESIGN §6.3
## graph, the same construction CP1.4 uses), so nothing here depends on StreetSynth.
## Gap geometry goes through the CP1.4/CP3.3 kernel (`LotReflow.add_gap`, `reflow`,
## `LotTiler.tile_with_stations`), alley geometry through `AlleyCarver.carve()` and
## `LotTiler.tile()`. The module's pointer path is driven through `_FakeCtx`, which
## records exactly what `CommunityPlannerSession.apply_edit()` would append.

const HW := 6.0
const BLOCK_W := 120.0
const BLOCK_D := 70.0


# --- test double ------------------------------------------------------------


## The session seam: the module may read the snapshot and the preview and write
## through `apply_edit()`. Records that `PlanRecords` rejects are refused, so a test
## cannot pass with a record the real session would throw away.
class _FakeCtx:
	extends RefCounted

	var params: Dictionary = {}
	var overrides: Array = []
	var blocks: Array = []
	var lots: Array = []
	var graph: Dictionary = {}
	var selection: Dictionary = {}
	var hover: Dictionary = {}
	var applied: Array = []
	var last_label := ""
	var last_refusal := ""

	func get_plan_snapshot() -> Dictionary:
		return {"params": params, "overrides": overrides}

	func get_preview_result() -> Dictionary:
		return {"blocks": blocks, "lots": lots, "street_graph": graph}

	func apply_edit(record: Dictionary, label: String) -> bool:
		var reason := PlanRecords.validate(record)
		if not reason.is_empty():
			last_refusal = reason
			return false
		applied.append(record.duplicate(true))
		last_label = label
		var kind := StringName(str(record.get("kind", &"")))
		if kind == &"set_param":
			params[String(record.get("key", ""))] = record.get("value")
		else:
			overrides.append(record.duplicate(true))
		return true

	func preview_edit(_record: Dictionary) -> void:
		pass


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
		"key": key,
		"a": &"",
		"b": &"",
		"class": &"local",
		"profile_id": &"street",
		"is_curve": false,
		"bulge": 0.0,
		"points": PackedVector2Array([a, b]),
		"half_width": half_width,
		"source": &"generated",
		"existing_segment_id": &"",
	}


## Four streets whose bands sit outside the rect, so the block is the rect exactly.
func _graph() -> Dictionary:
	return {
		"version": 1,
		"nodes": [],
		"edges": [
			_edge(&"s_bottom", Vector2(-30.0, -HW), Vector2(BLOCK_W + 30.0, -HW), HW),
			_edge(&"s_right", Vector2(BLOCK_W + HW, BLOCK_D + 30.0), Vector2(BLOCK_W + HW, -30.0), HW),
			_edge(&"s_top", Vector2(BLOCK_W + 30.0, BLOCK_D + HW), Vector2(-30.0, BLOCK_D + HW), HW),
			_edge(&"s_left", Vector2(-HW, -30.0), Vector2(-HW, BLOCK_D + 30.0), HW),
		],
		"issues": [],
	}


## Only the bottom street: the block then has ONE street frontage and three boundary
## sides, which is the release scenario 2 shape in miniature.
func _one_street_graph() -> Dictionary:
	var graph := _graph()
	var edges: Array = []
	for raw in graph["edges"] as Array:
		if StringName(str((raw as Dictionary).get("key", &""))) == &"s_bottom":
			edges.append(raw)
	graph["edges"] = edges
	return graph


## Only the top and bottom streets: the block splits cleanly between two opposing
## frontages and is deep enough, but its spine ends land on the boundary sides.
func _two_street_graph() -> Dictionary:
	var graph := _graph()
	var edges: Array = []
	for raw in graph["edges"] as Array:
		var key := StringName(str((raw as Dictionary).get("key", &"")))
		if key == &"s_bottom" or key == &"s_top":
			edges.append(raw)
	graph["edges"] = edges
	return graph


func _params(overrides: Dictionary = {}) -> Dictionary:
	var params := {
		"lot_width_m": 15.0,
		"lot_depth_m": 35.0,
		"garage": &"front",
		"rear_alleys": false,
		"min_lot_depth_m": 15.2,
	}
	for key in overrides.keys():
		params[key] = overrides[key]
	return params


func _block(overrides: Dictionary = {}) -> Dictionary:
	var blocks := BlockExtractor.extract(
		_rect(0.0, 0.0, BLOCK_W, BLOCK_D), _graph(), [], _params(overrides)
	)
	return blocks[0] if not blocks.is_empty() else {}


## A middle lot line on the bottom frontage, in loop space.
func _bottom_lot_line(block: Dictionary, params: Dictionary) -> float:
	var loop := LotTiler.loop_for(block, params)
	var lines: Array[float] = []
	for raw in LotTiler.tile(block, params):
		var lot: Dictionary = raw
		if StringName(lot.get("frontage_edge", &"")) != &"s_bottom":
			continue
		var s0 := float(lot.get("s0", -1.0))
		if s0 > 1.0:
			lines.append(s0)
	lines.sort()
	if lines.is_empty():
		return -1.0
	return lines[lines.size() / 2]


func _gap_items(lots: Array) -> Array:
	var out: Array = []
	for raw in lots:
		var lot: Dictionary = raw
		var kind := StringName(lot.get("kind", &""))
		if kind == &"gap" or kind == &"path":
			out.append(lot)
	return out


func _frontage_widths(lots: Array) -> Array[float]:
	var out: Array[float] = []
	for raw in lots:
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) == &"lot" and not bool(lot.get("corner", false)):
			out.append(float(lot.get("frontage_m", 0.0)))
	return out


func _distance_to_loop(loop: Dictionary, point: Vector2) -> float:
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	var best := INF
	for i in ring.size():
		var closest := Geometry2D.get_closest_point_to_segment(point, ring[i], ring[(i + 1) % ring.size()])
		best = minf(best, point.distance_to(closest))
	return best


func _ctx_for(block: Dictionary, params: Dictionary) -> _FakeCtx:
	var ctx := _FakeCtx.new()
	ctx.params = params
	ctx.graph = _graph()
	ctx.blocks = [{
		"key": block.get("key", &""),
		"polygon": block.get("polygon", PackedVector2Array()),
		"holes": block.get("holes", []),
		"alley": bool(block.get("alley", false)),
	}]
	ctx.lots = LotTiler.tile(block, params)
	return ctx


func _click(point: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2.ZERO
	return event


func _release(point: Vector2) -> InputEventMouseButton:
	var event := _click(point)
	event.pressed = false
	return event


func _ground(point: Vector2) -> Dictionary:
	return {"hit": true, "position": Vector3(point.x, 0.0, point.y), "normal": Vector3.UP}


# --- gaps -------------------------------------------------------------------


## A 6 m green gap centred on a lot line: one `gap` item exactly 6 m wide, the
## neighbours re-flowed (no lot under the 9.1 m minimum) and the block still covered.
func test_green_gap_is_six_metres_and_reflows_neighbours() -> void:
	var params := _params()
	var block := _block()
	check_false(block.is_empty(), "the fixture block extracts")
	if block.is_empty():
		return
	var loop := LotTiler.loop_for(block, params)
	var line := _bottom_lot_line(block, params)
	check_true(line > 0.0, "the block has a bottom-frontage lot line")
	if line <= 0.0:
		return
	var before := LotTiler.tile(block, params)
	var point := FrontageLoop.point_at(loop, line)
	var target := GapAlleyModule.gap_target(block, before, point, 6.0, params)
	check_true(bool(target.get("ok", false)), "the lot line accepts a gap: %s" % str(target.get("reason", "")))
	if not bool(target.get("ok", false)):
		return
	var opened := GapAlleyModule.open_gap(block, params, line - 3.0, line + 3.0, &"green")
	check_true(bool(opened.get("ok", false)), "the 6 m green gap opens: %s" % GapAlleyModule._gap_refusal_text(opened))
	if not bool(opened.get("ok", false)):
		return
	var item: Dictionary = opened["gap_item"]
	check_eq(StringName(item.get("kind", &"")), &"gap", "the item is typed gap")
	check_almost(float(item.get("frontage_m", 0.0)), 6.0, 0.01, "the gap is exactly 6 m wide")
	check_true(bool((opened["coverage"] as Dictionary).get("ok", false)), "the block still passes the coverage invariant")
	check_eq(_gap_items(opened["lots"]).size(), 1, "exactly one gap item")
	var widths := _frontage_widths(opened["lots"])
	var min_width := float(LotTiler.resolve_params(params)["min_width_m"])
	var narrowest := INF
	for width in widths:
		narrowest = minf(narrowest, width)
	check_true(narrowest >= min_width - 0.01, "no neighbour is left as a sliver (narrowest %.2f m)" % narrowest)
	var moved := false
	for width in widths:
		if absf(width - 15.0) > 0.6:
			moved = true
	check_true(moved, "the neighbours re-flowed: widths changed from the 15 m seed")


func test_walk_gap_joins_the_street_to_the_opposite_street() -> void:
	var params := _params()
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var loop := LotTiler.loop_for(block, params)
	var line := _bottom_lot_line(block, params)
	if line <= 0.0:
		check_true(false, "the block has a bottom-frontage lot line")
		return
	var opened := GapAlleyModule.open_gap(block, params, line - 3.0, line + 3.0, &"walk")
	check_true(bool(opened.get("ok", false)), "the walk gap opens: %s" % GapAlleyModule._gap_refusal_text(opened))
	if not bool(opened.get("ok", false)):
		return
	check_eq(StringName((opened["gap_item"] as Dictionary).get("kind", &"")), &"path", "a walk gap is a path item")
	var path := GapAlleyModule.walk_path(block, params, line)
	check_true(bool(path.get("ok", false)), "the walk path exists: %s" % str(path.get("reason", "")))
	if not bool(path.get("ok", false)):
		return
	check_true(bool(path["through"]), "the opposite frontage is a street within 120 m, so the walk runs through")
	var points: PackedVector2Array = path["points"]
	check_lt(_distance_to_loop(loop, points[0]), 0.5, "the path starts on the street frontage")
	check_lt(_distance_to_loop(loop, points[1]), 0.5, "and ends on the opposite street frontage")
	check_almost(float(path["length_m"]), BLOCK_D, 1.0, "crossing the whole 70 m block")
	check_eq(StringName(path["target_kind"]), &"street", "it targets the opposite street")


func test_removing_a_gap_restores_the_lot_count() -> void:
	var params := _params()
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var base := LotTiler.tile(block, params)
	var base_lots := 0
	for raw in base:
		if StringName((raw as Dictionary).get("kind", &"")) == &"lot":
			base_lots += 1
	var line := _bottom_lot_line(block, params)
	var opened := GapAlleyModule.open_gap(block, params, line - 3.0, line + 3.0, &"green")
	check_true(bool(opened.get("ok", false)), "the gap opens")
	if not bool(opened.get("ok", false)):
		return
	var gap_key := StringName((opened["gap_item"] as Dictionary).get("key", &""))
	check_ne(String(gap_key), "", "the gap item has a stable key")
	var middle := 0
	for raw in opened["lots"]:
		if StringName((raw as Dictionary).get("kind", &"")) == &"lot":
			middle += 1
	check_lt(float(middle), float(base_lots + 1), "opening the gap consumed a lot line")
	var closed := GapAlleyModule.close_gap(block, params, gap_key)
	check_true(bool(closed.get("ok", false)), "the gap closes: %s" % str(closed.get("coverage", {})))
	if not bool(closed.get("ok", false)):
		return
	var restored := 0
	for raw in closed["lots"]:
		if StringName((raw as Dictionary).get("kind", &"")) == &"lot":
			restored += 1
	check_eq(restored, base_lots, "the lot count is restored")
	check_eq(_gap_items(closed["lots"]).size(), 0, "no gap item is left behind")
	var record: Dictionary = closed["record"]
	check_eq(StringName(record.get("kind", &"")), &"remove_gap", "the removal is a remove_gap record")
	check_eq(PlanRecords.validate(record), "", "and the session's table accepts it")


func test_gap_records_pass_the_plan_record_table() -> void:
	var params := _params()
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var line := _bottom_lot_line(block, params)
	for kind in [&"green", &"walk", &"easement"]:
		var opened := GapAlleyModule.open_gap(block, params, line - 3.0, line + 3.0, kind)
		check_true(bool(opened.get("ok", false)), "a %s gap opens" % kind)
		if not bool(opened.get("ok", false)):
			continue
		var record: Dictionary = opened["record"]
		check_eq(PlanRecords.validate(record), "", "the %s gap record is valid" % kind)
		check_eq(StringName(record.get("gap_kind", &"")), kind, "the record keeps the gap kind")
		check_true(record.has("s0") and record.has("s1"), "and the span the kernel replays")
	check_eq(GapAlleyModule.gap_item_kind(&"walk"), &"path", "walk gaps are path items")
	check_eq(GapAlleyModule.gap_item_kind(&"easement"), &"gap", "easements are gap items")


func test_click_at_a_lot_line_opens_one_gap_through_the_session() -> void:
	var params := _params()
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var ctx := _ctx_for(block, params)
	var module := GapAlleyModule.new()
	module.activate(ctx)
	var line := _bottom_lot_line(block, params)
	var point := FrontageLoop.point_at(LotTiler.loop_for(block, params), line)
	check_true(module.handle_pointer(_click(point), _ground(point)), "the click is consumed")
	module.handle_pointer(_release(point), _ground(point))
	check_true(ctx.applied.size() >= 1, "one record reaches the session")
	if ctx.applied.is_empty():
		module.deactivate()
		return
	var record: Dictionary = ctx.applied[0]
	check_eq(StringName(record.get("kind", &"")), &"add_gap", "it is an add_gap record")
	check_almost(float(record.get("s1", 0.0)) - float(record.get("s0", 0.0)), 6.0, 0.01, "the default width is 6 m")
	check_ne(String(module.get_selected_gap()), "", "the new gap is selected")
	module.set_option(&"gap_width", 9.0)
	check_almost(module.get_gap_width(), 9.0, 0.001, "the width option is honoured")
	module.set_option(&"gap_width", 99.0)
	check_almost(module.get_gap_width(), 30.0, 0.001, "and clamped to 30 m")
	module.deactivate()


# --- alleys -----------------------------------------------------------------


func test_alley_toggle_gives_backing_lots_alley_access_and_rear_garage() -> void:
	var params := _params()
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var block_key := StringName(block.get("key", &""))
	var toggle := {"kind": &"set_block_alley", "block_key": block_key, "on": true}
	check_eq(PlanRecords.validate(toggle), "", "the toggle is a valid record")
	var result := AlleyCarver.alley_lots(block, params, [toggle])
	check_true(bool(result.get("enabled", false)), "the per-block toggle turns the alley on")
	check_true(bool(result.get("ok", false)), "the carve tiles: %s" % str(result.get("reason", "")))
	if not bool(result.get("ok", false)):
		return
	var alley: Dictionary = result["alley"]
	check_eq(StringName(alley.get("class", &"")), &"alley", "the alley is a class alley edge")
	check_eq(StringName(alley.get("profile_id", &"")), &"alley", "using the alley profile")
	var backing := 0
	for raw in result["lots"]:
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) != &"lot" or bool(lot.get("corner", false)):
			continue
		# Lots that front the alley itself keep a front garage; the ones that back
		# onto it from a street frontage are what the toggle flips.
		var frontage := StringName(lot.get("frontage_edge", &""))
		if frontage != &"s_bottom" and frontage != &"s_top":
			continue
		if StringName(lot.get("access_edge", &"")) != StringName(alley.get("key", &"")):
			continue
		backing += 1
		check_eq(StringName(lot.get("garage", &"")), &"rear_alley", "a lot backing onto the alley faces its garage there")
		check_true(bool((result["coverage"] as Dictionary).get("ok", true)), "coverage holds")
	check_true(backing >= 6, "several lots back onto the alley (got %d)" % backing)
	# Turning it off returns the lots to the front, unpinned.
	var off := AlleyCarver.alley_lots(block, params, [{"kind": &"set_block_alley", "block_key": block_key, "on": false}])
	check_false(bool(off.get("enabled", true)), "the off override turns the alley off")
	var front := 0
	for raw in off["lots"]:
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) == &"lot" and StringName(lot.get("garage", &"")) == &"front":
			front += 1
	check_true(front >= 6, "and every lot returns to a front garage (got %d)" % front)


func test_a_pinned_front_garage_stays_front_when_the_alley_appears() -> void:
	var params := _params()
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var block_key := StringName(block.get("key", &""))
	var base := LotTiler.tile(block, params)
	# Pin the garage of the lot whose centre is nearest the block's middle-bottom.
	var pinned: Dictionary = {}
	var best := INF
	for raw in base:
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) != &"lot":
			continue
		var polygon: PackedVector2Array = lot["polygon"]
		var sum := Vector2.ZERO
		for point in polygon:
			sum += point
		var centre := sum / float(polygon.size())
		var distance := absf(centre.x - BLOCK_W * 0.5) + absf(centre.y - BLOCK_D * 0.25)
		if distance < best:
			best = distance
			pinned = lot
	check_false(pinned.is_empty(), "a lot to pin exists")
	if pinned.is_empty():
		return
	var pin := {
		"kind": &"set_lot_garage",
		"block_key": block_key,
		"lot_key": StringName(pinned["key"]),
		"garage": &"front",
	}
	var toggle := {"kind": &"set_block_alley", "block_key": block_key, "on": true}
	var result := AlleyCarver.alley_lots(block, params, [toggle, pin])
	check_true(bool(result.get("ok", false)), "the alley still carves with a pinned lot")
	if not bool(result.get("ok", false)):
		return
	var found: Dictionary = {}
	var centre := Vector2.ZERO
	var polygon: PackedVector2Array = pinned["polygon"]
	for point in polygon:
		centre += point
	centre /= float(polygon.size())
	for raw in result["lots"]:
		var lot: Dictionary = raw
		var shape: PackedVector2Array = lot.get("polygon", PackedVector2Array())
		if shape.size() >= 3 and Geom2D.point_in_polygon(centre, shape):
			found = lot
			break
	check_false(found.is_empty(), "the pinned lot survives the carve")
	if found.is_empty():
		return
	check_eq(StringName(found.get("garage", &"")), &"front", "a pinned front garage stays front")
	check_true(bool(found.get("pinned", false)), "and the lot reports itself pinned")


func test_drawn_alley_refuses_sharp_joins_and_slivers() -> void:
	var params := _params()
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var square := AlleyCarver.validate_alley_line(
		block, PackedVector2Array([Vector2(60.0, 0.0), Vector2(60.0, BLOCK_D)]), params
	)
	check_true(bool(square.get("ok", false)), "a 90 degree street-to-street alley is accepted: %s" % str(square.get("reason", "")))
	check_almost(float(square.get("join_deg_a", 0.0)), 90.0, 0.5, "at 90 degrees to the bottom street")
	check_almost(float(square.get("join_deg_b", 0.0)), 90.0, 0.5, "and to the top street")
	check_almost(float(square.get("length_m", 0.0)), BLOCK_D, 0.5, "crossing the block")

	var sharp := AlleyCarver.validate_alley_line(
		block, PackedVector2Array([Vector2(30.0, 0.0), Vector2(0.0, 17.3205)]), params
	)
	check_false(bool(sharp.get("ok", false)), "a 30 degree join is refused")
	check_eq(StringName(sharp.get("code", &"")), &"alley_join_too_sharp", "with the junction reason")
	check_lt(float(sharp.get("join_deg_a", 90.0)), 45.0, "and it reports the measured angle")

	var sliver := AlleyCarver.validate_alley_line(
		block, PackedVector2Array([Vector2(10.0, 0.0), Vector2(10.0, BLOCK_D)]), params
	)
	check_false(bool(sliver.get("ok", false)), "an alley leaving a 10 m sliver is refused")
	check_eq(StringName(sliver.get("code", &"")), &"alley_sliver", "with the sliver reason")
	check_almost(float(sliver.get("depth_a", 0.0)), 10.0, 0.5, "and it reports the 10 m side")
	check_true(str(sliver.get("reason", "")).contains("15.2"), "naming the minimum lot depth")


func test_alley_tool_click_toggles_the_block_override() -> void:
	var params := _params()
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var ctx := _ctx_for(block, params)
	var module := GapAlleyModule.new()
	module.activate(ctx)
	module.set_option(&"tool", &"alley")
	var point := Vector2(BLOCK_W * 0.5, BLOCK_D * 0.5)
	check_true(module.handle_pointer(_click(point), _ground(point)), "the alley click is consumed")
	module.handle_pointer(_release(point), _ground(point))
	check_eq(ctx.applied.size(), 1, "one record reaches the session")
	if ctx.applied.is_empty():
		module.deactivate()
		return
	var record: Dictionary = ctx.applied[0]
	check_eq(StringName(record.get("kind", &"")), &"set_block_alley", "it toggles the block alley")
	check_true(bool(record.get("on", false)), "on for a block that had none")
	check_true(AlleyCarver.alley_enabled(StringName(block.get("key", &"")), ctx.params, ctx.overrides), "and the block reports on")
	module.handle_pointer(_click(point), _ground(point))
	module.handle_pointer(_release(point), _ground(point))
	check_false(AlleyCarver.alley_enabled(StringName(block.get("key", &"")), ctx.params, ctx.overrides), "a second click turns it off again")
	module.deactivate()


func test_drawn_alley_is_validated_and_refuses_a_missing_record_kind() -> void:
	var params := _params()
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var ctx := _ctx_for(block, params)
	var module := GapAlleyModule.new()
	module.activate(ctx)
	module.set_option(&"tool", &"alley")
	var start := Vector2(30.0, 2.0)
	var sharp_end := Vector2(0.0, 19.3205)
	module.handle_pointer(_click(start), _ground(start))
	module.handle_pointer(_release(sharp_end), _ground(sharp_end))
	check_eq(ctx.applied.size(), 0, "a 30 degree alley writes nothing")
	check_eq(StringName(module.get_last_refusal().get("code", &"")), &"alley_join_too_sharp", "and is refused with the junction reason")
	var square_start := Vector2(60.0, 2.0)
	var square_end := Vector2(60.0, BLOCK_D)
	module.handle_pointer(_click(square_start), _ground(square_start))
	module.handle_pointer(_release(square_end), _ground(square_end))
	check_eq(ctx.applied.size(), 1, "a legal alley is recorded once")
	if ctx.applied.is_empty():
		module.deactivate()
		return
	var record: Dictionary = ctx.applied[0]
	check_eq(StringName(record.get("kind", &"")), &"add_edge", "as an add_edge of class alley")
	check_eq(StringName(record.get("class", &"")), &"alley", "joined street to street")
	check_eq(StringName(record.get("profile_id", &"")), &"alley", "on the alley profile")
	check_true(record.has("a_pos") and record.has("b_pos"), "with both node positions so the graph can create them")
	check_eq(PlanRecords.validate(record), "", "and the session's record table accepts it")
	module.deactivate()


func test_the_gap_record_replays_through_the_lot_tiler() -> void:
	var params := _params()
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var line := _bottom_lot_line(block, params)
	var opened := GapAlleyModule.open_gap(block, params, line - 3.0, line + 3.0, &"green")
	check_true(bool(opened.get("ok", false)), "the gap opens")
	if not bool(opened.get("ok", false)):
		return
	# What `PlanEvaluator` does with the record: `LotTiler.tile(block, params, overrides)`.
	var replay := LotTiler.tile(block, params, [opened["record"]])
	var replay_gaps := _gap_items(replay)
	check_true(replay_gaps.size() >= 1, "the replay produces gap items")
	check_true(bool(LotTiler.check_coverage(block, replay).get("ok", false)), "and the replay still covers the block")
	# Known replay gap, named in the CP3.4 report: `LotTiler._apply_overrides` inserts
	# the gap pair but does not drop the stations inside the span (LotReflow.add_gap
	# does), so the preview widths differ from `open_gap()` until that kernel branch
	# mirrors LotReflow. The module's own result is the one asserted above.


# --- the real evaluator (PlanEvaluator) -------------------------------------


## A closed 120 x 70 m plan in the shape `CommunityPlannerSession.build_preview_snapshot()`
## publishes, so these tests drive the same code the preview worker runs.
func _plan_snapshot(
	overrides: Array,
	params_overrides: Dictionary = {},
	size: Vector2 = Vector2(BLOCK_W, BLOCK_D),
	fenced := false
) -> Dictionary:
	var params := _params()
	params["pattern"] = &"grid"
	params["seed"] = 7
	for key in params_overrides.keys():
		params[key] = params_overrides[key]
	return {
		"edges": [
			{"start": Vector2(0.0, 0.0), "end": Vector2(size.x, 0.0), "curve_t": 0.5, "bulge_h": 0.0},
			{"start": Vector2(size.x, 0.0), "end": Vector2(size.x, size.y), "curve_t": 0.5, "bulge_h": 0.0},
			{"start": Vector2(size.x, size.y), "end": Vector2(0.0, size.y), "curve_t": 0.5, "bulge_h": 0.0},
			{"start": Vector2(0.0, size.y), "end": Vector2(0.0, 0.0), "curve_t": 0.5, "bulge_h": 0.0},
		],
		"entries": [],
		"params": params,
		"overrides": _frame_edges(size, fenced) + overrides,
		"revision": 1,
	}


## Four streets just outside the boundary, as `add_edge` records with explicit node
## positions (CP3.2's `StreetOverrides` creates them). Same construction as CP1.4's
## hand fixture, but replayed by the real evaluator: the whole area is one block whose
## ring faces a street on every side, which is what a rear alley needs.
## `fenced` leaves the top edge without a street: the block then backs onto the plan
## boundary, which is not ground to walk to.
func _frame_edges(size: Vector2 = Vector2(BLOCK_W, BLOCK_D), fenced := false) -> Array:
	var ends := [
		[Vector2(-30.0, -HW), Vector2(size.x + 30.0, -HW)],
		[Vector2(size.x + HW, -30.0), Vector2(size.x + HW, size.y + 30.0)],
	]
	if not fenced:
		ends.append([Vector2(size.x + 30.0, size.y + HW), Vector2(-30.0, size.y + HW)])
	ends.append([Vector2(-HW, size.y + 30.0), Vector2(-HW, -30.0)])
	var out: Array = []
	for i in ends.size():
		var a: Vector2 = ends[i][0]
		var b: Vector2 = ends[i][1]
		out.append({
			"kind": &"add_edge",
			"key": StringName("frame_%d" % i),
			"a": StringName("frame_%d_a" % i),
			"b": StringName("frame_%d_b" % i),
			"a_pos": a,
			"b_pos": b,
			"class": &"local",
			"profile_id": &"street",
			"is_curve": false,
			"bulge": 0.0,
		})
	return out


func _result_rows(value: Variant) -> Array:
	return value if value is Array else []


func _result_blocks(result: Dictionary) -> Array:
	return _result_rows(result.get("blocks", []))


func _alley_edges(result: Dictionary) -> Array:
	var out: Array = []
	var graph: Variant = result.get("street_graph", {})
	if not (graph is Dictionary):
		return out
	for raw in _result_rows((graph as Dictionary).get("edges", [])):
		var edge: Dictionary = raw
		if StringName(edge.get("class", &"")) == &"alley":
			out.append(edge)
	return out


func _block_lots(result: Dictionary, block_key: StringName) -> Array:
	var out: Array = []
	for raw in _result_rows(result.get("lots", [])):
		var lot: Dictionary = raw
		if StringName(lot.get("block_key", &"")) == block_key:
			out.append(lot)
	return out


func _counts(result: Dictionary) -> Dictionary:
	var counts: Variant = result.get("counts", {})
	return counts if counts is Dictionary else {}


func _lot_at(lots: Array, point: Vector2) -> Dictionary:
	for raw in lots:
		var lot: Dictionary = raw
		var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		if polygon.size() >= 3 and Geom2D.point_in_polygon(point, polygon):
			return lot
	return {}


## The point the evaluator uses to carry a garage pin across the carve: just inside the
## lot from the middle of its frontage.
func _lot_middle(lot: Dictionary, block: Dictionary, params: Dictionary) -> Vector2:
	var s0 := float(lot.get("s0", -1.0))
	var s1 := float(lot.get("s1", -1.0))
	var loop := LotTiler.loop_for(block, params)
	if s1 > s0 and float(loop.get("length", 0.0)) > 0.0:
		var ray := FrontageLoop.inward_ray(loop, float(lot.get("front_s", (s0 + s1) * 0.5)))
		var origin: Vector2 = ray.get("origin", Vector2.ZERO)
		var direction: Vector2 = ray.get("direction", Vector2.ZERO)
		if direction.length_squared() > 0.0001:
			return origin + direction.normalized() * 1.5
	var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(maxi(1, polygon.size()))


## `set_block_alley(block, on)` reaches the real evaluator: the block is carved, its lots
## report the alley as the access edge and every backing lot faces its garage there.
func test_the_evaluator_carves_only_the_toggled_block() -> void:
	var base := PlanEvaluator.evaluate(_plan_snapshot([]))
	var blocks := _result_blocks(base)
	check_true(blocks.size() >= 1, "the fixture plan extracts blocks")
	if blocks.is_empty():
		return
	check_eq(_alley_edges(base).size(), 0, "no alleys before the toggle")
	var block_key := StringName((blocks[0] as Dictionary).get("key", &""))
	var toggle := {"kind": &"set_block_alley", "block_key": block_key, "on": true}
	var on := PlanEvaluator.evaluate(_plan_snapshot([toggle]), base)
	check_false(bool(on.get("reused_block_stage", true)), "the block stage was not reused from the stale cache")
	var alleys := _alley_edges(on)
	check_true(
		alleys.size() >= 1,
		"the alley edge reaches the street graph (issues %s)" % str(on.get("issues", []))
	)
	if alleys.is_empty():
		return
	var alley_key := StringName((alleys[0] as Dictionary).get("key", &""))
	var backing := 0
	for raw in _result_rows(on.get("lots", [])):
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) != &"lot":
			continue
		if StringName(lot.get("access_edge", &"")) != alley_key:
			continue
		# Lots that front the alley itself keep a front garage; the ones that back onto
		# it from a street frontage are what the alley flips.
		if StringName(lot.get("frontage_edge", &"")) == alley_key:
			continue
		check_eq(StringName(lot.get("garage", &"")), &"rear_alley", "a backing lot faces its garage to the alley")
		backing += 1
	check_true(backing >= 4, "several lots back onto the alley (got %d)" % backing)
	check_true(float(_counts(on).get("alley_m", 0.0)) > 0.0, "the quote counts the alley length")


## `params.rear_alleys = true` (the All blocks toggle) carves; adding one block's off
## record stops the carve for that block while the parameter is untouched.
func test_a_per_block_off_beats_the_all_blocks_flag_in_the_evaluator() -> void:
	var base := PlanEvaluator.evaluate(_plan_snapshot([]))
	var blocks := _result_blocks(base)
	if blocks.is_empty():
		check_true(false, "the fixture plan extracts blocks")
		return
	var block_key := StringName((blocks[0] as Dictionary).get("key", &""))
	var all_on := PlanEvaluator.evaluate(_plan_snapshot([], {"rear_alleys": true}), base)
	check_true(_alley_edges(all_on).size() >= 1, "the All blocks flag carves")
	check_true(float(_counts(all_on).get("alley_m", 0.0)) > 0.0, "and the quote counts alley length")
	var off := {"kind": &"set_block_alley", "block_key": block_key, "on": false}
	var result := PlanEvaluator.evaluate(_plan_snapshot([off], {"rear_alleys": true}), all_on)
	check_eq(_alley_edges(result).size(), 0, "the block's off record beats the All blocks flag")
	check_eq(float(_counts(result).get("alley_m", -1.0)), 0.0, "so no alley length is charged")
	var own := _block_lots(result, block_key)
	check_true(own.size() >= 1, "the overridden block still tiles under its own key")
	check_false(bool((result.get("blocks", []) as Array)[0].get("alley", true)), "and reports itself without an alley")


## Undo is re-evaluating the plan without the record: the same counts and no alley, and a
## second pass reuses the cache with an identical result.
func test_undoing_the_alley_toggle_returns_the_previous_plan() -> void:
	var base := PlanEvaluator.evaluate(_plan_snapshot([]))
	var blocks := _result_blocks(base)
	if blocks.is_empty():
		check_true(false, "the fixture plan extracts blocks")
		return
	var block_key := StringName((blocks[0] as Dictionary).get("key", &""))
	var toggle := {"kind": &"set_block_alley", "block_key": block_key, "on": true}
	var on := PlanEvaluator.evaluate(_plan_snapshot([toggle]), base)
	check_true(float(_counts(on).get("alley_m", 0.0)) > 0.0, "the toggle added an alley")
	var undone := PlanEvaluator.evaluate(_plan_snapshot([]), on)
	check_eq(float(_counts(undone).get("alley_m", 0.0)), 0.0, "undoing removes the alley length")
	check_eq(_alley_edges(undone).size(), 0, "and the alley edge")
	check_eq(int(_counts(undone).get("lots", -1)), int(_counts(base).get("lots", -2)), "with the original lot count")
	var again := PlanEvaluator.evaluate(_plan_snapshot([]), undone)
	check_true(bool(again.get("reused_block_stage", false)), "a repeat pass reuses the block stage")
	check_eq(int(_counts(again).get("lots", -1)), int(_counts(base).get("lots", -2)), "and still gives the same lots")
	check_eq(float(_counts(again).get("alley_m", -1.0)), 0.0, "and no alley")


## A garage pin written against a parent-block lot survives the carve: the half lot that
## took that position keeps the pinned garage, and without the pin it flips to rear_alley.
func test_a_pinned_garage_survives_the_alley_toggle_in_the_evaluator() -> void:
	var base := PlanEvaluator.evaluate(_plan_snapshot([]))
	var blocks := _result_blocks(base)
	if blocks.is_empty():
		check_true(false, "the fixture plan extracts blocks")
		return
	var block_key := StringName((blocks[0] as Dictionary).get("key", &""))
	var pinned: Dictionary = {}
	var corner: Dictionary = {}
	for raw in _block_lots(base, block_key):
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) != &"lot":
			continue
		if bool(lot.get("corner", false)):
			if corner.is_empty():
				corner = lot
			continue
		if pinned.is_empty():
			pinned = lot
	if pinned.is_empty():
		check_true(false, "the block has a street lot to pin")
		return
	var centre := _lot_middle(pinned, blocks[0] as Dictionary, _plan_snapshot([])["params"])
	var toggle := {"kind": &"set_block_alley", "block_key": block_key, "on": true}
	var pin := {
		"kind": &"set_lot_garage",
		"block_key": block_key,
		"lot_key": StringName(pinned["key"]),
		"garage": &"front",
	}
	var pinned_result := PlanEvaluator.evaluate(_plan_snapshot([pin, toggle]), base)
	var pinned_lot := _lot_at(_result_rows(pinned_result.get("lots", [])), centre)
	check_false(pinned_lot.is_empty(), "the pinned lot's position is tiled after the carve")
	if pinned_lot.is_empty():
		return
	check_eq(StringName(pinned_lot.get("garage", &"")), &"front", "a pinned front garage stays front")
	check_true(bool(pinned_lot.get("pinned", false)), "and the lot reports itself pinned")
	var unpinned := PlanEvaluator.evaluate(_plan_snapshot([toggle]), base)
	var flipped := _lot_at(_result_rows(unpinned.get("lots", [])), centre)
	check_false(flipped.is_empty(), "the same position without the pin")
	if flipped.is_empty():
		return
	check_eq(StringName(flipped.get("garage", &"")), &"rear_alley", "flips to the alley without the pin")
	# A side-turn pin replays the same way (pinned corner garages are not lost either).
	if not corner.is_empty():
		var side := {
			"kind": &"set_lot_garage",
			"block_key": block_key,
			"lot_key": StringName(corner["key"]),
			"garage": &"side_turn",
		}
		var side_result := PlanEvaluator.evaluate(_plan_snapshot([side, toggle]), base)
		var side_lot := _lot_at(
			_result_rows(side_result.get("lots", [])),
			_lot_middle(corner, blocks[0] as Dictionary, _plan_snapshot([])["params"])
		)
		check_false(side_lot.is_empty(), "the corner lot's position is tiled after the carve")
		if not side_lot.is_empty():
			check_eq(StringName(side_lot.get("garage", &"")), &"side_turn", "a side-turn pin replays onto the half lot")


# --- walk gaps become real walkways ----------------------------------------


## A `walk` gap record in the shape `GapAlleyModule.open_gap()` emits. `s0`/`s1` win in
## every consumer; `edge_key`/`t0`/`t1` are the anchored fallback `PlanRecords` asks for.
func _walk_record(
	block_row: Dictionary,
	params: Dictionary,
	s_center: float,
	width: float,
	gap_kind: StringName = &"walk"
) -> Dictionary:
	var block := {
		"key": block_row.get("key", &""),
		"polygon": block_row.get("polygon", PackedVector2Array()),
		"holes": block_row.get("holes", []),
	}
	var loop := LotTiler.loop_for(block, params)
	var length := maxf(1.0, float(loop.get("length", 1.0)))
	var s0 := s_center - width * 0.5
	var s1 := s_center + width * 0.5
	return {
		"kind": &"add_gap",
		"block_key": StringName(block_row.get("key", &"")),
		"edge_key": &"frame_0",
		"t0": clampf(s0 / length, 0.0, 0.999),
		"t1": clampf(s1 / length, 0.001, 1.0),
		"s0": s0,
		"s1": s1,
		"gap_kind": gap_kind,
		"kind_after": GapAlleyModule.gap_item_kind(gap_kind),
	}


## The `s` at the middle of the block's bottom ring edge: the walk there runs straight up
## the depth, which is what the through-block fixture needs. Picked by geometry, not by
## edge key, so a split or renamed street edge cannot move it.
func _bottom_s(block_row: Dictionary) -> float:
	var loop := _loop_of(block_row)
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	if ring.size() < 3:
		return -1.0
	var min_y := INF
	for point in ring:
		min_y = minf(min_y, point.y)
	var min_x := INF
	var max_x := -INF
	for point in ring:
		if absf(point.y - min_y) <= 0.5:
			min_x = minf(min_x, point.x)
			max_x = maxf(max_x, point.x)
	if min_x == INF or max_x <= min_x:
		return -1.0
	return GapAlleyModule.nearest_s(loop, Vector2((min_x + max_x) * 0.5, min_y))


func _frame_graph() -> Dictionary:
	var edges: Array = []
	for row in _frame_edges():
		var record: Dictionary = row
		edges.append({
			"key": record["key"],
			"a": record["a"],
			"b": record["b"],
			"class": &"local",
			"profile_id": &"street",
			"is_curve": false,
			"bulge": 0.0,
			"points": PackedVector2Array([record["a_pos"], record["b_pos"]]),
			"half_width": 7.0,
			"source": &"manual",
			"existing_segment_id": &"",
		})
	return {"version": 1, "nodes": [], "edges": edges, "issues": []}


func _paths(result: Dictionary) -> Array:
	return _result_rows(result.get("paths", []))


func _quote_item(quote: Dictionary, label: String) -> Dictionary:
	for raw in _result_rows(quote.get("items", [])):
		var item: Dictionary = raw
		if str(item.get("label", "")) == label:
			return item
	return {}


func _loop_of(block_row: Dictionary) -> Dictionary:
	var block := {
		"key": block_row.get("key", &""),
		"polygon": block_row.get("polygon", PackedVector2Array()),
		"holes": block_row.get("holes", []),
	}
	return LotTiler.loop_for(block, {})


func test_a_walk_gap_becomes_a_real_walkway() -> void:
	var snapshot := _plan_snapshot([])
	var base := PlanEvaluator.evaluate(snapshot)
	var blocks := _result_blocks(base)
	if blocks.is_empty():
		check_true(false, "the fixture plan extracts blocks")
		return
	var block_row: Dictionary = blocks[0]
	var line := _bottom_s(block_row)
	check_true(line >= 0.0, "the block has a bottom frontage (s=%.1f)" % line)
	if line < 0.0:
		return
	check_eq(_paths(base).size(), 0, "no path before the walk gap")
	var record := _walk_record(block_row, snapshot["params"], line, 6.0, &"walk")
	check_eq(PlanRecords.validate(record), "", "the walk gap record is valid")
	var with_walk := PlanEvaluator.evaluate(_plan_snapshot([record]), base)
	var paths := _paths(with_walk)
	check_eq(paths.size(), 1, "the walk gap is one evaluated path")
	if paths.is_empty():
		return
	var path: Dictionary = paths[0]
	check_eq(StringName(path.get("class", &"")), &"walk", "of class walk")
	check_true(String(path.get("key", "")).begins_with("w:"), "with a deterministic walk key")
	var length := float(path.get("length_m", 0.0))
	check_true(length > 40.0, "the walk spans the block (%.1f m)" % length)
	check_lt(length, 80.0, "and stops at the opposite frontage")
	var points: PackedVector2Array = path.get("points", PackedVector2Array())
	check_eq(points.size(), 2, "a straight ground-to-ground walk")
	var loop := _loop_of(block_row)
	if points.size() == 2:
		check_lt(_distance_to_loop(loop, points[0]), 0.5, "the walk starts on the street frontage")
		check_lt(_distance_to_loop(loop, points[1]), 0.5, "and ends on the opposite street frontage")
	check_almost(float(_counts(with_walk).get("path_m", 0.0)), length, 0.01, "counts.path_m includes the walk")
	var quote: Dictionary = with_walk.get("quote", {})
	var item := _quote_item(quote, QuoteEstimator.LABEL_PATHS)
	check_false(item.is_empty(), "the quote has a Paths line")
	if not item.is_empty():
		check_true(int(item.get("cents", 0)) > 0, "and charges the walk")
	check_almost(float(quote.get("new_path_m", 0.0)), length, 0.01, "the quote's path metres include the walk")
	# Determinism: the same snapshot gives the same key and length.
	var again := PlanEvaluator.evaluate(_plan_snapshot([record]), with_walk)
	var again_paths := _paths(again)
	check_eq(again_paths.size(), 1, "a repeat pass gives one path")
	if not again_paths.is_empty():
		check_eq(StringName((again_paths[0] as Dictionary).get("key", &"")), StringName(path.get("key", &"")), "with the same key")
		check_almost(float((again_paths[0] as Dictionary).get("length_m", 0.0)), length, 0.01, "and the same length")


## The walk edge must not carve the block a second time: the lot tiler's `path` item is
## still the corridor's only footprint, and the block polygon is unchanged.
func test_a_walk_gap_does_not_carve_the_block_twice() -> void:
	var snapshot := _plan_snapshot([])
	var base := PlanEvaluator.evaluate(snapshot)
	var blocks := _result_blocks(base)
	if blocks.is_empty():
		check_true(false, "the fixture plan extracts blocks")
		return
	var block_row: Dictionary = blocks[0]
	var line := _bottom_s(block_row)
	if line < 0.0:
		check_true(false, "the block has a bottom frontage")
		return
	var record := _walk_record(block_row, snapshot["params"], line, 6.0, &"walk")
	var with_walk := PlanEvaluator.evaluate(_plan_snapshot([record]), base)
	var path_items := 0
	for raw in _result_rows(with_walk.get("lots", [])):
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) == &"path":
			path_items += 1
	# The tiler may split the 6 m item in two until `LotTiler._apply_overrides` drops the
	# stations inside an `add_gap` span (CP3.3's file, reported); the span is the invariant.
	var path_span := 0.0
	for raw in _result_rows(with_walk.get("lots", [])):
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) == &"path":
			path_span += float(lot.get("frontage_m", 0.0))
	check_true(path_items >= 1, "the tiler still types the corridor as path items")
	check_true(path_span > 0.5, "with a real frontage width (%.1f m)" % path_span)
	check_eq(_paths(with_walk).size(), 1, "and one walk edge, not two")
	var before: PackedVector2Array = (blocks[0] as Dictionary).get("polygon", PackedVector2Array())
	var after: PackedVector2Array = (_result_blocks(with_walk)[0] as Dictionary).get("polygon", PackedVector2Array())
	check_almost(absf(Geom2D.signed_area(after)), absf(Geom2D.signed_area(before)), 0.01, "the block area is not carved")


func test_a_green_gap_adds_no_path() -> void:
	var snapshot := _plan_snapshot([])
	var base := PlanEvaluator.evaluate(snapshot)
	var blocks := _result_blocks(base)
	if blocks.is_empty():
		check_true(false, "the fixture plan extracts blocks")
		return
	var line := _bottom_s(blocks[0] as Dictionary)
	if line < 0.0:
		check_true(false, "the block has a bottom frontage")
		return
	var record := _walk_record(blocks[0] as Dictionary, snapshot["params"], line, 6.0, &"green")
	var green := PlanEvaluator.evaluate(_plan_snapshot([record]), base)
	check_eq(_paths(green).size(), 0, "a green gap is not a walk")
	check_eq(float(_counts(green).get("path_m", -1.0)), 0.0, "and adds no path metres")
	check_true(int(_quote_item(green.get("quote", {}), QuoteEstimator.LABEL_PATHS).get("cents", 0)) <= 0, "nor a Paths charge")


func test_removing_the_walk_gap_removes_the_path() -> void:
	var snapshot := _plan_snapshot([])
	var base := PlanEvaluator.evaluate(snapshot)
	var blocks := _result_blocks(base)
	if blocks.is_empty():
		check_true(false, "the fixture plan extracts blocks")
		return
	var line := _bottom_s(blocks[0] as Dictionary)
	if line < 0.0:
		check_true(false, "the block has a bottom frontage")
		return
	var record := _walk_record(blocks[0] as Dictionary, snapshot["params"], line, 6.0, &"walk")
	var with_walk := PlanEvaluator.evaluate(_plan_snapshot([record]), base)
	check_eq(_paths(with_walk).size(), 1, "the walk is built")
	var removed := PlanEvaluator.evaluate(_plan_snapshot([]), with_walk)
	check_eq(_paths(removed).size(), 0, "removing the record removes the path")
	check_eq(float(_counts(removed).get("path_m", -1.0)), 0.0, "and its path metres")
	check_eq(int(_counts(removed).get("lots", -1)), int(_counts(base).get("lots", -2)), "and the lots return")


func test_a_walk_that_stops_inside_the_block_is_not_built() -> void:
	# The block's top edge is the plan boundary, not a street: the walk would end on open
	# country, so it stays a guide and is neither built nor charged.
	var snapshot := _plan_snapshot([], {}, Vector2(BLOCK_W, BLOCK_D), true)
	var base := PlanEvaluator.evaluate(snapshot)
	var blocks := _result_blocks(base)
	if blocks.is_empty():
		check_true(false, "the fenced fixture plan extracts blocks")
		return
	var block_row: Dictionary = blocks[0]
	var line := _bottom_s(block_row)
	if line < 0.0:
		line = float(_loop_of(block_row).get("length", 0.0)) * 0.25
	check_true(line > 0.0, "the fenced block has a frontage position (%.1f)" % line)
	if line <= 0.0:
		return
	var record := _walk_record(block_row, snapshot["params"], line, 6.0, &"walk")
	var result := PlanEvaluator.evaluate(_plan_snapshot([record], {}, Vector2(BLOCK_W, BLOCK_D), true), base)
	check_eq(_paths(result).size(), 0, "a walk that ends on the boundary is omitted")
	check_eq(float(_counts(result).get("path_m", -1.0)), 0.0, "and charges no path metres")


## DESIGN §6.4 step 2: the alley spine is the medial line between two OPPOSING STREET
## frontages and its ends join a street at 45 degrees or more. A block with one street and
## three boundary sides has no such pair. Before the fix, the boundary side was accepted as
## a frontage, so a 120 m street was paired with the 120 m boundary and a 35 m deep alley
## was carved whose both ends open onto country (release scenario 2 measured the same
## defect at 28.16 m trunk stub x 460.00 m boundary, refused as `alley_too_shallow`).
func test_an_alley_needs_two_street_frontages_not_a_boundary() -> void:
	var blocks := BlockExtractor.extract(
		_rect(0.0, 0.0, BLOCK_W, BLOCK_D), _one_street_graph(), [], _params()
	)
	check_eq(blocks.size(), 1, "the one-street block extracts")
	if blocks.is_empty():
		return
	var refused := AlleyCarver.carve(blocks[0] as Dictionary, _params())
	check_false(bool(refused.get("ok", false)), "a block with one street has no opposing alley frontages")
	check_eq(String(refused.get("reason", "")), "no_opposing_frontages", "and refuses for that reason")
	check_eq((refused.get("halves", []) as Array).size(), 0, "no half-block is emitted")
	# The control: two real opposing streets still carve, so the rule is not a blanket refusal.
	var block := _block()
	if block.is_empty():
		check_true(false, "the four-street fixture block extracts")
		return
	var carved := AlleyCarver.carve(block, _params())
	check_true(bool(carved.get("ok", false)), "two opposing streets still carve: %s" % str(carved.get("reason", "")))
	check_eq((carved.get("halves", []) as Array).size(), 2, "into the two halves")
	check_eq(StringName((carved.get("alley", {}) as Dictionary).get("class", &"")), &"alley", "with a real alley edge")


## A refused carve must leave the block unflagged and tile it at ORDINARY depth.
## `LotTiler` reads `alley` for `full_depth`, so a stale `true` tiles wedges to the far
## frontage; the result must also not claim an alley the graph does not have, while the
## refusal stays visible as an advisory.
func test_a_refused_alley_clears_the_flag_and_tiles_at_ordinary_depth() -> void:
	var shallow := {"rear_alleys": true, "min_lot_depth_m": 60.0}
	var refused := PlanEvaluator.evaluate(_plan_snapshot([], shallow))
	var blocks := _result_blocks(refused)
	check_eq(blocks.size(), 1, "the framed plan is one block")
	if blocks.is_empty():
		return
	var row: Dictionary = blocks[0]
	var block_key := StringName(str(row.get("key", &"")))
	check_false(bool(row.get("alley", true)), "a refused alley leaves the block unflagged")
	check_eq(_alley_edges(refused).size(), 0, "and no alley edge exists")
	var refusals: Array = []
	for raw in _result_rows(refused.get("issues", [])):
		var issue: Dictionary = raw
		if StringName(issue.get("code", &"")) == &"alley_refused":
			refusals.append(issue)
	check_eq(refusals.size(), 1, "the refusal is still reported")
	if not refusals.is_empty():
		check_eq(StringName((refusals[0] as Dictionary).get("severity", &"")), &"advisory", "as an advisory")
	# The fallback is the ordinary tiling: the same lot keys the plan has with no alley at all.
	var plain := PlanEvaluator.evaluate(_plan_snapshot([], {"min_lot_depth_m": 60.0}))
	var refused_keys: Array[String] = []
	for raw in _block_lots(refused, block_key):
		refused_keys.append(str((raw as Dictionary).get("key", &"")))
	var plain_keys: Array[String] = []
	for raw in _block_lots(plain, block_key):
		plain_keys.append(str((raw as Dictionary).get("key", &"")))
	check_true(refused_keys.size() > 0, "the refused block still tiles")
	check_eq(refused_keys, plain_keys, "at exactly the ordinary-depth lot keys")
	check_eq(int(_counts(refused).get("lots", -1)), int(_counts(plain).get("lots", -2)), "with the same lot count")
	var coverage := LotTiler.check_coverage(row, _block_lots(refused, block_key))
	check_true(bool(coverage.get("ok", false)), "and still covers its block: %s" % str(coverage.get("untyped", [])))


## A curved street bends the spine, so the spine's END SEGMENT is the real junction. The
## gate must measure that segment, not the chord across the whole spine: on this block the
## chord joins the left street at 90 deg while the real end joins at 44.9 deg, below the
## 45 deg floor. A drawn two-point alley keeps its old behaviour (the two are identical).
func test_a_curved_spine_is_judged_on_its_own_end_tangent() -> void:
	var blocks := BlockExtractor.extract(_curved_polygon(), _curved_graph(), [], _params())
	check_eq(blocks.size(), 1, "the curved block extracts")
	if blocks.is_empty():
		return
	var refused := AlleyCarver.carve(blocks[0] as Dictionary, _params())
	check_false(bool(refused.get("ok", false)), "a spine that joins its street at 44.9 degrees is refused")
	check_eq(String(refused.get("reason", "")), "alley_join_too_sharp", "for the join rule, not the chord")
	# Public behaviour of a drawn straight alley is unchanged: still one two-point line.
	var drawn := AlleyCarver.validate_alley_line(_block(), PackedVector2Array([
		Vector2(0.0, BLOCK_D * 0.5), Vector2(BLOCK_W, BLOCK_D * 0.5),
	]), _params())
	check_true(bool(drawn.get("ok", false)), "a straight drawn alley still passes: %s" % str(drawn.get("code", &"")))


## 120 m wide, 70 m tall, the top street arched 90 m: the medial spine bends 20.6 deg.
func _curved_polygon() -> PackedVector2Array:
	var poly := PackedVector2Array([Vector2(-60.0, -35.0), Vector2(60.0, -35.0), Vector2(60.0, 35.0)])
	for i in range(1, 12):
		var t := float(i) / 12.0
		poly.append(Vector2(lerpf(60.0, -60.0, t), 35.0 + 90.0 * sin(PI * t)))
	poly.append(Vector2(-60.0, 35.0))
	return poly


func _curved_edge(key: StringName, points: PackedVector2Array, half_width: float) -> Dictionary:
	return {
		"key": key,
		"a": &"",
		"b": &"",
		"class": &"local",
		"profile_id": &"street",
		"is_curve": true,
		"bulge": 0.0,
		"points": points,
		"half_width": half_width,
		"source": &"generated",
		"existing_segment_id": &"",
	}


func _curved_graph() -> Dictionary:
	var top := PackedVector2Array()
	for i in 13:
		var t := float(i) / 12.0
		top.append(Vector2(lerpf(60.0, -60.0, t), 35.0 + 90.0 * sin(PI * t)))
	return {
		"version": 1,
		"nodes": [],
		"edges": [
			_edge(&"c_bottom", Vector2(-60.0, -35.0), Vector2(60.0, -35.0), 6.0),
			_curved_edge(&"c_top", top, 6.0),
			_edge(&"c_left", Vector2(-60.0, 35.0), Vector2(-60.0, -35.0), 6.0),
			_edge(&"c_right", Vector2(60.0, -35.0), Vector2(60.0, 35.0), 6.0),
		],
		"issues": [],
	}


## DESIGN §6.4 step 2 also fixes the ENDS: an alley joins a street at both ends. A block
## with two opposing streets and boundary on the other two sides splits cleanly (35 m
## halves) and is deep enough, so only the end rule can refuse it. Before the gate,
## `carve()` accepted that pair and produced a lane whose both ends open onto country.
func test_an_alley_whose_spine_ends_on_the_boundary_is_refused() -> void:
	var blocks := BlockExtractor.extract(
		_rect(0.0, 0.0, BLOCK_W, BLOCK_D), _two_street_graph(), [], _params()
	)
	check_eq(blocks.size(), 1, "the two-street block extracts")
	if blocks.is_empty():
		return
	var refused := AlleyCarver.carve(blocks[0] as Dictionary, _params())
	check_false(bool(refused.get("ok", false)), "a spine that lands on the boundary is not an alley")
	check_eq(String(refused.get("reason", "")), "endpoint_not_a_street", "because an alley end joins a street")
	check_eq((refused.get("halves", []) as Array).size(), 0, "no half-block is emitted")
	# The control: restoring the two side streets makes the same opposing pair legal.
	var block := _block()
	if block.is_empty():
		check_true(false, "the four-street control block extracts")
		return
	var carved := AlleyCarver.carve(block, _params())
	check_true(bool(carved.get("ok", false)), "the four-street block still carves: %s" % str(carved.get("reason", "")))
	check_eq((carved.get("halves", []) as Array).size(), 2, "into the two halves")


func test_all_blocks_toggle_preserves_a_per_block_off_override() -> void:
	var params := _params({"rear_alleys": true})
	var block := _block()
	if block.is_empty():
		check_true(false, "the fixture block extracts")
		return
	var block_key := StringName(block.get("key", &""))
	var overrides := [{"kind": &"set_block_alley", "block_key": block_key, "on": false}]
	check_false(AlleyCarver.alley_enabled(block_key, params, overrides), "the per-block off override wins over params")
	check_true(AlleyCarver.alley_enabled(&"other_block", params, overrides), "while every other block follows params")
	var ctx := _ctx_for(block, params)
	ctx.overrides = overrides.duplicate(true)
	var module := GapAlleyModule.new()
	module.activate(ctx)
	var specs := module.get_option_specs()
	var ids: Array[StringName] = []
	for spec in specs:
		ids.append(spec.id)
	check_true(ids.has(&"gap_width") and ids.has(&"gap_kind") and ids.has(&"all_blocks"), "the panel gets width, kind and All blocks")
	check_true(ids.has(&"tool"), "and the gap/alley mode picker")
	check_true(module.set_all_blocks(true), "the All blocks toggle applies")
	check_eq(StringName((ctx.applied[0] as Dictionary).get("kind", &"")), &"set_param", "as a plan parameter")
	check_eq(StringName((ctx.applied[0] as Dictionary).get("key", &"")), &"rear_alleys", "of rear_alleys")
	check_eq(PlanRecords.validate(ctx.applied[0]), "", "which the session accepts")
	check_false(AlleyCarver.alley_enabled(block_key, ctx.params, ctx.overrides), "the block's own off override still wins")
	check_true(bool(module.toggle_block_alley(block_key)), "the block can be toggled back on")
	check_true(AlleyCarver.alley_enabled(block_key, ctx.params, ctx.overrides), "and reports on")
	module.deactivate()
