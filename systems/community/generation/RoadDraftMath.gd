class_name RoadDraftMath
extends RefCounted
## Plan-space copy of `RoadNetwork._build_draft` (systems/roads, lane R).
##
## CP1.3 may not import `systems/roads`, but every generated street edge has to be the same
## geometry the road lane will build when the planner commits. This file is that formula in
## (x, z), copied term for term: cubic Bezier with both control points offset by `bulge` from
## the chord at 1/3 and 2/3, |bulge| <= 0.6 * chord, one sample every 2 m, at least 4 steps.
## CP2.3 adds a parity test against `RoadNetwork.sample_draft_2d`; until then this file is the
## only authority in lane P.
##
## Pure statics. No scene, service or autoload access.

const MAX_CURVE_BULGE_RATIO := 0.6
const DRAFT_SAMPLE_M := 2.0
const MIN_DRAFT_STEPS := 4
const MIN_CHORD_M := 0.001
## A cubic with both controls offset by `b` peaks at 0.75 * b from the chord's midpoint, so a
## requested sagitta needs b = sagitta / 0.75. Used to fit bulges from sampled polylines.
const SAGITTA_TO_BULGE := 4.0 / 3.0


## Same clamp as the road lane: the bulge never exceeds 60 % of the chord.
static func clamp_bulge(a: Vector2, b: Vector2, bulge: float) -> float:
	var length := a.distance_to(b)
	return clampf(bulge, -length * MAX_CURVE_BULGE_RATIO, length * MAX_CURVE_BULGE_RATIO)


## `_build_draft` in 2D. Straight returns exactly two points, like the road lane.
static func sample_draft_2d(a: Vector2, b: Vector2, is_curve: bool, bulge: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not is_curve:
		out.append(a)
		out.append(b)
		return out
	var chord := b - a
	var length := chord.length()
	if length < MIN_CHORD_M:
		out.append(a)
		out.append(b)
		return out
	var direction := chord / length
	var normal := Vector2(-direction.y, direction.x)
	var clamped := clamp_bulge(a, b, bulge)
	var control_a := a + chord / 3.0 + normal * clamped
	var control_b := a + chord * (2.0 / 3.0) + normal * clamped
	var steps := maxi(MIN_DRAFT_STEPS, int(ceil(length / DRAFT_SAMPLE_M)))
	for i in steps + 1:
		out.append(_cubic(a, control_a, control_b, b, float(i) / float(steps)))
	return out


static func _cubic(a: Vector2, b: Vector2, c: Vector2, d: Vector2, t: float) -> Vector2:
	var inverse := 1.0 - t
	return (
		a * (inverse * inverse * inverse)
		+ b * (3.0 * inverse * inverse * t)
		+ c * (3.0 * inverse * t * t)
		+ d * (t * t * t)
	)


## Offset of the curve's midpoint from the chord's midpoint, in metres, signed on the left
## normal of a -> b. Negative means the curve bends right.
static func midpoint_offset(a: Vector2, b: Vector2, bulge: float) -> float:
	return 0.75 * clamp_bulge(a, b, bulge)


## Bulge that puts the cubic's midpoint `sagitta` metres from the chord (signed).
static func bulge_for_sagitta(sagitta: float, chord_length: float) -> float:
	return clampf(sagitta * SAGITTA_TO_BULGE, -chord_length * MAX_CURVE_BULGE_RATIO, chord_length * MAX_CURVE_BULGE_RATIO)


## Fit one bulge to a sampled polyline: the largest signed deviation from the a -> b chord.
static func fit_bulge(points: PackedVector2Array) -> float:
	var count := points.size()
	if count < 3:
		return 0.0
	var a := points[0]
	var b := points[count - 1]
	var chord := b - a
	var chord_length := chord.length()
	if chord_length < MIN_CHORD_M:
		return 0.0
	var direction := chord / chord_length
	var normal := Vector2(-direction.y, direction.x)
	var worst := 0.0
	for i in range(1, count - 1):
		var offset := (points[i] - a).dot(normal)
		if absf(offset) > absf(worst):
			worst = offset
	return bulge_for_sagitta(worst, chord_length)


## Length of a sampled polyline in metres.
static func polyline_length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	return total


## True when every consecutive pair is at most `step` apart, i.e. the samples obey the schema's
## "<= 2 m apart" rule once deduplicated.
static func samples_within(points: PackedVector2Array, step: float) -> bool:
	for i in range(1, points.size()):
		if points[i - 1].distance_to(points[i]) > step + 0.001:
			return false
	return true
