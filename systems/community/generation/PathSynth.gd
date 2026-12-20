class_name PathSynth
extends RefCounted
## Bike and walk paths for the Community Planner (CP1.3, DESIGN §6.2 "Paths").
##
## One bike or walk entry gets the shortest path to the nearest street sidewalk. Two or more
## get a continuous greenway with spurs to the nearest street every 60-100 m. The greenway
## routes on a park-discounted cost field (`StreetSynth.route(..., prefer_parks = true)`), so it
## bends into park zones from `params.zone_polygons`; with no zones the field is the plain one
## and the plan is unchanged.
##
## Pure statics over the street graph. Router, fillet and edge writing come from `StreetSynth`
## so bike paths and streets share one geometry pipeline.

const GREENWAY_MIN_M := 40.0
const SPUR_SPACING_M := 80.0
const SPUR_MIN_SPACING_M := 60.0
const SPUR_MAX_SPACING_M := 100.0
const SPUR_MIN_LENGTH_M := 8.0
const SPUR_SEARCH_M := 120.0
const MIN_PATH_EDGE_M := 4.0


static func build(graph: StreetGraph, ctx: Dictionary, params: Dictionary) -> void:
	var paths := _path_entries(ctx)
	if paths.is_empty():
		return
	if paths.size() == 1:
		_single_path(graph, ctx, params, paths[0])
		return
	if not bool(params.get("greenway", true)):
		for path in paths:
			_single_path(graph, ctx, params, path)
		return
	_greenway(graph, ctx, params, paths)


## Paths for a street layout that is already final: they join it and never move it. The
## greenway stays when it meets every street cleanly; otherwise each entrance gets the short
## way to the nearest street, and the sidewalks carry on from there.
static func build_beside(graph: StreetGraph, ctx: Dictionary, params: Dictionary) -> void:
	var paths := _path_entries(ctx)
	if paths.is_empty():
		return
	if paths.size() > 1 and bool(params.get("greenway", true)):
		var trial := StreetGraph.new()
		trial.nodes = graph.nodes.duplicate(true)
		trial.edges = graph.edges.duplicate(true)
		build(trial, ctx, params)
		trial.split_crossings()
		if _is_clean(trial):
			graph.nodes = trial.nodes
			graph.edges = trial.edges
			return
	for path in paths:
		_stub(graph, ctx, path)


static func _is_clean(graph: StreetGraph) -> bool:
	for key in graph.edges.keys():
		if graph.edge_length(key) < MIN_PATH_EDGE_M:
			return false
	return graph.acute_junctions().is_empty() and graph.is_fully_connected()


static func _stub(graph: StreetGraph, ctx: Dictionary, entry: Dictionary) -> void:
	var start: Vector2 = entry["pos"]
	var target := _nearest_street(graph, start, SPUR_SEARCH_M)
	if target.is_empty():
		graph.add_issue(&"path_no_street", &"advisory", "No street to connect a path to.", entry["key"])
		return
	if start.distance_to(target["point"]) < MIN_PATH_EDGE_M:
		return
	var mode: StringName = entry["mode"]
	var street_key := graph.find_node_near(target["point"], StreetGraph.MERGE_RADIUS_M, entry["key"])
	if street_key == &"" or StringName(graph.nodes[street_key]["kind"]) == &"entry":
		street_key = _node_on_edge(graph, target)
	if street_key != &"":
		graph.add_edge(StringName("g:path:%s" % _short_key(entry["key"])), entry["key"], street_key,
			mode, _path_profile(mode), _path_half_width(ctx, mode))


static func _path_entries(ctx: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rows: Dictionary = ctx.get("entry_nodes", {})
	for entry_id in rows.keys():
		var row: Dictionary = rows[entry_id]
		if row["mode"] == &"bike" or row["mode"] == &"walk":
			out.append(row)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["key"]) < String(b["key"])
	)
	return out


static func _path_profile(mode: StringName) -> StringName:
	return &"bike" if mode == &"bike" else &"walkway"


static func _path_half_width(ctx: Dictionary, mode: StringName) -> float:
	var widths: Dictionary = ctx["profile_half_widths"]
	return float(widths.get(_path_profile(mode), 2.5))


## One entry: shortest path to the nearest street, then a T junction on that street.
static func _single_path(graph: StreetGraph, ctx: Dictionary, params: Dictionary, entry: Dictionary) -> void:
	var mode: StringName = entry["mode"]
	var start: Vector2 = entry["pos"]
	var target := _nearest_street(graph, start, SPUR_SEARCH_M)
	if target.is_empty():
		graph.add_issue(&"path_no_street", &"advisory", "No street to connect a path to.", entry["key"])
		return
	var path := StreetSynth.route(ctx, start, target["point"])
	if path.size() < 2:
		return
	StreetSynth.add_route(graph, path, "path:%s" % _short_key(entry["key"]), mode,
		_path_profile(mode), _path_half_width(ctx, mode), StreetSynth.PATH_RADIUS_M)
	_join_edge(graph, entry["key"], target)


## Two or more entries: a continuous greenway through park zones where they help, with spurs.
static func _greenway(graph: StreetGraph, ctx: Dictionary, params: Dictionary, paths: Array[Dictionary]) -> void:
	var mode: StringName = paths[0]["mode"]
	var chain: PackedVector2Array = PackedVector2Array()
	for i in range(1, paths.size()):
		var from: Vector2 = paths[i - 1]["pos"]
		var to: Vector2 = paths[i]["pos"]
		var leg := StreetSynth.route(ctx, from, to, true)
		if leg.size() < 2:
			continue
		StreetSynth.add_route(graph, leg, "path:greenway:%d" % i, mode,
			_path_profile(mode), _path_half_width(ctx, mode), StreetSynth.PATH_RADIUS_M)
		if chain.is_empty():
			chain = leg.duplicate()
		else:
			chain.append_array(leg)
	if chain.size() < 2:
		return
	_add_spurs(graph, ctx, params, chain, mode)


static func _add_spurs(
	graph: StreetGraph,
	ctx: Dictionary,
	params: Dictionary,
	chain: PackedVector2Array,
	mode: StringName
) -> void:
	var total := RoadDraftMath.polyline_length(chain)
	if total < SPUR_MIN_SPACING_M:
		return
	var half_width := _path_half_width(ctx, mode)
	var profile := _path_profile(mode)
	# 60-100 m apart: as many spurs as fit at 80 m, then clamp the interval into the window.
	var count := maxi(1, int(round(total / SPUR_SPACING_M)))
	var spacing := clampf(total / float(count + 1), SPUR_MIN_SPACING_M, SPUR_MAX_SPACING_M)
	var index := 0
	var travelled := spacing
	while travelled < total - 1.0:
		var at := StreetGraph.point_at_arc(chain, travelled)
		var root: Vector2 = at["point"]
		var target := _nearest_street(graph, root, SPUR_SEARCH_M)
		if not target.is_empty() and root.distance_to(target["point"]) >= SPUR_MIN_LENGTH_M:
			var root_key := graph.find_node_near(root)
			if root_key == &"":
				root_key = graph.add_node(root, &"bend", StringName("n:path:spur:%d:root" % index))
			var street_key := _node_on_edge(graph, target)
			if street_key != &"":
				var spoke := graph.add_edge(
					StringName("g:path:spur:%d" % index), root_key, street_key, mode, profile,
					half_width
				)
				if spoke == &"":
					graph.add_issue(&"greenway_spur_skipped", &"advisory",
						"Spur would repeat an edge.", StringName("path_spur_%d" % index))
		index += 1
		travelled += spacing


## The nearest edge that is not itself a path, with the closest point on it.
static func _nearest_street(graph: StreetGraph, point: Vector2, max_distance: float) -> Dictionary:
	var best: Dictionary = {}
	for key in graph.edges.keys():
		var edge: Dictionary = graph.edges[key]
		var edge_class: StringName = edge["class"]
		if edge_class == &"bike" or edge_class == &"walk":
			continue
		var points: PackedVector2Array = edge["points"]
		var hit := StreetGraph.project_on_polyline(point, points)
		var distance: float = hit["distance"]
		if distance > max_distance:
			continue
		if best.is_empty() or distance < float(best["distance"]):
			best = {
				"point": hit["point"],
				"distance": distance,
				"edge_key": key as StringName,
				"edge_class": edge_class,
			}
	return best


## Split the target street at the hit point and return the new junction's key.
static func _node_on_edge(graph: StreetGraph, target: Dictionary) -> StringName:
	var edge_key: StringName = target.get("edge_key", &"")
	if edge_key == &"" or not graph.edges.has(edge_key):
		return &""
	var point: Vector2 = target["point"]
	var existing := graph.find_node_near(point, 0.6)
	if existing != &"":
		return existing
	return graph.split_edge(edge_key, point)


static func _join_edge(graph: StreetGraph, _entry_key: StringName, target: Dictionary) -> void:
	_node_on_edge(graph, target)


static func _short_key(key: StringName) -> String:
	return String(key).get_slice(":", 2)
