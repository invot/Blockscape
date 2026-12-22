extends "common.gd"
## The integrated windowed check, one phase per process so "reload" is a real restart:
## make -> edit -> reload; plus title (Build shortcut), focus (real focus loss) and
## old <slot> (a save copied into the throwaway user folder).

const SLOT := &"bm01-existing"
const AFTER := &"bm01-after"


func run() -> void:
	match arg(1):
		"make": await _make()
		"edit": await _edit()
		"reload": await _reload()
		"title": await _title()
		"focus": await _focus()
		"old": await _old()
		"diff": await _diff()
		"scenario": await _scenario()


func _load(slot: StringName) -> void:
	LaunchOptions.request(LaunchOptions.Kind.LOAD, &"", slot)
	await start_main()
	await frames(30)
	GameClock.set_speed(0)


## Order-free text: a load rebuilds dictionaries with another key order.
func _canon(value: Variant) -> String:
	if value is Dictionary:
		var rows := PackedStringArray()
		for k: Variant in value:
			rows.append(str(k) + "=" + _canon(value[k]))
		rows.sort()
		return "{%s}" % ",".join(rows)
	if value is Array:
		var items := PackedStringArray()
		for item: Variant in value:
			items.append(_canon(item))
		return "[%s]" % ",".join(items)
	return var_to_str(value)


func _digest() -> Dictionary:
	return {
		"buildings": _canon(lane.registry.save_state()).sha256_text().left(16),
		"parcels": _canon(parcels.save_state()).sha256_text().left(16),
		"terrain": var_to_str(TerrainService.get_canvas().save_state()).sha256_text().left(16),
		"balance_cents": EconomyManager.get_balance_cents(),
	}


## The buildings without revision counters, which undo is allowed to advance.
func _shells() -> String:
	var out := {}
	for instance in lane.registry.get_all():
		out[instance.id] = [instance.blueprint.to_dict(), instance.transform, instance.parcel_id]
	return _canon(out).sha256_text().left(16)


func _state(label: String) -> void:
	print("INFO %s | buildings %d lots %d funds %d cents infinite %s undo %d redo %d shells %s" % [label,
		lane.registry.get_count(), parcels.get_count(), EconomyManager.get_balance_cents(),
		EconomyManager.is_infinite_funds, CommandStack.get_undo_count(), CommandStack.get_redo_count(), _shells()])


func _make() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(90_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	var free := lots()
	build_on(free[0], cottage())
	for i in range(1, 6):
		build_on(free[i], custom(i))
	_state("made")
	check(SaveService.save_slot(SLOT) == OK, "district saved")
	await shot("flow_1_district")


func _drag_handle(builder: BlockBuilder, dir: int, pixels: float, release: bool) -> void:
	var from := handle_at(builder, dir)
	var way := handle_at(builder, (dir + 2) % 4).direction_to(from) if dir < 4 else Vector2.UP
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	for i in range(1, 9):
		move_to(from + way * pixels * i / 8.0, MOUSE_BUTTON_MASK_LEFT, way * pixels / 8.0)
		await frames(1)
	if release:
		button(from + way * pixels, MOUSE_BUTTON_LEFT, false)
	await frames(4)


func _edit() -> void:
	await _load(SLOT)
	_state("loaded")
	var funds := EconomyManager.get_balance_cents()
	var shells := _shells()

	# 1. A template, opened from the shelf, resized and kept in My designs.
	EventBus.action_requested.emit(&"block_templates", null)
	await frames(20)
	var builder := lane.get_builder()
	check(builder != null and builder.is_open(), "the template shelf opens Build")
	var card: Button = null
	for node in get_tree().root.find_children("*", "Button", true, false):
		var b := node as Button
		if b.is_visible_in_tree() and b.tooltip_text == "Open as blocks":
			card = b
			break
	await frames(40)
	await shot("flow_2_templates")
	await click(card.get_global_rect().get_center())
	await frames(10)
	var session := builder.session
	print("INFO template opened: '%s' parts %d" % [session.plan.name, session.plan.masses.size()])
	var before := session.plan.to_dict()
	var steps := session._undo.size()
	await _drag_handle(builder, 1, 70, false)
	var previewed := builder._preview != null
	await shot("flow_3_template_drag")
	await key(KEY_ESCAPE)
	button(Vector2(800, 500), MOUSE_BUTTON_LEFT, false)
	await frames(3)
	check(previewed and session.plan.to_dict() == before and session._undo.size() == steps, "Esc cancels the drag: plan and history unchanged")
	await _drag_handle(builder, 1, 70, true)
	check(session.plan.to_dict() != before and session._undo.size() == steps + 1, "one drag = one local step")
	await key(KEY_Z, true)
	check(session.plan.to_dict() == before, "Ctrl+Z undoes it in the builder")
	await key(KEY_Z, true, true)
	check(session.plan.to_dict() != before, "Ctrl+Shift+Z redoes it")
	await press_button("Save")
	await frames(5)
	print("INFO user designs on disk: ", DirAccess.get_files_at(BlueprintLibrary.USER_DIR).size())
	check(FileAccess.file_exists(BlueprintLibrary.user_path(session.design_id)), "Save writes the design to My designs")
	var draft := session.plan.to_dict()
	builder.request_close()
	await frames(5)
	check(EconomyManager.get_balance_cents() == funds and _shells() == shells and CommandStack.get_undo_count() == 0, "template editing left funds, buildings and district history alone")
	lane.open_builder()
	await frames(5)
	check(lane.get_builder().session.plan.to_dict() == draft, "the free draft survives closing Build in the same run")
	builder.request_close()
	await frames(5)

	# 2. A standing house, picked on the map.
	var house: BuildingInstance = null
	for instance in lane.registry.get_all():
		if instance.blueprint.name == "Detailed cottage":
			house = instance
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	camera.set_view(house.transform.origin, 0, 60, 60)
	await frames(10)
	await click(to_screen(house.transform.origin + Vector3.UP * 2.0))
	print("INFO selected: ", SelectionService.get_selected())
	check(SelectionService.get_selected() == house, "a click selects the standing house")
	EventBus.action_requested.emit(&"edit_shell", null)
	await frames(20)
	session = builder.session
	check(session.mode == &"edit" and session.instance_id == house.id, "Build opens on the selected house, on its lot")
	before = session.plan.to_dict()
	await _drag_handle(builder, 4, 60, false)
	await key(KEY_ESCAPE)
	button(Vector2(800, 500), MOUSE_BUTTON_LEFT, false)
	await frames(3)
	check(session.plan.to_dict() == before, "Esc cancels a drag on the standing house")
	builder.request_close()
	await frames(5)
	check(_shells() == shells and EconomyManager.get_balance_cents() == funds, "leaving without Apply changes nothing")

	lane.open_builder(house)
	await frames(20)
	session = builder.session
	await _drag_handle(builder, 4, 60, true)
	print("INFO after raise: floors %s status %s" % [session.selected_mass().get("floors"), session.site_status])
	await shot("flow_4_house_edit")
	if str(session.site_status.get("status")) == "blocked":
		await key(KEY_Z, true)
		session.set_mass(session.selected, {"paint": "paint_blue", "roof_color": "roof_slate" if &"roof_slate" in BlockPlan.ROOF_COLORS else String(BlockPlan.ROOF_COLORS[1])})
		await frames(5)
		print("INFO fallback edit status ", session.site_status)
	var quoted := int(session.site_status.get("charge_cents", 0))
	var presses := 0
	while builder.is_open() and presses < 3:
		await key(KEY_ENTER)
		presses += 1
	await frames(20)
	_state("applied after %d presses, quoted %d" % [presses, quoted])
	var applied := _shells()
	var paid := funds - EconomyManager.get_balance_cents()
	check(applied != shells and CommandStack.get_undo_count() == 1, "Apply is one district transaction")
	check(paid == quoted, "charged exactly the quoted %d cents" % quoted)
	await shot("flow_5_applied")
	await key(KEY_Z, true)
	await frames(10)
	_state("undone")
	check(_shells() == shells and EconomyManager.get_balance_cents() == funds, "undo restores the house and refunds every cent")
	await key(KEY_Z, true, true)
	await frames(10)
	check(_shells() == applied and funds - EconomyManager.get_balance_cents() == paid, "redo reapplies and charges the same once")
	check(SaveService.save_slot(AFTER) == OK, "saved after the edit")
	var digest := _digest()
	digest["shells"] = _shells()
	var file := FileAccess.open(out_dir + "/digest.txt", FileAccess.WRITE)
	file.store_string(var_to_str(digest))
	file.close()
	print("INFO digest ", digest)
	file = FileAccess.open(out_dir + "/buildings.txt", FileAccess.WRITE)
	file.store_string(var_to_str(lane.registry.save_state()))
	file.close()


func _reload() -> void:
	await _load(AFTER)
	var want: Dictionary = str_to_var(FileAccess.get_file_as_string(out_dir + "/digest.txt"))
	var got := _digest()
	got["shells"] = _shells()
	for part: String in want:
		check(got[part] == want[part], "after a restart %s matches (%s)" % [part, got[part]])
	_walk("", str_to_var(FileAccess.get_file_as_string(out_dir + "/buildings.txt")), lane.registry.save_state())
	_state("reloaded")
	check(CommandStack.get_undo_count() == 0, "district history starts empty after a load")
	lane.open_builder()
	await frames(5)
	print("INFO free draft after a restart: '%s' parts %d (a fresh starter cottage means the draft was lost)" % [lane.get_builder().session.plan.name, lane.get_builder().session.plan.masses.size()])
	lane.get_builder().close()
	await frames(20)
	await shot("flow_6_reloaded")


func _title() -> void:
	get_tree().change_scene_to_file("res://scenes/TitleScreen.tscn")
	await frames(60)
	await shot("title_1")
	check(await press_button("Build"), "the title has a Build button")
	await frames(60)
	main = get_tree().current_scene
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	var builder := lane.get_builder()
	check(builder != null and builder.is_open(), "title > Build opens the Block Builder")
	print("INFO standalone %s primary '%s' district stage %s" % [builder.session.standalone, builder.session.get_snapshot()["primary_label"], builder.is_in_district()])
	await _drag_handle(builder, 1, 60, true)
	print("INFO draft parts %d dirty %s; Enter while Build is unavailable:" % [builder.session.plan.masses.size(), builder.session.dirty])
	await key(KEY_ENTER)
	await frames(10)
	print("INFO after Enter: open %s, designs on disk %d" % [builder.is_open(), DirAccess.get_files_at(BlueprintLibrary.USER_DIR).size()])
	await shot("title_2_builder")
	for i in 4:
		if get_tree().current_scene != null and get_tree().current_scene.scene_file_path.ends_with("TitleScreen.tscn"):
			break
		await key(KEY_ESCAPE)
		await frames(20)
	await frames(20)
	check(get_tree().current_scene.scene_file_path.ends_with("TitleScreen.tscn"), "Esc returns to the title")


## Real focus loss: a second OS window takes the focus while a button is held.
func _focus() -> void:
	await start_sandbox()
	get_tree().root.gui_embed_subwindows = false
	var thief := Window.new()
	thief.size = Vector2i(300, 200)
	thief.position = Vector2i(1700, 100)
	thief.visible = false
	get_tree().root.add_child(thief)
	get_tree().root.grab_focus()
	await frames(20)
	print("INFO main window focused before: ", get_tree().root.has_focus())
	var controller: Object = ServiceLocator.get_service(&"interaction")
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	var at := Vector2(800, 420)
	var flags := func() -> String: return "orbiting %s right %s panning %s pan_armed %s left_held %s" % [camera._orbiting,
		controller._right_pressed, controller._panning or controller._right_panning, controller._pan_armed, controller._left_held]
	for row: Array in [["middle orbit", MOUSE_BUTTON_MIDDLE], ["right pan", MOUSE_BUTTON_RIGHT], ["left pan", MOUSE_BUTTON_LEFT]]:
		camera.set_view(Vector3.ZERO, 0, 60, 200)
		move_to(at)
		await frames(3)
		button(at, row[1], true)
		var held := await _wander(camera, at, 1 << (int(row[1]) - 1))
		print("INFO %s held: camera moves %s | %s" % [row[0], held, flags.call()])
		thief.show()
		thief.grab_focus()
		await frames(20)
		var lost := not get_tree().root.has_focus()
		var after: String = flags.call()
		var away := await _wander(camera, at, 0)
		thief.hide()
		get_tree().root.grab_focus()
		# The real pointer never entered this window, so say it did, as it does for a player.
		get_tree().root.notification(NOTIFICATION_WM_MOUSE_ENTER)
		await frames(20)
		var back := await _wander(camera, at, 0)
		print("RESULT focus | %s | really lost %s | %s | bare mouse moves the camera: while away %s, once back %s" % [row[0], lost, after, away, back])
		button(at, row[1], false)
		await frames(5)
	# The builder's own drag.
	var builder := lane.open_builder()
	await frames(30)
	var from := handle_at(builder, 1)
	await _drag_handle(builder, 1, 50, false)
	thief.show()
	thief.grab_focus()
	await frames(20)
	var gone := not get_tree().root.has_focus()
	var kept := str(builder._drag.get("mode", "none"))
	thief.hide()
	get_tree().root.grab_focus()
	get_tree().root.notification(NOTIFICATION_WM_MOUSE_ENTER)
	await frames(20)
	var steps := builder.session._undo.size()
	var key_was := builder._preview_key
	for i in 6:
		move_to(from + Vector2(60 + 30 * i, 10 * i), 0, Vector2(30, 10))
		await frames(1)
	print("RESULT focus | builder resize | really lost %s | drag after loss '%s' | once back the bare mouse resizes %s | steps committed by the loss %d" % [gone, kept, builder._preview_key != key_was, steps])


func _wander(camera: RTSCamera3D, at: Vector2, mask: int) -> bool:
	camera.snap_to_target()
	var view := [camera.get_focus(), camera.get_yaw_degrees()]
	for i in 8:
		move_to(at + Vector2(10 * i, 6 * i), mask, Vector2(10, 6))
		await frames(1)
	camera.snap_to_target()
	return view != [camera.get_focus(), camera.get_yaw_degrees()]


func _old() -> void:
	var slot := StringName(arg(2))
	var size := FileAccess.get_file_as_bytes(SaveSlots.path_for(slot)).size()
	LaunchOptions.request(LaunchOptions.Kind.NONE)
	await start_main()
	var code := SaveService.load_slot(slot)
	await frames(30)
	GameClock.set_speed(0)
	print("INFO old save %s (%d bytes): load %d, migrations %s" % [slot, size, code, SaveService.get_last_migrations()])
	_state("old")
	if code != OK:
		var game := ResourceLoader.load(SaveSlots.path_for(slot), "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
		print("INFO saved from scenario '%s', save version %d" % [game.scenario_id, game.save_version])
		print("INFO refused because: ", lane.registry.district_load_problem(game.sections))
		for id: Variant in game.sections:
			var section: Dictionary = game.sections[id]
			print("INFO   section %s rows %s" % [id, section.keys().filter(func(k: Variant) -> bool: return section[k] is Array).map(func(k: Variant) -> String: return "%s=%d" % [k, section[k].size()])])
		return
	print("INFO roads %d, map %s m, blueprints with blocks %d, with authoring %d" % [RoadService.get_segments().size(), GridManager.get_bounds().size,
		lane.registry.get_all().filter(func(i: BuildingInstance) -> bool: return not i.blueprint.blocks.is_empty()).size(),
		lane.registry.get_all().filter(func(i: BuildingInstance) -> bool: return i.blueprint.has_authoring()).size()])
	var first := _digest()
	check(SaveService.save_slot(&"bm01-round") == OK, "saved again")
	check(SaveService.load_slot(&"bm01-round") == OK, "loaded the new file")
	await frames(20)
	GameClock.set_speed(0)
	var second := _digest()
	check(first == second, "save > load round trip is identical: %s" % str(second))
	await shot("old_%s" % slot)


## Start a scenario the way the title does, save it, load it back.
func _scenario() -> void:
	LaunchOptions.request(LaunchOptions.Kind.SCENARIO, StringName(arg(2)))
	await start_main()
	await frames(30)
	GameClock.set_speed(0)
	_state("scenario %s" % arg(2))
	check(SaveService.save_slot(&"bm01-scenario") == OK, "scenario saved")
	print("INFO load problem: '%s'" % lane.registry.district_load_problem(SaveService.collect_save().sections))
	check(SaveService.load_slot(&"bm01-scenario") == OK, "scenario save loads again")


## What a save and load changes in the building section, field by field.
func _diff() -> void:
	await _load(StringName(arg(2)))
	var first := lane.registry.save_state().duplicate(true)
	check(SaveService.save_slot(&"bm01-diff") == OK, "saved")
	check(SaveService.load_slot(&"bm01-diff") == OK, "loaded")
	await frames(10)
	_seen = 0
	_walk("", first, lane.registry.save_state())
	print("INFO differing fields ", _seen)

var _seen := 0


func _walk(path: String, a: Variant, b: Variant) -> void:
	if a is Dictionary and b is Dictionary:
		if a.size() != b.size() or not b.has_all(a.keys()):
			_note(path, a.keys(), b.keys())
		for k: Variant in a:
			if b.has(k):
				_walk("%s/%s" % [path, k], a[k], b[k])
	elif a is Array and b is Array and a.size() == b.size():
		for i in a.size():
			_walk("%s/%d" % [path, i], a[i], b[i])
	elif typeof(a) != typeof(b) or a != b:
		_note(path, a, b)


func _note(path: String, a: Variant, b: Variant) -> void:
	_seen += 1
	if _seen <= 12:
		print("INFO differs %s: %s -> %s" % [path, var_to_str(a).left(120), var_to_str(b).left(120)])
