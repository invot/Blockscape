extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM10.4 in the window: the View panel over the real builder and district, worked
## with mouse and keys, against the real presentation service. Args: UI scale.

var percent := 100
var stage: PresentationService
var view: PhotoMode


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	var lot := lots()[2]
	var home := build_on(lot, design("Cottage", [[Rect2(0, 0, 9, 7), 0, 2, {}]]))
	check(home != null, "a house stands")
	if home == null:
		return
	var builder: BlockBuilder = lane.open_builder(lane.registry.get_instance(home.id), lot.id)
	await frames(90)
	var session: BlockSession = builder.session
	var hud := BlockBuilderHud.find_registered()
	stage = ServiceLocator.get_service(&"presentation")
	view = get_tree().root.get_node("PhotoMode")
	session.request_action(&"select_mass", {"value": 1})
	session.set_mass(1, {}) if session.selected != 1 else null
	if session.selected == 0:
		session.selected = session.plan.masses[0]["id"]
		session.changed.emit()
	await frames(20)
	var picked := session.selected
	var before := facts()
	var eye := builder.view_state()
	var draft := str(session.plan.to_dict())
	await shot("builder_%d" % percent)

	var opener: Button = hud.find_child("ViewOpener", true, false)
	check(opener != null and opener.get_global_rect().end.x <= get_tree().root.get_visible_rect().size.x, "the View button fits the top row")
	await press(opener)
	check(view.is_open() and not hud.visible, "the View panel alone")
	fits("builder panel")
	await shot("panel_%d" % percent)

	await press(named("Look_golden"))
	await frames(60)
	await shot("golden_%d" % percent)
	await press(named("Look_night"))
	await frames(60)
	check(stage.get_look() == &"night", "night")
	await press(named("FrameSelection"))
	await frames(30)
	await press(named("Bookmark1"))
	var saved := builder.view_state()
	await press(named("FrameAll"))
	await frames(20)
	key(KEY_1)
	await frames(20)
	check(same(builder.view_state(), saved), "1 returns to the saved view")
	key(KEY_4)
	await frames(5)
	check(view.get_message().contains("view 4"), "missing view: %s" % view.get_message())
	var slider: HSlider = view.find_child("Depth", true, false)
	await click(slider.get_global_rect().position + Vector2(slider.size.x * 0.7, slider.size.y * 0.5))
	await frames(20)
	check(stage.get_depth_of_field() > 0.3, "depth of field %.2f" % stage.get_depth_of_field())
	var middle := get_tree().root.get_visible_rect().size * Vector2(0.5, 0.4)
	await click(middle)
	await frames(20)
	check(str(session.plan.to_dict()) == draft and session.selected == picked, "a click in the world edits nothing")
	await click(middle, MOUSE_BUTTON_RIGHT)
	await frames(10)
	check(str(session.plan.to_dict()) == draft, "a right click removes nothing")
	var was := builder.view_state()
	move_to(middle)
	button(middle, MOUSE_BUTTON_RIGHT, true)
	for i in 8:
		move_to(middle + Vector2(12 * (i + 1), 0), MOUSE_BUTTON_MASK_RIGHT, Vector2(12, 0))
		await frames(3)
	button(middle + Vector2(96, 0), MOUSE_BUTTON_RIGHT, false)
	await frames(15)
	check(not same(builder.view_state(), was), "a right drag still pans")
	key(KEY_B)
	key(KEY_DELETE)
	await frames(5)
	check(str(session.plan.to_dict()) == draft and session.tool == &"select", "editing keys do nothing in the view")
	await press(named("FrameSelection"))
	await frames(30)
	await shot("night_dof_%d" % percent)

	await press(named("HideInterface"))
	await frames(20)
	check(view.is_interface_hidden() and not view.visible and not hud.visible, "hidden")
	await shot("hidden_%d" % percent)
	await frames(150)
	var taken := pictures()
	key(KEY_F12)
	await frames(40)
	var new := pictures().filter(func(p: String) -> bool: return not taken.has(p))
	check(new.size() == 1, "one new picture: %s" % view.get_message())
	check(view.is_interface_hidden(), "still hidden after the picture")
	keep(new, "picture_hidden_%d" % percent)
	await click(middle)
	check(not view.is_interface_hidden() and view.visible, "a click brings the controls back")
	move_to(named("TakePicture").get_global_rect().get_center())
	await frames(60)
	taken = pictures()
	await press(named("TakePicture"))
	await frames(40)
	new = pictures().filter(func(p: String) -> bool: return not taken.has(p))
	check(new.size() == 1 and view.visible, "Take picture: %s" % view.get_message())
	keep(new, "picture_from_button_%d" % percent)
	fits("panel with a message")
	await shot("saved_message_%d" % percent)

	# A picture that cannot be saved: the folder is a file.
	FileAccess.open("user://not_a_folder", FileAccess.WRITE).store_string("x")
	view.picture_folder = "user://not_a_folder"
	await press(named("TakePicture"))
	await frames(30)
	check(view.get_message().contains("could not be saved") and view.is_open(), "failed picture: %s" % view.get_message())
	view.picture_folder = ""

	key(KEY_H)
	await frames(10)
	key(KEY_ESCAPE)
	await frames(5)
	check(view.is_open() and not view.is_interface_hidden(), "Esc first shows the controls")
	key(KEY_ESCAPE)
	await frames(40)
	check(not view.is_open() and hud.visible and builder.is_open(), "Esc again: back in the builder")
	check(session.selected == picked, "the same part is selected (%d)" % session.selected)
	check(same(builder.view_state(), eye), "the camera is where it was")
	check(stage.get_look() == &"live" and stage.get_depth_of_field() == 0.0, "live light, sharp")
	check(str(session.plan.to_dict()) == draft, "the draft is untouched")
	await shot("back_%d" % percent)

	# F9 while the name is being typed, and closing the builder under an open view.
	key(KEY_F9)
	await frames(5)
	check(view.is_open(), "F9 opens")
	key(KEY_F9)
	await frames(5)
	check(not view.is_open(), "F9 closes")
	session.request_action(&"close")
	await frames(60)

	var district: Button = main.find_child("ViewOpener", true, false)
	check(district != null and district.is_visible_in_tree(), "district View button")
	fits_button(district)
	await shot("district_%d" % percent)
	var cam: RTSCamera3D = main.get_node("%RTSCamera3D")
	cam.frame_position(Vector3(lot.get_centroid().x, 0, lot.get_centroid().y), 8.0)
	await frames(60)
	var place: Dictionary = main.call("view_state")
	await press(district)
	check(view.is_open() and not main.get_node("%HUD").visible, "district panel alone")
	await press(named("Look_evening"))
	await frames(60)
	await press(named("FrameAll"))
	await frames(60)
	fits("district panel")
	await shot("district_evening_%d" % percent)
	await press(named("HideInterface"))
	await frames(10)
	taken = pictures()
	key(KEY_F12)
	await frames(40)
	keep(pictures().filter(func(p: String) -> bool: return not taken.has(p)), "picture_district_%d" % percent)
	key(KEY_SPACE)
	key(KEY_2)
	await frames(5)
	check(GameClock.speed_index == 0, "the clock stays paused")
	key(KEY_ESCAPE)
	key(KEY_ESCAPE)
	await frames(60)
	check(not view.is_open() and main.get_node("%HUD").visible, "district HUD back")
	check(same(main.call("view_state"), place), "district camera back")
	# F12 with the panel closed.
	taken = pictures()
	key(KEY_F12)
	await frames(40)
	new = pictures().filter(func(p: String) -> bool: return not taken.has(p))
	check(new.size() == 1 and not view.is_open() and main.get_node("%HUD").visible, "F12 in play: %s" % view.get_message())
	keep(new, "picture_play_%d" % percent)
	await shot("after_f12_%d" % percent)
	var after := facts()
	check(before == after, "time and money unchanged %s %s" % [before, after])


func facts() -> Array:
	return [GameClock._game_ticks, GameClock.speed_index, EconomyManager.get_balance_cents()]


func same(a: Dictionary, b: Dictionary) -> bool:
	for key_name in a:
		var x: Variant = a[key_name]
		var y: Variant = b.get(key_name)
		if x is Vector3 and y is Vector3:
			if x.distance_to(y) > 0.5:
				return false
		elif x is float:
			if absf(x - float(y)) > 0.5:
				return false
		elif x != y:
			return false
	return true


func named(id: String) -> Button:
	return view.find_child(id, true, false) as Button


func press(node: Control) -> void:
	check(node != null and node.is_visible_in_tree(), "%s is there" % [node.name if node != null else &"?"])
	if node == null:
		return
	await click(node.get_global_rect().get_center())
	await frames(8)


func fits_button(node: Control) -> void:
	var room := get_tree().root.get_visible_rect()
	check(room.encloses(node.get_global_rect()), "%s on screen %s" % [node.name, node.get_global_rect()])
	var strip: Control = main.find_child("ToolStrip", true, false)
	var panel: Control = node.get_parent().get_parent().get_parent()
	if strip != null and strip.is_visible_in_tree():
		check(not panel.get_global_rect().intersects(strip.get_global_rect()), "view corner clear of the tool strip")


## Every control of the panel inside the window, and no words wider than their button.
func fits(what: String) -> void:
	var room := get_tree().root.get_visible_rect()
	var panel: Control = view.find_child("ViewControls", true, false)
	var bad: Array = []
	for node: Control in panel.find_children("*", "Control", true, false):
		if node.is_visible_in_tree() and not room.encloses(node.get_global_rect()):
			bad.append(node.name)
		if node is Button and node.size.x + 0.5 < node.get_combined_minimum_size().x:
			bad.append("cut %s" % node.name)
	check(bad.is_empty() and room.encloses(panel.get_global_rect()), "%s fits %s in %s %s" % [what, panel.get_global_rect(), room.size, bad])


func pictures() -> Array:
	return Array(DirAccess.get_files_at("user://screenshots"))


func keep(new: Array, name: String) -> void:
	if new.is_empty():
		return
	var image := Image.load_from_file(ProjectSettings.globalize_path("user://screenshots/%s" % new[0]))
	print("INFO picture %s %s" % [new[0], image.get_size()])
	image.resize(960, 960 * image.get_height() / image.get_width(), Image.INTERPOLATE_LANCZOS)
	image.save_jpg("%s/%s.jpg" % [out_dir, name], 0.8)
