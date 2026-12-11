class_name CourtsPattern
extends RefCounted
## Courts fill (DESIGN §6.2). A spine branches into short courts, each ending in a turning head.
## Every court leaves the spine at 90°, and the bulb is real geometry (a closed ring of nodes)
## rather than a hidden radius, so lot tiling and the road lane both see the footprint.
##
## The spine is the longest street chain, not the longest single edge: the collector is already
## split into filleted legs, and a leg is almost never long enough to hold a court.

const COURT_SPACING_M := 70.0
const COURT_LENGTH_M := 45.0
const MIN_BULB_RADIUS_M := 10.0
const MAX_COURTS := 8
const REACH_STEPS_M := [0.0, -9.0, -18.0]


static func build(graph: StreetGraph, ctx: Dictionary, params: Dictionary) -> void:
	var chain := _longest_chain(graph)
	var length := RoadDraftMath.polyline_length(chain)
	if length < 30.0:
		return
	var spacing := clampf(float(params["block_length_m"]) * 0.6, COURT_SPACING_M, 100.0)
	var boundary: PackedVector2Array = ctx["boundary"]
	var half_width := float(ctx["local_half_width"])
	var profile_id: StringName = params["local_profile"]
	var radius := StreetSynth.BULB_RADIUS_M
	var travelled := spacing * 0.5
	var side := 1.0
	var index := 0
	while travelled < length - 1.0 and index < MAX_COURTS:
		var at := StreetGraph.point_at_arc(chain, travelled)
		var tangent: Vector2 = at["tangent"]
		if tangent.length_squared() < 0.01:
			break
		var point: Vector2 = at["point"]
		var normal := Vector2(-tangent.y, tangent.x) * side
		# Shorten the court rather than losing it: the boundary is often closer than the full
		# court length, and a shorter court still fronts lots.
		var centre := point
		var clearance := 0.0
		var valid := false
		for shrink in REACH_STEPS_M:
			centre = point + normal * (COURT_LENGTH_M + shrink)
			clearance = StreetGraph.polygon_clearance(centre, boundary)
			if Geom2D.point_in_polygon(centre, boundary) and clearance >= MIN_BULB_RADIUS_M + half_width:
				valid = true
				break
		if not valid:
			travelled += spacing
			index += 1
			side = -side
			continue
		# A court that would run along an adopted road is skipped: the court must branch off the
		# spine, never sit on the road outside (CP4.2).
		if not StreetSynth.clear_of_existing(ctx, PackedVector2Array([point, centre]), half_width):
			travelled += spacing
			index += 1
			side = -side
			continue
		var bulb_radius := clampf(clearance - half_width - 1.0, MIN_BULB_RADIUS_M, radius)
		var bulb_keys := graph.add_bulb(centre, bulb_radius, "courts:%d:bulb" % index, &"local",
			profile_id, half_width, 8)
		if bulb_keys.is_empty():
			travelled += spacing
			index += 1
			side = -side
			continue
		var attach := _nearest_key(graph, bulb_keys, point)
		var junction := graph.split_nearest_edge(point)
		if junction != &"" and attach != &"":
			graph.add_edge(StringName("g:courts:%d:branch" % index), junction, attach, &"local",
				profile_id, half_width)
		travelled += spacing
		index += 1
		side = -side


## The longest simple path through the street graph, as a polyline. The graph is small (one
## plan, tens of edges), so a depth-first walk with a visited-edge set is cheap and exact.
static func _longest_chain(graph: StreetGraph) -> PackedVector2Array:
	var best: Array = [0.0, PackedVector2Array()]
	var starts: Array[StringName] = []
	for key in graph.nodes.keys():
		var node_key: StringName = key as StringName
		if graph.degree(node_key) != 1:
			continue
		if graph.nodes[node_key]["kind"] == &"bulb":
			continue
		starts.append(node_key)
	if starts.is_empty():
		for key in graph.nodes.keys():
			starts.append(key as StringName)
	starts.sort_custom(func(x: StringName, y: StringName) -> bool: return String(x) < String(y))
	for start in starts:
		_walk(graph, start, {}, PackedVector2Array([graph.node_pos(start)]), best)
	return best[1]


static func _walk(
	graph: StreetGraph,
	node_key: StringName,
	visited: Dictionary,
	points: PackedVector2Array,
	best: Array
) -> void:
	var length := RoadDraftMath.polyline_length(points)
	if length > float(best[0]) + 0.001:
		best[0] = length
		best[1] = points.duplicate()
	var incident := graph.incident(node_key)
	incident.sort_custom(func(x: StringName, y: StringName) -> bool: return String(x) < String(y))
	for edge_key in incident:
		if visited.has(edge_key):
			continue
		var edge: Dictionary = graph.edges[edge_key]
		var other: StringName = edge["b"] if edge["a"] == node_key else edge["a"]
		var segment: PackedVector2Array = edge["points"]
		if edge["a"] != node_key:
			segment = _reversed(segment)
		var next_points := points.duplicate()
		for i in range(1, segment.size()):
			next_points.append(segment[i])
		visited[edge_key] = true
		_walk(graph, other, visited, next_points, best)
		visited.erase(edge_key)


static func _reversed(points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(points.size() - 1, -1, -1):
		out.append(points[i])
	return out


static func _nearest_key(graph: StreetGraph, keys: Array[StringName], point: Vector2) -> StringName:
	var best: StringName = &""
	var best_distance := INF
	for key in keys:
		if not graph.nodes.has(key):
			continue
		var distance := graph.node_pos(key).distance_to(point)
		if distance < best_distance:
			best_distance = distance
			best = key
	return best
