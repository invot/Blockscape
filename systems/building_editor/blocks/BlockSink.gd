extends RefCounted
## Fast triangle collector for the block mesher: flat shaded, one surface per
## material, no vertex welding. The editor rebuilds a whole building on every click,
## so this avoids MeshSurfaceSet's per-vertex lookup.

var _vertices: Dictionary = {} ## material -> PackedVector3Array
var _normals: Dictionary = {}


func tri(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, material: StringName) -> void:
	var cross := (b - a).cross(c - a)
	if cross.length_squared() <= 0.0000000001:
		return
	# Godot's front face is the negated right-hand cross (see MeshSurfaceSet).
	if cross.dot(normal) > 0.0:
		var swap := b
		b = c
		c = swap
	if not _vertices.has(material):
		_vertices[material] = PackedVector3Array()
		_normals[material] = PackedVector3Array()
	var unit := normal.normalized()
	# Packed arrays are values: append through the dictionary entry.
	_vertices[material].append_array(PackedVector3Array([a, b, c]))
	_normals[material].append_array(PackedVector3Array([unit, unit, unit]))


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, material: StringName) -> void:
	tri(a, b, c, normal, material)
	tri(a, c, d, normal, material)


## A flat rectangle in a wall frame (+X along the wall, +Y up, +Z out), facing out.
func face(frame: Transform3D, u0: float, u1: float, y0: float, y1: float, w: float, material: StringName) -> void:
	quad(frame * Vector3(u0, y0, w), frame * Vector3(u1, y0, w), frame * Vector3(u1, y1, w),
		frame * Vector3(u0, y1, w), frame.basis.z, material)


## A box centred at `center` in `frame`. `back` = false skips the face turned into
## the wall.
func box(frame: Transform3D, center: Vector3, size: Vector3, material: StringName, back: bool = false) -> void:
	var half := size * 0.5
	var origin := frame * center
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		var a := frame.basis[u] * half[u]
		var b := frame.basis[v] * half[v]
		for side: float in [-1.0, 1.0]:
			if axis == 2 and side < 0.0 and not back:
				continue
			var normal := frame.basis[axis] * side
			var o := origin + normal * half[axis]
			quad(o - a - b, o + a - b, o + a + b, o - a + b, normal, material)


## A faceted blob (icosahedron) for leaves and shrubs.
func blob(center: Vector3, radius: Vector3, material: StringName, turn: float = 0.0) -> void:
	var t := 1.618034
	var raw: Array[Vector3] = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1),
	]
	var points: Array[Vector3] = []
	for point in raw:
		points.append(point.normalized().rotated(Vector3.UP, turn) * radius + center)
	const FACES := [
		0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1,
	]
	for i in range(0, FACES.size(), 3):
		var a := points[FACES[i]]
		var b := points[FACES[i + 1]]
		var c := points[FACES[i + 2]]
		tri(a, b, c, (a + b + c) / 3.0 - center, material)


func is_empty() -> bool:
	return _vertices.is_empty()


func triangle_count() -> int:
	var total := 0
	for material in _vertices:
		total += _vertices[material].size() / 3
	return total


func commit(materials: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var keys := _vertices.keys()
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for material in keys:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vertices[material]
		arrays[Mesh.ARRAY_NORMAL] = _normals[material]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var found: Variant = materials.get(material, null)
		if found == null and not materials.is_empty() and String(material).contains("|"):
			found = BuildingMaterials.get_material(material)
		if found is Material:
			mesh.surface_set_material(mesh.get_surface_count() - 1, found)
	return mesh


## Feed the same triangles into the shared surface set, for callers that merge the
## building with other geometry.
func pour(into: MeshSurfaceSet) -> void:
	for material in _vertices:
		var vertices: PackedVector3Array = _vertices[material]
		var normals: PackedVector3Array = _normals[material]
		for i in range(0, vertices.size(), 3):
			into.add_triangle(vertices[i], vertices[i + 1], vertices[i + 2], normals[i], material)
