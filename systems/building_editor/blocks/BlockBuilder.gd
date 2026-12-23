class_name BlockBuilder
extends Control
## The Block Builder screen: a sunny little stage, an orbit camera and direct
## manipulation of blocks. It owns only the view and the gestures; every change goes
## through BlockSession, and the HUD (another layer, found by service key) only
## talks to the session.

signal closed()
signal gesture_cancelled(reason: StringName)

const HUD_KEY := &"block_builder_hud"
const GRASS_SHADER := "res://systems/building_editor/studio_grass.gdshader"
const DRAG_PX := 7.0
## A right press that travels no further than this is a click, as in the district.
const PAN_PX := 6.0
const ORBIT_DEGREES_PER_PIXEL := 0.25
const ZOOM_IN := 0.88
const ZOOM_OUT := 1.14
## Gestures that change the building, as opposed to the view.
const EDIT_MODES: Array[StringName] = [&"draw", &"move", &"resize", &"raise", &"paint", &"build"]
const DIR_UP := 4
const DIR_DOWN := 5
const PITCH_MIN := 0.08
const PITCH_MAX := 1.45
const DISTANCE_MIN := 6.0
const DISTANCE_MAX := 140.0
const ADD_COLOR := Color(0.45, 0.95, 0.55, 0.38)
const REMOVE_COLOR := Color(1.0, 0.36, 0.3, 0.42)
const PICK_COLOR := Color(1.0, 0.95, 0.6, 0.3)
const SELECT_LINE := Color(1.0, 0.86, 0.25)
const HOVER_LINE := Color(1.0, 1.0, 1.0, 0.7)
const NEW_LINE := Color(0.35, 0.95, 0.45)
const BAD_LINE := Color(1.0, 0.32, 0.26)
const HANDLE_PX := 18.0
const SHAPE_TOOLS: Array[StringName] = [&"box", &"l", &"u", &"tower"]
const SOUNDS := {
	&"add": "res://assets/audio/build/build_place.wav",
	&"remove": "res://assets/audio/build/build_undo.wav",
	&"tick": "res://assets/audio/ui/ui_click.wav",
	&"done": "res://assets/audio/ui/ui_confirm.wav",
}

var session: BlockSession = null
## The camera in use: the stage's own, or the district's when building on a lot.
var camera: Camera3D = null
var yaw := 0.6
var pitch := 0.48
var distance := 24.0
var target := Vector3.ZERO
## Shared with the district camera (controls/zoom_to_cursor, controls/orbit_cursor,
## controls/invert_orbit and the two speed scales): read when the screen opens, then
## followed, because the builder's own toolbar changes the pivots.
var zoom_to_cursor := true
var orbit_cursor := false
var invert_orbit := false
var pan_scale := 1.0
var zoom_scale := 1.0

var _viewport: SubViewport = null
var _stage: SubViewportContainer = null
var _stage_camera: Camera3D = null
## Everything drawn in plan coordinates. On the stage it sits at the origin; in the
## district it is turned and moved onto the lot.
var _content: Node3D = null
## The district node the content hangs under while building on a lot, else null.
var _district: Node3D = null
var _saved_view: Dictionary = {}
var _hidden_instance: StringName = &""
var _model: MeshInstance3D = null
var _grid: MeshInstance3D = null
var _ghosts: Node3D = null
var _box := BoxMesh.new()
var _dot := SphereMesh.new()
var _ghost_materials: Dictionary = {}
var _players: Dictionary = {}
var _hud: Object = null
var _open := false
var _speed_before := 1
var _hover: Dictionary = {"kind": &"none"}
## The held gesture: "mode", the "button" that ends it and what its mode needs.
var _drag: Dictionary = {}
## Shift is down: a drag snaps to the quarter metre instead of the half.
var _free := false
var _mouse := Vector2.ZERO
var _rebuild_queued := false
var _discard_armed := false
## A plan shown in place of the real one while a drop or a drag is being aimed.
var _preview: BlockPlan = null
var _preview_key := ""
var _preview_why: Array = []
## The footprint being aimed at: {rect, base, floors, ok, why}.
var _aim_box: Dictionary = {}
## Grab points of the selected part: {kind: &"side"/&"top", dir, at}.
var _handles: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_stage()
	_dot.radius = 0.5
	_dot.height = 1.0
	for key: StringName in SOUNDS:
		if ResourceLoader.exists(SOUNDS[key]):
			var player := AudioStreamPlayer.new()
			player.stream = load(SOUNDS[key])
			player.volume_db = -10.0
			add_child(player)
			_players[key] = player
	visible = false
	set_process(false)


func _exit_tree() -> void:
	close()


func is_open() -> bool:
	return _open


# --- lifecycle ----------------------------------------------------------------


## `district` builds in the real city, under that node, where session.site says.
func open(p_session: BlockSession, district: Node3D = null) -> void:
	if _open:
		close()
	session = p_session
	_open = true
	visible = true
	set_process(true)
	session.plan_changed.connect(_queue_rebuild)
	session.changed.connect(_refresh_ghosts)
	session.preview_changed.connect(_on_style_preview)
	session.close_requested.connect(request_close)
	session.frame_requested.connect(frame_building)
	session.frame_selection_requested.connect(frame_selection)
	EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	EventBus.setting_changed.connect(_on_setting_changed)
	_read_camera_settings()
	_free = false
	_speed_before = GameClock.get_speed_index()
	GameClock.set_speed(0)
	_set_district_hud_visible(false)
	_hover = {"kind": &"none"}
	_drag = {}
	_discard_armed = false
	_preview = null
	_preview_key = ""
	_mouse = Vector2(-1, -1)
	yaw = 0.6
	pitch = 0.48
	if district != null and not session.site.is_empty():
		_enter_district(district)
	_rebuild()
	frame_building()
	_bind_hud()


## Esc or the HUD's close button. Unfinished work stays behind as a draft, so this only
## asks twice when that draft could not be written.
func request_close() -> void:
	finish_typing()
	cancel_gesture(&"escape")
	if session != null and not _discard_armed:
		var warning := ""
		if session.draft_book == null:
			if session.mode == &"edit" and session.dirty:
				warning = "Changes are not applied yet. Close again to discard them."
		elif not session.draft_book.keep(session):
			warning = "Your changes couldn't be written to disk. Close again to leave; they are kept until you quit the game."
		if not warning.is_empty():
			_discard_armed = true
			session.say(warning, &"warning")
			return
	close()


func close() -> void:
	if not _open:
		return
	# A name still being typed is committed while the HUD can hear about it.
	finish_typing()
	cancel_gesture(&"escape")
	if session != null:
		session.end_stroke()
		if session.draft_book != null:
			session.draft_book.keep(session)
		session.set_gesture({})
	_open = false
	visible = false
	set_process(false)
	if _hud != null and is_instance_valid(_hud) and _hud.has_method("unbind_session"):
		_hud.call("unbind_session")
	_hud = null
	if session != null:
		session.plan_changed.disconnect(_queue_rebuild)
		session.changed.disconnect(_refresh_ghosts)
		session.preview_changed.disconnect(_on_style_preview)
		session.close_requested.disconnect(request_close)
		session.frame_requested.disconnect(frame_building)
		session.frame_selection_requested.disconnect(frame_selection)
	EventBus.ui_mode_changed.disconnect(_on_ui_mode_changed)
	EventBus.setting_changed.disconnect(_on_setting_changed)
	_drag = {}
	_leave_district()
	GameClock.set_speed(_speed_before)
	_set_district_hud_visible(true)
	closed.emit()


func _bind_hud() -> void:
	var hud := ServiceLocator.get_service(HUD_KEY) as Object
	if hud != null and hud.has_method("bind_session"):
		hud.call("bind_session", session)
		_hud = hud


func _set_district_hud_visible(value: bool) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var main := tree.current_scene
	var hud: Node = main.get_node_or_null("%HUD") if main != null else null
	if hud == null:
		hud = tree.root.find_child("HUD", true, false)
	if hud is CanvasLayer:
		(hud as CanvasLayer).visible = value


func play(sound: StringName) -> void:
	var player: AudioStreamPlayer = _players.get(sound)
	if player != null and player.is_inside_tree():
		player.pitch_scale = randf_range(0.94, 1.08)
		player.play()


# --- stage --------------------------------------------------------------------


func _build_stage() -> void:
	var container := SubViewportContainer.new()
	_stage = container
	container.stretch = true
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.gui_disable_input = true
	container.add_child(_viewport)

	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.36, 0.58, 0.86)
	sky_material.sky_horizon_color = Color(0.82, 0.88, 0.93)
	sky_material.ground_horizon_color = Color(0.72, 0.78, 0.74)
	sky_material.ground_bottom_color = Color(0.3, 0.36, 0.3)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.66, 0.72, 0.84)
	environment.ambient_light_energy = 0.5
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.ssao_enabled = true
	environment.ssao_radius = 0.7
	environment.ssao_intensity = 1.6
	var world := WorldEnvironment.new()
	world.environment = environment
	_viewport.add_child(world)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.94, 0.83)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.shadow_blur = 1.4
	sun.directional_shadow_max_distance = 160.0
	sun.rotation_degrees = Vector3(-46.0, 148.0, 0.0)
	_viewport.add_child(sun)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(600, 600)
	ground.mesh = plane
	ground.position.y = -0.02
	if ResourceLoader.exists(GRASS_SHADER):
		var grass := ShaderMaterial.new()
		grass.shader = load(GRASS_SHADER)
		ground.material_override = grass
	_viewport.add_child(ground)

	_content = Node3D.new()
	_content.name = "BlockContent"
	_viewport.add_child(_content)
	_grid = MeshInstance3D.new()
	_grid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_content.add_child(_grid)
	_model = MeshInstance3D.new()
	_content.add_child(_model)
	_ghosts = Node3D.new()
	_content.add_child(_ghosts)

	_stage_camera = Camera3D.new()
	_stage_camera.fov = 40.0
	_stage_camera.far = 900.0
	_viewport.add_child(_stage_camera)
	_stage_camera.current = true
	camera = _stage_camera


# --- district -----------------------------------------------------------------


func is_in_district() -> bool:
	return _district != null


## Build in the city itself: its camera, its neighbours, its light. The building
## being reshaped steps out of the way of the blocks that replace it.
func _enter_district(district: Node3D) -> void:
	var refs := WorldRefs.current
	if refs == null or refs.world_viewport == null or refs.world_viewport.get_camera_3d() == null:
		return
	_district = district
	camera = refs.world_viewport.get_camera_3d()
	var rts := camera as RTSCamera3D
	_saved_view = {"camera": camera, "transform": camera.transform}
	if rts != null:
		_saved_view["rts"] = [rts.get_focus(), rts.get_yaw_degrees(), rts.get_pitch_degrees(), rts.get_elevation()]
		# This screen drives the camera itself until it closes.
		rts.set_process(false)
	_content.reparent(district, false)
	_stage.visible = false
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	if session.mode == &"edit" and registry != null:
		_hidden_instance = session.instance_id
		registry.set_hidden(_hidden_instance, true)
	# Look at the front of the building, a little to one side.
	var turn: Basis = (session.site["transform"] as Transform3D).basis
	var front := turn * Vector3(0, 0, -1)
	yaw = atan2(front.x, -front.z) + 0.6
	pitch = 0.6


func _leave_district() -> void:
	if _district == null:
		return
	_district = null
	_content.reparent(_viewport, false)
	_content.transform = Transform3D.IDENTITY
	_stage.visible = true
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	if _hidden_instance != &"" and registry != null:
		registry.set_hidden(_hidden_instance, false)
	_hidden_instance = &""
	var was: Camera3D = _saved_view.get("camera")
	if was != null and is_instance_valid(was):
		var rts := was as RTSCamera3D
		if rts != null:
			var view: Array = _saved_view["rts"]
			rts.set_view(view[0], view[1], view[2], view[3])
			rts.set_process(true)
		else:
			was.transform = _saved_view["transform"]
	_saved_view = {}
	camera = _stage_camera


## Turn and move the content so plan coordinates land on the site.
func _place_content() -> void:
	if _district == null or session.site.is_empty():
		return
	var at: Transform3D = session.site["transform"]
	var pivot: Vector2 = session.site["pivot"]
	at.origin -= at.basis * Vector3(pivot.x, 0.0, pivot.y)
	_content.global_transform = at


## A plan-space point as the camera sees it.
func _world(point: Vector3) -> Vector3:
	return _content.global_transform * point if _district != null else point


func _queue_rebuild() -> void:
	_discard_armed = false
	if _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	if session == null:
		return
	_place_content()
	_preview = null
	_preview_key = ""
	_show_plan(session.plan)
	_rebuild_grid()
	_update_hover()


## A style card under the pointer shows its look on the real building.
func _on_style_preview(plan: BlockPlan) -> void:
	if _drag.is_empty() and _preview == null:
		_show_plan(plan if plan != null else session.plan)


func _show_plan(plan: BlockPlan) -> void:
	_model.mesh = null if plan.is_empty() else BlockMeshBuilder.build(plan, Vector2.ZERO)


## Faint cell lines around the building, so the next block is easy to aim.
func _rebuild_grid() -> void:
	var plan := session.plan
	var bounds := plan.bounds() if not plan.is_empty() else Rect2(0, 0, 4, 4)
	var from := plan.cell_at(bounds.position - Vector2(9, 9))
	var to := plan.cell_at(bounds.end + Vector2(9, 9))
	from = from.clamp(Vector2i.ONE * BlockPlan.MIN_INDEX, Vector2i.ONE * BlockPlan.MAX_INDEX)
	to = to.clamp(Vector2i.ONE * BlockPlan.MIN_INDEX, Vector2i.ONE * BlockPlan.MAX_INDEX)
	var x0 := BlockPlan.line(plan.xs, from.x)
	var x1 := BlockPlan.line(plan.xs, to.x + 1)
	var z0 := BlockPlan.line(plan.zs, from.y)
	var z1 := BlockPlan.line(plan.zs, to.y + 1)
	# Parts snap to the half metre; a metre grid is enough to aim by.
	var around := bounds.grow(12.0)
	if plan.massed:
		x0 = floorf(around.position.x)
		x1 = ceilf(around.end.x)
		z0 = floorf(around.position.y)
		z1 = ceilf(around.end.y)
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1, 1, 1, 0.13)
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	var across: Array[float] = []
	var deep: Array[float] = []
	if plan.massed:
		for i in int(x1 - x0) + 1:
			across.append(x0 + i)
		for i in int(z1 - z0) + 1:
			deep.append(z0 + i)
	else:
		for x in range(from.x, to.x + 2):
			across.append(BlockPlan.line(plan.xs, x))
		for z in range(from.y, to.y + 2):
			deep.append(BlockPlan.line(plan.zs, z))
	for at in across:
		mesh.surface_add_vertex(Vector3(at, 0.01, z0))
		mesh.surface_add_vertex(Vector3(at, 0.01, z1))
	for at in deep:
		mesh.surface_add_vertex(Vector3(x0, 0.01, at))
		mesh.surface_add_vertex(Vector3(x1, 0.01, at))
	mesh.surface_end()
	_grid.mesh = mesh


# --- camera -------------------------------------------------------------------


## Centre the building and pull back far enough to see all of it.
func frame_building() -> void:
	if session == null:
		return
	var plan := session.plan
	var bounds := plan.bounds() if not plan.is_empty() else Rect2(0, 0, 4, 4)
	var height := plan.level_base(maxi(1, plan.level_count())) + 2.0
	# Aim a little low so the building sits clear of the bottom palette.
	_frame(bounds, height * 0.2, height, 48.0)


## Centre the selected part, or the whole building when nothing is selected.
func frame_selection() -> void:
	var mass := session.selected_mass() if session != null else {}
	if mass.is_empty():
		frame_building()
		return
	var low := session.plan.level_base(int(mass["base"]))
	var high := session.plan.level_base(int(mass["base"]) + int(mass["floors"]))
	_frame(BlockMass.area(mass), (low + high) * 0.5, high - low + 2.0, 0.0)


## `nearest` is how close the view may come in the district, where the neighbours and
## the street should stay in sight.
func _frame(bounds: Rect2, aim_y: float, height: float, nearest: float) -> void:
	_place_content()
	target = Vector3(bounds.get_center().x, aim_y, bounds.get_center().y)
	var span := maxf(maxf(bounds.size.x, bounds.size.y), height * 1.25)
	distance = clampf(span * 2.1 + 10.0, DISTANCE_MIN, DISTANCE_MAX)
	if _district != null:
		target = _world(target)
		if nearest > 0.0:
			distance = clampf(maxf(distance * 1.6, nearest), DISTANCE_MIN, DISTANCE_MAX)
	_aim()


func _aim() -> void:
	# The front of a building faces -Z, so yaw 0 looks at it head on.
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)) * distance
	var eye := target + offset
	if _district != null:
		eye.y = maxf(eye.y, TerrainService.get_height_at(eye.x, eye.z) + 1.5)
	camera.look_at_from_position(eye, target, Vector3.UP)


func _read_camera_settings() -> void:
	var refs := WorldRefs.current
	var viewport := refs.world_viewport if refs != null else null
	var rts := viewport.get_camera_3d() as RTSCamera3D if viewport != null else null
	if rts == null:
		return
	zoom_to_cursor = rts.zoom_to_cursor
	orbit_cursor = rts.orbit_cursor
	invert_orbit = rts.invert_orbit
	pan_scale = rts.pan_speed_scale
	zoom_scale = rts.zoom_speed_scale


func _on_setting_changed(key: StringName, value: Variant) -> void:
	match key:
		&"controls/zoom_to_cursor":
			zoom_to_cursor = bool(value)
		&"controls/orbit_cursor":
			orbit_cursor = bool(value)
		&"controls/invert_orbit", &"controls/pan_speed", &"controls/zoom_speed":
			_read_camera_settings()


func _pan(delta: Vector2) -> void:
	var right := camera.global_basis.x
	var forward := Vector3(-camera.global_basis.z.x, 0.0, -camera.global_basis.z.z).normalized()
	_move_target((-right * delta.x + forward * delta.y) * distance * 0.0013)


func _move_target(by: Vector3) -> void:
	target += by
	_limit_target()
	_aim()


func _limit_target() -> void:
	var limit := GridManager.get_bounds().end.x if _district != null else 100.0
	target.x = clampf(target.x, -limit, limit)
	target.z = clampf(target.z, -limit, limit)


## Right-drag: the point that was grabbed follows the pointer.
func _pan_grabbed(event: InputEventMouseMotion) -> void:
	var grabbed: Variant = _drag.get("grab")
	var ray := _world_ray(event.position)
	if grabbed == null or ray[1].y > -0.05:
		_pan(event.relative * pan_scale)
		return
	var under: Vector3 = ray[0] + ray[1] * ((grabbed.y - ray[0].y) / ray[1].y)
	var shift: Vector3 = (grabbed - under) * pan_scale
	_move_target(Vector3(shift.x, 0.0, shift.z).limit_length(distance))


## Middle-drag: turn about the centre of the view, or about `pivot` so that it stays
## where it is on the screen.
func _orbit(relative: Vector2, pivot: Variant = null) -> void:
	var way := -1.0 if invert_orbit else 1.0
	var turn := deg_to_rad(relative.x * ORBIT_DEGREES_PER_PIXEL) * way
	var tilt := pitch
	pitch = clampf(pitch + deg_to_rad(relative.y * ORBIT_DEGREES_PER_PIXEL) * way, PITCH_MIN, PITCH_MAX)
	tilt = pitch - tilt
	yaw += turn
	if pivot != null:
		var arm: Vector3 = target - (pivot as Vector3)
		var right := Vector3(-cos(yaw), 0.0, -sin(yaw))
		target = (pivot as Vector3) + arm.rotated(Vector3.UP, -turn).rotated(right, -tilt)
		_limit_target()
	_aim()


func _zoom(factor: float, pivot: Variant = null) -> void:
	var before := distance
	distance = clampf(distance * factor, DISTANCE_MIN, DISTANCE_MAX)
	if pivot != null:
		target = (pivot as Vector3).lerp(target, distance / before)
		_limit_target()
	_aim()


## The point of the building or ground under the pointer, or null over the sky.
func _pivot_at(screen: Vector2) -> Variant:
	var hit := _pick_at(screen)
	return null if hit["kind"] == &"none" else _world(hit["point"])


func _process(delta: float) -> void:
	if not _open:
		return
	if GameState.play_state == GameState.PlayState.MODAL:
		cancel_gesture(&"modal")
		return
	if _typing() or is_editing():
		return
	var move := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		move.x += 1
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		move.x -= 1
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		move.y += 1
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		move.y -= 1
	var turn := 0.0
	if Input.is_physical_key_pressed(KEY_Q):
		turn -= 1.0
	if Input.is_physical_key_pressed(KEY_E):
		turn += 1.0
	if Input.is_key_pressed(KEY_CTRL):
		return
	if move != Vector2.ZERO:
		_pan(move * 620.0 * delta)
	if turn != 0.0:
		yaw += turn * 1.8 * delta
		_aim()


# --- picking ------------------------------------------------------------------


## What a ray from the camera meets first: {kind: &"block", cell, dir, point},
## {kind: &"ground", cell, point} or {kind: &"none"}.
func pick(origin: Vector3, direction: Vector3) -> Dictionary:
	var plan := session.plan
	var best := {"kind": &"none"}
	var nearest := INF
	for cell: Vector3i in plan.cells:
		var rect := plan.rect_of(cell.x, cell.z)
		var base := plan.level_base(cell.y)
		var height := plan.level_height(cell.y)
		# A top block's roof belongs to it, so aiming at the tiles hits the block.
		var cap := 0.0
		if not plan.has(cell + Vector3i.UP):
			cap = 1.3 if plan.roof_of(cell) in BlockPlan.PITCHED else 0.0
		var box := AABB(
			Vector3(rect.position.x, base, rect.position.y),
			Vector3(rect.size.x, height + cap, rect.size.y))
		var hit: Variant = box.intersects_ray(origin, direction)
		if hit == null:
			continue
		var point: Vector3 = hit
		var away := origin.distance_to(point)
		if away >= nearest:
			continue
		nearest = away
		var faces := [
			absf(point.z - box.position.z), absf(point.x - box.end.x),
			absf(point.z - box.end.z), absf(point.x - box.position.x),
			absf(point.y - box.end.y), absf(point.y - box.position.y),
		]
		var dir := 0
		for i in range(1, faces.size()):
			if faces[i] < faces[dir]:
				dir = i
		if cap > 0.0 and point.y > base + height - 0.02:
			dir = DIR_UP
		best = {"kind": &"block", "cell": cell, "dir": dir, "point": point}
	if best["kind"] == &"block" or direction.y >= -0.001:
		return best
	var ground := origin - direction * (origin.y / direction.y)
	var column := plan.cell_at(Vector2(ground.x, ground.z))
	if not BlockPlan.in_range(Vector3i(column.x, 0, column.y)):
		return best
	return {"kind": &"ground", "cell": Vector3i(column.x, 0, column.y), "point": ground}


func _pick_at(screen: Vector2) -> Dictionary:
	var ray := _ray(screen)
	return pick(ray[0], ray[1])


## The pointer ray in plan coordinates: [origin, direction].
func _ray(screen: Vector2) -> Array[Vector3]:
	var ray := _world_ray(screen)
	if _district != null:
		var back := _content.global_transform.affine_inverse()
		return [back * ray[0], back.basis * ray[1]]
	return ray


func _world_ray(screen: Vector2) -> Array[Vector3]:
	var at := screen * _stretch()
	return [camera.project_ray_origin(at), camera.project_ray_normal(at)]


## Pointer pixels to the pixels of the viewport that draws.
func _stretch() -> Vector2:
	var full := size
	if full.x <= 0.0 or full.y <= 0.0:
		return Vector2.ONE
	var drawn := _viewport.size
	if _district != null and camera.get_viewport() is SubViewport:
		drawn = (camera.get_viewport() as SubViewport).size
	return Vector2(drawn) / full


## Where an added block would go for the face under the pointer.
static func neighbour(hit: Dictionary) -> Vector3i:
	var cell: Vector3i = hit["cell"]
	if hit["kind"] == &"ground":
		return cell
	var dir: int = hit["dir"]
	if dir == DIR_UP:
		return cell + Vector3i.UP
	if dir == DIR_DOWN:
		return cell + Vector3i.DOWN
	return cell + Vector3i(BlockPlan.DIRS[dir].x, 0, BlockPlan.DIRS[dir].y)


func _update_hover() -> void:
	if session == null or camera == null or not is_inside_tree():
		return
	_hover = _pick_at(_mouse) if get_global_rect().has_point(_mouse) else {"kind": &"none"}
	_refresh_ghosts()


# --- pointer ------------------------------------------------------------------


func _notification(what: int) -> void:
	if not _open:
		return
	match what:
		NOTIFICATION_MOUSE_EXIT:
			# No ghost block while the pointer is over a toolbar.
			if _drag.is_empty():
				_mouse = Vector2(-1, -1)
				_hover = {"kind": &"none"}
				_refresh_ghosts()
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST:
			# The release of a held button never arrives once the window lost it.
			cancel_gesture(&"focus_lost")
			_free = false
			if session != null and session.draft_book != null:
				session.draft_book.keep(session)


func _on_ui_mode_changed(_mode: StringName) -> void:
	cancel_gesture(&"mode")
	if session != null and session.draft_book != null:
		session.draft_book.keep(session)


func _gui_input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventMouseButton:
		_on_button(event as InputEventMouseButton)
		accept_event()
	elif event is InputEventMouseMotion:
		_on_motion(event as InputEventMouseMotion)
		accept_event()
	elif is_editing():
		return
	elif event is InputEventMagnifyGesture:
		_wheel(1.0 / maxf(0.2, (event as InputEventMagnifyGesture).factor))
	elif event is InputEventPanGesture:
		_pan(-(event as InputEventPanGesture).delta * 12.0)


## A pointer button is down on the canvas, or a slider of this building is held.
func has_held_gesture() -> bool:
	return not _drag.is_empty() or (session != null and session.is_stroke_open())


## A held gesture that would change the building; the view and the keys wait for it.
func is_editing() -> bool:
	return _drag.get("mode", &"") in EDIT_MODES


## Take back the held gesture (CR-092): the building and the selection return to where
## they were when the button went down, and the late release does nothing. The view
## stays where it was turned to. Reasons are the InteractionController's.
func cancel_gesture(reason: StringName) -> void:
	if session == null or not has_held_gesture():
		return
	var drag := _drag
	_drag = {}
	session.cancel_stroke()
	if drag.get("mode", &"") == &"move":
		session.select_mass(drag["before"])
	_clear_preview()
	_update_hover()
	gesture_cancelled.emit(reason)


func _on_button(event: InputEventMouseButton) -> void:
	_mouse = event.position
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed:
				_wheel(pow(ZOOM_IN, zoom_scale))
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				_wheel(pow(ZOOM_OUT, zoom_scale))
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_button_down(event)
			elif _drag.get("button", MOUSE_BUTTON_NONE) == event.button_index:
				_button_up(event)


func _wheel(factor: float) -> void:
	# An edit measures from where it was pressed, so the view holds still for it.
	if not is_editing():
		_zoom(factor, _pivot_at(_mouse) if zoom_to_cursor else null)
		_update_hover()


## One gesture at a time. A right press takes back a held edit; any other extra button
## is ignored until the first one is up.
func _button_down(event: InputEventMouseButton) -> void:
	if not _drag.is_empty() and _drag["button"] == event.button_index:
		cancel_gesture(&"focus_lost") # its release was lost
	if not _drag.is_empty():
		if event.button_index == MOUSE_BUTTON_RIGHT and is_editing():
			cancel_gesture(&"escape")
		return
	finish_typing()
	_free = event.shift_pressed
	var before := session.selected
	match event.button_index:
		MOUSE_BUTTON_MIDDLE:
			_drag = {"mode": &"orbit", "pivot": _pivot_at(event.position) if orbit_cursor else null}
		MOUSE_BUTTON_RIGHT:
			_drag = {"mode": &"right", "press": event.position, "grab": _pivot_at(event.position)}
		_:
			_press(event)
	if not _drag.is_empty():
		var mask := 1 << (event.button_index - 1)
		# Only an event source that reports held buttons can report one as lost.
		_drag.merge({"button": event.button_index, "mask": mask, "before": before,
			"tracked": (event.button_mask & mask) != 0})


func _button_up(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_LEFT:
		_release()
		return
	var click: bool = _drag["mode"] == &"right"
	_drag = {}
	if click:
		_secondary(_pick_at(event.position))
	_update_hover()


func _press(event: InputEventMouseButton) -> void:
	var hit := _pick_at(event.position)
	_drag = {}
	if session.tool == &"select":
		_press_select(event, hit)
		return
	if hit["kind"] == &"none":
		return
	if session.tool in SHAPE_TOOLS:
		_press_shape(event, hit)
		return
	if event.shift_pressed:
		_secondary(hit)
		return
	match session.tool:
		&"build":
			_drag = {"mode": &"build", "hit": hit, "press": event.position, "moved": false,
				"change": {}, "level_count": session.plan.level_count()}
		&"paint":
			if event.alt_pressed:
				if hit["kind"] == &"block":
					session.pick_paint(hit["cell"])
					play(&"tick")
				return
			session.begin_stroke()
			_drag = {"mode": &"paint"}
			_paint(hit)
		&"details":
			if hit["kind"] == &"block" and session.cycle_detail(hit["cell"], hit["dir"]):
				play(&"tick")
		&"garden":
			if hit["kind"] == &"ground" and session.add_decor(Vector2(hit["point"].x, hit["point"].z)):
				play(&"add")
	_refresh_ghosts()


## Right-click: take away.
func _secondary(hit: Dictionary) -> void:
	if session.tool in SHAPE_TOOLS:
		session.request_action(&"set_tool", {"value": &"select"})
		return
	if hit["kind"] == &"none":
		return
	match session.tool:
		&"select":
			# Back one window on the selected part; anything else is left alone.
			if hit["kind"] == &"block" and hit["dir"] < 4 and _mass_id(hit) == session.selected \
					and session.cycle_face(hit["cell"], hit["dir"], -1):
				play(&"tick")
		&"details":
			if hit["kind"] == &"block" and session.cycle_detail(hit["cell"], hit["dir"], -1):
				play(&"tick")
		&"garden":
			if hit["kind"] == &"ground":
				var index := session.decor_near(Vector2(hit["point"].x, hit["point"].z))
				if session.remove_decor(index):
					play(&"remove")
		_:
			if hit["kind"] == &"block" and session.remove_cells([hit["cell"]]) > 0:
				play(&"remove")


func _release() -> void:
	var drag := _drag
	_drag = {}
	match drag.get("mode", &""):
		&"draw":
			_release_shape(drag)
		&"move", &"resize", &"raise":
			_release_edit(drag)
		&"empty":
			session.select_mass(0)
		&"paint":
			session.end_stroke()
		&"build":
			var change: Dictionary = drag["change"]
			if not drag["moved"]:
				change = {"add": [neighbour(drag["hit"])]}
			var removing: bool = not (change.get("remove", []) as Array).is_empty()
			var added: Array = change.get("add", [])
			var fresh := session.addable(added)
			if session.apply_change(change) > 0:
				play(&"remove" if removing else &"add")
				if not removing:
					_flash(fresh)
	_update_hover()


func _on_motion(event: InputEventMouseMotion) -> void:
	_mouse = event.position
	_free = event.shift_pressed
	if not _drag.is_empty():
		var held: bool = (event.button_mask & int(_drag["mask"])) != 0
		if held:
			_drag["tracked"] = true
		elif _drag["tracked"]:
			cancel_gesture(&"focus_lost")
			return
	match _drag.get("mode", &""):
		&"pan":
			_pan_grabbed(event)
			return
		&"right":
			if event.position.distance_to(_drag["press"]) > PAN_PX:
				_drag["mode"] = &"pan"
				_refresh_ghosts()
				_pan_grabbed(event)
			return
		&"orbit":
			_orbit(event.relative, _drag.get("pivot"))
			return
		&"paint":
			_hover = _pick_at(_mouse)
			_paint(_hover)
		&"empty":
			if event.position.distance_to(_drag["press"]) > DRAG_PX:
				_drag["mode"] = &"orbit"
			return
		&"draw", &"move", &"resize", &"raise":
			if not _drag["moved"] and event.position.distance_to(_drag["press"]) <= DRAG_PX:
				return
			_drag["moved"] = true
		&"build":
			if _drag["moved"] or event.position.distance_to(_drag["press"]) > DRAG_PX:
				_drag["moved"] = true
				_drag_change()
	_update_hover()


func _paint(hit: Dictionary) -> void:
	if hit["kind"] == &"block" and session.paint_at(hit["cell"], DIR_UP if hit["dir"] == DIR_UP else hit["dir"]):
		play(&"tick")


## Turn the drag so far into the blocks it would add or remove.
func _drag_change() -> void:
	var hit: Dictionary = _drag["hit"]
	var plan := session.plan
	if hit["kind"] == &"ground":
		var at: Variant = _pick_ground(_mouse, 0.0)
		if at == null:
			return
		var end := plan.cell_at(Vector2(at.x, at.z))
		var start: Vector3i = hit["cell"]
		var cells := session.rect_cells(Vector2i(start.x, start.z), end)
		# A footprint takes the building's storeys, but at least one.
		_drag["change"] = {"add": cells if cells.size() <= 400 else []}
		return
	var dir: int = hit["dir"]
	var cell: Vector3i = hit["cell"]
	if dir == DIR_UP:
		var metres := _metres_along(hit["point"], Vector3.UP, _drag["press"])
		# Half a storey of pointer travel is enough to add one.
		_drag["change"] = session.raise_change(cell, clampi(roundi(metres * 1.8 / plan.level_height(cell.y)), -19, 19))
	elif dir < 4:
		var rect := plan.rect_of(cell.x, cell.z)
		var axis := Vector3(BlockPlan.DIRS[dir].x, 0.0, BlockPlan.DIRS[dir].y)
		var width := rect.size.y if dir % 2 == 1 else rect.size.x
		var steps := roundi(_metres_along(hit["point"], axis, _drag["press"]) * 1.4 / width)
		_drag["change"] = session.push_change(cell, dir, clampi(steps, -24, 24))


## How far the pointer has travelled along a world axis, measured on screen.
func _metres_along(from: Vector3, axis: Vector3, press: Vector2) -> float:
	var stretch := _stretch()
	var a := camera.unproject_position(_world(from))
	var b := camera.unproject_position(_world(from + axis))
	var on_screen := b - a
	if on_screen.length_squared() < 16.0:
		return 0.0
	return (_mouse * stretch - press * stretch).dot(on_screen) / on_screen.length_squared()


func _pick_ground(screen: Vector2, height: float) -> Variant:
	var ray := _ray(screen)
	var origin := ray[0]
	var direction := ray[1]
	if direction.y >= -0.001:
		return null
	return origin + direction * ((height - origin.y) / direction.y)


# --- previews -----------------------------------------------------------------


func _refresh_ghosts() -> void:
	if _ghosts == null or session == null:
		return
	for child in _ghosts.get_children():
		child.queue_free()
	var mode: StringName = _drag.get("mode", &"")
	_update_preview()
	_publish_gesture()
	_draw_overlays()
	if mode == &"orbit" or mode == &"pan":
		return
	if mode == &"build" and _drag["moved"]:
		var change: Dictionary = _drag["change"]
		_ghost_cells(session.addable(change.get("add", [])), ADD_COLOR)
		_ghost_cells(change.get("remove", []), REMOVE_COLOR)
		return
	if _hover.get("kind", &"none") == &"none":
		return
	var plan := session.plan
	if session.tool == &"select":
		if mode == &"" and _hover["kind"] == &"block" and _hover["dir"] < 4 \
				and _mass_id(_hover) == session.selected:
			_ghost_face(_hover["cell"], _hover["dir"], PICK_COLOR)
		return
	match session.tool:
		&"build":
			var next := neighbour(_hover)
			_ghost_cells(session.addable([next]), ADD_COLOR)
		&"paint":
			if _hover["kind"] == &"block":
				if _hover["dir"] == DIR_UP:
					_ghost_cells(session.roof_section(_hover["cell"]), PICK_COLOR)
				else:
					_ghost_face(_hover["cell"], _hover["dir"],
						Color(BuildingMaterials.ALBEDO.get(plan.paint, Color.WHITE), 0.75))
		&"details":
			if _hover["kind"] == &"block" and _hover["dir"] < 4:
				_ghost_face(_hover["cell"], _hover["dir"], PICK_COLOR)
		&"garden":
			if _hover["kind"] == &"ground":
				var point: Vector3 = _hover["point"]
				_ghost_box(Vector3(point.x, 0.4, point.z), Vector3(0.7, 0.8, 0.7), ADD_COLOR)


## Tell the HUD what the pointer is doing, for measurements and refusals.
func _publish_gesture() -> void:
	var mode: StringName = _drag.get("mode", &"")
	session.snap_m = _step()
	if mode in [&"right", &"empty"] or (mode == &"" and _aim_box.is_empty()):
		session.set_gesture({})
		return
	var area: Rect2 = _aim_box.get("rect", Rect2())
	var why: Array = _aim_box.get("why", [])
	session.set_gesture({
		"kind": &"aim" if mode == &"" else mode, "held": mode != &"",
		"ok": bool(_aim_box.get("ok", true)), "reason": "" if why.is_empty() else str(why[0]),
		"size": area.size, "floors": int(_aim_box.get("floors", 0)), "snap_m": _step(), "at": _mouse,
	})


## The grid of the held drag.
func _step() -> float:
	return BlockSession.FINE_STEP if _free and is_editing() else BlockMass.STEP


func _ghost_cells(cells: Array, color: Color) -> void:
	var plan := session.plan
	var shown := 0
	for cell: Vector3i in cells:
		var rect := plan.rect_of(cell.x, cell.z)
		var base := plan.level_base(cell.y)
		var height := plan.level_height(cell.y)
		var grow := 0.06 if color == REMOVE_COLOR else -0.06
		_ghost_box(
			Vector3(rect.get_center().x, base + height * 0.5, rect.get_center().y),
			Vector3(rect.size.x + grow, height + grow, rect.size.y + grow), color)
		shown += 1
		if shown >= 500:
			return


func _ghost_face(cell: Vector3i, dir: int, color: Color) -> void:
	if not session.plan.has(cell) or dir > 3:
		return
	var rect := session.plan.rect_of(cell.x, cell.z)
	var base := session.plan.level_base(cell.y)
	var height := session.plan.level_height(cell.y)
	var out := Vector2(BlockPlan.DIRS[dir])
	var middle := rect.get_center() + out * (rect.size * 0.5 + Vector2(0.14, 0.14))
	var span := Vector3(rect.size.x - 0.1, height - 0.1, 0.04) if dir % 2 == 0 \
		else Vector3(0.04, height - 0.1, rect.size.y - 0.1)
	_ghost_box(Vector3(middle.x, base + height * 0.5, middle.y), span, color)


func _ghost_box(at: Vector3, extent: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = _box
	instance.material_override = _ghost_material(color)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.position = at
	instance.scale = extent
	_ghosts.add_child(instance)
	return instance


func _ghost_material(color: Color) -> StandardMaterial3D:
	if not _ghost_materials.has(color):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = color
		_ghost_materials[color] = material
	return _ghost_materials[color]


## A short bright pop where blocks landed.
func _flash(cells: Array) -> void:
	if cells.is_empty() or cells.size() > 200 or not is_inside_tree():
		return
	var plan := session.plan
	for cell: Vector3i in cells:
		var rect := plan.rect_of(cell.x, cell.z)
		var height := plan.level_height(cell.y)
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(1, 1, 0.9, 0.55)
		var instance := MeshInstance3D.new()
		instance.mesh = _box
		instance.material_override = material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.position = Vector3(rect.get_center().x, plan.level_base(cell.y) + height * 0.5, rect.get_center().y)
		var full := Vector3(rect.size.x, height, rect.size.y)
		instance.scale = full * 0.82
		_content.add_child(instance)
		var tween := instance.create_tween().set_parallel(true)
		tween.tween_property(instance, "scale", full * 1.14, 0.22).set_trans(Tween.TRANS_BACK)
		tween.tween_property(material, "albedo_color:a", 0.0, 0.22)
		tween.chain().tween_callback(instance.queue_free)


# --- parts --------------------------------------------------------------------


func _mass_id(hit: Dictionary) -> int:
	if hit.get("kind", &"none") != &"block":
		return 0
	var mass := session.plan.mass_of(hit["cell"])
	return 0 if mass.is_empty() else int(mass["id"])


## Where a click with a shape tool would drop: {rect, base} or {raise: mass id}.
func _shape_target(hit: Dictionary) -> Dictionary:
	if hit.get("kind", &"none") == &"none":
		return {}
	var plan := session.plan
	var size: Vector2 = BlockSession.DROP_SIZE[session.tool]
	var point := Vector2(hit["point"].x, hit["point"].z)
	var base := 0
	var rect := Rect2(point - size * 0.5, size)
	if hit["kind"] == &"block":
		var dir: int = hit["dir"]
		var mass := plan.mass_of(hit["cell"])
		if dir == DIR_UP and not mass.is_empty():
			# A block dropped on a roof is one more storey; other shapes sit on top.
			if session.tool == &"box" and mass["shape"] == "box":
				return {"raise": int(mass["id"])}
			base = (hit["cell"] as Vector3i).y + 1
			var room := BlockMass.area(mass)
			size = size.min(room.size)
			rect = Rect2((point - size * 0.5).clamp(room.position, room.end - size), size)
		elif dir < 4:
			var out := Vector2(BlockPlan.DIRS[dir])
			rect.position += out * size * 0.5
	return {"rect": BlockMass.snap_area(rect), "base": base}


func _press_shape(event: InputEventMouseButton, hit: Dictionary) -> void:
	var base := 0
	if hit["kind"] == &"block" and hit["dir"] == DIR_UP:
		base = (hit["cell"] as Vector3i).y + 1
	var from: Vector3 = hit["point"]
	var ground: Variant = _pick_ground(event.position, session.plan.level_base(base))
	if ground != null and (base > 0 or hit["kind"] == &"ground"):
		from = ground
	_drag = {"mode": &"draw", "hit": hit, "press": event.position, "moved": false,
		"base": base, "from": Vector2(from.x, from.z)}
	_hover = hit
	_refresh_ghosts()


func _drawn_rect() -> Rect2:
	var at: Variant = _pick_ground(_mouse, session.plan.level_base(_drag["base"]))
	var from: Vector2 = _drag["from"]
	var to := from if at == null else Vector2(at.x, at.z)
	return BlockSession.snap_area(Rect2(from, to - from).abs(), _step())


func _release_shape(drag: Dictionary) -> void:
	var done := false
	if drag["moved"]:
		_drag = drag
		var rect := _drawn_rect()
		var step := _step()
		_drag = {}
		done = session.add_mass(session.tool, rect, drag["base"], step)
	else:
		var target := _shape_target(drag["hit"])
		if target.has("raise"):
			var mass := session.plan.masses[session.plan.mass_index(target["raise"])]
			done = session.set_mass(target["raise"], {"floors": int(mass["floors"]) + 1})
			session.select_mass(target["raise"])
		else:
			done = session.add_mass(session.tool, target["rect"], target["base"])
	_clear_preview()
	if done:
		play(&"add")
		# Straight into adjusting what just landed.
		session.request_action(&"set_tool", {"value": &"select"})


func _press_select(event: InputEventMouseButton, hit: Dictionary) -> void:
	var handle := _handle_at(event.position)
	if not handle.is_empty():
		var mass := session.selected_mass()
		_drag = {"mode": &"raise" if handle["kind"] == &"top" else &"resize", "handle": handle, "hit": hit,
			"press": event.position, "moved": false, "id": session.selected,
			"start": mass.duplicate(true), "trial": null, "why": []}
		return
	var id := _mass_id(hit)
	if id == 0:
		_drag = {"mode": &"empty", "press": event.position}
		return
	var was := id == session.selected
	session.select_mass(id)
	session.select_surface(hit["cell"], hit["dir"])
	_drag = {"mode": &"move", "hit": hit, "press": event.position, "moved": false, "id": id,
		"was": was, "start": session.selected_mass().duplicate(true), "trial": null, "why": []}


func _release_edit(drag: Dictionary) -> void:
	if drag["moved"]:
		var done := session.commit_trial(drag["trial"], -1, drag["why"])
		_clear_preview()
		if done:
			play(&"add")
		return
	if drag.has("handle"):
		# Pressed on a dot and let go without dragging: in surface scope that was a click
		# on the wall behind it, which on a small house the dots nearly cover.
		var behind := _mass_id(drag["hit"])
		if session.scope == &"surface" and behind != 0:
			session.select_mass(behind)
			session.select_surface(drag["hit"]["cell"], drag["hit"]["dir"])
		return
	# In surface scope a click only picks the bay; the panel changes it.
	if drag["mode"] != &"move" or not drag["was"] or session.scope == &"surface":
		return
	# A second click on the selected part changes what was clicked.
	var hit: Dictionary = drag["hit"]
	if hit["dir"] < 4:
		if session.cycle_face(hit["cell"], hit["dir"]):
			play(&"tick")
	elif hit["dir"] == DIR_UP:
		var roof := BlockPlan.ROOFS.find(StringName(session.get_snapshot()["selected"]["roof"]))
		if session.set_mass(session.selected, {"roof": String(BlockPlan.ROOFS[(roof + 1) % BlockPlan.ROOFS.size()])}):
			play(&"tick")


## The values a handle or body drag has reached.
func _dragged_values() -> Dictionary:
	var start: Dictionary = _drag["start"]
	var rect := BlockMass.area(start)
	var plan := session.plan
	match _drag["mode"]:
		&"raise":
			var at: Vector3 = _drag["handle"]["at"]
			var storeys := roundi(_metres_along(at, Vector3.UP, _drag["press"]) / plan.story_height)
			return {"floors": clampi(int(start["floors"]) + storeys, 1, BlockPlan.MAX_LEVELS - int(start["base"]))}
		&"resize":
			var dir: int = _drag["handle"]["dir"]
			var out := Vector2(BlockPlan.DIRS[dir])
			var metres := snappedf(_metres_along(_drag["handle"]["at"], Vector3(out.x, 0, out.y), _drag["press"]), _step())
			var least := Vector2(minf(BlockMass.MIN_SIZE, rect.size.x), minf(BlockMass.MIN_SIZE, rect.size.y))
			if dir % 2 == 1:
				var width := clampf(rect.size.x + metres, least.x, BlockMass.MAX_SIZE)
				if dir == 3:
					rect.position.x = rect.end.x - width
				rect.size.x = width
			else:
				var depth := clampf(rect.size.y + metres, least.y, BlockMass.MAX_SIZE)
				if dir == 0:
					rect.position.y = rect.end.y - depth
				rect.size.y = depth
		&"move":
			var y := plan.level_base(int(start["base"]))
			var a: Variant = _pick_ground(_drag["press"], y)
			var b: Variant = _pick_ground(_mouse, y)
			if a == null or b == null:
				return {}
			rect.position += Vector2(b.x - a.x, b.z - a.z).snapped(Vector2.ONE * _step())
			if int(start["base"]) == 0:
				var others: Array[Rect2] = []
				for mass in plan.masses:
					if int(mass["id"]) != _drag["id"]:
						others.append(BlockMass.area(mass))
				rect.position += BlockMass.gap_to(rect, others)
	return {"x": rect.position.x, "z": rect.position.y, "w": rect.size.x, "d": rect.size.y}


func _update_preview() -> void:
	_aim_box = {}
	var mode: StringName = _drag.get("mode", &"")
	if mode == &"orbit" or mode == &"pan":
		return
	if mode in [&"move", &"resize", &"raise"]:
		if _drag["moved"]:
			_preview_edit()
		return
	if not session.tool in SHAPE_TOOLS:
		_clear_preview()
		return
	var target: Dictionary = {}
	if mode == &"draw" and _drag["moved"]:
		target = {"rect": _drawn_rect(), "base": _drag["base"]}
	else:
		target = _shape_target(_hover)
	if target.is_empty():
		_clear_preview()
		return
	var why: Array = []
	var key := str(session.tool, target)
	var trial := _preview
	if key != _preview_key:
		if target.has("raise"):
			var mass := session.plan.masses[session.plan.mass_index(target["raise"])]
			trial = session.trial_mass(target["raise"], {"floors": int(mass["floors"]) + 1}, why)
		else:
			trial = session.trial_add(session.tool, target["rect"], target["base"], why, _step())
		_preview_key = key
		_preview_why = why
		_preview = trial
		_show_plan(trial if trial != null else session.plan)
	if target.has("raise"):
		var mass := session.plan.masses[session.plan.mass_index(target["raise"])]
		_aim_box = {"rect": BlockMass.area(mass), "base": int(mass["base"]) + int(mass["floors"]),
			"floors": 1, "ok": trial != null, "why": _preview_why}
	elif trial != null and trial.masses.size() > session.plan.masses.size():
		# Show where it really lands, once it has slid up to the building.
		var added := trial.masses.slice(session.plan.masses.size())
		var area := BlockMass.area(added[0])
		for mass: Dictionary in added:
			area = area.merge(BlockMass.area(mass))
		_aim_box = {"rect": area, "base": int(added[0]["base"]), "floors": int(added[0]["floors"]), "ok": true}
	else:
		_aim_box = {"rect": target["rect"], "base": target["base"], "floors": 1, "ok": false, "why": _preview_why}


func _preview_edit() -> void:
	var values := _dragged_values()
	if values.is_empty():
		return
	var start: Dictionary = _drag["start"]
	var shown := start.duplicate(true)
	shown.merge(values, true)
	var key := str(_drag["mode"], values)
	if key != _preview_key:
		_preview_key = key
		var why: Array = []
		var trial := session.trial_mass(_drag["id"], values, why)
		_drag["trial"] = trial
		_drag["why"] = why
		_preview = trial
		_show_plan(trial if trial != null else session.plan)
	_aim_box = {"rect": BlockMass.area(shown), "base": int(shown["base"]),
		"floors": int(shown["floors"]), "ok": _drag["trial"] != null, "why": _drag["why"]}


func _clear_preview() -> void:
	if _preview_key.is_empty():
		return
	_preview_key = ""
	_preview = null
	_show_plan(session.plan)


## Outlines of the hovered, selected and aimed-at parts, and the grab handles.
func _draw_overlays() -> void:
	_handles = []
	if session == null or _drag.get("mode", &"") == &"pan":
		return
	var plan := session.plan
	var editing: bool = not _aim_box.is_empty()
	if editing:
		_outline(_aim_box["rect"], _aim_box["base"], _aim_box["floors"], NEW_LINE if _aim_box["ok"] else BAD_LINE)
	if session.tool != &"select":
		return
	if session.scope == &"surface" and not session.surface.is_empty():
		var bay := plan.face_of(session.surface)
		if bay.y >= 0:
			_ghost_face(Vector3i(bay.x, bay.y, bay.z), bay.w, Color(SELECT_LINE, 0.3))
	var hovered := _mass_id(_hover)
	if hovered != 0 and hovered != session.selected and _drag.is_empty():
		var other := plan.masses[plan.mass_index(hovered)]
		_outline(BlockMass.area(other), int(other["base"]), int(other["floors"]), HOVER_LINE)
	var mass := session.selected_mass()
	if mass.is_empty() or (editing and _drag.get("mode", &"") != &"draw"):
		return
	var area := BlockMass.area(mass)
	var base := int(mass["base"])
	_outline(area, base, int(mass["floors"]), SELECT_LINE)
	var low := plan.level_base(base)
	var high := plan.level_base(base + int(mass["floors"]))
	var mid := low + minf(1.5, (high - low) * 0.5)
	var centre := area.get_center()
	for dir in 4:
		var out := Vector2(BlockPlan.DIRS[dir])
		var at := centre + out * (area.size * 0.5 + Vector2.ONE * 0.45)
		_handles.append({"kind": &"side", "dir": dir, "at": Vector3(at.x, mid, at.y)})
	_handles.append({"kind": &"top", "dir": DIR_UP, "at": Vector3(centre.x, high + 2.6, centre.y)})
	for handle in _handles:
		var top: bool = handle["kind"] == &"top"
		var dot := _ghost_box(handle["at"], Vector3.ONE * clampf(distance * 0.018, 0.3, 1.2), SELECT_LINE)
		dot.mesh = _dot
		var material := _ghost_material(NEW_LINE if top else SELECT_LINE)
		material.no_depth_test = true
		material.render_priority = 2
		dot.material_override = material


func _outline(rect: Rect2, base: int, floors: int, color: Color) -> void:
	var plan := session.plan
	var y0 := plan.level_base(base) + 0.04
	var y1 := plan.level_base(base + floors) + 0.04
	var grown := rect.grow(0.18)
	var corners := [grown.position, Vector2(grown.end.x, grown.position.y), grown.end,
		Vector2(grown.position.x, grown.end.y)]
	var material := _ghost_material(color)
	material.no_depth_test = true
	var thick := clampf(distance * 0.003, 0.04, 0.2)
	for i in 4:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var middle := (a + b) * 0.5
		var run := Vector3(absf(b.x - a.x) + thick, thick, absf(b.y - a.y) + thick)
		_ghost_box(Vector3(middle.x, y0, middle.y), run, color)
		_ghost_box(Vector3(middle.x, y1, middle.y), run, color)
		_ghost_box(Vector3(a.x, (y0 + y1) * 0.5, a.y), Vector3(thick, y1 - y0, thick), color)


## The handle under the pointer, or {}.
func _handle_at(screen: Vector2) -> Dictionary:
	var stretch := _stretch()
	var best: Dictionary = {}
	var nearest := HANDLE_PX * stretch.x
	for handle in _handles:
		var at := _world(handle["at"])
		if camera.is_position_behind(at):
			continue
		var away := camera.unproject_position(at).distance_to(screen * stretch)
		if away < nearest:
			nearest = away
			best = handle
	return best


## Esc backs out one step: the shelf, the drag, the shape tool, the selection, then the
## screen.
func _escape() -> void:
	if session.templates_open:
		session.request_action(&"toggle_templates")
	elif has_held_gesture():
		cancel_gesture(&"escape")
	elif session.tool != &"select":
		session.request_action(&"set_tool", {"value": &"select"})
	elif session.selected != 0:
		session.select_mass(0)
	else:
		request_close()


# --- keys ---------------------------------------------------------------------


func _typing() -> bool:
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return focus is LineEdit or focus is TextEdit


## Leave the name field, so what was typed is committed before anything else happens.
func finish_typing() -> void:
	if _typing():
		get_viewport().gui_release_focus()


## Every key press belongs to the builder while it is open, so district shortcuts
## cannot act on the city hidden behind it. A text field and a dialog keep their keys.
func _input(event: InputEvent) -> void:
	if not _open or not (event is InputEventKey) or _typing() \
			or GameState.play_state == GameState.PlayState.MODAL:
		return
	var key := event as InputEventKey
	if key.keycode == KEY_SHIFT and is_editing():
		_free = key.pressed
		_update_hover()
	elif key.pressed:
		handle_key(key)
	get_viewport().set_input_as_handled()


func handle_key(event: InputEventKey) -> void:
	var code := event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	# A held gesture is finished or taken back first; nothing else changes under it.
	if has_held_gesture() and code != KEY_ESCAPE:
		return
	if event.ctrl_pressed or event.meta_pressed:
		# Only history repeats while the keys are held.
		match code:
			KEY_Z:
				if session.request_action(&"redo" if event.shift_pressed else &"undo"):
					play(&"tick")
			KEY_Y:
				if session.request_action(&"redo"):
					play(&"tick")
			KEY_S:
				if not event.echo:
					session.request_action(&"save")
			KEY_D:
				if not event.echo and session.request_action(&"duplicate_mass"):
					play(&"add")
		return
	if event.echo:
		return
	var digit := code - KEY_1
	if code == KEY_0:
		digit = 9
	if digit >= 0 and digit <= 9:
		if session.tool != &"garden" and not session.selected_mass().is_empty():
			session.request_action(&"set_mass", {"key": "paint", "value": BlockPlan.PAINTS[digit]})
		else:
			session.request_action(&"set_paint", {"value": BlockPlan.PAINTS[digit]})
		return
	match code:
		KEY_V:
			session.request_action(&"set_tool", {"value": &"select"})
		KEY_B:
			session.request_action(&"set_tool", {"value": &"box"})
		KEY_L:
			session.request_action(&"set_tool", {"value": &"l"})
		KEY_U:
			session.request_action(&"set_tool", {"value": &"u"})
		KEY_O:
			session.request_action(&"set_tool", {"value": &"tower"})
		KEY_G:
			session.request_action(&"set_tool", {"value": &"garden"})
		KEY_DELETE, KEY_BACKSPACE:
			if session.request_action(&"remove_mass"):
				play(&"remove")
		KEY_R:
			var part := session.selected_mass()
			if session.tool == &"garden":
				session.request_action(&"rotate_decor")
			elif part.is_empty():
				session.request_action(&"cycle_roof")
			else:
				var next := (BlockPlan.ROOFS.find(StringName(part["roof"])) + 1) % BlockPlan.ROOFS.size()
				session.set_mass(session.selected, {"roof": String(BlockPlan.ROOFS[next])})
		KEY_T:
			session.request_action(&"toggle_templates")
		KEY_X:
			session.request_action(&"shuffle")
		KEY_F:
			frame_selection()
		KEY_HOME:
			frame_building()
		KEY_ENTER, KEY_KP_ENTER:
			session.request_action(&"build")
		KEY_ESCAPE:
			_escape()
