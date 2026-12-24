extends "res://tests/TestCase.gd"
## BM9.3 (lane H): the Decor card and its item browser, the selected detail's
## card, and the Finish tab's eyedropper, favourites and palettes. The first part
## runs on a session in the shape of the BM9.1 interface, so each button's action
## is checked by name; the second drives the real builder session.

const DecorCard := preload("res://ui/build_mode/bm9_3_h/decor_card.gd")
const DetailCard := preload("res://ui/build_mode/bm9_3_h/detail_card.gd")
const FinishPicker := preload("res://ui/build_mode/bm9_3_h/finish_picker.gd")
const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
const SHELF_PATH := "user://test_bm9_3_shelf.cfg"


class FakeSession:
	extends RefCounted
	signal changed
	signal message_posted(text: String)
	var state: Dictionary = {}
	var calls: Array = []
	var previews: Array = []
	var cleared := 0
	var alike := 0

	func get_snapshot() -> Dictionary:
		return state.duplicate(true)

	func request_action(action: StringName, payload: Dictionary = {}) -> bool:
		calls.append([action, payload])
		if action == &"set_scope":
			state["scope"] = payload["value"]
			changed.emit()
		return true

	func preview_action(action: StringName, payload: Dictionary = {}) -> bool:
		previews.append([action, payload])
		return true

	func clear_preview() -> void:
		cleared += 1

	func affected(_action: StringName, payload: Dictionary) -> Dictionary:
		return {"count": alike if payload.get("scope") == &"matching" else 1, "labels": []}

	func list_designs() -> Array[Dictionary]:
		return []

	func named(action: StringName) -> Array:
		return calls.filter(func(call: Array) -> bool: return call[0] == action)


static func _detail(state: String = "auto") -> Dictionary:
	return {"id": "s1/f0/l0/door/pot_left", "item": "pot_round", "label": "Round pot", "family": "pot",
		"state": state, "status": "ok", "reason": "", "host_label": "By the front door", "cost_cents": 0,
		"can": {"lock": "", "unlock": "", "detach": "", "duplicate": "", "restore": "", "remove": ""},
		"items": [{"id": "pot_round", "label": "Round pot", "family": "pot"},
			{"id": "pot_tall", "label": "Tall pot", "family": "pot"}],
		"properties": [{"id": "turn_deg", "label": "Turn", "kind": "slider", "unit": "°", "min": -180.0,
			"max": 180.0, "step": 5.0, "value": 0.0}],
		"slots": [{"id": "pot", "label": "Pots", "value": "", "color": Color("b5653f"), "chosen": false}],
		"matching": ["s1/f0/l0/door/pot_right"]}


static func _state(tool: StringName = &"select") -> Dictionary:
	var colors := [{"id": &"brick_red", "label": "Red brick", "color": Color("a5503c")},
		{"id": &"paint_blue", "label": "Blue", "color": Color("4a6fa5")}]
	return {
		"tool": tool, "scope": &"building", "surface": {},
		"families": [{"id": &"cottage", "label": "Cottage"}], "family": &"cottage", "counts": {},
		"choices": [
			{"field": "wall", "label": "Walls", "kind": "material", "value": &"brick_red", "state": "auto", "options": colors},
			{"field": "trim", "label": "Trim", "kind": "material", "value": &"paint_blue", "state": "auto", "options": colors},
		],
		"paints": [{"id": &"paint_blue", "color": Color("4a6fa5")}],
		"selected": {"w": 8.0, "d": 6.0, "floors": 2, "shape": "box", "roof": "gable"},
		"detail_rules": {"on": true, "density": 0.5, "set": "", "automatic": "cottage",
			"sets": [{"id": "cottage", "label": "Cottage"}, {"id": "cafe", "label": "Café"}],
			"counts": {"auto": 6, "custom": 1, "locked": 0, "off": 1, "detached": 0, "placed": 0}},
		"details": [
			{"id": "s1/f0/l0/door/pot_left", "label": "Round pot", "host_label": "Front door", "state": "auto", "status": "ok"},
			{"id": "s1/f0/l1/start+1.250/box", "label": "Window box", "host_label": "Front wall", "state": "off", "status": "ok"},
		],
		"detail": {}, "detail_tool": "",
	}


func _hud(session: FakeSession) -> BlockBuilderHud:
	FinishShelf.path = SHELF_PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SHELF_PATH))
	var hud := BlockBuilderHud.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(hud)
	check_true(hud.bind_session(session), "binds")
	return hud


static func _find(node: Node, wanted: String) -> Node:
	return node.find_child(wanted, true, false)


static func _press(node: Node, wanted: String) -> void:
	var button := _find(node, wanted) as Button
	if button.toggle_mode:
		button.button_pressed = not button.button_pressed
	button.pressed.emit()


func _done(hud: BlockBuilderHud) -> void:
	hud.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SHELF_PATH))
	FinishShelf.path = "user://build_shelf.cfg"


func test_decor_card_takes_the_right_side_and_places_an_item() -> void:
	var session := FakeSession.new()
	session.state = _state()
	var hud := _hud(session)
	var card: DecorCard = _find(hud, "DecorCard")
	check_true(not card.visible, "not asked for yet")
	_press(hud, "DecorTool")
	check_true(card.visible, "the Decor button opens it")
	check_eq(card.tiles.size(), Decor.ids().size(), "every item once")
	_press(card, "all_bench")
	check_eq(session.named(&"set_detail_tool"), [[&"set_detail_tool", {"item": &"bench"}]], "a tile arms placing")
	check_eq(FinishShelf.recent(FinishShelf.ITEM), [&"bench"] as Array[StringName], "and is remembered")
	session.state["tool"] = &"detail"
	session.state["detail_tool"] = "bench"
	session.changed.emit()
	check_true(card.visible and card.add_button.visible, "placing keeps the browser")
	_press(card, "add_for_me")
	check_eq(session.named(&"add_detail"), [[&"add_detail", {"item": "bench"}]], "without pointing")
	_done(hud)


func test_search_and_favourites() -> void:
	var session := FakeSession.new()
	session.state = _state()
	var hud := _hud(session)
	_press(hud, "DecorTool")
	var card: DecorCard = _find(hud, "DecorCard")
	card.search.text = "mailbox"
	card.search.text_changed.emit("mailbox")
	check_eq(card.tiles.size(), 3, "the three mailboxes")
	card.search.text = "zzz"
	card.search.text_changed.emit("zzz")
	check_true(card.tiles.is_empty() and card.empty_line.visible, "says that nothing matches")
	card.search.text = ""
	card.search.text_changed.emit("")
	(card.stars["all:bench"] as Button).button_pressed = true
	check_eq(FinishShelf.favourites(FinishShelf.ITEM), [&"bench"] as Array[StringName], "the star keeps it")
	card.call("_rebuild_items")
	check_true(card.tiles.has("fav:bench"), "favourites lead the list")
	_done(hud)


func test_this_building_tab_drives_the_generator() -> void:
	var session := FakeSession.new()
	session.state = _state()
	var hud := _hud(session)
	_press(hud, "DecorTool")
	var card: DecorCard = _find(hud, "DecorCard")
	_press(card, "tab_building")
	card.density.value = 0.8
	check_eq(session.named(&"set_detail_rules")[-1], [&"set_detail_rules", {"key": "density", "value": 0.8}], "how many")
	card.set_menu.item_selected.emit(2)
	check_eq(session.named(&"set_detail_rules")[-1][1], {"key": "set", "value": "cafe"}, "which set")
	_press(card, "restore_all")
	check_eq(session.named(&"restore_detail")[-1][1], {"scope": &"building"}, "all back")
	var removed := card.list.find_child("*start*", true, false) as Button
	check_true(removed != null and removed.text.begins_with("Restore:"), "a removed one can be brought back")
	removed.pressed.emit()
	check_eq(session.named(&"restore_detail")[-1][1], {"id": "s1/f0/l1/start+1.250/box"}, "that very one")
	_done(hud)


func test_detail_card_acts_on_the_selected_one() -> void:
	var session := FakeSession.new()
	session.state = _state()
	session.state["detail"] = _detail()
	var hud := _hud(session)
	var card: DetailCard = _find(hud, "DetailCard")
	check_true(card.visible, "a selected detail has the right side")
	check_true(not (_find(hud, "DecorCard") as Control).visible, "alone")
	check_true(card.state_line.text.begins_with("Automatic"), "says it was generated")
	check_true(not (card.buttons["unlock"] as Button).visible, "nothing to unlock")
	for key: String in ["lock", "detach", "duplicate", "remove", "restore"]:
		_press(card, "do_" + key)
	check_eq(session.calls.map(func(c: Array) -> StringName: return c[0]),
		[&"lock_detail", &"detach_detail", &"duplicate_detail", &"remove_detail", &"restore_detail"], "one action each")
	session.calls.clear()
	card.item_menu.item_selected.emit(1)
	check_eq(session.calls[-1], [&"set_detail", {"values": {"item": "pot_tall"}}], "replace without rolling")
	_press(card, "swatch_auto")
	check_eq(session.calls[-1], [&"set_detail", {"values": {"finish:pot": ""}}], "automatic colour")
	card.all_button.pressed.emit()
	card.item_menu.item_selected.emit(1)
	check_eq(session.calls[-1], [&"set_details", {"ids": ["s1/f0/l0/door/pot_left", "s1/f0/l0/door/pot_right"],
		"values": {"item": "pot_tall"}}],
		"all alike change together")
	check_true(card.all_button.text.contains("2"), "and says how many")
	var locked := _detail("locked")
	session.state["detail"] = locked
	session.changed.emit()
	check_true((card.buttons["unlock"] as Button).visible and not (card.buttons["lock"] as Button).visible, "swapped")
	_done(hud)


func test_eyedropper_picks_and_paints() -> void:
	var session := FakeSession.new()
	session.state = _state()
	session.alike = 3
	var hud := _hud(session)
	var picker: FinishPicker = _find(hud, "FinishPicker")
	_press(picker, "sample")
	check_eq(session.calls[-1], [&"set_scope", {"value": &"surface"}], "the next click picks a surface")
	session.state["surface"] = {"label": "Front wall"}
	session.changed.emit()
	check_eq(picker.picked, {"wall": "brick_red", "trim": "paint_blue"}, "what that place wears")
	check_eq(session.state["scope"], &"building", "the scope is put back")
	session.calls.clear()
	picker.picked = {"wall": "paint_blue", "trim": "brick_red"}
	picker.call("_show")
	_press(picker, "paint")
	check_eq(session.calls, [[&"choose", {"values": {"wall": &"paint_blue", "trim": &"brick_red"}, "scope": &"building"}]],
		"two finishes, one action and so one step")
	check_true(picker.matching_button.visible and picker.matching_button.text.contains("3"), "says the affected number")
	session.calls.clear()
	session.previews.clear()
	picker.matching_button.mouse_entered.emit()
	check_eq(session.previews[-1][1]["scope"], &"matching", "shows them first")
	check_true(session.calls.is_empty(), "without changing anything")
	_press(picker, "matching")
	check_eq(session.named(&"choose")[0][1]["like"], &"brick_red", "replaces what is worn now")
	_done(hud)


func test_recents_favourites_and_palettes() -> void:
	var session := FakeSession.new()
	session.state = _state()
	var hud := _hud(session)
	var picker: FinishPicker = _find(hud, "FinishPicker")
	hud.call("_request", &"choose", {"field": "wall", "value": &"paint_blue", "scope": &"building"})
	picker.call("_show")
	check_eq(picker.recent_row.buttons.keys(), ["wall=paint_blue"], "a chosen finish is recent")
	_press(picker.recent_row, "swatch_wall=paint_blue")
	check_eq(picker.picked, {"wall": "paint_blue"}, "and can be taken up")
	_press(picker, "star")
	check_true(picker.favourite_row.buttons.has("wall=paint_blue"), "kept")
	_press(picker, "save_palette")
	var saved := FinishShelf.palettes()
	check_eq(saved.size(), 1, "one palette")
	check_eq(saved[0]["slots"], {"wall": "brick_red", "trim": "paint_blue"}, "of what is worn")
	session.calls.clear()
	_press(_find(picker, "palette_1"), "use")
	check_eq(session.named(&"choose")[0][1]["values"], {"wall": &"brick_red", "trim": &"paint_blue"}, "written as ordinary choices")
	_press(_find(picker, "palette_1"), "delete")
	check_eq(FinishShelf.palettes().size(), 1, "the first press only asks")
	_press(_find(picker, "palette_1"), "delete")
	check_true(FinishShelf.palettes().is_empty(), "the second forgets it")
	_done(hud)


# --- the real builder session ---------------------------------------------------


func _real(hud_out: Array) -> BlockSession:
	FinishShelf.path = SHELF_PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SHELF_PATH))
	var session := BlockSession.new()
	session.new_building()
	var hud := BlockBuilderHud.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(hud)
	check_true(hud.bind_session(session), "binds the builder's session")
	hud_out.append(hud)
	return session


static func _rows(session: BlockSession, state: String) -> Array:
	return (session.get_snapshot()["details"] as Array).filter(
		func(row: Dictionary) -> bool: return str(row["state"]) == state)


func test_real_session_places_copies_detaches_and_keeps_through_shuffle() -> void:
	var held: Array = []
	var session := _real(held)
	var hud: BlockBuilderHud = held[0]
	_press(hud, "DecorTool")
	var card: DecorCard = _find(hud, "DecorCard")
	check_true(card.visible, "the browser opens")
	_press(card, "all_chair_bistro")
	check_eq(session.tool, &"detail", "a tile arms placing")
	_press(card, "add_for_me")
	check_eq(_rows(session, "placed").size(), 1, "a chair is placed")
	session.request_action(&"set_tool", {"value": &"select"})
	var detail: DetailCard = _find(hud, "DetailCard")
	if (session.get_snapshot()["detail"] as Dictionary).is_empty():
		session.request_action(&"select_detail", {"value": _rows(session, "placed")[0]["id"]})
	check_true(detail.visible, "its card")
	_press(detail, "do_duplicate")
	check_eq(_rows(session, "placed").size(), 2, "a second chair, without rolling")
	check_eq(str(session.get_snapshot()["detail"]["item"]), "chair_bistro", "the same item")
	var automatic := _rows(session, "auto")
	check_true(not automatic.is_empty(), "a new building has automatic details")
	if automatic.is_empty():
		_done(hud)
		return
	session.request_action(&"select_detail", {"value": automatic[0]["id"]})
	check_true(detail.state_line.text.begins_with("Automatic"), "shows that it was generated")
	_press(detail, "do_detach")
	check_eq(str(session.get_snapshot()["detail"]["state"]), "detached", "detached")
	check_true((detail.buttons["lock"] as Button).disabled, "a detached one is kept already, and says so")
	var box: Variant = null
	for row in _rows(session, "auto"):
		if str(row["item"]) == "window_box":
			box = row["id"]
	check_true(box != null, "an automatic window box")
	if box != null:
		session.request_action(&"select_detail", {"value": box})
		_press(detail, "do_lock")
		check_eq(str(session.get_snapshot()["detail"]["state"]), "locked", "locked")
		check_true((detail.buttons["remove"] as Button).disabled, "a locked one has to be unlocked first")
	var mine: Array = session.plan.to_dict().get("details", [])
	session.request_action(&"shuffle")
	session.request_action(&"shuffle")
	check_eq(session.plan.to_dict().get("details", []), mine, "Shuffle leaves the player's own")
	_done(hud)


func test_real_session_samples_paints_matching_and_undoes() -> void:
	var held: Array = []
	var session := _real(held)
	var hud: BlockBuilderHud = held[0]
	session.request_action(&"set_family", {"value": &"cottage", "scope": &"building"})
	session.select_mass(int(session.plan.masses[0]["id"]))
	var picker: FinishPicker = _find(hud, "FinishPicker")
	var worn := FinishPicker.worn(session.get_snapshot())
	check_true(worn.has("wall"), "the building wears a wall finish")
	if not worn.has("wall"):
		_done(hud)
		return
	var other := ""
	for row: Dictionary in session.get_snapshot()["choices"]:
		if str(row["field"]) == "wall":
			for option: Dictionary in row["options"]:
				if str(option["id"]) != worn["wall"]:
					other = str(option["id"])
	var before := session.plan.to_dict()
	picker.picked = {"wall": other}
	picker.call("_show")
	check_true(picker.matching_button.visible, "offers to replace the matching ones: %s" % picker.matching_button.text)
	picker.matching_button.mouse_entered.emit()
	check_eq(session.plan.to_dict(), before, "the preview changes nothing")
	_press(picker, "matching")
	check_eq(str(FinishPicker.worn(session.get_snapshot()).get("wall")), other, "repainted")
	session.undo()
	check_eq(session.plan.to_dict(), before, "one Undo")
	_press(picker, "save_palette")
	session.request_action(&"choose", {"field": "wall", "value": StringName(other), "scope": &"building"})
	var painted := session.plan.to_dict()
	_press(_find(picker, "palette_1"), "use")
	check_eq(str(FinishPicker.worn(session.get_snapshot()).get("wall")), worn["wall"], "the palette paints it back")
	session.undo()
	check_eq(session.plan.to_dict(), painted, "one Undo for the whole palette")
	_done(hud)
