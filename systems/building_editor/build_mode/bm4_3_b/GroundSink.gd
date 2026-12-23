extends "res://systems/building_editor/blocks/BlockSink.gd"
## Build mode BM4.3: the block mesher's collector, which also notes the pieces that lie on
## the lawn beside the walls: steps, porch floors, piers, flower beds. What is drawn does
## not change, and what is noted can never differ from what is drawn.

## A piece whose foot is higher than this hangs over the grass and leaves it alone.
const FOOT := 0.12
## Thinner things (plinths, fence rails, posts, legs) keep the grass right up to them.
const THIN := 0.24
const SMALL := 0.12

## Plan metres, in the order they were drawn.
var ground: Array[PackedVector2Array] = []


func box(frame: Transform3D, center: Vector3, size: Vector3, material: StringName, back: bool = false) -> void:
	super(frame, center, size, material, back)
	if minf(size.x, size.z) < THIN or size.x * size.z < SMALL:
		return
	var middle := frame * center
	if middle.y - size.y * 0.5 > FOOT:
		return
	var across := frame.basis.x * size.x * 0.5
	var out := frame.basis.z * size.z * 0.5
	var corners := PackedVector2Array()
	for way: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var corner := middle + across * way.x + out * way.y
		corners.append(Vector2(corner.x, corner.z))
	ground.append(corners)
