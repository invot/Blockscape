class_name CurvingPattern
extends RefCounted
## Curving fill (DESIGN §6.2). Inward offsets of the boundary at block-depth spacing become loop
## streets, joined by connectors every `block_length`, then warped by `curviness` with an RNG
## seeded from `[seed, pattern]` so **Vary** is the only thing that changes the shape.
##
## The rings are published on `ctx["curving_rings"]`; `MixedPattern` reuses the innermost one.

const MAX_RINGS := 5
const MIN_RING_AREA_M2 := 2000.0
const WARP_M := 6.0


static func build(graph: StreetGraph, ctx: Dictionary, params: Dictionary) -> void:
	var boundary: PackedVector2Array = ctx["boundary"]
	if boundary.size() < 3:
		return
	var start_distance := maxf(6.0, float(ctx["inset_distance"]))
	var spacing := clampf(
		2.0 * float(params["lot_depth_m"]) + 2.0 * float(ctx["local_half_width"]), 40.0, 80.0
	)
	var rings: Array[PackedVector2Array] = []
	var distance := start_distance
	while rings.size() < MAX_RINGS:
		var ring := StreetGraph.inset_polygon(boundary, distance)
		if ring.size() < 3 or absf(Geom2D.signed_area(ring)) < MIN_RING_AREA_M2:
			break
		rings.append(ring)
		distance += spacing
	if rings.is_empty():
		var fallback := StreetGraph.inset_polygon(boundary, maxf(8.0, start_distance * 0.4))
		if fallback.size() >= 3:
			rings.append(fallback)
	ctx["curving_rings"] = rings
	if rings.is_empty():
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = StreetGraph.stable_hash("curving:%d" % int(params["seed"]))
	var curviness := clampf(float(params["curviness"]), 0.0, 1.0)
	var half_width := float(ctx["local_half_width"])
	var profile_id: StringName = params["local_profile"]
	var sample_spacing := clampf(float(params["block_length_m"]) * 0.25, 12.0, 30.0)
	var ring_keys: Array = []

	for r in rings.size():
		var loop := Geom2D.resample_polyline(rings[r], sample_spacing, true)
		if loop.size() < 3:
			ring_keys.append([])
			continue
		var centre := _average(loop)
		var warped := PackedVector2Array()
		for point in loop:
			var outward := point - centre
			outward = outward.normalized() if outward.length_squared() > 0.01 else Vector2.ZERO
			var jitter := (rng.randf() * 2.0 - 1.0) * curviness * WARP_M
			var moved := point + outward * jitter
			if not Geom2D.point_in_polygon(moved, boundary):
				moved = StreetGraph.clamp_inside(boundary, moved, 1.0)
			warped.append(moved)
		ring_keys.append(graph.add_ring("curving:ring:%d" % r, warped, &"local", profile_id,
			half_width, &"bend"))

	var connector_step := maxi(1, int(round(float(params["block_length_m"]) / sample_spacing)))
	for r in range(0, ring_keys.size() - 1):
		var inner: Array = ring_keys[r]
		var outer: Array = ring_keys[r + 1]
		if inner.is_empty() or outer.is_empty():
			continue
		var index := 0
		for i in range(0, inner.size(), connector_step):
			var from_key: StringName = inner[i]
			var to_key := _nearest_key(graph, outer, graph.node_pos(from_key))
			if to_key == &"":
				continue
			if graph.add_edge(StringName("g:curving:link:%d:%d" % [r, index]), from_key, to_key,
				&"local", profile_id, half_width) != &"":
				index += 1


static func _nearest_key(graph: StreetGraph, keys: Array, point: Vector2) -> StringName:
	var best: StringName = &""
	var best_distance := INF
	for raw in keys:
		var key: StringName = raw as StringName
		if not graph.nodes.has(key):
			continue
		var distance := graph.node_pos(key).distance_to(point)
		if distance < best_distance:
			best_distance = distance
			best = key
	return best


static func _average(points: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for point in points:
		sum += point
	return sum / float(points.size())
