class_name IconButton
extends Button
## Square icon button. The Tabler glyph is tinted through icon_tint.gdshader because
## modulate cannot lighten a black SVG. Tint follows disabled and, in toggle style,
## button_pressed, so call refresh_tint() after setting either from code.

const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const DEFAULT_SIZE := 30
const DEFAULT_ICON := 18.0
## Optional short text label beside the glyph (ToolStrip shows these when the row
## has room, UX2.1).
const CAPTION_PAD_H := 8
const CAPTION_GAP := 5

var _icon_rect: TextureRect = null
var _material: ShaderMaterial = null
var _base_tint := Tokens.INK_700
var _icon_px := DEFAULT_ICON
var _flip := false
var _toggle_style := false
var _toggle_tint := Tokens.INK_900
var _caption: Label = null
var _caption_text := ""
var _caption_shown := false
var _compact_min := Vector2.ZERO


func _ready() -> void:
	custom_minimum_size = Vector2(DEFAULT_SIZE, DEFAULT_SIZE)
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_build()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout()


## icon_name accepts "ti-rotate" or "rotate"; missing names fall back to circle-dot.
func setup(icon_name: StringName, tooltip: String = "", icon_px: float = DEFAULT_ICON) -> void:
	_icon_px = icon_px
	tooltip_text = tooltip
	_build()
	_icon_rect.texture = Icons.get_icon(icon_name)
	_layout()
	refresh_tint()


func set_icon_name(icon_name: StringName) -> void:
	_build()
	_icon_rect.texture = Icons.get_icon(icon_name)


## Give the button a short text label beside its glyph. Hidden until
## set_caption_visible(true); the compact minimum size is remembered so hiding
## the label returns the button to its square hit box.
func set_caption(text: String) -> void:
	_caption_text = text
	_ensure_caption()
	_caption.text = text
	if _caption_shown:
		_apply_caption()


func set_caption_visible(value: bool) -> void:
	if _caption == null:
		return
	if value == _caption_shown:
		return
	if _compact_min == Vector2.ZERO:
		_compact_min = custom_minimum_size if custom_minimum_size.x > 0.0 else Vector2(DEFAULT_SIZE, DEFAULT_SIZE)
	_caption_shown = value
	_apply_caption()


func is_caption_visible() -> bool:
	return _caption != null and _caption_shown


func get_caption_text() -> String:
	return _caption_text


func _ensure_caption() -> void:
	if _caption != null:
		return
	_caption = Label.new()
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	_caption.add_theme_color_override("font_color", Tokens.TEXT_900)
	_caption.visible = false
	add_child(_caption)


func _apply_caption() -> void:
	if _caption == null:
		return
	_caption.visible = _caption_shown
	if _caption_shown:
		var text_width := ceilf(_caption.get_minimum_size().x)
		custom_minimum_size = Vector2(
			CAPTION_PAD_H + _icon_px + CAPTION_GAP + text_width + CAPTION_PAD_H,
			_compact_min.y
		)
	else:
		custom_minimum_size = _compact_min
	_layout()
	update_minimum_size()


func set_flip_h(value: bool) -> void:
	_flip = value
	_layout()


## A toggle-mode icon button needs a visible on state. The default Button styles
## carry text margins, so a 25 px square would grow; these boxes are flat and
## transparent until pressed, and the glyph inks on press.
func set_toggle_style(
	active_bg: Color = Tokens.BLUE_100,
	radius: int = 8,
	active_tint: Color = Tokens.INK_900
) -> void:
	_toggle_style = true
	_toggle_tint = active_tint
	add_theme_stylebox_override("normal", _flat_box(Color(1, 1, 1, 0), radius))
	add_theme_stylebox_override("hover", _flat_box(Tokens.PEARL_100, radius))
	add_theme_stylebox_override("pressed", _flat_box(active_bg, radius))
	add_theme_stylebox_override("hover_pressed", _flat_box(active_bg, radius))
	add_theme_stylebox_override("disabled", _flat_box(Color(1, 1, 1, 0), radius))
	if not toggled.is_connected(_on_toggle_tint):
		toggled.connect(_on_toggle_tint)
	_on_toggle_tint(button_pressed)


func _flat_box(color: Color, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(0)
	return box


func _on_toggle_tint(_pressed: bool) -> void:
	if not _toggle_style:
		return
	refresh_tint()


func set_tint(color: Color) -> void:
	_base_tint = color
	refresh_tint()


## Re-apply the tint for the current disabled and pressed state.
func refresh_tint() -> void:
	if _material == null:
		return
	_material.set_shader_parameter("tint", get_tint())


func get_icon_rect() -> TextureRect:
	return _icon_rect


## The colour this button paints right now. A toggle-style button derives it from
## button_pressed, so a service-driven unpress (set_pressed_no_signal) cannot leave
## the pressed ink behind; refresh_tint() only repaints from here.
func get_tint() -> Color:
	if disabled:
		return Tokens.TEXT_400
	if _toggle_style:
		return _toggle_tint if button_pressed else Tokens.INK_700
	return _base_tint


func has_toggle_style() -> bool:
	return _toggle_style


func _build() -> void:
	if _icon_rect != null:
		return
	_icon_rect = TextureRect.new()
	_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The SVG imports at 48 px; without this every button would draw 48 px.
	_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_material = ShaderMaterial.new()
	_material.shader = ICON_TINT
	_material.set_shader_parameter("tint", _base_tint)
	_icon_rect.material = _material
	add_child(_icon_rect)
	_layout()


func _layout() -> void:
	if _icon_rect == null:
		return
	_icon_rect.size = Vector2(_icon_px, _icon_px)
	_icon_rect.flip_h = _flip
	if _caption_shown and _caption != null:
		_icon_rect.position = Vector2(CAPTION_PAD_H, floorf((size.y - _icon_px) * 0.5))
		var caption_size := _caption.get_minimum_size()
		_caption.position = Vector2(
			CAPTION_PAD_H + _icon_px + CAPTION_GAP,
			floorf((size.y - caption_size.y) * 0.5)
		)
		_caption.size = Vector2(maxf(size.x - _caption.position.x - CAPTION_PAD_H, 0.0), caption_size.y)
		return
	_icon_rect.position = ((size - _icon_rect.size) * 0.5).floor()
