class_name ParcelRoot
extends Node3D
## Lane Z root. Main installs this scene when the file exists (contract §10); the
## prompt's ParcelRoot.tscn is where the registry, the overlay and the tool meet.
##
## It also registers the zoning overlay with OverlayService (contract §5c) and
## forwards any source's hover into the 3D highlight, so the Data picker, the
## UtilityBar toggles and the minimap all act on the same overlay.
##
## Pointer + selection (skills/11 §3). Until an interaction service is registered
## under &"interaction", this root runs the pipeline for its own tool: mode gate,
## active-tool check, ground raycast, ToolBase.handle_pointer. Hover and selection
## always go through SelectionService, so the HUD inspector and the overlay agree and
## P2.1 only has to replace the input half.
##
## Reaching the tool: the Community > Communities sheet's Lots tile asks for
## `tool:parcel` on EventBus.action_requested, and `L` is the keyboard shortcut. Both land in
## _arm_lot_tool, and P2.1's toolbar replaces the tile when it arrives.

const FALLBACK_MAX_DISTANCE := 4000.0
const TOOL_KEY := KEY_L
## The Build sheet's Lots entry; CR-015. The HUD composes the same id from
## FlyoutContent.TOOL_ACTION_PREFIX plus ParcelTool's `tool_id` (`parcel`). It is a
## plain string, so neither lane imports the other (the HUD may not preload a systems
## script, this file may not import ui/).
const TOOL_ACTION := &"tool:parcel"
## The Bulldoze tool's Communities kind names a zoned area: `delete_zone_community:<id>`.
## Plain text, so lane I's removable-community row stays clear of this root's scripts.
const ZONE_COMMUNITY_DELETE_PREFIX := "delete_zone_community:"
## ServiceLocator key for the shared lot evaluator (CR-052). This root is the one
## place the key is written; every reader is duck-typed and treats a missing key as
## "not built yet", never as an error.
const LOT_POLICY_KEY := &"lot_policy"

@export var enable_fallback_input := true
## Tests inject a picker so the bridge can be driven without a camera; production
## leaves it empty and the camera raycast below runs.
var ground_picker: Callable = Callable()

## The last lot the lot tool reported hovering. A building or prop pick on top of
## that lot must not switch its 3D outline off; a pick over bare ground must.
var _tool_hovered_id: StringName = &""

## The stateless facade registered under LOT_POLICY_KEY, kept so _exit_tree() can
## pass the owner and so it cannot erase a newer registration under the same key.
var _lot_policy: BuildingLotPolicy.LotPolicyService = null

## District-owned automatic growth (BC6.2). It listens to the game clock and
## reads the persisted pool; BC7.1 registers the library provider and the
## placement facade under its two late-bound keys.
var growth: DistrictBuildingGrowth = null

@onready var parcels: ParcelManager = %ParcelManager
@onready var overlay: ZoneOverlayMesh = %ZoneOverlay
@onready var lot_tool: ParcelTool = %ParcelTool

## Community mode's zoning tool and its ground overlay, built in code so the scene
## file stays as the earlier waves left it.
var community_tool: CommunityTool = null
var community_overlay: CommunityOverlay = null


func _ready() -> void:
	overlay.manager = parcels
	var gardens := preload("res://systems/zoning/LotGardens.gd").new()
	gardens.name = "LotGardens"
	gardens.manager = parcels
	add_child(gardens)
	lot_tool.manager = parcels
	community_overlay = CommunityOverlay.new()
	community_overlay.name = "CommunityOverlay"
	community_overlay.manager = parcels
	add_child(community_overlay)
	community_tool = CommunityTool.new()
	community_tool.name = "CommunityTool"
	community_tool.manager = parcels
	add_child(community_tool)
	community_tool.preview_changed.connect(community_overlay.set_draft)
	overlay.request_rebuild()
	lot_tool.preview_changed.connect(_on_preview_changed)
	lot_tool.hovered_changed.connect(_on_hovered_changed)
	lot_tool.selection_requested.connect(_on_selection_requested)
	EventBus.selection_changed.connect(_on_selection_changed)
	EventBus.hover_changed.connect(_on_hover_changed)
	EventBus.parcel_removed.connect(_on_parcel_removed)
	EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	EventBus.action_requested.connect(_on_action_requested)
	_sync_from_selection()
	_register_overlay()
	_register_lot_policy()
	_mount_growth()


func _exit_tree() -> void:
	if ToolService.get_active_tool() == lot_tool:
		ToolService.deactivate()
	_forget(lot_tool.preview_changed, _on_preview_changed)
	_forget(lot_tool.hovered_changed, _on_hovered_changed)
	_forget(lot_tool.selection_requested, _on_selection_requested)
	_forget(EventBus.selection_changed, _on_selection_changed)
	_forget(EventBus.hover_changed, _on_hover_changed)
	_forget(EventBus.parcel_removed, _on_parcel_removed)
	_forget(EventBus.ui_mode_changed, _on_ui_mode_changed)
	_forget(EventBus.overlay_toggled, _on_overlay_toggled)
	_forget(EventBus.action_requested, _on_action_requested)
	# Only drop our own registration: a test fake under the same id stays.
	if OverlayService.get_provider(ZoneOverlayMesh.OVERLAY_ID) == overlay:
		OverlayService.unregister_provider(ZoneOverlayMesh.OVERLAY_ID)
	if _lot_policy != null:
		ServiceLocator.unregister(LOT_POLICY_KEY, _lot_policy)
		_lot_policy = null
	if growth != null:
		growth.teardown()
		growth = null


func _forget(source: Signal, target: Callable) -> void:
	if source.is_connected(target):
		source.disconnect(target)


# --- selection and hover ----------------------------------------------------

func _on_preview_changed(polygon: PackedVector2Array, valid: bool) -> void:
	if lot_tool.mode == ParcelTool.Mode.STAMP:
		overlay.set_row_preview(lot_tool.get_stamp_row(), valid)
	else:
		overlay.set_preview(polygon, valid)


func _on_hovered_changed(parcel_id: StringName) -> void:
	_tool_hovered_id = parcel_id
	overlay.set_hovered(parcel_id)
	var parcel: ZoneParcel = parcels.get_parcel(parcel_id) if parcel_id != &"" else null
	if SelectionService.get_hovered() != parcel:
		SelectionService.set_hover(parcel)


## Hover from any other source (the minimap publishes its pick straight to
## SelectionService): a lot this registry owns draws the 3D outline, and a
## non-lot or empty target clears it.
func _on_hover_changed(target: Object) -> void:
	var parcel_id := _parcel_id_of(target)
	if parcel_id == &"" and target != null:
		# A building or prop sits on a lot, so the pointer is still over that lot;
		# keep its outline instead of flickering it off on every pick.
		parcel_id = _tool_hovered_id
	overlay.set_hovered(parcel_id)


# --- overlay provider (contract §5c) ---------------------------------------


## Register the zoning layer so the HUD's Data picker, legend and UtilityBar toggles
## have a provider to switch. Zoning starts on: the fills are the world's zone
## colouring, and the picker must agree with what is on screen.
func _register_overlay() -> void:
	OverlayService.register_provider(ZoneOverlayMesh.OVERLAY_ID, overlay)
	OverlayService.set_overlay(ZoneOverlayMesh.OVERLAY_ID, true)
	overlay.set_overlay_active(OverlayService.is_active(ZoneOverlayMesh.OVERLAY_ID))


## Register the lot evaluator for the Building Creator and the growth lanes. The
## facade is stateless and delegates to BuildingLotPolicy's static functions, so the
## registration adds a handle, not a second implementation.
func _register_lot_policy() -> void:
	_lot_policy = BuildingLotPolicy.LotPolicyService.new()
	ServiceLocator.register(LOT_POLICY_KEY, _lot_policy)


## Mount the district's growth runner. It idles until BC7.1 registers the
## library provider and the placement facade, so a Wave 6 tree boots unchanged.
func _mount_growth() -> void:
	growth = DistrictBuildingGrowth.new()
	growth.name = "DistrictBuildingGrowth"
	add_child(growth)
	growth.setup(parcels)


func _on_overlay_toggled(overlay_id: StringName, enabled: bool) -> void:
	if overlay_id == ZoneOverlayMesh.OVERLAY_ID:
		overlay.set_overlay_active(enabled)


func _on_selection_requested(parcel_id: StringName) -> void:
	if parcel_id == &"":
		SelectionService.clear_selection()
		return
	var parcel := parcels.get_parcel(parcel_id)
	if parcel != null:
		SelectionService.set_selection(parcel)


## Any selection, from any source (this tool, the HUD, P2.1's controller), drives the
## overlay's outline; a non-lot selection clears it.
func _on_selection_changed(target: Object) -> void:
	overlay.set_selected(_parcel_id_of(target))


## A removed lot must not stay in the inspector. Match the stored id directly: the
## registry has already forgotten the lot by the time this signal arrives.
func _on_parcel_removed(parcel_id: StringName) -> void:
	if _is_parcel(SelectionService.get_selected(), parcel_id):
		SelectionService.clear_selection()
	if _is_parcel(SelectionService.get_hovered(), parcel_id):
		SelectionService.clear_hover()


func _is_parcel(target: Object, parcel_id: StringName) -> bool:
	return target is ZoneParcel and (target as ZoneParcel).id == parcel_id


func _sync_from_selection() -> void:
	overlay.set_selected(_parcel_id_of(SelectionService.get_selected()))


## Lots are authored in Community mode only (HUD v2, PROPOSAL.md §8.1); leaving it
## must drop the tool, or its draft and hover outline stay on screen with nothing
## able to clear them.
func _on_ui_mode_changed(_mode: StringName) -> void:
	if GameState.mode != GameState.Mode.COMMUNITY and ToolService.get_active_tool() == lot_tool:
		ToolService.deactivate()
	# Communities are zoned in Community mode only.
	if GameState.mode != GameState.Mode.COMMUNITY and community_tool != null \
			and ToolService.get_active_tool() == community_tool:
		ToolService.deactivate()


## The id when `target` is a lot this registry owns, else empty.
func _parcel_id_of(target: Object) -> StringName:
	if target is ZoneParcel:
		var parcel := target as ZoneParcel
		if parcels.get_parcel(parcel.id) != null:
			return parcel.id
	return &""


# --- fallback input (P2.1's InteractionController replaces it) ----------------

## Known gap while P2.1 is missing: motion stops arriving while the pointer is over a
## HUD panel, so the last hover outline lingers until the next world motion; the
## interaction controller is the one that clears the preview when the GUI is hovered.
func _unhandled_input(event: InputEvent) -> void:
	if not enable_fallback_input:
		return
	if ServiceLocator.get_service(&"interaction") != null:
		return
	if GameState.mode != GameState.Mode.COMMUNITY:
		return
	if _select_lot_tool(event):
		return
	if ToolService.get_active_tool() != lot_tool:
		return
	if event.is_action_pressed("ui_cancel"):
		if lot_tool.is_armed():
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
	if lot_tool.handle_pointer(event, _ground_hit(position)):
		_consume()


## `L` is the keyboard shortcut for the tool the Build sheet also offers.
func _select_lot_tool(event: InputEvent) -> bool:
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
	_arm_lot_tool()
	_consume()
	return true


## Arm the Lots tool where lots may be authored. The key and the catalog tile share
## this, so both paths answer the Community-mode gate the same way.
func _arm_lot_tool() -> void:
	if GameState.mode != GameState.Mode.COMMUNITY:
		return
	if parcels != null and parcels.enforce_communities and parcels.get_community_count() == 0:
		EventBus.toast.emit(1, "Draw a community before adding lots.")
		EventBus.action_requested.emit(&"planner:setup", null)
		return
	if ToolService.get_active_tool() != lot_tool:
		ToolService.activate_tool(lot_tool)


## `auto_fill:<zone>`, sent by the Community > Rules switches.
const AUTO_FILL_ACTION_PREFIX := "auto_fill:"


func _toggle_auto_fill(zone_name: String) -> void:
	var zone_value := ScenarioObjective.zone_from_name(zone_name)
	if zone_value < 0:
		return
	if parcels.is_auto_fill_locked():
		EventBus.notice_posted.emit({
			"text": "This scenario decides which lots fill themselves.",
			"severity": 0,
		})
		return
	CommandStack.commit(AutoFillCommand.new(parcels, zone_value, not parcels.is_auto_fill_enabled(zone_value)))


func _on_action_requested(action_id: StringName, target: Object) -> void:
	var text := String(action_id)
	if text.begins_with(AUTO_FILL_ACTION_PREFIX):
		_toggle_auto_fill(text.trim_prefix(AUTO_FILL_ACTION_PREFIX))
	elif text.begins_with(ZONE_COMMUNITY_DELETE_PREFIX):
		_erase_zone_community(StringName(text.trim_prefix(ZONE_COMMUNITY_DELETE_PREFIX)))
	elif action_id == TOOL_ACTION:
		_arm_lot_tool()
	elif action_id == &"demolish" and target is ZoneParcel:
		# The Bulldoze tool (or an inspector) names a lot: erase it with the lot tool's own
		# command, so the fee refund and the undo are the ones the Lots tool already uses.
		var parcel := target as ZoneParcel
		if parcels.get_parcel(parcel.id) == parcel:
			var hit: Array[ZoneParcel] = [parcel]
			CommandStack.commit(ZoneCommand.erase(parcels, hit))


## Remove a zoned community area with the Zone community tool's own command: the same
## refusal while it holds lots, the same undo, and the save row goes with it.
func _erase_zone_community(community_id: StringName) -> bool:
	if parcels == null or community_id == &"" or parcels.get_community(community_id).is_empty():
		return false
	return CommandStack.commit(CommunityCommand.erase(parcels, community_id))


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
