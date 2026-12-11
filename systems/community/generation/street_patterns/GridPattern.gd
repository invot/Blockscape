class_name GridPattern
extends RefCounted
## Grid fill (DESIGN §6.2). Oriented streets: rows spaced `2 * lot_depth + row width` apart (a
## double-loaded block) and cross streets `block_length` apart. The frame auto-aligns to the
## longest boundary edge unless `params.grid_angle_deg` is set.
##
## Crossings become junctions in `StreetGraph.split_crossings()`, so a clipped line never ends in
## mid-air over another street.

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

	# Rows: streets parallel to `direction`, offset along `normal`.
	var offset := ceilf(v_range.x / row_spacing) * row_spacing
	while offset <= v_range.y:
		var a := direction * (u_range.x - 40.0) + normal * offset
		var b := direction * (u_range.y + 40.0) + normal * offset
		_add_line(graph, a, b, inset, "grid:r%d" % int(round(offset / row_spacing)), "r",
			profile_id, half_width)
		offset += row_spacing

	# Columns: streets parallel to `normal`, offset along `direction`.
	offset = ceilf(u_range.x / column_spacing) * column_spacing
	while offset <= u_range.y:
		var a := normal * (v_range.x - 40.0) + direction * offset
		var b := normal * (v_range.y + 40.0) + direction * offset
		_add_line(graph, a, b, inset, "grid:c%d" % int(round(offset / column_spacing)), "c",
			profile_id, half_width)
		offset += column_spacing


static func _add_line(
	graph: StreetGraph,
	a: Vector2,
	b: Vector2,
	inset: PackedVector2Array,
	prefix: String,
	suffix: String,
	profile_id: StringName,
	half_width: float
) -> void:
	var index := 0
	for piece in StreetGraph.clip_segment_to_polygon(a, b, inset):
		if RoadDraftMath.polyline_length(piece) < StreetSynth.MIN_PATTERN_EDGE_M:
			continue
		graph.connect_points("%s:%s%d" % [prefix, suffix, index], piece[0], piece[piece.size() - 1],
			&"local", profile_id, half_width)
		index += 1


static func _range(poly: PackedVector2Array, axis: Vector2) -> Vector2:
	var low := INF
	var high := -INF
	for point in poly:
		var projected := point.dot(axis)
		low = minf(low, projected)
		high = maxf(high, projected)
	return Vector2(low, high)
