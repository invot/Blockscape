class_name LotBrush
extends RefCounted
## CP3.3 - the lot brush's pure geometry (DESIGN.md §6.4 steps 4-6, §6.6).
##
## Hovering a frontage gives a ghost lot of the brush width centred on the cursor,
## snapped to 0.5 m, with the neighbours' re-flow already computed. The ghost's lots
## come from the same replay the commit will use (`LotTiler.tile` with the plan's
## stored records plus this one), so the preview cannot promise geometry the commit
## does not produce. All functions are static and pure.

const SNAP_M := 0.5
const DEFAULT_WIDTH_M := 20.0
const MAX_WIDTH_FACTOR := 2.0
const SAMPLE_STEP_M := 0.5
## Frontage kinds a lot may face (mirrors LotTiler's buildable stretches).
const BUILDABLE_KINDS: Array[StringName] = [&"street", &"alley", &"boundary"]


## Brush width on the 0.5 m grid, never under `min_width` and never past the block's
## usable frontage.
static func clamp_width(width: float, min_width: float, max_width: float) -> float:
	if not is_finite(width):
		return clampf(min_width, min_width, max_width)
	var snapped := snappedf(width, SNAP_M)
	return clampf(snapped, min_width, maxf(min_width, max_width))


## `[` and `]` change the width by one snap step.
static func step_width(width: float, direction: int, min_width: float, max_width: float) -> float:
	return clamp_width(width + float(direction) * SNAP_M, min_width, max_width)


static func max_width_for(block: Dictionary, params: Dictionary) -> float:
	var loop := LotTiler.loop_for(block, params)
	var resolved := LotTiler.resolve_params(params)
	return minf(float(loop.get("length", resolved.lot_width_m)) * 0.9, resolved.lot_width_m * MAX_WIDTH_FACTOR)


## Arc length of the perimeter point nearest `point`, on the 0.5 m grid.
static func nearest_s(block: Dictionary, point: Vector2) -> float:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var length := float(loop.get("length", 0.0))
	if length <= 0.0001:
		return 0.0
	var best_distance := INF
	var best_s := 0.0
	var samples := maxi(2, int(ceil(length / SAMPLE_STEP_M)))
	for i in samples:
		var s := length * float(i) / float(samples)
		var distance := FrontageLoop.point_at(loop, s).distance_to(point)
		if distance < best_distance:
			best_distance = distance
			best_s = s
	return snappedf(best_s, SNAP_M)


static func frontage_kind(block: Dictionary, s: float) -> StringName:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stretch := FrontageLoop.stretch_at(loop, s)
	return StringName(stretch.get("kind", FrontageLoop.KIND_GAP))


## The ghost lot at `cursor_xz`.
## -> {ok, reason, s_center, width, record, lots, placed, polygon, neighbours, coverage}
static func ghost(
	block: Dictionary,
	overrides: Array,
	cursor_xz: Vector2,
	width: float
) -> Dictionary:
	var params := _params(block)
	var resolved := LotTiler.resolve_params(params)
	var max_width := max_width_for(block, params)
	var candidate := clamp_width(width, resolved.min_width_m, max_width)
	var s_center := nearest_s(block, cursor_xz)
	if not BUILDABLE_KINDS.has(frontage_kind(block, s_center)):
		return _refused("no_frontage", s_center, candidate)
	var preview := LotReflow.place_lot_preview(block, overrides, s_center, candidate)
	var placed: Dictionary = preview.get("placed", {})
	var polygon := FrontageLoop.polygon_of(placed.get("polygon", PackedVector2Array()))
	if not bool(preview.get("ok", false)):
		var reason := String(preview.get("reason", "no_room"))
		var refused := _refused(reason, s_center, candidate)
		refused["record"] = preview.get("record", {})
		refused["lots"] = preview.get("lots", [])
		return refused
	return {
		"ok": true,
		"reason": "",
		"s_center": s_center,
		"width": candidate,
		"record": preview["record"],
		"lots": preview.get("lots", []),
		"placed": placed,
		"polygon": polygon,
		"neighbours": neighbours(block, preview.get("lots", []), placed),
		"coverage": preview.get("coverage", {}),
	}


## Lots that share a lot line with the placed one: their widths are what re-flowed.
static func neighbours(block: Dictionary, lots: Array, placed: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if placed.is_empty():
		return out
	var block_key := StringName(placed.get("block_key", block.get("key", &"")))
	var s0 := float(placed.get("s0", 0.0))
	var s1 := float(placed.get("s1", 0.0))
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		if StringName(lot.get("block_key", &"")) != block_key:
			continue
		if StringName(lot.get("kind", &"lot")) != &"lot":
			continue
		var other_s0 := float(lot.get("s0", 0.0))
		var other_s1 := float(lot.get("s1", 0.0))
		var touches := absf(other_s1 - s0) <= 0.5 or absf(other_s0 - s1) <= 0.5
		if not touches:
			continue
		out.append({
			"key": StringName(lot.get("key", &"")),
			"width_m": float(lot.get("frontage_m", 0.0)),
			"width_a": float(lot.get("frontage_m", 0.0)),
			"text": "%.1f m" % float(lot.get("frontage_m", 0.0)),
		})
	return out


static func _refused(reason: String, s_center: float, width: float) -> Dictionary:
	return {
		"ok": false,
		"reason": reason,
		"s_center": s_center,
		"width": width,
		"record": {},
		"lots": [],
		"placed": {},
		"polygon": PackedVector2Array(),
		"neighbours": [],
		"coverage": {},
	}


static func _params(block: Dictionary) -> Dictionary:
	var raw: Variant = block.get("params", {})
	return raw if raw is Dictionary else {}
