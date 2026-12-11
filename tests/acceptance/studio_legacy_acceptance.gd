extends Node
## Windowed BC2.1 legacy-geometry acceptance: the 72 m² L-shaped legacy shell
## through the real Studio.
##
## The run opens the fixture with BuildingRoot.open_studio(), checks that the
## rendered preview is the L with its window (not a bounding rectangle), resizes
## the left block's south edge with real mouse events, checks the notch and the
## untouched window survive, undoes and redoes, then saves and reopens.
##
## One command, NOT headless:
##   bash tests/acceptance/studio_legacy_acceptance.sh
##
## Writes shots/bc21/legacy_geometry.png and legacy_geometry_edited.png.

const MAIN_SCENE := "res://scenes/Main.tscn"
const SHOT_OPEN := "res://shots/bc21/legacy_geometry.png"
const SHOT_EDITED := "res://shots/bc21/legacy_geometry_edited.png"
const FIXTURE_ID := &"acceptance_legacy_l"
const FIXTURE_NAME := "Acceptance Legacy L"
const PLANE_Y := 0.0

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
		printerr("legacy acceptance: needs a window")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute("res://shots/bc21")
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

	# --- open the legacy L through the real entry ---------------------------
	BlueprintLibrary.delete_user(FIXTURE_ID)
	var source := _legacy_l_blueprint()
	_studio = lane.open_studio(source) as BuildingStudio
	_check(_studio != null and _studio.is_open(), "the Studio opens the legacy shell")
	if _studio == null:
		_finish("the Studio exists", false)
		return
	_session = _studio.get_session()
	_view_input = _studio.get_node_or_null("StudioViewInput") as StudioViewInput
	_camera = _studio.studio_camera
	_host = _studio.view
	_check(_session != null and _view_input != null and _camera != null, "session, router and camera are mounted")
	if _session == null or _view_input == null or _camera == null:
		_finish("the router is usable", false)
		return
	var story_id := _session.active_story_id()
	_check(_session.legacy_exact, "the rectilinear L is projected exactly")
	_check(_session.can_edit_geometry(), "the exact projection is editable")
	_check(_session.draft.get_blocks(story_id).size() == 2, "the L becomes two rectangles")
	var compiled := ExteriorShapeKernel.compile(ExteriorAssembly.story_sources(_session.draft.get_story(story_id)))
	_check(absf(float(compiled["area"]) - 72.0) < 0.001, "the draft outline is the 72 m² L")
	_check(_session.blueprint.floors[0].walls.size() == 6, "the projected shell keeps six walls")
	_check(_session.blueprint.opening_count("window") == 1, "the projected shell keeps the window")

	var expected := ExteriorAssembly.build_story_mesh(
		_session.story_values()[0], 0.0, _session.options(), _session.blueprint_floor(0)
	)
	var plain := ExteriorAssembly.build_story_mesh(_session.story_values()[0], 0.0, _session.options())
	var rendered := _studio_mesh()
	_check(rendered != null, "the Studio renders a story mesh")
	_check(rendered != null and _vertex_count(rendered) == _vertex_count(expected),
		"the rendered preview is the opening-aware mesh")
	_check(_vertex_count(expected) > _vertex_count(plain), "the preview cuts the window into the wall")

	# A view call only: the geometry below comes from the mouse.
	_camera.frame_rect(Rect2(-2.0, -2.0, 16.0, 14.0))
	_camera.set_orbit(_camera.target, deg_to_rad(90.0), deg_to_rad(35.0), _camera.orbit_distance)
	await _frames(2)
	await _capture(SHOT_OPEN)

	# --- select the left block, then resize its south edge ------------------
	await _click(Vector2(3.0, 6.0))
	_check(_session.selected_object_id() != &"", "the click selects the left block")
	await _drag(Vector2(3.0, 8.0), Vector2(3.0, 10.0))
	var left := _left_block()
	_check(not left.is_empty() and is_equal_approx((left["rect"] as Rect2).end.y, 10.0),
		"the south edge drag resizes the left block to y = 10")
	compiled = ExteriorShapeKernel.compile(ExteriorAssembly.story_sources(_session.draft.get_story(story_id)))
	_check(absf(float(compiled["area"]) - 84.0) < 0.001, "the edited outline is the 84 m² L")
	_check((compiled["exterior_loops"][0] as PackedVector2Array).size() == 6, "the notch survives the edit")
	_check(_session.blueprint.floors[0].walls.size() == 6, "the rebuilt shell keeps six walls")
	_check(_session.blueprint.opening_count("window") == 1, "the untouched window survives the edit")
	rendered = _studio_mesh()
	expected = ExteriorAssembly.build_story_mesh(
		_session.story_values()[0], 0.0, _session.options(), _session.blueprint_floor(0)
	)
	_check(rendered != null and _vertex_count(rendered) == _vertex_count(expected),
		"the rendered preview follows the edit")
	_check(_vertex_count(expected) > _vertex_count(plain), "the edited preview still cuts the window")
	await _frames(2)
	await _capture(SHOT_EDITED)

	# --- undo / redo ---------------------------------------------------------
	_check(_session.history.undo(), "the resize undoes")
	left = _left_block()
	_check(not left.is_empty() and is_equal_approx((left["rect"] as Rect2).end.y, 8.0),
		"undo restores the south edge")
	_check(_session.blueprint.opening_count("window") == 1, "undo keeps the window")
	_check(_session.blueprint.floors[0].walls.size() == 6, "undo keeps six walls")
	_check(_session.history.redo(), "the resize redoes")
	left = _left_block()
	_check(not left.is_empty() and is_equal_approx((left["rect"] as Rect2).end.y, 10.0),
		"redo restores the edit")
	_check(_session.blueprint.opening_count("window") == 1, "redo keeps the window")

	# --- save and reopen -----------------------------------------------------
	var save_button := _find_button(_studio, "Save to Library")
	if save_button != null:
		save_button.pressed.emit()
	else:
		_session.save_to_library()
	await _frames(1)
	_check(FileAccess.file_exists(BlueprintLibrary.USER_DIR.path_join(String(FIXTURE_ID) + ".tres")),
		"Save to Library writes the shell")
	var saved := BlueprintLibrary.load_blueprint(FIXTURE_ID)
	_check(saved != null, "the saved shell loads")
	if saved != null:
		_check(saved.get_floor_slab(0).size() == 6, "the saved slab keeps six corners")
		_check(absf(saved.footprint_area() - 84.0) < 0.001, "the saved footprint is the edited L")
		_check(saved.opening_count("window") == 1, "the saved shell keeps the window")

	_studio.close()
	var reopened := lane.open_studio(saved) as BuildingStudio
	_check(reopened != null and reopened.is_open(), "the saved shell reopens in the Studio")
	if reopened != null:
		var again := reopened.get_session()
		_check(again != null and again.draft.get_blocks(again.active_story_id()).size() == 2,
			"the reopened draft is the two-rectangle L")
		_check(again != null and again.blueprint.opening_count("window") == 1,
			"the reopened shell keeps the window")
		if again != null:
			var reopened_mesh := _studio_mesh()
			var reopened_expected := ExteriorAssembly.build_story_mesh(
				again.story_values()[0], 0.0, again.options(), again.blueprint_floor(0)
			)
			_check(reopened_mesh != null and _vertex_count(reopened_mesh) == _vertex_count(reopened_expected),
				"the reopened preview is the opening-aware mesh")

	_finish("the legacy run finished", true)


# --- fixture -----------------------------------------------------------------


## The 72 m² L: 12 x 8 m bounding box, one window on the inner run y = 4.
func _legacy_l_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = FIXTURE_ID
	blueprint.name = FIXTURE_NAME
	var floor := FloorData.new()
	floor.ceiling_height = 3.2
	var corners: Array[Vector2] = [
		Vector2(0, 0), Vector2(12, 0), Vector2(12, 4),
		Vector2(6, 4), Vector2(6, 8), Vector2(0, 8),
	]
	for index in corners.size():
		floor.add_wall(corners[index], corners[(index + 1) % corners.size()], &"brick", 0.2)
	(floor.walls[2] as WallSegment).openings.append({
		"kind": "window", "t": 0.5, "width": 1.2, "height": 1.2, "sill": 1.0,
	})
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


func _left_block() -> Dictionary:
	if _session == null:
		return {}
	for row in _session.draft.get_blocks(_session.active_story_id()):
		var rect: Rect2 = row["rect"]
		if is_equal_approx(rect.position.x, 0.0) and is_equal_approx(rect.size.x, 6.0):
			return row
	return {}


# --- real mouse input --------------------------------------------------------


func _click(plan: Vector2) -> void:
	var pixel := _screen_at(plan)
	await _motion(Vector2.ZERO, pixel, 0)
	await _button(pixel, true, MOUSE_BUTTON_MASK_LEFT)
	await _button(pixel, false, 0)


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


# --- helpers -----------------------------------------------------------------


func _studio_mesh() -> ArrayMesh:
	if _studio == null:
		return null
	var model := _studio.get_node_or_null("ViewportHost/StudioViewport/StudioWorld/ModelRoot")
	if model == null or model.get_child_count() == 0:
		return null
	var instance := model.get_child(0) as MeshInstance3D
	if instance == null:
		return null
	return instance.mesh as ArrayMesh


func _vertex_count(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	var total := 0
	for index in mesh.get_surface_count():
		total += mesh.surface_get_array_len(index)
	return total


func _frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame


func _capture(path: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_tree().root.get_texture().get_image()
	if image == null:
		printerr("screenshot: the viewport has no image for ", path)
		return
	if image.save_png(path) != OK:
		printerr("screenshot: could not write ", path)


func _find_button(parent: Node, text: String) -> Button:
	for node in parent.find_children("*", "Button", true, false):
		var button := node as Button
		if button != null and button.text == text:
			return button
	return null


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
	BlueprintLibrary.delete_user(FIXTURE_ID)
	if is_instance_valid(_main):
		if get_tree().current_scene == _main:
			get_tree().current_scene = null
		_main.queue_free()
	_studio = null
	_session = null
	_main = null
	await get_tree().process_frame
	print("legacy acceptance: %d checks, %d failures" % [_checks, _failures.size()])
	if not _failures.is_empty() or not healthy:
		for failure in _failures:
			printerr("FAIL  ", failure)
		get_tree().quit(1)
		return
	print("legacy acceptance: screenshots in ", SHOT_OPEN, ", ", SHOT_EDITED)
	get_tree().quit(0)
