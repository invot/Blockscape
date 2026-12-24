extends SceneTree
## BM7.2 contact sheets (windowed, closes itself):
##   godot --path . -s res://assets/build_mode/bm7_2_a/render_exteriors.gd -- <output folder>
## cliff.png: paving over a drop. finishes.png: every component choice on short and long spans. parts.png: the kit styles.

const Finishes := preload("res://assets/build-mode/exteriors/exterior_finishes.gd")
const Paths := preload("res://assets/build-mode/paths/path_kit.gd")
const Kit := preload("res://assets/build-mode/exteriors/exterior_kit.gd")

## The sink, remembering its keys so their materials can be handed to commit().
class Sink extends DetailSurfaceSet:
	var keys := {}

	func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, material: StringName) -> void:
		keys[material] = true
		super(a, b, c, d, normal, material)


var _out := ""
var _stage: Node3D
var _camera: Camera3D


func _initialize() -> void:
	_out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(1280, 900)
	await process_frame
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("9fb9cf")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("d8dde6")
	environment.environment.ambient_light_energy = 0.6
	environment.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	root.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -28, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	root.add_child(_camera)

	# Sheet 1: each material as a floor slab with a post, a long and a short wall span.
	_begin()
	var index := 0
	for id: StringName in Finishes.MATERIALS:
		var at := Vector3((index % 4) * 5.2, 0, (index / 4) * 3.4)
		var sink := Sink.new()
		var frame := Transform3D(Basis.IDENTITY, at)
		var floor_key := Finishes.key(id)
		Kit._box(sink, frame, Vector3(1.6, -0.05, 0.7), Vector3(3.2, 0.1, 1.4), floor_key)
		# Long span, short span round the corner, and an upright post.
		Kit._box(sink, frame, Vector3(1.6, 0.45, 0.0), Vector3(3.2, 0.9, 0.06), floor_key)
		Kit._box(sink, frame, Vector3(3.2, 0.45, 0.45), Vector3(0.06, 0.9, 0.9), floor_key)
		Kit.post(sink, frame * Transform3D(Basis.IDENTITY, Vector3(3.9, -0.1, 0.9)), 1.3, &"square",
			Finishes.key(id, true), 0.28)
		# Something behind, to see through glass and lattice.
		Kit._box(sink, frame, Vector3(0.9, 0.4, -0.5), Vector3(0.5, 0.8, 0.2), &"bx_brick")
		_mesh(sink)
		_label(Finishes.label(id), at + Vector3(1.6, -0.1, 1.75))
		index += 1
	await _shot("finishes", Vector3(9.8, 0.0, 7.4), 19.5, -38.0)

	# Sheet 2: infill, skirt, posts, brackets and covers from the kit.
	_begin()
	var column := 0
	for style in Kit.INFILLS:
		var at := Vector3(column % 4 * 3.6, 0, (column / 4) * 3.0)
		var sink := Sink.new()
		var frame := Transform3D(Basis.IDENTITY, at)
		Kit._box(sink, frame, Vector3(1.4, -0.05, -0.3), Vector3(3.0, 0.1, 0.9), Finishes.default_key(&"floor"))
		Kit.infill(sink, frame, 2.8, 0.95, style, Kit.default_key(style))
		Kit.rail(sink, frame * Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0)), 2.8, Finishes.default_key(&"rail"))
		for x: float in [0.0, 2.8]:
			Kit.post(sink, frame * Transform3D(Basis.IDENTITY, Vector3(x, 0, 0)), 1.0, &"square",
				Finishes.default_key(&"post"), 0.1)
		if Kit.SKIRTS.has(style):
			Kit.skirt(sink, frame * Transform3D(Basis.IDENTITY, Vector3(0, -0.1, 0.15)), 2.8, 0.7,
				style, Kit.default_key(style))
		_mesh(sink)
		_label(Kit.label(style), at + Vector3(1.4, -0.95, 0.4))
		column += 1
	var row := 0
	for style in Kit.POSTS + Kit.BRACKETS:
		var at := Vector3(row * 2.0, 0, 6.4)
		var sink := Sink.new()
		var frame := Transform3D(Basis.IDENTITY, at)
		if Kit.POSTS.has(style):
			Kit.post(sink, frame, 2.2, style, Kit.default_key(style), 0.16)
		else:
			Kit.post(sink, frame, 2.2, &"square", &"bx_board_painted:turn", 0.12)
			Kit.bracket(sink, frame * Transform3D(Basis.IDENTITY, Vector3(0.06, 2.12, 0)), 0.6, style, Kit.default_key(style))
			Kit._box(sink, frame, Vector3(0.4, 2.18, 0), Vector3(1.0, 0.1, 0.14), &"bx_board_painted")
		_mesh(sink)
		_label(Kit.label(style), at + Vector3(0.2, -0.3, 0.3))
		row += 1
	var cover := 0
	for key in Finishes.choices(&"roof"):
		var at := Vector3(cover * 2.0, 1.0, 10.0)
		var sink := Sink.new()
		var tilt := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(24.0)), at)
		Kit._box(sink, tilt, Vector3(0.8, 0, 0.0), Vector3(1.7, 0.06, 1.6), key)
		Kit._box(sink, Transform3D(Basis.IDENTITY, at), Vector3(0.8, -0.9, -0.6), Vector3(0.3, 0.9, 0.2), &"bx_brick")
		_mesh(sink)
		_label(Finishes.label(key), at + Vector3(0.8, -1.5, 0.9))
		cover += 1
	await _shot("parts", Vector3(6.4, 0.0, 5.4), 14.5, -28.0)

	# Sheet 3: tints and turned grain.
	_begin()
	var tints := [Color("3f6ea5"), Color("9a3b32"), Color("5d7a4a")]
	var keys: Array = [&"bx_board_painted", &"bx_board_cedar", &"bx_brick", &"bx_metal_painted", &"bx_glass", &"bx_cover_stripe"]
	for r in keys.size():
		for c in 4:
			var sink := Sink.new()
			var at := Vector3(c * 2.4, 0, r * 1.5)
			var key := Finishes.key(keys[r], c == 3, null if c == 0 else tints[c - 1])
			Kit._box(sink, Transform3D(Basis.IDENTITY, at), Vector3(1.0, -0.05, 0.4), Vector3(2.0, 0.1, 0.9), key)
			Kit._box(sink, Transform3D(Basis.IDENTITY, at), Vector3(1.0, 0.35, -0.05), Vector3(2.0, 0.7, 0.05), key)
			_mesh(sink)
	await _shot("tints", Vector3(4.6, 0.0, 4.2), 11.0, -42.0)
	# Sheet 4: paving over a 3 m cliff, as River or Lake leave it.
	_begin()
	var fall := func(p: Vector2) -> float: return clampf((4.0 - p.x) * 4.0, -3.0, 0.0)
	var ground := Sink.new()
	var xs := [-1.0, 4.0, 4.75, 9.0]
	for i in 3:
		var a := Vector3(xs[i], fall.call(Vector2(xs[i], 0)), -1.5)
		var b := Vector3(xs[i + 1], fall.call(Vector2(xs[i + 1], 0)), -1.5)
		var side := Vector3(0, 0, 11.0)
		ground.add_quad(a, b, b + side, a + side, (b - a).cross(Vector3.BACK).normalized() * -1.0, &"bx_board_weathered")
	var soil := MeshInstance3D.new()
	var earth := StandardMaterial3D.new()
	earth.albedo_color = Color("5f7a45")
	soil.mesh = ground.commit({&"bx_board_weathered": earth})
	_stage.add_child(soil)
	var z := 0.0
	for id: StringName in [&"flagstone", &"stepping", &"brick", &"concrete", &"boardwalk"]:
		_stage.add_child(Paths.build(id, PackedVector2Array([Vector2(0, z), Vector2(8.5, z + 0.3)]),
			PackedFloat32Array([0.65, 0.65]), 7, {"height": fall}))
		_label(String(id), Vector3(-0.4, 0.5, z))
		z += 1.9
	await _shot("cliff", Vector3(4.2, -1.2, 3.8), 11.5, -40.0)
	quit(0)


func _begin() -> void:
	if _stage != null:
		_stage.free()
	_stage = Node3D.new()
	root.add_child(_stage)


func _mesh(sink: RefCounted) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = sink.commit(Finishes.materials_for(sink.keys.keys()))
	_stage.add_child(instance)


func _label(text: String, at: Vector3) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 64
	label.pixel_size = 0.004
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = at
	_stage.add_child(label)


func _shot(name: String, target: Vector3, size: float, pitch: float) -> void:
	_camera.size = size * 900.0 / 1280.0
	_camera.rotation_degrees = Vector3(pitch, 12, 0)
	_camera.position = target + _camera.basis.z * 40.0
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
