extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## The seven finishes in the real district, on its lawn and beside its streets. A fixture stands
## in for lane R's ribbon service, so lane T draws dirt and gravel with BM5.3's maps.

const Kit := preload("res://assets/build-mode/paths/path_kit.gd")
const Finishes := preload("res://assets/build-mode/paths/path_finishes.gd")


class Ribbons extends Node:
	signal surfaces_changed(area: Rect2)
	var rows: Array[Dictionary] = []

	func get_ribbons(_area: Rect2) -> Array[Dictionary]:
		return rows

	func get_revision() -> int:
		return 1


func _x(i: int) -> float:
	return (i - 3) * 3.0


func _line(i: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in 41:
		var t := float(k) / 40.0
		out.append(Vector2(_x(i) + sin(clampf(t * 2.0 - 0.3, 0.0, 1.0) * PI) * 0.9, lerpf(33.0, 49.0, t)))
	return out


func run() -> void:
	await start_sandbox()
	(ServiceLocator.get_service(&"environment") as EnvironmentService).set_quality(&"medium")
	await add_community(Rect2(-90, 52, 180, 90), Vector2(18, 28))
	for lot in lots().slice(0, 4):
		build_on(lot, cottage())
	var plants: LandscapePlants = main.find_children("LandscapePlants", "", true, false)[0]
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var world: Node3D = lane.get_parent()
	var grade := func(plan: Vector2) -> float: return canvas.get_grade_at(plan.x, plan.y)
	print("INFO ribbon service before: ", ServiceLocator.get_service(&"path_surfaces"))
	var fixture := Ribbons.new()
	add_child(fixture)
	var cover: Array[Dictionary] = []
	var half := 0.75
	for i in PathSurfaces.IDS.size():
		var id: StringName = PathSurfaces.IDS[i]
		var line := _line(i)
		var halves := PackedFloat32Array()
		var offsets := PackedFloat32Array()
		for p in line:
			halves.append(half)
			offsets.append(Kit.walk_offset(id))
		var finish := Finishes.finish(id)
		if PathSurfaces.is_drawn_by_terrain(id):
			fixture.rows.append({"path_id": StringName("path_%d" % i), "piece_id": StringName("seg_%d" % i), "lot_id": &"",
				"surface": id, "edge": &"", "points": line, "half_widths": halves, "offsets": offsets,
				"level_y": PackedFloat32Array(), "revision": 1, "area": Rect2(_x(i) - 2.0, 32.0, 5.0, 18.0),
				"closed_start": true, "closed_end": true, "bridge": false})
		else:
			cover.append({"points": line, "half_width": half + float(finish["cover"]["extra"]),
				"feather": finish["cover"]["feather"], "wear": finish["cover"]["wear"]})
		var node := Kit.build(id, line, PackedFloat32Array([half]), 0, {"height": grade})
		# T draws the ground of dirt and gravel; only their loose stones are meshes.
		if PathSurfaces.is_drawn_by_terrain(id):
			for child in node.get_children():
				if child.name != "Scatter":
					child.free()
		world.add_child(node)
	ServiceLocator.register(&"path_surfaces", fixture)
	plants.cover.set_paths(&"bm5_3", cover)
	# Today's footpath beside them, with today's material.
	var roads: Node = main.find_children("*", "RoadRoot", true, false)[0]
	var strip := MeshInstance3D.new()
	var soup := SurfaceTool.new()
	soup.begin(Mesh.PRIMITIVE_TRIANGLES)
	soup.set_normal(Vector3.UP)
	for k in 32:
		var z0 := 33.0 + k * 0.5
		var quad := [Vector2(11.4, z0), Vector2(12.9, z0), Vector2(12.9, z0 + 0.5), Vector2(11.4, z0 + 0.5)]
		for c: int in [0, 1, 2, 0, 2, 3]:
			soup.add_vertex(Vector3(quad[c].x, canvas.get_grade_at(quad[c].x, quad[c].y) + 0.15, quad[c].y))
	strip.mesh = soup.commit()
	strip.material_override = roads.call("_ensure_walkway")
	world.add_child(strip)

	await frames(120)
	while not plants.cover.is_settled():
		await frames(1)
	await frames(60)
	for node in main.find_children("*", "ZoneOverlayMesh", true, false) + main.find_children("*", "CommunityOverlay", true, false) + main.find_children("HUDRoot", "", true, false):
		node.visible = false
	var camera := Camera3D.new()
	camera.far = 2000
	camera.fov = 55
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	var h := TerrainService.get_height_at(0, 42)
	var views := {
		"builder": [Vector3(1, 11, 25), Vector3(0, 0, 43)],
		"district": [Vector3(22, 45, -2), Vector3(0, 0, 55)],
		"street": [Vector3(-16, 5, 62), Vector3(0, 0, 46)],
		"eye_loose": [Vector3(-7.4, 1.65, 34.5), Vector3(-6.8, 0, 40)],
		"eye_stones": [Vector3(-1.5, 1.65, 34.5), Vector3(-0.8, 0, 40)],
		"eye_built": [Vector3(5.0, 1.65, 34.5), Vector3(5.8, 0, 40)],
		"eye_street": [Vector3(12.0, 1.65, 45.0), Vector3(3.0, 0, 54)],
		"graze": [Vector3(-12, 1.0, 46), Vector3(0, 0, 44)],
	}
	for name: String in views:
		camera.look_at_from_position(Vector3(0, h, 0) + views[name][0], Vector3(0, h, 0) + views[name][1])
		await frames(40)
		while not plants.cover.is_settled():
			await frames(1)
		await frames(20)
		await shot(name)
