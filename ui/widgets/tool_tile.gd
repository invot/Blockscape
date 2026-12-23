class_name ToolTile
extends Control
## A large square action with its label under the glyph.
## The icon uses a tint shader because the SVGs are black and modulate cannot lighten.

signal pressed(id: StringName)

const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const FenceSwatch := preload("res://ui/build_mode/bm6_4_h/fence_swatch.gd")

var id: StringName = &""
var selected := false

var _label_text := ""
var _icon: Texture2D = null
var _icon_rect: TextureRect = null
var _icon_material: ShaderMaterial = null
var _label: Label = null
var _box: StyleBoxFlat = null
var _hovered := false
var _preview: TextureRect


func _ready() -> void:
	custom_minimum_size = Vector2.ONE * Tokens.CONTENT_BAND_H
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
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
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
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
			accept_event()
			activate()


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

	card.add_child(_model_view(mesh, Vector2i(264, 174)))
	var caption := Label.new()
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.text = "%s   ·   %d %s   ·   %s base" % [
		design.use, design.floors, "floor" if design.floors == 1 else "floors",
		HudFormat.format_money_whole(design.price)
	]
	card.add_child(caption)
	return card


func _model_view(mesh: Mesh, pixels: Vector2i) -> TextureRect:
	var frame := TextureRect.new()
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.custom_minimum_size = pixels
	var viewport := SubViewport.new()
	viewport.size = pixels
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.gui_disable_input = true
	frame.add_child(viewport)
	frame.texture = viewport.get_texture()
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
	camera.environment.ambient_light_energy = 0.78
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var bounds := mesh.get_aabb()
	camera.size = maxf(bounds.size.length() * 0.94, 1.0)
	var offset := Vector3(0.58, 0.45, -1.0) * camera.size
	camera.transform = Transform3D(Basis.looking_at(-offset, Vector3.UP), bounds.get_center() + offset)
	viewport.add_child(camera)
	return frame


func _install_preview() -> void:
	if _icon_rect == null or _preview != null:
		return
	if String(id).begins_with("fence:"):
		_install_fence_picture()
		return
	if not String(id).begins_with("building:"):
		return
	var registry := WorldRead.buildings()
	if registry == null or not registry.has_method("get_catalog_preview"):
		return
	var design: Dictionary = registry.call("get_catalog_preview", StringName(String(id).trim_prefix("building:")))
	var mesh := design.get("mesh") as Mesh
	if mesh == null or mesh.get_surface_count() == 0:
		return
	_icon_rect.hide()
	_label_text = str(design.name)
	_preview = _model_view(mesh, Vector2i(76, 46))
	add_child(_preview)
	_label.add_theme_font_size_override("font_size", 12)


## A fence style shows itself; Gate, Restyle and Erase keep their glyph.
func _install_fence_picture() -> void:
	var texture := FenceSwatch.texture(StringName(String(id).trim_prefix("fence:")))
	if texture == null:
		return
	_icon_rect.hide()
	_preview = TextureRect.new()
	_preview.name = "Swatch"
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview.texture = texture
	_preview.size = Vector2(76, 46)
	add_child(_preview)
	_label.add_theme_font_size_override("font_size", 12)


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
	_install_preview()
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
	var icon_size := float(Tokens.ROW_TILE_ICON)
	var top := maxf(5.0, roundf((size.y - 68.0) * 0.5))
	_icon_rect.position = Vector2(roundf((size.x - icon_size) * 0.5), top)
	_icon_rect.size = Vector2(icon_size, icon_size)
	if _preview != null:
		top = 2.0
		icon_size = 46.0
		_preview.position = Vector2(roundf((size.x - 76.0) * 0.5), top)
	_label.position = Vector2(3, icon_size + top)
	_label.size = Vector2(maxf(0, size.x - 6), maxf(size.y - icon_size - top - 2, 0))
