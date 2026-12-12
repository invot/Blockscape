class_name OverlayLegendChip
extends GlassPanel
## The map legend (P2.3 items 2 and 4): a pill beside the minimap that names the
## overlay currently on screen. With a provider heatmap the pill carries a small
## swatch of that texture; a provider that draws its own canvas keeps a live dot; a
## provider that answers neither says "no data yet" instead of pretending. No active
## overlay hides the whole chip.
##
## It reads `OverlayService` only, so it needs no domain knowledge and shows whichever
## provider is live — including one registered after the HUD was built.

const CHIP_HEIGHT := 26.0
const SWATCH_SIZE := 14.0
const DOT_SIZE := 8.0

var _swatch: TextureRect = null
var _dot: Panel = null
var _label: Label = null
var _state: Label = null
var _overlay_id := &""
var _heatmap: Texture2D = null
var _draws := false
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
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	sync()
	set_process(true)


func _exit_tree() -> void:
	if EventBus.overlay_toggled.is_connected(_on_overlay_toggled):
		EventBus.overlay_toggled.disconnect(_on_overlay_toggled)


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

## Re-read the active overlay. Idempotent, cheap, and the only place the chip's
## content is decided.
func sync() -> void:
	if not _built:
		return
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
	var dot_style := StyleBoxFlat.new()
	dot_style.bg_color = Tokens.TEXT_400
	dot_style.set_corner_radius_all(Tokens.R_PILL)
	_dot.add_theme_stylebox_override("panel", dot_style)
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

	_state = Label.new()
	_state.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_state.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_state.add_theme_color_override("font_color", Tokens.TEXT_400)
	_state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_state)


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
