class_name CommunityPlannerHudHost
extends CanvasLayer
## The Community Planner HUD host (contract §14.1-§14.2).
##
## The planner runs over the live district, so this host sits in the district HUD's
## CanvasLayer band (layer 10) and is mounted after it in tree order: the planner
## draws above the district chrome and never hides the district HUD. It is a sibling
## layer, so a district HUD rebuild cannot take the planner with it.
##
## Seam (frozen):
##   ServiceLocator key  &"community_planner_hud"
##   bind_session(session: Object) -> bool
##   unbind_session() -> void
##   session surface: get_planner_snapshot() -> Dictionary,
##                    request_planner_action(action: StringName, payload: Dictionary) -> bool,
##                    signal planner_state_changed
##
## The host is inert with no session: the layer and the panel are hidden and no key
## or pointer event is captured.

signal session_bound(session: Object)
signal session_unbound()

const SERVICE_KEY := &"community_planner_hud"
## The district HUD's layer. Same band, later sibling: the planner draws above the
## district chrome and the district HUD stays visible underneath it.
const HUD_LAYER := 10
const REQUIRED_METHODS: Array[StringName] = [&"get_planner_snapshot", &"request_planner_action"]
const STATE_SIGNAL := &"planner_state_changed"
## A session that accepted one of these is over; hide the host at once. `keep_draft`
## is the close flow's middle choice (CP4.4): the plan is kept and the planner closes.
const ENDING_ACTIONS: Array[StringName] = [&"discard", &"keep_draft"]

var _hud: CommunityPlannerHud = null
var _session: Object = null
var _registered := false


## The registered host, or null. A caller may use this instead of mounting another.
static func find_registered() -> CommunityPlannerHudHost:
	return ServiceLocator.get_service(SERVICE_KEY) as CommunityPlannerHudHost


## Return the registered host, or make one under `anchor` (default: current scene,
## then the tree root). Never returns a host that failed to mount.
static func ensure(anchor: Node = null) -> CommunityPlannerHudHost:
	var existing := find_registered()
	if existing != null:
		return existing
	var parent := _resolve_parent(anchor)
	if parent == null:
		push_warning("CommunityPlannerHudHost.ensure(): no node to mount under.")
		return null
	var host := CommunityPlannerHudHost.new()
	host.name = "CommunityPlannerHud"
	parent.add_child(host)
	return host


## One call for the session owner (CP2.1): reuse the registered host or mount one,
## then bind. False when the host could not mount or the session is not a planner.
static func ensure_for_session(session: Object) -> bool:
	var host := ensure()
	if host == null:
		return false
	return host.bind_session(session)


static func _resolve_parent(anchor: Node) -> Node:
	if anchor != null and is_instance_valid(anchor):
		return anchor
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	if tree.current_scene != null:
		return tree.current_scene
	return tree.root


## The design-space size a physical viewport shows. The project stretches a
## 1600 x 900 canvas onto the window, so laying out in raw window pixels would
## misplace the shell at every non-1600-wide screen.
static func logical_size(visible: Vector2, canvas_scale: Vector2) -> Vector2:
	if visible.x <= 0.0 or visible.y <= 0.0:
		return visible
	if canvas_scale.x <= 0.0001 or canvas_scale.y <= 0.0001:
		return visible
	return visible / canvas_scale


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


## Bind a session and show the planner. False for null, an object without the two
## snapshot/intent methods, or one without the planner_state_changed signal; the host
## then stays inert. Binding a second session drops the first cleanly.
func bind_session(session: Object) -> bool:
	if session == null or not is_instance_valid(session):
		return false
	for method in REQUIRED_METHODS:
		if not session.has_method(method):
			push_warning("CommunityPlannerHudHost: session has no %s(); not bound." % method)
			return false
	if not _has_state_signal(session):
		push_warning("CommunityPlannerHudHost: session has no planner_state_changed signal; not bound.")
		return false
	if _session != null:
		unbind_session()
	_session = session
	session.connect(STATE_SIGNAL, Callable(self, "_on_session_changed"))
	visible = true
	var hud := _ensure_hud()
	hud.set_input_enabled(true)
	hud.visible = true
	hud.set_status("")
	set_process(true)
	refresh()
	_on_viewport_resized()
	session_bound.emit(session)
	return true


func unbind_session() -> void:
	set_process(false)
	var hud := _ensure_hud()
	hud.set_input_enabled(false)
	hud.visible = false
	visible = false
	var had_session := _session != null
	_disconnect_session()
	if had_session:
		session_unbound.emit()


func get_session() -> Object:
	return _session


func is_bound() -> bool:
	return _session != null and is_instance_valid(_session)


func get_hud() -> CommunityPlannerHud:
	return _ensure_hud()


## Re-read the session snapshot. Safe with no session: the HUD keeps its last view.
func refresh() -> void:
	if not is_bound():
		if _session != null:
			unbind_session()
		return
	var snapshot: Variant = _session.call(&"get_planner_snapshot")
	if snapshot is Dictionary:
		var data: Dictionary = snapshot
		_ensure_hud().apply_snapshot(data)
		# The session is the source of truth for the session being open.
		if data.has("active") and not bool(data.get("active", true)):
			unbind_session()
	else:
		_ensure_hud().apply_snapshot({})


## Send one named intent to the session. The session's `request_planner_action`
## result is authoritative: a refusal is a clean false, the HUD keeps the last
## snapshot, states the refusal in words and the host stays bound. Nothing is
## retried through a second entry point, so one click can never apply twice.
func submit(action: StringName, payload: Dictionary = {}) -> bool:
	if not is_bound():
		if _session != null:
			unbind_session()
		return false
	var accepted: Variant = _session.call(&"request_planner_action", action, payload)
	var ok := accepted is bool and bool(accepted)
	var hud := _ensure_hud()
	if not ok:
		# A refused commit is only a changed quote when the revision or the advisory set
		# really moved (DESIGN §8). A hard refusal at the same revision keeps its reason.
		if action == &"confirm_commit":
			var sent_revision := hud.get_pending_quote_revision()
			var sent_advisories := hud.get_commit_advisory_signature()
			refresh()
			if not hud.show_commit_refused(sent_revision, sent_advisories):
				hud.set_status(_session_refusal_text(), 2)
			return false
		hud.set_status(_refusal_text(action), 2)
		refresh()
		return false
	hud.set_status("")
	if ENDING_ACTIONS.has(action):
		unbind_session()
	else:
		refresh()
	return true


## A refused `set_param` is a step option the session has not published yet (CR-A);
## say so instead of pretending it worked.
## The session's own words for a refusal, when it publishes them (`get_last_refusal()`),
## so a hard failure says why instead of a generic line.
func _session_refusal_text() -> String:
	if _session != null and is_instance_valid(_session) and _session.has_method("get_last_refusal"):
		var reason := str(_session.call("get_last_refusal")).strip_edges()
		if not reason.is_empty():
			return reason
	return "Commit was refused. Nothing has changed."


func _refusal_text(action: StringName) -> String:
	# HV3.1: the session's own words first ("The avenue curve is 18 m…"), so a refused
	# Commit says why instead of a generic line.
	if action != &"set_param" and _session != null and is_instance_valid(_session) \
			and _session.has_method("get_last_refusal"):
		var reason := str(_session.call("get_last_refusal")).strip_edges()
		if not reason.is_empty():
			return reason
	if action == &"set_param":
		return "That setting cannot be changed right now. Finish the current step first."
	if action == &"confirm_commit":
		return "The plan's cost changed."
	return "That action cannot be done right now. Try another step."


## Lay the HUD out in design-space units, public so the acceptance sizes are testable.
func layout_for_size(viewport_size: Vector2) -> void:
	_ensure_hud().layout_for_size(viewport_size)


func _ensure_hud() -> CommunityPlannerHud:
	if _hud != null and is_instance_valid(_hud):
		return _hud
	_hud = CommunityPlannerHud.new()
	_hud.name = "CommunityPlannerHudPanel"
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
	push_warning("CommunityPlannerHudHost: '%s' already has a host; this one is passive." % SERVICE_KEY)


func _on_intent(action: StringName, payload: Dictionary) -> void:
	submit(action, payload)


func _on_session_changed(_first: Variant = null, _second: Variant = null) -> void:
	refresh()


## A Node or RefCounted session may be freed by its owner without calling
## unbind_session(); close the shell rather than show a plan that no longer exists.
func _process(_delta: float) -> void:
	if _session == null:
		if visible:
			unbind_session()
		return
	if not is_instance_valid(_session):
		unbind_session()


func _on_viewport_resized() -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var physical := Vector2(get_window().size) if get_window() != null else viewport.get_visible_rect().size
	var canvas_scale := viewport.get_final_transform().get_scale()
	_ensure_hud().layout_for_size(logical_size(physical, canvas_scale))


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
