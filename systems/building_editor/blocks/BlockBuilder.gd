class_name BlockBuilder
extends Control
## The Block Builder screen: a sunny little stage, an orbit camera and direct
## manipulation of blocks. It owns only the view and the gestures; every change goes
## through BlockSession, and the HUD (another layer, found by service key) only
## talks to the session.

signal closed()

const HUD_KEY := &"block_builder_hud"
const GRASS_SHADER := "res://systems/building_editor/studio_grass.gdshader"
const DRAG_PX := 7.0
const DIR_UP := 4
const DIR_DOWN := 5
const PITCH_MIN := 0.08
const PITCH_MAX := 1.45
const DISTANCE_MIN := 6.0
const DISTANCE_MAX := 140.0
const ADD_COLOR := Color(0.45, 0.95, 0.55, 0.38)
const REMOVE_COLOR := Color(1.0, 0.36, 0.3, 0.42)
const PICK_COLOR := Color(1.0, 0.95, 0.6, 0.3)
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
var _ghost_materials: Dictionary = {}
var _players: Dictionary = {}
var _hud: Object = null
var _open := false
var _speed_before := 1
var _hover: Dictionary = {"kind": &"none"}
var _drag: Dictionary = {}
var _mouse := Vector2.ZERO
var _rebuild_queued := false
var _discard_armed := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_stage()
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
	session.close_requested.connect(request_close)
	session.frame_requested.connect(frame_building)
	_speed_before = GameClock.get_speed_index()
	GameClock.set_speed(0)
	_set_district_hud_visible(false)
	_hover = {"kind": &"none"}
	_drag = {}
	_discard_armed = false
	yaw = 0.6
	pitch = 0.48
	if district != null and not session.site.is_empty():
		_enter_district(district)
	_rebuild()
	frame_building()
	_bind_hud()


## Esc or the HUD's close button. Reshaping a standing building asks twice before
## throwing changes away; a new design is simply kept for next time.
func request_close() -> void:
	if session != null and session.mode == &"edit" and session.dirty and not _discard_armed:
		_discard_armed = true
		session.message_posted.emit("Changes are not applied yet. Close again to discard them.")
		return
	close()


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	set_process(false)
	if _hud != null and is_instance_valid(_hud) and _hud.has_method("unbind_session"):
		_hud.call("unbind_session")
	_hud = null
	if session != null:
		session.end_stroke()
		session.plan_changed.disconnect(_queue_rebuild)
		session.changed.disconnect(_refresh_ghosts)
		session.close_requested.disconnect(request_close)
		session.frame_requested.disconnect(frame_building)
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
	_model.mesh = null if session.plan.is_empty() else BlockMeshBuilder.build(session.plan, Vector2.ZERO)
	_rebuild_grid()
	_update_hover()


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
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1, 1, 1, 0.13)
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for x in range(from.x, to.x + 2):
		var at := BlockPlan.line(plan.xs, x)
		mesh.surface_add_vertex(Vector3(at, 0.01, z0))
		mesh.surface_add_vertex(Vector3(at, 0.01, z1))
	for z in range(from.y, to.y + 2):
		var at := BlockPlan.line(plan.zs, z)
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
	_place_content()
	# Aim a little low so the building sits clear of the bottom palette.
	target = Vector3(bounds.get_center().x, height * 0.2, bounds.get_center().y)
	var span := maxf(maxf(bounds.size.x, bounds.size.y), height * 1.25)
	distance = clampf(span * 2.1 + 10.0, DISTANCE_MIN, DISTANCE_MAX)
	if _district != null:
		target = _world(target)
		# The district camera has a wider lens, and the neighbours are worth seeing.
		distance = clampf(distance * 1.1, DISTANCE_MIN, DISTANCE_MAX)
	_aim()


func _aim() -> void:
	# The front of a building faces -Z, so yaw 0 looks at it head on.
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)) * distance
	var eye := target + offset
	if _district != null:
		eye.y = maxf(eye.y, TerrainService.get_height_at(eye.x, eye.z) + 1.5)
	camera.look_at_from_position(eye, target, Vector3.UP)


func _pan(delta: Vector2) -> void:
	var right := camera.global_basis.x
	var forward := Vector3(-camera.global_basis.z.x, 0.0, -camera.global_basis.z.z).normalized()
	var scale_value := distance * 0.0013
	target += (-right * delta.x + forward * delta.y) * scale_value
	var limit := GridManager.get_bounds().end.x if _district != null else 100.0
	target.x = clampf(target.x, -limit, limit)
	target.z = clampf(target.z, -limit, limit)
	_aim()


func _zoom(factor: float) -> void:
	distance = clampf(distance * factor, DISTANCE_MIN, DISTANCE_MAX)
	_aim()


func _process(delta: float) -> void:
	if not _open or _typing():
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
	var at := screen * _stretch()
	var origin := camera.project_ray_origin(at)
	var direction := camera.project_ray_normal(at)
	if _district != null:
		var back := _content.global_transform.affine_inverse()
		origin = back * origin
		direction = back.basis * direction
	return [origin, direction]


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
	# No ghost block while the pointer is over a toolbar.
	if what == NOTIFICATION_MOUSE_EXIT and _open and _drag.is_empty():
		_mouse = Vector2(-1, -1)
		_hover = {"kind": &"none"}
		_refresh_ghosts()


func _gui_input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventMouseButton:
		_on_button(event as InputEventMouseButton)
		accept_event()
	elif event is InputEventMouseMotion:
		_on_motion(event as InputEventMouseMotion)
		accept_event()
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / maxf(0.2, (event as InputEventMagnifyGesture).factor))
	elif event is InputEventPanGesture:
		_pan(-(event as InputEventPanGesture).delta * 12.0)


func _on_button(event: InputEventMouseButton) -> void:
	_mouse = event.position
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed:
				_zoom(0.9)
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				_zoom(1.11)
		MOUSE_BUTTON_MIDDLE:
			_drag = {"mode": &"pan"} if event.pressed else {}
		MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_drag = {"mode": &"right", "press": event.position}
			else:
				if _drag.get("mode") == &"right":
					_secondary(_pick_at(event.position))
				_drag = {}
				_update_hover()
		MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press(event)
			else:
				_release()


func _press(event: InputEventMouseButton) -> void:
	var hit := _pick_at(event.position)
	_drag = {}
	if hit["kind"] == &"none":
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
	if hit["kind"] == &"none":
		return
	match session.tool:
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
	match _drag.get("mode", &""):
		&"pan":
			_pan(event.relative)
			return
		&"right":
			if event.position.distance_to(_drag["press"]) > DRAG_PX:
				_drag = {"mode": &"orbit"}
			return
		&"orbit":
			yaw += event.relative.x * 0.008
			pitch = clampf(pitch + event.relative.y * 0.006, PITCH_MIN, PITCH_MAX)
			_aim()
			return
		&"paint":
			_hover = _pick_at(_mouse)
			_paint(_hover)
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


# --- keys ---------------------------------------------------------------------


func _typing() -> bool:
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return focus is LineEdit or focus is TextEdit


## Every key press belongs to the builder while it is open, so district shortcuts
## cannot act on the city hidden behind it.
func _input(event: InputEvent) -> void:
	if not _open or not (event is InputEventKey) or _typing():
		return
	var key := event as InputEventKey
	if key.pressed:
		handle_key(key)
	get_viewport().set_input_as_handled()


func handle_key(event: InputEventKey) -> void:
	var code := event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	if event.ctrl_pressed or event.meta_pressed:
		match code:
			KEY_Z:
				if session.request_action(&"redo" if event.shift_pressed else &"undo"):
					play(&"tick")
			KEY_Y:
				if session.request_action(&"redo"):
					play(&"tick")
			KEY_S:
				session.request_action(&"save")
		return
	if event.echo:
		return
	var digit := code - KEY_1
	if code == KEY_0:
		digit = 9
	if digit >= 0 and digit <= 9:
		session.request_action(&"set_paint", {"value": BlockPlan.PAINTS[digit]})
		if session.tool == &"build":
			session.request_action(&"set_tool", {"value": &"paint"})
		return
	match code:
		KEY_B:
			session.request_action(&"set_tool", {"value": &"build"})
		KEY_C:
			session.request_action(&"set_tool", {"value": &"paint"})
		KEY_V:
			session.request_action(&"set_tool", {"value": &"details"})
		KEY_G:
			session.request_action(&"set_tool", {"value": &"garden"})
		KEY_R:
			session.request_action(&"rotate_decor" if session.tool == &"garden" else &"cycle_roof")
		KEY_T:
			session.request_action(&"toggle_templates")
		KEY_X:
			session.request_action(&"shuffle")
		KEY_F, KEY_HOME:
			frame_building()
		KEY_ENTER, KEY_KP_ENTER:
			session.request_action(&"build")
		KEY_ESCAPE:
			if session.templates_open:
				session.request_action(&"toggle_templates")
			else:
				request_close()
