extends "res://tests/TestCase.gd"
## CP4.2 — existing roads, external links and neighbouring communities.
## Seams: `ExistingRoadAdoption.collect`, `ExternalLinker.resolve`, `NeighbourSnap.snap`,
## `NeighbourSnap.pair_entries`, and `StreetSynth.generate(..., existing)` with adopted edges
## and `pair_id` entries.

const ROAD_HALF := 9.0
const ROAD_SIDEWALK := 3.0


# --- fixtures ------------------------------------------------------------------------------


func _rect(width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(width, 0.0), Vector2(width, height), Vector2(0.0, height),
	])


## The rows `RoadNetwork.query_edges_in_rect` publishes: one 2 m curb span per side.
func _curb_rows(
	y: float,
	x0: float,
	x1: float,
	half: float = ROAD_HALF,
	sidewalk: float = ROAD_SIDEWALK,
	segment_id: String = "seg_road"
) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var x := x0
	while x < x1 - 0.001:
		var next := minf(x + 2.0, x1)
		var p := Vector2(x, y)
		var q := Vector2(next, y)
		var tangent := (q - p).normalized()
		var right := Vector2(-tangent.y, tangent.x)
		for side in [1, -1]:
			rows.append({
				"segment_id": StringName(segment_id),
				"a": p + right * half * float(side),
				"b": q + right * half * float(side),
				"side": side,
				"half_width": half,
				"sidewalk_width": sidewalk,
			})
		x = next
	return rows


func _entry(id: String, pos: Vector2, inward: Vector2, mode: StringName = &"road") -> Dictionary:
	return {"id": StringName(id), "mode": mode, "pos": pos, "inward": inward}


func _two_entries(width: float, height: float) -> Array[Dictionary]:
	return [
		_entry("e1", Vector2(width * 0.25, 0.0), Vector2(0.0, 1.0)),
		_entry("e2", Vector2(width * 0.75, height), Vector2(0.0, -1.0)),
	]


func _generate(
	boundary: PackedVector2Array,
	entries: Array,
	extra: Dictionary = {},
	existing: Array = []
) -> Dictionary:
	var params: Dictionary = {"pattern": &"grid"}
	for key in extra.keys():
		params[key] = extra[key]
	return StreetSynth.generate(boundary, entries, params, existing)


# --- graph reading helpers -----------------------------------------------------------------


func _edge_points(edge: Dictionary) -> PackedVector2Array:
	return edge.get("points", PackedVector2Array())


func _outward(edge: Dictionary, node_key: StringName) -> Vector2:
	var points := _edge_points(edge)
	if points.size() < 2:
		return Vector2.ZERO
	var from_start: bool = edge["a"] == node_key
	var origin := points[0] if from_start else points[points.size() - 1]
	var probe := origin
	var walked := 0.0
	if from_start:
		for i in range(1, points.size()):
			walked += points[i - 1].distance_to(points[i])
			probe = points[i]
			if walked >= 2.5:
				break
	else:
		for i in range(points.size() - 2, -1, -1):
			walked += points[i].distance_to(points[i + 1])
			probe = points[i]
			if walked >= 2.5:
				break
	var direction := probe - origin
	return direction.normalized() if direction.length_squared() > 0.0001 else Vector2.ZERO


func _junction_angle(result: Dictionary, node_key: StringName) -> float:
	var directions: Array[Vector2] = []
	for raw in result["edges"] as Array:
		var edge: Dictionary = raw
		if edge["a"] != node_key and edge["b"] != node_key:
			continue
		var direction := _outward(edge, node_key)
		if direction.length_squared() > 0.0:
			directions.append(direction)
	var worst := 180.0
	for i in directions.size():
		for j in range(i + 1, directions.size()):
			var angle := rad_to_deg(acos(clampf(directions[i].dot(directions[j]), -1.0, 1.0)))
			if angle < worst:
				worst = angle
	return worst


func _worst_junction(result: Dictionary) -> Dictionary:
	var worst: Dictionary = {"key": &"", "angle": 180.0, "arms": ""}
	for raw in result["nodes"] as Array:
		var node: Dictionary = raw
		var key := StringName(node["key"])
		var angle := _junction_angle(result, key)
		if angle >= float(worst["angle"]):
			continue
		var arms: Array[String] = []
		for raw_edge in result["edges"] as Array:
			var edge: Dictionary = raw_edge
			if edge["a"] == key or edge["b"] == key:
				var points := _edge_points(edge)
				arms.append("%s/%s:%s(%s>%s a=%s b=%s)" % [edge["class"], edge["source"], edge["key"],
					edge["a"], edge["b"], points[0], points[points.size() - 1]])
		worst = {"key": key, "angle": angle, "pos": node["pos"], "arms": ",".join(arms)}
	return worst


func _edges_where(result: Dictionary, source: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in result["edges"] as Array:
		var edge: Dictionary = raw
		if StringName(str(edge["source"])) == source:
			out.append(edge)
	return out


func _new_street_metres(result: Dictionary) -> float:
	var total := 0.0
	for raw in result["edges"] as Array:
		var edge: Dictionary = raw
		var edge_class := StringName(str(edge["class"]))
		if StringName(str(edge["source"])) == &"existing" or edge_class == &"existing":
			continue
		if edge_class == &"bike" or edge_class == &"walk":
			continue
		total += RoadDraftMath.polyline_length(_edge_points(edge))
	return total


# --- existing roads ------------------------------------------------------------------------


func test_existing_road_is_adopted_at_its_true_half_width() -> void:
	var rows := _curb_rows(75.0, -20.0, 220.0, 9.0, 3.0, "seg_avenue")
	var adoption := ExistingRoadAdoption.collect(_rect(200.0, 150.0), rows)
	var adopted: Array = adoption["rows"]
	check_true(adopted.size() >= 1, "the road crossing the area is adopted")
	check_eq(adoption["inside_count"], 1, "one inside span")
	check_eq(adoption["along_count"], 0, "no along-boundary span for a road through the middle")
	var row: Dictionary = adopted[0]
	check_almost(float(row["half_width"]), 9.0, 0.001, "the true 9 m half width is kept, not the 6 m default")
	check_almost(float(row["sidewalk_width"]), 3.0, 0.001, "the sidewalk width is carried")
	check_eq(StringName(str(row["profile_id"])), &"avenue", "the profile follows the true width")
	check_true(bool(row["protected"]), "the adopted road is protected")
	check_true(bool(row["preclipped"]), "the adopted row is already clipped")
	check_almost(ExistingRoadAdoption.total_length(adopted), 200.0, 0.5, "clipped exactly at the boundary")


func test_road_along_the_boundary_is_adopted() -> void:
	var rows := _curb_rows(-4.0, 0.0, 100.0, 3.0, 1.0, "seg_along")
	var adoption := ExistingRoadAdoption.collect(_rect(100.0, 100.0), rows)
	var adopted: Array = adoption["rows"]
	check_true(adopted.size() >= 1, "a road whose sidewalk touches the boundary is adopted")
	check_true(int(adoption["along_count"]) >= 1, "it is classified as along the boundary")
	check_eq(StringName(str((adopted[0] as Dictionary)["position"])), &"along", "row position is along")
	check_almost(float((adopted[0] as Dictionary)["half_width"]), 3.0, 0.001, "true 3 m half width")


func test_existing_road_crossing_the_area_is_kept_joined_and_free() -> void:
	var boundary := _rect(200.0, 150.0)
	var rows := _curb_rows(75.0, -20.0, 220.0)
	var adoption := ExistingRoadAdoption.collect(boundary, rows)
	var result := _generate(boundary, _two_entries(200.0, 150.0), {
		"grid_angle_deg": 0.0,
		"adopted_edges": adoption["rows"],
	})
	var existing := _edges_where(result, &"existing")
	check_true(existing.size() >= 1, "the existing road survives generation")
	var found := false
	var length := 0.0
	for edge in existing:
		if StringName(str(edge["existing_segment_id"])) == &"seg_road":
			found = true
			length += RoadDraftMath.polyline_length(_edge_points(edge))
			check_almost(float(edge["half_width"]), 9.0, 0.001, "the graph keeps the adopted width")
	check_true(found, "the adopted segment id reaches the graph")
	check_almost(length, 200.0, 1.0, "the road crosses the whole area")
	var worst_junction := _worst_junction(result)
	check_true(float(worst_junction["angle"]) >= 45.0 - 0.05,
		"every junction is 45 degrees or more (worst %.1f at %s %s: %s)" % [worst_junction["angle"], worst_junction["key"], worst_junction.get("pos", Vector2.ZERO), worst_junction["arms"]])

	# Charged 0: the quote's street metres are exactly the non-existing street metres.
	var quote := QuoteEstimator.quote({"street_graph": result}, {})
	check_almost(float(quote["new_street_m"]), _new_street_metres(result), 0.01,
		"no adopted metre is charged (%.1f m vs %.1f m)" % [quote["new_street_m"], _new_street_metres(result)])
	# No generated street duplicates the road: nothing runs alongside it for most of its length.
	var worst := 0.0
	for raw in result["edges"] as Array:
		var edge: Dictionary = raw
		if StringName(str(edge["source"])) == &"existing":
			continue
		worst = maxf(worst, StreetSynth.street_overlap_ratio(
			_edge_points(edge), adoption["rows"], float(edge["half_width"])
		))
	check_true(worst <= 0.5, "no new street is laid on top of the existing road (worst %.2f)" % worst)

	# Determinism with adopted rows.
	var again := _generate(boundary, _two_entries(200.0, 150.0), {
		"grid_angle_deg": 0.0,
		"adopted_edges": adoption["rows"],
	})
	check_eq(var_to_str(result), var_to_str(again), "adoption keeps generation byte-identical")


func _canonical_boundary() -> PackedVector2Array:
	var half := Vector2(80.0, 60.0)
	return PackedVector2Array([
		Vector2(-half.x, -half.y), Vector2(half.x, -half.y),
		Vector2(half.x, half.y), Vector2(-half.x, half.y),
	])


func _canonical_entries() -> Array[Dictionary]:
	return [
		_entry("e1", Vector2(-40.0, -60.0), Vector2(0.0, 1.0)),
		_entry("e2", Vector2(40.0, 60.0), Vector2(0.0, -1.0)),
	]


## Every node touched by an edge reaches every other one (an isolated bend is not a street).
func _is_connected(result: Dictionary) -> bool:
	var adjacency: Dictionary = {}
	for raw in result["edges"] as Array:
		var edge: Dictionary = raw
		var a: StringName = edge["a"]
		var b: StringName = edge["b"]
		if not adjacency.has(a):
			adjacency[a] = []
		if not adjacency.has(b):
			adjacency[b] = []
		(adjacency[a] as Array).append(b)
		(adjacency[b] as Array).append(a)
	if adjacency.is_empty():
		return true
	var keys: Array = adjacency.keys()
	var start: StringName = keys[0]
	var seen: Dictionary = {start: true}
	var queue: Array[StringName] = [start]
	while not queue.is_empty():
		var current: StringName = queue.pop_front()
		for neighbour in adjacency[current] as Array:
			if seen.has(neighbour):
				continue
			seen[neighbour] = true
			queue.append(neighbour)
	return seen.size() == adjacency.size()


func _blocking_codes(result: Dictionary) -> Array[String]:
	var codes: Array[String] = []
	for raw in result["issues"] as Array:
		var issue: Dictionary = raw
		if StringName(str(issue["severity"])) != &"blocking":
			continue
		var code := String(issue["code"])
		if not codes.has(code):
			codes.append(code)
	return codes


func test_adopted_road_keeps_id_width_and_centreline_across_a_gap() -> void:
	var boundary := _rect(200.0, 150.0)
	var rows: Array[Dictionary] = []
	for span in [[20.0, 60.0], [90.0, 130.0]]:
		for row in _curb_rows(75.0, float(span[0]), float(span[1]), 7.5, 2.5, "seg_gap"):
			rows.append(row)
	var adoption := ExistingRoadAdoption.collect(boundary, rows)
	var adopted: Array = adoption["rows"]
	check_eq(adopted.size(), 2, "a gap in the published rows becomes two adopted spans, not one chord")
	for raw in adopted:
		var row: Dictionary = raw
		check_eq(StringName(str(row["segment_id"])), &"seg_gap", "the source segment id is preserved")
		check_almost(float(row["half_width"]), 7.5, 0.001, "the source half width is preserved")
		var points: PackedVector2Array = row["points"]
		check_almost(points[0].y, 75.0, 0.001, "the centreline is the real one")
		check_almost(points[points.size() - 1].y, 75.0, 0.001, "at both ends")
	check_almost(ExistingRoadAdoption.total_length(adopted), 80.0, 0.5, "40 m + 40 m, no 30 m bridge")


func test_every_adopted_road_keeps_its_own_width() -> void:
	var boundary := _rect(200.0, 150.0)
	var rows: Array[Dictionary] = []
	for row in _curb_rows(40.0, 0.0, 200.0, 9.0, 3.0, "seg_avenue"):
		rows.append(row)
	for row in _curb_rows(110.0, 0.0, 200.0, 3.0, 1.0, "seg_alley"):
		rows.append(row)
	var adoption := ExistingRoadAdoption.collect(boundary, rows)
	var widths: Dictionary = {}
	for raw in adoption["rows"] as Array:
		var row: Dictionary = raw
		widths[StringName(str(row["segment_id"]))] = float(row["half_width"])
	check_almost(float(widths.get(&"seg_avenue", 0.0)), 9.0, 0.001, "the avenue keeps 9 m")
	check_almost(float(widths.get(&"seg_alley", 0.0)), 3.0, 0.001, "the alley keeps 3 m")


func _components_summary(result: Dictionary) -> String:
	var adjacency: Dictionary = {}
	var positions: Dictionary = {}
	for raw in result["nodes"] as Array:
		var node: Dictionary = raw
		positions[StringName(node["key"])] = node["pos"]
		adjacency[StringName(node["key"])] = []
	for raw in result["edges"] as Array:
		var edge: Dictionary = raw
		(adjacency[edge["a"]] as Array).append(edge["b"])
		(adjacency[edge["b"]] as Array).append(edge["a"])
	var seen: Dictionary = {}
	var parts: Array[String] = []
	for raw_key in adjacency.keys():
		var key: StringName = raw_key
		if seen.has(key):
			continue
		var group: Array[StringName] = [key]
		seen[key] = true
		var cursor := 0
		while cursor < group.size():
			for neighbour in adjacency[group[cursor]] as Array:
				if not seen.has(neighbour):
					seen[neighbour] = true
					group.append(neighbour)
			cursor += 1
		var pos: Vector2 = positions.get(key, Vector2.ZERO)
		var label := "%d@(%.0f,%.0f)" % [group.size(), pos.x, pos.y]
		if group.size() <= 3:
			var keys: Array[String] = []
			for node_key in group:
				keys.append(str(node_key))
			label += "[" + ";".join(keys) + "]"
		parts.append(label)
	parts.sort()
	return ", ".join(parts)


func test_canonical_grid_with_deep_lots_is_connected() -> void:
	for depth in [24.0, 30.0]:
		for seed_value in [1, 2, 4, 7]:
			var result := _generate(_canonical_boundary(), _canonical_entries(), {
				"seed": seed_value,
				"lot_depth_m": depth,
				"rear_alleys": true,
			})
			var codes := _blocking_codes(result)
			check_true(codes.is_empty(),
				"depth %.0f seed %d: no blocking issue (got %s)" % [depth, seed_value, ",".join(codes)])
			check_true(_is_connected(result),
				"depth %.0f seed %d: the grid is connected (%s)" % [depth, seed_value, _components_summary(result)])
			var worst := _worst_junction(result)
			check_true(float(worst["angle"]) >= 45.0 - 0.05,
				"depth %.0f seed %d: junctions >= 45 (worst %.1f)" % [depth, seed_value, worst["angle"]])


func test_deep_lot_grid_never_overlaps_or_moves_an_adopted_road() -> void:
	var boundary := _canonical_boundary()
	var rows := _curb_rows(10.0, -100.0, 100.0, 9.0, 3.0, "seg_canonical")
	var adoption := ExistingRoadAdoption.collect(boundary, rows)
	var adopted: Array = adoption["rows"]
	check_true(adopted.size() >= 1, "the road is adopted on the canonical fixture")
	var source: Dictionary = adopted[0]
	var source_points: PackedVector2Array = source["points"]
	for depth in [24.0, 30.0]:
		for seed_value in [1, 4, 7]:
			var result := _generate(boundary, _canonical_entries(), {
				"seed": seed_value,
				"lot_depth_m": depth,
				"rear_alleys": true,
				"adopted_edges": adopted,
			})
			var existing := _edges_where(result, &"existing")
			var found := false
			var direction := (source_points[source_points.size() - 1] - source_points[0]).normalized()
			var normal := Vector2(-direction.y, direction.x)
			var source_length := RoadDraftMath.polyline_length(source_points)
			var low := INF
			var high := -INF
			var off_line := 0.0
			for edge in existing:
				if StringName(str(edge["existing_segment_id"])) != &"seg_canonical":
					continue
				found = true
				check_almost(float(edge["half_width"]), 9.0, 0.001,
					"depth %.0f seed %d: width unchanged" % [depth, seed_value])
				# The edge may be split at a crossing: what must not move is the centreline.
				for point in _edge_points(edge):
					var relative := point - source_points[0]
					low = minf(low, relative.dot(direction))
					high = maxf(high, relative.dot(direction))
					off_line = maxf(off_line, absf(relative.dot(normal)))
			check_true(found, "depth %.0f seed %d: the road survives" % [depth, seed_value])
			check_almost(low, 0.0, 0.5,
				"depth %.0f seed %d: the road still starts where the world starts it" % [depth, seed_value])
			check_almost(high, source_length, 0.5,
				"depth %.0f seed %d: and ends where it ended" % [depth, seed_value])
			check_true(off_line <= 0.01,
				"depth %.0f seed %d: no sample left the centreline (%.3f m)" % [depth, seed_value, off_line])
			var worst := 0.0
			var worst_edge := ""
			for raw in result["edges"] as Array:
				var edge: Dictionary = raw
				if StringName(str(edge["source"])) == &"existing":
					continue
				var ratio := StreetSynth.street_overlap_ratio(
					_edge_points(edge), adopted, float(edge["half_width"])
				)
				if ratio > worst:
					worst = ratio
					worst_edge = "%s %s/%.1fm" % [edge["key"], edge["class"],
						RoadDraftMath.polyline_length(_edge_points(edge))]
			check_true(worst <= 0.5,
				"depth %.0f seed %d: no street runs along the road (worst %.2f at %s)" % [
					depth, seed_value, worst, worst_edge])


func test_legacy_existing_road_fixture_stays_legal() -> void:
	var existing := [{
		"segment_id": &"seg_test",
		"points": PackedVector2Array([Vector2(0.0, 75.0), Vector2(200.0, 75.0)]),
		"half_width": 6.0,
		"profile_id": &"street",
	}]
	var result := _generate(_rect(200.0, 150.0), _two_entries(200.0, 150.0), {
		"grid_angle_deg": 0.0,
	}, existing)
	var worst := _worst_junction(result)
	check_true(float(worst["angle"]) >= 45.0 - 0.05,
		"CP1.3's raw-road fixture stays legal (worst %.1f at %s %s: %s)" % [
			worst["angle"], worst["key"], worst.get("pos", Vector2.ZERO), worst["arms"]])
	check_true(_is_connected(result), "CP1.3's raw-road fixture stays whole: %s" % _components_summary(result))
	check_eq(_blocking_codes(result), [],
		"CP1.3's raw-road fixture reports no blocking issue: %s" % str(result["issues"]))


func test_short_adopted_road_is_never_pruned() -> void:
	var boundary := _rect(200.0, 150.0)
	var rows := _curb_rows(100.0, 100.0, 108.0, 6.0, 2.0, "seg_short")
	var adoption := ExistingRoadAdoption.collect(boundary, rows)
	check_almost(ExistingRoadAdoption.total_length(adoption["rows"]), 8.0, 0.5,
		"an 8 m road is adopted whole")
	var result := _generate(boundary, _two_entries(200.0, 150.0), {
		"adopted_edges": adoption["rows"],
	})
	var kept := false
	for edge in _edges_where(result, &"existing"):
		if StringName(str(edge["existing_segment_id"])) == &"seg_short":
			kept = true
	check_true(kept, "an adopted road shorter than a lot width is not pruned as a stub")


# --- external links ------------------------------------------------------------------------


func test_entry_three_metres_off_a_segment_t_links() -> void:
	var roads := _curb_rows(75.0, -20.0, 220.0, 6.0, 2.0)
	var result := ExternalLinker.resolve([
		_entry("e_t", Vector2(100.0, 78.0), Vector2(0.0, -1.0)),
	], roads)
	var link: Dictionary = (result["links"] as Array)[0]
	check_eq(StringName(str(link["kind"])), &"t", "an entry 3 m off the segment is a T")
	check_true(bool(link["ok"]), "the T link is legal")
	check_almost(float(link["angle_deg"]), 90.0, 0.5, "it meets the road at 90 degrees")
	var edges: Array = link["edges"]
	check_eq(edges.size(), 1, "one connector edge")
	var edge: Dictionary = edges[0]
	check_almost((edge["b_pos"] as Vector2).x, 100.0, 0.01, "the connector lands under the entry")
	check_almost((edge["b_pos"] as Vector2).y, 75.0, 0.01, "on the segment centreline")
	check_eq((result["junctions"] as Array).size(), 1, "the commit gets one junction to insert")
	check_eq(int(((result["junctions"] as Array)[0] as Dictionary)["arms"]), 3, "a T has three arms")
	check_true((result["preview"] as Array).size() >= 1, "preview geometry is returned")


func test_straight_through_road_produces_a_crossing() -> void:
	var roads := _curb_rows(75.0, -20.0, 220.0, 6.0, 2.0)
	var result := ExternalLinker.resolve([
		_entry("e_x", Vector2(100.0, 75.0), Vector2(0.0, 1.0)),
	], roads)
	var link: Dictionary = (result["links"] as Array)[0]
	check_eq(StringName(str(link["kind"])), &"crossing", "a road continuing across the boundary is a crossing")
	check_eq((link["edges"] as Array).size(), 0, "a crossing adds no connector geometry")
	var junction: Dictionary = link["junction"]
	check_eq(int(junction["arms"]), 4, "four arms")
	check_true(bool(junction["weld"]), "the plan street welds onto the road node")
	check_true((result["preview"] as Array).size() >= 1, "crossing arms are previewed")


func test_bike_entry_gets_a_curb_transition() -> void:
	var roads := _curb_rows(75.0, -20.0, 220.0, 6.0, 2.0)
	var result := ExternalLinker.resolve([
		_entry("e_bike", Vector2(100.0, 90.0), Vector2(0.0, -1.0), &"bike"),
	], roads)
	var link: Dictionary = (result["links"] as Array)[0]
	check_eq(StringName(str(link["kind"])), &"curb", "a bike entry gets a curb transition")
	var edges: Array = link["edges"]
	check_eq(edges.size(), 1, "one ramp edge")
	var edge: Dictionary = edges[0]
	check_eq(StringName(str(edge["class"])), &"bike", "the ramp is a bike path, not a road")
	check_almost((edge["b_pos"] as Vector2).y, 82.0, 0.01, "it lands on the sidewalk, 6 m + half a 2 m walk")
	check_eq(StringName(str((result["preview"] as Array)[0]["kind"])), &"curb", "curb preview")


# --- neighbours ----------------------------------------------------------------------------


func test_second_community_snaps_to_exact_shared_vertices_with_no_overlap() -> void:
	var first := _rect(100.0, 100.0)
	var second := PackedVector2Array([
		Vector2(99.7, 0.0), Vector2(180.0, 0.0), Vector2(180.0, 100.0), Vector2(99.7, 100.0),
	])
	var snap := NeighbourSnap.snap(second, [{"community_id": &"a", "polygon": first}])
	check_true(float(snap["overlap_before_m2"]) > 1.0, "the drawn shape really overlapped")
	check_almost(float(snap["overlap_after_m2"]), 0.0, 0.001, "zero overlap after snapping")
	check_true(bool(snap["ok"]), "snap reports success")
	var boundary: PackedVector2Array = snap["boundary"]
	check_eq(boundary[0], Vector2(100.0, 0.0), "vertex 0 is the neighbour's vertex, exactly")
	check_eq(boundary[3], Vector2(100.0, 100.0), "vertex 3 is the neighbour's vertex, exactly")
	var shared: Array = snap["shared_edges"]
	check_true(shared.size() >= 1, "the shared edge is reported")
	check_eq(StringName(str((shared[0] as Dictionary)["community_id"])), &"a", "against the neighbour id")
	var overlap := NeighbourSnap.overlap_area(boundary, [{"community_id": &"a", "polygon": first}])
	check_almost(overlap, 0.0, 0.001, "Geometry2D agrees there is no overlap")


## A triangle is the only correct remainder when a neighbour covers everything but one corner:
## refusing it would either loop the boundary or lose the area.
func test_triangular_remainder_is_a_valid_snap() -> void:
	var boundary := _rect(100.0, 100.0)
	var neighbour := PackedVector2Array([
		Vector2(-10.0, -10.0), Vector2(110.0, -10.0), Vector2(110.0, 60.0),
		Vector2(60.0, 110.0), Vector2(-10.0, 110.0),
	])
	var result := NeighbourSnap.snap(boundary, [
		{"community_id": &"c2", "polygon": neighbour},
	])
	var snapped: PackedVector2Array = result["boundary"]
	check_eq(snapped.size(), 3, "the remainder is a triangle, not a refused snap")
	check_almost(absf(Geom2D.signed_area(snapped)), 450.0, 0.5, "the 30 x 30 corner is kept exactly")
	check_eq(int(result["clipped"]), 1, "the neighbour's overlap was cut away")
	check_true(bool(result["ok"]), "a triangular remainder is a valid community")
	check_eq(_blocking_codes(result), [], "and it reports no blocking issue")
	check_almost(float(result["overlap_after_m2"]), 0.0, 0.01, "with no overlap left")


## A ring that crosses itself is not publishable: keep the drawn boundary and say why.
func test_self_crossing_snap_is_refused() -> void:
	var bowtie := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(100.0, 100.0), Vector2(100.0, 0.0), Vector2(0.0, 100.0),
	])
	var result := NeighbourSnap.snap(bowtie, [])
	var codes := _blocking_codes(result)
	check_true(codes.has("snap_self_intersection"), "the crossing is named: %s" % str(codes))
	check_true(not bool(result["ok"]), "a self-crossing snap is not ok")
	check_eq((result["boundary"] as PackedVector2Array).size(), bowtie.size(),
		"the drawn boundary is kept instead")
	check_almost(float(result["overlap_after_m2"]), 0.0, 0.01, "and shares no area with anyone")


## The guard must never touch a shape that was already legal: snapped or not, it comes back
## byte for byte and still `ok`.
func test_simple_boundary_is_left_alone() -> void:
	var boundary := _rect(60.0, 40.0)
	var far := PackedVector2Array([
		Vector2(500.0, 500.0), Vector2(600.0, 500.0), Vector2(600.0, 600.0),
	])
	var result := NeighbourSnap.snap(boundary, [{"community_id": &"c9", "polygon": far}])
	var snapped: PackedVector2Array = result["boundary"]
	check_eq(snapped, boundary, "a valid boundary is returned unchanged")
	check_true(bool(result["ok"]), "and stays ok")
	check_eq(int(result["welded_count"]), 0, "nothing was welded")
	check_eq(int(result["clipped"]), 0, "nothing was clipped")
	check_true((result["shared_edges"] as Array).is_empty(), "nothing is claimed to be shared")


## Adopting a road through the normalised preview must not rewrite the world's geometry: the
## caller's rows keep their own polyline and the adopted spans lie on it.
func test_normalized_preview_adoption_keeps_the_road_geometry() -> void:
	var boundary := _rect(200.0, 150.0)
	var road := PackedVector2Array([
		Vector2(10.0, 75.0), Vector2(90.0, 75.0), Vector2(190.0, 77.0),
	])
	var rows: Array[Dictionary] = [{
		"segment_id": &"seg_geom",
		"points": road,
		"half_width": 7.0,
		"profile_id": &"street",
	}]
	var adoption := ExistingRoadAdoption.collect(boundary, rows)
	var links := ExternalLinker.resolve(_two_entries(200.0, 150.0), rows)
	check_true(not (links.get("links", []) as Array).is_empty(), "the preview resolves its links")
	check_eq(rows.size(), 1, "the caller's rows are not rewritten")
	check_eq(rows[0]["points"], road, "the road's own polyline is untouched")
	check_almost(ExistingRoadAdoption.total_length(rows), 180.02, 0.5, "and so is its length")
	var adopted: Array = adoption["rows"]
	check_true(not adopted.is_empty(), "the road is adopted")
	var worst := 0.0
	for raw in adopted:
		var row: Dictionary = raw
		check_eq(StringName(str(row["segment_id"])), &"seg_geom", "the source id survives")
		check_almost(float(row["half_width"]), 7.0, 0.001, "at its published width")
		for point in row["points"] as PackedVector2Array:
			worst = maxf(worst, _distance_to_polyline(point, road))
	check_true(worst <= 0.5, "the adopted line is the world's line (worst %.3f m)" % worst)


func _distance_to_polyline(point: Vector2, polyline: PackedVector2Array) -> float:
	var best := INF
	for i in range(1, polyline.size()):
		var closest := Geometry2D.get_closest_point_to_segment(point, polyline[i - 1], polyline[i])
		best = minf(best, point.distance_to(closest))
	return best


func test_sliver_under_half_a_metre_snaps_shut() -> void:
	var first := _rect(100.0, 100.0)
	var second := PackedVector2Array([
		Vector2(100.0, 0.0), Vector2(100.0, 20.0), Vector2(99.7, 20.0), Vector2(99.7, 80.0),
		Vector2(100.0, 80.0), Vector2(100.0, 100.0), Vector2(180.0, 100.0), Vector2(180.0, 0.0),
	])
	var snap := NeighbourSnap.snap(second, [{"community_id": &"a", "polygon": first}])
	check_almost(float(snap["overlap_before_m2"]), 18.0, 0.5, "the 0.3 x 60 m sliver was there")
	check_true(int(snap["sliver_count"]) >= 2, "both sliver vertices were projected onto the shared edge")
	check_almost(float(snap["overlap_after_m2"]), 0.0, 0.001, "the sliver is shut")
	var boundary: PackedVector2Array = snap["boundary"]
	check_true(boundary.has(Vector2(100.0, 20.0)), "the sliver vertex snapped to the shared line")
	check_true(boundary.has(Vector2(100.0, 80.0)), "the second sliver vertex snapped too")


func test_paired_entries_make_one_through_street() -> void:
	var pair := NeighbourSnap.pair_entries(
		[_entry("e_a", Vector2(100.0, 50.0), Vector2(-1.0, 0.0))],
		[_entry("e_b", Vector2(102.0, 50.0), Vector2(1.0, 0.0))]
	)
	var pairs: Array = pair["pairs"]
	check_eq(pairs.size(), 1, "the two entries across the shared edge pair")
	check_almost(float((pairs[0] as Dictionary)["distance"]), 2.0, 0.01, "they are 2 m apart")
	var own: Array = pair["entries"]
	var other: Array = pair["other_entries"]
	check_true(StringName(str((own[0] as Dictionary)["pair_id"])) != &"", "the own entry carries the pair id")
	check_eq(
		StringName(str((own[0] as Dictionary)["pair_id"])),
		StringName(str((other[0] as Dictionary)["pair_id"])),
		"both rows share one pair id"
	)

	var entries: Array = []
	for row in own:
		entries.append(row)
	for row in other:
		entries.append(row)
	var result := StreetSynth.generate(_rect(100.0, 100.0), entries, {"pattern": &"grid"}, [])
	var through_key := StringName("g:pair:%s" % str((own[0] as Dictionary)["pair_id"]))
	var through: Dictionary = {}
	var incident := 0
	for raw in result["edges"] as Array:
		var edge: Dictionary = raw
		if StringName(str(edge["key"])) == through_key:
			through = edge
		if edge["a"] == &"n:entry:e_b" or edge["b"] == &"n:entry:e_b":
			incident += 1
	check_true(not through.is_empty(), "one through street joins the pair")
	check_true(
		(through["a"] == &"n:entry:e_a" and through["b"] == &"n:entry:e_b")
		or (through["a"] == &"n:entry:e_b" and through["b"] == &"n:entry:e_a"),
		"the through street ends on both entry nodes"
	)
	check_eq(incident, 1, "the far entry is not given a second trunk")
