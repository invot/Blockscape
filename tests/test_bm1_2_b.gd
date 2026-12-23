extends "res://tests/TestCase.gd"
## BM1.2: the Block Builder's history, its recoverable drafts, what it may overwrite
## (CR-090) and its held gestures (CR-092). Saved design, draft and standing building
## are checked separately throughout.

const AUTHORED := "res://tests/fixtures/building_creator/linked_tower_v2.tres"
const FUNDS := 90_000_000

var _host: Node3D = null
var _lane: BuildingRoot = null
var _parcels: ParcelManager = null
var _ids: Dictionary = {}
var _uid := ""


func _begin(with_lot: bool = false) -> void:
	_ids = Ids.snapshot()
	_uid = GameState.district_uid
	GameState.district_uid = ("%032x" % (Time.get_ticks_usec())).right(32)
	CommandStack.clear()
	GridManager.reset()
	EconomyManager.reset()
	EconomyManager.set_balance_cents(FUNDS)
	if with_lot:
		_parcels = ParcelManager.new()
		get_tree_root().add_child(_parcels)
		var lot := ZoneParcel.new()
		lot.id = &"lot_bm12"
		lot.assign_polygon(ZoneGeom.rect_polygon(Rect2(-20, -20, 40, 40)))
		_parcels.insert_parcel_at(0, lot)
	_host = Node3D.new()
	get_tree_root().add_child(_host)
	_restart()


## Everything in memory goes, as after quitting; only the disk remains.
func _restart() -> void:
	var standing: Array[BuildingInstance] = []
	if _lane != null and is_instance_valid(_lane):
		standing = _lane.registry.get_all()
		if _lane.get_builder() != null:
			_lane.get_builder().get_parent().free()
		_lane.free()
	_lane = BuildingRoot.new()
	_host.add_child(_lane)
	for instance in standing:
		_lane.registry.restore(instance)


func _end() -> void:
	if _lane.get_builder() != null:
		_lane.get_builder().get_parent().free()
	_lane.free()
	_lane = null
	_host.free()
	if _parcels != null:
		_parcels.free()
		_parcels = null
	CommandStack.clear()
	EconomyManager.reset()
	Ids.restore(_ids)
	GameState.district_uid = _uid


func _stand(blueprint: BuildingBlueprint, id: StringName = &"bld_bm12") -> BuildingInstance:
	var instance := BuildingInstance.new()
	instance.id = id
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	check_true(_lane.registry.add(instance), "the building stands")
	return instance


func _house(id: StringName = &"bp_bm12") -> BuildingBlueprint:
	var plan := BlockPlan.new()
	for row: Array in [[Rect2(0, 0, 8, 6), 1], [Rect2(8, 0, 5, 5), 2]]:
		var mass := BlockMass.make(row[0])
		mass["id"] = row[1]
		plan.masses.append(mass)
	plan.massed = true
	plan.name = "Test house"
	plan.rebuild_cells()
	return plan.compile(id)


func _plain() -> BuildingBlueprint:
	var out := _house(&"bp_bm12_plain")
	out.blocks = {}
	return out


func _drafts() -> Array[String]:
	var out: Array[String] = []
	var store := ServiceLocator.get_service(&"build_drafts") as BuildDraftStore
	for row in store.list():
		out.append(str(row["subject"]))
	return out


func _view(session: BlockSession = null) -> BlockBuilder:
	var builder := BlockBuilder.new()
	get_tree_root().add_child(builder)
	builder.size = Vector2(1600, 900)
	builder.open(session if session != null else _parts())
	return builder


func _parts() -> BlockSession:
	var session := BlockSession.new()
	session.load_blueprint(_house(), true)
	session.mark_opened(_house())
	session.select_mass(1)
	return session


func _screen(builder: BlockBuilder, point: Vector3) -> Vector2:
	return builder.camera.unproject_position(point) / builder._stretch()


func _top(builder: BlockBuilder) -> Vector3:
	return builder._handles.filter(func(h: Dictionary) -> bool: return h["kind"] == &"top")[0]["at"]


static func _press(builder: BlockBuilder, at: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT, down: bool = true) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = button
	event.pressed = down
	event.button_mask = (1 << (button - 1)) if down else 0
	builder._on_button(event)


static func _move(builder: BlockBuilder, at: Vector2, mask: int = MOUSE_BUTTON_MASK_LEFT, shift: bool = false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.relative = at - builder._mouse
	event.button_mask = mask
	event.shift_pressed = shift
	builder._on_motion(event)


static func _key(code: Key, ctrl: bool = false, shift: bool = false, echo: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	event.echo = echo
	return event


## Start raising the selected part by two storeys and leave the button down.
func _hold_raise(builder: BlockBuilder) -> void:
	var at := _top(builder)
	var from := _screen(builder, at)
	var to := _screen(builder, at + Vector3.UP * 6.0)
	_press(builder, from)
	_move(builder, to)


# --- history ------------------------------------------------------------------


func test_undo_returns_the_selection_with_the_plan() -> void:
	var session := _parts()
	check_false(session.undo(), "nothing to undo right after opening")
	session.set_mass(1, {"floors": 2})
	session.select_mass(2)
	session.remove_mass(2)
	check_eq(session.selected, 0, "the removed part is not selected")
	check_true(session.undo(), "undo the removal")
	check_eq(session.selected, 2, "the part is back and selected")
	check_true(session.undo(), "undo the storey")
	check_eq(session.selected, 1, "and the part that was raised")
	check_true(session.redo(), "redo")
	check_eq(int(session.plan.masses[0]["floors"]), 2, "raised again")


func test_only_real_changes_become_steps() -> void:
	var session := _parts()
	session.request_action(&"set_paint", {"value": &"paint_blue"})
	check_true(session.undo(), "a new default colour is a step")
	check_ne(session.plan.paint, &"paint_blue", "undone")
	check_true(session.redo(), "redo")
	session.undo()
	session.request_action(&"set_paint", {"value": session.plan.paint})
	check_true(bool(session.get_snapshot()["can_redo"]), "choosing the same colour again keeps redo")
	check_false(session.undo(), "and leaves no step")

	session.request_action(&"begin_stroke")
	for pitch in [40.0, 45.0, 50.0]:
		session.request_action(&"set_mass", {"key": "pitch", "value": pitch})
	check_false(session.undo(), "no undo inside a slider drag")
	session.request_action(&"end_stroke")
	check_true(session.undo(), "a slider drag is one step")
	check_almost(float(session.selected_mass()["pitch"]), BlockMass.PITCH_DEFAULT, 0.001, "back at its start")
	check_false(session.undo(), "only one")

	session.request_action(&"begin_stroke")
	session.request_action(&"set_mass", {"key": "pitch", "value": 50.0})
	session.request_action(&"set_mass", {"key": "pitch", "value": BlockMass.PITCH_DEFAULT})
	session.request_action(&"end_stroke")
	check_false(session.undo(), "a slider returned to its start leaves no step")
	check_true(session.redo(), "and keeps redo")


func test_history_holds_its_limit() -> void:
	var session := _parts()
	for i in BlockSession.MAX_HISTORY + 5:
		session.request_action(&"shuffle")
	var steps := 0
	while session.undo():
		steps += 1
	check_eq(steps, BlockSession.MAX_HISTORY, "120 steps")
	while session.redo():
		steps -= 1
	check_eq(steps, 0, "all of them redone")


func test_held_keys_repeat_only_history() -> void:
	var builder := _view()
	var session := builder.session
	var start := session.plan.to_dict()
	for floors in [2, 3, 4, 5]:
		session.set_mass(1, {"floors": floors})
	var end := session.plan.to_dict()
	builder.handle_key(_key(KEY_Z, true))
	for i in 6:
		builder.handle_key(_key(KEY_Z, true, false, true))
	check_eq(session.plan.to_dict(), start, "holding Ctrl+Z walks back to the start and stops")
	for i in 6:
		builder.handle_key(_key(KEY_Z, true, true, i > 0))
	check_eq(session.plan.to_dict(), end, "holding Ctrl+Shift+Z walks forward again")
	var saves := [0]
	session.save_requested.connect(func() -> void: saves[0] += 1)
	builder.handle_key(_key(KEY_D, true))
	builder.handle_key(_key(KEY_S, true))
	for i in 4:
		builder.handle_key(_key(KEY_D, true, false, true))
		builder.handle_key(_key(KEY_S, true, false, true))
	check_eq(session.plan.masses.size(), 3, "a held Ctrl+D copies once")
	check_eq(saves[0], 1, "a held Ctrl+S saves once")
	builder.free()


func test_typing_keeps_its_keys_and_is_committed_by_the_canvas() -> void:
	var builder := _view()
	var session := builder.session
	var field := LineEdit.new()
	get_tree_root().add_child(field)
	field.focus_exited.connect(func() -> void: session.request_action(&"rename", {"value": field.text}))
	session.set_mass(1, {"floors": 2})
	field.grab_focus()
	field.text = "Corner house"
	builder._input(_key(KEY_Z, true))
	builder._input(_key(KEY_ENTER))
	check_eq(int(session.plan.masses[0]["floors"]), 2, "Ctrl+Z in a text field is not the building's undo")
	check_true(builder.is_open(), "and Enter does not build")
	check_eq(session.plan.name, "Test house", "not renamed yet")
	_press(builder, Vector2(5, 5))
	_press(builder, Vector2(5, 5), MOUSE_BUTTON_LEFT, false)
	check_false(field.has_focus(), "a click on the canvas leaves the field")
	check_eq(session.plan.name, "Corner house", "and keeps the name")
	field.grab_focus()
	field.text = "Last name"
	builder.close()
	check_eq(session.plan.name, "Last name", "closing keeps a name still being typed")
	field.free()
	builder.free()


# --- held gestures ------------------------------------------------------------


func test_every_way_to_cancel_a_drag_leaves_nothing_behind() -> void:
	var builder := _view()
	var session := builder.session
	session.set_mass(2, {"floors": 2})
	session.undo()
	session.select_mass(1)
	var before := session.plan.to_dict()
	var ways := {
		"Esc": func() -> void: builder.handle_key(_key(KEY_ESCAPE)),
		"a right press": func() -> void: _press(builder, Vector2(700, 300), MOUSE_BUTTON_RIGHT),
		"application focus loss": func() -> void: builder.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT),
		"window focus loss": func() -> void: builder.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT),
		"a lost release": func() -> void: _move(builder, Vector2(710, 310), 0),
		"a dialog": func() -> void:
			GameState.play_state = GameState.PlayState.MODAL
			builder._process(0.016)
			GameState.play_state = GameState.PlayState.PLAYING,
	}
	for way: String in ways:
		_hold_raise(builder)
		check_true(builder.has_held_gesture() and builder._preview != null, "%s: a drag is held" % way)
		check_true(bool(session.gesture.get("held", false)), "%s: and published" % way)
		(ways[way] as Callable).call()
		check_false(builder.has_held_gesture(), "%s ends it" % way)
		check_true(session.gesture.is_empty() or not session.gesture["held"], "%s: nothing is held" % way)
		_press(builder, Vector2(700, 300), MOUSE_BUTTON_LEFT, false)
		_press(builder, Vector2(700, 300), MOUSE_BUTTON_RIGHT, false)
		check_eq(session.plan.to_dict(), before, "%s: the late release changes nothing" % way)
		check_true(builder._preview == null, "%s: the preview is gone" % way)
		check_eq(session.selected, 1, "%s: the selection stays" % way)
		check_true(bool(session.get_snapshot()["can_redo"]), "%s: redo survives" % way)
		check_true(builder.is_open(), "%s: the builder stays open" % way)

	# Pressing another part selects it; taking the press back returns the selection.
	var wing := _screen(builder, Vector3(10.5, 1.5, 0.0))
	_press(builder, wing)
	check_eq(session.selected, 2, "pressing selects")
	builder.cancel_gesture(&"focus_lost")
	check_eq(session.selected, 1, "cancelling returns the selection")

	_hold_raise(builder)
	builder.handle_key(_key(KEY_Z, true))
	builder.handle_key(_key(KEY_DELETE))
	check_eq(session.plan.to_dict(), before, "keys wait for the held drag")
	_press(builder, builder._mouse, MOUSE_BUTTON_LEFT, false)
	check_eq(int(session.plan.masses[0]["floors"]), 3, "which then commits")
	check_true(session.undo(), "as one step")
	check_eq(session.plan.to_dict(), before, "undone at once")
	builder.free()


func test_a_cancelled_stroke_is_as_if_it_never_began() -> void:
	var session := _parts()
	session.set_mass(1, {"floors": 2})
	session.undo()
	var before := session.plan.to_dict()
	session.begin_stroke()
	session.paint_at(session.plan.cells.keys()[0], 0)
	session.request_action(&"set_mass", {"key": "pitch", "value": 50.0})
	session.cancel_stroke()
	check_eq(session.plan.to_dict(), before, "the plan is back, parts and all")
	check_false(session.request_action(&"set_mass", {"key": "pitch", "value": 55.0}), "a slider still held is ignored")
	session.end_stroke()
	check_false(bool(session.get_snapshot()["can_undo"]), "no step")
	check_true(session.redo(), "redo survives")
	check_true(session.request_action(&"set_mass", {"key": "pitch", "value": 55.0}), "the next change works")


func test_shift_refines_a_drag_only() -> void:
	var builder := _view()
	var session := builder.session
	var side: Dictionary = builder._handles.filter(func(h: Dictionary) -> bool: return h["dir"] == 0)[0]
	var from := _screen(builder, side["at"])
	var to := _screen(builder, (side["at"] as Vector3) + Vector3(0, 0, -1.25))
	_press(builder, from)
	_move(builder, to, MOUSE_BUTTON_MASK_LEFT, true)
	check_almost(float(session.gesture["snap_m"]), 0.25, 0.001, "the finer step is published")
	_press(builder, to, MOUSE_BUTTON_LEFT, false)
	check_almost(float(session.selected_mass()["d"]), 7.25, 0.001, "a quarter-metre depth")
	check_true(session.blueprint().validate(), "still a valid building")
	_move(builder, to, 0, true)
	check_almost(session.snap_m, 0.5, 0.001, "hovering with Shift changes nothing")
	builder.free()


func test_buttons_match_the_district_camera() -> void:
	var builder := _view()
	var centre := Vector2(800, 450)
	builder._mouse = centre
	var yaw := builder.yaw
	var target := builder.target
	_press(builder, centre, MOUSE_BUTTON_MIDDLE)
	_move(builder, centre + Vector2(40, 0), MOUSE_BUTTON_MASK_MIDDLE)
	_press(builder, centre + Vector2(40, 0), MOUSE_BUTTON_MIDDLE, false)
	check_almost(rad_to_deg(builder.yaw - yaw), 10.0, 0.01, "middle drag turns a quarter degree a pixel")
	check_true(builder.target.is_equal_approx(target), "about the centre")

	yaw = builder.yaw
	var plan := builder.session.plan.to_dict()
	var ground := _screen(builder, Vector3(4, 0, -5))
	var held: Vector3 = builder._pick_at(ground)["point"]
	builder._mouse = ground
	_press(builder, ground, MOUSE_BUTTON_RIGHT)
	_move(builder, ground + Vector2(60, 25), MOUSE_BUTTON_MASK_RIGHT)
	check_almost(builder.yaw, yaw, 0.0001, "right drag does not turn")
	check_true(_screen(builder, held).distance_to(ground + Vector2(60, 25)) < 1.0, "the grabbed ground follows the pointer")
	_press(builder, ground + Vector2(60, 25), MOUSE_BUTTON_RIGHT, false)
	check_eq(builder.session.plan.to_dict(), plan, "and changes no wall")

	var spot := _screen(builder, Vector3(2, 0, -4))
	builder._mouse = spot
	var under: Vector3 = builder._pick_at(spot)["point"]
	var distance := builder.distance
	_press(builder, spot, MOUSE_BUTTON_WHEEL_UP)
	check_almost(builder.distance, distance * 0.88, 0.001, "one notch in")
	check_true(_screen(builder, under).distance_to(spot) < 1.0, "zooming keeps the point under the pointer")
	EventBus.setting_changed.emit(&"controls/zoom_to_cursor", false)
	target = builder.target
	_press(builder, spot, MOUSE_BUTTON_WHEEL_DOWN)
	check_true(builder.target.is_equal_approx(target), "or the centre when that is chosen")

	EventBus.setting_changed.emit(&"controls/orbit_cursor", true)
	spot = _screen(builder, Vector3(2, 0, -4))
	under = builder._pick_at(spot)["point"]
	builder._mouse = spot
	_press(builder, spot, MOUSE_BUTTON_MIDDLE)
	_move(builder, spot + Vector2(50, 20), MOUSE_BUTTON_MASK_MIDDLE)
	check_true(_screen(builder, under).distance_to(spot) < 1.0, "a pointer pivot stays put while turning")
	_press(builder, spot, MOUSE_BUTTON_MIDDLE, false)

	builder.session.select_mass(2)
	builder.handle_key(_key(KEY_F))
	check_almost(builder.target.x, 10.5, 0.01, "F looks at the selected part")
	builder.handle_key(_key(KEY_HOME))
	check_almost(builder.target.x, 6.5, 0.01, "Home at the whole building")
	EventBus.setting_changed.emit(&"controls/zoom_to_cursor", true)
	EventBus.setting_changed.emit(&"controls/orbit_cursor", false)
	builder.free()


# --- what may be overwritten --------------------------------------------------


func test_enter_without_a_build_button_does_nothing() -> void:
	_begin()
	var builder := _lane.open_builder(null, &"", true)
	var session := builder.session
	var saved := BlueprintLibrary.list_user().size()
	var said: Array[String] = []
	session.message_posted.connect(func(text: String) -> void: said.append(text))
	session.set_mass(1, {"floors": 2})
	builder.handle_key(_key(KEY_ENTER))
	check_eq(BlueprintLibrary.list_user().size(), saved, "Enter in the title's builder saves nothing")
	check_true(builder.is_open() and said.size() == 1, "it says why and stays open")
	check_false(bool(session.get_snapshot()["can_build"]), "the HUD hears the same")
	_end()


func test_an_authored_shell_is_never_replaced_by_blocks() -> void:
	_begin()
	var source := (load(AUTHORED) as BuildingBlueprint).duplicate_blueprint()
	var instance := _stand(source)
	var before := instance.blueprint.to_dict()
	var revision := instance.revision

	var builder := _lane.open_builder(instance)
	_lane._on_builder_build(builder.session)
	check_true(_lane._commit_on_site(builder.session, builder.session.blueprint(), "Apply"), "an untouched Apply is accepted")
	check_eq(instance.blueprint.to_dict(), before, "and leaves the shell exactly as it was")

	builder.session.set_mass(builder.session.selected, {"floors": 4})
	builder.session.request_action(&"build")
	_lane._on_builder_build(builder.session)
	_lane._on_builder_build(builder.session)
	check_eq(instance.blueprint.to_dict(), before, "a changed one is refused, however often it is pressed")
	check_eq(instance.revision, revision, "the building was not touched")
	check_eq(EconomyManager.get_balance_cents(), FUNDS, "nothing charged")
	check_false(CommandStack.can_undo(), "nothing in the city's history")
	check_eq(builder.session.get_snapshot()["source_kind"], &"authored", "the HUD can offer Fine-tune")

	# In the library: Save writes a copy, the detailed design keeps its file.
	check_eq(BlueprintLibrary.save_user(source), OK, "the original is in My designs")
	var files := BlueprintLibrary.list_user().size()
	check_true(_lane._on_builder_save(builder.session), "Save works")
	check_eq(BlueprintLibrary.list_user().size(), files + 1, "as another design")
	check_true(BlueprintLibrary.load_blueprint(source.id).has_authoring(), "the original keeps its record")
	check_true(_lane._on_builder_save(builder.session), "saving again")
	check_eq(BlueprintLibrary.list_user().size(), files + 1, "updates the copy")
	var copy := builder.session.library_id()
	check_eq(builder.session.saved_state(), &"saved", "the copy is current")
	builder.close()

	builder = _lane.open_builder()
	check_true(builder.session.load_design(source.id), "opened from the shelf")
	check_true(builder.session.untouched_original() != null, "Fine-tune would open the original")
	builder.session.set_mass(builder.session.selected, {"floors": 5})
	check_true(_lane._on_builder_save(builder.session), "saved from there")
	check_true(BlueprintLibrary.load_blueprint(source.id).has_authoring(), "the original still keeps its record")
	for id: StringName in [source.id, copy, builder.session.library_id()]:
		BlueprintLibrary.delete_user(id)
	_end()


func test_a_plain_shell_asks_before_its_windows_are_rebuilt() -> void:
	_begin()
	var instance := _stand(_plain())
	var before := instance.blueprint.to_dict()
	var builder := _lane.open_builder(instance)
	var session := builder.session
	check_eq(session.source_kind, &"plain", "known for what it is")
	check_true(_lane._commit_on_site(session, session.blueprint(), "Apply"), "untouched")
	check_eq(instance.blueprint.to_dict(), before, "is a no-op")
	session.set_mass(1, {"floors": 2})
	session.request_action(&"build")
	check_true(builder.is_open(), "the first press only warns")
	check_eq(instance.blueprint.to_dict(), before, "nothing changed")
	session.request_action(&"build")
	if builder.is_open():
		session.request_action(&"build") # a lot warning has its own press
	check_false(builder.is_open(), "the second applies")
	check_false(_lane.registry.get_instance(instance.id).blueprint.blocks.is_empty(), "now made of blocks")
	_end()


func test_save_updates_only_its_own_design() -> void:
	_begin()
	var instance := _stand(_house(&"bp_bm12_mine"))
	BlueprintLibrary.save_user(instance.blueprint)
	var stored := BlueprintLibrary.load_blueprint(&"bp_bm12_mine").to_dict()
	var builder := _lane.open_builder(instance)
	builder.session.set_mass(1, {"floors": 3})
	check_true(_lane._on_builder_save(builder.session), "saved from the standing building")
	check_eq(BlueprintLibrary.load_blueprint(&"bp_bm12_mine").to_dict(), stored, "the template it came from is untouched")
	check_eq(builder.session.applied_state(), &"changed", "saving is not applying")
	check_eq(int(instance.blueprint.storeys()), 1, "the building still stands as it was")
	BlueprintLibrary.delete_user(builder.session.library_id())
	builder.close()

	builder = _lane.open_builder()
	check_true(builder.session.load_design(&"bp_bm12_mine"), "the player's own blocks")
	check_eq(builder.session.saved_state(), &"saved", "open as saved")
	builder.session.set_mass(1, {"floors": 2})
	check_eq(builder.session.saved_state(), &"changed", "then differ")
	check_true(_lane._on_builder_save(builder.session), "Save")
	check_eq(BlueprintLibrary.load_blueprint(&"bp_bm12_mine").storeys(), 2, "updates that design in place")
	BlueprintLibrary.delete_user(&"bp_bm12_mine")
	_end()


# --- drafts -------------------------------------------------------------------


func test_a_standing_building_keeps_unapplied_work_across_a_restart() -> void:
	_begin()
	var instance := _stand(_house())
	var standing := instance.blueprint.to_dict()
	var builder := _lane.open_builder(instance)
	var session := builder.session
	session.set_mass(2, {"floors": 3})
	session.select_mass(2)
	check_eq(session.get_snapshot()["draft_state"], &"pending", "a step waits to be written")
	var drawn := session.plan.to_dict()
	session.request_action(&"close")
	check_false(builder.is_open(), "closing does not ask twice")
	check_eq(_drafts(), ["instance:bld_bm12"] as Array[String], "the work is on disk")
	check_eq(instance.blueprint.to_dict(), standing, "the building is as it was")
	check_eq(EconomyManager.get_balance_cents(), FUNDS, "nothing was charged")

	_restart()
	instance = _lane.registry.get_instance(&"bld_bm12")
	builder = _lane.open_builder(instance)
	session = builder.session
	check_eq(session.plan.to_dict(), drawn, "the draft is back")
	check_eq(session.selected, 2, "with its part selected")
	check_eq(session.get_snapshot()["recovery"]["state"], &"restored", "and the HUD can say so")
	check_eq(instance.blueprint.to_dict(), standing, "still not applied")
	check_true(session.undo(), "undo")
	check_false(session.dirty, "shows the building as it stands")
	check_true(session.redo(), "redo")

	session.request_action(&"build")
	if builder.is_open():
		session.request_action(&"build")
	check_false(builder.is_open(), "applied")
	check_eq(instance.blueprint.storeys(), 3, "the building changed")
	var paid := FUNDS - EconomyManager.get_balance_cents()
	check_true(paid > 0, "one charge")
	check_eq(_drafts(), [] as Array[String], "the draft is gone")
	check_true(CommandStack.undo(), "one undo")
	check_false(CommandStack.can_undo(), "and only one")
	check_eq(EconomyManager.get_balance_cents(), FUNDS, "refunds it exactly")
	check_eq(instance.blueprint.to_dict(), standing, "and restores the building")
	_end()


func test_a_draft_for_a_changed_building_is_offered_not_applied() -> void:
	_begin()
	var instance := _stand(_house())
	var builder := _lane.open_builder(instance)
	builder.session.set_mass(1, {"floors": 4})
	var drawn: Array = builder.session.plan.masses.duplicate(true)
	builder.close()
	instance.transform.origin.x += 3.0
	builder = _lane.open_builder(instance)
	var session := builder.session
	check_eq(session.get_snapshot()["recovery"]["state"], &"stale", "it says the draft no longer fits")
	check_false(session.dirty, "and shows the building as it stands")
	var rows := session.list_designs().filter(func(row: Dictionary) -> bool: return row["group"] == "Unfinished")
	check_eq(rows.size(), 1, "the shelf offers it")
	session.set_mass(1, {"floors": 2})
	builder.close()

	builder = _lane.open_builder()
	session = builder.session
	if not rows.is_empty():
		check_true(session.load_design(rows[0]["id"]), "opened as a new design")
	check_eq(session.plan.masses, drawn, "with every part")
	check_eq(session.mode, &"new", "of its own")
	check_true(_drafts().has("instance:bld_bm12"), "the newer draft of the building is still there")
	check_false(_drafts().any(func(subject: String) -> bool: return subject.begins_with("design:kept-")), "listed once")
	_end()


func test_a_new_design_survives_templates_and_a_restart() -> void:
	_begin()
	var builder := _lane.open_builder()
	var session := builder.session
	session.set_mass(1, {"floors": 5})
	var drawn := session.plan.to_dict()
	check_true(session.load_design(&"stock_terrace_porch") or session.load_design(BlueprintLibrary.list_all()[0].id), "a template replaces it")
	var replaced := session.plan.to_dict()
	check_true(session.undo(), "undo")
	check_eq(session.plan.to_dict(), drawn, "brings it back")
	session.redo()
	builder.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check_true(_drafts().has("design:new"), "losing focus writes the draft")
	_restart()
	session = _lane.open_builder().session
	check_eq(session.plan.to_dict(), replaced, "the design in hand is back")
	var rows := session.list_designs().filter(func(row: Dictionary) -> bool: return row["group"] == "Unfinished")
	check_eq(rows.size(), 1, "and the one it replaced is on the shelf")
	if rows.size() == 1:
		session.load_design(rows[0]["id"])
		check_eq(session.plan.to_dict(), drawn, "whole")
	session.request_action(&"discard_draft")
	check_false(_drafts().has("design:new"), "discarding deletes the draft")
	check_true(session.undo(), "and can still be undone")
	check_eq(session.plan.to_dict(), drawn, "within the session")
	_end()


func test_the_title_builder_and_a_district_keep_separate_drafts() -> void:
	_begin()
	var store := ServiceLocator.get_service(&"build_drafts") as BuildDraftStore
	store.discard(&"blocks", "design:new", BuildDraftStore.SCOPE_LIBRARY)
	var builder := _lane.open_builder(null, &"", true)
	builder.session.request_action(&"rename", {"value": "Title house"})
	builder.close()
	builder = _lane.open_builder()
	check_ne(builder.session.plan.name, "Title house", "the district starts its own")
	builder.close()
	_restart()
	builder = _lane.open_builder(null, &"", true)
	check_eq(builder.session.plan.name, "Title house", "the title screen finds its own again")
	store.discard(&"blocks", "design:new", BuildDraftStore.SCOPE_LIBRARY)
	builder.session.draft_subject = ""
	_end()


func test_building_on_a_lot_uses_up_its_draft_and_undoes_once() -> void:
	_begin(true)
	var builder := _lane.open_builder(null, &"lot_bm12")
	var session := builder.session
	session.set_mass(1, {"floors": 2})
	builder.close()
	check_eq(_drafts(), ["lot:lot_bm12"] as Array[String], "the lot's draft")
	_restart()
	builder = _lane.open_builder(null, &"lot_bm12")
	session = builder.session
	check_eq(int(session.plan.masses[0]["floors"]), 2, "is back after a restart")
	var saved := BlueprintLibrary.list_user().size()
	if session.site.is_empty():
		# Headless there is no world to stand in, so give it the site the lot offers.
		session.site = BlockLotSite.for_lot(session.blueprint(), &"lot_bm12", _lane.registry)
	for i in 3:
		if builder.is_open():
			session.request_action(&"build") # a lot warning takes a second press
	check_eq(_lane.registry.get_all().size(), 1, "built once")
	check_true(EconomyManager.get_balance_cents() < FUNDS, "and charged")
	check_false(_drafts().has("lot:lot_bm12"), "its draft is used up")
	check_true(BlueprintLibrary.list_user().size() <= saved + 1, "at most one new design in the library")
	check_true(CommandStack.undo(), "one undo")
	check_false(CommandStack.can_undo(), "only one")
	check_eq(EconomyManager.get_balance_cents(), FUNDS, "refunds it")
	if session.library_id() != &"":
		BlueprintLibrary.delete_user(session.library_id())
	_end()


func test_placing_a_free_design_uses_up_its_draft() -> void:
	_begin()
	var builder := _lane.open_builder()
	var session := builder.session
	session.set_mass(1, {"floors": 2})
	session.request_action(&"build")
	check_false(builder.is_open(), "Build it hands over to the placement tool")
	check_true(_drafts().has("design:new"), "the draft waits until something is built")
	_stand(_house(), &"bld_other")
	check_true(_drafts().has("design:new"), "another building does not count")
	_stand(_lane.place_tool.blueprint, &"bld_placed")
	check_false(_drafts().has("design:new"), "placing the design does")
	ToolService.deactivate()
	BlueprintLibrary.delete_user(session.library_id())
	_end()


func test_a_failed_write_is_never_silent() -> void:
	_begin()
	var instance := _stand(_house())
	var builder := _lane.open_builder(instance)
	var session := builder.session
	session.set_mass(1, {"floors": 2})
	session.draft_scope = "not a scope/.."
	session.request_action(&"close")
	check_eq(session.draft_state, &"failed", "the write failed")
	check_true(builder.is_open(), "closing says so first")
	session.request_action(&"close")
	check_false(builder.is_open(), "and then leaves")
	check_true(_lane._drafts.has_draft(session.draft_scope, session.draft_subject), "the work is still in memory")
	_end()
