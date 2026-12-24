extends Node
## Windowed exercise in Main's real world viewport with all production lane roots.
const OUTPUT := "res://agent-runs/road-building/wave-2/RB2.1.evidence/"
var main: Main
var camera: RTSCamera3D
var roads: RoadRoot
var problems := PackedStringArray()
var charges := 0


func _ready() -> void:
	get_window().size = Vector2i(1440, 900)
	main = preload("res://scenes/Main.tscn").instantiate() as Main
	add_child(main)
	await get_tree().process_frame
	GameState.set_mode(GameState.Mode.BUILD)
	GameClock.set_speed(0)
	camera = main.camera
	camera.edge_pan_enabled = false
	camera.set_view(Vector3.ZERO, 25, 51, 115)
	roads = RoadService.get_network().get_parent() as RoadRoot
	var canvas := TerrainService.get_canvas()
	var size := canvas.get_resolution()
	var heights := PackedFloat32Array()
	for z in size:
		for x in size:
			var p := canvas.pixel_to_world(x, z)
			var coast := 46.0 + 7.0 * sin(p.x * 0.05)
			var bank := clampf((coast - p.y) * 0.5, -4.0, 4.0)
			heights.append(bank + maxf(0.0, -p.y - 31.0) * (0.32 + 0.15 * cos(p.x * 0.04)))
	canvas.set_height_region(Rect2i(0, 0, size, size), heights)
	canvas.flush_all()
	OverlayService.set_overlay(&"traffic", true)
	_verify(OverlayService.is_active(&"traffic"), "existing traffic overlay")
	EconomyManager.reset(100000000)
	CommandStack.clear()
	await _shot("before")
	var view := camera.transform
	var graph := roads.network.capture_state()
	var money := EconomyManager.get_balance_cents()
	var terrain := canvas.get_height_bytes()
	EventBus.funds_changed.connect(_charge)
	for publish in [false, true]:
		var tool := roads.road_tool
		ToolService.activate_tool(tool)
		tool.use_profile(roads.library.get_profile(&"street"))
		await get_tree().process_frame
		_verify(camera.projection == Camera3D.PROJECTION_ORTHOGONAL and -camera.basis.z.dot(Vector3.DOWN) > 0.999, "top down")
		_verify(not OverlayService.is_active(&"traffic"), "overlay suspended")
		_drag(tool, -12.0)
		var first := _quote()
		_drag(tool, 16.0)
		var total := _quote()
		_verify(total > first and first > 0, "two valid streets")
		if not publish:
			await _shot("plan")
			get_window().size = Vector2i(1280, 800)
			get_window().content_scale_factor = 1.15
			EventBus.funds_changed.disconnect(_charge)
			EconomyManager.set_balance_cents(1)
			_verify(not ToolService.road_plan_intent(&"apply"), "insufficient funds")
			await _shot("rejected")
			EconomyManager.set_balance_cents(money)
			EventBus.funds_changed.connect(_charge)
			get_window().content_scale_factor = 1.0
			get_window().size = Vector2i(1440, 900)
			ToolService.road_plan_intent(&"grade")
			await _shot("grade")
		ToolService.road_plan_intent(&"inspect")
		await get_tree().process_frame
		_verify(camera.projection == Camera3D.PROJECTION_PERSPECTIVE and _quote() == total, "inspect")
		if not publish:
			await _shot("inspect")
		_verify(CommandStack.undo() and _quote() == first, "undo last stroke")
		_verify(CommandStack.redo() and _quote() == total, "redo last stroke")
		ToolService.road_plan_intent(&"inspect")
		_verify(roads.network.capture_state() == graph and charges == 0, "no live preview changes")
		if not publish:
			ToolService.deactivate()
			await _shot("exit")
		_verify(ToolService.road_plan_intent(&"apply" if publish else &"discard"), "exit")
		await get_tree().process_frame
		_verify(camera.transform.is_equal_approx(view) and camera.projection == Camera3D.PROJECTION_PERSPECTIVE, "restore camera")
		_verify(OverlayService.is_active(&"traffic") and GameClock.is_paused(), "restore overlay and time")
		if publish:
			_verify(EconomyManager.get_balance_cents() == money - total and charges == 1, "one charge")
			_verify(roads.network.get_segment_count() == 2, "published")
			await _shot("applied")
			_verify(CommandStack.get_undo_count() == 1 and CommandStack.undo(), "one district undo")
			await _shot("undo")
		_verify(roads.network.capture_state() == graph and canvas.get_height_bytes() == terrain, "graph and terrain restored")
		_verify(EconomyManager.get_balance_cents() == money, "balance restored")
	OverlayService.set_overlay(&"traffic", false)
	print("RB2 window failures ", problems)
	get_tree().quit(0 if problems.is_empty() else 1)


func _quote() -> int:
	var state := ToolService.road_plan_snapshot()
	print("Quote ", state.get("cost_cents"), " ", state.get("reason"))
	return int(state.get("cost_cents", 0))


func _charge(_balance: int, _delta: int) -> void:
	charges += 1


func _verify(ok: bool, label: String) -> void:
	if not ok:
		problems.append(label)


func _shot(label: String) -> void:
	for frame in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	_verify(image.save_png(OUTPUT + label + ".png") == OK, "save " + label)


func _drag(tool: RoadTool, z: float, interrupt := false) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	var a := {"hit": true, "position": Vector3(-48, 4, z), "normal": Vector3.UP}
	var b := {"hit": true, "position": Vector3(48, 4, z), "normal": Vector3.UP}
	tool.handle_pointer(button, a)
	tool.handle_pointer(InputEventMouseMotion.new(), b)
	if interrupt:
		ToolService.cancel()
	button.pressed = false
	tool.handle_pointer(button, b)
