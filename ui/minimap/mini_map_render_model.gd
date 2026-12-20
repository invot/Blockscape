class_name MiniMapRenderModel
extends RefCounted
## Everything one minimap frame draws, in local control coordinates.
## MiniMapView._draw only walks this model with draw_* calls, so a headless test can
## assert the picture ("two layers, no frustum") without a rendering server.
##
## A "layer" is one data class that actually draws: the grid is chrome and always
## counts, then parcels, communities, roads, buildings, contours and the camera
## frustum only when they have something to draw and their toggle is on. `layers`
## is the exact list, in draw order, so a test can say "exactly 2 layers" without
## counting vertices. The district bounds outline is chrome like the grid: it
## always draws and never adds a layer.
##
## Hover and selection outlines are not layers: they highlight a parcel that is
## already inside the parcel layer, and hiding parcels hides them too.

const INSET := 6.0
const GRID_STEP := 9.5

const LAYER_GRID := &"grid"
const LAYER_PARCELS := &"parcels"
const LAYER_COMMUNITIES := &"communities"
const LAYER_ROADS := &"roads"
const LAYER_BUILDINGS := &"buildings"
const LAYER_CONTOURS := &"contours"
const LAYER_FRUSTUM := &"frustum"

## Stroke width in pixels per road width class (narrow path, street, wide road).
const ROAD_WIDTH_PX: Array[float] = [1.0, 1.75, 2.75]

var background := Rect2()
var ring := Rect2()
var grid := PackedVector2Array()  ## line pairs
var contours := PackedVector2Array()  ## line pairs
## The four inner-map corners of the district bounds, in order (top-left first).
var district_bounds := PackedVector2Array()
## {"polygon": PackedVector2Array, "color": Color}
var parcels: Array[Dictionary] = []
## Mapped community polygons (outlines).
var communities: Array[PackedVector2Array] = []
var roads := PackedVector2Array()  ## line pairs
## One road width class per road line pair, parallel to `roads`.
var road_classes := PackedInt32Array()
## Mapped building centres and (optional) footprints, same order.
var buildings := PackedVector2Array()
var building_footprints: Array[PackedVector2Array] = []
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
	model.district_bounds = PackedVector2Array([
		inner.position,
		Vector2(inner.end.x, inner.position.y),
		inner.end,
		Vector2(inner.position.x, inner.end.y),
	])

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

	if _visible(layer_visibility, LAYER_COMMUNITIES) and not snapshot.communities.is_empty():
		for entry in snapshot.communities:
			var polygon: PackedVector2Array = entry.get("polygon", PackedVector2Array())
			var mapped := PackedVector2Array()
			for point in polygon:
				mapped.append(map_point(bounds_rect, inner, point))
			if mapped.size() >= 3:
				model.communities.append(mapped)
		if not model.communities.is_empty():
			model.layers.append(LAYER_COMMUNITIES)

	if _visible(layer_visibility, LAYER_ROADS) and not snapshot.roads.is_empty():
		for road in snapshot.roads:
			var width_class := clampi(
				int(road.get("width_class", 1)), 0, MiniMapSnapshot.ROAD_WIDTH_CLASSES - 1
			)
			model.roads.append(map_point(bounds_rect, inner, road["a"]))
			model.roads.append(map_point(bounds_rect, inner, road["b"]))
			model.road_classes.append(width_class)
		if not model.roads.is_empty():
			model.layers.append(LAYER_ROADS)

	if _visible(layer_visibility, LAYER_BUILDINGS) and not snapshot.buildings.is_empty():
		for entry in snapshot.buildings:
			var center: Vector2 = entry.get("center", Vector2.ZERO)
			var polygon: PackedVector2Array = entry.get("polygon", PackedVector2Array())
			var mapped := PackedVector2Array()
			for point in polygon:
				mapped.append(map_point(bounds_rect, inner, point))
			model.buildings.append(map_point(bounds_rect, inner, center))
			model.building_footprints.append(mapped)
		if not model.buildings.is_empty():
			model.layers.append(LAYER_BUILDINGS)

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


## How many road chords were drawn in one width class (0 narrow, 1 street, 2 wide).
func road_class_count(width_class: int) -> int:
	var count := 0
	for value in road_classes:
		if value == width_class:
			count += 1
	return count


static func road_width_px(width_class: int) -> float:
	return ROAD_WIDTH_PX[clampi(width_class, 0, ROAD_WIDTH_PX.size() - 1)]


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
