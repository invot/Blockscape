extends "res://agent-runs/build-mode/wave-6/BM6.3.evidence/probe/fence.gd"
## BM11.3: 300 houses, each with a bed, a fence and a climber on it. What each layer costs, then
## brush strokes. district.gd <houses> <what: layers|views|stroke|cycle>. Same scene as BM8.2's speed.gd.

var canvas: TerrainCanvas
var plants: LandscapePlants
var view: ClimberView
var focus := Vector3.ZERO
var homes: Array[ZoneParcel] = []


func beds(at: Vector2, half: float) -> void:
	var a := Vector2i(canvas.world_to_pixel(at.x - half, at.y - half).round())
	var b := Vector2i(canvas.world_to_pixel(at.x + half, at.y + half).round())
	for y in range(a.y, b.y + 1):
		for x in range(a.x, b.x + 1):
			canvas.cover.set_pixel(x, y, Color8(0, 0, 0, TerrainBrush.Mix.GARDEN * 32 + 26))


func fence_line(lot: ZoneParcel) -> PackedVector2Array:
	var side := lot.frontage_dir.orthogonal()
	var back := lot.get_centroid() - lot.frontage_dir * 6.5
	return PackedVector2Array([back - side * 3.0, back + side * 3.0])


func run() -> void:
	await start_sandbox(true)
	quiet_window()
	fences = ServiceLocator.get_service(&"fences")
	camera = main.get_node("%RTSCamera3D")
	view = ServiceLocator.get_service(&"climber_view")
	plants = main.find_children("*", "LandscapePlants", true, false)[0]
	canvas = TerrainService.get_canvas()
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	for lot in lots():
		if homes.size() < int(arg(1, "300")) and build_on(lot, custom(homes.size())) != null:
			homes.append(lot)
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	await frames(120)
	focus = lane.registry.get_all()[0].transform.origin
	print("RESULT houses %d, static memory %d MB" % [homes.size(), OS.get_static_memory_usage() / 1048576])
	var what := arg(2, "layers")
	if what == "layers" or what == "views":
		await time_both("houses only")
	var store: ClimberStore = ServiceLocator.get_service(&"climbers")
	var kinds := ["ivy", "rose", "clematis", "honeysuckle", "wisteria", "grape"]
	var clock := Time.get_ticks_msec()
	for i in homes.size():
		var lot := homes[i]
		beds(lot.get_centroid() - lot.frontage_dir * 6.5, 2.5)
		if not CommandStack.commit(fences.build_fence(FenceCatalog.IDS[i % 5] if arg(3) == "mixed" else &"picket", 1.6, fence_line(lot))):
			continue
		fences.draw_now()
		var on: Array[Dictionary] = fences.get_climb_surfaces(fences.get_fences()[-1]["id"])
		CommandStack.commit(store.plant(kinds[i % 6], ClimberRules.host_on(on[0], 3.0)))
	canvas.paint_changed(Rect2i(Vector2i.ZERO, Vector2i.ONE * canvas.get_resolution()))
	while view.is_busy():
		await frames(1)
	await frames(180)
	print("RESULT dressed after %d ms: %d fences, static memory %d MB" % [Time.get_ticks_msec() - clock, fences.get_fences().size(), OS.get_static_memory_usage() / 1048576])
	match what:
		"layers":
			await _layers()
		"views":
			await time_both("all")
			for row: Array in [["near", 14.0, 18.0], ["street", 35.0, 60.0], ["district", 50.0, 220.0]]:
				camera.set_view(focus if row[2] < 200.0 else Vector3.ZERO, 200.0, row[1], row[2])
				await frames(60)
				await shot("fences_" + row[0])
		"stroke":
			await _stroke()
		"cycle":
			await _cycle()


func time_both(name: String) -> void:
	await time_path(name + " close", rts_path(focus, 25.0, 12.0, 90.0))
	info()
	await time_path(name + " district", rts_path(Vector3.ZERO, 50.0, 220.0, 60.0))
	info()


## Draws of the picture itself and of its shadows.
func info() -> void:
	var rid: RID = main.get_node("%WorldViewport").get_viewport_rid()
	var out := []
	for type in [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW]:
		for what in [RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME]:
			out.append(RenderingServer.viewport_get_render_info(rid, type, what))
	print("RESULT   seen: objects %d draws %d prims %d | shadows: objects %d draws %d prims %d | cpu of drawing %.2f ms" % (out + [RenderingServer.viewport_get_measured_render_time_cpu(rid)]))


func _layers() -> void:
	var world := main.get_node("%World")
	var names := []
	for child in world.get_children():
		names.append("%s(%d)" % [child.name, child.find_children("*", "GeometryInstance3D", true, false).size()])
	print("INFO world ", ", ".join(names))
	await time_both("all")
	for child in [fences, view, plants, plants.cover, lane, canvas] + main.find_children("*", "LotGardens", true, false) + main.find_children("*", "PropRoot", true, false) + main.find_children("*", "RoadRoot", true, false):
		if child is Node3D and child.visible:
			child.visible = false
			await time_both("without " + str(child.name))
			child.visible = true
	await time_both("all again")


func p(values: Array[float], share: float) -> float:
	values.sort()
	return values[int((values.size() - 1) * share)]


## One long stroke over many tiles, pointer held, then the second after it. Three strokes.
func _stroke() -> void:
	ToolService.deactivate()
	EventBus.action_requested.emit(&"tool:terrain_brush", null)
	for mode: String in ["Mixed planting", "Woodland", "Raise"]:
		ToolService.set_option(&"mode", mode)
		for place: Vector2 in [Vector2(focus.x, focus.z), lots()[0].get_centroid()]:
			await look(place, 0.0, 45.0, 45.0)
			var at := px(place)
			var tiles := plants._tiles.duplicate()
			var covered: int = plants.cover.rebuilt
			button(at, MOUSE_BUTTON_LEFT, true)
			var times: Array[float] = []
			for i in 120:
				var start := Time.get_ticks_usec()
				move_to(at + Vector2(sin(i * 0.05) * 420.0, cos(i * 0.09) * 180.0), MOUSE_BUTTON_MASK_LEFT)
				await RenderingServer.frame_post_draw
				times.append((Time.get_ticks_usec() - start) / 1000.0)
			button(at, MOUSE_BUTTON_LEFT, false)
			var slow: Array[float] = []
			for i in 90:
				var start := Time.get_ticks_usec()
				await RenderingServer.frame_post_draw
				slow.append((Time.get_ticks_usec() - start) / 1000.0)
			var changed := 0
			for key: Vector2i in plants._tiles:
				if not is_same(tiles.get(key), plants._tiles[key]):
					changed += 1
			print("RESULT stroke %s: drag p50 %.1f p95 %.1f max %.1f ms, after p50 %.1f p95 %.1f max %.1f ms, plant tiles %d of %d, cover tiles %d" % [mode,
				p(times, 0.5), p(times, 0.95), p(times, 1.0), p(slow, 0.5), p(slow, 0.95), p(slow, 1.0), changed, plants._tiles.size(), plants.cover.rebuilt - covered])
	ToolService.deactivate()


func _counts() -> String:
	return "nodes %d orphans %d objects %d, static %.1f MB, video %.1f MB" % [Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		Performance.get_monitor(Performance.OBJECT_COUNT), OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0]


## Memory after building and taking away the same things again and again.
func _cycle() -> void:
	await look(Vector2(focus.x, focus.z), 0.0, 45.0, 45.0)
	var before := canvas.cover.get_data()
	var side := canvas.get_resolution()
	var whole := Rect2i(0, 0, side, side)
	for turn in 13:
		if turn % 3 == 0:
			print("RESULT after %d rounds: %s" % [turn, _counts()])
		var ids := []
		for i in 30:
			var line := PackedVector2Array([focus_2() + Vector2(-20 + i * 1.5, 40), focus_2() + Vector2(-20 + i * 1.5, 46)])
			var made := fences.build_fence(&"cedar", 1.6, line)
			made.execute()
			ids.append(made)
		fences.draw_now()
		paint_patch(turn)
		await frames(40)
		for made: FenceCommand in ids:
			made.undo()
		fences.draw_now()
		canvas.cover.set_data(side, side, false, canvas.cover.get_format(), before)
		canvas.paint_changed(whole)
		await frames(60)
	print("RESULT at the end: ", _counts())


func focus_2() -> Vector2:
	return Vector2(focus.x, focus.z)


func paint_patch(turn: int) -> void:
	var a := Vector2i(canvas.world_to_pixel(focus.x - 40, focus.z - 40).round())
	var rect := Rect2i(a, Vector2i(60, 60)).intersection(Rect2i(Vector2i.ZERO, Vector2i.ONE * canvas.get_resolution()))
	canvas.cover.fill_rect(rect, Color8(0, 0, 0, (1 + turn % 5) * 32 + 28))
	canvas.paint_changed(rect)
