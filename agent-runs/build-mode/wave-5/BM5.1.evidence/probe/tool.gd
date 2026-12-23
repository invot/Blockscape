extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## The path tool in the running game, by mouse and keyboard events through the window:
## draw, cross, edit, widen, replace, erase, undo, redo, Esc.

var network: RoadNetwork
var tool: PathTool
var middle := Vector2.ZERO


func at(x: float, z: float) -> Vector2:
	var p := middle + Vector2(x, z)
	return to_screen(Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y))


func drag(points: Array, steps := 8) -> void:
	move_to(points[0])
	await frames(2)
	button(points[0], MOUSE_BUTTON_LEFT, true)
	await frames(2)
	for i in range(1, points.size()):
		for k in steps:
			move_to((points[i - 1] as Vector2).lerp(points[i], (k + 1.0) / steps), MOUSE_BUTTON_MASK_LEFT)
			await frames(1)
	await frames(2)


func drop(point: Vector2) -> void:
	button(point, MOUSE_BUTTON_LEFT, false)
	await frames(4)


func act(id: StringName) -> void:
	EventBus.action_requested.emit(id, null)
	await frames(3)


func paths() -> int:
	return network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_path()).size()


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(100000000)
	network = RoadService.get_network()
	var root: RoadRoot = main.find_children("*", "RoadRoot", true, false)[0]
	tool = root.path_tool
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	await frames(30)
	var host: Control = main.get_node("%ViewportHost")
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	var hit := TerrainService.raycast_ground(camera.project_ray_origin((main.get_node("%WorldViewport") as SubViewport).size * 0.5),
		camera.project_ray_normal((main.get_node("%WorldViewport") as SubViewport).size * 0.5))
	middle = Vector2(hit["position"].x, hit["position"].z)
	print("INFO middle ", middle, " camera ", camera.global_position, " host ", host.size)
	# Move away from the avenue if it runs here.
	var near := network.nearest_segment(middle, 60.0)
	print("INFO nearest street ", near.get("distance", -1))

	await act(&"path_pick:brick")
	check(ToolService.get_active_tool() == tool, "the action arms the path tool")
	var cents := EconomyManager.get_balance_cents()
	var had := paths()
	await drag([at(-18, 14), at(-6, 10), at(6, 18), at(18, 12)])
	await shot("tool_1_drag")
	var quote: Dictionary = tool.get_cost_preview()
	check(quote["valid"], "valid before release: %s" % quote["reason"])
	await drop(at(18, 12))
	check(paths() == had + 1, "one path after the release")
	check(EconomyManager.get_balance_cents() - cents == int(quote["total_cents"]), "charged what was shown: %d" % quote["total_cents"])

	await act(&"path_pick:concrete")
	ToolService.set_option(&"shape", 1)
	for p: Vector2 in [at(0, 26), at(0, 6)]:
		await click(p)
	await key(KEY_ENTER)
	check(paths() == had + 4, "clicked line crosses the first path, both cut in two: %d pieces" % (paths() - had))
	await frames(60)
	await shot("tool_2_crossing")

	await act(&"path_edit")
	await click(at(-12, 11.6))
	var status := tool.get_status()
	check(int(status["points"]) >= 2, "a click shows the points: %d" % status["points"])
	await shot("tool_3_points")
	var piece := tool._piece
	var count := int(status["points"])
	var grip := tool._grips[0]
	middle = Vector2.ZERO
	await drag([at(grip.x, grip.y), at(grip.x - 2, grip.y - 4)])
	await shot("tool_4_move")
	await drop(at(grip.x - 2, grip.y - 4))
	check(network.get_segment(piece) != null and tool._grips[0].distance_to(grip + Vector2(-2, -4)) < 0.8, "the point moved")
	ToolService.set_option(&"width", 3.0)
	await get_tree().create_timer(0.6).timeout
	check(absf(PathShape.widths_of(network.get_segment(piece))[0] - 3.0) < 0.01, "wider at that point")
	await click(at(grip.x - 2, grip.y - 4))
	await key(KEY_DELETE)
	check(int(tool.get_status()["points"]) == maxi(count - 1, 2), "Delete removes the selected point: %d" % tool.get_status()["points"])
	await frames(60)
	await shot("tool_5_wide")

	await act(&"path_replace")
	ToolService.set_option(&"surface", &"flagstone")
	var place := network.get_segment(piece).sample_point(network.get_segment(piece).get_length() * 0.5)
	await click(at(place.x, place.z))
	check(network.get_segment(piece).profile.surface == &"flagstone", "replaced")
	await act(&"path_erase")
	await click(at(place.x, place.z))
	check(network.get_segment(piece) == null, "erased")
	await frames(40)
	await shot("tool_6_erased")
	var steps := 0
	while paths() > had and CommandStack.undo():
		steps += 1
		await frames(2)
	print("INFO undo steps ", steps)
	check(paths() == had, "everything undone")
	check(EconomyManager.get_balance_cents() == cents, "all money back: %d" % (EconomyManager.get_balance_cents() - cents))
	while CommandStack.redo():
		await frames(2)
	check(network.get_segment(piece) == null and paths() == had + 3, "redone: %d" % (paths() - had))

	await act(&"path_pick:gravel")
	await drag([at(place.x, place.z + 8), at(place.x + 12, place.z + 8)])
	await key(KEY_ESCAPE)
	await drop(at(place.x + 12, place.z + 8))
	check(paths() == had + 3, "Esc drops the stroke")
	check(ToolService.get_active_tool() == tool, "and keeps the tool")
	await key(KEY_ESCAPE)
	check(ToolService.get_active_tool() == null, "Esc again puts it away")
	check(tool.preview.mesh.get_surface_count() == 0, "nothing stays on the ground")
