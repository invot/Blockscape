class_name TerrainDrape
extends RefCounted
## Lays the blueprint overlay ON the rendered terrain instead of stretching flat triangles
## between lifted corner points (a lot over a bump used to vanish in patches).
##
## The terrain mesh (`TerrainMeshBuilder`) is a regular lattice of `step`-metre quads from
## `origin`, each split on its (x0,z0)-(x1,z1) diagonal, with vertex heights sampled from the
## heightmap. So:
##
## * `height_at()` returns the MESH surface (the plane of the terrain triangle under the
##   point) plus the sampler's lift, matching what is drawn rather than the finer heightmap;
## * `drape_fill()` keeps a flat triangle whole while the ground under it (every corner of
##   every terrain quad it touches) lies within `CLEARANCE_M` below / `FLOAT_M` above its plane, and otherwise bisects its
##   longest edge, down to `MIN_SPAN` quads;
## * `drape_segment()` splits a line where it crosses the lattice's x, z and diagonal lines
##   and keeps only the points a straight chord cannot skip within the same tolerances.
##
## Flat or evenly sloping ground keeps the original triangle count; only bends pay. The
## tolerance is deliberately coarser than quad-scale noise (hills presets carry ~0.3 m of it):
## `PlanOverlay` draws these layers with a small view-ray depth pull that covers the residual,
## while the fill stays depth-tested so real hills and buildings in front still hide it.

## A kept-flat piece may pass at most this far below the lifted ground surface.
const CLEARANCE_M := 0.30
## ...and float at most this far above it.
const FLOAT_M := 0.60
## Bisection stops once a triangle's bounds span fewer lattice quads than this.
const MIN_SPAN := 0.4
const MAX_DEPTH := 24

var step: float = 1.0
var origin: Vector2 = Vector2.ZERO
var _sample: Callable
var _size: int = 0
var _grid := PackedFloat32Array()
var _cache: Dictionary = {}
var _samples: int = 0
## Draped results by input, kept for one build generation so a rebuild after a lot edit only
## drapes what changed (`begin_build()` rotates them). Valid while the terrain is unchanged:
## the owner makes a new drape when it changes.
var _fills: Dictionary = {}
var _previous_fills: Dictionary = {}
var _segments: Dictionary = {}
var _previous_segments: Dictionary = {}
var _fill_hits: int = 0


## `sample(x, z)` is the lifted heightmap height (`TerrainService.get_height_at() + lift`);
## `lattice_step` / `lattice_origin` describe the terrain mesh grid and `lattice_size` its
## vertices per side (0 = unbounded; heights then cache in a Dictionary).
func _init(sample: Callable, lattice_step: float, lattice_origin: Vector2, lattice_size: int = 0) -> void:
	_sample = sample
	step = maxf(lattice_step, 0.01)
	origin = lattice_origin
	_size = maxi(lattice_size, 0)
	if _size > 0:
		_grid.resize(_size * _size)
		_grid.fill(NAN)


## A height Callable for `OverlayLayers.build()`; the builder recognises it and drapes.
func callable() -> Callable:
	return Callable(self, "height_at")


## The lifted height of the rendered terrain mesh at a world XZ.
func height_at(x: float, z: float) -> float:
	var u := (x - origin.x) / step
	var v := (z - origin.y) / step
	var i := floori(u)
	var j := floori(v)
	var fu := u - float(i)
	var fv := v - float(j)
	var ha := _lattice(i, j)
	var hc := _lattice(i + 1, j + 1)
	if fu >= fv:
		var hd := _lattice(i + 1, j)
		return ha + fu * (hd - ha) + fv * (hc - hd)
	var hb := _lattice(i, j + 1)
	return ha + fv * (hb - ha) + fu * (hc - hb)


## How many distinct lattice heights were sampled (a cost probe for tests).
func get_sample_count() -> int:
	return _samples


## Starts a build generation: results used since the last call stay cached, the rest go.
func begin_build() -> void:
	_previous_fills = _fills
	_fills = {}
	_previous_segments = _segments
	_segments = {}


## How many `drape_fill()` calls were answered from the cache (a cost probe for tests).
func get_fill_hits() -> int:
	return _fill_hits


## The draped mesh of polygon `ccw` triangulated as `triangles`: `[vertices, indices]`, with
## indices not yet winding-corrected. Cached by polygon.
func drape_fill(ccw: PackedVector2Array, triangles: PackedInt32Array) -> Array:
	var hit: Variant = _fills.get(ccw)
	if hit == null:
		hit = _previous_fills.get(ccw)
	if hit != null:
		_fill_hits += 1
		_fills[ccw] = hit
		return hit
	var leaves := PackedVector2Array()
	var heights: Dictionary = {}
	for point in ccw:
		heights[point] = height_at(point.x, point.y)
	for index in range(0, triangles.size() - 2, 3):
		var a := ccw[triangles[index]]
		var b := ccw[triangles[index + 1]]
		var c := ccw[triangles[index + 2]]
		_triangle(a, b, c, heights[a], heights[b], heights[c], 0, leaves, heights)
	var built := _stitch(leaves, heights)
	_fills[ccw] = built
	return built


## Leaf triangles -> one shared-vertex mesh without T-junctions. A neighbour bisected along a
## shared edge leaves its midpoint on this leaf's edge; a straight edge there would open a
## crack that shows the ground from an oblique view. Every such point is a dyadic midpoint of
## the edge (both sides split the same parent edges), so it is found by recursive midpoint
## lookup, and the leaf is fanned from its centroid through it.
func _stitch(leaves: PackedVector2Array, heights: Dictionary) -> Array:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var index_of: Dictionary = {}
	for leaf in range(0, leaves.size() - 2, 3):
		var a := leaves[leaf]
		var b := leaves[leaf + 1]
		var c := leaves[leaf + 2]
		var ring := PackedVector2Array([a])
		_edge_points(a, b, heights, ring, 0)
		ring.append(b)
		_edge_points(b, c, heights, ring, 0)
		ring.append(c)
		_edge_points(c, a, heights, ring, 0)
		if ring.size() == 3:
			indices.append(_vertex(a, heights, vertices, index_of))
			indices.append(_vertex(b, heights, vertices, index_of))
			indices.append(_vertex(c, heights, vertices, index_of))
			continue
		var centre := vertices.size()
		var mid := (a + b + c) / 3.0
		vertices.append(Vector3(mid.x, (float(heights[a]) + float(heights[b]) + float(heights[c])) / 3.0, mid.y))
		for index in ring.size():
			indices.append(centre)
			indices.append(_vertex(ring[index], heights, vertices, index_of))
			indices.append(_vertex(ring[(index + 1) % ring.size()], heights, vertices, index_of))
	return [vertices, indices]


func _edge_points(p: Vector2, q: Vector2, heights: Dictionary, ring: PackedVector2Array, depth: int) -> void:
	if depth > MAX_DEPTH:
		return
	var m := (p + q) * 0.5
	# Coincident or one-float-apart corners: the midpoint rounds back onto an end, which is
	# always known, so without this every level would recurse into itself twice and one
	# edge would emit 2^24 points (hundreds of MB, a freeze or an out-of-memory crash).
	if m == p or m == q or not heights.has(m):
		return
	_edge_points(p, m, heights, ring, depth + 1)
	ring.append(m)
	_edge_points(m, q, heights, ring, depth + 1)


static func _vertex(p: Vector2, heights: Dictionary, vertices: PackedVector3Array, index_of: Dictionary) -> int:
	var known: Variant = index_of.get(p)
	if known != null:
		return int(known)
	var index := vertices.size()
	vertices.append(Vector3(p.x, float(heights[p]), p.y))
	index_of[p] = index
	return index


## The points of segment `a -> b` on the terrain, endpoints included.
func drape_segment(a: Vector2, b: Vector2) -> PackedVector3Array:
	var key := Rect2(a, b - a)
	var hit: Variant = _segments.get(key)
	if hit == null:
		hit = _previous_segments.get(key)
	if hit != null:
		_segments[key] = hit
		return hit
	var built := _drape_segment(a, b)
	_segments[key] = built
	return built


func _drape_segment(a: Vector2, b: Vector2) -> PackedVector3Array:
	var ts := PackedFloat32Array([0.0, 1.0])
	_crossings(a, b, ts)
	ts.sort()
	var points := PackedVector3Array()
	var last := -1.0
	for t in ts:
		if t - last <= 0.000001:
			continue
		last = t
		var p := a.lerp(b, t)
		points.append(Vector3(p.x, height_at(p.x, p.y), p.y))
	return _simplify(points)


# --- triangles ---------------------------------------------------------------------------

func _triangle(
	a: Vector2, b: Vector2, c: Vector2, ha: float, hb: float, hc: float, depth: int,
	leaves: PackedVector2Array, heights: Dictionary
) -> void:
	var span := maxf(
		maxf(a.x, maxf(b.x, c.x)) - minf(a.x, minf(b.x, c.x)),
		maxf(a.y, maxf(b.y, c.y)) - minf(a.y, minf(b.y, c.y))
	) / step
	if depth >= MAX_DEPTH or span < MIN_SPAN or _fits(a, b, c, ha, hb, hc):
		leaves.append(a)
		leaves.append(b)
		leaves.append(c)
		return
	# Longest-edge bisection keeps the children well shaped; the midpoint lands on the ground.
	var ab := a.distance_squared_to(b)
	var bc := b.distance_squared_to(c)
	var ca := c.distance_squared_to(a)
	var m: Vector2
	if ab >= bc and ab >= ca:
		m = (a + b) * 0.5
	elif bc >= ca:
		m = (b + c) * 0.5
	else:
		m = (c + a) * 0.5
	var hm: float = heights.get(m, NAN)
	if is_nan(hm):
		hm = height_at(m.x, m.y)
		heights[m] = hm
	if ab >= bc and ab >= ca:
		_triangle(a, m, c, ha, hm, hc, depth + 1, leaves, heights)
		_triangle(m, b, c, hm, hb, hc, depth + 1, leaves, heights)
	elif bc >= ca:
		_triangle(a, b, m, ha, hb, hm, depth + 1, leaves, heights)
		_triangle(a, m, c, ha, hm, hc, depth + 1, leaves, heights)
	else:
		_triangle(a, b, m, ha, hb, hm, depth + 1, leaves, heights)
		_triangle(m, b, c, hm, hb, hc, depth + 1, leaves, heights)


## True when the ground under the triangle stays within the tolerances of its plane. The
## ground is linear inside each terrain triangle, so the difference peaks at a lattice vertex
## inside the triangle or where one of its edges crosses a lattice line (a crease); both are
## checked, so the test is exact. Works in lattice units and stops at the first miss.
func _fits(a: Vector2, b: Vector2, c: Vector2, ha: float, hb: float, hc: float) -> bool:
	var la := (a - origin) / step
	var lb := (b - origin) / step
	var lc := (c - origin) / step
	var e1 := lb - la
	var e2 := lc - la
	var det := e1.x * e2.y - e1.y * e2.x
	if absf(det) <= 0.000001:
		return true
	var d1 := hb - ha
	var d2 := hc - ha
	var gu := (d1 * e2.y - d2 * e1.y) / det
	var gv := (e1.x * d2 - e2.x * d1) / det
	var base := ha - la.x * gu - la.y * gv
	# Lattice vertices inside, row by row.
	var j0 := ceili(minf(la.y, minf(lb.y, lc.y)))
	var j1 := floori(maxf(la.y, maxf(lb.y, lc.y)))
	for j in range(j0, j1 + 1):
		var span := _row_span(la, lb, lc, float(j))
		if span.x > span.y:
			continue
		var row_base := base + float(j) * gv
		for i in range(ceili(span.x), floori(span.y) + 1):
			var rise := _lattice(i, j) - (row_base + float(i) * gu)
			if rise > CLEARANCE_M or rise < -FLOAT_M:
				return false
	return _edge_fits(la, lb, base, gu, gv) and _edge_fits(lb, lc, base, gu, gv) \
		and _edge_fits(lc, la, base, gu, gv)


## The creases along one edge (lattice units): where it crosses x lines, z lines and
## diagonals, the ground is the lerp of the two lattice vertices of the crossed lattice edge.
func _edge_fits(p: Vector2, q: Vector2, base: float, gu: float, gv: float) -> bool:
	var d := q - p
	if absf(d.x) > 0.000001:
		for i in range(ceili(minf(p.x, q.x)), floori(maxf(p.x, q.x)) + 1):
			var v := p.y + d.y * (float(i) - p.x) / d.x
			var j := floori(v)
			var f := v - float(j)
			var ground := lerpf(_lattice(i, j), _lattice(i, j + 1), f)
			var rise := ground - (base + float(i) * gu + v * gv)
			if rise > CLEARANCE_M or rise < -FLOAT_M:
				return false
	if absf(d.y) > 0.000001:
		for j in range(ceili(minf(p.y, q.y)), floori(maxf(p.y, q.y)) + 1):
			var u := p.x + d.x * (float(j) - p.y) / d.y
			var i := floori(u)
			var f := u - float(i)
			var ground := lerpf(_lattice(i, j), _lattice(i + 1, j), f)
			var rise := ground - (base + u * gu + float(j) * gv)
			if rise > CLEARANCE_M or rise < -FLOAT_M:
				return false
	var wp := p.x - p.y
	var dw := d.x - d.y
	if absf(dw) > 0.000001:
		for k in range(ceili(minf(wp, wp + dw)), floori(maxf(wp, wp + dw)) + 1):
			var t := (float(k) - wp) / dw
			var v := p.y + d.y * t
			var j := floori(v)
			var f := v - float(j)
			var ground := lerpf(_lattice(j + k, j), _lattice(j + k + 1, j + 1), f)
			var rise := ground - (base + (v + float(k)) * gu + v * gv)
			if rise > CLEARANCE_M or rise < -FLOAT_M:
				return false
	return true


## The x interval of triangle `a, b, c` on the row `z` (empty = x > y).
static func _row_span(a: Vector2, b: Vector2, c: Vector2, z: float) -> Vector2:
	var lo := INF
	var hi := -INF
	var points := [a, b, c]
	for index in 3:
		var p: Vector2 = points[index]
		var q: Vector2 = points[(index + 1) % 3]
		if (p.y - z) * (q.y - z) > 0.0:
			continue
		if absf(q.y - p.y) <= 0.000001:
			lo = minf(lo, minf(p.x, q.x))
			hi = maxf(hi, maxf(p.x, q.x))
			continue
		var x := p.x + (q.x - p.x) * (z - p.y) / (q.y - p.y)
		lo = minf(lo, x)
		hi = maxf(hi, x)
	return Vector2(lo, hi)


# --- segments ----------------------------------------------------------------------------

func _family_value(p: Vector2, family: int) -> float:
	match family:
		0:
			return (p.x - origin.x) / step
		1:
			return (p.y - origin.y) / step
	return ((p.x - origin.x) - (p.y - origin.y)) / step


func _crossings(a: Vector2, b: Vector2, ts: PackedFloat32Array) -> void:
	for family in 3:
		var fa := _family_value(a, family)
		var fb := _family_value(b, family)
		if absf(fb - fa) <= 0.000001:
			continue
		for k in range(ceili(minf(fa, fb)), floori(maxf(fa, fb)) + 1):
			var t := (float(k) - fa) / (fb - fa)
			if t > 0.0 and t < 1.0:
				ts.append(t)


## Greedy chord simplification: a point is dropped when the straight chord past it stays
## inside the clearance / float tolerances at every skipped point.
func _simplify(points: PackedVector3Array) -> PackedVector3Array:
	if points.size() <= 2:
		return points
	var out := PackedVector3Array([points[0]])
	var anchor := 0
	var candidate := 2
	while candidate < points.size():
		if not _chord_fits(points, anchor, candidate):
			anchor = candidate - 1
			out.append(points[anchor])
		candidate += 1
	out.append(points[points.size() - 1])
	return out


func _chord_fits(points: PackedVector3Array, from: int, to: int) -> bool:
	var a := points[from]
	var b := points[to]
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	if length <= 0.000001:
		return true
	for index in range(from + 1, to):
		var p := points[index]
		var t := Vector2(p.x - a.x, p.z - a.z).length() / length
		var rise := p.y - lerpf(a.y, b.y, t)
		if rise > CLEARANCE_M or rise < -FLOAT_M:
			return false
	return true


func _lattice(i: int, j: int) -> float:
	if _size > 0:
		var index := clampi(j, 0, _size - 1) * _size + clampi(i, 0, _size - 1)
		var stored := _grid[index]
		if not is_nan(stored):
			return stored
		var h := _sample_at(clampi(i, 0, _size - 1), clampi(j, 0, _size - 1))
		_grid[index] = h
		return h
	var key := Vector2i(i, j)
	var cached: Variant = _cache.get(key)
	if cached != null:
		return float(cached)
	var value := _sample_at(i, j)
	_cache[key] = value
	return value


func _sample_at(i: int, j: int) -> float:
	_samples += 1
	if not _sample.is_valid():
		return 0.0
	return float(_sample.call(origin.x + float(i) * step, origin.y + float(j) * step))
