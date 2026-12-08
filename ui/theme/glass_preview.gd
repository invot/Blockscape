class_name GlassPreview
extends Control
## P0.3 dev fixture. Run windowed:
##   godot --path . res://ui/theme/glass_preview.tscn
## It builds a small greybox inside a SubViewport, feeds BlurChain, and centres one
## glass panel so the frost, top sheen and outer shadow can be inspected.

@onready var _display: TextureRect = %WorldDisplay
@onready var _world: SubViewport = %WorldViewport
@onready var _chain: BlurChain = %BlurChain
@onready var _glass: GlassPanel = %Glass
@onready var _tool: ToolTile = %Tool
@onready var _column: VBoxContainer = %Column

var _frames := 0
var _benchmark := false
var _freeze_passes := false
var _ui_scale := 1.0


func _enter_tree() -> void:
	_ui_scale = _scale_from_args()
	if not is_equal_approx(_ui_scale, 1.0):
		get_window().content_scale_factor = _ui_scale


func _ready() -> void:
	_benchmark = OS.get_cmdline_user_args().has("--benchmark")
	_freeze_passes = OS.get_cmdline_user_args().has("--freeze-passes")
	theme = ThemeBuilder.build()
	_build_world()
	var resolution := _resolution()
	_world.size = resolution
	_display.texture = _world.get_texture()
	_chain.setup(_world)
	_glass.attach_blur_chain(_chain)
	_tool.setup(&"build", "Build", &"ti-hammer")

	var options: Array[Dictionary] = [
		{"id": &"frost", "label": "Frosted", "icon": &"ti-sparkles"},
		{"id": &"flat", "label": "Fallback"},
	]
	var chips := ChipGroup.new()
	chips.setup(options, false)
	_column.add_child(chips)
	chips.select(&"frost")
	chips.selection_changed.connect(_on_chips_selected)
	if _benchmark:
		print("glass_preview: world=%dx%d ui=%.2f" % [resolution.x, resolution.y, _ui_scale])


func _process(_delta: float) -> void:
	_frames += 1
	if _freeze_passes and _frames == 3:
		for child in _chain.get_children():
			if child is SubViewport:
				(child as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
		_chain.set_process(false)
	if not _benchmark:
		return
	# Spike: force a blur every frame so movie timing is the worst case, not the idle case.
	_chain.mark_dirty()
	if _frames == 20:
		print(
			"glass_preview: frame 20, world=%dx%d ui=%.2f, schedule=%d us"
			% [_world.size.x, _world.size.y, _ui_scale, _chain.get_last_schedule_usec()]
		)


func _on_chips_selected(selected: Array[StringName]) -> void:
	if selected.is_empty():
		return
	if selected[0] == &"flat":
		_chain.set_process(false)
		_glass.attach_blur_chain(null)
	else:
		_chain.set_process(true)
		_glass.attach_blur_chain(_chain)


func _scale_from_args() -> float:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ui-scale="):
			return clampf(arg.trim_prefix("--ui-scale=").to_float(), 0.5, 4.0)
	return 1.0


func _resolution() -> Vector2i:
	var window := DisplayServer.window_get_size()
	if window.x >= 320 and window.y >= 240:
		return window
	return Vector2i(get_viewport_rect().size)


func _build_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.84, 0.85, 0.87)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.80, 0.82, 0.85)
	environment.ambient_light_energy = 0.9
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	_world.add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -38.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	_world.add_child(sun)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400.0, 400.0)
	ground.mesh = plane
	ground.material_override = _material(Color(0.62, 0.64, 0.66))
	_world.add_child(ground)

	_add_box(Vector3(-9, 2.5, -6), Vector3(10, 5, 10), Color(0.52, 0.54, 0.57))
	_add_box(Vector3(8, 4, -4), Vector3(8, 8, 8), Color(0.70, 0.71, 0.72))
	_add_box(Vector3(2, 1.5, 9), Vector3(6, 3, 6), Color(0.60, 0.62, 0.60))
	_add_box(Vector3(-14, 6, 8), Vector3(5, 12, 5), Color(0.66, 0.64, 0.62))

	var camera := Camera3D.new()
	camera.position = Vector3(-18, 22, 30)
	camera.fov = 45.0
	_world.add_child(camera)
	camera.look_at(Vector3.ZERO, Vector3.UP)


func _add_box(at: Vector3, box_size: Vector3, color: Color) -> void:
	var body := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box_size
	body.mesh = mesh
	body.position = at
	body.material_override = _material(color)
	_world.add_child(body)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material
