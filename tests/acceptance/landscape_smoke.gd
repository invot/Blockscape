extends SceneTree
## Windowed acceptance. Exercise the real terrain and road tools in Main. Run
## with --path . -s res://tests/acceptance/landscape_smoke.gd -- --dev.

var main: Node
var tools: Node
var bus: Node
var history: Node


func _initialize() -> void:
	_render.call_deferred()


func _render() -> void:
	root.size = Vector2i(1440, 900)
	main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	tools = root.get_node("ToolService")
	bus = root.get_node("EventBus")
	history = root.get_node("CommandStack")
	await process_frame
	root.get_node("GameState").set_mode(4)
	root.get_node("EconomyManager").is_infinite_funds = true
	bus.action_requested.emit(&"tool:terrain_brush", null)
	if tools.get_active_tool() == null:
		quit(1)
		return
	_paint("Rolling hills", 33, [Vector2(-50,-33), Vector2(54,-44)])
	_paint("Cliff", 17, [Vector2(-27,-30), Vector2(-10,-42)])
	_paint("Woodland", 24, [Vector2(-50,-36), Vector2(-29,26)])
	_paint("Evergreens", 26, [Vector2(-24,-45), Vector2(26,-41), Vector2(65,-32)])
	_paint("Wildflowers", 14, [Vector2(-32,10), Vector2(-8,24)])
	_paint("Desert", 27, [Vector2(64,16), Vector2(47,39)])
	_paint("Lake", 27, [Vector2(24,-12)])
	_paint("River", 10, [Vector2(-6,75),Vector2(-5,27), Vector2(4,5),Vector2(20,-12)])
	_paint("Beach", 9, [Vector2(29,8), Vector2(41,-4)])
	_paint("Orchard", 13, [Vector2(22,28)])
	_paint("Trail", 2.4, [Vector2(-50,29),Vector2(-33,14),Vector2(-15,8)])
	_paint("Trail", 2.4, [Vector2(16,8),Vector2(20,14),Vector2(28,22)])
	_place(&"path_bridge", Vector2(-15,8), Vector2(16,8), "Red garden")
	_place(&"road_entry", Vector2(10,-198))
	_place(&"path_entry", Vector2(-34,-198))
	_place(&"road_bridge", Vector2(-20,40),Vector2(14,40), "Stone arch")
	if not history.undo() or not history.redo() or root.get_node("RoadService").get_segments().size() != 4:
		push_error("Landscape road and undo acceptance failed.")
		quit(1)
		return
	_place(&"road_pick:street", Vector2(-20,40), Vector2(-86,40))
	_place(&"road_pick:street", Vector2(14,40), Vector2(96,40))
	if root.get_node("RoadService").get_segments().size() != 6:
		push_error("Bridge ends did not connect to roads.")
		quit(1)
		return
	tools.deactivate()
	var views := [
		["valley", Vector3(1,0,0), 12, 44, 76],
		["gate", Vector3(0,0,-191), 8, 40, 66],
		["bridge", Vector3(4,0,8), -30, 24, 17],
		["meadow", Vector3(-22,0,8), 18, 25, 10],
		["forest", Vector3(-33,0,-22), 24, 25, 14],
	]
	for view in views:
		main.camera.set_view(view[1], view[2], view[3], view[4])
		for i in 14:
			await RenderingServer.frame_post_draw
		var image: Image = main.world_viewport.get_texture().get_image()
		if image.save_png("res://shots/landscape_%s.png" % view[0]) != OK:
			quit(1)
			return
	main.camera.set_view(Vector3(2, 0, 0), 12, 48, 87)
	bus.action_requested.emit(&"tool:terrain_brush", null)
	tools.set_option(&"mode", "Woodland")
	tools.get_active_tool().handle_pointer(InputEventMouseMotion.new(), _hit(Vector2(-28, -28)))
	for i in 5:
		await RenderingServer.frame_post_draw
	if root.get_texture().get_image().save_png("res://shots/landscape_tools.png") != OK:
		quit(1)
		return
	# Photograph alternative crossings over the same cut with several widths.
	while root.get_node("RoadService").get_segments().size() > 0:
		if not history.undo():
			quit(1)
			return
	main.camera.set_view(Vector3(3,0,8), -24, 25, 10)
	for row in [["Timber", 9], ["Wood trestle", 11], ["Concrete", 7], ["Pier viaduct", 4], ["Steel rail", 12], ["Stone arch", 10]]:
		_place(&"road_bridge", Vector2(-16,8), Vector2(18,8), row[0], row[1])
		if root.get_node("RoadService").get_segments().size() != 1:
			quit(1)
			return
		tools.deactivate()
		for i in 5:
			await RenderingServer.frame_post_draw
		var shot: Image = main.world_viewport.get_texture().get_image()
		if shot.save_png("res://shots/bridge_%s.png" % str(row[0]).to_snake_case()) != OK or not history.undo():
			quit(1)
			return
	quit(0)


func _paint(mode: String, radius: float, points: Array) -> void:
	tools.set_option(&"mode", mode)
	tools.set_option(&"radius", radius)
	var tool: Node = tools.get_active_tool()
	tool.begin_stroke(points[0])
	for p: Vector2 in points:
		tool.handle_pointer(InputEventMouseMotion.new(), _hit(p))
	if not tool.commit():
		push_error("Failed to paint " + mode)


func _hit(p: Vector2) -> Dictionary:
	var y: float = root.get_node("TerrainService").get_height_at(p.x, p.y)
	return {"hit": true, "position": Vector3(p.x, y, p.y)}


func _place(action: StringName, a: Vector2, b := Vector2.INF, style := "", profile := -1) -> void:
	bus.action_requested.emit(action, null)
	var tool: Node = tools.get_active_tool()
	if not style.is_empty():
		tools.set_option(&"bridge_style", style)
	if profile >= 0:
		tools.set_option(&"bridge_profile", profile)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	tool.handle_pointer(press, _hit(a))
	if b != Vector2.INF:
		tool.handle_pointer(InputEventMouseMotion.new(), _hit(b))
		press.pressed = false
		tool.handle_pointer(press, _hit(b))
