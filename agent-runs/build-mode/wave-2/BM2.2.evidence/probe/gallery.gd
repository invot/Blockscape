extends Node
## Rows of first boxes, one per style, under the district's own light.
## args: <prefix> <shot,shot,...> <style,style,...|all> [size,size,...]
## Shots: close (three-quarter, front), eye (standing in the street), district, back, elev.

const SIZES := {
	"min": [Rect2(0, 0, 2, 2), 1], "small": [Rect2(0, 0, 5, 5), 1], "normal": [Rect2(0, 0, 9, 7), 2],
	"wide": [Rect2(0, 0, 14, 8), 1], "tall": [Rect2(0, 0, 10, 9), 6], "slim": [Rect2(0, 0, 5, 9), 4],
	"big": [Rect2(0, 0, 20, 14), 3],
	# Several parts: [rect, floors, base, shape].
	"ell": [Rect2(0, 0, 9, 6), 2, [Rect2(5, 6, 4, 5), 2, 0, "box"], [Rect2(0, 6, 5, 3), 1, 0, "box"]],
	"step": [Rect2(0, 0, 12, 9), 2, [Rect2(3, 2, 7, 6), 2, 2, "box"]],
	"tower": [Rect2(0, 0, 9, 7), 2, [Rect2(-2, -2, 4, 4), 3, 0, "tower"]],
	"over": [Rect2(0, 2, 8, 7), 1, [Rect2(0, 0, 8, 9), 1, 1, "box"]],
}
var view: SubViewport
var cam: Camera3D


func _ready() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var prefix := args[1]
	var shots := args[2].split(",")
	var sizes := (args[4] if args.size() > 4 else "small,normal,tall").split(",")
	var styles: Array = []
	for id in BlockSession.Styles.ids():
		if args[3] == "all" or String(id) in args[3].split(","):
			styles.append(id)
	_stage()
	for style: StringName in styles:
		var row := Node3D.new()
		view.add_child(row)
		var x := 0.0
		var spans: Array = []
		var top := 0.0
		for size_name in sizes:
			var spec: Array = SIZES[size_name]
			var area: Rect2 = spec[0]
			var plan := first_box(style, area, spec[1], spec.slice(2))
			var shell := plan.compile(&"probe")
			var body := MeshInstance3D.new()
			body.mesh = BuildingShellBuilder.build_mesh(shell)
			var centre := shell.footprint_centroid()
			body.position = Vector3(x + centre.x, 0, centre.y)
			row.add_child(body)
			spans.append([Vector3(x + area.size.x * 0.5, 0, area.size.y * 0.5), body.mesh.get_aabb()])
			top = maxf(top, body.mesh.get_aabb().end.y)
			x += area.size.x + 6.0
			var tris := 0
			for s in body.mesh.get_surface_count():
				tris += body.mesh.surface_get_array_len(s) / 3
			print("INFO %s %s tris=%d surfaces=%d openings=%d cost=%d" % [style, size_name, tris, body.mesh.get_surface_count(), shell.opening_count(), shell.calculate_base_cost() / 100])
		x -= 6.0
		var mid := Vector3(x * 0.5, top * 0.42, 3.0)
		for shot in shots:
			match shot:
				"close":
					look(mid + Vector3(-x * 0.42, top * 0.35 + 3.0, -(x * 0.72 + 9.0)), mid, 42)
				"eye":
					look(Vector3(x * 0.3, 1.7, -16.0), Vector3(x * 0.5, 3.6, 2.0), 62)
				"back":
					look(mid + Vector3(x * 0.42, top * 0.35 + 3.0, x * 0.72 + 12.0), mid, 42)
				"elev":
					look(mid + Vector3(0, 0, -(x * 0.9 + 12.0)), mid, 38)
				"district":
					look(mid + Vector3(-40, 75, -95), mid, 40)
				_:
					# A close-up of one size: its name
					var i := sizes.find(shot)
					var at: Vector3 = spans[i][0]
					var box: AABB = spans[i][1]
					var reach := maxf(box.size.y, maxf(box.size.x, box.size.z)) * 1.25 + 3.0
					look(at + Vector3(-reach * 0.62, box.size.y * 0.35 + 1.6, -reach), at + Vector3.UP * box.size.y * 0.43, 42)
			for i in 6:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var image := view.get_texture().get_image()
			image.save_jpg("%s/%s_%s_%s.jpg" % [OS.get_environment("BM_OUT"), prefix, style, shot], 0.88)
		row.queue_free()
		await get_tree().process_frame
	print("RESULT finished")
	get_tree().quit(0)


## Exactly what dragging one box with this style chosen produces.
static func first_box(style: StringName, area: Rect2, floors: int, more: Array = []) -> BlockPlan:
	var session := BlockSession.new()
	session.plan.seed_value = int(OS.get_environment("BM_SEED")) if OS.has_environment("BM_SEED") else 7
	session.request_action(&"set_family", {"value": style, "scope": &"building"})
	session.set_mass(1, {"x": area.position.x, "z": area.position.y, "w": area.size.x, "d": area.size.y, "floors": floors})
	for part: Array in more:
		var why: Array = []
		var trial := session.trial_add(StringName(part[3]), part[0], part[2], why, 0.5)
		if trial == null or not session.commit_trial(trial, -1, why):
			print("INFO part refused %s" % [why])
			continue
		session.set_mass(int(session.plan.masses[-1]["id"]), {"floors": part[1]})
	return session.plan


func look(from: Vector3, at: Vector3, fov: float) -> void:
	cam.fov = fov
	cam.look_at_from_position(from, at)


func _stage() -> void:
	view = SubViewport.new()
	view.size = Vector2i(1280, 640)
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.78, 0.84)
	environment.ambient_light_energy = 0.7
	environment.ssao_enabled = true
	environment.ssao_radius = 1.5
	environment.ssao_intensity = 1.2
	environment.ssil_enabled = true
	environment.ssil_intensity = 0.6
	environment.glow_enabled = true
	environment.glow_intensity = 0.25
	environment.glow_bloom = 0.05
	WorldDressing.apply_sky(environment)
	var world := WorldEnvironment.new()
	world.environment = environment
	view.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 145, 0)
	sun.light_color = Color(1, 0.97, 0.92)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 500.0
	view.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(900, 900)
	ground.mesh = plane
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color(0.36, 0.48, 0.24)
	grass.roughness = 1.0
	ground.material_override = grass
	view.add_child(ground)
	cam = Camera3D.new()
	cam.far = 3000.0
	view.add_child(cam)
	cam.current = true
