class_name MassingGeom
extends RefCounted
## BC3.5 — plan-space geometry shared by the massing modules.
##
## Pure value maths only: no nodes, no draft, no treasury. The arc convention is
## WallSegment's, because a curve priced here must price the same everywhere:
## `bulge` is sagitta / chord, positive bulges to the LEFT of a -> b, and the
## analytic arc length is authoritative (never the tessellated chord).
##
## Plan space is Vector2(x, z) in metres. A split level is an integer number of
## 0.2 m steps from its story base, so a 0.2 m transition is exact and never a
## float drift. Access sides follow the facade run convention:
##   0 south (+z outward), 1 east (+x), 2 north (-z), 3 west (-x).

const EPSILON := 0.0001
const MIN_CHORD := 0.25
const MAX_BULGE := 0.49
const MAX_CHORD := 400.0
const LEVEL_STEP := 0.2
const LEVEL_MIN_STEPS := -5
const LEVEL_MAX_STEPS := 20
const SNAP := 0.25
const BULGE_SNAP := 0.05

const SIDE_SOUTH := 0
const SIDE_EAST := 1
const SIDE_NORTH := 2
const SIDE_WEST := 3
const SIDES: Array[int] = [SIDE_SOUTH, SIDE_EAST, SIDE_NORTH, SIDE_WEST]
const SIDE_NAMES: Array[StringName] = [&"south", &"east", &"north", &"west"]


# --- points and rects --------------------------------------------------------


static func snap_point(point: Vector2, step: float = SNAP) -> Vector2:
	if not point.is_finite():
		return Vector2.ZERO
	if step <= 0.0:
		return point
	return point.snapped(Vector2(step, step))


static func usable_point(point: Vector2) -> bool:
	return point.is_finite()


static func rect_polygon(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])


## One rect side with its outward plan normal and its two endpoints.
static func rect_side(rect: Rect2, side: int) -> Dictionary:
	match side:
		SIDE_EAST:
			return {
				"side": SIDE_EAST, "name": SIDE_NAMES[SIDE_EAST],
				"a": Vector2(rect.end.x, rect.position.y),
				"b": Vector2(rect.end.x, rect.end.y),
				"outward": Vector2.RIGHT,
			}
		SIDE_NORTH:
			return {
				"side": SIDE_NORTH, "name": SIDE_NAMES[SIDE_NORTH],
				"a": Vector2(rect.end.x, rect.position.y),
				"b": rect.position,
				"outward": Vector2.UP,
			}
		SIDE_WEST:
			return {
				"side": SIDE_WEST, "name": SIDE_NAMES[SIDE_WEST],
				"a": rect.position,
				"b": Vector2(rect.position.x, rect.end.y),
				"outward": Vector2.LEFT,
			}
		_:
			return {
				"side": SIDE_SOUTH, "name": SIDE_NAMES[SIDE_SOUTH],
				"a": Vector2(rect.position.x, rect.end.y),
				"b": rect.end,
				"outward": Vector2.DOWN,
			}


static func rect_sides(rect: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for side in SIDES:
		out.append(rect_side(rect, side))
	return out


static func side_point(rect: Rect2, side: int, t: float) -> Vector2:
	var row := rect_side(rect, side)
	var a: Vector2 = row["a"]
	var b: Vector2 = row["b"]
	return a.lerp(b, clampf(t, 0.0, 1.0))


static func side_name(side: int) -> StringName:
	return SIDE_NAMES[clampi(side, 0, SIDES.size() - 1)]


static func side_index(value: Variant) -> int:
	if value is int:
		return clampi(int(value), 0, SIDES.size() - 1)
	if value is float and is_finite(float(value)):
		# JSON returns every number as a float; a stored side must survive it.
		return clampi(roundi(float(value)), 0, SIDES.size() - 1)
	var name := StringName(str(value))
	var index := SIDE_NAMES.find(name)
	return index if index >= 0 else SIDE_SOUTH


static func outward(side: int) -> Vector2:
	var row := rect_side(Rect2(), side)
	return row["outward"]


# --- levels ------------------------------------------------------------------


## Nearest step count for an offset in metres. A 0.1 m offset snaps to 0.2 m,
## because a split level is built in whole steps, never a free float.
static func level_steps(offset: float, clamp_steps: bool = true) -> int:
	if not is_finite(offset):
		return 0
	# The epsilon keeps 0.3 m from rounding down to 1.4999 steps.
	var steps := roundi(offset / LEVEL_STEP + 0.00001)
	if clamp_steps:
		steps = clampi(steps, LEVEL_MIN_STEPS, LEVEL_MAX_STEPS)
	return steps


static func level_offset(steps: int) -> float:
	return float(steps) * LEVEL_STEP


# --- arcs --------------------------------------------------------------------


## Circle through both ends with the given sagitta/chord ratio. A zero bulge (or
## a degenerate chord) answers with `arc = false` and a straight length, so every
## caller can use one branch-free length and point.
static func arc_frame(a: Vector2, b: Vector2, bulge: float) -> Dictionary:
	var chord := a.distance_to(b)
	var amount := absf(bulge) if is_finite(bulge) else 0.0
	if not (a.is_finite() and b.is_finite()) or chord <= EPSILON or amount <= EPSILON:
		return {
			"arc": false, "chord": chord if chord > 0.0 else 0.0, "bulge": 0.0,
			"radius": 0.0, "sweep": 0.0, "centre": (a + b) * 0.5,
			"start_angle": 0.0, "sign": 0.0, "length": chord, "sagitta": 0.0,
		}
	var radius := chord * (1.0 + 4.0 * amount * amount) / (8.0 * amount)
	if radius <= EPSILON:
		return {
			"arc": false, "chord": chord, "bulge": 0.0,
			"radius": 0.0, "sweep": 0.0, "centre": (a + b) * 0.5,
			"start_angle": 0.0, "sign": 0.0, "length": chord, "sagitta": 0.0,
		}
	var sweep := 2.0 * asin(clampf(chord / (2.0 * radius), 0.0, 1.0))
	var direction := (b - a) / chord
	var left := Vector2(-direction.y, direction.x)
	var towards_apex := left if bulge > 0.0 else -left
	var sagitta := amount * chord
	var centre := (a + b) * 0.5 - towards_apex * (radius - sagitta)
	return {
		"arc": true,
		"chord": chord,
		"bulge": bulge,
		"radius": radius,
		"sweep": sweep,
		# A left bulge (positive) sweeps clockwise in plan space.
		"sign": -signf(bulge),
		"centre": centre,
		"start_angle": (a - centre).angle(),
		"length": radius * sweep,
		"sagitta": sagitta,
	}


static func point_at(a: Vector2, b: Vector2, bulge: float, t: float) -> Vector2:
	var clamped := clampf(t, 0.0, 1.0)
	var frame := arc_frame(a, b, bulge)
	if not bool(frame["arc"]):
		return a.lerp(b, clamped)
	var radius := float(frame["radius"])
	var angle := float(frame["start_angle"]) + float(frame["sign"]) * float(frame["sweep"]) * clamped
	var centre: Vector2 = frame["centre"]
	return centre + Vector2(cos(angle), sin(angle)) * radius


static func arc_length(a: Vector2, b: Vector2, bulge: float) -> float:
	return float(arc_frame(a, b, bulge)["length"])


## The apex of the arc: the point half way along it, which is where the bulge
## handle lives.
static func midpoint(a: Vector2, b: Vector2, bulge: float) -> Vector2:
	return point_at(a, b, bulge, 0.5)


## Signed distance from the chord's midpoint to the arc apex, along the chord's
## left normal. Positive means the apex is left of a -> b.
static func sagitta(a: Vector2, b: Vector2, bulge: float) -> float:
	var chord := a.distance_to(b)
	if chord <= EPSILON or absf(bulge) <= EPSILON:
		return 0.0
	var apex := midpoint(a, b, bulge)
	var direction := (b - a) / chord
	var left := Vector2(-direction.y, direction.x)
	return (apex - (a + b) * 0.5).dot(left)


## The bulge that puts the apex nearest `point`. Positive when the point is left
## of a -> b. Unclamped: the caller clamps to MAX_BULGE and says so in an issue.
static func bulge_from_point(a: Vector2, b: Vector2, point: Vector2) -> float:
	var chord := a.distance_to(b)
	if chord <= EPSILON or not point.is_finite():
		return 0.0
	var direction := (b - a) / chord
	var left := Vector2(-direction.y, direction.x)
	var offset := (point - (a + b) * 0.5).dot(left)
	return offset / chord


static func polyline(a: Vector2, b: Vector2, bulge: float, segments: int = 16) -> PackedVector2Array:
	var out := PackedVector2Array()
	var frame := arc_frame(a, b, bulge)
	if not bool(frame["arc"]):
		out.append(a)
		out.append(b)
		return out
	var count := clampi(segments, 2, 128)
	for index in count + 1:
		out.append(point_at(a, b, bulge, float(index) / float(count)))
	return out
