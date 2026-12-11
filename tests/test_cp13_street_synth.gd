extends "res://tests/TestCase.gd"
## CP1.3 — deterministic street network synthesis.
## Seam: `StreetSynth.generate(boundary, entries, params, existing)` (skills/12 §4).
## Schema under test: docs/community-planner/DESIGN.md §6.3, exactly.

const PATTERNS: Array[StringName] = [&"grid", &"curving", &"courts", &"mixed"]
const SCHEMA_KEYS := ["version", "nodes", "edges", "issues"]
const NODE_KEYS := ["key", "pos", "kind", "entry_id", "external_node_id", "pinned"]
const EDGE_KEYS := [
	"key", "a", "b", "class", "profile_id", "is_curve", "bulge", "points",
	"half_width", "source", "existing_segment_id",
]
const ANGLE_TOLERANCE := 0.05
const BOUNDARY_TOLERANCE := 0.05


# --- fixtures ------------------------------------------------------------------------------


func _rect(width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(width, 0.0), Vector2(width, height), Vector2(0.0, height),
	])


func _circle(radius: float, segments: int = 32) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in segments:
		var angle := TAU * float(i) / float(segments)
		out.append(Vector2(cos(angle), sin(angle)) * radius)
	return out


func _entry(id: String, pos: Vector2, inward: Vector2, mode: StringName = &"road") -> Dictionary:
	return {"id": StringName(id), "mode": mode, "pos": pos, "inward": inward}


func _two_entries(width: float, height: float) -> Array[Dictionary]:
	return [
		_entry("e1", Vector2(width * 0.25, 0.0), Vector2(0.0, 1.0)),
		_entry("e2", Vector2(width * 0.75, height), Vector2(0.0, -1.0)),
	]


func _generate(
	pattern: StringName,
	boundary: PackedVector2Array,
	entries: Array,
	extra: Dictionary = {},
	existing: Array = []
) -> Dictionary:
	var params: Dictionary = {"pattern": pattern}
	for key in extra.keys():
		params[key] = extra[key]
	return StreetSynth.generate(boundary, entries, params, existing)


# --- graph reading helpers (the schema is plain data) --------------------------------------


func _degree_map(result: Dictionary) -> Dictionary:
	var degrees: Dictionary = {}
	for node in result["nodes"] as Array:
		degrees[node["key"]] = 0
	for edge in result["edges"] as Array:
		degrees[edge["a"]] = int(degrees.get(edge["a"], 0)) + 1
		degrees[edge["b"]] = int(degrees.get(edge["b"], 0)) + 1
	return degrees


func _positions(result: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for node in result["nodes"] as Array:
		out[node["key"]] = node["pos"]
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


## Minimum pairwise departure angle over the whole graph, using vectors that point away from
## each node (skills/03 §5).
func _min_junction_angle(result: Dictionary) -> float:
	var departures: Dictionary = {}
	for edge in result["edges"] as Array:
		var points: PackedVector2Array = edge["points"]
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
				var angle := rad_to_deg(acos(clampf(left.dot(right), -1.0, 1.0)))
				worst = minf(worst, angle)
	return worst


func _reachable(result: Dictionary, start_keys: Array) -> Dictionary:
	var adjacency: Dictionary = {}
	for edge in result["edges"] as Array:
		adjacency[edge["a"]] = adjacency.get(edge["a"], []) + [edge["b"]]
		adjacency[edge["b"]] = adjacency.get(edge["b"], []) + [edge["a"]]
	var seen: Dictionary = {}
	var queue: Array = []
	for key in start_keys:
		seen[key] = true
		queue.append(key)
	while not queue.is_empty():
		var current: Variant = queue.pop_front()
		for other in adjacency.get(current, []) as Array:
			if seen.has(other):
				continue
			seen[other] = true
			queue.append(other)
	return seen


func _polyline_length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	return total


func _edge_cycle_count(result: Dictionary) -> int:
	var parent: Dictionary = {}
	for node in result["nodes"] as Array:
		parent[node["key"]] = node["key"]
	var cycles := 0
	for edge in result["edges"] as Array:
		var left: Variant = _find(parent, edge["a"])
		var right: Variant = _find(parent, edge["b"])
		if left == right:
			cycles += 1
			continue
		parent[left] = right
	return cycles


func _find(parent: Dictionary, key: Variant) -> Variant:
	var current: Variant = key
	while parent.get(current, current) != current:
		current = parent[current]
	return current


## Every invariant the prompt names, for one generated plan.
func _check_graph(
	result: Dictionary,
	boundary: PackedVector2Array,
	label: String,
	expect_connected: bool = true
) -> void:
	check_eq(int(result.get("version", 0)), 1, "%s: version" % label)
	var nodes: Array = result.get("nodes", [])
	var edges: Array = result.get("edges", [])
	check_true(nodes.size() >= 3, "%s: has nodes" % label)
	check_true(edges.size() >= 2, "%s: has edges" % label)

	for node in nodes:
		var keys: Array = (node as Dictionary).keys()
		keys.sort()
		check_eq(keys, _sorted(NODE_KEYS), "%s: node schema keys" % label)
	var positions := _positions(result)
	var degrees := _degree_map(result)
	var entry_keys: Array = []
	for node in nodes:
		if StringName(str(node["kind"])) == &"entry":
			entry_keys.append(node["key"])
	check_true(not entry_keys.is_empty(), "%s: has entry nodes" % label)

	for edge in edges:
		var row: Dictionary = edge
		var keys: Array = row.keys()
		keys.sort()
		check_eq(keys, _sorted(EDGE_KEYS), "%s: edge schema keys" % label)
		check_true(positions.has(row["a"]) and positions.has(row["b"]),
			"%s: edge %s endpoints exist" % [label, row["key"]])
		var points: PackedVector2Array = row["points"]
		check_true(points.size() >= 2, "%s: edge %s has samples" % [label, row["key"]])
		var chord := (positions[row["a"]] as Vector2).distance_to(positions[row["b"]])
		# RoadDraftMath is the road lane's sampling rule in 2D, so a generated edge must have
		# exactly the point count `_build_draft` would produce for the same chord: two points when
		# straight, one per ceil(chord / 2 m) step (min 4) when curved. An existing road arrives
		# already sampled and only has to stay dense.
		if StringName(str(row["source"])) == &"generated":
			var expected := 2
			if bool(row["is_curve"]):
				expected = maxi(4, int(ceil(chord / 2.0))) + 1
			check_eq(points.size(), expected,
				"%s: edge %s matches the road draft sample count" % [label, row["key"]])
		else:
			# An existing road keeps its own polyline; a half created by a mid-span split is the
			# road lane's straight two-point draft again.
			check_true(points.size() == 2 or RoadDraftMath.samples_within(points, 2.0),
				"%s: existing edge %s stays dense" % [label, row["key"]])
		check_true(_polyline_length(points) >= 2.0 - 0.01,
			"%s: edge %s is at least 2 m" % [label, row["key"]])
		check_true(absf(float(row["bulge"])) <= 0.6 * maxf(chord, 0.001) + 0.001,
			"%s: edge %s bulge fits one segment" % [label, row["key"]])
		for point in points:
			check_true(_inside(point, boundary),
				"%s: edge %s sample inside the boundary" % [label, row["key"]])
		if int(degrees.get(row["a"], 0)) >= 3 and int(degrees.get(row["b"], 0)) >= 3:
			check_true(_polyline_length(points) >= 30.0 - 0.01,
				"%s: intersections on edge %s are 30 m apart (%.1f m, degrees %d/%d)" % [
					label, row["key"], _polyline_length(points),
					int(degrees.get(row["a"], 0)), int(degrees.get(row["b"], 0))])

	var worst := _min_junction_angle(result)
	check_true(worst >= 45.0 - ANGLE_TOLERANCE,
		"%s: every junction is at least 45° (worst %.2f)" % [label, worst])
	if expect_connected:
		var reached := _reachable(result, entry_keys)
		check_eq(reached.size(), nodes.size(), "%s: every node reaches an entry" % label)


func _inside(point: Vector2, boundary: PackedVector2Array) -> bool:
	if Geom2D.point_in_polygon(point, boundary):
		return true
	return _clearance(point, boundary) <= BOUNDARY_TOLERANCE


func _clearance(point: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	for i in poly.size():
		var closest := Geometry2D.get_closest_point_to_segment(point, poly[i], poly[(i + 1) % poly.size()])
		best = minf(best, point.distance_to(closest))
	return best


func _base_key(key: String) -> String:
	var index := key.find(":b")
	return key if index < 0 else key.substr(0, index)


## Unique structural collector keys, split suffixes removed and sorted.
func _base_keys(result: Dictionary) -> Array:
	var set: Dictionary = {}
	for edge in _edges_of_class(result, &"collector"):
		set[_base_key(String(edge["key"]))] = true
	var out: Array = set.keys()
	out.sort()
	return out


func _sorted(source: Array) -> Array:
	var out: Array = source.duplicate()
	out.sort()
	return out


func _edges_of_class(result: Dictionary, edge_class: StringName) -> Array:
	var out: Array = []
	for edge in result["edges"] as Array:
		if StringName(str(edge["class"])) == edge_class:
			out.append(edge)
	return out


# --- the acceptance cases ------------------------------------------------------------------


func test_every_pattern_is_connected_and_legal() -> void:
	var boundary := _rect(200.0, 150.0)
	var entries := _two_entries(200.0, 150.0)
	for pattern in PATTERNS:
		var result := _generate(pattern, boundary, entries)
		var label := "pattern %s" % pattern
		_check_graph(result, boundary, label)
		var collectors := _edges_of_class(result, &"collector")
		check_true(not collectors.is_empty(), "%s: has a collector" % label)
		check_true((result["issues"] as Array).size() < 10,
			"%s: cleanup reports a short issue list" % label)


func test_two_runs_are_byte_identical() -> void:
	var boundary := _rect(200.0, 150.0)
	var entries := _two_entries(200.0, 150.0)
	for pattern in PATTERNS:
		var first := var_to_str(_generate(pattern, boundary, entries))
		var second := var_to_str(_generate(pattern, boundary, entries))
		check_true(first == second, "pattern %s: two runs serialise identically" % pattern)
		check_true(first.length() > 200, "pattern %s: output is not empty" % pattern)


func test_collector_keys_survive_a_lot_width_change() -> void:
	var boundary := _rect(200.0, 150.0)
	var entries := _two_entries(200.0, 150.0)
	for pattern in PATTERNS:
		var narrow := _generate(pattern, boundary, entries, {"lot_width_m": 9.1})
		var wide := _generate(pattern, boundary, entries, {"lot_width_m": 24.0})
		# A split appends `:b` to the half it creates; the structural key in front of it is what
		# an override is stored against, so that is what must survive.
		var narrow_keys := _base_keys(narrow)
		var wide_keys := _base_keys(wide)
		check_eq(narrow_keys, wide_keys, "pattern %s: collector keys are structural" % pattern)
		check_true(narrow_keys.size() >= 2, "pattern %s: collectors have base keys" % pattern)


func test_one_entry_on_small_area_makes_a_bulb() -> void:
	var boundary := _rect(120.0, 100.0)
	var entries := [_entry("e1", Vector2(60.0, 0.0), Vector2(0.0, 1.0))]
	var result := _generate(&"grid", boundary, entries)
	_check_graph(result, boundary, "12000 m2 bulb")
	var bulbs: Array[Vector2] = []
	for node in result["nodes"] as Array:
		if StringName(str(node["kind"])) == &"bulb":
			bulbs.append(node["pos"])
	check_true(bulbs.size() >= 6, "the turning head is modelled (got %d bulb nodes)" % bulbs.size())
	if bulbs.is_empty():
		return
	var centre := Vector2.ZERO
	for point in bulbs:
		centre += point
	centre /= float(bulbs.size())
	var radius := 0.0
	for point in bulbs:
		radius = maxf(radius, point.distance_to(centre))
	check_true(radius >= 12.5 - 0.05, "bulb radius is at least 12.5 m (got %.2f)" % radius)
	var ring_edges := _bulb_ring_edges(result)
	check_eq(ring_edges, bulbs.size(), "the turning head is a closed ring, not a stub")


## Edges whose two endpoints are both bulb nodes: the ring around the turning head.
func _bulb_ring_edges(result: Dictionary) -> int:
	var bulbs: Dictionary = {}
	for node in result["nodes"] as Array:
		if StringName(str(node["kind"])) == &"bulb":
			bulbs[node["key"]] = true
	var count := 0
	for edge in result["edges"] as Array:
		if bulbs.has(edge["a"]) and bulbs.has(edge["b"]):
			count += 1
	return count


func test_one_entry_on_large_area_makes_a_loop() -> void:
	var boundary := _rect(200.0, 150.0)
	var entries := [_entry("e1", Vector2(100.0, 0.0), Vector2(0.0, 1.0))]
	var result := _generate(&"grid", boundary, entries)
	_check_graph(result, boundary, "30000 m2 loop")
	check_true(_edge_cycle_count(result) >= 1, "a loop street closes a cycle")
	var bulbs: Array = []
	for node in result["nodes"] as Array:
		if StringName(str(node["kind"])) == &"bulb":
			bulbs.append(node["key"])
	check_true(bulbs.is_empty(), "a large area gets a loop, not a turning head")


func test_curving_on_a_circle_keeps_a_ring() -> void:
	var boundary := _circle(70.0, 32)
	var entries := _two_entries(140.0, 140.0)
	# The entries sit on the bounding square, not the circle: move them onto the ring.
	entries = [
		_entry("e1", Vector2(-70.0, 0.0), Vector2(1.0, 0.0)),
		_entry("e2", Vector2(70.0, 0.0), Vector2(-1.0, 0.0)),
	]
	var result := _generate(&"curving", boundary, entries)
	_check_graph(result, boundary, "curving circle")
	var ring_edges := 0
	for edge in result["edges"] as Array:
		if String(edge["key"]).begins_with("g:curving:ring:"):
			ring_edges += 1
	check_true(ring_edges >= 3, "curving keeps at least one ring (got %d edges)" % ring_edges)
	check_true(_edge_cycle_count(result) >= 1, "the ring closes")


func test_existing_road_is_kept() -> void:
	var boundary := _rect(200.0, 150.0)
	var entries := _two_entries(200.0, 150.0)
	var existing := [{
		"segment_id": &"seg_test",
		"points": PackedVector2Array([Vector2(0.0, 75.0), Vector2(200.0, 75.0)]),
		"half_width": 6.0,
		"profile_id": &"street",
	}]
	var result := _generate(&"grid", boundary, entries, {}, existing)
	_check_graph(result, boundary, "existing road")
	var kept: Array = []
	for edge in result["edges"] as Array:
		if StringName(str(edge["source"])) == &"existing":
			kept.append(edge)
	check_true(not kept.is_empty(), "the existing road survives as an existing edge")
	if kept.is_empty():
		return
	var row: Dictionary = kept[0]
	check_eq(String(kept[0]["key"]), "g:existing:seg_test",
		"a road that never leaves the shape keeps its plain span key")
	check_eq(StringName(str(row["class"])), &"existing", "existing road keeps its class")
	check_eq(StringName(str(row["existing_segment_id"])), &"seg_test", "segment id round-trips")
	check_almost(float(row["half_width"]), 6.0, 0.001, "existing half width is kept")
	var points: PackedVector2Array = row["points"]
	check_almost(points[0].y, 75.0, 0.5, "existing road keeps its line")
	check_almost(points[points.size() - 1].y, 75.0, 0.5, "existing road keeps its line")


## A 200 x 150 m rectangle with a 60 x 90 m notch cut out of its top edge (CCW, concave).
func _notch_boundary() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(200.0, 0.0), Vector2(200.0, 150.0), Vector2(130.0, 150.0),
		Vector2(130.0, 60.0), Vector2(70.0, 60.0), Vector2(70.0, 150.0), Vector2(0.0, 150.0),
	])


## Regression: an existing road that leaves a concave boundary and re-enters must come back as
## two exactly clipped spans, not one polyline joined across the outside gap (a road the player
## never built, and a chord that crosses the notch).
func test_existing_road_reentering_a_concave_boundary_is_not_joined() -> void:
	var boundary := _notch_boundary()
	var entries := [
		_entry("e1", Vector2(20.0, 0.0), Vector2(0.0, 1.0)),
		_entry("e2", Vector2(180.0, 0.0), Vector2(0.0, 1.0)),
	]
	var existing := [{
		"segment_id": &"seg_notch",
		"points": PackedVector2Array([Vector2(0.0, 100.0), Vector2(200.0, 100.0)]),
		"half_width": 5.0,
		"profile_id": &"street",
	}]
	var result := _generate(&"grid", boundary, entries, {}, existing)
	var spans: Array = []
	var base_keys: Dictionary = {}
	for edge in result["edges"] as Array:
		if StringName(str(edge["source"])) != &"existing":
			continue
		spans.append(edge)
		base_keys[_base_key(String(edge["key"]))] = true
		check_eq(StringName(str(edge["existing_segment_id"])), &"seg_notch",
			"every span keeps the segment id")
		var points: PackedVector2Array = edge["points"]
		var low := INF
		var high := -INF
		for point in points:
			low = minf(low, point.x)
			high = maxf(high, point.x)
			check_true(_inside(point, boundary), "a span sample stays inside the boundary")
		check_true(high <= 70.5 or low >= 129.5,
			"no span crosses the notch (x %.1f..%.1f)" % [low, high])
	check_eq(base_keys.size(), 2, "the re-entering road is two spans, not one")
	var sorted_keys: Array = base_keys.keys()
	sorted_keys.sort()
	check_eq(sorted_keys, ["g:existing:seg_notch", "g:existing:seg_notch:1"],
		"span keys are structural: span 0 keeps the plain key")

	var total := 0.0
	var ends: Array[Vector2] = []
	for edge in spans:
		var points: PackedVector2Array = edge["points"]
		total += _polyline_length(points)
		ends.append(points[0])
		ends.append(points[points.size() - 1])
	check_true(total <= 145.0, "the spans total 140 m, not a 200 m chord (%.1f m)" % total)
	check_true(_has_end_near(ends, Vector2(70.0, 100.0), 1.0),
		"the first span is cut exactly where the road leaves the shape")
	check_true(_has_end_near(ends, Vector2(130.0, 100.0), 1.0),
		"the second span starts exactly where it comes back")
	var codes: Array = []
	for issue in result["issues"] as Array:
		codes.append(StringName(str(issue["code"])))
	check_true(codes.has(&"existing_road_split"), "the split is reported as an advisory")


func _has_end_near(ends: Array[Vector2], point: Vector2, tolerance: float) -> bool:
	for end_point in ends:
		if end_point.distance_to(point) <= tolerance:
			return true
	return false


func test_two_bike_entries_make_a_greenway_with_spurs() -> void:
	var boundary := _rect(300.0, 200.0)
	var entries := [
		_entry("b1", Vector2(75.0, 0.0), Vector2(0.0, 1.0), &"bike"),
		_entry("b2", Vector2(225.0, 200.0), Vector2(0.0, -1.0), &"bike"),
	]
	var result := _generate(&"grid", boundary, entries)
	_check_graph(result, boundary, "greenway")
	var bike_edges := _edges_of_class(result, &"bike")
	check_true(bike_edges.size() >= 2, "the greenway exists (got %d bike edges)" % bike_edges.size())
	var spur_roots: Array[Vector2] = []
	var positions := _positions(result)
	for edge in result["edges"] as Array:
		if not String(edge["key"]).begins_with("g:path:spur:"):
			continue
		spur_roots.append(positions[edge["a"]])
	check_true(spur_roots.size() >= 2, "spurs are placed (got %d)" % spur_roots.size())
	for i in range(1, spur_roots.size()):
		var gap := spur_roots[i - 1].distance_to(spur_roots[i])
		check_true(gap >= 55.0 and gap <= 105.0,
			"spurs are 60-100 m apart (got %.1f)" % gap)


## Park zones are plain plan data (`{category: "park", polygon}`); the greenway routes on a
## park-discounted cost field, so it detours into a park that sits beside its direct line.
func test_park_zone_pulls_the_greenway() -> void:
	var boundary := _rect(300.0, 200.0)
	var entries := [
		_entry("b1", Vector2(75.0, 0.0), Vector2(0.0, 1.0), &"bike"),
		_entry("b2", Vector2(225.0, 200.0), Vector2(0.0, -1.0), &"bike"),
	]
	# A parallelogram parallel to the b1 -> b2 corridor, 20 m to one side of it: the plain route
	# never enters it, a park-discounted route cuts through its 100 m length.
	var along := Vector2(0.6, 0.8)
	var across := Vector2(-0.8, 0.6)
	var centre := Vector2(150.0, 100.0)
	var park := PackedVector2Array([
		centre + along * 50.0 + across * -20.0,
		centre + along * 50.0 + across * -75.0,
		centre - along * 50.0 + across * -75.0,
		centre - along * 50.0 + across * -20.0,
	])
	var plain := _generate(&"grid", boundary, entries)
	var zoned_params := {
		"zone_polygons": [{"category": &"park", "polygon": park}],
	}
	var zoned := _generate(&"grid", boundary, entries, zoned_params)
	_check_graph(plain, boundary, "greenway without park zones")
	_check_graph(zoned, boundary, "greenway with park zones")
	var plain_inside := _bike_length_inside(plain, park)
	var zoned_inside := _bike_length_inside(zoned, park)
	check_lt(plain_inside, 5.0, "the plain greenway stays out of the park")
	check_true(zoned_inside > 30.0,
		"the park-zone greenway cuts through the park (%.1f m inside)" % zoned_inside)
	check_true(zoned_inside > plain_inside + 25.0,
		"the park-zone greenway spends more length in the park (%.1f m vs %.1f m)" % [zoned_inside, plain_inside])
	check_eq(var_to_str(zoned), var_to_str(_generate(&"grid", boundary, entries, zoned_params)),
		"a park-zone plan is still deterministic")


## No zone key and an empty zone list must be the same plan, byte for byte: routing gains no
## randomness and no default from the park field.
func test_park_zones_absent_leave_the_plan_unchanged() -> void:
	var boundary := _rect(300.0, 200.0)
	var entries := [
		_entry("b1", Vector2(75.0, 0.0), Vector2(0.0, 1.0), &"bike"),
		_entry("b2", Vector2(225.0, 200.0), Vector2(0.0, -1.0), &"bike"),
	]
	var bare := var_to_str(_generate(&"grid", boundary, entries))
	check_true(bare == var_to_str(_generate(&"grid", boundary, entries, {"zone_polygons": []})),
		"an empty zone list changes nothing")
	var commercial := PackedVector2Array([
		Vector2(60.0, 60.0), Vector2(260.0, 60.0), Vector2(260.0, 150.0), Vector2(60.0, 150.0),
	])
	check_true(bare == var_to_str(_generate(&"grid", boundary, entries, {
		"zone_polygons": [{"category": &"commercial", "polygon": commercial}],
	})), "a non-park zone changes nothing")
	check_eq(StreetSynth.park_polygons({}).size(), 0, "park_polygons() is empty without the key")
	check_eq(StreetSynth.park_polygons({"zone_polygons": []}).size(), 0, "park_polygons() is empty for []")


## Length of bike-edge samples whose midpoint lies inside `park`.
func _bike_length_inside(result: Dictionary, park: PackedVector2Array) -> float:
	var total := 0.0
	for edge in _edges_of_class(result, &"bike"):
		var points: PackedVector2Array = edge["points"]
		for i in range(1, points.size()):
			if Geom2D.point_in_polygon((points[i - 1] + points[i]) * 0.5, park):
				total += points[i - 1].distance_to(points[i])
	return total


func test_profile_half_widths_come_from_params() -> void:
	var boundary := _rect(200.0, 150.0)
	var entries := _two_entries(200.0, 150.0)
	var widths := {"street": 8.0, "avenue": 11.0}
	var result := _generate(&"grid", boundary, entries, {"profile_half_widths": widths})
	for edge in _edges_of_class(result, &"local"):
		check_almost(float(edge["half_width"]), 8.0, 0.001, "local half width comes from params")
	for edge in _edges_of_class(result, &"collector"):
		check_almost(float(edge["half_width"]), 11.0, 0.001, "collector half width comes from params")


func test_invalid_boundary_reports_a_blocking_issue() -> void:
	var result := StreetSynth.generate(PackedVector2Array([Vector2.ZERO, Vector2.ONE]), [], {})
	check_eq(int(result["version"]), 1, "an invalid boundary still answers the schema")
	check_true((result["nodes"] as Array).is_empty(), "no nodes are invented")
	var issues: Array = result["issues"]
	check_eq(issues.size(), 1, "exactly one issue")
	if issues.is_empty():
		return
	check_eq(StringName(str(issues[0]["code"])), &"boundary_invalid", "the issue names the cause")
	check_eq(StringName(str(issues[0]["severity"])), &"blocking", "the issue blocks")


func test_default_profile_table_is_published() -> void:
	for key in [&"street", &"avenue", &"alley", &"walkway", &"bike"]:
		check_true(StreetSynth.DEFAULT_PROFILE_HALF_WIDTHS.has(key), "default half width for %s" % key)
		check_true(float(StreetSynth.DEFAULT_PROFILE_HALF_WIDTHS[key]) > 0.0,
			"%s half width is positive" % key)


func test_zero_entries_still_generates_with_an_advisory() -> void:
	var boundary := _rect(200.0, 150.0)
	var result := _generate(&"grid", boundary, [])
	var codes: Array = []
	for issue in result["issues"] as Array:
		codes.append(StringName(str(issue["code"])))
	check_true(codes.has(&"no_road_entry"), "a plan with no road entry says so")
	var worst := _min_junction_angle(result)
	check_true(worst >= 45.0 - ANGLE_TOLERANCE, "angles hold without an entry (worst %.2f)" % worst)


## Advisory budget (skills/08 §7): warns, never fails. The number lands in the CP1.3 report.
func test_400_grid_stays_inside_the_budget() -> void:
	var boundary := _rect(400.0, 400.0)
	var entries := _two_entries(400.0, 400.0)
	var started := Time.get_ticks_usec()
	var result := _generate(&"grid", boundary, entries)
	var elapsed_ms := float(Time.get_ticks_usec() - started) / 1000.0
	print("PERF cp13_400_grid: %.1f ms" % elapsed_ms)
	if elapsed_ms > 150.0:
		push_warning("PERF cp13_400_grid: %.1f ms exceeds the 150 ms advisory budget" % elapsed_ms)
	check_true((result["edges"] as Array).size() >= 4, "a 400 x 400 plan generates streets")
	_check_graph(result, boundary, "400 x 400 grid")
