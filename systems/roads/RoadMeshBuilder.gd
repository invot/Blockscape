class_name RoadMeshBuilder
extends RefCounted
## Extrudes one RoadSegment into an ArrayMesh with up to three named surfaces:
## "asphalt" (UV2 for the lane-marking shader), "sidewalk" (tops, curb risers and
## outer skirts) and "markings" (the strip beside each parking lane that carries the edge line
## and the bay marks). All of it is one layer: the shader paints, no paint floats over the road.
## skills/03-roads-geometry.md §3.
##
## Every quad is wound against an explicit intended normal (MeshSurface), so the
## first triangle of every surface faces the way it should by construction, not by a
## global flip that happens to work for one profile.

const SlabJoin := preload("res://systems/roads/build_mode/bm11_8_r/SlabJoin.gd")

const SAMPLE_STEP_M := 0.5
const BAY_LENGTH_M := 6.2
const BAY_SETBACK_M := 5.0
## Width of the strip with the edge line and the short marks between two bays.
const BAY_MARK_M := 0.95
## Width of a painted line across a street.
const LINE_M := 0.12
## The marks strip reaches this far under its neighbours, or its extra corners leave pinholes.
const SEAM_M := 0.00005
const TILE_M := 8.0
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
	if has_lane_edits(segment):
		return _build_laned_street(network, segment, clean_cuts, trim_start, trim_end, ground, start_raise, end_raise)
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
	var floors := PackedFloat32Array()
	if ground.is_valid():
		drops = drape(positions, rights, total, ground, floors)
	for i in drops.size():
		drops[i] -= positions[i].y
	SlabJoin.ease_ends(network, segment, positions, length / (count - 1), [start, maxf(trim_end, 0.0)], [start_raise, end_raise], floors)
	for i in drops.size():
		drops[i] += positions[i].y
	if not clean_cuts.is_empty():
		SlabJoin.keep_line(mesh, positions, start, length / (count - 1))
	if segment.is_bridge:
		# The skirt of an ordinary road would wall off the whole river.
		drops.clear()

	var footway := PackedFloat32Array()
	if not crossings.is_empty() and (crossings[0] >= 0.0 or crossings[2] >= 0.0):
		for i in count:
			footway.append(walk_rise(crossings, segment.uv_origin_m + start + length * i / (count - 1)))
	var surfaces: Array[MeshSurface] = [MeshSurface.new(), MeshSurface.new(), MeshSurface.new()]
	for band in bands:
		var surface_id := int(band["surface"])
		if surface_id < 0 or surface_id >= surfaces.size():
			continue
		var band_cuts: Array = clean_cuts if surface_id == int(RoadProfile.Surface.SIDEWALK) else []
		var left := float(band.a)
		var right := float(band.b)
		if band.kind == &"parking_l" or band.kind == &"parking_r":
			var side := -1 if band.kind == &"parking_l" else 1
			var runs := parking_runs(segment, clean_cuts, side, start, maxf(trim_end, 0.0), network) if segment.id != &"" else ([] as Array[Vector2])
			if not runs.is_empty():
				if network != null and full_length - start - length < 0.01 and full_length - runs[-1].y < 1.0 and goes_on(network, segment, false):
					runs[-1].y -= LINE_M # the next piece begins its row with the same mark
				var inner := right - BAY_MARK_M if side < 0 else left
				_add_strip(surfaces[RoadProfile.Surface.MARKINGS], segment, positions, rights, inner - SEAM_M, inner + BAY_MARK_M + SEAM_M,
					float(band.lift), total, count, start, length, [], runs)
				if side < 0:
					right = inner
				else:
					left = inner + BAY_MARK_M
		_add_strip(surfaces[surface_id], segment, positions, rights, left, right, float(band.lift), total, count, start, length,
			band_cuts, [], footway if band.kind in [&"sidewalk_l", &"sidewalk_r"] else PackedFloat32Array())
	var asphalt := profile.get_asphalt_span()
	var curb_half := maxf(absf(asphalt[0]), absf(asphalt[1])) if asphalt.size() >= 2 else 0.0
	_add_risers(surfaces, bands, positions, rights, count, start, length, total, drops, clean_cuts, curb_half, footway)

	_add_surface(mesh, surfaces[RoadProfile.Surface.ASPHALT], SURFACE_ASPHALT)
	_add_surface(mesh, surfaces[RoadProfile.Surface.SIDEWALK], SURFACE_SIDEWALK)
	_add_surface(mesh, surfaces[RoadProfile.Surface.MARKINGS], SURFACE_MARKINGS)
	if segment.is_bridge:
		_add_surface(mesh, BridgeStructure.build(positions, rights, total, ground, segment.bridge_style), SURFACE_BRIDGE)
	return mesh


## Marks and visual traffic use the same slots, in arc metres from the node.
## Centre the row between the two junctions and leave the crosswalks clear.
static func parking_centres(start: float, length: float, cuts: Array, side: int) -> PackedFloat32Array:
	var centres := PackedFloat32Array()
	var count := floori((length - 2.0 * BAY_SETBACK_M) / BAY_LENGTH_M)
	var first := start + (length - (count - 1) * BAY_LENGTH_M) * 0.5
	var side_cuts := _cuts_for_side(cuts, side)
	for i in maxi(0, count):
		var d := first + i * BAY_LENGTH_M
		var free := true
		for cut in side_cuts:
			if d + BAY_LENGTH_M * 0.5 >= cut.start_m and d - BAY_LENGTH_M * 0.5 <= cut.end_m:
				free = false
				break
		if free:
			centres.append(d)
	return centres


## The slots of one side of a street: what the marks frame and where RoadTraffic parks. At a joint
## (StreetHeights.is_joint) the street only goes on in another piece, so the row does too.
static func parking_slots(segment: RoadSegment, cuts: Array, side: int, start: float, end: float,
		network: RoadNetwork = null) -> PackedFloat32Array:
	if segment.is_bridge or segment.profile.kind != RoadProfile.Kind.STREET:
		return PackedFloat32Array()
	var parking := segment.profile.parking_l if side < 0 else segment.profile.parking_r
	if parking == RoadProfile.Parking.NONE:
		return PackedFloat32Array()
	var length := segment.get_length() - start - end
	if network != null:
		# parking_centres() keeps BAY_SETBACK_M free at both ends; give it back where a row goes on.
		if goes_on(network, segment, true):
			start -= BAY_SETBACK_M
			length += BAY_SETBACK_M
		if goes_on(network, segment, false):
			length += BAY_SETBACK_M
	var centres := parking_centres(start, length, cuts, side)
	var rows := _lane_rows(segment.lane_edits, side)
	if rows.is_empty() or centres.is_empty():
		return centres
	# Added lanes (CR-212): a bay another lane is drawn over is lost.
	var kept := PackedFloat32Array()
	for centre in centres:
		var from_m := centre - BAY_LENGTH_M * 0.5
		var to_m := centre + BAY_LENGTH_M * 0.5
		var lost := false
		for raw in rows:
			var row: Dictionary = raw
			if to_m > float(row.get("from_m", 0.0)) + 0.001 and from_m < float(row.get("to_m", row.get("from_m", 0.0))) - 0.001:
				lost = true
				break
		if not lost:
			kept.append(centre)
	return kept


## True where the next piece of the same street follows with nothing else at the node.
static func goes_on(network: RoadNetwork, segment: RoadSegment, at_start: bool) -> bool:
	var node := network.get_road_node(segment.start_node_id if at_start else segment.end_node_id)
	return node != null and node.segment_ids.size() == 2 and StreetHeights.is_joint(node, StreetZones.arms(network, node))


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
		if not parking.is_empty():
			spans = _bay_spans(quad_from, quad_to, parking)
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
			var tex := [Vector2(ua, v0), Vector2(ub, v0), Vector2(ub, v1), Vector2(ua, v1)]
			for run in parking:
				if span_from > run.x - LINE_M * 0.75 and span_to < run.y + LINE_M * 0.75:
					# UV.x < -0.5 says that bays are here, UV.y how far along their row.
					tex = [Vector2(-2.0, span_from - run.x), Vector2(-1.0, span_from - run.x),
						Vector2(-1.0, span_to - run.x), Vector2(-2.0, span_to - run.x)]
					break
			var lift0 := lerpf(footway[i], footway[i + 1], t0) if not footway.is_empty() else lift
			var lift1 := lerpf(footway[i], footway[i + 1], t1) if not footway.is_empty() else lift
			var p0 := _offset(pa, ra, a, lift0)
			var p1 := _offset(pa, ra, b, lift0)
			var p2 := _offset(pb, rb, b, lift1)
			var p3 := _offset(pb, rb, a, lift1)
			surface.add_quad(
				[p0, p1, p2, p3],
				Vector3.UP,
				tex,
				[Vector2(ua, w0), Vector2(ub, w0), Vector2(ub, w1), Vector2(ua, w1)]
			)


## The pieces of one quad, cut at every mark so that no piece crosses the end of a row.
static func _bay_spans(from: float, to: float, runs: Array[Vector2]) -> Array[Vector2]:
	var stops: Array[float] = [from, to]
	for run in runs:
		if run.y + LINE_M < from or run.x - LINE_M > to:
			continue
		var marks: Array[float] = [run.x - LINE_M * 0.5, run.y + LINE_M * 0.5]
		for k in roundi((run.y - run.x) / BAY_LENGTH_M) + 1:
			marks.append(run.x + k * BAY_LENGTH_M)
		stops.append_array(marks.filter(func(at: float) -> bool: return at > from and at < to))
	stops.sort()
	var out: Array[Vector2] = []
	for i in stops.size() - 1:
		out.append(Vector2(stops[i], stops[i + 1]))
	return out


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
## sample, how far below the road the lowest ground under it lies, plus SKIRT_DROP_M: where the
## road stands high the kerb goes down to the ground as a wall (BM11.8, as before the merge).
static func drape(
	positions: PackedVector3Array, rights: PackedVector3Array, total: float, ground: Callable,
	floors: PackedFloat32Array = PackedFloat32Array()
) -> PackedFloat32Array:
	var count := positions.size()
	var highest := PackedFloat32Array()
	var lowest := PackedFloat32Array()
	highest.resize(count)
	lowest.resize(count)
	var half := total * 0.5 + DRAPE_MARGIN_M
	var steps := maxi(2, int(ceil(half * 2.0 / DRAPE_LATERAL_STEP_M)))
	for i in count:
		var high := -INF
		var low := INF
		for k in steps + 1:
			var lateral := -half + half * 2.0 * float(k) / float(steps)
			var p := positions[i] + rights[i] * lateral
			var h := float(ground.call(p.x, p.z))
			high = maxf(high, h)
			low = minf(low, h)
		highest[i] = high
		lowest[i] = low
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
		floors.append(floor_y + DRAPE_CLEARANCE_M)
		drops[i] = p.y - lowest[i] + SKIRT_DROP_M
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
	if surface.custom0s.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface.to_arrays())
	else:
		# CUSTOM0 carries the station's added-lane widths in metres (CR-212).
		var format := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface.to_arrays(), [], {}, format)
	mesh.surface_set_name(mesh.get_surface_count() - 1, surface_name)

## Stretches of neighbouring slots, from the first mark to the last.
static func parking_runs(segment: RoadSegment, cuts: Array, side: int, start: float, end: float,
		network: RoadNetwork = null) -> Array[Vector2]:
	var runs: Array[Vector2] = []
	for centre in parking_slots(segment, cuts, side, start, end, network):
		var from := centre - BAY_LENGTH_M * 0.5
		if not runs.is_empty() and absf(runs[-1].y - from) < 0.01:
			runs[-1].y = from + BAY_LENGTH_M
		else:
			runs.append(Vector2(from, from + BAY_LENGTH_M))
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


# --- Added lanes (CR-212) ----------------------------------------------------


## Rows that draw an added lane on `side`: positive length and width.
static func _lane_rows(edits: Array, side: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in edits:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if int(row.get("side", 0)) != side:
			continue
		var from_m := float(row.get("from_m", 0.0))
		var to_m := float(row.get("to_m", from_m))
		if to_m - from_m <= 0.001:
			continue
		var width := _row_widths(row)
		if width.y <= 0.001:
			continue
		out.append(row)
	return out


static func _row_widths(row: Dictionary) -> Vector2:
	var w0 := float(row.get("width_from", row.get("width", 0.0)))
	var w1 := float(row.get("width_to", row.get("width", w0)))
	return Vector2(w0, w1)


static func has_lane_edits(segment: RoadSegment) -> bool:
	if segment == null or segment.profile == null or segment.profile.is_path():
		return false
	if segment.lane_edits.is_empty():
		return false
	return not _lane_rows(segment.lane_edits, 1).is_empty() or not _lane_rows(segment.lane_edits, -1).is_empty()


static func _lane_width_at(rows: Array, station: float) -> float:
	var best := 0.0
	for raw in rows:
		var row: Dictionary = raw
		var from_m := float(row.get("from_m", 0.0))
		var to_m := float(row.get("to_m", from_m))
		if station < from_m - 0.0001 or station > to_m + 0.0001:
			continue
		var u := clampf((station - from_m) / maxf(to_m - from_m, 0.0001), 0.0, 1.0)
		var width := _row_widths(row)
		best = maxf(best, lerpf(width.x, width.y, u))
	return best


## How far the section widens when these lane rows are drawn: each side gives up
## its parking strip first and moves its kerb outward by what is left. `wide_total`
## is the width the shader and the mesh use to normalise lateral coordinates.
static func lane_metrics(profile: RoadProfile, edits: Array) -> Dictionary:
	var out := {"draws": false, "widen_r": 0.0, "widen_l": 0.0, "wide_total": 0.0, "base_total": 0.0}
	if profile == null or profile.is_path():
		return out
	var base_total := profile.get_total_width()
	out["base_total"] = base_total
	out["wide_total"] = base_total
	if edits.is_empty():
		return out
	var max_r := 0.0
	for row in _lane_rows(edits, 1):
		var wr := _row_widths(row)
		max_r = maxf(max_r, maxf(wr.x, wr.y))
	var max_l := 0.0
	for row in _lane_rows(edits, -1):
		var wl := _row_widths(row)
		max_l = maxf(max_l, maxf(wl.x, wl.y))
	if max_r <= 0.001 and max_l <= 0.001:
		return out
	var widen_r := maxf(0.0, max_r - RoadProfile.parking_span(profile.parking_r))
	var widen_l := maxf(0.0, max_l - RoadProfile.parking_span(profile.parking_l))
	out["draws"] = true
	out["widen_r"] = widen_r
	out["widen_l"] = widen_l
	out["wide_total"] = base_total + widen_r + widen_l
	return out


static func _filled(value: float, count: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(count)
	out.fill(value)
	return out


static func _laned_custom(custom0: PackedFloat32Array, i: int, i1: int, t: float) -> Vector4:
	var a := i * 4
	var b := i1 * 4
	return Vector4(
		lerpf(custom0[a], custom0[b], t), lerpf(custom0[a + 1], custom0[b + 1], t),
		lerpf(custom0[a + 2], custom0[b + 2], t), lerpf(custom0[a + 3], custom0[b + 3], t))


## One strip whose left and right edges may move from station to station (CR-212).
## UV2.x stays (lateral + wide_total / 2) / wide_total, so the shader recovers true
## metres with road_width = wide_total; CUSTOM0 carries the lane widths per vertex.
static func _laned_strip(
	surface: MeshSurface,
	segment: RoadSegment,
	positions: PackedVector3Array,
	rights: PackedVector3Array,
	stations: PackedFloat32Array,
	left_at: PackedFloat32Array,
	right_at: PackedFloat32Array,
	lift_at: PackedFloat32Array,
	wide_total: float,
	count: int,
	custom0: PackedFloat32Array,
	cuts: Array = [],
	runs: Array[Vector2] = [],
	inactive_at: PackedByteArray = PackedByteArray()
) -> void:
	for i in count - 1:
		if not inactive_at.is_empty() and (inactive_at[i] == 0 or inactive_at[i + 1] == 0):
			continue
		var quad_from := stations[i]
		var quad_to := stations[i + 1]
		var denom := quad_to - quad_from
		if denom <= 0.000001:
			continue
		var spans: Array[Vector2]
		if not cuts.is_empty():
			spans = _open_spans(quad_from, quad_to, cuts)
		elif not runs.is_empty():
			spans = _bay_spans(quad_from, quad_to, runs)
		else:
			spans = [Vector2(quad_from, quad_to)]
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
			var left0 := lerpf(left_at[i], left_at[i + 1], t0)
			var right0 := lerpf(right_at[i], right_at[i + 1], t0)
			var left1 := lerpf(left_at[i], left_at[i + 1], t1)
			var right1 := lerpf(right_at[i], right_at[i + 1], t1)
			var lift0 := lerpf(lift_at[i], lift_at[i + 1], t0)
			var lift1 := lerpf(lift_at[i], lift_at[i + 1], t1)
			var p0 := _offset(pa, ra, left0, lift0)
			var p1 := _offset(pa, ra, right0, lift0)
			var p2 := _offset(pb, rb, right1, lift1)
			var p3 := _offset(pb, rb, left1, lift1)
			var u_left0 := (left0 + wide_total * 0.5) / wide_total
			var u_right0 := (right0 + wide_total * 0.5) / wide_total
			var u_left1 := (left1 + wide_total * 0.5) / wide_total
			var u_right1 := (right1 + wide_total * 0.5) / wide_total
			var w0 := segment.uv_origin_m + span_from
			var w1 := segment.uv_origin_m + span_to
			var v0 := w0 / TILE_M
			var v1 := w1 / TILE_M
			var tex := [Vector2(u_left0, v0), Vector2(u_right0, v0), Vector2(u_right1, v1), Vector2(u_left1, v1)]
			for run in runs:
				if span_from > run.x - LINE_M * 0.75 and span_to < run.y + LINE_M * 0.75:
					tex = [Vector2(-2.0, span_from - run.x), Vector2(-1.0, span_from - run.x),
						Vector2(-1.0, span_to - run.x), Vector2(-2.0, span_to - run.x)]
					break
			var uv2 := [Vector2(u_left0, w0), Vector2(u_right0, w0), Vector2(u_right1, w1), Vector2(u_left1, w1)]
			var c0 := _laned_custom(custom0, i, i + 1, t0)
			var c1 := _laned_custom(custom0, i, i + 1, t1)
			surface.add_quad([p0, p1, p2, p3], Vector3.UP, tex, uv2, [c0, c0, c1, c1])


## A vertical face (kerb, median kerb or outer skirt) whose offset and height may
## move with the station.
static func _laned_vertical(
	surface: MeshSurface,
	positions: PackedVector3Array,
	rights: PackedVector3Array,
	stations: PackedFloat32Array,
	offset_at: PackedFloat32Array,
	low_at: PackedFloat32Array,
	high_at: PackedFloat32Array,
	normal_sign: float,
	wide_total: float,
	count: int,
	custom0: PackedFloat32Array,
	cuts: Array = []
) -> void:
	for i in count - 1:
		var quad_from := stations[i]
		var quad_to := stations[i + 1]
		var denom := quad_to - quad_from
		if denom <= 0.000001:
			continue
		var spans: Array[Vector2] = []
		if cuts.is_empty():
			spans.append(Vector2(quad_from, quad_to))
		else:
			spans = _open_spans(quad_from, quad_to, cuts)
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
			var off0 := lerpf(offset_at[i], offset_at[i + 1], t0)
			var off1 := lerpf(offset_at[i], offset_at[i + 1], t1)
			var low0 := lerpf(low_at[i], low_at[i + 1], t0)
			var low1 := lerpf(low_at[i], low_at[i + 1], t1)
			var high0 := lerpf(high_at[i], high_at[i + 1], t0)
			var high1 := lerpf(high_at[i], high_at[i + 1], t1)
			if is_equal_approx(high0, low0) and is_equal_approx(high1, low1):
				continue
			var p0 := _offset(pa, ra, off0, low0)
			var p1 := _offset(pa, ra, off0, high0)
			var p2 := _offset(pb, rb, off1, high1)
			var p3 := _offset(pb, rb, off1, low1)
			var u0 := (off0 + wide_total * 0.5) / wide_total
			var u1 := (off1 + wide_total * 0.5) / wide_total
			var v0 := span_from / TILE_M
			var v1 := span_to / TILE_M
			var normal := ((ra + rb) * 0.5).normalized() * normal_sign
			var c0 := _laned_custom(custom0, i, i + 1, t0)
			var c1 := _laned_custom(custom0, i, i + 1, t1)
			surface.add_quad(
				[p0, p1, p2, p3], normal,
				[Vector2(u0, v0), Vector2(u0, v0), Vector2(u1, v1), Vector2(u1, v1)],
				[Vector2(u0, span_from), Vector2(u0, span_from), Vector2(u1, span_to), Vector2(u1, span_to)],
				[c0, c0, c1, c1]
			)


## Draws a street that has added lanes: the added strip is asphalt beside the
## existing travel lanes, the parking bays under it are gone, the taper follows the
## row widths and the kerb and sidewalk move outward by whatever exceeds the old
## asphalt edge. Roads without lane edits never enter this path, so their mesh is
## unchanged to the byte.
static func _build_laned_street(network: RoadNetwork, segment: RoadSegment, clean_cuts: Array,
		trim_start: float, trim_end: float, ground: Callable, start_raise: float, end_raise: float) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var profile := segment.profile
	var bands := profile.get_bands()
	if bands.is_empty():
		return mesh
	var base_total := profile.get_total_width()
	var metrics := lane_metrics(profile, segment.lane_edits)
	var wide_total := maxf(float(metrics.get("wide_total", base_total)), 0.5)
	var full_length := segment.get_length()
	if full_length <= 0.01:
		return mesh
	var start := maxf(trim_start, 0.0)
	var length := full_length - start - maxf(trim_end, 0.0)
	if length <= MIN_TRIMMED_LENGTH_M:
		return mesh
	var count := maxi(2, int(ceil(length / SAMPLE_STEP_M)) + 1)
	var stations := PackedFloat32Array()
	stations.resize(count)
	var positions := PackedVector3Array()
	var rights := PackedVector3Array()
	for i in count:
		var distance := start + length * float(i) / float(count - 1)
		stations[i] = distance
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
			var along := float(i) / float(count - 1)
			var raised := positions[i]
			raised.y += lerpf(start_raise, end_raise, along)
			positions[i] = raised
	var floors := PackedFloat32Array()
	if ground.is_valid():
		drops = drape(positions, rights, wide_total, ground, floors)
	for i in drops.size():
		drops[i] -= positions[i].y
	SlabJoin.ease_ends(network, segment, positions, length / float(count - 1), [start, maxf(trim_end, 0.0)], [start_raise, end_raise], floors)
	for i in drops.size():
		drops[i] += positions[i].y
	if not clean_cuts.is_empty():
		SlabJoin.keep_line(mesh, positions, start, length / float(count - 1))
	if segment.is_bridge:
		drops.clear()
	var footway := PackedFloat32Array()
	if not crossings.is_empty() and (crossings[0] >= 0.0 or crossings[2] >= 0.0):
		for i in count:
			footway.append(walk_rise(crossings, segment.uv_origin_m + start + length * i / float(count - 1)))
	var rows_r := _lane_rows(segment.lane_edits, 1)
	var rows_l := _lane_rows(segment.lane_edits, -1)
	var asphalt := profile.get_asphalt_span()
	if asphalt.size() < 2:
		return mesh
	var lo := asphalt[0]
	var hi := asphalt[1]
	var park_r := RoadProfile.parking_span(profile.parking_r)
	var park_l := RoadProfile.parking_span(profile.parking_l)
	var travel_l := lo + park_l
	var travel_r := hi - park_r
	var sidewalk_l := profile.sidewalk_l
	var sidewalk_r := profile.sidewalk_r
	var wr := PackedFloat32Array(); wr.resize(count)
	var wl := PackedFloat32Array(); wl.resize(count)
	var edge_l := PackedFloat32Array(); edge_l.resize(count)
	var edge_r := PackedFloat32Array(); edge_r.resize(count)
	var custom0 := PackedFloat32Array(); custom0.resize(count * 4)
	var kerb_lift := PackedFloat32Array(); kerb_lift.resize(count)
	for i in count:
		var at := stations[i]
		wr[i] = _lane_width_at(rows_r, at)
		wl[i] = _lane_width_at(rows_l, at)
		var dr := maxf(0.0, wr[i] - park_r)
		var dl := maxf(0.0, wl[i] - park_l)
		edge_r[i] = hi + dr
		edge_l[i] = lo - dl
		custom0[i * 4] = dr
		custom0[i * 4 + 1] = dl
		custom0[i * 4 + 2] = wr[i]
		custom0[i * 4 + 3] = wl[i]
		kerb_lift[i] = footway[i] if footway.size() == count else RoadProfile.CURB_RISE
	var zero_lift := _filled(0.0, count)
	var left_inactive := PackedByteArray(); left_inactive.resize(count)
	var right_inactive := PackedByteArray(); right_inactive.resize(count)
	for i in count:
		left_inactive[i] = 1 if wl[i] <= 0.001 else 0
		right_inactive[i] = 1 if wr[i] <= 0.001 else 0
	var surfaces: Array[MeshSurface] = [MeshSurface.new(), MeshSurface.new(), MeshSurface.new()]
	var sidewalk_surface := surfaces[RoadProfile.Surface.SIDEWALK]
	var asphalt_surface := surfaces[RoadProfile.Surface.ASPHALT]
	var markings_surface := surfaces[RoadProfile.Surface.MARKINGS]

	# Left side: sidewalk, parking strip where no lane covers it, then added asphalt.
	if sidewalk_l > 0.001:
		var sl_left := PackedFloat32Array(); sl_left.resize(count)
		var sl_right := PackedFloat32Array(); sl_right.resize(count)
		for i in count:
			sl_left[i] = edge_l[i] - sidewalk_l
			sl_right[i] = edge_l[i]
		_laned_strip(sidewalk_surface, segment, positions, rights, stations, sl_left, sl_right, kerb_lift,
			wide_total, count, custom0, _cuts_for_side(clean_cuts, -1))
	if park_l > 0.001:
		var left_runs := parking_runs(segment, clean_cuts, -1, start, maxf(trim_end, 0.0), network)
		if not left_runs.is_empty() and network != null and full_length - start - length < 0.01 and full_length - left_runs[-1].y < 1.0 and goes_on(network, segment, true):
			left_runs[-1].y -= LINE_M
		var ml_left := _filled(travel_l - BAY_MARK_M - SEAM_M, count)
		var ml_right := _filled(travel_l + SEAM_M, count)
		_laned_strip(markings_surface, segment, positions, rights, stations, ml_left, ml_right, zero_lift,
			wide_total, count, custom0, [], left_runs, left_inactive)
	var la_left := PackedFloat32Array(); la_left.resize(count)
	var la_right := PackedFloat32Array(); la_right.resize(count)
	for i in count:
		la_left[i] = edge_l[i]
		la_right[i] = travel_l - (BAY_MARK_M if park_l > 0.001 and left_inactive[i] == 1 else 0.0)
	_laned_strip(asphalt_surface, segment, positions, rights, stations, la_left, la_right, zero_lift,
		wide_total, count, custom0)

	# Same-direction lanes and the median keep their place in the middle.
	var kept_bands: Array[Dictionary] = []
	for band in bands:
		var kind := StringName(str(band.get("kind", &"")))
		if kind not in [&"lanes_back", &"median", &"lanes_fwd"]:
			continue
		kept_bands.append(band)
		var ca := _filled(float(band.get("a", 0.0)), count)
		var cb := _filled(float(band.get("b", 0.0)), count)
		var cl := _filled(float(band.get("lift", 0.0)), count)
		var surface_id := int(band.get("surface", 0))
		if surface_id < 0 or surface_id >= surfaces.size():
			continue
		var band_cuts: Array = clean_cuts if surface_id == int(RoadProfile.Surface.SIDEWALK) else []
		_laned_strip(surfaces[surface_id], segment, positions, rights, stations, ca, cb, cl, wide_total, count, custom0, band_cuts)

	# Right side: parking strip where no lane covers it, added asphalt, sidewalk.
	if park_r > 0.001:
		var right_runs := parking_runs(segment, clean_cuts, 1, start, maxf(trim_end, 0.0), network)
		if not right_runs.is_empty() and network != null and full_length - start - length < 0.01 and full_length - right_runs[-1].y < 1.0 and goes_on(network, segment, false):
			right_runs[-1].y -= LINE_M
		var mr_left := _filled(travel_r - SEAM_M, count)
		var mr_right := _filled(travel_r + BAY_MARK_M + SEAM_M, count)
		_laned_strip(markings_surface, segment, positions, rights, stations, mr_left, mr_right, zero_lift,
			wide_total, count, custom0, [], right_runs, right_inactive)
	var ra_left := PackedFloat32Array(); ra_left.resize(count)
	var ra_right := PackedFloat32Array(); ra_right.resize(count)
	for i in count:
		ra_left[i] = travel_r + (BAY_MARK_M if park_r > 0.001 and right_inactive[i] == 1 else 0.0)
		ra_right[i] = edge_r[i]
	_laned_strip(asphalt_surface, segment, positions, rights, stations, ra_left, ra_right, zero_lift,
		wide_total, count, custom0)
	if sidewalk_r > 0.001:
		var sr_left := PackedFloat32Array(); sr_left.resize(count)
		var sr_right := PackedFloat32Array(); sr_right.resize(count)
		for i in count:
			sr_left[i] = edge_r[i]
			sr_right[i] = edge_r[i] + sidewalk_r
		_laned_strip(sidewalk_surface, segment, positions, rights, stations, sr_left, sr_right, kerb_lift,
			wide_total, count, custom0, _cuts_for_side(clean_cuts, 1))

	# Kerbs, median kerbs and outer skirts.
	for k in kept_bands.size() - 1:
		var lower: Dictionary = kept_bands[k]
		var upper: Dictionary = kept_bands[k + 1]
		var lift_a := float(lower.get("lift", 0.0))
		var lift_b := float(upper.get("lift", 0.0))
		if absf(lift_a - lift_b) <= 0.0001:
			continue
		var offset := float(lower.get("b", 0.0))
		var low := minf(lift_a, lift_b)
		var high := maxf(lift_a, lift_b)
		var sign := 1.0 if lift_b < lift_a else -1.0
		var target := sidewalk_surface
		if int(lower.get("surface", 0)) != int(RoadProfile.Surface.SIDEWALK) and int(upper.get("surface", 0)) != int(RoadProfile.Surface.SIDEWALK):
			target = asphalt_surface
		_laned_vertical(target, positions, rights, stations, _filled(offset, count), _filled(low, count), _filled(high, count), sign, wide_total, count, custom0)
	if sidewalk_l > 0.001:
		_laned_vertical(sidewalk_surface, positions, rights, stations, edge_l, _filled(0.0, count), kerb_lift, 1.0, wide_total, count, custom0, _cuts_for_side(clean_cuts, -1))
	if sidewalk_r > 0.001:
		_laned_vertical(sidewalk_surface, positions, rights, stations, edge_r, _filled(0.0, count), kerb_lift, -1.0, wide_total, count, custom0, _cuts_for_side(clean_cuts, 1))
	var skirt_low := PackedFloat32Array(); skirt_low.resize(count)
	for i in count:
		skirt_low[i] = minf(-SKIRT_DROP_M, -drops[i]) if drops.size() == count else -SKIRT_DROP_M
	var outer_l := _filled(edge_l[0] if count > 0 else lo, count)
	var outer_r := _filled(edge_r[0] if count > 0 else hi, count)
	if sidewalk_l > 0.001:
		for i in count:
			outer_l[i] = edge_l[i] - sidewalk_l
		_laned_vertical(sidewalk_surface, positions, rights, stations, outer_l, skirt_low, kerb_lift, -1.0, wide_total, count, custom0)
	else:
		_laned_vertical(asphalt_surface, positions, rights, stations, edge_l, skirt_low, zero_lift, -1.0, wide_total, count, custom0)
	if sidewalk_r > 0.001:
		for i in count:
			outer_r[i] = edge_r[i] + sidewalk_r
		_laned_vertical(sidewalk_surface, positions, rights, stations, outer_r, skirt_low, kerb_lift, 1.0, wide_total, count, custom0)
	else:
		_laned_vertical(asphalt_surface, positions, rights, stations, edge_r, skirt_low, zero_lift, 1.0, wide_total, count, custom0)

	_add_surface(mesh, surfaces[RoadProfile.Surface.ASPHALT], SURFACE_ASPHALT)
	_add_surface(mesh, surfaces[RoadProfile.Surface.SIDEWALK], SURFACE_SIDEWALK)
	_add_surface(mesh, surfaces[RoadProfile.Surface.MARKINGS], SURFACE_MARKINGS)
	if segment.is_bridge:
		_add_surface(mesh, BridgeStructure.build(positions, rights, wide_total, ground, segment.bridge_style), SURFACE_BRIDGE)
	return mesh
