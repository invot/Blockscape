class_name ViewPanel
extends GlassPanel
## Docked into the top-left corner (HUD v2 §1, §8.2): what the player is looking at
## and the ways to change it.
##   breadcrumb   the district name (opens the district overview) and, while a
##                community is selected, "› <community name>"
##   overlay      a dropdown button naming the active overlay ("No overlay"); it opens
##                the OverlayPicker docked under this panel
##   legend       the overlay legend chip (swatch and state, not the name the dropdown
##                already shows), hidden while no overlay is on
##   view         zoom, rotate, frame and the minimap's two layer toggles (these sat
##                on the minimap before)
## Camera calls are duck-typed through WorldRefs, so ui/ never imports systems/.

signal overview_requested()
signal overlay_menu_toggled(open: bool)

const COMMUNITY_KIND := &"community"
const NO_OVERLAY := "No overlay"
const CRUMB_SEPARATOR := "›"

var _district: Button = null
var _crumb_separator: Label = null
var _community: Label = null
var _overlay_button: Button = null
var _legend: OverlayLegendChip = null
var _view_buttons: Array[IconButton] = []
var _layer_buttons: Dictionary = {}  ## StringName -> IconButton
var _map: MiniMapModule = null
var _menu_open := false
var _community_name := ""


func _ready() -> void:
	super._ready()
	set_corner_radii(0, 0, Tokens.DOCK_RADIUS, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	EventBus.selection_changed.connect(_on_selection_changed)
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	refresh()


func _exit_tree() -> void:
	if EventBus.selection_changed.is_connected(_on_selection_changed):
		EventBus.selection_changed.disconnect(_on_selection_changed)
	if EventBus.overlay_toggled.is_connected(_on_overlay_toggled):
		EventBus.overlay_toggled.disconnect(_on_overlay_toggled)


func refresh() -> void:
	if _district == null:
		return
	_district.text = GameState.district_name
	var has_community := not _community_name.is_empty()
	_crumb_separator.visible = has_community
	_community.visible = has_community
	_community.text = _community_name
	_overlay_button.text = "%s ▾" % get_overlay_label()


## The minimap whose layers the two layer toggles drive.
func bind_map(map: MiniMapModule) -> void:
	_map = map
	for layer in _layer_buttons:
		var button := _layer_buttons[layer] as IconButton
		button.set_pressed_no_signal(_map != null and _map.is_layer_visible(layer))
		button.refresh_tint()


# --- breadcrumb ---------------------------------------------------------------

func get_breadcrumb_text() -> String:
	if _district == null:
		return ""
	if _community_name.is_empty():
		return _district.text
	return "%s %s %s" % [_district.text, CRUMB_SEPARATOR, _community_name]


func get_district_button() -> Button:
	return _district


## Show a community in the breadcrumb ("" clears it). The selection signal calls
## this; tests and the planner may too.
func set_community_name(value: String) -> void:
	_community_name = value
	refresh()


# --- overlay menu -------------------------------------------------------------

## The active overlay's player label, or "No overlay".
func get_overlay_label() -> String:
	var active := OverlayService.get_active()
	for id in active:
		if StringName(id) != &"grids":
			return OverlayCatalog.label(StringName(id))
	if not active.is_empty():
		return OverlayCatalog.label(StringName(active[0]))
	return NO_OVERLAY


func get_overlay_button() -> Button:
	return _overlay_button


func is_overlay_menu_open() -> bool:
	return _menu_open


func set_overlay_menu_open(open: bool) -> void:
	if _menu_open == open:
		return
	_menu_open = open
	if _overlay_button != null:
		_overlay_button.set_pressed_no_signal(open)
	overlay_menu_toggled.emit(open)


func toggle_overlay_menu() -> void:
	set_overlay_menu_open(not _menu_open)


# --- view ---------------------------------------------------------------------

func get_legend_chip() -> OverlayLegendChip:
	return _legend


func get_view_buttons() -> Array[IconButton]:
	return _view_buttons


func get_layer_button(layer: StringName) -> IconButton:
	return _layer_buttons.get(layer) as IconButton


func get_layer_buttons() -> Array[IconButton]:
	var out: Array[IconButton] = []
	for layer in _layer_buttons:
		out.append(_layer_buttons[layer] as IconButton)
	return out


# --- build --------------------------------------------------------------------

func _build() -> void:
	if _district != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", Tokens.TOP_PAD_H)
	margin.add_theme_constant_override("margin_right", Tokens.TOP_PAD_H)
	margin.add_theme_constant_override("margin_top", Tokens.TOP_PAD_V)
	margin.add_theme_constant_override("margin_bottom", Tokens.TOP_PAD_V)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", Tokens.TOP_GAP)
	margin.add_child(row)

	_district = Button.new()
	_district.name = "District"
	_district.flat = true
	_district.focus_mode = Control.FOCUS_NONE
	_district.tooltip_text = "District overview"
	_district.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_district.add_theme_font_size_override("font_size", Tokens.FS_LABEL)
	_district.add_theme_color_override("font_color", Tokens.TEXT_900)
	_district.add_theme_color_override("font_hover_color", Tokens.BLUE_600)
	_district.pressed.connect(func() -> void: overview_requested.emit())
	row.add_child(_district)

	_crumb_separator = _caption(CRUMB_SEPARATOR, Tokens.TEXT_400)
	row.add_child(_crumb_separator)
	_community = _caption("", Tokens.TEXT_900)
	_community.add_theme_font_size_override("font_size", Tokens.FS_LABEL)
	row.add_child(_community)

	row.add_child(_divider())

	_overlay_button = Button.new()
	_overlay_button.name = "OverlayDropdown"
	_overlay_button.toggle_mode = true
	_overlay_button.focus_mode = Control.FOCUS_NONE
	_overlay_button.theme_type_variation = &"PillButton"
	_overlay_button.tooltip_text = "Data overlays"
	_overlay_button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_overlay_button.custom_minimum_size = Vector2(0, Tokens.TOP_BUTTON)
	_overlay_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_overlay_button.toggled.connect(func(on: bool) -> void: set_overlay_menu_open(on))
	row.add_child(_overlay_button)

	_legend = OverlayLegendChip.new()
	_legend.name = "OverlayLegend"
	_legend.show_name = false
	_legend.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_legend)

	row.add_child(_divider())

	_add_view_button(row, &"ti-zoom-in", ShortcutText.with_key("Zoom in", &"camera_zoom_in"), func() -> void: _camera_call(&"zoom_by", 0.88))
	_add_view_button(row, &"ti-zoom-out", ShortcutText.with_key("Zoom out", &"camera_zoom_out"), func() -> void: _camera_call(&"zoom_by", 1.14))
	_add_view_button(row, &"ti-rotate", ShortcutText.with_key("Rotate 45°", &"camera_yaw_left"), func() -> void: _camera_call(&"step_yaw", 1))
	_add_view_button(row, &"ti-target-arrow", ShortcutText.with_key("Frame selection", &"camera_frame"), func() -> void: _camera_call(&"frame", null))
	_add_layer_button(row, MiniMapRenderModel.LAYER_PARCELS, &"ti-square", "Map parcels")
	_add_layer_button(row, MiniMapRenderModel.LAYER_ROADS, &"ti-road", "Map roads")


func _caption(text: String, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	label.add_theme_color_override("font_color", color)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


func _divider() -> ColorRect:
	var divider := ColorRect.new()
	divider.color = Tokens.LINE_STRONG
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.custom_minimum_size = Vector2(1, 20)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return divider


func _add_view_button(
	parent: HBoxContainer, icon_name: StringName, tooltip: String, action: Callable
) -> void:
	var button := IconButton.new()
	parent.add_child(button)
	button.custom_minimum_size = Vector2(Tokens.TOP_BUTTON, Tokens.TOP_BUTTON)
	button.setup(icon_name, tooltip, 14.0)
	button.pressed.connect(action)
	_view_buttons.append(button)


func _add_layer_button(
	parent: HBoxContainer, layer: StringName, icon_name: StringName, tooltip: String
) -> void:
	var button := IconButton.new()
	parent.add_child(button)
	button.custom_minimum_size = Vector2(Tokens.TOP_BUTTON, Tokens.TOP_BUTTON)
	button.setup(icon_name, tooltip, 13.0)
	button.toggle_mode = true
	button.set_toggle_style(Tokens.BLUE_100, 6)
	button.set_pressed_no_signal(true)
	button.toggled.connect(_on_layer_toggled.bind(layer))
	_layer_buttons[layer] = button


func _on_layer_toggled(pressed: bool, layer: StringName) -> void:
	if _map != null:
		_map.set_layer_visible(layer, pressed)


func _camera_call(method: StringName, argument: Variant) -> void:
	var refs := WorldRefs.current
	if refs == null or not is_instance_valid(refs) or refs.camera == null:
		return
	if not refs.camera.has_method(method):
		return
	refs.camera.call(method, argument)


# --- signals ------------------------------------------------------------------

## A community selection names itself in the breadcrumb; anything else clears it.
func _on_selection_changed(target: Object) -> void:
	var community := ""
	if target != null and is_instance_valid(target) and target.has_method("get_inspect_kind"):
		if StringName(str(target.call("get_inspect_kind"))) == COMMUNITY_KIND \
				and target.has_method("get_inspect_title"):
			community = str(target.call("get_inspect_title"))
	set_community_name(community)


func _on_overlay_toggled(_overlay_id: StringName, _enabled: bool) -> void:
	refresh()
