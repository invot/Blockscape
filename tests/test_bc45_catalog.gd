extends "res://tests/TestCase.gd"
## BC4.5 — catalog tabs, swatches and inspector controls (lane H).
##
## The suite drives the real host and HUD with a fixture session: every tab has
## rows, Finishes has swatches, Exterior Details has controls and a blocked state,
## and the selection carries units, a blocked anchor and its own actions. It never
## needs a working Studio dispatch.

var _host: BuildingCreatorHudHost = null


class FixtureSession:
	extends RefCounted
	signal editor_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []
	## BC4.1's `select_tab` keeps the armed tool. The old fixture rewrote the tool
	## per tab; this flag keeps a test honest about a real session.
	var keep_tool_on_tab := false

	func get_editor_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_editor_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		match action:
			&"select_tab":
				var tab := StringName(str(payload.get("tab_id", &"structure")))
				snapshot["tab_id"] = tab
				var catalog: Dictionary = snapshot.get("catalog", {})
				var rows: Array = catalog.get(tab, [])
				if not keep_tool_on_tab and not rows.is_empty():
					snapshot["tool_id"] = StringName(str((rows[0] as Dictionary).get("id", &"")))
				snapshot["tool_state"] = (
					{
						"status": &"blocked",
						"reason": "The active story has no wall face to host this detail.",
					}
					if tab == &"details"
					else {}
				)
			&"select_tool":
				snapshot["tool_id"] = StringName(str(payload.get("tool_id", &"")))
			&"frame_view", &"top_view", &"oblique_view":
				pass
			&"select_story":
				snapshot["story_id"] = StringName(str(payload.get("story_id", &"")))
			&"set_property":
				# A real session updates its controls; the fixture must too, or a
				# refresh would read a stale live value back into the HUD.
				var property := StringName(str(payload.get("property", &"")))
				var value: Variant = payload.get("value", null)
				var controls: Array = snapshot.get("feature_controls", [])
				for row in controls:
					if row is Dictionary and StringName(str(row.get("id", &""))) == property:
						(row as Dictionary)["value"] = value
				snapshot["feature_controls"] = controls
			&"feature_action":
				pass
			&"selection_action":
				if StringName(str(payload.get("action_id", &""))) == &"reattach_anchor":
					var selection: Dictionary = snapshot.get("selection", {})
					selection["anchor_blocked"] = false
					selection["actions"] = [
						{"id": &"remove_anchor", "label": "Remove opening", "tone": 3},
					]
					snapshot["selection"] = selection
			_:
				return false
		editor_state_changed.emit()
		return true

	func last_request() -> Dictionary:
		return requests[requests.size() - 1] if not requests.is_empty() else {}


# --- catalog parsing ---------------------------------------------------------

func test_normalize_keeps_descriptor_extras_and_formats_units() -> void:
	var rows := CreatorCatalog.normalize([
		{
			"id": "brick",
			"label": "Brick",
			"family": "masonry",
			"swatch": "#b06a4f",
			"controls": [{"id": "height"}],
		}
	])
	check_eq(rows.size(), 1, "one row survives")
	check_eq(str(rows[0].get("family", "")), "masonry", "family reaches the HUD")
	var swatch: Dictionary = rows[0].get("swatch", {})
	check_eq(swatch.get("color", Color()), Color("#b06a4f"), "the swatch keeps its colour")
	check_eq((rows[0].get("controls", []) as Array).size(), 1, "controls reach the HUD")
	check_eq(CreatorCatalog.format_quantity(1.2, "m"), "1.20 m", "metres keep two decimals")
	check_eq(CreatorCatalog.format_quantity(3, "stories"), "3 stories", "counts read as whole units")
	check_eq(CreatorCatalog.format_quantity(0.4, "ratio"), "40%", "a ratio reads as a percent")
	check_eq(CreatorCatalog.format_quantity(12, ""), "12", "a bare number stays bare")


# --- tabs and families -------------------------------------------------------

func test_every_tab_renders_its_fixture_rows_and_family_filter() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var expected := {
		&"structure": 4,
		&"roofs": 4,
		&"openings": 3,
		&"finishes": 5,
		&"details": 3,
		&"site": 3,
		&"templates": 2,
	}
	for tab in CreatorCatalog.TAB_IDS:
		hud.select_tab(tab)
		check_eq(hud.get_active_tab(), tab, "%s becomes the active tab" % tab)
		check_false(hud.is_empty_state_visible(), "%s shows tiles, not the empty state" % tab)
		check_eq(hud.get_visible_tools(), int(expected[tab]), "%s renders its fixture rows" % tab)

	fake.requests.clear()
	hud.select_tab(&"details")
	check_eq(fake.requests.size(), 1, "a tab switch sends one intent")
	check_eq(
		fake.requests[0].get("action"),
		&"select_tab",
		"a tab switch leaves the tool context to the session"
	)
	check_eq(
		hud.get_family_ids(),
		[&"", &"porch", &"rails", &"shade"],
		"Details publishes All plus three explicit families"
	)
	var caption := hud.get_family_caption_label()
	check_true(
		caption != null and caption.visible and caption.text == "FAMILY",
		"the family chips carry an explicit label"
	)
	check_eq(hud.get_tool_state_text(), "Porch", "the active tool keeps its own name")
	var rails := hud.get_family_button(&"rails")
	check_true(rails != null, "the Rails chip exists")
	if rails != null:
		rails.pressed.emit()
		check_eq(hud.get_visible_tools(), 1, "the Rails filter leaves one tile")
		check_eq(hud.get_tool_state_text(), "Porch", "a filter keeps the selected tool")
	var all := hud.get_family_button(&"")
	if all != null:
		all.pressed.emit()
		check_eq(hud.get_visible_tools(), 3, "All restores every tile")
	_free_host()


# --- swatches and paint ------------------------------------------------------

func test_swatches_keep_the_chosen_finish_across_tabs() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	hud.select_tab(&"finishes")
	var panel := hud.get_panel_controls()
	check_true(panel != null, "the tool strip exists")
	if panel == null:
		_free_host()
		return
	check_eq(panel.get_swatch_ids().size(), 5, "every fixture finish has a swatch")
	check_true(
		panel.get_swatch_caption_text().begins_with("Finish: Stucco"),
		"the first finish is chosen and named"
	)
	var siding := panel.get_swatch_button(&"siding")
	check_true(siding != null, "the Siding swatch exists")
	check_eq(siding.focus_mode, Control.FOCUS_ALL, "a swatch is keyboard focusable")
	if siding != null:
		siding.pressed.emit()
	var last := fake.last_request()
	check_eq(last.get("action"), &"set_property", "a swatch sends the settings intent")
	var payload: Dictionary = last.get("payload", {})
	check_eq(payload.get("property"), &"finish", "the property is the finish")
	check_eq(payload.get("value"), &"siding", "the chosen finish id travels")
	check_eq(hud.get_chosen_finish(), &"siding", "the HUD remembers the choice")

	hud.select_tab(&"site")
	hud.select_tab(&"finishes")
	check_eq(hud.get_chosen_finish(), &"siding", "the choice survives two tab switches")
	check_true(panel.is_swatch_selected(&"siding"), "the chosen swatch renders as chosen")
	check_eq(panel.get_swatch_caption_text(), "Finish: Siding", "the caption names the choice")

	panel.get_scope_button(&"perimeter").pressed.emit()
	last = fake.last_request()
	payload = last.get("payload", {})
	check_eq(payload.get("property"), &"paint_scope", "a scope sends the paint scope")
	check_eq(payload.get("value"), &"perimeter", "the chosen scope travels")
	check_eq(hud.get_paint_scope(), &"perimeter", "the HUD remembers the scope")
	_free_host()


# --- tool controls -----------------------------------------------------------

func test_tool_controls_emit_set_property_with_units() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	hud.select_tab(&"details")
	var panel := hud.get_panel_controls()
	check_true(panel.is_control_visible(), "Details rows carry their advanced controls")
	var height := panel.get_control_node(&"height") as SpinBox
	check_true(height != null, "the Height stepper exists")
	check_true(height != null and height.suffix.contains("m"), "the stepper shows its unit")
	var skirt := panel.get_control_node(&"skirt") as CheckButton
	check_true(skirt != null, "the skirt toggle exists")
	var bracket := panel.get_control_node(&"bracket") as OptionButton
	check_true(bracket != null, "the bracket select exists")
	fake.requests.clear()
	if height != null:
		height.value = 4.2
	var last := fake.last_request()
	check_eq(last.get("action"), &"set_property", "a stepper sends the settings intent")
	check_eq((last.get("payload", {}) as Dictionary).get("property"), &"height", "the control id is the property")
	check_almost(
		float((last.get("payload", {}) as Dictionary).get("value", 0.0)),
		4.2,
		0.001,
		"the stepper value travels"
	)
	if skirt != null:
		skirt.button_pressed = false
	last = fake.last_request()
	check_eq((last.get("payload", {}) as Dictionary).get("property"), &"skirt", "a toggle sends its control id")
	check_eq((last.get("payload", {}) as Dictionary).get("value"), false, "the toggle value travels")
	if bracket != null:
		bracket.select(2)
		bracket.item_selected.emit(2)
	last = fake.last_request()
	check_eq((last.get("payload", {}) as Dictionary).get("property"), &"bracket", "a select sends its control id")
	check_eq((last.get("payload", {}) as Dictionary).get("value"), "steel", "the option text travels")
	for request in fake.requests:
		check_eq(request.get("action"), &"set_property", "controls never send another intent")
	_free_host()


# --- context panel -----------------------------------------------------------

func test_context_rows_units_actions_and_blocked_anchor() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var rows := hud.get_context_rows_text()
	check_true(rows.has("Width=1.20 m"), "a numeric width gains its unit")
	check_true(rows.has("Sill=0.90 m"), "a tone-2 row keeps its unit")
	var notes := "\n".join(hud.get_context_note_texts())
	check_true(notes.contains("Blocked anchor:"), "the blocked anchor is named in words")
	check_true(notes.contains("resized"), "the blocked anchor names its reason")

	var reattach := hud.get_context_action_button(&"reattach_anchor")
	check_true(reattach != null, "the selection publishes its own action")
	if reattach == null:
		_free_host()
		return
	check_eq(reattach.focus_mode, Control.FOCUS_ALL, "a selection action is keyboard focusable")
	reattach.pressed.emit()
	var last := fake.last_request()
	check_eq(last.get("action"), &"selection_action", "a selection action sends its own intent")
	var payload: Dictionary = last.get("payload", {})
	check_eq(payload.get("action_id"), &"reattach_anchor", "the action id travels")
	check_eq(payload.get("target_id"), &"opening_2", "the target id travels")
	check_true(
		hud.get_context_action_button(&"reattach_anchor") == null,
		"the fixture replaces the action after it runs"
	)
	check_false(
		"\n".join(hud.get_context_note_texts()).contains("Blocked anchor"),
		"the blocked note clears when the anchor is fixed"
	)
	_free_host()


# --- hints, collapse, focus and layout ---------------------------------------

func test_tool_hint_and_blocked_state_are_explicit_text() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	_bind(host)
	var hud := host.get_hud()
	hud.select_tab(&"details")
	var panel := hud.get_panel_controls()
	check_true(panel.get_state_text().begins_with("Blocked:"), "a blocked tool says Blocked in words")
	check_true(panel.get_state_text().contains("wall face"), "the blocked line names the reason")
	check_true(panel.get_state_text().contains("host this detail"), "the reason is not truncated")
	check_true(panel.get_hint_text().contains("Porch"), "the tool hint names the tool")
	check_true(panel.get_hint_text().contains("stoop"), "the tool hint explains the gesture")
	hud.select_tab(&"structure")
	check_eq(panel.get_state_text(), "Ready", "a valid tool says Ready in words")
	check_true(panel.get_hint_text().contains("Block"), "the structure hint follows the tab")
	_free_host()


func test_linked_story_context_is_named_and_top_view_is_on_screen() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var note := hud.get_story_link_note()
	check_true(note != null and note.visible, "a linked story is announced below the list")
	if note != null:
		check_true(note.text.contains("linked"), "the note says the stack is linked")
	hud.select_story(&"story_b")
	if note != null:
		check_true(
			note.text.begins_with("Linked story"),
			"selecting a linked story names it as the active one"
		)
	check_eq(hud.get_tool_state_text(), "Block", "the top bar still names the active tool")
	var top := hud.get_view_button(&"top_view")
	var oblique := hud.get_view_button(&"oblique_view")
	check_true(top != null, "the top view has a visible control")
	check_true(oblique != null, "the oblique view has a visible control")
	check_eq(top.focus_mode, Control.FOCUS_ALL, "the top view control is keyboard focusable")
	if top != null:
		top.pressed.emit()
	check_eq(fake.last_request().get("action"), &"top_view", "the control sends the named view intent")
	_free_host()


func test_catalog_collapse_keeps_the_session_and_tools() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	hud.select_tab(&"finishes")
	host.layout_for_size(Vector2(1280, 720))
	var tall := hud.get_catalog_height()
	check_true(tall > 120.0, "the catalog is open on the fixture content")
	var session := host.get_session()
	hud.get_catalog_collapse_button().pressed.emit()
	check_true(hud.is_catalog_collapsed(), "the collapse control reports its state")
	check_false(hud.get_panel_controls().visible, "the tool strip hides with the tiles")
	host.layout_for_size(Vector2(1280, 720))
	check_true(hud.get_catalog_height() < tall, "the collapsed catalog is shorter")
	check_eq(host.get_session(), session, "collapsing keeps the session bound")
	check_eq(hud.get_active_tab(), &"finishes", "collapsing keeps the active tab")
	check_eq(hud.get_chosen_finish(), &"stucco", "collapsing keeps the chosen swatch")
	check_eq(fake.requests.size(), 1, "collapsing sends no intent")
	hud.get_catalog_collapse_button().pressed.emit()
	check_false(hud.is_catalog_collapsed(), "the control expands again")
	check_true(hud.get_panel_controls().visible, "the tool strip returns")
	check_true(hud.get_visible_tools() > 0, "the tiles return")
	_free_host()


func test_keyboard_focus_and_enter_activate_a_tile() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var tile := hud.get_tool_tile(&"block")
	check_true(tile != null, "the Block tile exists")
	if tile == null:
		_free_host()
		return
	check_eq(tile.focus_mode, Control.FOCUS_ALL, "a tile accepts keyboard focus")
	var event := InputEventAction.new()
	event.action = &"ui_accept"
	event.pressed = true
	tile._gui_input(event)
	var last := fake.last_request()
	check_eq(last.get("action"), &"select_tool", "Enter on a focused tile arms the tool")
	check_eq((last.get("payload", {}) as Dictionary).get("tool_id"), &"block", "the tile sends its own id")
	check_eq(
		hud.get_tab_button(&"roofs").focus_mode, Control.FOCUS_ALL, "a tab accepts keyboard focus"
	)
	hud.select_tab(&"finishes")
	var reattach := hud.get_context_action_button(&"reattach_anchor")
	check_true(reattach != null and reattach.focus_mode == Control.FOCUS_ALL, "a context action accepts focus")
	check_eq(
		hud.get_catalog_collapse_button().focus_mode,
		Control.FOCUS_ALL,
		"the collapse control accepts focus"
	)
	_free_host()


func test_compact_and_wide_layouts_keep_panels_inside_and_apart() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	_bind(host)
	var hud := host.get_hud()
	for viewport in [Vector2(1280, 720), Vector2(1920, 1080)]:
		host.layout_for_size(viewport)
		var rects := hud.get_panel_rects()
		# Docked (2026-12-10): chip, utility bar, right-edge side panel, and a
		# full-width catalog along the bottom edge.
		check_eq(rects.size(), 4, "four docked panels at %s" % viewport)
		var bounds := Rect2(Vector2.ZERO, viewport)
		for rect in rects:
			check_true(bounds.encloses(rect), "every panel stays on screen at %s" % viewport)
		var catalog: Rect2 = rects[3]
		var side: Rect2 = rects[2]
		check_true(
			side.end.y <= catalog.position.y + 0.01,
			"the catalog and the side panel stay apart at %s" % viewport
		)
		check_true(catalog.size.y <= hud.CATALOG_HEIGHT + 0.01, "the catalog stays at its cap")
		check_true(catalog.size.y > 120.0, "the catalog keeps a usable height")
		var columns := hud.get_tool_columns()
		check_true(columns >= 3 and columns <= 14, "tile columns stay in the 3–14 band")
		var hint := hud.get_tab_hint_label()
		check_true(
			hint.size.x <= catalog.size.x - 32.0 + 0.01,
			"the tab hint fits the catalog at %s" % viewport
		)
	_free_host()


func test_hud_clicks_never_mutate_the_preview_or_the_city() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var root := get_tree_root()
	if root == null:
		_free_host()
		return
	var viewport := root.get_visible_rect().size
	host.layout_for_size(viewport)
	check_eq(hud.mouse_filter, Control.MOUSE_FILTER_IGNORE, "the HUD root lets the pointer through")
	for panel in hud.get_panels():
		check_eq(panel.mouse_filter, Control.MOUSE_FILTER_STOP, "each panel stops its own clicks")
	var catalog: Rect2 = hud.get_panel_rects()[3]
	var before := fake.requests.size()
	_push_click(root, catalog.position + Vector2(5, 5))
	check_eq(fake.requests.size(), before, "a click on the catalog chrome sends no intent")
	hud.get_tab_button(&"roofs").pressed.emit()
	check_eq(fake.last_request().get("action"), &"select_tab", "a tab click sends one tab intent")
	var forbidden: Array[StringName] = [
		&"frame_view", &"top_view", &"oblique_view", &"apply_lot", &"save_and_place", &"save_template"
	]
	for request in fake.requests:
		check_false(
			forbidden.has(StringName(str(request.get("action", &"")))),
			"HUD clicks never send a preview or city intent"
		)
	_free_host()


# --- BC4.1 integration: feature_catalog, live state and the long panel -------

func test_feature_catalog_fills_gaps_and_merges_with_the_old_catalog() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	snap["catalog"] = {
		&"structure": [
			_row("block", "Block", "shell", "ti-square-rounded"),
			_row("wall", "Full wall", "shell", "ti-square"),
		],
	}
	snap["feature_catalog"] = {
		&"structure": [_row("curve", "Arc wall", "shell", "ti-vector-bezier-2")],
		&"roofs": [
			_row("gable", "Gable", "pitched", "ti-home-2"),
			_row("hip", "Hip", "pitched", "ti-home"),
		],
		&"finishes": [
			_row("stucco", "Stucco", "stucco", "ti-droplet", {"swatch": "#e8e0d2"}),
			_row("siding", "Siding", "siding", "ti-droplet", {"swatch": "#b9c4ae"}),
		],
	}
	snap["tool_id"] = &"block"
	fake.snapshot = snap
	host.refresh()
	check_eq(hud.get_visible_tools(), 3, "Structure keeps its rows and gains the feature delta")
	hud.select_tab(&"roofs")
	check_eq(hud.get_visible_tools(), 2, "the Roofs tab renders feature_catalog rows")
	check_false(hud.is_empty_state_visible(), "a feature tab is not empty when only feature_catalog has rows")
	hud.select_tab(&"finishes")
	# A tab switch keeps the armed tool, so the finish strip appears when a finish
	# tile arms the paint tool, not before.
	var finish_tile := hud.get_tool_tile(&"stucco")
	check_true(finish_tile != null, "the real Stucco tile is rendered")
	if finish_tile != null:
		finish_tile.activate()
	check_eq(hud.get_panel_controls().get_swatch_ids().size(), 2, "real finish rows become swatches")
	var siding := hud.get_panel_controls().get_swatch_button(&"siding")
	check_true(siding != null, "a real finish row's swatch is a button")
	if siding != null:
		siding.pressed.emit()
	var last := fake.last_request()
	check_eq(last.get("action"), &"set_property", "a real swatch sends the settings intent")
	check_eq((last.get("payload", {}) as Dictionary).get("property"), &"finish", "the property is finish")
	_free_host()


func test_armed_tool_keeps_its_title_and_strip_on_another_tab() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	fake.keep_tool_on_tab = true
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	snap["catalog"] = {&"structure": [_row("block", "Block", "shell", "ti-square-rounded")]}
	snap["feature_catalog"] = {
		&"roofs": [
			_row("gable", "Gable", "pitched", "ti-home-2", {"hint": "Drag a roof footprint."}),
		],
	}
	snap["tab_id"] = &"roofs"
	snap["tool_id"] = &"gable"
	snap["tool_owner"] = &"feature"
	fake.snapshot = snap
	host.refresh()
	check_eq(hud.get_tool_state_text(), "Gable", "the top bar names the roof tool")
	hud.select_tab(&"structure")
	check_eq(fake.last_request().get("action"), &"select_tab", "the tab switch sends one tab intent")
	check_eq(hud.get_tool_state_text(), "Gable", "the armed tool keeps its name on another tab")
	var panel := hud.get_panel_controls()
	check_true(panel.get_hint_text().contains("Gable"), "the strip keeps the armed tool's hint")
	check_true(panel.get_hint_text().contains("roof footprint"), "the hint is the owning tab's hint")
	check_eq(panel.get_state_text(), "Ready", "a valid armed tool still reads Ready")
	_free_host()


func test_feature_controls_publish_the_session_values() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	snap["tab_id"] = &"details"
	snap["tool_id"] = &"porch"
	snap["tool_state"] = {}
	snap["feature_controls"] = [
		{
			"id": "height",
			"label": "Height",
			"kind": "stepper",
			"unit": "m",
			"min": 2.0,
			"max": 8.0,
			"step": 0.1,
			"default": 3.0,
			"value": 4.5,
		},
		{"id": "skirt", "label": "Foundation skirt", "kind": "toggle", "default": true, "value": false},
		{
			"id": "bracket",
			"label": "Bracket",
			"kind": "select",
			"options": ["none", "wood", "steel"],
			"default": "wood",
			"value": "steel",
		},
	]
	fake.snapshot = snap
	host.refresh()
	var panel := hud.get_panel_controls()
	var height := panel.get_control_node(&"height") as SpinBox
	var skirt := panel.get_control_node(&"skirt") as CheckButton
	var bracket := panel.get_control_node(&"bracket") as OptionButton
	check_true(height != null and is_equal_approx(height.value, 4.5), "the stepper shows the session value")
	check_true(skirt != null and skirt.button_pressed == false, "the toggle shows the session value")
	check_true(
		bracket != null and bracket.get_item_text(bracket.selected) == "steel",
		"the select shows the session value"
	)
	_free_host()


func test_feature_context_rows_offer_their_feature_action() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	snap["tool_state"] = {}
	snap["feature_context"] = [
		{"label": "Stories", "value": "5 · 2 stacks", "tone": 0},
		{
			"label": "Anchors",
			"value": "2 openings need a wall",
			"tone": 2,
			"action": "recover_anchors",
			"payload": {},
		},
	]
	fake.snapshot = snap
	host.refresh()
	check_true(hud.get_context_rows_text().has("Stories=5 · 2 stacks"), "the stack summary is rendered")
	var anchor := hud.get_context_action_button(&"recover_anchors")
	check_true(anchor != null, "the recovery row offers its action")
	if anchor == null:
		_free_host()
		return
	check_eq(anchor.focus_mode, Control.FOCUS_ALL, "a feature action is keyboard focusable")
	anchor.pressed.emit()
	var last := fake.last_request()
	check_eq(last.get("action"), &"feature_action", "a feature row sends feature_action")
	var payload: Dictionary = last.get("payload", {})
	check_eq(payload.get("op"), &"recover_anchors", "the op travels")
	_free_host()


func test_feature_action_buttons_name_their_targets() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	snap["tool_state"] = {}
	var selection: Dictionary = snap["selection"]
	selection["actions"] = []
	snap["selection"] = selection
	snap["feature_context"] = [
		{
			"label": "Opening",
			"value": "The wall moved.",
			"tone": 2,
			"action": "remove_opening",
			"payload": {"opening_id": "opening_1"},
		},
		{
			"label": "Opening",
			"value": "The wall moved.",
			"tone": 2,
			"action": "remove_opening",
			"payload": {"opening_id": "opening_2"},
		},
	]
	fake.snapshot = snap
	host.refresh()
	var texts := hud.get_context_action_texts()
	check_eq(texts.size(), 2, "both opening rows offer a button")
	check_true(texts.size() == 2 and texts[0].contains("Opening 1"), "the first button names its opening")
	check_true(texts.size() == 2 and texts[1].contains("Opening 2"), "the second button names its opening")
	check_true(texts.size() == 2 and texts[0] != texts[1], "two targets never read as one button")
	_free_host()


func test_the_finish_ring_and_scope_follow_the_session_controls() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	snap["tab_id"] = &"finishes"
	snap["tool_id"] = &"stucco"
	snap["tool_state"] = {}
	snap["feature_controls"] = [
		{
			"id": "finish",
			"label": "Finish",
			"kind": "select",
			"options": ["stucco", "siding"],
			"value": "stucco",
		},
		{
			"id": "paint_scope",
			"label": "Paint scope",
			"kind": "select",
			"options": ["face", "perimeter"],
			"value": "perimeter",
		},
	]
	fake.snapshot = snap
	host.refresh()
	var panel := hud.get_panel_controls()
	check_eq(hud.get_chosen_finish(), &"stucco", "the session's finish seeds the ring")
	check_eq(hud.get_paint_scope(), &"perimeter", "the session's scope seeds the chip")
	check_true(panel.is_swatch_selected(&"stucco"), "the published finish renders as chosen")
	check_true(
		panel.get_scope_button(&"perimeter").button_pressed, "the published scope renders pressed"
	)
	check_eq(panel.get_swatch_caption_text(), "Finish: Stucco", "the caption names the finish")

	# Arming another finish tile is the session's move, not the HUD's: a refresh
	# carries the new live values and no swatch was pressed.
	snap["tool_id"] = &"siding"
	snap["feature_controls"] = [
		{
			"id": "finish",
			"label": "Finish",
			"kind": "select",
			"options": ["stucco", "siding"],
			"value": "siding",
		},
		{
			"id": "paint_scope",
			"label": "Paint scope",
			"kind": "select",
			"options": ["face", "perimeter"],
			"value": "face",
		},
	]
	fake.snapshot = snap
	host.refresh()
	check_eq(hud.get_chosen_finish(), &"siding", "the ring follows an armed finish tile")
	check_eq(hud.get_paint_scope(), &"face", "the chip follows the session's reset scope")
	check_true(panel.is_swatch_selected(&"siding"), "the new finish renders as chosen")
	check_eq(panel.get_swatch_caption_text(), "Finish: Siding", "the caption follows the finish")
	check_true(panel.get_scope_button(&"face").button_pressed, "the reset scope renders pressed")
	_free_host()


func test_a_swatch_press_keeps_its_widget_and_focus() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	snap["tab_id"] = &"finishes"
	snap["tool_id"] = &"stucco"
	snap["tool_state"] = {}
	snap["feature_controls"] = [
		{
			"id": "finish",
			"label": "Finish",
			"kind": "select",
			"options": ["stucco", "siding"],
			"value": "stucco",
		},
		{
			"id": "paint_scope",
			"label": "Paint scope",
			"kind": "select",
			"options": ["face", "perimeter"],
			"value": "face",
		},
	]
	fake.snapshot = snap
	host.refresh()
	var panel := hud.get_panel_controls()
	var siding := panel.get_swatch_button(&"siding")
	check_true(siding != null, "the Siding swatch exists")
	if siding == null:
		_free_host()
		return
	siding.grab_focus()
	check_true(siding.has_focus(), "the swatch takes keyboard focus")
	siding.pressed.emit()
	var after := panel.get_swatch_button(&"siding")
	check_true(after == siding, "the pressed swatch is not rebuilt")
	check_true(siding.has_focus(), "focus stays on the pressed swatch")
	check_true(panel.is_swatch_selected(&"siding"), "the pressed swatch renders as chosen")
	_free_host()


func test_tool_state_warns_when_blockers_exist_without_a_published_state() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	snap.erase("tool_state")
	snap["issues"] = [
		{"severity": "blocking", "reason": "Story 2 has no exterior wall."},
		{"severity": "blocking", "reason": "Story 3 has no exterior wall."},
	]
	fake.snapshot = snap
	host.refresh()
	var state := hud.get_panel_controls().get_state_text()
	check_true(state.begins_with("Warning:"), "blockers never render as Ready")
	check_true(state.contains("2 blocking issues"), "the warning counts the blockers")
	check_eq(
		hud.get_panel_controls().get_state_text(),
		state,
		"the state is stable across a refresh"
	)
	_free_host()


func test_side_panel_bounds_twenty_stories_and_many_issues() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	var stories: Array = []
	for index in 20:
		stories.append({"id": StringName("story_%d" % index), "label": str(index + 1), "height_m": 2.8})
	snap["stories"] = stories
	var issues: Array = []
	for index in 38:
		issues.append(
			{"severity": "blocking", "reason": "Story %d has no closed exterior yet." % (index % 20 + 1)}
		)
	snap["issues"] = issues
	fake.snapshot = snap
	host.refresh()
	host.layout_for_size(Vector2(1600, 900))
	# Docked: the side panel fills the right edge from under the utility bar down
	# to the catalog drawer (2026-12-10 layout).
	var rects := hud.get_panel_rects()
	var designed: float = rects[3].position.y - rects[2].position.y - hud.EDGE * 0.5
	check_almost(hud.get_side_panel_height(), designed, 1.0, "the side panel takes the designed height")
	check_true(
		hud.get_side_min_height() <= hud.get_side_panel_height() + 0.5,
		"the content no longer forces the panel past the screen"
	)
	check_true(
		hud.get_side_content_height() > hud.get_side_scroll_height(),
		"the long context column needs its bounded scroll"
	)
	check_eq(
		hud.get_side_scroll().vertical_scroll_mode,
		ScrollContainer.SCROLL_MODE_AUTO,
		"the column scrolls only when needed"
	)
	check_eq(
		hud.get_side_scroll().mouse_filter,
		Control.MOUSE_FILTER_STOP,
		"the scroll captures its own wheel and clicks"
	)
	check_eq(hud.get_side_footer().get_child_count(), 3, "the primary actions stay pinned below the scroll")
	for child in hud.get_side_footer().get_children():
		check_eq((child as Control).focus_mode, Control.FOCUS_ALL, "a pinned action keeps keyboard focus")
	_free_host()


func test_logical_layout_divides_the_canvas_scale() -> void:
	check_true(
		BuildingCreatorHud.logical_size(Vector2(1280, 720), Vector2(0.8, 0.8)).is_equal_approx(
			Vector2(1600, 900)
		),
		"a 1280 x 720 window lays out the 1600 x 900 canvas"
	)
	check_true(
		BuildingCreatorHud.logical_size(Vector2(1920, 1080), Vector2(1.2, 1.2)).is_equal_approx(
			Vector2(1600, 900)
		),
		"a 1920 x 1080 window lays out the same canvas"
	)
	check_eq(
		BuildingCreatorHud.logical_size(Vector2(1600, 900), Vector2.ZERO),
		Vector2(1600, 900),
		"a zero scale falls back to the visible size"
	)


func test_packed_option_lists_render_and_empty_lists_have_no_select() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	snap["tab_id"] = &"details"
	snap["tool_id"] = &"porch"
	snap["tool_state"] = {}
	snap["feature_controls"] = [
		{
			"id": "columns",
			"label": "Posts",
			"kind": "select",
			"options": PackedStringArray(["none", "corners", "evenly"]),
			"default": "corners",
			"value": "corners",
		},
		{
			"id": "empty_choice",
			"label": "Empty choice",
			"kind": "select",
			"options": PackedStringArray(),
			"default": "",
			"value": "",
		},
	]
	fake.snapshot = snap
	host.refresh()
	var panel := hud.get_panel_controls()
	var columns := panel.get_control_node(&"columns") as OptionButton
	check_true(columns != null, "a PackedStringArray select builds its OptionButton")
	if columns == null:
		_free_host()
		return
	check_eq(columns.item_count, 3, "every packed option gets an item")
	check_eq(columns.get_item_text(columns.selected), "corners", "the default value is shown")
	check_true(
		panel.get_control_node(&"empty_choice") == null,
		"an empty option list builds no stray select"
	)
	fake.requests.clear()
	columns.select(2)
	columns.item_selected.emit(2)
	var last := fake.last_request()
	check_eq(last.get("action"), &"set_property", "a packed select sends the settings intent")
	check_eq(
		(last.get("payload", {}) as Dictionary).get("value"),
		"evenly",
		"the packed option text travels"
	)
	check_eq(columns.get_item_text(columns.selected), "evenly", "the select shows the new choice")
	host.refresh()
	var after := panel.get_control_node(&"columns") as OptionButton
	check_true(after == columns, "a value change does not rebuild the select")
	check_true(
		after != null and after.get_item_text(after.selected) == "evenly",
		"a refresh keeps the non-default choice"
	)
	_free_host()


func test_legacy_option_controls_build_selects_and_keep_their_choice() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := _bind(host)
	var hud := host.get_hud()
	var snap := _fixture_snapshot()
	snap["tab_id"] = &"openings"
	snap["tool_id"] = &"door"
	snap["tool_state"] = {}
	# Model the legacy publisher with the real Door options and values: no
	# `kind`. This stays true if FacadeCatalog later declares the kind itself.
	var controls: Array = []
	for raw in FacadeCatalog.controls(&"door"):
		var row: Dictionary = (raw as Dictionary).duplicate(true)
		row.erase("kind")
		controls.append(row)
	var trim_row := {}
	for raw in controls:
		if str((raw as Dictionary).get("id", "")) == "trim":
			trim_row = raw
	check_false(trim_row.is_empty(), "the Door publishes a Trim control")
	check_false(trim_row.has("kind"), "the legacy Trim descriptor has no explicit kind")
	controls.append({
		"id": "explicit_step", "label": "Explicit step", "kind": "stepper",
		"min": 0.0, "max": 4.0, "step": 0.5, "value": 1.5,
		"options": ["wide", "narrow"],
	})
	controls.append({
		"id": "legacy_empty", "label": "Legacy empty",
		"options": PackedStringArray(), "value": "",
	})
	snap["feature_controls"] = controls
	fake.snapshot = snap
	host.refresh()
	var panel := hud.get_panel_controls()
	var trim := panel.get_control_node(&"trim") as OptionButton
	var height := panel.get_control_node(&"height") as SpinBox
	var explicit_step := panel.get_control_node(&"explicit_step") as SpinBox
	check_true(trim != null, "a legacy option-bearing descriptor builds an OptionButton")
	check_true(height != null, "a numeric descriptor without options stays a SpinBox")
	check_true(explicit_step != null, "an explicit stepper kind wins over its option list")
	check_true(
		panel.get_control_node(&"legacy_empty") == null,
		"an empty legacy option list builds no stray select"
	)
	if trim == null:
		_free_host()
		return
	check_eq(trim.item_count, 5, "every Trim choice gets an item")
	check_eq(trim.get_item_text(trim.selected), "trim_flat_90", "the Door's Trim value is shown")
	var chosen := -1
	for index in trim.item_count:
		if trim.get_item_text(index) == "trim_flat_60":
			chosen = index
	check_true(chosen >= 0, "the real Trim options contain a non-default choice")
	if chosen < 0:
		_free_host()
		return
	fake.requests.clear()
	trim.select(chosen)
	trim.item_selected.emit(chosen)
	var last := fake.last_request()
	check_eq(last.get("action"), &"set_property", "a legacy select sends the settings intent")
	check_eq(
		(last.get("payload", {}) as Dictionary).get("property"),
		&"trim",
		"the Trim control id travels"
	)
	check_eq(
		(last.get("payload", {}) as Dictionary).get("value"),
		"trim_flat_60",
		"the chosen Trim text travels"
	)
	host.refresh()
	var after := panel.get_control_node(&"trim") as OptionButton
	check_true(after == trim, "a refresh keeps the same Trim select")
	check_true(
		after != null and after.get_item_text(after.selected) == "trim_flat_60",
		"the non-default Trim stays selected across a refresh"
	)
	_free_host()


func test_door_legacy_options_seed_and_round_trip_in_the_session() -> void:
	var tools := StudioFeatureTools.new()
	check_true(tools.set_tool(&"door"), "the real Door tool arms without a draft")
	check_true(tools.has_control(&"trim"), "the Door's Trim control is live")
	check_true(tools.has_control(&"frame"), "the Door's Frame control is live")
	check_true(tools.has_control(&"glass"), "the Door's Glass control is live")
	check_true(tools.set_control(&"trim", "trim_flat_60"), "a non-default Trim is accepted")
	check_true(tools.set_control(&"frame", "frame_steel"), "a non-default Frame is accepted")
	check_true(tools.set_control(&"glass", "glass_tinted"), "a non-default Glass is accepted")
	check_eq(tools.get_control_values().get(&"trim"), "trim_flat_60", "Trim reaches the tool")
	check_eq(tools.get_control_values().get(&"frame"), "frame_steel", "Frame reaches the tool")
	check_eq(tools.get_control_values().get(&"glass"), "glass_tinted", "Glass reaches the tool")
	var published := {}
	for raw in tools.get_controls():
		var row: Dictionary = raw
		published[str(row.get("id", ""))] = row.get("value")
	check_eq(published.get("trim"), "trim_flat_60", "the published Trim keeps the choice")
	check_eq(published.get("frame"), "frame_steel", "the published Frame keeps the choice")
	check_eq(published.get("glass"), "glass_tinted", "the published Glass keeps the choice")
	check_false(tools.set_control(&"trim", "purple"), "an unknown Trim is refused")
	check_eq(
		tools.get_control_values().get(&"trim"),
		"trim_flat_60",
		"a refused Trim keeps the chosen value"
	)
	# The seed is only for named choices. A Details placement column must stay
	# out of the live controls, or the HUD would override the placement geometry.
	var porch := StudioFeatureTools.new()
	check_true(porch.set_tool(&"porch"), "the real Porch tool arms without a draft")
	check_true(porch.has_control(&"columns"), "the Porch's option control is live")
	check_false(porch.has_control(&"width"), "a Details placement width stays out of the controls")
	check_false(
		porch.has_control(&"elevation_offset"),
		"a Details placement offset stays out of the controls"
	)


func test_feature_tool_reads_packed_options_and_refuses_an_empty_select() -> void:
	var tools := StudioFeatureTools.new()
	check_true(tools.set_tool(&"porch"), "the real Porch tool arms without a draft")
	check_true(tools.set_control(&"columns", "evenly"), "a PackedStringArray option is accepted")
	check_eq(
		tools.get_control_values().get(&"columns"),
		"evenly",
		"the chosen option reaches the tool's values"
	)
	check_false(tools.set_control(&"columns", "purple"), "an unknown option is refused")
	check_eq(
		tools.get_control_values().get(&"columns"),
		"evenly",
		"a refusal keeps the old value"
	)
	var rows: Array[Dictionary] = tools._control_rows
	rows.append({
		"id": &"empty_choice",
		"label": "Empty choice",
		"kind": "select",
		"options": PackedStringArray(),
		"default": "",
	})
	tools._control_rows = rows
	tools._controls[&"empty_choice"] = ""
	check_false(
		tools.set_control(&"empty_choice", "anything"),
		"a select with empty options refuses a value"
	)
	check_eq(
		tools.get_control_values().get(&"empty_choice"),
		"",
		"a refused empty select keeps its value"
	)
	check_eq(
		StudioFeatureTools._option_list(PackedStringArray()).size(),
		0,
		"an empty packed list has no choices"
	)
	check_eq(StudioFeatureTools._option_list(["a", "b"]).size(), 2, "a plain Array is still read")


# --- helpers ----------------------------------------------------------------

func _reset() -> void:
	_free_host()
	var leftover := BuildingCreatorHudHost.find_registered()
	if leftover != null and is_instance_valid(leftover):
		ServiceLocator.unregister(BuildingCreatorHudHost.SERVICE_KEY, leftover)
		leftover.visible = false
		if not leftover.is_queued_for_deletion():
			leftover.free()
	CommandStack.clear()


func _make_host() -> BuildingCreatorHudHost:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return null
	_host = BuildingCreatorHudHost.new()
	_host.name = "BuildingCreatorHud"
	root.add_child(_host)
	check_true(_host.get_hud() != null, "the host builds its panel")
	_host.get_hud().layout_for_size(Vector2(1280, 720))
	return _host


func _bind(host: BuildingCreatorHudHost) -> FixtureSession:
	var fake := FixtureSession.new()
	fake.snapshot = _fixture_snapshot()
	check_true(host.bind_session(fake), "the fixture session binds")
	return fake


func _free_host() -> void:
	if _host != null and is_instance_valid(_host):
		ServiceLocator.unregister(BuildingCreatorHudHost.SERVICE_KEY, _host)
		_host.free()
	_host = null


func _push_click(root: Window, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = point
	event.global_position = point
	root.push_input(event, true)


func _row(id: String, label: String, family: String, icon: String, extra: Dictionary = {}) -> Dictionary:
	var row := {
		"id": StringName(id),
		"label": label,
		"family": StringName(family),
		"icon": StringName(icon),
		"hint": "%s — drag on the active story." % label,
	}
	row.merge(extra, true)
	return row


func _fixture_snapshot() -> Dictionary:
	return {
		"session_mode": &"live_lot",
		"tab_id": &"structure",
		"tool_id": &"block",
		"story_id": &"story_a",
		"tool_state": {},
		"stories": [
			{"id": &"story_a", "label": "1", "height_m": 2.8},
			{"id": &"story_b", "label": "2", "height_m": 2.8, "linked": true, "linked_count": 3},
			{"id": &"story_c", "label": "3", "height_m": 3.2},
		],
		"selection": {
			"kind": &"component",
			"id": &"opening_2",
			"story_id": &"story_a",
			"label": "Window · 1.20 × 1.50 m",
			"anchor_blocked": true,
			"anchor_reason": "The wall that held this window was resized.",
			"rows": [
				{"label": "Width", "value": 1.2, "unit": "m"},
				{"label": "Height", "value": 1.5, "unit": "m"},
				{"label": "Sill", "value": 0.9, "unit": "m", "tone": 2},
				{"label": "Story", "value": "Story 1"},
			],
			"actions": [
				{
					"id": &"reattach_anchor",
					"label": "Reattach anchor",
					"hint": "Pick the wall this opening belongs to.",
				},
				{"id": &"remove_anchor", "label": "Remove opening", "tone": 3},
			],
		},
		"catalog": {
			&"structure": [
				_row("block", "Block", "shell", "ti-square-rounded"),
				_row("wall", "Full wall", "shell", "ti-square"),
				_row("arc", "Arc wall", "shell", "ti-vector-bezier-2"),
				_row("platform", "Split level", "platform", "ti-resize"),
			],
			&"roofs": [
				_row("gable", "Gable", "pitched", "ti-home-2"),
				_row("hip", "Hip", "pitched", "ti-home"),
				_row("shed", "Shed", "flat", "ti-trending-up"),
				_row("parapet", "Flat / parapet", "flat", "ti-square"),
			],
			&"openings": [
				_row("window", "Window", "residential", "ti-square"),
				_row("door", "Door", "residential", "ti-square-rounded"),
				_row("storefront", "Storefront", "commercial", "ti-building-store"),
			],
			&"finishes": [
				_row("stucco", "Stucco", "stucco", "ti-droplet", {"swatch": "#e8e0d2"}),
				_row("siding", "Siding", "siding", "ti-droplet", {"swatch": "#b9c4ae"}),
				_row("brick", "Brick", "masonry", "ti-droplet", {"swatch": "#b06a4f"}),
				_row("concrete", "Concrete", "concrete", "ti-droplet", {"swatch": "#c9c9c4"}),
				_row("glass", "Curtain wall", "glass", "ti-droplet", {"swatch": "#9fc3d6"}),
			],
			&"details": [
				_row(
					"porch",
					"Porch",
					"porch",
					"ti-home",
					{
						"controls": [
							{
								"id": "height",
								"label": "Height",
								"kind": "stepper",
								"unit": "m",
								"min": 2.0,
								"max": 8.0,
								"step": 0.1,
								"default": 3.0,
							},
							{"id": "skirt", "label": "Foundation skirt", "kind": "toggle", "default": true},
							{
								"id": "bracket",
								"label": "Bracket",
								"kind": "select",
								"options": ["none", "wood", "steel"],
								"default": "wood",
							},
						],
						"hint": "A raised stoop with rails and posts.",
					}
				),
				_row("rail", "Rail", "rails", "ti-arrows-horizontal"),
				_row("awning", "Awning", "shade", "ti-home-2"),
			],
			&"site": [
				_row("garage", "Garage", "garage", "ti-home"),
				_row("driveway", "Driveway", "access", "ti-road"),
				_row("parking", "Parking", "parking", "ti-parking"),
			],
			&"templates": [
				_row("cottage_a", "Cottage A", "residential", "ti-building-cottage"),
				_row("rowhouse_b", "Rowhouse B", "residential", "ti-building"),
			],
		},
		"issues": [],
		"estimated_cents": 4_825_000,
		"apply_quote": {"total_cents": 5_120_000, "revision": 7},
		"can_apply": true,
		"can_undo": true,
		"can_redo": false,
		"dirty": true,
	}
