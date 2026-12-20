class_name BuildingCreatorHudHost
extends CanvasLayer
## The Building Creator HUD host: its own CanvasLayer, outside the district HUD.
##
## The existing Studio hides the `HUD` CanvasLayer when it opens. A HUD mounted in
## that layer would disappear with it, so this host is a separate layer above the
## Studio viewport (layer 40 vs the Studio's 30). Nothing else is needed from Main.
##
## Seam pending the first serial gate (DESIGN.md "Studio input and HUD"):
##   ServiceLocator key  &"building_creator_hud"
##   bind_session(session: Object) -> bool
##   unbind_session() -> void
##   session surface: get_editor_snapshot() -> Dictionary,
##                    request_editor_action(action: StringName, payload: Dictionary) -> bool,
##                    signal editor_state_changed
##
## The host is inert with no session: the layer is hidden and it captures no input.

signal session_bound(session: Object)
signal session_unbound()

const SERVICE_KEY := &"building_creator_hud"
const HUD_LAYER := 40
const REQUIRED_METHODS: Array[StringName] = [&"get_editor_snapshot", &"request_editor_action"]
const STATE_SIGNAL := &"editor_state_changed"
## A session that accepted one of these is over; hide the host at once.
const ENDING_ACTIONS: Array[StringName] = [&"request_close", &"save_and_place", &"apply_lot"]

var _hud: BuildingCreatorHud = null
var _session: Object = null
## True while this instance owns the ServiceLocator entry it registered.
var _registered := false


## The registered host, or null. A caller may use this instead of mounting another.
static func find_registered() -> BuildingCreatorHudHost:
	return ServiceLocator.get_service(SERVICE_KEY) as BuildingCreatorHudHost


## Return the registered host, or make one under `anchor` (default: current scene,
## then the tree root). Never returns a host that failed to mount.
static func ensure(anchor: Node = null) -> BuildingCreatorHudHost:
	var existing := find_registered()
	if existing != null:
		return existing
	var parent := _resolve_parent(anchor)
	if parent == null:
		push_warning("BuildingCreatorHudHost.ensure(): no node to mount under.")
		return null
	var host := BuildingCreatorHudHost.new()
	host.name = "BuildingCreatorHud"
	parent.add_child(host)
	return host


static func _resolve_parent(anchor: Node) -> Node:
	if anchor != null and is_instance_valid(anchor):
		return anchor
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	if tree.current_scene != null:
		return tree.current_scene
	return tree.root


func _ready() -> void:
	layer = HUD_LAYER
	visible = false
	set_process(false)
	_ensure_hud()
	_register()
	if not get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()


func _exit_tree() -> void:
	if _registered:
		ServiceLocator.unregister(SERVICE_KEY, self)
		_registered = false
	if get_viewport() != null and get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.disconnect(_on_viewport_resized)
	_disconnect_session()


## Bind a session and show the host. False for null or an object without the two
## snapshot/intent methods; the host then stays inert.
func bind_session(session: Object) -> bool:
	if session == null or not is_instance_valid(session):
		return false
	for method in REQUIRED_METHODS:
		if not session.has_method(method):
			push_warning("BuildingCreatorHudHost: session has no %s(); not bound." % method)
			return false
	if not _has_state_signal(session):
		# The signal is the documented contract. Bind anyway and refresh on submit,
		# so a minimal test double still drives the shell; warn once, never crash.
		push_warning("BuildingCreatorHudHost: session has no editor_state_changed signal.")
	if _session != null:
		unbind_session()
	_session = session
	if _has_state_signal(session):
		session.connect(STATE_SIGNAL, Callable(self, "_on_session_changed"))
	visible = true
	var hud := _ensure_hud()
	hud.set_input_enabled(true)
	hud.visible = true
	hud.set_status("")
	# A fresh session owns its own story and its own quote; never inherit the last
	# pick or a pending price confirmation.
	hud.clear_pending_story()
	hud.reset_live_review()
	set_process(true)
	refresh()
	_on_viewport_resized()
	session_bound.emit(session)
	return true


func unbind_session() -> void:
	set_process(false)
	# A freed Object reference can read as null. Run the same cleanup on both
	# paths: an invisible shell that still processes unhandled input keeps Esc
	# and Ctrl+Z from the district behind it.
	var had_session := _session != null
	_disconnect_session()
	var hud := _ensure_hud()
	hud.set_input_enabled(false)
	hud.visible = false
	visible = false
	if had_session:
		session_unbound.emit()


func get_session() -> Object:
	return _session


func is_bound() -> bool:
	return _session != null and is_instance_valid(_session)


func get_hud() -> BuildingCreatorHud:
	return _ensure_hud()


## Re-read the session snapshot. Safe with no session: the HUD keeps its last view.
func refresh() -> void:
	if not is_bound():
		# A session freed behind our back must not leave a live looking shell.
		if _session != null:
			unbind_session()
		return
	var snapshot: Variant = _session.call(&"get_editor_snapshot")
	if snapshot is Dictionary:
		_ensure_hud().apply_snapshot(snapshot as Dictionary)
	else:
		_ensure_hud().apply_snapshot({})


## Send one named intent to the session. A refusal is a clean false: the shell
## reverts to the last snapshot and says so, and the host stays bound.
func submit(action: StringName, payload: Dictionary = {}) -> bool:
	if not is_bound():
		if _session != null:
			unbind_session()
		return false
	var accepted: Variant = _session.call(&"request_editor_action", action, payload)
	var ok := accepted is bool and bool(accepted)
	if not ok:
		var hud := _ensure_hud()
		# An optimistic story pick must fall back to the snapshot on a refusal.
		hud.clear_pending_story()
		# A refused Apply was revalidated and refused: the next press confirms the
		# refreshed price instead of silently retrying it (DESIGN.md live lots).
		hud.note_refused_action(action)
		hud.set_status("That action cannot be done right now. Check the plan and try again.", 2)
		refresh()
		return false
	_ensure_hud().set_status("")
	if ENDING_ACTIONS.has(action):
		unbind_session()
	else:
		refresh()
	return true


## Lay the HUD out in design-space units. Pass the size the HUD should occupy
## before the canvas stretch is applied, not the physical window size.
func layout_for_size(viewport_size: Vector2) -> void:
	_ensure_hud().layout_for_size(viewport_size)


func _ensure_hud() -> BuildingCreatorHud:
	if _hud != null and is_instance_valid(_hud):
		return _hud
	_hud = BuildingCreatorHud.new()
	_hud.name = "BuildingCreatorHudPanel"
	_hud.visible = visible and _session != null
	add_child(_hud)
	_hud.intent.connect(_on_intent)
	return _hud


func _register() -> void:
	var existing := ServiceLocator.get_service(SERVICE_KEY)
	if existing == null or existing == self:
		ServiceLocator.register(SERVICE_KEY, self)
		_registered = true
		return
	push_warning("BuildingCreatorHudHost: '%s' already has a host; this one is passive." % SERVICE_KEY)


func _on_intent(action: StringName, payload: Dictionary) -> void:
	submit(action, payload)


func _on_session_changed(_first: Variant = null, _second: Variant = null) -> void:
	refresh()


## The session is a late-bound Object. A Node or RefCounted session may be freed by
## its owner without calling unbind_session(); close the shell rather than show a
## draft that no longer exists.
func _process(_delta: float) -> void:
	if _session == null:
		# A freed Object reference can read as null; a visible layer then has no draft.
		if visible:
			unbind_session()
		return
	if not is_instance_valid(_session):
		unbind_session()


## The project stretches a 1600 x 900 canvas onto the window. Laying the HUD out
## in raw window pixels drew it at 0.8x on a 1280 x 720 screen (leaving a band)
## and 1.2x at 1920 x 1080 (putting panels off screen). Divide by the canvas
## transform so the HUD always fills the visible area.
func _on_viewport_resized() -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var physical := Vector2(get_window().size) if get_window() != null else viewport.get_visible_rect().size
	var canvas_scale := viewport.get_final_transform().get_scale()
	_ensure_hud().layout_for_size(BuildingCreatorHud.logical_size(physical, canvas_scale))


func _disconnect_session() -> void:
	if _session == null:
		return
	if is_instance_valid(_session) and _has_state_signal(_session):
		if _session.is_connected(STATE_SIGNAL, Callable(self, "_on_session_changed")):
			_session.disconnect(STATE_SIGNAL, Callable(self, "_on_session_changed"))
	_session = null


func _has_state_signal(source: Object) -> bool:
	if source == null or not is_instance_valid(source):
		return false
	for entry in source.get_signal_list():
		if String(entry.get("name", "")) == String(STATE_SIGNAL):
			return true
	return false
