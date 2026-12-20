class_name OverlayLegendChip
extends GlassPanel
## The map legend (P2.3 items 2 and 4): a pill beside the minimap that names the
## overlay currently on screen. With a provider heatmap the pill carries a small
## swatch of that texture; a provider that draws its own canvas keeps a live dot; a
## provider that answers neither says "no data yet" instead of pretending. No active
## overlay hides the whole chip.
##
## UX2.5 adds the colour key: the ramp bar and the chip's dot take their colours
## from `GameSettings.palette_colors()` for the active `access/palette`, and update
## on `EventBus.setting_changed`. The ramp carries `Low` / `High` labels and a
## pattern at each end, so it stays readable without colour.
##
## It reads `OverlayService` only, so it needs no domain knowledge and shows whichever
## provider is live — including one registered after the HUD was built.

const CHIP_HEIGHT := 26.0
const SWATCH_SIZE := 14.0
const DOT_SIZE := 8.0

var _swatch: TextureRect = null
var _dot: Panel = null
var _dot_style: StyleBoxFlat = null
var _label: Label = null
var _state: Label = null
var _ramp: OverlayRampBar = null
var _low_label: Label = null
var _high_label: Label = null
var _overlay_id := &""
var _heatmap: Texture2D = null
var _draws := false
var _palette: StringName = OverlayCatalog.DEFAULT_PALETTE
var _built := false
var _poll_accumulator := 0.0
## Draw the overlay's name. The view panel turns it off: its overlay dropdown already
## names the overlay, and the user's rule is no repeated labels (HUD v2 §1).
var show_name := true


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.R_PILL)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.y = CHIP_HEIGHT
	_build()
	_palette = OverlayCatalog.active_palette()
	_apply_palette()
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	EventBus.setting_changed.connect(_on_setting_changed)
	sync()
	set_process(true)


func _exit_tree() -> void:
	if EventBus.overlay_toggled.is_connected(_on_overlay_toggled):
		EventBus.overlay_toggled.disconnect(_on_overlay_toggled)
	if EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.disconnect(_on_setting_changed)


func _process(delta: float) -> void:
	poll(delta)


## Contract §5c lets get_heatmap() answer null until a provider has data, and no
## signal says when that changes. Re-sync on the same 2 Hz beat the picker and the
## strip use, so a heatmap that arrives late appears without a toggle off/on.
## Public so the tests can step it without waiting on wall-clock time.
func poll(delta: float) -> void:
	_poll_accumulator += delta
	if _poll_accumulator < OverlayCatalog.POLL_SECONDS:
		return
	_poll_accumulator = 0.0
	sync()


# --- public surface ---------------------------------------------------------

## Re-read the active overlay and the active palette. Idempotent, cheap, and the
## only place the chip's content is decided.
func sync() -> void:
	if not _built:
		return
	_refresh_palette_from_settings()
	_apply_palette()
	_overlay_id = _active_overlay_id()
	if _overlay_id == &"":
		visible = false
		_heatmap = null
		_draws = false
		_label.text = ""
		_state.text = ""
		_apply_heatmap()
		return

	visible = true
	var state := OverlayCatalog.state(_overlay_id)
	_label.text = OverlayService.get_label(_overlay_id)
	_label.visible = show_name
	_heatmap = OverlayService.get_heatmap(_overlay_id)
	_draws = bool(state.get("draws", false)) and _heatmap == null
	var has_data := _heatmap != null or _draws
	_state.text = "" if has_data else "no data yet"
	_state.visible = not has_data
	var info_overlay := OverlayService.get_group(_overlay_id) == OverlayCatalog.GROUP_INFO
	_ramp.visible = info_overlay
	_low_label.visible = info_overlay
	_high_label.visible = info_overlay
	_apply_heatmap()


func get_overlay_id() -> StringName:
	return _overlay_id


func get_legend_text() -> String:
	return _label.text if _label != null else ""


func get_state_text() -> String:
	return _state.text if _state != null else ""


func get_swatch_texture() -> Texture2D:
	return _heatmap


func is_showing_data() -> bool:
	return _overlay_id != &"" and (_heatmap != null or _draws)


func get_palette() -> StringName:
	return _palette


func get_ramp_bar() -> OverlayRampBar:
	return _ramp


## The low / middle / high ramp colours for the active palette.
func get_ramp_colors() -> Array[Color]:
	return _ramp.get_colors() if _ramp != null else []


func get_ramp_low_text() -> String:
	return _low_label.text if _low_label != null else ""


func get_ramp_high_text() -> String:
	return _high_label.text if _high_label != null else ""


func get_ramp_patterns() -> Array[StringName]:
	return _ramp.get_patterns() if _ramp != null else []


func get_dot_color() -> Color:
	return _dot_style.bg_color if _dot_style != null else Tokens.TEXT_400


# --- rendering --------------------------------------------------------------

func _build() -> void:
	if _built:
		return
	_built = true

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 3)
	margin.add_theme_constant_override("margin_bottom", 3)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)

	_swatch = TextureRect.new()
	_swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_swatch.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_swatch.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_swatch.custom_minimum_size = Vector2(SWATCH_SIZE, SWATCH_SIZE)
	_swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_swatch.visible = false
	row.add_child(_swatch)

	_dot = Panel.new()
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot.custom_minimum_size = Vector2(DOT_SIZE, DOT_SIZE)
	_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dot_style = StyleBoxFlat.new()
	_dot_style.bg_color = Tokens.TEXT_400
	_dot_style.set_corner_radius_all(Tokens.R_PILL)
	_dot.add_theme_stylebox_override("panel", _dot_style)
	row.add_child(_dot)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_label.add_theme_color_override("font_color", Tokens.TEXT_900)
	_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# clip_text makes a Label report a 1 px minimum width, which would clip every
	# name to nothing in an HBox; the explicit width bounds a long provider label.
	_label.custom_minimum_size.x = 68.0
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_label.clip_text = true
	row.add_child(_label)

	_low_label = _end_label(OverlayCatalog.RAMP_LOW_LABEL)
	row.add_child(_low_label)

	_ramp = OverlayRampBar.new()
	_ramp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_ramp)

	_high_label = _end_label(OverlayCatalog.RAMP_HIGH_LABEL)
	row.add_child(_high_label)

	_state = Label.new()
	_state.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_state.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_state.add_theme_color_override("font_color", Tokens.TEXT_400)
	_state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_state)


func _end_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	label.add_theme_color_override("font_color", Tokens.TEXT_500)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


func _refresh_palette_from_settings() -> void:
	if GameSettings.current == null or not is_instance_valid(GameSettings.current):
		return
	_palette = OverlayCatalog.active_palette()


func _apply_palette() -> void:
	if _ramp == null:
		return
	var colors := OverlayCatalog.ramp_colors(_palette)
	_ramp.set_colors(colors)
	if _dot_style != null:
		_dot_style.bg_color = colors[1] if colors.size() > 1 else Tokens.TEXT_400


func _apply_heatmap() -> void:
	if _swatch == null or _dot == null:
		return
	_swatch.texture = _heatmap
	_swatch.visible = _heatmap != null
	_dot.visible = _heatmap == null


## The info overlay wins the legend when both groups are on: the info field is the
## one the player switched on to read the block, grids is scaffolding.
func _active_overlay_id() -> StringName:
	var active := OverlayService.get_active()
	var fallback := &""
	for id in active:
		if OverlayService.get_group(id) == OverlayCatalog.GROUP_INFO:
			return id
		if fallback == &"":
			fallback = id
	return fallback


func _on_overlay_toggled(_overlay_id: StringName, _enabled: bool) -> void:
	sync()


func _on_setting_changed(key: StringName, value: Variant) -> void:
	if key != OverlayCatalog.PALETTE_KEY:
		return
	var next := &""
	if value is StringName:
		next = value as StringName
	elif value is String:
		next = StringName(value)
	if next == &"":
		return
	_palette = next
	_apply_palette()
