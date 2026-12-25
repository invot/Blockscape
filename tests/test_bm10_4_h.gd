extends "res://tests/TestCase.gd"
## BM10.4 (lane H): the View panel. The first part runs against the real
## presentation service with a stand-in camera host; pictures use a stand-in
## service, because the real one waits for drawn frames.

const Photo := preload("res://ui/build_mode/bm10_4_h/photo_mode.gd")


class FakeHost:
	extends Node
	var camera := Camera3D.new()
	var state := {"distance": 10.0}
	var clean := false
	var held := false
	var framed: Array = []

	func _init() -> void:
		add_child(camera)

	func view_camera() -> Camera3D:
		return camera

	func view_state() -> Dictionary:
		return state.duplicate()

	func show_view_state(next: Dictionary) -> void:
		state = next.duplicate()

	func frame_view(selection: bool) -> void:
		framed.append(selection)

	func view_point_at(_screen: Vector2) -> Variant:
		return Vector3(0, 0, -5)

	func view_focus() -> Vector3:
		return Vector3(0, 0, -8)

	func set_view_clean(on: bool) -> void:
		clean = on

	func has_held_gesture() -> bool:
		return held


## The service's picture calls only, answering at once.
class FakeCamera:
	extends RefCounted
	var answer := {"ok": true, "path": "C:/pictures/blockscape.png", "reason": ""}
	var viewing := false
	var ended := 0
	var taken := 0

	func is_viewing() -> bool:
		return viewing

	func begin_view(_chrome: Array) -> bool:
		viewing = true
		return true

	func end_view() -> void:
		viewing = false
		ended += 1

	func is_chrome_visible() -> bool:
		return true

	func capture(_folder: String) -> Dictionary:
		taken += 1
		return answer


func _root() -> Window:
	return get_tree_root()


func _photo(stage: Object) -> PhotoMode:
	var photo: PhotoMode = Photo.new()
	photo.stage_override = stage
	_root().add_child(photo)
	return photo


## A service of our own with one host and one panel of "interface" around it.
func _rig(tag: String) -> Dictionary:
	var stage := PresentationService.new()
	stage.bookmarks_path = session_dir(tag) + "_views.cfg"
	DirAccess.make_dir_recursive_absolute(session_dir(tag))
	DirAccess.remove_absolute(stage.bookmarks_path)
	_root().add_child(stage)
	var host := FakeHost.new()
	_root().add_child(host)
	stage.enter_host(host)
	var chrome := CanvasLayer.new()
	var away := CanvasLayer.new()
	away.visible = false
	_root().add_child(chrome)
	_root().add_child(away)
	return {"stage": stage, "host": host, "chrome": chrome, "away": away, "photo": _photo(stage)}


func _drop(rig: Dictionary) -> void:
	for key in ["photo", "chrome", "away", "host", "stage"]:
		(rig[key] as Node).free()


func _key(photo: PhotoMode, code: Key, ctrl: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.ctrl_pressed = ctrl
	event.pressed = true
	photo._input(event)


func _named(photo: PhotoMode, name: String) -> Button:
	return photo.find_child(name, true, false) as Button


func test_opening_puts_the_interface_away_and_closing_returns_it() -> void:
	var rig := _rig("open")
	var photo: PhotoMode = rig["photo"]
	var stage: PresentationService = rig["stage"]
	check_true(photo.open(), "opens with a host")
	check_true(stage.is_viewing(), "a view is open")
	check_false((rig["chrome"] as CanvasLayer).visible, "the other interface waits")
	check_true(photo.visible, "the panel shows")
	_named(photo, "Look_night").pressed.emit()
	check_eq(stage.get_look(), &"night", "night previewed")
	(rig["host"] as FakeHost).state = {"distance": 33.0}
	_named(photo, "BackToLive").pressed.emit()
	check_false(stage.is_viewing(), "view closed")
	check_false(photo.visible, "panel gone")
	check_eq(stage.get_look(), &"live", "live light again")
	check_eq((rig["host"] as FakeHost).state, {"distance": 10.0}, "camera where it was")
	check_true((rig["chrome"] as CanvasLayer).visible, "interface back")
	check_false((rig["away"] as CanvasLayer).visible, "what was hidden stays hidden")
	_drop(rig)


func test_five_looks_and_no_second_live_label() -> void:
	var rig := _rig("looks")
	var photo: PhotoMode = rig["photo"]
	photo.open()
	var texts: Array = photo.find_children("*", "Button", true, false).map(
		func(button: Button) -> String: return button.text)
	for label in ["Morning", "Midday", "Golden hour", "Evening", "Night"]:
		check_eq(texts.count(label), 1, "one %s button" % label)
	check_false(texts.has("Live view"), "the way back is the only live button")
	for label: Label in photo.find_children("*", "Label", true, false):
		check_false(texts.has(label.text), "no caption repeats a button: %s" % label.text)
	_named(photo, "Look_golden").pressed.emit()
	_named(photo, "Look_golden").pressed.emit()
	check_eq((rig["stage"] as PresentationService).get_look(), &"live", "pressing again takes it off")
	check_false(_named(photo, "Look_golden").button_pressed, "and unmarks it")
	_drop(rig)


func test_keys_hide_show_frame_and_escape() -> void:
	var rig := _rig("keys")
	var photo: PhotoMode = rig["photo"]
	var stage: PresentationService = rig["stage"]
	var host: FakeHost = rig["host"]
	_key(photo, KEY_H)
	check_false(stage.is_viewing(), "H does nothing while closed")
	_key(photo, KEY_F9)
	check_true(photo.is_open(), "F9 opens")
	_key(photo, KEY_F)
	_key(photo, KEY_HOME)
	check_eq(host.framed, [true, false], "F frames the selection, Home everything")
	_key(photo, KEY_H)
	check_true(photo.is_interface_hidden(), "hidden")
	check_false(photo.visible, "the panel is out of the picture too")
	check_true(host.clean, "the host hides its marks")
	_key(photo, KEY_ESCAPE)
	check_false(photo.is_interface_hidden(), "Esc brings the controls back first")
	check_true(photo.visible and photo.is_open(), "still in the view")
	check_false(host.clean, "marks back")
	check_false((rig["chrome"] as CanvasLayer).visible, "the other interface still waits")
	_key(photo, KEY_ESCAPE)
	check_false(photo.is_open(), "Esc again leaves")
	check_true((rig["chrome"] as CanvasLayer).visible, "interface back")
	_drop(rig)


func test_left_click_brings_a_hidden_interface_back() -> void:
	var rig := _rig("click")
	var photo: PhotoMode = rig["photo"]
	photo.open()
	photo.set_interface_hidden(true)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	photo._input(click)
	check_false(photo.is_interface_hidden(), "a click shows the controls")
	_drop(rig)


func test_saved_views_and_a_missing_one() -> void:
	var rig := _rig("views")
	var photo: PhotoMode = rig["photo"]
	var host: FakeHost = rig["host"]
	photo.open()
	_key(photo, KEY_3)
	check_eq(photo.get_message(), "Nothing is saved in view 3 yet.", "missing view says so")
	check_eq(host.state, {"distance": 10.0}, "and leaves the camera")
	check_eq(_named(photo, "Bookmark2").text, "+2", "empty slot")
	host.state = {"distance": 42.0}
	_named(photo, "Bookmark2").pressed.emit()
	check_eq(_named(photo, "Bookmark2").text, "2", "filled slot")
	host.state = {"distance": 7.0}
	_key(photo, KEY_2)
	check_eq(host.state, {"distance": 42.0}, "2 goes to view 2")
	host.state = {"distance": 8.0}
	_key(photo, KEY_2, true)
	host.state = {"distance": 9.0}
	_named(photo, "Bookmark2").pressed.emit()
	check_eq(host.state, {"distance": 8.0}, "Ctrl+2 saved over it")
	photo.remove_view(2)
	check_eq(_named(photo, "Bookmark2").text, "+2", "removed")
	_drop(rig)


func test_depth_of_field_leaves_with_the_view() -> void:
	var rig := _rig("depth")
	var photo: PhotoMode = rig["photo"]
	var stage: PresentationService = rig["stage"]
	var camera: Camera3D = (rig["host"] as FakeHost).camera
	photo.open()
	var depth := photo.find_child("Depth", true, false) as HSlider
	depth.value = 0.6
	check_true(camera.attributes != null, "the lens is on")
	check_true(is_equal_approx(stage.get_depth_of_field(), 0.6), "amount passed on")
	photo.close()
	check_true(camera.attributes == null, "and off again")
	photo.open()
	check_eq(depth.value, 0.0, "the slider starts sharp")
	_drop(rig)


func test_reduced_motion_is_the_environment_setting() -> void:
	var rig := _rig("calm")
	var photo: PhotoMode = rig["photo"]
	var was := BuilderNatureSettings.reduced_motion()
	photo.open()
	var toggle := photo.find_child("ReducedMotion", true, false) as CheckButton
	check_eq(toggle.button_pressed, was, "shows the setting")
	toggle.button_pressed = not was
	check_eq(BuilderNatureSettings.reduced_motion(), not was, "changes it")
	toggle.button_pressed = was
	_drop(rig)


func test_a_host_that_leaves_ends_the_view() -> void:
	var rig := _rig("left")
	var photo: PhotoMode = rig["photo"]
	photo.open()
	photo.set_interface_hidden(true)
	(rig["stage"] as PresentationService).leave_host(rig["host"])
	check_false(photo.is_open(), "panel closed with it")
	check_false((rig["host"] as FakeHost).clean, "marks back")
	check_true((rig["chrome"] as CanvasLayer).visible, "interface back")
	_drop(rig)


func test_no_view_under_a_held_drag_or_without_a_service() -> void:
	var rig := _rig("held")
	var photo: PhotoMode = rig["photo"]
	(rig["host"] as FakeHost).held = true
	check_false(photo.open(), "refused while dragging")
	check_true((rig["chrome"] as CanvasLayer).visible, "nothing hidden")
	_drop(rig)
	var none := _photo(RefCounted.new())
	none.stage_override = null
	var service: Object = ServiceLocator.get_service(&"presentation")
	ServiceLocator.unregister(&"presentation", service)
	check_false(none.open(), "no service, no view")
	check_eq(none.get_message(), Photo.UNAVAILABLE, "and it says why")
	if service != null:
		ServiceLocator.register(&"presentation", service)
	none.free()


func test_pictures_report_their_path_or_their_reason() -> void:
	var camera := FakeCamera.new()
	var photo := _photo(camera)
	var result: Dictionary = await photo.take_picture()
	check_true(result["ok"], "taken")
	check_eq(photo.get_message(), "Picture saved: C:/pictures/blockscape.png", "where it went")
	check_eq(camera.ended, 1, "a view opened for the picture is closed again")
	camera.answer = {"ok": false, "path": "", "reason": "The picture could not be saved."}
	await photo.take_picture()
	check_eq(photo.get_message(), "The picture could not be saved.", "why not")
	check_false(camera.viewing, "nothing left open after a failure")
	camera.viewing = true
	await photo.take_picture()
	check_true(camera.viewing, "a view already open stays")
	check_eq(camera.taken, 3, "three tries")
	photo.free()


func test_the_district_hud_has_one_way_in() -> void:
	var hud := (load("res://ui/HUDRoot.tscn") as PackedScene).instantiate() as HUDRoot
	_root().add_child(hud)
	var openers := hud.find_children("ViewOpener", "Button", true, false)
	check_eq(openers.size(), 1, "one opener")
	if not openers.is_empty():
		check_true((openers[0] as Button).tooltip_text.begins_with("View"), "says what it is")
	hud.free()


func test_show_turns_the_builders_camera_and_only_the_builders() -> void:
	var stage := ServiceLocator.get_service(&"presentation") as PresentationService
	var panel: VBoxContainer = load("res://ui/build_mode/bm6_4_h/opening_panel.gd").new()
	check_false(panel.show_in_builder(Vector3(1, 2, 3)), "nothing to turn without a builder")
	var host := FakeHost.new()
	host.state = {"target": Vector3.ZERO, "distance": 40.0, "yaw": 0.5}
	_root().add_child(host)
	stage.enter_host(host)
	check_true(panel.show_in_builder(Vector3(1, 2, 3)), "turned")
	check_eq(host.state, {"target": Vector3(1, 2, 3), "distance": 14.0, "yaw": 0.5}, "closer, same angle")
	stage.leave_host(host)
	host.free()
	panel.free()


func test_no_picture_and_no_hiding_under_a_held_drag_in_an_open_view() -> void:
	var rig := _rig("held")
	var photo: PhotoMode = rig["photo"]
	var host: FakeHost = rig["host"]
	check_true(photo.open(), "opens")
	host.held = true
	var result: Dictionary = await photo.take_picture()
	check_false(result["ok"], "no picture")
	check_eq(result["reason"], "Finish or cancel the drag first.", "and why")
	photo.set_interface_hidden(true)
	check_false(photo.is_interface_hidden(), "the interface stays")
	check_false(host.clean, "the builder was never told to let go")
	_drop(rig)


func test_reopening_after_a_message_keeps_no_empty_row() -> void:
	var rig := _rig("strip")
	var photo: PhotoMode = rig["photo"]
	photo.open()
	photo.go_to_view(3)
	var line := photo.find_child("Status", true, false) as Label
	check_true(line.visible, "the message has a row")
	photo.close()
	photo.open()
	check_false(line.visible, "an emptied message keeps none")
	_drop(rig)


func test_show_is_offered_once_the_builder_has_taken_the_view() -> void:
	var stage := ServiceLocator.get_service(&"presentation") as PresentationService
	var panel: VBoxContainer = load("res://ui/build_mode/bm6_4_h/opening_panel.gd").new()
	_root().add_child(panel)
	var rows := [{"id": 1, "kind": "door", "state": "offer", "name": "Back door", "position": Vector3(1, 0, 2)}]
	# The order BlockBuilder.open() has: the HUD is filled, then the view entered.
	panel.refresh({"links": rows})
	var host := FakeHost.new()
	host.state = {"target": Vector3.ZERO, "distance": 40.0}
	_root().add_child(host)
	stage.enter_host(host)
	# The runner waits for no frame, so the deferred look is taken here.
	panel._offer_show(rows)
	check_true(panel.list.can_show, "offered")
	check_true(panel.links_box.find_child("show", true, false) != null, "with its button")
	stage.leave_host(host)
	host.free()
	panel.links_box.free()
	panel.free()
