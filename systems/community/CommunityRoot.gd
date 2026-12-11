class_name CommunityRoot
extends Node3D
## Lane P's root: the planner's runtime spine (DESIGN.md §10, contract §14.1).
##
## Installed by `Main.LANE_ROOTS[11]` when `CommunityRoot.tscn` exists. Owns the
## `CommunityRegistry`, the `CommunityPlannerSession` and `CommunityPlannerTool`, and
## registers them under the frozen keys:
##   ServiceLocator `&"communities"`        -> registry
##   ServiceLocator `&"community_planner"`  -> session
##   SaveService provider `&"communities"`  -> registry
##
## It arms the planner on `EventBus.action_requested` `tool:community_planner` and on
## `P` in Community mode only (skills/12 §3), binds the HUD host from
## `&"community_planner_hud"` when lane H has mounted one, and tolerates its absence.
## Leaving Community mode deactivates the tool; a modified plan is kept as a draft in
## the registry, so work is never lost silently.
##
## Pointer fallback mirrors `ParcelRoot`: until an `&"interaction"` service exists this
## root runs the mode gate, the active-tool check, the ground raycast and
## `ToolBase.handle_pointer` for its own tool.

const FALLBACK_MAX_DISTANCE := 4000.0
const TOOL_KEY := KEY_P
const TOOL_ACTION := &"tool:community_planner"
const COMMUNITIES_KEY := &"communities"
const SESSION_KEY := &"community_planner"
const HUD_KEY := &"community_planner_hud"
const SAVE_PROVIDER_KEY := &"communities"
## The district bar's height in design-space pixels (`BottomBar.HEIGHT` =
## `Tokens.MODE_HEIGHT` 34 + 2 * `BAR_PADDING_V` 3). A systems file may not import
## `ui/`, so the number is stated here with its source.
const BOTTOM_BAR_INSET_PX := 40.0

@export var enable_fallback_input := true
## Tests inject a picker so the pointer path runs without a camera.
var ground_picker: Callable = Callable()

var registry: CommunityRegistry = null
var session: CommunityPlannerSession = null
var tool: CommunityPlannerTool = null

var _hud_host: Object = null


func _ready() -> void:
	registry = CommunityRegistry.new()
	registry.name = "CommunityRegistry"
	add_child(registry)

	session = CommunityPlannerSession.new()
	session.setup(registry)

	tool = CommunityPlannerTool.new(session)
	tool.name = "CommunityPlannerTool"
	add_child(tool)

	ServiceLocator.register(COMMUNITIES_KEY, registry)
	ServiceLocator.register(SESSION_KEY, session)
	SaveService.register_provider(SAVE_PROVIDER_KEY, registry)

	EventBus.action_requested.connect(_on_action_requested)
	EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	session.planner_state_changed.connect(_on_session_changed)


func _exit_tree() -> void:
	if ToolService.get_active_tool() == tool:
		ToolService.deactivate()
	_forget(EventBus.action_requested, _on_action_requested)
	_forget(EventBus.ui_mode_changed, _on_ui_mode_changed)
	if session != null:
		_forget(session.planner_state_changed, _on_session_changed)
	_unbind_hud()
	# Owner-guarded: a newer registration under the same key survives this.
	if session != null:
		ServiceLocator.unregister(SESSION_KEY, session)
	if registry != null:
		ServiceLocator.unregister(COMMUNITIES_KEY, registry)
		SaveService.unregister_provider(SAVE_PROVIDER_KEY, registry)
	if session != null:
		session.teardown()
	session = null
	registry = null


func _forget(source: Signal, target: Callable) -> void:
	if source.is_connected(target):
		source.disconnect(target)


# --- arming -----------------------------------------------------------------

## Arm the planner. Community mode only; true when the tool is active afterwards.
func arm() -> bool:
	if GameState.mode != GameState.Mode.COMMUNITY:
		return false
	if ToolService.get_active_tool() != tool:
		if not ToolService.activate_tool(tool):
			return false
	_bind_hud()
	return true


## `P`, and the Build sheet's action, both land here. In another mode the key is
## left alone, so `RoadTool` keeps its own `P` profile cycle.
func _on_action_requested(action_id: StringName, _target: Object) -> void:
	if action_id == TOOL_ACTION:
		arm()


func _on_ui_mode_changed(_mode: StringName) -> void:
	if GameState.mode != GameState.Mode.COMMUNITY and ToolService.get_active_tool() == tool:
		ToolService.deactivate()


# --- input (P2.1's InteractionController replaces the pointer half) ---------

func _unhandled_input(event: InputEvent) -> void:
	handle_input(event)


## Public so a test can drive it without the scene tree. True when the event was
## consumed by the planner.
func handle_input(event: InputEvent) -> bool:
	if not enable_fallback_input:
		return false
	# `P` is a mode-gated shortcut, not pointer handling: it must arm the planner
	# even in the real shell where lane I's InteractionController owns the world
	# pointer (it only forwards keys to an ALREADY active tool). In any other mode
	# this returns false before consuming, so RoadTool keeps its own `P`.
	if _select_planner_tool(event):
		return true
	# Physical Esc with the planner open is the session's cascade, not an immediate
	# deactivate: gesture -> step -> discard offer -> close. It sits ahead of the
	# interaction stand-down for the same reason `P` does. Other tools and modes
	# keep their own Esc.
	if event.is_action_pressed("ui_cancel") and ToolService.get_active_tool() == tool:
		ToolService.cancel()
		_consume()
		return true
	if ServiceLocator.get_service(&"interaction") != null:
		return false
	if GameState.mode != GameState.Mode.COMMUNITY:
		return false
	if ToolService.get_active_tool() != tool:
		return false

	var position := Vector2.ZERO
	if event is InputEventMouseButton:
		position = (event as InputEventMouseButton).position
	elif event is InputEventMouseMotion:
		position = (event as InputEventMouseMotion).position
	else:
		return false
	if tool.handle_pointer(event, _ground_hit(position)):
		_consume()
		return true
	return false


func _select_planner_tool(event: InputEvent) -> bool:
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
	# Another mode keeps `P` for itself; only Community mode consumes it.
	if GameState.mode != GameState.Mode.COMMUNITY:
		return false
	arm()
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


# --- HUD (lane H owns the host; this root only feeds it) --------------------

## Bind the host lane H registered under `&"community_planner_hud"`. Null is the
## normal Wave 2 state (CP1.5 lands in parallel), not a failure.
func _bind_hud() -> bool:
	var host: Object = ServiceLocator.get_service(HUD_KEY)
	if host == null or not is_instance_valid(host):
		_hud_host = null
		return false
	_hud_host = host
	if host.has_method("get_session") and host.call("get_session") == session:
		pass
	elif host.has_method("bind_session"):
		if not bool(host.call("bind_session", session)):
			_hud_host = null
			return false
	# Dock the planner above the district bar (CP1.5's set_bottom_inset API).
	if host.has_method("get_hud"):
		var hud: Object = host.call("get_hud")
		if hud != null and hud.has_method("set_bottom_inset"):
			hud.call("set_bottom_inset", BOTTOM_BAR_INSET_PX)
	return true


func _unbind_hud() -> void:
	if _hud_host != null and is_instance_valid(_hud_host) and _hud_host.has_method("unbind_session"):
		_hud_host.call("unbind_session")
	_hud_host = null


## The session closed (discard, request_close, or leaving Community mode): the HUD
## shell must hide and the tool must stand down, so the planner is not left active
## with nothing to author. The host also hides itself when `active` is false.
func _on_session_changed() -> void:
	if session == null or not session.is_active():
		_unbind_hud()
		if ToolService.get_active_tool() == tool:
			ToolService.deactivate()
