extends "res://agent-runs/build-mode/wave-11/BM11.3.evidence/probe/district.gd"
## shadows.gd <tag>: 300 houses of all families, some with porches, lattice, balconies: bake time, draws,
## memory, frame times, and still pictures with the sun low to compare (<tag>_*.png in BM_OUT).

const Edits := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformEdits.gd")


func keep(name: String) -> void:
	await drawn(20)
	get_tree().root.get_texture().get_image().save_png(OS.get_environment("BM_OUT").path_join("shadow_%s_%s.png" % [arg(1), name]))


func run() -> void:
	await start_sandbox(true)
	quiet_window()
	camera = main.get_node("%RTSCamera3D")
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	for lot in lots():
		if homes.size() >= 300:
			break
		var plan := custom(homes.size())
		if homes.size() % 3 == 0:
			var made := BlockSession.new()
			made.plan = plan
			made.selected = 1
			for preset: StringName in [[&"porch_screened"], [&"porch_covered", &"trellis_wall"], [&"deck_raised"]][homes.size() / 3 % 3]:
				var next := made.trial_attachment(&"add_attachment", {"preset": preset})
				if next != null:
					made.plan = next
			plan = made.plan
		if build_on(lot, plan) != null or (homes.size() % 3 == 0 and build_on(lot, custom(homes.size())) != null):
			homes.append(lot)
	lane.registry._bulk_load = false
	var began := Time.get_ticks_msec()
	lane.registry._sync_bake()
	print("RESULT %d houses, bake %d ms" % [homes.size(), Time.get_ticks_msec() - began])
	GameClock.set_speed(0)
	await frames(240)
	print("RESULT memory static %d MB, video %d MB" % [OS.get_static_memory_usage() / 1048576, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576])
	focus = lane.registry.get_all()[0].transform.origin
	for row: Array in [["near", 14.0, 18.0], ["street", 35.0, 60.0], ["district", 50.0, 220.0]]:
		camera.set_view(focus if row[2] < 200.0 else Vector3.ZERO, 200.0, row[1], row[2])
		await drawn(60)
		print("RESULT %s draws %d, objects %d" % [row[0], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)])
	if arg(2) == "pictures":
		await pictures()
		return
	for round in 2:
		await time_path("close", rts_path(focus, 25.0, 12.0, 90.0))
		await time_path("district", rts_path(Vector3.ZERO, 50.0, 220.0, 60.0))


## In one run and one moment: with the houses' own shadows (a), again (b, what changes by itself),
## with the merged ones (c), and with none at all (d).
func pictures() -> void:
	get_tree().paused = true
	Engine.time_scale = 0.0
	var bake: Node3D = lane.registry.get_bake_district()
	var merged := func(on: bool) -> void:
		for node: MultiMeshInstance3D in bake.find_children("*", "MultiMeshInstance3D", true, false):
			if node.name.begins_with("Shadow_"):
				node.visible = on
			elif bake.has_node(NodePath(String(node.name).replace("Group_", "Shadow_"))):
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var spots := [[Vector3.ZERO, 200.0, 50.0, 220.0, "district"]]
	for n in [0, 3, 6, 9, 12, 30]:
		var home: BuildingInstance = lane.registry.get_all()[n]
		spots.append([home.transform.origin, 200.0 + n * 7.0, 32.0, 34.0, "house%d" % n])
	for spot: Array in spots:
		camera.set_view(spot[0], spot[1], spot[2], spot[3])
		await drawn(30)
		for one: Array in [["a", false], ["b", false], ["c", true]]:
			merged.call(one[1])
			await keep("%s_%s" % [spot[4], one[0]])
			print("INFO %s %s draws %d" % [spot[4], one[0], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
		# The check of the check: without any shadow of a house the picture has to change.
		for node: MultiMeshInstance3D in bake.find_children("Shadow_*", "MultiMeshInstance3D", true, false):
			node.visible = false
		await keep("%s_d" % spot[4])
	Engine.time_scale = 1.0
	get_tree().paused = false
