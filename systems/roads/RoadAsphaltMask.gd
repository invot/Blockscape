class_name RoadAsphaltMask
extends RefCounted
## Every piece of asphalt in the network, so that sidewalks and paint can be cut away
## wherever another road or junction runs over them.
##
## Each junction and segment is built on its own, which is right until two of them sit
## close together: a corner band of one junction then lies across the next one's road.
## RoadRoot registers all the asphalt first and passes every finished mesh through
## clip_mesh(), so no sidewalk can cross a carriageway whatever the layout is.

const CELL_M := 8.0
## The mask is drawn this far inside the true curb, so an edge that only touches the
## asphalt is left alone instead of being shaved into slivers.
const INSET_M := 0.04
## Asphalt this far above or below a triangle is another level, not an overlap.
const LEVEL_M := 1.5
const SPAN_M := 2.0
const MIN_AREA := 0.0004

var _polygons: Array[PackedVector2Array] = []
var _bounds: Array[Rect2] = []
var _heights := PackedFloat32Array()
var _owners: Array[StringName] = []
var _cells: Dictionary = {} ## Vector2i -> PackedInt32Array


func add(polygon: PackedVector2Array, height: float, owner: StringName) -> void:
	if polygon.size() < 3:
		return
	var shrunk := Geometry2D.offset_polygon(polygon, -INSET_M)
	for piece: PackedVector2Array in shrunk:
		if piece.size() < 3 or Geometry2D.is_polygon_clockwise(piece):
			continue
		var box := Rect2(piece[0], Vector2.ZERO)
		for point in piece:
			box = box.expand(point)
		var index := _polygons.size()
		_polygons.append(piece)
		_bounds.append(box)
		_heights.append(height)
		_owners.append(owner)
		for cell in _cells_of(box):
			var list: PackedInt32Array = _cells.get(cell, PackedInt32Array())
			list.append(index)
			_cells[cell] = list


## The carriageway of one segment, a quad per straight stretch.
func add_segment(segment: RoadSegment, raise_start: float = 0.0, raise_end: float = 0.0) -> void:
	if segment == null or segment.profile == null or segment.profile.is_path():
		return
	var half := RoadIntersectionBuilder.curb_half(segment.profile)
	var length := segment.get_length()
	if half <= 0.0 or length <= 0.01:
		return
	var count := 1 if segment.control_points.size() == 2 and not segment.is_curve else maxi(1, ceili(length / SPAN_M))
	for i in count:
		var from := segment.sample_point(length * i / count)
		var to := segment.sample_point(length * (i + 1) / count)
		var a := Vector2(from.x, from.z)
		var b := Vector2(to.x, to.z)
		var along := (b - a).normalized()
		if along == Vector2.ZERO:
			continue
		var side := along.orthogonal() * half
		# Spans overlap a little so a bend leaves no crack between them.
		var lap := along * (0.15 if count > 1 else 0.0)
		var head := lap if i > 0 else Vector2.ZERO
		var tail := lap if i < count - 1 else Vector2.ZERO
		var height := (from.y + to.y) * 0.5 + lerpf(raise_start, raise_end, (i + 0.5) / count)
		add(PackedVector2Array([a - head - side, b + tail - side, b + tail + side, a - head + side]),
			height, segment.id)


## A copy of `mesh` with the named surfaces cut back to where there is no other asphalt.
## Surface names, order and materials are kept; a surface cut away entirely is dropped.
func clip_mesh(mesh: ArrayMesh, names: Array, own: Array[StringName]) -> ArrayMesh:
	if mesh == null or _polygons.is_empty():
		return mesh
	var out := ArrayMesh.new()
	var changed := false
	for index in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(index)
		var surface_name := mesh.surface_get_name(index)
		if surface_name in names:
			var cut := _clip_arrays(arrays, own)
			if not cut.is_empty():
				changed = true
				arrays = cut["arrays"]
				if arrays.is_empty():
					continue
		# CR-212: a lane-edited surface carries CUSTOM0 as four floats per vertex.
		# Re-add it with the same custom format, or the custom stream is rejected and
		# the surface shifts its material onto the next one.
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _custom_flags(arrays))
		var made := out.get_surface_count() - 1
		out.surface_set_name(made, surface_name)
		out.surface_set_material(made, mesh.surface_get_material(index))
	return out if changed else mesh


func _custom_flags(arrays: Array) -> int:
	if arrays.size() <= Mesh.ARRAY_CUSTOM0:
		return 0
	var raw: Variant = arrays[Mesh.ARRAY_CUSTOM0]
	if raw is PackedFloat32Array and not (raw as PackedFloat32Array).is_empty():
		return Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	return 0


## {} when nothing touches the surface, else {"arrays": Array} (empty: all of it went).
func _clip_arrays(arrays: Array, own: Array[StringName]) -> Dictionary:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var order := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		order = arrays[Mesh.ARRAY_INDEX]
	if order.is_empty():
		order.resize(vertices.size())
		for i in vertices.size():
			order[i] = i
	var normals: Variant = arrays[Mesh.ARRAY_NORMAL]
	var uvs: Variant = arrays[Mesh.ARRAY_TEX_UV]
	var uv2s: Variant = arrays[Mesh.ARRAY_TEX_UV2]
	var raw_customs: Variant = arrays[Mesh.ARRAY_CUSTOM0] if arrays.size() > Mesh.ARRAY_CUSTOM0 else null
	var has_customs := raw_customs is PackedFloat32Array and (raw_customs as PackedFloat32Array).size() == vertices.size() * 4
	var customs := PackedFloat32Array(raw_customs) if has_customs else PackedFloat32Array()
	var out_vertices := PackedVector3Array()
	var out_normals := PackedVector3Array()
	var out_uvs := PackedVector2Array()
	var out_uv2s := PackedVector2Array()
	var out_customs := PackedFloat32Array()
	var touched := false
	for start in range(0, order.size() - 2, 3):
		var corners := PackedInt32Array([order[start], order[start + 1], order[start + 2]])
		var a := vertices[corners[0]]
		var b := vertices[corners[1]]
		var c := vertices[corners[2]]
		var pieces: Variant = _clip_triangle(a, b, c, own)
		if pieces == null:
			pieces = [PackedVector3Array([Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)])]
		else:
			touched = true
		# Each piece is three barycentric weights, so every attribute follows the cut.
		for weights: PackedVector3Array in pieces:
			for weight in weights:
				out_vertices.append(a * weight.x + b * weight.y + c * weight.z)
				if normals != null and not (normals as PackedVector3Array).is_empty():
					var n: PackedVector3Array = normals
					out_normals.append((n[corners[0]] * weight.x + n[corners[1]] * weight.y
						+ n[corners[2]] * weight.z).normalized())
				if uvs != null and not (uvs as PackedVector2Array).is_empty():
					var u: PackedVector2Array = uvs
					out_uvs.append(u[corners[0]] * weight.x + u[corners[1]] * weight.y + u[corners[2]] * weight.z)
				if uv2s != null and not (uv2s as PackedVector2Array).is_empty():
					var v: PackedVector2Array = uv2s
					out_uv2s.append(v[corners[0]] * weight.x + v[corners[1]] * weight.y + v[corners[2]] * weight.z)
				if has_customs:
					for channel in 4:
						out_customs.append(customs[corners[0] * 4 + channel] * weight.x
							+ customs[corners[1] * 4 + channel] * weight.y + customs[corners[2] * 4 + channel] * weight.z)
	if not touched:
		return {}
	if out_vertices.is_empty():
		return {"arrays": []}
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = out_vertices
	if out_normals.size() == out_vertices.size():
		out[Mesh.ARRAY_NORMAL] = out_normals
	if out_uvs.size() == out_vertices.size():
		out[Mesh.ARRAY_TEX_UV] = out_uvs
	if out_uv2s.size() == out_vertices.size():
		out[Mesh.ARRAY_TEX_UV2] = out_uv2s
	if has_customs and out_customs.size() == out_vertices.size() * 4:
		out[Mesh.ARRAY_CUSTOM0] = out_customs
	var indices := PackedInt32Array()
	indices.resize(out_vertices.size())
	for i in indices.size():
		indices[i] = i
	out[Mesh.ARRAY_INDEX] = indices
	return {"arrays": out}


## Null when the triangle is clear of other asphalt, else the barycentric triangles
## (same winding) of what is left of it.
func _clip_triangle(a: Vector3, b: Vector3, c: Vector3, own: Array[StringName]) -> Variant:
	var pa := Vector2(a.x, a.z)
	var pb := Vector2(b.x, b.z)
	var pc := Vector2(c.x, c.z)
	var box := Rect2(pa, Vector2.ZERO).expand(pb).expand(pc)
	var near := _near(box.grow(0.001), (a.y + b.y + c.y) / 3.0, own)
	if near.is_empty():
		return null
	var area := (pb - pa).cross(pc - pa)
	if absf(area) < 0.0001:
		return _clip_upright(pa, pb, pc, near)
	var flat: Array = [PackedVector2Array([pa, pb, pc])]
	var cut := false
	for index in near:
		var mask := _polygons[index]
		var next: Array = []
		for piece: PackedVector2Array in flat:
			if Geometry2D.intersect_polygons(piece, mask).is_empty():
				next.append(piece)
				continue
			cut = true
			for left: PackedVector2Array in Geometry2D.clip_polygons(piece, mask):
				# A clockwise result is a hole: a mask wholly inside one small triangle.
				if left.size() >= 3 and not Geometry2D.is_polygon_clockwise(left):
					next.append(left)
		flat = next
	if not cut:
		return null
	var out: Array = []
	for piece: PackedVector2Array in flat:
		var triangles := Geometry2D.triangulate_polygon(piece)
		for i in range(0, triangles.size(), 3):
			var p := piece[triangles[i]]
			var q := piece[triangles[i + 1]]
			var r := piece[triangles[i + 2]]
			var turn := (q - p).cross(r - p)
			if absf(turn) * 0.5 < MIN_AREA:
				continue
			if (turn < 0.0) != (area < 0.0):
				var swap := q
				q = r
				r = swap
			var weights := PackedVector3Array()
			for point: Vector2 in [p, q, r]:
				var v := (point - pa).cross(pc - pa) / area
				var w := (pb - pa).cross(point - pa) / area
				weights.append(Vector3(1.0 - v - w, v, w))
			out.append(weights)
	return out


## A curb face or skirt: no area from above, so it is cut along its own length.
func _clip_upright(pa: Vector2, pb: Vector2, pc: Vector2, near: PackedInt32Array) -> Variant:
	var points := [pa, pb, pc]
	var first := pa
	var last := pb
	for pair: Array in [[pa, pc], [pb, pc]]:
		if (pair[0] as Vector2).distance_squared_to(pair[1]) > first.distance_squared_to(last):
			first = pair[0]
			last = pair[1]
	var length_sq := first.distance_squared_to(last)
	if length_sq < 0.000001:
		return null
	var line: Array = [PackedVector2Array([first, last])]
	var cut := false
	for index in near:
		var next: Array = []
		for piece: PackedVector2Array in line:
			if Geometry2D.intersect_polyline_with_polygon(piece, _polygons[index]).is_empty():
				next.append(piece)
				continue
			cut = true
			next.append_array(Geometry2D.clip_polyline_with_polygon(piece, _polygons[index]))
		line = next
	if not cut:
		return null
	var at := PackedFloat32Array()
	for point: Vector2 in points:
		at.append((point - first).dot(last - first) / length_sq)
	var out: Array = []
	for piece: PackedVector2Array in line:
		var t0 := (piece[0] - first).dot(last - first) / length_sq
		var t1 := (piece[piece.size() - 1] - first).dot(last - first) / length_sq
		var shape: Array = [[Vector3(1, 0, 0), at[0]], [Vector3(0, 1, 0), at[1]], [Vector3(0, 0, 1), at[2]]]
		shape = _keep(shape, minf(t0, t1), 1.0)
		shape = _keep(shape, maxf(t0, t1), -1.0)
		for i in range(1, shape.size() - 1):
			out.append(PackedVector3Array([shape[0][0], shape[i][0], shape[i + 1][0]]))
	return out


## Sutherland-Hodgman on [weights, t] pairs: keeps the side where (t - limit) * sign >= 0.
static func _keep(shape: Array, limit: float, sign_value: float) -> Array:
	var out: Array = []
	for i in shape.size():
		var a: Array = shape[i]
		var b: Array = shape[(i + 1) % shape.size()]
		var da: float = (float(a[1]) - limit) * sign_value
		var db: float = (float(b[1]) - limit) * sign_value
		if da >= -0.00001:
			out.append(a)
		if (da > 0.00001 and db < -0.00001) or (da < -0.00001 and db > 0.00001):
			var k := da / (da - db)
			out.append([(a[0] as Vector3).lerp(b[0], k), limit])
	return out


func _near(box: Rect2, height: float, own: Array[StringName]) -> PackedInt32Array:
	var out := PackedInt32Array()
	var seen: Dictionary = {}
	for cell in _cells_of(box):
		for index: int in _cells.get(cell, PackedInt32Array()):
			if seen.has(index):
				continue
			seen[index] = true
			if _owners[index] in own or absf(_heights[index] - height) > LEVEL_M:
				continue
			if _bounds[index].intersects(box, true):
				out.append(index)
	return out


static func _cells_of(box: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in range(floori(box.position.x / CELL_M), floori(box.end.x / CELL_M) + 1):
		for z in range(floori(box.position.y / CELL_M), floori(box.end.y / CELL_M) + 1):
			out.append(Vector2i(x, z))
	return out
