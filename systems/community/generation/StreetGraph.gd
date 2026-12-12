class_name StreetGraph
extends RefCounted
## The street graph of DESIGN.md §6.3 (version 1), plus the plan-space geometry the planners
## in this folder need. Pure data: nodes and edges are plain Dictionaries, no scene or service
## access, so the preview pipeline can build one on a worker thread.
##
## Ownership: lane P, CP1.3. Consumers are CP1.4 (block extraction reads `to_dict()`), CP2.2
## (preview), CP2.3 (road batch) and the editing modules in Wave 3.
##
## Junction rule (skills/03 §5): the angle at a node is measured between vectors that point
## *away* from the node, so a straight continuation is 180°, a right angle 90° and a doubling
## back 0°. A node is valid when every pair of departures is >= 45°.

const VERSION := 1

## Cleanup constants (DESIGN.md §6.2). Values are metres/degrees; the collector radius lives in
## StreetSynth because it is a routing budget, not a graph rule.
const MERGE_RADIUS_M := 8.0
const MIN_INTERSECTION_SPACING_M := 30.0
const MIN_JOIN_ANGLE_DEG := 45.0
const ANGLE_EPSILON_DEG := 0.01
const MIN_EDGE_LENGTH_M := 2.0
const MAX_CLEANUP_PASSES := 64
## Generated centreline samples are pulled this far inside the boundary, never onto it.
const BOUNDARY_MARGIN_M := 0.05

var nodes: Dictionary = {}
var edges: Dictionary = {}
var issues: Array[Dictionary] = []


# --- reading -------------------------------------------------------------------------------


func node_count() -> int:
	return nodes.size()


func edge_count() -> int:
	return edges.size()


func node_pos(key: StringName) -> Vector2:
	var node: Dictionary = nodes.get(key, {})
	return node.get("pos", Vector2.ZERO)


func edge_length(key: StringName) -> float:
	var edge: Dictionary = edges.get(key, {})
	if edge.is_empty():
		return 0.0
	return RoadDraftMath.polyline_length(edge["points"])


func degree(key: StringName) -> int:
	var count := 0
	for edge in edges.values():
		var row: Dictionary = edge
		if row["a"] == key or row["b"] == key:
			count += 1
	return count


func incident(key: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for edge_key in edges.keys():
		var row: Dictionary = edges[edge_key]
		if row["a"] == key or row["b"] == key:
			out.append(edge_key as StringName)
	return out


func edge_between(a_key: StringName, b_key: StringName) -> StringName:
	for edge_key in edges.keys():
		var row: Dictionary = edges[edge_key]
		if (row["a"] == a_key and row["b"] == b_key) or (row["a"] == b_key and row["b"] == a_key):
			return edge_key as StringName
	return &""


## The direction leaving `node_key` along `edge_key`, measured a few metres into the edge so a
## curved edge's first 2 m sample does not skew the angle. Points away from the node.
func outward_direction(edge_key: StringName, node_key: StringName) -> Vector2:
	var edge: Dictionary = edges.get(edge_key, {})
	if edge.is_empty():
		return Vector2.ZERO
	var points: PackedVector2Array = edge["points"]
	if points.size() < 2:
		return Vector2.ZERO
	var from_start: bool = edge["a"] == node_key
	var origin := points[0] if from_start else points[points.size() - 1]
	var probe := Vector2.ZERO
	var walked := 0.0
	var count := points.size()
	for i in range(1, count):
		var index := i if from_start else count - 1 - i
		var previous := index - 1 if from_start else index + 1
		walked += points[previous].distance_to(points[index])
		probe = points[index]
		if walked >= 2.5:
			break
	if probe.distance_squared_to(origin) < 0.0001:
		return Vector2.ZERO
	return (probe - origin).normalized()


## Minimum angle between every pair of departures at `node_key` (degrees). 180 = straight
## through, 90 = right angle, 0 = doubling back. Nodes with < 2 edges return 180.
func junction_angle(key: StringName) -> float:
	var incident_keys := incident(key)
	if incident_keys.size() < 2:
		return 180.0
	var directions: Array[Vector2] = []
	for edge_key in incident_keys:
		var direction := outward_direction(edge_key, key)
		if direction.length_squared() > 0.0:
			directions.append(direction)
	var worst := 180.0
	for i in directions.size():
		for j in range(i + 1, directions.size()):
			var angle := rad_to_deg(acos(clampf(directions[i].dot(directions[j]), -1.0, 1.0)))
			if angle < worst:
				worst = angle
	return worst


func min_junction_angle() -> float:
	var worst := 180.0
	var keys := _sorted_keys(nodes.keys())
	for key in keys:
		var angle := junction_angle(key)
		if angle < worst:
			worst = angle
	return worst


func acute_junctions(min_deg: float = MIN_JOIN_ANGLE_DEG) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for key in _sorted_keys(nodes.keys()):
		if degree(key) < 2:
			continue
		var angle := junction_angle(key)
		if angle < min_deg - ANGLE_EPSILON_DEG:
			out.append({"key": key, "angle": angle})
	return out


func is_fully_connected() -> bool:
	if nodes.is_empty():
		return true
	var first: StringName = _sorted_keys(nodes.keys())[0]
	return reachable_from([first]).size() == nodes.size()


## Every node reachable from `start_keys` by walking edges.
func reachable_from(start_keys: Array) -> Dictionary:
	var seen: Dictionary = {}
	var queue: Array[StringName] = []
	for raw in start_keys:
		var key: StringName = raw as StringName
		if nodes.has(key) and not seen.has(key):
			seen[key] = true
			queue.append(key)
	while not queue.is_empty():
		var current: StringName = queue.pop_front()
		for edge_key in incident(current):
			var edge: Dictionary = edges[edge_key]
			var other: StringName = edge["b"] if edge["a"] == current else edge["a"]
			if seen.has(other):
				continue
			seen[other] = true
			queue.append(other)
	return seen


## Node keys grouped into connected components, each sorted; components ordered by first key.
func components() -> Array:
	var remaining := _sorted_keys(nodes.keys())
	var out: Array = []
	while not remaining.is_empty():
		var reached := reachable_from([remaining[0]])
		var group: Array[StringName] = []
		for key in remaining:
			if reached.has(key):
				group.append(key)
		var left: Array[StringName] = []
		for key in remaining:
			if not reached.has(key):
				left.append(key)
		remaining = left
		out.append(group)
	return out


# --- writing -------------------------------------------------------------------------------


func add_node(pos: Vector2, kind: StringName = &"junction", key: StringName = &"") -> StringName:
	var node_key: StringName = key
	if node_key == &"":
		node_key = _unique_key(nodes, &"n:gen")
	if nodes.has(node_key):
		return node_key
	nodes[node_key] = {
		"key": node_key,
		"pos": pos,
		"kind": kind,
		"entry_id": &"",
		"external_node_id": &"",
		"pinned": false,
	}
	return node_key


## Nearest node within `radius`. Ties break on the lower key so a run is reproducible.
func find_node_near(pos: Vector2, radius: float = MERGE_RADIUS_M, ignore: StringName = &"") -> StringName:
	var best: StringName = &""
	var best_distance := radius
	for key in _sorted_keys(nodes.keys()):
		if key == ignore:
			continue
		var distance := node_pos(key).distance_to(pos)
		if distance <= best_distance:
			if best == &"" or distance < best_distance:
				best = key
				best_distance = distance
	return best


func add_edge(
	key: StringName,
	a_key: StringName,
	b_key: StringName,
	edge_class: StringName,
	profile_id: StringName,
	half_width: float,
	source: StringName = &"generated",
	is_curve: bool = false,
	bulge: float = 0.0,
	existing_segment_id: StringName = &"",
	points: PackedVector2Array = PackedVector2Array()
) -> StringName:
	if a_key == b_key or not nodes.has(a_key) or not nodes.has(b_key):
		return &""
	var duplicate := edge_between(a_key, b_key)
	if duplicate != &"":
		return duplicate
	var edge_key: StringName = key if key != &"" else _unique_key(edges, &"g:gen")
	if edges.has(edge_key):
		edge_key = _unique_key(edges, edge_key)
	var a_pos := node_pos(a_key)
	var b_pos := node_pos(b_key)
	var sampled := points
	var curved := is_curve
	var curve_bulge := bulge
	if sampled.is_empty():
		sampled = RoadDraftMath.sample_draft_2d(a_pos, b_pos, curved, curve_bulge)
	elif curved:
		curve_bulge = RoadDraftMath.fit_bulge(sampled)
	edges[edge_key] = {
		"key": edge_key,
		"a": a_key,
		"b": b_key,
		"class": edge_class,
		"profile_id": profile_id,
		"is_curve": curved,
		"bulge": RoadDraftMath.clamp_bulge(a_pos, b_pos, curve_bulge),
		"points": sampled,
		"half_width": half_width,
		"source": source,
		"existing_segment_id": existing_segment_id,
	}
	return edge_key


## Create (or reuse) both endpoint nodes and the edge between them. `prefix` names the keys,
## so `&"grid:v3:a"` / `&"g:grid:v3"` are structural and stable across runs.
func connect_points(
	prefix: String,
	a_pos: Vector2,
	b_pos: Vector2,
	edge_class: StringName,
	profile_id: StringName,
	half_width: float,
	source: StringName = &"generated",
	node_kind: StringName = &"bend"
) -> StringName:
	if a_pos.distance_to(b_pos) < MIN_EDGE_LENGTH_M:
		return &""
	var a_key := find_node_near(a_pos)
	if a_key == &"":
		a_key = add_node(a_pos, node_kind, _node_key_for(prefix, "a"))
	var b_key := find_node_near(b_pos)
	if b_key == &"":
		b_key = add_node(b_pos, node_kind, _node_key_for(prefix, "b"))
	return add_edge(StringName("g:%s" % prefix), a_key, b_key, edge_class, profile_id, half_width, source)


## Split `edge_key` at `point`. The first half keeps the parent key so a split never renames an
## edge the plan already stored; the second half gets `:b`.
func split_edge(key: StringName, point: Vector2) -> StringName:
	if not edges.has(key):
		return &""
	var edge: Dictionary = edges[key]
	var a_key: StringName = edge["a"]
	var b_key: StringName = edge["b"]
	var nearby := find_node_near(point, 0.5)
	if nearby != &"":
		return nearby
	var parent := String(key)
	var node_key: StringName = _unique_key(nodes, StringName("n:%s:s" % parent))
	add_node(point, &"junction", node_key)
	var edge_class: StringName = edge["class"]
	var profile_id: StringName = edge["profile_id"]
	var half_width: float = edge["half_width"]
	var source: StringName = edge["source"]
	var is_curve: bool = edge["is_curve"]
	var bulge: float = edge["bulge"]
	var segment_id: StringName = edge["existing_segment_id"]
	edges.erase(key)
	add_edge(key, a_key, node_key, edge_class, profile_id, half_width, source, is_curve, bulge, segment_id)
	add_edge(StringName("%s:b" % parent), node_key, b_key, edge_class, profile_id, half_width, source, is_curve, bulge, segment_id)
	return node_key


## Split whichever edge passes closest to `point`. Used by the patterns and by the loop/spur
## joins, where the caller has geometry but not the key of the edge it is about to meet.
func split_nearest_edge(point: Vector2, max_distance: float = 1.5) -> StringName:
	var best_key: StringName = &""
	var best_distance := max_distance
	for key in _sorted_keys(edges.keys()):
		var points: PackedVector2Array = edges[key]["points"]
		if points.size() < 2:
			continue
		var closest := Geometry2D.get_closest_point_to_segment(point, points[0], points[points.size() - 1])
		var distance := point.distance_to(closest)
		if distance < best_distance:
			best_distance = distance
			best_key = key
	if best_key == &"":
		return &""
	return split_edge(best_key, point)


## Insert a node wherever two generated edges cross away from their endpoints and split both,
## so every crossing is a real junction with a measurable angle.
func split_crossings() -> void:
	var keys := _sorted_keys(edges.keys())
	for i in keys.size():
		var left: StringName = keys[i]
		if not edges.has(left):
			continue
		for j in range(i + 1, keys.size()):
			var right: StringName = keys[j]
			if right == left or not edges.has(right):
				continue
			var hit := _crossing(left, right)
			if hit == Vector2.INF:
				continue
			var node_key := split_edge(left, hit)
			if node_key != &"":
				split_edge(right, hit)


## Collapse nodes closer than `radius`. The survivor keeps an entry or bulb node, otherwise the
## higher degree, otherwise the lower key.
func merge_nodes(radius: float = MERGE_RADIUS_M) -> void:
	for key in _sorted_keys(nodes.keys()):
		if not nodes.has(key):
			continue
		if nodes[key]["kind"] == &"entry":
			continue
		var other := find_node_near(node_pos(key), radius, key)
		if other != &"":
			merge_two_nodes(key, other)


func merge_two_nodes(a_key: StringName, b_key: StringName) -> StringName:
	if a_key == b_key or not nodes.has(a_key) or not nodes.has(b_key):
		return a_key
	var survivor := a_key
	var victim := b_key
	if nodes[b_key]["kind"] == &"entry":
		survivor = b_key
		victim = a_key
	elif nodes[a_key]["kind"] == &"entry":
		survivor = a_key
		victim = b_key
	elif nodes[b_key]["kind"] == &"bulb" and nodes[a_key]["kind"] != &"bulb":
		survivor = b_key
		victim = a_key
	elif nodes[b_key]["kind"] == &"bulb" and degree(b_key) > degree(a_key):
		survivor = b_key
		victim = a_key
	elif nodes[a_key]["kind"] != &"bulb" and degree(b_key) > degree(a_key):
		survivor = b_key
		victim = a_key
	elif nodes[a_key]["kind"] != &"bulb" and degree(b_key) == degree(a_key) and String(b_key) < String(a_key):
		survivor = b_key
		victim = a_key

	var touched: Array[StringName] = incident(victim)
	for edge_key in touched:
		if not edges.has(edge_key):
			continue
		var edge: Dictionary = edges[edge_key]
		var other: StringName = edge["b"] if edge["a"] == victim else edge["a"]
		if other == survivor:
			edges.erase(edge_key)
			continue
		if edge["a"] == victim:
			edge["a"] = survivor
		if edge["b"] == victim:
			edge["b"] = survivor
		_refresh_points(edge_key)
	# Two parallel edges between the merged pair collapse to one.
	var seen: Dictionary = {}
	for edge_key in _sorted_keys(incident(survivor)):
		var edge: Dictionary = edges[edge_key]
		var pair := "%s|%s" % [edge["a"], edge["b"]]
		if seen.has(pair):
			edges.erase(edge_key)
			continue
		seen[pair] = true
	nodes.erase(victim)
	return survivor


## Remove dead ends shorter than `min_length` (a stub that cannot front a lot). Existing roads
## are never removed. Repeats until nothing changes, so a chain of stubs collapses fully.
func remove_stubs(min_length: float) -> void:
	var changed := true
	var passes := 0
	while changed and passes < MAX_CLEANUP_PASSES:
		changed = false
		passes += 1
		for key in _sorted_keys(edges.keys()):
			if not edges.has(key):
				continue
			var edge: Dictionary = edges[key]
			if edge["source"] == &"existing":
				continue
			if edge_length(key) >= min_length:
				continue
			var a_key: StringName = edge["a"]
			var b_key: StringName = edge["b"]
			if degree(a_key) > 1 and degree(b_key) > 1:
				continue
			var tip: StringName = a_key if degree(a_key) <= 1 else b_key
			# An entry is the community's access point: its connector is never a stub, however
			# short, or a lot-width change would silently cut the plan off from the road.
			if nodes.has(tip) and nodes[tip]["kind"] == &"entry":
				continue
			add_issue(&"street_stub_removed", &"advisory", "Removed a stub shorter than the lot width.", key)
			edges.erase(key)
			if degree(tip) == 0 and nodes[tip]["kind"] != &"entry":
				nodes.erase(tip)
			changed = true


## Keep intersections at least `spacing` apart. Two junctions joined by a shorter edge become
## one junction: the same street layout with the sliver block removed.
func enforce_spacing(spacing: float = MIN_INTERSECTION_SPACING_M) -> void:
	for attempt in MAX_CLEANUP_PASSES:
		var pair := _close_junction_pair(spacing)
		if pair.is_empty():
			return
		merge_two_nodes(pair[0], pair[1])


## Remove the branch that breaks the acute-angle rule at a junction. The through pair (the two
## departures closest to 180°) is kept; ties break on the shorter edge, then on key order.
func prune_acute_junctions(min_deg: float = MIN_JOIN_ANGLE_DEG) -> void:
	_pruned_count = 0
	_prune_acute(min_deg)
	_note_pruned()


## HV1.3: housekeeping, said once per evaluation with a count, as `info`.
func _note_pruned() -> void:
	if _pruned_count <= 0:
		return
	for row in issues:
		if StringName(str(row.get("code", &""))) == &"street_acute_junction_pruned":
			issues.erase(row)
			break
	var total := _pruned_count
	add_issue(
		&"street_acute_junction_pruned", &"info",
		"Pruned 1 branch under 45°." if total == 1 else "Pruned %d branches under 45°." % total
	)


func _prune_acute(min_deg: float) -> void:
	for attempt in MAX_CLEANUP_PASSES:
		var offenders := acute_junctions(min_deg)
		if offenders.is_empty():
			return
		var offender: Dictionary = offenders[0]
		var node_key: StringName = offender["key"]
		var victim := _prunable_edge(node_key)
		if victim == &"":
			add_issue(
				&"street_acute_junction",
				&"blocking",
				"Junction %.1f° cannot be repaired without removing a protected road." % offender["angle"],
				node_key
			)
			return
		_pruned_count += 1
		var tip: StringName = edges[victim]["a"]
		edges.erase(victim)
		if degree(tip) == 0 and nodes.has(tip) and nodes[tip]["kind"] != &"entry":
			nodes.erase(tip)


## Link disconnected pieces with the shortest valid connector, so every generated street is
## reachable from an entry. Connectors respect the same 45° rule as any other junction.
func connect_components(
	edge_class: StringName,
	profile_id: StringName,
	half_width: float
) -> void:
	var index := 0
	for attempt in MAX_CLEANUP_PASSES:
		var groups := components()
		if groups.size() <= 1:
			return
		var candidates: Array[Dictionary] = []
		var first: Array = groups[0]
		for a_key in first:
			for group_index in range(1, groups.size()):
				for b_key in groups[group_index]:
					candidates.append({
						"a": a_key,
						"b": b_key,
						"length": node_pos(a_key).distance_to(node_pos(b_key)),
					})
		candidates.sort_custom(_link_order)
		var linked := false
		# Prefer a connector long enough to be a block; fall back to the shortest legal link
		# rather than leaving two street groups apart.
		for respect_spacing in [true, false]:
			if linked:
				break
			for candidate in candidates:
				var a_key: StringName = candidate["a"]
				var b_key: StringName = candidate["b"]
				if candidate["length"] < MIN_EDGE_LENGTH_M * 2.0:
					continue
				if respect_spacing and candidate["length"] < MIN_INTERSECTION_SPACING_M \
						and degree(a_key) >= 3 and degree(b_key) >= 3:
					continue
				if not _link_keeps_angles(a_key, b_key):
					continue
				var key := StringName("g:link:%d" % index)
				index += 1
				if add_edge(key, a_key, b_key, edge_class, profile_id, half_width) == &"":
					continue
				add_issue(&"street_components_linked", &"advisory", "Connected an isolated street group.", key)
				linked = true
				break
		if not linked:
			add_issue(
				&"street_disconnected",
				&"blocking",
				"Street groups could not be joined without an acute junction.",
				groups[0][0] if not first.is_empty() else &""
			)
			return


## Degree-based kinds: an entry or bulb keeps its kind, otherwise junction / end / bend.
func refresh_kinds() -> void:
	for key in _sorted_keys(nodes.keys()):
		var node: Dictionary = nodes[key]
		var kind: StringName = node["kind"]
		if kind == &"entry" or kind == &"bulb":
			continue
		var count := degree(key)
		if count >= 3:
			node["kind"] = &"junction"
		elif count == 1:
			node["kind"] = &"end"
		else:
			node["kind"] = &"bend"


## Pull generated centreline samples that fall outside `boundary` back inside it. Node positions
## are left alone: an entry legitimately sits on the boundary line.
func clamp_points_inside(boundary: PackedVector2Array) -> void:
	if boundary.size() < 3:
		return
	for key in _sorted_keys(edges.keys()):
		var edge: Dictionary = edges[key]
		if edge["source"] == &"existing":
			continue
		var points: PackedVector2Array = edge["points"]
		var changed := false
		for i in points.size():
			if point_inside(points[i], boundary, BOUNDARY_MARGIN_M):
				continue
			points[i] = clamp_inside(boundary, points[i], BOUNDARY_MARGIN_M)
			changed = true
		if changed:
			edge["points"] = points


var _pruned_count := 0


func add_issue(code: StringName, severity: StringName, reason: String, target_key: StringName = &"") -> void:
	issues.append({
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_key": target_key,
	})


## A bulb: a closed circle of `segments` nodes so the turning head is real geometry rather than
## a hidden radius field. Returns the ring's node keys in order.
func add_bulb(
	centre: Vector2,
	radius: float,
	prefix: String,
	edge_class: StringName,
	profile_id: StringName,
	half_width: float,
	segments: int = 8
) -> Array[StringName]:
	var ring := PackedVector2Array()
	for i in segments:
		var angle := TAU * float(i) / float(segments)
		ring.append(centre + Vector2(cos(angle), sin(angle)) * radius)
	return add_ring(prefix, ring, edge_class, profile_id, half_width, &"bulb")


## A closed ring of nodes and edges. `node_kind` is `&"bulb"` for a turning head and `&"bend"`
## for a street loop, where the degree-based kinds take over after cleanup.
func add_ring(
	prefix: String,
	ring: PackedVector2Array,
	edge_class: StringName,
	profile_id: StringName,
	half_width: float,
	node_kind: StringName = &"bend"
) -> Array[StringName]:
	var keys: Array[StringName] = []
	if ring.size() < 3:
		return keys
	for i in ring.size():
		keys.append(add_node(ring[i], node_kind, StringName("n:%s:%d" % [prefix, i])))
	for i in keys.size():
		add_edge(
			StringName("g:%s:%d" % [prefix, i]),
			keys[i],
			keys[(i + 1) % keys.size()],
			edge_class,
			profile_id,
			half_width
		)
	return keys


## The schema of DESIGN.md §6.3. Key order is fixed, entries are sorted by key, so two runs on
## the same input serialise to identical bytes through `var_to_str`.
func to_dict() -> Dictionary:
	var out_nodes: Array[Dictionary] = []
	for key in _sorted_keys(nodes.keys()):
		var node: Dictionary = nodes[key]
		out_nodes.append({
			"key": node["key"],
			"pos": node["pos"],
			"kind": node["kind"],
			"entry_id": node["entry_id"],
			"external_node_id": node["external_node_id"],
			"pinned": node["pinned"],
		})
	var out_edges: Array[Dictionary] = []
	for key in _sorted_keys(edges.keys()):
		var edge: Dictionary = edges[key]
		out_edges.append({
			"key": edge["key"],
			"a": edge["a"],
			"b": edge["b"],
			"class": edge["class"],
			"profile_id": edge["profile_id"],
			"is_curve": edge["is_curve"],
			"bulge": edge["bulge"],
			"points": edge["points"],
			"half_width": edge["half_width"],
			"source": edge["source"],
			"existing_segment_id": edge["existing_segment_id"],
		})
	return {
		"version": VERSION,
		"nodes": out_nodes,
		"edges": out_edges,
		"issues": issues.duplicate(true),
	}


# --- internals -----------------------------------------------------------------------------


func _prunable_edge(node_key: StringName) -> StringName:
	var candidates: Array[StringName] = []
	for edge_key in incident(node_key):
		if edges[edge_key]["source"] == &"existing":
			continue
		candidates.append(edge_key)
	if candidates.size() <= 1:
		return &""
	candidates.sort_custom(func(x: StringName, y: StringName) -> bool:
		var left := edge_length(x)
		var right := edge_length(y)
		if not is_equal_approx(left, right):
			return left < right
		return String(x) < String(y)
	)
	return candidates[0]


func _close_junction_pair(spacing: float) -> Array[StringName]:
	var out: Array[StringName] = []
	for key in _sorted_keys(nodes.keys()):
		if degree(key) < 3:
			continue
		for edge_key in incident(key):
			var edge: Dictionary = edges[edge_key]
			var other: StringName = edge["b"] if edge["a"] == key else edge["a"]
			if degree(other) < 3:
				continue
			if edge_length(edge_key) >= spacing:
				continue
			out.append(key)
			out.append(other)
			return out
	return out


func _link_keeps_angles(a_key: StringName, b_key: StringName) -> bool:
	return _direction_keeps_angles(a_key, node_pos(b_key) - node_pos(a_key)) \
		and _direction_keeps_angles(b_key, node_pos(a_key) - node_pos(b_key))


func _direction_keeps_angles(node_key: StringName, direction: Vector2) -> bool:
	if direction.length_squared() < 0.0001:
		return false
	var away := direction.normalized()
	for edge_key in incident(node_key):
		var other := outward_direction(edge_key, node_key)
		if other.length_squared() < 0.0001:
			continue
		var angle := rad_to_deg(acos(clampf(away.dot(other), -1.0, 1.0)))
		if angle < MIN_JOIN_ANGLE_DEG + ANGLE_EPSILON_DEG:
			return false
	return true


func _link_order(a: Dictionary, b: Dictionary) -> bool:
	if not is_equal_approx(float(a["length"]), float(b["length"])):
		return float(a["length"]) < float(b["length"])
	if String(a["a"]) != String(b["a"]):
		return String(a["a"]) < String(b["a"])
	return String(a["b"]) < String(b["b"])


func _refresh_points(edge_key: StringName) -> void:
	if not edges.has(edge_key):
		return
	var edge: Dictionary = edges[edge_key]
	if edge["source"] == &"existing":
		return
	var a_pos := node_pos(edge["a"])
	var b_pos := node_pos(edge["b"])
	edge["points"] = RoadDraftMath.sample_draft_2d(a_pos, b_pos, edge["is_curve"], edge["bulge"])


## First crossing between two edges away from both endpoints, or Vector2.INF.
func _crossing(left: StringName, right: StringName) -> Vector2:
	var a: Dictionary = edges[left]
	var b: Dictionary = edges[right]
	var a_points: PackedVector2Array = a["points"]
	var b_points: PackedVector2Array = b["points"]
	if not _aabb_overlap(a_points, b_points):
		return Vector2.INF
	for i in range(0, a_points.size() - 1):
		for j in range(0, b_points.size() - 1):
			var hit = Geometry2D.segment_intersects_segment(
				a_points[i], a_points[i + 1], b_points[j], b_points[j + 1]
			)
			if hit == null:
				continue
			var point: Vector2 = hit
			if _at_endpoint(point, a_points) or _at_endpoint(point, b_points):
				continue
			return point
	return Vector2.INF


func _aabb_overlap(a_points: PackedVector2Array, b_points: PackedVector2Array) -> bool:
	var a_rect := _points_bounds(a_points)
	var b_rect := _points_bounds(b_points)
	return a_rect.intersects(b_rect)


func _at_endpoint(point: Vector2, points: PackedVector2Array) -> bool:
	if points.is_empty():
		return true
	return point.distance_to(points[0]) < 0.5 or point.distance_to(points[points.size() - 1]) < 0.5


func _node_key_for(prefix: String, suffix: String) -> StringName:
	var base := StringName("n:%s:%s" % [prefix, suffix])
	if not nodes.has(base):
		return base
	return _unique_key(nodes, base)


func _unique_key(source: Dictionary, base: StringName) -> StringName:
	if not source.has(base):
		return base
	var index := 1
	while source.has(StringName("%s:%d" % [base, index])):
		index += 1
	return StringName("%s:%d" % [base, index])


static func _sorted_keys(source: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in source:
		out.append(raw as StringName)
	out.sort_custom(func(x: StringName, y: StringName) -> bool: return String(x) < String(y))
	return out


static func _points_bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var rect := Rect2(points[0], Vector2.ZERO)
	for i in range(1, points.size()):
		rect = rect.expand(points[i])
	return rect


# --- shared plan geometry (patterns, RouteSynth, PathSynth) --------------------------------


## True when `point` is inside `poly` with at least `margin` clearance (margin may be negative
## to allow points just outside).
static func point_inside(point: Vector2, poly: PackedVector2Array, margin: float = 0.0) -> bool:
	if poly.size() < 3:
		return false
	if not Geom2D.point_in_polygon(point, poly):
		return false
	if margin <= 0.0:
		return true
	return polygon_clearance(point, poly) >= margin


## Shortest distance from a point to the polygon's edges (0 when outside and on an edge).
static func polygon_clearance(point: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	var count := poly.size()
	if count < 2:
		return 0.0
	for i in count:
		var closest := Geometry2D.get_closest_point_to_segment(point, poly[i], poly[(i + 1) % count])
		best = minf(best, point.distance_to(closest))
	return 0.0 if best == INF else best


## Move an outside point to the nearest polygon edge and `margin` metres inward. Used to keep a
## generated centreline inside the community after warping or node merging.
static func clamp_inside(poly: PackedVector2Array, point: Vector2, margin: float) -> Vector2:
	var count := poly.size()
	if count < 3:
		return point
	var best_distance := INF
	var best_point := point
	var best_edge := 0
	for i in count:
		var closest := Geometry2D.get_closest_point_to_segment(point, poly[i], poly[(i + 1) % count])
		var distance := point.distance_to(closest)
		if distance < best_distance:
			best_distance = distance
			best_point = closest
			best_edge = i
	var a := poly[best_edge]
	var b := poly[(best_edge + 1) % count]
	var tangent := (b - a).normalized()
	var normal := Vector2(-tangent.y, tangent.x)
	var probe := best_point + normal * 0.05
	if not Geom2D.point_in_polygon(probe, poly):
		normal = -normal
	return best_point + normal * margin


## Inset a CCW polygon by `distance`, returning the largest piece (holes and slivers dropped).
static func inset_polygon(poly: PackedVector2Array, distance: float) -> PackedVector2Array:
	if poly.size() < 3 or distance <= 0.0:
		return poly.duplicate()
	var pieces := Geometry2D.offset_polygon(Geom2D.to_ccw(poly), -distance, Geometry2D.JOIN_MITER)
	var best := PackedVector2Array()
	var best_area := 0.0
	for piece in pieces:
		var area := absf(Geom2D.signed_area(piece))
		if area > best_area:
			best_area = area
			best = piece
	return Geom2D.to_ccw(best)


## Split the segment a -> b into the pieces that lie inside `poly`.
static func clip_segment_to_polygon(a: Vector2, b: Vector2, poly: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var count := poly.size()
	if count < 3:
		return out
	var direction := b - a
	var length := direction.length()
	# A degenerate segment is refused; a *short* one is not. Callers clip 2 m samples, and a
	# 2 m resample lands a fraction under 2.0, so a minimum-edge guard here would silently drop
	# every other sample (it used to break existing-road spans apart).
	if length < 0.001:
		return out
	var hits: Array[float] = [0.0, 1.0]
	for i in count:
		var hit = Geometry2D.segment_intersects_segment(a, b, poly[i], poly[(i + 1) % count])
		if hit == null:
			continue
		var point: Vector2 = hit
		var t := (point - a).dot(direction) / (length * length)
		if t > 0.0001 and t < 0.9999:
			hits.append(t)
	hits.sort()
	for i in range(0, hits.size() - 1):
		var t0 := hits[i]
		var t1 := hits[i + 1]
		if t1 - t0 <= 0.0001:
			continue
		var mid := a + direction * ((t0 + t1) * 0.5)
		if not Geom2D.point_in_polygon(mid, poly):
			continue
		out.append(PackedVector2Array([a + direction * t0, a + direction * t1]))
	return out


## Angle of the longest boundary edge in degrees. "Auto" grid alignment uses it (DESIGN §6.1):
## a rectangle's grid runs with its longest wall, a circle's with its longest tangent.
static func longest_edge_angle_deg(poly: PackedVector2Array) -> float:
	var count := poly.size()
	if count < 2:
		return 0.0
	var best := -1.0
	var angle := 0.0
	for i in count:
		var a := poly[i]
		var b := poly[(i + 1) % count]
		var length := a.distance_to(b)
		if length > best:
			best = length
			angle = rad_to_deg(atan2(b.y - a.y, b.x - a.x))
	while angle < 0.0:
		angle += 180.0
	while angle >= 180.0:
		angle -= 180.0
	return angle


## Replace sharp corners with tangent arcs, as chains of straight and bulged legs. A leg is
## `{from, to, is_curve, bulge}`; |bulge| <= 0.6 * chord by construction. Corners too tight for
## `min_cut` stay sharp so `prune_acute_junctions()` can decide what to do with them.
static func fillet(points: PackedVector2Array, radius: float, min_cut: float) -> Array[Dictionary]:
	var legs: Array[Dictionary] = []
	if points.size() < 2:
		return legs
	var start := points[0]
	var count := points.size()
	for i in range(1, count - 1):
		var current := points[i]
		var next := points[i + 1]
		var incoming := current - start
		var outgoing := next - current
		if incoming.length() < 0.01 or outgoing.length() < 0.01:
			continue
		var direction_in := incoming.normalized()
		var direction_out := outgoing.normalized()
		var turn := rad_to_deg(acos(clampf(direction_in.dot(direction_out), -1.0, 1.0)))
		if turn < 1.0:
			continue
		var radius_cut := radius * tan(deg_to_rad(turn) * 0.5)
		var cut := minf(radius_cut, minf(incoming.length() * 0.45, outgoing.length() * 0.45))
		if turn > 150.0 or cut < min_cut:
			legs.append({"from": start, "to": current, "is_curve": false, "bulge": 0.0})
			start = current
			continue
		var tangent_in := current - direction_in * cut
		var tangent_out := current + direction_out * cut
		legs.append({"from": start, "to": tangent_in, "is_curve": false, "bulge": 0.0})
		var chord := tangent_out - tangent_in
		var chord_length := chord.length()
		var effective_radius := cut / tan(deg_to_rad(turn) * 0.5)
		var sagitta := effective_radius * (1.0 - cos(deg_to_rad(turn) * 0.5))
		var side := 1.0 if chord.cross(current - tangent_in) > 0.0 else -1.0
		var bulge := RoadDraftMath.bulge_for_sagitta(side * sagitta, chord_length)
		legs.append({"from": tangent_in, "to": tangent_out, "is_curve": true, "bulge": bulge})
		start = tangent_out
	legs.append({"from": start, "to": points[count - 1], "is_curve": false, "bulge": 0.0})
	var kept: Array[Dictionary] = []
	for leg in legs:
		var from: Vector2 = leg["from"]
		var to: Vector2 = leg["to"]
		if from.distance_to(to) < MIN_EDGE_LENGTH_M:
			continue
		kept.append(leg)
	return kept


## Nearest point on a polyline: `{point, distance, index, s}` where `s` is arc length.
static func project_on_polyline(point: Vector2, points: PackedVector2Array) -> Dictionary:
	var result := {"point": point, "distance": INF, "index": 0, "s": 0.0}
	if points.size() < 2:
		return result
	var travelled := 0.0
	for i in range(0, points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		var distance := point.distance_to(closest)
		if distance < float(result["distance"]):
			result = {
				"point": closest,
				"distance": distance,
				"index": i,
				"s": travelled + a.distance_to(closest),
			}
		travelled += a.distance_to(b)
	return result


## Point and unit tangent at arc length `s` along a polyline. Clamps to the ends.
static func point_at_arc(points: PackedVector2Array, s: float) -> Dictionary:
	if points.size() < 2:
		return {"point": points[0] if points.size() == 1 else Vector2.ZERO, "tangent": Vector2.RIGHT}
	var remaining := maxf(0.0, s)
	for i in range(0, points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var span := a.distance_to(b)
		if span < 0.0001:
			continue
		if remaining <= span or i == points.size() - 2:
			var t := clampf(remaining / span, 0.0, 1.0)
			return {"point": a.lerp(b, t), "tangent": (b - a).normalized()}
		remaining -= span
	var last_a := points[points.size() - 2]
	var last_b := points[points.size() - 1]
	return {"point": last_b, "tangent": (last_b - last_a).normalized()}


## FNV-1a, 32 bit. Stable across runs and engine versions, so seeds and key suffixes never move
## (do not use `hash()`: its algorithm is an implementation detail).
static func stable_hash(text: String) -> int:
	var value := 0x811c9dc5
	for i in text.length():
		value = (value ^ text.unicode_at(i)) & 0xffffffff
		value = (value * 0x01000193) & 0xffffffff
	return value
