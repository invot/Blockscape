class_name StreetSynth
extends RefCounted
## Deterministic street-network synthesis for the Community Planner (CP1.3).
##
## `StreetSynth.generate(boundary, entries, params, existing)` is the seam CP2.2 calls: pure,
## static, no scene or service access, identical output for identical input. The result is the
## street graph of `docs/community-planner/DESIGN.md` §6.3 exactly.
##
## Order of work (DESIGN §6.2):
##   1. existing roads become `existing` edges so nothing is planned on top of them;
##   2. collector: MST over the road entries and the boundary centroid, A* on a 5 m grid inside
##      the boundary inset by setback + lot depth, smoothed into straight and bulged edges. One
##      entry runs a trunk to a loop (area >= 15 000 m²) or a cul-de-sac bulb (R >= 12.5 m);
##   3. the selected pattern fills the remaining area;
##   4. bike/walk entries become paths (`PathSynth`);
##   5. cleanup: crossings become junctions, nodes inside 8 m merge, stubs shorter than the lot
##      width go, intersections keep 30 m, no junction under 45°, everything joins the entries.

const VERSION := 1

## Fallback right-of-way half widths in metres. `params.profile_half_widths` overrides them; the
## table stays public so tests and the preview pipeline agree on one set of numbers.
const DEFAULT_PROFILE_HALF_WIDTHS := {
	&"street": 6.0,
	&"avenue": 10.0,
	&"alley": 3.0,
	&"walkway": 3.0,
	&"bike": 2.5,
}

const DEFAULT_PARAMS := {
	"pattern": &"grid",
	"seed": 1,
	"grid_angle_deg": -1.0,
	"block_length_m": 120.0,
	"lot_width_m": 15.2,
	"lot_depth_m": 33.5,
	"curviness": 0.35,
	"collector_profile": &"avenue",
	"local_profile": &"street",
	"alley_profile": &"alley",
	"rear_alleys": false,
	"perimeter_street": false,
	"setbacks_m": Vector3(7.6, 1.5, 6.1),
	"garage": &"front",
	"greenway": true,
}

## Routing budgets and geometry limits (DESIGN §6.2).
const GRID_STEP_M := 5.0
const COLLECTOR_RADIUS_M := 60.0
const LOCAL_RADIUS_M := 25.0
const PATH_RADIUS_M := 15.0
const FILLET_MIN_CUT_M := 10.0
const BOUNDARY_COMFORT_M := 12.0
const BOUNDARY_WEIGHT := 3.0
## Routing cost inside a park zone, as a fraction of ordinary ground. Only routes that opt in
## (`route(..., prefer_parks = true)`, i.e. the greenway) pay it; with no `zone_polygons` the
## table is identical to the plain one, so every default plan is unchanged byte for byte.
const PARK_COST_FACTOR := 0.45
## Extra routing cost for a cell inside an adopted road's right-of-way. A route crosses the
## road quickly instead of running along it, so a new street joins or crosses it, never overlays it.
const EXISTING_BAND_WEIGHT := 12.0
const LOOP_MIN_AREA_M2 := 15000.0
const BULB_RADIUS_M := 12.6
const LOOP_HALF_ALONG_M := 40.0
const LOOP_HALF_ACROSS_M := 24.0
const MIN_INSET_AREA_M2 := 400.0
const MIN_PATTERN_EDGE_M := 24.0
const MAX_ASTAR_CELLS := 40000
## Shorter than this inside the area, an existing road only brushes the corner.
const MIN_ROAD_SPAN_M := 2.0
## An existing road whose centre stays this close to the boundary follows the edge.
const EDGE_ROAD_M := 4.0


## The seam. `entries` rows are `{id, mode, pos, inward}`; `existing` rows are
## `{segment_id, points, half_width, profile_id}`. Both are untyped Arrays of Dictionaries so a
## caller may pass either `Array` or `Array[Dictionary]`.
static func generate(
	boundary: PackedVector2Array,
	entries: Array,
	params: Dictionary = {},
	existing: Array = []
) -> Dictionary:
	var graph := StreetGraph.new()
	var poly := Geom2D.to_ccw(_dedupe(boundary))
	if poly.size() < 3 or Geom2D.signed_area(poly) <= 1.0:
		graph.add_issue(&"boundary_invalid", &"blocking", "Boundary needs three non-collinear points.")
		return graph.to_dict()

	var resolved := resolve_params(params)
	var adopted := _touching_rows(_adopted_rows(resolved, existing), poly)
	var ctx := build_context(poly, resolved, entries)
	# Every road is a band the patterns stay clear of, so a grid row is never laid 4 m down the
	# middle of an existing street. Routing keeps its Wave 1 field for a plain `existing` row: a
	# road that was not adopted must not move a collector route.
	ctx["existing_edges"] = existing_bands(adopted) if not adopted.is_empty() else []
	var entry_nodes := _add_entries(graph, ctx, poly, resolved)
	# Streets fitted to the lots, whenever no existing road cuts through the area. The routed
	# collector below stays for that case and for a shape no fitted layout suits.
	# A road that only runs along the edge is fixed ground beside the plan, not a reason to
	# route around it.
	if not _any_through(adopted, poly) and FittedLayout.build(graph, ctx, resolved, entry_nodes):
		_add_entry_pairs(graph, ctx, resolved)
		if bool(resolved["perimeter_street"]):
			_add_perimeter_street(graph, ctx, resolved)
		PathSynth.build_beside(graph, ctx, resolved)
		if bool(resolved["perimeter_street"]):
			_finalise(graph, poly, ctx, resolved)
			_relax_curves(graph)
		graph.refresh_kinds()
		graph.clamp_points_inside(poly)
		_add_existing(graph, adopted, poly, resolved)
		return graph.to_dict()
	_add_entry_pairs(graph, ctx, resolved)
	_add_collector(graph, ctx, resolved, entry_nodes)
	_add_pattern(graph, ctx, resolved)
	PathSynth.build(graph, ctx, resolved)
	_remove_existing_duplicates(graph, ctx)
	_finalise(graph, poly, ctx, resolved)
	# A road is fixed world geometry (CP4.2): it joins the finished plan and cleanup never moves
	# one of its nodes. `_join_existing` only ever merges a generated junction *into* a road
	# node, so a road keeps its own id, width and centreline to the millimetre.
	_join_existing(graph, adopted, poly, ctx, resolved)
	return graph.to_dict()


## The rows with a real stretch in or along the area. The world snapshot lists every road near
## the plan; one that never reaches it is no part of the plan and no news to the player.
static func _touching_rows(rows: Array, poly: PackedVector2Array) -> Array:
	var out: Array = []
	for raw in rows:
		if raw is Dictionary and (bool((raw as Dictionary).get("preclipped", false))
				or _length_inside(raw, poly) >= MIN_ROAD_SPAN_M):
			out.append(raw)
	return out


## True when an existing road really crosses the area, rather than following its edge.
static func _any_through(rows: Array, poly: PackedVector2Array) -> bool:
	if rows.is_empty():
		return false
	var core := StreetGraph.inset_polygon(poly, EDGE_ROAD_M)
	if core.size() < 3:
		core = poly
	for row in rows:
		if _length_inside(row, core) >= MIN_ROAD_SPAN_M:
			return true
	return false


static func _length_inside(row: Dictionary, poly: PackedVector2Array) -> float:
	var points: PackedVector2Array = row.get("points", PackedVector2Array())
	var total := 0.0
	if points.size() >= 2:
		for span in _clip_polyline_spans(points, poly):
			total += RoadDraftMath.polyline_length(span)
	return total


## Adoption rows win over raw world rows: `ExistingRoadAdoption.collect()` has already clipped
## each span to the corridor that touches the area, so feeding both would adopt one road twice.
static func _adopted_rows(params: Dictionary, existing: Array) -> Array:
	var raw: Variant = params.get("adopted_edges", [])
	if raw is Array and not (raw as Array).is_empty():
		return raw as Array
	return existing


## Parameters with defaults applied. Profile half widths are merged one key at a time so a caller
## may pass only the profiles it cares about.
static func resolve_params(params: Dictionary) -> Dictionary:
	var out: Dictionary = DEFAULT_PARAMS.duplicate(true)
	var widths: Dictionary = DEFAULT_PROFILE_HALF_WIDTHS.duplicate()
	var raw_widths: Variant = params.get("profile_half_widths", {})
	if raw_widths is Dictionary:
		var rows: Dictionary = raw_widths
		for key in rows.keys():
			widths[StringName(str(key))] = float(rows[key])
	out["profile_half_widths"] = widths
	for key in params.keys():
		var name := str(key)
		if name == "profile_half_widths":
			continue
		var value: Variant = params[key]
		match name:
			"pattern", "garage", "collector_profile", "local_profile", "alley_profile":
				out[name] = StringName(str(value))
			"setbacks_m":
				out[name] = _as_vector3(value)
			"seed":
				out[name] = int(value)
			"rear_alleys", "perimeter_street", "greenway":
				out[name] = bool(value)
			"grid_angle_deg", "block_length_m", "lot_width_m", "lot_depth_m", "curviness":
				out[name] = float(value)
			_:
				# Forward compatible: an unknown key (`zone_polygons`, a later param) is carried
				# through untouched instead of being forced into a number.
				out[name] = value
	return out


## Everything the generators share: polygons, frame, profile widths and the lazily built A*
## grid. Mutated in place so patterns can publish what they built (e.g. `curving_rings`).
static func build_context(poly: PackedVector2Array, params: Dictionary, entries: Array) -> Dictionary:
	var inset_distance := _inset_distance(poly, params)
	var inset := StreetGraph.inset_polygon(poly, inset_distance)
	if inset.size() < 3 or absf(Geom2D.signed_area(inset)) < MIN_INSET_AREA_M2:
		inset = StreetGraph.inset_polygon(poly, _shallow_inset(params))
	if inset.size() < 3:
		inset = poly.duplicate()
	var widths: Dictionary = params["profile_half_widths"]
	var angle := float(params["grid_angle_deg"])
	if angle < 0.0:
		angle = StreetGraph.longest_edge_angle_deg(poly)
	return {
		"boundary": poly,
		"inset": inset,
		"inset_distance": inset_distance,
		"centroid": _centroid(poly),
		"area_m2": absf(Geom2D.signed_area(poly)),
		"frame_deg": angle,
		"entries": entries,
		"profile_half_widths": widths,
		"local_half_width": float(widths.get(StringName(str(params["local_profile"])), 6.0)),
		"collector_half_width": float(widths.get(StringName(str(params["collector_profile"])), 10.0)),
		"park_polygons": park_polygons(params),
	}


## Park zones from `params.zone_polygons` (`[{category|kind: "park", polygon: PackedVector2Array}]`).
## A plain Array of PackedVector2Array is empty when the key is absent, which is the default.
static func park_polygons(params: Dictionary) -> Array:
	var out: Array = []
	var zones: Variant = params.get("zone_polygons", null)
	if not (zones is Array):
		return out
	for raw in zones as Array:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var category := StringName(str(row.get("category", row.get("kind", ""))))
		if category != &"park":
			continue
		var polygon: PackedVector2Array = row.get("polygon", PackedVector2Array())
		if polygon.size() >= 3:
			out.append(Geom2D.to_ccw(polygon))
	return out


static func inset_distance_for(poly: PackedVector2Array, params: Dictionary) -> float:
	return _inset_distance(poly, params)


# --- inputs --------------------------------------------------------------------------------


static func _add_existing(graph: StreetGraph, existing: Array, poly: PackedVector2Array, params: Dictionary) -> void:
	var rows: Array = existing.duplicate()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("segment_id", "")) < String(b.get("segment_id", ""))
	)
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var segment_id := StringName(str(row.get("segment_id", "")))
		var source_points: PackedVector2Array = row.get("points", PackedVector2Array())
		if source_points.size() < 2:
			continue
		# Adoption rows (CP4.2) are already clipped to the corridor that touches the area,
		# including a road that runs along the boundary from outside. Re-clipping them to the
		# boundary would delete exactly that road, so a preclipped row passes through as one
		# span and its `span_index` keeps the per-segment key suffix.
		var preclipped := bool(row.get("preclipped", false))
		var span_base := maxi(int(row.get("span_index", 0)), 0)
		var spans: Array[PackedVector2Array] = []
		if preclipped:
			spans.append(source_points)
		else:
			# A road that leaves a concave boundary and re-enters is several separate spans,
			# never one chord across the outside gap (DESIGN §5.3: adopted, not invented).
			spans = _clip_polyline_spans(source_points, poly)
		if spans.is_empty():
			graph.add_issue(&"existing_road_outside", &"advisory", "Existing road is outside the boundary.", segment_id)
			continue
		if not preclipped and spans.size() > 1:
			graph.add_issue(
				&"existing_road_split", &"advisory",
				"Existing road leaves the boundary and re-enters: clipped into %d pieces." % spans.size(),
				segment_id
			)
		var half_width := float(row.get("half_width", _half_width_for(params, &"street")))
		var profile_id := StringName(str(row.get("profile_id", &"street")))
		for span_index in spans.size():
			var span := Geom2D.resample_polyline(spans[span_index], RoadDraftMath.DRAFT_SAMPLE_M, false)
			if span.size() < 2:
				continue
			var bulge := RoadDraftMath.fit_bulge(span)
			var key_index := span_base + span_index
			# Suffix 0 keeps the plain keys, so a road that never leaves the shape is unchanged.
			var suffix := "" if key_index == 0 else ":%d" % key_index
			var a_key := graph.add_node(span[0], &"junction", StringName("n:existing:%s%s:0" % [segment_id, suffix]))
			var b_key := graph.add_node(
				span[span.size() - 1], &"junction", StringName("n:existing:%s%s:1" % [segment_id, suffix])
			)
			graph.add_edge(
				StringName("g:existing:%s%s" % [segment_id, suffix]), a_key, b_key, &"existing",
				profile_id, half_width, &"existing", absf(bulge) > 0.01, bulge, segment_id, span
			)


static func _add_entries(graph: StreetGraph, ctx: Dictionary, poly: PackedVector2Array, params: Dictionary) -> Dictionary:
	var nodes_by_id: Dictionary = {}
	var rows: Array = ctx["entries"].duplicate()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("id", "")) < String(b.get("id", ""))
	)
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var entry_id := StringName(str(row.get("id", "")))
		if entry_id == &"":
			entry_id = StringName("entry_%d" % nodes_by_id.size())
		var pos: Vector2 = row.get("pos", Vector2.ZERO)
		var key := graph.add_node(pos, &"entry", StringName("n:entry:%s" % entry_id))
		var node: Dictionary = graph.nodes[key]
		node["entry_id"] = entry_id
		node["external_node_id"] = StringName(str(row.get("external_node_id", &"")))
		var inward: Vector2 = row.get("inward", Vector2.ZERO)
		if inward.length_squared() < 0.0001:
			inward = ctx["centroid"] - pos
		nodes_by_id[entry_id] = {
			"key": key,
			"pos": pos,
			"mode": StringName(str(row.get("mode", &"road"))),
			"inward": inward.normalized(),
			"pair_id": StringName(str(row.get("pair_id", &""))),
			"raw": row,
		}
	ctx["entry_nodes"] = nodes_by_id
	return nodes_by_id


## Two entries that face each other across a shared boundary become one through street.
## `NeighbourSnap.pair_entries()` supplies the shared `pair_id`; the edge is a single short
## `local` street between the two entry nodes, so neither side ends in a cul-de-sac at the line.
static func _add_entry_pairs(graph: StreetGraph, ctx: Dictionary, params: Dictionary) -> void:
	var entry_nodes: Dictionary = ctx.get("entry_nodes", {})
	if entry_nodes.is_empty():
		return
	var groups: Dictionary = {}
	for entry_id in entry_nodes.keys():
		var entry: Dictionary = entry_nodes[entry_id]
		var pair_id: StringName = entry.get("pair_id", &"")
		if pair_id == &"":
			continue
		var rows: Array = groups.get(pair_id, [])
		rows.append(entry)
		groups[pair_id] = rows
	var pair_ids: Array[StringName] = []
	for raw_id in groups.keys():
		pair_ids.append(raw_id as StringName)
	pair_ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var half_width := float(ctx["local_half_width"])
	for pair_id in pair_ids:
		var rows: Array = groups[pair_id]
		if rows.size() != 2:
			continue
		var left: Dictionary = rows[0]
		var right: Dictionary = rows[1]
		if graph.add_edge(
			StringName("g:pair:%s" % pair_id), left["key"], right["key"], &"local",
			params["local_profile"], half_width
		) == &"":
			graph.add_issue(&"street_paired_entry", &"advisory", "The paired entries could not be joined.", pair_id)


# --- collector -----------------------------------------------------------------------------


static func _add_collector(graph: StreetGraph, ctx: Dictionary, params: Dictionary, entry_nodes: Dictionary) -> void:
	# One terminal per paired entry: the pair edge is already the through street, so a second
	# trunk from the far side of the same pair would only double it.
	var singles: Array[Dictionary] = []
	var by_pair: Dictionary = {}
	for entry_id in entry_nodes.keys():
		var entry: Dictionary = entry_nodes[entry_id]
		if entry["mode"] != &"road":
			continue
		var pair_id: StringName = entry.get("pair_id", &"")
		if pair_id == &"":
			singles.append(entry)
			continue
		var current: Dictionary = by_pair.get(pair_id, {})
		if current.is_empty() or String(entry["key"]) < String(current["key"]):
			by_pair[pair_id] = entry
	var road_entries: Array[Dictionary] = singles
	for pair_id in by_pair.keys():
		road_entries.append(by_pair[pair_id])
	road_entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["key"]) < String(b["key"])
	)
	if road_entries.is_empty():
		graph.add_issue(&"no_road_entry", &"advisory", "No road entry: the planner proposes one.")
		return
	var profile_id: StringName = params["collector_profile"]
	var half_width := float(ctx["profile_half_widths"].get(profile_id, 10.0))
	if road_entries.size() >= 2:
		_mst_collector(graph, ctx, params, road_entries, profile_id, half_width)
	else:
		_single_entry_collector(graph, ctx, params, road_entries[0], profile_id, half_width)


static func _mst_collector(
	graph: StreetGraph,
	ctx: Dictionary,
	params: Dictionary,
	road_entries: Array[Dictionary],
	profile_id: StringName,
	half_width: float
) -> void:
	var points: Array[Vector2] = []
	var labels: Array[String] = []
	for entry in road_entries:
		points.append(entry["pos"])
		labels.append(str(entry["key"]))
	# The centroid is a routing terminal, never a road junction: on an adopted road it would
	# leave the road at a shallow angle and add a junction to a road nobody is connecting to.
	points.append(clamp_to_inset(ctx, _clear_terminal(ctx, ctx["centroid"])))
	labels.append("c")
	for pair in _prim_mst(points):
		var left: int = pair[0]
		var right: int = pair[1]
		var path := route(ctx, points[left], points[right])
		if path.size() < 2:
			graph.add_issue(&"collector_route_failed", &"advisory", "Collector route had no path.", StringName(labels[left]))
			continue
		var prefix := "collector:%s-%s" % [_short_label(labels[left]), _short_label(labels[right])]
		add_route(graph, path, prefix, &"collector", profile_id, half_width, COLLECTOR_RADIUS_M)


static func _single_entry_collector(
	graph: StreetGraph,
	ctx: Dictionary,
	params: Dictionary,
	entry: Dictionary,
	profile_id: StringName,
	half_width: float
) -> void:
	var boundary: PackedVector2Array = ctx["boundary"]
	var centroid: Vector2 = ctx["centroid"]
	var entry_pos: Vector2 = entry["pos"]
	var area := float(ctx["area_m2"])
	var inward := (centroid - entry_pos)
	if inward.length_squared() < 0.01:
		inward = Vector2(0.0, 1.0)
	inward = inward.normalized()
	var clearance := StreetGraph.polygon_clearance(centroid, boundary)

	if area >= LOOP_MIN_AREA_M2 and clearance >= LOOP_HALF_ACROSS_M + 8.0:
		var half_along := minf(LOOP_HALF_ALONG_M, clearance - 6.0)
		var half_across := minf(LOOP_HALF_ACROSS_M, clearance - 6.0)
		var ring := _rectangle_ring(centroid, inward, half_along, half_across)
		_ring_and_trunk(graph, ctx, params, ring, "loop", entry_pos, profile_id, half_width, &"bend")
		_add_ring_spurs(graph, ctx, params, ring, profile_id, half_width)
		return

	var bulb_radius := BULB_RADIUS_M
	var bulb_centre := centroid
	var needed := bulb_radius + half_width + 2.0
	if clearance < needed:
		bulb_centre = clamp_to_inset(ctx, centroid)
		bulb_radius = clampf(StreetGraph.polygon_clearance(bulb_centre, boundary) - half_width - 1.0, 8.0, BULB_RADIUS_M)
		if bulb_radius < 12.5:
			graph.add_issue(&"cul_de_sac_too_small", &"advisory", "Not enough room for a 12.5 m turning head.", StringName(str(entry["key"])))
		bulb_centre = _clamp_inside_boundary(boundary, bulb_centre, bulb_radius + half_width + 0.5)
	var ring := PackedVector2Array()
	for i in 8:
		var angle := TAU * float(i) / 8.0
		ring.append(bulb_centre + Vector2(cos(angle), sin(angle)) * bulb_radius)
	_ring_and_trunk(graph, ctx, params, ring, "bulb", entry_pos, profile_id, half_width, &"bulb")


## Build a closed ring, route the trunk to it and join the two with a T junction at the point
## where the trunk crosses the ring.
static func _ring_and_trunk(
	graph: StreetGraph,
	ctx: Dictionary,
	params: Dictionary,
	ring: PackedVector2Array,
	prefix: String,
	entry_pos: Vector2,
	profile_id: StringName,
	half_width: float,
	node_kind: StringName
) -> void:
	var ring_keys := graph.add_ring(prefix, ring, &"collector", profile_id, half_width, node_kind)
	if ring_keys.is_empty():
		return
	var centre := _centroid(ring)
	var trunk := route(ctx, entry_pos, centre)
	var truncated := _truncate_at_polygon(trunk, ring)
	var path: PackedVector2Array = truncated["path"]
	var attach: Vector2 = truncated["point"]
	if path.size() < 2:
		var nearest := StreetGraph.project_on_polyline(entry_pos, ring)
		path = PackedVector2Array([entry_pos, nearest["point"]])
		attach = nearest["point"]
	_split_ring_at(graph, ring, attach)
	add_route(graph, path, "%s:trunk" % prefix, &"collector", profile_id, half_width, COLLECTOR_RADIUS_M)


## Local streets off a loop so the ring's interior is not a 100 m block (DESIGN §6.2 cleanup:
## a core deeper than the lot depth needs a cross street).
static func _add_ring_spurs(
	graph: StreetGraph,
	ctx: Dictionary,
	params: Dictionary,
	ring: PackedVector2Array,
	profile_id: StringName,
	half_width: float
) -> void:
	var centre := _centroid(ring)
	var reach := 2.0 * float(params["lot_depth_m"])
	for i in range(0, ring.size(), 2):
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		var midpoint := (a + b) * 0.5
		var inward := centre - midpoint
		# A ring narrower than one double-loaded block has no core to reach.
		if inward.length() < reach:
			continue
		var goal := clamp_to_inset(ctx, midpoint + inward.normalized() * reach)
		if midpoint.distance_to(goal) < 20.0:
			continue
		# The spur starts on the ring: split that ring edge so the two share a junction.
		if not _split_ring_at(graph, ring, midpoint):
			continue
		add_route(graph, PackedVector2Array([(a + b) * 0.5, goal]), "loop:spur:%d" % i,
			&"local", params["local_profile"], float(ctx["local_half_width"]), LOCAL_RADIUS_M)


# --- patterns ------------------------------------------------------------------------------


static func _add_pattern(graph: StreetGraph, ctx: Dictionary, params: Dictionary) -> void:
	var pattern := StringName(str(params["pattern"]))
	match pattern:
		&"grid":
			GridPattern.build(graph, ctx, params)
		&"curving":
			CurvingPattern.build(graph, ctx, params)
		&"courts":
			CourtsPattern.build(graph, ctx, params)
		&"mixed":
			MixedPattern.build(graph, ctx, params)
		_:
			graph.add_issue(&"pattern_unknown", &"advisory", "Unknown pattern; using grid.", pattern)
			GridPattern.build(graph, ctx, params)
	if bool(params["perimeter_street"]):
		_add_perimeter_street(graph, ctx, params)


static func _add_perimeter_street(graph: StreetGraph, ctx: Dictionary, params: Dictionary) -> void:
	var inset: PackedVector2Array = ctx["inset"]
	if inset.size() < 3:
		return
	var spacing := clampf(float(params["block_length_m"]) * 0.2, 12.0, 30.0)
	var ring := Geom2D.resample_polyline(inset, spacing, true)
	var keys := graph.add_ring("ring:perimeter", ring, &"local", params["local_profile"],
		float(ctx["local_half_width"]), &"bend")
	for i in keys.size():
		if i % 2 != 0:
			continue
		var pos := graph.node_pos(keys[i])
		var inward: Vector2 = ctx["centroid"] - pos
		if inward.length_squared() < 0.01:
			continue
		var goal := clamp_to_inset(ctx, pos + inward.normalized() * maxf(30.0, float(params["lot_depth_m"])))
		add_route(graph, PackedVector2Array([pos, goal]), "ring:link:%d" % i, &"local",
			params["local_profile"], float(ctx["local_half_width"]), LOCAL_RADIUS_M)


# --- cleanup -------------------------------------------------------------------------------


static func _finalise(graph: StreetGraph, poly: PackedVector2Array, ctx: Dictionary, params: Dictionary) -> void:
	if graph.nodes.is_empty():
		return
	graph.split_crossings()
	graph.refresh_kinds()
	graph.merge_nodes(StreetGraph.MERGE_RADIUS_M)
	graph.prune_acute_junctions(StreetGraph.MIN_JOIN_ANGLE_DEG)
	graph.remove_stubs(float(params["lot_width_m"]))
	graph.enforce_spacing(StreetGraph.MIN_INTERSECTION_SPACING_M)
	# Spacing merges junctions, which can create an acute angle at the survivor; connecting adds
	# an edge, which can shorten a block. Run the three together until the graph is both whole
	# and legal — merging never disconnects, and a refused link leaves the graph as it was.
	for attempt in 4:
		graph.connect_components(&"local", params["local_profile"], float(ctx["local_half_width"]))
		graph.enforce_spacing(StreetGraph.MIN_INTERSECTION_SPACING_M)
		graph.prune_acute_junctions(StreetGraph.MIN_JOIN_ANGLE_DEG)
		graph.refresh_kinds()
		if graph.is_fully_connected() and graph.acute_junctions().is_empty():
			break
	graph.refresh_kinds()
	graph.clamp_points_inside(poly)


## Cleanup moves nodes, and an edge it shortened can end up bent tighter than a street may be.
## Such a short bend is laid straight.
static func _relax_curves(graph: StreetGraph) -> void:
	for key in graph.edges.keys():
		var edge: Dictionary = graph.edges[key]
		if not bool(edge["is_curve"]) or edge["source"] == &"existing":
			continue
		var edge_class: StringName = edge["class"]
		if edge_class == &"bike" or edge_class == &"walk":
			continue
		var a := graph.node_pos(edge["a"])
		var b := graph.node_pos(edge["b"])
		var sagitta := absf(float(edge["bulge"]))
		var radius := (a.distance_squared_to(b) * 0.25 + sagitta * sagitta) / maxf(2.0 * sagitta, 0.001)
		if radius < FittedLayout.MIN_RADIUS_M * 0.5:
			edge["is_curve"] = false
			edge["bulge"] = 0.0
			edge["points"] = RoadDraftMath.sample_draft_2d(a, b, false, 0.0)


## Drop a generated street that runs along an adopted road instead of meeting it. Two roads
## within each other's right-of-way and roughly parallel are one road drawn twice; a crossing
## counts only a few metres of the band, so a real junction survives. Entry connectors and the
## existing edges themselves are never removed, and a newly isolated node goes with its edge.
static func _remove_existing_duplicates(graph: StreetGraph, ctx: Dictionary) -> void:
	var existing_rows: Array = ctx.get("existing_edges", [])
	if existing_rows.is_empty():
		return
	var keys: Array[StringName] = []
	for raw_key in graph.edges.keys():
		keys.append(raw_key as StringName)
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for key in keys:
		if not graph.edges.has(key):
			continue
		var edge: Dictionary = graph.edges[key]
		if edge["source"] == &"existing" or _touches_entry(graph, edge):
			continue
		var ratio := street_overlap_ratio(edge["points"], existing_rows, float(edge["half_width"]))
		if ratio <= 0.5:
			continue
		graph.edges.erase(key)
		graph.add_issue(&"street_on_existing", &"advisory", "Removed a street that duplicated an existing road.", key)
		for endpoint in [edge["a"], edge["b"]]:
			var node_key: StringName = endpoint
			if graph.nodes.has(node_key) and graph.degree(node_key) == 0 \
					and graph.nodes[node_key]["kind"] != &"entry":
				graph.nodes.erase(node_key)


## Adopted roads join the finished plan: crossings become real junctions, an isolated road
## group gets one connector that respects the 45° rule, and a branch that would meet a road
## under 45° is pruned while the road itself stays exactly where the world put it.
static func _join_existing(
	graph: StreetGraph,
	rows: Array,
	poly: PackedVector2Array,
	ctx: Dictionary,
	params: Dictionary
) -> void:
	if rows.is_empty():
		return
	_add_existing(graph, rows, poly, params)
	graph.split_crossings()
	_straighten_shallow_arms(graph)
	graph.refresh_kinds()
	# Connect, prune, then connect again: pruning a branch that met the road under 45° can
	# split the plan, and a connector the previous pass added may itself run along the road
	# (the duplicate pass removes it). Both are bounded and deterministic.
	var profile: StringName = params["local_profile"]
	var half_width := float(ctx["local_half_width"])
	# Every road row, adopted or plain, is a band to stay clear of here — the pattern-side
	# guard only runs for adopted rows to keep Wave 1's plans byte-identical.
	var band_ctx := {"existing_edges": existing_bands(rows)}
	for attempt in 4:
		graph.connect_components(&"local", profile, half_width)
		_straighten_shallow_arms(graph)
		graph.prune_acute_junctions(StreetGraph.MIN_JOIN_ANGLE_DEG)
		_enforce_spacing_around_roads(graph, StreetGraph.MIN_INTERSECTION_SPACING_M)
		_remove_existing_duplicates(graph, band_ctx)
		graph.refresh_kinds()
		if graph.is_fully_connected() and graph.acute_junctions().is_empty():
			break
	graph.refresh_kinds()
	_clear_resolved_acute_issues(graph)


## An acute junction reported by a cleanup pass that a later pass repaired is no longer true, so
## the plan must not publish it. Only cleared when the finished graph has no acute junction left.
static func _clear_resolved_acute_issues(graph: StreetGraph) -> void:
	if not graph.acute_junctions().is_empty():
		return
	for node_key in graph.nodes.keys():
		if _road_node(graph, node_key as StringName) \
				and _min_arm_angle(graph, node_key as StringName) < StreetGraph.MIN_JOIN_ANGLE_DEG - 0.05:
			return
	graph.issues = graph.issues.filter(func(issue: Dictionary) -> bool:
		return StringName(str(issue["code"])) != &"street_acute_junction"
	)


## A road split in two at a shallow crossing leaves a junction whose only prunable arm is the
## street that crossed it — pruning one arm would be a dead end — so cleanup cannot repair the
## angle. A curved approach can still leave the road at a legal angle as a straight chord, so
## flatten the shallow arm and keep the chord only when it actually improves the junction.
static func _straighten_shallow_arms(graph: StreetGraph) -> bool:
	var changed := false
	var keys: Array[StringName] = []
	for raw_key in graph.nodes.keys():
		keys.append(raw_key as StringName)
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for node_key in keys:
		if not graph.nodes.has(node_key) or not _road_node(graph, node_key):
			continue
		if _min_arm_angle(graph, node_key) >= StreetGraph.MIN_JOIN_ANGLE_DEG - 0.05:
			continue
		if _flatten_shallow_arm(graph, node_key):
			changed = true
	return changed


## Smallest pairwise departure angle at `node_key`: 2.5 m along each edge from the node (so a
## fillet's tangent counts) and edge to edge over the node positions (`StreetGraph.acute_junctions`
## measures the chords). The stricter of the two is what the plan is held to.
static func _min_arm_angle(graph: StreetGraph, node_key: StringName) -> float:
	var tangents: Array[Vector2] = []
	var chords: Array[Vector2] = []
	var origin := graph.node_pos(node_key)
	for edge_key in graph.incident(node_key):
		var edge: Dictionary = graph.edges[edge_key]
		var direction := _departure(graph, edge, node_key)
		if direction.length_squared() > 0.0:
			tangents.append(direction)
		var other: StringName = edge["b"] if edge["a"] == node_key else edge["a"]
		var chord := graph.node_pos(other) - origin
		if chord.length_squared() > 0.0001:
			chords.append(chord.normalized())
	return minf(_min_pairwise(tangents), _min_pairwise(chords))


static func _min_pairwise(directions: Array[Vector2]) -> float:
	var worst := 180.0
	for i in directions.size():
		for j in range(i + 1, directions.size()):
			worst = minf(worst, rad_to_deg(acos(clampf(directions[i].dot(directions[j]), -1.0, 1.0))))
	return worst


static func _departure(graph: StreetGraph, edge: Dictionary, node_key: StringName) -> Vector2:
	var points: PackedVector2Array = edge["points"]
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


static func _flatten_shallow_arm(graph: StreetGraph, node_key: StringName) -> bool:
	var before := _min_arm_angle(graph, node_key)
	for edge_key in graph.incident(node_key):
		var edge: Dictionary = graph.edges[edge_key]
		if StringName(str(edge["source"])) == &"existing":
			continue
		var other: StringName = edge["b"] if edge["a"] == node_key else edge["a"]
		if graph.node_pos(other).distance_to(graph.node_pos(node_key)) < 1.0:
			continue
		var saved_points: PackedVector2Array = edge["points"]
		var saved_curve: bool = edge["is_curve"]
		var saved_bulge: float = edge["bulge"]
		var points := RoadDraftMath.sample_draft_2d(
			graph.node_pos(node_key), graph.node_pos(other), false, 0.0
		)
		if edge["a"] != node_key:
			points.reverse()
		edge["points"] = points
		edge["is_curve"] = false
		edge["bulge"] = 0.0
		if _min_arm_angle(graph, node_key) > before + 0.01:
			return true
		edge["points"] = saved_points
		edge["is_curve"] = saved_curve
		edge["bulge"] = saved_bulge
	return false


## `enforce_spacing` merges two junctions joined by a short edge by moving every edge of the
## loser onto the survivor — and if the loser is a road node, the road moves. Here the survivor
## is always the road node: the generated junction is folded into the road and its streets are
## re-sampled from the road's own position, so the road never shifts and the plan still obeys
## the spacing rule.
static func _enforce_spacing_around_roads(graph: StreetGraph, spacing: float) -> void:
	for attempt in 16:
		var pair := _short_junction_pair(graph, spacing)
		if pair.is_empty():
			return
		var a: StringName = pair[0]
		var b: StringName = pair[1]
		if not graph.nodes.has(a) or not graph.nodes.has(b):
			continue
		var a_road := _road_node(graph, a)
		var b_road := _road_node(graph, b)
		if a_road and b_road:
			# Two roads 30 m apart are two roads; a road is never folded into another.
			return
		if b_road:
			_merge_generated_into(graph, a, b)
		elif a_road:
			_merge_generated_into(graph, b, a)
		else:
			graph.merge_two_nodes(a, b)


## The first junction pair joined by a short generated edge, sorted so the choice is stable.
static func _short_junction_pair(graph: StreetGraph, spacing: float) -> Array[StringName]:
	var out: Array[StringName] = []
	var keys: Array[StringName] = []
	for raw_key in graph.nodes.keys():
		keys.append(raw_key as StringName)
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for key in keys:
		if graph.degree(key) < 3:
			continue
		for edge_key in graph.incident(key):
			var edge: Dictionary = graph.edges[edge_key]
			# A road segment between two junctions is world geometry, not a spacing defect.
			if StringName(str(edge["source"])) == &"existing":
				continue
			var other: StringName = edge["b"] if edge["a"] == key else edge["a"]
			if graph.degree(other) < 3:
				continue
			if graph.edge_length(edge_key) >= spacing:
				continue
			out.append(key)
			out.append(other)
			return out
	return out


## True when any edge at `key` is published world geometry.
static func _road_node(graph: StreetGraph, key: StringName) -> bool:
	for edge_key in graph.incident(key):
		if StringName(str(graph.edges[edge_key]["source"])) == &"existing":
			return true
	return false


## Fold `victim` into `survivor`, which keeps its position: the square-and-compass version of
## `StreetGraph.merge_two_nodes` used when the survivor must not move. Generated edges are
## re-sampled from the survivor, existing edges keep their published points.
static func _merge_generated_into(graph: StreetGraph, victim: StringName, survivor: StringName) -> void:
	if victim == survivor or not graph.nodes.has(victim) or not graph.nodes.has(survivor):
		return
	var survivor_pos := graph.node_pos(survivor)
	var touched: Array[StringName] = graph.incident(victim)
	for edge_key in touched:
		if not graph.edges.has(edge_key):
			continue
		var edge: Dictionary = graph.edges[edge_key]
		var other: StringName = edge["b"] if edge["a"] == victim else edge["a"]
		if other == survivor:
			graph.edges.erase(edge_key)
			continue
		var victim_is_a: bool = edge["a"] == victim
		if victim_is_a:
			edge["a"] = survivor
		else:
			edge["b"] = survivor
		if StringName(str(edge["source"])) != &"existing":
			var other_pos := graph.node_pos(other)
			var points := RoadDraftMath.sample_draft_2d(
				survivor_pos, other_pos, bool(edge["is_curve"]), float(edge["bulge"])
			)
			if not victim_is_a:
				points.reverse()
			edge["points"] = points
	# Two parallel edges between the merged pair collapse to one; a road wins over a street.
	var seen: Dictionary = {}
	var incident_keys: Array[StringName] = graph.incident(survivor)
	incident_keys.sort_custom(func(x: StringName, y: StringName) -> bool:
		var x_road := StringName(str(graph.edges[x]["source"])) == &"existing"
		var y_road := StringName(str(graph.edges[y]["source"])) == &"existing"
		if x_road != y_road:
			return x_road
		return String(x) < String(y)
	)
	for edge_key in incident_keys:
		var edge: Dictionary = graph.edges[edge_key]
		var pair := "%s|%s" % [edge["a"], edge["b"]]
		if seen.has(pair):
			graph.edges.erase(edge_key)
			continue
		seen[pair] = true
	graph.nodes.erase(victim)


## The adopted roads a pattern stays clear of, as `{key, points, half_width}` rows. Built from
## the rows themselves because the graph does not hold them yet when patterns run.
static func existing_bands(rows: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var points: PackedVector2Array = row.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		out.append({
			"key": StringName(str(row.get("segment_id", &""))),
			"points": points,
			"half_width": float(row.get("half_width", 6.0)),
		})
	return out


## Fraction of `points` that runs *alongside* an existing road: inside the wider right-of-way
## and within 45° of that road's direction. A perpendicular crossing contributes only the few
## metres of the band it crosses; a duplicate street contributes nearly all of its length.
static func street_overlap_ratio(
	points: PackedVector2Array,
	existing_rows: Array,
	half_width: float
) -> float:
	if points.size() < 2 or existing_rows.is_empty():
		return 0.0
	var total := RoadDraftMath.polyline_length(points)
	if total < 0.001:
		return 0.0
	var overlapped := 0.0
	for i in range(0, points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var span := a.distance_to(b)
		if span < 0.0001:
			continue
		var midpoint := (a + b) * 0.5
		var direction := (b - a) / span
		for raw in existing_rows:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			var existing_points: PackedVector2Array = row.get("points", PackedVector2Array())
			if existing_points.size() < 2:
				continue
			var reach := maxf(float(row.get("half_width", 6.0)), half_width) * 0.9
			var closest := StreetGraph.project_on_polyline(midpoint, existing_points)
			if float(closest["distance"]) >= reach:
				continue
			var at := mini(int(closest["index"]), existing_points.size() - 2)
			var tangent := existing_points[at + 1] - existing_points[at]
			if tangent.length_squared() < 0.000001:
				continue
			if absf(direction.dot(tangent.normalized())) < 0.70710678:
				continue
			overlapped += span
			break
	return overlapped / total


## True when a street may be laid here without duplicating an adopted road.
static func clear_of_existing(
	ctx: Dictionary,
	points: PackedVector2Array,
	half_width: float,
	max_ratio: float = 0.5
) -> bool:
	var existing_rows: Array = ctx.get("existing_edges", [])
	return street_overlap_ratio(points, existing_rows, half_width) <= max_ratio


## The inside pieces of a polyline, cut exactly at the polygon boundary. Public so
## `ExistingRoadAdoption` adopts roads with the same clipper the generator uses.
static func clip_spans(
	points: PackedVector2Array,
	poly: PackedVector2Array
) -> Array[PackedVector2Array]:
	return _clip_polyline_spans(points, poly)


# --- routing -------------------------------------------------------------------------------


## Shared with `PathSynth`: a smoothed, simplified A* route between two plan points. Public
## because lane P has one router, not two. `prefer_parks` makes park cells cheaper, so a
## greenway bends into a park zone instead of only touching it; every other caller keeps the
## plain cost field.
static func route(ctx: Dictionary, from: Vector2, to: Vector2, prefer_parks: bool = false) -> PackedVector2Array:
	var path := _astar(ctx, from, to, prefer_parks)
	if path.is_empty():
		if from.distance_to(to) < 2.0:
			return PackedVector2Array()
		return PackedVector2Array([from, to])
	if path[0].distance_to(from) > 0.01:
		path.insert(0, from)
	if path[path.size() - 1].distance_to(to) > 0.01:
		path.append(to)
	# A geometric shortcut would undo a cost-driven detour, so on a park-preferring route the
	# straightener is only allowed to cut corners that stay on the same side of the park line.
	var parks: Array = ctx.get("park_polygons", []) if prefer_parks else []
	return _simplify(path, ctx["inset"], parks)


## Greedy line-of-sight simplification: keeps every point the straight run cannot skip.
## With `parks` supplied (a park-preferring route) a shortcut may not throw away a stretch that
## a park made worth walking: the replaced sub-path and the shortcut must agree about the park.
static func _simplify(
	path: PackedVector2Array,
	poly: PackedVector2Array,
	parks: Array = []
) -> PackedVector2Array:
	if path.size() < 3:
		return path
	var out := PackedVector2Array()
	out.append(path[0])
	var anchor := 0
	while anchor < path.size() - 1:
		var next := anchor + 1
		for candidate in range(path.size() - 1, anchor, -1):
			if not _line_of_sight(path[anchor], path[candidate], poly):
				continue
			if parks.is_empty():
				next = candidate
				break
			var used_park := _subpath_uses_park(path, anchor, candidate, parks)
			if used_park and not _segment_in_one_park(path[anchor], path[candidate], parks):
				continue
			next = candidate
			break
		out.append(path[next])
		anchor = next
	return out


static func _line_of_sight(a: Vector2, b: Vector2, poly: PackedVector2Array) -> bool:
	var direct := a.distance_to(b)
	if direct < 0.01:
		return true
	var pieces := StreetGraph.clip_segment_to_polygon(a, b, poly)
	var covered := 0.0
	for piece in pieces:
		covered += RoadDraftMath.polyline_length(piece)
	return covered >= direct - 0.5


## Index of the park polygon containing `point`, or -1.
static func _park_index(point: Vector2, parks: Array) -> int:
	for i in parks.size():
		var polygon: PackedVector2Array = parks[i]
		if Geom2D.point_in_polygon(point, polygon):
			return i
	return -1


## True when every sample of a -> b lies in the *same* park polygon.
static func _segment_in_one_park(a: Vector2, b: Vector2, parks: Array) -> bool:
	var index := _park_index(a, parks)
	if index < 0:
		return false
	var steps := maxi(1, int(ceil(a.distance_to(b) / 5.0)))
	for i in steps + 1:
		if _park_index(a.lerp(b, float(i) / float(steps)), parks) != index:
			return false
	return true


static func _subpath_uses_park(
	path: PackedVector2Array,
	from_index: int,
	to_index: int,
	parks: Array
) -> bool:
	for i in range(from_index, to_index + 1):
		if _park_index(path[i], parks) >= 0:
			return true
	return false


static func _astar(ctx: Dictionary, from: Vector2, to: Vector2, prefer_parks: bool = false) -> PackedVector2Array:
	_ensure_grid(ctx)
	var grid: Dictionary = ctx["grid"]
	var nx: int = grid["nx"]
	var ny: int = grid["ny"]
	var size := nx * ny
	var start_index := _nearest_cell(grid, from)
	var goal_index := _nearest_cell(grid, to)
	if start_index < 0 or goal_index < 0 or start_index == goal_index:
		return PackedVector2Array()
	var walk: PackedByteArray = grid["walk"]
	var parks: Array = ctx.get("park_polygons", [])
	var use_parks: bool = prefer_parks and not parks.is_empty()
	var cost: PackedFloat32Array = grid["park_cost"] if use_parks else grid["cost"]
	# The heuristic must never exceed the cheapest cost per metre, or A* stops at the first
	# path that reaches the goal and a cheaper park detour is never explored.
	var min_cost := PARK_COST_FACTOR if use_parks else 1.0
	var goal_pos := _cell_pos(grid, goal_index)

	var g_score := PackedFloat32Array()
	g_score.resize(size)
	g_score.fill(INF)
	var came := PackedInt32Array()
	came.resize(size)
	came.fill(-1)
	var closed := PackedByteArray()
	closed.resize(size)
	var heap_index: Array[int] = []
	var heap_score: Array[float] = []
	g_score[start_index] = 0.0
	_heap_push(heap_index, heap_score, start_index, start_index,
		_heuristic(_cell_pos(grid, start_index), goal_pos) * min_cost)

	var found := false
	while not heap_index.is_empty():
		var current := _heap_pop(heap_index, heap_score)
		if closed[current] == 1:
			continue
		if current == goal_index:
			found = true
			break
		closed[current] = 1
		var cx := current % nx
		var cy := current / nx
		for step in _NEIGHBOURS:
			var dx: int = step[0]
			var dy: int = step[1]
			var nxp := cx + dx
			var nyp := cy + dy
			if nxp < 0 or nyp < 0 or nxp >= nx or nyp >= ny:
				continue
			var neighbour := nyp * nx + nxp
			if walk[neighbour] == 0 or closed[neighbour] == 1:
				continue
			var diagonal := dx != 0 and dy != 0
			if diagonal and (walk[cy * nx + nxp] == 0 or walk[nyp * nx + cx] == 0):
				continue
			var move := GRID_STEP_M * (1.41421356 if diagonal else 1.0) * 0.5 * (cost[current] + cost[neighbour])
			var tentative := g_score[current] + move
			if tentative >= g_score[neighbour]:
				continue
			g_score[neighbour] = tentative
			came[neighbour] = current
			_heap_push(heap_index, heap_score, neighbour, neighbour,
				tentative + _heuristic(_cell_pos(grid, neighbour), goal_pos) * min_cost)
	if not found:
		return PackedVector2Array()
	var cells: Array[int] = [goal_index]
	var cursor := goal_index
	while cursor != start_index:
		cursor = came[cursor]
		if cursor < 0:
			return PackedVector2Array()
		cells.append(cursor)
	cells.reverse()
	var out := PackedVector2Array()
	for index in cells:
		out.append(_cell_pos(grid, index))
	return out


const _NEIGHBOURS := [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
]


static func _ensure_grid(ctx: Dictionary) -> void:
	if ctx.has("grid"):
		return
	var inset: PackedVector2Array = ctx["inset"]
	var bounds := _bounds(inset)
	var nx := maxi(2, int(ceil(bounds.size.x / GRID_STEP_M)) + 1)
	var ny := maxi(2, int(ceil(bounds.size.y / GRID_STEP_M)) + 1)
	var size := nx * ny
	var walk := PackedByteArray()
	walk.resize(size)
	var cost := PackedFloat32Array()
	cost.resize(size)
	var park_cost := PackedFloat32Array()
	park_cost.resize(size)
	var parks: Array = ctx.get("park_polygons", [])
	var existing_rows: Array = ctx.get("existing_edges", [])
	var local_half := float(ctx["local_half_width"])
	if size <= MAX_ASTAR_CELLS:
		for iy in ny:
			for ix in nx:
				var pos := bounds.position + Vector2(float(ix), float(iy)) * GRID_STEP_M
				if not Geom2D.point_in_polygon(pos, inset):
					continue
				var index := iy * nx + ix
				var clearance := StreetGraph.polygon_clearance(pos, inset)
				var penalty := clampf((BOUNDARY_COMFORT_M - clearance) / BOUNDARY_COMFORT_M, 0.0, 1.0)
				walk[index] = 1
				cost[index] = 1.0 + penalty * BOUNDARY_WEIGHT
				if not existing_rows.is_empty() and _inside_existing_band(pos, existing_rows, local_half):
					cost[index] += EXISTING_BAND_WEIGHT
				# A park is where a greenway belongs, so the boundary-comfort penalty does not apply
				# there: a park cell costs the park factor flat. Outside a park the two fields are
				# identical, which is why a plan with no zones routes exactly as before.
				park_cost[index] = PARK_COST_FACTOR if _in_any_park(pos, parks) else cost[index]
	ctx["grid"] = {
		"origin": bounds.position,
		"nx": nx,
		"ny": ny,
		"walk": walk,
		"cost": cost,
		"park_cost": park_cost,
		"inset": inset,
	}


static func _in_any_park(point: Vector2, parks: Array) -> bool:
	return _park_index(point, parks) >= 0


static func _inside_existing_band(point: Vector2, rows: Array, half_width: float) -> bool:
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var points: PackedVector2Array = row.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var reach := float(row.get("half_width", 6.0)) + half_width * 0.5
		if float(StreetGraph.project_on_polyline(point, points)["distance"]) < reach:
			return true
	return false


## Move a routing terminal clear of an adopted road's band, on the side it already sits. A
## terminal left on the road forces the first leg to leave at a shallow, illegal angle.
static func _clear_terminal(ctx: Dictionary, point: Vector2) -> Vector2:
	var existing_rows: Array = ctx.get("existing_edges", [])
	if existing_rows.is_empty():
		return point
	var half_width := float(ctx["local_half_width"])
	var nearest: Dictionary = {}
	var nearest_distance := INF
	for raw in existing_rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var points: PackedVector2Array = row.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var hit := StreetGraph.project_on_polyline(point, points)
		var distance := float(hit["distance"])
		var reach := float(row.get("half_width", 6.0)) + half_width + 1.0
		if distance >= reach or distance >= nearest_distance:
			continue
		var at := mini(int(hit["index"]), points.size() - 2)
		var tangent := points[at + 1] - points[at]
		if tangent.length_squared() < 0.000001:
			continue
		nearest_distance = distance
		nearest = {"point": hit["point"], "reach": reach, "normal": Vector2(-tangent.y, tangent.x).normalized()}
	if nearest.is_empty():
		return point
	var normal: Vector2 = nearest["normal"]
	var projected: Vector2 = nearest["point"]
	var side := 1.0 if (point - projected).dot(normal) >= 0.0 else -1.0
	return clamp_to_inset(ctx, projected + normal * side * float(nearest["reach"]))


static func _cell_pos(grid: Dictionary, index: int) -> Vector2:
	var nx: int = grid["nx"]
	var origin: Vector2 = grid["origin"]
	return origin + Vector2(float(index % nx), float(index / nx)) * GRID_STEP_M


static func _nearest_cell(grid: Dictionary, pos: Vector2) -> int:
	var nx: int = grid["nx"]
	var ny: int = grid["ny"]
	var walk: PackedByteArray = grid["walk"]
	var origin: Vector2 = grid["origin"]
	var ix := int(round((pos.x - origin.x) / GRID_STEP_M))
	var iy := int(round((pos.y - origin.y) / GRID_STEP_M))
	ix = clampi(ix, 0, nx - 1)
	iy = clampi(iy, 0, ny - 1)
	if walk[iy * nx + ix] == 1:
		return iy * nx + ix
	var best := -1
	var best_distance := INF
	for radius in range(1, 24):
		for dy in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if absi(dx) != radius and absi(dy) != radius:
					continue
				var tx := ix + dx
				var ty := iy + dy
				if tx < 0 or ty < 0 or tx >= nx or ty >= ny:
					continue
				var index := ty * nx + tx
				if walk[index] == 0:
					continue
				var distance := _cell_pos(grid, index).distance_to(pos)
				if distance < best_distance:
					best_distance = distance
					best = index
		if best >= 0:
			return best
	return -1


static func _heuristic(a: Vector2, b: Vector2) -> float:
	return a.distance_to(b)


static func _heap_push(heap_index: Array[int], heap_score: Array[float], index: int, raw_index: int, score: float) -> void:
	var entry := index
	var raw := raw_index
	heap_index.append(entry)
	heap_score.append(score)
	var child := heap_index.size() - 1
	while child > 0:
		var parent := (child - 1) / 2
		if not _heap_less(heap_score, heap_index, child, parent):
			break
		var tmp_i := heap_index[parent]
		var tmp_s := heap_score[parent]
		heap_index[parent] = heap_index[child]
		heap_score[parent] = heap_score[child]
		heap_index[child] = tmp_i
		heap_score[child] = tmp_s
		child = parent
	# `raw` keeps the argument list honest for static typing; the heap compares scores only.
	if raw < 0:
		heap_score[child] = score


static func _heap_pop(heap_index: Array[int], heap_score: Array[float]) -> int:
	var top := heap_index[0]
	var last := heap_index.size() - 1
	heap_index[0] = heap_index[last]
	heap_score[0] = heap_score[last]
	heap_index.resize(last)
	heap_score.resize(last)
	var parent := 0
	while true:
		var left := parent * 2 + 1
		if left >= heap_index.size():
			break
		var right := left + 1
		var smallest := left
		if right < heap_index.size() and _heap_less(heap_score, heap_index, right, left):
			smallest = right
		if not _heap_less(heap_score, heap_index, smallest, parent):
			break
		var tmp_i := heap_index[parent]
		var tmp_s := heap_score[parent]
		heap_index[parent] = heap_index[smallest]
		heap_score[parent] = heap_score[smallest]
		heap_index[smallest] = tmp_i
		heap_score[smallest] = tmp_s
		parent = smallest
	return top


static func _heap_less(heap_score: Array[float], heap_index: Array[int], a: int, b: int) -> bool:
	if not is_equal_approx(heap_score[a], heap_score[b]):
		return heap_score[a] < heap_score[b]
	return heap_index[a] < heap_index[b]


# --- routes to graph -----------------------------------------------------------------------


## Fillet a route and write one edge per leg. Keys are `<prefix>:<i>`, so a route's edges are
## stable until the route itself changes. Public: `PathSynth` writes bike and walk edges here.
static func add_route(
	graph: StreetGraph,
	path: PackedVector2Array,
	prefix: String,
	edge_class: StringName,
	profile_id: StringName,
	half_width: float,
	radius: float
) -> void:
	if path.size() < 2:
		return
	var legs := StreetGraph.fillet(path, radius, FILLET_MIN_CUT_M)
	for i in legs.size():
		var leg: Dictionary = legs[i]
		_connect_leg(graph, "%s:%d" % [prefix, i], leg, edge_class, profile_id, half_width)


static func _connect_leg(
	graph: StreetGraph,
	prefix: String,
	leg: Dictionary,
	edge_class: StringName,
	profile_id: StringName,
	half_width: float
) -> void:
	var from: Vector2 = leg["from"]
	var to: Vector2 = leg["to"]
	if from.distance_to(to) < StreetGraph.MIN_EDGE_LENGTH_M:
		return
	var a_key := graph.find_node_near(from)
	if a_key == &"":
		a_key = graph.add_node(from, &"bend", StringName("n:%s:a" % prefix))
	var b_key := graph.find_node_near(to)
	if b_key == &"":
		b_key = graph.add_node(to, &"bend", StringName("n:%s:b" % prefix))
	if a_key == b_key:
		return
	graph.add_edge(
		StringName("g:%s" % prefix), a_key, b_key, edge_class, profile_id, half_width,
		&"generated", bool(leg["is_curve"]), float(leg["bulge"])
	)


## Cut a route at the first ring crossing and return `{path, point}`. The path stops on the ring
## so the ring gets a clean T junction instead of a chord through it.
static func _truncate_at_polygon(path: PackedVector2Array, ring: PackedVector2Array) -> Dictionary:
	for i in range(1, path.size()):
		if not Geom2D.point_in_polygon(path[i], ring):
			continue
		var point := _crossing_point(path[i - 1], path[i], ring)
		var out := PackedVector2Array()
		for j in i:
			out.append(path[j])
		out.append(point)
		return {"path": out, "point": point}
	return {"path": path, "point": path[path.size() - 1]}


static func _crossing_point(a: Vector2, b: Vector2, ring: PackedVector2Array) -> Vector2:
	if a.distance_to(b) < 0.01:
		return a
	var count := ring.size()
	for i in count:
		var hit = Geometry2D.segment_intersects_segment(a, b, ring[i], ring[(i + 1) % count])
		if hit != null:
			return hit
	return b


## Split whichever ring edge the attach point falls on, so the trunk joins at a T.
static func _split_ring_at(graph: StreetGraph, ring: PackedVector2Array, point: Vector2) -> bool:
	var best_key: StringName = &""
	var best_distance := 1.5
	for key in graph.edges.keys():
		var edge: Dictionary = graph.edges[key]
		var points: PackedVector2Array = edge["points"]
		if points.size() < 2:
			continue
		var closest := Geometry2D.get_closest_point_to_segment(point, points[0], points[points.size() - 1])
		var distance := point.distance_to(closest)
		if distance < best_distance:
			best_distance = distance
			best_key = key as StringName
	if best_key == &"":
		return false
	return graph.split_edge(best_key, point) != &""


# --- small helpers -------------------------------------------------------------------------


static func _dedupe(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in poly:
		if out.is_empty() or out[out.size() - 1].distance_to(point) > 0.01:
			out.append(point)
	if out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= 0.01:
		out.remove_at(out.size() - 1)
	return out


static func _inset_distance(poly: PackedVector2Array, params: Dictionary) -> float:
	var setbacks := _as_vector3(params["setbacks_m"])
	var requested := setbacks.x + float(params["lot_depth_m"])
	var try_inset := StreetGraph.inset_polygon(poly, requested)
	if try_inset.size() >= 3 and absf(Geom2D.signed_area(try_inset)) >= MIN_INSET_AREA_M2:
		return requested
	return minf(requested, _shallow_inset(params))


static func _shallow_inset(params: Dictionary) -> float:
	var widths: Dictionary = params["profile_half_widths"]
	var half := float(widths.get(StringName(str(params["local_profile"])), 6.0))
	return half + 4.0


static func _as_vector3(value: Variant) -> Vector3:
	if value is Vector3:
		return value
	if value is Array:
		var rows: Array = value
		if rows.size() >= 3:
			return Vector3(float(rows[0]), float(rows[1]), float(rows[2]))
	if value is PackedFloat32Array:
		var packed: PackedFloat32Array = value
		if packed.size() >= 3:
			return Vector3(packed[0], packed[1], packed[2])
	return Vector3(7.6, 1.5, 6.1)


static func _half_width_for(params: Dictionary, profile_id: StringName) -> float:
	var widths: Dictionary = params["profile_half_widths"]
	return float(widths.get(profile_id, 6.0))


static func _touches_entry(graph: StreetGraph, edge: Dictionary) -> bool:
	for endpoint in [edge["a"], edge["b"]]:
		if graph.nodes.has(endpoint) and graph.nodes[endpoint]["kind"] == &"entry":
			return true
	return false


static func _centroid(poly: PackedVector2Array) -> Vector2:
	if poly.size() < 3:
		return Vector2.ZERO
	var twice_area := 0.0
	var x := 0.0
	var y := 0.0
	var count := poly.size()
	for i in count:
		var a := poly[i]
		var b := poly[(i + 1) % count]
		var cross := a.x * b.y - b.x * a.y
		twice_area += cross
		x += (a.x + b.x) * cross
		y += (a.y + b.y) * cross
	if absf(twice_area) < 0.000001:
		return poly[0]
	return Vector2(x / (3.0 * twice_area), y / (3.0 * twice_area))


static func _bounds(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var rect := Rect2(poly[0], Vector2.ZERO)
	for i in range(1, poly.size()):
		rect = rect.expand(poly[i])
	return rect


static func clamp_to_inset(ctx: Dictionary, point: Vector2) -> Vector2:
	var inset: PackedVector2Array = ctx["inset"]
	if StreetGraph.point_inside(point, inset, 1.0):
		return point
	if Geom2D.point_in_polygon(point, inset):
		return point
	return StreetGraph.clamp_inside(inset, point, 2.0)


static func _clamp_inside_boundary(boundary: PackedVector2Array, point: Vector2, margin: float) -> Vector2:
	if StreetGraph.point_inside(point, boundary, margin):
		return point
	return StreetGraph.clamp_inside(boundary, point, margin)


static func _rectangle_ring(centre: Vector2, along: Vector2, half_along: float, half_across: float) -> PackedVector2Array:
	var across := Vector2(-along.y, along.x)
	var ring := PackedVector2Array()
	ring.append(centre + along * half_along + across * half_across)
	ring.append(centre - along * half_along + across * half_across)
	ring.append(centre - along * half_along - across * half_across)
	ring.append(centre + along * half_along - across * half_across)
	return Geom2D.to_ccw(ring)


## Prim's MST over `points`, in index order. Ties break on the lower index pair, so the tree is
## reproducible without a seed.
static func _prim_mst(points: Array[Vector2]) -> Array:
	var count := points.size()
	var out: Array = []
	if count < 2:
		return out
	var in_tree: Array[bool] = []
	in_tree.resize(count)
	in_tree[0] = true
	for step in range(1, count):
		var best := -1
		var best_from := 0
		var best_length := INF
		for i in count:
			if not in_tree[i]:
				continue
			for j in count:
				if in_tree[j]:
					continue
				var length := points[i].distance_to(points[j])
				if length < best_length - 0.0001:
					best_length = length
					best = j
					best_from = i
		if best < 0:
			break
		in_tree[best] = true
		out.append([best_from, best])
	return out


## The inside pieces of a polyline, cut exactly at the polygon boundary. A concave boundary can
## be entered and left more than once, so the result is a list of spans: concatenating them would
## draw a straight line across the outside, which is a road the player never built.
static func _clip_polyline_spans(
	points: PackedVector2Array,
	poly: PackedVector2Array
) -> Array[PackedVector2Array]:
	var spans: Array[PackedVector2Array] = []
	var sampled := Geom2D.resample_polyline(points, RoadDraftMath.DRAFT_SAMPLE_M, false)
	if sampled.size() < 2:
		return spans
	var current := PackedVector2Array()
	for i in range(0, sampled.size() - 1):
		var pieces := StreetGraph.clip_segment_to_polygon(sampled[i], sampled[i + 1], poly)
		if pieces.is_empty():
			if current.size() >= 2:
				spans.append(current)
			current = PackedVector2Array()
			continue
		for piece in pieces:
			var entry: Vector2 = piece[0]
			var exit: Vector2 = piece[1]
			if current.is_empty():
				current.append(entry)
			elif current[current.size() - 1].distance_to(entry) > 0.001:
				# The segment re-enters somewhere else: this is a new span.
				if current.size() >= 2:
					spans.append(current)
				current = PackedVector2Array([entry])
			current.append(exit)
	if current.size() >= 2:
		spans.append(current)
	var kept: Array[PackedVector2Array] = []
	for span in spans:
		if RoadDraftMath.polyline_length(span) >= StreetGraph.MIN_EDGE_LENGTH_M:
			kept.append(span)
	return kept


static func _short_label(label: String) -> String:
	var kind := label.get_slice(":", 2)
	return label if kind.is_empty() else kind
