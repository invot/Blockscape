extends TerrainDrape
## Counts edges on which the pre-fix `_edge_points` would have recursed into itself.
var hits := 0
var example: Array = []
func _edge_points(p: Vector2, q: Vector2, heights: Dictionary, ring: PackedVector2Array, depth: int) -> void:
	var m := (p + q) * 0.5
	if m == p or m == q:
		hits += 1
		if example.is_empty(): example = [p, q]
	super(p, q, heights, ring, depth)
