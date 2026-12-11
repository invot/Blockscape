class_name MiniMapModule
extends HBoxContainer
## 68 x 68 minimap rising out of the bar's top edge, one row of view controls, and the play / speed pair wired
## to GameClock. Camera calls are duck-typed through WorldRefs so ui/ never imports
## systems/.
##
## P2.3 adds the two layer toggles (parcels, roads) as a narrow strip beside the map
## and the overlay legend chip at the end of the row. The strip stays within the minimap's height, so
## the bar keeps its height; the legend is hidden unless an overlay is active, so an
## unused HUD keeps the width it had.
##
## The small map is too small to read, so resting the pointer on it opens a larger
## copy above the bar (the popover). It pans and picks like the small map, follows
## the layer toggles, and closes when the pointer leaves both.

const CLUSTER_BUTTON := Tokens.VIEW_BUTTON_SIZE
const LAYER_BUTTON := Tokens.VIEW_BUTTON_SIZE
const POPOVER_SIZE := 260.0
const POPOVER_GAP := 8.0
const POPOVER_DELAY_MSEC := 350

var _view: MiniMapView = null
var _view_buttons: Array[IconButton] = []
var _play_button: IconButton = null
var _speed_button: Button = null
var _layer_buttons: Dictionary = {}  ## StringName -> IconButton
var _legend: OverlayLegendChip = null
var _popover: PanelContainer = null
var _popover_view: MiniMapView = null
## Ticks when the pointer came to rest on the small map; -1 while it is elsewhere.
var _hover_since := -1


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_build()
	EventBus.speed_changed.connect(_on_speed_changed)
	_sync_speed()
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
	for layer in _layer_buttons.keys():
		_popover_view.set_layer_visible(layer, _view.is_layer_visible(layer))
	var anchor := _view.get_global_rect()
	var edge := POPOVER_SIZE + 2.0 * Tokens.CONTENT_GAP
	var x := maxf(POPOVER_GAP, anchor.position.x)
	var y := anchor.position.y - POPOVER_GAP - edge - Tokens.BAR_PADDING_V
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


func get_play_button() -> IconButton:
	return _play_button


func get_speed_button() -> Button:
	return _speed_button


func get_view_buttons() -> Array[IconButton]:
	return _view_buttons


func get_layer_button(layer: StringName) -> IconButton:
	return _layer_buttons.get(layer) as IconButton


func get_layer_buttons() -> Array[IconButton]:
	var out: Array[IconButton] = []
	for layer in _layer_buttons:
		var button := _layer_buttons[layer] as IconButton
		if button != null:
			out.append(button)
	return out


func get_legend_chip() -> OverlayLegendChip:
	return _legend


func _build() -> void:
	if _view != null:
		return
	# The map is taller than the bar and rises out of its top edge (user decision
	# 2026-12-10): the holder reserves only the row's height, and the view hangs
	# from its bottom, so the bar stays one 34 px row.
	var holder := Control.new()
	holder.name = "MiniMapHolder"
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.custom_minimum_size = Vector2(Tokens.MINIMAP_SIZE, Tokens.MODE_HEIGHT)
	holder.size_flags_vertical = Control.SIZE_SHRINK_END
	add_child(holder)
	_view = MiniMapView.new()
	_view.name = "MiniMapView"
	holder.add_child(_view)
	_view.custom_minimum_size = Vector2(Tokens.MINIMAP_SIZE, Tokens.MINIMAP_SIZE)
	_view.size = _view.custom_minimum_size
	_view.position = Vector2(0.0, Tokens.MODE_HEIGHT - Tokens.MINIMAP_SIZE)
	_view.mouse_entered.connect(_on_view_mouse_entered)
	_view.mouse_exited.connect(_on_view_mouse_exited)

	# Layers, view controls and the clock share one row of 24 px buttons instead
	# of the stacked 2 x 2 clusters.
	var layers := HBoxContainer.new()
	layers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layers.add_theme_constant_override("separation", 2)
	layers.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(layers)
	_add_layer_button(layers, MiniMapRenderModel.LAYER_PARCELS, &"ti-square", "Parcel layer")
	_add_layer_button(layers, MiniMapRenderModel.LAYER_ROADS, &"ti-road", "Road layer")

	var cluster := HBoxContainer.new()
	cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cluster.add_theme_constant_override("separation", 2)
	cluster.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(cluster)
	_add_view_button(cluster, &"ti-zoom-in", "Zoom in", func() -> void: _camera_call(&"zoom_by", 0.88))
	_add_view_button(cluster, &"ti-zoom-out", "Zoom out", func() -> void: _camera_call(&"zoom_by", 1.14))
	_add_view_button(cluster, &"ti-rotate", "Rotate 45°", func() -> void: _camera_call(&"step_yaw", 1))
	_add_view_button(cluster, &"ti-target-arrow", "Frame district", func() -> void: _camera_call(&"frame", null))

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 2)
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	controls.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(controls)

	_play_button = IconButton.new()
	controls.add_child(_play_button)
	_play_button.custom_minimum_size = Vector2(CLUSTER_BUTTON, CLUSTER_BUTTON)
	_play_button.setup(&"ti-square", "Pause", 13.0)
	# The mock fills the play button ink with a white glyph (skill 07 §1), unlike
	# the pearl view buttons around it.
	for state in ["normal", "hover", "pressed"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Tokens.INK_900
		box.set_corner_radius_all(8)
		_play_button.add_theme_stylebox_override(state, box)
	_play_button.set_tint(Tokens.PEARL_0)
	_play_button.pressed.connect(_on_play_pressed)

	_speed_button = Button.new()
	_speed_button.focus_mode = Control.FOCUS_NONE
	_speed_button.tooltip_text = "Cycle speed"
	_speed_button.text = "1×"
	_speed_button.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	controls.add_child(_speed_button)
	_speed_button.custom_minimum_size = Vector2(30, CLUSTER_BUTTON)
	_speed_button.pressed.connect(_on_speed_pressed)

	_legend = OverlayLegendChip.new()
	_legend.name = "OverlayLegend"
	_legend.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(_legend)


func _add_view_button(
	parent: HBoxContainer, icon_name: StringName, tooltip: String, action: Callable
) -> void:
	var button := IconButton.new()
	parent.add_child(button)
	button.custom_minimum_size = Vector2(CLUSTER_BUTTON, CLUSTER_BUTTON)
	button.setup(icon_name, tooltip, 13.0)
	button.pressed.connect(action)
	_view_buttons.append(button)


func _add_layer_button(
	parent: HBoxContainer, layer: StringName, icon_name: StringName, tooltip: String
) -> void:
	var button := IconButton.new()
	parent.add_child(button)
	button.custom_minimum_size = Vector2(LAYER_BUTTON, LAYER_BUTTON)
	button.setup(icon_name, tooltip, 12.0)
	button.toggle_mode = true
	button.set_toggle_style(Tokens.BLUE_100, 6)
	button.set_pressed_no_signal(_view.is_layer_visible(layer))
	button.toggled.connect(_on_layer_toggled.bind(layer))
	_layer_buttons[layer] = button


func _on_layer_toggled(pressed: bool, layer: StringName) -> void:
	if _view != null:
		_view.set_layer_visible(layer, pressed)
	if _popover_view != null:
		_popover_view.set_layer_visible(layer, pressed)


func _on_play_pressed() -> void:
	GameClock.toggle_pause()


func _on_speed_pressed() -> void:
	GameClock.cycle_speed()


func _on_speed_changed(_speed_index: int, _paused: bool) -> void:
	_sync_speed()


func _sync_speed() -> void:
	if _play_button == null or _speed_button == null:
		return
	var index := GameClock.get_speed_index()
	var paused := index == 0
	_speed_button.text = "%d×" % index
	_speed_button.add_theme_color_override(
		"font_color", Tokens.TEXT_400 if paused else Tokens.TEXT_900
	)
	_play_button.set_icon_name(&"ti-player-play-filled" if paused else &"ti-square")
	_play_button.tooltip_text = "Play" if paused else "Pause"
	_play_button.refresh_tint()


## Null-safe: the HUD can be instantiated without Main (tests, tools).
func _camera() -> Camera3D:
	var refs := WorldRefs.current
	if refs == null or not is_instance_valid(refs):
		return null
	return refs.camera


func _camera_call(method: StringName, argument: Variant) -> void:
	var camera := _camera()
	if camera == null or not camera.has_method(method):
		return
	camera.call(method, argument)
