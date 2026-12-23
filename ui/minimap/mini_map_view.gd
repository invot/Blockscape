class_name MiniMapView
extends Control
## The plan view in the bottom panel (P1.5 item 3, skill 07 §7; P2.3; UX2.4).
## Drawn, not rendered: a Control._draw walks MiniMapRenderModel, built from a
## MiniMapSnapshot refreshed at 12 Hz. A redraw is requested only when the world,
## the camera, the palette, the selection or a layer toggle actually changed — a
## frame where nothing changed requests no redraw.
##
## UX2.4 draws the district bounds, roads by width class, community outlines,
## lots in the active palette's zone colours, buildings (footprints or dots) and
## the camera view footprint. A left click centres the camera on that map point;
## dragging keeps moving it. Only events inside the map's own rect are consumed.
##
## Null services are the normal state: the grid and the district outline still
## draw and the snapshot is empty, with no error.

signal camera_moved(world_point: Vector2)

const TOOLTIP_TEXT := "Map: click to move the view"
const GRID_STEP := MiniMapRenderModel.GRID_STEP
const INSET := MiniMapRenderModel.INSET
const REFRESH_HZ := 12.0
const MAX_STEPS_PER_FRAME := 4
## skills/11 §3: hover picking is throttled to 30 Hz — a repaint per raw motion event
## is measurable cost for no benefit. `hover_at()` bypasses the throttle for tests.
const HOVER_INTERVAL_MSEC := 33
## Stroke colours per road width class (narrow path, street, wide road).
const ROAD_COLORS: Array[Color] = [Tokens.PEARL_300, Tokens.TEXT_400, Tokens.TEXT_500]

var _background := StyleBoxFlat.new()
var _ring := StyleBoxFlat.new()
var _bounds := Rect2(-200.0, -200.0, 400.0, 400.0)
var _snapshot := MiniMapSnapshot.new()
var _contours := PackedVector2Array()
var _frustum := PackedVector2Array()
var _terrain_revision := -1
var _refresh_accumulator := 0.0
var _refresh_count := 0
var _redraw_requests := 0
var _last_signature := 0
var _has_signature := false
var _palette: StringName = &"standard"
var _camera_target := Vector3.INF
var _dragging := false
## Camera view at the press, restored when the drag is interrupted.
var _drag_start: Array = []
var _last_hover_msec := 0
var _hover_owned_id := &""
var _layers := {
	MiniMapRenderModel.LAYER_GRID: true,
	MiniMapRenderModel.LAYER_PARCELS: true,
	MiniMapRenderModel.LAYER_COMMUNITIES: true,
	MiniMapRenderModel.LAYER_ROADS: true,
	MiniMapRenderModel.LAYER_BUILDINGS: true,
	MiniMapRenderModel.LAYER_CONTOURS: true,
	MiniMapRenderModel.LAYER_FRUSTUM: true,
}


func _ready() -> void:
	custom_minimum_size = Vector2(Tokens.MINIMAP_SIZE, Tokens.MINIMAP_SIZE)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Nothing may draw over the bottom bar, even bad geometry outside the bounds.
	clip_contents = true
	# The minimap is the one HUD patch that must catch the pointer: dragging it pans,
	# and hovering it picks a parcel.
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	tooltip_text = TOOLTIP_TEXT
	_background.bg_color = Tokens.PEARL_100
	_background.set_corner_radius_all(Tokens.MINIMAP_RADIUS)
	_ring.bg_color = Color(1, 1, 1, 0)
	_ring.border_color = Color(1, 1, 1, 0.6)
	_ring.set_border_width_all(Tokens.MINIMAP_RING)
	_ring.set_corner_radius_all(Tokens.MINIMAP_RADIUS - 4)
	_palette = MiniMapSnapshot.active_palette()
	if not EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.connect(_on_setting_changed)
	if not EventBus.hover_changed.is_connected(_on_hover_changed):
		EventBus.hover_changed.connect(_on_hover_changed)
	if not EventBus.selection_changed.is_connected(_on_selection_changed):
		EventBus.selection_changed.connect(_on_selection_changed)
	mouse_exited.connect(_on_mouse_exited)
	var window := get_window()
	if window != null and not window.focus_exited.is_connected(cancel_drag):
		window.focus_exited.connect(cancel_drag)
	set_process(true)
	refresh_world()


func _exit_tree() -> void:
	var window := get_window()
	if window != null and window.focus_exited.is_connected(cancel_drag):
		window.focus_exited.disconnect(cancel_drag)
	if EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.disconnect(_on_setting_changed)
	if EventBus.hover_changed.is_connected(_on_hover_changed):
		EventBus.hover_changed.disconnect(_on_hover_changed)
	if EventBus.selection_changed.is_connected(_on_selection_changed):
		EventBus.selection_changed.disconnect(_on_selection_changed)


func _process(delta: float) -> void:
	if _dragging and GameState.play_state == GameState.PlayState.MODAL:
		cancel_drag()
	advance(delta)


## A release outside the minimap control never reaches _gui_input, which would leave
## the drag latched and pan on the next bare motion. Catch it globally, without
## consuming the event.
func _input(event: InputEvent) -> void:
	if not _dragging or not (event is InputEventMouseButton):
		return
	var mouse := event as InputEventMouseButton
	if mouse.button_index == MOUSE_BUTTON_LEFT and not mouse.pressed:
		_dragging = false


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			_request_redraw()
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			cancel_drag()
		NOTIFICATION_VISIBILITY_CHANGED:
			if not is_visible_in_tree():
				cancel_drag()


## Focus loss, a modal or a lost release ends a held drag: the view goes back to
## where the press found it and no later motion can move the camera.
func cancel_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	var camera := _camera()
	if camera == null or _drag_start.is_empty() or not camera.has_method("set_view"):
		return
	camera.callv("set_view", _drag_start)
	_camera_target = _drag_start[0]
	_frustum = _camera_frustum()
	_commit_state()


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
	_snapshot = MiniMapSnapshot.gather(_bounds, _contours, _palette)
	_sync_selection_ids()
	_frustum = _camera_frustum()
	_commit_state()


func get_snapshot() -> MiniMapSnapshot:
	return _snapshot


func get_bounds() -> Rect2:
	return _bounds


func get_refresh_count() -> int:
	return _refresh_count


## How many redraws this view has requested. A frame with no world, camera,
## palette or selection change leaves this number unchanged.
func get_redraw_count() -> int:
	return _redraw_requests


func get_palette() -> StringName:
	return _palette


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
## size; the minimum size is the square the view will draw at, so the answer is real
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
	_request_redraw()


func is_layer_visible(layer: StringName) -> bool:
	return bool(_layers.get(layer, false))


# --- palette ----------------------------------------------------------------

## Respond to the accessibility palette setting: rebuild the snapshot with the new
## zone colours and redraw only when the colours actually changed.
func _on_setting_changed(key: StringName, value: Variant) -> void:
	if key != &"access/palette":
		return
	var next := &""
	if value is StringName:
		next = value as StringName
	elif value is String:
		next = StringName(value)
	if next == &"":
		return
	_palette = next
	refresh_world()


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
	_commit_state()


func _on_selection_changed(_target: Object) -> void:
	_sync_selection_ids()
	_commit_state()


## Only a hover this control set is cleared on exit: a world hover must survive the
## pointer brushing past the minimap.
func _on_mouse_exited() -> void:
	if _hover_owned_id == &"":
		return
	if get_hovered_parcel_id() == _hover_owned_id:
		SelectionService.set_hover(null)
	_hover_owned_id = &""


# --- change detection -------------------------------------------------------

func _state_signature() -> int:
	var cam_state: Array = []
	var camera := _camera()
	if camera != null:
		if camera is Node3D:
			var node := camera as Node3D
			var transform := node.global_transform if node.is_inside_tree() else node.transform
			cam_state.append(transform.origin)
			cam_state.append(transform.basis.x)
			cam_state.append(transform.basis.y)
			cam_state.append(transform.basis.z)
		for method in ["get_focus", "get_yaw_degrees", "get_pitch_degrees", "get_elevation"]:
			if camera.has_method(method):
				cam_state.append(camera.call(method))
	return hash([
		_bounds,
		_palette,
		_camera_target,
		_snapshot.parcels,
		_snapshot.communities,
		_snapshot.buildings,
		_snapshot.roads,
		_snapshot.contours,
		_snapshot.hovered_id,
		_snapshot.selected_id,
		_contours,
		_frustum,
		cam_state,
	])


func _commit_state() -> void:
	var signature := _state_signature()
	if _has_signature and signature == _last_signature:
		return
	_has_signature = true
	_last_signature = signature
	_request_redraw()


func _request_redraw() -> void:
	_redraw_requests += 1
	queue_redraw()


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

	for community in model.communities:
		_draw_outline(community, Tokens.BLUE_600, 1.5)

	for i in range(0, model.roads.size() - 1, 2):
		var line_index := i / 2
		var width_class := 1
		if line_index < model.road_classes.size():
			width_class = model.road_classes[line_index]
		var color := ROAD_COLORS[clampi(width_class, 0, ROAD_COLORS.size() - 1)]
		draw_line(
			model.roads[i],
			model.roads[i + 1],
			color,
			MiniMapRenderModel.road_width_px(width_class)
		)

	for i in range(0, model.buildings.size()):
		var footprint := PackedVector2Array()
		if i < model.building_footprints.size():
			footprint = model.building_footprints[i]
		if footprint.size() >= 3:
			draw_colored_polygon(footprint, Color(Tokens.INK_800, 0.9))
		else:
			draw_circle(model.buildings[i], 1.6, Tokens.INK_800)

	for polygon in model.frustum:
		draw_colored_polygon(polygon, Color(Tokens.GOLD_500, 0.08))
		_draw_outline(polygon, Tokens.GOLD_500, 1.5)

	# District bounds: the inner map edge, drawn over lots and roads so it stays readable.
	_draw_outline(model.district_bounds, Tokens.INK_700, 1.5)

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

func _has_local_point(local: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).has_point(local)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if not _has_local_point(mouse.position):
			return
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		_dragging = mouse.pressed
		if mouse.pressed:
			_drag_start = _camera_view()
			_move_camera(mouse.position)
		accept_event()
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if not _has_local_point(motion.position):
			return
		# Backstop for a release that never arrived.
		if _dragging and motion.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
			cancel_drag()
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


func _camera_view() -> Array:
	var camera := _camera()
	if camera == null or not camera.has_method("get_focus") \
			or not camera.has_method("get_yaw_degrees") \
			or not camera.has_method("get_pitch_degrees") \
			or not camera.has_method("get_elevation"):
		return []
	return [camera.call("get_focus"), camera.call("get_yaw_degrees"),
		camera.call("get_pitch_degrees"), camera.call("get_elevation")]


func _move_camera(local: Vector2) -> void:
	var camera := _camera()
	if camera == null:
		return
	var world := world_point_at(local)
	var point := Vector3(world.x, 0.0, world.y)
	# Prefer set_view when the camera exposes its angles: it keeps the player's
	# zoom and tilt. Otherwise frame_position is the "centre on this point" call.
	if (
		camera.has_method("set_view")
		and camera.has_method("get_yaw_degrees")
		and camera.has_method("get_pitch_degrees")
		and camera.has_method("get_elevation")
	):
		camera.call(
			"set_view",
			point,
			camera.call("get_yaw_degrees"),
			camera.call("get_pitch_degrees"),
			camera.call("get_elevation")
		)
	elif camera.has_method("frame_position"):
		camera.call("frame_position", point)
	elif camera.has_method("set_view"):
		camera.call("set_view", point, 0.0, 60.0, 350.0)
	else:
		return
	_camera_target = point
	_frustum = _camera_frustum()
	_commit_state()
	camera_moved.emit(world)


# --- world reads ------------------------------------------------------------

## The world camera, duck-typed. The world lives in its own SubViewport, so the
## references scene is asked first; a camera in this control's viewport (tests,
## previews) is the fallback, read through Viewport.get_camera_3d().
func _camera() -> Object:
	var refs := WorldRefs.current
	if refs != null and is_instance_valid(refs):
		if refs.camera != null and is_instance_valid(refs.camera):
			return refs.camera
		if refs.world_viewport != null and is_instance_valid(refs.world_viewport):
			var world_camera := refs.world_viewport.get_camera_3d()
			if world_camera != null:
				return world_camera
	var viewport := get_viewport()
	if viewport != null:
		var view_camera := viewport.get_camera_3d()
		if view_camera != null:
			return view_camera
	return null


## The four viewport corners projected onto the Y = 0 plane, in order. Any corner
## behind the camera drops the whole quad: a half-quad would draw a lie.
func _camera_frustum() -> PackedVector2Array:
	var camera := _camera()
	if camera == null:
		return PackedVector2Array()
	if not (camera.has_method("project_ray_origin") and camera.has_method("project_ray_normal")):
		return PackedVector2Array()
	var viewport: Viewport = null
	if camera.has_method("get_viewport"):
		var value: Variant = camera.call("get_viewport")
		if value is Viewport:
			viewport = value as Viewport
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
		var origin: Vector3 = camera.call("project_ray_origin", corner)
		var direction: Vector3 = camera.call("project_ray_normal", corner)
		if absf(direction.y) < 0.0001:
			return PackedVector2Array()
		var distance := -origin.y / direction.y
		if distance <= 0.0:
			return PackedVector2Array()
		out.append(Vector2(origin.x + direction.x * distance, origin.z + direction.z * distance))
	return out
