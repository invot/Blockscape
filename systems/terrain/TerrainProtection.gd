class_name TerrainProtection
extends RefCounted
## Where the terrain brush must leave the ground alone: under buildings, the lots
## they stand on, and roads. A road mesh or a house does not follow the ground, so
## moving it would leave them floating or buried. A vacant lot stays free to shape.


## One byte per heightmap pixel, or an empty array when the district has nothing built.
static func build_mask(canvas: TerrainCanvas) -> PackedByteArray:
	return _build(canvas, false)


## Water can pass under a span, but the bridgeheads must stay on solid land.
static func water_mask(canvas: TerrainCanvas) -> PackedByteArray:
	return _build(canvas, true)


static func _build(canvas: TerrainCanvas, under_bridges: bool) -> PackedByteArray:
	var mask := PackedByteArray()
	if canvas == null:
		return mask
	var polygons: Array[PackedVector2Array] = []
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	if registry != null:
		for instance in registry.get_all():
			polygons.append(instance.get_footprint_world())
		var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
		if parcels != null:
			for lot in parcels.get_parcels():
				for id in lot.building_ids:
					if registry.has(id):
						polygons.append(lot.get_polygon())
						break
	var segments := RoadService.get_segments()
	if polygons.is_empty() and segments.is_empty():
		return mask
	var resolution := canvas.get_resolution()
	mask.resize(resolution * resolution)
	# A pixel just outside an outline still shapes the ground just inside it.
	var margin := canvas.get_pixel_spacing()
	for polygon in polygons:
		for grown in Geometry2D.offset_polygon(polygon, margin):
			_fill_polygon(mask, canvas, grown)
	for segment in segments:
		var line := segment.get_plan_polyline()
		var reach := segment.get_total_width() * 0.5 + margin
		if under_bridges and segment.is_bridge and line.size() >= 2:
			var across := line[0].direction_to(line[-1]).orthogonal() * reach
			for end: Vector2 in [line[0], line[-1]]:
				_fill_capsule(mask, canvas, end - across, end + across, margin + 1.0)
			continue
		for index in line.size() - 1:
			_fill_capsule(mask, canvas, line[index], line[index + 1], reach)
	return mask


static func covers(mask: PackedByteArray, canvas: TerrainCanvas, at: Vector2) -> bool:
	if mask.is_empty():
		return false
	var resolution := canvas.get_resolution()
	var pixel := canvas.world_to_pixel(at.x, at.y)
	var x := clampi(roundi(pixel.x), 0, resolution - 1)
	var y := clampi(roundi(pixel.y), 0, resolution - 1)
	return mask[y * resolution + x] != 0


static func _pixels(canvas: TerrainCanvas, area: Rect2) -> Rect2i:
	var last := canvas.get_resolution() - 1
	var from := canvas.world_to_pixel(area.position.x, area.position.y)
	var to := canvas.world_to_pixel(area.end.x, area.end.y)
	var x0 := clampi(floori(from.x), 0, last)
	var y0 := clampi(floori(from.y), 0, last)
	var x1 := clampi(ceili(to.x), 0, last)
	var y1 := clampi(ceili(to.y), 0, last)
	return Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)


static func _fill_polygon(mask: PackedByteArray, canvas: TerrainCanvas, polygon: PackedVector2Array) -> void:
	if polygon.size() < 3:
		return
	var area := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		area = area.expand(point)
	var resolution := canvas.get_resolution()
	var pixels := _pixels(canvas, area)
	for y in range(pixels.position.y, pixels.end.y):
		for x in range(pixels.position.x, pixels.end.x):
			if Geometry2D.is_point_in_polygon(canvas.pixel_to_world(x, y), polygon):
				mask[y * resolution + x] = 1


static func _fill_capsule(mask: PackedByteArray, canvas: TerrainCanvas, a: Vector2, b: Vector2, reach: float) -> void:
	var resolution := canvas.get_resolution()
	var pixels := _pixels(canvas, Rect2(a, Vector2.ZERO).expand(b).grow(reach))
	for y in range(pixels.position.y, pixels.end.y):
		for x in range(pixels.position.x, pixels.end.x):
			var point := canvas.pixel_to_world(x, y)
			if point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)) <= reach:
				mask[y * resolution + x] = 1
