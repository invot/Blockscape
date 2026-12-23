extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM6.1: every shape this task draws, on a plain lawn. shapes.gd

const Links := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinks.gd")
const Openings := preload("res://systems/building_editor/build_mode/bm6_1_b/OpeningChoices.gd")
const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")

var stage: Node3D
var camera: Camera3D


func house(family: StringName, floors := 1, size := Vector2(12.0, 7.2)) -> BlockPlan:
	var plan := BlockPlan.new()
	var mass := BlockMass.make(Rect2(Vector2.ZERO, size), 0, floors)
	mass["id"] = 1
	plan.masses.append(mass)
	plan.massed = true
	plan.seed_value = 3
	plan.rebuild_cells()
	if family != &"":
		Choices.set_family(plan, family, {"scope": &"building", "part": 1, "surface": {}})
	return plan


func path(plan: BlockPlan, x: float, width: float, rise: float, ramp := false) -> void:
	var ends := [{"source": "path:a", "point": Vector3(x, -rise, 0), "tangent": Vector2(0, 1), "width_m": width}]
	plan.set_links(Links.resolve(plan, Transform3D.IDENTITY, ends)["rows"])
	if ramp:
		plan.set_links(Links.act(plan, plan.links, 1, LinkRules.VARIANT, "ramp")["rows"])


func put(plan: BlockPlan, at: Vector3) -> void:
	var node := MeshInstance3D.new()
	node.mesh = BlockMeshBuilder.build(plan, Vector2.ZERO)
	node.position = at
	stage.add_child(node)


func clear() -> void:
	for node in stage.get_children():
		if node is MeshInstance3D and node.name != "Lawn":
			node.free()


func look(eye: Vector3, at: Vector3, name: String) -> void:
	camera.look_at_from_position(eye, at)
	await frames(12)
	await shot(name)


func bays(plan: BlockPlan, level: int, dir: int) -> Array[Vector4i]:
	var out: Array[Vector4i] = []
	for cell: Vector3i in plan.cells:
		if cell.y == level and plan.shows_wall(cell, dir):
			out.append(Vector4i(cell.x, cell.y, cell.z, dir))
	out.sort()
	return out


func act(plan: BlockPlan, key: Vector4i, action: StringName, more := {}) -> void:
	var why: Array = []
	if not Openings.apply(plan, action, more, plan.place_of(Vector3i(key.x, key.y, key.z), key.w), why):
		print("INFO %s refused: %s" % [action, why])


func run() -> void:
	stage = Node3D.new()
	get_tree().root.add_child(stage)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 150, 0)
	sun.shadow_enabled = true
	stage.add_child(sun)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.72, 0.82, 0.92)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.8, 0.85, 0.95)
	world.environment.ambient_light_energy = 0.6
	stage.add_child(world)
	var lawn := MeshInstance3D.new()
	lawn.name = "Lawn"
	lawn.mesh = PlaneMesh.new()
	(lawn.mesh as PlaneMesh).size = Vector2(200, 200)
	var green := StandardMaterial3D.new()
	green.albedo_color = Color(0.36, 0.5, 0.25)
	lawn.material_override = green
	stage.add_child(lawn)
	camera = Camera3D.new()
	camera.fov = 40
	stage.add_child(camera)
	camera.make_current()
	# Single, double and arched doors in six families, on level ground.
	var families: Array = [&"suburban", &"craftsman", &"brownstone", &"urban", &"contemporary", &"victorian"]
	for sheet in 2:
		for i in 3:
			for k in 3:
				var plan := house(families[sheet * 3 + i])
				path(plan, 8.4, [1.2, 2.2, 3.2][k], 0.0)
				put(plan, Vector3(k * -15.0, 0, i * 16.0))
			await look(Vector3(-10, 5.0, i * 16.0 - 21.0), Vector3(-10, 1.4, i * 16.0), "doors_%s" % families[sheet * 3 + i])
			clear()
	# What bridges a height.
	lawn.position.y = -0.55
	for i in 3:
		var plan := house([&"suburban", &"brownstone", &""][i])
		path(plan, 8.4, 1.6, 0.55, i == 1)
		put(plan, Vector3(i * -15.0, 0, 0))
	await look(Vector3(-4, 4.0, -17), Vector3(-9, 0.6, 0), "heights")
	clear()
	lawn.position.y = 0.0
	# Sets of windows, garden doors and dormers, on the back wall (from the other side).
	sun.rotation_degrees = Vector3(-42, -30, 0)
	for i in 3:
		var plan := house([&"suburban", &"", &"contemporary"][i], 2, Vector2(14.4, 7.2))
		for level in 2:
			var row := bays(plan, level, 2)
			for key in row.slice(1, 6):
				Choices.choose(plan, &"detail", "window", BuildDetail.CUSTOM, {"scope": &"surface", "part": 1, "surface": plan.place_of(Vector3i(key.x, key.y, key.z), 2)})
			act(plan, row[1], &"join_windows", {"count": 2 if level == 0 else 3})
			if level == 0:
				act(plan, row[4], &"join_windows", {"count": 2})
				act(plan, row[4], &"lower_opening")
		act(plan, bays(plan, 1, 2)[4], &"add_dormer")
		put(plan, Vector3(i * 18.0, 0, 0))
		await look(Vector3(i * 18.0 + 9.0, 5.0, 24.0), Vector3(i * 18.0 + 7.0, 3.0, 7.0), "sets_%d" % i)
	print("INFO done")
