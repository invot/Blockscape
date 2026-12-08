class_name ZoneGeom
extends RefCounted
## Plan-space polygon operations for parcels: snapping, clipping, subtraction,
## frontage fill and the lot-validity rule. Pure static functions, no tree access.
##
## Godot's boolean ops are Clipper wrappers with two sharp edges we must handle:
##   * exclude_polygons(A, B) behaves as a SYMMETRIC difference — with disjoint or
##     merely touching input it also returns pieces of B (measured on 4.8-beta3).
##     We therefore subtract only cutters that truly overlap, reject pieces outside
##     the original, and reject pieces that still overlap the cutter.
##   * A fully enclosed cutter comes back as an outer ring plus a negative-area
##     hole contour. A ring cannot become a parcel (it would overlap the cutter),
##     so that piece is refused rather than silently filling the hole.
## Verified on 4.8-beta3: intersect_polygons() is a true intersection and returns
## an empty array for touching or disjoint input.

const EPSILON := 0.0001
const AREA_EPSILON := 0.01
const MIN_LOT_AREA := 20.0
const MIN_EDGE_LENGTH := 0.05
const MIN_SPACING := 0.05


static func rect_polygon(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])


## Positive-area intersection. Touching along an edge or a point is NOT an overlap.
static func overlaps(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() < 3 or b.size() < 3:
		return false
	if not bounds(a).intersects(bounds(b)):
		return false
	for piece in Geometry2D.intersect_polygons(Geom2D.to_ccw(a), Geom2D.to_ccw(b)):
		var result: PackedVector2Array = piece
		if absf(Geom2D.signed_area(result)) > AREA_EPSILON:
			return true
	return false


static func area(poly: PackedVector2Array) -> float:
	return absf(Geom2D.signed_area(poly))


## Area-weighted centroid. Mirrors ZoneParcel.get_centroid() for callers that only
## hold a polygon: data/ may not import systems/, so the two cannot share one body.
static func centroid(poly: PackedVector2Array) -> Vector2:
	var count := poly.size()
	if count == 0:
		return Vector2.ZERO
	if count < 3:
		var sum := Vector2.ZERO
		for point in poly:
			sum += point
		return sum / float(count)
	var twice_area := 0.0
	var sum := Vector2.ZERO
	for i in count:
		var a := poly[i]
		var b := poly[(i + 1) % count]
		var cross := a.x * b.y - b.x * a.y
		twice_area += cross
		sum += (a + b) * cross
	if absf(twice_area) <= 0.000001:
		var average := Vector2.ZERO
		for point in poly:
			average += point
		return average / float(count)
	return sum / (3.0 * twice_area)


static func bounds(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var min_point := poly[0]
	var max_point := poly[0]
	for point in poly:
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Rect2(min_point, max_point - min_point)


static func largest(pieces: Array[PackedVector2Array]) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := 0.0
	for piece in pieces:
		var piece_area := area(piece)
		if piece_area > best_area:
			best_area = piece_area
			best = piece
	return best


## Simple, non-degenerate and at least `min_area` square metres.
static func is_valid_lot(poly: PackedVector2Array, min_area: float = MIN_LOT_AREA) -> bool:
	if poly.size() < 3:
		return false
	if area(poly) < min_area:
		return false
	return Geom2D.is_simple(poly)


## Largest piece of `poly` inside `rect`. Empty when they do not overlap.
## Deliberately one piece: a gesture makes one lot, so a concave shape crossing the
## district edge yields its biggest in-bounds part rather than two lots.
static func clip_to_rect(poly: PackedVector2Array, rect: Rect2) -> PackedVector2Array:
	if poly.size() < 3 or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return PackedVector2Array()
	if not bounds(poly).intersects(rect):
		return PackedVector2Array()
	var inside := Geometry2D.intersect_polygons(Geom2D.to_ccw(poly), rect_polygon(rect))
	var pieces: Array[PackedVector2Array] = []
	for raw in inside:
		var piece: PackedVector2Array = raw
		var ccw := Geom2D.to_ccw(piece)
		if area(ccw) > AREA_EPSILON and Geom2D.is_simple(ccw):
			pieces.append(ccw)
	return largest(pieces)


## Subtract every cutter from every piece, discarding pieces that are not really
## part of the original. Returns simple CCW polygons, largest first is not required.
static func subtract(pieces: Array[PackedVector2Array], cutters: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var current: Array[PackedVector2Array] = []
	for piece in pieces:
		if piece.size() >= 3 and area(piece) > AREA_EPSILON:
			current.append(Geom2D.to_ccw(piece))

	for cutter in cutters:
		if current.is_empty():
			break
		if cutter.size() < 3:
			continue
		var next: Array[PackedVector2Array] = []
		for piece in current:
			if not overlaps(piece, cutter):
				# Touching or disjoint: Godot's exclude would merge them, so do nothing.
				next.append(piece)
				continue
			var remaining := _difference(piece, cutter)
			next.append_array(remaining)
		current = next
	return current


## Build the "frontage" lot: a depth-deep strip along the road edge, offset by
## `setback`, width clamped to `max_width` and centred on where the player clicked.
## Depth is measured from `setback` (the curb offset), so area = width * depth.
static func build_frontage(edge_a: Vector2, edge_b: Vector2, depth: float, setback: float, max_width: float, cursor: Vector2) -> PackedVector2Array:
	var span := edge_b - edge_a
	var length := span.length()
	if length < MIN_EDGE_LENGTH or depth <= 0.0:
		return PackedVector2Array()

	var tangent := span / length
	var normal := Vector2(-tangent.y, tangent.x)
	var mid := (edge_a + edge_b) * 0.5
	# Depth is on the side the cursor is on, never the far side of the road.
	if normal.dot(cursor - mid) < 0.0:
		normal = -normal

	var usable := minf(length, maxf(max_width, 0.0))
	if usable < 0.5:
		return PackedVector2Array()
	var half := usable * 0.5
	var along := clampf((cursor - edge_a).dot(tangent), 0.0, length)
	var start := clampf(along - half, 0.0, length)
	var finish := clampf(along + half, 0.0, length)
	if finish - start < 0.5:
		return PackedVector2Array()

	var offset := maxf(setback, 0.0)
	var curb0 := edge_a + tangent * start
	var curb1 := edge_a + tangent * finish
	var inner0 := curb0 + normal * offset
	var inner1 := curb1 + normal * offset
	var outer0 := inner0 + normal * depth
	var outer1 := inner1 + normal * depth
	return Geom2D.to_ccw(PackedVector2Array([inner0, inner1, outer1, outer0]))


## The half of a road cross-section that lies between a curb edge and the
## centreline. `side` is the edge's side of the centreline: +1 means the edge runs
## on the left of a -> b, so the asphalt is the strip on the -n side, which is the
## reading the service's own maths uses (CR-010). Width 0 -> no cut.
static func road_band(edge_a: Vector2, edge_b: Vector2, width: float, side: int) -> PackedVector2Array:
	var span := edge_b - edge_a
	if span.length() < MIN_EDGE_LENGTH or width <= 0.0:
		return PackedVector2Array()
	var tangent := span.normalized()
	var normal := Vector2(-tangent.y, tangent.x)
	var indicator := float(side) if side != 0 else 1.0
	var inward := -normal * indicator
	return Geom2D.to_ccw(PackedVector2Array([
		edge_a,
		edge_b,
		edge_b + inward * width,
		edge_a + inward * width,
	]))


## Snap every vertex, drop repeats and normalise winding. Empty for < 3 usable points.
static func sanitize(points: PackedVector2Array, snap_increment: float = 0.0) -> PackedVector2Array:
	var step := Vector2(snap_increment, snap_increment)
	var out := PackedVector2Array()
	for point in points:
		var candidate := point.snapped(step) if snap_increment > 0.0 else point
		var duplicate := false
		for existing in out:
			if existing.distance_to(candidate) <= MIN_SPACING:
				duplicate = true
				break
		if not duplicate:
			out.append(candidate)
	if out.size() < 3:
		return PackedVector2Array()
	return Geom2D.to_ccw(out)


## A − B for two overlapping polygons, with the stray-piece and hole traps removed.
static func _difference(piece: PackedVector2Array, cutter: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var raw_pieces := Geometry2D.exclude_polygons(piece, cutter)
	var has_hole := false
	for raw in raw_pieces:
		var raw_poly: PackedVector2Array = raw
		if Geom2D.signed_area(raw_poly) <= -EPSILON:
			has_hole = true
			break
	if has_hole:
		return out

	for raw in raw_pieces:
		var raw_poly: PackedVector2Array = raw
		if Geom2D.signed_area(raw_poly) <= EPSILON:
			continue
		var candidate := Geom2D.to_ccw(raw_poly)
		if area(candidate) <= AREA_EPSILON:
			continue
		if not Geom2D.is_simple(candidate):
			continue
		# exclude also returns B − A strays. A real A − B piece is a subset of the
		# original and so overlaps it with positive area; a stray from the cutter
		# never does. (A centroid test is wrong here: the centroid of a concave
		# remainder can fall in a mouth of the shape, refusing land that is free.)
		if not overlaps(piece, candidate):
			continue
		if overlaps(candidate, cutter):
			continue
		out.append(candidate)
	return out


