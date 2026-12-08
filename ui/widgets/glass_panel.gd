class_name GlassPanel
extends PanelContainer
## Pearl-glass panel (skill 07 §4). The StyleBoxFlat carries ONLY the drop shadow,
## so it stays visible outside the rounded mask; one ColorRect child runs the shader.
## With no blur texture the shader outputs the flat pearl gradient — never a hole.

const GLASS_SHADER := preload("res://ui/theme/shaders/glass_panel.gdshader")
const SHADOW_SIZE := 24

var _fill: ColorRect = null
var _material: ShaderMaterial = null
var _blur_texture: Texture2D = null
var _chain: Node = null
var _corner_radius := Tokens.R_LG


func _ready() -> void:
	_build_panel()
	_build_fill()
	_apply_size()
	var refs := WorldRefs.current
	if refs != null and is_instance_valid(refs):
		attach_blur_chain(refs.blur_chain)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_apply_size()


func _build_panel() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(1, 1, 1, 0)
	box.set_corner_radius_all(_corner_radius)
	box.shadow_color = Tokens.SHADOW_FLOAT_A
	box.shadow_size = SHADOW_SIZE
	box.shadow_offset = Vector2(0, 8)
	box.set_content_margin_all(0)
	add_theme_stylebox_override("panel", box)


func _build_fill() -> void:
	_fill = ColorRect.new()
	_fill.name = "GlassFill"
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_material = ShaderMaterial.new()
	_material.shader = GLASS_SHADER
	_material.set_shader_parameter("corner_radius", float(_corner_radius))
	_material.set_shader_parameter("blur_amount", 0.0)
	_material.set_shader_parameter("sheen_height", float(Tokens.SHEEN_HEIGHT))
	_material.set_shader_parameter("sheen_inset", Tokens.SHEEN_INSET)
	_material.set_shader_parameter("sheen_strength", Tokens.SHEEN_ALPHA)
	_fill.material = _material
	add_child(_fill)
	move_child(_fill, 0)


func _apply_size() -> void:
	if _material == null:
		return
	_material.set_shader_parameter("rect_size", size)
	_material.set_shader_parameter("corner_radius", _effective_radius())


## A pill radius is 999 in the tokens; the shader needs a real radius, so clamp
## to half the short side the way StyleBoxFlat clamps its own corners.
func _effective_radius() -> float:
	return minf(float(_corner_radius), minf(size.x, size.y) * 0.5)


## Shape this panel independently of the default R_LG (pills, cards, toasts).
func set_corner_radius(radius: int) -> void:
	_corner_radius = radius
	var box := get_theme_stylebox("panel") as StyleBoxFlat
	if box != null:
		box.set_corner_radius_all(radius)
	if _material != null:
		_material.set_shader_parameter("corner_radius", _effective_radius())



## Bind a blurred full-screen texture; null switches the shader to the flat fallback.
func set_blur_texture(texture: Texture2D) -> void:
	_blur_texture = texture
	if _material == null:
		return
	var active := _blur_texture != null
	_material.set_shader_parameter("blur_amount", 1.0 if active else 0.0)
	if active:
		_material.set_shader_parameter("blur_tex", _blur_texture)


func attach_blur_chain(chain: Node) -> void:
	if _chain != null and _chain.has_signal("texture_ready") and _chain.is_connected("texture_ready", _on_texture_ready):
		_chain.disconnect("texture_ready", _on_texture_ready)
	_chain = _resolve_chain(chain)
	if _chain == null:
		set_blur_texture(null)
		return
	if _chain.has_signal("texture_ready"):
		_chain.connect("texture_ready", _on_texture_ready)
	if _chain.has_method("get_blur_texture"):
		set_blur_texture(_chain.call("get_blur_texture") as Texture2D)
	else:
		set_blur_texture(null)


func is_blur_active() -> bool:
	return _blur_texture != null


func get_fill_rect() -> ColorRect:
	return _fill


func get_glass_material() -> ShaderMaterial:
	return _material


func _on_texture_ready(texture: Texture2D) -> void:
	set_blur_texture(texture)


## WorldRefs exposes the wrapper Main.tscn owns, not the BlurChain instance Main
## instantiates below it. Accept either, so the live HUD really gets its texture.
func _resolve_chain(candidate: Node) -> Node:
	if _has_chain_api(candidate):
		return candidate
	if candidate == null or not is_instance_valid(candidate):
		return null
	for child in candidate.get_children():
		if _has_chain_api(child):
			return child
	return null


func _has_chain_api(candidate: Node) -> bool:
	return (
		candidate != null
		and is_instance_valid(candidate)
		and candidate.has_signal("texture_ready")
		and candidate.has_method("get_blur_texture")
	)
