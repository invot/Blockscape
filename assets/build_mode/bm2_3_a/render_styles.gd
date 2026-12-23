extends SceneTree
## BM2.3 renderer (needs a real renderer, not --headless). Run from the root:
##   godot --path . -s res://assets/build_mode/bm2_3_a/render_styles.gd -- <evidence dir>
## Writes previews/<style>.png and, into the evidence dir, contact sheets of every
## family on a plain cube (two sun-lit faces and a shaded one) and on a small house,
## near and far. Lighting matches the Block Builder viewport. Closes itself.

const Styles := preload("res://assets/build-mode/styles/style_manifest.gd")
const PREVIEW := 192

var _viewport: SubViewport
var _camera: Camera3D
var _content: Node3D
var _label: Label
var _hip := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if not args.is_empty() else "user://bm2_3"
	DirAccess.make_dir_recursive_absolute(out_dir)
	DirAccess.make_dir_recursive_absolute(Styles.DIR + "previews")
	_build_stage()

	_label.visible = false
	for style_id in Styles.style_ids():
		var image: Image = await _shot(style_id, false, 13.0, 35.0, PREVIEW * 2)
		image.resize(PREVIEW, PREVIEW, Image.INTERPOLATE_LANCZOS)
		image.save_png(Styles.preview_path(style_id))
	_label.visible = true

	# name: [plain cube, camera distance, yaw, tile size]
	var sheets := {
		"cube_near": [true, 13.0, 35.0, 256], "cube_far": [true, 34.0, 35.0, 256],
		"cube_shade": [true, 14.0, 125.0, 256], "house_near": [false, 13.0, 35.0, 256],
		"house_far": [false, 48.0, 35.0, 256], "house_shade": [false, 13.0, 125.0, 256],
		"house_side": [false, 9.0, 82.0, 256], "roof_hip": [false, 13.0, 55.0, 256],
	}
	for sheet_name: String in sheets:
		var spec: Array = sheets[sheet_name]
		var tile := int(spec[3])
		var sheet := Image.create(tile * 5, tile * 2, false, Image.FORMAT_RGB8)
		var index := 0
		for style_id in Styles.style_ids():
			_label.text = Styles.label(style_id)
			_hip = sheet_name == "roof_hip"
			var image: Image = await _shot(style_id, spec[0], spec[1], spec[2], tile)
			sheet.blit_rect(image, Rect2i(0, 0, tile, tile), Vector2i(index % 5, index / 5) * tile)
			index += 1
		sheet.save_png(out_dir.path_join(sheet_name + ".png"))
	print("bm2_3: previews and sheets written")
	quit(0)


func _build_stage() -> void:
	_viewport = SubViewport.new()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.msaa_3d = Viewport.MSAA_4X
	root.add_child(_viewport)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.68, 0.79, 0.9)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.66, 0.72, 0.84)
	environment.ambient_light_energy = 0.5
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.ssao_enabled = true
	environment.ssao_radius = 0.7
	var world := WorldEnvironment.new()
	world.environment = environment
	_viewport.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.94, 0.83)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	sun.rotation_degrees = Vector3(-46.0, -10.0, 0.0)
	_viewport.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	ground.mesh = plane
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color(0.42, 0.55, 0.3)
	grass.roughness = 1.0
	ground.material_override = grass
	_viewport.add_child(ground)
	_camera = Camera3D.new()
	_camera.fov = 35.0
	_viewport.add_child(_camera)
	_content = Node3D.new()
	_viewport.add_child(_content)
	_label = Label.new()
	_label.position = Vector2(8, 4)
	_label.add_theme_color_override(&"font_color", Color.BLACK)
	_label.add_theme_font_size_override(&"font_size", 18)
	_viewport.add_child(_label)


func _shot(style_id: StringName, plain: bool, distance: float, yaw: float, size: int) -> Image:
	for child in _content.get_children():
		_content.remove_child(child)
		child.free()
	if plain:
		_box(Vector3(0, 2, 0), Vector3(4, 4, 4), _mat(style_id, &"wall"))
	else:
		_house(style_id)
	_viewport.size = Vector2i(size, size)
	var target := Vector3(0, 2.0 if plain else 2.3, 0)
	var pitch := deg_to_rad(22.0)
	var turn := deg_to_rad(yaw)
	_camera.position = target + Vector3(sin(turn) * cos(pitch), sin(pitch), cos(turn) * cos(pitch)) * distance
	_camera.look_at(target)
	for frame in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	return image


func _mat(style_id: StringName, slot: StringName) -> Material:
	return Styles.material(Styles.default_id(style_id, slot))


## A small one-and-a-half storey house that shows all six slots.
func _house(style_id: StringName) -> void:
	var wall := _mat(style_id, &"wall")
	var trim := _mat(style_id, &"trim")
	var frame := _mat(style_id, &"frame")
	var accent := _mat(style_id, &"accent")
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color("31556a")
	glass.roughness = 0.22
	glass.metallic = 0.25
	_box(Vector3(0, 0.25, 0), Vector3(5.2, 0.5, 4.2), _mat(style_id, &"foundation"))
	_box(Vector3(0, 2.0, 0), Vector3(5.0, 3.0, 4.0), wall)
	for x in [-2.5, 2.5]:
		for z in [-2.0, 2.0]:
			_box(Vector3(x, 2.0, z), Vector3(0.18, 3.0, 0.18), trim)
	if _hip:
		_pyramid(_mat(style_id, &"roof"))
	else:
		_roof(_mat(style_id, &"roof"), wall)
	for z in [-2.33, 2.33]:
		_box(Vector3(0, 3.46, z), Vector3(5.6, 0.14, 0.08), trim)
	for x in [-1.5, 1.5]:
		_window(Vector3(x, 1.9, 2.0), frame, glass)
		_box(Vector3(x, 1.17, 2.08), Vector3(1.15, 0.12, 0.18), trim)
		_box(Vector3(x - 0.66, 1.9, 2.04), Vector3(0.24, 1.2, 0.06), accent)
		_box(Vector3(x + 0.66, 1.9, 2.04), Vector3(0.24, 1.2, 0.06), accent)
	_box(Vector3(0, 1.55, 2.02), Vector3(1.1, 2.1, 0.08), frame)
	_box(Vector3(0, 1.52, 2.07), Vector3(0.86, 1.95, 0.06), accent)
	_box(Vector3(0, 2.75, 2.3), Vector3(1.5, 0.1, 0.7), accent)
	_window(Vector3(2.5, 1.9, 0.0), frame, glass, true)


func _window(at: Vector3, frame: Material, glass: Material, side: bool = false) -> void:
	var turn := func(v: Vector3) -> Vector3: return Vector3(v.z, v.y, v.x) if side else v
	_box(at + turn.call(Vector3(0, 0, 0.03)), turn.call(Vector3(1.0, 1.35, 0.06)), frame)
	_box(at + turn.call(Vector3(0, 0, 0.05)), turn.call(Vector3(0.82, 1.17, 0.06)), glass)
	_box(at + turn.call(Vector3(0, 0, 0.09)), turn.call(Vector3(0.07, 1.17, 0.03)), frame)
	_box(at + turn.call(Vector3(0, 0.1, 0.09)), turn.call(Vector3(0.82, 0.07, 0.03)), frame)


## Four faces to a point: shows that courses stay level on every slope.
func _pyramid(roof: Material) -> void:
	var a := Vector3(-2.8, 3.5, 2.35)
	var b := Vector3(2.8, 3.5, 2.35)
	var c := Vector3(2.8, 3.5, -2.35)
	var d := Vector3(-2.8, 3.5, -2.35)
	var top := Vector3(0, 5.6, 0)
	_mesh([a, b, top, b, c, top, c, d, top, d, a, top], roof)


## Gable roof with its ridge along x. The gable ends (side walls) face +-x.
func _roof(roof: Material, wall: Material) -> void:
	var eave := 3.5
	var ridge := 5.1
	var a := Vector3(-2.8, eave, 2.35)
	var b := Vector3(2.8, eave, 2.35)
	var c := Vector3(2.8, eave, -2.35)
	var d := Vector3(-2.8, eave, -2.35)
	var e := Vector3(-2.8, ridge, 0)
	var f := Vector3(2.8, ridge, 0)
	_mesh([a, b, f, a, f, e, c, d, e, c, e, f], roof)
	var inset := Vector3(0.3, 0, 0)
	_mesh([Vector3(2.5, eave, 2.0), Vector3(2.5, eave, -2.0), f - inset], wall)
	_mesh([Vector3(-2.5, eave, -2.0), Vector3(-2.5, eave, 2.0), e + inset], wall)


func _mesh(points: Array, material: Material) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(0, points.size(), 3):
		var p0: Vector3 = points[index]
		var p1: Vector3 = points[index + 1]
		var p2: Vector3 = points[index + 2]
		var normal := (p2 - p0).cross(p1 - p0).normalized()
		if normal.dot((p0 + p1 + p2) / 3.0 - Vector3(0, 3.5, 0)) < 0.0:
			normal = -normal
			var swap := p1
			p1 = p2
			p2 = swap
		for point in [p0, p1, p2]:
			tool.set_normal(normal)
			tool.add_vertex(point)
	var instance := MeshInstance3D.new()
	instance.mesh = tool.commit()
	instance.material_override = material
	_content.add_child(instance)


func _box(at: Vector3, size: Vector3, material: Material) -> void:
	var instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	instance.mesh = box
	instance.position = at
	instance.material_override = material
	_content.add_child(instance)
