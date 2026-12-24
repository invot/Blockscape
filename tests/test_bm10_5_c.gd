extends TestCase
## BM10.5: light looks, photo views, bookmarks and build feedback leave no trace: not in the
## clock, the money or the save, and not in the light, the camera, the panels or the focus.

const SCENE := "res://scenes/Main.tscn"


class Host extends Node3D:
	var camera := Camera3D.new()
	var place := Vector3(1, 2, 3)
	var clean := false

	func _init() -> void:
		add_child(camera)

	func view_camera() -> Camera3D:
		return camera

	func view_state() -> Dictionary:
		return {"place": place}

	func show_view_state(state: Dictionary) -> void:
		place = state.get("place", place)

	func frame_view(_selection: bool) -> void:
		place = Vector3.ZERO

	func view_point_at(_screen: Vector2) -> Variant:
		return Vector3(0, 0, -20)

	func view_focus() -> Vector3:
		return Vector3(0, 0, -10)

	func set_view_clean(on: bool) -> void:
		clean = on


var stage: PresentationService = null
var _nodes: Array[Node] = []


func run_all() -> Dictionary:
	var ids := Ids.snapshot()
	var state := GameState.save_state()
	var clock := GameClock.save_state()
	var money := EconomyManager.save_state()
	stage = ServiceLocator.get_service(&"presentation") as PresentationService
	stage.bookmarks_path = session_dir("bm105") + "_views.cfg"
	var result: Dictionary = super()
	DirAccess.remove_absolute(stage.bookmarks_path)
	stage.bookmarks_path = PresentationService.BOOKMARKS_PATH
	stage.grab_picture = Callable()
	GameState.load_state(state)
	GameClock.load_state(clock)
	EconomyManager.load_state(money)
	SaveService.mark_clean()
	Ids.restore(ids)
	return result


func _add(node: Node) -> Node:
	get_tree_root().add_child(node)
	_nodes.append(node)
	return node


func _clear() -> void:
	for node in _nodes:
		if is_instance_valid(node):
			node.free()
	_nodes.clear()


func _light(main: Node) -> Array:
	var sun := main.get_node("%Sun") as DirectionalLight3D
	var air := (main.get_node("%WorldEnvironment") as WorldEnvironment).environment
	var sky := air.sky.sky_material as ShaderMaterial
	var out: Array = [sun.transform, sun.light_energy, sun.light_color, sun.shadow_enabled, air.ambient_light_color,
		air.ambient_light_energy, air.tonemap_exposure, air.fog_light_color, air.fog_density]
	for row: Dictionary in sky.shader.get_shader_uniform_list():
		out.append(sky.get_shader_parameter(row["name"]))
	var ring := main.get_node("%World").get_node(NodePath(WorldDressing.RING_NAME)) as MeshInstance3D
	out.append((ring.material_override as ShaderMaterial).get_shader_parameter("haze_color"))
	return out


func _camera(main: Main) -> Array:
	return [main.camera.get_focus(), main.camera.get_yaw_degrees(), main.camera.get_pitch_degrees(),
		main.camera.get_elevation(), main.camera.attributes, main.camera.fov]


func _state() -> Dictionary:
	return {"clock": GameClock.save_state(), "state": GameState.save_state(), "money": EconomyManager.save_state(),
		"undo": CommandStack.can_undo(), "accumulated": GameClock.get_total_hours()}


## Runs the coroutine to its end without rendered frames.
func _capture(folder: String, between := Callable()) -> Dictionary:
	var got: Array[Dictionary] = []
	var run := func() -> void: got.append(await stage.capture(folder))
	run.call()
	if between.is_valid():
		between.call()
	for i in PresentationService.SETTLE_FRAMES + 1:
		get_tree_root().get_tree().process_frame.emit()
	return got[0] if not got.is_empty() else {}


func test_a_look_leaves_the_district_as_it_was() -> void:
	var main := _add((load(SCENE) as PackedScene).instantiate()) as Main
	for speed: int in [0, 2]:
		GameClock.set_speed(speed)
		var light := _light(main)
		var before := _state()
		for round_index in 3:
			for id: StringName in PresentationService.LOOKS:
				check_true(stage.show_look(id), "%s is a look" % id)
				stage.advance(0.05)
				stage.advance(0.1)
		check_eq(stage.get_look(), &"night", "the last look counts")
		for i in 20:
			stage.advance(0.1)
		check_ne(hash_of(_light(main)), hash_of(light), "night looks different")
		check_almost(stage.get_night(), 1.0, 0.0001, "night is dark")
		stage.show_look(&"live")
		for i in 20:
			stage.advance(0.1)
		check_eq(_light(main), light, "live is the very same light, speed %d" % speed)
		check_almost(stage.get_night(), 0.0, 0.0001, "and day")
		check_eq(_state(), before, "clock, money and district state never moved, speed %d" % speed)
	check_false(stage.show_look(&"noon"), "an unknown look is refused")
	check_true(stage.is_live(), "and changes nothing")
	_clear()


func test_reduced_motion_changes_the_light_at_once() -> void:
	var air := ServiceLocator.get_service(&"environment") as EnvironmentService
	var path := air.settings_path
	var was := air.is_reduced_motion()
	air.settings_path = session_dir("bm105") + "_settings.cfg"
	air.set_reduced_motion(true)
	stage.show_look(&"night")
	check_almost(stage.get_night(), 1.0, 0.0001, "no fade")
	check_almost(stage.motion_seconds(0.2), 0.0, 0.0001, "no motion")
	stage.show_look(&"live")
	air.set_reduced_motion(false)
	check_almost(stage.motion_seconds(0.2), 0.2, 0.0001, "full motion")
	air.set_reduced_motion(was)
	DirAccess.remove_absolute(air.settings_path)
	air.settings_path = path


func test_a_view_puts_everything_back() -> void:
	var main := _add((load(SCENE) as PackedScene).instantiate()) as Main
	var panel := _add(Button.new()) as Button
	var closed := _add(Button.new()) as Button
	closed.visible = false
	panel.grab_focus()
	var light := _light(main)
	var camera := _camera(main)
	var before := _state()
	check_eq(stage.get_host(), main, "the district drives its own camera")
	for way: String in ["closed", "loaded", "host_left"]:
		var reasons: Array[StringName] = []
		var heard := func(reason: StringName) -> void: reasons.append(reason)
		stage.view_ended.connect(heard)
		check_true(stage.begin_view([main.hud, panel, closed, null]), "a view opens")
		check_false(stage.begin_view([]), "only one at a time")
		stage.show_look(&"golden")
		stage.advance(0.1)
		main.camera.set_view(Vector3(50, 0, 20), 30.0, 40.0, 60.0)
		stage.set_depth_of_field(0.7)
		check_true(main.camera.attributes is CameraAttributesPractical, "depth of field is on")
		stage.set_chrome_visible(false)
		check_false(panel.visible or main.hud.visible or main.boundary.visible, "panels and marks are hidden")
		var guest := Host.new()
		if way == "closed":
			stage.end_view()
			stage.end_view()
		elif way == "loaded":
			stage.district_replaced()
			main.show_view_state({"focus": camera[0], "yaw": camera[1], "pitch": camera[2], "elevation": camera[3]})
		else:
			_add(guest)
			stage.enter_host(guest)
			check_eq(stage.get_host(), guest, "another screen drives")
		check_eq(reasons, [StringName(way)], "ended once: %s" % way)
		check_true(panel.visible and main.hud.visible and main.boundary.visible, "shown again: %s" % way)
		check_false(closed.visible, "what was closed stays closed: %s" % way)
		check_true(panel.has_focus(), "the keyboard is back: %s" % way)
		check_eq(_light(main), light, "light: %s" % way)
		for i in camera.size():
			if camera[i] is float:
				check_almost(_camera(main)[i], camera[i], 0.001, "camera %d: %s" % [i, way])
			else:
				check_eq(_camera(main)[i], camera[i], "camera %d: %s" % [i, way])
		check_eq(_state(), before, "clock, money and state: %s" % way)
		stage.view_ended.disconnect(heard)
		if way == "host_left":
			stage.show_look(&"evening")
			stage.leave_host(guest)
			check_eq(stage.get_host(), main, "the district drives again")
			check_true(stage.is_live(), "with the light it had")
		else:
			guest.free()
	_clear()
	check_eq(stage.get_host(), null, "a scene that is gone drives nothing")


func test_a_scene_that_goes_away_leaves_no_look_behind() -> void:
	var main := _add((load(SCENE) as PackedScene).instantiate()) as Main
	stage.begin_view([])
	stage.show_look(&"night")
	stage.set_depth_of_field(1.0)
	main.free()
	check_true(stage.is_live(), "live")
	check_false(stage.is_viewing(), "no view")
	check_false(stage.is_processing(), "nothing left to do")
	_clear()


func test_capture() -> void:
	var host := _add(Host.new()) as Host
	stage.enter_host(host)
	var panel := _add(Button.new()) as Button
	var folder := session_dir("bm105_pictures")
	var seen: Array[bool] = []
	stage.grab_picture = func() -> Image:
		seen.append(panel.visible or not host.clean)
		return Image.create(8, 8, false, Image.FORMAT_RGB8)
	check_false(_capture(folder)["ok"], "no picture without a view")
	stage.begin_view([panel])
	var first := _capture(folder)
	var second := _capture(folder)
	check_true(first["ok"] and second["ok"], "two pictures: %s %s" % [first, second])
	check_ne(first["path"], second["path"], "neither overwrites the other")
	check_true(FileAccess.file_exists(first["path"]) and FileAccess.file_exists(second["path"]), "both exist")
	check_eq(seen, [false, false] as Array[bool], "nothing of the interface was on when they were taken")
	check_true(panel.visible and not host.clean, "and it is back")

	stage.grab_picture = func() -> Image: return null
	var failed := _capture(folder)
	check_false(failed["ok"], "a failed grab")
	check_false(str(failed["reason"]).is_empty(), "says why")
	check_true(panel.visible and not host.clean and stage.is_viewing(), "and the panel is back")

	stage.grab_picture = func() -> Image: return Image.create(8, 8, false, Image.FORMAT_RGB8)
	var blocked: String = first["path"]
	check_false(_capture(blocked)["ok"], "a folder that is a file")
	check_true(panel.visible, "the panel is back")

	stage.set_chrome_visible(false)
	check_true(_capture(folder)["ok"], "with the interface already hidden")
	check_false(panel.visible, "it stays hidden")
	stage.set_chrome_visible(true)

	var gone := _capture(folder, func() -> void: stage.end_view())
	check_false(gone.get("ok", true), "a view closed meanwhile gives no picture")
	check_true(panel.visible, "and leaves the panel shown")
	stage.leave_host(host)
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	_clear()


func test_depth_of_field_gives_back_the_lens() -> void:
	var host := _add(Host.new()) as Host
	var own := CameraAttributesPractical.new()
	host.camera.attributes = own
	stage.enter_host(host)
	stage.set_depth_of_field(0.5)
	check_eq(host.camera.attributes, own, "only within a view")
	stage.begin_view([])
	check_true(stage.focus_at(Vector2.ZERO), "focus on a point")
	check_ne(host.camera.attributes, own, "a lens of its own")
	stage.set_depth_of_field(0.0)
	check_eq(host.camera.attributes, own, "back when off")
	stage.set_depth_of_field(0.8)
	stage.leave_host(host)
	check_eq(host.camera.attributes, own, "back when the host leaves")
	_clear()


func test_bookmarks_belong_to_a_district() -> void:
	var host := _add(Host.new()) as Host
	stage.enter_host(host)
	var uid := GameState.district_uid
	var before := _state()
	check_true(stage.set_bookmark(2, "Porch"), "kept")
	check_false(stage.set_bookmark(0), "no such slot")
	host.place = Vector3.ZERO
	check_true(stage.go_to_bookmark(2), "found")
	check_eq(host.place, Vector3(1, 2, 3), "the same place")
	check_false(stage.go_to_bookmark(1), "an empty slot")
	check_eq(stage.get_bookmarks(), [{"slot": 2, "label": "Porch"}] as Array[Dictionary], "listed")
	check_eq(_state(), before, "not in the save")
	GameState.district_uid = "0123456789abcdef0123456789abcdef"
	check_true(stage.get_bookmarks().is_empty(), "another district has its own")
	GameState.district_uid = uid
	stage.remove_bookmark(2)
	check_true(stage.get_bookmarks().is_empty(), "removed")
	stage.leave_host(host)
	_clear()


func test_feedback_events() -> void:
	var heard: Array[Dictionary] = []
	var listener := func(event: Dictionary) -> void: heard.append(event)
	stage.feedback_posted.connect(listener)
	stage.post(BuildFeedback.event(&"raise", &"accepted", &"brick", Vector3.ONE, 4.0, {"source": "builder"}))
	stage.post({"phase": &"accepted"})
	stage.post(BuildFeedback.event(&"raise", &"done"))
	stage.post(BuildFeedback.event(&"raise", &"accepted", &"", Vector3(NAN, 0, 0)))
	stage.feedback_posted.disconnect(listener)
	check_eq(heard.size(), 1, "damaged ones are dropped")
	check_eq(heard[0]["source"], &"builder", "source")
	check_almost(heard[0]["strength"], 1.0, 0.0001, "strength is limited")
	var cues := {&"accepted": &"brick", &"stroke": &"brick", &"undone": &"undo", &"redone": &"brick", &"snap": &"snap", &"cancelled": &""}
	for phase: StringName in cues:
		check_eq(BuildFeedback.cue_id(BuildFeedback.event(&"raise", phase, &"brick")), cues[phase], "cue of %s" % phase)
	check_eq(BuildFeedback.cue_id(BuildFeedback.event(&"paint", &"accepted", &"brick")), &"paint", "paint sounds like paint")


func _playing(hooks: AudioHooks) -> int:
	var count := 0
	for node in hooks.get_children():
		if String(node.name).begins_with("Build_") and (node as AudioStreamPlayer).playing:
			count += 1
	return count


func test_one_change_one_sound() -> void:
	var hooks := _add(AudioHooks.new()) as AudioHooks
	var place := hooks.get_cue_player(AudioHooks.CUE_PLACE)
	var command := EditorCommand.new()
	EventBus.command_committed.emit(command)
	stage.post(BuildFeedback.event(&"path", &"accepted", &"gravel"))
	hooks.call(&"_settle_general", Engine.get_process_frames())
	check_eq(_playing(hooks), 1, "the gravel sounds")
	check_false(place.playing, "and the general sound does not")
	stage.post(BuildFeedback.event(&"path", &"cancelled", &"gravel"))
	stage.post(BuildFeedback.event(&"path", &"accepted", &"gravel"))
	check_eq(_playing(hooks), 1, "a cancel is silent, a repeat at once is held back")
	for i in 40:
		stage.post(BuildFeedback.event(&"add", &"accepted", [&"timber", &"brick", &"metal", &"glass", &"tile", &"soil"][i % 6]))
	check_eq(_playing(hooks), 4, "never more than four at once")
	hooks.call(&"_settle_general", -5)
	EventBus.command_committed.emit(command)
	hooks.call(&"_settle_general", Engine.get_process_frames() + 1)
	check_true(place.playing, "a command without its own sound has the general one")
	for node in hooks.get_children():
		if String(node.name).begins_with("Build_") or String(node.name).begins_with("Ambience_"):
			check_eq((node as AudioStreamPlayer).bus, GameSettings.SFX_BUS, "%s follows the effects volume" % node.name)
	var links := stage.feedback_posted.get_connections().size()
	_clear()
	check_eq(stage.feedback_posted.get_connections().size(), links - 1, "no connection is left")
