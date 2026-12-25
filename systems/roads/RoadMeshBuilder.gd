class_name RoadMeshBuilder
extends RefCounted
## Extrudes one RoadSegment into an ArrayMesh with up to three named surfaces:
## "asphalt" (UV2 for the lane-marking shader), "sidewalk" (tops, curb risers and
## outer skirts) and "markings" (an inset patch of the carriageway). skills/03-roads-geometry.md §3.
##
## Every quad is wound against an explicit intended normal (MeshSurface), so the
## first triangle of every surface faces the way it should by construction, not by a
## global flip that happens to work for one profile.

const SAMPLE_STEP_M := 0.5
const TILE_M := 8.0
const BAY_M := 6.0
const SKIRT_DROP_M := 0.10
## Roads sit 6 cm above the terrain: the heightmap surface is drawn at exactly the ground
## height, so asphalt at y = 0 z-fights with it. Main's own boundary fence uses 5 cm for the
## same reason.
const SURFACE_LIFT_M := 0.06
## Draping: the road surface clears the ground by this much (on top of SURFACE_LIFT_M), the
## ground is probed this far past each edge, and at most this far apart across the width.
const DRAPE_CLEARANCE_M := 0.03
const DRAPE_MARGIN_M := 0.3
const DRAPE_LATERAL_STEP_M := 1.0
## Shortest stretch left between two junction aprons that is still worth extruding.
const MIN_TRIMMED_LENGTH_M := 0.25

const SURFACE_ASPHALT := "asphalt"
const SURFACE_SIDEWALK := "sidewalk"
const SURFACE_MARKINGS := "markings"
const SURFACE_BRIDGE := "bridge"


## `trim_start` / `trim_end` cut the extrusion back from either end, in metres of arc: a
## junction slab paves that stretch and its curb ring carries the sidewalk, so the segment's
## own sidewalks and paint must stop where the apron begins. UV2.y stays the true arc distance
## (uv_origin_m + d), so a trimmed segment's texture and dashes do not shift.
##
## `ground` (x, z) -> terrain height drapes the road: no sample sits below the highest ground
## under its full width (plus DRAPE_CLEARANCE_M), so rolling terrain never pokes through the
## asphalt, and the terrain bed meets a shallow edge so a cross-slope never shows
## a gap. Without it the road is the straight node-to-node line (tests, flat stub terrain).
## `start_raise` / `end_raise` lift the line at either node to meet a junction slab that was
## itself raised clear of the ground (RoadIntersectionBuilder.surface_height).
static func build(
	segment: RoadSegment,
	trim_start: float = 0.0,
	trim_end: float = 0.0,
	ground: Callable = Callable(),
	start_raise: float = 0.0,
	end_raise: float = 0.0
) -> ArrayMesh:
	return build_with_curb_cuts(segment, [], trim_start, trim_end, ground, start_raise, end_raise)


## Cut-aware form (BC5.2). `cuts` rows are
## {"start_m": float, "end_m": float, "side": int} in arc metres; the sidewalk top
## and the curb riser on that side are omitted over each interval, and a driveway
## apron mesh fills the gap. An empty cuts array is exactly build().
static func build_with_curb_cuts(
	segment: RoadSegment,
	cuts: Array = [],
	trim_start: float = 0.0,
	trim_end: float = 0.0,
	ground: Callable = Callable(),
	start_raise: float = 0.0,
	end_raise: float = 0.0
) -> ArrayMesh:
	return build_street(null, segment, cuts, trim_start, trim_end, ground, start_raise, end_raise)


## Live renderers know adjacent arms. A detached preview has no joins.
static func build_street(network: RoadNetwork, segment: RoadSegment, cuts: Array, trim_start: float,
		trim_end: float, ground: Callable, start_raise: float, end_raise: float) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var clean_cuts := _clean_cuts(cuts)
	if segment == null or segment.profile == null:
		return mesh
	var profile := segment.profile
	var total := profile.get_total_width()
	if total < RoadProfile.MIN_TOTAL_WIDTH:
		return mesh
	var full_length := segment.get_length()
	if full_length <= 0.01:
		return mesh
	var start := maxf(trim_start, 0.0)
	var length := full_length - start - maxf(trim_end, 0.0)
	if length <= MIN_TRIMMED_LENGTH_M:
		# Both aprons cover the whole segment; the junction slabs pave it.
		return mesh
	var bands := profile.get_bands()
	if bands.is_empty():
		return mesh

	# A straight, uncut strip off the terrain (through-road scenery) only
	# needs a few spans. UVs still run in metres over the whole extension.
	var step := SAMPLE_STEP_M
	if length > 400.0 and not segment.is_curve and not segment.is_bridge and not ground.is_valid() and cuts.is_empty():
		step = 32.0
	var count := maxi(2, int(ceil(length / step)) + 1)
	var positions := PackedVector3Array()
	var rights := PackedVector3Array()
	for i in count:
		var distance := start + length * float(i) / float(count - 1)
		positions.append(segment.sample_point(distance))
		var tangent := segment.sample_tangent(distance)
		var right := tangent.cross(Vector3.UP)
		if right.length_squared() <= 0.000001:
			right = Vector3.RIGHT
		rights.append(right.normalized())
	smooth_frames(segment, positions, rights)
	var crossings := PackedFloat32Array()
	if network != null and not profile.is_path():
		crossings = junction_samples(network, segment, start, trim_end, rights)
	var drops := PackedFloat32Array()
	if absf(start_raise) > 0.0001 or absf(end_raise) > 0.0001:
		for i in count:
			# Normalised over the BUILT piece, not the whole segment: a trimmed arm starts at
			# the apron edge and must carry the junction's full raise there, or it hangs below
			# the slab by (1 - trim/length) of the raise.
			var along := float(i) / float(count - 1)
			var raised := positions[i]
			raised.y += lerpf(start_raise, end_raise, along)
			positions[i] = raised
	if ground.is_valid():
		drops = drape(positions, rights, total, ground)
	if segment.is_bridge:
		# The skirt of an ordinary road would wall off the whole river.
		drops.clear()

	var footway := PackedFloat32Array()
	if not crossings.is_empty() and (crossings[0] >= 0.0 or crossings[2] >= 0.0):
		for i in count:
			footway.append(walk_rise(crossings, segment.uv_origin_m + start + length * i / (count - 1)))
	var surfaces: Array[MeshSurface] = [MeshSurface.new(), MeshSurface.new(), MeshSurface.new()]
	for raw_band in bands:
		var band: Dictionary = raw_band
		var surface_id := int(band["surface"])
		if surface_id < 0 or surface_id >= surfaces.size():
			continue
		var band_cuts: Array = clean_cuts if surface_id == int(RoadProfile.Surface.SIDEWALK) else []
		var left := float(band.a)
		var right := float(band.b)
		# Keep the legacy surface name for mask consumers. The edge owns
		# a slice of the pavement instead of a second floating paint quad.
		if band.kind == &"lanes_back" and profile.kind == RoadProfile.Kind.STREET:
			_add_strip(surfaces[RoadProfile.Surface.MARKINGS], segment, positions, rights,
				left, left + 0.3, 0.0, total, count, start, length)
			left += 0.3
		var parking: Array[Vector2] = []
		if band.kind == &"parking_l" or band.kind == &"parking_r":
			parking = parking_runs(segment, clean_cuts, -1 if band.kind == &"parking_l" else 1, start, full_length - start - length)
		_add_strip(surfaces[surface_id], segment, positions, rights,
			left, right, float(band.lift), total, count, start, length, band_cuts, parking, footway if band.kind in [&"sidewalk_l", &"sidewalk_r"] else PackedFloat32Array())
	var asphalt := profile.get_asphalt_span()
	var curb_half := maxf(absf(asphalt[0]), absf(asphalt[1])) if asphalt.size() >= 2 else 0.0
	_add_risers(surfaces, bands, positions, rights, count, start, length, total, drops, clean_cuts, curb_half, footway)

	_add_surface(mesh, surfaces[RoadProfile.Surface.ASPHALT], SURFACE_ASPHALT)
	_add_surface(mesh, surfaces[RoadProfile.Surface.SIDEWALK], SURFACE_SIDEWALK)
	_add_surface(mesh, surfaces[RoadProfile.Surface.MARKINGS], SURFACE_MARKINGS)
	if segment.is_bridge:
		_add_surface(mesh, BridgeStructure.build(positions, rights, total, ground, segment.bridge_style), SURFACE_BRIDGE)
	return mesh


static func surface_index(mesh: ArrayMesh, surface_name: String) -> int:
	if mesh == null:
		return -1
	for index in mesh.get_surface_count():
		if mesh.surface_get_name(index) == surface_name:
			return index
	return -1


static func _add_strip(
	surface: MeshSurface,
	segment: RoadSegment,
	positions: PackedVector3Array,
	rights: PackedVector3Array,
	a: float,
	b: float,
	lift: float,
	total: float,
	count: int,
	start: float,
	length: float,
	cuts: Array = [],
	parking: Array[Vector2] = [],
	footway: PackedFloat32Array = PackedFloat32Array()
) -> void:
	if b - a <= 0.001:
		return
	var ua := (a + total * 0.5) / total
	var ub := (b + total * 0.5) / total
	var band_side := 0
	if b <= 0.001:
		band_side = -1
	elif a >= -0.001:
		band_side = 1
	var side_cuts := _cuts_for_side(cuts, band_side)
	for i in count - 1:
		var quad_from := start + length * float(i) / float(count - 1)
		var quad_to := start + length * float(i + 1) / float(count - 1)
		var denom := quad_to - quad_from
		if denom <= 0.000001:
			continue
		var spans := _open_spans(quad_from, quad_to, side_cuts)
		var parked := false
		for run in parking:
			if run.y <= quad_from or run.x >= quad_to:
				continue
			spans.clear()
			if quad_from < run.x:
				spans.append(Vector2(quad_from, run.x))
			spans.append(Vector2(maxf(quad_from, run.x), minf(quad_to, run.y)))
			if quad_to > run.y:
				spans.append(Vector2(run.y, quad_to))
			parked = true
			break
		for span in spans:
			var span_from: float = span.x
			var span_to: float = span.y
			if span_to - span_from <= 0.0001:
				continue
			var t0 := (span_from - quad_from) / denom
			var t1 := (span_to - quad_from) / denom
			var pa := positions[i].lerp(positions[i + 1], t0)
			var pb := positions[i].lerp(positions[i + 1], t1)
			var ra := rights[i].lerp(rights[i + 1], t0)
			var rb := rights[i].lerp(rights[i + 1], t1)
			if ra.length_squared() <= 0.000001:
				ra = rights[i]
			if rb.length_squared() <= 0.000001:
				rb = rights[i + 1]
			ra = ra.normalized()
			rb = rb.normalized()
			var v0 := (segment.uv_origin_m + span_from) / TILE_M
			var v1 := (segment.uv_origin_m + span_to) / TILE_M
			var w0 := segment.uv_origin_m + span_from
			var w1 := segment.uv_origin_m + span_to
			var u0 := ua
			var u1 := ub
			if parked:
				for run in parking:
					if span_from >= run.x and span_to <= run.y:
						# Negative UV.x distinguishes a complete, usable parking patch.
						u0 = -2.0
						u1 = -1.0
						break
			var lift0 := lerpf(footway[i], footway[i + 1], t0) if not footway.is_empty() else lift
			var lift1 := lerpf(footway[i], footway[i + 1], t1) if not footway.is_empty() else lift
			var p0 := _offset(pa, ra, a, lift0)
			var p1 := _offset(pa, ra, b, lift0)
			var p2 := _offset(pb, rb, b, lift1)
			var p3 := _offset(pb, rb, a, lift1)
			var tex := [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)]
			if segment.profile.is_path():
				tex = [Vector2(w0 / 17.0, ua), Vector2(w0 / 17.0, ub), Vector2(w1 / 17.0, ub), Vector2(w1 / 17.0, ua)]
			surface.add_quad(
				[p0, p1, p2, p3],
				Vector3.UP,
				tex,
				[Vector2(ua, w0), Vector2(ub, w0), Vector2(ub, w1), Vector2(ua, w1)]
			)


## Vertical faces where two adjacent bands sit at different heights (curbs and
## median kerbs), plus the outer skirt that hides the gap to the terrain.
static func _add_risers(
	surfaces: Array[MeshSurface],
	bands: Array[Dictionary],
	positions: PackedVector3Array,
	rights: PackedVector3Array,
	count: int,
	start: float,
	length: float,
	total: float,
	drops: PackedFloat32Array = PackedFloat32Array(),
	cuts: Array = [],
	curb_half: float = 0.0,
	footway: PackedFloat32Array = PackedFloat32Array()
) -> void:
	for k in bands.size() - 1:
		var lower: Dictionary = bands[k]
		var upper: Dictionary = bands[k + 1]
		var lift_a := float(lower["lift"])
		var lift_b := float(upper["lift"])
		if absf(lift_a - lift_b) <= 0.0001:
			continue
		var offset := float(lower["b"])
		var low := minf(lift_a, lift_b)
		var high := maxf(lift_a, lift_b)
		var sign := 1.0 if lift_b < lift_a else -1.0
		var target := surfaces[RoadProfile.Surface.SIDEWALK]
		if int(lower["surface"]) != int(RoadProfile.Surface.SIDEWALK) and int(upper["surface"]) != int(RoadProfile.Surface.SIDEWALK):
			target = surfaces[RoadProfile.Surface.ASPHALT]
		# Only the curb face is cut: the median kerb and both outer skirts keep
		# their full length so the road boundary stays closed.
		var riser_cuts: Array = []
		var curb: bool = curb_half > 0.0 and (lower.kind == &"sidewalk_l" or upper.kind == &"sidewalk_r")
		if curb:
			riser_cuts = _cuts_for_side(cuts, 1 if offset > 0.0 else -1)
		_add_vertical(target, positions, rights, offset, low, high, sign, count, start, length, total, riser_cuts, PackedFloat32Array(), footway if curb else PackedFloat32Array())

	var first: Dictionary = bands[0]
	var last: Dictionary = bands[bands.size() - 1]
	_add_vertical(
		surfaces[int(first["surface"])], positions, rights,
		float(first["a"]), -SKIRT_DROP_M, float(first["lift"]), -1.0, count, start, length, total, [], drops, footway if first.kind == &"sidewalk_l" else PackedFloat32Array()
	)
	_add_vertical(
		surfaces[int(last["surface"])], positions, rights,
		float(last["b"]), -SKIRT_DROP_M, float(last["lift"]), 1.0, count, start, length, total, [], drops, footway if last.kind == &"sidewalk_r" else PackedFloat32Array()
	)


static func _add_vertical(
	surface: MeshSurface,
	positions: PackedVector3Array,
	rights: PackedVector3Array,
	offset: float,
	low: float,
	high: float,
	normal_sign: float,
	count: int,
	start: float,
	length: float,
	total: float,
	cuts: Array = [],
	drops: PackedFloat32Array = PackedFloat32Array(),
	footway: PackedFloat32Array = PackedFloat32Array()
) -> void:
	if absf(high - low) <= 0.0001:
		return
	var u := (offset + total * 0.5) / total
	# The skirts keep their drape; a cut curb riser sits on the flat lift, so a
	# split span there uses the constant low value.
	var drape := drops
	for i in count - 1:
		var quad_from := start + length * float(i) / float(count - 1)
		var quad_to := start + length * float(i + 1) / float(count - 1)
		var denom := quad_to - quad_from
		if denom <= 0.000001:
			continue
		for span in _open_spans(quad_from, quad_to, cuts):
			var span_from: float = span.x
			var span_to: float = span.y
			if span_to - span_from <= 0.0001:
				continue
			var t0 := (span_from - quad_from) / denom
			var t1 := (span_to - quad_from) / denom
			var pa := positions[i].lerp(positions[i + 1], t0)
			var pb := positions[i].lerp(positions[i + 1], t1)
			var ra := rights[i].lerp(rights[i + 1], t0)
			var rb := rights[i].lerp(rights[i + 1], t1)
			if ra.length_squared() <= 0.000001:
				ra = rights[i]
			if rb.length_squared() <= 0.000001:
				rb = rights[i + 1]
			ra = ra.normalized()
			rb = rb.normalized()
			var v0 := span_from / TILE_M
			var v1 := span_to / TILE_M
			# A draped skirt drops to the ground under this sample instead of a fixed depth.
			var low0 := minf(low, -drape[i]) if drape.size() == count else low
			var low1 := minf(low, -drape[i + 1]) if drape.size() == count else low
			var p0 := _offset(pa, ra, offset, low0)
			var high0 := lerpf(footway[i], footway[i + 1], t0) if not footway.is_empty() else high
			var high1 := lerpf(footway[i], footway[i + 1], t1) if not footway.is_empty() else high
			if is_equal_approx(high0, low0) and is_equal_approx(high1, low1):
				continue
			var p1 := _offset(pa, ra, offset, high0)
			var p2 := _offset(pb, rb, offset, high1)
			var p3 := _offset(pb, rb, offset, low1)
			var normal := ((ra + rb) * 0.5).normalized() * normal_sign
			surface.add_quad(
				[p0, p1, p2, p3],
				normal,
				[Vector2(u, v0), Vector2(u, v0), Vector2(u, v1), Vector2(u, v1)],
				[Vector2(u, span_from), Vector2(u, span_from), Vector2(u, span_to), Vector2(u, span_to)]
			)


## Raise every sample clear of the ground across the full cross-section (and its neighbours'
## ground, so the terrain between two 0.5 m samples cannot peak through either). Returns, per
## sample, the shallow closure depth over the terrain bed.
static func drape(
	positions: PackedVector3Array, rights: PackedVector3Array, total: float, ground: Callable
) -> PackedFloat32Array:
	var count := positions.size()
	var highest := PackedFloat32Array()
	highest.resize(count)
	var half := total * 0.5 + DRAPE_MARGIN_M
	var steps := maxi(2, int(ceil(half * 2.0 / DRAPE_LATERAL_STEP_M)))
	for i in count:
		var high := -INF
		for k in steps + 1:
			var lateral := -half + half * 2.0 * float(k) / float(steps)
			var p := positions[i] + rights[i] * lateral
			var h := float(ground.call(p.x, p.z))
			high = maxf(high, h)
		highest[i] = high
	var drops := PackedFloat32Array()
	drops.resize(count)
	for i in count:
		var floor_y := highest[i]
		if i > 0:
			floor_y = maxf(floor_y, highest[i - 1])
		if i < count - 1:
			floor_y = maxf(floor_y, highest[i + 1])
		var p := positions[i]
		p.y = maxf(p.y, floor_y + DRAPE_CLEARANCE_M)
		positions[i] = p
		drops[i] = SKIRT_DROP_M
	return drops


## Drop malformed rows once, so the hot loops never re-check types.
static func _clean_cuts(cuts: Array) -> Array:
	var out: Array = []
	for raw in cuts:
		if not (raw is Dictionary):
			continue
		var cut: Dictionary = raw
		var side := int(cut.get("side", 0))
		var start := float(cut.get("start_m", 0.0))
		var finish := float(cut.get("end_m", 0.0))
		if absi(side) != 1 or finish - start <= 0.001:
			continue
		out.append({
			"start_m": minf(start, finish),
			"end_m": maxf(start, finish),
			"side": side,
		})
	return out


static func _cuts_for_side(cuts: Array, side: int) -> Array:
	var out: Array = []
	if side == 0:
		return out
	for raw in cuts:
		var cut: Dictionary = raw
		if int(cut.get("side", 0)) != side:
			continue
		out.append(cut)
	return out


## The parts of [from_d, to_d] that no cut covers, in order. A cut that starts
## exactly on a boundary leaves no zero-length span, and one cut spanning the
## whole quad returns an empty array.
static func _open_spans(from_d: float, to_d: float, cuts: Array) -> Array[Vector2]:
	var spans: Array[Vector2] = [Vector2(from_d, to_d)]
	if cuts.is_empty():
		return spans
	for raw in cuts:
		var cut: Dictionary = raw
		var cut_start := float(cut.get("start_m", 0.0))
		var cut_end := float(cut.get("end_m", 0.0))
		if cut_end <= cut_start:
			continue
		var next: Array[Vector2] = []
		for span in spans:
			if cut_end <= span.x or cut_start >= span.y:
				next.append(span)
				continue
			if cut_start > span.x:
				next.append(Vector2(span.x, minf(cut_start, span.y)))
			if cut_end < span.y:
				next.append(Vector2(maxf(cut_end, span.x), span.y))
		spans = next
		if spans.is_empty():
			return spans
	return spans


static func _offset(position: Vector3, right: Vector3, lateral: float, lift: float) -> Vector3:
	return position + right * lateral + Vector3.UP * (lift + SURFACE_LIFT_M)


static func _add_surface(mesh: ArrayMesh, surface: MeshSurface, surface_name: String) -> void:
	if surface.is_empty():
		return
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface.to_arrays())
	mesh.surface_set_name(mesh.get_surface_count() - 1, surface_name)

## Runs contain only complete stalls. The SVG pair repeats every 12 metres,
## phased on the same arc as travel paint, including across split joints.
static func parking_runs(segment: RoadSegment, cuts: Array, side: int, start: float, end: float) -> Array[Vector2]:
	var runs: Array[Vector2] = []
	if segment.is_bridge or segment.profile.kind != RoadProfile.Kind.STREET:
		return runs
	var lo := start + RoadRoot.CROSSWALK_DEPTH_M if start > 0.0 else 0.0
	var hi := segment.get_length() - (end + RoadRoot.CROSSWALK_DEPTH_M if end > 0.0 else 0.0)
	var phase := segment.uv_origin_m
	for span in _open_spans(lo, hi, _cuts_for_side(cuts, side)):
		var first := ceilf((phase + span.x) / BAY_M) * BAY_M - phase
		var last := floorf((phase + span.y) / BAY_M) * BAY_M - phase
		if last > first:
			runs.append(Vector2(first, last))
	return runs

## A shared transverse frame closes the triangular gap between adjacent chords.
static func junction_samples(network: RoadNetwork, segment: RoadSegment, start: float, end: float,
		rights: PackedVector3Array) -> PackedFloat32Array:
	var counts := [0, 0]
	for i in 2:
		var node := network.get_road_node(segment.start_node_id if i == 0 else segment.end_node_id)
		if node == null:
			continue
		var arms := StreetZones.arms(network, node)
		for arm in arms:
			if arm.profile != null and not arm.profile.is_path():
				counts[i] += 1
		if not StreetHeights.is_joint(node, arms):
			continue
		var other := arms[1] if arms[0] == segment else arms[0]
		var away := other.sample_tangent(0.0) if other.start_node_id == node.id else -other.sample_tangent(other.get_length())
		var k := 0 if i == 0 else rights.size() - 1
		var right := away.cross(Vector3.UP).normalized() * (-1.0 if i == 0 else 1.0)
		if rights[k].dot(right) > 0.98:
			rights[k] = (rights[k] + right).normalized()
	return RoadRoot.crosswalk_bands(segment, start, end, counts[0], counts[1])


static func walk_rise(bands: PackedFloat32Array, station: float) -> float:
	var rise := RoadProfile.CURB_RISE
	for i in [0, 2]:
		if bands[i] < 0.0:
			continue
		# The outermost stripe is inset by 7/44 of the crossing depth.
		var inside := minf(station - bands[i], bands[i + 1] - station)
		rise = minf(rise, RoadProfile.CURB_RISE * clampf(1.0 - inside / 0.48, 0.0, 1.0))
	return rise

## A baked polyline changes tangent at each control point. Spread that
## turn over the surrounding stations so the inner sidewalk never folds
## just because the sample step is shorter than an offset times the turn.
static func smooth_frames(segment: RoadSegment, positions: PackedVector3Array, rights: PackedVector3Array) -> void:
	if segment.control_points.size() <= 2 or segment.is_curve:
		return
	for i in range(1, positions.size() - 1):
		var span := mini(3, mini(i, positions.size() - i - 1))
		var chord := positions[i + span] - positions[i - span]
		if chord.length_squared() > 0.00001:
			rights[i] = chord.cross(Vector3.UP).normalized()
