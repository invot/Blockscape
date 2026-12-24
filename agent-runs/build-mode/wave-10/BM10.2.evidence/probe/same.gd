extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Every library plant in rows (the nursery) and a painted garden, at one fixed wind phase.
## run.sh <scratch> same.gd <tag> ; compare the PNGs of two tags with diff.gd
const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")
const TREES := ["oak", "maple", "copper", "blossom", "fir", "pine"]


func run() -> void:
	await start_sandbox()
	var wind := ServiceLocator.get_service(&"environment") as EnvironmentService
	var tag := arg(1, "x")
	var world: SubViewport = main.get_node("%WorldViewport")
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.make_current()
	main.find_children("HUDRoot", "", true, false)[0].visible = false
	var canvas := TerrainService.get_canvas()
	var tool := main.find_children("TerrainBrushTool", "", true, false)[0] as TerrainTool
	tool.set_option(&"mode", TerrainBrush.MODE_LABELS[TerrainBrush.Mode.FLOWERS])
	tool.set_option(&"radius", 7.0)
	tool.begin_stroke(Vector2(0, -60))
	tool.commit()
	var row := Node3D.new()
	world.add_child(row)
	var i := 0
	for id: StringName in Plants.CATALOG:
		for level in Plants.lods(id):
			var data := MultiMesh.new()
			data.transform_format = MultiMesh.TRANSFORM_3D
			data.mesh = Plants.mesh(id, 0, level)
			data.instance_count = 1
			var x := (i % 12) * 5.0 - 27.0
			var z := -130.0 - (i / 12) * 8.0
			data.set_instance_transform(0, Transform3D(Basis(), Vector3(x, canvas.get_height_at(x, z), z)))
			var show := MultiMeshInstance3D.new()
			show.multimesh = data
			row.add_child(show)
			i += 1
	await frames(200)
	wind.set_process(false)
	wind._phase = Vector4(1.0, 2.0, 3.0, 4.0)
	wind.advance(0.0)
	for view: Array in [["nursery", Vector3(0, 14, -104), Vector3(0, 1, -134)], ["garden", Vector3(0, 3.0, -50), Vector3(0, 0, -60)]]:
		camera.look_at_from_position(view[1], view[2])
		await frames(120)
		await drawn(1)
		get_tree().root.get_texture().get_image().save_png("%s/same_%s_%s.png" % [out_dir, view[0], tag])
	print("INFO plants shown ", i)
