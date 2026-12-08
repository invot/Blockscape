class_name IconButton
extends Button
## Square icon button. The Tabler glyph is tinted through icon_tint.gdshader because
## modulate cannot lighten a black SVG. Tint follows disabled, so call refresh_tint()
## after setting `disabled` from code.

const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const DEFAULT_SIZE := 30
const DEFAULT_ICON := 18.0

var _icon_rect: TextureRect = null
var _material: ShaderMaterial = null
var _base_tint := Tokens.INK_700
var _icon_px := DEFAULT_ICON
var _flip := false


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


func set_flip_h(value: bool) -> void:
	_flip = value
	_layout()


func set_tint(color: Color) -> void:
	_base_tint = color
	refresh_tint()


## Re-apply the tint for the current disabled state.
func refresh_tint() -> void:
	if _material == null:
		return
	_material.set_shader_parameter("tint", Tokens.TEXT_400 if disabled else _base_tint)


func get_icon_rect() -> TextureRect:
	return _icon_rect


func get_tint() -> Color:
	return Tokens.TEXT_400 if disabled else _base_tint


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
	_icon_rect.position = ((size - _icon_rect.size) * 0.5).floor()
	_icon_rect.flip_h = _flip
