class_name BuildingRoot
extends Node3D
## Lane B's optional root, installed by Main when the scene exists. It owns the
## registry (ServiceLocator &"buildings" + save provider), the display root, the
## studio's lazy handoff into PlaceBuildingTool, and the inspector's Relocate
## action, which re-arms that same tool for one move.
##
## BC6.1 adds the live-lot entry. `edit_live_lot` (and an `edit_shell` whose
## target has a district lot) opens the same scene over the real district: the
## draft is staged on the lot, the camera frames the site and its neighbours, and
## nothing is charged until Apply. A plain `edit_shell` without a lot stays the
## isolated Studio.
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
	if action_id == &"edit_live_lot":
		var live_target: Object = target
		if not _is_live_target(live_target):
			live_target = _selected_live_target()
		if live_target is BuildingInstance and not _has_live_lot(live_target as BuildingInstance):
			# A shell with no district lot has no live anchor. Keep the only useful
			# entry: the isolated Studio, where it can be authored and saved.
			open_studio((live_target as BuildingInstance).blueprint)
			return
		if _is_live_target(live_target):
			open_live_lot(live_target)
		return
	if action_id != &"edit_shell":
		return
	if target is ZoneParcel:
		# A district parcel opens the live lot, empty or occupied.
		open_live_lot(target)
		return
	var instance := target as BuildingInstance
	if target != null and instance == null:
		return
	if instance == null:
		# The Build sheet's Studio tile has no target. A selected parcel or placed
		# building is the context the player meant; otherwise start a blank shell.
		var selected := _selected_live_target()
		if selected != null:
			open_live_lot(selected)
			return
		open_studio()
		return
	if _has_live_lot(instance):
		# Inspecting a placed building edits it where it stands, with the district
		# visible. An off-lot shell keeps the isolated Studio path.
		open_live_lot(instance)
		return
	open_studio(instance.blueprint)


## Open (or re-show) the isolated builder viewport. Safe to call before any
## building exists; the studio edits its own copy of the shell.
func open_studio(blueprint: BuildingBlueprint = null) -> Control:
	var studio := _ensure_studio()
	if studio == null:
		return null
	studio.call("open", blueprint)
	_on_studio_visibility_changed()
	return studio


## Instantiate the scene once, without opening a session. A live lot uses this so
## it never starts a throwaway blank Studio first.
func _ensure_studio() -> Control:
	if _studio != null and is_instance_valid(_studio):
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
	# Park it until a session opens: a present but empty overlay must not eat clicks.
	_studio.visible = false

	var host := _studio_host()
	_studio_layer = CanvasLayer.new()
	_studio_layer.name = "BuildingStudioLayer"
	_studio_layer.layer = STUDIO_LAYER
	host.add_child(_studio_layer)
	_studio_layer.add_child(_studio)
	return _studio


## Open the same scene as a live-lot session for a parcel or a placed building.
## Returns the context so a caller (an acceptance harness, a test) can drive it;
## null when the target has no lot, the parcels service is missing or the scene
## cannot open. The city is untouched until the context applies.
func open_live_lot(target: Object) -> StudioLotContext:
	if not _is_live_target(target):
		return null
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels == null:
		# Without a lot manager there is nothing to stage against; stay honest and
		# keep the isolated Studio available.
		EventBus.toast.emit(1, "The district has no lot manager yet.")
		return null
	var studio := _ensure_studio()
	if studio == null:
		return null
	var context: Variant = studio.call("open_live_lot", target, registry)
	if context is StudioLotContext:
		_on_studio_visibility_changed()
		return context as StudioLotContext
	return null


func _is_live_target(target: Object) -> bool:
	return target is ZoneParcel or target is BuildingInstance


func _selected_live_target() -> Object:
	var selected := SelectionService.get_selected()
	if _is_live_target(selected):
		return selected
	return null


## True when the placed shell has a real district lot to edit. An off-lot shell
## keeps the isolated Studio path, which is still the only way to author it.
func _has_live_lot(instance: BuildingInstance) -> bool:
	if instance == null:
		return false
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels == null:
		return false
	if instance.parcel_id != &"" and parcels.has_method("get_parcel"):
		if parcels.call("get_parcel", instance.parcel_id) is ZoneParcel:
			return true
	if parcels.has_method("get_parcels_for_building"):
		var lots: Variant = parcels.call("get_parcels_for_building", instance.id)
		if lots is Array and not (lots as Array).is_empty():
			return true
	return false


## True while the Studio covers the district and the district viewport takes no
## input of its own.
func is_district_input_blocked() -> bool:
	var district := get_viewport()
	return district is SubViewport and (district as SubViewport).gui_disable_input


## The live lot needs the registry display root and the district camera. Kept
## behind one accessor so the Studio never reaches into another lane's nodes.
func get_display_root() -> Node3D:
	return _display if _display != null else self


## The one Studio scene, once it has been mounted. Null before the first open.
func get_studio() -> Control:
	return _studio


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
