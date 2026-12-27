extends "res://tests/TestCase.gd"
## BM8.4 (lane H): the Garden card, the selected climbing plant and the climber
## tiles. The session here is a fixture in the shape of the BM8.5 interface; the
## windowed probe drives the real one.

const GardenPanel := preload("res://ui/build_mode/bm8_4_h/garden_panel.gd")
const ClimberCard := preload("res://ui/build_mode/bm8_4_h/climber_card.gd")
const MenuFit := preload("res://ui/build_mode/bm8_4_h/menu_fit.gd")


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


static func _species() -> Array:
	return [
		{"id": "ivy", "label": "English ivy", "needs_support": false, "colours": []},
		{"id": "rose", "label": "Climbing rose", "needs_support": true, "colours": [
			{"id": "red", "label": "Red", "color": Color("c0283c")}, {"id": "white", "label": "White", "color": Color.WHITE}]},
	]


static func _rose(status: String = "ok", pruned: int = 0) -> Dictionary:
	var rows: Array = []
	for spec: Array in [["coverage", 0.1, 1.0, 0.6], ["height_m", 0.0, 20.0, 0.0], ["spread_m", 0.0, 20.0, 0.0],
			["maturity", 0.05, 1.0, 0.5], ["density", 0.1, 1.0, 0.6], ["direction", -1.0, 1.0, 0.0]]:
		rows.append({"id": spec[0], "kind": "slider", "min": spec[1], "max": spec[2], "step": 0.05, "value": spec[3], "enabled": true})
	rows.append({"id": "bloom", "kind": "select", "value": "white", "options": []})
	var issues: Array = []
	if status == "lost":
		issues = [{"code": "climber_lost", "severity": "advisory", "reason": "The climbing rose doesn't grow now.",
			"remedy": "Move it to another place or remove it.", "target": 3}]
	return {"id": 3, "species": "rose", "label": "Climbing rose", "host_label": "Wall trellis", "status": status,
		"cost_cents": 4500, "pruned": pruned, "properties": rows, "issues": issues}


static func _state(tool: StringName = &"garden") -> Dictionary:
	return {"tool": tool, "climber_species": _species(), "climbers": [], "climber": {}, "climber_tool": "",
		"prune": {"mode": "cut", "radius_m": 0.35}, "selected": {}, "attachments": [], "attachment": {},
		"attachment_presets": [
			{"id": "porch_open", "type": "porch", "label": "Open porch", "hint": ""},
			{"id": "trellis_wall", "type": "trellis", "label": "Wall trellis", "hint": ""},
			{"id": "trellis_fan", "type": "trellis", "label": "Fan trellis", "hint": ""},
		]}


func _hud(session: FakeSession) -> BlockBuilderHud:
	var hud := BlockBuilderHud.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(hud)
	check_true(hud.bind_session(session), "binds")
	return hud


static func _find(node: Node, wanted: String) -> Node:
	return node.find_child(wanted, true, false)


static func _press(node: Node, wanted: String) -> void:
	(_find(node, wanted) as Button).pressed.emit()


## The part panel is one step away, behind More.
static func _press_more(hud: BlockBuilderHud) -> void:
	hud._more_button.pressed.emit()


func test_garden_card_comes_with_the_garden_tool_only() -> void:
	var session := FakeSession.new()
	session.state = _state()
	session.state["selected"] = {"w": 8.0, "d": 6.0, "floors": 2, "shape": "box", "roof": "gable"}
	var hud := _hud(session)
	_press_more(hud)
	var card: GardenPanel = _find(hud, "GardenPanel")
	check_true(card.visible, "card with the Garden tool")
	check_false(hud._inspector.visible, "in place of the part's panel")
	check_eq(card.species_buttons.keys(), ["ivy", "rose"], "species")
	check_eq(card.trellis_buttons.keys(), ["trellis_wall", "trellis_fan"], "trellis shapes only")
	for button: Button in card.find_children("*", "Button", true, false):
		check_eq(button.focus_mode, Control.FOCUS_NONE, "keys stay with the builder: " + button.text)
		check_ne(button.text, "Garden", "the rail's word is not repeated")
	check_eq(card.brush.focus_mode, Control.FOCUS_NONE, "and the slider")
	session.state["tool"] = &"select"
	session.changed.emit()
	check_false(card.visible, "gone with another tool")
	check_true(hud._inspector.visible, "the wall's panel is back")
	session.state = _state()
	session.state.erase("climber_species")
	session.changed.emit()
	check_false(card.visible, "a session without climbers shows none")
	hud.free()


func test_planting_trellises_and_pruning_send_their_actions() -> void:
	var session := FakeSession.new()
	session.state = _state()
	var hud := _hud(session)
	var card: GardenPanel = _find(hud, "GardenPanel")
	(card.species_buttons["rose"] as Button).pressed.emit()
	check_eq(session.calls.back(), [&"set_climber_tool", {"species": "rose"}], "arms planting")
	session.state.merge({"tool": &"climber", "climber_tool": "rose"}, true)
	session.changed.emit()
	check_true((card.species_buttons["rose"] as Button).button_pressed, "armed one marked")
	var fan: Button = card.trellis_buttons["trellis_fan"]
	fan.mouse_entered.emit()
	check_eq(session.previews.back(), [&"add_attachment", {"preset": &"trellis_fan"}], "hover previews")
	fan.pressed.emit()
	check_eq(session.calls.back(), [&"set_attachment_tool", {"preset": &"trellis_fan"}], "arms the trellis")
	session.state.merge({"tool": &"attach", "attachment_tool": "trellis_fan"}, true)
	session.changed.emit()
	check_true(card.visible and card.tab == &"trellises", "stays up while the trellis is drawn")
	card.show_tab(&"prune")
	_press(card, "grow")
	check_eq(session.calls.back(), [&"set_prune_tool", {"mode": "grow", "radius_m": 0.35}], "grow back")
	card.brush.value = 0.8
	check_almost(session.calls.back()[1]["radius_m"], 0.8, 0.001, "brush size")
	session.state["prune"]["radius_m"] = 0.8
	session.changed.emit()
	check_eq(card.brush_reading.text, "0.80 m", "read out follows the snapshot")
	var trellis := {"id": 7, "type": "trellis", "preset": "trellis_wall", "label": "Wall trellis", "status": "ok"}
	session.state = _state()
	session.state["attachments"] = [trellis]
	session.state["climbers"] = [{"id": 3, "label": "Climbing rose", "host_label": "Front wall", "status": "lost"}]
	session.changed.emit()
	check_eq((_find(card, "plant_3") as Button).text, "Climbing rose · lost its support", "a lost one says so")
	_press(card, "plant_3")
	check_eq(session.calls.back(), [&"select_climber", {"value": 3}], "and can be picked")
	_press(card, "built_7")
	check_eq(session.calls.back(), [&"select_attachment", {"value": 7}], "a trellis too")
	hud.free()


func test_selected_plant_is_replaced_coloured_shaped_and_previewed() -> void:
	var session := FakeSession.new()
	session.state = _state(&"select")
	session.state["climber"] = _rose()
	session.state["selected"] = {"w": 8.0, "d": 6.0, "floors": 2, "shape": "box", "roof": "gable"}
	var hud := _hud(session)
	_press_more(hud)
	var card: ClimberCard = _find(hud, "ClimberCard")
	check_true(card.visible and not hud._inspector.visible, "the plant's card has the side")
	check_eq(card.title.text, "Climbing plant", "the menu names it; the title does not repeat it")
	check_true(card.place.text.begins_with("On wall trellis"), "where it grows")
	check_eq(card.rows.keys(), ["coverage", "height_m", "spread_m", "maturity", "density", "direction"], "controls")
	check_eq(ClimberCard.text_of("height_m", 0.0), "As far as it gets", "no limit")
	check_eq(ClimberCard.text_of("direction", -0.4), "Left 40 %", "leaning")
	(card.rows["density"]["slider"] as HSlider).value = 0.8
	check_eq([session.calls.back()[0], session.calls.back()[1]["id"], session.calls.back()[1]["key"]], [&"set_climber", 3, "density"], "slider")
	check_almost(session.calls.back()[1]["value"], 0.8, 0.001, "its value")
	card.species_menu.item_selected.emit(0)
	check_eq(session.calls.back()[1], {"id": 3, "key": "species", "value": "ivy"}, "another species")
	check_eq(card.swatches.keys(), ["red", "white"], "bloom colours")
	var red: Button = card.swatches["red"]
	red.mouse_entered.emit()
	check_eq(session.previews.back(), [&"set_climber", {"id": 3, "key": "bloom", "value": "red"}], "colour previews")
	red.pressed.emit()
	check_eq(session.calls.back()[1], {"id": 3, "key": "bloom", "value": "red"}, "colour set")
	var sent := session.calls.size()
	card.full.button_pressed = true
	check_eq(session.previews.back()[1]["values"]["maturity"], 1.0, "full growth is previewed")
	var cleared := session.cleared
	session.changed.emit()
	check_eq(session.cleared, cleared, "and kept through a refresh")
	card.full.button_pressed = false
	check_true(session.cleared > cleared, "taken back")
	check_eq(session.calls.size(), sent, "the look ahead writes nothing")
	check_true(card.restore_button.disabled, "nothing cut yet")
	card.prune_button.pressed.emit()
	check_eq(session.calls.back(), [&"set_prune_tool", {"mode": "cut"}], "prune")
	session.state["climber"] = _rose("ok", 2)
	session.changed.emit()
	card.restore_button.pressed.emit()
	check_eq(session.calls.back(), [&"unprune_climber", {"id": 3}], "regrow this plant")
	card.reset_button.pressed.emit()
	check_eq(session.calls.back()[0], &"set_climber", "reset")
	check_eq(session.calls.back()[1]["id"], 3, "of the selected plant only")
	var values: Dictionary = session.calls.back()[1]["values"]
	check_eq([values["maturity"], values["bloom"], values.has("species")], [1.0, "", false], "defaults, same species")
	card.close_button.pressed.emit()
	check_eq(session.calls.back(), [&"select_climber", {"value": 0}], "back to the house")
	session.state["climber"] = {}
	session.changed.emit()
	check_true(hud._inspector.visible and not card.visible, "the wall behind it is within reach")
	hud.free()


func test_lost_support_is_explained_with_a_way_out() -> void:
	var session := FakeSession.new()
	session.state = _state(&"select")
	session.state["climber"] = _rose("lost")
	var hud := _hud(session)
	var card: ClimberCard = _find(hud, "ClimberCard")
	check_true(card.issues.get_child_count() > 0, "says why")
	check_true(card.place.text.contains("No charge"), "free while it is gone")
	check_false(card.prune_button.visible, "nothing to prune")
	_press(card, "move")
	check_eq(session.calls.back(), [&"move_climber", {"id": 3, "rehost": true}], "move it")
	card.remove_button.pressed.emit()
	check_eq(session.calls.back(), [&"remove_climber", {"id": 3}], "or take it out")
	hud.free()


func test_a_selected_trellis_offers_planting() -> void:
	var session := FakeSession.new()
	session.state = _state(&"select")
	session.state["attachment"] = {"id": 7, "type": "trellis", "preset": "trellis_wall", "label": "Wall trellis",
		"status": "ok", "cost_cents": 9000, "area_m2": 4.0, "properties": [], "slots": [], "matching": [], "issues": []}
	var hud := _hud(session)
	var planting: Node = _find(hud, "TrellisPlanting")
	check_true((planting as Control).visible, "offered on a trellis")
	_press(planting, "rose")
	check_eq(session.calls.back(), [&"add_climber", {"species": "rose"}], "plants on it")
	session.state["attachment"]["type"] = "porch"
	session.changed.emit()
	check_false((planting as Control).visible, "not on a porch's card")
	hud.free()


func test_climbers_and_mixed_planting_under_terrain_plants() -> void:
	var terrain: Array = FlyoutContent.terrain_tree({})
	var plants: Dictionary = terrain.filter(func(row: Dictionary) -> bool: return row["id"] == &"plants")[0]
	var labels: Array = plants["items"].map(func(row: Dictionary) -> String: return row["label"])
	var library: GDScript = load("res://assets/build-mode/climbers/climber_library.gd")
	for id: StringName in library.call("ids"):
		var label := str(library.call("info", id)["label"])
		check_eq(labels.count(label), 1, "one tile: " + label)
		check_true(plants["items"].any(func(row: Dictionary) -> bool:
			return row.get("action", &"") == StringName("prop_pick:climber_pick:%s" % id)), "answered by the climber tool")
	check_eq(FlyoutContent.CLIMBER_TILES.size(), library.call("ids").size(), "every species, no more")
	check_true(plants["items"].any(func(row: Dictionary) -> bool:
		return row["label"] == "Mixed planting" and row["action"] == &"brush:Mixed planting"), "the brush, by its new name")


class FakeView:
	extends RefCounted
	var plants: Array = []
	var removed := 0

	func lost_plants() -> Array:
		return plants

	func remove_lost(_ids: Array = []) -> bool:
		removed += 1
		plants = []
		return true


func test_lost_fence_plants_are_counted_only_while_there_are_any() -> void:
	var before: Object = ServiceLocator.get_service(LostClimberRows.SERVICE)
	var view := FakeView.new()
	ServiceLocator.register(LostClimberRows.SERVICE, view)
	check_eq(LostClimberRows.rows(), [], "nothing while every plant has its fence")
	view.plants = [{"id": &"climber_1", "species": "rose", "label": "Climbing rose", "reason": "The fence is gone.", "at": Vector3.ZERO},
		{"id": &"climber_2", "species": "ivy", "label": "English ivy", "reason": "The fence is gone.", "at": Vector3.ONE}]
	var rows := LostClimberRows.rows()
	check_eq([rows[0]["label"], rows[1]["label"]], ["Show 2 lost", "Remove 2 lost"], "how many")
	check_true(str(rows[0]["description"]).begins_with("2 climbers lost their support."), "and why")
	check_eq([rows[0]["action"], rows[1]["action"]], [LostClimberRows.SHOW, LostClimberRows.REMOVE], "go to them, remove them")
	var plants: Dictionary = FlyoutContent.terrain_tree({}).filter(func(row: Dictionary) -> bool: return row["id"] == &"plants")[0]
	check_eq(plants["items"][0]["action"], LostClimberRows.SHOW, "first in the Garden drawer")
	EventBus.action_requested.emit(LostClimberRows.REMOVE, null)
	check_eq(view.removed, 1, "removed through the service, which keeps the undo step")
	check_eq(LostClimberRows.rows(), [], "and the row goes")
	ServiceLocator.unregister(LostClimberRows.SERVICE, view)
	if before != null:
		ServiceLocator.register(LostClimberRows.SERVICE, before)


func test_the_drag_readout_calls_a_trellis_height_height() -> void:
	var readout := preload("res://ui/build_mode/bm3_3_h/gesture_readout.gd")
	var drawn := {"kind": &"attach", "size": Vector2(1.8, 2.2), "held": true}
	check_true(readout.lines(drawn).has("Depth 2.2 m"), "a floor has depth")
	var session := FakeSession.new()
	session.state = _state(&"attach")
	session.state["attachment_tool"] = "trellis_wall"
	var hud := _hud(session)
	check_true(readout.lines(hud._upright(drawn)).has("Height 2.2 m"), "drawing a trellis")
	session.state.merge({"tool": &"select", "attachment": {"type": "trellis"}}, true)
	check_true(hud._upright({"kind": &"attach_size"}).get("upright", false), "pulling its dots")
	session.state["attachment"] = {"type": "porch"}
	check_false(hud._upright(drawn).has("upright"), "a porch keeps its depth")
	hud.free()


func test_a_low_drop_down_opens_above_its_button() -> void:
	var button := Rect2(100, 600, 120, 30)
	check_eq(MenuFit.place(button, Rect2(100, 630, 120, 60)), 630.0, "below when it fits")
	check_eq(MenuFit.place(button, Rect2(100, 520, 120, 200)), 400.0, "above when it would cover the button")
	check_eq(MenuFit.place(Rect2(0, 50, 10, 30), Rect2(0, 0, 10, 700)), 0.0, "left alone with no room either way")
