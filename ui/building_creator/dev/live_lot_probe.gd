extends Control
## BC6.3 dev probe — the real Main scene, the real pearl-glass HUD, a fake live
## session that matches the BC6.1 snapshot shape and the BC5.1 quote.
##
## Run windowed:
##   "$(bash scripts/godot.sh)" --path . res://ui/building_creator/dev/live_lot_probe.tscn
##
## It drives the live-lot price block, an advisory acknowledgement, a refused
## Apply (the changed-quote confirmation), the Templates surface and the real
## district pool editor, then captures 1600 x 900 and 1280 x 720 frames into
## agent-runs/building-creator/wave-6/. This scene is verification tooling, not
## part of the game; Main never references it.

const SHOT_DIR := "res://agent-runs/building-creator/wave-6/"
const WIDE := Vector2i(1600, 900)
const COMPACT := Vector2i(1280, 720)
const QUOTE_ESTIMATE := 5_200_000
const QUOTE_CHARGE := 1_040_000

var _host: BuildingCreatorHudHost = null
var _hud: BuildingCreatorHud = null
var _session: LiveSession = null
var _failed := 0


class LiveSession:
	extends RefCounted
	signal editor_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []
	var fail_next_apply := false

	func get_editor_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_editor_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		if action == &"apply_lot" and fail_next_apply:
			fail_next_apply = false
			return false
		match action:
			&"select_tab":
				snapshot["tab_id"] = payload.get("tab_id", snapshot.get("tab_id", &"structure"))
			&"acknowledge_advisories":
				var quote: Dictionary = snapshot.get("apply_quote", {})
				quote["unacknowledged"] = []
				quote["can_apply"] = true
				snapshot["apply_quote"] = quote
				snapshot["issues"] = []
			&"select_variant":
				snapshot["templates"]["variant_id"] = payload.get("variant_id", &"")
			&"set_opening_layout":
				snapshot["templates"]["layout"] = payload.get("layout", &"shared")
			&"select_colorway":
				snapshot["templates"]["colorway_id"] = payload.get("colorway_id", &"")
			&"select_tab", &"open_template", &"save_template", &"duplicate_variant", \
					&"select_tool", &"select_story", &"set_property", &"request_close", \
					&"undo", &"redo":
				pass
			_:
				return false
		editor_state_changed.emit()
		return true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIR))
	print("BC63P boot")
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		_fail("Main.tscn did not load")
		_finish()
		return
	add_child(packed.instantiate())
	await _frames(30)

	_host = BuildingCreatorHudHost.find_registered()
	if _host == null:
		_host = BuildingCreatorHudHost.ensure(self)
	if _host == null or _host.get_hud() == null:
		_fail("the creator host did not mount")
		_finish()
		return
	_hud = _host.get_hud()

	_session = LiveSession.new()
	_session.snapshot = _live_snapshot()
	_check(_host.bind_session(_session), "a live-lot session binds beside the district HUD")
	await _frames(12)
	get_window().size = WIDE
	await _frames(20)

	var block := _hud.get_live_block()
	_check(block.is_quoting(), "the live-lot price block is visible")
	_check(
		block.get_estimate_text() == HudFormat.format_money(QUOTE_ESTIMATE),
		"the Studio estimate reads %s" % HudFormat.format_money(QUOTE_ESTIMATE)
	)
	_check(
		block.get_charge_text() == HudFormat.format_money(QUOTE_CHARGE),
		"the current charge reads %s" % HudFormat.format_money(QUOTE_CHARGE)
	)
	_check(block.get_item_texts().size() == 2, "the breakdown lists its two lines")
	_check(
		_hud.get_action_button(&"apply_lot").text == "Accept warnings first",
		"an unacknowledged advisory blocks Apply first: %s" % _hud.get_action_button(&"apply_lot").text
	)
	_check(
		_hud.get_action_button(&"acknowledge_advisories").visible,
		"the accept control is visible"
	)
	await _capture("BC6.3.live-lot.wide.png")
	await _capture_compact("BC6.3.live-lot.compact.png")

	# Accept the advisory, then have the session refuse the first Apply: the block
	# must show the changed quote and the button must become one confirmation.
	_hud.get_action_button(&"acknowledge_advisories").pressed.emit()
	await _frames(10)
	_check(
		not _hud.get_action_button(&"apply_lot").disabled,
		"Apply unlocks after the warnings are accepted"
	)
	_session.fail_next_apply = true
	_hud.get_action_button(&"apply_lot").pressed.emit()
	await _frames(10)
	_check(
		_hud.get_action_button(&"apply_lot").text == "Confirm new price",
		"a refused apply becomes one explicit price confirmation: %s"
			% _hud.get_action_button(&"apply_lot").text
	)
	_check(
		block.get_status_text().contains("quote changed"),
		"the block names the changed quote"
	)
	get_window().size = WIDE
	await _frames(20)
	await _capture("BC6.3.live-lot.review.png")

	# Templates: browse, elevation, openings, colorway.
	_hud.select_tab(&"templates")
	await _frames(12)
	var templates := _hud.get_templates_panel()
	_check(templates.is_library_connected(), "the Templates tab shows the library")
	_check(templates.get_template_count() == 2, "both saved designs are listed")
	templates.get_template_button(&"tpl_cottage").pressed.emit()
	await _frames(4)
	templates.get_variant_button(&"var_side").pressed.emit()
	await _frames(4)
	templates.get_layout_button(&"custom").pressed.emit()
	await _frames(4)
	templates.get_colorway_button(&"cw_slate").pressed.emit()
	await _frames(10)
	var sent: Array[String] = []
	for request in _session.requests:
		sent.append(str(request.get("action", &"")))
	_check(sent.has("select_variant"), "an elevation reached the session")
	_check(sent.has("set_opening_layout"), "the Custom opening layout reached the session")
	_check(sent.has("select_colorway"), "a colorway reached the session")
	_check(
		templates.size.y + 0.5 >= templates.get_combined_minimum_size().y,
		"the whole Templates surface is on screen, save and pool buttons included"
	)
	_check(
		templates.get_save_button().is_visible_in_tree(),
		"Save to Library is reachable from the Templates tab"
	)
	await _capture("BC6.3.templates.png")

	# Community pool through the production path: the Templates button mounts the
	# host and hands it the session's own library, then the panel resolves the
	# district's real ParcelManager by itself.
	templates.get_pool_button().pressed.emit()
	await _frames(12)
	var pool_host := BuildingPoolHost.find_registered()
	if pool_host == null:
		_fail("the Community pool button mounted no host")
	else:
		_check(pool_host.is_open(), "the Community pool button opens the card")
		await _frames(4)
		var panel := pool_host.get_panel()
		var pool := panel.get_pool()
		_check(pool != null, "the pool resolves the district's real ParcelManager")
		_check(panel.get_pool_count() == 0, "a fresh district allows nothing yet")
		print("BC63P empty=%s" % panel.get_empty_text())
		_check(not panel.get_empty_text().is_empty(), "the empty pool explains itself")
		panel.get_scope_button(&"variant").grab_focus()
		await _frames(6)
		await _capture("BC6.3.pool.empty.png")
		panel.get_scope_button(&"template").pressed.emit()
		panel.get_template_button(&"tpl_cottage").pressed.emit()
		await _frames(2)
		panel.get_include_button().pressed.emit()
		await _frames(10)
		_check(panel.get_pool_count() == 1, "the design is included in the real pool")
		var entry_ids := panel.get_entry_ids()
		_check(
			not entry_ids.is_empty() and panel.get_entry_toggle(entry_ids[0]) != null,
			"the included design has its own on/off switch"
		)
		get_window().size = WIDE
		await _frames(20)
		await _capture("BC6.3.pool.png")
		pool_host.close_pool()
		await _frames(4)
		_check(not pool_host.is_open(), "Escape/close returns to the district")

	_finish()


func _live_snapshot() -> Dictionary:
	return {
		"session_mode": &"live_lot",
		"tab_id": &"structure",
		"tool_id": &"block",
		"story_id": &"story_a",
		"stories": [
			{"id": &"story_a", "label": "1", "height_m": 2.8},
			{"id": &"story_b", "label": "2", "height_m": 2.8},
		],
		"selection": {"kind": &"parcel", "id": &"parcel_1f", "label": "Commercial lot"},
		"catalog": {
			&"structure": [{"id": &"block", "label": "Block", "hint": "Drag a rectangle"}],
		},
		"issues": [{"severity": "advisory", "reason": "Side setback is 0.4 m short"}],
		"estimated_cents": QUOTE_ESTIMATE,
		"apply_quote": {
			"kind": &"revision",
			"estimated_cents": QUOTE_ESTIMATE,
			"charge_cents": QUOTE_CHARGE,
			"total_cents": QUOTE_CHARGE,
			"retained_cents": 4_160_000,
			"revision": 9,
			"issue_revision": 4,
			"can_apply": false,
			"affordable": true,
			"blocking": [],
			"unacknowledged": [{
				"code": &"setback_overhang",
				"reason": "Side setback is 0.4 m short",
			}],
			"items": [
				{"id": &"construction", "label": "Construction", "cents": 800_000},
				{"id": &"grading", "label": "Site grading", "cents": 240_000},
			],
		},
		"can_apply": false,
		"can_undo": true,
		"can_redo": false,
		"dirty": true,
		"lot": {"id": &"commercial_30x80", "bounds": Rect2(0.0, 0.0, 12.0, 30.0)},
		"lot_actions": [
			{
				"id": &"edit_shell_live",
				"label": "Edit the shell",
				"action": &"select_tab",
				"payload": {"tab_id": &"structure"},
			},
			{
				"id": &"move_building",
				"label": "Move building",
				"action": &"lot_action",
				"payload": {"action_id": &"move"},
			},
			{
				"id": &"edit_boundary",
				"label": "Lot boundary",
				"action": &"lot_action",
				"payload": {"action_id": &"boundary"},
			},
		],
		"templates": {
			"rows": _library_rows(),
			"selected_id": &"tpl_cottage",
			"variant_id": &"var_front",
			"colorway_id": &"cw_sand",
			"layout": &"shared",
			"can_save": true,
			"can_duplicate": true,
			"dirty": true,
		},
	}


func _library_rows() -> Array:
	return [
		{
			"template_id": &"tpl_cottage",
			"blueprint_id": &"cottage_a",
			"name": "Cozy cottage",
			"stock_only": false,
			"variant_count": 2,
			"colorway_count": 2,
			"variants": [
				{
					"variant_id": &"var_front",
					"name": "Front elevation",
					"roof": &"gable",
					"facade": &"siding",
					"layout": &"shared",
				},
				{
					"variant_id": &"var_side",
					"name": "Side elevation",
					"roof": &"hip",
					"facade": &"brick",
					"layout": &"custom",
				},
			],
			"colorways": [
				{"colorway_id": &"cw_slate", "name": "Slate", "slot_count": 3, "color": "#6b7d8f"},
				{"colorway_id": &"cw_sand", "name": "Sand", "slot_count": 3, "color": "#c7a67a"},
			],
			"selected": {"variant_id": &"var_front", "colorway_id": &"cw_sand"},
		},
		{
			"template_id": &"tpl_workshop",
			"blueprint_id": &"workshop_b",
			"name": "Corner workshop",
			"stock_only": true,
			"variant_count": 1,
			"colorway_count": 2,
			"variants": [{
				"variant_id": &"var_front",
				"name": "Front elevation",
				"roof": &"flat",
				"facade": &"concrete",
				"layout": &"shared",
			}],
			"colorways": [
				{"colorway_id": &"cw_slate", "name": "Slate", "slot_count": 2, "color": "#6b7d8f"},
				{"colorway_id": &"cw_sand", "name": "Sand", "slot_count": 2, "color": "#c7a67a"},
			],
			"selected": {"variant_id": &"var_front", "colorway_id": &"cw_slate"},
		},
	]


func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path(SHOT_DIR + file_name)
	var error := image.save_png(path)
	print("BC63P shot=%s size=%s error=%d" % [path, str(image.get_size()), error])
	_check(error == OK, "saved %s" % file_name)


func _capture_compact(file_name: String) -> void:
	get_window().size = COMPACT
	await _frames(20)
	var viewport := _hud.get_last_viewport()
	print("BC63P compact logical=%s" % str(viewport))
	_check(
		viewport.is_equal_approx(Vector2(1600, 900)),
		"the HUD lays out the 1600 x 900 canvas at 1280 x 720"
	)
	for rect in _hud.get_panel_rects():
		_check(rect.end.x <= viewport.x + 0.5, "a compact panel ends inside the width")
		_check(rect.end.y <= viewport.y + 0.5, "a compact panel ends inside the height")
	await _capture(file_name)


func _frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame


func _check(ok: bool, label: String) -> void:
	print("BC63P %s %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		_failed += 1


func _fail(label: String) -> void:
	_check(false, label)


func _finish() -> void:
	print("BC63P RESULT %s failures=%d" % ["PASS" if _failed == 0 else "FAIL", _failed])
	await _frames(4)
	get_tree().quit(0 if _failed == 0 else 1)
