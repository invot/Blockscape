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
## `P` in Community mode unless the road tool is active (skills/12 §3), binds the HUD host from
## `&"community_planner_hud"` when lane H has mounted one, and tolerates its absence.
## Leaving Community mode deactivates the tool; a modified plan is kept as a draft in
## the registry, so work is never lost silently.
##
## Pointer fallback mirrors `ParcelRoot`: until an `&"interaction"` service exists this
## root runs the mode gate, the active-tool check, the ground raycast and
## `ToolBase.handle_pointer` for its own tool.

const FALLBACK_MAX_DISTANCE := 4000.0
const TOOL_KEY := KEY_P
## PROPOSAL.md §8.1: with the road tool active in Community, `P` is that tool's own
## profile cycle (`RoadTool.KEY_PROFILE`), so the planner leaves the key alone.
const ROAD_TOOL_ID := &"road"
const TOOL_ACTION := &"tool:community_planner"
## CP5.1: the community overview's actions. The flyout carries the id inside the action
## (`edit_community:community_3`, CR-A's `prefix:value` fallback); an inspect target or
## `ParcelTool` sends the plain action with the object as `target`.
const EDIT_ACTION := &"edit_community"
## HUD v2 catalog actions (PROPOSAL §8.3/§8.4): `planner:new:<shape>`,
## `planner:preset:<id>` and `planner:open:<community_id>`.
const PLANNER_NEW_PREFIX := "planner:new:"
const PLANNER_PRESET_PREFIX := "planner:preset:"
const PLANNER_OPEN_PREFIX := "planner:open:"
const AREA_SHAPES: Array[StringName] = [&"polygon", &"rectangle", &"circle"]
const DELETE_ACTION := &"delete_community"
const RESUME_ACTION := &"resume_draft"
const COMMUNITIES_KEY := &"communities"
const SESSION_KEY := &"community_planner"
const HUD_KEY := &"community_planner_hud"
const SAVE_PROVIDER_KEY := &"communities"
## The preview overlay (CP2.2). Loaded by path, like the edit modules, so this file never
## takes a compile-time dependency on `PlanOverlay` and the autoload it reads (`TerrainService`).
const OVERLAY_PATH := "res://systems/community/preview/PlanOverlay.gd"
## Standalone host fallback in design pixels. The district HUD supplies its
## actual height on session_bound and owns that measurement thereafter.
const BOTTOM_BAR_INSET_PX := 98.0

@export var enable_fallback_input := true
## Tests inject a picker so the pointer path runs without a camera.
var ground_picker: Callable = Callable()

var registry: CommunityRegistry = null
var session: CommunityPlannerSession = null
var tool: CommunityPlannerTool = null

var _hud_host: Object = null
## A preset picked from the catalog before the boundary exists; applied once it closes.
var _pending_preset := &""
var _overlay: Node3D = null
var _handles: ShapeHandles = null
## CP5.2 view wiring: the fingerprint of the hover last handed to the overlay, so guides and
## labels follow a drag at frame rate without re-sending an unchanged hover.
var _hover_fingerprint := -1
## FNV-1a: integer mixing, no strings allocated per frame.
const FNV_PRIME := 16777619
const FNV_BASIS := 0x811C9DC5


func _ready() -> void:
	registry = CommunityRegistry.new()
	registry.name = "CommunityRegistry"
	add_child(registry)

	session = CommunityPlannerSession.new()
	session.setup(registry)
	session.view_scale = _metres_per_pixel

	tool = CommunityPlannerTool.new(session)
	tool.name = "CommunityPlannerTool"
	add_child(tool)

	ServiceLocator.register(COMMUNITIES_KEY, registry)
	ServiceLocator.register(SESSION_KEY, session)
	SaveService.register_provider(SAVE_PROVIDER_KEY, registry)

	EventBus.action_requested.connect(_on_action_requested)
	EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	session.planner_state_changed.connect(_on_session_changed)


## CP5.2 view wiring only: the session publishes hover in its snapshot, but a drag does not
## emit `planner_state_changed` on every motion. Forward the hover to the overlay when it
## changes; the overlay draws the guides, the labels and the refusal nudge.
func _process(_delta: float) -> void:
	_sync_overlay_hover()
	_sync_handles()


## The boundary outline and its handles follow the pointer and the camera, so they are
## refreshed per frame; `ShapeHandles` skips the frame when neither moved.
func _sync_handles() -> void:
	var view: Dictionary = session.get_shape_view() if session != null else {}
	if view.is_empty():
		if _handles != null and _handles.visible:
			_handles.clear()
		return
	if _handles == null:
		_handles = ShapeHandles.new()
		_handles.name = "ShapeHandles"
		add_child(_handles)
	_handles.draw(view, _camera())


func _camera() -> Camera3D:
	var viewport := get_viewport() if is_inside_tree() else null
	return viewport.get_camera_3d() if viewport != null else null


func _metres_per_pixel(point: Vector2) -> float:
	return ShapeHandles.metres_per_pixel(_camera(), point)


func _sync_overlay_hover() -> void:
	if _overlay == null or not is_instance_valid(_overlay) or not _overlay.visible:
		return
	if session == null or not session.is_active():
		return
	var hover := session.get_hover()
	sync_hover_once(hover if session.is_drag_live() else resting_hover(hover))


## The hover of a pointer that holds nothing: what it is over, without the place and the
## lines that make the overlay draw dashed alignment guides across the plan. Lot brushes
## keep theirs, they show the lot that a click places.
static func resting_hover(hover: Dictionary) -> Dictionary:
	if StringName(str(hover.get("kind", &""))) in [&"brush", &"freeform"]:
		return hover
	var out := hover.duplicate()
	for key: String in ["point", "position", "pointer"]:
		out.erase(key)
	if out.get("guides") is Array:
		out["guides"] = (out["guides"] as Array).filter(func(row: Variant) -> bool: return not row is PackedVector2Array)
	return out


## Forward one hover to the overlay unless it is identical to the last one. Returns true when
## the overlay was updated.
##
## The fingerprint covers the payload the overlay draws from, including every guide row's
## endpoints, so a guide that keeps its count but moves (more than four rows included) still
## refreshes, while an idle pointer costs a handful of integer mixes and no allocation.
func sync_hover_once(hover: Dictionary) -> bool:
	if _overlay == null or not is_instance_valid(_overlay):
		return false
	var fingerprint := hover_fingerprint(hover)
	if fingerprint == _hover_fingerprint:
		return false
	_hover_fingerprint = fingerprint
	_overlay.call("set_drag", {"hover": hover})
	return true


static func _mix(seed: int, value: int) -> int:
	return ((seed ^ value) * FNV_PRIME) & 0xFFFFFFFF


static func _mix_point(seed: int, point: Vector2) -> int:
	return _mix(_mix(seed, roundi(point.x * 1000.0)), roundi(point.y * 1000.0))


## A bounded integer digest of a hover: identity, flags, widths, the drag point and the guide
## rows (at most 8 rows, at most 4 sampled points each). No string is built.
static func hover_fingerprint(hover: Dictionary) -> int:
	var seed := FNV_BASIS
	seed = _mix(seed, hash(hover.get("kind", &"")))
	seed = _mix(seed, hash(hover.get("key", &"")))
	seed = _mix(seed, hash(hover.get("handle", &"")))
	seed = _mix(seed, hash(hover.get("cursor_hint", hover.get("reason", ""))))
	seed = _mix(seed, 1 if bool(hover.get("suspend", false)) else 0)
	seed = _mix(seed, 1 if bool(hover.get("refused", false)) else 0)
	seed = _mix(seed, roundi(float(hover.get("width_a", 0.0)) * 100.0))
	seed = _mix(seed, roundi(float(hover.get("width_b", 0.0)) * 100.0))
	seed = _mix(seed, roundi(float(hover.get("angle_deg", 0.0)) * 100.0))
	for field in ["position", "point", "pointer"]:
		var value: Variant = hover.get(field, null)
		if value is Vector2:
			seed = _mix_point(seed, value)
	var guides: Variant = hover.get("guides", null)
	if guides is Array:
		var rows := guides as Array
		seed = _mix(seed, rows.size())
		for index in mini(rows.size(), 8):
			var raw: Variant = rows[index]
			if raw is PackedVector2Array:
				var points: PackedVector2Array = raw
				seed = _mix(seed, points.size())
				if points.size() > 0:
					seed = _mix_point(seed, points[0])
					seed = _mix_point(seed, points[points.size() - 1])
				if points.size() > 2:
					seed = _mix_point(seed, points[points.size() / 2])
				if points.size() > 4:
					seed = _mix_point(seed, points[points.size() / 4])
			elif raw is Dictionary:
				var row: Dictionary = raw
				seed = _mix(seed, hash(row.get("kind", &"")))
				seed = _mix(seed, hash(row.get("text", row.get("target", ""))))
				var at: Variant = row.get("position", null)
				if at is Vector2:
					seed = _mix_point(seed, at)
			else:
				seed = _mix(seed, hash(raw))
	return seed


func _exit_tree() -> void:
	if ToolService.get_active_tool() == tool:
		ToolService.deactivate()
	_forget(EventBus.action_requested, _on_action_requested)
	_forget(EventBus.ui_mode_changed, _on_ui_mode_changed)
	if session != null:
		_forget(session.planner_state_changed, _on_session_changed)
	_hide_overlay()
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
func _on_action_requested(action_id: StringName, target: Object) -> void:
	if action_id == TOOL_ACTION:
		arm()
		return
	var text := String(action_id)
	if text.begins_with("planner:"):
		_on_planner_action(text)
		return
	var ref := _community_ref(action_id, target)
	match ref.get("action", &""):
		EDIT_ACTION:
			edit_community(StringName(str(ref.get("id", &""))))
		DELETE_ACTION:
			delete_community(StringName(str(ref.get("id", &""))))
		RESUME_ACTION:
			resume_draft(StringName(str(ref.get("id", &""))))


## The catalog's planner items. Unknown ids are ignored.
func _on_planner_action(text: String) -> void:
	if text.begins_with(PLANNER_NEW_PREFIX):
		var shape := StringName(text.trim_prefix(PLANNER_NEW_PREFIX))
		if AREA_SHAPES.has(shape):
			open_new_plan(shape)
	elif text.begins_with(PLANNER_PRESET_PREFIX):
		var preset := StringName(text.trim_prefix(PLANNER_PRESET_PREFIX))
		if preset != &"" and open_new_plan(&"polygon"):
			_pending_preset = preset
	elif text.begins_with(PLANNER_OPEN_PREFIX):
		var id := StringName(text.trim_prefix(PLANNER_OPEN_PREFIX))
		if registry == null or id == &"":
			return
		if registry.get_community(id) != null:
			edit_community(id)
		elif registry.get_draft(id) != null:
			resume_draft(id)


## A fresh draft on the Area step with `shape` armed (a modified plan is kept as a draft
## first). Switches to Community mode when needed.
func open_new_plan(shape: StringName) -> bool:
	if session == null:
		return false
	_enter_community_mode()
	_pending_preset = &""
	session.start_new_plan()
	if not arm():
		return false
	session.set_option(&"area_shape", String(shape))
	return true


## Split `action:community_id` and fall back to the target object's own community id
## (`CommunityInspectTarget.get_community_id()` or `ZoneParcel.community_id`).
static func _community_ref(action_id: StringName, target: Object) -> Dictionary:
	var text := String(action_id)
	var action := action_id
	var id := &""
	var index := text.find(":")
	if index > 0 and index < text.length() - 1:
		action = StringName(text.substr(0, index))
		id = StringName(text.substr(index + 1))
	if id == &"" and target != null and is_instance_valid(target):
		if target.has_method("get_community_id"):
			id = StringName(str(target.call("get_community_id")))
		elif target.has_method("get_plan"):
			var plan_ref: Variant = target.call("get_plan")
			if plan_ref != null and plan_ref.get("id") != null:
				id = StringName(str(plan_ref.get("id")))
		else:
			var member: Variant = target.get("community_id")
			if member != null:
				id = StringName(str(member))
	return {"action": action, "id": id}


# --- community lifecycle (CP5.1) --------------------------------------------

## Reopen a committed community as a revision: a duplicate carrying the committed id and
## key maps. The session diffs it against the stored plan, so commit charges new work only.
func edit_community(id: StringName) -> bool:
	var plan_ref := registry.get_community(id) if registry != null else null
	if plan_ref == null:
		EventBus.toast.emit(1, "That community is gone.")
		return false
	if not session.open_revision(plan_ref):
		EventBus.toast.emit(1, "The community could not be opened for editing.")
		return false
	_enter_community_mode()
	return arm()


## Delete a committed community as one undoable command. Refused while a lot holds a
## building (lane B's data); adopted existing roads are kept.
func delete_community(id: StringName) -> bool:
	var plan_ref := registry.get_community(id) if registry != null else null
	if plan_ref == null:
		EventBus.toast.emit(1, "That community is gone.")
		return false
	if session != null and session.is_active() and session.plan != null and session.plan.id == id:
		session.request_close()
	var command := DeleteCommunityCommand.new()
	command.plan = plan_ref
	command.registry = registry
	var keep: Array[StringName] = []
	if session != null:
		keep = session.adopted_segment_ids(plan_ref)
	command.keep_segment_ids = keep
	return CommandStack.commit(command)


## Reopen a kept draft exactly where it was left (`Resume` in the overview).
func resume_draft(id: StringName) -> bool:
	var draft := registry.get_draft(id) if registry != null else null
	if draft == null:
		EventBus.toast.emit(1, "That draft is gone.")
		return false
	if not session.load_plan(draft.to_save_dict()):
		EventBus.toast.emit(1, "The draft could not be reopened.")
		return false
	session.set_active(true)
	_enter_community_mode()
	return arm()


## The planner is Community-only (skills/12 §3); an overview action taken from another
## mode switches first, through the normal mode signal, so the HUD and input gates follow.
func _enter_community_mode() -> void:
	if GameState.mode != GameState.Mode.COMMUNITY:
		GameState.set_mode(GameState.Mode.COMMUNITY)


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
	# Step keys (Del/Backspace, `[`/`]`) belong to the active tool before any global
	# world delete: with a lot line, gap, zone or street selected the key acts on that
	# item. Text focus (a name field, a search box) and another mode keep their keys.
	if event is InputEventKey and not _text_focus():
		if (
			GameState.mode == GameState.Mode.COMMUNITY
			and ToolService.get_active_tool() == tool
			and session != null
			and (session.handle_key(event) or _is_delete_key(event as InputEventKey))
		):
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


## Del is planner-local while the planner is open, even when the step has nothing to
## delete: falling through would demolish the district selection behind it.
func _is_delete_key(key: InputEventKey) -> bool:
	return key.keycode in [KEY_DELETE, KEY_BACKSPACE] \
			or key.physical_keycode in [KEY_DELETE, KEY_BACKSPACE]


## True when a text field owns the keyboard: the planner must not steal Del or a
## bracket while the player is naming a community.
func _text_focus() -> bool:
	var tree := get_tree()
	var focus: Control = tree.root.gui_get_focus_owner() if tree != null else null
	return focus is LineEdit or focus is TextEdit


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
	# The road tool owns `P` while it is the active tool: RoadRoot cycles the profile.
	var active := ToolService.get_active_tool()
	if active != null and active.tool_id == ROAD_TOOL_ID:
		return false
	if ServiceLocator.get_service(HUD_KEY) != null and not session.is_active():
		EventBus.action_requested.emit(&"planner:setup", null)
	else:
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
			if not hud.has_method("get_bottom_inset") or float(hud.call("get_bottom_inset")) <= 0.0:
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
		_hide_overlay()
		_unbind_hud()
		if ToolService.get_active_tool() == tool:
			ToolService.deactivate()
		return
	if _pending_preset != &"" and session.is_boundary_closed():
		var preset := _pending_preset
		_pending_preset = &""
		session.request_planner_action(&"apply_preset", {"id": preset})
	# The live preview: the newest evaluator result on the real terrain, refreshed on
	# every submitted/delivered revision. The overlay owns its meshes and height probe.
	_refresh_overlay()


# --- overlay (lane P's own preview, CP2.2's layers) -------------------------

func _refresh_overlay() -> void:
	if session == null or not session.is_active():
		_hide_overlay()
		return
	var result: Dictionary = session.get_preview_result()
	if result.is_empty():
		return
	if not _mount_overlay():
		return
	_overlay.visible = true
	_overlay.call("set_result", result, session.get_planner_snapshot())
	_hover_fingerprint = -1


func _mount_overlay() -> bool:
	if _overlay != null and is_instance_valid(_overlay):
		return true
	var script := load(OVERLAY_PATH) as GDScript
	if script == null or not script.can_instantiate():
		return false
	var node: Variant = script.new()
	if not (node is Node3D):
		return false
	_overlay = node as Node3D
	_overlay.name = "PlanOverlay"
	add_child(_overlay)
	return true


func _hide_overlay() -> void:
	if _overlay == null or not is_instance_valid(_overlay):
		return
	if _overlay.has_method("clear"):
		_overlay.call("clear")
	_overlay.visible = false
	_hover_fingerprint = -1
