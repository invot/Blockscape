class_name MixedPattern
extends RefCounted
## Mixed fill (DESIGN §6.2): a grid core with curving rings near the edge. Runs the curving pass
## first, then grids the innermost ring at a shorter block length, so the outer band keeps the
## boundary's shape while the centre stays walkable and cheap to tile.

const INNER_MIN_AREA_M2 := 2000.0
const BLOCK_SHORTEN := 0.6


static func build(graph: StreetGraph, ctx: Dictionary, params: Dictionary) -> void:
	var curving_params: Dictionary = params.duplicate(true)
	CurvingPattern.build(graph, ctx, curving_params)

	var inner: PackedVector2Array = ctx["inset"]
	var rings: Array = ctx.get("curving_rings", [])
	if not rings.is_empty():
		var candidate: PackedVector2Array = rings[rings.size() - 1]
		if candidate.size() >= 3 and absf(Geom2D.signed_area(candidate)) >= INNER_MIN_AREA_M2:
			inner = candidate
	if inner.size() < 3:
		return

	var grid_ctx: Dictionary = ctx.duplicate()
	grid_ctx["inset"] = inner
	grid_ctx.erase("grid")
	grid_ctx.erase("curving_rings")
	var grid_params: Dictionary = params.duplicate(true)
	grid_params["block_length_m"] = maxf(60.0, float(params["block_length_m"]) * BLOCK_SHORTEN)
	GridPattern.build(graph, grid_ctx, grid_params)
