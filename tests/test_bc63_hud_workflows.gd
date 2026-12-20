extends "res://tests/TestCase.gd"
## BC6.3 — HUD entry points, the live-lot price block, the Templates surface and
## the district Allowed Building Pool (lane H).
##
## Every producer here is a fake that matches a prior producer report, so this lane
## runs beside BC6.1 and BC6.2 and does not wait on their files:
##   * FakeSession publishes the frozen Studio snapshot plus the BC6.1 live-lot
##     additions (`apply_quote` is BC5.1's quote result, `lot_actions` are the
##     edit/move/boundary controls);
##   * FakeParcels owns a real DistrictBuildingPool (BC5.3) behind
##     `get_building_pool()`, the same duck-typed call the panel makes;
##   * a Callable provides BC4.3's TemplateLibrary browse rows.
##
## The suite drives the real host, HUD, widgets and pool panel. It checks words,
## enablement, payloads, membership and layout, never pixels.

const QUOTE_ESTIMATE := 5_200_000
const QUOTE_CHARGE := 1_040_000
const QUOTE_RETAINED := 4_160_000
const QUOTE_REVISION := 9

var _host: BuildingCreatorHudHost = null
var _pool_host: BuildingPoolHost = null
var _seen_actions: Array = []
var _seen_targets: Array = []


class FakeSession:
	extends RefCounted
	signal editor_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []
	var accept := true
	var fail_next_apply := false
	var refresh_on_apply_refusal := false

	func get_editor_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_editor_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		if action == &"apply_lot" and fail_next_apply:
			fail_next_apply = false
			if refresh_on_apply_refusal:
				var quote: Dictionary = snapshot.get("apply_quote", {})
				quote["stale"] = false
				quote["reviewable"] = false
				quote["can_apply"] = true
				quote["revision"] = int(quote.get("revision", 0)) + 1
				snapshot["apply_quote"] = quote
				snapshot["can_apply"] = true
			return false
		if not accept:
			return false
		match action:
			&"select_tab":
				snapshot["tab_id"] = payload.get("tab_id", snapshot.get("tab_id", &"structure"))
			&"select_story":
				snapshot["story_id"] = payload.get("story_id", &"")
			&"set_property":
				if not snapshot.has("overrides"):
					snapshot["overrides"] = {}
				snapshot["overrides"][str(payload.get("property", ""))] = payload.get("value", null)
			&"acknowledge_advisories":
				var quote: Dictionary = snapshot.get("apply_quote", {})
				quote["unacknowledged"] = []
				quote["can_apply"] = true
				snapshot["apply_quote"] = quote
				snapshot["can_apply"] = true
				snapshot["issues"] = []
			&"open_template":
				snapshot["templates"]["selected_id"] = payload.get("template_id", &"")
			&"select_variant":
				snapshot["templates"]["variant_id"] = payload.get("variant_id", &"")
			&"select_colorway":
				snapshot["templates"]["colorway_id"] = payload.get("colorway_id", &"")
			&"set_opening_layout":
				snapshot["templates"]["layout"] = payload.get("layout", &"shared")
			&"save_template", &"save_and_place", &"apply_lot", &"request_close", &"duplicate_variant", &"select_tool", &"undo", &"redo":
				pass
			_:
				return false
		editor_state_changed.emit()
		return true


class FakeParcels:
	extends Node
	var pool: DistrictBuildingPool = DistrictBuildingPool.new()

	func get_building_pool() -> DistrictBuildingPool:
		return pool


class FakeInspectable:
	extends RefCounted
	var kind: StringName = &"parcel"
	var title := "Commercial lot"
	var actions: Array = []
	var rows: Array = []

	func get_inspect_kind() -> StringName:
		return kind

	func get_inspect_title() -> String:
		return title

	func get_inspect_rows() -> Array:
		return rows

	func get_inspect_actions() -> Array:
		return actions


# --- entry points -----------------------------------------------------------

func test_a_selected_parcel_and_building_offer_the_live_lot_entry() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var card := InspectorCard.new()
	root.add_child(card)
	var parcel := FakeInspectable.new()
	parcel.kind = &"parcel"
	parcel.actions = []
	check_true(card.show_target(parcel), "the parcel card opens")
	var entry := card.get_live_lot_button()
	check_true(entry != null, "the card builds the live-lot entry")
	if entry == null:
		card.free()
		return
	check_true(entry.visible, "a selected parcel offers the entry")
	check_eq(entry.text, "Edit Lot in Studio", "the parcel entry names the lot")
	check_true(card.get_action_buttons().is_empty(), "the frozen parcel action list stays empty")

	_seen_actions.clear()
	_seen_targets.clear()
	EventBus.action_requested.connect(_record_action)
	entry.pressed.emit()
	check_eq(_seen_actions, [InspectorCard.EDIT_LIVE_LOT], "the entry uses the approved action")
	check_true(_seen_targets[0] == parcel, "the parcel travels as the target")
	EventBus.action_requested.disconnect(_record_action)

	var building := FakeInspectable.new()
	building.kind = &"building"
	building.actions = [{"id": &"relocate", "label": "Relocate"}]
	card.show_target(building)
	check_true(entry.visible, "a selected building offers the entry too")
	check_eq(entry.text, "Edit Building on Lot", "the building entry names the building")
	var ids := card.get_action_ids()
	check_true(ids.has(&"relocate"), "Relocate stays discoverable and is not renamed")
	check_false(ids.has(InspectorCard.EDIT_LIVE_LOT), "the entry is not in the frozen action list")

	var citizen := FakeInspectable.new()
	citizen.kind = &"citizen"
	card.show_target(citizen)
	check_false(entry.visible, "a citizen has no lot session")
	card.free()


func test_a_target_declared_live_lot_entry_is_not_duplicated() -> void:
	var root := get_tree_root()
	if root == null:
		return
	var card := InspectorCard.new()
	root.add_child(card)
	var target := FakeInspectable.new()
	target.kind = &"parcel"
	target.actions = [{"id": InspectorCard.EDIT_LIVE_LOT, "label": "Open on the lot"}]
	card.show_target(target)
	var ids := card.get_action_ids()
	check_true(ids.has(InspectorCard.EDIT_LIVE_LOT), "the producer's own entry is listed")
	check_false(card.get_live_lot_button().visible, "the card adds no second copy")
	check_eq(card.get_action_buttons().size(), 1, "one entry, one button")
	card.free()


# --- live-lot price block ---------------------------------------------------

func test_the_live_block_shows_the_studio_estimate_against_the_charge() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _live_snapshot()
	check_true(host.bind_session(fake), "the live-lot session binds")
	var hud := host.get_hud()
	var block := hud.get_live_block()
	check_true(block.is_quoting(), "the live block is visible in live mode")
	check_eq(block.get_target_text(), "Commercial lot", "the block names the selected lot")
	check_eq(
		block.get_estimate_text(),
		HudFormat.format_money(QUOTE_ESTIMATE),
		"the Studio estimate is the full proposal value"
	)
	check_eq(
		block.get_charge_text(),
		HudFormat.format_money(QUOTE_CHARGE),
		"the current charge is what Apply takes"
	)
	var items := block.get_item_texts()
	check_eq(items.size(), 2, "both quote lines are shown")
	check_true(
		items.has("Construction=" + HudFormat.format_money(800_000)),
		"the construction line is itemised"
	)
	check_true(
		items.has("Site grading=" + HudFormat.format_money(240_000)),
		"the site line is itemised"
	)
	check_true(
		block.get_price_note_text().contains("positive difference"),
		"the note explains a revision's charge"
	)
	check_eq(block.get_status_text(), "Ready to apply.", "an actionable quote reads ready")
	check_false(hud.get_action_button(&"apply_lot").disabled, "an actionable quote enables Apply")
	_free_host()


func test_the_live_block_names_blocking_and_overridable_issues() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _live_snapshot()
	var quote: Dictionary = fake.snapshot["apply_quote"]
	quote["blocking"] = [{"code": &"overlaps_neighbor", "reason": "Overlaps the neighbour at 9 Elm"}]
	quote["can_apply"] = false
	fake.snapshot["apply_quote"] = quote
	fake.snapshot["issues"] = [{
		"severity": "blocking", "reason": "Overlaps the neighbour at 9 Elm",
	}]
	check_true(host.bind_session(fake), "a blocked live session binds")
	var hud := host.get_hud()
	check_true(
		hud.get_live_block().get_status_text().begins_with("Blocked: Overlaps the neighbour"),
		"a blocking issue is named, not hidden"
	)
	check_true(hud.get_action_button(&"apply_lot").disabled, "Apply is disabled while blocked")
	check_eq(hud.get_action_button(&"apply_lot").text, "Blocked", "the button says why it is out")
	check_true(
		hud.get_action_button(&"apply_lot").tooltip_text.contains("Overlaps the neighbour"),
		"the tooltip carries the blocking reason"
	)

	var advisory := _live_snapshot()
	var advice_quote: Dictionary = advisory["apply_quote"]
	advice_quote["unacknowledged"] = [{
		"code": &"setback_overhang", "reason": "Side setback is 0.4 m short",
	}]
	advice_quote["can_apply"] = false
	advisory["apply_quote"] = advice_quote
	advisory["issues"] = [{
		"severity": "advisory", "reason": "Side setback is 0.4 m short",
	}]
	fake.snapshot = advisory
	fake.editor_state_changed.emit()
	check_eq(
		hud.get_live_block().get_status_text(),
		"1 warning needs your OK before Apply.",
		"an overridable warning asks for the player's OK"
	)
	check_true(hud.get_action_button(&"apply_lot").disabled, "Apply waits for the OK")
	check_eq(
		hud.get_action_button(&"apply_lot").text,
		"Accept warnings first",
		"the button names the next step"
	)
	var ack := hud.get_action_button(&"acknowledge_advisories")
	check_true(ack.visible, "the accept control is visible")
	check_eq(ack.text, "Accept warnings (1)", "the accept control counts the warnings")
	_free_host()


func test_accepting_warnings_unlocks_apply_with_the_quote_revision() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _live_snapshot()
	var quote: Dictionary = fake.snapshot["apply_quote"]
	quote["unacknowledged"] = [{"code": &"setback_overhang", "reason": "Side setback short"}]
	quote["can_apply"] = false
	fake.snapshot["apply_quote"] = quote
	fake.snapshot["issues"] = [{"severity": "advisory", "reason": "Side setback short"}]
	check_true(host.bind_session(fake), "the advisory session binds")
	var hud := host.get_hud()
	hud.get_action_button(&"acknowledge_advisories").pressed.emit()
	check_eq(fake.requests.back()["action"], &"acknowledge_advisories", "the control sends the intent")
	check_eq(fake.requests.back()["payload"]["quote_revision"], QUOTE_REVISION, "with the quote revision")
	check_false(hud.get_action_button(&"apply_lot").disabled, "Apply unlocks after the OK")
	check_eq(hud.get_action_button(&"apply_lot").text, "Apply to district", "and names the action")
	check_false(
		hud.get_action_button(&"acknowledge_advisories").visible,
		"a cleared warning hides the accept control"
	)
	_free_host()


func test_a_refused_apply_needs_one_explicit_price_confirmation() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _live_snapshot()
	fake.fail_next_apply = true
	check_true(host.bind_session(fake), "the live session binds")
	var hud := host.get_hud()
	hud.get_action_button(&"apply_lot").pressed.emit()
	check_eq(fake.requests.back()["action"], &"apply_lot", "the first press asks to apply")
	check_false(
		bool(fake.requests.back()["payload"].get("confirm_quote_change", false)),
		"the first press carries no confirmation"
	)
	check_true(host.is_bound(), "a refusal keeps the session open")
	check_eq(
		hud.get_action_button(&"apply_lot").text,
		"Confirm new price",
		"the refused press becomes one explicit confirmation"
	)
	check_false(hud.get_action_button(&"apply_lot").disabled, "the confirmation is enabled")
	check_true(
		hud.get_live_block().get_status_text().contains("quote changed"),
		"the block says the quote changed"
	)

	hud.get_action_button(&"apply_lot").pressed.emit()
	var payload: Dictionary = fake.requests.back()["payload"]
	check_true(bool(payload.get("confirm_quote_change", false)), "the second press confirms the new price")
	check_eq(payload["quote_revision"], QUOTE_REVISION, "and still names the exact quote")
	check_false(host.is_bound(), "a confirmed apply ends the session")
	_free_host()


func test_a_stale_or_unaffordable_quote_disables_apply() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	var stale := _live_snapshot()
	var stale_quote: Dictionary = stale["apply_quote"]
	stale_quote["stale"] = true
	stale_quote["can_apply"] = false
	stale_quote["reason"] = "The lot changed. Review the quote and apply again."
	stale["apply_quote"] = stale_quote
	check_true(host.bind_session(fake), "the session binds before the stale snapshot")
	var hud := host.get_hud()
	fake.snapshot = stale
	fake.editor_state_changed.emit()
	check_true(hud.get_action_button(&"apply_lot").disabled, "a stale quote disables Apply")
	check_eq(hud.get_action_button(&"apply_lot").text, "Review the quote", "the button asks for a review")
	check_true(
		hud.get_live_block().get_status_text().begins_with("Quote is stale"),
		"the block names the staleness"
	)

	# BC5.1's own stale shape: site_stale with site_reason, no generic reason.
	var site: Dictionary = _live_snapshot()
	var site_quote: Dictionary = site["apply_quote"]
	site_quote["site_stale"] = true
	site_quote["can_apply"] = false
	site_quote["site_reason"] = "The sidewalk cut changed under this lot."
	site["apply_quote"] = site_quote
	fake.snapshot = site
	fake.editor_state_changed.emit()
	check_true(hud.get_action_button(&"apply_lot").disabled, "site_stale disables Apply")
	check_true(
		hud.get_live_block().get_status_text().contains("sidewalk cut"),
		"the block quotes the site_reason"
	)

	fake.snapshot = _live_snapshot()
	var poor: Dictionary = fake.snapshot["apply_quote"]
	poor["affordable"] = false
	fake.snapshot["apply_quote"] = poor
	fake.editor_state_changed.emit()
	check_true(hud.get_action_button(&"apply_lot").disabled, "an unaffordable charge disables Apply")
	check_eq(hud.get_action_button(&"apply_lot").text, "Not enough funds", "and says why")
	check_true(
		hud.get_live_block().get_status_text().contains("treasury"),
		"the block explains the treasury shortfall"
	)
	_free_host()


func test_a_reviewable_stale_quote_exposes_the_existing_review_press() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	var snapshot := _live_snapshot()
	var quote: Dictionary = snapshot["apply_quote"]
	quote["stale"] = true
	quote["can_apply"] = false
	quote["reviewable"] = true
	quote["reason"] = "The lot changed. Review the quote and apply again."
	snapshot["apply_quote"] = quote
	fake.snapshot = snapshot
	fake.fail_next_apply = true
	fake.refresh_on_apply_refusal = true
	check_true(host.bind_session(fake), "the stale session binds")
	var hud := host.get_hud()
	var button := hud.get_action_button(&"apply_lot")
	check_false(button.disabled, "a reviewable stale quote offers the review press")
	check_eq(button.text, "Review the quote", "the press keeps the existing review label")

	button.pressed.emit()
	check_eq(fake.requests.back()["action"], &"apply_lot", "the review press reuses apply_lot")
	check_eq(fake.requests.back()["payload"]["quote_revision"], QUOTE_REVISION, "with the displayed revision")
	check_false(
		bool(fake.requests.back()["payload"].get("confirm_quote_change", false)),
		"the review press is not a confirmation"
	)
	check_true(host.is_bound(), "a review refusal keeps the session open")
	check_eq(button.text, "Confirm new price", "the refreshed quote asks one explicit question")
	check_false(button.disabled, "the confirmation is enabled")

	button.pressed.emit()
	var payload: Dictionary = fake.requests.back()["payload"]
	check_true(bool(payload.get("confirm_quote_change", false)), "the second press confirms the new price")
	check_eq(payload["quote_revision"], QUOTE_REVISION + 1, "and names the refreshed revision")
	check_false(host.is_bound(), "a confirmed apply ends the session")

	# A stale site plan cannot be refreshed by re-reading the target revisions.
	var site: Dictionary = _live_snapshot()
	var site_quote: Dictionary = site["apply_quote"]
	site_quote["stale"] = true
	site_quote["site_stale"] = true
	site_quote["can_apply"] = false
	site_quote["reviewable"] = true
	site["apply_quote"] = site_quote
	fake.snapshot = site
	check_true(host.bind_session(fake), "a stale site session binds")
	check_true(
		host.get_hud().get_action_button(&"apply_lot").disabled,
		"a site block that cannot refresh stays disabled"
	)
	_free_host()


func test_lot_controls_come_from_the_snapshot_and_default_to_the_three_entries() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	var snapshot := _live_snapshot()
	snapshot.erase("lot_actions")
	fake.snapshot = snapshot
	check_true(host.bind_session(fake), "a session without lot_actions binds")
	var hud := host.get_hud()
	var block := hud.get_live_block()
	var ids := block.get_action_ids()
	check_eq(ids.size(), 3, "the three discoverable defaults appear")
	check_true(ids.has(&"edit_shell_live"), "edit shell is discoverable")
	check_true(ids.has(&"move_building"), "move building is discoverable")
	check_true(ids.has(&"edit_boundary"), "lot boundary is discoverable")
	block.get_action_button(&"edit_shell_live").pressed.emit()
	check_eq(fake.requests.back()["action"], &"select_tab", "edit shell switches to the structure tab")
	check_eq(fake.requests.back()["payload"]["tab_id"], &"structure", "with the structure tab named")
	block.get_action_button(&"move_building").pressed.emit()
	check_eq(fake.requests.back()["action"], &"lot_action", "move sends the live-lot intent")
	check_eq(fake.requests.back()["payload"]["action_id"], &"move", "named move")
	block.get_action_button(&"edit_boundary").pressed.emit()
	check_eq(fake.requests.back()["payload"]["action_id"], &"boundary", "named boundary")

	# BC6.1 arms pointer modes on the lot view; the block has to name the armed mode
	# and turn the control into its stop, or the press looks like a no-op.
	var armed := _live_snapshot()
	armed.erase("lot_actions")
	armed["move_mode"] = true
	fake.snapshot = armed
	fake.editor_state_changed.emit()
	check_true(
		block.get_mode_note_text().contains("Move mode"),
		"an armed move mode is named under the controls"
	)
	check_eq(
		block.get_action_button(&"move_building").text,
		"Stop moving",
		"the move control becomes its stop"
	)
	check_eq(
		block.get_action_button(&"edit_boundary").text,
		"Lot boundary",
		"the other control keeps its label"
	)

	var staged := _live_snapshot()
	staged.erase("lot_actions")
	staged["boundary_staged"] = true
	staged["moving"] = true
	fake.snapshot = staged
	fake.editor_state_changed.emit()
	check_true(
		block.get_mode_note_text().contains("lot outline is staged"),
		"a staged lot outline is named"
	)
	check_true(
		block.get_mode_note_text().contains("Relocation preview"),
		"a relocation preview is named"
	)
	check_eq(
		block.get_action_button(&"move_building").text,
		"Move building",
		"ending the mode restores the label"
	)

	var custom := _live_snapshot()
	custom["lot_actions"] = [
		{
			"id": &"raise_pad",
			"label": "Raise the pad",
			"action": &"set_property",
			"payload": {"property": &"pad_height", "value": 0.4},
		},
	]
	fake.snapshot = custom
	fake.editor_state_changed.emit()
	check_eq(block.get_action_ids(), [&"raise_pad"], "a published control list wins over the defaults")
	block.get_action_button(&"raise_pad").pressed.emit()
	check_eq(fake.requests.back()["action"], &"set_property", "the published action is forwarded")
	check_almost(float(fake.requests.back()["payload"]["value"]), 0.4, 0.0001, "with its payload")
	_free_host()


func test_studio_mode_hides_the_live_block_and_keeps_save_and_place() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	check_true(host.bind_session(fake), "the studio session binds")
	var hud := host.get_hud()
	check_false(hud.get_live_block().is_quoting(), "Studio shows no live-lot block")
	check_eq(hud.get_action_button(&"save_and_place").text, "Save & Place", "Studio keeps its action")
	check_false(hud.get_action_button(&"save_and_place").disabled, "and it needs no live quote")
	_free_host()


# --- templates --------------------------------------------------------------

func test_templates_browse_elevations_openings_and_swatches() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	fake.snapshot["templates"] = _templates_block()
	check_true(host.bind_session(fake), "a session with templates binds")
	var hud := host.get_hud()
	hud.select_tab(&"templates")
	var panel := hud.get_templates_panel()
	check_true(panel.is_library_connected(), "the Templates tab shows the library")
	check_eq(panel.get_template_count(), 2, "both saved designs are listed")
	check_true(panel.get_template_button(&"tpl_cottage") != null, "a design is browsable by name")
	check_true(panel.get_summary_text().contains("2 elevations"), "the summary counts elevations")
	check_true(panel.get_summary_text().contains("2 colorways"), "the summary counts colorways")

	panel.get_template_button(&"tpl_cottage").pressed.emit()
	check_eq(fake.requests.back()["action"], &"open_template", "browsing opens the design")
	check_eq(fake.requests.back()["payload"]["template_id"], &"tpl_cottage", "with its id")

	check_eq(panel.get_variant_ids(), [&"var_front", &"var_side"], "each elevation has a control")
	panel.get_variant_button(&"var_side").pressed.emit()
	check_eq(fake.requests.back()["action"], &"select_variant", "an elevation sends select_variant")
	check_eq(fake.requests.back()["payload"]["variant_id"], &"var_side", "with the picked elevation")
	check_true(panel.get_variant_button(&"var_side").button_pressed, "the pick is pressed")

	check_eq(
		panel.get_layout_button(&"shared").text,
		"Shared",
		"the Shared opening layout is the named default"
	)
	check_true(panel.get_layout_button(&"shared").button_pressed, "Shared is active by default")
	panel.get_layout_button(&"custom").pressed.emit()
	check_eq(fake.requests.back()["action"], &"set_opening_layout", "Custom sends set_opening_layout")
	check_eq(fake.requests.back()["payload"]["layout"], &"custom", "with the layout")
	check_eq(fake.requests.back()["payload"]["variant_id"], &"var_side", "for the picked elevation")

	panel.get_colorway_button(&"cw_slate").pressed.emit()
	check_eq(fake.requests.back()["action"], &"select_colorway", "a swatch sends select_colorway")
	check_eq(fake.requests.back()["payload"]["colorway_id"], &"cw_slate", "with the swatch id")
	check_true(panel.get_colorway_button(&"cw_slate").button_pressed, "the swatch reads chosen")
	_free_host()


func test_templates_actions_save_duplicate_and_open_the_pool() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	fake.snapshot["templates"] = _templates_block()
	check_true(host.bind_session(fake), "the templates session binds")
	var hud := host.get_hud()
	hud.select_tab(&"templates")
	var panel := hud.get_templates_panel()
	panel.get_template_button(&"tpl_cottage").pressed.emit()
	panel.get_variant_button(&"var_side").pressed.emit()
	panel.get_save_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"save_template", "Save sends save_template")
	panel.get_duplicate_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"duplicate_variant", "Duplicate sends duplicate_variant")
	check_eq(fake.requests.back()["payload"]["variant_id"], &"var_side", "for the open elevation")

	# The pool button must work in the real game: it mounts the self-registering
	# host and hands it the session's own library, not just an action id.
	check_true(BuildingPoolHost.find_registered() == null, "no pool host exists before the press")
	panel.get_pool_button().pressed.emit()
	var pool_host := BuildingPoolHost.find_registered()
	check_true(pool_host != null, "the pool button mounts the host")
	if pool_host != null:
		check_true(pool_host.is_open(), "and opens the card")
		check_true(
			pool_host.get_panel().get_template_button(&"tpl_cottage") != null,
			"the card lists the session's own designs"
		)
		pool_host.close_pool()
		pool_host.free()
	_free_host()


func test_an_empty_library_keeps_save_and_the_pool_reachable() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	var studio := _studio_snapshot()
	var block := _templates_block()
	block["rows"] = []
	studio["templates"] = block
	fake.snapshot = studio
	check_true(host.bind_session(fake), "a session with an empty library binds")
	var hud := host.get_hud()
	hud.select_tab(&"templates")
	var panel := hud.get_templates_panel()
	check_true(panel.is_library_connected(), "the Templates surface still shows")
	check_eq(panel.get_template_count(), 0, "no designs are listed")
	check_true(
		panel.get_empty_text().contains("Save to Library"),
		"the empty state points at Save"
	)
	check_true(panel.get_save_button().visible, "and Save is right there")
	check_true(panel.get_pool_button().visible, "the pool is reachable before a design exists")
	check_false(panel.get_duplicate_button().visible, "Duplicate needs a design and hides")
	_free_host()


func test_switching_a_style_keeps_the_draft_and_the_hud_state() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _live_snapshot()
	fake.snapshot["catalog"] = {
		&"structure": [{"id": &"block", "label": "Block"}],
		&"finishes": [{"id": &"brick", "label": "Brick", "swatch": "#b06a4f"}],
	}
	fake.snapshot["templates"] = _templates_block()
	check_true(host.bind_session(fake), "the live session binds")
	var hud := host.get_hud()
	hud.select_story(&"story_b")
	hud.select_tab(&"finishes")
	var swatch := hud.get_panel_controls().get_swatch_button(&"brick")
	check_true(swatch != null, "the finish swatch is reachable")
	if swatch != null:
		swatch.pressed.emit()
	check_eq(hud.get_chosen_finish(&"finishes"), &"brick", "the chosen finish is remembered")
	var story_requests := fake.requests.size()

	hud.select_tab(&"templates")
	var panel := hud.get_templates_panel()
	check_true(panel.is_library_connected(), "the Templates tab opens inside the same session")
	panel.get_variant_button(&"var_side").pressed.emit()
	hud.select_tab(&"structure")
	check_eq(hud.get_active_tab(), &"structure", "the player is back on Structure")
	check_false(panel.visible, "Templates hides when another tab is active")
	check_eq(hud.get_chosen_finish(&"finishes"), &"brick", "the style switch keeps the chosen finish")
	var story_button := hud.get_story_button(&"story_b")
	check_true(story_button != null and story_button.button_pressed, "the active story is unchanged")
	var resets := 0
	for request in fake.requests:
		var action := StringName(str(request.get("action", &"")))
		if action == &"request_close" or action == &"undo" or action == &"redo":
			resets += 1
	check_eq(resets, 0, "switching a style never closes or resets the draft")
	check_eq(
		fake.snapshot["templates"]["variant_id"],
		&"var_side",
		"the session owns the variant, not the HUD"
	)
	check_true(fake.requests.size() > story_requests, "the template intents did reach the session")
	_free_host()


# --- building pool ----------------------------------------------------------

func test_the_pool_starts_with_an_explanation_and_includes_all_three_scopes() -> void:
	_reset()
	var root := get_tree_root()
	if root == null:
		return
	var panel := BuildingPoolPanel.new()
	root.add_child(panel)
	var first := FakeParcels.new()
	root.add_child(first)
	panel.open_panel(first, Callable(self, "_library_rows"))
	check_true(panel.is_open(), "the panel opens")
	check_eq(panel.get_pool_count(), 0, "a fresh district allows nothing")
	check_true(
		panel.get_empty_text().contains("No designs are allowed yet"),
		"the empty state names the state"
	)
	check_true(
		panel.get_empty_text().contains("Automatic growth skips every vacant lot"),
		"the empty state explains what growth does"
	)
	var no_entries: Array[StringName] = []
	check_eq(panel.get_entry_ids(), no_entries, "no entry rows yet")

	panel.get_template_button(&"tpl_cottage").pressed.emit()
	panel.get_include_button().pressed.emit()
	check_eq(panel.get_pool_count(), 1, "a whole template is included")
	var template_entry: Dictionary = first.pool.get_entries()[0]
	check_eq(StringName(str(template_entry.get("scope", &""))), &"template", "the scope is template-wide")
	check_true(
		DistrictBuildingPool.all_allows(first.pool, &"tpl_cottage", &"var_side", &"cw_sand"),
		"a template pin allows every elevation and colorway"
	)
	var restored := DistrictBuildingPool.new()
	restored.load_state(first.pool.to_state())
	check_true(
		DistrictBuildingPool.all_allows(restored, &"tpl_cottage", &"var_side", &"cw_sand"),
		"a card-created pin survives the pool's save/load round trip"
	)
	check_true(
		panel.get_entry_toggle(StringName(str(template_entry.get("id", &"")))) != null,
		"the included design has an include toggle"
	)

	# One elevation only, on a clean pool: a variant pin must stay inside the scope.
	var variant_pool := FakeParcels.new()
	root.add_child(variant_pool)
	panel.open_panel(variant_pool, Callable(self, "_library_rows"))
	panel.get_template_button(&"tpl_cottage").pressed.emit()
	panel.get_scope_button(&"variant").pressed.emit()
	panel.get_variant_button(&"var_front").pressed.emit()
	panel.get_include_button().pressed.emit()
	check_eq(panel.get_pool_count(), 1, "one elevation is included")
	var variant_entry: Dictionary = variant_pool.pool.get_entries()[0]
	check_eq(StringName(str(variant_entry.get("scope", &""))), &"variant", "the scope is one elevation")
	check_eq(StringName(str(variant_entry.get("variant_id", &""))), &"var_front", "the elevation is named")
	check_true(
		DistrictBuildingPool.all_allows(variant_pool.pool, &"tpl_cottage", &"var_front", &"cw_sand"),
		"a variant pin allows its elevation in any colorway"
	)
	check_false(
		DistrictBuildingPool.all_allows(variant_pool.pool, &"tpl_cottage", &"var_side", &"cw_slate"),
		"and refuses the other elevation"
	)

	# One colorway only, again on a clean pool: it honours the selected elevation.
	var colorway_pool := FakeParcels.new()
	root.add_child(colorway_pool)
	panel.open_panel(colorway_pool, Callable(self, "_library_rows"))
	panel.get_template_button(&"tpl_workshop").pressed.emit()
	panel.get_scope_button(&"colorway").pressed.emit()
	panel.get_colorway_button(&"cw_slate").pressed.emit()
	panel.get_include_button().pressed.emit()
	check_eq(panel.get_pool_count(), 1, "one colorway is included")
	var colorway_entry: Dictionary = colorway_pool.pool.get_entries()[0]
	check_eq(StringName(str(colorway_entry.get("scope", &""))), &"colorway", "the scope is one colorway")
	check_true(
		DistrictBuildingPool.all_allows_design(
			colorway_pool.pool, &"tpl_workshop", &"var_front", &"cw_slate", &"var_front"
		),
		"a colorway pin allows its selected elevation"
	)
	check_false(
		DistrictBuildingPool.all_allows_design(
			colorway_pool.pool, &"tpl_workshop", &"var_front", &"cw_sand", &"var_front"
		),
		"and refuses another colorway"
	)
	panel.free()
	first.free()
	variant_pool.free()
	colorway_pool.free()


func test_pool_entries_can_be_excluded_and_removed() -> void:
	_reset()
	var root := get_tree_root()
	if root == null:
		return
	var parcels := FakeParcels.new()
	root.add_child(parcels)
	var panel := BuildingPoolPanel.new()
	root.add_child(panel)
	panel.open_panel(parcels, Callable(self, "_library_rows"))
	panel.get_template_button(&"tpl_cottage").pressed.emit()
	panel.get_include_button().pressed.emit()
	var entry_id := StringName(str(parcels.pool.get_entries()[0].get("id", &"")))
	var toggle := panel.get_entry_toggle(entry_id)
	check_true(toggle != null, "the included design has a toggle")
	if toggle != null:
		toggle.set_pressed_no_signal(false)
		toggle.toggled.emit(false)
	check_false(parcels.pool.get_entries()[0]["enabled"], "excluding keeps the entry but disables it")
	check_false(
		DistrictBuildingPool.all_allows(parcels.pool, &"tpl_cottage", &"var_side", &"cw_sand"),
		"an excluded design does not grow"
	)
	if toggle != null:
		toggle.set_pressed_no_signal(true)
		toggle.toggled.emit(true)
	check_true(parcels.pool.get_entries()[0]["enabled"], "including it again takes one toggle")
	check_true(
		DistrictBuildingPool.all_allows(parcels.pool, &"tpl_cottage", &"var_side", &"cw_sand"),
		"and membership returns"
	)
	var remove := panel.get_remove_button(entry_id)
	check_true(remove != null, "a row can be removed")
	if remove != null:
		remove.pressed.emit()
	check_eq(panel.get_pool_count(), 0, "remove empties the pool")
	var cleared: Array[StringName] = []
	check_eq(panel.get_entry_ids(), cleared, "and the row is gone")

	# Clearing wipes saved district state with no undo: the first press only arms.
	panel.get_template_button(&"tpl_cottage").pressed.emit()
	panel.get_include_button().pressed.emit()
	check_eq(panel.get_pool_count(), 1, "a design is back for the clear test")
	panel.get_clear_button().pressed.emit()
	check_eq(panel.get_pool_count(), 1, "the first Clear press only arms it")
	check_eq(panel.get_clear_button().text, "Clear all?", "and the button says what the second does")
	check_true(
		panel.get_status_text().contains("Press Clear all again"),
		"the card explains the confirmation"
	)
	panel.get_clear_button().pressed.emit()
	check_eq(panel.get_pool_count(), 0, "the second press clears the pool")
	panel.free()
	parcels.free()


func test_pool_without_a_library_or_district_is_an_honest_empty_state() -> void:
	_reset()
	var root := get_tree_root()
	if root == null:
		return
	var panel := BuildingPoolPanel.new()
	root.add_child(panel)
	# No session, no service and an empty read-only snapshot: the honest empty
	# state, proven without depending on what the shipped library happens to hold.
	panel.set_snapshot_provider(Callable(self, "_no_rows"))
	panel.open_panel(null, Callable())
	check_eq(
		panel.get_library_note_text(),
		"No saved designs yet. Make one in the Studio.",
		"a missing library shows the plain empty state"
	)
	check_true(panel.get_include_button().disabled, "nothing can be included without a design")
	check_true(
		panel.get_empty_text().contains("No designs are allowed yet"),
		"the empty pool still explains the state"
	)
	check_eq(panel.get_pool_count(), 0, "no district means no pool")

	var parcels := FakeParcels.new()
	root.add_child(parcels)
	ServiceLocator.register(&"parcels", parcels)
	panel.open_panel(null, Callable(self, "_library_rows"))
	check_eq(panel.get_pool_count(), 0, "the registered district service is found")
	check_false(panel.get_include_button().disabled, "a design can be included once both sides exist")
	ServiceLocator.unregister(&"parcels", parcels)
	panel.free()
	parcels.free()


func test_the_pool_host_opens_from_the_approved_action_and_closes_with_escape() -> void:
	_reset()
	var root := get_tree_root()
	if root == null:
		return
	var parcels := FakeParcels.new()
	root.add_child(parcels)
	ServiceLocator.register(&"parcels", parcels)
	_pool_host = BuildingPoolHost.new()
	_pool_host.name = "BuildingPoolHost"
	root.add_child(_pool_host)
	check_false(_pool_host.is_open(), "the host starts closed and inert")
	check_eq(
		ServiceLocator.get_service(BuildingPoolHost.SERVICE_KEY),
		_pool_host,
		"the host registers itself so a lane can open it"
	)
	EventBus.action_requested.emit(&"building_pool", null)
	check_true(_pool_host.is_open(), "the approved action opens the pool")
	check_true(_pool_host.visible, "the layer becomes visible")
	check_true(_pool_host.layer > BuildingCreatorHudHost.HUD_LAYER, "the pool draws above the creator")

	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	# `_input`, not `_unhandled_input`: the card wins the key before the creator
	# HUD or the district can also act on it.
	_pool_host._input(escape)
	check_false(_pool_host.is_open(), "Escape closes the pool")
	check_false(_pool_host.visible, "and the layer hides again")
	ServiceLocator.unregister(&"parcels", parcels)
	_free_pool_host()
	parcels.free()


func test_a_new_district_lists_the_stock_templates_before_the_studio() -> void:
	_reset()
	var root := get_tree_root()
	if root == null:
		return
	check_true(BuildingCreatorHudHost.find_registered() == null, "no Studio session exists yet")
	var parcels := FakeParcels.new()
	root.add_child(parcels)
	var panel := BuildingPoolPanel.new()
	root.add_child(panel)
	panel.open_panel(parcels, Callable())
	var stock := BlueprintLibrary.list_templates()
	check_true(stock.size() > 0, "the shipped read-only snapshot has stock templates")
	var listed := 0
	for row in stock:
		var template_id := StringName(str((row as Dictionary).get("template_id", &"")))
		if panel.get_template_button(template_id) != null:
			listed += 1
	check_eq(listed, stock.size(), "a fresh district lists every stock template")
	if not stock.is_empty():
		var first: Dictionary = stock[0]
		var first_id := StringName(str(first.get("template_id", &"")))
		var button := panel.get_template_button(first_id)
		check_true(button != null, "the first stock design has a pill")
		if button != null:
			check_eq(button.text, str(first.get("name", "")), "the pill shows the stock name")
	check_false(panel.get_include_button().disabled, "a stock design can be included at once")
	check_true(panel.get_selected_template() != &"", "the panel preselects a design")
	panel.free()
	parcels.free()


func test_a_later_empty_session_cannot_read_the_previous_library() -> void:
	_reset()
	var root := get_tree_root()
	if root == null:
		return
	var parcels := FakeParcels.new()
	root.add_child(parcels)
	var creator := _make_host()
	if creator == null:
		return
	var first_session := FakeSession.new()
	first_session.snapshot = _studio_snapshot()
	first_session.snapshot["templates"] = _templates_block()
	check_true(creator.bind_session(first_session), "session A binds")
	_pool_host = BuildingPoolHost.new()
	root.add_child(_pool_host)
	EventBus.action_requested.emit(&"building_pool", null)
	check_true(
		_pool_host.get_panel().get_template_button(&"tpl_cottage") != null,
		"session A's designs are listed"
	)
	_pool_host.close_pool()

	# Session B publishes no designs. The Templates button then passes no rows (the
	# HUD only calls set_template_rows for a non-empty array), so the reopened card
	# must not keep session A's library.
	var empty_session := FakeSession.new()
	empty_session.snapshot = _studio_snapshot()
	var block := _templates_block()
	block["rows"] = []
	empty_session.snapshot["templates"] = block
	check_true(creator.bind_session(empty_session), "session B binds with an empty library")
	EventBus.action_requested.emit(&"building_pool", null)
	check_true(_pool_host.is_open(), "the pool reopens beside session B")
	check_true(
		_pool_host.get_panel().get_template_button(&"tpl_cottage") == null,
		"no design from session A leaks into session B"
	)
	check_true(
		_pool_host.get_panel().get_include_button().disabled,
		"a stale design cannot be pinned"
	)
	check_true(
		_pool_host.get_panel().is_library_note_visible(),
		"the card shows its library note"
	)
	check_eq(
		_pool_host.get_panel().get_library_note_text(),
		"No saved designs yet. Make one in the Studio.",
		"the note says this session is empty, not that the library is missing"
	)
	_free_pool_host()
	_free_host()
	parcels.free()


func test_a_full_pool_scrolls_at_1280x720_and_the_opener_gets_focus_back() -> void:
	_reset()
	var root := get_tree_root()
	if root == null:
		return
	var parcels := FakeParcels.new()
	for index in 20:
		parcels.pool.add_entry(StringName("tmpl_%02d" % index))
	root.add_child(parcels)
	var rows: Array = []
	for index in 20:
		rows.append({"template_id": StringName("tmpl_%02d" % index), "name": "Design %d" % index})
	var host := BuildingPoolHost.new()
	root.add_child(host)
	var opener := Button.new()
	opener.text = "Community pool"
	root.add_child(opener)
	opener.grab_focus()
	check_eq(root.gui_get_focus_owner(), opener, "the opener starts focused")
	host.get_panel().set_template_rows(rows)
	host.open_pool(parcels, Callable())
	host.layout_for_size(Vector2(1280, 720))
	var panel := host.get_panel()
	check_eq(panel.get_pool_count(), 20, "a full pool of 20 designs")
	check_true(panel.position.y >= 0.0, "the card starts on screen")
	check_true(
		panel.position.y + panel.size.y <= 720.0 + 0.5,
		"the card ends inside a 720 px screen (bottom %.1f)" % (panel.position.y + panel.size.y)
	)
	check_true(
		panel.get_natural_height() > panel.size.y,
		"20 entries need more height than the card allows"
	)
	var scroll := panel.get_scroll_container()
	check_true(scroll != null, "the entry list scrolls")
	if scroll != null:
		check_eq(scroll.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_AUTO, "it scrolls on demand")
		check_true(scroll.follow_focus, "Tab follows the focused row into view")
		var entry_id: StringName = panel.get_entry_ids()[0]
		check_true(scroll.is_ancestor_of(panel.get_entry_toggle(entry_id)), "entries live in the scroll")
		check_false(
			scroll.is_ancestor_of(panel.get_include_button()),
			"Include stays outside the scrolling list"
		)
		check_false(
			scroll.is_ancestor_of(panel.get_clear_button()),
			"Clear stays outside the scrolling list"
		)
	check_eq(root.gui_get_focus_owner(), panel.get_close_button(), "opening moves focus to Close")
	host.close_pool()
	check_eq(root.gui_get_focus_owner(), opener, "closing returns focus to the opener")

	# A flyout row can be hidden by the time the card closes. Focus must then move
	# to a visible neighbour, never onto a control of the closing card.
	var neighbour := Button.new()
	neighbour.text = "Next control"
	root.add_child(neighbour)
	opener.show()
	opener.grab_focus()
	host.open_pool()
	opener.hide()
	host.close_pool()
	check_eq(root.gui_get_focus_owner(), neighbour, "a hidden opener hands focus to its next neighbour")
	neighbour.free()
	host.free()
	opener.free()
	parcels.free()


func test_an_outside_click_closes_the_pool_without_reaching_the_district() -> void:
	_reset()
	var root := get_tree_root()
	if root == null:
		return
	var parcels := FakeParcels.new()
	root.add_child(parcels)
	_pool_host = BuildingPoolHost.new()
	root.add_child(_pool_host)
	EventBus.action_requested.emit(&"building_pool", null)
	check_true(_pool_host.is_open(), "the pool opens")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(20.0, 300.0)
	_pool_host.get_root_control().gui_input.emit(click)
	check_false(_pool_host.is_open(), "a click outside the card dismisses it")
	check_eq(
		_pool_host.get_root_control().mouse_filter,
		Control.MOUSE_FILTER_IGNORE,
		"the root stops blocking once the card is closed"
	)
	_free_pool_host()
	parcels.free()


func test_a_creator_session_end_closes_the_pool() -> void:
	_reset()
	var root := get_tree_root()
	if root == null:
		return
	var parcels := FakeParcels.new()
	root.add_child(parcels)
	var creator := _make_host()
	if creator == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _studio_snapshot()
	fake.snapshot["templates"] = _templates_block()
	check_eq(
		BuildingPoolHost.CREATOR_HOST_KEY,
		BuildingCreatorHudHost.SERVICE_KEY,
		"the pool follows the creator host's registered service key"
	)
	check_true(creator.bind_session(fake), "a Studio session binds")
	_pool_host = BuildingPoolHost.new()
	root.add_child(_pool_host)
	EventBus.action_requested.emit(&"building_pool", null)
	check_true(_pool_host.is_open(), "the pool opens beside the session")
	check_true(
		_pool_host.get_panel().get_template_button(&"tpl_cottage") != null,
		"the session's designs are listed"
	)
	creator.unbind_session()
	check_false(_pool_host.is_open(), "ending the session closes the pool")
	check_eq(
		_pool_host.get_root_control().mouse_filter,
		Control.MOUSE_FILTER_IGNORE,
		"the pointer returns to the district"
	)
	check_true(
		_pool_host.get_panel().get_template_button(&"tpl_cottage") == null,
		"the ended session's designs are dropped"
	)
	_free_pool_host()
	_free_host()
	parcels.free()


# --- layout and input -------------------------------------------------------

func test_small_screen_layout_keeps_the_price_block_readable() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _live_snapshot()
	check_true(host.bind_session(fake), "the live session binds")
	var hud := host.get_hud()
	var viewport := Vector2(1280, 720)
	hud.layout_for_size(viewport)
	var rects := hud.get_panel_rects()
	check_eq(rects.size(), 4, "four panels dock on screen")
	for rect in rects:
		check_true(rect.position.x >= 0.0 and rect.position.y >= 0.0, "a panel starts on screen")
		check_true(rect.end.x <= viewport.x + 0.5, "a panel ends inside the width")
		check_true(rect.end.y <= viewport.y + 0.5, "a panel ends inside the height")
	var block := hud.get_live_block()
	check_true(block.is_quoting(), "the price block is visible at 1280 x 720")
	var side := hud.get_side_panel()
	check_true(
		block.get_combined_minimum_size().x <= side.size.x - 20.0,
		"the price block wraps inside the side panel"
	)
	check_true(hud.get_catalog_height() <= viewport.y - 64.0, "the catalog stays above the bottom bar")
	check_true(hud.get_side_min_height() <= viewport.y, "the side column fits a 720 px screen")
	_free_host()


func test_keyboard_tab_order_reaches_every_new_control() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _live_snapshot()
	fake.snapshot["templates"] = _templates_block()
	check_true(host.bind_session(fake), "the live session binds")
	var hud := host.get_hud()
	var block := hud.get_live_block()
	var first := block.get_action_button(&"edit_shell_live")
	check_true(first != null and first.focus_mode == Control.FOCUS_ALL, "a lot control is focusable")
	var chain := _focus_chain(first, 12)
	check_true(chain.has(block.get_action_button(&"move_building")), "tab order reaches Move building")
	check_true(chain.has(block.get_action_button(&"edit_boundary")), "tab order reaches Lot boundary")

	hud.select_tab(&"templates")
	var panel := hud.get_templates_panel()
	var save := panel.get_save_button()
	check_true(save != null and save.focus_mode == Control.FOCUS_ALL, "Save is focusable")
	var template_chain := _focus_chain(save, 12)
	check_true(template_chain.has(panel.get_duplicate_button()), "tab order reaches Duplicate")
	check_true(template_chain.has(panel.get_pool_button()), "tab order reaches the Community pool")
	for button in [panel.get_template_button(&"tpl_cottage"), panel.get_variant_button(&"var_front"),
			panel.get_layout_button(&"shared"), panel.get_colorway_button(&"cw_slate")]:
		check_true(
			button != null and button.focus_mode == Control.FOCUS_ALL,
			"every template choice is keyboard reachable"
		)
	_free_host()


func test_the_new_panels_never_bleed_the_pointer() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _live_snapshot()
	check_true(host.bind_session(fake), "the live session binds")
	var hud := host.get_hud()
	check_eq(hud.mouse_filter, Control.MOUSE_FILTER_IGNORE, "the HUD root lets the pointer through")
	for panel in hud.get_panels():
		check_eq(panel.mouse_filter, Control.MOUSE_FILTER_STOP, "a panel stops its own clicks")
	var block := hud.get_live_block()
	check_eq(block.mouse_filter, Control.MOUSE_FILTER_IGNORE, "the price block itself is transparent")
	var button := block.get_action_button(&"edit_shell_live")
	check_true(
		button != null and button.mouse_filter != Control.MOUSE_FILTER_IGNORE,
		"its buttons take their clicks"
	)
	_free_host()

	var root := get_tree_root()
	if root == null:
		return
	var pool_host := BuildingPoolHost.new()
	root.add_child(pool_host)
	pool_host.open_pool(null, Callable(self, "_library_rows"))
	check_eq(pool_host.get_panel().mouse_filter, Control.MOUSE_FILTER_STOP, "the pool card stops its own clicks")
	check_eq(
		pool_host.get_root_control().mouse_filter,
		Control.MOUSE_FILTER_STOP,
		"the open pool root blocks the district under it"
	)
	pool_host.close_pool()
	check_eq(
		pool_host.get_root_control().mouse_filter,
		Control.MOUSE_FILTER_IGNORE,
		"the closed pool root feeds the district again"
	)
	pool_host.free()


# --- fixtures ---------------------------------------------------------------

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
		"catalog": {},
		"issues": [],
		"estimated_cents": QUOTE_ESTIMATE,
		"apply_quote": {
			"kind": &"revision",
			"estimated_cents": QUOTE_ESTIMATE,
			"charge_cents": QUOTE_CHARGE,
			"total_cents": QUOTE_CHARGE,
			"retained_cents": QUOTE_RETAINED,
			"revision": QUOTE_REVISION,
			"issue_revision": 4,
			"can_apply": true,
			"affordable": true,
			"blocking": [],
			"unacknowledged": [],
			"items": [
				{"id": &"construction", "label": "Construction", "cents": 800_000},
				{"id": &"grading", "label": "Site grading", "cents": 240_000},
			],
		},
		"can_apply": true,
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
	}


func _studio_snapshot() -> Dictionary:
	var snapshot := _live_snapshot()
	snapshot["session_mode"] = &"studio"
	snapshot["selection"] = {}
	snapshot["apply_quote"] = {}
	snapshot["can_apply"] = false
	snapshot.erase("lot_actions")
	return snapshot


func _no_rows() -> Array:
	return []


func _templates_block() -> Dictionary:
	return {
		"rows": _library_rows(),
		"selected_id": &"tpl_cottage",
		"variant_id": &"var_front",
		"colorway_id": &"cw_slate",
		"layout": &"shared",
		"can_save": true,
		"can_duplicate": true,
		"dirty": true,
	}


func _library_rows() -> Array:
	return [
		{
			"template_id": &"tpl_cottage",
			"blueprint_id": &"cottage_a",
			"name": "Cozy cottage",
			"style_id": &"craftsman",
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
				{"colorway_id": &"cw_sand", "name": "Sand", "slot_count": 3},
			],
			"selected": {"variant_id": &"var_front", "colorway_id": &"cw_slate"},
		},
		{
			"template_id": &"tpl_workshop",
			"blueprint_id": &"workshop_b",
			"name": "Corner workshop",
			"style_id": &"industrial",
			"stock_only": true,
			"variant_count": 1,
			"colorway_count": 2,
			"variants": [
				{
					"variant_id": &"var_front",
					"name": "Front elevation",
					"roof": &"flat",
					"facade": &"concrete",
					"layout": &"shared",
				},
			],
			"colorways": [
				{"colorway_id": &"cw_slate", "name": "Slate", "slot_count": 2, "color": "#6b7d8f"},
				{"colorway_id": &"cw_sand", "name": "Sand", "slot_count": 2},
			],
			"selected": {"variant_id": &"var_front", "colorway_id": &"cw_slate"},
		},
	]


# --- helpers ----------------------------------------------------------------

func _reset() -> void:
	_free_host()
	_free_pool_host()
	var leftover := BuildingCreatorHudHost.find_registered()
	if leftover != null and is_instance_valid(leftover):
		ServiceLocator.unregister(BuildingCreatorHudHost.SERVICE_KEY, leftover)
		if not leftover.is_queued_for_deletion():
			leftover.free()
	var pool_leftover := BuildingPoolHost.find_registered()
	if pool_leftover != null and is_instance_valid(pool_leftover):
		ServiceLocator.unregister(BuildingPoolHost.SERVICE_KEY, pool_leftover)
		if not pool_leftover.is_queued_for_deletion():
			pool_leftover.free()
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels != null:
		ServiceLocator.unregister(&"parcels", parcels)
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


func _free_pool_host() -> void:
	if _pool_host != null and is_instance_valid(_pool_host):
		ServiceLocator.unregister(BuildingPoolHost.SERVICE_KEY, _pool_host)
		_pool_host.free()
	_pool_host = null


func _record_action(action_id: StringName, target: Object) -> void:
	_seen_actions.append(action_id)
	_seen_targets.append(target)


## Walk the real focus chain from `start`. Godot follows tree order unless a
## control overrides it, so this checks the order a keyboard player actually gets.
func _focus_chain(start: Control, limit: int) -> Array[Control]:
	var out: Array[Control] = []
	if start == null or not start.is_inside_tree():
		return out
	var current := start
	for _index in limit:
		var next := current.find_next_valid_focus()
		if next == null or next == current or out.has(next):
			break
		out.append(next)
		current = next
	return out
