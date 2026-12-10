class_name BuildingRoot
extends Node3D
## Lane B's optional root, installed by Main when the scene exists. It owns the
## registry (ServiceLocator &"buildings" + save provider), the display root, the
## studio's lazy handoff into PlaceBuildingTool, and the inspector's Relocate
## action, which re-arms that same tool for one move.
##
## The studio is created on first open, so the default scene has no second
## Camera3D and no extra viewport until a player asks for the builder.

const STUDIO_SCENE := "res://systems/building_editor/BuildingStudio.tscn"
const STUDIO_LAYER := 30

var registry: BuildingRegistry = null
var place_tool: PlaceBuildingTool = null

var _display: Node3D = null
var _studio_layer: CanvasLayer = null
var _studio: Control = null


func _ready() -> void:
	_display = _resolve_display()
	registry = BuildingRegistry.new()
	registry.name = "BuildingRegistry"
	add_child(registry)
	registry.setup(_display)
	# The Build sheet's Studio tile and the inspector's "Edit Shell in Builder"
	# action share edit_shell; a null target opens a new shell.
	EventBus.action_requested.connect(_on_action_requested)


func _exit_tree() -> void:
	if EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.disconnect(_on_action_requested)
	_set_district_input_blocked(false)


func _on_action_requested(action_id: StringName, target: Object) -> void:
	if action_id == &"demolish":
		# The Bulldoze tool (or an inspector) names a placed building: this lane removes it.
		if target is BuildingInstance and registry != null and registry.has((target as BuildingInstance).id):
			CommandStack.commit(DemolishBuildingCommand.new(registry, target as BuildingInstance))
		return
	if action_id == &"relocate":
		# The inspector's Relocate: arm the placement tool for one move. Nothing is
		# demolished here; confirm runs RelocateBuildingCommand, Esc leaves the shell.
		var moving := target as BuildingInstance
		if moving != null and registry != null:
			relocate(moving)
		return
	if action_id != &"edit_shell":
		return
	var instance := target as BuildingInstance
	if target != null and instance == null:
		return
	open_studio(instance.blueprint if instance != null else null)


## Open (or re-show) the isolated builder viewport. Safe to call before any
## building exists; the studio edits its own copy of the shell.
func open_studio(blueprint: BuildingBlueprint = null) -> Control:
	if _studio != null and is_instance_valid(_studio):
		_studio.call("open", blueprint)
		return _studio
	if not ResourceLoader.exists(STUDIO_SCENE):
		push_warning("BuildingRoot: %s is missing; the studio cannot open." % STUDIO_SCENE)
		return null
	var packed := load(STUDIO_SCENE) as PackedScene
	if packed == null:
		push_warning("BuildingRoot: %s is not a PackedScene." % STUDIO_SCENE)
		return null
	_studio = packed.instantiate() as Control
	if _studio == null:
		push_warning("BuildingRoot: studio scene did not instantiate a Control.")
		return null
	if _studio.has_signal("place_requested"):
		_studio.connect("place_requested", Callable(self, "_on_place_requested"))
	_studio.visibility_changed.connect(_on_studio_visibility_changed)

	var host := _studio_host()
	_studio_layer = CanvasLayer.new()
	_studio_layer.name = "BuildingStudioLayer"
	_studio_layer.layer = STUDIO_LAYER
	host.add_child(_studio_layer)
	_studio_layer.add_child(_studio)
	_studio.call("open", blueprint)
	_on_studio_visibility_changed()
	return _studio


## True while the Studio covers the district and the district viewport takes no
## input of its own.
func is_district_input_blocked() -> bool:
	var district := get_viewport()
	return district is SubViewport and (district as SubViewport).gui_disable_input


func make_place_tool(blueprint: BuildingBlueprint = null) -> PlaceBuildingTool:
	if place_tool != null and is_instance_valid(place_tool):
		# Never free the tool the service still holds active: ToolService would keep a
		# dangling reference until the next get_active_tool() cleared it.
		if ToolService.get_active_tool() == place_tool:
			ToolService.deactivate()
		place_tool.free()
	place_tool = PlaceBuildingTool.new(blueprint, registry, _display if _display != null else self)
	place_tool.name = "PlaceBuildingTool"
	add_child(place_tool)
	return place_tool


func activate_place_tool(blueprint: BuildingBlueprint = null) -> bool:
	var tool := make_place_tool(blueprint)
	return ToolService.activate_tool(tool)


## The inspector's Relocate action (B2). Arms the placement tool with the building's
## own blueprint and rotation; the move costs only its destination and is one undo
## entry. Like activate_place_tool(), it does not change the mode on its own.
func relocate(instance: BuildingInstance) -> bool:
	if instance == null or instance.blueprint == null:
		return false
	if registry == null or not registry.has(instance.id):
		EventBus.toast.emit(1, "That building is no longer there.")
		return false
	var tool := make_place_tool(instance.blueprint)
	if not tool.begin_relocate(instance):
		return false
	if not ToolService.activate_tool(tool):
		EventBus.toast.emit(1, "Relocate isn't available right now.")
		return false
	return true


func _on_place_requested(blueprint: BuildingBlueprint) -> void:
	activate_place_tool(blueprint)


## Keys reach the world SubViewport before the Studio sees them: its container
## forwards them during the root viewport's _input pass. While the Studio is open
## the district viewport therefore takes no input at all, or a district shortcut
## would act behind it (Delete demolishing the selected building, Space resuming
## the clock the Studio paused, 1-4 switching the hidden HUD's mode).
func _on_studio_visibility_changed() -> void:
	var shown := _studio != null and is_instance_valid(_studio) and _studio.visible
	_set_district_input_blocked(shown)


func _set_district_input_blocked(blocked: bool) -> void:
	if not is_inside_tree():
		return
	var district := get_viewport()
	# Only the world SubViewport: a Studio mounted in the same viewport (a headless
	# fixture without Main) must keep its own input.
	if not (district is SubViewport):
		return
	if _studio != null and is_instance_valid(_studio) and _studio.is_inside_tree() \
			and _studio.get_viewport() == district:
		return
	(district as SubViewport).gui_disable_input = blocked


func _resolve_display() -> Node3D:
	var refs := WorldRefs.current
	if refs != null:
		var root := refs.get_layer_root(&"BuildingRoot")
		if root != null:
			return root
	return self


## The studio must live in the main viewport, above the world SubViewport and the
## district HUD, never inside the 3D world.
func _studio_host() -> Node:
	var tree := get_tree()
	if tree == null:
		return self
	var main := tree.current_scene
	if main == null:
		main = tree.root
	return main
