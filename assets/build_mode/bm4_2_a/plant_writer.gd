extends RefCounted
## Collects one vertex-coloured surface with wind weights (BM4.2 generator).
## Weights: x stem lean, y limb sway, z leaf flutter, all in metres at wind
## strength 1; w phase. A vertex at or below the root never gets a stem weight.

const FORMAT := Mesh.ARRAY_CUSTOM_RGBA_HALF << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT

var points := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
var weights := PackedColorArray()
var indices := PackedInt32Array()


func vertex(p: Vector3, normal: Vector3, tint: Color, weight: Color, uv := Vector2.ZERO) -> int:
	points.append(p)
	normals.append(normal.normalized())
	colors.append(tint)
	weights.append(weight)
	uvs.append(uv)
	return points.size() - 1


func tri(a: int, b: int, c: int) -> void:
	indices.append_array([a, b, c])


func commit(mesh: ArrayMesh, material: Material, surface_name: String) -> void:
	var packed := PackedByteArray()
	packed.resize(weights.size() * 8)
	for i in weights.size():
		var w := weights[i]
		packed.encode_half(i * 8, w.r)
		packed.encode_half(i * 8 + 2, w.g)
		packed.encode_half(i * 8 + 4, w.b)
		packed.encode_half(i * 8 + 6, w.a)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = packed
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, FORMAT)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	mesh.surface_set_name(mesh.get_surface_count() - 1, surface_name)


## A tapering, arching strip rooted at `base`. `reach` is the horizontal travel of
## the tip and `sway` its lean in metres. Normals lean up so turf lights as ground.
func blade(base: Vector3, yaw: float, height: float, reach: float, width: float, low: Color, high: Color,
		sway: float, phase: float, segments := 2, belly := 0.75, flutter := 0.0) -> Vector3:
	var out := Vector3(cos(yaw), 0, sin(yaw))
	var side := Vector3(-out.z, 0, out.x)
	var normal := Vector3.UP * 0.9 + out * 0.35
	var rows: Array[Vector2i] = []
	var tip := Vector3.ZERO
	for i in segments + 1:
		var t := float(i) / segments
		var p := base + out * reach * t * t + Vector3.UP * height * (t - 0.16 * t * t * minf(1.0, reach / height))
		var weight := Color(sway * t * t, 0, flutter * t, phase)
		var tint := low.lerp(high, t)
		if i == segments:
			var last := vertex(p, normal, tint, weight)
			tri(rows[-1].x, rows[-1].y, last)
			tip = p
			break
		var half := width * 0.5 * (belly + (1.0 - belly) * sin(PI * minf(1.0, t * 1.3 + 0.18)))
		var row := Vector2i(vertex(p - side * half, normal, tint, weight), vertex(p + side * half, normal, tint, weight))
		if not rows.is_empty():
			tri(rows[-1].x, rows[-1].y, row.x)
			tri(row.x, rows[-1].y, row.y)
		rows.append(row)
	return tip


## A flat or cupped flower: a fan of pointed petals with its own centre colour.
func bloom(at: Vector3, radius: float, petals: int, tint: Color, heart: Color, cup: float, weight: Color,
		tilt := Vector3.UP, yaw := 0.0) -> void:
	var turn := Basis(Quaternion(Vector3.UP, tilt.normalized())) * Basis(Vector3.UP, yaw)
	for i in petals:
		var a := TAU * i / petals
		var gap := TAU / petals * 0.46
		var hub := vertex(at, turn * Vector3.UP, tint.darkened(0.16), weight)
		var left := vertex(at + turn * Vector3(cos(a - gap) * 0.66, cup * 0.6, sin(a - gap) * 0.66) * radius, turn * Vector3.UP, tint, weight)
		var tip := vertex(at + turn * Vector3(cos(a), cup, sin(a)) * radius, turn * Vector3.UP, tint.lightened(0.12), weight)
		var right := vertex(at + turn * Vector3(cos(a + gap) * 0.66, cup * 0.6, sin(a + gap) * 0.66) * radius, turn * Vector3.UP, tint, weight)
		tri(hub, left, tip)
		tri(hub, tip, right)
	if heart.a > 0.0:
		gem(at + turn * Vector3.UP * radius * 0.08, Vector3(radius * 0.3, radius * 0.2, radius * 0.3), heart, weight)


## Eight faces: seed heads, fruit, clover flowers.
func gem(at: Vector3, size: Vector3, tint: Color, weight: Color) -> void:
	var ring: Array[int] = []
	for i in 4:
		var d := Vector3(cos(i * PI / 2), 0, sin(i * PI / 2))
		ring.append(vertex(at + d * size, d + Vector3.UP * 0.3, tint, weight))
	var top := vertex(at + Vector3.UP * size.y, Vector3.UP, tint.lightened(0.12), weight)
	var low := vertex(at + Vector3.DOWN * size.y, Vector3.DOWN, tint.darkened(0.25), weight)
	for i in 4:
		tri(ring[i], ring[(i + 1) % 4], top)
		tri(ring[(i + 1) % 4], ring[i], low)


## Shaped rows of (position, half width) as one leaf, with a pale or dark midrib.
func leaf(rows: Array, side: Vector3, normal: Vector3, edge: Color, rib: Color, sways: Array, phase: float, flutter := 0.0) -> void:
	var previous: Array[int] = []
	for i in rows.size():
		var p: Vector3 = rows[i][0]
		var half: float = rows[i][1]
		var weight := Color(sways[i], 0, flutter * i / rows.size(), phase)
		var row: Array[int] = [vertex(p - side * half + normal * half * 0.3, normal - side * 0.3, edge, weight),
			vertex(p, normal, rib, weight), vertex(p + side * half + normal * half * 0.3, normal + side * 0.3, edge, weight)]
		if not previous.is_empty():
			for k in 2:
				tri(previous[k], previous[k + 1], row[k])
				tri(row[k], previous[k + 1], row[k + 1])
		previous = row
