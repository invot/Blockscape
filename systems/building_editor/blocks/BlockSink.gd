extends RefCounted
## Fast triangle collector for the block mesher: flat shaded, one surface per
## material, no vertex welding. The editor rebuilds a whole building on every click,
## so this avoids MeshSurfaceSet's per-vertex lookup.

## The outward directions of a box, six corners a face: left, right, bottom, top, the
## face to the wall (-Z), front. The open one has no face to the wall.
static var _box_normals := PackedVector3Array([
	Vector3(-1, 0, 0), Vector3(-1, 0, 0), Vector3(-1, 0, 0),
	Vector3(-1, 0, 0), Vector3(-1, 0, 0), Vector3(-1, 0, 0),
	Vector3(1, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 0),
	Vector3(1, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 0),
	Vector3(0, -1, 0), Vector3(0, -1, 0), Vector3(0, -1, 0),
	Vector3(0, -1, 0), Vector3(0, -1, 0), Vector3(0, -1, 0),
	Vector3(0, 1, 0), Vector3(0, 1, 0), Vector3(0, 1, 0),
	Vector3(0, 1, 0), Vector3(0, 1, 0), Vector3(0, 1, 0),
	Vector3(0, 0, -1), Vector3(0, 0, -1), Vector3(0, 0, -1),
	Vector3(0, 0, -1), Vector3(0, 0, -1), Vector3(0, 0, -1),
	Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1),
	Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1),
])
static var _box_normals_open := _box_normals.slice(0, 24) + _box_normals.slice(30)
## Way of a frame -> what every box and face in it shares; see _way().
static var _ways: Dictionary = {}
const WAYS_KEPT := 512

var _vertices: Dictionary = {} ## material -> PackedVector3Array
var _normals: Dictionary = {}

## Drawn pieces of the last previews (BM11.2, PieceBook), or null: then everything is drawn.
var book: RefCounted = null

## Where the pieces of a building begin (BM10.1), kept only when asked for: motion moves pieces,
## the mesh itself is the same either way. [{kind, owner, frame, wall, from: {material: corners}}]
var recording := false
var marks: Array[Dictionary] = []


## What follows is one piece, until the next mark. `frame`: where it stands, +Z out of its wall.
func mark(kind: StringName, owner: String, frame: Transform3D, wall: StringName = &"") -> void:
	if not recording:
		return
	var from := {}
	for material: StringName in _vertices:
		from[material] = _vertices[material].size()
	marks.append({"kind": kind, "owner": owner, "frame": frame, "wall": wall, "from": from})


func corners_of(material: StringName) -> PackedVector3Array:
	return _vertices.get(material, PackedVector3Array())


func normals_of(material: StringName) -> PackedVector3Array:
	return _normals.get(material, PackedVector3Array())


func materials_used() -> Array:
	return _vertices.keys()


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


func _add(vertices: PackedVector3Array, normals: PackedVector3Array, material: StringName) -> void:
	if not _vertices.has(material):
		# Copies: what _way() and a PieceBook keep must not grow with the building.
		_vertices[material] = vertices.duplicate()
		_normals[material] = normals.duplicate()
		return
	_vertices[material].append_array(vertices)
	_normals[material].append_array(normals)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, material: StringName) -> void:
	var first := (b - a).cross(c - a)
	var second := (c - a).cross(d - a)
	if first.length_squared() <= 0.0000000001 or second.length_squared() <= 0.0000000001:
		tri(a, b, c, normal, material)
		tri(a, c, d, normal, material)
		return
	var corners := PackedVector3Array([a, b, c, a, c, d])
	if first.dot(normal) > 0.0:
		corners[1] = c
		corners[2] = b
	if second.dot(normal) > 0.0:
		corners[4] = d
		corners[5] = c
	var unit := normal.normalized()
	_add(corners, PackedVector3Array([unit, unit, unit, unit, unit, unit]), material)


## What a frame turned like this gives every box and face: [the box fits a scaled unit box,
## its corners, its normals, both without the face to the wall, the normals of a face, not mirrored].
static func _way(turn: Basis) -> Array:
	var known: Variant = _ways.get(turn)
	if known != null:
		return known
	var swap := turn.determinant() > 0.0
	var straight := true
	for axis in 3:
		var a := turn[axis].abs()
		straight = straight and (a == Vector3.RIGHT or a == Vector3.UP or a == Vector3.BACK)
	var corners := PackedVector3Array()
	for axis in 3:
		var unit := Vector3.ZERO
		unit[axis] = 1.0
		var a := Vector3.ZERO
		a[(axis + 1) % 3] = 1.0
		var b := Vector3.ZERO
		b[(axis + 2) % 3] = 1.0
		corners.append_array(PackedVector3Array([-unit - a - b, -unit + a - b, -unit + a + b, -unit - a - b, -unit + a + b, -unit - a + b]) if swap \
			else PackedVector3Array([-unit - a - b, -unit + a + b, -unit + a - b, -unit - a - b, -unit - a + b, -unit + a + b]))
		corners.append_array(PackedVector3Array([unit - a - b, unit + a + b, unit + a - b, unit - a - b, unit - a + b, unit + a + b]) if swap \
			else PackedVector3Array([unit - a - b, unit + a - b, unit + a + b, unit - a - b, unit + a + b, unit - a + b]))
	var ways := Transform3D(Basis(turn.x.normalized(), turn.y.normalized(), turn.z.normalized()), Vector3.ZERO)
	var out := turn.z.normalized()
	var made := [straight, corners, ways * _box_normals, corners.slice(0, 24) + corners.slice(30), ways * _box_normals_open,
		PackedVector3Array([out, out, out, out, out, out]), swap]
	if _ways.size() >= WAYS_KEPT:
		_ways = {}
	_ways[turn] = made
	return made


## A flat rectangle in a wall frame (+X along the wall, +Y up, +Z out), facing out.
func face(frame: Transform3D, u0: float, u1: float, y0: float, y1: float, w: float, material: StringName) -> void:
	if u1 > u0 and y1 > y0 and (u1 - u0) * (y1 - y0) > 0.0001:
		var way := _way(frame.basis)
		var a := Vector3(u0, y0, w)
		var c := Vector3(u1, y1, w)
		_add(frame * (PackedVector3Array([a, c, Vector3(u1, y0, w), a, Vector3(u0, y1, w), c]) if way[6] else PackedVector3Array([a, Vector3(u1, y0, w), c, a, c, Vector3(u0, y1, w)])),
			way[5], material)
		return
	quad(frame * Vector3(u0, y0, w), frame * Vector3(u1, y0, w), frame * Vector3(u1, y1, w),
		frame * Vector3(u0, y1, w), frame.basis.z, material)


## A box centred at `center` in `frame`. `back` = false skips the face turned into
## the wall.
func box(frame: Transform3D, center: Vector3, size: Vector3, material: StringName, back: bool = false) -> void:
	if minf(size.x, minf(size.y, size.z)) > 0.001:
		var turn := frame.basis
		var way := _way(turn)
		var middle := frame * center
		var reach := size * 0.5
		if way[0]:
			# Along the axes every corner is one addition, so this gives the same bits as below.
			var place := Transform3D(Basis(turn.x * reach.x, turn.y * reach.y, turn.z * reach.z), middle)
			_add(place * (way[1] if back else way[3] as PackedVector3Array), way[2] if back else way[4], material)
			return
		# The corners are worked out in a fixed order of additions: stored buildings are
		# checked bit for bit against what they drew before.
		var swap: bool = way[6]
		var corners := PackedVector3Array()
		for axis in 3:
			var a := turn[(axis + 1) % 3] * reach[(axis + 1) % 3]
			var b := turn[(axis + 2) % 3] * reach[(axis + 2) % 3]
			if axis < 2 or back:
				var o := middle + turn[axis] * -1.0 * reach[axis]
				var p := o - a - b
				var q := o + a + b
				if swap:
					corners.append_array(PackedVector3Array([p, o + a - b, q, p, q, o - a + b]))
				else:
					corners.append_array(PackedVector3Array([p, q, o + a - b, p, o - a + b, q]))
			var m := middle + turn[axis] * reach[axis]
			var r := m - a - b
			var t := m + a + b
			if swap:
				corners.append_array(PackedVector3Array([r, t, m + a - b, r, m - a + b, t]))
			else:
				corners.append_array(PackedVector3Array([r, m + a - b, t, r, t, m - a + b]))
		_add(corners, way[2] if back else way[4], material)
		return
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
		if found == null and not materials.is_empty():
			found = BuildingMaterials.surface(material)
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
