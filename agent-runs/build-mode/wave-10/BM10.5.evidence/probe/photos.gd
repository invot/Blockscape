extends "gate_base.gd"
## Gate items 4 and 5 and the prompt's combined check: build, paint, plant, draw a path; golden
## hour and night, frame the property, hide everything, take pictures; folder missing, read-only,
## twice in a second, in the middle of a drag. photos.gd <percent>

const FOLDER := "user://screenshots"


func run() -> void:
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text")))
	await furnish(int(arg(1, "100")))
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	var out := lot.frontage_dir.normalized()
	var side := out.orthogonal()
	var middle := Vector2(home().transform.origin.x, home().transform.origin.z)
	GameState.set_mode(GameState.Mode.BUILD)
	# Build and paint.
	open(lot.id)
	await frames(90)
	session.select_mass(1)
	session.request_action(&"choose", {"field": &"wall", "value": "bm_lap_sky", "scope": &"building"})
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	await frames(40)
	await click(hud._primary.get_global_rect().get_center())
	await frames(60)
	await leave()
	check(not (home().blueprint.blocks.get("attachments", []) as Array).is_empty(), "built, painted and applied")
	# Plant and draw a path.
	camera.set_view(Vector3(middle.x, 0, middle.y), 0.0 if out.y < 0 else 180.0, 50.0, 34.0)
	await frames(60)
	await path_line(PackedVector2Array([middle - out * 9.0 - side * 6, middle - out * 9.0 + side * 6]))
	EventBus.action_requested.emit(&"tool:terrain_brush", null)
	ToolService.set_option(&"mode", "Mixed planting")
	ToolService.set_option(&"radius", 2.0)
	await frames(10)
	await stroke(PackedVector2Array([middle - out * 12.0 - side * 6, middle - out * 12.0 + side * 6]))
	await shot("planted_%d" % percent)
	ToolService.deactivate()
	await frames(80)
	print("INFO told ", told(), " ribbons ", (ServiceLocator.get_service(&"path_surfaces").get_ribbons(Rect2(-500, -500, 1000, 1000)) as Array).size())
	check(told().has("path/path/accepted") and told().has("terrain/plant/accepted"), "a path and a bed by the mouse")
	var before := saved()
	var was := facts()
	var eye: Dictionary = main.call(&"view_state")
	var lights := light()

	check(not DirAccess.dir_exists_absolute(FOLDER), "no picture folder yet")
	await key(KEY_F12)
	await frames(30)
	check(pictures().size() == 1, "F12 makes the folder: %s" % view_panel.get_message())
	await key(KEY_F9)
	await shot("view_%d" % percent)
	_words()
	for look in ["golden", "night"]:
		await tap("Look_%s" % look)
		await tap("FrameAll" if look == "golden" else "FrameSelection")
		camera.set_view(Vector3(middle.x, 1.0, middle.y), 25.0 if out.y < 0 else 205.0, 22.0, 24.0)
		await frames(60)
		await key(KEY_H)
		await frames(6)
		var had := pictures()
		await key(KEY_F12)
		await frames(30)
		_keep(pictures().filter(func(p: String) -> bool: return not had.has(p)), "photo_%s_%d" % [look, percent])
		await key(KEY_H)
	# Twice within a second.
	var had := pictures()
	var prints := {}
	for p: String in had:
		prints[p] = FileAccess.get_md5(FOLDER.path_join(p))
	for i in 3:
		await key(KEY_F12)
		await frames(9)
	await frames(60)
	print("INFO three quick ones: ", pictures().filter(func(p: String) -> bool: return not had.has(p)))
	check(pictures().size() == had.size() + 3, "three quick pictures, three files")
	check(had.all(func(p: String) -> bool: return prints[p] == FileAccess.get_md5(FOLDER.path_join(p))), "no older picture is touched")
	# Read-only.
	var real := ProjectSettings.globalize_path(FOLDER).replace("/", "\\")
	OS.execute("icacls", [real, "/deny", "*S-1-1-0:(WD,AD)"])
	had = pictures()
	await key(KEY_F12)
	await frames(30)
	print("INFO read-only: ", view_panel.get_message())
	check(pictures() == had and view_panel.get_message().contains("could not be saved") and view_panel.is_open() and view_panel.visible, "a read-only folder is told, the view goes on")
	_words()
	await shot("readonly_%d" % percent)
	OS.execute("icacls", [real, "/remove:d", "*S-1-1-0"])
	await key(KEY_F12)
	await frames(30)
	check(pictures().size() == had.size() + 1, "and works again")
	await key(KEY_ESCAPE)
	await frames(30)
	check(facts() == was and differs(before, saved()).is_empty(), "clock, money, save as before %s" % [differs(before, saved())])
	check(same_view(main.call(&"view_state"), eye), "camera as before")
	var now := light()
	check(lights.keys().all(func(k: String) -> bool: return str(now.get(k)) == str(lights[k])), "light as before")

	# In the builder: night, and F12 while a handle is held.
	open(lot.id)
	await frames(60)
	session.select_mass(1)
	await view(0.5, 0.3, 20.0, Vector3(4.5, 2.5, 2))
	await key(KEY_F9)
	await shot("view_builder_%d" % percent)
	_words()
	await tap("Look_night")
	await frames(50)
	had = pictures()
	await key(KEY_F12)
	await frames(30)
	_keep(pictures().filter(func(p: String) -> bool: return not had.has(p)), "photo_builder_night_%d" % percent)
	await key(KEY_ESCAPE)
	var top := Vector2.INF
	for handle: Dictionary in builder._handles:
		if handle["kind"] == &"top":
			top = builder.camera.unproject_position(builder._world(handle["at"])) / builder._stretch() + builder.global_position
	var plan := str(session.plan.to_dict())
	move_to(top)
	await frames(4)
	button(top, MOUSE_BUTTON_LEFT, true)
	for i in 6:
		move_to(top + Vector2(0, -12 * i), MOUSE_BUTTON_MASK_LEFT, Vector2(0, -12))
		await frames(2)
	had = pictures()
	print("INFO held: editing %s" % builder.is_editing())
	await key(KEY_F12)
	await frames(30)
	print("INFO F12 in a held drag: still held %s, pictures +%d, said '%s'" % [builder.is_editing(), pictures().size() - had.size(), view_panel.get_message()])
	button(top + Vector2(0, -60), MOUSE_BUTTON_LEFT, false)
	await frames(20)
	print("INFO the drag then %s" % ["took effect" if str(session.plan.to_dict()) != plan else "was lost"])
	check(stage.is_chrome_visible() and hud.visible, "the builder's panels are back")
	print("RESULT photos faults %d" % faults)


func _keep(new: Array, name: String) -> void:
	check(new.size() == 1, "one new picture for %s" % name)
	if new.is_empty():
		return
	var image := Image.load_from_file(ProjectSettings.globalize_path(FOLDER.path_join(new[0])))
	print("INFO picture %s %s of a window %s" % [new[0], image.get_size(), get_tree().root.size])
	image.resize(1280, 1280 * image.get_height() / image.get_width(), Image.INTERPOLATE_LANCZOS)
	image.save_jpg("%s/%s.jpg" % [out_dir, name], 0.85)


## Every word of the panel: inside the window, not cut, none twice.
func _words() -> void:
	var room := get_tree().root.get_visible_rect()
	var seen := {}
	var bad := []
	for node: Control in view_panel.find_children("*", "Control", true, false):
		if not node.is_visible_in_tree():
			continue
		var text := str(node.get("text")) if node is Label or node is BaseButton else ""
		if not room.encloses(node.get_global_rect()) and text != "":
			bad.append("outside: %s" % text)
		if node is Button and node.size.x + 0.5 < node.get_combined_minimum_size().x:
			bad.append("cut: %s" % text)
		if text.length() > 2:
			if seen.has(text):
				bad.append("twice: %s" % text)
			seen[text] = true
	check(bad.is_empty(), "words of the view %s %s" % [seen.keys(), bad])
