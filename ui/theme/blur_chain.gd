class_name BlurChain
extends Node
## Two quarter-res SubViewports: horizontal 9-tap, then vertical 9-tap.
## Main calls setup(world_viewport); GlassPanel reads get_blur_texture().
## The chain re-renders only when the camera moved (or during a short warm-up),
## so a static camera costs almost nothing.

signal texture_ready(texture: Texture2D)

const BLUR_SHADER := preload("res://ui/theme/shaders/blur_separable.gdshader")
const SCALE := 0.25
const MIN_SIZE := 32
const WARMUP_FRAMES := 3

var _source: SubViewport = null
var _pass_a: SubViewport = null
var _pass_b: SubViewport = null
var _rect_a: ColorRect = null
var _rect_b: ColorRect = null
var _mat_a: ShaderMaterial = null
var _mat_b: ShaderMaterial = null
var _texture: Texture2D = null
var _rendered := false
var _last_camera_transform := Transform3D()
var _dirty := true
var _stage := 0
var _warmup := WARMUP_FRAMES
var _last_schedule_usec := 0


func _ready() -> void:
	_build()
	set_process(true)


func _exit_tree() -> void:
	if _source != null and _source.size_changed.is_connected(_on_source_resized):
		_source.size_changed.disconnect(_on_source_resized)
	_source = null


## Hand the chain the world viewport it should blur.
func setup(viewport: SubViewport) -> void:
	if viewport == null:
		return
	if _source != null and _source.size_changed.is_connected(_on_source_resized):
		_source.size_changed.disconnect(_on_source_resized)
	_source = viewport
	if not _source.size_changed.is_connected(_on_source_resized):
		_source.size_changed.connect(_on_source_resized)
	_resize()
	_mat_a.set_shader_parameter("input_tex", _source.get_texture())
	_mat_b.set_shader_parameter("input_tex", _pass_a.get_texture())
	_texture = _pass_b.get_texture()
	_rendered = false
	_dirty = true
	_stage = 0
	_warmup = WARMUP_FRAMES


## Null until the first vertical pass has run, so a fresh panel starts on the
## flat fallback instead of sampling an empty texture.
func get_blur_texture() -> Texture2D:
	return _texture if _rendered else null


func is_ready() -> bool:
	return _source != null and _rendered


## CPU microseconds spent scheduling the passes on the last frame (spike metric).
func get_last_schedule_usec() -> int:
	return _last_schedule_usec


## Ask for a fresh blur next frame (camera moved, world changed).
func mark_dirty() -> void:
	_dirty = true


func _build() -> void:
	_pass_a = _make_pass("PassA")
	_rect_a = _make_fill(_pass_a, Vector2(1.0, 0.0))
	_mat_a = _rect_a.material as ShaderMaterial

	_pass_b = _make_pass("PassB")
	_rect_b = _make_fill(_pass_b, Vector2(0.0, 1.0))
	_mat_b = _rect_b.material as ShaderMaterial


func _make_pass(pass_name: String) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.name = pass_name
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	return viewport


func _make_fill(viewport: SubViewport, direction: Vector2) -> ColorRect:
	var rect := ColorRect.new()
	rect.name = "BlurFill"
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.size = Vector2(viewport.size)
	var material := ShaderMaterial.new()
	material.shader = BLUR_SHADER
	material.set_shader_parameter("direction", direction)
	rect.material = material
	viewport.add_child(rect)
	return rect


func _on_source_resized() -> void:
	_resize()
	_dirty = true


func _resize() -> void:
	if _source == null:
		return
	var width := maxi(int(float(_source.size.x) * SCALE), MIN_SIZE)
	var height := maxi(int(float(_source.size.y) * SCALE), MIN_SIZE)
	for viewport in [_pass_a, _pass_b]:
		viewport.size = Vector2i(width, height)
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_rect_a.size = Vector2(width, height)
	_rect_b.size = Vector2(width, height)
	var texel := Vector2(1.0 / float(width), 1.0 / float(height))
	_mat_a.set_shader_parameter("texel_size", texel)
	_mat_b.set_shader_parameter("texel_size", texel)


func _process(_delta: float) -> void:
	var started := Time.get_ticks_usec()
	_advance()
	_last_schedule_usec = Time.get_ticks_usec() - started


func _advance() -> void:
	if _source == null:
		return
	if _warmup > 0:
		_warmup -= 1
		_dirty = true
	var refs := WorldRefs.current
	if refs != null and refs.camera != null:
		var transform := refs.camera.global_transform
		if transform != _last_camera_transform:
			_last_camera_transform = transform
			_dirty = true
	# A and B must render on separate frames: B samples A's texture.
	if _stage == 1:
		_pass_b.render_target_update_mode = SubViewport.UPDATE_ONCE
		_stage = 0
		if not _rendered:
			_rendered = true
			texture_ready.emit(_texture)
		return
	if _dirty:
		_dirty = false
		_pass_a.render_target_update_mode = SubViewport.UPDATE_ONCE
		_stage = 1
