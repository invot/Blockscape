class_name CommunityEdge
extends Resource
## One edge of a community boundary (DESIGN.md §5.1): a chord from `start` to `end`
## with an arc handle at `curve_t` and a signed `bulge_h` in metres.
##
## Positive `bulge_h` is outward — right of travel for a CCW polygon. |bulge_h| below
## 0.25 m is stored as exactly 0.0 (straight), so a near-straight handle can never leak
## a sub-decimetre arc into sampling, clamping or cost. `curve_t` is clamped to
## [0.15, 0.85], which keeps the apex away from both endpoints.
##
## The arc maths lives in CP1.2 (`systems/community/geometry/ArcEdgeMath.gd`); this
## Resource only stores and validates the handle. Plan polygons are CCW in (x, z).

const CURVE_T_MIN := 0.15
const CURVE_T_MAX := 0.85
## A bulge this shallow is indistinguishable from a straight edge at plan scale.
const STRAIGHT_SNAP_M := 0.25

@export var start: Vector2 = Vector2.ZERO
@export var end: Vector2 = Vector2.ZERO
@export_range(0.15, 0.85, 0.01) var curve_t: float = 0.5
## Signed apex offset from the chord, in metres. + is outward (right of travel, CCW).
@export var bulge_h: float = 0.0


## Clamp the handle into its legal domain. Call after any edit; the generator and the
## save path both rely on the stored value already being legal.
func sanitise() -> void:
	curve_t = clampf(_finite(curve_t, 0.5), CURVE_T_MIN, CURVE_T_MAX)
	var bulge := _finite(bulge_h, 0.0)
	bulge_h = 0.0 if absf(bulge) < STRAIGHT_SNAP_M else bulge


## Chord length in metres. Zero for a degenerate edge.
func get_length() -> float:
	return start.distance_to(end)


## Plain data only: no Resource reference ever reaches a snapshot or a save section.
func to_dict() -> Dictionary:
	return {
		"start": start,
		"end": end,
		"curve_t": curve_t,
		"bulge_h": bulge_h,
	}


## Tolerant of missing keys (older saves) and of extra keys (newer saves).
static func from_dict(d: Dictionary) -> CommunityEdge:
	var out := CommunityEdge.new()
	var start_value: Variant = d.get("start")
	if start_value is Vector2:
		out.start = start_value
	var end_value: Variant = d.get("end")
	if end_value is Vector2:
		out.end = end_value
	var curve_value: Variant = d.get("curve_t")
	if curve_value is float or curve_value is int:
		out.curve_t = float(curve_value)
	var bulge_value: Variant = d.get("bulge_h")
	if bulge_value is float or bulge_value is int:
		out.bulge_h = float(bulge_value)
	out.sanitise()
	return out


## An independent copy: a duplicated plan never aliases its source.
func duplicate_own() -> CommunityEdge:
	var copy := CommunityEdge.new()
	copy.start = start
	copy.end = end
	copy.curve_t = curve_t
	copy.bulge_h = bulge_h
	return copy


static func _finite(value: float, fallback: float) -> float:
	return value if is_finite(value) else fallback
