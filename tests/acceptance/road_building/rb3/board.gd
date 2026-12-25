extends Node
## RB3 windowed exercise: paused angled shoreline map, drag a bend, append an S,
## snap an end to an existing street, grid a side road, move a bend, undo and reload.

const OUTPUT := "res://agent-runs/road-building/wave-3/RB3.1.evidence/"
const P0 := Vector2(-52.0, 20.0)
const P1 := Vector2(-22.0, 12.0)
const P2 := Vector2(10.0, 24.0)
const P3 := Vector2(34.0, 34.0)
const P4 := Vector2(52.0, 14.0)
const EXIST_A := Vector2(-72.0, -18.0)
const EXIST_B := Vector2(64.0, -18.0)
const SNAP_NEAR := Vector2(63.4, -17.2)
const SIDE_RAW := Vector2(10.4, 6.4)

var main: Main
var camera: RTSCamera3D
var roads: RoadRoot
var controller: InteractionController
var problems := PackedStringArray()
var charges := 0


func _ready() -> void:
	get_window().size = Vector2i(1440, 900)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	main = preload("res://scenes/Main.tscn").instantiate() as Main
	add_child(main)
	await get_tree().process_frame
	GameState.set_mode(GameState.Mode.BUILD)
	if not GameClock.is_paused():
		GameClock.toggle_pause()
	camera = main.camera
	camera.edge_pan_enabled = false
	roads = RoadService.get_network().get_parent() as RoadRoot
	controller = main.find_child("InteractionController", true, false) as InteractionController
	if controller == null:
		for child in main.find_children("*", "InteractionController", true, false):
			controller = child as InteractionController
			break
	_verify(controller != null, "production interaction controller found")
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
	# Paused angled view over the shoreline.
	camera.set_view(Vector3(0, TerrainService.get_height_at(0, 14), 14), 28.0, 42.0, 120.0)
	await get_tree().process_frame
	var angled := camera.transform
	await _shot("01-angled-shore")
	# An existing street south of the shore, built before the plan starts.
	var network := RoadService.get_network()
	var profile := roads.library.get_profile(&"street")
	var street_plan := network.plan_placement(
		&"", _ground(EXIST_A), _ground(EXIST_B), profile, false, 0.0
	)
	_verify(bool(street_plan.get("ok", false)), "existing street plans")
	if bool(street_plan.get("ok", false)):
		_verify(CommandStack.commit(RoadCommand.new(network, street_plan)), "existing street built")
	CommandStack.clear()
	_verify(network.get_segment_count() == 1, "one existing street baseline")
	var baseline := network.capture_state()
	var money := EconomyManager.get_balance_cents()
	var terrain := canvas.get_height_bytes()
	EventBus.funds_changed.connect(_charge)

	var tool := roads.road_tool
	ToolService.activate_tool(tool)
	tool.use_profile(profile)
	await get_tree().process_frame
	_verify(camera.projection == Camera3D.PROJECTION_ORTHOGONAL and -camera.basis.z.dot(Vector3.DOWN) > 0.999, "map view is top down")
	_verify(not OverlayService.is_active(&"traffic"), "overlay suspended in the plan")
	await _shot("02-first-run-map")

	# 1. Follow the shoreline without a grid: drag the bend grip of a straight preview.
	ToolService.set_option(&"snap", false)
	ToolService.set_option(&"magnets", true)
	ToolService.set_option(&"guides", true)
	tool.set_option(&"mode", 0)
	_verify(not bool(ToolService.road_plan_snapshot().get("grid", true)), "grid is off for the shoreline")
	_click(tool, P0)
	_move(tool, P2)
	var grip := tool.get_bend_grip()
	_verify(not grip.is_empty(), "straight coastline preview shows a bend grip")
	if not grip.is_empty():
		var grip_pos: Vector3 = grip["position"]
		_press_raw(tool, grip_pos)
		_move(tool, P1)
		_release_raw(tool, _ground(P1))
	await get_tree().process_frame
	var shore_snap := ToolService.road_plan_snapshot()
	_verify(bool(shore_snap.get("dirty", false)), "shoreline bend is staged")
	_verify(bool(shore_snap.get("curve", false)), "shoreline bend is an authored curve")
	await _shot("03-shoreline-bend")

	# 2. Append an S: a second authored curve through a point above its chord.
	tool.set_option(&"mode", 6) # Through
	_click(tool, P2)
	_click(tool, P3)
	_move(tool, P4)
	_click(tool, P4)
	await get_tree().process_frame
	var staged_graph: RoadNetwork = tool._session.graph
	var authored_ids: Array[StringName] = []
	for segment in staged_graph.get_segments():
		if segment.is_authored_curve():
			authored_ids.append(segment.id)
	_verify(authored_ids.size() >= 2, "appended S is a second authored curve")

	# 3. Snap the next end to the existing street's node.
	tool.set_option(&"mode", 0)
	_click(tool, P4)
	_move(tool, SNAP_NEAR)
	var preview_snap := ToolService.road_plan_snapshot()
	_verify(StringName(preview_snap.get("snap_source", &"")) == &"node", "next end snaps to the existing street node")
	_click(tool, SNAP_NEAR)
	await get_tree().process_frame
	var existing_node: RoadNode = staged_graph.find_node_within(EXIST_B, 2.0)
	_verify(existing_node != null, "existing street node is present")
	var joined := false
	if existing_node != null:
		var host_id: StringName = existing_node.segment_ids[0] if not existing_node.segment_ids.is_empty() else &""
		for segment in staged_graph.get_segments():
			if segment.id == host_id:
				continue
			if segment.start_node_id == existing_node.id or segment.end_node_id == existing_node.id:
				joined = true
	_verify(joined, "the snapped span joins the existing street node")

	# 4. Toggle the grid for a side road from the shoreline junction.
	ToolService.set_option(&"snap", true)
	_verify(bool(ToolService.road_plan_snapshot().get("grid", false)), "grid is on for the side road")
	_click(tool, P2 + Vector2(0.4, -0.4))
	_move(tool, SIDE_RAW)
	_click(tool, SIDE_RAW)
	await get_tree().process_frame
	var grid_end: RoadNode = staged_graph.find_node_within(Vector2(roundf(SIDE_RAW.x), roundf(SIDE_RAW.y)), 0.4)
	_verify(grid_end != null, "side road end is snapped to the grid")
	var side_end := ToolService.road_plan_snapshot()
	_verify(StringName(side_end.get("snap_source", &"")) == &"grid", "grid source wins the side road end")
	await _shot("04-side-road-grid")

	# 5. Move the original shoreline bend, undo it, redo it.
	ToolService.set_option(&"snap", false)
	var shore: RoadSegment = null
	for segment in staged_graph.get_segments():
		if segment.is_authored_curve() and segment.curve_knots.size() >= 3:
			if Vector2(segment.curve_knots[0].x, segment.curve_knots[0].z).distance_to(P0) < 2.0:
				shore = segment
				break
	_verify(shore != null, "original shoreline curve found")
	if shore != null:
		var before_knots := shore.curve_knots.duplicate()
		var edges := RoadCurve.anchors(shore)
		var middle: Dictionary = {}
		for anchor in edges:
			if bool(anchor.get("editable", false)):
				middle = anchor
				break
		_verify(not middle.is_empty(), "original bend anchor is editable")
		if not middle.is_empty():
			var target: Vector3 = (middle["position"] as Vector3) + Vector3(0, 0, 5.0)
			var picked := tool.pick_anchor({"hit": true, "position": middle["position"], "normal": Vector3.UP}, 3.0)
			_verify(tool.begin_anchor_drag(picked), "bend drag begins")
			_verify(tool.drag_anchor(target), "bend drag moves the anchor")
			_verify(tool.finish_anchor_drag(), "bend move stages one step")
			var moved_knots: PackedVector3Array = tool._session.graph.get_segment(shore.id).curve_knots
			_verify(moved_knots != before_knots, "staged shoreline knot moved")
			_verify(ToolService.road_plan_intent(&"undo"), "undo the bend move")
			var undone_knots: PackedVector3Array = tool._session.graph.get_segment(shore.id).curve_knots
			_verify(undone_knots == before_knots, "undo restores the original bend")
			_verify(ToolService.road_plan_intent(&"redo"), "redo the bend move")
			var redone_knots: PackedVector3Array = tool._session.graph.get_segment(shore.id).curve_knots
			_verify(redone_knots == moved_knots, "redo moves the same bend")
			await _shot("05-bend-moved")

	# Silhouettes at two zoom levels.
	var start_size := camera.get_plan_size()
	camera.plan_zoom_at(0.65, Vector2(720, 450))
	await get_tree().process_frame
	var close_size := camera.get_plan_size()
	_verify(close_size < start_size, "close zoom tightens the map")
	var close_bytes := await _shot("06-silhouette-close")
	camera.plan_zoom_at(1.7, Vector2(720, 450))
	await get_tree().process_frame
	var far_size := camera.get_plan_size()
	_verify(far_size > close_size, "far zoom widens the map")
	var far_bytes := await _shot("07-silhouette-far")
	_verify(close_bytes != far_bytes and close_bytes > 0 and far_bytes > 0, "two zoom silhouettes differ")
	# Back to the default scale before applying.
	camera.plan_zoom_at(start_size / far_size, Vector2(720, 450))
	await get_tree().process_frame

	# Previews stay free of live writes until Apply.
	_verify(network.capture_state() == baseline, "plan preview leaves the live graph untouched")
	_verify(canvas.get_height_bytes() == terrain, "plan preview leaves the terrain untouched")
	_verify(charges == 0, "plan preview charges nothing")

	# 6. Apply as one transaction, save, undo to baseline, reload.
	var total := int(ToolService.road_plan_snapshot().get("cost_cents", 0))
	_verify(total > 0, "the plan is quoted")
	_verify(ToolService.road_plan_intent(&"apply"), "apply publishes the plan")
	await get_tree().process_frame
	_verify(EconomyManager.get_balance_cents() == money - total and charges == 1, "one charge")
	_verify(OverlayService.is_active(&"traffic"), "traffic overlay restored after Apply")
	_verify(GameClock.is_paused(), "paused clock restored after Apply")
	OverlayService.set_overlay(&"traffic", false)
	_verify(network.get_segment_count() >= 5, "all planned roads are built")
	var applied_state := network.capture_state()
	var applied_authored := 0
	for segment in network.get_segments():
		if segment.is_authored_curve():
			applied_authored += 1
	_verify(applied_authored >= 2, "authored curves survive the commit")
	_verify(CommandStack.get_undo_count() == 1, "one district undo entry")
	var game := SaveGame.new()
	game.sections = {&"roads": RoadService.save_state()}
	var save_path := "user://rb3_board_%d.res" % OS.get_process_id()
	_verify(ResourceSaver.save(game, save_path) == OK, "applied district saves")
	await _shot("08-applied")
	_verify(CommandStack.undo(), "undo the applied plan")
	_verify(network.capture_state() == baseline, "undo restores the existing street baseline")
	_verify(EconomyManager.get_balance_cents() == money, "undo refunds the plan")
	_verify(CommandStack.redo(), "redo the applied plan")
	_verify(network.capture_state() == applied_state, "redo restores the exact plan")
	var loaded := ResourceLoader.load(save_path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	_verify(loaded != null, "save reloads")
	if loaded != null:
		_verify(RoadService.load_state(loaded.get_section(&"roads")) == OK, "road section reloads")
		_verify(network.capture_state() == applied_state, "reload matches the applied district")
		var reloaded_authored := 0
		for segment in network.get_segments():
			if segment.is_authored_curve():
				reloaded_authored += 1
		_verify(reloaded_authored == applied_authored, "authored curves survive reload")
	await _shot("09-reloaded")

	# Camera, overlay and clock return to the paused angled view.
	_verify(camera.projection == Camera3D.PROJECTION_PERSPECTIVE, "camera returns to perspective")
	_verify(camera.transform.is_equal_approx(angled), "angled camera view restored")
	_verify(GameClock.is_paused(), "paused clock restored at exit")
	EventBus.funds_changed.disconnect(_charge)
	OverlayService.set_overlay(&"traffic", false)
	print("RB3 window failures ", problems)
	get_tree().quit(0 if problems.is_empty() else 1)


func _ground(xz: Vector2) -> Vector3:
	return Vector3(xz.x, TerrainService.get_height_at(xz.x, xz.y), xz.y)


func _hit(xz: Vector2) -> Dictionary:
	return {"hit": true, "position": _ground(xz), "normal": Vector3.UP}


func _raw_hit(position: Vector3) -> Dictionary:
	return {"hit": true, "position": position, "normal": Vector3.UP}


func _button(pressed: bool) -> InputEventMouseButton:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = pressed
	return button


func _click(tool: RoadTool, xz: Vector2) -> void:
	tool.handle_pointer(_button(true), _hit(xz))
	tool.handle_pointer(_button(false), _hit(xz))


func _move(tool: RoadTool, xz: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(1, 1)
	tool.handle_pointer(motion, _hit(xz))


func _press_raw(tool: RoadTool, position: Vector3) -> void:
	tool.handle_pointer(_button(true), _raw_hit(position))


func _release_raw(tool: RoadTool, position: Vector3) -> void:
	tool.handle_pointer(_button(false), _raw_hit(position))


func _charge(_balance: int, _delta: int) -> void:
	charges += 1


func _verify(ok: bool, label: String) -> void:
	if not ok:
		problems.append(label)


func _shot(label: String) -> int:
	for frame in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := OUTPUT + label + ".png"
	var saved := image.save_png(path) == OK
	_verify(saved, "save " + label)
	if not saved:
		return 0
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return 0
	var bytes := file.get_length()
	file.close()
	return bytes
