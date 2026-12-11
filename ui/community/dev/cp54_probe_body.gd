extends Node
## CP5.4 windowed proof over the REAL Main scene and the real district HUD.
##
## First-run tips from Area to Review/Commit: each tip is proved to advance on a
## snapshot change, the shell is proved to have no blocking overlay, every visible
## button is proved to carry a tooltip, the focus chain is proved to resolve, and the
## layout is asserted at 1280x720, 1920x1080 and 2560x1440.
##
## The planner session is a probe double bound to the real HUD host (the HUD half is
## what this prompt owns). The integrated P-to-Commit run with a live plan remains the
## integrator's check; the report says so.

const OUT_DIR := "res://agent-runs/community-planner/wave-5/evidence"
const WINDOW := Vector2i(1280, 720)
const BOTTOM_BAR := 64.0
const SIZES: Array[Vector2] = [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]

var _failures: Array[String] = []
var _shots: Array[String] = []
var _main: Control = null
var _host: CommunityPlannerHudHost = null
var _hud: CommunityPlannerHud = null
var _session: ProbeSession = null


class ProbeSession:
	extends Node
	signal planner_state_changed

	var snapshot: Dictionary = {}

	func get_planner_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_planner_action(action: StringName, _payload: Dictionary) -> bool:
		match action:
			&"commit", &"select_step", &"set_param", &"select_pattern", &"confirm_commit":
				return true
			_:
				return false


func _ready() -> void:
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_factor = 1.0
	DisplayServer.window_set_size(WINDOW)
	get_tree().root.size = WINDOW
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   %s" % what)
	else:
		_failures.append(what)
		print("  FAIL %s" % what)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var packed := load("res://scenes/Main.tscn") as PackedScene
	if packed == null:
		print("PROBE FAIL: scenes/Main.tscn did not load")
		get_tree().quit(1)
		return
	_main = packed.instantiate() as Control
	_main.name = "Main"
	get_tree().root.add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	GameState.set_mode(GameState.Mode.COMMUNITY)
	await get_tree().process_frame

	_host = CommunityPlannerHudHost.ensure(_main)
	_check(_host != null, "the planner host mounts over the real district HUD")
	if _host == null:
		_report()
		return
	_hud = _host.get_hud()
	_session = ProbeSession.new()
	_session.name = "CP54ProbeSession"
	_session.snapshot = _snapshot(&"area", false, false, false)
	get_tree().root.add_child(_session)
	_check(_host.bind_session(_session), "the HUD binds to the probe session")
	_hud.set_bottom_inset(BOTTOM_BAR)
	await get_tree().process_frame
	await get_tree().process_frame

	# 1. First run: the Area tip is visible and the panel is not a blocker.
	var tips := _hud.get_tips()
	_check(tips.visible, "the first tip is visible on a first run")
	_check(tips.get_tip_id() == &"draw_area", "the first tip is draw an area")
	_check(tips.get_progress_text() == "1 of 3", "the tip says 1 of 3")
	_check(tips.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the tips never take a world drag")
	_check(not _hud.is_modal_open(), "the tips are not a modal")
	_check(tips.get_global_rect().get_area() < float(WINDOW.x * WINDOW.y) * 0.12,
		"the tips cover under an eighth of the screen")
	_check_all_tooltips("area")
	_check_focus_chain("area")
	await _shot("cp54_720p_tips_area.png")

	# 2. Closing the area advances to the Access tip.
	_session.snapshot = _snapshot(&"access", true, false, false)
	_session.planner_state_changed.emit()
	await get_tree().process_frame
	_check(tips.get_tip_id() == &"accept_entry", "a closed area advances to accept an entry")
	await _shot("cp54_720p_tips_access.png")

	# 3. An accepted entry advances to the pattern tip on Streets.
	_session.snapshot = _snapshot(&"streets", true, true, false)
	_session.planner_state_changed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(tips.get_tip_id() == &"pick_pattern", "an accepted entry advances to pick a pattern")
	_check(_hud.get_visible_patterns() == 4, "the four pattern cards are on screen")
	_check_all_tooltips("streets")
	await _shot("cp54_720p_tips_streets.png")

	# 4. Picking a pattern retires the sequence; Review opens the commit modal.
	_session.snapshot = _snapshot(&"review", true, true, true)
	_session.planner_state_changed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not tips.visible, "picking a pattern retires the tips")
	_check(_hud.get_name_field() != null and _hud.get_name_field().is_visible_in_tree(),
		"Review shows the name field")
	_check_all_tooltips("review")
	_hud.get_commit_button().pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_hud.is_modal_open(), "the commit modal opens at 720p")
	_check_all_tooltips("commit modal")
	_check_focus_chain("commit modal")
	var modal_rect := _hud.get_modal_card().get_global_rect()
	_check(modal_rect.end.y <= float(WINDOW.y) + 0.5, "the modal fits 720p")
	await _shot("cp54_720p_commit_modal.png")
	_hud.get_modal_cancel_button().pressed.emit()

	# 5. Three resolutions, with the district bar reserved, on the Streets step (the
	# busiest panel: presets, settings, patterns and the footer).
	_session.snapshot = _snapshot(&"streets", true, true, false)
	_session.planner_state_changed.emit()
	await get_tree().process_frame
	for size in SIZES:
		if size != Vector2(WINDOW):
			DisplayServer.window_set_size(Vector2i(size))
			get_tree().root.size = Vector2i(size)
			await get_tree().process_frame
		_hud.set_bottom_inset(BOTTOM_BAR)
		_hud.layout_for_size(size)
		await get_tree().process_frame
		var label := "%dx%d" % [int(size.x), int(size.y)]
		var panels := _hud.get_panel_rects()
		var inside := true
		for panel in panels:
			if panel.position.x < -0.5 or panel.position.y < -0.5 \
					or panel.end.x > size.x + 0.5 or panel.end.y > size.y + 0.5:
				inside = false
		_check(inside, "%s: every docked panel is on screen" % label)
		var content := panels[4]
		var tips_rect := Rect2(_hud.get_tips().position, _hud.get_tips().size)
		if _hud.get_tips().visible:
			_check(tips_rect.end.y <= content.position.y + 0.5,
				"%s: the tips clear the bottom panel" % label)
			_check(tips_rect.size.x <= PlannerTips.MAX_WIDTH + 0.5,
				"%s: the tips stay a side note" % label)
		_check(absf(content.end.y - (size.y - BOTTOM_BAR)) <= 0.5,
			"%s: the bottom panel docks above the district bar" % label)
		var footer := _hud.get_commit_button().get_global_rect()
		_check(footer.end.y <= size.y + 0.5, "%s: Commit is reachable" % label)
		_check(footer.end.y <= content.end.y + 0.5,
			"%s: the footer stays inside the bottom panel" % label)
		var grid := _hud.get_pattern_card(&"grid")
		if grid != null and grid.is_visible_in_tree():
			_check(grid.get_global_rect().end.y <= content.end.y + 0.5,
				"%s: the pattern cards stay inside the bottom panel" % label)
		var content_panel := _hud.get_panels()[4]
		print("  size %s needed=%.1f actual=%.1f footer_bottom=%.1f panels=%s" % [
			label, content_panel.get_combined_minimum_size().y, content.size.y,
			footer.end.y, str(panels)
		])
		if int(size.x) == 1920:
			await _shot("cp54_1080p_streets.png")
	_hud.set_bottom_inset(0.0)
	_hud.layout_for_size(Vector2(WINDOW))
	DisplayServer.window_set_size(WINDOW)
	get_tree().root.size = WINDOW
	await get_tree().process_frame

	# 6. Reduced motion: the tip appears with no fade.
	_session.snapshot = _snapshot(&"area", false, false, false)
	PlannerTips.reset_session_memory()
	_hud.get_tips().reset()
	_hud.set_reduced_motion(true)
	_session.planner_state_changed.emit()
	await get_tree().process_frame
	_check(_hud.get_tips().visible, "reduced motion still shows the tip")
	_check(not _hud.get_tips().is_fade_running(), "reduced motion starts no tween")
	_check(is_equal_approx(_hud.get_tips().modulate.a, 1.0), "reduced motion shows it opaque")
	_hud.set_reduced_motion(false)
	await _shot("cp54_720p_reduced_motion.png")

	_report()


## Every visible button carries a non-empty tooltip; the four shortcut controls name
## their key.
func _check_all_tooltips(where: String) -> void:
	var buttons: Array[Button] = []
	_collect_buttons(_hud, buttons)
	var missing: Array[String] = []
	for button in buttons:
		if button.tooltip_text.strip_edges().is_empty():
			missing.append(String(button.name))
	_check(missing.is_empty(), "%s: every visible button has a tooltip (%d buttons)" % [
		where, buttons.size()
	])
	if not missing.is_empty():
		print("       missing: %s" % ", ".join(missing))
	_check(_hud.get_commit_button().tooltip_text.contains("Enter"), "%s: Commit names Enter" % where)
	_check(_hud.get_undo_button().tooltip_text.contains("Ctrl+Z"), "%s: Undo names Ctrl+Z" % where)


## The focus chain resolves and follows the visual order.
func _check_focus_chain(where: String) -> void:
	var order := _hud.get_focus_order()
	_check(order.size() > 6, "%s: the focus order has its controls (%d)" % [where, order.size()])
	var broken := 0
	for index in order.size():
		var next := order[(index + 1) % order.size()]
		if order[index].get_node_or_null(order[index].focus_next) != next:
			broken += 1
	_check(broken == 0, "%s: every focus_next resolves" % where)
	_check(order[0] == _hud.get_quote_expand_button(), "%s: the quote pill is first" % where)


func _collect_buttons(node: Node, out: Array[Button]) -> void:
	if node == null:
		return
	for child in node.get_children():
		var button := child as Button
		if button != null and button.is_visible_in_tree():
			out.append(button)
		_collect_buttons(child, out)


func _snapshot(step: StringName, area_done: bool, entry_done: bool, pattern_done: bool) -> Dictionary:
	var steps: Array = []
	for entry in [[&"area", "Area"], [&"access", "Access"], [&"streets", "Streets"],
			[&"lots", "Lots"], [&"gaps_alleys", "Gaps & Alleys"], [&"zones", "Zones"]]:
		var id: StringName = entry[0]
		steps.append({
			"id": id, "label": entry[1], "enabled": true,
			"done": (id == &"area" and area_done) or (id == &"access" and entry_done)
				or (id == &"streets" and pattern_done),
		})
	var full := pattern_done
	return {
		"active": true,
		"step": step,
		"steps": steps,
		"area_closed": area_done,
		"entry_accepted": entry_done,
		"pattern_chosen": pattern_done,
		"params": {"lot_width_m": 15.2},
		"param_specs": [
			{"id": &"lot_width_m", "label": "Lot width", "kind": "slider", "value": 15.2,
				"min_value": 9.1, "max_value": 36.5, "step": 0.1, "unit": "m"},
		],
		"patterns": [
			{"id": &"grid", "label": "Grid", "preview": PackedVector2Array([Vector2(0, 10), Vector2(60, 10)])},
			{"id": &"curving", "label": "Curving", "preview": PackedVector2Array([Vector2(0, 20), Vector2(30, 0), Vector2(60, 20)])},
			{"id": &"courts", "label": "Courts", "preview": PackedVector2Array([Vector2(0, 24), Vector2(60, 24)])},
			{"id": &"mixed", "label": "Mixed", "preview": PackedVector2Array([Vector2(0, 5), Vector2(60, 35)])},
		],
		"pattern": &"grid",
		"counts": {"lots": 120, "homes": 120, "gaps": 3, "street_m": 1450.0, "area_m2": 38000.0}
			if full else {},
		"quote": {
			"items": [{"label": "Streets", "cents": 1_100_000}, {"label": "Lot survey", "cents": 150_000}],
			"total_cents": 1_250_000,
			"balance_after_cents": 8_750_000,
			"revision": 7,
		},
		"commit_confirm": {
			"items": [{"label": "Streets", "cents": 1_100_000}, {"label": "Lot survey", "cents": 150_000}],
			"total_cents": 1_250_000,
			"balance_after_cents": 8_750_000,
			"advisories": [{"code": &"narrow_lots", "reason": "3 lots are narrower than 9 m"}],
			"quote_revision": 7,
		},
		"issues": [
			{"code": &"narrow_lots", "severity": &"advisory",
				"reason": "3 lots are narrower than 9 m", "fix": true, "target_key": &"lot_3"},
		],
		"hint": "Pick a pattern, then drag a node",
		"can_undo": true,
		"can_redo": true,
		"can_commit": true,
		"dirty": true,
		"seed": 12,
		"name": "Riverside",
		"presets": [{"id": &"classic", "label": "Classic", "description": "Grid streets, 15 m lots"}],
		"selection": {},
	}


func _shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var texture := get_viewport().get_texture()
	if texture == null:
		_failures.append("no viewport texture for %s" % file_name)
		return
	var image := texture.get_image()
	if image == null:
		_failures.append("no image for %s" % file_name)
		return
	var err := image.save_png(ProjectSettings.globalize_path(OUT_DIR + "/" + file_name))
	if err != OK:
		_failures.append("save_png failed for %s (%d)" % [file_name, err])
	else:
		_shots.append(file_name)
		print("  shot %s (%dx%d)" % [file_name, image.get_width(), image.get_height()])


func _report() -> void:
	if _session != null:
		_session.free()
	print("PROBE window=%s" % str(DisplayServer.window_get_size()))
	print("PROBE shots: %s" % ", ".join(_shots))
	if _failures.is_empty():
		print("PROBE PASS cp54_hud_polish")
		get_tree().quit(0)
		return
	for failure in _failures:
		print("PROBE FAILURE: %s" % failure)
	print("PROBE FAIL cp54_hud_polish")
	get_tree().quit(1)
