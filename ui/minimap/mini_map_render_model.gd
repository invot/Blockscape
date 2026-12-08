class_name MiniMapRenderModel
extends RefCounted
## Everything one minimap frame draws, in local control coordinates.
## MiniMapView._draw only walks this model with draw_* calls, so a headless test can
## assert the picture ("two layers, no frustum") without a rendering server.

const INSET := 6.0
const GRID_STEP := 9.5

var background := Rect2()
var ring := Rect2()
var grid := PackedVector2Array()  ## line pairs
var contours := PackedVector2Array()  ## line pairs
var parcels: Array[Dictionary] = []  ## {"polygon": PackedVector2Array, "color": Color}
var roads := PackedVector2Array()  ## line pairs
var frustum: Array[PackedVector2Array] = []  ## clipped polygons
var has_camera := false


static func build(
	snapshot: MiniMapSnapshot,
	bounds_rect: Rect2,
	control_size: Vector2,
	frustum_world: PackedVector2Array
) -> MiniMapRenderModel:
	var model := MiniMapRenderModel.new()
	model.background = Rect2(Vector2.ZERO, control_size)
	model.ring = model.background.grow(-1.5)
	if control_size.x <= 0.0 or control_size.y <= 0.0:
		return model
	var inner := model.background.grow(-INSET)
	model.grid = grid_lines(inner)

	for entry in snapshot.parcels:
		var polygon: PackedVector2Array = entry.get("polygon", PackedVector2Array())
		var mapped := PackedVector2Array()
		for point in polygon:
			mapped.append(map_point(bounds_rect, inner, point))
		if mapped.size() >= 3:
			model.parcels.append({"polygon": mapped, "color": entry.get("color", Tokens.PEARL_300)})

	for i in range(0, snapshot.contours.size() - 1, 2):
		model.contours.append(map_point(bounds_rect, inner, snapshot.contours[i]))
		model.contours.append(map_point(bounds_rect, inner, snapshot.contours[i + 1]))

	for road in snapshot.roads:
		model.roads.append(map_point(bounds_rect, inner, road["a"]))
		model.roads.append(map_point(bounds_rect, inner, road["b"]))

	model.has_camera = frustum_world.size() == 4
	if model.has_camera:
		var quad := PackedVector2Array()
		for point in frustum_world:
			quad.append(map_point(bounds_rect, inner, point))
		var clip := PackedVector2Array([
			inner.position,
			Vector2(inner.end.x, inner.position.y),
			inner.end,
			Vector2(inner.position.x, inner.end.y),
		])
		for polygon in Geometry2D.intersect_polygons(quad, clip):
			if polygon.size() >= 3:
				model.frustum.append(polygon)
	return model


func road_line_count() -> int:
	return roads.size() / 2


func contour_line_count() -> int:
	return contours.size() / 2


static func grid_lines(inner: Rect2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var x := inner.position.x
	while x <= inner.end.x:
		out.append(Vector2(x, inner.position.y))
		out.append(Vector2(x, inner.end.y))
		x += GRID_STEP
	var y := inner.position.y
	while y <= inner.end.y:
		out.append(Vector2(inner.position.x, y))
		out.append(Vector2(inner.end.x, y))
		y += GRID_STEP
	return out


## World metres -> minimap pixels. The district is square by contract (§8), so a
## single scale would work; using the rect keeps it correct if a scenario changes.
static func map_point(bounds_rect: Rect2, inner: Rect2, point: Vector2) -> Vector2:
	var span := Vector2(maxf(bounds_rect.size.x, 0.0001), maxf(bounds_rect.size.y, 0.0001))
	var normalised := (point - bounds_rect.position) / span
	# Clamp to the map: geometry outside the district must not draw over the bar.
	normalised = Vector2(clampf(normalised.x, 0.0, 1.0), clampf(normalised.y, 0.0, 1.0))
	return inner.position + normalised * inner.size


static func unmap_point(bounds_rect: Rect2, inner: Rect2, pixel: Vector2) -> Vector2:
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return bounds_rect.get_center()
	var normalised := (pixel - inner.position) / inner.size
	normalised.x = clampf(normalised.x, 0.0, 1.0)
	normalised.y = clampf(normalised.y, 0.0, 1.0)
	return bounds_rect.position + normalised * bounds_rect.size
