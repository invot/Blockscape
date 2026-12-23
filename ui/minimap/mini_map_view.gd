class_name MiniMapView
extends Control
## The plan view in the bottom panel (P1.5 item 3, skill 07 §7; P2.3; UX2.4).
## Drawn, not rendered, from a MiniMapSnapshot refreshed at 12 Hz. A redraw is
## requested only when the world, the camera, the palette, the selection or a layer
## toggle actually changed — a frame where nothing changed requests no redraw.
##
## A full district takes tens of milliseconds to read and draw, so the live map
## does neither at once. The world is read, and its triangles are built, a slice
## per frame (SLICE_USEC) and swapped in when complete. The world is one triangle
## list on this control; the camera footprint and the outlines that follow the
## pointer are a child above it, so moving the view redraws only those.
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
## Time one frame may spend reading the district or building its triangles.
const SLICE_USEC := 1800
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
var _overlay: Control
## Unchanged lots, buildings and roads are read once (MiniMapSnapshot.add_*).
var _cache: Dictionary = {}
var _contour_job: MiniMapSnapshot.ContourJob
var _gather: MiniMapSnapshot.Gather
var _painter: Painter
## The world triangles on screen, and what they were built for.
var _painted: Painter
var _world_signature := 0
var _painted_stale := true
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
	_overlay = Control.new()
	_overlay.name = "Overlay"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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

## Step the 12 Hz refresh without waiting on wall-clock frames (tests). A tick
## follows the camera at once and starts a read of the district if none is running;
## every call spends at most one slice on it.
func advance(delta: float) -> void:
	_refresh_accumulator += maxf(delta, 0.0)
	var period := 1.0 / REFRESH_HZ
	var steps := 0
	while _refresh_accumulator >= period and steps < MAX_STEPS_PER_FRAME:
		_refresh_accumulator -= period
		_refresh_count += 1
		steps += 1
	if steps >= MAX_STEPS_PER_FRAME:
		_refresh_accumulator = 0.0
	var deadline := Time.get_ticks_usec() + SLICE_USEC
	if steps > 0:
		_frustum = _camera_frustum()
		_sync_selection_ids()
		_commit_state()
		if _contour_job == null and _gather == null and _painter == null:
			_start_read()
	_work(deadline)


## Read the whole district now. For the first frame, a palette change and tests;
## the running map goes through advance().
func refresh_world() -> void:
	_gather = null
	_painter = null
	_start_read()
	if _contour_job != null:
		_contour_job.step(9223372036854775807)
		_start_gather()
	_gather.step(9223372036854775807)
	if _adopt(_gather.snapshot):
		_painted_stale = true
	_gather = null
	_frustum = _camera_frustum()
	_commit_state()


func _start_read() -> void:
	_bounds = GridManager.get_bounds()
	var revision := -1
	if is_instance_valid(TerrainService):
		revision = TerrainService.get_revision()
	_contour_job = null
	if revision != _terrain_revision:
		_terrain_revision = revision
		_contour_job = MiniMapSnapshot.contour_job(_bounds)
	else:
		_start_gather()


func _start_gather() -> void:
	if _contour_job != null:
		_contours = _contour_job.segments
		_contour_job = null
	_gather = MiniMapSnapshot.Gather.new(_bounds, _contours, _palette, _cache)


func _work(deadline: int) -> void:
	if _contour_job != null:
		if _contour_job.step(deadline):
			_start_gather()
		return
	if _gather != null:
		if not _gather.step(deadline):
			return
		var changed := _adopt(_gather.snapshot)
		_gather = null
		if changed:
			_painter = Painter.new(_snapshot, _bounds, size, _layers)
		# The comparison above has a cost of its own; painting starts next frame.
		return
	if _painter != null and _painter.step(deadline):
		_painted = _painter
		_painter = null
		_painted_stale = false
		_request_redraw()
		queue_redraw()


## Take a finished read. True when the district differs from the one shown.
func _adopt(next: MiniMapSnapshot) -> bool:
	var signature := hash([next.bounds, next.palette, next.parcels, next.communities,
		next.buildings, next.roads, next.contours])
	if signature == _world_signature:
		return false
	_world_signature = signature
	_snapshot = next
	_sync_selection_ids()
	return true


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
	_painted_stale = true
	_painter = null
	queue_redraw()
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
	_cache.clear()
	refresh_world()
	queue_redraw()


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
		_world_signature,
		_snapshot.hovered_id,
		_snapshot.selected_id,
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
	if _overlay != null:
		_overlay.queue_redraw()
	if _painted_stale:
		queue_redraw()


# --- drawing ----------------------------------------------------------------

func _draw() -> void:
	# Layer toggles, a resize and refresh_world() cannot wait for the next slices.
	if _painted_stale or _painted == null or _painted.size != size:
		_painted = Painter.new(_snapshot, _bounds, size, _layers)
		_painted.step(9223372036854775807)
		_painted_stale = false
	draw_style_box(_background, Rect2(Vector2.ZERO, size))
	if not _painted.indices.is_empty():
		RenderingServer.canvas_item_add_triangle_array(
			get_canvas_item(), _painted.indices, _painted.points, _painted.colors)


## Camera footprint, district edge, hovered and selected lot and the ring.
func _draw_overlay() -> void:
	_sync_selection_ids()
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var inner := Rect2(Vector2.ZERO, size).grow(-INSET)
	var corners := PackedVector2Array([inner.position, Vector2(inner.end.x, inner.position.y),
		inner.end, Vector2(inner.position.x, inner.end.y)])
	if bool(_layers[MiniMapRenderModel.LAYER_FRUSTUM]) and _frustum.size() == 4:
		var quad := PackedVector2Array()
		for point in _frustum:
			quad.append(MiniMapRenderModel.map_point(_bounds, inner, point))
		for polygon in Geometry2D.intersect_polygons(quad, corners):
			if polygon.size() >= 3:
				_overlay.draw_colored_polygon(polygon, Color(Tokens.GOLD_500, 0.08))
				_draw_outline(polygon, Tokens.GOLD_500, 1.5)

	# District bounds: the inner map edge, drawn over lots and roads so it stays readable.
	_draw_outline(corners, Tokens.INK_700, 1.5)

	if bool(_layers[MiniMapRenderModel.LAYER_PARCELS]):
		_draw_lot_outline(_snapshot.hovered_id, inner, Tokens.PEARL_0, 1.5)
		_draw_lot_outline(_snapshot.selected_id, inner, Tokens.GOLD_500, 2.0)

	_overlay.draw_style_box(_ring, Rect2(Vector2.ZERO, size).grow(-1.5))


func _draw_lot_outline(parcel_id: StringName, inner: Rect2, color: Color, width: float) -> void:
	var entry := _snapshot.parcel_entry(parcel_id)
	if entry.is_empty():
		return
	var outline := PackedVector2Array()
	for point: Vector2 in entry.get("polygon", PackedVector2Array()):
		outline.append(MiniMapRenderModel.map_point(_bounds, inner, point))
	_draw_outline(outline, color, width)


func _draw_outline(outline: PackedVector2Array, color: Color, width: float) -> void:
	if outline.size() < 2:
		return
	var closed := outline.duplicate()
	closed.append(outline[0])
	for i in range(0, closed.size() - 1):
		_overlay.draw_line(closed[i], closed[i + 1], color, width)


## The world layers as one triangle list, in the order they used to be drawn:
## grid, contours, lots, communities, roads, buildings. Built to a deadline.
class Painter extends RefCounted:
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var size := Vector2.ZERO
	var _snapshot: MiniMapSnapshot
	var _bounds: Rect2
	var _inner: Rect2
	var _rows: Array[Array] = []
	var _kind := 0
	var _index := 0

	func _init(snapshot: MiniMapSnapshot, bounds_rect: Rect2, control_size: Vector2,
			layers: Dictionary) -> void:
		_snapshot = snapshot
		_bounds = bounds_rect
		size = control_size
		_inner = Rect2(Vector2.ZERO, control_size).grow(-MiniMapRenderModel.INSET)
		if control_size.x <= 0.0 or control_size.y <= 0.0:
			return
		var contour_pairs: Array = range(0, snapshot.contours.size() - 1, 2)
		_rows = [
			[null],
			contour_pairs if layers[MiniMapRenderModel.LAYER_CONTOURS] else [],
			snapshot.parcels if layers[MiniMapRenderModel.LAYER_PARCELS] else [],
			snapshot.communities if layers[MiniMapRenderModel.LAYER_COMMUNITIES] else [],
			snapshot.roads if layers[MiniMapRenderModel.LAYER_ROADS] else [],
			snapshot.buildings if layers[MiniMapRenderModel.LAYER_BUILDINGS] else [],
		]

	func step(deadline_usec: int) -> bool:
		while _kind < _rows.size():
			var list := _rows[_kind]
			while _index < list.size():
				if Time.get_ticks_usec() >= deadline_usec:
					return false
				_add(list[_index])
				_index += 1
			_kind += 1
			_index = 0
		return true

	func _add(row: Variant) -> void:
		match _kind:
			0:
				var grid := MiniMapRenderModel.grid_lines(_inner)
				for i in range(0, grid.size() - 1, 2):
					_line(grid[i], grid[i + 1], Tokens.LINE, 1.0)
			1:
				var color := Tokens.PEARL_300
				color.a = 0.25
				_line(_map(_snapshot.contours[row]), _map(_snapshot.contours[row + 1]), color, 1.0)
			2:
				_polygon(_mapped(row["polygon"]), row.get("color", Tokens.PEARL_300))
			3:
				var outline := _mapped(row["polygon"])
				for i in outline.size():
					_line(outline[i], outline[(i + 1) % outline.size()], Tokens.BLUE_600, 1.5)
			4:
				var width_class := clampi(int(row.get("width_class", 1)), 0,
					MiniMapView.ROAD_COLORS.size() - 1)
				_line(_map(row["a"]), _map(row["b"]), MiniMapView.ROAD_COLORS[width_class],
					MiniMapRenderModel.road_width_px(width_class))
			5:
				var footprint := _mapped(row.get("polygon", PackedVector2Array()))
				if footprint.size() >= 3:
					_polygon(footprint, Color(Tokens.INK_800, 0.9))
				else:
					_circle(_map(row.get("center", Vector2.ZERO)), 1.6, Tokens.INK_800)

	func _map(point: Vector2) -> Vector2:
		return MiniMapRenderModel.map_point(_bounds, _inner, point)

	func _mapped(polygon: PackedVector2Array) -> PackedVector2Array:
		var out := PackedVector2Array()
		for point in polygon:
			out.append(_map(point))
		return out

	func _polygon(outline: PackedVector2Array, color: Color) -> void:
		if outline.size() < 3:
			return
		var triangles := Geometry2D.triangulate_polygon(outline)
		var base := points.size()
		for point in outline:
			points.append(point)
			colors.append(color)
		for index in triangles:
			indices.append(base + index)

	## The quad draw_line() lays down for a line of this width.
	func _line(from: Vector2, to: Vector2, color: Color, width: float) -> void:
		if from.is_equal_approx(to):
			return
		var side := (to - from).orthogonal().normalized() * width * 0.5
		var base := points.size()
		for point: Vector2 in [from + side, from - side, to - side, to + side]:
			points.append(point)
			colors.append(color)
		for index: int in [0, 1, 2, 0, 2, 3]:
			indices.append(base + index)

	func _circle(center: Vector2, radius: float, color: Color) -> void:
		var outline := PackedVector2Array()
		for i in 16:
			outline.append(center + Vector2.from_angle(TAU * i / 16.0) * radius)
		_polygon(outline, color)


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
