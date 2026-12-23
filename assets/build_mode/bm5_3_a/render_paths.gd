extends SceneTree
## BM5.3 viewer (needs a window). Lays the seven finishes on a lawn, flat and on a slope,
## straight and bent, next to today's walkway and sidewalk, and saves pictures.
##   godot --path . -s res://assets/build_mode/bm5_3_a/render_paths.gd -- <out dir> [sheet ...]

const DIR := "res://assets/build-mode/paths/"
const SPACING := 3.4
const LENGTH := 9.0
const HALF := 0.75
const SLOPE := 0.12   ## the far half of every strip climbs at 12 %

var _finishes: GDScript
var _kit: GDScript
var _camera: Camera3D
var _sun: DirectionalLight3D
var _paths: Array = []   # [id, points, half]


func _initialize() -> void:
	_run.call_deferred()


static func grade(plan: Vector2) -> float:
	return maxf(-plan.y - 1.0, 0.0) * SLOPE + sin(plan.x * 1.3) * 0.015 + sin(plan.y * 1.9) * 0.012


func _run() -> void:
	await process_frame
	_finishes = load(DIR + "path_finishes.gd")
	_kit = load(DIR + "path_kit.gd")
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if not args.is_empty() else "user://bm5_3"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1280, 720)
	root.msaa_3d = Viewport.MSAA_4X
	var ids: Array = _finishes.get("IDS")
	for i in ids.size():
		_paths.append([ids[i], _bend((i - 3) * SPACING), HALF])
	_stage()
	_ground()
	for row: Array in _paths:
		root.add_child(_kit.call("build", row[0], row[1], PackedFloat32Array([row[2]]), 0,
			{"height": Callable(self, "grade")}))
	var sheets := {
		# eye, target, sun pitch, sun yaw
		"overview": [Vector3(0, 13, 9.5), Vector3(0, 0, -0.5), -48.0, 40.0],
		"district": [Vector3(8, 34, 30), Vector3(0, 0, -1), -48.0, 40.0],
		"graze": [Vector3(0, 4.5, 8.0), Vector3(0, 0, -1), -9.0, 80.0],
		"slope": [Vector3(7, 3.2, -1.0), Vector3(1, 0.3, -5.5), -35.0, -60.0],
	}
	for i in ids.size():
		var x := (i - 3) * SPACING
		sheets["eye_%s" % ids[i]] = [Vector3(x - 0.5, 1.65, 4.4), Vector3(x + 0.3, 0.0, 0.3), -42.0, 50.0]
		sheets["graze_%s" % ids[i]] = [Vector3(x + 1.6, 0.6, 2.6), Vector3(x, 0.0, 0.6), -10.0, 75.0]
		sheets["top_%s" % ids[i]] = [Vector3(x, 3.6, 1.6), Vector3(x, 0.0, 0.6), -55.0, 20.0]
	var wanted := args.slice(1)
	for name: String in sheets:
		if not wanted.is_empty() and not wanted.has(name):
			continue
		var spec: Array = sheets[name]
		_camera.look_at_from_position(spec[0], spec[1])
		_sun.rotation_degrees = Vector3(spec[2], spec[3], 0.0)
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("bm5_3: pictures written")
	quit(0)


## Straight from the front, then a bend up the slope.
func _bend(x: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var steps := 36
	for i in steps + 1:
		var z := 3.5 - LENGTH * i / steps
		var t := clampf((-z - 0.5) / 4.0, 0.0, 1.0)
		out.append(Vector2(x + sin(t * PI) * 1.1, z))
	return out


func _stage() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.68, 0.79, 0.9)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.66, 0.72, 0.84)
	environment.ambient_light_energy = 0.5
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.ssao_enabled = true
	environment.ssao_radius = 0.7
	world.environment = environment
	root.add_child(world)
	_sun = DirectionalLight3D.new()
	_sun.light_color = Color(1.0, 0.94, 0.83)
	_sun.light_energy = 1.05
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 90.0
	root.add_child(_sun)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	root.add_child(_camera)
	_camera.current = true


## Lawn at the grade, dug where a loose path lies, in the terrain's own grass colours.
func _ground() -> void:
	var shader := Shader.new()
	shader.code = "shader_type spatial;\n#include \"res://systems/terrain/shaders/ground_tint.gdshaderinc\"\n" \
		+ "varying vec3 w;\nvoid vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }\n" \
		+ "void fragment() { ALBEDO = meadow_tint(w); ROUGHNESS = 0.95; SPECULAR = 0.2; }\n"
	var material := ShaderMaterial.new()
	material.shader = shader
	var cell := 0.1
	var area := Rect2(-14.0, -8.0, 28.0, 14.0)
	var nx := int(area.size.x / cell)
	var nz := int(area.size.y / cell)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in nz + 1:
		for i in nx + 1:
			var p := area.position + Vector2(i, j) * cell
			var dip := 0.0
			for row: Array in _paths:
				var finish: Dictionary = _finishes.call("finish", row[0])
				if finish["core"] < 1.0:
					var near := _distance(row[1], p)
					var here: float = float(finish["offset"]) * float(_finishes.call("grade_weight", row[0], near, row[2]))
					if absf(here) > absf(dip):
						dip = here
			tool.add_vertex(Vector3(p.x, grade(p) + minf(dip, 0.0), p.y))
	for j in nz:
		for i in nx:
			var a := j * (nx + 1) + i
			for k: int in [a, a + 1, a + nx + 2, a, a + nx + 2, a + nx + 1]:
				tool.add_index(k)
	tool.generate_normals()
	var node := MeshInstance3D.new()
	node.mesh = tool.commit()
	node.material_override = material
	root.add_child(node)


func _distance(line: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for i in line.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])))
	return best
