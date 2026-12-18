class_name ToolTile
extends Control
## Compact drawer tile: icon beside the label, one content row (31 px) tall and as
## wide as its label needs; selected state; emits pressed(id).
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
	custom_minimum_size = Vector2(Tokens.ROW_TILE_MIN_W, Tokens.CONTENT_ROW_H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_box = StyleBoxFlat.new()
	_box.set_corner_radius_all(Tokens.TOOL_TILE_RADIUS)
	_box.border_color = Tokens.LINE
	_box.set_border_width_all(1)

	_icon_rect = TextureRect.new()
	_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The 48 px SVG import must not force a 48 px icon inside a 16 px slot.
	_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon_material = ShaderMaterial.new()
	_icon_material.shader = ICON_TINT
	_icon_rect.material = _icon_material
	add_child(_icon_rect)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.clip_text = true
	_label.add_theme_font_size_override("font_size", Tokens.FS_BODY)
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


func _make_custom_tooltip(_for_text: String) -> Object:
	if not String(id).begins_with("building:"):
		return null
	var registry := WorldRead.buildings()
	if registry == null or not registry.has_method("get_catalog_preview"):
		return null
	var design: Dictionary = registry.call("get_catalog_preview", StringName(String(id).trim_prefix("building:")))
	var mesh := design.get("mesh") as Mesh
	if mesh == null or mesh.get_surface_count() == 0:
		return null
	var card := VBoxContainer.new()
	var title := Label.new()
	title.text = design.name
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.add_child(title)

	var frame := SubViewportContainer.new()
	frame.custom_minimum_size = Vector2(264, 174)
	card.add_child(frame)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(264, 174)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	frame.add_child(viewport)
	var model := MeshInstance3D.new()
	model.mesh = mesh
	viewport.add_child(model)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, 145, 0)
	viewport.add_child(light)
	var camera := Camera3D.new()
	camera.environment = Environment.new()
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color("e3ecfa")
	camera.environment.ambient_light_energy = 0.68
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var bounds := mesh.get_aabb()
	camera.size = maxf(bounds.size.length() * 0.95, 1.0)
	var offset := Vector3(0.58, 0.45, -1.0) * camera.size
	camera.transform = Transform3D(Basis.looking_at(-offset, Vector3.UP), bounds.get_center() + offset)
	viewport.add_child(camera)
	var caption := Label.new()
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.text = "%s   ·   %d %s   ·   %s base" % [
		design.use, design.floors, "floor" if design.floors == 1 else "floors",
		HudFormat.format_money_whole(design.price)
	]
	card.add_child(caption)
	return card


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
		_fit_width()
		_label.add_theme_color_override("font_color", Tokens.PEARL_0 if selected else Tokens.TEXT_900)
	if _icon_rect != null:
		_icon_rect.texture = _icon
	if _icon_material != null:
		_icon_material.set_shader_parameter("tint", Tokens.PEARL_0 if selected else Tokens.INK_700)


## As wide as icon + label + padding, never narrower than the row minimum.
func _fit_width() -> void:
	var font := _label.get_theme_font("font")
	var font_size := _label.get_theme_font_size("font_size")
	var text_width := 0.0
	if font != null:
		text_width = font.get_string_size(_label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var wanted := Tokens.ROW_TILE_PAD_H * 2 + Tokens.ROW_TILE_ICON + 6 + ceilf(text_width) + 2
	custom_minimum_size.x = maxf(float(Tokens.ROW_TILE_MIN_W), wanted)


func _layout() -> void:
	if _icon_rect == null or _label == null:
		return
	var icon_size := float(Tokens.ROW_TILE_ICON)
	var pad := float(Tokens.ROW_TILE_PAD_H)
	_icon_rect.position = Vector2(pad, roundf((size.y - icon_size) * 0.5))
	_icon_rect.size = Vector2(icon_size, icon_size)
	var label_x := pad + icon_size + 6.0
	_label.position = Vector2(label_x, 0.0)
	_label.size = Vector2(maxf(size.x - label_x - pad * 0.5, 0.0), size.y)
