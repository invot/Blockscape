class_name MiniMapView
extends Control
## The 52 x 52 plan view (P1.5 item 3, skill 07 §7; P2.3 upgrades it). Drawn, not
## rendered: a Control._draw refreshes at 12 Hz from parcels, road centrelines, 5 m
## terrain contours and the camera frustum on the Y = 0 plane.
##
## P2.3 adds three things:
##   - parcel hover sync with SelectionService, both ways: the 3D hover outlines the
##     same lot here, and hovering the map sets the hovered lot in the world;
##   - parcel and road layer toggles, which change `layers`, never the snapshot;
##   - a selected-lot outline, so the inspector and the map agree.
##
## Null services are the normal state: the grid still draws and the snapshot is
## empty, with no error. Click-drag moves the camera through the facade's public
## set_view() surface (WorldRefs), never by touching a systems script.

signal camera_moved(world_point: Vector2)

const GRID_STEP := MiniMapRenderModel.GRID_STEP
const INSET := MiniMapRenderModel.INSET
const REFRESH_HZ := 12.0
const MAX_STEPS_PER_FRAME := 4
## skills/11 §3: hover picking is throttled to 30 Hz — a repaint per raw motion event
## is measurable cost for no benefit. `hover_at()` bypasses the throttle for tests.
const HOVER_INTERVAL_MSEC := 33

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
var _last_hover_msec := 0
var _hover_owned_id := &""
var _layers := {
	MiniMapRenderModel.LAYER_GRID: true,
	MiniMapRenderModel.LAYER_PARCELS: true,
	MiniMapRenderModel.LAYER_ROADS: true,
	MiniMapRenderModel.LAYER_CONTOURS: true,
	MiniMapRenderModel.LAYER_FRUSTUM: true,
}


func _ready() -> void:
	custom_minimum_size = Vector2(Tokens.MINIMAP_SIZE, Tokens.MINIMAP_SIZE)
	# Nothing may draw over the bottom bar, even bad geometry outside the bounds.
	clip_contents = true
	# The minimap is the one HUD patch that must catch the pointer: dragging it pans,
	# and hovering it picks a parcel.
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	_background.bg_color = Tokens.PEARL_100
	_background.set_corner_radius_all(Tokens.MINIMAP_RADIUS)
	_ring.bg_color = Color(1, 1, 1, 0)
	_ring.border_color = Color(1, 1, 1, 0.6)
	_ring.set_border_width_all(Tokens.MINIMAP_RING)
	_ring.set_corner_radius_all(Tokens.MINIMAP_RADIUS - 4)
	EventBus.hover_changed.connect(_on_hover_changed)
	EventBus.selection_changed.connect(_on_selection_changed)
	mouse_exited.connect(_on_mouse_exited)
	set_process(true)
	refresh_world()


func _exit_tree() -> void:
	if EventBus.hover_changed.is_connected(_on_hover_changed):
		EventBus.hover_changed.disconnect(_on_hover_changed)
	if EventBus.selection_changed.is_connected(_on_selection_changed):
		EventBus.selection_changed.disconnect(_on_selection_changed)


func _process(delta: float) -> void:
	advance(delta)


## A release outside the minimap control never reaches _gui_input, which would leave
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
	_sync_selection_ids()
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
	return MiniMapRenderModel.build(_snapshot, _bounds, control_size, _frustum, _layers)


## The layer list of the next frame. A control that has not been laid out yet has no
## size; the minimum size is the MINIMAP_SIZE square the view will draw at, so the answer is real
## before the first frame too.
func get_drawn_layers() -> Array[StringName]:
	var extent := size
	if extent.x <= 0.0 or extent.y <= 0.0:
		extent = custom_minimum_size
	return build_render_model(extent).layers


# --- layers -----------------------------------------------------------------

func set_layer_visible(layer: StringName, visible_now: bool) -> void:
	if not _layers.has(layer):
		return
	if bool(_layers[layer]) == visible_now:
		return
	_layers[layer] = visible_now
	queue_redraw()


func is_layer_visible(layer: StringName) -> bool:
	return bool(_layers.get(layer, false))



# --- hover / selection ------------------------------------------------------

## Pick the live parcel under a minimap pixel and publish it through
## SelectionService, so the 3D overlay and the inspector follow the map pointer.
## Open ground clears the hover; that is a real answer, not a miss.
func hover_at(local: Vector2) -> void:
	var parcel := WorldRead.parcel_at(world_point_at(local))
	# Ownership is claimed only when this control actually calls set_hover(). When
	# the 3D pointer already holds the same parcel, the map must not claim it, or
	# _on_mouse_exited() would clear a hover the map never set.
	if SelectionService.get_hovered() == parcel:
		return
	_hover_owned_id = WorldRead.parcel_id(parcel)
	SelectionService.set_hover(parcel)


func get_hovered_parcel_id() -> StringName:
	if not is_instance_valid(SelectionService):
		return &""
	return WorldRead.parcel_id(SelectionService.get_hovered())


func get_selected_parcel_id() -> StringName:
	if not is_instance_valid(SelectionService):
		return &""
	return WorldRead.parcel_id(SelectionService.get_selected())


func _sync_selection_ids() -> void:
	_snapshot.hovered_id = get_hovered_parcel_id()
	_snapshot.selected_id = get_selected_parcel_id()


func _on_hover_changed(_target: Object) -> void:
	_sync_selection_ids()
	queue_redraw()


func _on_selection_changed(_target: Object) -> void:
	_sync_selection_ids()
	queue_redraw()


## Only a hover this control set is cleared on exit: a world hover must survive the
## pointer brushing past the minimap.
func _on_mouse_exited() -> void:
	if _hover_owned_id == &"":
		return
	if get_hovered_parcel_id() == _hover_owned_id:
		SelectionService.set_hover(null)
	_hover_owned_id = &""


# --- drawing ----------------------------------------------------------------

func _draw() -> void:
	_sync_selection_ids()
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

	_draw_outline(model.hover_outline, Tokens.PEARL_0, 1.5)
	_draw_outline(model.selected_outline, Tokens.GOLD_500, 2.0)

	draw_style_box(_ring, model.ring)


func _draw_outline(outline: PackedVector2Array, color: Color, width: float) -> void:
	if outline.size() < 2:
		return
	var closed := outline.duplicate()
	closed.append(outline[0])
	for i in range(0, closed.size() - 1):
		draw_line(closed[i], closed[i + 1], color, width)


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
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _dragging:
			_move_camera(motion.position)
			accept_event()
			return
		_hover_from_pointer(motion.position)


func _hover_from_pointer(local: Vector2) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_hover_msec < HOVER_INTERVAL_MSEC:
		return
	_last_hover_msec = now
	hover_at(local)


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
