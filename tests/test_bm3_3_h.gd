extends "res://tests/TestCase.gd"
## BM3.3 (lane H): manipulation controls, measurements, placement choices and the
## camera pivot cards in Settings.

const Readout := preload("res://ui/build_mode/bm3_3_h/gesture_readout.gd")
const Pivots := preload("res://ui/build_mode/bm1_4_h/pivot_preferences.gd")

var _hud: BlockBuilderHud = null


## Publishes BM3.1's keys, so each state can be set directly.
class FakeSession:
	extends RefCounted
	signal changed()
	signal message_posted(text: String)
	signal gesture_changed(gesture: Dictionary)
	signal step_made()

	var state: Dictionary = {}
	var message_level: StringName = &"info"
	var actions: Array = []

	func get_snapshot() -> Dictionary:
		return state.duplicate(true)

	func request_action(action: StringName, payload: Dictionary = {}) -> bool:
		actions.append([action, payload])
		return true

	func list_designs() -> Array[Dictionary]:
		return []

	func last() -> Array:
		return [] if actions.is_empty() else actions.back()


func _state(extra: Dictionary = {}) -> Dictionary:
	var part := {"id": 1, "shape": "box", "w": 8.0, "d": 6.0, "floors": 2, "roof": "gable"}
	var state := {
		"tool": &"select", "name": "Cottage", "mode": &"new", "primary_label": "Build it",
		"can_build": true, "floors": 2, "size": Vector2(8, 6), "cost_cents": 1200000,
		"selected": part, "selected_id": 1, "hint": "Click a part.", "snap_m": 0.5,
		"styles": [], "roofs": [], "windows": [], "materials": [], "paints": [], "roof_colors": [],
		"decor_items": [],
		"selection": [1] as Array[int], "grouped": false,
		"area": {"x": -4.0, "z": -3.0, "w": 8.0, "d": 6.0, "height": 6.0},
		"cut": {}, "cuts": 0, "overhang": 0.3, "overhang_min": 0.0, "overhang_max": 1.0,
		"repeat": false, "cut_floors": 0, "place_as": &"extension", "can": {},
	}
	state.merge(extra, true)
	return state


func _bind(extra: Dictionary = {}) -> FakeSession:
	_free_hud()
	DirAccess.make_dir_recursive_absolute(session_dir("bm33"))
	Pivots.path = session_dir("bm33") + "/settings.cfg"
	var session := FakeSession.new()
	session.state = _state(extra)
	_hud = BlockBuilderHud.new()
	get_tree_root().add_child(_hud)
	check_true(_hud.bind_session(session), "the toolbar binds the session")
	return session


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.get_parent().remove_child(_hud)
		_hud.free()
	_hud = null


func _update(session: FakeSession, extra: Dictionary) -> void:
	session.state.merge(extra, true)
	session.changed.emit()


func test_a_resize_reads_signed_dimensions_and_the_projected_price() -> void:
	var session := _bind()
	session.gesture_changed.emit({"kind": &"resize", "held": true, "ok": true, "at": Vector2(500, 300),
		"size": Vector2(9.5, 5.5), "floors": 2, "delta": Vector2(1.5, -0.5), "floors_delta": 0,
		"cost_cents": 1500000, "cost_delta_cents": 300000, "guides": [{"from": Vector2.ZERO, "to": Vector2.ONE}]})
	check_true(_hud._readout.visible, "the measurements show beside the pointer")
	var text := _hud._readout.body.text
	for wanted in ["Width 9.5 m (+1.5)", "Depth 5.5 m (−0.5)", "Storeys 2 (±0)",
			"Shell " + HudFormat.format_money_whole(1500000), "+" + HudFormat.format_money_whole(300000), "Aligned on 1 line"]:
		check_true(text.contains(wanted), "%s is read out: %s" % [wanted, text])
	check_false(_hud._info.text.contains("9.5"), "the status line does not repeat the numbers")
	session.gesture_changed.emit({})
	check_false(_hud._readout.visible, "a cancelled drag leaves no readout")
	check_true(_hud._info.text.contains("8.0 × 6.0 m"), "the standing size returns")
	_free_hud()


func test_copy_pitch_overhang_and_move_are_named() -> void:
	var session := _bind()
	var base := {"held": true, "ok": true, "at": Vector2(10, 10), "size": Vector2(8, 6), "floors": 2}
	session.gesture_changed.emit(base.merged({"kind": &"move", "copy": true, "offset": Vector2(2, -1)}))
	check_eq(_hud._readout.heading.text, Readout.COPY_HEADING, "copy mode is apparent")
	check_true(_hud._readout.body.text.contains("+2.0 m") and _hud._readout.body.text.contains("−1.0 m"), "the offset is signed")
	check_true(_hud._info.text.begins_with("Copying"), "and the status line says so")
	check_true(Rect2(Vector2.ZERO, _hud._root.size).encloses(Rect2(_hud._readout.position, _hud._readout.size)),
		"near a corner the readout stays on screen")
	session.gesture_changed.emit(base.merged({"kind": &"pitch", "pitch": 42.0}))
	check_true(_hud._readout.body.text.contains("42°"), "pitch is read in degrees")
	session.gesture_changed.emit(base.merged({"kind": &"overhang", "overhang": 0.4}))
	check_true(_hud._readout.body.text.contains("0.40 m"), "overhang in metres")
	session.gesture_changed.emit({"kind": &"aim", "held": false, "ok": true, "size": Vector2(4, 4)})
	check_false(_hud._readout.visible, "hovering is not a measurement")
	session.gesture_changed.emit(base.merged({"kind": &"paint", "delta": Vector2.ZERO, "floors_delta": 0}))
	check_false(_hud._readout.visible, "painting has nothing to measure")
	session.gesture_changed.emit(base.merged({"kind": &"draw", "delta": Vector2.ZERO, "floors_delta": 0}))
	check_false(_hud._readout.body.text.contains("±0"), "a new shape has no difference to report")
	_free_hud()


func test_typed_sizes_send_exact_actions_and_never_hit_a_later_selection() -> void:
	var session := _bind()
	_hud.show_tab(&"shape")
	var shape := _hud._shape
	shape.width.line.grab_focus()
	shape.width.line.text = "10,5"
	shape.width.line.release_focus()
	check_eq(session.last(), [&"set_area", {"w": 10.5}], "a typed width is sent once committed")
	shape.depth.up.pressed.emit()
	check_eq(session.last(), [&"set_area", {"d": 6.5}], "the step button is the mouse way")
	var count := session.actions.size()
	shape.width.line.grab_focus()
	shape.width.line.text = "3"
	_update(session, {"selected_id": 2, "selected": {"id": 2, "w": 4.0, "d": 4.0, "floors": 1},
		"area": {"x": 0.0, "z": 0.0, "w": 4.0, "d": 4.0}})
	shape.width.line.release_focus()
	check_eq(session.actions.size(), count, "text typed for one part never resizes another")
	check_eq(shape.width.line.text, "4.0", "the field shows the new part")
	shape.width.line.grab_focus()
	shape.width.line.text = "abc"
	shape.width.line.release_focus()
	check_eq(session.actions.size(), count, "nonsense sends nothing")
	_free_hud()


func test_copies_mirroring_grouping_and_refusals() -> void:
	var session := _bind()
	var shape := _hud._shape
	check_false(shape.group.visible, "one part has nothing to group with")
	check_false(_hud._copy.visible, "one way to copy, on the Shape page")
	shape.copies.up.pressed.emit()
	shape.copy_buttons[1].pressed.emit()
	check_eq(session.last(), [&"duplicate_mass", {"count": 2, "dir": 1}], "two copies to the right")
	shape.twin.button_pressed = true
	shape.mirror_x.pressed.emit()
	check_eq(session.last(), [&"mirror", {"axis": &"x", "copy": true}], "a mirrored twin")
	_update(session, {"selection": [1, 2] as Array[int], "can": {"mirror": "Parts would overlap."}})
	check_true(shape.group.visible and shape.group.text == "Group", "two parts can be grouped")
	check_true(shape.mirror_x.disabled and shape.reasons.text == "Parts would overlap.", "a refusal is written out once")
	shape.group.pressed.emit()
	check_eq(session.last(), [&"group", {}], "group")
	_update(session, {"grouped": true})
	check_eq(shape.group.text, "Ungroup", "a group can be taken apart")
	_free_hud()


func test_a_cut_out_has_its_own_page_and_the_carve_tool_is_offered() -> void:
	var session := _bind()
	check_true((_hud._tool_buttons[&"cut"] as Button).visible, "carving is on the rail")
	(_hud._tool_buttons[&"cut"] as Button).pressed.emit()
	check_eq(session.last(), [&"set_tool", {"value": &"cut"}], "it arms the cut tool")
	_update(session, {"cuts": 1, "cut": {"id": 7, "part": 1, "x": 1.0, "z": 0.0, "w": 2.0, "d": 1.5,
		"base": 0, "floors": 2, "roof": &"flat"}})
	var shape := _hud._shape
	check_eq(_hud._tab, &"shape", "picking a cut-out opens its page")
	check_true(shape.cut_box.visible and not shape.part_box.visible, "only the cut-out's numbers")
	check_true(_hud._part_title.text.begins_with("Cut-out") and _hud._part_title.text.contains("2.0 × 1.5"), "titled")
	check_false(_hud._storeys.visible, "the part's storey buttons step aside")
	shape.cut_base.up.pressed.emit()
	check_eq(session.last(), [&"set_cut", {"base": 1}], "storeys count from one on screen")
	shape.cut_roof.item_selected.emit(2)
	check_eq(session.last(), [&"set_cut", {"roof": &"parapet"}], "the floor of the cut-out")
	_update(session, {"cut": {}})
	shape.overhang.up.pressed.emit()
	check_eq(session.last(), [&"set_mass", {"key": "overhang", "value": 0.4}], "exact eaves")
	_update(session, {"overhang": -1.0})
	check_false(shape.eaves.visible, "a level roof has no eaves to type")
	_free_hud()


## The same controls against BM3.1's own session: the numbers change the plan.
func test_the_real_session_takes_the_panel_and_typing_keeps_map_keys() -> void:
	_free_hud()
	DirAccess.make_dir_recursive_absolute(session_dir("bm33"))
	Pivots.path = session_dir("bm33") + "/settings.cfg"
	var session := BlockSession.new()
	session.new_building()
	_hud = BlockBuilderHud.new()
	get_tree_root().add_child(_hud)
	check_true(_hud.bind_session(session), "the toolbar binds the builder's session")
	session.select_mass(int(session.plan.masses[0]["id"]))
	session.changed.emit()
	var shape := _hud._shape
	check_true((_hud._tabs[&"shape"][0] as Button).visible, "the session offers shaping")
	check_true((_hud._tool_buttons[&"cut"] as Button).visible, "and carving")
	_hud.show_tab(&"shape")
	var width := float(session.selected_area()["w"])
	shape.width.up.pressed.emit()
	check_eq(float(session.selected_area()["w"]), width + 0.5, "a step widens the part")
	shape.depth.line.grab_focus()
	var typed := shape.depth.line
	check_true(_hud.get_viewport().gui_get_focus_owner() == typed and typed is LineEdit,
		"the builder leaves every key to this field")
	typed.text = "7.5"
	typed.release_focus()
	check_eq(float(session.selected_area()["d"]), 7.5, "the typed depth is the depth")
	shape.copy_buttons[1].pressed.emit()
	check_eq(session.plan.masses.size(), 2, "one aligned copy")
	session.request_action(&"set_tool", {"value": &"cut"})
	check_true(_hud._placing.options.visible and _hud._placing.depth.visible, "cut options show")
	_hud._placing.depth.item_selected.emit(2)
	check_eq(session.cut_floors, 2, "the cut takes two storeys")
	session.request_action(&"set_tool", {"value": &"select"})
	var area := session.selected_area()
	check_true(session.carve(Rect2(float(area["x"]) + 1.0, float(area["z"]) + 1.0, 2.0, 2.0), 0, 1),
		"the builder cuts a courtyard")
	check_true(shape.cut_box.visible and _hud._tab == &"shape", "the new cut-out has its page")
	shape.cut_width.up.pressed.emit()
	check_eq(float(session.cut_box().get("w", 0.0)), 2.5, "a step widens the cut-out")
	_hud._delete.pressed.emit()
	check_eq(session.plan.to_dict().get("cuts", []).size() + session.cut_box().size(), 0, "Fill in builds it up again")
	session.set_gesture({"kind": &"resize", "held": true, "ok": true, "size": Vector2(9, 7), "at": Vector2(400, 300),
		"delta": Vector2(0.5, 0), "floors_delta": 0})
	check_true(_hud._readout.visible, "a real gesture is measured")
	session.set_gesture({})
	check_false(_hud._readout.visible, "and cleared")
	_free_hud()


func test_extension_or_detached_and_a_blocked_accessory() -> void:
	var session := _bind({"tool": &"box"})
	var bar := _hud._placing
	check_true(bar.options.visible and bar.extension.button_pressed, "the choice is explicit while placing")
	bar.accessory.pressed.emit()
	check_eq(session.last(), [&"set_place_as", {"value": &"accessory"}], "detached is chosen")
	bar.repeat.button_pressed = true
	bar.repeat.pressed.emit()
	check_eq(session.last(), [&"set_repeat", {"value": true}], "repeat placement")
	_update(session, {"can": {"add_accessory": "A lot has one main building."}})
	check_true(bar.accessory.disabled, "a blocked accessory cannot be chosen")
	check_true(bar.reason.visible and (bar.reason.get_node("Text") as Label).text.contains("one main building"),
		"and the reason is on screen")
	_update(session, {"can": {}})
	check_false(bar.accessory.disabled or bar.reason.visible, "a valid choice clears it")
	_update(session, {"tool": &"select"})
	check_false(bar.visible, "nothing to place, no row")
	_update(session, {"structures": [
		{"key": &"a", "name": "House", "active": false, "role": &"primary", "ok": true, "reason": ""},
		{"key": &"b", "name": "Garage", "active": true, "role": &"accessory", "ok": false, "reason": "The garage is outside the lot."},
	]})
	check_true(bar.visible and bar.structures.visible and bar.remove.visible, "two buildings are listed")
	check_true((bar.reason.get_node("Text") as Label).text.contains("outside the lot"), "with what blocks")
	(bar.structure_buttons[&"a"] as Button).pressed.emit()
	check_eq(session.last(), [&"select_structure", {"value": &"a"}], "pick the house")
	bar.remove.pressed.emit()
	check_eq(session.last(), [&"remove_structure", {"value": &"b"}], "remove the garage")
	_update(session, {"structures": [{"key": &"a", "name": "House", "active": true, "role": &"primary", "ok": true}]})
	check_true(bar.visible and bar.add.visible and not bar.structures.visible, "one building needs no list, only the way to add")
	bar.add.pressed.emit()
	check_eq(session.last(), [&"add_accessory", {}], "a detached building in one press")
	_update(session, {"can": {"add_accessory": "The lot is full."}})
	check_true(bar.add.disabled and bar.add.tooltip_text == "The lot is full.", "refused, with why")
	_update(session, {"tool": &"box"})
	check_false(bar.add.visible, "the shape tools offer the toggle instead")
	_free_hud()


func test_a_refusal_is_written_once_and_a_tick_never_sits_over_one() -> void:
	var session := _bind({"site_status": {"charge_cents": 100, "status": &"ok", "text": "Fits this lot."}})
	check_true(_hud._site.visible, "a fitting lot is ticked")
	session.message_posted.emit("A detached building stands apart.")
	check_true(_hud._message.visible and not _hud._site.visible, "no tick above a refusal")
	var drag := {"kind": &"draw", "held": true, "ok": false, "reason": "A detached building stands apart.",
		"at": Vector2(300, 300), "size": Vector2(4, 4), "floors": 1}
	session.gesture_changed.emit(drag)
	check_true(_hud._blocked.visible and not _hud._message.visible and not _hud._site.visible,
		"while dragging it is beside the pointer only")
	session.gesture_changed.emit({})
	check_true(_hud._message.visible, "then in the bar")
	_hud._process(10.0)
	check_true(_hud._site.visible and not _hud._message.visible, "the tick returns")
	_update(session, {"tool": &"box", "can": {"add_accessory": "A lot has one main building."}})
	check_false(_hud._site.visible, "nor above a refused detached building")
	_update(session, {"can": {}, "site_status": {"charge_cents": 0, "status": &"blocked", "text": "Garage: outside."},
		"structures": [{"key": 0, "name": "House", "active": true, "role": &"primary", "ok": true, "reason": ""},
			{"key": 1, "name": "Garage", "active": false, "role": &"accessory", "ok": false, "reason": "outside."}]})
	check_true(_hud._site.visible and not _hud._placing.reason.visible, "the lot line and the building line are one")
	var cross := _hud._placing.structure_buttons[1] as Button
	check_true(cross.icon != null and cross.get_theme_color("icon_normal_color") != Tokens.PEARL_0, "the cross can be seen")
	_free_hud()


func test_a_refusal_goes_with_the_next_edit_selection_or_undo() -> void:
	var session := _bind()
	session.message_level = &"warning"
	session.message_posted.emit("That space is already built.")
	_update(session, {"hint": "Still the same selection."})
	check_true(_hud._message.visible, "a mere refresh keeps it")
	session.step_made.emit()
	check_false(_hud._message.visible, "an edit or an undo takes it down")
	session.message_posted.emit("That space is already built.")
	_update(session, {"selected_id": 2, "selection": [2] as Array[int]})
	check_false(_hud._message.visible, "so does another selection")
	session.message_level = &"success"
	session.message_posted.emit("Saved to My designs.")
	session.step_made.emit()
	check_true(_hud._message.visible, "good news stays")
	# The builder's own refusal, edit and undo.
	_free_hud()
	DirAccess.make_dir_recursive_absolute(session_dir("bm33"))
	var real := BlockSession.new()
	real.new_building()
	_hud = BlockBuilderHud.new()
	get_tree_root().add_child(_hud)
	check_true(_hud.bind_session(real), "binds")
	real.select_mass(int(real.plan.masses[0]["id"]))
	var refuse := func() -> void: real.say("That space is already built.", &"warning")
	refuse.call()
	check_true(real.request_action(&"set_area", {"w": float(real.selected_area()["w"]) + 0.5}), "an edit that works")
	check_false(_hud._message.visible, "clears the refusal")
	refuse.call()
	check_true(real.undo(), "undo")
	check_false(_hud._message.visible, "clears it too")
	_free_hud()


func test_a_session_without_the_new_keys_keeps_the_old_panel() -> void:
	var session := _bind()
	for key in ["can", "area", "cuts", "repeat", "place_as"]:
		session.state.erase(key)
	session.changed.emit()
	check_false((_hud._tabs[&"shape"][0] as Button).visible, "no Shape tab")
	check_false((_hud._tool_buttons[&"cut"] as Button).visible, "no carving")
	check_true(_hud._copy.visible, "Copy stays")
	_free_hud()


func test_settings_offers_both_camera_pivots() -> void:
	DirAccess.make_dir_recursive_absolute(session_dir("bm33"))
	Pivots.path = session_dir("bm33") + "/pivots.cfg"
	check_true(FlyoutContent.apply_setting_control(&"camera_zoom_pivot", false), "zoom pivot is written")
	check_true(FlyoutContent.apply_setting_control(&"camera_orbit_pivot", true), "orbit pivot is written")
	check_false(FlyoutContent.apply_setting_control(&"camera_orbit_pivot", 1), "only a check value")
	var current: Dictionary = {}
	for category: Dictionary in FlyoutContent.tree_for(&"settings", {"prefs": {}}):
		if category["id"] == &"camera":
			for row: Dictionary in category["items"]:
				current[row["id"]] = row["current"]
	check_eq(current.get(&"camera_zoom_pivot"), false, "the zoom card reads it back")
	check_eq(current.get(&"camera_orbit_pivot"), true, "the orbit card reads it back")
