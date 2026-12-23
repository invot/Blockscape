extends "gallery.gd"
## The awkward entrances: each building here once lost its door (gate defect 1).


func _go() -> void:
	_stage()
	var x := 0.0
	for entry: Array in _cases():
		var plan: BlockPlan = entry[1]
		var mesh := BlockMeshBuilder.build(plan, plan.bounds().position)
		var body := MeshInstance3D.new()
		body.mesh = mesh
		body.position = Vector3(x, 0, 0)
		view.add_child(body)
		var door := plan.auto_door()
		print("INFO %s: door %s" % [entry[0], door])
		x += plan.bounds().size.x + 3.5
	x -= 3.5
	for shot: Array in [["doors_a", 0.0, 0.5], ["doors_b", 0.5, 1.0]]:
		var mid := Vector3(x * (float(shot[1]) + float(shot[2])) * 0.5, 2.6, 2.0)
		look(mid + Vector3(-x * 0.1, 3.0, -(x * 0.34 + 6.0)), mid, 40)
		for i in 6:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		view.get_texture().get_image().save_jpg("%s/%s.jpg" % [OS.get_environment("BM_OUT"), shot[0]], 0.88)
	print("RESULT finished")
	get_tree().quit(0)


func _cases() -> Array:
	var out: Array = []
	var shops := BlockSession.new()
	shops.plan = first_box(&"commercial", Rect2(0, 0, 9, 7), 2)
	shops.request_action(&"set_scope", {"value": &"surface"})
	for cell: Vector3i in shops.plan.cells.keys():
		for dir in 4:
			if cell.y == 0 and shops.plan.shows_wall(cell, dir):
				shops.select_surface(cell, dir)
				shops.request_action(&"choose", {"field": "detail", "value": &"shop"})
				shops.request_action(&"lock")
	out.append(["all shop windows, locked", shops.plan])
	for less: float in [2.5, 3.0]:
		var porch := BlockSession.new()
		porch.load_design(&"stock_terrace_porch")
		porch.set_mass(1, {"w": 9.0 - less})
		out.append(["porch %.1f narrower" % less, porch.plan])
	var wing := BlockSession.new()
	wing.load_design(&"stock_corner_storefront")
	var box := wing.plan.bounds()
	wing.add_mass(&"box", Rect2(box.end.x, box.position.y, 4, 5))
	wing.request_action(&"restore_automatic", {"scope": &"building"})
	out.append(["storefront, wing, restored", wing.plan])
	var slim := first_box(&"cottage", Rect2(0, 0, 2, 2), 2)
	slim.masses[0]["shape"] = "tower"
	slim.rebuild_cells()
	out.append(["slim tower", slim])
	out.append(["under an overhang", first_box(&"urban", Rect2(0, 0, 6, 6), 1, [[Rect2(-2, -2, 10, 10), 1, 1, "box"]])])
	return out
