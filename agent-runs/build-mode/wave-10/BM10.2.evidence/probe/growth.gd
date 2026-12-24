extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Paint flowers and trees through the tool: pictures while they grow, then undo, redo, cancel.


func picture(name: String) -> void:
	await drawn(1)
	var image := get_tree().root.get_texture().get_image()
	image.resize(960, 540, Image.INTERPOLATE_LANCZOS)
	image.save_jpg("%s/%s.jpg" % [out_dir, name], 0.82)


func run() -> void:
	await start_sandbox()
	var world: SubViewport = main.get_node("%WorldViewport")
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.make_current()
	main.find_children("HUDRoot", "", true, false)[0].visible = false
	var plants := main.find_children("LandscapePlants", "", true, false)[0] as LandscapePlants
	var tool := main.find_children("TerrainBrushTool", "", true, false)[0] as TerrainTool
	var puffs := main.find_children("GroundPuffs", "", true, false)[0] as GroundPuffs
	camera.look_at_from_position(Vector3(0, 5, -44), Vector3(0, 0.5, -60))
	await frames(200)
	check(not plants.is_growing(), "nothing grows after the start")
	for row: Array in [["flowers", TerrainBrush.Mode.FLOWERS, 5.0, Vector2(0, -56)], ["trees", TerrainBrush.Mode.WOODLAND, 14.0, Vector2(0, -78)]]:
		tool.set_option(&"mode", TerrainBrush.MODE_LABELS[row[1]])
		tool.set_option(&"radius", row[2])
		tool.set_option(&"strength", 1.0)
		var had := puffs.emitted
		tool.begin_stroke(row[3])
		tool.commit()
		for i in 5:
			await frames(9 if i else 3)
			await picture("grow_%s_%d" % [row[0], i])
		check(puffs.emitted > had, "%s: %d particles" % [row[0], puffs.emitted - had])
		await get_tree().create_timer(1.2).timeout
		check(not plants.is_growing(), "%s are grown" % row[0])
		CommandStack.undo()
		await frames(12)
		check(not plants.is_growing(), "undo grows nothing")
		CommandStack.redo()
		await frames(3)
		check(not plants.is_growing(), "redo grows nothing")
		await frames(9)
	await picture("grow_after_redo")
	tool.set_option(&"mode", "Mixed planting")
	tool.begin_stroke(Vector2(8, -52))
	await frames(4)
	check(plants.is_growing(), "a held stroke grows at once")
	tool.cancel()
	await picture("grow_cancel_0")
	await frames(60)
	await picture("grow_cancel_1")
