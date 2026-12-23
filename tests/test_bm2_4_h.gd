extends "res://tests/TestCase.gd"
## BM2.4 (lane H): style cards, scope, choice rows and their actions, against a
## mixed automatic/locked fixture and then the real session.

const StylePanel := preload("res://ui/build_mode/bm2_4_h/style_panel.gd")

var _hud: BlockBuilderHud = null


## Publishes what BM2.2's session publishes and records every request.
class FakeSession:
	extends RefCounted
	signal changed()
	signal message_posted(text: String)

	var state: Dictionary = {}
	var actions: Array = []
	var previews: Array = []
	var cleared := 0

	func get_snapshot() -> Dictionary:
		return state.duplicate(true)

	func request_action(action: StringName, payload: Dictionary = {}) -> bool:
		actions.append([action, payload])
		return true

	func list_designs() -> Array[Dictionary]:
		return [{"id": &"draft:design:kept-1", "name": "Old house", "group": "Unfinished", "floors": 2}]

	func preview_action(action: StringName, payload: Dictionary) -> bool:
		previews.append([action, payload])
		return true

	func clear_preview() -> void:
		cleared += 1


func _row(field: String, kind: String, value: Variant, state: String, ids: Array = []) -> Dictionary:
	return {"field": field, "label": field.capitalize(), "kind": kind, "value": value, "state": state,
		"can_hide": field == "entrance",
		"options": ids.map(func(id: StringName) -> Dictionary:
			return {"id": id, "label": String(id).capitalize(), "color": Color(0.5, 0.4, 0.3)})}


## A house with automatic walls, a hand-set roof and a locked trim.
func _mixed() -> Dictionary:
	return {
		"tool": &"select", "name": "Cottage", "mode": &"new", "primary_label": "Build it",
		"can_build": true, "floors": 2, "size": Vector2(8, 6), "cost_cents": 100, "hint": "",
		"selected": {"shape": "box", "w": 8.0, "d": 6.0, "floors": 2, "roof": "gable"},
		"styles": [], "roofs": [&"gable", &"hip"], "windows": [], "materials": [], "paints": [],
		"roof_colors": [], "decor_items": [], "pitch_min": 15.0, "pitch_max": 60.0,
		"scope": &"building", "family": &"cottage", "surface": {}, "counts": {"custom": 1, "locked": 1},
		"families": [{"id": &"cottage", "label": "Cottage"}, {"id": &"urban", "label": "Urban"},
			{"id": &"no_art", "label": "No art"}],
		"choices": [
			_row("wall", "material", &"a", "auto", [&"a", &"b"]),
			_row("trim", "material", &"b", "locked", [&"a", &"b"]),
			_row("roof", "choice", &"hip", "custom", [&"gable", &"hip"]),
			_row("pitch", "range", 40.0, "auto"),
			_row("entrance", "choice", &"porch", "off", [&"auto", &"porch"]),
			_row("lights", "toggle", &"", "auto"),
		],
	}


func _bind(state: Dictionary) -> FakeSession:
	_free_hud()
	var session := FakeSession.new()
	session.state = state
	_hud = BlockBuilderHud.new()
	get_tree_root().add_child(_hud)
	check_true(_hud.bind_session(session), "the toolbar binds the session")
	return session


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.get_parent().remove_child(_hud)
		_hud.free()
	_hud = null


func test_cards_rows_and_scope_show_the_mixed_fixture() -> void:
	var session := _bind(_mixed())
	var panel: StylePanel = _hud._style
	check_eq(_hud._tab, &"style", "a styled design opens on its pictures")
	check_eq(panel.cards.size(), 3, "one card per family")
	check_true((panel.cards[&"cottage"] as Button).button_pressed, "the family in use is marked")
	for id: StringName in panel.cards:
		check_true((panel.cards[id] as Button).icon != null and not (panel.cards[id] as Button).text.is_empty(),
			"%s has a picture or a stand-in, and its name" % id)
	check_true((panel.cards[&"no_art"] as Button).get_meta("fallback_art"), "missing art is stood in for")
	check_true((panel.scope_buttons[&"building"] as Button).button_pressed, "the scope is visible")
	check_eq((panel.rows["trim"]["state"] as Label).text, "B · Locked", "a lock is said in words")
	check_eq((panel.rows["wall"]["state"] as Label).text, "A · Automatic", "so is automatic")
	check_true((panel.rows["trim"]["lock"] as Button).button_pressed, "and the lock is down")
	check_false((panel.rows["wall"]["restore"] as Button).visible, "nothing to restore on automatic")
	check_true((panel.rows["roof"]["restore"] as Button).visible, "a hand-set roof can go back")
	check_eq((panel.rows["entrance"]["control"] as OptionButton).text, "Hidden", "a hidden detail says so")
	check_true(panel.summary.text.contains("1 your choice, 1 locked"), "the counts are explained")
	check_true(panel.match_button.disabled, "nothing to match across the whole building")
	check_false(_hud._match_all.visible, "one way to copy a look, not two")
	check_false(_hud._rail_shuffle.visible, "one Shuffle, not two")
	for box in _hud._plain_controls:
		check_false(box.visible, "the Wave 1 controls give way to the choices")
	check_eq(session.actions, [], "showing the panel asks for nothing")
	_free_hud()


func test_refreshing_sends_nothing_and_keeps_the_controls() -> void:
	var session := _bind(_mixed())
	var panel: StylePanel = _hud._style
	var slider := panel.rows["pitch"]["control"].get_node("Slider") as HSlider
	for i in 3:
		session.changed.emit()
	session.state["choices"][3]["value"] = 45.0
	session.state["scope"] = &"part"
	session.changed.emit()
	check_eq(session.actions, [], "no refresh emits a request")
	check_eq(panel.rows["pitch"]["control"].get_node("Slider"), slider, "a held slider survives a refresh")
	check_eq(slider.value, 45.0, "and follows the value")
	_free_hud()


func test_each_control_sends_one_request_with_the_scope() -> void:
	var state := _mixed()
	state["scope"] = &"part"
	var session := _bind(state)
	var panel: StylePanel = _hud._style
	(panel.cards[&"urban"] as Button).pressed.emit()
	(panel.rows["wall"]["control"].get_child(1) as Button).pressed.emit()
	(panel.rows["wall"]["lock"] as Button).pressed.emit()
	(panel.rows["trim"]["lock"] as Button).pressed.emit()
	(panel.rows["roof"]["restore"] as Button).pressed.emit()
	(panel.rows["lights"]["control"] as CheckButton).toggled.emit(false)
	panel.shuffle.pressed.emit()
	panel.match_button.pressed.emit()
	panel.lock.pressed.emit()
	panel.unlock.pressed.emit()
	panel.restore.pressed.emit()
	(panel.scope_buttons[&"surface"] as Button).pressed.emit()
	check_eq(session.actions, [
		[&"set_family", {"value": &"urban", "scope": &"part"}],
		[&"choose", {"field": "wall", "value": &"b", "scope": &"part"}],
		[&"lock", {"field": "wall", "scope": &"part"}],
		[&"unlock", {"field": "trim", "scope": &"part"}],
		[&"restore_automatic", {"field": "roof", "scope": &"part"}],
		[&"choose", {"field": "lights", "value": &"", "state": "off", "scope": &"part"}],
		[&"shuffle", {"scope": &"part"}],
		[&"match_selection", {"scope": &"part"}],
		[&"lock", {"scope": &"part"}],
		[&"unlock", {"scope": &"part"}],
		[&"restore_automatic", {"scope": &"part"}],
		[&"set_scope", {"value": &"surface"}],
	], "one press, one request")
	panel.customize.pressed.emit()
	check_eq(_hud._tab, &"finish", "Customize opens the materials")
	check_eq(session.actions.size(), 12, "without asking the session for anything")
	_free_hud()


func test_hover_previews_and_takes_it_back() -> void:
	var session := _bind(_mixed())
	var card := _hud._style.cards[&"urban"] as Button
	card.mouse_entered.emit()
	card.mouse_exited.emit()
	check_eq(session.previews, [[&"set_family", {"value": &"urban", "scope": &"building"}]], "shown on hover")
	check_eq(session.cleared, 1, "and taken back")
	check_eq(session.actions, [], "a preview changes nothing")
	_free_hud()


func test_surface_scope_without_a_selection_explains_itself() -> void:
	var state := _mixed()
	state["scope"] = &"surface"
	state["choices"] = []
	var session := _bind(state)
	var panel: StylePanel = _hud._style
	check_true(panel.surface_line.visible and panel.surface_line.text.begins_with("Click a wall"),
		"says what to do")
	check_true(panel.lock.disabled or not panel.lock.visible, "nothing to lock yet")
	session.state = _mixed()
	session.state["scope"] = &"surface"
	session.state["surface"] = {"label": "Front wall, floor 2"}
	session.state["counts"] = {"custom": 0, "locked": 1}
	session.changed.emit()
	check_eq(panel.surface_line.text, "Selected: Front wall, floor 2", "the selection is named")
	check_false(panel.restore.disabled, "a locked surface can be restored when it is selected")
	_free_hud()


func test_an_old_look_offers_families_and_keeps_its_controls() -> void:
	var state := _mixed()
	state["family"] = &""
	state["choices"] = []
	_bind(state)
	check_true((_hud._tabs[&"style"][0] as Button).visible, "the families are offered")
	for box in _hud._plain_controls:
		check_true(box.visible, "the old controls stay")
	check_true(_hud._match_all.visible and not _hud._style.lock.visible, "no style actions it cannot do")
	_free_hud()


func test_a_session_without_styles_shows_none_and_the_panel_fits_its_content() -> void:
	var state := _mixed()
	state.erase("families")
	state.erase("choices")
	_bind(state)
	check_false((_hud._tabs[&"style"][0] as Button).visible, "no empty tab")
	_hud._root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_hud._root.size = Vector2(1280, 2000)
	_hud.fit_inspector()
	check_true(_hud._inspector.offset_bottom < 1000.0, "the panel is as tall as what it holds")
	_hud._root.size = Vector2(1280, 300)
	_hud.fit_inspector()
	check_true(_hud._inspector.offset_bottom <= 300.0, "and never taller than the screen")
	_free_hud()


func test_work_that_equals_what_stands_shows_no_draft_and_no_discard() -> void:
	var state := _mixed()
	state.merge({"draft_state": &"kept", "can_discard": true, "at_baseline": true}, true)
	var session := _bind(state)
	check_false(_hud._draft.visible or _hud._discard.visible, "nothing to save or discard")
	session.state["at_baseline"] = false
	session.changed.emit()
	check_true(_hud._draft.visible and _hud._discard.visible, "a real change brings both back")
	_free_hud()


func test_an_unfinished_design_is_deleted_on_the_second_press() -> void:
	var state := _mixed()
	state["templates_open"] = true
	var session := _bind(state)
	var delete: Button = null
	for button: Button in _hud._shelf_list.find_children("*", "Button", true, false):
		if button.text == "Delete":
			delete = button
	check_true(delete != null, "an unfinished design has a delete button")
	if delete != null:
		delete.pressed.emit()
		check_eq(session.actions, [], "the first press only asks")
		delete.pressed.emit()
		check_eq(session.actions, [[&"discard_draft", {"value": &"draft:design:kept-1"}]], "the second deletes")
	_free_hud()


func test_selected_buttons_keep_their_icons_readable() -> void:
	_bind(_mixed())
	var select := _hud._tool_buttons[&"select"] as Button
	check_eq(select.get_theme_color("icon_pressed_color"), Tokens.PEARL_0, "light on the selected fill")
	check_eq(_hud._primary.get_theme_color("icon_normal_color"), Tokens.PEARL_0, "and on the primary button")
	_free_hud()


# --- the real session -------------------------------------------------------------


func test_real_session_scopes_shuffles_and_undoes_only_what_it_changed() -> void:
	_free_hud()
	var session := BlockSession.new()
	if not session.get_snapshot().has("families"):
		check_true(false, "BM2.2's style snapshot is not in the session")
		return
	_hud = BlockBuilderHud.new()
	get_tree_root().add_child(_hud)
	_hud.bind_session(session)
	var panel: StylePanel = _hud._style
	var box := [0]
	session.plan_changed.connect(func() -> void: box[0] += 1)
	check_eq(panel.cards.size(), 10, "ten illustrated families")
	for id: StringName in panel.cards:
		check_false((panel.cards[id] as Button).get_meta("fallback_art"), "%s has its own art" % id)
	(panel.cards[&"victorian"] as Button).pressed.emit()
	check_eq(session.get_snapshot()["family"], &"victorian", "the card applies its family")
	check_eq(box[0], 1, "one press, one change")
	# A locked trim and a hand-set wall among automatic details.
	(panel.rows["trim"]["lock"] as Button).pressed.emit()
	var walls := (panel.rows["wall"]["control"] as Control).get_children()
	(walls[walls.size() - 1] as Button).pressed.emit()
	var held := _values(session, ["trim", "wall"])
	var states := _states(session, ["trim", "wall"])
	check_eq(states, ["locked", "custom"], "mixed with automatic details")
	(panel.scope_buttons[&"part"] as Button).pressed.emit()
	check_eq(session.get_snapshot()["scope"], &"part", "scope switched")
	panel.shuffle.pressed.emit()
	(panel.scope_buttons[&"building"] as Button).pressed.emit()
	var after_first := session.plan.to_dict()
	panel.shuffle.pressed.emit()
	check_eq(_values(session, ["trim", "wall"]), held, "shuffles keep the locked and the hand-set")
	check_true(session.plan.to_dict() != after_first, "the second shuffle changed something")
	check_true(session.undo(), "one undo")
	check_eq(session.plan.to_dict(), after_first, "takes back the second shuffle and nothing else")
	var changes: int = box[0]
	for i in 3:
		session.changed.emit()
	check_eq(box[0], changes, "refreshing requests nothing")
	_free_hud()


func _values(session: BlockSession, fields: Array) -> Array:
	return fields.map(func(field: String) -> Variant: return _choice(session, field).get("value"))


func _states(session: BlockSession, fields: Array) -> Array:
	return fields.map(func(field: String) -> Variant: return _choice(session, field).get("state"))


func _choice(session: BlockSession, field: String) -> Dictionary:
	for row: Dictionary in session.get_snapshot().get("choices", []):
		if row["field"] == field:
			return row
	return {}
