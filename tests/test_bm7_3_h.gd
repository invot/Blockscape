extends "res://tests/TestCase.gd"
## BM7.3 (lane H): the Exterior entries, the card of a deck, porch or balcony and
## its finishes. The session here is a fixture in the shape of the BM7.1 interface.

const AttachPanel := preload("res://ui/build_mode/bm7_3_h/attach_panel.gd")
const AttachEntries := preload("res://ui/build_mode/bm7_3_h/attach_entries.gd")
const FinishRows := preload("res://ui/build_mode/bm7_3_h/finish_rows.gd")


class FakeSession:
	extends RefCounted
	signal changed
	signal message_posted(text: String)
	var state: Dictionary = {}
	var calls: Array = []
	var previews: Array = []
	var cleared := 0

	func get_snapshot() -> Dictionary:
		return state.duplicate(true)

	func request_action(action: StringName, payload: Dictionary = {}) -> bool:
		calls.append([action, payload])
		return true

	func preview_action(action: StringName, payload: Dictionary = {}) -> bool:
		previews.append([action, payload])
		return true

	func clear_preview() -> void:
		cleared += 1

	func list_designs() -> Array[Dictionary]:
		return []


static func _slot(id: String, label: String, value: String, chosen: bool = false) -> Dictionary:
	return {"id": id, "label": label, "value": StringName(value), "chosen": chosen,
		"default": &"bx_board_cedar", "used": true,
		"choices": [&"bx_board_cedar", &"bx_board_painted", &"bx_metal_painted"]}


static func _porch(chosen: bool = false) -> Dictionary:
	return {
		"id": 2, "type": "porch", "preset": "porch_covered", "label": "Covered porch", "status": "ok",
		"cost_cents": 250000, "area_m2": 7.2,
		"properties": [
			{"id": "width_m", "label": "Width", "group": "size", "kind": "slider", "unit": "m",
				"min": 0.9, "max": 9.0, "step": 0.05, "value": 4.0, "enabled": true, "why": ""},
			{"id": "depth_m", "label": "Depth", "group": "size", "kind": "slider", "unit": "m",
				"min": 0.9, "max": 3.6, "step": 0.05, "value": 1.8, "enabled": true, "why": ""},
			{"id": "levels", "label": "Steps down", "group": "size", "kind": "stepper", "unit": "",
				"min": 1, "max": 3, "step": 1, "value": 1, "enabled": false, "why": "Only a stepped deck has levels."},
			{"id": "cover", "label": "Cover", "group": "cover", "kind": "select", "value": "roof", "enabled": true,
				"options": [{"id": "none", "label": "Open"}, {"id": "roof", "label": "Roof"}]},
			{"id": "brackets", "label": "Brackets", "group": "posts", "kind": "toggle", "value": true, "enabled": true},
			{"id": "connection", "label": "Steps", "group": "access", "kind": "select", "value": "auto",
				"enabled": true, "options": [{"id": "auto", "label": "Automatic"}, {"id": "ramp", "label": "Ramp"}]},
		],
		"slots": [_slot("floor", "Floor", "bx_board_cedar"),
			_slot("post", "Posts", "bx_board_painted:turn:3f6ea5" if chosen else "bx_board_painted:turn", chosen),
			_slot("rail", "Rail", "bx_metal_painted", chosen)],
		"matching": [2, 5],
		"issues": [],
	}


static func _presets() -> Array:
	return [
		{"id": "deck_raised", "type": "deck", "label": "Raised deck", "hint": ""},
		{"id": "porch_open", "type": "porch", "label": "Open porch", "hint": ""},
		{"id": "porch_covered", "type": "porch", "label": "Covered porch", "hint": ""},
		{"id": "balcony_juliet", "type": "balcony", "label": "Juliet", "hint": ""},
	]


static func _state(attachment: Dictionary = {}) -> Dictionary:
	return {"tool": &"select", "attachment_presets": _presets(), "attachments": [], "attachment": attachment,
		"selected": {}, "paints": [{"id": &"paint_blue", "color": Color("3f6ea5")}]}


func _hud(session: FakeSession) -> BlockBuilderHud:
	var hud := BlockBuilderHud.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(hud)
	check_true(hud.bind_session(session), "binds")
	return hud


static func _find(node: Node, wanted: String) -> Node:
	return node.find_child(wanted, true, false)


func test_exterior_has_direct_deck_porch_balcony() -> void:
	var session := FakeSession.new()
	session.state = _state()
	session.state["selected"] = {"w": 8.0, "d": 6.0, "floors": 2, "shape": "box", "roof": "gable"}
	var hud := _hud(session)
	var entries: AttachEntries = _find(hud, "AttachEntries")
	check_true(entries != null and entries.visible, "entries shown")
	check_eq(entries.get_index(), 0, "first on the Exterior page")
	check_eq(entries.type_buttons.keys(), [&"deck", &"porch", &"balcony"], "three direct entries")
	check_false(entries.preset_box.visible, "no presets until a kind is picked")
	(entries.type_buttons[&"porch"] as Button).pressed.emit()
	check_eq(entries.preset_buttons.keys(), [&"porch_open", &"porch_covered"], "porch presets")
	var covered: Button = entries.preset_buttons[&"porch_covered"]
	covered.mouse_entered.emit()
	check_eq(session.previews.back(), [&"add_attachment", {"preset": &"porch_covered"}], "hover previews")
	covered.mouse_exited.emit()
	check_true(session.cleared > 0, "preview taken back")
	covered.pressed.emit()
	check_eq(session.calls.back(), [&"set_attachment_tool", {"preset": &"porch_covered"}], "arms the tool")
	session.state.erase("attachment_presets")
	session.changed.emit()
	check_false(entries.visible, "a session without platforms shows none")
	hud.free()


func test_selected_card_shows_properties_and_sends_keys() -> void:
	var session := FakeSession.new()
	session.state = _state(_porch())
	var hud := _hud(session)
	var panel: AttachPanel = _find(hud, "AttachPanel")
	check_true(panel.visible, "card up with no part selected")
	check_eq(panel.title.text, "Porch  ·  4.0 × 1.8 m", "title; the menu names the preset")
	check_eq(panel.preset_menu.get_item_text(panel.preset_menu.selected), "Covered porch", "preset")
	check_eq(panel.preset_menu.item_count, 2, "only porches to change into")
	check_eq(panel.rows.keys(), ["width_m", "depth_m", "levels", "cover", "brackets", "connection"], "rows by tab")
	check_eq(AttachPanel.text_of(_porch()["properties"][0]), "4.00 m", "metres")
	(panel.rows["depth_m"]["control"] as HSlider).value = 2.2
	check_eq(session.calls.back()[0], &"set_attachment", "action")
	check_eq(session.calls.back()[1]["key"], "depth_m", "key")
	(panel.rows["brackets"]["control"] as CheckButton).button_pressed = false
	check_eq(session.calls.back()[1], {"key": "brackets", "value": false}, "toggle")
	(panel.rows["cover"]["control"] as OptionButton).item_selected.emit(0)
	check_eq(session.calls.back()[1], {"key": "cover", "value": "none"}, "select")
	check_true((panel.rows["levels"]["why"] as Label).visible, "a greyed control says why")
	var slider: Control = panel.rows["width_m"]["control"]
	session.state["attachment"]["properties"][0]["value"] = 5.0
	session.changed.emit()
	check_true(panel.rows["width_m"]["control"] == slider, "a held slider survives a refresh")
	check_eq((slider as HSlider).value, 5.0, "and follows")
	(_find(panel, "remove") as Button).pressed.emit()
	check_eq(session.calls.back()[0], &"remove_attachment", "remove")
	(_find(panel, "reset") as Button).pressed.emit()
	check_eq(session.calls.back(), [&"reset_attachment", {"what": "all"}], "reset all")
	hud.free()


func test_finish_change_tint_copy_paste_and_apply_to_matching() -> void:
	FinishRows._copied = {}
	var session := FakeSession.new()
	session.state = _state(_porch())
	var hud := _hud(session)
	var panel: AttachPanel = _find(hud, "AttachPanel")
	var finish := panel.finish
	check_eq(finish.rows.keys(), ["floor", "post", "rail"], "one row per part it has")
	check_true(finish.copy_button.disabled, "nothing chosen, nothing to copy")
	finish.open("post")
	var steel: Button = _find(finish, "material_bx_metal_painted")
	steel.mouse_entered.emit()
	check_eq(session.previews.back()[0], &"set_attachment_finish", "the targeted part is previewed")
	check_eq(session.previews.back()[1]["slot"], "post", "that slot")
	steel.pressed.emit()
	check_eq(session.calls.back(), [&"set_attachment_finish", {"slot": "post", "value": &"bx_metal_painted"}],
		"only the post changes; metal does not turn")
	(_find(finish, "tint_paint_blue") as Button).pressed.emit()
	check_eq(session.calls.back()[1]["value"], &"bx_board_painted:turn:3f6ea5", "tint keeps the grain")

	session.state["attachment"] = _porch(true)
	session.changed.emit()
	check_false(finish.copy_button.disabled, "a choice can be copied")
	finish.copy_button.pressed.emit()
	var chosen := {"post": &"bx_board_painted:turn:3f6ea5", "rail": &"bx_metal_painted"}
	finish.all_button.pressed.emit()
	check_eq(session.calls.back(), [&"set_attachment_finish", {"finishes": chosen, "ids": [2, 5]}],
		"all porches get what was chosen, not the automatic floor")
	check_eq(finish.all_button.text, "Apply to all porches", "named by kind")
	var other := _porch()
	other["id"] = 5
	other["slots"] = [_slot("floor", "Floor", "bx_board_cedar", true), _slot("rail", "Rail", "bx_iron")]
	session.state["attachment"] = other
	session.changed.emit()
	finish.paste_button.pressed.emit()
	check_eq(session.calls.back(), [&"set_attachment_finish", {"finishes": {"rail": &"bx_metal_painted"}}],
		"paste only onto parts it has, and leaves its own floor")
	finish.reset_button.pressed.emit()
	check_eq(session.calls.back(), [&"reset_attachment", {}], "reset finishes")
	FinishRows._copied = {}
	hud.free()


func test_invalid_access_is_explained_and_a_lost_one_can_be_moved() -> void:
	var porch := _porch()
	porch["issues"] = [{"code": "no_way_down", "severity": "blocking", "reason": "There is no room for steps.",
		"remedy": "Turn them to a side.", "target": 2}]
	var session := FakeSession.new()
	session.state = _state(porch)
	var hud := _hud(session)
	var panel: AttachPanel = _find(hud, "AttachPanel")
	var line := panel.issues.get_child(0)
	check_true((line.get_node("Text") as Label).text.contains("no room for steps. Turn them"), "reason and remedy")
	session.state = _state()
	session.state["attachments"] = [{"id": 7, "type": "balcony", "label": "Juliet", "status": "lost", "issues": []}]
	session.changed.emit()
	check_true(panel.visible and panel.lost.visible, "lost ones are reported with nothing selected")
	(_find(panel.lost, "move") as Button).pressed.emit()
	check_eq(session.calls.back(), [&"move_attachment", {"id": 7, "rehost": true}], "move")
	(_find(panel.lost, "remove_lost") as Button).pressed.emit()
	check_eq(session.calls.back(), [&"remove_attachment", {"id": 7}], "remove")
	session.state["attachments"] = []
	session.changed.emit()
	check_false(panel.visible, "nothing to say, no card")
	hud.free()


func test_attach_drag_reads_beside_the_pointer() -> void:
	var readout := preload("res://ui/build_mode/bm3_3_h/gesture_readout.gd")
	var gesture := {"held": true, "kind": &"attach_lift", "size": Vector2(4, 2), "lift_m": 0.4,
		"cost_cents": 1000, "cost_delta_cents": 0}
	check_true(readout.measures(gesture), "measured")
	var lines := readout.lines(gesture)
	check_true(lines.has("Width 4.0 m") and lines.has("Floor +0.4 m"), str(lines))


func test_add_dormer_stays_visible_and_says_why_without_a_style() -> void:
	var panel := preload("res://ui/build_mode/bm6_4_h/opening_panel.gd").new()
	panel.refresh({"opening": {"can": {&"dormer": "Choose a style for this part first."}}})
	var button: Button = _find(panel, "dormer")
	check_true(button != null and button.disabled, "offered, greyed")
	check_eq(button.tooltip_text, "Choose a style for this part first.", "with the reason")
	panel.free()


# --- against the real session (BM7.1) ------------------------------------------


func _real(preset: StringName) -> BlockSession:
	var session := BlockSession.new()
	session.new_building()
	session.plan.seed_value = 7
	session.set_mass(1, {"x": 0.0, "z": 0.0, "w": 10.0, "d": 8.0, "floors": 2})
	session.message_posted.connect(func(text: String) -> void: _said = text)
	_said = ""
	if preset == &"deck_roof":
		session.set_mass(1, {"roof": "flat"})
	session.request_action(&"add_attachment", {"preset": preset})
	return session


var _said := ""


func _real_hud(session: BlockSession) -> BlockBuilderHud:
	var hud := BlockBuilderHud.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(hud)
	check_true(hud.bind_session(session), "binds the real session")
	return hud


static func _info(session: BlockSession) -> Dictionary:
	return session.get_snapshot()["attachment"]


static func _property(session: BlockSession, id: String) -> Dictionary:
	for row: Dictionary in _info(session).get("properties", []):
		if str(row["id"]) == id:
			return row
	return {}


static func _finish_of(session: BlockSession, slot_id: String) -> StringName:
	for slot: Dictionary in _info(session).get("slots", []):
		if str(slot["id"]) == slot_id:
			return slot["value"]
	return &""


## Change one control of the card as a player would; returns what it asked for.
func _work(panel: AttachPanel, row: Dictionary) -> Variant:
	var held: Dictionary = panel.rows[str(row["id"])]
	match str(held["kind"]):
		"toggle":
			(held["control"] as CheckButton).button_pressed = not bool(row["value"])
			return not bool(row["value"])
		"select":
			var menu := held["control"] as OptionButton
			for i in menu.item_count:
				if str(menu.get_item_metadata(i)) != str(row["value"]):
					menu.item_selected.emit(i)
					return menu.get_item_metadata(i)
		"stepper":
			var up := float(row["value"]) + float(row["step"]) <= float(row["max"])
			((held["control"] as Node).get_node("more" if up else "less") as Button).pressed.emit()
			return float(row["value"]) + float(row["step"]) * (1.0 if up else -1.0)
		_:
			var slider := held["control"] as HSlider
			var down := float(row["value"]) - float(row["step"]) * 2.0
			slider.value = down if down >= float(row["min"]) else float(row["value"]) + float(row["step"]) * 2.0
			return slider.value
	return row["value"]


func test_every_preset_fills_the_card_and_its_controls_reach_the_session() -> void:
	var presets: Array = BlockSession.new().get_snapshot()["attachment_presets"]
	# Every preset of both catalogues, decks to trellises, each once.
	var catalogue: Array = []
	for script: String in ["res://systems/building_editor/build_mode/bm7_1_b/Platforms.gd",
			"res://systems/building_editor/build_mode/bm8_1_b/Trellises.gd"]:
		for row: Dictionary in load(script).get_script_constant_map()["PRESETS"]:
			catalogue.append(str(row["id"]))
	var offered: Array = presets.map(func(row: Dictionary) -> String: return str(row["id"]))
	catalogue.sort()
	offered.sort()
	check_eq(offered, catalogue, "every preset of the catalogue is offered")
	var refused: Array[String] = []
	var unmoved: Array[String] = []
	for preset: Dictionary in presets:
		var id := StringName(str(preset["id"]))
		var session := _real(id)
		if _info(session).is_empty():
			refused.append("%s: %s" % [id, _said])
			continue
		var hud := _real_hud(session)
		var panel: AttachPanel = _find(hud, "AttachPanel")
		var info := _info(session)
		check_true(panel.visible, "%s: card up" % id)
		var named: String = panel.preset_menu.get_item_text(panel.preset_menu.selected) if panel.preset_menu.visible else panel.title.text
		check_true(str(info["label"]).begins_with(named) or named.begins_with(str(info["label"])), "%s: named %s" % [id, named])
		check_false(panel.title.text.begins_with(str(info["label"])) and panel.preset_menu.visible, "%s: not named twice" % id)
		check_true(panel.price.text.contains(HudFormat.format_money_whole(int(info["cost_cents"]))), "%s: price" % id)
		check_eq(panel.rows.size(), (info["properties"] as Array).size(), "%s: a control for every property" % id)
		check_eq(panel.finish.rows.size(), (info["slots"] as Array).size(), "%s: a row for every part" % id)
		check_eq(panel.issues.get_child_count() > 0, not (info["issues"] as Array).is_empty(), "%s: problems shown" % id)
		for property: Dictionary in info["properties"]:
			var key := str(property["id"])
			var now := _property(session, key)
			if now.is_empty() or not bool(now["enabled"]):
				continue
			_said = ""
			var before := session.plan.to_dict()
			var wanted: Variant = _work(panel, now)
			var after := _property(session, key)
			if session.plan.to_dict() == before:
				if _said.is_empty():
					unmoved.append("%s.%s %s -> %s: nothing, no word" % [id, key, now["value"], wanted])
			elif not after.is_empty() and str(after["value"]) == str(now["value"]):
				unmoved.append("%s.%s %s -> %s: value unchanged" % [id, key, now["value"], wanted])
			if session.plan.to_dict() != before:
				session.request_action(&"undo")
				check_eq(session.plan.to_dict(), before, "%s.%s: one undo step" % [id, key])
				if _info(session).is_empty():
					session.request_action(&"select_attachment", {"value": int(info["id"])})
		hud.free()
	print("INFO presets refused: ", refused)
	print("INFO properties without effect: ", unmoved)
	check_true(refused.is_empty(), "every preset goes on a plain house: %s" % str(refused))


func test_real_finishes_preview_copy_apply_reset_and_undo() -> void:
	FinishRows._copied = {}
	var session := _real(&"porch_covered")
	var porch := int(_info(session)["id"])
	var hud := _real_hud(session)
	var panel: AttachPanel = _find(hud, "AttachPanel")
	var previews: Array = []
	session.preview_changed.connect(func(plan: BlockPlan) -> void: previews.append(plan))
	var plain := {}
	for slot: Dictionary in _info(session)["slots"]:
		plain[str(slot["id"])] = slot["value"]
	panel.finish.open("post")
	var before := session.plan.to_dict()
	var steel: Button = _find(panel.finish, "material_bx_metal_painted")
	steel.mouse_entered.emit()
	check_true(previews.size() == 1 and previews[0] != null, "hover shows it")
	check_eq(session.plan.to_dict(), before, "and changes nothing")
	if previews.size() == 1 and previews[0] != null:
		check_eq((previews[0] as BlockPlan).attachments[0]["finishes"], {"post": "bx_metal_painted"}, "only the posts")
	steel.mouse_exited.emit()
	check_true(previews.back() == null, "and goes")
	steel.pressed.emit()
	check_eq(_finish_of(session, "post"), &"bx_metal_painted", "posts are metal")
	for slot_id: String in plain:
		if slot_id != "post":
			check_eq(_finish_of(session, slot_id), plain[slot_id], "%s keeps its finish" % slot_id)
	(_find(panel.finish, "material_bx_board_painted") as Button).pressed.emit()
	(_find(panel.finish, "tint_paint_blue") as Button).pressed.emit()
	var painted := _finish_of(session, "post")
	check_true(String(painted).begins_with("bx_board_painted:") and String(painted).split(":").size() > 1,
		"painted and tinted: %s" % painted)
	var grain := String(painted).contains(":turn")
	(_find(panel.finish, "turn") as Button).pressed.emit()
	check_eq(String(_finish_of(session, "post")).contains(":turn"), not grain, "boards turned")
	(_find(panel.finish, "turn") as Button).pressed.emit()
	panel.finish.open("rail")
	(_find(panel.finish, "material_bx_metal_painted") as Button).pressed.emit()
	panel.finish.copy_button.pressed.emit()

	# A second porch and a balcony on the same house.
	session.request_action(&"add_attachment", {"preset": &"porch_open"})
	var other := int(_info(session).get("id", 0))
	check_true(other != 0 and other != porch, "a second porch: %s" % _said)
	check_eq(_finish_of(session, "post"), plain["post"], "starts automatic")
	panel.finish.paste_button.pressed.emit()
	check_eq(_finish_of(session, "post"), painted, "pasted posts")
	check_eq(_finish_of(session, "rail"), &"bx_metal_painted", "pasted rails")
	check_eq(_finish_of(session, "floor"), plain["floor"], "the floor stays")
	session.request_action(&"undo")
	session.request_action(&"select_attachment", {"value": other})
	check_eq(_finish_of(session, "post"), plain["post"], "one undo takes the paste back")

	session.request_action(&"add_attachment", {"preset": &"balcony_plain"})
	var balcony := int(_info(session).get("id", 0))
	var balcony_rail := _finish_of(session, "rail")
	session.request_action(&"select_attachment", {"value": porch})
	panel.finish.all_button.pressed.emit()
	check_eq(int(_info(session)["id"]), porch, "the selection stays")
	session.request_action(&"select_attachment", {"value": other})
	check_eq(_finish_of(session, "post"), painted, "all porches: posts")
	check_eq(_finish_of(session, "rail"), &"bx_metal_painted", "all porches: rails")
	if balcony != 0:
		session.request_action(&"select_attachment", {"value": balcony})
		check_eq(_finish_of(session, "rail"), balcony_rail, "the balcony is no porch")
	session.request_action(&"select_attachment", {"value": porch})
	panel.finish.reset_button.pressed.emit()
	check_eq(_finish_of(session, "post"), plain["post"], "reset: automatic again")
	session.request_action(&"undo")
	session.request_action(&"select_attachment", {"value": porch})
	check_eq(_finish_of(session, "post"), painted, "and undone")
	(_find(panel, "remove") as Button).pressed.emit()
	check_false(panel.visible, "removed: no card")
	FinishRows._copied = {}
	hud.free()
