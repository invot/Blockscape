class_name MiniMapModule
extends HBoxContainer
## The 140 x 140 minimap at the left end of the bottom panel (HUD v2 §8.2), map only.
## Its layer toggles, the camera buttons and the legend live in the view panel; the
## clock lives in the money panel.
##
## UX2.4: the map fills the space the bottom panel gives this module (it expands
## with its holder instead of staying a fixed chip) and carries the tooltip
## "Map: click to move the view".
##
## The small map is too small to read, so resting the pointer on it opens a larger
## copy above the bar (the popover). It pans and picks like the small map, follows
## the layer toggles, and closes when the pointer leaves both.

const POPOVER_SIZE := 260.0
const POPOVER_GAP := 8.0
const POPOVER_DELAY_MSEC := 350

var _view: MiniMapView = null
var _popover: PanelContainer = null
var _popover_view: MiniMapView = null
## Ticks when the pointer came to rest on the small map; -1 while it is elsewhere.
var _hover_since := -1


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	tooltip_text = MiniMapView.TOOLTIP_TEXT
	_build()
	visibility_changed.connect(_on_visibility_changed)
	set_process(true)


func _process(_delta: float) -> void:
	if _hover_since < 0 or is_map_popover_open():
		return
	if Time.get_ticks_msec() - _hover_since >= POPOVER_DELAY_MSEC:
		open_map_popover()


# --- popover -------------------------------------------------------------------

func is_map_popover_open() -> bool:
	return _popover != null and _popover.visible


func get_popover_view() -> MiniMapView:
	return _popover_view


## Show the large map above the small one. Public for tests and a future hotkey.
func open_map_popover() -> void:
	_build_popover()
	if not is_visible_in_tree():
		return
	for layer in [
		MiniMapRenderModel.LAYER_PARCELS,
		MiniMapRenderModel.LAYER_COMMUNITIES,
		MiniMapRenderModel.LAYER_ROADS,
		MiniMapRenderModel.LAYER_BUILDINGS,
	]:
		_popover_view.set_layer_visible(layer, _view.is_layer_visible(layer))
	var anchor := _view.get_global_rect()
	var edge := POPOVER_SIZE + 2.0 * Tokens.CONTENT_GAP
	var x := maxf(POPOVER_GAP, anchor.position.x)
	var y := anchor.position.y - POPOVER_GAP - edge
	_popover.global_position = Vector2(x, maxf(POPOVER_GAP, y))
	_popover.visible = true
	_popover_view.refresh_world()
	_popover_view.set_process(true)


func close_map_popover() -> void:
	_hover_since = -1
	if _popover == null:
		return
	_popover.visible = false
	_popover_view.set_process(false)


func _build_popover() -> void:
	if _popover != null:
		return
	_popover = PanelContainer.new()
	_popover.name = "MapPopover"
	# Out of the bar's row layout, drawn over the world like a tooltip.
	_popover.top_level = true
	_popover.z_index = 10
	_popover.mouse_filter = Control.MOUSE_FILTER_STOP
	_popover.visible = false
	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, Tokens.CONTENT_GAP)
	_popover.add_child(pad)
	_popover_view = MiniMapView.new()
	_popover_view.name = "MiniMapPopoverView"
	pad.add_child(_popover_view)
	add_child(_popover)
	_popover_view.custom_minimum_size = Vector2(POPOVER_SIZE, POPOVER_SIZE)
	_popover_view.set_process(false)
	_popover.mouse_exited.connect(_close_if_pointer_left, CONNECT_DEFERRED)
	_popover_view.mouse_exited.connect(_close_if_pointer_left, CONNECT_DEFERRED)


func _on_view_mouse_entered() -> void:
	_hover_since = Time.get_ticks_msec()


func _on_view_mouse_exited() -> void:
	_hover_since = -1
	_close_if_pointer_left.call_deferred()


func _close_if_pointer_left() -> void:
	if not is_map_popover_open():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var pointer := get_global_mouse_position()
	var small := _view.get_global_rect().grow(2.0)
	# The strip between the small map and the popover keeps it open on the way up.
	var bridge := Rect2(
		Vector2(small.position.x, _popover.get_global_rect().end.y),
		Vector2(small.size.x, maxf(0.0, small.position.y - _popover.get_global_rect().end.y))
	)
	if small.has_point(pointer) or bridge.has_point(pointer) or _popover.get_global_rect().has_point(pointer):
		return
	close_map_popover()


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		close_map_popover()


func get_view() -> MiniMapView:
	return _view


## The map's layers. The view panel owns the parcel and road toggles; the map
## and its popover follow them.
func set_layer_visible(layer: StringName, on: bool) -> void:
	if _view != null:
		_view.set_layer_visible(layer, on)
	if _popover_view != null:
		_popover_view.set_layer_visible(layer, on)


func is_layer_visible(layer: StringName) -> bool:
	return _view != null and _view.is_layer_visible(layer)


func _build() -> void:
	if _view != null:
		return
	# Map only (HUD v2 §8.2): the camera buttons moved to the view panel, the clock
	# to the money panel. The map fills the space the bottom panel gives the module.
	var holder := Control.new()
	holder.name = "MiniMapHolder"
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.custom_minimum_size = Vector2(Tokens.MAP_SIZE, Tokens.MAP_SIZE)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(holder)
	_view = MiniMapView.new()
	_view.name = "MiniMapView"
	holder.add_child(_view)
	_view.custom_minimum_size = Vector2(Tokens.MAP_SIZE, Tokens.MAP_SIZE)
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.size = holder.custom_minimum_size
	holder.resized.connect(_sync_view_size)
	_view.mouse_entered.connect(_on_view_mouse_entered)
	_view.mouse_exited.connect(_on_view_mouse_exited)


## The map fills the holder whatever height the bottom panel gives it.
func _sync_view_size() -> void:
	if _view == null or _view.get_parent() == null:
		return
	var holder := _view.get_parent() as Control
	if holder == null or holder.size.x <= 0.0 or holder.size.y <= 0.0:
		return
	_view.position = Vector2.ZERO
	_view.size = holder.size
