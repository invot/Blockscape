extends "res://tests/TestCase.gd"
## BM6.4 (lane H): what a link says and offers, the district card, the tags while a
## path is drawn and the builder's openings. The providers here are fixtures that
## answer with LinkRules, as BM6.1 and BM6.3 do.

const Text := preload("res://ui/build_mode/bm6_4_h/link_text.gd")
const LinkList := preload("res://ui/build_mode/bm6_4_h/link_list.gd")
const LinkPreview := preload("res://ui/build_mode/bm6_4_h/link_preview.gd")
const FenceSwatch := preload("res://ui/build_mode/bm6_4_h/fence_swatch.gd")


class FakeLinks:
	extends RefCounted
	var rows: Array = []
	var past: Array = []
	var calls: Array = []
	var refusal := ""

	func get_links(target_id: StringName) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for row: Dictionary in rows:
			var view := row.duplicate(true)
			view.merge({"target": target_id, "target_kind": &"building", "position": Vector3(1, 0, 2),
				"variants": [{"id": "door", "label": "Single door"}, {"id": "arch", "label": "Arch"}]})
			if row["state"] == "locked":
				view["issue"] = {"severity": &"advisory", "text": "This entrance is narrower than the path.",
					"remedy": "Unlock it to change it.", "focus": Vector3(3, 0, 4)}
			out.append(view)
		return out

	func link_action(_target: StringName, link_id: int, verb: StringName, value: Variant = null) -> bool:
		calls.append(verb)
		var done := LinkRules.act(rows, link_id, verb, value)
		refusal = done["reason"]
		if done["ok"]:
			past.append(rows)
			rows = done["rows"]
		return done["ok"]

	func undo() -> void:
		rows = past.pop_back()


class FakeBuilding:
	extends Resource
	var id := &"building_1"

	func get_inspect_kind() -> StringName:
		return &"building"

	func get_inspect_rows() -> Array[Dictionary]:
		return [{"label": "Storeys", "value": "2"}]


static func _row(state: String, sources: Array = ["path:path_1"]) -> Dictionary:
	return {"id": 1, "kind": "door", "sources": sources, "track": "3:3:0", "at_m": 2.4, "width_m": 1.0,
		"value": {}, "state": state}


static func _verbs(row: Dictionary) -> Array:
	return Text.actions(row).map(func(action: Dictionary) -> StringName: return action["verb"])


func test_states_offer_their_own_actions() -> void:
	check_eq(_verbs(_row("auto")), [&"customize", &"lock", &"disable"], "automatic, no other variant")
	check_eq(_verbs(_row("custom")), [&"lock", &"disable", &"restore"], "custom is already the player's")
	check_eq(_verbs(_row("locked")), [&"unlock"], "locked only unlocks")
	check_eq(_verbs(_row("custom", [])), [&"lock", &"restore"], "no source: nothing to disable")
	check_eq(_verbs(_row("off")), [&"restore"], "turned off")
	check_eq(_verbs(_row("offer")), [&"accept"], "a suggestion")


func test_words_name_cause_place_and_remedy() -> void:
	var row := _row("locked")
	check_eq(Text.line(row), "Left side door, locked", "one line: object, place, state")
	check_eq(Text.line(_row("auto")), "Left side door, follows the path", "automatic")
	check_eq(Text.line(_row("off")), "Left side door, turned off", "off")
	check_eq(Text.line(_row("auto"), true), "Left side door 2.4 m along, follows the path", "told apart")
	var gate := {"kind": "gate", "target_kind": &"fence", "track": "line", "at_m": 8.7, "state": "custom",
		"sources": [], "value": {"variant": "arch"}}
	check_eq(Text.line(gate), "Garden arch, your choice, no path", "a gate")
	check_eq(Text.line_named(gate), "Your choice, no path, 8.7 m along the fence", "on its own card")
	check_true(Text.issue_of(row).is_empty(), "locked with nothing wrong warns about nothing")
	row["issue"] = {"severity": &"advisory", "text": "Narrower than the path.", "remedy": "Unlock it to change it."}
	var issue := Text.issue_of(row)
	check_false(issue["blocking"], "a locked entrance is advisory")
	check_true(str(issue["text"]).contains("Unlock"), "remedy")
	check_eq(Text.line(_row("custom", [])), "Left side door, your choice, no path", "missing source")
	row["issue"] = {"severity": &"blocking", "text": "No room.", "remedy": "Move the path."}
	check_true(Text.issue_of(row)["blocking"], "blocking is told apart")


func test_one_variant_is_a_button_and_two_a_menu() -> void:
	var row := _row("auto")
	row["variants"] = [{"id": "door", "label": "Single door"}, {"id": "arch", "label": "Arch"}]
	var labels := Text.actions(row).map(func(action: Dictionary) -> String: return action["label"])
	check_true("Make it: Arch" in labels, "the current one is left out: %s" % [labels])
	row["variants"].append({"id": "double", "label": "Double doors"})
	labels = Text.actions(row).map(func(action: Dictionary) -> String: return action["label"])
	check_true("Change variant" in labels, "a choice of two")


func _button(list: Node, name: String) -> Button:
	return list.find_child(name, true, false) as Button


func test_card_locks_refuses_restores_and_undoes() -> void:
	var before: Object = ServiceLocator.get_service(&"building_links")
	var links := FakeLinks.new()
	links.rows = [_row("auto")]
	ServiceLocator.register(&"building_links", links)
	var card := InspectorCard.new()
	get_tree_root().add_child(card)
	card.show_target(FakeBuilding.new())
	var list := card.get_link_list()
	check_true(list.visible, "the entrance is listed")
	_button(list, "lock").pressed.emit()
	check_eq(links.rows[0]["state"], "locked", "locked through the card")
	check_true(_button(list, "lock") == null and _button(list, "unlock") != null, "the buttons follow")
	check_true(_button(list, "show") != null, "its location can be shown")
	var issue := list.find_child("Issue", true, false)
	check_true(issue != null and (issue.get_node("Text") as Label).text.contains("Unlock"), "and the remedy")
	check_false(links.link_action(&"building_1", 1, &"disable"), "a locked one refuses")
	check_true(links.refusal.contains("Unlock"), "with the remedy: " + links.refusal)
	_button(list, "unlock").pressed.emit()
	_button(list, "customize").pressed.emit()
	check_eq(links.rows[0]["state"], "custom", "customized")
	_button(list, "restore").pressed.emit()
	check_eq(links.rows[0]["state"], "auto", "restored")
	check_true(_button(list, "restore") == null, "the card shows it")
	links.undo()
	card.refresh_links()
	check_true(_button(list, "restore") != null, "undo brings the player's choice back")
	card.free()
	ServiceLocator.unregister(&"building_links", links)
	if before != null:
		ServiceLocator.register(&"building_links", before)


func test_stroke_tags_name_what_will_happen() -> void:
	var preview := LinkPreview.new()
	get_tree_root().add_child(preview)
	var door := _row("auto")
	door.merge({"target_kind": &"building", "position": Vector3.ZERO, "change": &"added"})
	var gate := {"id": 2, "kind": "gate", "target_kind": &"fence", "state": "auto", "value": {"form": "gate"},
		"position": Vector3(0, 0, 5), "change": &"added"}
	var kept := door.duplicate()
	kept.merge({"change": &"kept", "position": Vector3(4, 0, 0)}, true)
	preview.show_links({"rows": [door, gate, kept], "issues": [{"severity": &"blocking",
		"text": "No room for a gate.", "remedy": "Move the path.", "focus": Vector3.ONE}]})
	check_eq(preview.get_tag_texts(), ["New door", "New gate", "Blocked: here"] as Array[String],
		"one tag per change and problem")
	preview.show_links({})
	check_true(preview.get_tag_texts().is_empty(), "gone with the stroke")
	preview.free()


class FakeSession:
	extends RefCounted
	signal changed()
	signal message_posted(text: String)
	var actions: Array = []
	var links: Array = []
	var opening: Dictionary = {}

	func get_snapshot() -> Dictionary:
		return {"tool": &"select", "name": "Cottage", "mode": &"new", "primary_label": "Build it",
			"can_build": true, "selected": {}, "selection": [] as Array[int], "styles": [], "roofs": [],
			"windows": [], "materials": [], "paints": [], "roof_colors": [], "decor_items": [], "cut": {}, "can": {},
			"links": links, "opening": opening}

	func request_action(action: StringName, payload: Dictionary = {}) -> bool:
		actions.append([action, payload])
		return true

	func list_designs() -> Array[Dictionary]:
		return []


func test_builder_lists_openings_and_sends_actions() -> void:
	var before: Object = ServiceLocator.get_service(BlockBuilderHud.SERVICE_KEY)
	var hud := BlockBuilderHud.new()
	get_tree_root().add_child(hud)
	var session := FakeSession.new()
	session.links = [_row("offer")]
	session.opening = {"link_id": 0, "can": {"join_2": "", "join_3": "Only two windows here.",
		"lower": "There is nothing to step out onto here."}}
	hud.bind_session(session)
	var panel := hud.find_child("OpeningPanel", true, false)
	var links := hud.find_child("OpeningLinks", true, false) as Control
	check_true(panel != null and panel.visible and links.visible, "shown with nothing selected")
	check_true(_button(panel, "join_2") != null, "what is on offer")
	check_true(_button(panel, "join_3") == null, "what is not is left out")
	check_true(_button(panel, "lower").disabled, "the missing way out is explained")
	check_true(_button(links, "show") == null, "the district camera is not the builder's")
	_button(panel, "join_2").pressed.emit()
	_button(links, "accept").pressed.emit()
	check_eq(session.actions[0], [&"join_windows", {"count": 2}], "window set")
	check_eq(session.actions[1][0], &"link", "link verb")
	check_eq(session.actions[1][1]["verb"], &"accept", "accept")
	check_eq(session.actions[1][1]["value"]["state"], "offer", "with the offer row")
	session.links = []
	session.opening = {}
	session.changed.emit()
	check_false(panel.visible or links.visible, "nothing to say, nothing shown")
	hud.unbind_session()
	hud.free()
	if before != null:
		ServiceLocator.register(BlockBuilderHud.SERVICE_KEY, before)


func test_every_fence_style_has_its_own_picture() -> void:
	var seen: Dictionary = {}
	for kind: StringName in FenceSwatch.KINDS:
		var tile := ToolTile.new()
		tile.setup(StringName("fence:%s" % kind), String(kind), &"ti-fence")
		get_tree_root().add_child(tile)
		check_true(tile.has_node("Swatch"), "%s has a picture" % kind)
		seen[FenceSwatch.image(kind).get_data().hex_encode().md5_text()] = true
		tile.free()
	check_eq(seen.size(), 5, "no two alike")
	var gate := ToolTile.new()
	gate.setup(&"fence:gate", "Gate", &"ti-door")
	get_tree_root().add_child(gate)
	check_false(gate.has_node("Swatch"), "the tools keep their glyph")
	gate.free()


func test_no_category_label_is_cut() -> void:
	var column := CatalogColumn.new()
	get_tree_root().add_child(column)
	column.set_entries([{"id": &"design", "label": "Build your own", "icon": &"ti-hammer"},
		{"id": &"long", "label": "Fences and garden walls", "icon": &"ti-fence"}])
	for i in 2:
		var row := column.get_row(i)
		var text := row.get_theme_font(&"font").get_string_size(row.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			row.get_theme_font_size(&"font_size"))
		check_true(column.custom_minimum_size.x >= text.x + 4.0, "%s fits" % row.text)
	column.free()
