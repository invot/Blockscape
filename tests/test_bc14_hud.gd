extends "res://tests/TestCase.gd"
## BC1.4 Building Creator HUD shell (lane H).
##
## The suite drives the real host and HUD with a fake session: it switches tabs,
## picks a story, changes cost, sends undo/redo/apply/close, and checks that the
## shell never shields the camera canvas and never steals keys while closed.

var _host: BuildingCreatorHudHost = null


class FakeNodeSession:
	extends Node
	# Node already declares editor_state_changed in 4.8, so it is not redeclared.

	func get_editor_snapshot() -> Dictionary:
		return {"stories": [&"only"]}

	func request_editor_action(_action: StringName, _payload: Dictionary) -> bool:
		return true


class FakeSession:
	extends RefCounted
	signal editor_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []
	var accept := true
	## True models a debounced Studio session: the intent is accepted, but no new
	## snapshot is published until the owner emits later.
	var defer := false

	func get_editor_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_editor_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		if not accept:
			return false
		if defer:
			return true
		match action:
			&"select_tab":
				snapshot["tab_id"] = payload.get("tab_id", snapshot.get("tab_id", &"structure"))
			&"select_tool":
				snapshot["tool_id"] = payload.get("tool_id", &"")
			&"select_story":
				snapshot["story_id"] = payload.get("story_id", &"")
			&"undo":
				snapshot["can_undo"] = false
			&"redo":
				snapshot["can_redo"] = false
			&"acknowledge_advisories":
				snapshot["issues"] = []
			&"save_template", &"save_and_place", &"apply_lot", &"request_close":
				pass
			_:
				return false
		editor_state_changed.emit()
		return true


# --- host and binder --------------------------------------------------------

func test_host_registers_the_proposed_key_and_stays_inert() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	check_eq(
		ServiceLocator.get_service(BuildingCreatorHudHost.SERVICE_KEY),
		host,
		"the host registers the proposed building_creator_hud key"
	)
	check_false(host.is_bound(), "no session means no binding")
	check_false(host.visible, "the creator layer is hidden with no session")
	var hud := host.get_hud()
	check_true(hud != null, "the host owns a HUD panel")
	if hud != null:
		check_eq(hud.mouse_filter, Control.MOUSE_FILTER_IGNORE, "the HUD root lets the pointer through")
		check_false(hud.is_processing_unhandled_input(), "a closed creator captures no keys")
		check_true(_count_visible_tabs(hud) == 7, "the shell builds its seven tabs")
	check_false(host.bind_session(null), "a null session is refused")
	check_false(host.bind_session(RefCounted.new()), "an object without the snapshot surface is refused")
	check_false(host.is_bound(), "a refused bind leaves the host inert")
	_free_host()
	check_true(
		ServiceLocator.get_service(BuildingCreatorHudHost.SERVICE_KEY) == null,
		"leaving the tree releases the key"
	)


func test_bind_requires_the_snapshot_and_intent_methods() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var plain := Node.new()
	check_false(host.bind_session(plain), "a plain node is not a session")
	plain.free()
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "a session with the three members binds")
	check_true(host.is_bound(), "the host reports the binding")
	check_true(host.visible, "binding shows the layer")
	check_true(host.get_hud().visible, "binding shows the panel")
	check_eq(host.get_session(), fake, "the host exposes the bound session")
	_free_host()


# --- tabs -------------------------------------------------------------------

func test_seven_named_tabs_switch_through_the_session() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the fake session binds")
	var hud := host.get_hud()
	var ids := hud.get_tab_ids()
	check_eq(ids, CreatorCatalog.TAB_IDS, "the seven DESIGN tab ids, in order")
	check_eq(hud.get_visible_tabs(), 7, "all seven tabs are present")
	var labels := [
		"Structure", "Roofs", "Openings", "Finishes", "Exterior Details", "Site", "Templates"
	]
	for index in ids.size():
		var button := hud.get_tab_button(ids[index])
		check_true(button != null, "%s has a tab button" % ids[index])
		if button == null:
			continue
		check_eq(button.text, labels[index], "%s is named %s" % [ids[index], labels[index]])
		check_true(button.tooltip_text.length() > 0, "%s explains itself on hover" % ids[index])
		check_eq(button.focus_mode, Control.FOCUS_ALL, "%s is keyboard reachable" % ids[index])
	check_true(hud.get_tab_button(&"structure").button_pressed, "the snapshot tab is active")

	hud.get_tab_button(&"roofs").pressed.emit()
	check_eq(fake.requests.size(), 1, "one tab press sends one intent")
	check_eq(fake.requests.back()["action"], &"select_tab", "a tab press sends select_tab")
	check_eq(fake.requests.back()["payload"]["tab_id"], &"roofs", "the payload names the tab")
	check_eq(hud.get_active_tab(), &"roofs", "the active tab follows the snapshot")
	check_true(hud.get_tab_button(&"roofs").button_pressed, "the chosen pill is pressed")
	check_false(hud.get_tab_button(&"structure").button_pressed, "the old pill is released")
	_free_host()


func test_every_tab_shows_a_usable_empty_state_until_its_tools_land() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = {}
	check_true(host.bind_session(fake), "the empty session binds")
	var hud := host.get_hud()
	var keywords := {
		&"structure": "structure",
		&"roofs": "roof",
		&"openings": "opening",
		&"finishes": "finish",
		&"details": "detail",
		&"site": "site",
		&"templates": "template",
	}
	for id in CreatorCatalog.TAB_IDS:
		hud.apply_snapshot({"tab_id": id})
		check_true(hud.is_empty_state_visible(), "%s shows an empty state with no tools" % id)
		check_eq(hud.get_visible_tools(), 0, "%s renders no invented tiles" % id)
		var title := hud.get_empty_title_text().to_lower()
		check_true(title.contains(str(keywords[id])), "%s empty state names its module" % id)
		check_true(hud.get_tab_button(id).button_pressed, "%s is the visible tab" % id)
	_free_host()


# --- stories ----------------------------------------------------------------

func test_story_navigation_lists_and_selects_stories() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the fake session binds")
	var hud := host.get_hud()
	check_eq(hud.get_story_count(), 3, "three stories render")
	var second := hud.get_story_button(&"story_b")
	check_true(second != null, "the second story has a row")
	if second == null:
		return
	check_true(second.text.contains("2.8"), "the row shows the storey height")
	check_true(second.text.contains("linked"), "a linked storey is marked in words")
	check_eq(second.focus_mode, Control.FOCUS_ALL, "a story row is keyboard reachable")
	check_true(hud.get_story_button(&"story_a").button_pressed, "the snapshot story is active")

	second.pressed.emit()
	check_eq(fake.requests.back()["action"], &"select_story", "a story press sends select_story")
	check_eq(fake.requests.back()["payload"]["story_id"], &"story_b", "the payload names the story")
	check_true(second.button_pressed, "the chosen story is pressed")
	check_false(hud.get_story_button(&"story_a").button_pressed, "the old story is released")
	_free_host()


## Review B2: a session that publishes on a deferred call still answers with the
## old snapshot. That stale story_id must not undo the click before the intent leaves.
func test_a_deferred_story_pick_is_not_undone_by_the_stale_snapshot() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	fake.defer = true
	check_true(host.bind_session(fake), "the deferred session binds")
	var hud := host.get_hud()
	var second := hud.get_story_button(&"story_b")
	check_true(second != null, "the second story has a row")
	if second == null:
		return
	second.pressed.emit()
	check_eq(fake.requests.back()["action"], &"select_story", "the click sends select_story")
	check_true(second.button_pressed, "the pick is pressed before the session answers")
	check_false(hud.get_story_button(&"story_a").button_pressed, "the old story is not re-pressed")

	# The session refreshes from its old snapshot: that must not move the pick.
	fake.editor_state_changed.emit()
	check_true(second.button_pressed, "a stale snapshot keeps the pick")

	# A real move (undo, or another actor) wins over the pending pick.
	fake.snapshot["story_id"] = &"story_c"
	fake.editor_state_changed.emit()
	check_true(hud.get_story_button(&"story_c").button_pressed, "a changed snapshot takes over")
	check_false(second.button_pressed, "the pending pick is released")
	_free_host()


## The optimistic pick has two exits the snapshot cannot reach: a refusal, and a new
## session. Both must drop it, or the shell shows a story the session never accepted.
func test_a_refused_story_pick_falls_back_to_the_snapshot() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	fake.defer = true
	check_true(host.bind_session(fake), "the deferred session binds")
	var hud := host.get_hud()
	var second := hud.get_story_button(&"story_b")
	check_true(second != null, "the second story has a row")
	if second == null:
		return
	fake.accept = false
	second.pressed.emit()
	check_false(second.button_pressed, "a refused pick is not left pressed")
	check_true(
		hud.get_story_button(&"story_a").button_pressed,
		"the snapshot story stays pressed after a refusal"
	)
	check_true(hud.get_status_text().length() > 0, "the refusal is stated in words")
	check_true(host.is_bound(), "a refusal keeps the session open")
	_free_host()


func test_a_fresh_session_does_not_inherit_the_old_pick() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	fake.defer = true
	check_true(host.bind_session(fake), "the first session binds")
	var hud := host.get_hud()
	var second := hud.get_story_button(&"story_b")
	check_true(second != null, "the second story has a row")
	if second == null:
		return
	second.pressed.emit()
	check_true(second.button_pressed, "the pick is optimistic")
	host.unbind_session()
	var next := FakeSession.new()
	next.snapshot = _studio_snapshot()
	check_true(host.bind_session(next), "a second session binds")
	check_true(
		hud.get_story_button(&"story_a").button_pressed,
		"the new session opens on its own story"
	)
	check_false(second.button_pressed, "the previous pick is not inherited")
	_free_host()


func test_a_bare_story_id_is_accepted() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = {"stories": [&"lo", &"mid", "top"], "story_id": "mid"}
	check_true(host.bind_session(fake), "a minimal story list binds")
	var hud := host.get_hud()
	check_eq(hud.get_story_count(), 3, "bare ids still make three rows")
	check_true(hud.get_story_button(&"mid") != null, "an id-only story is addressable")
	check_true(hud.get_story_button(&"mid").button_pressed, "the snapshot id is selected")
	_free_host()


# --- cost, quote, apply -----------------------------------------------------

func test_running_cost_updates_and_apply_ends_the_session() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _live_snapshot(1_250_000)
	check_true(host.bind_session(fake), "the live-lot session binds")
	var hud := host.get_hud()
	check_eq(hud.get_estimated_text(), HudFormat.format_money(1_250_000), "cost shows integer cents as money")
	check_eq(hud.get_action_button(&"apply_lot").text, "Apply to district", "live mode offers Apply")
	check_false(hud.get_action_button(&"apply_lot").disabled, "can_apply enables Apply")
	check_true(hud.get_action_button(&"save_template").visible, "Save to Library stays available")
	check_true(
		hud.get_action_button(&"acknowledge_advisories").visible,
		"an advisory offers the acknowledge action"
	)

	fake.snapshot["estimated_cents"] = 2_000_000
	fake.snapshot["apply_quote"] = {"total_cents": 1_500_000, "revision": 5}
	fake.editor_state_changed.emit()
	check_eq(
		hud.get_estimated_text(),
		HudFormat.format_money(2_000_000),
		"the running cost follows the snapshot"
	)

	hud.get_action_button(&"apply_lot").pressed.emit()
	check_eq(fake.requests.back()["action"], &"apply_lot", "Apply sends apply_lot")
	check_eq(fake.requests.back()["payload"]["quote_revision"], 5, "Apply names the quote revision")
	check_false(host.is_bound(), "a successful apply ends the session")
	check_false(host.visible, "the layer hides after apply")
	_free_host()


func test_acknowledge_advisories_names_the_quote_revision() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _live_snapshot(800_000)
	check_true(host.bind_session(fake), "the live-lot session binds")
	var hud := host.get_hud()
	hud.get_action_button(&"acknowledge_advisories").pressed.emit()
	check_eq(
		fake.requests.back()["action"],
		&"acknowledge_advisories",
		"the advisory button sends acknowledge_advisories"
	)
	check_eq(fake.requests.back()["payload"]["quote_revision"], 4, "it carries the quote revision")
	check_false(
		hud.get_action_button(&"acknowledge_advisories").visible,
		"a cleared advisory hides the button"
	)
	_free_host()


func test_save_to_library_keeps_the_session_open() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the studio session binds")
	var hud := host.get_hud()
	check_eq(hud.get_action_button(&"save_and_place").text, "Save & Place", "studio offers Save & Place")
	check_false(hud.get_action_button(&"save_and_place").disabled, "Save & Place needs no can_apply")
	hud.get_action_button(&"save_template").pressed.emit()
	check_eq(fake.requests.back()["action"], &"save_template", "Save sends save_template")
	check_true(host.is_bound(), "Save to Library leaves the session open")
	_free_host()


# --- undo / redo / keys -----------------------------------------------------

## Review B1: a plain Control is focusable but does not fire on Enter; the tile must.
func test_a_focused_tool_tile_activates_with_the_keyboard() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	fake.snapshot["catalog"] = {
		&"structure": [
			{"id": &"block", "label": "Block", "hint": "Drag a rectangle"},
			{"id": &"wall", "label": "Wall", "hint": "Draw a full wall"},
		],
	}
	check_true(host.bind_session(fake), "the catalog session binds")
	var hud := host.get_hud()
	var tile := hud.get_tool_tile(&"wall")
	check_true(tile != null, "the Wall tile exists")
	if tile == null:
		return
	check_eq(tile.focus_mode, Control.FOCUS_ALL, "the tile can take focus")
	tile.grab_focus()
	check_eq(get_tree_root().gui_get_focus_owner(), tile, "Tab reaches the tile")

	var accept := InputEventKey.new()
	accept.keycode = KEY_ENTER
	accept.physical_keycode = KEY_ENTER
	accept.pressed = true
	get_tree_root().push_input(accept)
	check_eq(fake.requests.size(), 1, "Enter on a focused tile sends one intent")
	check_eq(fake.requests.back()["action"], &"select_tool", "Enter sends select_tool")
	check_eq(fake.requests.back()["payload"]["tool_id"], &"wall", "the payload names the tool")
	check_eq(hud.get_tool_state_text(), "Wall", "the readout follows the keyboard pick")

	# An unavailable tile keeps its focus ring off and stays inert.
	fake.snapshot["catalog"] = {
		&"structure": [{"id": &"fence", "label": "Fence", "available": false}],
	}
	fake.editor_state_changed.emit()
	var fence := hud.get_tool_tile(&"fence")
	check_true(fence != null, "the unavailable tile exists")
	if fence != null:
		check_eq(fence.focus_mode, Control.FOCUS_NONE, "an unavailable tile takes no focus")
		fence._gui_input(accept)
		check_eq(fake.requests.size(), 1, "an unavailable tile sends nothing")
	_free_host()


func test_undo_redo_state_and_keyboard_shortcuts() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the fake session binds")
	var hud := host.get_hud()
	check_false(hud.get_undo_button().disabled, "can_undo enables Undo")
	check_true(hud.get_redo_button().disabled, "can_redo false disables Redo")
	check_true(hud.get_undo_button().tooltip_text.contains("Ctrl+Z"), "Undo names its shortcut")
	check_true(hud.get_redo_button().tooltip_text.contains("Ctrl+Shift+Z"), "Redo names its shortcut")

	hud.get_undo_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"undo", "the Undo button sends undo")
	check_true(hud.get_undo_button().disabled, "the new snapshot disables Undo")

	fake.snapshot["can_undo"] = true
	fake.editor_state_changed.emit()
	var undo_event := InputEventAction.new()
	undo_event.action = &"undo"
	undo_event.pressed = true
	check_true(hud.handle_shortcut(undo_event), "an open creator consumes Ctrl+Z")
	check_eq(fake.requests.back()["action"], &"undo", "Ctrl+Z sends the undo intent")

	fake.snapshot["can_redo"] = true
	fake.editor_state_changed.emit()
	var redo_event := InputEventAction.new()
	redo_event.action = &"redo"
	redo_event.pressed = true
	check_true(hud.handle_shortcut(redo_event), "an open creator consumes Ctrl+Shift+Z")
	check_eq(fake.requests.back()["action"], &"redo", "Ctrl+Shift+Z sends the redo intent")
	_free_host()


func test_a_refused_action_is_reported_and_keeps_the_shell_alive() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the fake session binds")
	var hud := host.get_hud()
	fake.accept = false
	var cancel_event := InputEventAction.new()
	cancel_event.action = &"ui_cancel"
	cancel_event.pressed = true
	check_true(hud.handle_shortcut(cancel_event), "Esc is consumed while bound")
	check_true(host.is_bound(), "a refused close keeps the session open")
	check_true(hud.get_status_text().length() > 0, "a refusal is stated in words")

	fake.accept = true
	check_true(hud.handle_shortcut(cancel_event), "Esc is consumed while bound")
	check_false(host.is_bound(), "an accepted close ends the session")
	check_false(hud.handle_shortcut(cancel_event), "a closed creator consumes no shortcut")
	_free_host()


# --- catalog / tools / context ---------------------------------------------

func test_tool_states_come_from_the_snapshot_catalog() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	fake.snapshot["tool_id"] = &"block"
	fake.snapshot["catalog"] = {
		&"structure": [
			{"id": &"block", "label": "Block", "icon": &"ti-square-rounded", "hint": "Drag a rectangle"},
			{"id": &"wall", "label": "Wall", "hint": "Draw a full wall"},
			{
				"id": &"fence",
				"label": "Fence",
				"available": false,
				"hint": "Half walls and fences land in BC2.1",
			},
		],
	}
	fake.snapshot["selection"] = {
		"kind": &"block",
		"label": "Block 1 · 6.0 × 4.0 m",
		"rows": [
			{"label": "Height", "value": "2.80 m"},
			{"label": "Floor area", "value": "24.0 m²", "tone": 1},
		],
	}
	check_true(host.bind_session(fake), "the catalog session binds")
	var hud := host.get_hud()
	check_eq(hud.get_visible_tools(), 3, "three catalog rows render")
	check_eq(hud.get_tool_state_text(), "Block", "the top bar names the active tool")
	check_true(hud.is_empty_state_visible() == false, "a supplied catalog replaces the empty state")
	var block := hud.get_tool_tile(&"block")
	var fence := hud.get_tool_tile(&"fence")
	check_true(block != null, "the Block tile exists")
	check_true(fence != null, "the Fence tile exists")
	if block != null:
		check_true(block.selected, "the active tool tile is selected")
		check_eq(block.get_background_color(), Tokens.INK_900, "a selected tile paints ink")
		check_eq(block.focus_mode, Control.FOCUS_ALL, "an available tool is keyboard reachable")
	if fence != null:
		check_false(fence.is_available(), "an unavailable tool is marked")
		check_eq(fence.focus_mode, Control.FOCUS_NONE, "an unavailable tool is not focusable")
		check_true(fence.tooltip_text.contains("not available"), "the tooltip explains the state")
		check_ne(fence.get_background_color(), Tokens.INK_900, "an unavailable tool is never painted active")

	hud.get_tool_tile(&"wall").pressed.emit(&"wall")
	check_eq(fake.requests.back()["action"], &"select_tool", "a tile press sends select_tool")
	check_eq(fake.requests.back()["payload"]["tool_id"], &"wall", "the payload names the tool")
	check_eq(hud.get_tool_state_text(), "Wall", "the tool readout follows the snapshot")

	check_true(hud.get_context_title_text().contains("Block 1"), "the context panel names the selection")
	check_eq(hud.get_context_row_count(), 2, "the context panel lists the selection rows")

	hud.select_tab(&"roofs")
	check_eq(
		hud.get_tool_state_text(),
		"No tool",
		"a tool owned by another tab is not claimed under a later-wave tab"
	)
	_free_host()


func test_no_tool_readout_is_honest_with_an_empty_id() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the fake session binds")
	check_eq(host.get_hud().get_tool_state_text(), "No tool", "an empty tool id says No tool")
	check_eq(host.get_hud().get_context_title_text(), "Nothing selected", "an empty selection says so")
	check_eq(host.get_hud().get_issue_row_count(), 1, "an empty issue list shows one neutral line")
	_free_host()


# --- layout and input shield -----------------------------------------------

func test_pointer_passes_over_the_camera_canvas() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the fake session binds")
	var hud := host.get_hud()
	hud.layout_for_size(Vector2(1280, 720))
	check_eq(hud.mouse_filter, Control.MOUSE_FILTER_IGNORE, "the root is a pass-through")
	var panels := hud.get_panels()
	check_eq(panels.size(), 4, "top bar, utility bar, side panel and catalog panel")
	for panel in panels:
		check_eq(panel.mouse_filter, Control.MOUSE_FILTER_STOP, "%s stops its own background" % panel.name)
		check_true(panel.visible, "%s is visible" % panel.name)

	var center := Vector2(640, 360)
	for rect in hud.get_panel_rects():
		check_false(rect.has_point(center), "no panel covers the centre of the canvas")
	var canvas := Rect2(300, 160, 400, 200)
	for rect in hud.get_panel_rects():
		check_false(rect.intersects(canvas), "a 400 x 200 drag area stays free of chrome")

	for child in hud.get_children():
		var control := child as Control
		if control == null or control.mouse_filter != Control.MOUSE_FILTER_STOP:
			continue
		check_false(
			control.size.x >= 1279.0 and control.size.y >= 719.0,
			"no full-screen click shield"
		)
	_free_host()


## A true pointer pass-through: a real mouse event is pushed at a Control on a lower
## layer, then at the chrome. The rectangle test proves the geometry; this proves the
## viewport's GUI picking actually keeps the two apart.
func test_real_pointer_events_pass_between_chrome_and_world() -> void:
	_reset()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var lower := CanvasLayer.new()
	lower.name = "WorldLayer"
	lower.layer = 5
	root.add_child(lower)
	var sink := Control.new()
	sink.name = "WorldSink"
	sink.mouse_filter = Control.MOUSE_FILTER_STOP
	lower.add_child(sink)
	sink.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var clicks: Array[Vector2] = []
	sink.gui_input.connect(
		func(event: InputEvent) -> void:
			if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
				clicks.append((event as InputEventMouseButton).position)
	)

	var host := _make_host()
	if host == null:
		lower.free()
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the fake session binds")
	var hud := host.get_hud()
	var viewport := root.get_visible_rect().size
	hud.layout_for_size(viewport)

	var free_point := Vector2(viewport.x * 0.35, viewport.y * 0.25)
	_push_click(root, free_point)
	check_eq(clicks.size(), 1, "a click in the free canvas reaches the lower layer")

	# The catalog hugs the bottom edge and is at least 180 px tall, so aim low in it:
	# the compact theme made it shorter and 75 % down now misses its top edge.
	_push_click(root, Vector2(viewport.x * 0.15, viewport.y * 0.85))
	check_eq(clicks.size(), 1, "a click on the catalog panel is consumed by the creator")
	# The top bar is the docked chip in the top-left corner now; the top centre is
	# open canvas, like the district HUD.
	_push_click(root, Vector2(40.0, 20.0))
	check_eq(clicks.size(), 1, "a click on the top bar is consumed by the creator")

	host.unbind_session()
	_push_click(root, free_point)
	check_eq(clicks.size(), 2, "after closing, the same canvas click reaches the world again")
	lower.free()
	_free_host()


func test_a_freed_session_closes_the_shell() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var session := FakeNodeSession.new()
	check_true(host.bind_session(session), "a node session binds")
	check_true(host.visible, "the shell is visible")
	session.free()
	host._process(0.0)
	check_false(host.is_bound(), "a freed session ends the binding")
	check_false(host.visible, "the shell hides instead of showing a dead draft")
	check_false(host.get_hud().visible, "the panel hides with the layer")
	check_false(
		host.get_hud().is_processing_unhandled_input(),
		"a dead session releases Esc and Ctrl+Z"
	)
	_free_host()


## Review B3: the `_session == null` branch is the one a freed reference takes when
## it reads as null. It must release the keyboard too, or a hidden shell keeps Esc.
func test_a_null_session_reference_releases_the_keyboard() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the fake session binds")
	check_true(host.get_hud().is_processing_unhandled_input(), "a bound shell owns the keys")
	host._session = null
	host._process(0.0)
	check_false(host.visible, "the layer hides")
	check_false(host.get_hud().visible, "the panel hides")
	check_false(host.get_hud().is_processing_unhandled_input(), "the keyboard is released")
	var cancel_event := InputEventAction.new()
	cancel_event.action = &"ui_cancel"
	cancel_event.pressed = true
	check_false(
		host.get_hud().handle_shortcut(cancel_event),
		"no shortcut is captured behind a hidden shell"
	)
	_free_host()


func test_layout_holds_at_laptop_and_desktop_sizes() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the fake session binds")
	var hud := host.get_hud()
	for viewport: Vector2 in [Vector2(1280, 720), Vector2(2560, 1440)]:
		hud.layout_for_size(viewport)
		var rects := hud.get_panel_rects()
		# Docked like the district HUD (2026-12-10): top-left chip, top-right
		# utility bar, side panel on the right edge, catalog along the bottom.
		check_eq(rects.size(), 4, "four docked panels at %s" % viewport)
		for rect in rects:
			check_true(rect.position.x >= 0.0 and rect.position.y >= 0.0, "inside the top-left at %s" % viewport)
			check_true(
				rect.end.x <= viewport.x + 0.5 and rect.end.y <= viewport.y + 0.5,
				"inside the bottom-right at %s" % viewport
			)
		var top := rects[0]
		var top_right := rects[1]
		var side := rects[2]
		var catalog := rects[3]
		check_false(top.intersects(side), "the top bar clears the side panel at %s" % viewport)
		check_false(top.intersects(top_right), "the two corner bars stay apart at %s" % viewport)
		check_false(top_right.intersects(side), "the utility bar clears the side panel at %s" % viewport)
		check_false(top.intersects(catalog), "the top bar clears the catalog at %s" % viewport)
		check_false(side.intersects(catalog), "the side panel clears the catalog at %s" % viewport)
		check_almost(top.position.y, 0.0, 0.01, "the chip is flush with the top edge at %s" % viewport)
		check_almost(top_right.end.x, viewport.x, 0.5, "the utility bar is flush right at %s" % viewport)
		check_almost(side.end.x, viewport.x, 0.5, "the side panel is flush right at %s" % viewport)
		check_almost(catalog.end.y, viewport.y, 0.5, "the catalog is flush with the bottom at %s" % viewport)
		check_almost(catalog.size.x, viewport.x, 0.5, "the catalog spans the bottom edge at %s" % viewport)
		check_true(
			catalog.size.y >= 180.0 and catalog.size.y <= 300.0 + 0.01,
			"the catalog fits its content within the 300 px cap at %s" % viewport
		)
		check_almost(
			catalog.size.y, hud.catalog_fit_height(catalog.size.x), 0.01,
			"the catalog height is its content height at %s" % viewport
		)
		check_true(hud.get_tool_columns() >= 4, "at least four tiles per row at %s" % viewport)
		var center := viewport * 0.5
		for rect in rects:
			check_false(rect.has_point(center), "the centre stays clear at %s" % viewport)
	_free_host()


# --- readability / assets ---------------------------------------------------

func test_status_and_body_ink_stay_readable_over_any_scene() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the fake session binds")
	var hud := host.get_hud()
	var chip := hud.get_mode_chip()
	var label := hud.get_mode_label()
	check_true(chip != null and label != null, "the mode chip exists")
	if chip != null and label != null:
		var box := chip.get_theme_stylebox("panel") as StyleBoxFlat
		check_true(box != null, "the chip has an opaque fill")
		if box != null:
			var ratio := _contrast(label.get_theme_color("font_color"), box.bg_color)
			check_true(ratio >= 4.5, "the mode chip reaches 4.5:1 (got %.1f)" % ratio)
	check_true(_contrast(Tokens.TEXT_900, Tokens.PEARL_100) >= 4.5, "body ink on pearl reaches 4.5:1")
	check_true(_contrast(Tokens.TEXT_900, Tokens.PEARL_50) >= 4.5, "body ink on light pearl reaches 4.5:1")

	for panel in hud.get_panels():
		var glass := panel as GlassPanel
		check_true(glass != null, "%s is pearl glass" % panel.name)
		if glass == null:
			continue
		check_true(glass.get_fill_rect() != null, "%s has a fill without a blur texture" % panel.name)
		check_false(glass.is_blur_active(), "%s falls back to the flat gradient" % panel.name)

	check_true(hud.get_undo_button().tooltip_text.contains("Ctrl+Z"), "Undo is discoverable")
	check_true(hud.get_redo_button().tooltip_text.contains("Ctrl+Shift+Z"), "Redo is discoverable")
	check_true(hud.get_close_button().tooltip_text.contains("Esc"), "Close names Esc")
	check_eq(hud.get_close_button().focus_mode, Control.FOCUS_ALL, "Close is keyboard reachable")
	check_true(hud.get_action_button(&"save_template").tooltip_text.length() > 0, "Save explains itself")
	_free_host()


## Review B4: the fill is pearl at 0.94 -> 0.90 alpha (glass_panel.gdshader), so the
## scene shows through it. A 12 px line must clear 4.5:1 on that composite, and the
## small 10/11 px copy takes the darker ink and must clear 5.5:1 (the FU5/FX2 bar:
## anti-aliased small type reaches only part of its nominal ink).
func test_secondary_copy_clears_the_contrast_floor_on_the_glass() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = {}
	check_true(host.bind_session(fake), "the empty session binds")
	var hud := host.get_hud()
	hud.apply_snapshot({"tab_id": &"roofs"})
	check_true(hud.is_empty_state_visible(), "the Roofs empty state is on screen")
	var body := hud.get_empty_body_label()
	var hint := hud.get_tab_hint_label()
	check_true(body != null and hint != null, "both secondary labels exist")
	if body == null or hint == null:
		return
	check_true(body.text.length() > 0, "the empty state has body copy to read")
	# Reference 1: the glass actually drawn. Frame 30 of the final re-shoot samples
	# the catalog fill at (157,174,155), where the blur chain mixes about half the
	# terrain into the pearl. This is the surface the player reads, so it is the bar.
	var sampled := Color8(157, 174, 155)
	var body_sampled := _contrast(body.get_theme_color("font_color"), sampled)
	check_true(
		body_sampled >= 4.5,
		"12 px body copy clears 4.5:1 on the sampled glass (got %.2f)" % body_sampled
	)
	var hint_sampled := _contrast(hint.get_theme_color("font_color"), sampled)
	check_true(
		hint_sampled >= 5.5,
		"11 px hint clears 5.5:1 on the sampled glass (got %.2f)" % hint_sampled
	)
	# Reference 2: the flat fallback (blur_amount 0), pearl_bottom at 0.90 alpha.
	var pearl := Color(0.925, 0.949, 0.976)
	var alpha := 0.90
	for backdrop: Color in [Color.WHITE, Color("2f4a2b"), Color("101a24")]:
		var fill := Color(
			pearl.r * alpha + backdrop.r * (1.0 - alpha),
			pearl.g * alpha + backdrop.g * (1.0 - alpha),
			pearl.b * alpha + backdrop.b * (1.0 - alpha)
		)
		var body_ratio := _contrast(body.get_theme_color("font_color"), fill)
		check_true(
			body_ratio >= 4.5,
			"12 px body copy clears 4.5:1 over %s (got %.2f)" % [backdrop, body_ratio]
		)
		var hint_ratio := _contrast(hint.get_theme_color("font_color"), fill)
		check_true(
			hint_ratio >= 5.5,
			"11 px hint clears 5.5:1 over %s (got %.2f)" % [backdrop, hint_ratio]
		)
	_free_host()


# --- mounting ---------------------------------------------------------------

func test_hud_root_mounts_the_creator_outside_the_district_layer() -> void:
	_reset()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var district := CanvasLayer.new()
	district.name = "HUD"
	district.layer = 10
	root.add_child(district)
	var packed := load("res://ui/HUDRoot.tscn") as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return
	var hud_root := packed.instantiate() as HUDRoot
	check_true(hud_root != null, "HUDRoot.tscn carries its script")
	if hud_root == null:
		return
	district.add_child(hud_root)
	var host := hud_root.get_building_creator_host()
	check_true(host != null, "HUDRoot mounts the Building Creator host")
	if host != null:
		check_eq(
			ServiceLocator.get_service(BuildingCreatorHudHost.SERVICE_KEY),
			host,
			"the proposed key is registered"
		)
		check_ne(host.get_parent(), district, "the host is never inside the district HUD layer")
		check_true(host.layer > district.layer, "the creator draws above the district HUD")
		var fake := FakeSession.new()
		fake.snapshot = _studio_snapshot()
		check_true(host.bind_session(fake), "a fake session binds through HUDRoot's host")
		district.visible = false
		check_true(host.visible, "hiding the district HUD leaves the creator layer visible")
		check_true(host.get_hud().visible, "the creator panel stays visible")
		check_true(hud_root.owns_history_shortcuts(), "the creator owns undo while bound")
		host.unbind_session()
		check_false(hud_root.owns_history_shortcuts(), "undo returns to the district after close")
	hud_root.free()
	district.free()
	if host != null and is_instance_valid(host):
		ServiceLocator.unregister(BuildingCreatorHudHost.SERVICE_KEY, host)
		host.visible = false
		if not host.is_queued_for_deletion():
			host.free()


func test_the_creator_folder_imports_no_system_or_data_script() -> void:
	var directory := DirAccess.open("res://ui/building_creator")
	check_true(directory != null, "the creator folder exists")
	if directory == null:
		return
	var scanned := 0
	for file_name in directory.get_files():
		if not file_name.ends_with(".gd"):
			continue
		scanned += 1
		var path := "res://ui/building_creator/" + file_name
		var text := FileAccess.get_file_as_string(path)
		check_true(text.length() > 0, "%s is readable" % file_name)
		check_false(text.contains("res://systems/"), "%s imports a system script" % file_name)
		check_false(text.contains("res://data/"), "%s imports a data resource" % file_name)
	check_true(scanned >= 4, "the scan covers the creator scripts (found %d)" % scanned)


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
	GameClock.reset(1)
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.COMMUNITY)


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


func _count_visible_tabs(hud: BuildingCreatorHud) -> int:
	var visible := 0
	for id in hud.get_tab_ids():
		var button := hud.get_tab_button(id)
		if button != null and button.visible:
			visible += 1
	return visible


func _studio_snapshot() -> Dictionary:
	return {
		"session_mode": &"studio",
		"tab_id": &"structure",
		"tool_id": &"",
		"story_id": &"story_a",
		"stories": [
			{"id": &"story_a", "label": "1", "height_m": 2.8},
			{"id": &"story_b", "label": "2", "height_m": 2.8, "linked": true},
			{"id": &"story_c", "label": "3", "height_m": 3.2},
		],
		"selection": {},
		"catalog": {},
		"issues": [],
		"estimated_cents": 1_250_000,
		"can_apply": false,
		"can_undo": true,
		"can_redo": false,
		"dirty": true,
	}


func _live_snapshot(cents: int) -> Dictionary:
	var snapshot := _studio_snapshot()
	snapshot["session_mode"] = &"live_lot"
	snapshot["estimated_cents"] = cents
	snapshot["apply_quote"] = {"total_cents": cents, "revision": 4}
	snapshot["can_apply"] = true
	snapshot["issues"] = [{"severity": "advisory", "reason": "Side setback is 0.4 m short"}]
	return snapshot


func _luminance(color: Color) -> float:
	var linear: Array[float] = []
	for value in [color.r, color.g, color.b]:
		var channel := float(value)
		linear.append(
			channel / 12.92 if channel <= 0.03928 else pow((channel + 0.055) / 1.055, 2.4)
		)
	return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)
