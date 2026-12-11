class_name AngleGuard
extends RefCounted
## The 45 degree junction envelope for planner street edits (DESIGN.md §6.2, §9 Gate 3;
## skills/03 §5). Angles are measured between vectors that point *away* from the node, so a
## straight continuation is 180 degrees, a right angle 90 and a doubling back 0.
##
## `project()` is the release snap: it returns the nearest position to `proposed` at which every
## incident pair is at least 45 degrees, searching outward on rings and bisecting into the first
## valid sample. `project_direction()` does the same for a drawn street's heading. Both are pure
## statics over plain Vector2 data, so a drag can call them every frame.
##
## The class minimum radius helpers are the other half of Gate 3: a curved edge is one
## `RoadNetwork` segment, so its bulge must fit both the 0.6 x chord rule and the centreline
## radius its class requires (local 25 m, collector 60 m).

const MIN_JOIN_DEG := 45.0
const ANGLE_EPSILON_DEG := 0.01
const MIN_EDGE_M := 2.0
const DEGENERATE_M := 0.001
const MAX_BULGE_RATIO := 0.6
## Bulge measures the control-point offset; a cubic with both controls offset by `b` peaks at
## 0.75 * b from the chord (RoadDraftMath.SAGITTA_TO_BULGE).
const SAGITTA_PER_BULGE := 0.75
## Search rings, metres. The first ring that holds a valid sample wins, then bisect.
const RING_RADII: Array[float] = [0.5, 1.0, 2.0, 4.0, 8.0, 16.0, 32.0, 64.0, 128.0]
const RING_STEPS := 24
const BISECT_STEPS := 12
const DIRECTION_STEP_DEG := 5.0


## Smallest pairwise angle between the departures from `pos` to `neighbours`, in degrees.
## Fewer than two usable neighbours means nothing can be acute: 180.
static func incident_angle(pos: Vector2, neighbours: Array) -> float:
	var directions := departures(pos, neighbours)
	if directions.size() < 2:
		return 180.0
	var worst := 180.0
	for i in directions.size():
		for j in range(i + 1, directions.size()):
			var angle := rad_to_deg(acos(clampf(directions[i].dot(directions[j]), -1.0, 1.0)))
			if angle < worst:
				worst = angle
	return worst


## Unit departure directions from `pos`. Neighbours closer than a millimetre are skipped.
static func departures(pos: Vector2, neighbours: Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for raw in neighbours:
		if not (raw is Vector2):
			continue
		var offset: Vector2 = raw
		offset = offset - pos
		if offset.length() < DEGENERATE_M:
			continue
		out.append(offset.normalized())
	return out


## True when every pair is at least `limit_deg` apart and no incident edge is shorter than
## `MIN_EDGE_M` (a shorter one cannot be a road segment at all).
static func is_valid(pos: Vector2, neighbours: Array, limit_deg: float = MIN_JOIN_DEG) -> bool:
	for raw in neighbours:
		if not (raw is Vector2):
			continue
		var neighbour: Vector2 = raw
		if neighbour.distance_to(pos) < MIN_EDGE_M:
			return false
	return incident_angle(pos, neighbours) >= limit_deg - ANGLE_EPSILON_DEG


## `{pos, clamped}`. The nearest position to `proposed` that satisfies every incident pair,
## or `proposed` itself when it already does. Never returns an invalid position when one can
## be found; falls back to the node's current position.
static func project(
	node_pos: Vector2, neighbours: Array, proposed: Vector2, limit_deg: float = MIN_JOIN_DEG
) -> Dictionary:
	if neighbours.is_empty():
		return {"pos": proposed, "clamped": false}
	if is_valid(proposed, neighbours, limit_deg):
		return {"pos": proposed, "clamped": false}
	var best := Vector2.INF
	var best_distance := INF
	if is_valid(node_pos, neighbours, limit_deg):
		best = _bisect(proposed, node_pos, neighbours, limit_deg)
		best_distance = proposed.distance_to(best)
	for radius in RING_RADII:
		if radius >= best_distance:
			break
		for step in RING_STEPS:
			var angle := TAU * float(step) / float(RING_STEPS)
			var candidate := proposed + Vector2(cos(angle), sin(angle)) * radius
			if not is_valid(candidate, neighbours, limit_deg):
				continue
			if best == Vector2.INF or radius < best_distance:
				best = candidate
				best_distance = radius
	if best == Vector2.INF:
		return {"pos": node_pos, "clamped": true}
	if best_distance > DEGENERATE_M:
		best = _bisect(proposed, best, neighbours, limit_deg)
	return {"pos": best, "clamped": true}


## `{dir, clamped}` for a drawn street: the heading nearest `proposed_dir` that keeps every
## incident pair at or above `limit_deg`. Scans 5 degree steps outward, alternating sides, so
## the result is deterministic and never jumps past the 180 degree reversal.
static func project_direction(
	incident_dirs: Array, proposed_dir: Vector2, limit_deg: float = MIN_JOIN_DEG
) -> Dictionary:
	if proposed_dir.length_squared() < DEGENERATE_M * DEGENERATE_M:
		return {"dir": Vector2.ZERO, "clamped": true}
	var base := proposed_dir.angle()
	var steps := int(round(180.0 / DIRECTION_STEP_DEG))
	for k in steps + 1:
		var sweep := float(k) * deg_to_rad(DIRECTION_STEP_DEG)
		var signs: Array[float] = [1.0, -1.0]
		if k == 0:
			signs = [1.0]
		for sign in signs:
			var candidate := Vector2.from_angle(base + sweep * sign)
			if direction_ok(incident_dirs, candidate, limit_deg):
				return {"dir": candidate, "clamped": k != 0}
	return {"dir": Vector2.ZERO, "clamped": true}


## True when `direction` keeps at least `limit_deg` from every incident departure.
static func direction_ok(
	incident_dirs: Array, direction: Vector2, limit_deg: float = MIN_JOIN_DEG
) -> bool:
	if direction.length_squared() < DEGENERATE_M * DEGENERATE_M:
		return false
	var heading := direction.normalized()
	for raw in incident_dirs:
		if not (raw is Vector2):
			continue
		var other: Vector2 = raw
		if other.length_squared() < DEGENERATE_M * DEGENERATE_M:
			continue
		var angle := rad_to_deg(acos(clampf(other.normalized().dot(heading), -1.0, 1.0)))
		if angle < limit_deg - ANGLE_EPSILON_DEG:
			return false
	return true


## Radius of the circular arc through a chord of `chord` metres whose sagitta matches `bulge`.
## INF for a straight edge (no curvature to measure).
static func radius_for_bulge(chord: float, bulge: float) -> float:
	var sagitta := SAGITTA_PER_BULGE * absf(bulge)
	if chord <= DEGENERATE_M or sagitta < 0.0001:
		return INF
	return (chord * chord / 4.0 + sagitta * sagitta) / (2.0 * sagitta)


## Largest bulge magnitude that keeps the class radius and the 0.6 x chord cap. A chord longer
## than twice the radius cannot meet the class minimum at all; the 0.6 x chord cap is returned
## and `meets_class_radius()` reports the miss.
static func max_bulge_for_radius(chord: float, radius: float) -> float:
	if chord <= DEGENERATE_M:
		return 0.0
	var cap := chord * MAX_BULGE_RATIO
	if radius <= 0.0 or not is_finite(radius):
		return cap
	var half := chord * 0.5
	if half >= radius:
		return cap
	var sagitta := radius - sqrt(radius * radius - half * half)
	return minf(cap, sagitta / SAGITTA_PER_BULGE)


## True when a curve of this bulge is at or above the class's centreline radius.
static func meets_class_radius(chord: float, bulge: float, radius: float) -> bool:
	if radius <= 0.0 or not is_finite(radius):
		return true
	if absf(bulge) < 0.01:
		return true
	return radius_for_bulge(chord, bulge) >= radius - 0.01


# --- internals -------------------------------------------------------------------------------


static func _bisect(
	from_invalid: Vector2, to_valid: Vector2, neighbours: Array, limit_deg: float
) -> Vector2:
	if is_valid(from_invalid, neighbours, limit_deg):
		return from_invalid
	var lo := 0.0
	var hi := 1.0
	for i in BISECT_STEPS:
		var mid := (lo + hi) * 0.5
		if is_valid(from_invalid.lerp(to_valid, mid), neighbours, limit_deg):
			hi = mid
		else:
			lo = mid
	return from_invalid.lerp(to_valid, hi)
