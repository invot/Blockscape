class_name InteractionRoot
extends Node3D
## Lane I root. Main installs this scene under World (contract §10); it builds the
## pointer pipeline, the shared ghost, the four tools and the two UI bars, then hands
## the pointer to InteractionController through ServiceLocator &"interaction".
##
## From here on every lane's fallback input (`RoadRoot`, `ParcelRoot`, `TerrainRoot`,
## `InteractionRoot`) sees a registered service and stands down. The controller
## forwards events to whatever ToolBase is active, so lanes keep their tools and lose
## only their private mouse handling.
##
## Tools are found generically: a `tool:<id>` action on EventBus.action_requested
## either names one of lane I's tools or is resolved by scanning the world for a
## ToolBase with that tool_id. Adding a tool in another lane needs no edit here.

const PROP_PICK_PREFIX := "prop_pick:"
const TOOL_ACTION_PREFIX := "tool:"
const DEMOLISH_ACTION := &"demolish"
const PAINT_TOOL_ID := &"paint"
const SCENE_TOOL_OPTIONS := "res://ui/ToolOptionsBar.tscn"
const SCENE_CURSOR_TOOLBAR := "res://ui/CursorToolbar.tscn"
const UI_RETRY_LIMIT := 2

var controller: InteractionController = null
var ghost: GhostPreview = null
var prop_field: PropField = null
var select_tool: SelectTool = null
var eyedropper_tool: EyedropperTool = null
var demolish_tool: DemolishTool = null
var prop_tool: PropTool = null
var tool_options_bar: Control = null
var cursor_toolbar: Control = null
var marquee_overlay: Control = null

var _ui_retries := 0


func _ready() -> void:
	_build_ghost()
	_build_field()
	_build_controller()
	_build_tools()
	ServiceLocator.register(&"interaction", controller)
	if not EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.connect(_on_action_requested)
	_install_ui.call_deferred()


func _exit_tree() -> void:
	ServiceLocator.unregister(&"interaction", controller)
	if EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.disconnect(_on_action_requested)
	_free_bar(tool_options_bar)
	_free_bar(cursor_toolbar)
	_free_bar(marquee_overlay)
	tool_options_bar = null
	cursor_toolbar = null
	marquee_overlay = null
	# The controller is a sibling under World, not a child of this root: schedule its
	# removal instead of detaching it from a parent that may be tearing down too.
	if controller != null and is_instance_valid(controller) and not controller.is_queued_for_deletion():
		controller.queue_free()
	controller = null


# --- construction -----------------------------------------------------------

func _build_ghost() -> void:
	ghost = GhostPreview.new()
	ghost.name = "GhostPreview"
	add_child(ghost)


func _build_field() -> void:
	prop_field = PropField.new()
	prop_field.name = "PropField"
	add_child(prop_field)
	prop_field.setup(_prop_display())


## The controller is a direct child of World, inside WorldViewport, exactly as
## skills/11 §1 places it. In a test that mounts this root somewhere else it falls
## back to being a child of the root.
func _build_controller() -> void:
	controller = InteractionController.new()
	controller.name = "InteractionController"
	controller.ghost = ghost
	controller.prop_field = prop_field
	var world := get_parent()
	if world != null and world is Node3D:
		world.add_child(controller)
	else:
		add_child(controller)


func _build_tools() -> void:
	select_tool = SelectTool.new()
	select_tool.name = "SelectTool"
	add_child(select_tool)
	select_tool.picker = selector

	eyedropper_tool = EyedropperTool.new()
	eyedropper_tool.name = "EyedropperTool"
	add_child(eyedropper_tool)
	eyedropper_tool.picker = selector
	eyedropper_tool.adopt_prop = _adopt_prop

	demolish_tool = DemolishTool.new(ghost)
	demolish_tool.name = "DemolishTool"
	add_child(demolish_tool)
	demolish_tool.prop_picker = Callable(prop_field, &"query_at")
	demolish_tool.prop_collector = Callable(prop_field, &"handles_in_polygon")
	# Lane I's own command, so a whole Bulldoze gesture over props is one undo entry.
	demolish_tool.prop_field = prop_field

	prop_tool = PropTool.new()
	prop_tool.name = "PropTool"
	add_child(prop_tool)
	prop_tool.setup(prop_field, ghost)


## (ground_hit) -> Object, the controller's own pick, shared by both picking tools.
func selector(hit: Dictionary) -> Object:
	if controller == null or not is_instance_valid(controller):
		return null
	return controller.pick(hit)


func _adopt_prop(entry: Dictionary) -> void:
	if prop_tool == null or not is_instance_valid(prop_tool):
		return
	prop_tool.setup(prop_field, ghost, StringName(entry.get("id", &"")))
	ToolService.activate_tool(prop_tool)


func _prop_display() -> Node3D:
	var refs := WorldRefs.current
	if refs != null:
		var root := refs.get_layer_root(&"PropRoot")
		if root != null:
			return root
	return self


# --- tools ------------------------------------------------------------------

## Arm the tool with `tool_id`. Returns false (with a reason toast) when nothing in
## the tree owns that id. Paint is a deliberate 0.4 placeholder, so it answers with
## a toast and no activation.
func arm_tool(tool_id: StringName) -> bool:
	if tool_id == &"":
		return false
	if tool_id == PAINT_TOOL_ID:
		EventBus.toast.emit(0, "Paint arrives with 0.4.")
		return false
	var tool := find_tool(tool_id)
	if tool == null:
		EventBus.toast.emit(1, "That tool is not in this workspace yet.")
		return false
	return ToolService.activate_tool(tool)


## Lane I's four first, then any ToolBase in the tree. Depth-first from the scene
## root is cheap here (a tool action is a click, not a frame) and lane-neutral.
## Landscape > Props: a tile names a catalog entry; the prop tool takes it and arms.
func pick_prop(prop_id: StringName) -> bool:
	if prop_tool == null or not is_instance_valid(prop_tool):
		return false
	var index := PropCatalog.index_of(prop_id)
	if index < 0:
		return false
	prop_tool.set_option(&"prop", index)
	return ToolService.activate_tool(prop_tool)


func find_tool(tool_id: StringName) -> ToolBase:
	for tool in [select_tool, eyedropper_tool, demolish_tool, prop_tool]:
		if tool != null and is_instance_valid(tool) and tool.tool_id == tool_id:
			return tool
	var tree := get_tree()
	if tree == null:
		return null
	return _scan_for_tool(tree.root, tool_id)


func _scan_for_tool(node: Node, tool_id: StringName) -> ToolBase:
	if node is ToolBase and (node as ToolBase).tool_id == tool_id:
		return node as ToolBase
	for child in node.get_children():
		var found := _scan_for_tool(child, tool_id)
		if found != null:
			return found
	return null


func _on_action_requested(action_id: StringName, target: Object) -> void:
	var text := String(action_id)
	# BuildingRoot resolves the blueprint and activates the placement tool.
	# The full payload is not a tool id.
	if text.begins_with("tool:place_building:"):
		return
	if text.begins_with(TOOL_ACTION_PREFIX):
		arm_tool(StringName(text.trim_prefix(TOOL_ACTION_PREFIX)))
		return
	if text.begins_with(PROP_PICK_PREFIX):
		pick_prop(StringName(text.trim_prefix(PROP_PICK_PREFIX)))
		return
	if action_id == DEMOLISH_ACTION and target is PropHandle:
		if prop_field != null and is_instance_valid(prop_field):
			CommandStack.commit(RemovePropCommand.new(prop_field, target as PropHandle))


# --- UI ---------------------------------------------------------------------

func _install_ui() -> void:
	if not is_inside_tree():
		return
	var host := _ui_host()
	if host == null:
		if _ui_retries < UI_RETRY_LIMIT:
			_ui_retries += 1
			_install_ui.call_deferred()
		return
	# The HUD lane installs after the lane roots (Main._ready), so the deferred call
	# is what finds it. Both bars are lane I's scenes and are freed in _exit_tree.
	# The marquee sits at the bottom of the HUD's z-order: above the world, below every
	# card, so the drag rectangle never hides a label it is drawn over.
	if marquee_overlay == null or not is_instance_valid(marquee_overlay):
		marquee_overlay = MarqueeOverlay.new()
		marquee_overlay.controller = controller
		host.add_child(marquee_overlay)
		host.move_child(marquee_overlay, 0)
	if tool_options_bar == null or not is_instance_valid(tool_options_bar):
		tool_options_bar = _instantiate_ui(SCENE_TOOL_OPTIONS, host)
	# HUD v2 (HV1.4): the HUD's top tool strip sends the same `tool:<id>` actions, so the
	# floating cursor toolbar is no longer mounted. The class and scene stay for tests.


func _instantiate_ui(path: String, host: Node) -> Control:
	if not ResourceLoader.exists(path):
		push_warning("InteractionRoot: %s is missing; that bar is skipped." % path)
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var instance := packed.instantiate() as Control
	if instance == null:
		return null
	host.add_child(instance)
	# Every HUD surface has one explicit band (HUDRoot.Z_*: world < tool bars < chrome
	# < modal surfaces < toasts). Ask the host for this bar's band, so lane I owns no
	# HUD z number and the bar can never land above the scenario picker or the monthly
	# report just because it was mounted last (FX2/F2). A host without the table keeps
	# the scene's own order.
	if host.has_method(&"layer_for_child_name"):
		instance.z_index = int(host.call(&"layer_for_child_name", instance.name))
	# Godot sorts input by tree order, not by z (CanvasItem docs), so the host must
	# also re-sort its children by band: a bar mounted last still receives clicks
	# after the modal surfaces it has to stay under (FX2/F2).
	if host.has_method(&"apply_layer_order"):
		host.call(&"apply_layer_order")
	return instance


## The HUD is a CanvasLayer over the main viewport; its HUDRoot Control carries the
## theme the bars inherit. Found through WorldRefs, never by a hardcoded scene path.
func _ui_host() -> Node:
	var refs := WorldRefs.current
	if refs == null or not is_instance_valid(refs):
		return null
	var main := refs.get_parent()
	if main == null:
		return null
	var hud := main.get_node_or_null(^"HUD")
	if hud == null:
		return null
	var hud_root := hud.get_node_or_null(^"HUDRoot")
	return hud_root if hud_root != null else hud


func _free_bar(bar: Control) -> void:
	if bar != null and is_instance_valid(bar) and not bar.is_queued_for_deletion():
		bar.queue_free()
