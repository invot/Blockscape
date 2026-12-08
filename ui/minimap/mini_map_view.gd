class_name MiniMapView
extends Control
## The 76 x 76 plan view (P1.5 item 3, skill 07 §7). Drawn, not rendered:
## a Control._draw refreshes at 12 Hz from parcels, road centrelines, 5 m terrain
## contours and the camera frustum on the Y = 0 plane.
##
## Null services are the normal state in Wave 1: the grid still draws and the
## snapshot is empty, with no error. Click-drag moves the camera through the
## facade's public set_view() surface (WorldRefs), never by touching a systems
## script.

signal camera_moved(world_point: Vector2)

const GRID_STEP := MiniMapRenderModel.GRID_STEP
const INSET := MiniMapRenderModel.INSET
const REFRESH_HZ := 12.0
const MAX_STEPS_PER_FRAME := 4

var _background := StyleBoxFlat.new()
var _ring := StyleBoxFlat.new()
var _bounds := Rect2(-200.0, -200.0, 400.0, 400.0)
var _snapshot := MiniMapSnapshot.new()
var _contours := PackedVector2Array()
var _frustum := PackedVector2Array()
var _terrain_revision := -1
var _refresh_accumulator := 0.0
var _refresh_count := 0
var _dragging := false


func _ready() -> void:
	custom_minimum_size = Vector2(Tokens.MINIMAP_SIZE, Tokens.MINIMAP_SIZE)
	# Nothing may draw over the bottom bar, even bad geometry outside the bounds.
	clip_contents = true
	# The minimap is the one HUD patch that must catch the pointer: dragging it pans.
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	_background.bg_color = Tokens.PEARL_100
	_background.set_corner_radius_all(Tokens.MINIMAP_RADIUS)
	_ring.bg_color = Color(1, 1, 1, 0)
	_ring.border_color = Color(1, 1, 1, 0.6)
	_ring.set_border_width_all(Tokens.MINIMAP_RING)
	_ring.set_corner_radius_all(Tokens.MINIMAP_RADIUS - 4)
	set_process(true)
	refresh_world()


func _process(delta: float) -> void:
	advance(delta)


## A release outside the 76 px control never reaches _gui_input, which would leave
## the drag latched and pan on the next bare motion. Catch it globally.
func _input(event: InputEvent) -> void:
	if not _dragging or not (event is InputEventMouseButton):
		return
	var mouse := event as InputEventMouseButton
	if mouse.button_index == MOUSE_BUTTON_LEFT and not mouse.pressed:
		_dragging = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


# --- public surface ---------------------------------------------------------

## Step the 12 Hz refresh without waiting on wall-clock frames (tests).
func advance(delta: float) -> void:
	_refresh_accumulator += maxf(delta, 0.0)
	var period := 1.0 / REFRESH_HZ
	var steps := 0
	while _refresh_accumulator >= period and steps < MAX_STEPS_PER_FRAME:
		_refresh_accumulator -= period
		refresh_world()
		_refresh_count += 1
		steps += 1
	if steps >= MAX_STEPS_PER_FRAME:
		_refresh_accumulator = 0.0


func refresh_world() -> void:
	_bounds = GridManager.get_bounds()
	var revision := -1
	if is_instance_valid(TerrainService):
		revision = TerrainService.get_revision()
	if revision != _terrain_revision:
		_terrain_revision = revision
		_contours = MiniMapSnapshot.contours_from_terrain(_bounds)
	_snapshot = MiniMapSnapshot.gather(_bounds, _contours)
	_frustum = _camera_frustum()
	queue_redraw()


func get_snapshot() -> MiniMapSnapshot:
	return _snapshot


func get_bounds() -> Rect2:
	return _bounds


func get_refresh_count() -> int:
	return _refresh_count


func get_frustum() -> PackedVector2Array:
	return _frustum


func get_contours() -> PackedVector2Array:
	return _contours


## Local minimap pixel -> world XZ, clamped to the district.
func world_point_at(local: Vector2) -> Vector2:
	var inner := Rect2(Vector2.ZERO, size).grow(-INSET)
	return MiniMapRenderModel.unmap_point(_bounds, inner, local)


func build_render_model(control_size: Vector2) -> MiniMapRenderModel:
	return MiniMapRenderModel.build(_snapshot, _bounds, control_size, _frustum)


func _draw() -> void:
	var model := build_render_model(size)
	draw_style_box(_background, model.background)

	for i in range(0, model.grid.size() - 1, 2):
		draw_line(model.grid[i], model.grid[i + 1], Tokens.LINE, 1.0)

	var contour_color := Tokens.PEARL_300
	contour_color.a = 0.25
	for i in range(0, model.contours.size() - 1, 2):
		draw_line(model.contours[i], model.contours[i + 1], contour_color, 1.0)

	for parcel in model.parcels:
		var polygon: PackedVector2Array = parcel.get("polygon", PackedVector2Array())
		if polygon.size() >= 3:
			draw_colored_polygon(polygon, parcel.get("color", Tokens.PEARL_300))

	for i in range(0, model.roads.size() - 1, 2):
		draw_line(model.roads[i], model.roads[i + 1], Tokens.PEARL_300, 1.5)

	for polygon in model.frustum:
		draw_colored_polygon(polygon, Color(Tokens.GOLD_500, 0.08))
		var closed := polygon.duplicate()
		closed.append(polygon[0])
		for i in range(0, closed.size() - 1):
			draw_line(closed[i], closed[i + 1], Tokens.GOLD_500, 1.5)

	draw_style_box(_ring, model.ring)


# --- pointer ----------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		_dragging = mouse.pressed
		if mouse.pressed:
			_move_camera(mouse.position)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_move_camera((event as InputEventMouseMotion).position)
		accept_event()


func _move_camera(local: Vector2) -> void:
	var camera := _camera()
	if camera == null:
		return
	var world := world_point_at(local)
	if not (camera.has_method("set_view") and camera.has_method("get_yaw_degrees")):
		return
	camera.call(
		"set_view",
		Vector3(world.x, 0.0, world.y),
		camera.call("get_yaw_degrees"),
		camera.call("get_pitch_degrees"),
		camera.call("get_elevation")
	)
	_frustum = _camera_frustum()
	queue_redraw()
	camera_moved.emit(world)


# --- world reads ------------------------------------------------------------

func _camera() -> Camera3D:
	var refs := WorldRefs.current
	if refs == null or not is_instance_valid(refs):
		return null
	return refs.camera


## The four viewport corners projected onto the Y = 0 plane, in order. Any corner
## behind the camera drops the whole quad: a half-quad would draw a lie.
func _camera_frustum() -> PackedVector2Array:
	var camera := _camera()
	if camera == null:
		return PackedVector2Array()
	var viewport := camera.get_viewport()
	if viewport == null:
		return PackedVector2Array()
	var viewport_size := Vector2(viewport.get_visible_rect().size)
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return PackedVector2Array()
	var corners := [
		Vector2.ZERO,
		Vector2(viewport_size.x, 0.0),
		viewport_size,
		Vector2(0.0, viewport_size.y),
	]
	var out := PackedVector2Array()
	for corner in corners:
		var origin := camera.project_ray_origin(corner)
		var direction := camera.project_ray_normal(corner)
		if absf(direction.y) < 0.0001:
			return PackedVector2Array()
		var distance := -origin.y / direction.y
		if distance <= 0.0:
			return PackedVector2Array()
		out.append(Vector2(origin.x + direction.x * distance, origin.z + direction.z * distance))
	return out
