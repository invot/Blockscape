class_name MiniMapRenderModel
extends RefCounted
## Everything one minimap frame draws, in local control coordinates.
## MiniMapView._draw only walks this model with draw_* calls, so a headless test can
## assert the picture ("two layers, no frustum") without a rendering server.
##
## A "layer" is one data class that actually draws: the grid is chrome and always
## counts, then parcels, roads, contours and the camera frustum only when they have
## something to draw and their toggle is on. `layers` is the exact list, in draw
## order, so a test can say "exactly 2 layers" without counting vertices.
##
## Hover and selection outlines are not layers: they highlight a parcel that is
## already inside the parcel layer, and hiding parcels hides them too.

const INSET := 6.0
const GRID_STEP := 9.5

const LAYER_GRID := &"grid"
const LAYER_PARCELS := &"parcels"
const LAYER_ROADS := &"roads"
const LAYER_CONTOURS := &"contours"
const LAYER_FRUSTUM := &"frustum"

var background := Rect2()
var ring := Rect2()
var grid := PackedVector2Array()  ## line pairs
var contours := PackedVector2Array()  ## line pairs
var parcels: Array[Dictionary] = []  ## {"polygon": PackedVector2Array, "color": Color}
var roads := PackedVector2Array()  ## line pairs
var frustum: Array[PackedVector2Array] = []  ## clipped polygons
var hover_outline := PackedVector2Array()  ## one closed-ish point ring
var selected_outline := PackedVector2Array()
var layers: Array[StringName] = []
var has_camera := false


## `layer_visibility` maps a LAYER_* id to a bool; a missing key means visible, so
## every existing caller keeps drawing the whole map.
static func build(
	snapshot: MiniMapSnapshot,
	bounds_rect: Rect2,
	control_size: Vector2,
	frustum_world: PackedVector2Array,
	layer_visibility: Dictionary = {}
) -> MiniMapRenderModel:
	var model := MiniMapRenderModel.new()
	model.background = Rect2(Vector2.ZERO, control_size)
	model.ring = model.background.grow(-1.5)
	if control_size.x <= 0.0 or control_size.y <= 0.0:
		return model
	var inner := model.background.grow(-INSET)

	model.grid = grid_lines(inner)
	model.layers.append(LAYER_GRID)

	if _visible(layer_visibility, LAYER_PARCELS) and not snapshot.parcels.is_empty():
		for entry in snapshot.parcels:
			var polygon: PackedVector2Array = entry.get("polygon", PackedVector2Array())
			var mapped := PackedVector2Array()
			for point in polygon:
				mapped.append(map_point(bounds_rect, inner, point))
			if mapped.size() >= 3:
				model.parcels.append({"polygon": mapped, "color": entry.get("color", Tokens.PEARL_300)})
		if not model.parcels.is_empty():
			model.layers.append(LAYER_PARCELS)
			model.hover_outline = _outline(snapshot, snapshot.hovered_id, bounds_rect, inner)
			model.selected_outline = _outline(snapshot, snapshot.selected_id, bounds_rect, inner)

	if _visible(layer_visibility, LAYER_ROADS) and not snapshot.roads.is_empty():
		for road in snapshot.roads:
			model.roads.append(map_point(bounds_rect, inner, road["a"]))
			model.roads.append(map_point(bounds_rect, inner, road["b"]))
		if not model.roads.is_empty():
			model.layers.append(LAYER_ROADS)

	if _visible(layer_visibility, LAYER_CONTOURS) and not snapshot.contours.is_empty():
		for i in range(0, snapshot.contours.size() - 1, 2):
			model.contours.append(map_point(bounds_rect, inner, snapshot.contours[i]))
			model.contours.append(map_point(bounds_rect, inner, snapshot.contours[i + 1]))
		if not model.contours.is_empty():
			model.layers.append(LAYER_CONTOURS)

	model.has_camera = _visible(layer_visibility, LAYER_FRUSTUM) and frustum_world.size() == 4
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
		if not model.frustum.is_empty():
			model.layers.append(LAYER_FRUSTUM)
	return model


func layer_count() -> int:
	return layers.size()


func has_layer(layer: StringName) -> bool:
	return layers.has(layer)


func road_line_count() -> int:
	return roads.size() / 2


func contour_line_count() -> int:
	return contours.size() / 2


static func _visible(layer_visibility: Dictionary, layer: StringName) -> bool:
	return bool(layer_visibility.get(layer, true))


static func _outline(
	snapshot: MiniMapSnapshot, parcel_id: StringName, bounds_rect: Rect2, inner: Rect2
) -> PackedVector2Array:
	if parcel_id == &"":
		return PackedVector2Array()
	var entry := snapshot.parcel_entry(parcel_id)
	if entry.is_empty():
		return PackedVector2Array()
	var polygon: PackedVector2Array = entry.get("polygon", PackedVector2Array())
	var out := PackedVector2Array()
	for point in polygon:
		out.append(map_point(bounds_rect, inner, point))
	return out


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
