extends "res://tests/TestCase.gd"
## BC1.1 — the exterior footprint compiler. Fixtures are plain values, so this
## suite does not depend on BC1.2's draft model.
##
## Every expected polygon is written out by hand in plan space (x, z), so a
## failure names a real geometry disagreement instead of "looks different".

const BLOCK := ExteriorShapeKernel.SOURCE_BLOCK
const WALL := ExteriorShapeKernel.SOURCE_WALL
const HALF_WALL := ExteriorShapeKernel.SOURCE_HALF_WALL
const FENCE := ExteriorShapeKernel.SOURCE_FENCE


# --- fixtures ---------------------------------------------------------------


func _block(id: StringName, x0: float, z0: float, width: float, depth: float) -> Dictionary:
	return ExteriorShapeKernel.block_source(id, Rect2(x0, z0, width, depth))


func _segment(id: StringName, a: Vector2, b: Vector2, kind: StringName = WALL) -> Dictionary:
	return ExteriorShapeKernel.wall_source(id, a, b, kind)


func _compile(sources: Array) -> Dictionary:
	return ExteriorShapeKernel.compile(sources)


func _issue_codes(result: Dictionary) -> Array[StringName]:
	var codes: Array[StringName] = []
	for raw in result["issues"]:
		var issue: Dictionary = raw
		var code: StringName = issue["code"]
		if not codes.has(code):
			codes.append(code)
	return codes


func _expect_loop(loop: PackedVector2Array, expected: Array, label: String) -> void:
	check_eq(loop.size(), expected.size(), label + ": vertex count")
	if loop.size() != expected.size():
		return
	for i in expected.size():
		var want: Vector2 = expected[i]
		check_lt(loop[i].distance_to(want), 0.001, "%s: vertex %d is %s, want %s" % [label, i, loop[i], want])


func _has_span(result: Dictionary, a: Vector2, b: Vector2) -> bool:
	for raw in result["spans"]:
		var span: Dictionary = raw
		var start_pt: Vector2 = span["start"]
		var end_pt: Vector2 = span["end"]
		if (start_pt.distance_to(a) <= 0.001 and end_pt.distance_to(b) <= 0.001) \
			or (start_pt.distance_to(b) <= 0.001 and end_pt.distance_to(a) <= 0.001):
			return true
	return false


func _is_canonical_start(loop: PackedVector2Array) -> bool:
	var first := loop[0]
	for point in loop:
		if point.x < first.x - 0.000001:
			return false
		if absf(point.x - first.x) <= 0.000001 and point.y < first.y - 0.000001:
			return false
	return true


func _loop_text(loop: PackedVector2Array) -> String:
	var parts: PackedStringArray = []
	for point in loop:
		parts.append("%.3f,%.3f" % [point.x, point.y])
	return "[" + ";".join(parts) + "]"


## Order-sensitive text form of the whole result: every key a consumer reads,
## including issues, source_summary, components, open_spans and bounds.
func _result_signature(result: Dictionary) -> String:
	var parts: PackedStringArray = []
	parts.append("compiled=%s" % str(result["compiled"]))
	parts.append("envelope=%s" % str(result["has_envelope"]))
	parts.append("closed=%s" % str(result["is_closed"]))
	parts.append("area=%.6f" % float(result["area"]))
	var bounds: Rect2 = result["bounds"]
	parts.append("bounds=%.6f,%.6f,%.6f,%.6f" % [
		bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y
	])
	parts.append("orphans=%d" % int(result["orphan_courtyards"]))
	for loop in result["exterior_loops"]:
		parts.append("outer" + _loop_text(loop))
	for loop in result["courtyard_loops"]:
		parts.append("hole" + _loop_text(loop))
	for raw in result["components"]:
		var component: Dictionary = raw
		var component_ids: PackedStringArray = []
		for id in component["source_ids"]:
			component_ids.append(str(id))
		parts.append("component:%d:%.6f:%s:%s" % [
			int(component["index"]), float(component["area"]),
			str(component["has_walls"]), ",".join(component_ids)
		])
	for raw in result["spans"]:
		var span: Dictionary = raw
		var ids: PackedStringArray = []
		for raw_source in span["sources"]:
			var source: Dictionary = raw_source
			ids.append("%s:%s:%0.4f:%0.4f" % [
				str(source["id"]), str(source["kind"]), float(source["t0"]), float(source["t1"])
			])
		parts.append("%s>%s|%s" % [_vec_text(span["start"]), _vec_text(span["end"]), "&".join(ids)])
	var summary: Dictionary = result["source_summary"]
	var summary_ids: Array = summary.keys()
	summary_ids.sort()
	for raw_id in summary_ids:
		var entry: Dictionary = summary[raw_id]
		parts.append("summary:%s:%s:%0.4f:%0.4f:%0.4f:%s:%s" % [
			str(raw_id), str(entry["kind"]), float(entry["exterior_length"]),
			float(entry["buried_length"]), float(entry["open_length"]),
			str(entry["on_envelope"]), str(entry["decoration"])
		])
	for raw in result["open_spans"]:
		var open_span: Dictionary = raw
		parts.append("open:%s:%s>%s" % [
			str(open_span["id"]), _vec_text(open_span["start"]), _vec_text(open_span["end"])
		])
	for raw in result["decorations"]:
		var decoration: Dictionary = raw
		parts.append("decoration:%s:%s:%s>%s" % [
			str(decoration["id"]), str(decoration["kind"]),
			_vec_text(decoration["start"]), _vec_text(decoration["end"])
		])
	for raw in result["issues"]:
		var issue: Dictionary = raw
		parts.append("issue:%s:%s:%s:%s" % [
			str(issue["code"]), str(issue["severity"]),
			str(issue["target_id"]), str(issue["reason"])
		])
	return "\n".join(parts)


func _vec_text(value: Vector2) -> String:
	return "%.3f,%.3f" % [value.x, value.y]


# --- shapes -----------------------------------------------------------------


func test_l_shape_unions_two_blocks_into_one_loop() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 10.0, 4.0),
		_block(&"blk_b", 0.0, 4.0, 4.0, 4.0),
	])
	check_true(bool(result["is_closed"]), "an L of two blocks is closed")
	check_eq(result["exterior_loops"].size(), 1, "one exterior loop")
	check_eq(result["courtyard_loops"].size(), 0, "no courtyard")
	check_eq(result["components"].size(), 1, "one component")
	check_almost(float(result["area"]), 56.0, 0.0001, "L area is 10x4 + 4x4")
	_expect_loop(result["exterior_loops"][0], [
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 4),
		Vector2(4, 4), Vector2(4, 8), Vector2(0, 8),
	], "L outline")
	# Six corners, seven detail spans: (0, 4) is where the two blocks' west
	# sides meet on a straight wall, so the detail chain keeps it and the loop
	# polygon drops it.
	check_eq(result["spans"].size(), 7, "six exterior edges, one source junction")
	check_false(_has_span(result, Vector2(0, 4), Vector2(4, 4)), "the shared edge never becomes a wall")
	check_true(Geom2D.signed_area(result["exterior_loops"][0]) > 0.0, "the loop is counter-clockwise")
	check_eq(result["orphan_courtyards"], 0, "no orphan courtyard")


func test_two_touching_blocks_lose_the_shared_wall() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 5.0, 4.0),
		_block(&"blk_b", 5.0, 0.0, 5.0, 4.0),
	])
	check_true(bool(result["is_closed"]), "two touching blocks make one closed shell")
	check_eq(result["exterior_loops"].size(), 1, "one rectangle")
	_expect_loop(result["exterior_loops"][0], [
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 4), Vector2(0, 4),
	], "touching outline")
	check_almost(float(result["area"]), 40.0, 0.0001, "10 x 4")
	check_false(_has_span(result, Vector2(5, 0), Vector2(5, 4)), "no wall on the shared edge x = 5")
	check_eq(result["spans"].size(), 6, "the junction splits both long sides")
	var summary: Dictionary = result["source_summary"]
	check_almost(float(summary[&"blk_a"]["buried_length"]), 4.0, 0.0001, "A hides its shared side")
	check_almost(float(summary[&"blk_b"]["buried_length"]), 4.0, 0.0001, "B hides its shared side")
	check_almost(float(summary[&"blk_a"]["exterior_length"]), 14.0, 0.0001, "A keeps 14 m of outline")


func test_block_plus_manually_closed_wing_builds_one_outline() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 6.0, 4.0),
		_segment(&"wall_s", Vector2(6, 0), Vector2(10, 0)),
		_segment(&"wall_e", Vector2(10, 0), Vector2(10, 4)),
		_segment(&"wall_n", Vector2(10, 4), Vector2(6, 4)),
	])
	check_true(bool(result["is_closed"]), "the walls close the wing")
	check_eq(result["exterior_loops"].size(), 1, "block and wing share one outline")
	_expect_loop(result["exterior_loops"][0], [
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 4), Vector2(0, 4),
	], "closed wing outline")
	check_almost(float(result["area"]), 40.0, 0.0001, "24 m2 block plus 16 m2 wing")
	check_true(result["open_spans"].is_empty(), "no wall is left open")
	check_true(bool(result["components"][0]["has_walls"]), "the component reports its walls")
	var summary: Dictionary = result["source_summary"]
	check_almost(float(summary[&"blk_a"]["buried_length"]), 4.0, 0.0001, "the block's east side is buried")
	check_almost(float(summary[&"wall_e"]["exterior_length"]), 4.0, 0.0001, "the east wall is exterior")
	var ids: Array = result["components"][0]["source_ids"]
	check_true(ids.has(&"wall_s") and ids.has(&"wall_e") and ids.has(&"wall_n"), "all three walls keep their ids")


func test_open_corner_reports_open_walls_and_keeps_the_block() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 6.0, 4.0),
		_segment(&"wall_s", Vector2(6, 0), Vector2(10, 0)),
		_segment(&"wall_n", Vector2(10, 4), Vector2(6, 4)),
	])
	check_false(bool(result["is_closed"]), "the missing wall keeps the shell open")
	check_eq(result["exterior_loops"].size(), 1, "the block is still one loop")
	_expect_loop(result["exterior_loops"][0], [
		Vector2(0, 0), Vector2(6, 0), Vector2(6, 4), Vector2(0, 4),
	], "block only")
	check_almost(float(result["area"]), 24.0, 0.0001, "the open wing is not solid")
	check_eq(result["open_spans"].size(), 2, "both stubs are open drafts")
	check_true(_issue_codes(result).has(&"open_wall"), "an open wall is reported")
	check_eq(result["spans"].size(), 4, "the block keeps four exterior edges")


func test_courtyard_is_a_clockwise_hole_loop() -> void:
	var result := _compile([
		_block(&"blk_s", 0.0, 0.0, 10.0, 2.0),
		_block(&"blk_n", 0.0, 8.0, 10.0, 2.0),
		_block(&"blk_w", 0.0, 2.0, 2.0, 6.0),
		_block(&"blk_e", 8.0, 2.0, 2.0, 6.0),
	])
	check_true(bool(result["is_closed"]), "the ring is closed")
	check_eq(result["components"].size(), 1, "the ring is one component")
	check_eq(result["exterior_loops"].size(), 1, "one outer loop")
	check_eq(result["courtyard_loops"].size(), 1, "one courtyard loop")
	check_almost(float(result["area"]), 64.0, 0.001, "100 m2 minus a 36 m2 hole")
	_expect_loop(result["exterior_loops"][0], [
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10),
	], "ring outline")
	_expect_loop(result["courtyard_loops"][0], [
		Vector2(2, 2), Vector2(2, 8), Vector2(8, 8), Vector2(8, 2),
	], "courtyard")
	check_lt(Geom2D.signed_area(result["courtyard_loops"][0]), -35.999, "the courtyard winds clockwise")
	var courtyards: Array = result["components"][0]["courtyard_loops"]
	check_eq(courtyards.size(), 1, "the hole belongs to the component")
	check_eq(result["orphan_courtyards"], 0, "the hole found its component")


func test_a_wall_chord_never_fills_a_courtyard() -> void:
	var result := _compile([
		_block(&"blk_s", 0.0, 0.0, 10.0, 2.0),
		_block(&"blk_n", 0.0, 8.0, 10.0, 2.0),
		_block(&"blk_w", 0.0, 2.0, 2.0, 6.0),
		_block(&"blk_e", 8.0, 2.0, 2.0, 6.0),
		_segment(&"wall_chord", Vector2(2, 5), Vector2(8, 5)),
	])
	check_almost(float(result["area"]), 64.0, 0.001, "the courtyard stays open to the sky")
	check_eq(result["courtyard_loops"].size(), 1, "the hole is still a courtyard")
	check_eq(result["components"].size(), 1, "the chord does not split the shell")
	check_true(result["open_spans"].is_empty(), "a wall joined at both ends is not an open draft")
	check_true(bool(result["is_closed"]), "and the shell can still be committed")
	_expect_loop(result["courtyard_loops"][0], [
		Vector2(2, 2), Vector2(2, 8), Vector2(8, 8), Vector2(8, 2),
	], "courtyard after the chord")


func test_a_free_ended_wall_in_a_courtyard_is_an_open_draft() -> void:
	var result := _compile([
		_block(&"blk_s", 0.0, 0.0, 10.0, 2.0),
		_block(&"blk_n", 0.0, 8.0, 10.0, 2.0),
		_block(&"blk_w", 0.0, 2.0, 2.0, 6.0),
		_block(&"blk_e", 8.0, 2.0, 2.0, 6.0),
		_segment(&"wall_stub", Vector2(4, 4), Vector2(4, 6)),
	])
	check_almost(float(result["area"]), 64.0, 0.001, "a courtyard stub adds no floor")
	check_eq(result["courtyard_loops"].size(), 1, "the courtyard stays a hole")
	check_eq(result["open_spans"].size(), 1, "the free end is an open draft")
	check_false(bool(result["is_closed"]), "unfinished work blocks the commit")


func test_two_structures_are_separate_canonical_components() -> void:
	var result := _compile([
		_block(&"blk_b", 20.0, 0.0, 4.0, 4.0),
		_block(&"blk_a", 0.0, 0.0, 4.0, 4.0),
	])
	check_eq(result["components"].size(), 2, "two components")
	check_eq(result["exterior_loops"].size(), 2, "two exterior loops")
	_expect_loop(result["exterior_loops"][0], [
		Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4),
	], "the lowest component comes first")
	_expect_loop(result["exterior_loops"][1], [
		Vector2(20, 0), Vector2(24, 0), Vector2(24, 4), Vector2(20, 4),
	], "the second component follows")
	check_eq(result["components"][0]["source_ids"], [&"blk_a"], "component 0 owns blk_a")
	check_eq(result["components"][1]["source_ids"], [&"blk_b"], "component 1 owns blk_b")
	check_almost(float(result["area"]), 32.0, 0.001, "16 + 16")
	check_eq(result["bounds"], Rect2(0.0, 0.0, 24.0, 4.0), "bounds cover both shells")


func test_full_walls_close_the_wing_and_half_walls_and_fences_never_do() -> void:
	var block := _block(&"blk_a", 0.0, 0.0, 4.0, 4.0)
	var wing_full := [
		_segment(&"wall_s", Vector2(4, 0), Vector2(8, 0)),
		_segment(&"wall_e", Vector2(8, 0), Vector2(8, 4)),
		_segment(&"wall_n", Vector2(8, 4), Vector2(4, 4)),
	]
	var with_full := _compile([block] + wing_full)
	check_almost(float(with_full["area"]), 32.0, 0.001, "three full walls close the wing")
	check_true(bool(with_full["is_closed"]), "and the shell is closed")

	var wing_fence := [
		_segment(&"fence_s", Vector2(4, 0), Vector2(8, 0), FENCE),
		_segment(&"fence_e", Vector2(8, 0), Vector2(8, 4), FENCE),
		_segment(&"fence_n", Vector2(8, 4), Vector2(4, 4), FENCE),
	]
	var with_fence := _compile([block] + wing_fence)
	check_almost(float(with_fence["area"]), 16.0, 0.001, "a fence never adds envelope area")
	check_eq(with_fence["decorations"].size(), 3, "fences are reported as decorations")
	check_true(bool(with_fence["is_closed"]), "fences leave no open full wall")
	check_false(bool(with_fence["components"][0]["has_walls"]), "the component is block-only")
	for raw in with_fence["decorations"]:
		var decoration: Dictionary = raw
		check_false(bool(decoration["closes_envelope"]), "a decoration never closes the envelope")

	var wing_half := [
		_segment(&"half_s", Vector2(4, 0), Vector2(8, 0), HALF_WALL),
		_segment(&"half_e", Vector2(8, 0), Vector2(8, 4), HALF_WALL),
		_segment(&"half_n", Vector2(8, 4), Vector2(4, 4), HALF_WALL),
	]
	var with_half := _compile([block] + wing_half)
	check_almost(float(with_half["area"]), 16.0, 0.001, "a half wall never adds envelope area")
	check_eq(with_half["decorations"].size(), 3, "half walls are decorations too")

	var mixed := _compile([
		block,
		wing_full[0],
		_segment(&"half_e", Vector2(8, 0), Vector2(8, 4), HALF_WALL),
		wing_full[2],
	])
	check_almost(float(mixed["area"]), 16.0, 0.001, "a half wall cannot close the gap")
	check_false(bool(mixed["is_closed"]), "the two full walls stay open")
	check_eq(mixed["open_spans"].size(), 2, "both full walls are open")
	check_eq(mixed["decorations"].size(), 1, "the half wall stays a decoration")


func test_overlapping_blocks_share_one_outline() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 6.0, 4.0),
		_block(&"blk_b", 4.0, 0.0, 6.0, 4.0),
	])
	check_eq(result["exterior_loops"].size(), 1, "one outline for the union")
	_expect_loop(result["exterior_loops"][0], [
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 4), Vector2(0, 4),
	], "overlap union")
	check_almost(float(result["area"]), 40.0, 0.001, "6x4 + 6x4 - 2x4")
	check_eq(result["spans"].size(), 8, "the join points split the shared sides in the detail chain")
	var coincident := 0
	for raw in result["spans"]:
		var span: Dictionary = raw
		if bool(span["coincident"]):
			coincident += 1
	check_eq(coincident, 2, "the bottom and top overlap are one span each")


func test_wall_through_a_block_is_buried_inside_it() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 4.0, 4.0),
		_segment(&"wall_cut", Vector2(-2, 2), Vector2(6, 2)),
	])
	check_almost(float(result["area"]), 16.0, 0.001, "the block is the only solid area")
	check_eq(result["exterior_loops"].size(), 1, "the outline is unchanged")
	check_false(bool(result["is_closed"]), "the outside pieces are still open drafts")
	check_eq(result["open_spans"].size(), 2, "two open pieces")
	var summary: Dictionary = result["source_summary"]
	check_almost(float(summary[&"wall_cut"]["buried_length"]), 4.0, 0.001, "the middle 4 m is buried")
	check_almost(float(summary[&"wall_cut"]["open_length"]), 4.0, 0.001, "the two outer pieces are open")


func test_closed_full_wall_ring_is_a_valid_component() -> void:
	var result := _compile([
		_segment(&"wall_s", Vector2(0, 0), Vector2(4, 0)),
		_segment(&"wall_e", Vector2(4, 0), Vector2(4, 4)),
		_segment(&"wall_n", Vector2(4, 4), Vector2(0, 4)),
		_segment(&"wall_w", Vector2(0, 4), Vector2(0, 0)),
	])
	check_true(bool(result["is_closed"]), "four full walls close a shell")
	check_eq(result["components"].size(), 1, "one wall-only component")
	check_eq(result["exterior_loops"].size(), 1, "one loop")
	check_almost(float(result["area"]), 16.0, 0.001, "4 x 4")
	_expect_loop(result["exterior_loops"][0], [
		Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4),
	], "wall ring")
	check_true(bool(result["components"][0]["has_walls"]), "the component is wall-only")
	check_true(result["open_spans"].is_empty(), "no wall is open")


func test_point_contact_keeps_two_components_and_warns() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 4.0, 4.0),
		_block(&"blk_b", 4.0, 4.0, 4.0, 4.0),
	])
	check_eq(result["components"].size(), 2, "a point contact does not union")
	check_eq(result["exterior_loops"].size(), 2, "two loops")
	check_eq(result["courtyard_loops"].size(), 0, "no hole")
	check_almost(float(result["area"]), 32.0, 0.001, "two 16 m2 shells")
	for raw in result["exterior_loops"]:
		var loop: PackedVector2Array = raw
		check_true(Geom2D.is_simple(loop), "each loop stays simple")
	check_true(_issue_codes(result).has(&"point_contact"), "the contact is an advisory issue")


func test_two_walls_on_one_side_become_one_coincident_span() -> void:
	var result := _compile([
		_segment(&"wall_s", Vector2(0, 0), Vector2(4, 0)),
		_segment(&"wall_s_again", Vector2(0, 0), Vector2(4, 0)),
		_segment(&"wall_e", Vector2(4, 0), Vector2(4, 4)),
		_segment(&"wall_n", Vector2(4, 4), Vector2(0, 4)),
		_segment(&"wall_w", Vector2(0, 4), Vector2(0, 0)),
	])
	check_true(bool(result["is_closed"]), "a duplicated side still closes")
	check_eq(result["exterior_loops"].size(), 1, "one outline")
	check_eq(result["spans"].size(), 4, "four sides, not five")
	var doubled := 0
	for raw in result["spans"]:
		var span: Dictionary = raw
		if bool(span["coincident"]):
			doubled += 1
	check_eq(doubled, 1, "the duplicated side is one coincident span")
	check_almost(float(result["area"]), 16.0, 0.001, "the area never doubles")


func test_a_wall_inside_a_block_is_buried_and_still_closed() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 6.0, 6.0),
		_segment(&"wall_inside", Vector2(1, 1), Vector2(5, 5)),
	])
	check_true(bool(result["is_closed"]), "a buried wall does not open the shell")
	check_true(result["open_spans"].is_empty(), "no open span is reported")
	check_eq(result["exterior_loops"].size(), 1, "the block outline is unchanged")
	check_almost(float(result["area"]), 36.0, 0.001, "6 x 6")
	var summary: Dictionary = result["source_summary"]
	check_almost(float(summary[&"wall_inside"]["buried_length"]), sqrt(32.0), 0.001, "the whole wall is buried")
	check_almost(float(summary[&"wall_inside"]["exterior_length"]), 0.0, 0.001, "and none of it is exterior")


func test_a_wall_drawn_on_a_block_side_does_not_double_the_wall() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 4.0, 4.0),
		_segment(&"wall_s", Vector2(0, 0), Vector2(4, 0)),
	])
	check_eq(result["exterior_loops"].size(), 1, "one outline")
	check_eq(result["spans"].size(), 4, "four faces, not five")
	check_almost(float(result["area"]), 16.0, 0.001, "still 16 m2")
	check_true(bool(result["is_closed"]), "closed")
	var summary: Dictionary = result["source_summary"]
	check_almost(float(summary[&"wall_s"]["exterior_length"]), 4.0, 0.001, "the wall is the south face")
	check_almost(float(summary[&"wall_s"]["buried_length"]), 0.0, 0.001, "and it is not buried")


# --- determinism ------------------------------------------------------------


func test_reordered_inputs_keep_the_canonical_result() -> void:
	var sources: Array = [
		_block(&"blk_a", 0.0, 0.0, 10.0, 4.0),
		_block(&"blk_b", 0.0, 4.0, 4.0, 4.0),
		_segment(&"wall_wing_s", Vector2(10, 0), Vector2(14, 0)),
		_segment(&"wall_wing_e", Vector2(14, 0), Vector2(14, 4)),
		_segment(&"wall_wing_n", Vector2(14, 4), Vector2(10, 4)),
		_segment(&"fence_1", Vector2(0, 8), Vector2(0, 12), FENCE),
		_block(&"blk_far", 20.0, 0.0, 4.0, 4.0),
	]
	var forward := _compile(sources)
	var reversed: Array = sources.duplicate(true)
	reversed.reverse()
	var backward := _compile(reversed)
	var rotated: Array = sources.duplicate(true)
	rotated.append(rotated.pop_front())
	rotated.append(rotated.pop_front())
	var turned := _compile(rotated)

	var expected := _result_signature(forward)
	check_eq(_result_signature(backward), expected, "reversed input gives the same whole result")
	check_eq(_result_signature(turned), expected, "rotated input gives the same whole result")
	check_eq(forward["exterior_loops"].size(), 2, "the L and the far block stay two components")
	check_almost(float(forward["area"]), 56.0 + 16.0 + 16.0, 0.001, "L, wing and far block")


func test_repeated_calls_match_and_input_is_untouched() -> void:
	var sources: Array = [
		_block(&"blk_a", 0.0, 0.0, 6.0, 4.0),
		_segment(&"wall_s", Vector2(6, 0), Vector2(10, 0)),
		_segment(&"wall_e", Vector2(10, 0), Vector2(10, 4)),
		_segment(&"wall_n", Vector2(10, 4), Vector2(6, 4)),
		_segment(&"fence_1", Vector2(0, 4), Vector2(0, 8), FENCE),
	]
	var first := _compile(sources)
	var second := _compile(sources)
	check_eq(_result_signature(second), _result_signature(first), "a second call repeats the first")
	check_eq(sources[0]["rect"], Rect2(0.0, 0.0, 6.0, 4.0), "the block rect is unchanged")
	check_eq(sources[1]["start"], Vector2(6, 0), "the wall start is unchanged")
	check_eq(sources[4]["kind"], FENCE, "the fence is still a fence")
	check_eq(sources.size(), 5, "no source was added or removed")


func test_every_loop_has_canonical_winding_and_start() -> void:
	var result := _compile([
		_block(&"blk_s", 0.0, 0.0, 10.0, 2.0),
		_block(&"blk_n", 0.0, 8.0, 10.0, 2.0),
		_block(&"blk_w", 0.0, 2.0, 2.0, 6.0),
		_block(&"blk_e", 8.0, 2.0, 2.0, 6.0),
	])
	for raw in result["exterior_loops"]:
		var loop: PackedVector2Array = raw
		check_true(Geom2D.signed_area(loop) > 0.0, "an exterior loop is counter-clockwise")
		check_true(_is_canonical_start(loop), "an exterior loop starts at its smallest vertex")
		check_true(Geom2D.is_simple(loop), "an exterior loop is simple")
	for raw in result["courtyard_loops"]:
		var loop: PackedVector2Array = raw
		check_lt(Geom2D.signed_area(loop), 0.0, "a courtyard loop is clockwise")
		check_true(_is_canonical_start(loop), "a courtyard loop starts at its smallest vertex")
		check_true(Geom2D.is_simple(loop), "a courtyard loop is simple")


# --- near-gap sampling and welding ------------------------------------------


func test_a_ten_millimetre_block_gap_keeps_two_components() -> void:
	var ten_mm := _compile([
		_block(&"blk_a", 0.0, 0.0, 10.0, 4.0),
		_block(&"blk_b", 0.0, 4.01, 10.0, 4.0),
	])
	check_eq(ten_mm["components"].size(), 2, "a 10 mm gap keeps two shells")
	check_eq(ten_mm["exterior_loops"].size(), 2, "two exterior loops")
	check_almost(float(ten_mm["area"]), 80.0, 0.0001, "both blocks keep their area")
	check_true(bool(ten_mm["is_closed"]), "two closed shells, not one missing block")
	var nine_mm := _compile([
		_block(&"blk_a", 0.0, 0.0, 10.0, 4.0),
		_block(&"blk_b", 0.0, 4.009, 10.0, 4.0),
	])
	check_eq(nine_mm["components"].size(), 2, "a 9 mm gap keeps two shells")
	check_almost(float(nine_mm["area"]), 80.0, 0.0001, "both blocks keep their area")


func test_a_wall_nine_millimetres_from_a_block_is_open_not_buried() -> void:
	var near := _compile([
		_block(&"blk_a", 0.0, 0.0, 4.0, 4.0),
		_segment(&"wall_garden", Vector2(0, -0.009), Vector2(4, -0.009)),
	])
	check_almost(float(near["area"]), 16.0, 0.0001, "the block keeps its area")
	check_eq(near["exterior_loops"].size(), 1, "the block keeps one outline")
	check_eq(near["open_spans"].size(), 1, "the garden wall is one open span")
	check_false(bool(near["is_closed"]), "an unfinished garden wall blocks the commit")
	var summary: Dictionary = near["source_summary"]
	check_almost(float(summary[&"wall_garden"]["buried_length"]), 0.0, 0.0001, "the wall is not buried")
	check_almost(float(summary[&"wall_garden"]["open_length"]), 4.0, 0.0001, "the wall is open along its length")
	var control := _compile([
		_block(&"blk_a", 0.0, 0.0, 4.0, 4.0),
		_segment(&"wall_garden", Vector2(0, -0.011), Vector2(4, -0.011)),
	])
	check_eq(control["open_spans"].size(), 1, "an 11 mm gap is open too")
	check_false(bool(control["is_closed"]), "the 11 mm control stays open")
	var just_above_weld := _compile([
		_block(&"blk_a", 0.0, 0.0, 4.0, 4.0),
		_segment(&"wall_garden", Vector2(0, -0.0012), Vector2(4, -0.0012)),
	])
	check_eq(just_above_weld["open_spans"].size(), 1, "a 1.2 mm gap is open, not swallowed")
	check_almost(float(just_above_weld["source_summary"][&"wall_garden"]["buried_length"]), 0.0, 0.0001,
		"a wall 1.2 mm outside a block is not buried")


func test_a_sub_millimetre_wall_gap_welds_closed() -> void:
	var offsets: Array[float] = [0.0006, 0.0004]
	for offset in offsets:
		var result := _compile([
			_segment(&"wall_s", Vector2(0, 0), Vector2(4, 0)),
			_segment(&"wall_e", Vector2(4.0 + offset, 0), Vector2(4.0 + offset, 4)),
			_segment(&"wall_n", Vector2(0, 4), Vector2(4, 4)),
			_segment(&"wall_w", Vector2(0, 0), Vector2(0, 4)),
		])
		var label := "%.1f mm" % (offset * 1000.0)
		check_true(bool(result["is_closed"]), "the wall ring is closed at " + label)
		check_eq(result["open_spans"].size(), 0, "no wall is open at " + label)
		check_almost(float(result["area"]), 16.0, 0.0001, "the ring snaps to 4 x 4 at " + label)


func test_a_sub_millimetre_block_gap_welds_into_one_shell() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 4.0, 4.0),
		_block(&"blk_b", 4.0006, 0.0, 4.0, 4.0),
	])
	check_eq(result["components"].size(), 1, "a 0.6 mm gap welds into one component")
	check_eq(result["exterior_loops"].size(), 1, "one welded outline")
	check_true(bool(result["is_closed"]), "the welded shell is closed")
	check_almost(float(result["area"]), 32.0, 0.01, "the snapped sliver keeps about 32 m2")


func test_one_open_wall_issue_per_source_after_a_crossing() -> void:
	var result := _compile([
		_segment(&"wall_x1", Vector2(-2, 0), Vector2(2, 0)),
		_segment(&"wall_x2", Vector2(0, -2), Vector2(0, 2)),
	])
	check_eq(result["open_spans"].size(), 4, "the crossing splits both walls into four free pieces")
	var wall_issues: Array[StringName] = []
	for raw in result["issues"]:
		var issue: Dictionary = raw
		if StringName(issue["code"]) == &"open_wall":
			wall_issues.append(StringName(issue["target_id"]))
	check_eq(wall_issues.size(), 2, "one open_wall issue per wall, not per piece")
	check_true(wall_issues.has(&"wall_x1") and wall_issues.has(&"wall_x2"), "both wall ids are reported")


func test_source_summary_includes_decorations() -> void:
	var result := _compile([
		_block(&"blk_a", 0.0, 0.0, 4.0, 4.0),
		_segment(&"fence_1", Vector2(0, 4), Vector2(0, 8), FENCE),
	])
	var summary: Dictionary = result["source_summary"]
	check_true(summary.has(&"fence_1"), "a fence has a source_summary entry")
	check_eq(StringName(summary[&"fence_1"]["kind"]), FENCE, "the entry keeps the fence kind")
	check_true(bool(summary[&"fence_1"]["decoration"]), "the entry is marked as a decoration")
	check_false(bool(summary[&"fence_1"]["on_envelope"]), "a fence is never on the envelope")
	check_almost(float(summary[&"fence_1"]["open_length"]), 4.0, 0.001, "the fence reports its free length")
	check_false(bool(summary[&"blk_a"]["decoration"]), "a block is not a decoration")


func test_reversed_invalid_sources_keep_the_same_issues() -> void:
	var z_bad: Dictionary = {"id": &"z_bad", "kind": BLOCK, "rect": Rect2(10.0, 0.0, 0.0, 2.0)}
	var a_bad: Dictionary = {"id": &"a_bad", "kind": BLOCK, "rect": Rect2(20.0, 0.0, 0.0, 2.0)}
	var forward := _compile([z_bad, a_bad])
	var backward := _compile([a_bad, z_bad])
	check_eq(forward["issues"].size(), 2, "both bad blocks are named")
	check_eq(_result_signature(backward), _result_signature(forward), "reversed invalid input gives the same whole result")
	check_eq(str(forward["issues"][0]["target_id"]), "a_bad", "issues sort by target id after the code")
	check_eq(str(forward["issues"][1]["target_id"]), "z_bad", "issues sort by target id after the code")


# --- refusals ---------------------------------------------------------------


func test_zero_area_and_degenerate_sources_are_refused() -> void:
	var result := _compile([
		_block(&"blk_ok", 0.0, 0.0, 4.0, 4.0),
		{"id": &"blk_flat", "kind": BLOCK, "rect": Rect2(6.0, 0.0, 0.0, 4.0)},
		_segment(&"wall_dot", Vector2(8, 8), Vector2(8, 8)),
		{"id": &"blk_ok", "kind": BLOCK, "rect": Rect2(20.0, 0.0, 4.0, 4.0)},
	])
	check_eq(result["exterior_loops"].size(), 1, "only the valid block survives")
	check_almost(float(result["area"]), 16.0, 0.001, "the valid block is 16 m2")
	check_false(bool(result["is_closed"]), "a refused source blocks the commit")
	check_eq(result["orphan_courtyards"], 0, "nothing to attach")
	var codes := _issue_codes(result)
	check_true(codes.has(&"zero_area_block"), "zero area is named")
	check_true(codes.has(&"zero_length_wall"), "a lengthless wall is named")
	check_true(codes.has(&"duplicate_source_id"), "a repeated id is named")


func test_empty_input_compiles_nothing() -> void:
	var result := _compile([])
	check_false(bool(result["compiled"]), "nothing compiled")
	check_false(bool(result["has_envelope"]), "no envelope")
	check_false(bool(result["is_closed"]), "not closed")
	check_eq(result["exterior_loops"].size(), 0, "no loops")
	check_eq(result["area"], 0.0, "no area")
	check_true(_issue_codes(result).has(&"no_sources"), "no_sources is reported")


func test_negative_rect_is_normalised() -> void:
	var result := _compile([
		ExteriorShapeKernel.block_source(&"blk_neg", Rect2(6.0, 4.0, -4.0, -2.0)),
	])
	check_true(ExteriorShapeKernel.closes_envelope(BLOCK), "a block can close an envelope")
	check_true(ExteriorShapeKernel.closes_envelope(WALL), "a full wall can close an envelope")
	check_false(ExteriorShapeKernel.closes_envelope(HALF_WALL), "a half wall cannot")
	check_false(ExteriorShapeKernel.closes_envelope(FENCE), "a fence cannot")
	check_eq(result["exterior_loops"].size(), 1, "a negative rect still has area")
	check_almost(float(result["area"]), 8.0, 0.001, "4 x 2")
	_expect_loop(result["exterior_loops"][0], [
		Vector2(2, 2), Vector2(6, 2), Vector2(6, 4), Vector2(2, 4),
	], "the rect is normalised")
