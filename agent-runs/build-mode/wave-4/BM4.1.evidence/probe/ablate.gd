extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Where the ground cover's time goes, bare district at eye level.


func run() -> void:
	await start_sandbox()
	(ServiceLocator.get_service(&"environment") as EnvironmentService).set_quality(&"high")
	var plants: LandscapePlants = main.find_children("LandscapePlants", "", true, false)[0]
	var cover := plants.cover
	quiet_window()
	var world: SubViewport = main.get_node("%WorldViewport")
	var camera := Camera3D.new()
	camera.far = 2000
	world.add_child(camera)
	camera.make_current()
	var h := TerrainService.get_height_at(0, 0)
	camera.look_at_from_position(Vector3(0, h + 1.7, 14), Vector3(0, h + 0.5, 0))
	while not cover.is_settled():
		await frames(1)
	await frames(90)
	var hold := func(_t: float) -> void: pass
	for round in 1:
		cover.visible = false
		await time_path("none", hold, 200)
		cover.visible = true
		await time_path("all", hold, 200)
		for swap: Array in [["constant tint", "ground = meadow_tint(root);", "ground = grass_color;"],
				["two noises", "ground = meadow_tint(root);", "ground = meadow_tint_from(root, 0.44, 0.44);"],
				["no wind", "VERTEX = wind_vertex(VERTEX, MODEL_MATRIX, CUSTOM0, eye);", ""]]:
			var was: Shader = cover._fast.shader
			var other := Shader.new()
			other.code = was.code.replace(swap[1], swap[2])
			for material: ShaderMaterial in [cover._fast, cover._slow]:
				material.shader = other
			await frames(60)
			await time_path(swap[0], hold, 200)
			for material: ShaderMaterial in [cover._fast, cover._slow]:
				material.shader = was
			await frames(30)
	var terrain := StandardMaterial3D.new()
	cover.visible = false
	for node: MeshInstance3D in main.find_children("*", "MeshInstance3D", true, false):
		if node.material_override is ShaderMaterial and String((node.material_override as ShaderMaterial).shader.resource_path).ends_with("terrain_surface.gdshader"):
			node.material_override = terrain
	await time_path("none, plain ground", hold, 200)
