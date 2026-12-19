class_name UtilityRoot
extends Node3D
## Lane U root. Main installs this scene when the file exists (contract §10, CR-026);
## the service registers itself as ServiceLocator &"utilities" from its own _ready(),
## the overlay registers as the &"grids" OverlayService provider here, and the tool is
## reachable from EventBus.action_requested(&"tool:utility"). The `U` key is a
## fallback for a tree with no interaction controller (P2.1's hand-off, like
## ParcelRoot); the Build sheet has no tile yet — CR-029.
##
## No lane edits Main.tscn or the HUD: the top-right strip's existing Grids toggle
## drives the overlay, and the options bar renders the tool's own options.

const TOOL_KEY := KEY_U
const TOOL_ACTION := &"tool:utility"
const DEMO_FLAG := "--demo-utilities"
const FALLBACK_MAX_DISTANCE := 4000.0

@export var enable_fallback_input := true
## Tests inject a picker so the bridge can be driven without a camera.
var ground_picker: Callable = Callable()

@onready var utilities: UtilityService = %UtilityService
@onready var overlay: UtilityOverlay = %UtilityOverlay
@onready var utility_tool: UtilityTool = %UtilityTool
@onready var markers: UtilityStatusMarkers = %UtilityStatusMarkers


func _ready() -> void:
	overlay.set_service(utilities)
	utility_tool.service = utilities
	markers.set_service(utilities)
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	EventBus.action_requested.connect(_on_action_requested)
	EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	_register_overlay()
	_maybe_build_demo()


func _exit_tree() -> void:
	if ToolService.get_active_tool() == utility_tool:
		ToolService.deactivate()
	_forget(EventBus.overlay_toggled, _on_overlay_toggled)
	_forget(EventBus.action_requested, _on_action_requested)
	_forget(EventBus.ui_mode_changed, _on_ui_mode_changed)
	if OverlayService.get_provider(UtilityOverlay.OVERLAY_ID) == overlay:
		OverlayService.unregister_provider(UtilityOverlay.OVERLAY_ID)


func _forget(source: Signal, target: Callable) -> void:
	if source.is_connected(target):
		source.disconnect(target)


# --- overlay provider (contract §5c) ---------------------------------------

## Grids start on, like zoning: the layer draws nothing until a line exists, and the
## Data/strip toggle is the one truth for whether it stays on.
func _register_overlay() -> void:
	OverlayService.register_provider(UtilityOverlay.OVERLAY_ID, overlay)
	OverlayService.set_overlay(UtilityOverlay.OVERLAY_ID, true)
	overlay.set_overlay_active(OverlayService.is_active(UtilityOverlay.OVERLAY_ID))


func _on_overlay_toggled(overlay_id: StringName, enabled: bool) -> void:
	if overlay_id == UtilityOverlay.OVERLAY_ID:
		overlay.set_overlay_active(enabled)


# --- tool reachability ------------------------------------------------------

func _arm_tool() -> void:
	if GameState.mode != GameState.Mode.BUILD:
		return
	if ToolService.get_active_tool() != utility_tool:
		ToolService.activate_tool(utility_tool)


func _on_action_requested(action_id: StringName, _target: Object) -> void:
	if action_id == TOOL_ACTION:
		_arm_tool()


func _on_ui_mode_changed(_mode: StringName) -> void:
	if GameState.mode != GameState.Mode.BUILD and ToolService.get_active_tool() == utility_tool:
		ToolService.deactivate()


# --- fallback input (P2.1's InteractionController replaces it) --------------

func _unhandled_input(event: InputEvent) -> void:
	if not enable_fallback_input:
		return
	if ServiceLocator.get_service(&"interaction") != null:
		return
	if GameState.mode != GameState.Mode.BUILD:
		return
	if _select_utility_tool(event):
		return
	if ToolService.get_active_tool() != utility_tool:
		return
	if event.is_action_pressed("ui_cancel"):
		if utility_tool.is_armed():
			ToolService.cancel()
			_consume()
		return

	var position := Vector2.ZERO
	if event is InputEventMouseButton:
		position = (event as InputEventMouseButton).position
	elif event is InputEventMouseMotion:
		position = (event as InputEventMouseMotion).position
	else:
		return
	if utility_tool.handle_pointer(event, _ground_hit(position)):
		_consume()


func _select_utility_tool(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return false
	if key.keycode != TOOL_KEY and key.physical_keycode != TOOL_KEY:
		return false
	var tree := get_tree()
	var focus: Control = tree.root.gui_get_focus_owner() if tree != null else null
	if focus is LineEdit or focus is TextEdit:
		return false
	_arm_tool()
	_consume()
	return true


func _ground_hit(screen_position: Vector2) -> Dictionary:
	if ground_picker.is_valid():
		return ground_picker.call(screen_position)
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d() if viewport != null else null
	if camera == null:
		return {"hit": false, "position": Vector3.ZERO, "normal": Vector3.UP}
	return TerrainService.raycast_ground(
		camera.project_ray_origin(screen_position),
		camera.project_ray_normal(screen_position),
		FALLBACK_MAX_DISTANCE
	)


func _consume() -> void:
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()


# --- windowed smoke layout --------------------------------------------------

## Three grids with one source and a chain of lots each, because nothing wires a
## parcel to the utility layer by hand yet. The demands are chosen to show every
## colour in one frame: power over capacity (red, last lot unserved), water at 50 %
## (green) and sewage at exactly 90 % (amber). Only with --demo-utilities.
func _maybe_build_demo() -> void:
	if not OS.get_cmdline_user_args().has(DEMO_FLAG):
		return
	_build_demo_grid(&"substation", [60.0, 48.0, 24.0])
	_build_demo_grid(&"water_tower", [22.5, 22.5])
	_build_demo_grid(&"compactor", [27.0, 27.0])
	print("[utilities demo] power %.0f/%.0f, water %.0f/%.0f, sewage %.0f/%.0f" % [
		utilities.get_demand(&"power"),
		utilities.get_capacity(&"power"),
		utilities.get_demand(&"water"),
		utilities.get_capacity(&"water"),
		utilities.get_demand(&"sewage"),
		utilities.get_capacity(&"sewage"),
	])
	if ServiceLocator.get_service(&"interaction") == null:
		GameState.set_mode(GameState.Mode.BUILD)
		ToolService.activate_tool(utility_tool)


func _build_demo_grid(kind: StringName, demands: Array) -> void:
	var service_id := UtilityConfig.source_service(kind)
	var lane := float(UtilityConfig.service_index(service_id)) * 24.0
	var source := UtilityService.make_source_node(kind, Vector2(-80.0, lane))
	utilities.insert_node(source)
	var previous: StringName = source.id
	for index in demands.size():
		var lot := utilities.ensure_parcel_node(
			service_id,
			StringName("demo_lot_%d" % index),
			Vector2(-20.0 + float(index) * 40.0, 0.0),
			float(demands[index])
		)
		if lot == null:
			continue
		var edge := UtilityEdge.new()
		edge.id = Ids.next(&"uedge")
		edge.service = service_id
		edge.node_a = previous
		edge.node_b = lot.id
		utilities.insert_edge(edge)
		previous = lot.id
