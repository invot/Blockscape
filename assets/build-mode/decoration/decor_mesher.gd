extends RefCounted
## BM9.2: collects one indexed surface of decoration geometry. Each vertex carries its
## fixed colour, finish and tint slot (see decor.gdshader). Preload; no class_name.

var positions := PackedVector3Array()
var normals := PackedVector3Array()
## Fixed colours go into CUSTOM0, linear: COLOR stays free for a batch's tint.
var colours := PackedFloat32Array()
var finish := PackedVector2Array()
var tint := PackedVector2Array()
var indices := PackedInt32Array()
## Set by paint(), used by every triangle that follows.
var _colour := Color.WHITE
var _finish := Vector2(0.7, 0.0)
var _tint := Vector2.ZERO


## `slot` 0 keeps `colour`; 1 and 2 multiply the player's tint by it.
func paint(slot: int, colour := Color.WHITE, roughness := 0.7, metallic := 0.0, glow := 0.0) -> void:
	_colour = colour.srgb_to_linear()
	_finish = Vector2(roughness, metallic)
	_tint = Vector2(slot, glow)


func _vertex(p: Vector3, n: Vector3) -> int:
	positions.append(p)
	normals.append(n)
	colours.append_array([_colour.r, _colour.g, _colour.b])
	finish.append(_finish)
	tint.append(_tint)
	return positions.size() - 1


## Wound so that the front faces the given normals.
func tri_smooth(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3) -> void:
	var i := _vertex(a, na)
	var j := _vertex(b, nb)
	var k := _vertex(c, nc)
	if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:
		indices.append_array([i, k, j])
	else:
		indices.append_array([i, j, k])


func tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	tri_smooth(a, b, c, n, n, n)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	tri(a, b, c, n)
	tri(a, c, d, n)


## A box of `size` centred on the frame's origin.
func box_at(frame: Transform3D, size: Vector3) -> void:
	var h := size * 0.5
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = h[(axis + 1) % 3]
			var v := Vector3.ZERO
			v[(axis + 2) % 3] = h[(axis + 2) % 3]
			var m := n * h[axis]
			quad(frame * (m - u - v), frame * (m + u - v), frame * (m + u + v), frame * (m - u + v),
				(frame.basis * n).normalized())


func box(centre: Vector3, size: Vector3) -> void:
	box_at(Transform3D(Basis.IDENTITY, centre), size)


## A box from the low corner to the high corner.
func span(low: Vector3, high: Vector3) -> void:
	box((low + high) * 0.5, high - low)


## A square bar from a to b (a != b).
func bar(a: Vector3, b: Vector3, thick: float) -> void:
	var up := b - a
	var length := up.length()
	if length < 0.001:
		return
	up /= length
	var helper := Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT
	var side := up.cross(helper).normalized()
	var basis := Basis(side, up, side.cross(up).normalized())
	box_at(Transform3D(basis, (a + b) * 0.5), Vector3(thick, length, thick))


## A round part along the frame's +y from 0 to `height`. With `sides` a multiple of 4 the
## rim touches exactly +-radius on the frame's x and z.
func round_at(frame: Transform3D, bottom: float, top: float, height: float, sides: int,
		cap_top := true, cap_bottom := false) -> void:
	for i in sides:
		var a := TAU * i / sides
		var b := TAU * (i + 1) / sides
		var pa := Vector3(cos(a), 0.0, sin(a))
		var pb := Vector3(cos(b), 0.0, sin(b))
		var rise := Vector3(0.0, (bottom - top) / maxf(height, 0.001), 0.0)
		var na := (frame.basis * (pa + rise)).normalized()
		var nb := (frame.basis * (pb + rise)).normalized()
		var la := frame * (pa * bottom)
		var lb := frame * (pb * bottom)
		var ha := frame * (pa * top + Vector3(0, height, 0))
		var hb := frame * (pb * top + Vector3(0, height, 0))
		if top > 0.0005:
			tri_smooth(la, hb, ha, na, nb, na)
		if bottom > 0.0005:
			tri_smooth(la, lb, hb if top > 0.0005 else ha, na, nb, nb if top > 0.0005 else na)
		var axis := (frame.basis * Vector3.UP).normalized()
		if cap_top and top > 0.0005:
			tri(frame * Vector3(0, height, 0), ha, hb, axis)
		if cap_bottom and bottom > 0.0005:
			tri(frame.origin, la, lb, -axis)


func round_part(base: Vector3, bottom: float, top: float, height: float, sides: int,
		cap_top := true, cap_bottom := false) -> void:
	round_at(Transform3D(Basis.IDENTITY, base), bottom, top, height, sides, cap_top, cap_bottom)


## A low ball of `radii`; its six axis points are exactly on the box of the radii.
func ball(centre: Vector3, radii: Vector3, rings := 2) -> void:
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var x := Vector3(sx, 0, 0)
				var y := Vector3(0, sy, 0)
				var z := Vector3(0, 0, sz)
				for i in rings:
					for j in rings - i:
						var at := func(u: int, v: int) -> Vector3:
							var p := x * u + y * v + z * (rings - u - v)
							return p / maxf(p.length(), 0.001)
						var a: Vector3 = at.call(i, j)
						var b: Vector3 = at.call(i + 1, j)
						var c: Vector3 = at.call(i, j + 1)
						_ball_tri(centre, radii, a, b, c)
						if j < rings - i - 1:
							_ball_tri(centre, radii, b, at.call(i + 1, j + 1), c)


func _ball_tri(centre: Vector3, radii: Vector3, a: Vector3, b: Vector3, c: Vector3) -> void:
	var safe := radii.max(Vector3.ONE * 0.001)
	tri_smooth(centre + a * radii, centre + b * radii, centre + c * radii,
		(a / safe).normalized(), (b / safe).normalized(), (c / safe).normalized())


## Copy another mesh's first surface (shape only), painted with the current paint and
## kept inside `within`.
func add_mesh(mesh: Mesh, frame: Transform3D, within: AABB) -> void:
	if mesh == null:
		return
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var own: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var first := positions.size()
	for i in points.size():
		var n := frame.basis * own[i]
		_vertex((frame * points[i]).clamp(within.position, within.end),
			n.normalized() if n.length_squared() > 0.000001 else Vector3.UP)
	for i in order:
		indices.append(first + i)


func triangles() -> int:
	return indices.size() / 3


func commit() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_CUSTOM0] = colours
	arrays[Mesh.ARRAY_TEX_UV] = finish
	arrays[Mesh.ARRAY_TEX_UV2] = tint
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh
