extends "res://agent-runs/build-mode/wave-5/BM5.2.evidence/probe/real.gd"
## Walkers on yellow discs while the camera moves, the committed renderer (source in BM_OLD)
## against this one, on the game's own clock. A walker who stays put stays on his disc.

const Rig := preload("res://tests/test_sim_tier_b.gd")
const SPOTS := 60


## The walkers' plan without the simulation, so that nobody sets off on his own.
class Still:
	extends RefCounted
	var table: AgentTable
	func get_table() -> AgentTable:
		return table


var service: SimService
var still := Still.new()
var crowds := {}
var agents: Array[int] = []


func seat(i: int) -> Vector2:
	return Vector2(i % 10 * 24.0 - 108.0, i / 10 * 24.0 - 118.0) if i >= 12 else Vector2(i % 4 * 1.6, -i / 4 * 2.0)


## Largest distance of a drawn walker from his place, how many are drawn, how many the engine
## hides by its range, and how many near ones are not in full detail.
func look(one: Node3D) -> String:
	var worst := 0.0
	var drawn := 0
	var hidden := 0
	var coarse := 0
	var eye := camera.global_position
	for i in agents.size():
		var at: Vector3 = one.get_world_position_of(agents[i])
		var bucket: int = one.get_bucket_of(agents[i])
		if bucket < 0:
			continue
		drawn += 1
		worst = maxf(worst, Vector2(at.x, at.z).distance_to(seat(i)))
		var node: MultiMeshInstance3D = one.get_bucket_node(bucket)
		hidden += int((node.global_transform * node.multimesh.get_aabb()).get_center().distance_to(eye) > node.visibility_range_end)
		coarse += int(bucket % 3 > 0 and Vector2(at.x, at.z).distance_to(Vector2(eye.x, eye.z)) < 50.0)
	return "off his place at most %.2f m, %d drawn, %d of them out of range, %d near ones coarse" % [worst, drawn, hidden, coarse]


func both(name: String) -> void:
	for label: String in crowds:
		for other: String in crowds:
			crowds[other].visible = other == label
		await frames(6)
		print("RESULT %s | %s | %s" % [name, label, look(crowds[label])])
		var picture: Image = (main.get_node("%WorldViewport") as SubViewport).get_texture().get_image()
		picture.resize(960, 960 * picture.get_height() / picture.get_width())
		picture.save_jpg(OS.get_environment("BM_OUT") + "/slide_%s_%s.jpg" % [name, label], 0.85)


func fly(eye: Vector3, at: Vector3, count := 60) -> void:
	var from := camera.global_transform
	var to := Transform3D(Basis.IDENTITY, eye).looking_at(at)
	for i in count:
		camera.global_transform = from.interpolate_with(to, (i + 1.0) / count)
		await frames(1)


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	camera = Camera3D.new()
	camera.far = 2000
	camera.fov = 45
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	var rig: Object = Rig.new()
	service = rig._spawn_sim(SPOTS)
	agents = rig._add_walkers(service, SPOTS)
	still.table = service.get_table()
	get_tree().root.remove_child(service)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color.YELLOW
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in SPOTS:
		var at := seat(i)
		service.get_table().set_plan_position(agents[i], at)
		var disc := MeshInstance3D.new()
		var shape := CylinderMesh.new()
		shape.top_radius = 0.45 if i < 12 else 2.5
		shape.bottom_radius = shape.top_radius
		shape.height = 0.06
		disc.mesh = shape
		disc.material_override = paint
		main.get_node("%WorldViewport").add_child(disc)
		disc.global_position = Vector3(at.x, canvas.get_surface_height_at(at.x, at.y) + 0.03, at.y)
	var old := GDScript.new()
	old.source_code = FileAccess.get_file_as_string(OS.get_environment("BM_OLD")).replace("class_name CrowdRenderer\n", "").replace("class_name CrowdRenderer\r\n", "")
	old.reload()
	camera.look_at_from_position(Vector3(2, 1.7, 9), Vector3(2, 0.9, 0))
	for name: String in ["committed", "now"]:
		var one: Node3D = old.new() if name == "committed" else CrowdRenderer.new()
		main.get_node("%WorldViewport").add_child(one)
		one.setup(SPOTS)
		one.set_service(still)
		one.set_camera(camera)
		crowds[name] = one
	GameClock.set_speed(1)
	await frames(120)
	await both("eye_before")
	await fly(Vector3(6, 1.7, 7), Vector3(2, 0.9, 0))
	await both("eye_moved")
	for step: Array in [["band_70m", 70.0], ["band_150m", 150.0], ["band_back", 9.0]]:
		await fly(Vector3(2, 1.7 + step[1] * 0.2, step[1]), Vector3(2, 0.9, 0), 120)
		await both(step[0])
	await fly(Vector3(0, 90, 60), Vector3(0, 0, -50))
	await both("district")
	await fly(Vector3(30, 90, 70), Vector3(10, 0, -50))
	await both("district_moved")
	await fly(Vector3(2, 1.7, 9), Vector3(2, 0.9, 0))
	await frames(20)
	GameClock.set_speed(0)
	await frames(20)
	await fly(Vector3(6, 1.7, 7), Vector3(2, 0.9, 0))
	await both("paused_eye")
	await fly(Vector3(2, 40, 110), Vector3(2, 0.9, 0))
	await both("paused_110m")
	await fly(Vector3(100, 6, -85), Vector3(84, 0, -118))
	await both("paused_elsewhere")
	GameClock.set_speed(1)
	await frames(30)
	await both("running_elsewhere")
	# The first twelve set off along z while the camera flies past them, near and from above.
	await fly(Vector3(2, 1.7, 9), Vector3(2, 0.9, 0))
	await frames(20)
	for i in 12:
		still.table.set_plan_position(agents[i], seat(i) + Vector2(0, -12))
	var worst := {"committed": Vector2.ZERO, "now": Vector2.ZERO}
	var last := {}
	var from := camera.global_position
	for i in 240:
		camera.look_at_from_position(from + Vector3(i * 0.08, maxf(i - 120, 0) * 0.5, 0), Vector3(2, 0.9, -5))
		await frames(1)
		for name: String in crowds:
			for k in 12:
				var at: Vector3 = crowds[name].get_world_position_of(agents[k])
				var key := name + str(k)
				if last.has(key):
					worst[name].x = maxf(worst[name].x, at.distance_to(last[key]))
				last[key] = at
				worst[name].y = maxf(worst[name].y, absf(at.x - seat(k).x))
		if i == 60 or i == 200:
			await both("walking_%d" % i)
			last.clear()
	for name: String in worst:
		print("RESULT walking under a moving camera | %s | longest step in a frame %.3f m, off the line %.3f m" % [name, worst[name].x, worst[name].y])
	service.free()
