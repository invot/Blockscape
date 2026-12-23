class_name TerrainProtection
extends RefCounted
## Where the terrain brush must leave the ground alone: under buildings, the lots
## they stand on, and roads. A road mesh or a house does not follow the ground, so
## moving it would leave them floating or buried. A vacant lot stays free to shape.
##
## The masks live in the canvas's ProtectionMap, which redraws only what changed.


## One byte per heightmap pixel, or an empty array when the district has nothing built.
static func build_mask(canvas: TerrainCanvas) -> PackedByteArray:
	if canvas == null:
		return PackedByteArray()
	canvas.protection.update()
	return canvas.protection.brush.duplicate()


## Water can pass under a span, but the bridgeheads must stay on solid land.
static func water_mask(canvas: TerrainCanvas) -> PackedByteArray:
	if canvas == null:
		return PackedByteArray()
	canvas.protection.update()
	return canvas.protection.water.duplicate()


## Where nothing may be planted: buildings and roads, but not the rest of a built lot.
## ProtectionMap.NO_TREES marks the strip along a wall where only small plants fit.
static func planting_mask(canvas: TerrainCanvas) -> PackedByteArray:
	if canvas == null:
		return PackedByteArray()
	canvas.protection.update()
	return canvas.protection.planting.duplicate()


static func covers(mask: PackedByteArray, canvas: TerrainCanvas, at: Vector2) -> bool:
	return value_at(mask, canvas, at) != 0


static func value_at(mask: PackedByteArray, canvas: TerrainCanvas, at: Vector2) -> int:
	if mask.is_empty():
		return 0
	var resolution := canvas.get_resolution()
	var pixel := canvas.world_to_pixel(at.x, at.y)
	var x := clampi(roundi(pixel.x), 0, resolution - 1)
	var y := clampi(roundi(pixel.y), 0, resolution - 1)
	return mask[y * resolution + x]
