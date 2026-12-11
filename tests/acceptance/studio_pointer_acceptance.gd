extends Node
## Windowed BC2.1 pointer acceptance: real mouse input through the Studio view.
##
## The headless suite drives StudioSession and StudioStructureTool directly, so it
## never touches the path a player uses: window event -> View.gui_input ->
## StudioViewInput -> story-plane hit -> pick -> tool gesture. This driver injects
## InputEventMouseMotion / InputEventMouseButton with Input.parse_input_event()
## and only then reads the draft, so a broken input path cannot pass.
##
## One command, NOT headless:
##   bash tests/acceptance/studio_pointer_acceptance.sh
##
## Plan points are converted to window pixels through the live camera, so the
## drags land on the story plane at exact metres. The run writes
## shots/bc21/pointer_studio.png and exits non-zero on any failed check.

const MAIN_SCENE := "res://scenes/Main.tscn"
const SHOT := "res://shots/bc21/pointer_studio.png"
const PLANE_Y := 0.0
const TOOL_BLOCK := &"block"
const TOOL_WALL := &"wall"
const TOOL_FENCE := &"fence"
const TOOL_HALF_WALL := &"half_wall"

var _checks := 0
var _failures: Array[String] = []
var _main: Main = null
var _studio: BuildingStudio = null
var _session: BuildingStudio.StudioSession = null
var _view_input: StudioViewInput = null
var _camera: StudioCamera = null
var _host: Control = null


func _ready() -> void:
	_run()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("pointer acceptance: needs a window")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute("res://shots/bc21")
	# Let _ready() return before the Main scene joins the tree.
	await _frames(1)
	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		_finish("the Main scene loads", false)
		return
	_main = packed.instantiate() as Main
	get_tree().root.add_child(_main)
	get_tree().current_scene = _main
	await _frames(2)

	var lane: BuildingRoot = null
	for node in get_tree().root.find_children("*", "BuildingRoot", true, false):
		var candidate := node as BuildingRoot
		if candidate != null and candidate.registry != null:
			lane = candidate
			break
	_check(lane != null, "the building lane is live")
	if lane == null:
		_finish("the lane exists", false)
		return

	_studio = lane.open_studio(null) as BuildingStudio
	_check(_studio != null and _studio.is_open(), "a blank Studio opens")
	if _studio == null:
		_finish("the Studio exists", false)
		return
	_session = _studio.get_session()
	_view_input = _studio.get_node_or_null("StudioViewInput") as StudioViewInput
	_camera = _studio.studio_camera
	_host = _studio.view
	_check(_session != null and _view_input != null and _camera != null, "session, router and camera are mounted")
	_check(_view_input != null and _view_input.is_active() and _view_input.is_bound(), "the view router is bound and active")
	if _session == null or _view_input == null or _camera == null:
		_finish("the router is usable", false)
		return
	var story_id := _session.active_story_id()

	# --- two blocks, drawn with the mouse -----------------------------------
	await _drag(Vector2(0, 0), Vector2(6, 4))
	# Start the second block at its free corner: a press on block 1's corner is
	# a resize handle (its pick radius is a few pixels, so wider in metres in a
	# smaller window). Ending on the shared corner gives the same rectangle.
	await _drag(Vector2(12, 4), Vector2(6, 0))
	var blocks: Array[Dictionary] = _session.draft.get_blocks(story_id)
	_check(blocks.size() == 2, "two mouse drags author two blocks")
	if blocks.size() != 2:
		_finish("two blocks exist", false)
		return
	_check(_rect_of(blocks[0]) == Rect2(0, 0, 6, 4), "block 1 is the dragged rectangle")
	_check(_rect_of(blocks[1]) == Rect2(6, 0, 6, 4), "block 2 is the dragged rectangle")
	var compiled: Dictionary = ExteriorAssembly.assemble(_session.value())
	var compiled_stories: Array = compiled.get("stories", [])
	_check(not compiled_stories.is_empty()
		and bool((compiled_stories[0] as Dictionary).get("is_closed", false)),
		"the two mouse-drawn blocks close the story")
	_check(_studio.get_cost_text() == EconomyManager.format_cents(_studio.get_blueprint().calculate_base_cost()),
		"the cost counter follows the mouse-drawn shell")

	# --- a standalone wall ---------------------------------------------------
	await _select_tool(TOOL_WALL)
	_check(_session.get_tool_id() == TOOL_WALL, "the wall tool is selected")
	await _drag(Vector2(-6, 0), Vector2(-6, 6))
	var components: Array[Dictionary] = _session.draft.get_components(story_id)
	_check(components.size() == 1 and _kind_of(components[0]) == TOOL_WALL, "a wall tool drag authors one wall")
	if components.is_empty():
		_finish("the wall exists", false)
		return
	# The 90-degree lock rotates by cos(pi/2), so compare to the plan point, not bitwise.
	var wall_a := _point_of(components[0], "a")
	var wall_b := _point_of(components[0], "b")
	_check(wall_a.distance_to(Vector2(-6, 0)) < 0.001 and wall_b.distance_to(Vector2(-6, 6)) < 0.001,
		"the wall runs where the mouse ran (%s -> %s)" % [wall_a, wall_b])

	# --- move block 1 by its centre -----------------------------------------
	await _select_tool(TOOL_BLOCK)
	await _drag(Vector2(3, 2), Vector2(3, 3))
	blocks = _session.draft.get_blocks(story_id)
	_check(_rect_of(blocks[0]) == Rect2(0, 1, 6, 4), "dragging the centre moves block 1 by the drag delta")
	_check(_rect_of(blocks[1]) == Rect2(6, 0, 6, 4), "the move leaves block 2 alone")

	# --- resize block 1 by its east edge ------------------------------------
	var moved := _rect_of(_session.draft.get_blocks(story_id)[0])
	var east := Vector2(moved.end.x, moved.get_center().y)
	await _drag(east, Vector2(8, east.y))
	blocks = _session.draft.get_blocks(story_id)
	_check(_rect_of(blocks[0]) == Rect2(0, 1, 8, 4), "dragging the east edge resizes block 1 to x = 8")
	_check(_rect_of(blocks[1]) == Rect2(6, 0, 6, 4), "the resize leaves block 2 alone")

	# --- a fence and a half wall ---------------------------------------------
	await _select_tool(TOOL_FENCE)
	await _drag(Vector2(0, 7), Vector2(10, 7))
	await _select_tool(TOOL_HALF_WALL)
	await _drag(Vector2(0, -2), Vector2(8, -2))
	components = _session.draft.get_components(story_id)
	_check(components.size() == 3, "the fence and the half wall join the wall as three runs")
	var kinds: Array[StringName] = []
	for row in components:
		kinds.append(_kind_of(row))
	_check(kinds.has(TOOL_WALL) and kinds.has(TOOL_FENCE) and kinds.has(TOOL_HALF_WALL),
		"the three run kinds are kept")
	_check(_session.estimated_cents > 0, "the mouse-built draft has a price")

	# --- the screenshot ------------------------------------------------------
	# Pull the camera onto the authored plan so the shot reads; framing is a view
	# call, the geometry above came from the mouse only.
	_view_input.frame_rect(Rect2(-6.5, -2.5, 19.0, 10.5))
	await _frames(2)
	await RenderingServer.frame_post_draw
	var image := get_tree().root.get_texture().get_image()
	var saved := image != null and image.save_png(SHOT) == OK
	_check(saved, "the screenshot is written")
	if saved:
		print("pointer acceptance: screenshot at ", SHOT, " ", image.get_size())

	_finish("the pointer run finished", true)


# --- real mouse input --------------------------------------------------------


## Press, drag and release with real window events at two plan points.
func _drag(from_plan: Vector2, to_plan: Vector2) -> void:
	var from_px := _screen_at(from_plan)
	var to_px := _screen_at(to_plan)
	await _motion(Vector2.ZERO, from_px, 0)
	await _button(from_px, true, MOUSE_BUTTON_MASK_LEFT)
	_check(_view_input.get_capture() == StudioViewInput.Capture.TOOL, "the press captured the tool")
	_check(_session.tool.is_dragging(), "the press opened a gesture")
	var middle := from_px.lerp(to_px, 0.5)
	await _motion(middle - from_px, middle, MOUSE_BUTTON_MASK_LEFT)
	await _motion(to_px - middle, to_px, MOUSE_BUTTON_MASK_LEFT)
	await _button(to_px, false, 0)
	_check(not _session.tool.is_dragging(), "the release closed the gesture")


func _motion(relative: Vector2, position: Vector2, mask: int) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	motion.relative = relative
	motion.button_mask = mask
	Input.parse_input_event(motion)
	await _frames(1)


func _button(position: Vector2, pressed: bool, mask: int) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = pressed
	click.position = position
	click.global_position = position
	click.button_mask = mask
	click.factor = 1.0
	Input.parse_input_event(click)
	await _frames(1)


## Plan metres -> window pixels, through the live camera and the stretch mapping.
## The host transform gives root-canvas units; the root's final transform then
## applies the canvas_items stretch, so injected events land on the same pixel
## at any window size (1600x900 native, 1280x720 at 0.8, ...).
func _screen_at(plan: Vector2) -> Vector2:
	var viewport_pos := _camera.unproject_position(Vector3(plan.x, PLANE_Y, plan.y))
	var host_pos := _view_input.viewport_to_host(viewport_pos)
	var canvas_pos := _host.get_global_transform_with_canvas() * host_pos
	return get_tree().root.get_final_transform() * canvas_pos


func _select_tool(tool_id: StringName) -> void:
	_session.request_editor_action(&"select_tool", {"tool_id": tool_id})
	await _frames(1)


# --- helpers -----------------------------------------------------------------


func _frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame


func _rect_of(block: Dictionary) -> Rect2:
	return block.get("rect", Rect2())


func _kind_of(component: Dictionary) -> StringName:
	return StringName(component.get("kind", &""))


func _point_of(component: Dictionary, key: String) -> Vector2:
	var value: Variant = component.get(key, Vector2.ZERO)
	return value if value is Vector2 else Vector2.ZERO


func _check(condition: bool, what: String) -> void:
	_checks += 1
	if condition:
		print("PASS %02d  %s" % [_checks, what])
		return
	print("FAIL %02d  %s" % [_checks, what])
	_failures.append(what)


func _finish(_what: String, healthy: bool) -> void:
	if is_instance_valid(_studio) and _studio.is_open():
		_studio.close()
	if is_instance_valid(_main):
		if get_tree().current_scene == _main:
			get_tree().current_scene = null
		_main.queue_free()
	_studio = null
	_main = null
	await get_tree().process_frame
	print("pointer acceptance: %d checks, %d failures" % [_checks, _failures.size()])
	if not _failures.is_empty() or not healthy:
		for failure in _failures:
			printerr("FAIL  ", failure)
		get_tree().quit(1)
		return
	print("pointer acceptance: OK")
	get_tree().quit(0)
