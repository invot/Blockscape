class_name MeshSurface
extends RefCounted
## One material surface being accumulated: vertices, explicit normals, UV, UV2 and
## indices. Every quad is wound against its intended normal, so a caller never has to
## reason about the plan -> 3D normal flip twice. skills/03-roads-geometry.md §3.
##
## Packed arrays live on the instance (not in a Dictionary) because packed arrays are
## passed by value in GDScript: mutating a copy inside an Array would be lost.

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()
var indices := PackedInt32Array()


func is_empty() -> bool:
	return vertices.is_empty() or indices.is_empty()


## Godot treats **clockwise** triangles as front-facing, i.e. a triangle is drawn from the
## side *opposite* its right-hand-rule normal. Both helpers therefore store the winding
## whose geometric normal points away from `normal`, so a caller always passes the way the
## face should be seen. (This is why the junction slabs, whose indices come from
## `Geometry2D.triangulate_polygon()` with the same 2D winding, were the only surfaces that
## showed up before: they happened to be wound the way the renderer wants.)
##
## `corners` in cyclic order; triangles (0,1,2) and (0,2,3), flipped when the first
## triangle's geometric normal agrees with `normal`.
func add_quad(corners: Array, normal: Vector3, corner_uvs: Array, corner_uv2s: Array) -> void:
	if corners.size() < 4 or corner_uvs.size() < 4 or corner_uv2s.size() < 4:
		return
	var p0: Vector3 = corners[0]
	var p1: Vector3 = corners[1]
	var p2: Vector3 = corners[2]
	var p3: Vector3 = corners[3]
	var base := vertices.size()
	vertices.append_array(PackedVector3Array([p0, p1, p2, p3]))
	for i in 4:
		normals.append(normal)
		uvs.append(corner_uvs[i])
		uv2s.append(corner_uv2s[i])
	var facing := (p1 - p0).cross(p2 - p0)
	if facing.dot(normal) > 0.0:
		indices.append_array(PackedInt32Array([base, base + 2, base + 1, base, base + 3, base + 2]))
	else:
		indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))


func add_triangle(
	a: Vector3, b: Vector3, c: Vector3, normal: Vector3,
	uv_a: Vector2, uv_b: Vector2, uv_c: Vector2,
	uv2_a: Vector2, uv2_b: Vector2, uv2_c: Vector2
) -> void:
	var base := vertices.size()
	vertices.append_array(PackedVector3Array([a, b, c]))
	normals.append_array(PackedVector3Array([normal, normal, normal]))
	uvs.append_array(PackedVector2Array([uv_a, uv_b, uv_c]))
	uv2s.append_array(PackedVector2Array([uv2_a, uv2_b, uv2_c]))
	if (b - a).cross(c - a).dot(normal) > 0.0:
		indices.append_array(PackedInt32Array([base, base + 2, base + 1]))
	else:
		indices.append_array(PackedInt32Array([base, base + 1, base + 2]))


func to_arrays() -> Array:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays
