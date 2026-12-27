class_name RoadIntersectionBuilder
extends RefCounted
## Junction pavement, per skills/03-roads-geometry.md §4: one 2D rectangle per
## incident segment end, a disc at the node so the middle is never a hole, a union,
## then a grow/shrink pair as cheap fillets. Triangulation failure falls back to the
## disc and never fails a scene load.
##
## The sidewalk ring is a stroked outline of the pavement, clipped against every arm's
## carriageway (see _curb_ring). Both the curb distance and the apron reach are the *asphalt*
## width, not half the cross-section: taking half the cross-section put every curb two metres
## out, which is what laid sidewalk across arm mouths and left the notches in the probes.

const SLAB_SINK_M := 0.005
const FILLET_RADIUS_M := 6.0
## Curb return: the arc that joins two neighbouring curbs, between their crosswalks.
const CORNER_RADIUS_M := 3.0
const CORNER_STEP_DEG := 9.0
## Straight curb left between the end of a curb return and the apron edge, where the crosswalk is.
const CORNER_MARGIN_M := 0.1
## Outline points closer than this are one point.
const WELD_M := 0.01
## A curb face stands exactly on the carriageway edge; this keeps float noise from clipping it away.
const CLIP_SLACK_M := 0.002
## Longest apron reach: past this an acute fork would pave half the map between its arms.
const MAX_APRON_REACH_M := 26.0
const DISC_SEGMENTS := 32
const STRAIGHT_ANGLE_DEG := 170.0
## Two arms at least this far apart are one road passing through a junction, gently bent or not.
const THROUGH_ANGLE_DEG := 150.0
const SKIRT_DROP_M := RoadMeshBuilder.SKIRT_DROP_M
## How much steeper than the street the ring of a bent slab runs on beneath it.
const RING_FALL := 0.2
const TILE_M := 8.0
## The slab also clears the ground this far beyond its sidewalk: a street that climbs away from it
## clears the ground of its next samples, and would begin with a step.
const GROUND_AHEAD_M := 0.5
## A curved arm is followed in steps of BEND_STEP_M once it leaves its first tangent by this much.
const BEND_M := 0.05
const BEND_STEP_M := 1.0

const SURFACE_ASPHALT := "asphalt"
const SURFACE_SIDEWALK := "sidewalk"
const SURFACE_UPGRADE := "junction_upgrade"
## Colours of junction upgrade paint and signals (CR-212).
const UPGRADE_PAINT := Color(0.88, 0.88, 0.84, 1.0)
const UPGRADE_POLE := Color(0.16, 0.17, 0.19, 1.0)
const UPGRADE_RED := Color(0.88, 0.16, 0.13, 1.0)
const UPGRADE_AMBER := Color(0.94, 0.66, 0.14, 1.0)
const UPGRADE_GREEN := Color(0.16, 0.82, 0.34, 1.0)
## Roundabout painted central island: a grey kerb ring around a grass centre.
const UPGRADE_ISLAND := Color(0.35, 0.49, 0.27, 1.0)
const UPGRADE_ISLAND_KERB := Color(0.70, 0.68, 0.64, 1.0)


## A surfaced path (BM5.1) ends at the sidewalk. The street beside it needs no junction and
## keeps its curb.
static func _streets(incident: Array) -> Array:
	return incident.filter(func(raw: RoadSegment) -> bool:
		return raw == null or raw.profile == null or not raw.profile.is_surfaced())


## True when the segment ends would not butt cleanly: a real junction, a corner, a
## dead end, a profile change, or a bend worth filling.
static func needs_slab(node: RoadNode, incident: Array) -> bool:
	if node == null:
		return false
	incident = _streets(incident)
	var all_paths := not incident.is_empty()
	for raw in incident:
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null or not segment.profile.is_path():
			all_paths = false
			break
	if all_paths:
		# Pedestrian and bike ribbons carry their own paved surface; an asphalt slab under them
		# is wrong at any junction shape, not just at a dead end.
		return false
	if incident.size() == 1:
		return true
	if incident.size() != 2:
		return incident.size() >= 1
	var first: RoadSegment = incident[0]
	var second: RoadSegment = incident[1]
	if first == null or second == null or first.profile == null or second.profile == null:
		return true
	if first.start_node_id == first.end_node_id or second.start_node_id == second.end_node_id:
		return true
	if absf(first.profile.get_total_width() - second.profile.get_total_width()) > 0.01:
		return true
	# Compare tangents at the joint. Chords of two quarter-circles would
	# spuriously request a right-angle apron in a continuous ring.
	var angle := absf(rad_to_deg(_segment_ray(first, node).angle_to(_segment_ray(second, node))))
	return angle < STRAIGHT_ANGLE_DEG


## {"ok", "reason", "pavement": PackedVector2Array, "sidewalk_width", "max_width"}
static func plan(node: RoadNode, incident: Array) -> Dictionary:
	var fail := {"ok": false, "reason": "", "pavement": PackedVector2Array(), "sidewalk_width": 0.0, "max_width": 0.0}
	if node == null:
		fail["reason"] = "No junction node."
		return fail
	incident = _streets(incident)

	var max_width := 0.0
	var sidewalk := 0.0
	for raw in incident:
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null:
			continue
		max_width = maxf(max_width, segment.profile.get_total_width())
		sidewalk = maxf(sidewalk, segment.profile.get_sidewalk_width())
		# No elevation veto: `build()` raises the slab clear of the ground and hands the raise back
		# so RoadMeshBuilder lifts each arm's end onto it. A refusal here rejected joints the
		# builder reconciles -- a hilly arm lost its slab, curb ring and crosswalks for a step the
		# lift removes. skills/03 §4 predates the raise; the geometry, not a number, decides.
	if max_width < RoadProfile.MIN_TOTAL_WIDTH:
		fail["reason"] = "Junction has no road width."
		return fail

	var center := node.get_position_2d()
	# Reach every arm's apron out to where its curb meets its neighbour's, so the pavement has the
	# real corner between two roads rather than a disc notch. A disc-only apron leaves that corner
	# inside the disc, and a sidewalk band wrapped round it becomes the chevron at every mouth.
	var reach := apron_reach(node, incident)
	var parts: Array[PackedVector2Array] = []
	for raw in incident:
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null:
			continue
		# Never past the far end: a short arm's apron would poke out beyond the road it meets.
		var bend := _bend(segment, node)
		if bend.is_empty():
			parts.append(end_rect(segment, node.id, center, curb_half(segment.profile),
				minf(reach, segment.get_length()), 0.5))
		else:
			parts.append(_corridor(bend, curb_half(segment.profile), minf(reach, segment.get_length())))
	var disc_radius := maxf(middle_radius(node, incident), turnaround_curb(node, incident))
	if node.junction != null and bool(node.junction.get("roundabout", false)):
		disc_radius = maxf(disc_radius, float(node.junction.get("ring_radius_m", 9.0)) + max_width * 0.5)
	parts.append(disc_polygon(center, disc_radius, DISC_SEGMENTS))
	var union := union_of(parts)
	if union.size() < 3:
		fail["reason"] = "Junction union produced no pavement."
		fail["max_width"] = max_width
		fail["sidewalk_width"] = sidewalk
		return fail

	# Only enough grow/shrink to round residual spikes: a full FILLET_RADIUS_M closes the notch
	# where two arm ends meet, leaving a peninsula of asphalt sticking out into the gap between
	# their sidewalks (the ears the windowed probe showed at every mouth). The curb returns added
	# below do the visible corner rounding instead.
	var fillet := minf(0.75, max_width * 0.25)
	var smoothed := _close(union, fillet)
	if smoothed.size() >= 3 and Geom2D.is_simple(smoothed):
		union = smoothed
	var returns: Array = [union]
	returns.append_array(corner_returns(node, incident, reach))
	# The union repeats points a few microns apart, which reads as self-intersecting.
	var rounded := _dedupe(union_of(returns), WELD_M)
	if rounded.size() >= 3 and Geom2D.is_simple(rounded):
		union = rounded
	return {
		"ok": true,
		"reason": "",
		"pavement": Geom2D.to_ccw(union),
		"sidewalk_width": sidewalk,
		"max_width": max_width,
	}


## {"ok", "reason", "mesh": ArrayMesh, "pavement": PackedVector2Array, "fallback", "surface_y"}
##
## With `ground` (x, z) -> terrain height the slab is raised clear of the highest ground under
## its pavement and curb ring (see surface_height), and the ring's skirt reaches down to the
## lowest; `surface_y` reports the height used, so the arms can be lifted to meet it.
static func build(node: RoadNode, incident: Array, ground: Callable = Callable()) -> Dictionary:
	incident = _streets(incident)
	var planned := plan(node, incident)
	if not bool(planned["ok"]):
		return {"ok": false, "reason": planned["reason"], "mesh": null, "fallback": false, "surface_y": node.position.y if node != null else 0.0}
	var y := node.position.y
	var extra_drop := 0.0
	var head := {}
	if ground.is_valid():
		var heights := surface_height(planned["pavement"], float(planned["sidewalk_width"]), y, ground)
		y = float(heights["y"])
		extra_drop = float(heights["drop"])
		head = head_profile(node, incident, y, ground)
	var built := mesh_from(planned["pavement"], y)
	var ring := _curb_ring(
		planned["pavement"], node, incident, float(planned["sidewalk_width"]), y, extra_drop
	)
	if not head.is_empty():
		built["mesh"] = _bent_mesh(built["mesh"], head)
		ring = _bent(ring.vertices, ring.indices, ring.normals, head)
	var mesh: ArrayMesh = built["mesh"]
	_add_upgrade(mesh, node, incident, y)
	_add_surface(mesh, ring, SURFACE_SIDEWALK)
	built["ok"] = true
	built["reason"] = ""
	built["pavement"] = planned["pavement"]
	built["surface_y"] = y
	return built


## {"y", "drop"}: the slab height that clears every ground sample inside the pavement grown by
## the sidewalk width and GROUND_AHEAD_M (1 m grid plus the outline's own vertices), and how far the lowest of
## those samples lies below it, for the skirt.
static func surface_height(
	pavement: PackedVector2Array, sidewalk_width: float, node_y: float, ground: Callable
) -> Dictionary:
	var region := pavement
	var grown := Geometry2D.offset_polygon(pavement, sidewalk_width + GROUND_AHEAD_M, Geometry2D.JOIN_MITER)
	if not grown.is_empty():
		region = _largest(grown)
	var high := -INF
	var low := INF
	for point in region:
		var h := float(ground.call(point.x, point.y))
		high = maxf(high, h)
		low = minf(low, h)
	var bounds := Rect2(region[0], Vector2.ZERO)
	for point in region:
		bounds = bounds.expand(point)
	var step := RoadMeshBuilder.DRAPE_LATERAL_STEP_M
	var x := bounds.position.x
	while x <= bounds.end.x:
		var z := bounds.position.y
		while z <= bounds.end.y:
			if Geometry2D.is_point_in_polygon(Vector2(x, z), region):
				var h := float(ground.call(x, z))
				high = maxf(high, h)
				low = minf(low, h)
			z += step
		x += step
	if high == -INF:
		return {"y": node_y, "drop": 0.0}
	var y := maxf(node_y, high + RoadMeshBuilder.DRAPE_CLEARANCE_M)
	return {"y": y, "drop": maxf(y - low, 0.0)}


## Unit direction from `node` into `segment`: the way its own sidewalk runs.
static func _segment_ray(segment: RoadSegment, node: RoadNode) -> Vector2:
	if segment == null or node == null or segment.get_length() <= 0.001:
		return Vector2.ZERO
	var at_start := segment.start_node_id == node.id
	var distance := 0.0 if at_start else segment.get_length()
	var tangent := segment.sample_tangent(distance)
	var ray := Vector2(tangent.x, tangent.z)
	if not at_start:
		ray = -ray
	if ray.length_squared() <= 0.000001:
		return Vector2.ZERO
	return ray.normalized()


## The centre line of an arm that bends within reach of the junction, from the node on, as
## {"points", "rights"} every BEND_STEP_M; {} for a straight one. An apron along the first
## tangent would leave such a road, and its kerb would lie across the lanes (BM11.8).
static func _bend(segment: RoadSegment, node: RoadNode) -> Dictionary:
	if segment.control_points.size() <= 2:
		return {}
	var ray := _segment_ray(segment, node)
	var origin := node.get_position_2d()
	var length := segment.get_length()
	var at_start := segment.start_node_id == node.id
	var points := PackedVector2Array()
	var rights := PackedVector2Array()
	var most := 0.0
	for i in ceili((MAX_APRON_REACH_M + 6.0) / BEND_STEP_M) + 1:
		var along := i * BEND_STEP_M
		var at := minf(along, length)
		var station := at if at_start else length - at
		var place := segment.sample_point(station)
		var tangent := segment.sample_tangent(station)
		var way := Vector2(tangent.x, tangent.z).normalized() * (1.0 if at_start else -1.0)
		var point := Vector2(place.x, place.z) + way * (along - at)
		points.append(point)
		rights.append(Vector2(-way.y, way.x))
		most = maxf(most, absf(ray.cross(point - origin)))
	return {"points": points, "rights": rights} if most > BEND_M else {}


## The kerb line of a bent arm on one side (1 right, -1 left), up to `reach` metres.
static func _kerb(bend: Dictionary, half: float, side: float, reach: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var points: PackedVector2Array = bend["points"]
	var rights: PackedVector2Array = bend["rights"]
	var last := reach / BEND_STEP_M
	for i in points.size():
		if i < last:
			out.append(points[i] + rights[i] * half * side)
			continue
		var part := last - (i - 1)
		out.append(points[i - 1].lerp(points[i], part) + rights[i - 1].lerp(rights[i], part).normalized() * half * side)
		break
	return out


static func _corridor(bend: Dictionary, half: float, reach: float) -> PackedVector2Array:
	var out := _kerb(bend, half, 1.0, reach)
	var left := _kerb(bend, half, -1.0, reach)
	left.reverse()
	out.append_array(left)
	# Half a metre behind the node, as end_rect().
	var right: Vector2 = bend["rights"][0]
	var back := Vector2(right.y, -right.x) * -0.5
	out.append(bend["points"][0] - right * half + back)
	out.append(bend["points"][0] + right * half + back)
	var simple := Geometry2D.merge_polygons(Geom2D.to_ccw(out), PackedVector2Array())
	return _largest(simple) if not simple.is_empty() else out


## How far two neighbouring arms, one of them bent, run into each other; and where: the last
## place at which the right kerb of `here` meets the left kerb of `next`.
## {"run", "corner", "first", "second"}, {} where they never meet.
static func _bent_corner(here: Dictionary, next: Dictionary) -> Dictionary:
	var a := _kerb(_line_of(here), float(here["half_width"]), 1.0, MAX_APRON_REACH_M)
	var b := _kerb(_line_of(next), float(next["half_width"]), -1.0, MAX_APRON_REACH_M)
	for i in range(a.size() - 1, 0, -1):
		for k in range(b.size() - 1, 0, -1):
			var hit: Variant = Geometry2D.segment_intersects_segment(a[i - 1], a[i], b[k - 1], b[k])
			if hit != null:
				return {"run": maxf(i, k) * BEND_STEP_M, "corner": hit,
					"first": (a[i] - a[i - 1]).normalized(), "second": (b[k] - b[k - 1]).normalized()}
	return {}


static func _line_of(arm: Dictionary) -> Dictionary:
	if not (arm["bend"] as Dictionary).is_empty():
		return arm["bend"]
	var points := PackedVector2Array()
	var rights := PackedVector2Array()
	for i in ceili((MAX_APRON_REACH_M + 6.0) / BEND_STEP_M) + 1:
		points.append((arm["origin"] as Vector2) + (arm["along"] as Vector2) * i * BEND_STEP_M)
		rights.append(arm["lateral"])
	return {"points": points, "rights": rights}


## How far the apron of a junction runs past its node along every arm: the corner between two
## arms is at curb/sin(gap/2), so an apron must reach at least that far to pave the joint.
static func apron_reach(node: RoadNode, incident: Array) -> float:
	incident = _streets(incident)
	var rays := _carriageways(node, incident)
	var reach := FILLET_RADIUS_M
	for i in rays.size():
		var here: Dictionary = rays[i]
		var next: Dictionary = rays[(i + 1) % rays.size()]
		var first: Vector2 = here["along"]
		var second: Vector2 = next["along"]
		var gap := wrapf(atan2(second.y, second.x) - atan2(first.y, first.x), 0.0, TAU)
		if not (here["bend"] as Dictionary).is_empty() or not (next["bend"] as Dictionary).is_empty():
			reach = maxf(reach, float(_bent_corner(here, next).get("run", 0.0)) + 1.0)
			continue
		if gap <= 0.05 or gap >= PI:
			continue
		var corner := maxf(float(here["half_width"]), float(next["half_width"])) / sin(gap * 0.5)
		reach = maxf(reach, corner + 1.0)
	# A turning head paves its whole circle, so the street's own lanes stop at its rim.
	var head := turnaround_curb(node, incident)
	if head > 0.0:
		reach = maxf(reach, head + 1.0)
	return minf(reach, MAX_APRON_REACH_M)


## One asphalt patch per street corner: the area between the sharp point where two neighbouring
## curbs cross and an arc tangent to both. The arc must end before the apron does, because the
## crosswalk and the segment's own straight curb start there, so a tight corner gets a smaller
## radius. Paths have no curb and are skipped.
static func corner_returns(node: RoadNode, incident: Array, reach: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var streets: Array = []
	for raw in incident:
		var segment: RoadSegment = raw
		if segment != null and segment.profile != null and not segment.profile.is_path():
			streets.append(segment)
	var arms := _carriageways(node, streets)
	if arms.size() < 2:
		return out
	for i in arms.size():
		var here: Dictionary = arms[i]
		var next: Dictionary = arms[(i + 1) % arms.size()]
		var first: Vector2 = here["along"]
		var second: Vector2 = next["along"]
		var bent := {}
		if not (here["bend"] as Dictionary).is_empty() or not (next["bend"] as Dictionary).is_empty():
			bent = _bent_corner(here, next)
			if bent.is_empty():
				continue
			first = bent["first"]
			second = bent["second"]
		var gap := wrapf(second.angle() - first.angle(), 0.0, TAU)
		if gap <= 0.05 or gap >= PI - 0.05:
			continue
		var first_half: float = here["half_width"]
		var second_half: float = next["half_width"]
		# Distance along each arm to the point where the two curb lines cross.
		var first_run := (second_half + first_half * cos(gap)) / sin(gap)
		var second_run := (first_half + second_half * cos(gap)) / sin(gap)
		if not bent.is_empty():
			first_run = float(bent["run"])
			second_run = first_run
		if first_run < 0.0 or second_run < 0.0:
			continue
		var room := minf(reach, minf(float(here["length"]), float(next["length"]))) \
			- CORNER_MARGIN_M - maxf(first_run, second_run)
		var radius := minf(CORNER_RADIUS_M, room * tan(gap * 0.5))
		if radius <= 0.05:
			continue
		var origin: Vector2 = here["origin"]
		var lateral: Vector2 = here["lateral"]
		var tangent := radius / tan(gap * 0.5)
		if not bent.is_empty():
			lateral = Vector2(-first.y, first.x)
		var corner: Vector2 = origin + first * first_run + lateral * first_half if bent.is_empty() else bent["corner"]
		var centre := corner + first * tangent + lateral * radius
		var from := (corner + first * tangent - centre).angle()
		var sweep := angle_difference(from, (corner + second * tangent - centre).angle())
		var steps := maxi(3, ceili(absf(rad_to_deg(sweep)) / CORNER_STEP_DEG))
		# Start inside the pavement so the patch overlaps it: a patch that only shares the curb
		# edges could union to two pieces.
		var patch := PackedVector2Array([corner.lerp(origin, 0.25)])
		for step in steps + 1:
			patch.append(centre + Vector2.from_angle(from + sweep * float(step) / float(steps)) * radius)
		out.append(patch)
	return out


## Radius of the disc that fills a junction's middle: the widest curb, except where a road runs
## straight through. There the disc stays inside that road, or it would bulge out of the side
## that has no arm.
static func middle_radius(node: RoadNode, incident: Array) -> float:
	var arms := _carriageways(node, incident)
	var widest := 0.0
	var through := INF
	for i in arms.size():
		var first: Dictionary = arms[i]
		widest = maxf(widest, float(first["half_width"]))
		if arms.size() < 3:
			continue
		for j in range(i + 1, arms.size()):
			var second: Dictionary = arms[j]
			var between := rad_to_deg(absf((first["along"] as Vector2).angle_to(second["along"])))
			if between >= THROUGH_ANGLE_DEG:
				through = minf(through, minf(float(first["half_width"]), float(second["half_width"])))
	return minf(widest, through)


## Asphalt radius of the turning head at a dead end, or 0 when the node has none.
static func turnaround_curb(node: RoadNode, incident: Array) -> float:
	incident = _streets(incident)
	if node == null or node.turnaround_m <= 0.0 or incident.size() != 1:
		return 0.0
	var segment: RoadSegment = incident[0]
	if segment == null or segment.profile == null:
		return 0.0
	var curb := node.turnaround_m - segment.profile.get_sidewalk_width()
	return curb if curb > curb_half(segment.profile) else 0.0


## The way from the middle of a dead end's round head into its street. The head is level; the street
## climbs or falls to it, and starts metres from the node, where it stands higher or lower than
## the head. So from the node on the slab follows the street (BM6.2). {} where both are level.
## {"origin", "axis": Vector2 into the street, "at": metres along it, "rise": metres above `y`}
static func head_profile(node: RoadNode, incident: Array, y: float, ground: Callable) -> Dictionary:
	incident = _streets(incident)
	if node == null or incident.size() != 1 or not ground.is_valid():
		return {}
	var arm: RoadSegment = incident[0]
	if arm == null or arm.profile == null or arm.profile.is_path():
		return {}
	var radius := maxf(middle_radius(node, incident), turnaround_curb(node, incident))
	var axis := _segment_ray(arm, node)
	var reach := apron_reach(node, incident)
	var mouth := reach - RoadRoot.APRON_OVERLAP_M
	if arm.is_bridge or axis == Vector2.ZERO or arm.get_length() < reach + RoadMeshBuilder.SAMPLE_STEP_M:
		return {}
	var first := arm.start_node_id == node.id
	var total := arm.get_total_width()
	var outer := radius + arm.profile.get_sidewalk_width()
	var right := Vector3(-axis.y, 0.0, axis.x)
	var lift := y - node.position.y
	var origin := node.get_position_2d()
	var at := PackedFloat32Array([0.0])
	var rise := PackedFloat32Array([0.0])
	# Where the street itself begins it is as high as RoadMeshBuilder lays it.
	var line := PackedVector3Array()
	for d: float in [mouth, mouth + RoadMeshBuilder.SAMPLE_STEP_M]:
		line.append(arm.sample_point(d if first else arm.get_length() - d) + Vector3.UP * lift)
	RoadMeshBuilder.drape(line, PackedVector3Array([right, right]), total, ground)
	var count := ceili(mouth / RoadMeshBuilder.SAMPLE_STEP_M)
	for i in range(1, count):
		var d := mouth * i / count
		var flat := origin + axis * d
		var spot := PackedVector3Array([Vector3(flat.x, arm.sample_point(d if first else arm.get_length() - d).y + lift, flat.y)])
		RoadMeshBuilder.drape(spot, PackedVector3Array([right]), maxf(total, 2.0 * sqrt(maxf(outer * outer - d * d, 0.0))), ground)
		at.append(d)
		rise.append(spot[0].y - y)
	at.append(mouth)
	rise.append(line[0].y - y)
	at.append(mouth + RoadMeshBuilder.SAMPLE_STEP_M)
	rise.append(line[1].y - y)
	for value in rise:
		if absf(value) > 0.01:
			return {"origin": origin, "axis": axis, "at": at, "rise": rise}
	return {}


## Metres a point of the slab lies above its level part.
static func head_rise(head: Dictionary, point: Vector2) -> float:
	if head.is_empty():
		return 0.0
	var d := (point - (head["origin"] as Vector2)).dot(head["axis"])
	var at: PackedFloat32Array = head["at"]
	var rise: PackedFloat32Array = head["rise"]
	for i in range(1, at.size()):
		if d < at[i]:
			return lerpf(rise[i - 1], rise[i], clampf((d - at[i - 1]) / (at[i] - at[i - 1]), 0.0, 1.0))
	# Past the seam the street has its own sidewalk; the corners of the ring go under it (BM11.4).
	var last := at.size() - 1
	var fall := (rise[last] - rise[last - 1]) / (at[last] - at[last - 1]) - RING_FALL
	return rise[last] + fall * (d - at[last])


static func _bent_mesh(mesh: ArrayMesh, head: Dictionary) -> ArrayMesh:
	var out := ArrayMesh.new()
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		_add_surface(out, _bent(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX], arrays[Mesh.ARRAY_NORMAL], head), mesh.surface_get_name(i))
	return out


## The triangles, cut wherever the profile bends and moved onto it.
static func _bent(vertices: PackedVector3Array, indices: PackedInt32Array, normals: PackedVector3Array, head: Dictionary) -> MeshSurface:
	var out := MeshSurface.new()
	var origin: Vector2 = head["origin"]
	var axis: Vector2 = head["axis"]
	var at: PackedFloat32Array = head["at"]
	for i in range(0, indices.size(), 3):
		var rest := PackedVector3Array([vertices[indices[i]], vertices[indices[i + 1]], vertices[indices[i + 2]]])
		var normal := normals[indices[i]]
		for k in at.size() + 1:
			var piece := rest
			if k < at.size():
				var limit := origin.dot(axis) + at[k]
				piece = _clip(rest, -axis, -limit)
				rest = _clip(rest, axis, limit)
			for n in piece.size():
				piece[n].y += head_rise(head, Vector2(piece[n].x, piece[n].z))
			for n in range(1, piece.size() - 1):
				_triangle(out, piece[0], piece[n], piece[n + 1], normal)
			if rest.size() < 3:
				break
	return out


## Triangulate a pavement polygon; if that fails, pave the bounding disc instead.
## Returns {"mesh", "fallback"} — never an error, one bad junction must not stop a load.
static func mesh_from(pavement: PackedVector2Array, y: float) -> Dictionary:
	var mesh := ArrayMesh.new()
	var fallback := false
	if pavement.size() < 3:
		return {"mesh": mesh, "fallback": true}
	var slab := pavement
	var indices := Geom2D.triangulate(slab)
	if indices.is_empty():
		fallback = true
		var center := _centroid(slab)
		var radius := 1.0
		for point in slab:
			radius = maxf(radius, point.distance_to(center))
		slab = disc_polygon(center, radius, DISC_SEGMENTS)
		indices = Geom2D.triangulate(slab)
	if indices.is_empty():
		return {"mesh": mesh, "fallback": fallback}

	var slab_y := y - SLAB_SINK_M + RoadMeshBuilder.SURFACE_LIFT_M
	var asphalt := MeshSurface.new()
	for point in slab:
		asphalt.vertices.append(Vector3(point.x, slab_y, point.y))
		asphalt.normals.append(Vector3.UP)
		asphalt.uvs.append(_uv(point))
		asphalt.uv2s.append(point)
	asphalt.indices = indices
	_add_surface(mesh, asphalt, SURFACE_ASPHALT)
	return {"mesh": mesh, "fallback": fallback}


## Draws an authored junction upgrade on the slab (CR-212): stop bars where traffic
## must stop at `stop_line_m`, yield triangles on yielding arms, a priority diamond on
## the main road, three-colour signal heads on poles, and a ring line for a roundabout.
## Automatic junctions and nodes without a record add nothing, so the default look is
## unchanged.
static func _add_upgrade(mesh: ArrayMesh, node: RoadNode, incident: Array, surface_y: float) -> void:
	if mesh == null or node == null or node.junction.is_empty():
		return
	var preset := str(node.junction.get("preset", "auto"))
	if preset not in ["priority", "signal", "roundabout"]:
		return
	var surface := MeshSurface.new()
	var paint_y := surface_y - SLAB_SINK_M + RoadMeshBuilder.SURFACE_LIFT_M + 0.02
	var stop_line := clampf(float(node.junction.get("stop_line_m", 4.0)), 1.0, 12.0)
	var priority := str(node.junction.get("priority_arm", ""))
	var center := Vector3(node.position.x, paint_y, node.position.z)
	if preset == "roundabout":
		var radius := clampf(float(node.junction.get("ring_radius_m", 9.0)), 6.0, 18.0)
		_add_roundabout_island(surface, center, radius)
		var steps := 40
		for k in steps:
			var a0 := TAU * float(k) / float(steps)
			var a1 := TAU * float(k + 1) / float(steps)
			var r0 := radius - 0.16
			var r1 := radius + 0.16
			var p0 := center + Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
			var p1 := center + Vector3(cos(a0) * r1, 0.0, sin(a0) * r1)
			var p2 := center + Vector3(cos(a1) * r1, 0.0, sin(a1) * r1)
			var p3 := center + Vector3(cos(a1) * r0, 0.0, sin(a1) * r0)
			surface.add_quad_colored([p0, p1, p2, p3], Vector3.UP, UPGRADE_PAINT)
	for raw in incident:
		var segment := raw as RoadSegment
		if segment == null or segment.profile == null:
			continue
		var other_pos := segment.get_end_position() if segment.start_node_id == node.id else segment.get_start_position()
		var flat := Vector3(other_pos.x - node.position.x, 0.0, other_pos.z - node.position.z)
		if flat.length() < 0.05:
			continue
		var dir := flat.normalized()
		var right := dir.cross(Vector3.UP).normalized()
		var half := segment.profile.get_total_width() * 0.5
		var asphalt := segment.profile.get_asphalt_span()
		var lane_mark_half := half - 0.4
		if asphalt.size() == 2:
			lane_mark_half = maxf(0.5, (asphalt[1] - asphalt[0]) * 0.5 - 0.25)
		var stop_dist := half + stop_line
		var is_main := str(segment.id) == priority
		var stops := preset == "signal" or (preset == "priority" and not is_main)
		if stops:
			var c := center + dir * stop_dist
			var back := dir * 0.20
			surface.add_quad_colored([
				c - right * lane_mark_half - back, c + right * lane_mark_half - back,
				c + right * lane_mark_half + back, c - right * lane_mark_half + back,
			], Vector3.UP, UPGRADE_PAINT)
		if preset == "roundabout" or (preset == "priority" and not is_main):
			# Give-way triangle, apex toward the approaching driver.
			var base := center + dir * (stop_dist + (0.75 if preset == "priority" else 0.25))
			var apex := base + dir * 1.7
			surface.add_triangle_colored(base - right * 0.55, base + right * 0.55, apex, Vector3.UP, UPGRADE_PAINT)
		if preset == "priority" and is_main:
			# Priority diamond on the main road.
			var c2 := center + dir * (stop_dist + 1.6)
			var tip := c2 + dir * 1.15
			var tail := c2 - dir * 1.15
			var side_a := c2 + right * 0.5
			var side_b := c2 - right * 0.5
			surface.add_triangle_colored(tip, side_a, side_b, Vector3.UP, UPGRADE_PAINT)
			surface.add_triangle_colored(tail, side_b, side_a, Vector3.UP, UPGRADE_PAINT)
		if preset == "signal":
			var driver_right := (-dir).cross(Vector3.UP).normalized()
			var base_center := center + dir * (stop_dist + 0.7) + driver_right * (half + 0.35)
			_add_signal_pole(surface, base_center)
	if not surface.is_empty():
		_add_surface(mesh, surface, SURFACE_UPGRADE)


## A painted central island inside the ring line (CR-212): a paved kerb ring around a
## grass centre, flush with the inner edge of the ring band.
static func _add_roundabout_island(surface: MeshSurface, center: Vector3, radius: float) -> void:
	var outer := radius - 0.16
	var kerb := clampf(radius * 0.10, 0.6, 1.2)
	var inner := maxf(outer - kerb, 0.8)
	if outer <= inner + 0.05:
		return
	var steps := 32
	for k in steps:
		var a0 := TAU * float(k) / float(steps)
		var a1 := TAU * float(k + 1) / float(steps)
		var dir0 := Vector3(cos(a0), 0.0, sin(a0))
		var dir1 := Vector3(cos(a1), 0.0, sin(a1))
		surface.add_triangle_colored(center, center + dir0 * inner, center + dir1 * inner, Vector3.UP, UPGRADE_ISLAND)
		surface.add_quad_colored([
			center + dir0 * inner, center + dir0 * outer,
			center + dir1 * outer, center + dir1 * inner,
		], Vector3.UP, UPGRADE_ISLAND_KERB)


static func _add_signal_pole(surface: MeshSurface, base: Vector3) -> void:
	_add_colored_box(surface, base + Vector3.UP * 2.0, Vector3(0.14, 4.0, 0.14), UPGRADE_POLE)
	_add_colored_box(surface, base + Vector3.UP * 4.28, Vector3(0.34, 0.32, 0.34), UPGRADE_RED)
	_add_colored_box(surface, base + Vector3.UP * 3.90, Vector3(0.34, 0.32, 0.34), UPGRADE_AMBER)
	_add_colored_box(surface, base + Vector3.UP * 3.52, Vector3(0.34, 0.32, 0.34), UPGRADE_GREEN)


static func _add_colored_box(surface: MeshSurface, center: Vector3, size: Vector3, color: Color) -> void:
	var h := size * 0.5
	var x0 := center.x - h.x
	var x1 := center.x + h.x
	var y0 := center.y - h.y
	var y1 := center.y + h.y
	var z0 := center.z - h.z
	var z1 := center.z + h.z
	# top, bottom, four sides; each quad is wound against its normal by add_quad_colored.
	surface.add_quad_colored([Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1)], Vector3.UP, color)
	surface.add_quad_colored([Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x0, y0, z0)], Vector3.DOWN, color)
	surface.add_quad_colored([Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0)], Vector3.FORWARD, color)
	surface.add_quad_colored([Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x1, y1, z1)], Vector3.BACK, color)
	surface.add_quad_colored([Vector3(x0, y0, z1), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1)], Vector3.LEFT, color)
	surface.add_quad_colored([Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0)], Vector3.RIGHT, color)


## A rectangle covering one segment end, extended `back` past the node and `reach`
## into the segment. `t` points away from the node along the segment.
static func end_rect(
	segment: RoadSegment, node_id: StringName, node_xz: Vector2, half_width: float, reach: float, back: float
) -> PackedVector2Array:
	if segment == null or segment.control_points.size() < 2:
		return PackedVector2Array()
	var direction: Vector3
	if segment.start_node_id == node_id:
		direction = segment.sample_tangent(0.0)
	else:
		direction = -segment.sample_tangent(segment.get_length())
	var tangent := Vector2(direction.x, direction.z)
	if tangent.length_squared() <= 0.000001:
		tangent = Vector2.RIGHT
	tangent = tangent.normalized()
	var right := Vector2(-tangent.y, tangent.x)
	var near := node_xz - tangent * back
	var far := node_xz + tangent * reach
	return PackedVector2Array([
		near - right * half_width,
		far - right * half_width,
		far + right * half_width,
		near + right * half_width,
	])


static func disc_polygon(center: Vector2, radius: float, segments: int = DISC_SEGMENTS) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := maxi(8, segments)
	for i in count:
		var angle := TAU * float(i) / float(count)
		out.append(center + Vector2(cos(angle), sin(angle)) * radius)
	return out


## Union of plan polygons, keeping the largest piece at each merge (merge_polygons
## returns holes as separate entries). Returns {} when nothing usable remains.
static func union_of(parts: Array) -> PackedVector2Array:
	var merged := PackedVector2Array()
	for raw in parts:
		var part: PackedVector2Array = raw
		if part.size() < 3:
			continue
		var candidate := Geom2D.to_ccw(part)
		if merged.is_empty():
			merged = candidate
			continue
		var results := Geometry2D.merge_polygons(Geom2D.to_ccw(merged), candidate)
		var best := _largest(results)
		if best.size() >= 3:
			merged = best
	if merged.size() < 3:
		return PackedVector2Array()
	return merged


# --- internals -------------------------------------------------------------

static func _other_position(segment: RoadSegment, node_id: StringName) -> Vector3:
	if segment.get_other_node_id(node_id) == segment.start_node_id:
		return segment.get_start_position()
	return segment.get_end_position()


static func _close(polygon: PackedVector2Array, amount: float) -> PackedVector2Array:
	if amount <= 0.001 or polygon.size() < 3:
		return polygon
	var grown := _largest(Geometry2D.offset_polygon(polygon, amount))
	if grown.size() < 3:
		return polygon
	var shrunk := _largest(Geometry2D.offset_polygon(grown, -amount))
	return shrunk if shrunk.size() >= 3 else polygon


static func _largest(polygons: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := 0.0
	for raw in polygons:
		var polygon: PackedVector2Array = raw
		var area := absf(Geom2D.signed_area(polygon))
		if area > best_area:
			best_area = area
			best = polygon
	return best


static func _centroid(polygon: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	if polygon.is_empty():
		return sum
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


## Half the asphalt strip: the curb line. The sidewalks sit outside it, so junction pavement,
## corridors and clips all take their distance from here, not from half the cross-section.
static func curb_half(profile: RoadProfile) -> float:
	if profile == null:
		return 0.0
	var span := profile.get_asphalt_span()
	if span.size() < 2:
		return profile.get_total_width() * 0.5
	return maxf(absf(span[0]), absf(span[1]))


## One incident arm's carriageway as clip tests: the half-plane behind the node plus the two
## sides of the road. Any ring geometry can be trimmed against these so it never lies on a road.
## Sorted by angle, so neighbours in the array are neighbours on the ground whatever order the
## roads were drawn in.
static func _carriageways(node: RoadNode, incident: Array) -> Array:
	var out: Array = []
	var origin := node.get_position_2d()
	for raw in incident:
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null or segment.get_length() <= 0.001:
			continue
		var at_start := segment.start_node_id == node.id
		var distance := 0.0 if at_start else segment.get_length()
		var tangent := segment.sample_tangent(distance)
		var along := Vector2(tangent.x, tangent.z)
		if along.length_squared() <= 0.000001:
			continue
		along = along.normalized()
		if not at_start:
			along = -along
		out.append({
			"origin": origin,
			"along": along,
			"lateral": Vector2(-along.y, along.x),
			"half_width": curb_half(segment.profile),
			"length": segment.get_length(),
			"bend": _bend(segment, node),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["along"] as Vector2).angle() < (b["along"] as Vector2).angle())
	return out


## Sidewalk ring: the pavement outline stroked outward by the sidewalk width, then clipped to
## the outside of each arm's carriageway. Each band strip is measured on its own pavement edge,
## so it stays parallel to that edge and exactly one width wide; a corner where the outline turns
## outward gets a triangle from the vertex to both strip ends, which closes the join. No bisector
## is used, so a sharp fork cannot spike: the old miter join reached three metres into the gap
## (the barb in shots/road_junction_3way.png). Because the curb lines come from the arms, the band
## ends flush where a road's curb runs and can never lay sidewalk across a mouth.
static func _curb_ring(
	pavement: PackedVector2Array, node: RoadNode, incident: Array, width: float, node_y: float,
	extra_drop: float = 0.0
) -> MeshSurface:
	var surface := MeshSurface.new()
	if pavement.size() < 3 or width <= 0.001:
		return surface
	var arms := _carriageways(node, incident)
	var mouths := _mouths(arms, apron_reach(node, incident), width)
	var top_y := node_y + RoadProfile.CURB_RISE - SLAB_SINK_M + RoadMeshBuilder.SURFACE_LIFT_M
	var low_y := node_y - SLAB_SINK_M + RoadMeshBuilder.SURFACE_LIFT_M - SKIRT_DROP_M - extra_drop
	var curb_y := top_y - RoadProfile.CURB_RISE
	# The union can repeat a point (two clipped pieces meeting on the same corner). A repeated
	# vertex has no edge on either side, so `_outline_ring` drops it and the strips beside it stop
	# being parallel: a 5-way then reads 6.4 / 13.5 m2 per corner instead of five equal wedges.
	var ring := _outline_ring(_dedupe(pavement), width)
	var count := ring.size()
	var sign := 1.0 if Geom2D.signed_area(pavement) > 0.0 else -1.0
	for i in count:
		var here: Dictionary = ring[i]
		var there: Dictionary = ring[(i + 1) % count]
		var inner_a: Vector2 = here["inner"]
		var inner_b: Vector2 = there["inner"]
		var span := inner_b - inner_a
		if span.length_squared() <= 0.000000001:
			continue
		var outer_a: PackedVector2Array = here["outer"]
		var outer_b: PackedVector2Array = there["outer"]
		var start := outer_a[1]
		var finish := outer_b[0]
		var outward := Vector2(span.y, -span.x).normalized() * sign
		_emit(surface, _flat([inner_a, start, finish, inner_b], top_y), Vector3.UP, arms, pavement)
		_emit(surface, _wall([inner_a, inner_b], curb_y, top_y), -_v3(outward), arms)
		_emit(surface, _wall([start, finish], low_y, top_y), _v3(outward), arms)
		# Close the outer corner. Two strips meet on the shared edge's offset line and leave a
		# wedge on the outside of the turn; the triangle from the vertex to both ends fills it.
		# A turn the other way overlaps instead, so it needs no fill.
		if not bool(here["fill"]):
			continue
		# Not at a mouth: there it would lie in the sidewalk of the street, which begins here, and
		# its edge showed as a dark line across it as soon as the street fell (BM11.8).
		var at_mouth := false
		for mouth in mouths:
			at_mouth = at_mouth or inner_a.distance_squared_to(mouth) < 0.04
		if at_mouth:
			continue
		var middle := (outer_a[0] + outer_a[1]) * 0.5 - inner_a
		_emit(surface, _flat([inner_a, outer_a[0], outer_a[1]], top_y), Vector3.UP, arms, pavement)
		_emit(surface, _wall([outer_a[0], outer_a[1]], low_y, top_y), _v3(middle.normalized()), arms)
	return surface


## Both ends of the kerb at the mouth of every arm that goes on beyond the apron.
static func _mouths(arms: Array, reach: float, width: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for arm: Dictionary in arms:
		if float(arm["length"]) < reach + width:
			continue
		for side: float in [-1.0, 1.0]:
			if (arm["bend"] as Dictionary).is_empty():
				out.append(arm["origin"] + arm["along"] * reach + arm["lateral"] * float(arm["half_width"]) * side)
			else:
				var kerb := _kerb(arm["bend"], float(arm["half_width"]), side, reach)
				out.append(kerb[kerb.size() - 1])
	return out


## Drop repeated and closing points: a corner the union emitted twice cannot be stroked.
static func _dedupe(polygon: PackedVector2Array, tolerance: float = 0.001) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in polygon:
		if out.is_empty() or out[out.size() - 1].distance_to(point) > tolerance:
			out.append(point)
	if out.size() > 2 and out[0].distance_to(out[out.size() - 1]) <= tolerance:
		out.remove_at(out.size() - 1)
	return out


## One cross-section per pavement vertex: the vertex itself as the inner edge, and two offset
## points, one on each adjoining edge's normal, as the outer edge. A vertex whose neighbour is
## within a millimetre is dropped, so both of its strips become one straight span. The strip between two
## neighbours therefore runs from the first entry's second offset to the second entry's first
## offset, and both are measured on the shared edge: consecutive strips stay exactly `width`
## apart, parallel, and meet with no gap. The `fill` flag marks a turn that opens a wedge on the
## outside, which _curb_ring closes with a triangle; a turn the other way overlaps instead.
## Every strip is emitted, including those over an arm mouth: _emit clips those away against the
## carriageways. An earlier version broke the stroke at the first vertex inside a carriageway,
## which silently dropped most of a corner whenever the outline had a single kept apex there (a
## 3-way read 6.1 / 1.5 / 7.0 m² of sidewalk per corner instead of three equal wedges).
static func _outline_ring(polygon: PackedVector2Array, width: float) -> Array:
	var out: Array = []
	var count := polygon.size()
	var sign := 1.0 if Geom2D.signed_area(polygon) > 0.0 else -1.0
	for i in count:
		var vertex := polygon[i]
		var previous := polygon[(i - 1 + count) % count]
		var next := polygon[(i + 1) % count]
		var in_dir := vertex - previous
		var out_dir := next - vertex
		if in_dir.length_squared() <= 0.000001 or out_dir.length_squared() <= 0.000001:
			# A duplicate point would leave both strips beside it unpaired and open a hole one
			# edge long, so the ring drops it and the strips on either side span the gap.
			continue
		in_dir = in_dir.normalized()
		out_dir = out_dir.normalized()
		out.append({
			"inner": vertex,
			"outer": PackedVector2Array([
				vertex + Vector2(in_dir.y, -in_dir.x) * sign * width,
				vertex + Vector2(out_dir.y, -out_dir.x) * sign * width,
			]),
			# A left turn, with the interior on the left, opens a wedge outside.
			"fill": in_dir.cross(out_dir) * sign > 0.0,
		})
	return out


## Clip one polygon to the outside of every arm's carriageway and add it to the surface. A flat
## piece is also dropped where it falls back inside the pavement: the ring's inner edge is the
## pavement outline, so the only geometry that can end up there is a corner fill at a reflex
## turn, and that overlap is the wedge that pokes into the asphalt.
static func _emit(
	surface: MeshSurface,
	polygon: PackedVector3Array,
	normal: Vector3,
	arms: Array,
	pavement: PackedVector2Array = PackedVector2Array()
) -> void:
	var pieces: Array = [polygon]
	for arm in arms:
		var next: Array = []
		for piece in pieces:
			next.append_array(_outside_carriageway(piece, arm))
		pieces = next
		if pieces.is_empty():
			return
	var flat_only := pavement.size() >= 3 and normal.is_equal_approx(Vector3.UP)
	for piece in pieces:
		for i in range(1, piece.size() - 1):
			if flat_only and _centroid_on_pavement(piece[0], piece[i], piece[i + 1], pavement):
				continue
			_triangle(surface, piece[0], piece[i], piece[i + 1], normal)


static func _centroid_on_pavement(a: Vector3, b: Vector3, c: Vector3, pavement: PackedVector2Array) -> bool:
	var centre := Vector2((a.x + b.x + c.x) / 3.0, (a.z + b.z + c.z) / 3.0)
	return Geometry2D.is_point_in_polygon(centre, pavement)


## The part of `polygon` outside one arm's carriageway: behind the node, or beside the road.
## The three pieces are disjoint, so nothing is emitted twice.
static func _outside_carriageway(polygon: PackedVector3Array, arm: Dictionary) -> Array:
	if not (arm["bend"] as Dictionary).is_empty():
		return _outside_bend(polygon, arm)
	var origin: Vector2 = arm["origin"]
	var along: Vector2 = arm["along"]
	var lateral: Vector2 = arm["lateral"]
	var half: float = float(arm["half_width"]) - CLIP_SLACK_M
	var out: Array = []
	var behind := _clip(polygon, -along, -along.dot(origin))
	if behind.size() >= 3:
		out.append(behind)
	var ahead := _clip(polygon, along, along.dot(origin))
	if ahead.size() < 3:
		return out
	var right := _clip(ahead, lateral, lateral.dot(origin) + half)
	if right.size() >= 3:
		out.append(right)
	var left := _clip(ahead, -lateral, -lateral.dot(origin) + half)
	if left.size() >= 3:
		out.append(left)
	return out


## The same along a curve: the road is a row of four-sided pieces that share their cross-sections.
static func _outside_bend(polygon: PackedVector3Array, arm: Dictionary) -> Array:
	var half: float = float(arm["half_width"]) - CLIP_SLACK_M
	var points: PackedVector2Array = arm["bend"]["points"]
	var rights: PackedVector2Array = arm["bend"]["rights"]
	var pieces: Array = [polygon]
	for i in points.size() - 1:
		var quad := PackedVector2Array([points[i] - rights[i] * half, points[i] + rights[i] * half,
			points[i + 1] + rights[i + 1] * half, points[i + 1] - rights[i + 1] * half])
		var box := Rect2(quad[0], Vector2.ZERO).expand(quad[1]).expand(quad[2]).expand(quad[3])
		var next: Array = []
		for piece: PackedVector3Array in pieces:
			var area := Rect2(piece[0].x, piece[0].z, 0.0, 0.0)
			for corner in piece:
				area = area.expand(Vector2(corner.x, corner.z))
			if not box.intersects(area, true):
				next.append(piece)
				continue
			# Outside one side after the other; what is inside all four is on the road.
			var rest := piece
			for k in 4:
				var edge := quad[(k + 1) % 4] - quad[k]
				if edge.length_squared() < 0.000001:
					continue
				var out_way := Vector2(-edge.y, edge.x).normalized()
				var beyond := _clip(rest, out_way, out_way.dot(quad[k]))
				if beyond.size() >= 3:
					next.append(beyond)
				rest = _clip(rest, -out_way, -out_way.dot(quad[k]))
				if rest.size() < 3:
					break
		pieces = next
	return pieces


## Sutherland-Hodgman against one half-plane on XZ: keeps `normal . point >= minimum` and
## interpolates Y on the crossing edge. UVs are taken from XZ after clipping, so none are carried.
static func _clip(polygon: PackedVector3Array, normal: Vector2, minimum: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var count := polygon.size()
	if count < 3:
		return out
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		var da := normal.x * a.x + normal.y * a.z - minimum
		var db := normal.x * b.x + normal.y * b.z - minimum
		if da >= 0.0:
			out.append(a)
		if (da >= 0.0) != (db >= 0.0):
			out.append(a.lerp(b, da / (da - db)))
	return out


static func _flat(points: Array, y: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for point in points:
		var flat: Vector2 = point
		out.append(Vector3(flat.x, y, flat.y))
	return out


## A vertical quad from the boundary edge `points[0] -> points[1]`, in order so the fan works in 3D
## even though its XZ footprint is a line.
static func _wall(points: Array, low_y: float, top_y: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var first: Vector2 = points[0]
	var second: Vector2 = points[1]
	out.append(Vector3(first.x, low_y, first.y))
	out.append(Vector3(second.x, low_y, second.y))
	out.append(Vector3(second.x, top_y, second.y))
	out.append(Vector3(first.x, top_y, first.y))
	return out


static func _triangle(surface: MeshSurface, a: Vector3, b: Vector3, c: Vector3, normal: Vector3) -> void:
	if (b - a).cross(c - a).length_squared() <= 0.000000001:
		return
	var pa := Vector2(a.x, a.z)
	var pb := Vector2(b.x, b.z)
	var pc := Vector2(c.x, c.z)
	surface.add_triangle(a, b, c, normal, _uv(pa), _uv(pb), _uv(pc), pa, pb, pc)


static func _v3(flat: Vector2) -> Vector3:
	return Vector3(flat.x, 0.0, flat.y)


static func _uv(point: Vector2) -> Vector2:
	return Vector2(point.x / TILE_M, point.y / TILE_M)


static func _add_surface(mesh: ArrayMesh, surface: MeshSurface, surface_name: String) -> void:
	if surface.is_empty():
		return
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface.to_arrays())
	mesh.surface_set_name(mesh.get_surface_count() - 1, surface_name)
