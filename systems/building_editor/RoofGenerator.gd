class_name RoofGenerator
extends RefCounted
## Roofs. Flat and parapet work on any polygon; gable, hip and mansard need a
## convex footprint and fall back to flat with exactly one toast (docs/04 C16).
##
## All four pitched roofs share one pitch, so every roof plane has the same
## gradient and the charged area is footprint x 1/cos(pitch) - the same rule
## BuildingCosts uses. Nothing here touches the economy or the tree.

const PITCH_DEG := 30.0
const ROOF_LIFT := 0.02 ## keeps the roof face off the wall top caps
const FASCIA_HEIGHT := 0.3
const FASCIA_OFFSET := 0.02
const PARAPET_HEIGHT := 0.9
const PARAPET_THICKNESS := 0.2
const MANSARD_BAND := 1.2
const MANSARD_LOW_DEG := 70.0
const MANSARD_HIGH_DEG := 20.0
const ROOF_MATERIAL := &"roof"
const TRIM_MATERIAL := &"trim"

## One toast per blueprint instance and reason, not per frame.
static var _warned: Dictionary = {}


static func clear_warning_cache() -> void:
	_warned.clear()


## Resolve the roof actually built: gable/hip/mansard on a concave footprint
## downgrade to flat and toast once.
static func effective_roof_type(blueprint: BuildingBlueprint) -> int:
	if blueprint == null:
		return BuildingBlueprint.RoofType.FLAT
	var effective := blueprint.effective_roof_type()
	if effective != blueprint.roof_type:
		_warn_once(
			blueprint,
			"concave_%d" % blueprint.roof_type,
			"%s roofs need a convex footprint; %s now has a flat roof." % [
				BuildingBlueprint.roof_label_for(blueprint.roof_type),
				blueprint.name,
			]
		)
	return effective


static func build(blueprint: BuildingBlueprint, materials: Dictionary = {}) -> ArrayMesh:
	var surfaces := MeshSurfaceSet.new()
	append_roof(blueprint, surfaces)
	var set := materials if not materials.is_empty() else BuildingMaterials.all()
	return surfaces.commit(set)


## Add the roof to a shared surface set. `origin` is the footprint centroid the
## shell builder uses to centre the mesh.
static func append_roof(blueprint: BuildingBlueprint, surfaces: MeshSurfaceSet, origin: Vector2 = Vector2.ZERO) -> void:
	if blueprint == null or blueprint.floors.is_empty():
		return
	var polygon := _localized(blueprint.get_floor_slab(blueprint.storeys() - 1), origin)
	if polygon.size() < 3:
		return
	_append_setback_decks(blueprint, surfaces, origin)
	var base := blueprint.total_height() + ROOF_LIFT
	var face_offset := _wall_face_offset(blueprint)
	match effective_roof_type(blueprint):
		BuildingBlueprint.RoofType.PARAPET:
			if _append_flat(polygon, base, surfaces, true, face_offset):
				_append_parapet(polygon, base, surfaces, face_offset)
		BuildingBlueprint.RoofType.GABLE:
			if not _append_gable(polygon, base, surfaces):
				_geometry_fallback(blueprint)
				_append_flat(polygon, base, surfaces, true, face_offset)
		BuildingBlueprint.RoofType.HIP:
			if not _append_hip(polygon, base, surfaces):
				_geometry_fallback(blueprint)
				_append_flat(polygon, base, surfaces, true, face_offset)
		BuildingBlueprint.RoofType.MANSARD:
			if not _append_mansard(polygon, base, surfaces):
				_geometry_fallback(blueprint)
				_append_flat(polygon, base, surfaces, true, face_offset)
		_:
			_append_flat(polygon, base, surfaces, true, face_offset)


## Ridge segment for a convex footprint, along the longer AABB axis.
## Returns two points sorted along the ridge, or an empty array.
static func gable_ridge(polygon: PackedVector2Array) -> PackedVector2Array:
	if polygon.size() < 3:
		return PackedVector2Array()
	var bounds := _bounds(polygon)
	var along_x := bounds.size.x >= bounds.size.y
	var coordinate := bounds.get_center().y if along_x else bounds.get_center().x
	var hits: Array[Vector2] = []
	var count := polygon.size()
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		if along_x:
			if absf(a.y - coordinate) <= 0.000001 and absf(b.y - coordinate) <= 0.000001:
				hits.append(a)
				hits.append(b)
			elif (a.y - coordinate) * (b.y - coordinate) < 0.0:
				hits.append(a.lerp(b, (coordinate - a.y) / (b.y - a.y)))
		else:
			if absf(a.x - coordinate) <= 0.000001 and absf(b.x - coordinate) <= 0.000001:
				hits.append(a)
				hits.append(b)
			elif (a.x - coordinate) * (b.x - coordinate) < 0.0:
				hits.append(a.lerp(b, (coordinate - a.x) / (b.x - a.x)))

	var unique: Array[Vector2] = []
	for point in hits:
		var duplicate := false
		for existing in unique:
			if existing.distance_to(point) <= 0.0001:
				duplicate = true
				break
		if not duplicate:
			unique.append(point)
	if unique.size() < 2:
		return PackedVector2Array()
	unique.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.x < b.x if along_x else a.y < b.y
	)
	return PackedVector2Array([unique[0], unique[unique.size() - 1]])


# --- flat / parapet ---------------------------------------------------------


# A smaller upper storey exposes the ceiling underneath. Cap only that exposed
# area. A full duplicate slab would fight with the upper floor at the seam.
static func _append_setback_decks(blueprint: BuildingBlueprint, surfaces: MeshSurfaceSet, origin: Vector2) -> void:
	var below := blueprint.get_floor_slab(0)
	for index in range(1, blueprint.storeys()):
		var above := blueprint.get_floor_slab(index)
		if below.size() >= 3 and above.size() >= 3 and above != below:
			var decks := Geometry2D.clip_polygons(below, above)
			_append_deck_bands(decks, surfaces, origin, blueprint.floor_base_y(index))
		below = above


# Clipping can return multiple islands and holes. Between consecutive vertex
# heights each edge is linear, so paired crossings form exact trapezoids even
# for skewed setbacks. Horizontal edges never cross a band's midpoint.
static func _append_deck_bands(loops: Array[PackedVector2Array], surfaces: MeshSurfaceSet, origin: Vector2, y: float) -> void:
	var levels: Array[float] = []
	for loop in loops:
		for vertex in loop:
			if not levels.has(vertex.y):
				levels.append(vertex.y)
	levels.sort()
	for row in range(1, levels.size()):
		var z0 := levels[row - 1]
		var z1 := levels[row]
		var mid := (z0 + z1) * 0.5
		var cuts: Array[Vector2] = []
		for loop in loops:
			for i in loop.size():
				var a := loop[i]
				var b := loop[(i + 1) % loop.size()]
				if (a.y < mid) == (b.y < mid):
					continue
				var slope := (b.x - a.x) / (b.y - a.y)
				cuts.append(Vector2(a.x + (z0 - a.y) * slope, a.x + (z1 - a.y) * slope))
		cuts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x + a.y < b.x + b.y)
		for i in range(0, cuts.size() - 1, 2):
			var left := cuts[i] - Vector2.ONE * origin.x
			var right := cuts[i + 1] - Vector2.ONE * origin.x
			surfaces.add_quad(
				Vector3(left.x, y, z0 - origin.y), Vector3(right.x, y, z0 - origin.y),
				Vector3(right.y, y, z1 - origin.y), Vector3(left.y, y, z1 - origin.y),
				Vector3.UP, ROOF_MATERIAL
			)


static func _append_flat(
	polygon: PackedVector2Array,
	y: float,
	surfaces: MeshSurfaceSet,
	fascia: bool = true,
	face_offset: float = 0.12
) -> bool:
	var indices := Geom2D.triangulate(polygon)
	if indices.is_empty():
		return false
	for i in range(0, indices.size() - 2, 3):
		var a := polygon[indices[i]]
		var b := polygon[indices[i + 1]]
		var c := polygon[indices[i + 2]]
		surfaces.add_triangle(
			Vector3(a.x, y, a.y),
			Vector3(b.x, y, b.y),
			Vector3(c.x, y, c.y),
			Vector3.UP,
			ROOF_MATERIAL
		)
	if fascia:
		_append_fascia(polygon, y, surfaces, face_offset)
	return true


# One shared corner for the two adjoining runs. Limit the mitre on acute
# corners so a narrow point cannot produce a long spike over the street.
static func _outer_corner(polygon: PackedVector2Array, i: int) -> Vector2:
	var before := (polygon[i] - polygon[(i + polygon.size() - 1) % polygon.size()]).normalized()
	var after := (polygon[(i + 1) % polygon.size()] - polygon[i]).normalized()
	var sum := before + after
	return (Vector2(sum.y, -sum.x) / maxf(0.001, 1.0 + before.dot(after))).limit_length(3.0)


static func _append_fascia(
	polygon: PackedVector2Array,
	top_y: float,
	surfaces: MeshSurfaceSet,
	face_offset: float
) -> void:
	var distance := face_offset + FASCIA_OFFSET
	var count := polygon.size()
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		var direction := (b - a).normalized()
		var outward := Vector2(direction.y, -direction.x)
		var a2 := a + _outer_corner(polygon, i) * distance
		var b2 := b + _outer_corner(polygon, (i + 1) % count) * distance
		surfaces.add_quad(
			Vector3(a.x, top_y, a.y), Vector3(b.x, top_y, b.y),
			Vector3(b2.x, top_y + 0.001, b2.y), Vector3(a2.x, top_y + 0.001, a2.y),
			Vector3.UP, TRIM_MATERIAL
		)
		var normal := Vector3(outward.x, 0.0, outward.y)
		surfaces.add_quad(
			Vector3(a2.x, top_y + 0.001, a2.y),
			Vector3(b2.x, top_y + 0.001, b2.y),
			Vector3(b2.x, top_y - FASCIA_HEIGHT, b2.y),
			Vector3(a2.x, top_y - FASCIA_HEIGHT, a2.y),
			normal,
			TRIM_MATERIAL
		)


static func _append_parapet(
	polygon: PackedVector2Array,
	top_y: float,
	surfaces: MeshSurfaceSet,
	face_offset: float
) -> void:
	var half := PARAPET_THICKNESS * 0.5
	var outer_offset := face_offset + half
	var inner_offset := maxf(0.0, face_offset - half)
	var top := top_y + PARAPET_HEIGHT
	var count := polygon.size()
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		var direction := (b - a).normalized()
		var outward := Vector2(direction.y, -direction.x)
		var corner_a := _outer_corner(polygon, i)
		var corner_b := _outer_corner(polygon, (i + 1) % count)
		var a_out := a + corner_a * outer_offset
		var b_out := b + corner_b * outer_offset
		var a_in := a + corner_a * inner_offset
		var b_in := b + corner_b * inner_offset
		var normal := Vector3(outward.x, 0.0, outward.y)
		surfaces.add_quad(
			Vector3(a_out.x, top_y, a_out.y),
			Vector3(b_out.x, top_y, b_out.y),
			Vector3(b_out.x, top, b_out.y),
			Vector3(a_out.x, top, a_out.y),
			normal,
			TRIM_MATERIAL
		)
		surfaces.add_quad(
			Vector3(b_in.x, top_y, b_in.y),
			Vector3(a_in.x, top_y, a_in.y),
			Vector3(a_in.x, top, a_in.y),
			Vector3(b_in.x, top, b_in.y),
			-normal,
			TRIM_MATERIAL
		)
		surfaces.add_quad(
			Vector3(a_out.x, top, a_out.y),
			Vector3(b_out.x, top, b_out.y),
			Vector3(b_in.x, top, b_in.y),
			Vector3(a_in.x, top, a_in.y),
			Vector3.UP,
			TRIM_MATERIAL
		)


# --- gable ------------------------------------------------------------------


static func _append_gable(polygon: PackedVector2Array, base: float, surfaces: MeshSurfaceSet) -> bool:
	var ridge := gable_ridge(polygon)
	if ridge.size() != 2:
		return false
	var bounds := _bounds(polygon)
	var along_x := bounds.size.x >= bounds.size.y
	var ridge_coordinate := ridge[0].y if along_x else ridge[0].x
	var half_depth := maxf(
		ridge_coordinate - (bounds.position.y if along_x else bounds.position.x),
		(bounds.end.y if along_x else bounds.end.x) - ridge_coordinate
	)
	if half_depth <= 0.01:
		return false
	var rise := tan(deg_to_rad(PITCH_DEG)) * half_depth
	var augmented := _insert_ridge_points(polygon, ridge)
	if augmented.size() < 4:
		return false

	var heights := PackedFloat32Array()
	heights.resize(augmented.size())
	for i in augmented.size():
		heights[i] = _gable_height(augmented[i], base, along_x, ridge_coordinate, half_depth, rise)

	# Triangulate each slope separately. A single polygon pass may put a diagonal
	# across the ridge, which yields a triangle spanning both planes and a wrong
	# normal; splitting on the ridge chord keeps every triangle on one plane.
	var index_a := _index_of(augmented, ridge[0])
	var index_b := _index_of(augmented, ridge[1])
	if index_a < 0 or index_b < 0:
		return false
	var rings: Array[PackedVector2Array] = [
		_ring(augmented, index_a, index_b),
		_ring(augmented, index_b, index_a),
	]
	for ring in rings:
		if ring.size() < 3:
			return false
		var indices := Geom2D.triangulate(ring)
		if indices.is_empty():
			return false
		for i in range(0, indices.size() - 2, 3):
			var a := ring[indices[i]]
			var b := ring[indices[i + 1]]
			var c := ring[indices[i + 2]]
			var pa := Vector3(a.x, _gable_height(a, base, along_x, ridge_coordinate, half_depth, rise), a.y)
			var pb := Vector3(b.x, _gable_height(b, base, along_x, ridge_coordinate, half_depth, rise), b.y)
			var pc := Vector3(c.x, _gable_height(c, base, along_x, ridge_coordinate, half_depth, rise), c.y)
			var normal := _face_normal(pa, pb, pc)
			# Every roof surface faces up; the triangulation order is not a winding.
			if normal.y < 0.0:
				normal = -normal
			if normal != Vector3.ZERO:
				surfaces.add_triangle(pa, pb, pc, normal, ROOF_MATERIAL)

	# Close the triangular ends. Only when both neighbours sit on the eave, which
	# is exactly the rectangle case; other convex shapes get the roof surface only.
	var centre := _centroid(augmented)
	var count := augmented.size()
	for ridge_point in ridge:
		var index := _index_of(augmented, ridge_point)
		if index < 0:
			continue
		var previous := (index - 1 + count) % count
		var following := (index + 1) % count
		if absf(heights[previous] - base) > 0.001 or absf(heights[following] - base) > 0.001:
			continue
		var a := Vector3(augmented[previous].x, base, augmented[previous].y)
		var b := Vector3(augmented[following].x, base, augmented[following].y)
		var c := Vector3(ridge_point.x, base + rise, ridge_point.y)
		var normal := _face_normal(a, b, c)
		if normal == Vector3.ZERO:
			continue
		var midpoint := (a + b + c) / 3.0
		if normal.dot(midpoint - Vector3(centre.x, base, centre.y)) < 0.0:
			normal = -normal
		surfaces.add_triangle(a, b, c, normal, ROOF_MATERIAL)
	return true


static func _gable_height(
	point: Vector2,
	base: float,
	along_x: bool,
	ridge_coordinate: float,
	half_depth: float,
	rise: float
) -> float:
	var coordinate := point.y if along_x else point.x
	var distance := absf(coordinate - ridge_coordinate)
	var share := clampf(1.0 - distance / maxf(half_depth, 0.0001), 0.0, 1.0)
	return base + rise * share


## Boundary walk from `from_index` to `to_index`, inclusive. Closing the walk back
## to the start uses the ridge chord, so both results are single-slope rings.
static func _ring(polygon: PackedVector2Array, from_index: int, to_index: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := polygon.size()
	if count == 0:
		return out
	var current := from_index
	var guard := 0
	while guard <= count:
		guard += 1
		out.append(polygon[current])
		if current == to_index:
			break
		current = (current + 1) % count
	return out


static func _insert_ridge_points(polygon: PackedVector2Array, ridge: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := polygon.size()
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		out.append(a)
		for ridge_point in ridge:
			if _distance_to_segment(ridge_point, a, b) > 0.0001:
				continue
			if ridge_point.distance_to(a) <= 0.0001 or ridge_point.distance_to(b) <= 0.0001:
				continue
			var duplicate := false
			for existing in out:
				if existing.distance_to(ridge_point) <= 0.0001:
					duplicate = true
					break
			if not duplicate:
				out.append(ridge_point)
	return out


# --- hip / mansard ----------------------------------------------------------


static func _append_hip(polygon: PackedVector2Array, base: float, surfaces: MeshSurfaceSet) -> bool:
	var inradius := _inradius(polygon, _centroid(polygon))
	if inradius <= 0.1:
		return false
	var inner := _offset_polygon(polygon, inradius)
	if inner.size() != polygon.size():
		return false
	var lift := inradius * tan(deg_to_rad(PITCH_DEG))
	if not _append_ring(polygon, inner, base, base + lift, surfaces):
		return false
	if absf(Geom2D.signed_area(inner)) > 0.01:
		_append_flat(inner, base + lift, surfaces, false)
	return true


static func _append_mansard(polygon: PackedVector2Array, base: float, surfaces: MeshSurfaceSet) -> bool:
	var inradius := _inradius(polygon, _centroid(polygon))
	if inradius <= 0.2:
		return false
	var band := minf(MANSARD_BAND, inradius * 0.6)
	if band <= 0.1:
		return false
	var lower := _offset_polygon(polygon, band)
	if lower.size() != polygon.size():
		return false
	var y1 := base + band * tan(deg_to_rad(MANSARD_LOW_DEG))
	if not _append_ring(polygon, lower, base, y1, surfaces):
		return false

	var lower_radius := _inradius(lower, _centroid(lower))
	if lower_radius <= 0.05:
		return true
	var upper := _offset_polygon(lower, lower_radius)
	if upper.size() != lower.size():
		return false
	var y2 := y1 + lower_radius * tan(deg_to_rad(MANSARD_HIGH_DEG))
	if not _append_ring(lower, upper, y1, y2, surfaces):
		return false
	if absf(Geom2D.signed_area(upper)) > 0.01:
		_append_flat(upper, y2, surfaces, false)
	return true


static func _append_ring(
	outer: PackedVector2Array,
	inner: PackedVector2Array,
	y_eave: float,
	y_ridge: float,
	surfaces: MeshSurfaceSet
) -> bool:
	var count := outer.size()
	if inner.size() != count:
		return false
	var emitted := 0
	for i in count:
		var p0 := outer[i]
		var p1 := outer[(i + 1) % count]
		var q0 := inner[i]
		var q1 := inner[(i + 1) % count]
		var a := Vector3(p0.x, y_eave, p0.y)
		var b := Vector3(p1.x, y_eave, p1.y)
		if q0.distance_to(q1) <= 0.01:
			var midpoint := (q0 + q1) * 0.5
			var c := Vector3(midpoint.x, y_ridge, midpoint.y)
			var normal := _face_normal(a, b, c)
			if normal.y < 0.0:
				normal = -normal
			if normal != Vector3.ZERO:
				surfaces.add_triangle(a, b, c, normal, ROOF_MATERIAL)
				emitted += 1
		else:
			var c := Vector3(q1.x, y_ridge, q1.y)
			var d := Vector3(q0.x, y_ridge, q0.y)
			var normal := _face_normal(a, b, c)
			if normal.y < 0.0:
				normal = -normal
			if normal != Vector3.ZERO:
				surfaces.add_quad(a, b, c, d, normal, ROOF_MATERIAL)
				emitted += 1
	return emitted > 0


## Offset every edge inward by `distance` and intersect neighbouring offset
## lines. A degenerate result (a line for a rectangle, a point for a regular
## polygon) is legal; an inverted or exploded one is rejected.
static func _offset_polygon(polygon: PackedVector2Array, distance: float) -> PackedVector2Array:
	var count := polygon.size()
	if count < 3 or distance <= 0.0:
		return PackedVector2Array()
	var ccw := Geom2D.signed_area(polygon) > 0.0
	var out := PackedVector2Array()
	for i in count:
		var previous_a := polygon[(i - 1 + count) % count]
		var here := polygon[i]
		var next_b := polygon[(i + 1) % count]
		var previous_direction := (here - previous_a).normalized()
		var next_direction := (next_b - here).normalized()
		var previous_normal := _inward(previous_direction, ccw) * distance
		var next_normal := _inward(next_direction, ccw) * distance
		var hit: Variant = Geometry2D.line_intersects_line(
			previous_a + previous_normal,
			previous_direction,
			here + next_normal,
			next_direction
		)
		out.append(hit if hit != null else here + next_normal)

	var original_area := Geom2D.signed_area(polygon)
	var offset_area := Geom2D.signed_area(out)
	if absf(offset_area) > 0.0001 and signf(offset_area) != signf(original_area):
		return PackedVector2Array()
	for i in count:
		if out[i].distance_to(polygon[i]) > distance * 3.0 + 0.01:
			return PackedVector2Array()
	return out


# --- helpers ----------------------------------------------------------------


static func _wall_face_offset(blueprint: BuildingBlueprint) -> float:
	var thickness := 0.2
	for floor in blueprint.floors:
		for wall in floor.walls:
			thickness = maxf(thickness, wall.thickness)
	return thickness * 0.5


static func _geometry_fallback(blueprint: BuildingBlueprint) -> void:
	_warn_once(
		blueprint,
		"geometry_%d" % blueprint.roof_type,
		"Roof could not be generated for %s; using a flat roof." % blueprint.name
	)


static func _warn_once(blueprint: BuildingBlueprint, reason: String, message: String) -> void:
	var key := "%d|%s" % [blueprint.get_instance_id(), reason]
	if _warned.has(key):
		return
	_warned[key] = true
	EventBus.toast.emit(1, message)


static func _localized(polygon: PackedVector2Array, origin: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in polygon:
		out.append(point - origin)
	return out


static func _inward(direction: Vector2, ccw: bool) -> Vector2:
	return Vector2(-direction.y, direction.x) if ccw else Vector2(direction.y, -direction.x)


static func _face_normal(a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var cross := (b - a).cross(c - a)
	if cross.length_squared() <= 0.0000000001:
		return Vector3.ZERO
	return cross.normalized()


static func _inradius(polygon: PackedVector2Array, centre: Vector2) -> float:
	var best := INF
	var count := polygon.size()
	for i in count:
		var closest := Geometry2D.get_closest_point_to_segment(centre, polygon[i], polygon[(i + 1) % count])
		best = minf(best, centre.distance_to(closest))
	return 0.0 if best == INF else best


static func _index_of(polygon: PackedVector2Array, point: Vector2) -> int:
	for i in polygon.size():
		if polygon[i].distance_to(point) <= 0.0001:
			return i
	return -1


static func _distance_to_segment(point: Vector2, a: Vector2, b: Vector2) -> float:
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b))


static func _centroid(polygon: PackedVector2Array) -> Vector2:
	if polygon.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


static func _bounds(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var min_point := polygon[0]
	var max_point := polygon[0]
	for point in polygon:
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Rect2(min_point, max_point - min_point)



