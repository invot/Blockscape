class_name ToolTile
extends Control
## 92 x 82 tool tile: icon, label, selected state; emits pressed(id).
## The icon uses a tint shader because the SVGs are black and modulate cannot lighten.

signal pressed(id: StringName)

const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")

var id: StringName = &""
var selected := false

var _label_text := ""
var _icon: Texture2D = null
var _icon_rect: TextureRect = null
var _icon_material: ShaderMaterial = null
var _label: Label = null
var _box: StyleBoxFlat = null
var _hovered := false


func _ready() -> void:
	custom_minimum_size = Vector2(Tokens.TOOL_TILE_W, Tokens.TOOL_TILE_H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_box = StyleBoxFlat.new()
	_box.set_corner_radius_all(Tokens.TOOL_TILE_RADIUS)
	_box.border_color = Tokens.LINE
	_box.set_border_width_all(1)

	_icon_rect = TextureRect.new()
	_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The 48 px SVG import must not force a 48 px icon inside a 20 px slot.
	_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon_material = ShaderMaterial.new()
	_icon_material.shader = ICON_TINT
	_icon_rect.material = _icon_material
	add_child(_icon_rect)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	add_child(_label)

	resized.connect(_layout)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	_apply()
	_layout()


func setup(tile_id: StringName, text: String, icon_name: StringName) -> void:
	id = tile_id
	_label_text = text
	_icon = Icons.get_icon(icon_name)
	_apply()
	_layout()


func set_selected(value: bool) -> void:
	selected = value
	_apply()
	queue_redraw()


## The fill this tile paints right now (pressed = ink, hover = white, else pearl).
## Public so the drawer test can assert the pressed rendering, not only the flag.
func get_background_color() -> Color:
	return _background()


func activate() -> void:
	pressed.emit(id)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			activate()
			accept_event()


func _draw() -> void:
	if _box == null:
		return
	_box.bg_color = _background()
	draw_style_box(_box, Rect2(Vector2.ZERO, size))


func _background() -> Color:
	if selected:
		return Tokens.INK_900
	if _hovered:
		return Tokens.PEARL_0
	return Tokens.PEARL_100


func _on_hover(value: bool) -> void:
	_hovered = value
	queue_redraw()


func _apply() -> void:
	if _label != null:
		_label.text = _label_text
		_label.add_theme_color_override("font_color", Tokens.PEARL_0 if selected else Tokens.TEXT_900)
	if _icon_rect != null:
		_icon_rect.texture = _icon
	if _icon_material != null:
		_icon_material.set_shader_parameter("tint", Tokens.PEARL_0 if selected else Tokens.INK_700)


func _layout() -> void:
	if _icon_rect == null or _label == null:
		return
	var icon_size := float(Tokens.TOOL_TILE_ICON)
	_icon_rect.position = Vector2((size.x - icon_size) * 0.5, 12.0)
	_icon_rect.size = Vector2(icon_size, icon_size)
	_label.position = Vector2(4.0, 12.0 + icon_size + float(Tokens.TOOL_TILE_GAP))
	_label.size = Vector2(
		size.x - 8.0,
		size.y - (12.0 + icon_size + float(Tokens.TOOL_TILE_GAP)) - 6.0
	)
