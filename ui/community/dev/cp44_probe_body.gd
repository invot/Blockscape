extends Node
## CP4.4 windowed proof at 1280x720 over the REAL Main scene: the commit confirmation
## modal, the changed-cost re-confirmation after a refused confirm, the Keep draft /
## Discard / Cancel close flow, and the real Community flyout listing two communities
## and a draft.
##
## The planner session cannot commit yet (CP4.1 lands in the same wave), so the proof
## binds a fake session to the real HUD host inside the real district HUD. That proves
## the HUD half at the acceptance size: layout, exact intents, and the rows a player
## sees. It is not evidence of a committed community; the report says so.

const OUT_DIR := "res://agent-runs/community-planner/wave-4/evidence"
const WINDOW := Vector2i(1280, 720)
## The district bottom bar the planner docks above (CP2.1's session owner sets this).
const BOTTOM_BAR := 64.0

var _failures: Array[String] = []
var _shots: Array[String] = []
var _main: Control = null
var _hud_root: HUDRoot = null
var _host: CommunityPlannerHudHost = null
var _hud: CommunityPlannerHud = null
var _session: ProbeSession = null


class ProbeSession:
	extends Node
	signal planner_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []
	## True makes confirm_commit re-prepare, publish a higher quote and refuse.
	var refuse_confirm := false
	## True refuses at the same revision (a hard failure: funds, a blocking gate).
	var refuse_hard := false
	var last_refusal := "Not enough funds for this plan."

	func get_planner_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func get_last_refusal() -> String:
		return last_refusal

	func request_planner_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		match action:
			&"commit":
				return true
			&"confirm_commit":
				if refuse_hard:
					return false
				if refuse_confirm:
					var confirm: Dictionary = snapshot.get("commit_confirm", {})
					confirm["items"] = [
						{"label": "Streets", "cents": 1_350_000},
						{"label": "Lot survey", "cents": 150_000},
					]
					confirm["total_cents"] = 1_500_000
					confirm["quote_revision"] = 42
					snapshot["commit_confirm"] = confirm
					planner_state_changed.emit()
					return false
				snapshot["commit_confirm"] = {}
				return true
			&"keep_draft", &"discard":
				snapshot["active"] = false
				planner_state_changed.emit()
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
	_hud_root = _main.find_child("HUDRoot", true, false) as HUDRoot
	_check(_hud_root != null, "the real district HUD mounted")
	GameState.set_mode(GameState.Mode.COMMUNITY)
	_seed_registry()
	await get_tree().process_frame

	_host = CommunityPlannerHudHost.ensure(_main)
	_check(_host != null, "the planner host mounts over the district")
	if _host == null:
		_report()
		return
	_hud = _host.get_hud()
	_session = ProbeSession.new()
	_session.name = "ProbeSession"
	_session.snapshot = _snapshot()
	_session.refuse_confirm = true
	get_tree().root.add_child(_session)
	_check(_host.bind_session(_session), "the HUD binds to the probe session")
	_hud.set_bottom_inset(BOTTOM_BAR)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_hud.get_active_step() == &"review", "Review is the active step")
	# The typed fix guards: a descriptor Dictionary and a bool, the two shapes CP4.1 emits.
	_check(_hud.get_issue_row_count() == 2, "both issue rows render")
	_check(_hud.get_issue_fix_button(&"narrow_lots") != null, "a descriptor fix renders Fix")
	_check(_hud.get_issue_fix_button(&"no_access") != null, "a bool fix renders Fix")

	# 1. Commit confirmation.
	_hud.get_commit_button().pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_hud.is_modal_open(), "the commit modal is open at 720p")
	_check(_hud.get_modal_confirm_button().text == "Build", "the primary button is Build")
	_check(_hud.get_modal_cancel_button().text == "Back", "the secondary button is Back")
	_check(_hud.get_advisory_checkbox_count() == 35, "all 35 advisories are listed")
	var all_check := _hud.get_acknowledge_all_checkbox()
	_check(all_check != null, "a long advisory list offers one acknowledge-all control")
	_check(all_check != null and not all_check.button_pressed, "it starts unticked")
	_check(not _hud.is_modal_confirm_enabled(), "Confirm starts blocked")
	var scroll := _hud.get_advisory_scroll()
	_check(scroll != null and scroll.visible, "the advisory list has its own scroll")
	if scroll != null:
		_check(
			scroll.get_combined_minimum_size().y <= CommunityPlannerHud.MAX_ADVISORY_HEIGHT + 0.5,
			"the list is bounded so the footer stays on screen"
		)
	var card_rect := _hud.get_modal_card().get_global_rect()
	_check(
		card_rect.size.y <= float(WINDOW.y) and card_rect.position.y >= 0.0,
		"the 35-row modal fits 720p"
	)
	var confirm_rect := _hud.get_modal_confirm_button().get_global_rect()
	var modal_rect := _hud.get_modal().get_global_rect()
	_check(modal_rect.size.x <= WINDOW.x and modal_rect.size.y <= WINDOW.y, "the modal fits the window")
	_check(
		confirm_rect.end.y <= float(WINDOW.y) and confirm_rect.position.y >= 0.0,
		"the Confirm button sits inside 720p"
	)
	await _shot("cp44_720p_commit_modal.png")

	# 2. A refused confirm: the session republished a higher quote.
	if all_check != null:
		all_check.button_pressed = true
	_check(_hud.is_modal_confirm_enabled(), "one acknowledge-all tick enables Confirm")

	# 2a. A hard refusal at the same revision must not claim the cost changed.
	_session.refuse_hard = true
	_hud.get_modal_confirm_button().pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not _hud.is_modal_open(), "a hard refusal leaves the modal closed")
	_check(not _hud.is_commit_modal_changed(), "a hard refusal is not a cost change")
	_check(_hud.get_commit_notice_text() == "", "no changed-cost banner is shown")
	_check(
		_hud.get_status_text() == "Not enough funds for this plan.",
		"the session's refusal reason is kept"
	)

	# 2b. A revised quote reopens the modal in its changed state.
	_session.refuse_hard = false
	_hud.get_commit_button().pressed.emit()
	await get_tree().process_frame
	var reopened := _hud.get_acknowledge_all_checkbox()
	if reopened != null:
		reopened.button_pressed = true
	_hud.get_modal_confirm_button().pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_session.requests.back()["action"] == &"confirm_commit", "the confirm reached the session")
	_check(_hud.is_modal_open(), "the modal reopens instead of closing the planner")
	_check(_hud.is_commit_modal_changed(), "the HUD is in the changed-cost state")
	_check(_hud.get_commit_notice_text() == "The plan's cost changed", "the banner names the change")
	var lines := " | ".join(_hud.get_modal_line_texts())
	_check(lines.contains(HudFormat.format_money(1_500_000)), "the new total is on screen")
	_check(not lines.contains(HudFormat.format_money(1_250_000)), "the stale total is gone")
	_check(not _hud.is_modal_confirm_enabled(), "the changed quote re-blocks Confirm")
	var fresh_all := _hud.get_acknowledge_all_checkbox()
	_check(fresh_all != null and not fresh_all.button_pressed, "the acknowledge-all control resets")
	var changed_rect := _hud.get_modal_confirm_button().get_global_rect()
	_check(
		changed_rect.end.y <= float(WINDOW.y) and changed_rect.position.y >= 0.0,
		"Back/Commit stay reachable in the changed state"
	)
	await _shot("cp44_720p_changed_cost.png")
	_hud.get_modal_cancel_button().pressed.emit()

	# 3. Keep draft / Discard / Cancel.
	_hud.get_discard_button().pressed.emit()
	await get_tree().process_frame
	_check(_hud.is_modal_open(), "Discard opens the close flow")
	_check(_hud.get_modal_extra_button().visible, "the close flow offers a third choice")
	_check(_hud.get_modal_extra_button().text == "Keep draft", "the third choice is Keep draft")
	var extra_rect := _hud.get_modal_extra_button().get_global_rect()
	_check(extra_rect.end.y <= float(WINDOW.y), "Keep draft fits at 720p")
	await _shot("cp44_720p_close_modal.png")
	_hud.get_modal_extra_button().pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_session.requests.back()["action"] == &"keep_draft", "Keep draft sent keep_draft")
	_check(not _host.is_bound(), "keeping a draft closed the planner")

	# 4. The real Community flyout: committed rows and the draft's Resume.
	_check(_hud_root != null, "the flyout is reachable")
	if _hud_root != null:
		var drawer := _hud_root.get_flyout()
		drawer.open_with(&"community")
		await get_tree().process_frame
		drawer.select_tab(&"communities")
		await get_tree().process_frame
		await get_tree().process_frame
		_check(drawer.get_active_tab_id() == &"communities", "the Communities tab is open")
		var row_ids := drawer.get_row_ids()
		var listed := 0
		for wanted in [&"community_1", &"community_2", &"draft_1"]:
			if row_ids.has(wanted):
				listed += 1
		_check(listed == 3, "two communities and one draft are listed (%d of 3)" % listed)
		var rows := CommunityOverview.rows()
		var named := 0
		for row in rows:
			if not str(row.get("name", "")).begins_with("Community ") \
					and not str(row.get("name", "")).begins_with("Draft "):
				named += 1
		_check(named == 3, "every row shows the plan's own name (%d of 3)" % named)
		await _shot("cp44_720p_community_overview.png")

	_report()


func _snapshot() -> Dictionary:
	var steps: Array = []
	for entry in [[&"area", "Area"], [&"access", "Access"], [&"streets", "Streets"],
			[&"lots", "Lots"], [&"gaps_alleys", "Gaps & Alleys"], [&"zones", "Zones"]]:
		steps.append({"id": entry[0], "label": entry[1], "enabled": true, "done": true})
	return {
		"active": true,
		"step": &"review",
		"steps": steps,
		"params": {},
		"param_specs": [],
		"patterns": [],
		"counts": {"lots": 24, "area_m2": 8400},
		"quote": {
			"items": [{"label": "Streets", "cents": 1_100_000}, {"label": "Lot survey", "cents": 150_000}],
			"total_cents": 1_250_000,
			"balance_after_cents": 8_750_000,
			"revision": 12,
		},
		"commit_confirm": {
			"items": [{"label": "Streets", "cents": 1_100_000}, {"label": "Lot survey", "cents": 150_000}],
			"total_cents": 1_250_000,
			"balance_after_cents": 8_750_000,
			"advisories": _advisories(35),
			"quote_revision": 41,
		},
		"issues": [
			{"code": &"narrow_lots", "severity": &"advisory",
				"reason": "3 lots are narrower than 9 m",
				"fix": {"kind": &"auto", "label": "Widen"}, "target_key": &"lot_3"},
			{"code": &"no_access", "severity": &"advisory",
				"reason": "One block has no road entry",
				"fix": true, "target": &"block_2"},
		],
		"hint": "Check the layout and the price, then build it.",
		"can_undo": true,
		"can_redo": false,
		"can_commit": true,
		"dirty": true,
		"is_revision": false,
		"seed": 12,
		"name": "",
		"presets": [
			{"id": &"classic", "label": "Classic", "description": "Grid streets, 15 m lots"},
			{"id": &"courtyard", "label": "Courtyard", "description": "Courts and rear alleys"},
		],
		"selection": {},
	}


## The CP4.1 gate produced 30+ advisories; 35 is the review-fix fixture.
func _advisories(count: int) -> Array:
	var rows: Array = []
	for index in count:
		rows.append({
			"code": StringName("advisory_%d" % index),
			"reason": "Advisory %d: a lot is narrower than the minimum" % (index + 1),
		})
	return rows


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
		print("  shot %s" % file_name)


## Two committed plans and one draft go into the real registry the district mounted, so
## the flyout lists live rows rather than a mock shape. `ui/` may not name a data class
## (`tests/test_hud_binding.gd` enforces it), so the plan type comes from the live
## session's own plan and is duplicated: `duplicate_plan()` is the registry's contract.
## Lots and area stay zero here — the probe registers no parcels, and the numbers path
## is covered by `tests/test_cp44_hud_review.gd`.
func _seed_registry() -> void:
	var registry: Object = ServiceLocator.get_service(&"communities")
	if registry == null:
		_failures.append("no community registry under 'communities'")
		return
	var session: Object = ServiceLocator.get_service(&"community_planner")
	var template: Variant = null
	if session != null and session.has_method("get_plan"):
		var live: Variant = session.call("get_plan")
		if live != null and live.has_method("duplicate_plan"):
			template = live
	if template == null:
		_failures.append("no planner plan to duplicate for the overview fixture")
		return
	for entry in [[&"community_1", "Sunny Park", false], [&"community_2", "Cedar Row", false],
			[&"draft_1", "Mill Creek", true]]:
		var plan: Variant = template.call("duplicate_plan")
		plan.set("id", entry[0])
		plan.set("name", entry[1])
		if bool(entry[2]):
			plan.set("is_draft", true)
			registry.call("add_draft", plan)
		else:
			plan.set("is_committed", true)
			registry.call("add", plan)


func _report() -> void:
	if _session != null:
		_session.free()
	print("PROBE shots: %s" % ", ".join(_shots))
	if _failures.is_empty():
		print("PROBE PASS cp44_hud_review_720p")
		get_tree().quit(0)
		return
	for failure in _failures:
		print("PROBE FAILURE: %s" % failure)
	print("PROBE FAIL cp44_hud_review_720p")
	get_tree().quit(1)
