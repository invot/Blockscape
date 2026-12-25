extends SceneTree
## Headless: one hash over every plant of five mixes on a hilly district. The same number in two
## trees means that not one plant moved.

func _initialize() -> void:
	await process_frame
	var service: Node = root.get_node("TerrainService")
	var canvas: Node = load("res://systems/terrain/TerrainCanvas.gd").new()
	canvas.auto_flush = false
	canvas.configure(null, false)
	var side: int = canvas.get_resolution()
	var heights := PackedFloat32Array()
	heights.resize(side * side)
	for i in heights.size():
		heights[i] = 3.0 + 2.0 * sin((i % side) * 0.07) * cos((i / side) * 0.05)
		canvas.cover.set_pixel(i % side, i / side, Color8(0, 0, 0, (1 + (i % side) * 5 / side) * 32 + 4 + (i / side) % 28))
	canvas.set_height_region(Rect2i(0, 0, side, side), heights)
	service.register_canvas(canvas)
	root.add_child(canvas)
	var plants: Node = load("res://systems/terrain/LandscapePlants.gd").new()
	canvas.add_child(plants)
	plants.set_process(false)
	canvas.paint_changed(Rect2i(0, 0, side, side))
	var rows := {}
	var count := 0
	var start := Time.get_ticks_usec()
	for x in range(-4, 4):
		for z in range(-4, 4):
			var batches: Dictionary = plants._scatter(Vector2i(x, z))
			for species: Variant in batches:
				count += (batches[species] as Array).size()
			rows[Vector2i(x, z)] = batches
	var ms := (Time.get_ticks_usec() - start) / 1000.0
	print("RESULT plants %d hash %d; %.2f ms a tile" % [count, hash(var_to_bytes(rows)), ms / rows.size()])
	quit()
