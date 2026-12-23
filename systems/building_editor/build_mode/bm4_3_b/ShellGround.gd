extends MeshSurfaceSet
## Build mode BM4.3: collects nothing to draw, only the low level pieces (steps, porch
## floors) that a stock or drawn shell lays on the lawn, in metres from its middle.

## A tread higher than this is a table, a planter or a balcony, not a step.
const HIGH := 0.6
const SMALL := 0.12

var ground: Array[PackedVector2Array] = []


func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, _material: StringName) -> void:
	if normal.y < 0.7 * normal.length() or maxf(maxf(a.y, b.y), maxf(c.y, d.y)) > HIGH:
		return
	var piece := PackedVector2Array([Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z), Vector2(d.x, d.z)])
	if absf(Geom2D.signed_area(piece)) > SMALL:
		ground.append(piece)


func add_triangle(_a: Vector3, _b: Vector3, _c: Vector3, _normal: Vector3, _material: StringName) -> void:
	pass
