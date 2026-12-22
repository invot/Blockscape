extends TerrainDrape
## `_edge_points` exactly as it was before the fix (87e35f9).
func _edge_points(p: Vector2, q: Vector2, heights: Dictionary, ring: PackedVector2Array, depth: int) -> void:
	if depth > MAX_DEPTH:
		return
	var m := (p + q) * 0.5
	if not heights.has(m):
		return
	_edge_points(p, m, heights, ring, depth + 1)
	ring.append(m)
	_edge_points(m, q, heights, ring, depth + 1)
