class_name Main
extends Control
## World shell startup: build the boundary, install the optional lane roots, the
## BlurChain and the HUD, then place the camera. No lane edits Main.tscn; a lane shows
## up by adding its scene to the fixed list or one of the path constants below.
##
## Late-bound services do not exist yet; Wave 1 lane roots register their own in
## _ready(). The core autoloads are addressed by name and are never ServiceLocator
## entries.

const HUD_SCENE := "res://ui/HUDRoot.tscn"
const BLUR_CHAIN_SCENE := "res://ui/theme/blur_chain.tscn"

## Fixed contract §10 list. Order is presentation order, not dependency order.
const LANE_ROOTS := [
	"res://systems/terrain/TerrainRoot.tscn",
	"res://systems/roads/RoadRoot.tscn",
	"res://systems/zoning/ParcelRoot.tscn",
	"res://systems/building_editor/BuildingRoot.tscn",
	"res://systems/interaction/InteractionRoot.tscn",
	"res://systems/sim/AgentRoot.tscn",
	"res://systems/metrics/MetricsRoot.tscn",
	"res://systems/mobility/MobilityRoot.tscn",
	# Wave 5 lane roots (integrator addition, CR-040).
	"res://systems/scenarios/ScenarioRoot.tscn",
	"res://systems/economy/EconomyRoot.tscn",
	# Community Planner lane root (CP2.1 creates the scene; CR-063). Missing is normal.
	"res://systems/community/CommunityRoot.tscn",
]

## Drawn over the city to work with it; not in a photo (CR-105).
const MARKS := ["ZoneOverlayMesh", "CommunityOverlay", "GhostPreview", "PlanOverlay", "ShapeHandles", "DimensionLabels"]

const WORLD_BOUNDARY_HALF := 200.0
const BOUNDARY_HEIGHT := 6.0
const BOUNDARY_POST_SPACING := 25.0

@onready var world_viewport: SubViewport = %WorldViewport
@onready var world: Node3D = %World
@onready var hud: CanvasLayer = %HUD
@onready var blur_chain: Node = %BlurChain
@onready var boundary: MeshInstance3D = %Boundary
@onready var camera: RTSCamera3D = %RTSCamera3D

var _marks_hidden: Array = []
var _marks_off := false
var _view_clean := false


func _ready() -> void:
	# The window opens on the title screen. Tests and probes instantiate Main
	# directly (never as the startup scene, or headless), so they never see it.
	if _should_show_title():
		LaunchOptions.go_to_title(get_tree())
		return
	GridManager.configure_district(LaunchOptions.sandbox_settings if LaunchOptions.kind == LaunchOptions.Kind.SANDBOX else {})
	GridManager.district_changed.connect(_refresh_district)
	_refresh_district()
	_dress_world()
	var presentation := _presentation()
	if presentation != null:
		presentation.enter_host(self)
		presentation.look_changed.connect(_on_look_changed)
	_install_lane_roots()
	_install_blur_chain()
	_install_hud()
	EventBus.save_completed.connect(_close_build_of_another_district)
	if LaunchOptions.kind != LaunchOptions.Kind.SANDBOX:
		camera.set_view(Vector3.ZERO, 0.0, 60.0, 350.0)
	_apply_launch.call_deferred(LaunchOptions.take())


## True only for a windowed game that started straight into Main with no request
## from the title screen and no CLI flag asking for the district.
func _should_show_title() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if LaunchOptions.kind != LaunchOptions.Kind.NONE:
		return false
	if LaunchOptions.has_direct_flag():
		return false
	var tree := get_tree()
	return tree != null and tree.current_scene == self


## Sky with drifting clouds and a sun, and countryside past the fence.
func _dress_world() -> void:
	var world_environment := get_node_or_null("%WorldEnvironment") as WorldEnvironment
	if world_environment != null:
		WorldDressing.apply_sky(world_environment.environment)
		var presentation := _presentation()
		if presentation != null:
			presentation.add_stage(get_node_or_null("%Sun") as DirectionalLight3D, world_environment.environment)
			_share_haze()


func _presentation() -> PresentationService:
	return ServiceLocator.get_service(PresentationService.SERVICE_KEY) as PresentationService


## The land past the fence fades into the horizon, whose colour a light look changes.
func _share_haze() -> void:
	var presentation := _presentation()
	var ring := world.get_node_or_null(WorldDressing.RING_NAME) as MeshInstance3D
	var world_environment := get_node_or_null("%WorldEnvironment") as WorldEnvironment
	if presentation != null and ring != null and world_environment != null:
		presentation.add_haze(world_environment.environment, ring.material_override as ShaderMaterial)


# --- photo views (CR-105): this scene drives the district's camera --------------


func view_camera() -> Camera3D:
	return camera


func view_state() -> Dictionary:
	return {
		"focus": camera.get_focus(), "yaw": camera.get_yaw_degrees(),
		"pitch": camera.get_pitch_degrees(), "elevation": camera.get_elevation(),
	}


func show_view_state(state: Dictionary) -> void:
	var focus: Variant = state.get("focus")
	if focus is Vector3 and (focus as Vector3).is_finite():
		camera.set_view(focus, float(state.get("yaw", 0.0)), float(state.get("pitch", 60.0)), float(state.get("elevation", 350.0)))


func frame_view(selection: bool) -> void:
	if selection and SelectionService.has_selection():
		camera.frame(SelectionService.get_selected())
	else:
		camera.frame_working_area()


func view_focus() -> Vector3:
	var focus := camera.get_focus()
	return Vector3(focus.x, TerrainService.get_height_at(focus.x, focus.z), focus.z)


## The ground under a pixel of the window, or null over the sky.
func view_point_at(screen: Vector2) -> Variant:
	var host := world_viewport.get_parent() as Control
	var pixel := host.get_global_transform_with_canvas().affine_inverse() * screen
	pixel *= Vector2(world_viewport.size) / host.size.max(Vector2.ONE)
	var hit := TerrainService.raycast_ground(camera.project_ray_origin(pixel), camera.project_ray_normal(pixel), 4000.0)
	return hit.get("position") if bool(hit.get("hit", false)) else null


## A picture shows neither the fence line nor the marks of the tools.
func set_view_clean(clean: bool) -> void:
	_view_clean = clean
	_sync_marks()


func _on_look_changed(_look: StringName) -> void:
	_sync_marks()


## The marks are drawn without light, so in a previewed evening or night they would glow, and
## nothing can be built there: every look but the live one shows what its picture will show.
## Brings back only the marks that were there.
func _sync_marks() -> void:
	var presentation := _presentation()
	var off := _view_clean or (presentation != null and not presentation.is_live())
	if off == _marks_off:
		return
	_marks_off = off
	if not off:
		for mark: Variant in _marks_hidden:
			if is_instance_valid(mark):
				(mark as Node3D).visible = true
		_marks_hidden = []
		return
	var marks: Array[Node] = [boundary]
	for type: String in MARKS:
		marks.append_array(world.find_children("*", type, true, false))
	for mark in marks:
		if mark is Node3D and (mark as Node3D).visible:
			(mark as Node3D).visible = false
			_marks_hidden.append(mark)


func _refresh_district() -> void:
	_build_boundary()
	camera.far = 5000.0
	var old := world.get_node_or_null(WorldDressing.RING_NAME)
	if old != null:
		world.remove_child(old)
		old.queue_free()
	WorldDressing.build_outer_ground(world, GridManager.get_bounds().end.x, _outer_depth())
	_share_haze()
	# Deferred: the terrain mounts, or takes the new biome, after this runs.
	_match_outer_grass.call_deferred()
	if GridManager.lot_size != Vector2.ZERO:
		# Frame the first few lots. Keep the connection above the open dock.
		camera.set_view(Vector3(0, 0, GridManager.get_bounds().end.y - 54), 0, 60, 185)
	else:
		camera.set_view(Vector3.ZERO, 0, 60, 350)


## The sea needs a bed: there the countryside starts lower.
func _outer_depth() -> float:
	return -3.0 if GridManager.border == "water" else -0.06


func _match_outer_grass() -> void:
	# Tests carry out a launch on a Main that never entered the tree.
	if world == null:
		return
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	WorldDressing.build_bank(
		world.get_node_or_null(WorldDressing.RING_NAME) as MeshInstance3D,
		GridManager.get_bounds().end.x, _outer_depth(), TerrainService.get_height_at
	)
	if canvas != null:
		WorldDressing.match_grass(
			world.get_node_or_null(WorldDressing.RING_NAME) as MeshInstance3D, canvas.get_surface_material()
		)


## Carry out what the title screen asked for. A NONE request (tests, probes, CLI
## flags) leaves the district exactly as the lane roots built it.
func _apply_launch(request: Dictionary) -> void:
	var kind := int(request.get("kind", LaunchOptions.Kind.NONE))
	var scenarios: Object = ServiceLocator.get_service(&"scenarios")
	_enable_community_rule()
	match kind:
		LaunchOptions.Kind.SANDBOX:
			if scenarios != null:
				scenarios.call("start_sandbox", bool(LaunchOptions.sandbox_settings.get("free", true)), GridManager.biome == "highlands")
			if GridManager.border == "road":
				_ensure_edge_avenue(scenarios)
			GameState.set_mode(GameState.Mode.COMMUNITY)
			_open_sandbox_catalog(&"plan")
		LaunchOptions.Kind.SCENARIO:
			var id := StringName(str(request.get("scenario_id", "")))
			if scenarios != null and not bool(scenarios.call("start_scenario", id)):
				scenarios.call("start_sandbox", false, true)
				EventBus.notice_posted.emit({
					"text": "That scenario could not be loaded, so a sandbox opened instead.",
					"severity": 1,
				})
			_ensure_edge_avenue(scenarios)
		LaunchOptions.Kind.LOAD:
			var slot := StringName(str(request.get("slot", "")))
			var load_error: Error = OK
			if slot != &"":
				load_error = SaveService.load_slot(slot)
			else:
				load_error = SaveService.load_from()
			if load_error != OK:
				EventBus.notice_posted.emit({
					"text": "No saved game could be loaded. Try another save or start a new game.",
					"severity": 2,
				})
				if scenarios != null:
					scenarios.call("start_sandbox", false, true)
				_ensure_edge_avenue(scenarios)
		LaunchOptions.Kind.BUILDER:
			_open_builder_session()
	if kind == LaunchOptions.Kind.SANDBOX:
		var parcels := ServiceLocator.get_service(&"parcels")
		if parcels != null and parcels.has_method("seed_growth_library"):
			parcels.call("seed_growth_library")
	# The hills of a new or loaded district are only there now.
	_match_outer_grass()
	CommandStack.clear()
	SaveService.mark_clean()


## Open the starting catalog column after a sandbox launch. The drawer is owned by
## the HUD; Main asks it duck-typed and does nothing outside a live HUD (tests).
func _open_sandbox_catalog(tab_id: StringName) -> void:
	if hud == null:
		return
	var hud_root := hud.get_node_or_null("HUDRoot")
	if hud_root != null and hud_root.has_method("open_catalog_tab"):
		hud_root.call("open_catalog_tab", tab_id)


## All district entry points, including unlimited funds, share the same rule.
func _enable_community_rule() -> void:
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method("is_inside_communities"):
		parcels.set("enforce_communities", true)


func _ensure_edge_avenue(scenarios: Object) -> void:
	if scenarios != null and scenarios.has_method("ensure_edge_avenue"):
		scenarios.call("ensure_edge_avenue")


## The stand-alone builder: the Studio over an empty world, no district HUD and no
## modes. Closing the Studio goes back to the title screen.
func _open_builder_session() -> void:
	hud.visible = false
	var lane := _find_building_root()
	var builder: Control = lane.call("open_builder", null, &"", true) if lane != null else null
	if builder == null:
		EventBus.toast.emit(2, "The builder could not open.")
		LaunchOptions.go_to_title(get_tree())
		return
	builder.visibility_changed.connect(_on_builder_visibility_changed.bind(lane))


## A load replaced the district under an open Build screen. Its building ids now mean
## other buildings, so it closes; the draft goes to the district it was made in.
func _close_build_of_another_district(_ok: bool) -> void:
	var lane := _find_building_root() as BuildingRoot
	var builder := lane.get_builder() if lane != null else null
	if builder != null and builder.is_open() and not builder.session.standalone \
			and builder.session.draft_scope != GameState.district_uid:
		builder.close()


func _find_building_root() -> Node:
	for node in world.find_children("*", "BuildingRoot", true, false):
		if node.has_method("open_builder"):
			return node
	return null


## Back to the title once neither the builder nor its Fine-tune Studio is showing.
## Deferred: Fine-tune closes one and opens the other in the same frame.
func _on_builder_visibility_changed(lane: Node) -> void:
	_leave_if_builder_closed.call_deferred(lane)


func _leave_if_builder_closed(lane: Node) -> void:
	if lane == null or not is_instance_valid(lane):
		return
	for surface: Variant in [lane.call("get_builder"), lane.call("get_studio")]:
		if surface is Control and (surface as Control).visible:
			return
	LaunchOptions.go_to_title(get_tree())


## A 400 m wireframe fence: two ground lines, a top ring and posts every 25 m.
## Built once into one ImmediateMesh; it never changes at runtime.
func _build_boundary() -> void:
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.13, 0.47, 0.86, 1.0)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)

	var half := GridManager.get_bounds().end.x
	var corners: Array[Vector3] = [
		Vector3(-half, 0.05, -half),
		Vector3(half, 0.05, -half),
		Vector3(half, 0.05, half),
		Vector3(-half, 0.05, half),
	]
	for i in 4:
		_add_line(mesh, corners[i], corners[(i + 1) % 4])
		_add_line(mesh, corners[i], corners[i] + Vector3.UP * BOUNDARY_HEIGHT)
		_add_line(
			mesh,
			corners[i] + Vector3.UP * BOUNDARY_HEIGHT,
			corners[(i + 1) % 4] + Vector3.UP * BOUNDARY_HEIGHT
		)

	var steps := int((half * 2.0) / BOUNDARY_POST_SPACING)
	for i in range(1, steps):
		var t := -half + float(i) * BOUNDARY_POST_SPACING
		_add_line(mesh, Vector3(t, 0.05, -half), Vector3(t, BOUNDARY_HEIGHT, -half))
		_add_line(mesh, Vector3(t, 0.05, half), Vector3(t, BOUNDARY_HEIGHT, half))
		_add_line(mesh, Vector3(-half, 0.05, t), Vector3(-half, BOUNDARY_HEIGHT, t))
		_add_line(mesh, Vector3(half, 0.05, t), Vector3(half, BOUNDARY_HEIGHT, t))

	mesh.surface_end()
	boundary.mesh = mesh


func _add_line(mesh: ImmediateMesh, a: Vector3, b: Vector3) -> void:
	mesh.surface_add_vertex(a)
	mesh.surface_add_vertex(b)


## Wave 1 lanes attach themselves; a missing file is the normal state, not an error.
func _install_lane_roots() -> void:
	for path in LANE_ROOTS:
		install_lane_root(String(path))


## Public so a test (or a future patch) can prove the seam without editing the
## frozen list. False means missing or invalid scene, which is not an error.
func install_lane_root(path: String) -> bool:
	return _instantiate_optional(path, world) != null


## P0.3 adds ui/theme/blur_chain.tscn; it is handed the world viewport it blurs.
func _install_blur_chain() -> void:
	var instance := _instantiate_optional(BLUR_CHAIN_SCENE, blur_chain)
	if instance == null:
		return
	if instance.has_method("setup"):
		instance.call("setup", world_viewport)
	else:
		push_warning("Main: %s has no setup(viewport); BlurChain is inert." % BLUR_CHAIN_SCENE)


## P0.4 adds ui/HUDRoot.tscn; until then this is a no-op and Main.tscn stays untouched.
func _install_hud() -> void:
	var instance := _instantiate_optional(HUD_SCENE, hud)
	if instance != null:
		instance.name = "HUDRoot"


## Every optional subsystem uses this: missing file -> null, never a broken shell.
func _instantiate_optional(path: String, parent: Node) -> Node:
	if not ResourceLoader.exists(path):
		return null
	var packed := ResourceLoader.load(path) as PackedScene
	if packed == null:
		push_warning("Main: %s is not a PackedScene; skipped." % path)
		return null
	var instance := packed.instantiate()
	if instance == null:
		push_warning("Main: %s failed to instantiate; skipped." % path)
		return null
	parent.add_child(instance)
	return instance
