class_name InteractionRoot
extends Node3D
## Lane I root (contract §10 lists InteractionRoot.tscn). For now it hosts the Bulldoze tool
## only; P2.1's InteractionController lands here later.
##
## It deliberately does NOT register the `interaction` service: every lane's fallback input
## (RoadRoot, TerrainRoot, ParcelRoot) stays live until P2.1 owns the pointer for all of them.
## Until then this root routes pointer events to its own tool the same way they do.

## FlyoutContent.TOOL_ACTION_PREFIX + DemolishTool.TOOL_ID: the Build sheet's Bulldoze tile.
const TOOL_ACTION := &"tool:demolish"
const FALLBACK_MAX_DISTANCE := 2000.0

var demolish_tool: DemolishTool = null
var _overlay: MeshInstance3D = null


func _ready() -> void:
	_overlay = MeshInstance3D.new()
	_overlay.name = "DemolishHighlight"
	_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_overlay)
	demolish_tool = DemolishTool.new(_overlay)
	demolish_tool.name = "DemolishTool"
	add_child(demolish_tool)
	if not EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.connect(_on_action_requested)
	if not EventBus.tool_deactivated.is_connected(_on_tool_deactivated):
		EventBus.tool_deactivated.connect(_on_tool_deactivated)


func _exit_tree() -> void:
	if EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.disconnect(_on_action_requested)
	if EventBus.tool_deactivated.is_connected(_on_tool_deactivated):
		EventBus.tool_deactivated.disconnect(_on_tool_deactivated)
	if ToolService.get_active_tool() == demolish_tool:
		ToolService.deactivate()


func arm_demolish() -> bool:
	if ToolService.get_active_tool() == demolish_tool:
		return true
	return ToolService.activate_tool(demolish_tool)


func _on_action_requested(action_id: StringName, _target: Object) -> void:
	if action_id == TOOL_ACTION:
		arm_demolish()


func _on_tool_deactivated(tool_id: StringName) -> void:
	if tool_id == DemolishTool.TOOL_ID and demolish_tool != null:
		demolish_tool.cancel()


func _unhandled_input(event: InputEvent) -> void:
	if ServiceLocator.get_service(&"interaction") != null:
		return
	if ToolService.get_active_tool() != demolish_tool:
		return
	if event.is_action_pressed("ui_cancel"):
		ToolService.cancel()
		ToolService.deactivate()
		_viewport_consume()
		return
	var position := Vector2.ZERO
	if event is InputEventMouseButton:
		position = (event as InputEventMouseButton).position
	elif event is InputEventMouseMotion:
		position = (event as InputEventMouseMotion).position
	else:
		return
	if demolish_tool.handle_pointer(event, _ground_hit(position)):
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
