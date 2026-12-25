class_name RoadRoot
extends Node3D
## Lane R root. Main installs this scene when the file exists (contract §10); the
## prompt's RoadRoot.tscn is where the graph, the meshes, the preview and the tool
## meet. Mirrors ParcelRoot: register in _ready(), unregister in _exit_tree().
##
## Meshes are rebuilt on EventBus.road_network_changed, and on EventBus.terrain_edited when the
## edit touches a road (roads drape over the terrain, so a sculpt under one moves it). One
## MeshInstance3D per segment and per junction keeps the cross-section material (and
## therefore the shader's divider uniforms) per profile.

const Recipes := preload("res://assets/road_building/SurfaceRecipes.gd")
const RoadTraffic := preload("res://systems/roads/RoadTraffic.gd")
var _traffic := RoadTraffic.new()

const SHADER_PATH := "res://systems/roads/road_surface.gdshader"
## Landscape > Roads thumbnail action: `road_pick:<variant id>`.
const PICK_ACTION_PREFIX := "road_pick:"
const MARKINGS_SHADER_PATH := "res://systems/roads/road_markings.gdshader"
## Baked by scripts/bake_road_textures.gd from local-ComfyUI grain (assets/CREDITS.md).
const TEXTURE_DIR := "res://assets/generated/roads"
## Metres per texture repeat; must match the tile sizes in scripts/bake_road_textures.gd.
const ASPHALT_TILE_M := 4.0
const SIDEWALK_TILE_M := 3.0
const BRICK_TILE_M := 1.6
## Zebra crossing at every arm of a junction with three or more roads: the band runs from the
## apron edge this deep, in metres of arc. Solid lines are cut across all of it; the asphalt
## shader leaves its own `zebra_gap_m` of bare road before the first stripe.
const CROSSWALK_GAP_M := 0.0
const CROSSWALK_DEPTH_M := 3.6
## Segments stop this far short of the apron edge, overlapping the slab: an exact butt joint
## left a hairline of terrain showing between them in the windowed probe.
const APRON_OVERLAP_M := 0.1
## A trimmed segment shorter than this gets no crosswalk: the two would touch.
const CROSSWALK_MIN_REMAINING_M := 2.0 * (CROSSWALK_GAP_M + CROSSWALK_DEPTH_M) + 2.0
## A terrain edit this close to a road rebuilds the road meshes (widest profile + apron).
const TERRAIN_EDIT_MARGIN_M := 40.0
## EventBus.action_requested id for removal (skills/11 §9 `&"demolish"`).
const DEMOLISH_ACTION := &"demolish"
const DEMO_FLAG := "--demo-roads"
const FALLBACK_MAX_DISTANCE := 2000.0

@onready var network: RoadNetwork = %RoadNetwork
@onready var meshes: Node3D = %RoadMeshes
@onready var preview: RoadPreview = %RoadPreview
@onready var road_tool: RoadTool = %RoadTool

var library: RoadProfileLibrary = null
## CP2.3: lane P's planner reaches the batch builder through ServiceLocator `&"road_batch"`.
var road_batch: RoadBatchPlanner = null
## BM5.1: the paths as sampled ribbons, ServiceLocator `&"path_surfaces"`.
var ribbons := PathRibbons.new()

var _shader: Shader = null
var _asphalt_cache: Dictionary = {}
var _sidewalk_material: StandardMaterial3D = null
var _junction_material: Material = null
var _upgrade_material: StandardMaterial3D = null
var _bridge_material: StandardMaterial3D
var _planks: ShaderMaterial
var _walkway_material: StandardMaterial3D = null
var _bike_material: StandardMaterial3D = null
var _textures: Dictionary = {}
var _rebuilding := false
var _rebuild_queued := false
## Curb overlays reuse RoadService's accepted builder. The dirty set coalesces
## `curb_plans_changed` and `curb_mesh_dirty` into one segment rebuild per frame.
var _segment_instances: Dictionary = {}
var _curb_signatures: Dictionary = {}
var _curb_dirty: Dictionary = {}
var _curb_rebuild_queued := false
var _aprons: Dictionary = {}
var _raises: Dictionary = {}
## All the asphalt of the last full rebuild; sidewalks and paint are cut against it.
var _mask: RoadMaskStore = null
## BM5.1: rebuilds only what an edit changed, and the meshes of the surfaced paths.
var _refresh := RoadRefresh.new(self)
var _paths: PathMeshes = null
var _edited: Array[Rect2] = []
var path_tool: PathTool = null


func _ready() -> void:
	_traffic.name = "RoadTraffic"
	add_child(_traffic)
	library = RoadProfileLibrary.new()
	road_tool.setup(network, preview, library)
	RoadService.set_network(network)
	road_batch = RoadBatchPlanner.new(network, library)
	ServiceLocator.register(RoadBatchPlanner.SERVICE_KEY, road_batch)
	if not RoadService.curb_plans_changed.is_connected(_on_curb_plans_changed):
		RoadService.curb_plans_changed.connect(_on_curb_plans_changed)
	if not RoadService.curb_mesh_dirty.is_connected(_on_curb_mesh_dirty):
		RoadService.curb_mesh_dirty.connect(_on_curb_mesh_dirty)
	if not EventBus.road_network_changed.is_connected(_on_network_changed):
		EventBus.road_network_changed.connect(_on_network_changed)
	if not EventBus.terrain_edited.is_connected(_on_terrain_edited):
		EventBus.terrain_edited.connect(_on_terrain_edited)
	if not EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.connect(_on_action_requested)
	_rebuild()
	ribbons.setup(network)
	ServiceLocator.register(PathRibbons.SERVICE_KEY, ribbons)
	_paths = PathMeshes.new()
	_paths.name = "Paths"
	add_child(_paths)
	_paths.setup(ribbons)
	var path_preview := PathPreview.new()
	path_preview.name = "PathPreview"
	add_child(path_preview)
	path_tool = PathTool.new()
	path_tool.name = "PathTool"
	add_child(path_tool)
	path_tool.setup(network, path_preview)
	_maybe_build_demo()
	# Nothing opens a tool bar until P2.1's interaction lane lands. A demo run makes the road tool
	# live so the windowed acceptance can be performed; a normal run leaves TerrainRoot's brush as
	# the default and waits for the toolbar (same fallback shape as TerrainRoot._ready).
	if OS.get_cmdline_user_args().has(DEMO_FLAG) and ServiceLocator.get_service(&"interaction") == null:
		ToolService.activate_tool(road_tool)


func _exit_tree() -> void:
	if EventBus.road_network_changed.is_connected(_on_network_changed):
		EventBus.road_network_changed.disconnect(_on_network_changed)
	if RoadService.curb_plans_changed.is_connected(_on_curb_plans_changed):
		RoadService.curb_plans_changed.disconnect(_on_curb_plans_changed)
	if RoadService.curb_mesh_dirty.is_connected(_on_curb_mesh_dirty):
		RoadService.curb_mesh_dirty.disconnect(_on_curb_mesh_dirty)
	if EventBus.terrain_edited.is_connected(_on_terrain_edited):
		EventBus.terrain_edited.disconnect(_on_terrain_edited)
	if EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.disconnect(_on_action_requested)
	if ToolService.get_active_tool() in [road_tool, path_tool]:
		ToolService.deactivate()
	ServiceLocator.unregister(PathRibbons.SERVICE_KEY, ribbons)
	ribbons.close()
	ServiceLocator.unregister(RoadBatchPlanner.SERVICE_KEY, road_batch)
	road_batch = null
	if RoadService.get_network() == network:
		RoadService.set_network(null)


## Fallback input, replaced by P2.1's interaction lane. It only acts when this lane's tool is the
## active one and no interaction service owns the pointer.
func _unhandled_input(event: InputEvent) -> void:
	if ServiceLocator.get_service(&"interaction") != null:
		return
	if not GameState.is_authoring_mode(GameState.mode):
		return
	if ToolService.get_active_tool() != road_tool:
		return
	if event.is_action_pressed("ui_cancel"):
		if road_tool.is_armed():
			ToolService.cancel()
			_viewport_consume()
		return
	if event is InputEventKey and road_tool.handle_key(event as InputEventKey):
		_viewport_consume()
		return
	var position := Vector2.ZERO
	if event is InputEventMouseButton:
		position = (event as InputEventMouseButton).position
	elif event is InputEventMouseMotion:
		position = (event as InputEventMouseMotion).position
	else:
		return
	if road_tool.handle_pointer(event, _ground_hit(position)):
		_viewport_consume()


func _ground_hit(screen_position: Vector2) -> Dictionary:
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d() if viewport != null else null
	if camera == null:
		return {"hit": false, "position": Vector3.ZERO, "normal": Vector3.UP}
	return TerrainService.raycast_ground(
		camera.project_ray_origin(screen_position),
		camera.project_ray_normal(screen_position),
		FALLBACK_MAX_DISTANCE
	)


func _viewport_consume() -> void:
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()


func _on_network_changed() -> void:
	if _rebuilding:
		return
	_rebuilding = true
	_refresh.run()
	_rebuilding = false
	ribbons.refresh()


## A sculpt stroke emits once per frame; rebuild at most once per frame, and only when the
## edited rectangle (grown by the widest road plus its apron) touches a road.
func _on_terrain_edited(rect: Rect2) -> void:
	ribbons.ground_changed(rect)
	_paths.look_again(rect)
	if network == null or network.is_empty():
		return
	var grown := rect.grow(TERRAIN_EDIT_MARGIN_M)
	if network.query_edges_in_rect(grown).is_empty():
		return
	_edited.append(rect)
	if _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild_deferred.call_deferred()


## The Bulldoze tool (and any inspector) asks for demolition through the bus; a road segment is
## this lane's to remove.
func _on_action_requested(action_id: StringName, target: Object) -> void:
	if path_tool.handle_action(action_id):
		return
	if action_id in [&"road_entry", &"path_entry", &"road_bridge", &"path_bridge"]:
		var path := String(action_id).begins_with("path")
		var entry := String(action_id).ends_with("entry")
		road_tool.cancel()
		var current := road_tool.draft
		if entry or current == null or current.is_path() != path:
			road_tool.use_profile(library.get_profile(&"walkway" if path else &"street"))
		road_tool.set_option(&"mode", RoadTool.ENTRY if entry else RoadTool.BRIDGE)
		ToolService.activate_tool(road_tool)
		EventBus.tool_options_changed.emit()
		EventBus.notice_posted.emit({"text": "Click within 24 m of a dry edge." if entry else "Choose a crossing and style in Options, then drag between dry banks."})
		return
	if action_id in [&"road_replace", &"road_move"]:
		road_tool.set_option(&"mode", RoadTool.REPLACE if action_id == &"road_replace" else RoadTool.MOVE_END)
		if ToolService.get_active_tool() != road_tool:
			ToolService.activate_tool(road_tool)
		EventBus.tool_options_changed.emit()
		return
	var text := String(action_id)
	if text.begins_with(PICK_ACTION_PREFIX):
		pick_variant(StringName(text.trim_prefix(PICK_ACTION_PREFIX)))
		return
	if action_id != DEMOLISH_ACTION or not (target is RoadSegment):
		return
	var segment := target as RoadSegment
	if network.get_segment(segment.id) != segment:
		return
	# Refused here rather than inside a commit: one refused member would roll back a
	# whole bulldoze gesture.
	var blocked := RoadClearance.removal_problem(network, segment)
	if not blocked.is_empty():
		EventBus.notice_posted.emit({"text": blocked, "severity": 1})
		return
	CommandStack.commit(LinkedEdit.wrap(RemoveRoadCommand.new(network, segment.id)))


## Landscape > Roads: a thumbnail names a cross-section; it becomes the draft and the
## road tool arms, ready for the drag that lays the segment.
func pick_variant(variant_id: StringName) -> bool:
	var profile := RoadProfileLibrary.picker_profile(variant_id)
	if profile == null or road_tool == null:
		return false
	if road_tool.mode >= RoadTool.MOVE_END:
		road_tool.set_option(&"mode", 0)
	road_tool.use_profile(profile)
	if ToolService.get_active_tool() != road_tool:
		ToolService.activate_tool(road_tool)
	return true


func get_picked_variant_id() -> StringName:
	return road_tool.draft.profile_id if road_tool != null and road_tool.draft != null else &""


func _rebuild_deferred() -> void:
	_rebuild_queued = false
	var areas := _edited.duplicate()
	_edited.clear()
	if not _rebuilding:
		_rebuilding = true
		_refresh.run(areas)
		_rebuilding = false
	_queue_curb_rebuild()


## The terrain sampler roads drape over; invalid while no terrain canvas is registered, so the
## headless tests and the flat stub keep the straight node-to-node line.
static func ground_sampler() -> Callable:
	if not TerrainService.is_ready():
		return Callable()
	return TerrainService.get_height_at


func _rebuild() -> void:
	_rebuilding = true
	_curb_dirty.clear()
	_curb_rebuild_queued = false
	_segment_instances.clear()
	_curb_signatures.clear()
	for child in meshes.get_children():
		child.free()
	_aprons = {}
	_raises = {}
	_mask = RoadMaskStore.new()
	_refresh.clear()
	_refresh.run()
	_rebuilding = false


## How far a segment is cut back at its `node_id` end: the apron reach of a built junction
## slab there, or 0. Paths are never cut: they carry their own ribbon and the slab has no
## width for them (see RoadIntersectionBuilder.curb_half).
static func trim_at(segment: RoadSegment, node_id: StringName, aprons: Dictionary) -> float:
	if segment == null or segment.profile == null or segment.profile.is_path():
		return 0.0
	return maxf(float(aprons.get(node_id, 0.0)) - APRON_OVERLAP_M, 0.0)


func _build_segment(
	segment: RoadSegment, aprons: Dictionary = {}, raises: Dictionary = {}, ground: Callable = Callable()
) -> void:
	var trim_start := trim_at(segment, segment.start_node_id, aprons)
	var trim_end := trim_at(segment, segment.end_node_id, aprons)
	var raise_start := float(raises.get(segment.start_node_id, 0.0))
	var raise_end := float(raises.get(segment.end_node_id, 0.0))
	# BC5.2 render seam: the accepted service builder adds every active curb cut and
	# apron. With no plan it is byte-identical to RoadMeshBuilder.build().
	var mesh := _segment_mesh(segment, trim_start, trim_end, ground, raise_start, raise_end)
	if _mask != null and segment.profile != null and not segment.profile.is_path():
		mesh = _mask.clip_mesh(mesh,
			[RoadMeshBuilder.SURFACE_SIDEWALK, RoadMeshBuilder.SURFACE_MARKINGS, RoadMeshBuilder.SURFACE_ASPHALT], [segment.id])
	if mesh.get_surface_count() == 0:
		return
	var instance := MeshInstance3D.new()
	instance.name = String(segment.id)
	instance.mesh = mesh
	for index in mesh.get_surface_count():
		var surface_name := mesh.surface_get_name(index)
		var material := _material_for(surface_name, segment.profile, segment.lane_edits)
		if segment.lane_markings == 0 and surface_name in [RoadMeshBuilder.SURFACE_ASPHALT, RoadMeshBuilder.SURFACE_MARKINGS]:
			material = _ensure_junction()
		if segment.is_bridge and surface_name == RoadMeshBuilder.SURFACE_SIDEWALK and BridgeStructure.is_wood(segment.bridge_style):
			if _planks == null:
				_planks = ShaderMaterial.new()
				_planks.shader = preload("res://systems/roads/bridge_planks.gdshader")
			material = _planks
		instance.set_surface_override_material(index, material)
	meshes.add_child(instance)
	var bands := crosswalk_bands(segment, trim_start, trim_end, _street_arms(segment.start_node_id), _street_arms(segment.end_node_id))
	instance.set_instance_shader_parameter(&"cross_start_from_m", bands[0])
	instance.set_instance_shader_parameter(&"cross_start_to_m", bands[1])
	instance.set_instance_shader_parameter(&"cross_end_from_m", bands[2])
	instance.set_instance_shader_parameter(&"cross_end_to_m", bands[3])
	_segment_instances[segment.id] = instance


## The one render seam BC5.2 needs. RoadService owns the cut plans and the accepted
## CR-057 surface builder; this keeps materials and junction trimming in RoadRoot.
func _segment_mesh(
	segment: RoadSegment,
	trim_start: float,
	trim_end: float,
	ground: Callable,
	raise_start: float,
	raise_end: float
) -> ArrayMesh:
	if RoadService.get_network() == network:
		return RoadService.build_segment_mesh(
			segment.id, trim_start, trim_end, ground, raise_start, raise_end
		)
	return RoadMeshBuilder.build_street(network, segment, [], trim_start, trim_end, ground, raise_start, raise_end)


## One plan or one segment can emit both signals; compare signatures once and let
## the deferred flush replace only the segment instances that really changed.
func _on_curb_plans_changed() -> void:
	if _rebuilding:
		return
	var now := _curb_signatures_now()
	for raw_id in _segment_instances.keys():
		var segment_id := StringName(str(raw_id))
		if str(now.get(segment_id, "")) != str(_curb_signatures.get(segment_id, "")):
			_curb_dirty[segment_id] = true
	_queue_curb_rebuild()


func _on_curb_mesh_dirty(segment_id: StringName) -> void:
	if _rebuilding or not _segment_instances.has(segment_id):
		return
	_curb_dirty[segment_id] = true
	_queue_curb_rebuild()


func _queue_curb_rebuild() -> void:
	if _curb_dirty.is_empty() or _curb_rebuild_queued:
		return
	_curb_rebuild_queued = true
	_flush_curb_rebuild.call_deferred()


## Rebuild only the segment instances whose cut set changed. The junction trims
## and raises belong to the last full rebuild; a curb edit never changes topology.
func _flush_curb_rebuild() -> void:
	_curb_rebuild_queued = false
	if _rebuilding or _curb_dirty.is_empty():
		_curb_dirty.clear()
		return
	if _rebuild_queued:
		return # the ground first; it asks for this pass again
	var pending: Array = _curb_dirty.keys()
	_curb_dirty.clear()
	var ground := ground_sampler()
	for raw_id in pending:
		var segment_id := StringName(str(raw_id))
		var instance: Variant = _segment_instances.get(segment_id)
		if instance is MeshInstance3D and is_instance_valid(instance):
			(instance as MeshInstance3D).free()
		_segment_instances.erase(segment_id)
		var segment := network.get_segment(segment_id)
		if segment != null:
			_build_segment(segment, _aprons, _raises, ground)
	_curb_signatures = _curb_signatures_now()
	_traffic.junction_raises = _raises
	_traffic.rebuild(network, _aprons)


## Plan ids and cut intervals are enough: a restored or removed plan changes one
## of them, while a terrain edit leaves every plan untouched.
func _curb_signatures_now() -> Dictionary:
	var parts_by_segment: Dictionary = {}
	for plan in RoadService.get_curb_plans():
		var segment_id := StringName(str(plan.get("segment_id", "")))
		if segment_id.is_empty():
			continue
		var parts: PackedStringArray = parts_by_segment.get(segment_id, PackedStringArray())
		parts.append("%s:%d:%.3f:%.3f" % [
			str(plan.get("id", "")),
			int(plan.get("side", 0)),
			float(plan.get("cut_start_m", 0.0)),
			float(plan.get("cut_end_m", 0.0)),
		])
		parts_by_segment[segment_id] = parts
	var out: Dictionary = {}
	for raw_id in parts_by_segment.keys():
		out[raw_id] = "|".join(parts_by_segment[raw_id])
	return out


## [start_from, start_to, end_from, end_to] in UV2.y metres (uv_origin_m + arc), -1 = none.
## A crossing is painted only at an end that was trimmed for a junction of three or more roads.
static func crosswalk_bands(
	segment: RoadSegment, trim_start: float, trim_end: float, arms_at_start: int, arms_at_end: int
) -> PackedFloat32Array:
	var out := PackedFloat32Array([-1.0, -1.0, -1.0, -1.0])
	if segment == null or segment.profile == null or segment.profile.is_path():
		return out
	var length := segment.get_length()
	if length - trim_start - trim_end < CROSSWALK_MIN_REMAINING_M:
		return out
	var origin := segment.uv_origin_m
	if trim_start > 0.0 and arms_at_start >= 3:
		out[0] = origin + trim_start + CROSSWALK_GAP_M
		out[1] = out[0] + CROSSWALK_DEPTH_M
	if trim_end > 0.0 and arms_at_end >= 3:
		out[3] = origin + length - trim_end - CROSSWALK_GAP_M
		out[2] = out[3] - CROSSWALK_DEPTH_M
	return out


func _street_arms(node_id: StringName) -> int:
	var node := network.get_road_node(node_id)
	if node == null:
		return 0
	var count := 0
	for raw_id in node.segment_ids:
		var segment := network.get_segment(raw_id)
		if segment != null and segment.profile != null and not segment.profile.is_path():
			count += 1
	return count


## Builds the slab when the node needs one. Returns {"reach", "raise"}: its apron reach (0 when
## none was built, or the disc fallback) and how far it was lifted above the node to clear the
## ground (0 when not lifted); a built slab also reports its "instance" and "pavement".
func _build_junction(node: RoadNode, ground: Callable = Callable()) -> Dictionary:
	var none := {"reach": 0.0, "raise": 0.0}
	var incident := StreetZones.arms(network, node)
	if incident.is_empty():
		return none
	if incident.size() == 1:
		var direction := approach_direction(incident[0], node.position)
		if direction != Vector3.ZERO:
			_build_continuation(incident[0], node.position, ground)
			return none
	if not RoadIntersectionBuilder.needs_slab(node, incident):
		return none
	var result := RoadIntersectionBuilder.build(node, incident, ground)
	if not bool(result.get("ok", false)):
		push_warning("RoadRoot: %s — %s" % [String(node.id), String(result.get("reason", ""))])
		return none
	var mesh: ArrayMesh = result.get("mesh")
	if mesh == null or mesh.get_surface_count() == 0:
		return none
	var raise := maxf(float(result.get("surface_y", node.position.y)) - node.position.y, 0.0)
	var instance := MeshInstance3D.new()
	instance.name = "junction_%s" % String(node.id)
	instance.mesh = mesh
	_apply_junction_materials(instance)
	meshes.add_child(instance)
	var reach := 0.0
	# A disc fallback does not reach along the arms: keep the segments whole.
	if not bool(result.get("fallback", false)):
		reach = RoadIntersectionBuilder.apron_reach(node, incident)
	return {"reach": reach, "raise": raise, "instance": instance, "pavement": result["pavement"]}


func _apply_junction_materials(instance: MeshInstance3D) -> void:
	for index in instance.mesh.get_surface_count():
		match instance.mesh.surface_get_name(index):
			RoadIntersectionBuilder.SURFACE_SIDEWALK:
				instance.set_surface_override_material(index, _ensure_sidewalk())
			RoadIntersectionBuilder.SURFACE_UPGRADE:
				instance.set_surface_override_material(index, _ensure_upgrade())
			_:
				instance.set_surface_override_material(index, _ensure_junction())


## Straight exits terminate perpendicular to the border. The starting avenue
## keeps its existing slightly inset ends and its through traffic.
static func approach_direction(segment: RoadSegment, point: Vector3) -> Vector3:
	if RoadTraffic.extends_at(segment, point):
		var axis := RoadTraffic.edge_axis(segment)
		return axis * signf(point.dot(axis))
	if segment.is_bridge or segment.is_curve:
		return Vector3.ZERO
	var half := GridManager.get_bounds().end.x
	var delta := segment.get_end_position() - segment.get_start_position()
	if is_equal_approx(absf(point.x), half) and absf(delta.z) < 0.01:
		return Vector3.RIGHT * signf(point.x)
	if is_equal_approx(absf(point.z), half) and absf(delta.x) < 0.01:
		if point.z > 0.0 and GridManager.border == "water":
			return Vector3.ZERO
		return Vector3.BACK * signf(point.z)
	return Vector3.ZERO


## No selectable segments or simulation nodes outside the playable district.
func _build_continuation(segment: RoadSegment, point: Vector3, ground: Callable) -> void:
	var direction := approach_direction(segment, point)
	var outside := RoadSegment.new()
	outside.profile = segment.profile
	var positions := PackedVector3Array([point])
	if ground.is_valid():
		RoadMeshBuilder.drape(positions, PackedVector3Array([direction.cross(Vector3.UP)]), segment.get_total_width(), ground)
	point = positions[0]
	var far := point + direction * (RoadTraffic.HORIZON - absf(direction.dot(point)))
	far.y = maxf(0.03, point.y)
	outside.control_points = PackedVector3Array([point, far])
	if not RoadTraffic.extends_at(segment, point):
		far.y = -2.91 if GridManager.border == "water" else 0.03
		var approach := point + direction * maxf(50.0, absf(point.y - far.y) * 8.0)
		approach.y = far.y
		outside.control_points = PackedVector3Array([point, approach, far])
	var mesh := RoadMeshBuilder.build(outside)
	var instance := MeshInstance3D.new()
	instance.name = "Approach_%s" % segment.id
	instance.mesh = mesh
	for index in mesh.get_surface_count():
		instance.set_surface_override_material(index, _material_for(mesh.surface_get_name(index), segment.profile))
	meshes.add_child(instance)


func _material_for(surface_name: String, profile: RoadProfile, lane_edits: Array = []) -> Material:
	if surface_name == RoadMeshBuilder.SURFACE_BRIDGE:
		if _bridge_material == null:
			_bridge_material = StandardMaterial3D.new()
			_bridge_material.vertex_color_use_as_albedo = true
			_bridge_material.vertex_color_is_srgb = true
			_bridge_material.roughness = 0.6
		return _bridge_material
	if surface_name == RoadMeshBuilder.SURFACE_SIDEWALK:
		if profile != null and profile.kind == RoadProfile.Kind.WALKWAY:
			return _ensure_walkway()
		if profile != null and profile.kind == RoadProfile.Kind.BIKE:
			return _ensure_bike()
		return _ensure_sidewalk()
	if lane_edits.is_empty():
		return _asphalt_material(profile)
	var lane_metrics := RoadMeshBuilder.lane_metrics(profile, lane_edits)
	if not bool(lane_metrics.get("draws", false)):
		return _asphalt_material(profile)
	var lane_key := "lane|%.4f|%.4f" % [float(lane_metrics["widen_r"]), float(lane_metrics["widen_l"])]
	return _asphalt_material(profile, lane_key, float(lane_metrics["wide_total"]))


func _asphalt_material(profile: RoadProfile, lane_key: String = "", wide_total: float = 0.0) -> Material:
	if _shader == null:
		if ResourceLoader.exists(SHADER_PATH):
			_shader = load(SHADER_PATH) as Shader
		if _shader == null:
			return _ensure_junction()
	var key := profile.signature() + "|" + str(profile.lane_back)
	if not lane_key.is_empty():
		key += "|" + lane_key
	if _asphalt_cache.has(key):
		return _asphalt_cache[key]
	var material := _new_asphalt_shader()
	var laned := not lane_key.is_empty()
	material.set_shader_parameter("road_width", wide_total if laned else profile.get_total_width())
	var asphalt := profile.get_asphalt_span()
	if profile.kind == RoadProfile.Kind.STREET and asphalt.size() == 2:
		var left := asphalt[0] + RoadProfile.parking_span(profile.parking_l)
		var right := asphalt[1] - RoadProfile.parking_span(profile.parking_r)
		material.set_shader_parameter("travel_edges", Vector2(left, right))
		material.set_shader_parameter("asphalt_edges", Vector2(asphalt[0], asphalt[1]))
		material.set_shader_parameter("lane_width_m", profile.lane_width)
		material.set_shader_parameter("back_lanes", profile.lane_back)
	material.set_shader_parameter("bay_length_m", RoadMeshBuilder.BAY_LENGTH_M)
	material.set_shader_parameter("bay_mark_m", RoadMeshBuilder.BAY_MARK_M)
	var solid := PackedVector2Array()
	for band in profile.get_marking_bands().slice(0, 6):
		solid.append(Vector2(band["a"], band["b"]))
	material.set_shader_parameter("solid_count", solid.size())
	solid.resize(6)
	material.set_shader_parameter("solid_m", solid)
	if laned:
		material.set_shader_parameter("lane_edits", 1)
		material.set_shader_parameter("zebra_width", profile.get_total_width())
		if asphalt.size() == 2 and asphalt[1] - asphalt[0] >= 1.0:
			material.set_shader_parameter("edge_solid_left", 0)
			material.set_shader_parameter("edge_solid_right", 1)
	var dividers := profile.get_divider_offsets()
	var packed := PackedFloat32Array()
	packed.resize(8)
	packed.fill(-1.0)
	for i in mini(dividers.size(), 8):
		packed[i] = dividers[i]
	material.set_shader_parameter("divider_m", packed)
	material.set_shader_parameter("divider_count", mini(dividers.size(), 8))
	_asphalt_cache[key] = material
	return material


func _new_asphalt_shader() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = _shader
	material.set_shader_parameter("asphalt_tile_m", ASPHALT_TILE_M)
	var albedo := _texture("asphalt_albedo.png")
	var normal := _texture("asphalt_normal.png")
	if albedo != null:
		material.set_shader_parameter("asphalt_albedo", albedo)
	else:
		# No baked texture: the shader samples white, so tint back to the flat greybox tone.
		material.set_shader_parameter("asphalt_color", Color(0.105, 0.110, 0.118))
	if normal != null:
		material.set_shader_parameter("asphalt_normal", normal)
	else:
		material.set_shader_parameter("normal_depth", 0.0)
	return material


func _texture(file_name: String) -> Texture2D:
	if _textures.has(file_name):
		return _textures[file_name]
	var path := TEXTURE_DIR.path_join(file_name)
	var texture: Texture2D = null
	if ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	_textures[file_name] = texture
	return texture


## World-triplanar so slabs, bricks and curbs line up across segments and junction rings.
func _paved(albedo_file: String, normal_file: String, tile_m: float, fallback: Color, tint: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.roughness = 0.95
	var albedo := _texture(albedo_file)
	if albedo == null:
		material.albedo_color = fallback
		return material
	material.albedo_texture = albedo
	material.albedo_color = tint
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE / tile_m
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var normal := _texture(normal_file)
	if normal != null:
		material.normal_enabled = true
		material.normal_texture = normal
		material.normal_scale = 0.8
	return material


func _ensure_sidewalk() -> StandardMaterial3D:
	if _sidewalk_material == null:
		_sidewalk_material = _paved(
			"sidewalk_albedo.png", "sidewalk_normal.png", SIDEWALK_TILE_M,
			Color(0.62, 0.60, 0.57), Color(0.92, 0.91, 0.89)
		)
	return _sidewalk_material


func _ensure_walkway() -> StandardMaterial3D:
	if _walkway_material == null:
		_walkway_material = _paved(
			"path_brick_albedo.png", "path_brick_normal.png", BRICK_TILE_M,
			Color(0.55, 0.36, 0.30), Color(0.80, 0.76, 0.75)
		)
	return _walkway_material


## Bike paths are red asphalt: the asphalt grain under a brick-red tint.
func _ensure_bike() -> StandardMaterial3D:
	if _bike_material == null:
		_bike_material = _paved(
			"asphalt_albedo.png", "asphalt_normal.png", ASPHALT_TILE_M,
			Color(0.50, 0.22, 0.19), Color(1.0, 0.50, 0.44)
		)
	return _bike_material


## Junction slabs use the segment shader with no dividers, so the asphalt is texel-identical
## where an arm meets its apron. Without the shader they fall back to the flat greybox tone.
func _ensure_junction() -> Material:
	if _junction_material == null:
		if _shader == null and ResourceLoader.exists(SHADER_PATH):
			_shader = load(SHADER_PATH) as Shader
		if _shader != null:
			_junction_material = _new_asphalt_shader()
		else:
			var flat := StandardMaterial3D.new()
			flat.albedo_color = Color(0.105, 0.110, 0.118)
			flat.roughness = 0.93
			_junction_material = flat
	return _junction_material


## CR-212: junction upgrade paint and signal heads use vertex colours.
func _ensure_upgrade() -> StandardMaterial3D:
	if _upgrade_material == null:
		_upgrade_material = StandardMaterial3D.new()
		_upgrade_material.vertex_color_use_as_albedo = true
		_upgrade_material.vertex_color_is_srgb = true
		_upgrade_material.roughness = 0.7
		_upgrade_material.metallic_specular = 0.2
	return _upgrade_material


## Windowed smoke layout: a 90° corner and a 135° fork plus a path ribbon, because
## the interaction controller (P2.1) does not exist yet. Only with --demo-roads.
func _maybe_build_demo() -> void:
	if not OS.get_cmdline_user_args().has(DEMO_FLAG):
		return
	var street: RoadProfile = null
	if library != null:
		street = library.get_profile(&"street")
	if street == null:
		return
	var west := network.add_node(Vector3(-60, 0, 0))
	var corner := network.add_node(Vector3(0, 0, 0))
	var north := network.add_node(Vector3(0, 0, 60))
	var fork := network.add_node(Vector3(45, 0, -45))
	network.add_segment(west.id, corner.id, street)
	network.add_segment(corner.id, north.id, street)
	network.add_segment(corner.id, fork.id, street)
	var path := library.get_profile(&"walkway")
	if path != null:
		# Parallel to the west arm, clear of its sidewalk: the demo must not draw one road through
		# another without a junction.
		var path_start := network.add_node(Vector3(-55, 0, 14))
		var path_end := network.add_node(Vector3(-15, 0, 14))
		network.add_segment(path_start.id, path_end.id, path)
	_report_sliver_refusal(street)
	print("[roads demo] %d segments, %d nodes, %d meshes" % [
		network.get_segment_count(), network.get_node_count(), meshes.get_child_count()
	])


## The 30° case from the prompt pack, printed so the windowed log carries proof: this is the
## same `plan_placement()` the tool calls, and it must refuse a 30° join at the corner.
func _report_sliver_refusal(profile: RoadProfile) -> void:
	var angle := deg_to_rad(60.0)  # 30° off the northbound arm, i.e. a sliver
	var end := Vector3(cos(angle) * 30.0, 0.0, sin(angle) * 30.0)
	# Snap like the tool does: the planner takes node ids, it does not hover-test positions.
	var snapped := network.find_node_within(Vector2.ZERO, RoadNetwork.SNAP_RADIUS_M)
	var start_id: StringName = snapped.id if snapped != null else &""
	var plan := network.plan_placement(start_id, Vector3.ZERO, end, profile)
	print("[roads demo] 30 deg sliver: ok=%s reason=%s" % [plan.get("ok"), plan.get("reason")])


