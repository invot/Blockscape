class_name BuildingPoolHost
extends CanvasLayer
## BC6.3 — the mount for the district's Allowed Building Pool editor (lane H).
##
## The panel has to survive a hidden district HUD (the Studio hides that layer the
## same way it hides the flyout), so it gets its own CanvasLayer above both the
## district HUD and the creator. It is inert while closed: no input, no visible
## control, no ServiceLocator entry of its own beyond the host.
##
## Opening paths:
##   * `BuildingPoolHost.find_registered().open_pool()` from any lane;
##   * `EventBus.action_requested(&"building_pool", null)`, the approved action id,
##     which the Community > District > Allowed pool row and the Studio both use;
##   * `HUDRoot._ready()` mounts the host once, so the action has a listener before
##     the Studio has ever opened.
## Neither path imports a system: the panel reaches the pool through the
## registered `&"parcels"` service and the library through the resolver documented
## in `building_pool_panel.gd`.
##
## While open the card is modal to the pointer: the full-rect root stops input, so
## an outside click cannot reach the district or the world. That click closes the
## card instead. Esc closes it from `_input`, before any `_unhandled_input`
## handler (the creator HUD) can act on the same key.
##
## Focus: the control that opened the card gets it back when the card closes. If
## that control is gone or hidden (the flyout closes after its launch row), focus
## moves to its next valid neighbour, so the keyboard player never loses their
## place.
##
## The card does not outlive the Studio session that opened it: the host listens
## to the registered creator host's `session_unbound` and closes itself.

signal opened()
signal closed()

const SERVICE_KEY := &"building_pool"
const PANEL_LAYER := 41
const OPEN_ACTION := &"building_pool"
const EDGE := 16.0
## The card starts under the creator top bar, which ends at 95 px in design space.
const TOP_INSET := 96.0
## The creator host registers this key; read through the locator so this file
## needs no import of the creator host script.
const CREATOR_HOST_KEY := &"building_creator_hud"

var _root: Control = null
var _panel: BuildingPoolPanel = null
var _registered := false
var _focus_before: Control = null
var _creator_host: Node = null


## The registered host, or null. A caller may reuse it instead of mounting another.
static func find_registered() -> BuildingPoolHost:
	return ServiceLocator.get_service(SERVICE_KEY) as BuildingPoolHost


## Return the registered host, or make one under `anchor` (default: current scene,
## then the tree root). Never returns a host that failed to mount.
static func ensure(anchor: Node = null) -> BuildingPoolHost:
	var existing := find_registered()
	if existing != null:
		return existing
	var parent := _resolve_parent(anchor)
	if parent == null:
		push_warning("BuildingPoolHost.ensure(): no node to mount under.")
		return null
	var host := BuildingPoolHost.new()
	host.name = "BuildingPoolHost"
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
	layer = PANEL_LAYER
	_ensure_root()
	_register()
	if not EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.connect(_on_action_requested)
	if not get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.connect(_on_viewport_resized)
	# The creator host may enter the tree after this host in a test or a rebind.
	_connect_creator_host.call_deferred()
	_on_viewport_resized()


func _exit_tree() -> void:
	if EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.disconnect(_on_action_requested)
	if get_viewport() != null and get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.disconnect(_on_viewport_resized)
	_disconnect_creator_host()
	if _registered:
		ServiceLocator.unregister(SERVICE_KEY, self)
		_registered = false


## Show the panel. `parcels` and `library` are optional overrides; the panel falls
## back to the registered district service and to its own library resolver.
func open_pool(parcels: Object = null, library: Callable = Callable()) -> bool:
	var panel := get_panel()
	if panel == null:
		return false
	_connect_creator_host()
	if not is_open():
		var focused := get_viewport().gui_get_focus_owner()
		_focus_before = focused if focused is Control else null
	panel.open_panel(parcels, library)
	visible = true
	# Modal to the pointer while open: an outside click stops here, never at the
	# district below or the world viewport.
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	layout_for_size(_logical_viewport())
	var close_button := panel.get_close_button()
	if close_button != null:
		close_button.grab_focus()
	opened.emit()
	return true


func close_pool() -> void:
	if _panel != null and is_instance_valid(_panel) and _panel.is_open():
		# The panel emits `closed`, which runs `_finish_close()` once.
		_panel.close_panel()
		return
	_finish_close()


func is_open() -> bool:
	return visible and _panel != null and is_instance_valid(_panel) and _panel.is_open()


## The full-rect control every panel sits on. It stops input while the card is
## open and ignores it while closed, so the district keeps the pointer between
## visits.
func get_root_control() -> Control:
	_ensure_root()
	return _root


func get_panel() -> BuildingPoolPanel:
	_ensure_root()
	if _panel != null and is_instance_valid(_panel):
		return _panel
	_panel = BuildingPoolPanel.new()
	_panel.name = "BuildingPoolPanel"
	_panel.closed.connect(_on_panel_closed)
	# A pin added while the card is open changes its natural height; keep the
	# include controls inside the screen instead of waiting for a reopen.
	_panel.pool_changed.connect(_on_pool_changed)
	_root.add_child(_panel)
	return _panel


## Lay the panel out in design-space units, the same divide-by-canvas-scale rule
## the creator host uses. The entry list scrolls, so a full pool still ends inside
## a 1280 x 720 window.
func layout_for_size(viewport: Vector2) -> void:
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return
	var panel := get_panel()
	if panel == null:
		return
	var width := clampf(viewport.x * 0.34, 340.0, 440.0)
	if viewport.x < 760.0:
		width = maxf(viewport.x - EDGE * 2.0, 300.0)
	# Fit the card to its content, but never past the screen edges.
	var usable := maxf(viewport.y - TOP_INSET - EDGE, 240.0)
	var height := minf(maxf(panel.get_natural_height(), 280.0), usable)
	# Top centre, clear of the right context panel and the bottom-left catalog.
	# TOP_INSET clears the creator top bar on the 1600 x 900 design canvas.
	panel.position = Vector2(maxf((viewport.x - width) * 0.5, EDGE), TOP_INSET)
	panel.size = Vector2(width, height)


func _input(event: InputEvent) -> void:
	# Esc closes the pool before any `_unhandled_input` handler sees it, so the
	# creator HUD or the district cannot also act on the same press.
	if not is_open() or event == null:
		return
	if event.is_action_pressed(&"ui_cancel"):
		close_pool()
		get_viewport().set_input_as_handled()


func _ensure_root() -> void:
	if _root != null and is_instance_valid(_root):
		return
	_root = Control.new()
	_root.name = "BuildingPoolRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.gui_input.connect(_on_root_gui_input)
	add_child(_root)
	visible = false


func _register() -> void:
	var existing := ServiceLocator.get_service(SERVICE_KEY)
	if existing == null or existing == self:
		ServiceLocator.register(SERVICE_KEY, self)
		_registered = true
		return
	push_warning("BuildingPoolHost: '%s' already has a host; this one is passive." % SERVICE_KEY)


func _on_action_requested(action_id: StringName, _target: Object) -> void:
	if action_id != OPEN_ACTION:
		return
	open_pool()


## An outside click lands here because the root stops the pointer. Dismiss the
## card; the event never reaches the district or the world.
func _on_root_gui_input(event: InputEvent) -> void:
	if not is_open() or not (event is InputEventMouseButton):
		return
	var mouse := event as InputEventMouseButton
	if mouse.button_index != MOUSE_BUTTON_LEFT or not mouse.pressed:
		return
	close_pool()
	_root.accept_event()


func _on_pool_changed() -> void:
	if is_open():
		layout_for_size(_logical_viewport())


func _on_panel_closed() -> void:
	_finish_close()


func _finish_close() -> void:
	if not visible:
		return
	visible = false
	if _root != null and is_instance_valid(_root):
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_restore_focus()
	closed.emit()


## Give focus back to the opener when it can still take it. A launch row in the
## flyout is hidden by the time the card closes, so its next valid neighbour is
## the honest fallback instead of a dropped focus owner.
func _restore_focus() -> void:
	var target := _focus_before
	_focus_before = null
	if target == null or not is_instance_valid(target) or not target.is_inside_tree():
		return
	if target.is_visible_in_tree() and target.focus_mode != Control.FOCUS_NONE:
		target.grab_focus()
		return
	# Walk forward until a visible control outside this card takes focus; a control
	# of the closing card is never a valid landing place.
	var next := target.find_next_valid_focus()
	var guard := 0
	while next != null and next != target and guard < 64:
		if next.is_inside_tree() and next.is_visible_in_tree() and not is_ancestor_of(next):
			next.grab_focus()
			return
		next = next.find_next_valid_focus()
		guard += 1


## Close the card when the Studio session that opened it ends (Apply, Close, a
## freed session). Without this the card floats over a live district on layer 41.
func _connect_creator_host() -> void:
	var host := ServiceLocator.get_service(CREATOR_HOST_KEY)
	if host == null or not is_instance_valid(host) or host == _creator_host:
		return
	_disconnect_creator_host()
	if not host.has_signal("session_unbound"):
		return
	_creator_host = host
	if not _creator_host.session_unbound.is_connected(_on_creator_session_unbound):
		_creator_host.session_unbound.connect(_on_creator_session_unbound)


func _disconnect_creator_host() -> void:
	if _creator_host != null and is_instance_valid(_creator_host):
		if _creator_host.session_unbound.is_connected(_on_creator_session_unbound):
			_creator_host.session_unbound.disconnect(_on_creator_session_unbound)
	_creator_host = null


func _on_creator_session_unbound() -> void:
	if _panel != null and is_instance_valid(_panel):
		_panel.clear_template_rows()
	close_pool()


func _on_viewport_resized() -> void:
	if not is_inside_tree():
		return
	layout_for_size(_logical_viewport())


func _logical_viewport() -> Vector2:
	var viewport := get_viewport()
	if viewport == null:
		return Vector2.ZERO
	var physical := Vector2(get_window().size) if get_window() != null else viewport.get_visible_rect().size
	return BuildingCreatorHud.logical_size(physical, viewport.get_final_transform().get_scale())
