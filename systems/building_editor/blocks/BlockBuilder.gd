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
const EDIT_MODES: Array[StringName] = [&"lift", &"draw", &"move", &"resize", &"raise", &"pitch", &"overhang", &"cut", &"paint", &"build", &"attach", &"platform", &"climber", &"prune", &"detail", &"opening"]
## Drags of a handle or of the part itself.
const PART_MODES: Array[StringName] = [&"lift", &"move", &"resize", &"raise", &"pitch", &"overhang"]
const Styles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")
const Handles := preload("res://systems/building_editor/build_mode/bm3_1_b/PartHandles.gd")
const Edits := preload("res://systems/building_editor/build_mode/bm3_1_b/VolumeEdits.gd")
const OpeningTool := preload("res://systems/building_editor/blocks/OpeningTool.gd")
const PlatformHandles := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformHandles.gd")
const Trellises := preload("res://systems/building_editor/build_mode/bm8_1_b/Trellises.gd")
const DetailView := preload("res://systems/building_editor/build_mode/bm9_1_b/DetailView.gd")
const PlatformEarth := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformEarth.gd")
const PlatformGrade := PlatformEarth.Grade
const Detached := BlockSession.Detached
const DetailEdits := BlockSession.Details
const BuildMotion := preload("res://systems/building_editor/build_mode/bm10_1_b/BuildMotion.gd")
const PieceDiff := BuildMotion.Diff
const BuilderGround := preload("res://systems/building_editor/build_mode/bm4_3_b/BuilderGround.gd")
const GroundPlan := BuilderGround.GroundPlan
const StandingGround := BuilderGround.Standing
const PieceBook := preload("res://systems/building_editor/build_mode/bm11_2_b/PieceBook.gd")
const DIR_UP := 4
## Pixels of the canvas under the HUD's top bar, with room for a handle.
const TOP_BAR := 92.0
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
const GUIDE_LINE := Color(0.35, 0.85, 1.0)
## How many of the meshes shown last stay in memory, see _shown.
const KEEP_SHOWN := 8
const HANDLE_COLORS := {&"top": NEW_LINE, &"floor": NEW_LINE, &"pitch": Color(1.0, 0.62, 0.3), &"eave": Color(1.0, 0.62, 0.3),
	&"move": Color(0.45, 0.8, 1.0), &"lift": NEW_LINE, &"access": Color(1.0, 0.62, 0.3)}
const SHAPE_TOOLS: Array[StringName] = [&"box", &"l", &"u", &"tower"]
## Only for choosing something. What a step sounds like is up to who hears of it, see _tell().
const SOUNDS := {&"tick": "res://assets/audio/ui/ui_click.wav"}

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

## What the standing buildings lay on the lawn; the one being reshaped steps aside.
var standing: StandingGround = null

var _living := BuilderGround.new()
var _earth := PlatformEarth.new() ## the ground levelled under decks and porches
## The outline of the lot being built on, in plan metres.
var _lot := PackedVector2Array()
## The garden path of the building as it stands, in plan metres.
var _old_walk := PackedVector2Array()
var _stage_ground: MeshInstance3D = null
var _viewport: SubViewport = null
var _stage: SubViewportContainer = null
var _stage_camera: Camera3D = null
## Everything drawn in plan coordinates. On the stage it sits at the origin; in the
## district it is turned and moved onto the lot.
var _content: Node3D = null
## The district node the content hangs under while building on a lot, else null.
var _district: Node3D = null
var _saved_view: Dictionary = {}
var _hidden: Array[StringName] = []
var _model: MeshInstance3D = null
## The meshes shown last. Dropping one at every step of a drag makes the driver give back
## and fetch whole blocks of graphics memory, which costs a frame each time.
var _shown: Array[Mesh] = []
## The lot's other buildings, one mesh each: {key: {node, plan, shape}}.
var _beside: Dictionary = {}
## A detached building being aimed at, next to the model.
var _aside: MeshInstance3D = null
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
var _previewing_style := false
var _preview_why: Array = []
## The footprint being aimed at: {rect, base, floors, ok, why}.
var _aim_box: Dictionary = {}
## Grab points of the selected part or cut-out, see PartHandles.
var _handles: Array[Dictionary] = []
var _hot_handle: StringName = &""
var _snap := ScreenSnap.new()
## Alignments the drag has caught, as two plan points each.
var _guides: Array[PackedVector2Array] = []
## The parts the shown trial moves or makes.
var _moved: Array[int] = []
## The attachment the shown trial of the attach tool makes.
var _aimed := 0
## The detail the shown trial places or moves.
var _aimed_detail: Variant = 0
## Shell price of the plan and of the shown trial, in cents.
var _plan_cost := -1
var _trial_cost := 0
## The drawn building as triangles, made when a roof is first pointed at.
var _roofs: TriangleMesh = null
var _roofs_of: Mesh = null
## The finishing motion of the latest step, and the pieces it is compared with (BM10.1).
var _trial_past := 0.0 ## metres the walls of the shown trial stand past the lot line
var _book := PieceBook.new() ## pieces of the last previews, for the next one
var _motion := BuildMotion.new()
var _built: Dictionary = {}
## The change was on show before it was made: a drag, a hover or a slider.
var _was_shown := false
## A picture is being taken: only the world is on show.
var _clean := false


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
	p_session.build_by_hand()
	if _open:
		close()
	session = p_session
	session.open_links()
	_open = true
	visible = true
	set_process(true)
	session.plan_changed.connect(_queue_rebuild)
	session.step_made.connect(_on_step)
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
	_built = {}
	_was_shown = false
	session.take_step()
	yaw = 0.6
	pitch = 0.48
	if district != null and not session.site.is_empty():
		_enter_district(district)
	if _district == null:
		_living.open_stage(_viewport, _stage_ground)
	_rebuild()
	frame_building()
	_bind_hud()
	var stage := _presentation()
	if stage != null:
		stage.enter_host(self)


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
	var stage := _presentation()
	if stage != null:
		stage.leave_host(self)
	_motion.finish()
	# A name still being typed is committed while the HUD can hear about it.
	finish_typing()
	cancel_gesture(&"escape")
	if session != null:
		session.end_stroke()
		if session.draft_book != null:
			session.draft_book.keep(session)
		session.set_gesture({})
	_open = false
	_built = {}
	set_view_clean(false)
	visible = false
	set_process(false)
	if _hud != null and is_instance_valid(_hud) and _hud.has_method("unbind_session"):
		_hud.call("unbind_session")
	_hud = null
	if session != null:
		session.plan_changed.disconnect(_queue_rebuild)
		session.step_made.disconnect(_on_step)
		session.changed.disconnect(_refresh_ghosts)
		session.preview_changed.disconnect(_on_style_preview)
		session.close_requested.disconnect(request_close)
		session.frame_requested.disconnect(frame_building)
		session.frame_selection_requested.disconnect(frame_selection)
	EventBus.ui_mode_changed.disconnect(_on_ui_mode_changed)
	EventBus.setting_changed.disconnect(_on_setting_changed)
	_drag = {}
	_living.close()
	_earth.hide()
	_old_walk = PackedVector2Array()
	_leave_district()
	_drop_beside()
	_shown.clear()
	_book = PieceBook.new()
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
	# The district's daylight (scenes/Main.tscn), so a design looks the same once it is built.
	environment.ambient_light_color = Color(0.72, 0.78, 0.84)
	environment.ambient_light_energy = 0.7
	environment.ssao_enabled = true
	environment.ssao_radius = 1.5
	environment.ssao_intensity = 1.2
	var world := WorldEnvironment.new()
	world.environment = environment
	_viewport.add_child(world)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.shadow_blur = 1.4
	sun.directional_shadow_max_distance = 160.0
	# Same height as the district's sun, but always on the front of the building.
	sun.rotation_degrees = Vector3(-55.0, 148.0, 0.0)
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
	_stage_ground = ground
	# Dust of what is built here (BM10.2); the city's own leaves the builder out.
	var puffs := GroundPuffs.new()
	puffs.sources_never = []
	puffs.sources_only = [&"builder"]
	_viewport.add_child(puffs)

	_content = Node3D.new()
	_content.name = "BlockContent"
	_viewport.add_child(_content)
	_grid = MeshInstance3D.new()
	_grid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_content.add_child(_grid)
	_model = MeshInstance3D.new()
	_content.add_child(_model)
	_aside = MeshInstance3D.new()
	_content.add_child(_aside)
	_ghosts = Node3D.new()
	_content.add_child(_ghosts)

	_stage_camera = Camera3D.new()
	_stage_camera.fov = 40.0
	_stage_camera.far = 900.0
	_viewport.add_child(_stage_camera)
	_stage_camera.current = true
	camera = _stage_camera
	var stage := _presentation()
	if stage != null:
		stage.add_stage(sun, environment)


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
	_living.open_district()
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	if session.mode == &"edit" and registry != null:
		_hidden.append(session.instance_id)
		for id: StringName in session.lot_parts.instances.values():
			_hidden.append(id)
		for id in _hidden:
			registry.set_hidden(id, true)
		if standing != null:
			standing.lift(_hidden)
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
	if registry != null:
		for id in _hidden:
			registry.set_hidden(id, false)
	_hidden.clear()
	if standing != null:
		standing.settle()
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
	_content.global_transform = Detached.placement(session.site)


## Draw the lot's other buildings where they stand. Only one that changed is built again.
func _show_beside() -> void:
	var wanted := session.lot_parts.keys()
	for key: int in _beside.keys():
		if not key in wanted or key == session.lot_parts.active:
			(_beside[key]["node"] as Node3D).queue_free()
			_beside.erase(key)
			_living.lift(str(key))
	for row in session.lot_parts.others:
		var held: Dictionary = _beside.get(row["key"], {})
		if held.is_empty() or not is_same(held["plan"], row["plan"]):
			var node: MeshInstance3D = held.get("node")
			if node == null:
				node = MeshInstance3D.new()
				node.top_level = true
				_content.add_child(node)
			var other := BlockPlan.from_dict(row["plan"])
			var pieces: Array[PackedVector2Array] = []
			node.mesh = BlockMeshBuilder.build_on_ground(other, pieces)
			held = {"node": node, "plan": row["plan"], "shape": node.mesh.generate_triangle_mesh(), "shown": other,
				"ground": GroundPlan.outlines(other, pieces)}
			_beside[row["key"]] = held
		var at := Transform3D.IDENTITY
		if _district != null:
			at = Detached.placement(session.lot_parts.site_of(row["key"], held["shown"], session.site))
		if not held.has("at") or held["at"] != at:
			held["at"] = at
			(held["node"] as Node3D).global_transform = at
			if _district != null:
				(held["shown"] as BlockPlan).look_round(session.surroundings(at))
			_dress(held["node"], held["shown"])
		_living.lay(str(row["key"]), held["ground"], at)


func _drop_beside() -> void:
	for held: Dictionary in _beside.values():
		(held["node"] as Node3D).queue_free()
	_beside.clear()


## The other building under the pointer when it is nearer than `hit`, or 0.
func _beside_at(screen: Vector2, hit: Dictionary) -> int:
	var ray := _world_ray(screen)
	var nearest := INF
	if hit.get("kind", &"none") == &"block":
		nearest = ray[0].distance_to(_world(hit["point"]))
	var found := 0
	for key: int in _beside:
		var node: Node3D = _beside[key]["node"]
		var back := node.global_transform.affine_inverse()
		var met: Dictionary = (_beside[key]["shape"] as TriangleMesh).intersect_ray(back * ray[0], back.basis * ray[1])
		if met.is_empty():
			continue
		var away := ray[0].distance_to(node.global_transform * (met["position"] as Vector3))
		if away < nearest:
			nearest = away
			found = key
	return found


## A plan-space point as the camera sees it.
func _world(point: Vector3) -> Vector3:
	return _content.global_transform * point if _district != null else point


func _queue_rebuild() -> void:
	_discard_armed = false
	_was_shown = _was_shown or _preview != null or _previewing_style or (session.is_stroke_open() and _drag.get("mode", &"") != &"paint")
	if _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	_plan_cost = -1
	if session == null or not _open:
		return # The screen was closed since this was asked for.
	_place_content()
	if _district != null and session.lot_parts.active == Detached.MAIN:
		_lot = session._lot_outline()
		if _old_walk.is_empty() and session.mode == &"edit":
			var standing_plan: Dictionary = session.lot_parts.baselines.get(Detached.MAIN, {})
			if not standing_plan.is_empty():
				_old_walk = GroundPlan.walk(BlockPlan.from_dict(standing_plan), _lot)
	_preview = null
	_preview_key = ""
	_previewing_style = false
	var kept: Array = [null]
	_show_plan(session.plan, kept)
	_show_aside(null)
	_show_beside()
	_finish_step(kept[0])
	_rebuild_grid()
	_update_hover()


# --- motion and what others hear of a step (BM10.1) ---------------------------


static func _presentation() -> PresentationService:
	return ServiceLocator.get_service(&"presentation") as PresentationService


## A slider let go changes nothing more by itself: only now is it a step.
func _on_step() -> void:
	if session.step == &"accepted" and _built.has("strokes"):
		_was_shown = true
		_queue_rebuild()


## The mesh of the plan is final already. Let the pieces of this step come to rest, and tell
## the others about it. A held slider or brush counts once, when it is let go.
func _finish_step(sink: RefCounted) -> void:
	var step := session.take_step()
	var held := _was_shown and step == &"accepted"
	_was_shown = false
	var was := _built
	var painting: bool = _drag.get("mode", &"") == &"paint"
	if session.is_stroke_open() and not painting and not was.is_empty():
		was["strokes"] = int(was.get("strokes", 0)) + 1
		_tell({"verb": &"move", "material": &"", "share": 0.3}, &"snap")
		return
	if sink == null: # Nothing left to draw.
		sink = BlockMeshBuilder.Sink.new()
	_built = PieceDiff.record(session.plan, sink, session.lot_parts.active, session._design)
	_built["keys"] = session.lot_parts.keys()
	if was.is_empty() or (step == &"" and not session.is_stroke_open()):
		return
	if was["design"] != _built["design"]:
		_tell({"verb": &"add", "material": session.plan.wall_material_of(session.plan.cells.keys()[0]) if not session.plan.is_empty() else &"", "share": 1.0}, step)
		return
	if was["key"] != _built["key"]:
		# Another building of the lot takes the canvas. Only a new one has just been built.
		if _built["key"] in was["keys"]:
			_tell({"verb": &"remove" if was["keys"].size() > _built["keys"].size() else &"move", "material": &"", "share": 0.5}, step)
			return
		was = {"sink": BlockMeshBuilder.Sink.new(), "parts": {}, "rest": _built["rest"]}
	var change := PieceDiff.between(was, _built, held)
	if step == &"" and change["verb"] == &"":
		return
	var stage := _presentation()
	_motion.play(_model, was["sink"], sink, change, stage.motion_seconds(BuildMotion.SECONDS) if stage != null else BuildMotion.SECONDS)
	_tell(change, step if step != &"" else &"stroke")


## A step, for sound and dust. Nothing waits for it.
func _tell(change: Dictionary, phase: StringName) -> void:
	var stage := _presentation()
	if stage == null or not _open:
		return
	var box: AABB = change.get("box", AABB())
	if box == AABB():
		var bounds := session.plan.bounds()
		box = AABB(Vector3(bounds.position.x, 0.0, bounds.position.y), Vector3(bounds.size.x, 0.0, bounds.size.y))
	if _district != null:
		box = _content.global_transform * box
	stage.post(BuildFeedback.event(change["verb"] if change["verb"] != &"" else &"change", phase, change["material"], box.get_center(), change["share"], {"source": &"builder", "area": box}))


## The held piece reached another step of the grid.
func _tell_snap() -> void:
	if not _drag.is_empty() and _drag.get("moved", false):
		_tell({"verb": _drag["mode"], "material": &"", "share": 0.3, "box": AABB(_drag["hit"]["point"], Vector3.ZERO) if _drag.get("hit", {}).has("point") else AABB()}, &"snap")


# --- a view of the world (BM10.5) ---------------------------------------------


func view_camera() -> Camera3D:
	return camera


func view_state() -> Dictionary:
	return {"target": target, "yaw": yaw, "pitch": pitch, "distance": distance}


func show_view_state(state: Dictionary) -> void:
	var at: Variant = state.get("target")
	if at is Vector3 and (at as Vector3).is_finite():
		target = at
	for key: String in ["yaw", "pitch", "distance"]:
		var value: Variant = state.get(key)
		if (value is float or value is int) and is_finite(value):
			set(key, float(value))
	pitch = clampf(pitch, PITCH_MIN, PITCH_MAX)
	distance = clampf(distance, DISTANCE_MIN, DISTANCE_MAX)
	_limit_target()
	_aim()


func frame_view(selection: bool) -> void:
	if selection:
		frame_selection()
	else:
		frame_building()


func view_point_at(screen: Vector2) -> Variant:
	return _pivot_at(screen)


func view_focus() -> Vector3:
	return target


## Hide what is no part of the world. Tool and selection stay.
func set_view_clean(clean: bool) -> void:
	if clean == _clean:
		return
	if clean:
		cancel_gesture(&"mode")
		_clear_preview()
	_clean = clean
	_grid.visible = not clean
	_ghosts.visible = not clean
	if not clean and _open:
		_update_hover()


## A style card under the pointer shows its look on the real building.
func _on_style_preview(plan: BlockPlan) -> void:
	_previewing_style = plan != null
	if _drag.is_empty() and _preview == null:
		_show_plan(plan if plan != null else session.plan)


## The height of the ground over a point of the plan a node shows. Invalid on the flat stage, and
## while Apply would change the ground: then the plan knows better.
func _lawn(node: Node3D, plan: BlockPlan) -> Callable:
	if _district == null or plan.grade != null:
		return Callable()
	var at := node.global_transform
	return func(point: Vector2) -> float:
		var there := at * Vector3(point.x, 0.0, point.y)
		return TerrainService.get_height_at(there.x, there.z) - there.y


## Draw the plants and the small details of a plan on its mesh.
func _dress(node: Node3D, plan: BlockPlan) -> void:
	DetailView.dress(node, plan, _lawn(node, plan))
	if plan.climbers.is_empty() and not node.has_node(ClimberView.HOLDER):
		return
	ClimberView.ensure().dress(node, plan.climbers, plan.surfaces())


## `kept` receives the pieces the mesh is made of.
func _show_plan(plan: BlockPlan, kept: Array = []) -> void:
	_motion.finish()
	var pieces: Array[PackedVector2Array] = []
	_model.mesh = null if plan.is_empty() else BlockMeshBuilder.build_on_ground(plan, pieces, kept, _book)
	_shown.append(_model.mesh)
	if _shown.size() > KEEP_SHOWN:
		_shown.pop_front()
	_dress(_model, plan)
	var at := _content.global_transform if _district != null else Transform3D.IDENTITY
	# A style card lends its plan without looking at the ground: that stays as it is.
	var grade: PlatformGrade.Cut = plan.grade if plan.grade != null or not _previewing_style else session.plan.grade
	_earth.show(grade if _district != null else null)
	if grade != null:
		pieces.append_array(grade.lowered())
	_living.lay(&"open", GroundPlan.outlines(plan, pieces), at)
	if _district != null and session.lot_parts.active == Detached.MAIN:
		# The garden already keeps the path of a standing building's own door.
		# Nor is one laid where the player's own path leads to the door.
		var door := plan.auto_door()
		var led := not plan.link_at(Vector3i(door.x, door.y, door.z), door.w).is_empty()
		var walk := GroundPlan.walk(plan, _lot) if GridManager.auto_gardens and not led else PackedVector2Array()
		_living.lay_walk(PackedVector2Array() if walk == _old_walk else walk, at)


## The detached building being aimed at, or null.
func _show_aside(plan: BlockPlan) -> void:
	var pieces: Array[PackedVector2Array] = []
	_aside.mesh = null if plan == null else BlockMeshBuilder.build_on_ground(plan, pieces, [], _book)
	_living.lay(&"aside", GroundPlan.outlines(plan, pieces), _content.global_transform if _district != null else Transform3D.IDENTITY)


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
	if _district != null or plan.is_empty() or not camera.is_inside_tree():
		return
	# The handle that adds a storey floats over the roof; keep it clear of the top bar.
	var top := 0.0
	for mass in plan.masses:
		for handle in Handles.of_part(session, mass, 0):
			top = maxf(top, (handle["at"] as Vector3).y)
	var peak := Vector3(target.x, top, target.z)
	while distance < DISTANCE_MAX and camera.unproject_position(peak).y < TOP_BAR * _stretch().y:
		distance = minf(distance * 1.04, DISTANCE_MAX)
		_aim()


## Centre the selected part, or the whole building when nothing is selected.
func frame_selection() -> void:
	var mass := session.selected_mass() if session != null else {}
	var shape := session.plan.platform(session.selected_attachment) if session != null else {}
	var host := _host_of(session.selected_climber) if session != null else {}
	var detail := session.plan.detail_site().find(session.selected_detail) if session != null and not DetailEdits.is_none(session.selected_detail) else {}
	if not detail.get("boxes", []).is_empty():
		var box: AABB = detail["box"]
		_frame(Rect2(box.position.x, box.position.z, box.size.x, box.size.z), box.get_center().y, box.size.y + 1.0, 0.0)
		return
	if not host.is_empty():
		var size: Vector2 = host["size"]
		var low: Vector3 = GrowthSurfaces.at(host, Vector2.ZERO)
		var far: Vector3 = GrowthSurfaces.at(host, Vector2(size.x, 0.0))
		_frame(Rect2(low.x, low.z, 0, 0).expand(Vector2(far.x, far.z)), low.y + size.y * 0.5, size.y + 1.0, 0.0)
		return
	if not shape.is_empty() and not (shape["rects"] as Array).is_empty():
		var area: Rect2 = shape["rects"][0]
		for rect: Rect2 in shape["rects"]:
			area = area.merge(rect)
		_frame(area, float(shape["y"]) + 1.0, 4.0, 0.0)
		return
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
	_motion.advance(delta)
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
	var roof := _pick_roof(origin, direction)
	for cell: Vector3i in plan.cells:
		var rect := plan.rect_of(cell.x, cell.z)
		var base := plan.level_base(cell.y)
		var height := plan.level_height(cell.y)
		# A top block's roof belongs to it, so aiming at the tiles hits the block.
		var cap := 0.0
		if roof.is_empty() and not plan.has(cell + Vector3i.UP):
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
	if roof.has("cell") and origin.distance_to(roof["point"]) < nearest:
		return roof
	if best["kind"] == &"block" or direction.y >= -0.001:
		return best
	var ground := origin - direction * (origin.y / direction.y)
	var column := plan.cell_at(Vector2(ground.x, ground.z))
	if not BlockPlan.in_range(Vector3i(column.x, 0, column.y)):
		return best
	return {"kind": &"ground", "cell": Vector3i(column.x, 0, column.y), "point": ground}


## The drawn roof under a ray, eaves included: a hit like pick()'s, {"drawn": true} when
## the ray misses every roof, or {} when nothing is drawn to look at.
func _pick_roof(origin: Vector3, direction: Vector3) -> Dictionary:
	var plan := session.plan
	if _preview != null or _previewing_style or _model == null or _model.mesh == null or plan.is_empty():
		return {}
	if _roofs_of != _model.mesh:
		_roofs_of = _model.mesh
		_roofs = _model.mesh.generate_triangle_mesh()
	if _roofs == null:
		return {}
	var hit := _roofs.intersect_ray(origin, direction)
	if hit.is_empty():
		return {"drawn": true}
	var point: Vector3 = hit["position"]
	# The roof belongs to the nearest column that is open to the sky just under it.
	var flat := Vector2(point.x, point.z)
	var found := Vector3i(0, -1, 0)
	var away := Styles.OVERHANG_MAX + 0.4
	for cell: Vector3i in plan.cells:
		if plan.has(cell + Vector3i.UP) or point.y < plan.level_base(cell.y + 1) - (0.02 if plan.roof_of(cell) not in BlockPlan.PITCHED else 0.9):
			continue
		var rect := plan.rect_of(cell.x, cell.z)
		var off := flat.distance_to(flat.clamp(rect.position, rect.end))
		if off < away or (is_equal_approx(off, away) and cell.y > found.y):
			away = off
			found = cell
	if found.y < 0 or (away > 0.0 and point.y < plan.level_base(found.y + 1) - 0.9):
		return {"drawn": true}
	if away <= 0.0 and point.y < plan.level_base(found.y + 1) - 0.02:
		return {"drawn": true} # Inside the outline and under the eaves: a wall.
	return {"kind": &"block", "cell": found, "dir": DIR_UP, "point": point}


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
	if _drag.is_empty() and session.tool == &"select":
		_hot_handle = _handle_at(_mouse, _hover).get("key", &"")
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
	var edited := is_editing() or session.is_stroke_open()
	var drag := _drag
	_drag = {}
	session.cancel_stroke()
	if drag.has("kept"):
		session.keep_selection(drag["kept"])
	_built.erase("strokes")
	_clear_preview()
	if edited:
		_motion.finish()
		_tell({"verb": drag.get("mode", &"move"), "material": &"", "share": 0.0}, &"cancelled")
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
	_snap.reset()
	_snap.free_step = BlockSession.FINE_STEP
	_snap.update(event.position * _stretch(), event.shift_pressed)
	var kept := session.kept_selection()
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
		_drag.merge({"button": event.button_index, "mask": mask, "kept": kept,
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
	if session.tool == &"erase":
		_erase(event, hit)
		return
	if OpeningTool.press(self, event, hit):
		return
	if session.tool == &"select":
		_press_select(event, hit)
		return
	if session.tool == &"climber":
		_drag = {"mode": &"climber", "press": event.position, "moved": false}
		_refresh_ghosts()
		return
	if session.tool == &"detail":
		_drag = {"mode": &"detail", "id": 0, "press": event.position, "moved": false}
		_refresh_ghosts()
		return
	if session.tool == &"prune":
		_drag = {"mode": &"prune", "press": event.position, "moved": true, "trial": session.begin_prune(), "id": 0, "changed": false}
		_refresh_ghosts()
		return
	if hit["kind"] == &"none":
		return
	if session.tool in SHAPE_TOOLS:
		_press_shape(event, hit)
		return
	if session.tool == &"attach":
		_press_attach(event, hit)
		return
	if session.tool == &"cut":
		# Another building stands in front: that one is meant, not the wall behind it.
		var front := _beside_at(event.position, hit)
		if front != 0:
			session.select_structure(front)
			return
		if hit["kind"] != &"block" or hit["dir"] == DIR_DOWN:
			session.say("Start on a wall or a roof.", &"warning")
			return
		_drag = {"mode": &"cut", "hit": hit, "press": event.position, "moved": false}
		_refresh_ghosts()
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
			if hit["kind"] == &"block":
				session.cycle_detail(hit["cell"], hit["dir"])
		&"garden":
			if hit["kind"] == &"ground":
				session.add_decor(Vector2(hit["point"].x, hit["point"].z))
	_refresh_ghosts()


## The eraser: whatever is under the pointer goes, the smallest thing first.
func _erase(event: InputEventMouseButton, hit: Dictionary) -> void:
	if OpeningTool.erase_at(self, hit):
		return
	var detail := _detail_at(event.position, hit)
	var plant := _plant_at(event.position, hit)
	var platform := _platform_at(event.position, hit)
	if not detail.is_empty():
		session.select_detail(detail["id"])
	elif plant != 0:
		session.select_climber(plant)
	elif platform != 0:
		session.select_attachment(platform)
	elif hit["kind"] == &"ground":
		session.remove_decor(session.decor_near(Vector2(hit["point"].x, hit["point"].z)))
		return
	elif _mass_id(hit) != 0:
		session.select_mass(_mass_id(hit))
	else:
		return
	session.request_action(&"remove_mass")


## Right-click: take away.
func _secondary(hit: Dictionary) -> void:
	if session.tool == &"window":
		if not OpeningTool.erase_at(self, hit):
			session.request_action(&"set_tool", {"value": &"select"})
		return
	if session.tool in SHAPE_TOOLS or session.tool in [&"cut", &"attach", &"climber", &"prune", &"detail"]:
		session.request_action(&"set_tool", {"value": &"select"})
		return
	if hit["kind"] == &"none":
		return
	match session.tool:
		&"select":
			# Back one window on the selected part; anything else is left alone.
			if hit["kind"] == &"block" and hit["dir"] < 4 and _mass_id(hit) == session.selected:
				session.cycle_face(hit["cell"], hit["dir"], -1)
		&"details":
			if hit["kind"] == &"block":
				session.cycle_detail(hit["cell"], hit["dir"], -1)
		&"garden":
			if hit["kind"] == &"ground":
				session.remove_decor(session.decor_near(Vector2(hit["point"].x, hit["point"].z)))
		_:
			if hit["kind"] == &"block":
				session.remove_cells([hit["cell"]])


func _release() -> void:
	var drag := _drag
	_drag = {}
	match drag.get("mode", &""):
		&"opening":
			_drag = drag
			OpeningTool.release(self, drag)
			_drag = {}
		&"draw":
			_release_shape(drag)
		&"cut":
			_release_cut(drag)
		&"attach":
			_release_attach(drag)
		&"climber":
			_release_climber()
		&"detail":
			_release_detail(drag)
		&"prune":
			if drag["changed"]:
				session.commit_prune(drag["trial"], drag["id"])
		&"platform":
			if drag["moved"]:
				session.commit_attachment(drag.get("trial"), drag["id"], drag["why"])
				_clear_preview()
		&"move", &"resize", &"raise", &"pitch", &"overhang", &"lift":
			_release_edit(drag)
		&"empty":
			session.select_mass(0)
		&"paint":
			session.end_stroke()
			if not _rebuild_queued:
				session.take_step() # Every dab was told already.
		&"build":
			var change: Dictionary = drag["change"]
			if not drag["moved"]:
				change = {"add": [neighbour(drag["hit"])]}
			session.apply_change(change)
	_update_hover()


func _on_motion(event: InputEventMouseMotion) -> void:
	_mouse = event.position
	_free = event.shift_pressed
	_snap.update(event.position * _stretch(), event.shift_pressed)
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
		&"draw", &"cut", &"attach", &"platform", &"move", &"resize", &"raise", &"pitch", &"overhang", &"lift", &"climber", &"prune", &"detail", &"opening":
			_drag["copy"] = event.ctrl_pressed and _drag["mode"] == &"move" and not _drag.has("cut")
			if not _drag["moved"] and event.position.distance_to(_drag["press"]) <= DRAG_PX:
				return
			_drag["moved"] = true
			if _drag.has("pending"):
				# Shift-drag on another part: it was not a click to add it after all. Selecting
				# repaints at once, so no drag may be held that still names the old part.
				var drag := _drag
				_drag = {}
				session.select_mass(drag["pending"])
				drag.erase("pending")
				drag["ids"] = session.selection()
				drag["start"] = session.selected_mass().duplicate(true)
				_drag = drag
		&"build":
			if _drag["moved"] or event.position.distance_to(_drag["press"]) > DRAG_PX:
				_drag["moved"] = true
				_drag_change()
	_update_hover()


func _paint(hit: Dictionary) -> void:
	if hit["kind"] == &"block":
		session.paint_at(hit["cell"], DIR_UP if hit["dir"] == DIR_UP else hit["dir"])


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
	if _clean:
		return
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
	if _hover.get("kind", &"none") == &"none" or session.tool in [&"climber", &"prune", &"detail"]:
		return
	var plan := session.plan
	if session.tool == &"select":
		if mode == &"" and _hover["kind"] == &"block" and _hover["dir"] < 4 and not plan.extra.get("by_hand", false) \
				and _mass_id(_hover) == session.selected and _platform_at(_mouse, _hover) == 0 and _detail_at(_mouse, _hover).is_empty():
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
	if mode == &"opening" or session.tool == &"window":
		session.set_gesture({})
		return
	if mode in [&"right", &"empty"] or (mode == &"" and _aim_box.is_empty()):
		session.set_gesture({})
		return
	var area: Rect2 = _aim_box.get("rect", Rect2())
	var why: Array = _aim_box.get("why", [])
	var sent := {
		"kind": &"aim" if mode == &"" else mode, "held": mode != &"",
		"ok": bool(_aim_box.get("ok", true)), "reason": "" if why.is_empty() else str(why[0]),
		"size": area.size, "floors": int(_aim_box.get("floors", 0)), "snap_m": _step(), "at": _mouse,
		"copy": bool(_drag.get("copy", false)), "delta": Vector2.ZERO, "floors_delta": 0, "offset": Vector2.ZERO,
	}
	if _drag.has("from_box") and not _aim_box.is_empty():
		var was: Dictionary = _drag["from_box"]
		sent["delta"] = area.size - (was["rect"] as Rect2).size
		sent["floors_delta"] = int(_aim_box["floors"]) - int(was["floors"])
		if mode == &"move":
			sent["offset"] = area.position - (was["rect"] as Rect2).position
	if _aim_box.has("detail"):
		var placing: bool = _drag.get("id", 0) is int and _drag.get("id", 0) == 0
		sent = {"kind": &"detail" if placing else &"detail_move", "held": mode != &"", "ok": why.is_empty(), "reason": sent["reason"], "at": _mouse,
			"snap_m": 0.0, "host_label": str(_aim_box["detail"].get("host_label", "")), "guides": []}
		if placing and why.is_empty():
			sent["cost_cents"] = DetailEdits.Catalog.cents_of(String(session.detail_tool))
		session.set_gesture(sent)
		return
	if _aim_box.has("surface"):
		var host: Dictionary = _aim_box["surface"]
		sent = {"kind": session.tool, "held": mode != &"", "ok": why.is_empty(), "reason": sent["reason"], "at": _mouse, "snap_m": 0.0,
			"host_label": str(host.get("label", "")), "guides": []}
		if session.tool == &"climber" and why.is_empty():
			sent["cost_cents"] = ClimberRules.ROOT_CENTS
		session.set_gesture(sent)
		return
	if _aim_box.has("platform"):
		var shape: Dictionary = _aim_box["platform"]
		sent["kind"] = &"attach" if mode in [&"", &"attach"] else PlatformHandles.GESTURES.get(_drag["edit"], &"attach_size")
		if not shape.is_empty():
			sent["size"] = _platform_size(shape)
			sent["lift_m"] = float(shape["row"].get("lift_m", 0.0))
		# A floor has no storeys, and one being drawn no size to differ from.
		for key: String in ["floors", "floors_delta", "delta", "offset"]:
			sent.erase(key)
		var now := session.plan.platform(_drag["id"]) if mode == &"platform" else {}
		if not now.is_empty() and not shape.is_empty() and now.has("depth"):
			sent["delta"] = (sent["size"] as Vector2) - _platform_size(now)
		sent["ok"] = sent["ok"] and why.is_empty()
	if sent["ok"] and _preview != null and _trial_past > AttachmentRules.LOT_TOLERANCE_M:
		# Apply will refuse it: say so while it is held, not when it is let go.
		sent["ok"] = false
		sent["reason"] = "The building reaches %.1f m past the lot line." % maxf(_trial_past, 0.1)
	for key: String in ["pitch", "overhang"]:
		if _aim_box.has(key):
			sent[key] = _aim_box[key]
	if _preview != null:
		sent["cost_cents"] = _trial_cost
		sent["cost_delta_cents"] = _trial_cost - _cost_now()
	var lines: Array[Dictionary] = []
	for line in _guides:
		lines.append({"from": line[0], "to": line[1]})
	sent["guides"] = lines
	session.set_gesture(sent)


## Width and depth of a floor, width and height of a trellis.
static func _platform_size(shape: Dictionary) -> Vector2:
	return shape["size"] if shape["type"] == Trellises.TYPE else Vector2(float(shape["to"]) - float(shape["from"]), shape["depth"])


func _cost_now() -> int:
	if _plan_cost < 0:
		var compiled := session.plan.compile_preview()
		_plan_cost = compiled.calculate_base_cost() if compiled != null else 0
	return _plan_cost


## Put a trial on screen in place of the plan; null shows the plan.
func _show_trial(trial: BlockPlan) -> void:
	_preview = trial
	if trial != null or not _rebuild_queued: # Else the plan is drawn at the end of this frame, with its pieces.
		_show_plan(trial if trial != null else session.plan)
	var compiled := trial.compile_preview() if trial != null else null
	_trial_cost = compiled.calculate_base_cost() if compiled != null else 0
	_trial_past = AttachmentRules.past_lot(compiled.compute_footprint_polygon(), _lot) \
		if compiled != null and _district != null and session.lot_parts.active == Detached.MAIN else 0.0
	if trial != null:
		_tell_snap()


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
		done = _drop({"rect": rect, "base": drag["base"]}, step)
	else:
		var target := _shape_target(drag["hit"])
		if target.has("raise"):
			var mass := session.plan.masses[session.plan.mass_index(target["raise"])]
			done = session.set_mass(target["raise"], {"floors": int(mass["floors"]) + 1})
			session.select_mass(target["raise"])
		else:
			done = _drop(target, BlockMass.STEP)
	_clear_preview()
	if done:
		_after_drop()


func _drop(target: Dictionary, step: float) -> bool:
	if not _places_accessory(target):
		return session.add_mass(session.tool, target["rect"], target["base"], step)
	var made := session.trial_accessory(session.tool, target["rect"], step, _accessory_title(target["rect"]))
	if made != null and _meets_building(made):
		session.say("A detached building stands apart. Move it away, or place it as an extension.", &"warning")
		return false
	return session.add_accessory(made)


## Straight into adjusting what just landed, unless the tool stays armed.
func _after_drop() -> void:
	if not session.repeat:
		session.request_action(&"set_tool", {"value": &"select"})


## What the cut tool would take now: {rect, base, floors}, or {}.
func _cut_target() -> Dictionary:
	var hit: Dictionary = _drag["hit"] if not _drag.is_empty() else _hover
	if hit.get("kind", &"none") != &"block" or hit["dir"] == DIR_DOWN:
		return {}
	var from: Vector3 = hit["point"]
	var to := from
	if not _drag.is_empty() and _drag["moved"]:
		var ray := _ray(_mouse)
		var normal := Vector3.UP
		if hit["dir"] < 4:
			normal = Vector3(BlockPlan.DIRS[hit["dir"]].x, 0.0, BlockPlan.DIRS[hit["dir"]].y)
		var at: Variant = Plane(normal, from).intersects_ray(ray[0], ray[1])
		if at == null:
			return {}
		to = at
	return Handles.cut_area(session, hit, from, to, _step())


func _release_cut(drag: Dictionary) -> void:
	_drag = drag
	var target := _cut_target()
	_drag = {}
	var done := not target.is_empty() and session.carve(target["rect"], target["base"], target["floors"])
	_clear_preview()
	if done:
		_after_drop()


## `behind` looks past the selected detail.
func _press_select(event: InputEventMouseButton, hit: Dictionary, behind: bool = false) -> void:
	var cut := session.cut_box()
	var handle := _handle_at(event.position, hit) if not behind else {}
	if handle.has("edit"):
		_drag = {"mode": &"platform", "edit": handle["edit"], "handle": handle, "hit": hit, "at": handle["at"],
			"press": event.position, "moved": false, "id": session.selected_attachment, "why": []}
		return
	if not handle.is_empty():
		var modes := {&"top": &"raise", &"floor": &"raise", &"pitch": &"pitch", &"eave": &"overhang", &"move": &"move", &"lift": &"lift"}
		_drag = {"mode": modes.get(handle["kind"], &"resize"), "handle": handle, "hit": hit,
			"press": event.position, "moved": false, "id": session.selected, "was": false, "ids": session.selection(),
			"start": session.selected_mass().duplicate(true), "trial": null, "why": []}
		if not cut.is_empty():
			_drag["cut"] = cut
		return
	var other := _beside_at(event.position, hit)
	if other != 0:
		session.select_structure(other)
		return
	var detail := _detail_at(event.position, hit) if not behind else {}
	if not detail.is_empty():
		var was_picked := is_same(detail["id"], session.selected_detail)
		session.select_detail(detail["id"])
		var foot: Vector3 = (detail["box"] as AABB).get_center()
		var aim := _detail_aim(event.position)
		if int(aim.get("dir", -1)) not in range(4):
			foot.y = (detail["box"] as AABB).position.y
		var off: Vector3 = foot - aim["point"] if aim.has("point") else Vector3.ZERO
		_drag = {"mode": &"detail", "id": detail["id"], "press": event.position, "moved": false, "event": event, "picked": was_picked,
			"off": off if off.length() < 2.5 else Vector3.ZERO}
		return
	var plant := _plant_at(event.position, hit)
	if plant != 0 and plant != session.selected_climber:
		# A second click means what is behind it.
		session.select_climber(plant)
		_drag = {"mode": &"plant"}
		return
	var platform := _platform_at(event.position, hit)
	if platform != 0:
		var at: Vector3 = PlatformHandles.hit(session.plan, _ray(event.position)[0], _ray(event.position)[1])["point"]
		session.select_attachment(platform)
		_drag = {"mode": &"platform", "edit": "move", "hit": hit, "at": at, "press": event.position, "moved": false, "id": platform, "why": []}
		return
	var id := _mass_id(hit)
	if id == 0:
		_drag = {"mode": &"empty", "press": event.position}
		return
	var chosen := session.selection()
	var was := id == session.selected and session.also_selected.is_empty()
	var wall := _cut_under(hit) if was else 0
	var pending := event.shift_pressed
	if not pending:
		if not id in chosen:
			session.select_mass(id)
		session.select_surface(hit["cell"], hit["dir"])
	_drag = {"mode": &"move", "hit": hit, "press": event.position, "moved": false, "id": id,
		"was": was, "ids": session.selection(), "start": session.selected_mass().duplicate(true), "trial": null, "why": []}
	if pending:
		_drag["add"] = true
		if not id in chosen:
			_drag["pending"] = id
	elif wall != 0 and wall == session.selected_cut:
		_drag["cut"] = cut


## The deck, porch or balcony under the pointer when it is nearer than `hit`, else 0.
func _platform_at(screen: Vector2, hit: Dictionary) -> int:
	if session.plan.attachments.is_empty() or not get_global_rect().has_point(screen):
		return 0
	var ray := _ray(screen)
	var found := PlatformHandles.hit(session.plan, ray[0], ray[1])
	if found.is_empty() or (hit.get("kind", &"none") == &"block" and ray[0].distance_to(hit["point"]) < float(found["distance"]) - 0.05):
		return 0
	return int(found["id"])


# --- small details ------------------------------------------------------------


## The detail under the pointer when it is nearer than `hit`: {id, point, box, ..} or {}.
func _detail_at(screen: Vector2, hit: Dictionary) -> Dictionary:
	if session.plan.details().is_empty() or not get_global_rect().has_point(screen):
		return {}
	var ray := _ray(screen)
	var found := DetailView.hit(session.plan, ray[0], ray[1], _lawn(_model, session.plan))
	if found.is_empty() or (hit.get("kind", &"none") == &"block" and ray[0].distance_to(hit["point"]) < float(found["distance"]) - 0.1):
		return {}
	return found


## Where a detail would go under the pointer, for DetailLayout.host_under(): a wall, a roof, a deck or the ground.
func _detail_aim(screen: Vector2) -> Dictionary:
	if not get_global_rect().has_point(screen):
		return {}
	var ray := _ray(screen)
	var found := _pick_at(screen)
	var deck := PlatformHandles.hit(session.plan, ray[0], ray[1]) if not session.plan.attachments.is_empty() else {}
	if not deck.is_empty() and (found["kind"] == &"none" or float(deck["distance"]) < ray[0].distance_to(found["point"]) + 0.02):
		return {"point": deck["point"]}
	if found["kind"] == &"none" or int(found.get("dir", -1)) == DIR_DOWN:
		return {}
	return {"point": found["point"], "cell": found["cell"], "dir": found["dir"]} if found["kind"] == &"block" else {"point": found["point"]}


func _preview_detail() -> void:
	var id: Variant = _drag.get("id", 0)
	var aim := _detail_aim(_mouse)
	if aim.is_empty():
		_aim_box = {"rect": Rect2(), "detail": {}, "ok": false, "why": ["Point at the building or the ground."] if not _drag.is_empty() else []}
		_clear_preview()
		return
	aim["point"] = ((aim["point"] as Vector3) + (_drag.get("off", Vector3.ZERO) as Vector3)).snappedf(0.05)
	var key := "detail %s %s %s %s" % [id, session.detail_tool, session.detail_turn, aim]
	if key != _preview_key:
		_preview_key = key
		_preview_why = []
		var made: Array = []
		var turn := session.detail_turn if DetailEdits.is_none(id) else 0.0
		_preview = session.trial_detail_at(id, String(session.detail_tool), aim, turn, _preview_why, made)
		_aimed_detail = made[0] if _preview != null and not made.is_empty() else 0
		_dress(_model, _preview if _preview != null else session.plan)
	var shown := _preview.detail_site().find(_aimed_detail) if _preview != null else {}
	_aim_box = {"rect": Rect2(), "detail": shown, "ok": _preview != null, "why": _preview_why, "point": aim["point"]}


func _release_detail(drag: Dictionary) -> void:
	var id: Variant = drag["id"]
	if not DetailEdits.is_none(id) and not drag["moved"]:
		if drag["picked"]:
			# A second click means what is behind it.
			_press_select(drag["event"], _pick_at(drag["press"]), true)
			if _drag.get("mode", &"") == &"empty":
				session.select_mass(0)
			_drag = {}
		return
	var trial := _preview
	var made: Variant = _aimed_detail
	var why := _preview_why
	if trial == null and why.is_empty():
		why = ["Point at the building or the ground."]
	session.commit_detail(trial, made, why)
	_clear_preview()


## The edges of a box.
func _box_lines(box: AABB, color: Color) -> void:
	var thick := clampf(distance * 0.0012, 0.012, 0.06)
	for i in 8:
		for axis in 3:
			if i & (1 << axis) == 0:
				_ghost_line(_corner(box, i), _corner(box, i | (1 << axis)), thick, color)


static func _corner(box: AABB, index: int) -> Vector3:
	return box.position + box.size * Vector3(index & 1, (index >> 1) & 1, (index >> 2) & 1)


# --- climbing plants ----------------------------------------------------------


## What a plant grows on under the pointer: {surface, key, uv, ..} or {}. Nothing behind the
## wall that is pointed at.
func _growth_at(screen: Vector2, hit: Dictionary) -> Dictionary:
	if not get_global_rect().has_point(screen):
		return {}
	var ray := _ray(screen)
	var limit := INF
	if hit.get("kind", &"none") == &"block":
		limit = ray[0].distance_to(hit["point"]) + 0.3
	return ClimberRules.hit(session.plan.surfaces(), ray[0], ray[1], limit)


func _plant_at(screen: Vector2, hit: Dictionary) -> int:
	if session.plan.climbers.is_empty():
		return 0
	var on := _growth_at(screen, hit)
	return 0 if on.is_empty() else int(ClimberView.ensure().plant_at(_model, on["key"], on["uv"], 0.15).get("id", 0))


## The wall, trellis or post a plant stands on, or {}.
func _host_of(id: int) -> Dictionary:
	for plant in session.plan.plants() if id != 0 else ([] as Array[Dictionary]):
		if int(plant["row"]["id"]) == id:
			return plant["spot"]["surface"]
	return {}


## Show the plant where the pointer is; over a place where none can grow the last one stays.
func _preview_climber() -> void:
	var on := _growth_at(_mouse, _hover)
	if on.is_empty():
		_aim_box = {"rect": Rect2(), "surface": {}, "ok": false, "why": [] if _hover.get("kind", &"none") == &"none" else ["Point at a wall, a trellis or a post."]}
		_clear_preview()
		return
	var along := snappedf((on["uv"] as Vector2).x, 0.1)
	var key := str(session.climber_tool, on["key"], along)
	if key != _preview_key:
		_preview_key = key
		_preview_why = []
		var trial := session.trial_plant(session.climber_tool, on["key"], along, _preview_why)
		if trial != null:
			_preview = trial
			_dress(_model, trial)
	_aim_box = {"rect": Rect2(), "surface": on["surface"], "ok": _preview_why.is_empty(), "why": _preview_why, "target": {"key": on["key"], "along": along}}


func _release_climber() -> void:
	var target: Dictionary = _aim_box.get("target", {})
	var why: Array = []
	var made: Array[int] = []
	if target.is_empty():
		_clear_preview()
		session.say("Point at a wall, a trellis or a post.", &"warning")
		return
	var trial := session.trial_plant(session.climber_tool, target["key"], target["along"], why, made)
	session.commit_climber(trial, made[0] if not made.is_empty() else 0, why)
	_clear_preview()


## One step of a pruning stroke, or the brush over the plant under the pointer.
func _preview_prune() -> void:
	var on := _growth_at(_mouse, _hover)
	_aim_box = {"rect": Rect2(), "surface": on.get("surface", {}), "ok": true, "why": []}
	if on.is_empty():
		return
	_aim_box["brush"] = GrowthSurfaces.at(on["surface"], on["uv"], 0.1)
	if _drag.get("mode", &"") != &"prune":
		return
	var view := ClimberView.ensure()
	var found := view.plant_at(_model, on["key"], on["uv"], session.prune_radius + 0.1) if int(_drag["id"]) == 0 else {}
	var id := int(found.get("id", _drag["id"]))
	if id == 0:
		# Where all of it was cut there is nothing left to touch.
		id = session.selected_climber
	if id == 0:
		return
	found = view.plant_at(_model, on["key"], on["uv"], 0.0, id)
	if found.is_empty():
		return
	_drag["id"] = id
	# Half a brush apart is a smooth edge; a plant only holds so many marks.
	if _drag.has("last") and (found["at"] as Vector2).distance_to(_drag["last"]) < session.prune_radius * 0.5:
		return
	_drag["last"] = found["at"]
	if session.prune(_drag["trial"], id, found["at"]):
		_drag["changed"] = true
		_preview = _drag["trial"]
		_preview_key = "prune"
		_dress(_model, _preview)


## The place a plant can grow on, its openings and where it roots.
func _draw_growth() -> void:
	var surface: Dictionary = _aim_box["surface"]
	if _aim_box.has("brush"):
		var brush := _ghost_box(_aim_box["brush"], Vector3.ONE * session.prune_radius * 2.0, Color(HOVER_LINE, 0.3))
		brush.mesh = _dot
	if surface.is_empty() or session.tool != &"climber":
		return
	var color: Color = NEW_LINE if (_aim_box["why"] as Array).is_empty() else BAD_LINE
	_surface_line(surface, surface["outline"], color)
	for hole: PackedVector2Array in surface["holes"]:
		_surface_line(surface, hole, HOVER_LINE)
	if _preview != null and _aim_box["ok"]:
		_root_dot(_preview, int((_preview.climbers[-1] as Dictionary)["id"]), color)


func _root_dot(plan: BlockPlan, id: int, color: Color) -> void:
	for plant in plan.plants():
		if int(plant["row"]["id"]) == id and plant["spot"]["status"] != ClimberRules.LOST:
			_ghost_material(color).no_depth_test = true
			_ghost_box(GrowthSurfaces.at(plant["spot"]["surface"], plant["spot"]["root_m"], 0.12), Vector3.ONE * clampf(distance * 0.012, 0.12, 0.6), color).mesh = _dot


## A closed line on a surface that lies flat; round a post there is none.
func _surface_line(surface: Dictionary, points: PackedVector2Array, color: Color) -> void:
	if (surface["panels"] as Array).size() > 1:
		return
	_ghost_material(color).no_depth_test = true
	var thick := clampf(distance * 0.002, 0.025, 0.12)
	for i in points.size():
		_ghost_line(GrowthSurfaces.at(surface, points[i], 0.04), GrowthSurfaces.at(surface, points[(i + 1) % points.size()], 0.04), thick, color)


func _ghost_line(a: Vector3, b: Vector3, thick: float, color: Color) -> void:
	var length := a.distance_to(b)
	if length < 0.01:
		return
	var way := (b - a) / length
	var side := way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT).normalized()
	_ghost_box((a + b) * 0.5, Vector3.ONE, color).basis = Basis(way * (length + thick), side * thick, way.cross(side) * thick)


# --- decks, porches, balconies and trellises ----------------------------------


## A trellis also goes on the open side of the porch or deck under the pointer, and along a
## fence. `near` is changed.
func _aim_trellis(near: Dictionary, screen: Vector2) -> void:
	if Trellises.preset(session.attachment_tool).is_empty():
		return
	var id := _platform_at(screen, near)
	if id != 0 and session.plan.platform(id)["type"] != Trellises.TYPE:
		near["platform"] = id
		near["point"] = PlatformHandles.hit(session.plan, _ray(screen)[0], _ray(screen)[1])["point"]
	near["fences"] = session.fences_near(near["point"], 1.5)


func _press_attach(event: InputEventMouseButton, hit: Dictionary) -> void:
	var height := 0.0
	if hit["kind"] == &"block":
		height = session.plan.level_base((hit["cell"] as Vector3i).y + (1 if hit["dir"] == DIR_UP else 0))
	var from: Vector3 = hit["point"]
	if hit["kind"] == &"ground" or hit["dir"] == DIR_UP:
		var level: Variant = _pick_ground(event.position, height)
		from = level if level != null else from
	_drag = {"mode": &"attach", "hit": hit, "press": event.position, "moved": false, "height": height,
		"from": Vector2(from.x, from.z), "edit": "", "why": []}
	_aim_trellis(hit, event.position)
	_hover = hit
	_refresh_ghosts()


## What the attach tool would make: {hit, rect} with an empty rect for a click.
func _attach_target() -> Dictionary:
	var hit: Dictionary = _drag["hit"] if not _drag.is_empty() else _hover
	if hit.get("kind", &"none") == &"none":
		return {}
	if _drag.is_empty() or not _drag["moved"]:
		var near := hit.duplicate()
		if _drag.is_empty():
			_aim_trellis(near, _mouse)
		near["point"] = (near["point"] as Vector3).snapped(Vector3.ONE * BlockSession.FINE_STEP)
		return {"hit": near, "rect": Rect2()}
	var at: Variant = _pick_ground(_mouse, _drag["height"])
	var from: Vector2 = _drag["from"]
	var to := from if at == null else Vector2(at.x, at.z)
	var rect := BlockSession.snap_area(Rect2(from, to - from).abs(), _step(), _step())
	return {"hit": hit, "rect": rect}


func _preview_attach() -> void:
	var target := _attach_target()
	if target.is_empty():
		_clear_preview()
		return
	var key := str(session.attachment_tool, target)
	if key != _preview_key:
		_preview_key = key
		_preview_why = []
		var made: Array[int] = []
		_show_trial(session.trial_attach(session.attachment_tool, target["hit"], target["rect"], _preview_why, made))
		_aimed = made[0] if not made.is_empty() else 0
	var point: Vector3 = target["hit"]["point"]
	var rect: Rect2 = target["rect"]
	_aim_platform(_preview, _aimed, rect if rect.has_area() else Rect2(point.x - 0.5, point.z - 0.5, 1.0, 1.0), _preview_why)


func _release_attach(drag: Dictionary) -> void:
	_drag = drag
	var target := _attach_target()
	_drag = {}
	var why: Array = []
	var made: Array[int] = []
	var trial := session.trial_attach(session.attachment_tool, target["hit"], target["rect"], why, made) if not target.is_empty() else null
	var done := session.commit_attachment(trial, made[0] if not made.is_empty() else 0, why)
	_clear_preview()
	if done:
		_after_drop()


func _preview_platform() -> void:
	var at: Vector3 = _drag["at"]
	var op := {"id": _drag["id"], "edit": _drag["edit"], "step": _step()}
	match str(_drag["edit"]):
		"lift", "height":
			op["metres"] = snappedf(_metres_along(at, Vector3.UP, _drag["press"]), 0.01)
		"move":
			var went: Variant = _travelled(at)
			if went == null:
				return
			op["by"] = (went as Vector2).snapped(Vector2.ONE * 0.05)
			var under := _pick_at(_mouse)
			if under["kind"] == &"block" and under["dir"] < 4:
				op["wall"] = {"cell": under["cell"], "dir": under["dir"], "point": (under["point"] as Vector3).snapped(Vector3.ONE * 0.05)}
		_:
			var way: Vector2 = _drag["handle"]["out"]
			op["metres"] = snappedf(_metres_along(at, Vector3(way.x, 0, way.y), _drag["press"]), 0.05)
	op = PlatformHandles.settled(session.plan.platform(_drag["id"]), op)
	var key := str(op)
	if key != _preview_key:
		_preview_key = key
		var why: Array = []
		_drag["trial"] = session.trial_platform(op, why)
		_drag["why"] = why
		_show_trial(_drag["trial"])
	_aim_platform(_preview, _drag["id"], Rect2(at.x - 0.5, at.z - 0.5, 1.0, 1.0), _drag["why"])


## What the readout and the outline show of an attachment in the shown trial.
func _aim_platform(trial: BlockPlan, id: int, instead: Rect2, why: Array) -> void:
	var shape := trial.platform(id) if trial != null else {}
	var reason: Array = why.duplicate()
	if not shape.is_empty():
		for issue: Dictionary in shape["issues"]:
			if issue["severity"] == AttachmentRules.BLOCKING:
				reason.append(issue["reason"])
		if _lot.size() >= 3 and _district != null:
			var past := 0.0
			for outline: PackedVector2Array in shape.get("outlines", []):
				past = maxf(past, AttachmentRules.past_lot(outline, _lot))
			if past > AttachmentRules.LOT_TOLERANCE_M:
				reason.append("The %s reaches %.1f m past the lot line." % [str(shape["label"]).to_lower(), maxf(past, 0.1)])
	_aim_box = {"rect": shape["rects"][0] if not shape.is_empty() and not (shape["rects"] as Array).is_empty() else instead,
		"base": 0, "floors": 0, "ok": trial != null, "why": reason, "platform": shape}


## The outline of a floor, and of its way down.
func _platform_outline(shape: Dictionary, color: Color) -> void:
	_ghost_material(color).no_depth_test = true
	var thick := clampf(distance * 0.003, 0.04, 0.2)
	if shape["type"] == Trellises.TYPE:
		if shape["status"] == AttachmentRules.LOST:
			return
		var points: PackedVector2Array = shape["outline"]
		for i in points.size():
			var a := points[i]
			var b := points[(i + 1) % points.size()]
			_ghost_line((shape["frame"] as Transform3D) * Vector3(a.x, a.y, 0.0), (shape["frame"] as Transform3D) * Vector3(b.x, b.y, 0.0), thick, color)
		return
	for edge: Dictionary in shape["edges"]:
		if int(edge["next"]) >= 0:
			continue
		var a := PlatformHandles.Layout.edge_point(edge, edge["from"], -0.06)
		var b := PlatformHandles.Layout.edge_point(edge, edge["to"], -0.06)
		var middle := (a + b) * 0.5
		_ghost_box(Vector3(middle.x, PlatformHandles.Layout.tier_y(shape, edge["tier"]) + 0.04, middle.y),
			Vector3(absf(b.x - a.x) + thick, thick, absf(b.y - a.y) + thick), color)


## The cut-out whose wall or floor a hit is on, or 0.
func _cut_under(hit: Dictionary) -> int:
	var plan := session.plan
	var cell: Vector3i = hit["cell"]
	if hit["dir"] < 4:
		var frame := plan.frame_at(cell, hit["dir"])
		return int(frame["id"]) if frame.get("cut", false) else 0
	for box in BlockSession.Cuts.boxes(plan.mass_of(cell)):
		if BlockSession.Cuts.holds(box, plan.rect_of(cell.x, cell.z).get_center(), cell.y + 1):
			return int(box["id"])
	return 0


func _release_edit(drag: Dictionary) -> void:
	if drag["moved"]:
		var made: Array[int] = []
		if bool(drag.get("copy", false)):
			made.assign(_moved)
		session.commit_trial(drag["trial"], made[0] if not made.is_empty() else -1, drag["why"], made.slice(1))
		_clear_preview()
		return
	if drag.has("handle"):
		# A click on the roof's dot changes its shape.
		if drag["mode"] == &"pitch":
			session.next_roof_shape(drag["id"])
			return
		# Pressed on a dot and let go without dragging: in surface scope that was a click
		# on the wall behind it, which on a small house the dots nearly cover.
		var behind := _mass_id(drag["hit"])
		if session.scope == &"surface" and behind != 0:
			session.select_mass(behind)
			session.select_surface(drag["hit"]["cell"], drag["hit"]["dir"])
		return
	if drag["mode"] != &"move":
		return
	if drag.has("add"):
		session.select_mass(drag["id"], true)
		return
	if not drag["was"]:
		session.select_mass(drag["id"])
		return
	# In surface scope a click only picks the bay; the panel changes it.
	if session.scope == &"surface":
		return
	var under := _cut_under(drag["hit"])
	if under != session.selected_cut:
		# A click in a cut-out takes the cut-out first; a click beside it gives the part.
		if under != 0:
			session.select_cut(under)
		else:
			session.select_mass(drag["id"])
		return
	# A house built by hand never changes by being clicked.
	if session.plan.extra.get("by_hand", false):
		return
	# A second click on the selected part changes what was clicked.
	var hit: Dictionary = drag["hit"]
	if hit["dir"] < 4:
		session.cycle_face(hit["cell"], hit["dir"])
	elif hit["dir"] == DIR_UP:
		var roof := BlockPlan.ROOFS.find(StringName(session.get_snapshot()["selected"]["roof"]))
		session.set_mass(session.selected, {"roof": String(BlockPlan.ROOFS[(roof + 1) % BlockPlan.ROOFS.size()])})


## Metres one pixel covers along x and z at a plan point.
func _pixel(at: Vector3) -> Vector2:
	var turn := _content.global_basis if _district != null else Basis.IDENTITY
	return Vector2(ScreenSnap.metres_per_pixel(camera, _world(at), turn.x), ScreenSnap.metres_per_pixel(camera, _world(at), turn.z))


## How far the pointer went over the level plane through `at`, or null.
func _travelled(at: Vector3) -> Variant:
	var a: Variant = _pick_ground(_drag["press"], at.y)
	var b: Variant = _pick_ground(_mouse, at.y)
	return null if a == null or b == null else Vector2(b.x - a.x, b.z - a.z)


## The outlines a drag can line up with: every part that stays where it is.
func _neighbours(ids: Array[int]) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for mass in session.plan.masses:
		if not int(mass["id"]) in ids:
			out.append(BlockMass.area(mass))
	out.append_array(session.neighbour_boxes())
	return out


## Walls live on the quarter metre, so only a guide that lies on it may hold one.
static func _on_lattice(guides: Array[Dictionary]) -> Array[Dictionary]:
	return guides.filter(func(guide: Dictionary) -> bool:
		return is_equal_approx(float(guide["at"]), snappedf(float(guide["at"]), BlockSession.FINE_STEP)))


## A moving outline, caught by its neighbours' edges and middles or by the grid.
func _snapped_move(raw: Rect2, others: Array[Rect2], at: Vector3) -> Rect2:
	var px := _pixel(at)
	var out := raw
	var held: Array[Dictionary] = []
	for axis in 2:
		var solved := _snap.solve(&"x" if axis == 0 else &"z", raw.position[axis],
			_on_lattice(SnapGuides.candidates(raw, others, axis)), px[axis], BlockMass.STEP)
		out.position[axis] = solved["value"]
		held.append(solved["guide"])
	for axis in 2:
		if not held[axis].is_empty():
			_guides.append(SnapGuides.line(held[axis], out, axis))
	return out


## Edges being dragged, caught the same way. `to` has the raw place of each.
func _snapped_edges(rect: Rect2, out: Vector2, to: Vector2, others: Array[Rect2], at: Vector3) -> Vector2:
	var px := _pixel(at)
	var held: Dictionary = {}
	for axis in 2:
		if out[axis] == 0.0:
			continue
		var guides: Array[Dictionary] = []
		for other in others:
			for edge: float in [other.position[axis], other.end[axis]]:
				guides.append({"at": edge, "line": edge, "other": other})
		var solved := _snap.solve(&"x" if axis == 0 else &"z", to[axis], _on_lattice(guides), px[axis], BlockMass.STEP)
		to[axis] = solved["value"]
		if not (solved["guide"] as Dictionary).is_empty():
			held[axis] = solved["guide"]
	for axis: int in held:
		_guides.append(SnapGuides.line(held[axis], Handles.resized(rect, out, to, Vector2.ONE * 0.25), axis))
	return to


## The values a handle or body drag has reached: fields of the part or cut-out, or {by}.
func _dragged_values() -> Dictionary:
	_guides = []
	var plan := session.plan
	var cut: Dictionary = _drag.get("cut", {})
	var start: Dictionary = cut if not cut.is_empty() else _drag["start"]
	var rect := BlockMass.area(start)
	var at: Vector3 = _drag["handle"]["at"] if _drag.has("handle") else _drag["hit"]["point"]
	var ids: Array[int] = _drag["ids"]
	match _drag["mode"]:
		&"raise":
			var storeys := roundi(_metres_along(at, Vector3.UP, _drag["press"]) / plan.story_height)
			if not cut.is_empty():
				# Up is less deep: the open top stays, the floor of the cut-out moves.
				var high := int(cut["base"]) + int(cut["floors"])
				var base := clampi(int(cut["base"]) + storeys, int(_drag["start"]["base"]), high - 1)
				return {"base": base, "floors": high - base}
			return {"floors": clampi(int(start["floors"]) + storeys, 1, BlockPlan.MAX_LEVELS - int(start["base"]))}
		&"pitch":
			# Up and down makes the roof taller; sideways leans its ridge. Out of a flat top, a roof.
			var aside := (_mouse.x - (_drag["press"] as Vector2).x) * 0.008
			var lean := clampf(snappedf(float(start.get("lean", 0.0)) + aside, 0.1), -1.0, 1.0)
			if absf(aside) < 0.25:
				lean = float(start.get("lean", 0.0))
			var up := _metres_along(at, Vector3.UP, _drag["press"])
			if not Handles.roof_kind(plan, start) in BlockPlan.PITCHED:
				var half := minf(rect.size.x, rect.size.y) * 0.5
				if up < 0.2:
					return {}
				return {"roof": "gable", "pitch": clampf(snappedf(rad_to_deg(atan(up / half)), 1.0), BlockMass.PITCH_MIN, BlockMass.PITCH_MAX), "lean": lean}
			if up < -(Handles.rise_of(plan, start) + 0.2):
				return {"roof": "flat", "lean": 0.0} # Pushed all the way down.
			return {"pitch": Handles.pitch_after(plan, start, up, _free), "lean": lean}
		&"lift":
			return {"lift_m": clampf(snappedf(plan.lift() + _metres_along(at, Vector3.UP, _drag["press"]), 0.2), 0.0, 2.4)}
		&"overhang":
			var way: Vector2 = _drag["handle"]["out"]
			var reach := session.overhang_of(start) + _metres_along(at, Vector3(way.x, 0, way.y), _drag["press"])
			return {"overhang": clampf(snappedf(reach, Handles.EAVE_FINE if _free else Handles.EAVE_STEP), 0.0, Styles.OVERHANG_MAX)}
		&"resize":
			var way: Vector2 = _drag["handle"]["out"]
			var by := Vector2.ZERO
			if way.x != 0.0 and way.y != 0.0:
				var went: Variant = _travelled(at)
				if went == null:
					return {}
				by = went
			else:
				by = way * _metres_along(at, Vector3(way.x, 0, way.y), _drag["press"])
			var edge := rect.get_center() + way * rect.size * 0.5
			var others := _neighbours([int(_drag["id"])] as Array[int])
			var least := Vector2(minf(BlockMass.MIN_SIZE, rect.size.x), minf(BlockMass.MIN_SIZE, rect.size.y))
			if not cut.is_empty():
				others = [BlockMass.area(_drag["start"])]
				least = Vector2.ONE * BlockSession.Cuts.MIN_CUT
			rect = Handles.resized(rect, way, _snapped_edges(rect, way, edge + by, others, at), least)
		&"move":
			var went: Variant = _travelled(at if _drag.has("handle") else Vector3(0, plan.level_base(int(start["base"])), 0))
			if went == null:
				return {}
			if cut.is_empty():
				rect = Edits.bounds_of(plan, ids)
				var moved := Rect2(rect.position + (went as Vector2), rect.size)
				# A copy can line up with the original too.
				var moving: Array[int] = []
				if not bool(_drag.get("copy", false)):
					moving = ids
				return {"by": _snapped_move(moved, _neighbours(moving), at).position - rect.position}
			var room := BlockMass.area(_drag["start"])
			rect.position = _snapped_move(Rect2(rect.position + (went as Vector2), rect.size), [room] as Array[Rect2], at).position
			rect.position = rect.position.clamp(room.position, room.end - rect.size)
	return {"x": rect.position.x, "z": rect.position.y, "w": rect.size.x, "d": rect.size.y}


func _update_preview() -> void:
	_aim_box = {}
	var mode: StringName = _drag.get("mode", &"")
	if mode == &"orbit" or mode == &"pan":
		return
	if not mode in PART_MODES:
		_guides = []
	if mode == &"opening":
		OpeningTool.preview(self)
		return
	if session.tool == &"cut" and mode in [&"", &"cut"]:
		_preview_cut()
		return
	if mode in PART_MODES:
		if _drag["moved"]:
			_preview_edit()
		return
	if mode == &"platform":
		if _drag["moved"]:
			_preview_platform()
		return
	if session.tool == &"attach" and mode in [&"", &"attach"]:
		_preview_attach()
		return
	if session.tool == &"climber" and mode in [&"", &"climber"]:
		_preview_climber()
		return
	if mode == &"detail" and not DetailEdits.is_none(_drag["id"]):
		if _drag["moved"]:
			_preview_detail()
		return
	if session.tool == &"detail" and mode in [&"", &"detail"]:
		_preview_detail()
		return
	if session.tool == &"prune" and mode in [&"", &"prune"]:
		_preview_prune()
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
	if _places_accessory(target):
		_preview_accessory(target)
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
		_show_trial(trial)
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


## True when a drop here makes a building of its own instead of a wing.
func _places_accessory(target: Dictionary) -> bool:
	return session.place_as == &"accessory" and not target.has("raise") and int(target["base"]) == 0


func _accessory_title(rect: Rect2) -> String:
	return "Shed" if rect.get_area() < 16.0 else "Garage"


func _preview_accessory(target: Dictionary) -> void:
	var key := str("aside", session.tool, target)
	if key != _preview_key:
		_clear_preview()
		_preview_key = key
		_preview_why = []
		var why := session.can_add_accessory()
		var made: BlockPlan = null
		if why.is_empty():
			made = session.trial_accessory(session.tool, target["rect"], _step(), _accessory_title(target["rect"]))
			why = "" if made != null else "That spot can't hold a building."
			if made != null and _meets_building(made):
				made = null
				why = "A detached building stands apart. Move it away, or place it as an extension."
		if not why.is_empty():
			_preview_why.append(why)
		_show_aside(made)
	_aim_box = {"rect": target["rect"], "base": 0, "floors": 1, "ok": _preview_why.is_empty(), "why": _preview_why}


func _meets_building(made: BlockPlan) -> bool:
	var taken := _neighbours([] as Array[int])
	return made.masses.any(func(mass: Dictionary) -> bool:
		return taken.any(func(box: Rect2) -> bool: return box.intersects(BlockMass.area(mass))))


func _preview_cut() -> void:
	var target := _cut_target()
	if target.is_empty():
		_clear_preview()
		return
	var key := str("cut", target)
	if key != _preview_key:
		_preview_key = key
		_preview_why = []
		_show_trial(session.trial_carve(target["rect"], target["base"], target["floors"], _preview_why))
	_aim_box = {"rect": target["rect"], "base": target["base"], "floors": target["floors"], "ok": _preview != null, "why": _preview_why}


func _preview_edit() -> void:
	var values := _dragged_values()
	if values.is_empty():
		return
	var copying := bool(_drag.get("copy", false))
	var cut: Dictionary = _drag.get("cut", {})
	var ids: Array[int] = _drag["ids"]
	var key := str(_drag["mode"], ids, cut.get("id", 0), copying, values)
	if not _drag.has("from_box"):
		var from: Dictionary = cut if not cut.is_empty() else _drag["start"]
		var whole := BlockMass.area(from)
		if _drag["mode"] == &"move" and cut.is_empty():
			whole = Edits.bounds_of(session.plan, ids)
		_drag["from_box"] = {"rect": whole, "base": int(from["base"]), "floors": int(from["floors"])}
	if key != _preview_key:
		_preview_key = key
		var why: Array = []
		var trial: BlockPlan = null
		_moved = ids
		if values.has("by"):
			var made: Array[int] = []
			trial = session.trial_move(ids, values["by"], copying, why, made)
			if copying:
				_moved = made
		elif values.has("lift_m"):
			trial = session.trial_lift(values["lift_m"])
		elif not cut.is_empty():
			trial = session.trial_cut(int(cut["id"]), values, why, true)
		else:
			trial = session.trial_mass(_drag["id"], values, why)
		_drag["trial"] = trial
		_drag["why"] = why
		_show_trial(trial)
	var was: Dictionary = _drag["from_box"]
	var shown := {"rect": was["rect"], "base": was["base"], "floors": was["floors"]}
	var trial: BlockPlan = _drag["trial"]
	if values.has("by"):
		# Where it really lands, once it has slid back to the building.
		shown["rect"] = Edits.bounds_of(trial, _moved) if trial != null else Rect2((was["rect"] as Rect2).position + (values["by"] as Vector2), (was["rect"] as Rect2).size)
	else:
		if values.has("w"):
			shown["rect"] = Rect2(values["x"], values["z"], values["w"], values["d"])
		if trial != null and not cut.is_empty():
			shown["rect"] = BlockMass.area(BlockSession.Cuts.box_of.callv(BlockSession.Cuts.find(trial, int(cut["id"]))))
		shown.merge(values, true)
	shown.merge({"ok": trial != null, "why": _drag["why"]})
	_aim_box = shown


func _clear_preview() -> void:
	if _preview_key.is_empty():
		return
	_preview_key = ""
	_guides = []
	_show_aside(null)
	_show_trial(null)


## Outlines of the hovered, selected and aimed-at parts, and the grab handles.
func _draw_overlays() -> void:
	_handles = []
	if session == null or _drag.get("mode", &"") == &"pan":
		return
	var plan := session.plan
	var editing: bool = not _aim_box.is_empty()
	if editing and _aim_box.has("platform"):
		var aimed: Dictionary = _aim_box["platform"]
		if aimed.is_empty() or ((aimed["edges"] as Array).is_empty() and aimed["type"] != Trellises.TYPE):
			_outline(_aim_box["rect"], 0, 0, BAD_LINE)
		else:
			_platform_outline(aimed, NEW_LINE if (_aim_box["why"] as Array).is_empty() else BAD_LINE)
	elif editing and _aim_box.has("detail"):
		for box in DetailView.boxes(_aim_box["detail"], _lawn(_model, _preview)) if _preview != null else ([] as Array[AABB]):
			_box_lines(box, NEW_LINE)
		if not _aim_box["ok"] and _aim_box.has("point"):
			_ghost_box(_aim_box["point"], Vector3.ONE * clampf(distance * 0.012, 0.12, 0.6), BAD_LINE).mesh = _dot
	elif editing and _aim_box.has("surface"):
		_draw_growth()
	elif editing:
		_outline(_aim_box["rect"], _aim_box["base"], _aim_box["floors"], NEW_LINE if _aim_box["ok"] else BAD_LINE)
	OpeningTool.draw(self)
	if session.tool != &"select" or _drag.get("mode", &"") == &"opening" or session.selected_opening != 0:
		return
	if session.scope == &"surface" and not session.surface.is_empty():
		var bay := plan.face_of(session.surface)
		if bay.y >= 0:
			_ghost_face(Vector3i(bay.x, bay.y, bay.z), bay.w, Color(SELECT_LINE, 0.3))
	var hovered := _mass_id(_hover)
	var pointed := _detail_at(_mouse, _hover) if _drag.is_empty() else {}
	var platform := _platform_at(_mouse, _hover) if _drag.is_empty() and pointed.is_empty() else 0
	if not pointed.is_empty():
		hovered = 0
		if not is_same(pointed["id"], session.selected_detail):
			for box in DetailView.boxes(plan.detail_site().find(pointed["id"]), _lawn(_model, plan)):
				_box_lines(box, HOVER_LINE)
	if platform != 0:
		hovered = 0
		if platform != session.selected_attachment:
			_platform_outline(plan.platform(platform), HOVER_LINE)
	if hovered != 0 and hovered != session.selected and _drag.is_empty():
		var other := plan.masses[plan.mass_index(hovered)]
		_outline(BlockMass.area(other), int(other["base"]), int(other["floors"]), HOVER_LINE)
	if editing:
		for line in _guides:
			_guide_line(line)
	if not DetailEdits.is_none(session.selected_detail):
		if not editing:
			for box in DetailView.boxes(plan.detail_site().find(session.selected_detail), _lawn(_model, plan)):
				_box_lines(box, SELECT_LINE)
		return
	if session.selected_climber != 0:
		var host := _host_of(session.selected_climber)
		if not host.is_empty():
			_surface_line(host, host["outline"], HOVER_LINE)
			_root_dot(plan, session.selected_climber, SELECT_LINE)
		return
	if session.selected_attachment != 0:
		if not editing:
			_platform_outline(plan.platform(session.selected_attachment), SELECT_LINE)
			_handles = PlatformHandles.of_shape(plan, plan.platform(session.selected_attachment))
			_draw_handles()
		return
	var mass := session.selected_mass()
	if mass.is_empty() or (editing and _drag.get("mode", &"") != &"draw"):
		return
	for id in session.selection():
		var part := plan.masses[plan.mass_index(id)]
		_outline(BlockMass.area(part), int(part["base"]), int(part["floors"]), SELECT_LINE if session.selected_cut == 0 else HOVER_LINE)
	var cut := session.cut_box()
	if not cut.is_empty():
		_outline(BlockMass.area(cut), int(cut["base"]), int(cut["floors"]), SELECT_LINE)
		_handles = Handles.of_cut(plan, cut)
	elif session.selection().size() == 1:
		_handles = Handles.of_part(session, mass, _facing())
	else:
		# Several parts have one thing in common: they can be moved.
		_handles = [Handles.of_part(session, mass, 0).filter(func(handle: Dictionary) -> bool: return handle["kind"] == &"move")[0]]
	_draw_handles()


func _draw_handles() -> void:
	_mark_hidden()
	for handle in _handles:
		var color: Color = HANDLE_COLORS.get(handle["kind"], SELECT_LINE)
		var wide := clampf(distance * 0.018, 0.3, 1.2) * (0.72 if handle["kind"] == &"corner" else 1.0)
		if handle["key"] == _hot_handle and _drag.is_empty():
			wide *= 1.35
		if handle["hidden"]:
			color.a = 0.28
		var dot := _ghost_box(handle["at"], Vector3.ONE * wide, color)
		if handle["kind"] != &"corner":
			dot.mesh = _dot
		var material := _ghost_material(color)
		material.no_depth_test = true
		material.render_priority = 2
		dot.material_override = material


## The camera, also before it is part of the scene.
func _eye() -> Vector3:
	return camera.global_position if camera.is_inside_tree() else camera.position


func _placed() -> Transform3D:
	return _content.global_transform if _content.is_inside_tree() else _content.transform


## The side of the building nearest the camera.
func _facing() -> int:
	var to_eye := _placed().affine_inverse().basis * (_eye() - target) if _district != null else _eye() - target
	var best := 0
	for dir in 4:
		if Vector2(to_eye.x, to_eye.z).dot(BlockPlan.DIRS[dir]) > Vector2(to_eye.x, to_eye.z).dot(BlockPlan.DIRS[best]):
			best = dir
	return best


## Which grab points stand behind the building, seen from here. Those of a cut-out lie
## inside its part, so they always count as in view.
func _mark_hidden() -> void:
	var boxes: Array[AABB] = []
	if session.selected_cut == 0:
		for mass in session.plan.masses:
			var low := session.plan.level_base(int(mass["base"]))
			var high := session.plan.level_base(int(mass["base"]) + int(mass["floors"]))
			boxes.append(AABB(Vector3(float(mass["x"]), low, float(mass["z"])), Vector3(float(mass["w"]), high - low, float(mass["d"]))))
	var eye := _eye()
	if _district != null:
		eye = _placed().affine_inverse() * eye
	for handle in _handles:
		handle["hidden"] = HandlePick.is_hidden(eye, handle["at"], boxes)


func _guide_line(line: PackedVector2Array) -> void:
	var middle := (line[0] + line[1]) * 0.5
	var span := (line[1] - line[0]).abs()
	var thick := clampf(distance * 0.002, 0.03, 0.12)
	_ghost_material(GUIDE_LINE).no_depth_test = true
	_ghost_box(Vector3(middle.x, 0.06, middle.y), Vector3(maxf(span.x, thick), thick, maxf(span.y, thick)), GUIDE_LINE)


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


## The handle under the pointer, or {}. A visible one goes before the face behind it.
func _handle_at(screen: Vector2, hit: Dictionary = {}) -> Dictionary:
	var stretch := _stretch()
	var seen: Array[Dictionary] = []
	var from: Array[Dictionary] = []
	for handle in _handles:
		var at := _world(handle["at"])
		if camera.is_position_behind(at):
			continue
		from.append(handle)
		seen.append({"key": handle["key"], "screen": camera.unproject_position(at) / stretch,
			"depth": camera.global_position.distance_to(at), "hidden": handle["hidden"]})
	if from.is_empty():
		return {}
	var under := hit if not hit.is_empty() else _pick_at(screen)
	var index := HandlePick.pick(screen, seen, under.get("kind", &"none") == &"block", _hot_handle)
	return from[index] if index >= 0 else {}


## Esc backs out one step: the shelf, the drag, the shape tool, the selection, then the
## screen.
func _escape() -> void:
	if session.templates_open:
		session.request_action(&"toggle_templates")
	elif has_held_gesture():
		cancel_gesture(&"escape")
	elif session.tool != &"select":
		session.request_action(&"set_tool", {"value": &"select"})
	elif session.selected != 0 or session.selected_attachment != 0 or session.selected_climber != 0 or not DetailEdits.is_none(session.selected_detail):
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
		_snap.update(_mouse * _stretch(), key.pressed)
		_update_hover()
	elif key.keycode == KEY_CTRL and _drag.get("mode", &"") == &"move" and not _drag.has("cut"):
		_drag["copy"] = key.pressed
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
				session.request_action(&"redo" if event.shift_pressed else &"undo")
			KEY_Y:
				session.request_action(&"redo")
			KEY_S:
				if not event.echo:
					session.request_action(&"save")
			KEY_D:
				if not event.echo:
					session.request_action(&"duplicate_mass")
			KEY_E:
				if not event.echo:
					session.request_action(&"export_model")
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
		KEY_C:
			session.request_action(&"set_tool", {"value": &"cut"})
		KEY_G:
			session.request_action(&"set_tool", {"value": &"garden"})
		KEY_E:
			session.request_action(&"set_tool", {"value": &"erase"})
		KEY_N:
			session.request_action(&"set_tool", {"value": &"window"})
		KEY_DELETE, KEY_BACKSPACE:
			session.request_action(&"remove_mass")
		KEY_R:
			var part := session.selected_mass()
			if session.tool == &"garden":
				session.request_action(&"rotate_decor")
			elif session.tool == &"detail":
				session.detail_turn = fposmod(session.detail_turn + 45.0, 360.0)
				_update_hover()
			elif not DetailEdits.is_none(session.selected_detail):
				session.request_action(&"rotate_detail")
			elif session.selected_attachment != 0 or session.selected_climber != 0:
				pass # R changes roofs; none is selected.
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
