class_name GridPattern
extends RefCounted
## Grid fill (DESIGN §6.2). Oriented streets: rows spaced `2 * lot_depth + row width` apart (a
## double-loaded block) and cross streets `block_length` apart. The frame auto-aligns to the
## longest boundary edge unless `params.grid_angle_deg` is set.
##
## A row and a column that cross become one junction here, explicitly. `StreetGraph`'s
## `split_crossings()` tests edge bounds with `Rect2.intersects`, which is false for a perfectly
## horizontal or vertical edge (zero-height/zero-width bounds) — so two axis-aligned grid lines,
## the common case, used to cross without ever touching. Every preset fixture and every
## auto-aligned grid then relied on `connect_components` to bolt the pieces together, and on a
## deep-lot plan it could not (5 blocking `street_disconnected`, CP4.5 P0). The crossing pass
## below knows the two edges by key and splits both at the exact intersection.

static func build(graph: StreetGraph, ctx: Dictionary, params: Dictionary) -> void:
	var inset: PackedVector2Array = ctx["inset"]
	if inset.size() < 3:
		return
	var angle_deg := float(ctx["frame_deg"])
	var direction := Vector2.from_angle(deg_to_rad(angle_deg))
	var normal := Vector2(-direction.y, direction.x)
	var row_spacing := 2.0 * float(params["lot_depth_m"]) + 2.0 * float(ctx["local_half_width"])
	var column_spacing := maxf(20.0, float(params["block_length_m"]))
	if row_spacing < 20.0:
		row_spacing = 20.0

	var u_range := _range(inset, direction)
	var v_range := _range(inset, normal)
	var half_width := float(ctx["local_half_width"])
	var profile_id: StringName = params["local_profile"]
	var rows: Array[Dictionary] = []
	var columns: Array[Dictionary] = []

	# Rows: streets parallel to `direction`, offset along `normal`.
	var offset := ceilf(v_range.x / row_spacing) * row_spacing
	while offset <= v_range.y:
		var a := direction * (u_range.x - 40.0) + normal * offset
		var b := direction * (u_range.y + 40.0) + normal * offset
		_add_line(graph, ctx, a, b, inset, "grid:r%d" % int(round(offset / row_spacing)), "r",
			profile_id, half_width, rows)
		offset += row_spacing

	# Columns: streets parallel to `normal`, offset along `direction`.
	offset = ceilf(u_range.x / column_spacing) * column_spacing
	while offset <= u_range.y:
		var a := normal * (v_range.x - 40.0) + direction * offset
		var b := normal * (v_range.y + 40.0) + direction * offset
		_add_line(graph, ctx, a, b, inset, "grid:c%d" % int(round(offset / column_spacing)), "c",
			profile_id, half_width, columns)
		offset += column_spacing

	_split_crossings(graph, rows, columns)


## A line that would run along an adopted road (CP4.2) is skipped instead of being laid on top
## of it: the road stays a single street, and the remaining lines still cross it at junctions.
## Each surviving piece is appended to `pieces` for the crossing pass.
static func _add_line(
	graph: StreetGraph,
	ctx: Dictionary,
	a: Vector2,
	b: Vector2,
	inset: PackedVector2Array,
	prefix: String,
	suffix: String,
	profile_id: StringName,
	half_width: float,
	pieces: Array[Dictionary]
) -> void:
	var index := 0
	for piece in StreetGraph.clip_segment_to_polygon(a, b, inset):
		if RoadDraftMath.polyline_length(piece) < StreetSynth.MIN_PATTERN_EDGE_M:
			continue
		if not StreetSynth.clear_of_existing(ctx, piece, half_width):
			continue
		var key := graph.connect_points(
			"%s:%s%d" % [prefix, suffix, index], piece[0], piece[piece.size() - 1],
			&"local", profile_id, half_width
		)
		index += 1
		if key == &"":
			continue
		pieces.append({
			"a": piece[0],
			"b": piece[piece.size() - 1],
			"keys": [key] as Array[StringName],
		})


## One junction per row x column crossing, split into both edges. Crossings are processed in
## column order per row and row order per column, so a line crossed several times keeps one
## remainder key per piece and stays deterministic.
static func _split_crossings(
	graph: StreetGraph,
	rows: Array[Dictionary],
	columns: Array[Dictionary]
) -> void:
	if rows.is_empty() or columns.is_empty():
		return
	for row in rows:
		for column in columns:
			var hit = Geometry2D.segment_intersects_segment(
				row["a"], row["b"], column["a"], column["b"]
			)
			if hit == null:
				continue
			var point: Vector2 = hit
			_split_line_at(graph, row, point)
			_split_line_at(graph, column, point)


## Split the piece of `line` that actually contains `point`, and remember the remainder so the
## next crossing further along finds it. A no-op when no current piece contains the point
## (a crossing already used, or a clipped piece that ends before it).
static func _split_line_at(graph: StreetGraph, line: Dictionary, point: Vector2) -> void:
	var keys: Array = line["keys"]
	for key in keys:
		var edge_key: StringName = key
		if not graph.edges.has(edge_key):
			continue
		var points: PackedVector2Array = graph.edges[edge_key]["points"]
		if float(StreetGraph.project_on_polyline(point, points)["distance"]) > 0.05:
			continue
		var node_key := _split_edge_at(graph, edge_key, point)
		if node_key != &"":
			keys.append(StringName("%s:b" % edge_key))
		return


## Split `key` at `point`, reusing a node that is already there (so the other line's split
## meets this one) or creating a structural one. Mirrors `StreetGraph.split_edge()` without its
## 0.5 m "nearby node wins" shortcut, which is what leaves a spanning edge whole.
static func _split_edge_at(graph: StreetGraph, key: StringName, point: Vector2) -> StringName:
	var edge: Dictionary = graph.edges.get(key, {})
	if edge.is_empty():
		return &""
	var node_key: StringName = &""
	for raw_node in graph.nodes.keys():
		var existing: Dictionary = graph.nodes[raw_node]
		if (existing["pos"] as Vector2).distance_to(point) <= 0.05:
			node_key = raw_node as StringName
			break
	if node_key == &"":
		var base := StringName("n:%s:j" % key)
		node_key = base
		var index := 1
		while graph.nodes.has(node_key):
			node_key = StringName("%s:%d" % [base, index])
			index += 1
		graph.add_node(point, &"junction", node_key)
	var a_key: StringName = edge["a"]
	var b_key: StringName = edge["b"]
	if a_key == node_key or b_key == node_key:
		return node_key
	var parent := String(key)
	var edge_class: StringName = edge["class"]
	var profile_id: StringName = edge["profile_id"]
	var half_width := float(edge["half_width"])
	var source: StringName = edge["source"]
	var is_curve := bool(edge["is_curve"])
	var bulge := float(edge["bulge"])
	var segment_id: StringName = edge["existing_segment_id"]
	graph.edges.erase(key)
	graph.add_edge(key, a_key, node_key, edge_class, profile_id, half_width, source,
		is_curve, bulge, segment_id)
	graph.add_edge(StringName("%s:b" % parent), node_key, b_key, edge_class, profile_id,
		half_width, source, is_curve, bulge, segment_id)
	return node_key


static func _range(poly: PackedVector2Array, axis: Vector2) -> Vector2:
	var low := INF
	var high := -INF
	for point in poly:
		var projected := point.dot(axis)
		low = minf(low, projected)
		high = maxf(high, projected)
	return Vector2(low, high)
