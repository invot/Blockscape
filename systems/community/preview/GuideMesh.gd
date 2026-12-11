class_name GuideMesh
extends RefCounted
## CP5.2 - the dashed guide lines a drag draws in the world (DESIGN.md §2.6).
##
## Pure: `build()` turns `AlignmentGuides` guids into one line-array set for a single reused
## `ArrayMesh`. Two properties matter and both are tested:
##
## 1. **Footprint.** Every vertex comes from the guide's clipped plan-space segment, lifted to
##    the terrain. Nothing is scaled, so a guide spans the plan, never a multiple of it.
## 2. **Terrain occlusion.** A dash is sampled every `STEP_M` along its own length and lifted
##    `LIFT_M` above `height_at()` at each sample. A two-point chord would sink under a crest
##    between its ends; the sampled dash cannot (`naive_sag_m()` measures the difference).
##
## The dash rhythm is `DASH_M` on, `GAP_M` off, restarted per guide.

const DASH_M := 0.6
const GAP_M := 0.4
## Two metres keeps even a sharp crest within a few centimetres of the surface.
const STEP_M := 2.0
const LIFT_M := 0.14

const PARALLEL_COLOR := Color(0.80, 0.95, 1.0, 0.85)
const PERPENDICULAR_COLOR := Color(0.72, 0.88, 1.0, 0.85)
const EQUAL_SPACING_COLOR := Color(1.0, 0.86, 0.45, 0.85)


## `guides` is `AlignmentGuides.build()["guides"]`. Returns
## `{vertices: PackedVector3Array, colors: PackedColorArray}` for `PRIMITIVE_LINES`.
static func build(guides: Array, height_at: Callable) -> Dictionary:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for raw in guides:
		if not (raw is Dictionary):
			continue
		var guide: Dictionary = raw
		var a: Variant = guide.get("a", null)
		var b: Variant = guide.get("b", null)
		if not (a is Vector2) or not (b is Vector2):
			continue
		var start: Vector2 = a
		var end: Vector2 = b
		var span := start.distance_to(end)
		if span < 0.01:
			continue
		var color := _color_for(StringName(str(guide.get("kind", &""))))
		var direction := (end - start) / span
		var cursor := 0.0
		while cursor < span:
			var dash_start := cursor
			var dash_end := minf(cursor + DASH_M, span)
			_append_dash(vertices, colors, start + direction * dash_start, start + direction * dash_end, color, height_at)
			cursor += DASH_M + GAP_M
	return {"vertices": vertices, "colors": colors}


## How far below the terrain a straight two-point line (lifted only at its ends) would sit at
## its worst point. Positive means the naive line is buried; a sampled dash measures ~0.
static func naive_sag_m(a: Vector2, b: Vector2, height_at: Callable, samples: int = 32) -> float:
	var worst := 0.0
	for index in range(1, samples):
		var t := float(index) / float(samples)
		var point := a.lerp(b, t)
		var chord: float = lerpf(_height(a, height_at), _height(b, height_at), t) + LIFT_M
		worst = maxf(worst, _height(point, height_at) - chord)
	return worst


static func _append_dash(
	vertices: PackedVector3Array, colors: PackedColorArray, a: Vector2, b: Vector2,
	color: Color, height_at: Callable
) -> void:
	var span := a.distance_to(b)
	if span < 0.001:
		return
	var steps := maxi(int(ceil(span / STEP_M)), 1)
	var previous := a
	for index in steps:
		var t := float(index + 1) / float(steps)
		var next := a.lerp(b, t)
		vertices.append(_lift(previous, height_at))
		vertices.append(_lift(next, height_at))
		colors.append(color)
		colors.append(color)
		previous = next


static func _lift(point: Vector2, height_at: Callable) -> Vector3:
	return Vector3(point.x, _height(point, height_at) + LIFT_M, point.y)


static func _height(point: Vector2, height_at: Callable) -> float:
	if not height_at.is_valid():
		return 0.0
	return float(height_at.call(point.x, point.y))


static func _color_for(kind: StringName) -> Color:
	match kind:
		&"perpendicular":
			return PERPENDICULAR_COLOR
		&"equal_spacing":
			return EQUAL_SPACING_COLOR
	return PARALLEL_COLOR
