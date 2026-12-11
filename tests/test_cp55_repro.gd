extends "res://tests/TestCase.gd"
## CP5.5 follow-up (lane QA) - ONE exact fixture per bug, runnable on its own in seconds.
##
## `bash scripts/test.sh cp55_repro`    (this file only)
## `bash scripts/test.sh cp55_invariants` (the 2,400-case suite, unchanged)
##
## Every boundary below is the exact geometry the fuzz case used, with the arc bulges
## already clamped, so nothing here depends on the RNG, the runtime or another test.
## Tests only: no production file is touched. Each test PRINTS the offending block, lot
## and street keys and then asserts the invariant, so a failure names its own evidence.
##
## Bug 1: two block pieces overlap (lots overlap by up to 52 m2).
## Bug 2: Gate 4 refuses a valid plan over a 0.09-2.1 % coverage gap.
## Bug 3: a lot whose only frontage is the boundary has no street or alley access.
## Scenario 2: the alley plan the planner generates itself cannot be committed.

const PLAN_ID := &"cp55_repro"
## Fuzz case 0, the 7-edge curved boundary: [start, end, bulge_h] per edge, exact.
const EDGES_0 := [
	[Vector2(35.703, -9.184), Vector2(27.538, 21.427), 0.0],
	[Vector2(27.538, 21.427), Vector2(-10.625, 24.362), 1.805],
	[Vector2(-10.625, 24.362), Vector2(-21.464, 18.508), 1.324],
	[Vector2(-21.464, 18.508), Vector2(-25.168, -13.938), 0.0],
	[Vector2(-25.168, -13.938), Vector2(-13.330, -33.217), 3.029],
	[Vector2(-13.330, -33.217), Vector2(19.885, -30.125), 0.0],
	[Vector2(19.885, -30.125), Vector2(35.703, -9.184), 0.0],
]
## Fuzz case 3 (`_case_plan(3, "mixed", …)`, no arcs).
const EDGES_3 := [
	[Vector2(38.084, -11.075), Vector2(8.708, 34.729), 0.0],
	[Vector2(8.708, 34.729), Vector2(-11.892, 33.825), 0.0],
	[Vector2(-11.892, 33.825), Vector2(-30.469, -3.634), 0.0],
	[Vector2(-30.469, -3.634), Vector2(-16.212, -34.651), 0.0],
	[Vector2(-16.212, -34.651), Vector2(12.248, -36.417), 0.0],
	[Vector2(12.248, -36.417), Vector2(38.084, -11.075), 0.0],
]
## Fuzz case 113 (`_case_plan(113, "curving", …)`).
const EDGES_113 := [
	[Vector2(39.304, 9.590), Vector2(30.584, 24.265), 0.0],
	[Vector2(30.584, 24.265), Vector2(-6.645, 42.001), 0.0],
	[Vector2(-6.645, 42.001), Vector2(-37.522, 10.759), 0.0],
	[Vector2(-37.522, 10.759), Vector2(-30.082, -11.889), 0.0],
	[Vector2(-30.082, -11.889), Vector2(-15.765, -36.088), 0.0],
	[Vector2(-15.765, -36.088), Vector2(18.157, -26.657), 0.0],
	[Vector2(18.157, -26.657), Vector2(39.304, 9.590), 0.0],
]
## Fuzz case 163 (`_case_plan(163, "curving", …)`).
const EDGES_163 := [
	[Vector2(37.548, 7.767), Vector2(32.226, 25.320), 0.0],
	[Vector2(32.226, 25.320), Vector2(7.774, 39.598), 0.0],
	[Vector2(7.774, 39.598), Vector2(-22.947, 24.077), 0.0],
	[Vector2(-22.947, 24.077), Vector2(-34.810, 7.396), 0.0],
	[Vector2(-34.810, 7.396), Vector2(-25.738, -30.232), 0.0],
	[Vector2(-25.738, -30.232), Vector2(-3.074, -45.592), 0.0],
	[Vector2(-3.074, -45.592), Vector2(24.710, -36.842), 0.0],
	[Vector2(24.710, -36.842), Vector2(37.548, 7.767), 0.0],
]


# --- fixtures ---------------------------------------------------------------


func _plan(rows: Array, pattern: StringName, alleys: bool) -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = PLAN_ID
	plan.name = "CP5.5 repro"
	for row in rows:
		var edge := CommunityEdge.new()
		edge.start = row[0]
		edge.end = row[1]
		edge.bulge_h = float(row[2])
		plan.edges.append(edge)
	var entry := EntryNode.new()
	entry.id = &"entry_road"
	entry.edge_index = 0
	entry.t_along_edge = 0.5
	entry.mode = EntryNode.Mode.ROAD
	plan.entries.append(entry)
	plan.params.pattern = pattern
	plan.params.seed = 0
	plan.params.rear_alleys = alleys
	plan.params.perimeter_street = false
	plan.sanitise()
	return plan


## The rectangle release scenario 2 uses: 140 x 100 m, grid, rear alleys on.
func _scenario_two_plan() -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = PLAN_ID
	plan.name = "Scenario 2"
	var corners := [
		Vector2(-70.0, -50.0), Vector2(70.0, -50.0), Vector2(70.0, 50.0), Vector2(-70.0, 50.0),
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
	plan.params.pattern = &"grid"
	plan.params.seed = 9
	plan.params.rear_alleys = true
	plan.params.greenway = true
	plan.sanitise()
	return plan


## A plain rectangle, the supported shape: used by the positive control.
## A plain rectangle. `entries` is a list of `[edge_index, t]` road entries.
func _rectangle_plan(width: float, depth: float, pattern: StringName, alleys: bool,
	entries: Array = [[0, 0.5]], greenway := true, perimeter := false,
	seed_value := 1) -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = PLAN_ID
	plan.name = "Control"
	var corners := [
		Vector2(-width * 0.5, -depth * 0.5), Vector2(width * 0.5, -depth * 0.5),
		Vector2(width * 0.5, depth * 0.5), Vector2(-width * 0.5, depth * 0.5),
	]
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		plan.edges.append(edge)
	for index in entries.size():
		var entry := EntryNode.new()
		entry.id = &"entry_road_%d" % index
		entry.edge_index = int((entries[index] as Array)[0])
		entry.t_along_edge = float((entries[index] as Array)[1])
		entry.mode = EntryNode.Mode.ROAD
		plan.entries.append(entry)
	plan.params.pattern = pattern
	plan.params.seed = seed_value
	plan.params.rear_alleys = alleys
	plan.params.greenway = greenway
	plan.params.perimeter_street = perimeter
	plan.sanitise()
	return plan


## S2-COMMIT fixture: the exact connected setup measured in
## `agent-runs/community-planner/wave-5/S2-PLAYABLE.report.md` §1 — 200 x 120 m, one ROAD
## entry on edge 0 at t = 0.5, a drawn 25-street grid with shared coordinate-derived nodes,
## and every generated `g:` edge deleted. Two 60 x 60 m cells front streets on all four
## sides, so each carries a real rear alley.
const S2_GRID_XS := [-100.0, -76.0, -4.0, 0.0, 4.0, 76.0, 100.0]
const S2_GRID_VERTICALS := [-76.0, -4.0, 4.0, 76.0]
const S2_GRID_YS := [-60.0, -36.0, 36.0, 60.0]
const ALLEY_END_TOL_M := 4.0


func _s2_node_key(point: Vector2) -> StringName:
	return StringName("m:node:%d_%d" % [int(round(point.x * 10.0)), int(round(point.y * 10.0))])


func _s2_street_record(key: StringName, a: StringName, a_pos: Vector2,
		b: StringName, b_pos: Vector2) -> Dictionary:
	return {
		"kind": &"add_edge", "key": key, "a": a, "b": b,
		"class": &"local", "profile_id": &"street", "is_curve": false, "bulge": 0.0,
		"a_pos": a_pos, "a_kind": &"junction", "b_pos": b_pos, "b_kind": &"junction",
	}


func _s2_playable_plan() -> CommunityPlan:
	var plan := _rectangle_plan(200.0, 120.0, &"grid", true, [[0, 0.5]], false, false, 9)
	plan.id = &"cp55_s2_playable"
	plan.name = "Scenario 2 playable"
	var base := _evaluate(plan)
	var entry_key := &""
	for raw in (base.get("street_graph", {}) as Dictionary).get("nodes", []) as Array:
		var node: Dictionary = raw
		if StringName(str(node.get("kind", &""))) == &"entry":
			entry_key = StringName(str(node.get("key", &"")))
	check_true(entry_key != &"", "S2: the ROAD entry produces an entry node")
	var records: Array[Dictionary] = []
	var index := 0
	for y in [-36.0, 36.0]:
		for i in S2_GRID_XS.size() - 1:
			var a := Vector2(S2_GRID_XS[i], y)
			var b := Vector2(S2_GRID_XS[i + 1], y)
			records.append(_s2_street_record(StringName("m:edge:%d" % index),
				_s2_node_key(a), a, _s2_node_key(b), b))
			index += 1
	for x in S2_GRID_VERTICALS:
		for i in S2_GRID_YS.size() - 1:
			var a := Vector2(x, S2_GRID_YS[i])
			var b := Vector2(x, S2_GRID_YS[i + 1])
			records.append(_s2_street_record(StringName("m:edge:%d" % index),
				_s2_node_key(a), a, _s2_node_key(b), b))
			index += 1
	records.append(_s2_street_record(StringName("m:edge:%d" % index), entry_key,
		Vector2(0.0, -60.0), _s2_node_key(Vector2(0.0, -36.0)), Vector2(0.0, -36.0)))
	for raw in (base.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		var edge: Dictionary = raw
		var key := StringName(str(edge.get("key", &"")))
		if String(key).begins_with("g:"):
			records.append({"kind": &"delete_edge", "key": key})
	plan.overrides.assign(records)
	return plan


func _snapshot(plan: CommunityPlan) -> Dictionary:
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	return snapshot


func _evaluate(plan: CommunityPlan) -> Dictionary:
	return PlanEvaluator.evaluate(_snapshot(plan))


func _world(plan_id: StringName = PLAN_ID) -> Dictionary:
	return {
		"bounds": Rect2(-2000.0, -2000.0, 4000.0, 4000.0),
		"plan_id": plan_id,
		"lot_width_m": 15.2,
		"lot_depth_m": 33.5,
		"communities": [],
		"community_polygons": [],
		"parcel_polygons": [],
		"parcel_ids": [],
		"exclude_parcel_ids": [],
	}


# --- readers ----------------------------------------------------------------


func _lots_of_block(result: Dictionary, block_key: StringName) -> Array:
	var out: Array = []
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("block_key", &""))) == block_key:
			out.append(lot)
	return out


func _block_of(result: Dictionary, block_key: StringName) -> Dictionary:
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		if StringName(str(block.get("key", &""))) == block_key:
			return block
	return {}


func _distance_to_outline(point: Vector2, polygon: PackedVector2Array) -> float:
	var best := INF
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		best = minf(best, point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)))
	return best


## Street keys whose midpoint lies on this block's outline, so a failure can name the
## roads that bound it.
func _bounds_edges(result: Dictionary, block_key: StringName) -> Array[String]:
	var out: Array[String] = []
	var block := _block_of(result, block_key)
	var polygon: PackedVector2Array = block.get("polygon", PackedVector2Array())
	if polygon.size() < 3:
		return out
	var graph: Dictionary = result.get("street_graph", {})
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var middle := points[points.size() / 2]
		if _distance_to_outline(middle, polygon) <= 1.5:
			out.append("%s (%s)" % [str(edge.get("key", &"")), str(edge.get("class", &""))])
	return out


## A block's land is its outer ring MINUS its holes; the ring around a carved block is a
## legitimate block. Any positive-area overlap of the NET areas is a bug, no tolerance.
func _block_net_pieces(block: Dictionary) -> Array[PackedVector2Array]:
	var pieces: Array[PackedVector2Array] = [LotTiler.block_polygon(block)]
	for hole in LotTiler.block_holes(block):
		var next: Array[PackedVector2Array] = []
		for piece in pieces:
			for piece_out in Geometry2D.clip_polygons(piece, hole):
				if absf(Geom2D.signed_area(piece_out)) > 1e-6:
					next.append(piece_out)
		pieces = next
	return pieces


func _block_overlaps(result: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var blocks: Array = result.get("blocks", [])
	for i in blocks.size():
		for j in range(i + 1, blocks.size()):
			var left := _block_net_pieces(blocks[i] as Dictionary)
			var right := _block_net_pieces(blocks[j] as Dictionary)
			var area := 0.0
			for a in left:
				for b in right:
					for piece in Geometry2D.intersect_polygons(a, b):
						area += absf(Geom2D.signed_area(piece))
			if area > 1e-6:
				out.append("%s x %s = %.4f m2" % [
					str((blocks[i] as Dictionary).get("key", &"")),
					str((blocks[j] as Dictionary).get("key", &"")), area,
				])
	return out


func _lot_overlaps(result: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var lots: Array = result.get("lots", [])
	for i in lots.size():
		for j in range(i + 1, lots.size()):
			var a: PackedVector2Array = (lots[i] as Dictionary).get("polygon", PackedVector2Array())
			var b: PackedVector2Array = (lots[j] as Dictionary).get("polygon", PackedVector2Array())
			if a.size() < 3 or b.size() < 3:
				continue
			var area := 0.0
			for piece in Geometry2D.intersect_polygons(a, b):
				area += absf(Geom2D.signed_area(piece))
			if area > 0.01:
				out.append("%s x %s = %.2f m2" % [
					str((lots[i] as Dictionary).get("key", &"")),
					str((lots[j] as Dictionary).get("key", &"")), area,
				])
	return out


## The shipped land oracle, split so a failure names its claim: coverage (the block is
## the sum of its items), overlaps (two items of the block overlap), outside (an item on
## outside or RESERVED land - `in_hole` / `outside_block`), untyped (uncovered/unknown).
func _land_rows(result: Dictionary) -> Dictionary:
	var out := {"coverage": [] as Array[String], "overlaps": [] as Array[String],
		"outside": [] as Array[String], "untyped": [] as Array[String]}
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var block_key := StringName(str(block.get("key", &"")))
		var rows := _lots_of_block(result, block_key)
		if rows.is_empty():
			(out["coverage"] as Array[String]).append("%s has no lots" % str(block_key))
			continue
		var coverage := LotTiler.check_coverage(block, rows)
		if not bool(coverage.get("ok", false)):
			(out["coverage"] as Array[String]).append("%s off by %.4f" % [
				str(block_key), float(coverage.get("area_error_ratio", 0.0)),
			])
		for row in coverage.get("overlaps", []) as Array:
			(out["overlaps"] as Array[String]).append("%s items %d x %d by %.2f m2" % [
				str(block_key), int((row as Dictionary).get("a", -1)),
				int((row as Dictionary).get("b", -1)),
				float((row as Dictionary).get("area_m2", 0.0)),
			])
		for row in coverage.get("outside", []) as Array:
			(out["outside"] as Array[String]).append("%s (%s) by %.2f m2" % [
				str((row as Dictionary).get("key", &"")),
				str((row as Dictionary).get("reason", &"")),
				float((row as Dictionary).get("area_m2", 0.0)),
			])
		for row in coverage.get("untyped", []) as Array:
			(out["untyped"] as Array[String]).append("%s %s %.2f m2" % [
				str(block_key), str((row as Dictionary).get("reason", &"")),
				float((row as Dictionary).get("area_m2", 0.0)),
			])
	return out


func _access_rows(result: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &"lot"))) != &"lot":
			continue
		if StringName(str(lot.get("access_edge", &""))) != &"":
			continue
		if StringName(str(lot.get("frontage_edge", &""))) != &"":
			continue
		# The stretches are the authority: a lost frontage tie-break is not lost access.
		var served := false
		for stretch in lot.get("frontage_stretches", []) as Array:
			if stretch is Dictionary \
					and StringName(str((stretch as Dictionary).get("edge_key", &""))) != &"":
				served = true
				break
		if served:
			continue
		out.append("%s (block %s, corner=%s, stretches=%s)" % [
			str(lot.get("key", &"")), str(lot.get("block_key", &"")),
			str(lot.get("corner", false)), var_to_str(lot.get("frontage_stretches", [])),
		])
	return out


func _print_rows(label: String, rows: Array[String]) -> void:
	print("%s: %d" % [label, rows.size()])
	for index in mini(rows.size(), 6):
		print("  %s" % rows[index])


# --- Bug 1 ----------------------------------------------------------------


func test_bug_one_two_blocks_overlap_on_a_curved_boundary() -> void:
	var plan := _plan(EDGES_0, &"curving", false)
	# Snapshot the inputs BEFORE evaluating: the comparison must be against the same
	# plan the evaluation saw, and evaluation must not mutate it.
	var inputs := var_to_str(_snapshot(plan))
	var result := _evaluate(plan)
	check_eq(var_to_str(_snapshot(plan)), inputs, "BUG 1: evaluation leaves its inputs untouched")
	var blocks := _block_overlaps(result)
	var lots := _lot_overlaps(result)
	_print_rows("BUG 1 block overlaps", blocks)
	_print_rows("BUG 1 lot overlaps", lots)
	check_eq(blocks.size(), 0, "BUG 1: no two blocks overlap on the curved fixture")
	check_eq(lots.size(), 0, "BUG 1: no two lots overlap on the curved fixture")
	# The alley split of the same boundary nests a half-block inside its parent.
	var split_plan := _plan(EDGES_0, &"curving", true)
	var split_inputs := var_to_str(_snapshot(split_plan))
	var split := _evaluate(split_plan)
	check_eq(var_to_str(_snapshot(split_plan)), split_inputs, "BUG 1: the split plan is untouched")
	var nested := _block_overlaps(split)
	_print_rows("BUG 1 alley-split block overlaps", nested)
	check_eq(nested.size(), 0, "BUG 1: the alley split does not nest a block in its parent")


# --- Bug 2 ----------------------------------------------------------------


func test_bug_two_gate_four_refuses_a_sub_percent_coverage_gap() -> void:
	var plan := _plan(EDGES_3, &"mixed", true)
	var inputs := var_to_str(_snapshot(plan))
	var result := _evaluate(plan)
	check_eq(var_to_str(_snapshot(plan)), inputs, "BUG 2: evaluation leaves its inputs untouched")
	var land := _land_rows(result)
	_print_rows("BUG 2 coverage", land["coverage"])
	_print_rows("BUG 2 block overlaps", land["overlaps"])
	_print_rows("BUG 2 outside/reserved land", land["outside"])
	_print_rows("BUG 2 untyped/uncovered", land["untyped"])
	check_eq((land["coverage"] as Array).size(), 0, "BUG 2: every block of the mixed fixture is fully covered")
	check_eq((land["outside"] as Array).size(), 0, "BUG 2: no lot sits on outside or reserved land")
	check_eq((land["overlaps"] as Array).size(), 0, "BUG 2: no two items of a block overlap")


## The exact release scenario 2 failure: the alley plan the planner generates itself is
## refused, and the refusal names the block, its lots and the streets that bound it.
func test_scenario_two_alley_plan_is_refused_and_names_its_parts() -> void:
	var plan := _scenario_two_plan()
	var result := _evaluate(plan)
	var issues := ValidationGates.run(result, _world())
	var blocking: Array[Dictionary] = ValidationGates.blocking(issues)
	print("scenario 2 blocking issues: ", blocking.size())
	for issue in blocking:
		print("  %s: %s (target %s)" % [
			str(issue.get("code", &"")), str(issue.get("reason", "")),
			str(issue.get("target_key", &"")),
		])
	var named: Array[String] = []
	for issue in blocking:
		if StringName(str(issue.get("code", &""))) != &"coverage_incomplete":
			continue
		var block_key := StringName(str(issue.get("target_key", &"")))
		var block := _block_of(result, block_key)
		var polygon: PackedVector2Array = block.get("polygon", PackedVector2Array())
		var rows := _lots_of_block(result, block_key)
		var lot_area := 0.0
		var lot_keys: Array[String] = []
		for lot in rows:
			lot_area += float((lot as Dictionary).get("area_m2", 0.0))
			lot_keys.append(str((lot as Dictionary).get("key", &"")))
		named.append("%s area=%.2f m2 alley=%s lots=%d lot_area=%.2f gap=%.2f m2" % [
			str(block_key), absf(Geom2D.signed_area(polygon)),
			str(block.get("alley", false)), rows.size(), lot_area,
			absf(Geom2D.signed_area(polygon)) - lot_area,
		])
		named.append("  lots: %s" % ", ".join(lot_keys))
		named.append("  bounding streets: %s" % ", ".join(_bounds_edges(result, block_key)))
	_print_rows("scenario 2 coverage", named)
	check_eq(blocking.size(), 0, "scenario 2: the generated alley plan raises no blocking issue")


# --- Bug 3 ----------------------------------------------------------------


## The supported control: a clean block passes every land claim, and two real providers
## (communities + parcels) round trip through one save. If this ever fails, the yardstick
## above is wrong, not the product.
## KNOWN RED (owner CP2.2 `BlockExtractor`): the clean-block half of the positive
## control does NOT pass on the measured tree. Every generated plan tried - a plain
## two-entry 150 x 150 with a perimeter street, and the shipped `garden_suburb` preset -
## lists blocks whose outer rings overlap (all with `holes = 0`), so the same land is
## tiled twice. Block coverage and outside land are clean in the perimeter variant, which
## is what makes the crossing the root: each block is fully tiled, so their lots collide.
func test_known_red_clean_block_still_crosses_its_own_blocks() -> void:
	# Diagnostic, not the control: one entry on a 140 x 90 rectangle. Kept because it
	# shows the same 111.25 m2 `in_hole` commons as scenario 2.
	var single := _rectangle_plan(140.0, 90.0, &"grid", false)
	var single_result := _evaluate(single)
	var single_land := _land_rows(single_result)
	_print_rows("control A (one entry) coverage", single_land["coverage"])
	_print_rows("control A (one entry) outside/reserved", single_land["outside"])
	_print_rows("control A (one entry) block crossings", _block_overlaps(single_result))

	# Which knob turns it red: greenway and perimeter street each in turn.
	for variant in [
		["B greenway", true, false], ["C no greenway", false, false], ["D perimeter", true, true],
	]:
		var probe := _rectangle_plan(150.0, 150.0, &"grid", false, [[0, 0.3], [2, 0.7]],
			bool(variant[1]), bool(variant[2]))
		var probe_result := _evaluate(probe)
		var probe_land := _land_rows(probe_result)
		print("variant %s: crossings=%d coverage=%d outside=%d untyped=%d overlaps=%d" % [
			str(variant[0]), _block_overlaps(probe_result).size(),
			(probe_land["coverage"] as Array).size(), (probe_land["outside"] as Array).size(),
			(probe_land["untyped"] as Array).size(), (probe_land["overlaps"] as Array).size(),
		])

	# The shipped presets are the other supported shape; print them as diagnostics.
	if ResourceLoader.exists("res://systems/community/generation/PresetLibrary.gd"):
		var library := load("res://systems/community/generation/PresetLibrary.gd") as GDScript
		var applied: Dictionary = library.call("apply", &"garden_suburb",
			PlanParams.default_dict(), library.call("canonical_boundary"))
		var preset_snapshot: Dictionary = library.call("canonical_snapshot",
			applied["params"], applied["zones"])
		preset_snapshot["revision"] = 1
		var preset_result := PlanEvaluator.evaluate(preset_snapshot)
		var preset_land := _land_rows(preset_result)
		print("preset garden_suburb: crossings=%d coverage=%d outside=%d untyped=%d overlaps=%d" % [
			_block_overlaps(preset_result).size(),
			(preset_land["coverage"] as Array).size(), (preset_land["outside"] as Array).size(),
			(preset_land["untyped"] as Array).size(), (preset_land["overlaps"] as Array).size(),
		])

	# The supported control: the canonical two-entry district WITH its perimeter street.
	var plan := _rectangle_plan(150.0, 150.0, &"grid", false, [[0, 0.3], [2, 0.7]], true, true)
	var inputs := var_to_str(_snapshot(plan))
	var result := _evaluate(plan)
	check_eq(var_to_str(_snapshot(plan)), inputs, "control: evaluation leaves its inputs untouched")
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		print("control block %s holes=%d" % [
			str(block.get("key", &"")), LotTiler.block_holes(block).size(),
		])
	_print_rows("control block crossings", _block_overlaps(result))
	print("control blocks=%d lots=%d" % [
		(result.get("blocks", []) as Array).size(), (result.get("lots", []) as Array).size(),
	])
	check_eq(_block_overlaps(result).size(), 0, "KNOWN RED: a clean plan crosses no blocks")
	var land := _land_rows(result)
	_print_rows("control coverage", land["coverage"])
	_print_rows("control outside/reserved", land["outside"])
	check_eq((land["coverage"] as Array).size(), 0, "KNOWN RED: every block of a clean plan is covered")
	check_eq((land["overlaps"] as Array).size(), 0, "KNOWN RED: no two items of a block overlap")
	check_eq((land["outside"] as Array).size(), 0, "KNOWN RED: no lot is on outside or reserved land")
	check_eq((land["untyped"] as Array).size(), 0, "KNOWN RED: nothing is untyped or uncovered")


## The supported positive control that DOES pass: two real providers round trip through
## one save. If this ever fails, the save yardstick is wrong, not the product.
func test_positive_control_two_provider_save() -> void:
	var registry := CommunityRegistry.new()
	get_tree_root().add_child(registry)
	var parcels := ParcelManager.new()
	get_tree_root().add_child(parcels)
	SaveService.register_provider(&"communities", registry)
	var stored := _rectangle_plan(60.0, 40.0, &"grid", false)
	stored.id = &"control_plan"
	stored.is_committed = true
	check_true(registry.add(stored), "the control plan enters the registry")
	var parcel := ZoneParcel.new()
	parcel.id = Ids.next(&"parcel")
	parcel.assign_polygon(PackedVector2Array([
		Vector2(300.0, 300.0), Vector2(320.0, 300.0), Vector2(320.0, 320.0), Vector2(300.0, 320.0),
	]), 0.0)
	parcel.lot_key = &"control_plan/lot_0"
	check_true(parcels.insert_parcel_at(-1, parcel), "the control parcel enters the manager")
	var before_communities := var_to_str(registry.save_state())
	var before_parcels := var_to_str(parcels.save_state())
	var game := SaveService.collect_save()
	check_false(game.get_section(&"communities").is_empty(), "the communities provider writes a section")
	check_false(game.get_section(&"parcels").is_empty(), "the parcels provider writes a section")
	registry.clear()
	parcels.clear()
	check_eq(SaveService.apply_save(game), OK, "the two-provider save applies cleanly")
	check_eq(var_to_str(registry.save_state()), before_communities, "the communities section round trips")
	check_eq(var_to_str(parcels.save_state()), before_parcels, "the parcels section round trips")
	SaveService.unregister_provider(&"communities", registry)
	for node in [registry, parcels]:
		var parent := (node as Node).get_parent()
		if parent != null:
			parent.remove_child(node)
		(node as Node).free()


func test_bug_three_lots_with_no_street_or_alley_access() -> void:
	var plan_113 := _plan(EDGES_113, &"curving", false)
	var inputs_113 := var_to_str(_snapshot(plan_113))
	var result_113 := _evaluate(plan_113)
	check_eq(var_to_str(_snapshot(plan_113)), inputs_113, "BUG 3: case 113 inputs are untouched")
	var plan_163 := _plan(EDGES_163, &"curving", false)
	var inputs_163 := var_to_str(_snapshot(plan_163))
	var result_163 := _evaluate(plan_163)
	check_eq(var_to_str(_snapshot(plan_163)), inputs_163, "BUG 3: case 163 inputs are untouched")
	var first := _access_rows(result_113)
	var second := _access_rows(result_163)
	_print_rows("BUG 3 access-less lots (fuzz case 113)", first)
	_print_rows("BUG 3 access-less lots (fuzz case 163)", second)
	check_eq(first.size(), 0, "BUG 3: every lot of case 113 has street or alley access")
	check_eq(second.size(), 0, "BUG 3: every lot of case 163 has street or alley access")


# --- release scenarios 2 and 3, isolated from the 2,400-case suite ---------
#
# These are the same fixtures, gates and strictness as `test_cp55_invariants.gd`
# (`test_release_scenario_two_alleys_and_garages` / `..._three_zones_paths_and_reload`),
# reproduced here so the commit path runs in SECONDS. The suite keeps its copies: this is
# a fast gate, not a replacement, and no assertion below is looser than the suite's.

const SCENARIO_START_BALANCE := 500_000_000
const SCENARIO_MIN_JUNCTION_DEG := 45.0
## Every refusal `AlleyCarver.carve()` / `validate_alley_line()` can emit. The 140 x 100
## coverage regression asserts the refusal is explicit by pinning it to this shipped set.
const S2_REFUSAL_CODES: Array[StringName] = [
	&"no_loop", &"no_opposing_frontages", &"no_spine", &"no_alley_band",
	&"split_not_clean", &"alley_too_shallow", &"no_block", &"too_short",
	&"endpoint_off_frontage", &"endpoint_not_a_street", &"alley_join_too_sharp",
	&"not_across_the_block", &"alley_sliver",
]

var _net: RoadNetwork = null
var _planner: RoadBatchPlanner = null
var _parcels: ParcelManager = null
var _registry: CommunityRegistry = null
var _previous_batch: Object = null
var _previous_parcels: Object = null
var _ids_before: Dictionary = {}


## The same world the full suite builds: a live road graph, a batch planner, the lot
## registry and the community registry, all fresh.
func _boot_world() -> void:
	_ids_before = Ids.snapshot()
	Ids.reset()
	GridManager.reset()
	EconomyManager.reset(SCENARIO_START_BALANCE)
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
	get_tree_root().add_child(_parcels)
	_registry = CommunityRegistry.new()
	get_tree_root().add_child(_registry)
	SaveService.register_provider(&"communities", _registry)


func _shutdown_world() -> void:
	SaveService.unregister_provider(&"communities", _registry)
	ServiceLocator.unregister(&"road_batch", _planner)
	ServiceLocator.unregister(&"parcels", _parcels)
	ServiceLocator.unregister(&"parcels")
	if _previous_batch != null:
		ServiceLocator.register(&"road_batch", _previous_batch)
	if _previous_parcels != null:
		ServiceLocator.register(&"parcels", _previous_parcels)
	for node in [_net, _parcels, _registry]:
		if node == null or not is_instance_valid(node):
			continue
		var parent := (node as Node).get_parent()
		if parent != null:
			parent.remove_child(node)
		(node as Node).free()
	RoadService.set_network(null)
	CommandStack.clear()
	Ids.restore(_ids_before)


## Commit the plan and return every stage's verdict, so a refusal names its stage.
func _commit(plan: CommunityPlan, evaluation: Dictionary) -> Dictionary:
	var prepared := CommunityTransaction.prepare(plan, evaluation, _world(plan.id))
	var issues: Array = prepared.get("issues", [])
	var blocking := ValidationGates.blocking(issues)
	var out := {
		"stage": "prepare",
		"ok": false,
		"reason": str(prepared.get("reason", "")),
		"prepared": prepared,
		"blocking": blocking,
		"quote": prepared.get("quote", {}),
	}
	print("  stage=prepare ok=%s counts=%s reason='%s'" % [
		str(bool(prepared.get("ok", false))), var_to_str(prepared.get("counts", {})),
		str(prepared.get("reason", "")),
	])
	for index in mini(blocking.size(), 4):
		var issue: Dictionary = blocking[index]
		print("    blocking[%d] code=%s gate=%s target=%s reason='%s'" % [
			index, str(issue.get("code", &"")), str(issue.get("gate", &"")),
			str(issue.get("target_key", &"")), str(issue.get("reason", "")),
		])
	if not bool(prepared.get("ok", false)):
		return out
	var command := CommunityCommitCommand.new()
	command.plan = plan
	command.prepared = prepared
	command.registry = _registry
	var committed := CommandStack.commit(command)
	out["stage"] = "commit"
	out["ok"] = committed
	out["reason"] = command.get_last_refusal()
	out["command"] = command
	print("  stage=commit ok=%s refusal='%s'" % [str(committed), str(command.get_last_refusal())])
	return out


func _outward(points: PackedVector2Array, from_start: bool) -> Vector2:
	var origin := points[0] if from_start else points[points.size() - 1]
	var probe := Vector2.ZERO
	var walked := 0.0
	for i in range(1, points.size()):
		var index := i if from_start else points.size() - 1 - i
		var previous := index - 1 if from_start else index + 1
		walked += points[previous].distance_to(points[index])
		probe = points[index]
		if walked >= 2.5:
			break
	if probe.distance_squared_to(origin) < 0.0001:
		return Vector2.ZERO
	return (probe - origin).normalized()


## Gate 3, measured the way the suite measures it: the narrowest angle between two
## departures at one street node.
func _min_junction_angle(graph: Dictionary) -> float:
	var departures: Dictionary = {}
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var a_dir := _outward(points, true)
		var b_dir := _outward(points, false)
		if a_dir.length_squared() > 0.0:
			departures[edge["a"]] = departures.get(edge["a"], []) + [a_dir]
		if b_dir.length_squared() > 0.0:
			departures[edge["b"]] = departures.get(edge["b"], []) + [b_dir]
	var worst := 180.0
	for key in departures.keys():
		var rows: Array = departures[key]
		for i in rows.size():
			for j in range(i + 1, rows.size()):
				var left: Vector2 = rows[i]
				var right: Vector2 = rows[j]
				worst = minf(worst, rad_to_deg(acos(clampf(left.dot(right), -1.0, 1.0))))
	return worst


## Gate 3 connectivity, measured the way `AlleyCarver.validate_alley_line()` measures it:
## both alley ends must land on a frontage. A frontage is the surface of a street/alley
## band (`half_width` from its centreline), so the surface distance is the centreline
## distance minus that half width; the post-carve block outline is trimmed by the alley's
## own half width at the mouth, which is why the ring alone reads a 3 m "gap" there.
## Walk and bike edges are not streets; an alley end may land on another alley.
func _alley_end_failures(result: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var edges: Array = (result.get("street_graph", {}) as Dictionary).get("edges", [])
	for raw in edges:
		var alley: Dictionary = raw
		if StringName(str(alley.get("class", &""))) != &"alley":
			continue
		var alley_key := StringName(str(alley.get("key", &"")))
		var points: PackedVector2Array = alley.get("points", PackedVector2Array())
		if points.size() < 2:
			out.append("alley %s has no centreline" % str(alley_key))
			continue
		for raw_end in [points[0], points[points.size() - 1]]:
			var endpoint: Vector2 = raw_end
			var best := INF
			var best_key := "-"
			for other_raw in edges:
				var other: Dictionary = other_raw
				if StringName(str(other.get("key", &""))) == alley_key:
					continue
				var other_class := StringName(str(other.get("class", &"")))
				if other_class == &"walk" or other_class == &"bike":
					continue
				var line: PackedVector2Array = other.get("points", PackedVector2Array())
				var half := maxf(float(other.get("half_width", 0.0)), 0.0)
				for index in maxi(line.size() - 1, 0):
					var closest := Geometry2D.get_closest_point_to_segment(endpoint, line[index], line[index + 1])
					var distance := maxf(endpoint.distance_to(closest) - half, 0.0)
					if distance < best:
						best = distance
						best_key = str(other.get("key", &""))
			if best > ALLEY_END_TOL_M:
				out.append("alley %s end %s is %.2f m from the nearest street surface (%s)" % [
					str(alley_key), str(endpoint.round()), best, best_key,
				])
	return out


## DESIGN §8: `rear_alley` is required exactly for a lot whose ACCESS is an alley
## (`a:` key) and is never allowed on a street lot. Alley-fronting lots are not asserted.
func _alley_garage_rows(result: Dictionary) -> Dictionary:
	var out := {"alley_lots": 0, "wrong": [] as Array[String], "samples": [] as Array[String]}
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &"lot"))) != &"lot":
			continue
		var access := StringName(str(lot.get("access_edge", &"")))
		var frontage := StringName(str(lot.get("frontage_edge", &"")))
		var garage := StringName(str(lot.get("garage", &"")))
		if String(frontage).begins_with("a:") or bool(lot.get("pinned", false)):
			continue
		if String(access).begins_with("a:"):
			out["alley_lots"] = int(out["alley_lots"]) + 1
			if (out["samples"] as Array[String]).size() < 3:
				(out["samples"] as Array[String]).append("%s block=%s access=%s garage=%s" % [
					str(lot.get("key", &"")), str(lot.get("block_key", &"")),
					str(access), str(garage),
				])
			if garage != &"rear_alley":
				(out["wrong"] as Array[String]).append("alley lot %s reports '%s'" % [
					str(lot.get("key", &"")), str(garage),
				])
		elif garage == &"rear_alley":
			(out["wrong"] as Array[String]).append("street lot %s reports rear_alley" % [
				str(lot.get("key", &"")),
			])
	return out


## Scenario 2 coverage regression (DESIGN §13): the original 140 x 100 m, one-entry
## diagnostic. Its single block has no opposing street frontage, so the carver refuses
## the alley. This test asserts the WHOLE chain after that refusal, because that is the
## coverage the release needs: the plan still commits cleanly, the refusal is an explicit
## shipped code, no alley edge or alley-access lot exists, no lot or parcel invents
## `garage = rear_alley`, and the real committed parcels keep the garages their lots
## evaluated with. It deliberately does NOT assert that an alley appears: inventing one
## would weaken the regression, and the release fixture (S2-R2) is a separate test.
func test_scenario_two_rear_alley_commit() -> void:
	_boot_world()
	var plan := _scenario_two_plan()
	plan.id = &"cp55_scenario_2_repro"
	var inputs := var_to_str(_snapshot(plan))
	var evaluation := _evaluate(plan)
	check_eq(var_to_str(_snapshot(plan)), inputs, "scenario 2: evaluation leaves its inputs untouched")
	var alley_blocks := 0
	for raw in evaluation.get("blocks", []) as Array:
		if bool((raw as Dictionary).get("alley", false)):
			alley_blocks += 1
	var alley_edges: Array[String] = []
	for raw in (evaluation.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		var edge: Dictionary = raw
		if StringName(str(edge.get("class", &""))) == &"alley":
			alley_edges.append(str(edge.get("key", &"")))
	var refusal_codes: Array[String] = []
	for raw in evaluation.get("issues", []) as Array:
		var issue: Dictionary = raw
		if StringName(str(issue.get("code", &""))) == &"alley_refused":
			refusal_codes.append(str(issue.get("reason", "")))
	print("scenario 2: alley_blocks=%d alley_edges=%s refusals=%s blocks=%d lots=%d" % [
		alley_blocks, str(alley_edges), str(refusal_codes),
		(evaluation.get("blocks", []) as Array).size(),
		(evaluation.get("lots", []) as Array).size(),
	])
	# Context for a red: what each block is, and who owns the lots.
	for raw in evaluation.get("blocks", []) as Array:
		var block: Dictionary = raw
		var block_key := StringName(str(block.get("key", &"")))
		print("  block %s alley=%s area=%.1f m2 lots=%d alley_edges=%d" % [
			str(block_key), str(block.get("alley", false)),
			absf(Geom2D.signed_area(block.get("polygon", PackedVector2Array()))),
			_lots_of_block(evaluation, block_key).size(),
			(block.get("alley_edges", []) as Array).size(),
		])
	# The refusal is real and explicit, and nothing downstream invents an alley.
	check_true(refusal_codes.size() > 0, "scenario 2: the carve refusal is explicit")
	for code in refusal_codes:
		check_true(S2_REFUSAL_CODES.has(StringName(code)),
			"scenario 2: refusal code '%s' is a shipped carve refusal" % code)
	check_eq(alley_blocks, 0, "scenario 2: a refused carve leaves no block claiming an alley")
	check_eq(alley_edges.size(), 0, "scenario 2: a refused carve emits no alley edge")
	var alley_lots := 0
	var rear_garages := 0
	for raw in evaluation.get("lots", []) as Array:
		var lot: Dictionary = raw
		if String(str(lot.get("access_edge", &""))).begins_with("a:"):
			alley_lots += 1
		if StringName(str(lot.get("garage", &""))) == &"rear_alley":
			rear_garages += 1
	check_eq(alley_lots, 0, "scenario 2: no lot claims access from a nonexistent alley")
	check_eq(rear_garages, 0, "scenario 2: no lot invents a rear_alley garage")

	var outcome := _commit(plan, evaluation)
	check_true(bool(outcome.get("ok", false)),
		"scenario 2: the diagnostic neighbourhood commits (stopped at stage '%s': %s)" % [
			str(outcome.get("stage", "")), str(outcome.get("reason", "")),
		])
	var committed_rear := 0
	var committed_lots := 0
	var garage_by_lot: Dictionary = {}
	for raw in evaluation.get("lots", []) as Array:
		var lot: Dictionary = raw
		garage_by_lot[StringName(str(lot.get("key", &"")))] = StringName(str(lot.get("garage", &"")))
	var wrong_committed: Array[String] = []
	for parcel in _parcels.community_parcels(plan.id):
		committed_lots += 1
		if parcel.garage == &"rear_alley":
			committed_rear += 1
		var planned := StringName(str(garage_by_lot.get(parcel.lot_key, &"missing")))
		if planned != parcel.garage:
			wrong_committed.append("%s plan=%s parcel=%s" % [
				str(parcel.lot_key), str(planned), str(parcel.garage),
			])
	print("scenario 2: committed lots=%d rear_alley=%d" % [committed_lots, committed_rear])
	for row in wrong_committed:
		print("  scenario 2 committed garage: %s" % row)
	check_true(committed_lots > 0, "scenario 2: the committed plan registers lots")
	check_eq(committed_rear, 0, "scenario 2: no committed parcel invents garage = rear_alley")
	check_eq(wrong_committed.size(), 0,
		"scenario 2: every committed parcel keeps the garage its lot evaluated with")
	if bool(outcome.get("ok", false)):
		var total := int((outcome.get("quote", {}) as Dictionary).get("total_cents", 0))
		check_eq(EconomyManager.get_balance_cents(), SCENARIO_START_BALANCE - total,
			"scenario 2: the treasury paid the quote")
	_shutdown_world()


## S2-COMMIT: the exact tested connected fixture (S2-PLAYABLE.report.md §1). Asserts the
## real gates and the real release path, never a skip: Gate 2 (the ROAD entry node exists
## and the plan prepares), Gate 3 (no junction under 45°, both alley ends on the network),
## Gate 4 (land coverage per block), DESIGN §8 garages, then prepare/commit, the treasury
## charge, real parcel garages and the committed segment/parcel ids.
func test_s2_playable_alley_commit() -> void:
	_boot_world()
	var plan := _s2_playable_plan()
	var result := _evaluate(plan)
	var alley_edges: Array[String] = []
	for raw in (result.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		var edge: Dictionary = raw
		if StringName(str(edge.get("class", &""))) == &"alley":
			alley_edges.append(str(edge.get("key", &"")))
	var garages := _alley_garage_rows(result)
	var nonexistent_access: Array[String] = []
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		var access := String(str(lot.get("access_edge", &"")))
		if access.begins_with("a:") and not alley_edges.has(access):
			nonexistent_access.append("%s access=%s" % [str(lot.get("key", &"")), access])
	var angle := _min_junction_angle(result.get("street_graph", {}))
	var end_failures := _alley_end_failures(result)
	var coverage_bad: Array[String] = []
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var block_key := StringName(str(block.get("key", &"")))
		var coverage: Dictionary = LotTiler.check_coverage(block, _lots_of_block(result, block_key))
		if not bool(coverage.get("ok", false)):
			coverage_bad.append("%s overlaps=%d outside=%d" % [str(block_key),
				(coverage.get("overlaps", []) as Array).size(),
				(coverage.get("outside", []) as Array).size()])
	print("S2 playable: blocks=%d lots=%d alley_edges=%s angle=%.1f alley_lots=%d wrong_garage=%d ends=%d cover_bad=%d" % [
		(result.get("blocks", []) as Array).size(), (result.get("lots", []) as Array).size(),
		str(alley_edges), angle, int(garages["alley_lots"]),
		(garages["wrong"] as Array[String]).size(), end_failures.size(), coverage_bad.size(),
	])
	for row in garages["samples"] as Array[String]:
		print("  S2 lot: %s" % row)
	for row in garages["wrong"] as Array[String]:
		print("  S2 garage: %s" % row)
	for row in nonexistent_access:
		print("  S2 nonexistent access: %s" % row)
	for row in end_failures:
		print("  S2 alley end: %s" % row)
	for row in coverage_bad:
		print("  S2 coverage: %s" % row)
	check_true(alley_edges.size() >= 2,
		"S2: two distinct alley edges carve (got %d)" % alley_edges.size())
	check_true(angle >= SCENARIO_MIN_JUNCTION_DEG,
		"S2: Gate 3 holds, no junction under 45 degrees (%.1f)" % angle)
	check_eq(end_failures.size(), 0, "S2: every alley end lands on the street network")
	check_eq(coverage_bad.size(), 0, "S2: Gate 4 land coverage holds on every block")
	check_true(int(garages["alley_lots"]) > 0,
		"S2: at least one lot takes its access from an alley")
	check_eq(nonexistent_access.size(), 0,
		"S2: every alley access names a real alley edge")
	check_eq((garages["wrong"] as Array[String]).size(), 0,
		"S2: every unpinned alley-access lot reports garage = rear_alley")

	var outcome := _commit(plan, result)
	check_true(bool(outcome.get("ok", false)),
		"S2: the playable neighbourhood commits (stopped at stage '%s': %s)" % [
			str(outcome.get("stage", "")), str(outcome.get("reason", "")),
		])
	if not bool(outcome.get("ok", false)):
		_shutdown_world()
		return
	var total := int((outcome.get("quote", {}) as Dictionary).get("total_cents", 0))
	print("S2 playable: quote=%d balance=%d" % [total, EconomyManager.get_balance_cents()])
	check_eq(EconomyManager.get_balance_cents(), SCENARIO_START_BALANCE - total,
		"S2: the treasury paid the quote")
	var planned_garages: Dictionary = {}
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		planned_garages[StringName(str(lot.get("key", &"")))] = StringName(str(lot.get("garage", &"")))
	var committed_lots := 0
	var committed_rear := 0
	var wrong_committed: Array[String] = []
	for parcel in _parcels.community_parcels(plan.id):
		committed_lots += 1
		if parcel.garage == &"rear_alley":
			committed_rear += 1
		var planned := StringName(str(planned_garages.get(parcel.lot_key, &"missing")))
		if planned != parcel.garage:
			wrong_committed.append("%s plan=%s parcel=%s" % [
				str(parcel.lot_key), str(planned), str(parcel.garage),
			])
	print("S2 playable: committed lots=%d rear_alley=%d wrong=%d" % [
		committed_lots, committed_rear, wrong_committed.size(),
	])
	for row in wrong_committed:
		print("  S2 committed garage: %s" % row)
	check_true(committed_lots > 0, "S2: the commit registers lots")
	check_true(committed_rear > 0, "S2: committed alley lots report garage = rear_alley")
	check_eq(wrong_committed.size(), 0, "S2: every committed parcel keeps its evaluated garage")
	var committed := _registry.get_community(plan.id)
	check_true(committed != null, "S2: the community is in the registry")
	if committed != null:
		check_true(committed.key_to_segment_ids.size() > 0, "S2: the committed street map is recorded")
		check_true(committed.key_to_parcel_ids.size() > 0, "S2: the committed parcel map is recorded")
		for raw in _map_ids(committed.key_to_segment_ids):
			check_true(_net.get_segment(StringName(str(raw))) != null,
				"S2: committed street id %s resolves in the road network" % raw)
		for raw in _map_ids(committed.key_to_parcel_ids):
			check_true(_parcels.get_parcel(StringName(str(raw))) != null,
				"S2: committed parcel id %s resolves in the parcel manager" % raw)
	_shutdown_world()


## Scenario 3 (DESIGN §13): a road, a bike and a walk entry, zones, greenway paths, and a
## commit that survives a reload. Same rectangle (160 x 120 m), pattern `mixed`, seed 13.
func _scenario_three_plan() -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"cp55_scenario_3_repro"
	plan.name = "Scenario 3"
	var corners := [
		Vector2(-80.0, -60.0), Vector2(80.0, -60.0), Vector2(80.0, 60.0), Vector2(-80.0, 60.0),
	]
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		plan.edges.append(edge)
	for spec in [[&"entry_road", 0, EntryNode.Mode.ROAD], [&"entry_bike", 1, EntryNode.Mode.BIKE],
			[&"entry_walk", 2, EntryNode.Mode.WALK]]:
		var entry := EntryNode.new()
		entry.id = spec[0]
		entry.edge_index = int(spec[1])
		entry.t_along_edge = 0.5
		entry.mode = spec[2]
		plan.entries.append(entry)
	plan.params.pattern = &"mixed"
	plan.params.seed = 13
	plan.params.rear_alleys = false
	plan.params.greenway = true
	plan.sanitise()
	return plan


## Every id in a canonical key map, in map order, as Strings for messages.
func _map_ids(map: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for key in map.keys():
		for value in map[key] as Array:
			out.append(str(value))
	return out


func test_scenario_three_zoned_commit() -> void:
	_boot_world()
	var plan := _scenario_three_plan()
	var inputs := var_to_str(_snapshot(plan))
	var evaluation := _evaluate(plan)
	check_eq(var_to_str(_snapshot(plan)), inputs, "scenario 3: evaluation leaves its inputs untouched")
	check_eq((evaluation.get("entries", []) as Array).size(), 3, "scenario 3: three entries resolve")
	var angle := _min_junction_angle(evaluation.get("street_graph", {}))
	print("scenario 3: min junction angle=%.1f deg" % angle)
	check_true(angle >= SCENARIO_MIN_JUNCTION_DEG,
		"scenario 3: Gate 3 holds, no junction under 45 degrees (%.1f)" % angle)

	var outcome := _commit(plan, evaluation)
	check_true(bool(outcome.get("ok", false)),
		"scenario 3: the zoned neighbourhood commits (stopped at stage '%s': %s)" % [
			str(outcome.get("stage", "")), str(outcome.get("reason", "")),
		])
	if not bool(outcome.get("ok", false)):
		_shutdown_world()
		return
	var total := int((outcome.get("quote", {}) as Dictionary).get("total_cents", 0))
	check_eq(EconomyManager.get_balance_cents(), SCENARIO_START_BALANCE - total,
		"scenario 3: the treasury paid the quote")
	var committed := _registry.get_community(plan.id)
	check_true(committed != null, "scenario 3: the community is in the registry")
	if committed == null:
		_shutdown_world()
		return
	check_eq(committed.to_snapshot().get("entries", []).size(), 3,
		"scenario 3: three entries are recorded")
	check_true(committed.key_to_segment_ids.size() > 0, "scenario 3: the street map is recorded")
	check_true(committed.key_to_parcel_ids.size() > 0, "scenario 3: the parcel map is recorded")

	# Save, wipe, load: the store and the quote must come back exactly.
	# CP5.5 save review: compare the plan provider's canonical payload
	# (`to_snapshot()` is already String-keyed plain data), not `var_to_str()` of the
	# in-memory maps. Commit stores String keys and load restores StringName keys, so
	# `var_to_str()` prints the `&` prefix even though the dictionaries are equal; the
	# save format and the in-memory types are deliberately unchanged.
	var game := SaveService.collect_save()
	var segments_before: Dictionary = committed.to_snapshot().get("key_to_segment_ids", {})
	var parcels_before: Dictionary = committed.to_snapshot().get("key_to_parcel_ids", {})
	var segment_ids_before := _map_ids(segments_before)
	var parcel_ids_before := _map_ids(parcels_before)
	_registry.clear()
	_parcels.clear()
	var fresh := RoadNetwork.new()
	get_tree_root().add_child(fresh)
	RoadService.set_network(fresh)
	ServiceLocator.unregister(&"road_batch", _planner)
	var parent := _net.get_parent()
	if parent != null:
		parent.remove_child(_net)
	_net.free()
	_net = fresh
	_planner = RoadBatchPlanner.new(_net, RoadProfileLibrary.new(false))
	ServiceLocator.register(&"road_batch", _planner)
	CommandStack.clear()
	check_eq(SaveService.apply_save(game), OK, "scenario 3: the save applies cleanly")
	var stored := _registry.get_community(plan.id)
	check_true(stored != null, "scenario 3: the community survives the reload")
	if stored != null:
		var segments_after: Dictionary = stored.to_snapshot().get("key_to_segment_ids", {})
		var parcels_after: Dictionary = stored.to_snapshot().get("key_to_parcel_ids", {})
		check_eq(var_to_str(segments_after.keys()), var_to_str(segments_before.keys()),
			"scenario 3: the committed street map keys survive the reload, in order")
		check_eq(var_to_str(segments_after), var_to_str(segments_before),
			"scenario 3: the committed street map survives the reload")
		check_eq(segments_after, segments_before,
			"scenario 3: the committed street map is equal, key for key")
		check_eq(var_to_str(parcels_after.keys()), var_to_str(parcels_before.keys()),
			"scenario 3: the committed parcel map keys survive the reload, in order")
		check_eq(var_to_str(parcels_after), var_to_str(parcels_before),
			"scenario 3: the committed parcel map survives the reload")
		check_eq(parcels_after, parcels_before,
			"scenario 3: the committed parcel map is equal, key for key")
		# The ids must resolve from the providers that actually reloaded, not just match
		# inside the registry's own payload.
		for raw in segment_ids_before:
			check_true(_net.get_segment(StringName(str(raw))) != null,
				"scenario 3: reloaded street id %s resolves in the road network" % raw)
		for raw in parcel_ids_before:
			check_true(_parcels.get_parcel(StringName(str(raw))) != null,
				"scenario 3: reloaded parcel id %s resolves in the parcel manager" % raw)
		check_eq(stored.to_snapshot().get("entries", []).size(), 3,
			"scenario 3: three entries survive the reload")
		var requoted := int((PlanEvaluator.evaluate(stored.to_snapshot()).get("quote", {}) as Dictionary).get("total_cents", -1))
		print("scenario 3: quote=%d requoted=%d" % [total, requoted])
		check_eq(requoted, total, "scenario 3: the reloaded plan quotes what was charged")
	_shutdown_world()
