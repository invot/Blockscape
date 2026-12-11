extends "res://tests/TestCase.gd"
## STREET-LOOP: an enclosed manual road loop keeps the land it encloses.
##
## A closed loop's road band unions into one stroke ring, and the block that surrounds it is
## `[+boundary, -road]` with the road as a HOLE — normal for an interior annulus. The land the
## loop encloses sits inside that hole, so it must be restored as its own land instead of being
## subtracted away by the shell's raw outer ring. Before the fix every case below came back as a
## single whole-boundary block with the interior missing (measured: 20 x 20 m loop, 8 x 8 m
## interior lost; a 120 x 120 m loop lost 11664 m²).
##
## Cases required by the owner: a loop's preserved interior as a distinct FRONTAGE block, two
## loops, a loop crossed by a later street, and a loop clipped by a concave boundary, plus a zone
## inside the loop so reserved land still leaves the interior.

const HW := 6.0


# --- fixtures ---------------------------------------------------------------


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z), Vector2(x + width, z), Vector2(x + width, z + height), Vector2(x, z + height),
	])


func _edge(key: StringName, a: Vector2, b: Vector2) -> Dictionary:
	return {
		"key": key, "a": &"", "b": &"", "class": &"local", "profile_id": &"street",
		"is_curve": false, "bulge": 0.0, "half_width": HW,
		"points": PackedVector2Array([a, b]), "source": &"generated", "existing_segment_id": &"",
	}


## A closed square loop through four nodes, one edge per side.
func _square_loop(x0: float, x1: float, prefix: StringName) -> Array:
	var corners: Array[Vector2] = [
		Vector2(x0, x0), Vector2(x1, x0), Vector2(x1, x1), Vector2(x0, x1),
	]
	var nodes: Array = []
	var edges: Array = []
	for i in corners.size():
		nodes.append({"key": StringName("%s%d" % [prefix, i]), "pos": corners[i]})
	for i in corners.size():
		var j := (i + 1) % corners.size()
		edges.append(_edge(StringName("%se%d" % [prefix, i]), corners[i], corners[j]))
	return [nodes, edges]


func _graph(parts: Array) -> Dictionary:
	var nodes: Array = []
	var edges: Array = []
	for part in parts:
		nodes.append_array((part as Array)[0] as Array)
		edges.append_array((part as Array)[1] as Array)
	return {"version": 1, "nodes": nodes, "edges": edges, "issues": []}


func _area_of(block: Dictionary) -> float:
	return absf(Geom2D.signed_area(FrontageLoop.polygon_of(
		block.get("polygon", PackedVector2Array()))))


func _frontage_of(block: Dictionary) -> float:
	return float((block.get("loop", {}) as Dictionary).get("length", 0.0))


func _interior_blocks(blocks: Array, cut: float) -> Array:
	var out: Array = []
	for raw in blocks:
		var block: Dictionary = raw
		if _area_of(block) <= cut:
			out.append(block)
	return out


# --- the regression ---------------------------------------------------------


## A large loop's enclosed land is a block of its own, with its own frontage.
func test_loop_interior_is_a_distinct_frontage_block() -> void:
	var boundary := _rect(0, 0, 200, 200)
	var blocks := BlockExtractor.extract(boundary, _graph([_square_loop(40, 160, &"g")]), [], {})
	check_eq(blocks.size(), 2, "a 120 x 120 m loop yields the shell and its interior")
	var interior: Array = _interior_blocks(blocks, 20000.0)
	check_eq(interior.size(), 1, "exactly one block is the enclosed interior")
	if interior.is_empty():
		return
	var inner: Dictionary = interior[0]
	# 120 - 2 * HW wide inside the centreline, so 108 x 108 m.
	check_almost(_area_of(inner), 108.0 * 108.0, 400.0, "the interior keeps its land")
	check_true((inner.get("holes", []) as Array).is_empty(), "the interior block has no holes")
	check_true(_frontage_of(inner) > 300.0, "the interior fronts the inside of the loop")
	check_false(bool(inner.get("remnant", false)), "the interior is a full block, not a remnant")
	var shell: Dictionary = blocks[0] if _area_of(blocks[0] as Dictionary) > 20000.0 else blocks[1]
	check_eq((shell.get("holes", []) as Array).size(), 1, "the shell keeps the road as one hole")


## Two loops each restore their own interior.
func test_two_loops_restore_both_interiors() -> void:
	var boundary := _rect(0, 0, 200, 200)
	var blocks := BlockExtractor.extract(
		boundary, _graph([_square_loop(30, 90, &"l"), _square_loop(110, 170, &"m")]), [], {})
	check_eq(blocks.size(), 3, "two loops yield the shell plus two interiors")
	var interiors: Array = _interior_blocks(blocks, 5000.0)
	check_eq(interiors.size(), 2, "both interiors survive")
	for raw in interiors:
		check_almost(_area_of(raw as Dictionary), 48.0 * 48.0, 300.0, "each interior keeps its land")
		check_true(_frontage_of(raw as Dictionary) > 100.0, "each interior has frontage")


## A street that crosses the loop later still splits both the shell and the interior.
func test_later_street_splits_shell_and_interior() -> void:
	var boundary := _rect(0, 0, 200, 200)
	var crossing := [
		[
			[{"key": &"x0", "pos": Vector2(0, 100)}, {"key": &"x1", "pos": Vector2(200, 100)}],
			[_edge(&"xe0", Vector2(0, 100), Vector2(200, 100))],
		],
	]
	var blocks := BlockExtractor.extract(
		boundary, _graph([_square_loop(40, 160, &"g")] + crossing), [], {})
	check_eq(blocks.size(), 4, "the crossing splits the shell and the interior into four blocks")
	var total := 0.0
	for raw in blocks:
		var block: Dictionary = raw
		total += _area_of(block)
		check_true((block.get("holes", []) as Array).is_empty(),
			"no block is left with a road hole once a street crosses it")
		check_true(_frontage_of(block) > 100.0, "every split block has frontage")
	check_almost(total, 200.0 * 200.0 - 4.0 * 200.0 * 2.0 * HW, 2000.0,
		"the four blocks plus the two road bands are the whole plan")


## A loop clipped by a reflex corner still restores what it encloses.
func test_concave_boundary_loop() -> void:
	var boundary := PackedVector2Array([
		Vector2(0, 0), Vector2(200, 0), Vector2(200, 90), Vector2(110, 90),
		Vector2(110, 160), Vector2(0, 160),
	])
	var blocks := BlockExtractor.extract(boundary, _graph([_square_loop(70, 110, &"q")]), [], {})
	check_eq(blocks.size(), 2, "the clipped loop yields two blocks")
	var total := 0.0
	for raw in blocks:
		var block: Dictionary = raw
		total += _area_of(block)
		check_true(_frontage_of(block) > 0.0, "both blocks have frontage")
	check_almost(total, 200.0 * 160.0 - 90.0 * 70.0, 2000.0,
		"both blocks together are the concave plan")


## Reserved land inside the loop is still excluded from the interior block.
func test_zone_inside_the_loop_is_still_reserved() -> void:
	var boundary := _rect(0, 0, 200, 200)
	var zone := {"key": &"z0", "zone": 2, "polygon": _rect(80, 80, 40, 40)}
	var blocks := BlockExtractor.extract(
		boundary, _graph([_square_loop(40, 160, &"g")]), [zone], {})
	check_true(blocks.size() >= 2, "the shell and the interior remain")
	# The interior keeps its 108 x 108 m footprint and carries the 40 x 40 m zone as a hole, so
	# the zone's land is still reserved (buildable = 11664 - 1600).
	var inner: Dictionary = {}
	var best := 0.0
	for raw in blocks:
		var block: Dictionary = raw
		var area := _area_of(block)
		if area > 8000.0 and area < 20000.0 and area > best:
			best = area
			inner = block
	check_almost(_area_of(inner), 108.0 * 108.0, 400.0, "the interior keeps its land")
	check_eq((inner.get("holes", []) as Array).size(), 1, "the zone is reserved as a hole")
	var hole_area := 0.0
	for raw_hole in inner.get("holes", []) as Array:
		hole_area += absf(Geom2D.signed_area(FrontageLoop.polygon_of(raw_hole)))
	check_almost(hole_area, 40.0 * 40.0, 300.0, "the reserved zone is the zone's area")
