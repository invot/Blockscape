extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM4.2 follow-up. boot.gd -- followup.gd <zones|levels|calm>

const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")
var camera: Camera3D


func run() -> void:
	await start_sandbox()
	camera = Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	await call("_" + arg(1))


func _image() -> Image:
	await drawn(2)
	return (main.get_node("%WorldViewport") as SubViewport).get_texture().get_image()


func _change(a: Image, b: Image) -> float:
	var total := 0.0
	var count := 0
	for y in range(0, a.get_height(), 4):
		for x in range(0, a.get_width(), 4):
			total += absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance())
			count += 1
	return total / count * 255.0


## The real mouse pointer rests somewhere over the window and would light a lot up.
func _rest(overlay: ZoneOverlayMesh) -> void:
	overlay.set_selected(&"")
	overlay.set_hovered(&"")


func _blocks(a: Image, b: Image) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(25 * 15)
	for y in range(0, mini(a.get_height(), 896), 8):
		for x in range(0, mini(a.get_width(), 1600), 8):
			out[y / 64 * 25 + x / 64] += absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance()) * 255.0 / 64.0
	return out


func _zones() -> void:
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	build_on(lots()[0], cottage())
	await frames(90)
	EventBus.action_requested.emit(&"tool:select", null)
	var overlay: ZoneOverlayMesh = main.find_children("*", "ZoneOverlayMesh", true, false)[0]
	var centre := lots()[0].get_centroid()
	var at := Vector3(centre.x - 15, 0, centre.y + 1)
	var views := {"eye": [Vector3(-6, 1.2, 0.5), Vector3(8, 1.2, 0)], "builder": [Vector3(-10, 14, -16), Vector3(4, 0, 0)],
		"mid": [Vector3(-10, 45, -50), Vector3(0, 0, 0)], "district": [Vector3(20, 150, -120), Vector3(60, 0, -40)]}
	for fade: float in [0.0, 1.0]:
		overlay._fill_material.set_shader_parameter(&"near_fade", fade)
		for view: String in views:
			camera.look_at_from_position(at + views[view][0], at + views[view][1])
			await frames(30)
			print("INFO %s: the pointer hovers '%s', selected '%s'" % [view, overlay.hovered_id, overlay.selected_id])
			_rest(overlay)
			await shot("zones_%s_%s" % [view, "after" if fade > 0.0 else "before"])
	# The lot under the eye-level camera, and its nearest neighbour.
	var stand := Vector2(at.x - 3, at.z)
	var near: Array = lots()
	near.sort_custom(func(a: ZoneParcel, b: ZoneParcel) -> bool:
		return a.get_centroid().distance_to(stand) < b.get_centroid().distance_to(stand))
	for lot: ZoneParcel in near.slice(0, 3):
		print("INFO near %s centre %s holds the camera %s" % [lot.id, lot.get_centroid(), Geometry2D.is_point_in_polygon(stand, lot.get_polygon())])
	# parcel_6 is the lot the pointer picked at eye level, so it fills that view.
	var under := &"parcel_6"
	var other: StringName = near[0].id
	print("INFO lots ", under, " ", other)
	for view: String in ["eye", "builder"]:
		camera.look_at_from_position(at + views[view][0], at + views[view][1])
		await frames(20)
		overlay.set_selected(under)
		overlay.set_hovered(other)
		await shot("zones_%s_marked" % view)
		print("INFO %s marked: selected '%s' hovered '%s' after the shot" % [view, overlay.selected_id, overlay.hovered_id])
	_rest(overlay)
	var sun: DirectionalLight3D = main.get_node("%Sun")
	sun.rotation_degrees = Vector3(-12, -60, 0)
	sun.light_color = Color(1, 0.66, 0.42)
	sun.light_energy = 0.6
	var air: Environment = main.get_node("%WorldEnvironment").environment
	air.ambient_light_color = Color(0.45, 0.46, 0.62)
	for view: String in ["eye", "builder", "district"]:
		camera.look_at_from_position(at + views[view][0], at + views[view][1])
		await frames(20)
		_rest(overlay)
		await shot("zones_%s_dusk" % view)
	# A slow descent: the fill must fade without a jump.
	sun.light_energy = 1.0
	(ServiceLocator.get_service(&"environment") as Node).set_process(false)
	overlay.set_overlay_active(true)
	var last := 0.0
	var worst := 0.0
	for i in 60:
		var height := lerpf(160.0, 8.0, i / 59.0)
		camera.look_at_from_position(at + Vector3(-1, height, -1), at)
		_rest(overlay)
		overlay.visible = true
		var on := await _image()
		overlay.visible = false
		var share := _change(on, await _image())
		if i > 0:
			worst = maxf(worst, absf(share - last))
		if i % 10 == 0 or i == 59:
			print("RESULT fill | camera %.0f m | visible change %.3f" % [height, share])
		last = share
	print("RESULT fill | largest step between two of 60 heights %.3f" % worst)


## The camera flies through the painted woodland with the wind held. A level that swaps
## shows as one step far above its neighbours.
func _levels() -> void:
	await paint_cover(Rect2(-192, -192, 384, 384), TerrainBrush.Mix.WOODLAND)
	await frames(240)
	(ServiceLocator.get_service(&"environment") as Node).set_process(false)
	for path: Array in [["eye level", Vector3(0, 1.7, 90), Vector3(0, 1.7, 60), 1.2], ["overview", Vector3(0, 60, 170), Vector3(0, 60, 140), -25.0]]:
		var steps: Array[float] = []
		var last: Image = null
		var earlier: Image = null
		var worst := 0.0
		var history: Array[PackedFloat32Array] = []
		var pops: Array[float] = []
		var worst_pop := 0.0
		for i in 751:
			var from: Vector3 = (path[1] as Vector3).lerp(path[2], i / 750.0)
			camera.look_at_from_position(from, from + Vector3(0, path[3], -60))
			if i == 0:
				await frames(60)
			var now := await _image()
			if last != null:
				var change := _change(last, now)
				steps.append(change)
				if change > worst:
					worst = change
					last.save_jpg("%s/step_%s_a.jpg" % [out_dir, path[0].replace(" ", "_")], 0.85)
					now.save_jpg("%s/step_%s_b.jpg" % [out_dir, path[0].replace(" ", "_")], 0.85)
				# A swap is one block that jumps in one step and is quiet before and after it.
				history.append(_blocks(last, now))
				if history.size() > 2:
					var pop := 0.0
					var where := 0
					for b in history[0].size():
						var jump := history[1][b] - maxf(history[0][b], history[2][b])
						if jump > pop:
							pop = jump
							where = b
					pops.append(pop)
					if pop > worst_pop:
						worst_pop = pop
						print("INFO pop %s step %d block x%d y%d jump %.1f" % [path[0], i - 1, where % 25 * 64, where / 25 * 64, pop])
						earlier.save_jpg("%s/pop_%s_a.jpg" % [out_dir, path[0].replace(" ", "_")], 0.9)
						last.save_jpg("%s/pop_%s_b.jpg" % [out_dir, path[0].replace(" ", "_")], 0.9)
					history.pop_front()
			earlier = last
			last = now
		print("RESULT blocks | %s | lone jump of a 64 px block, p50 %.2f p95 %.2f max %.2f" % [path[0], pct(pops, 0.5), pct(pops, 0.95), pct(pops, 1.0)])
		print("RESULT levels | %s | change a step p50 %.2f p95 %.2f max %.2f (0 to 255)" % [path[0], pct(steps, 0.5), pct(steps, 0.95), pct(steps, 1.0)])


func _calm() -> void:
	var environment := ServiceLocator.get_service(&"environment") as EnvironmentService
	var holder := Node3D.new()
	main.get_node("%World").add_child(holder)
	var ids: Array[StringName] = [&"oak", &"fir", &"apple", &"meadow", &"wildflower", &"ornamental", &"shrub", &"grass"]
	for i in 48:
		var node := MeshInstance3D.new()
		node.mesh = Plants.mesh(ids[i] if i < 3 else ids[3 + i % 5], 0)
		node.position = Vector3((i - 1) * 6.0, 0, -8) if i < 3 else Vector3((i % 15 - 7) * 0.8, 0, -float(i / 15) * 0.9)
		node.position.y = TerrainService.get_height_at(node.position.x, node.position.z)
		holder.add_child(node)
	camera.look_at_from_position(Vector3(0, 1.8, 7), Vector3(0, 2.2, -4))
	for calm: bool in [false, true, false]:
		environment.set_reduced_motion(calm)
		await frames(90)
		var moved: Array[float] = []
		var last := await _image()
		for i in 12:
			await frames(10)
			var now := await _image()
			moved.append(_change(last, now))
			last = now
		await shot("motion_%s" % ("reduced" if calm else "full"))
		print("RESULT motion | reduced %s | change p50 %.3f max %.3f" % [calm, pct(moved, 0.5), pct(moved, 1.0)])


## Real tools, armed the way the HUD arms them, seen at eye level.
func _tools() -> void:
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	build_on(lots()[0], cottage())
	await frames(90)
	EventBus.action_requested.emit(&"tool:select", null)
	var overlay: ZoneOverlayMesh = main.find_children("*", "ZoneOverlayMesh", true, false)[0]
	var centre := lots()[0].get_centroid()
	var at := Vector3(centre.x - 15, 0, centre.y + 1)
	camera.look_at_from_position(at + Vector3(-6, 1.2, 0.5), at + Vector3(8, 1.2, 0))
	await _tool_shot(overlay, "select")
	EventBus.action_requested.emit(&"tool:parcel", null)
	var trace: Array[String] = []
	for i in 40:
		await frames(1)
		trace.append("%.2f" % float(overlay._fill_material.get(ZoneOverlayMesh.NEAR_FADE)))
	print("RESULT tools | fade frame by frame %s" % " ".join(trace))
	await _tool_shot(overlay, "parcel")
	var path := "user://bm4_2_tool.res"
	print("RESULT tools | save %d" % SaveService.save_to(path))
	print("RESULT tools | load %d" % SaveService.load_from(path))
	await frames(60)
	camera.make_current()
	await _tool_shot(overlay, "after_load")
	EventBus.action_requested.emit(&"tool:community_planner", null)
	await _tool_shot(overlay, "planner")
	EventBus.action_requested.emit(&"tool:parcel", null)
	await _tool_shot(overlay, "parcel_again")
	OverlayService.set_overlay(ZoneOverlayMesh.OVERLAY_ID, false)
	await _tool_shot(overlay, "overlay_off")
	OverlayService.set_overlay(ZoneOverlayMesh.OVERLAY_ID, true)
	await _tool_shot(overlay, "overlay_on")
	key(KEY_ESCAPE)
	await _tool_shot(overlay, "escape")


func _tool_shot(overlay: ZoneOverlayMesh, name: String) -> void:
	await frames(40)
	_rest(overlay)
	await shot("tool_" + name)
	var tool := ToolService.get_active_tool()
	print("RESULT tools | %s | active '%s' | near_fade %.2f" % [name, tool.tool_id if tool != null else &"", float(overlay._fill_material.get(ZoneOverlayMesh.NEAR_FADE))])
