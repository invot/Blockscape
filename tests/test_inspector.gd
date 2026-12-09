extends "res://tests/TestCase.gd"
## P2.3 — the inspection and overlay surface (lane H).
##
## What this file guards, in the prompt's order:
##   1. InspectorCard: 0/1/3 rows without a layout collapse, tone colours, the 120 ms
##      fade, building defaults (Edit Shell in Builder, Relocate), the citizen
##      follow-cam placeholder, and action ids that round-trip through EventBus;
##   2. the overlay picker, the legend chip and the exclusivity the service enforces;
##   3. the UtilityBar toggles: disabled with "coming in 0.2" until a provider exists,
##      pressed state always re-read from OverlayService;
##   4. the minimap: one parcel and zero roads draw exactly two layers, the layer
##      toggles hide a layer, and parcel hover is shared with SelectionService.
##
## Overlay providers are faked here, under the real ids, exactly as contract §9 says
## tests must. In 0.1 no lane registers one, so every fake is unregistered again in
## the same test; a later wave that registers these ids must clear them the same way.

const VIEWPORT := Vector2(1280, 720)
const HUD_SCENE := "res://ui/HUDRoot.tscn"
const CITIZEN_SCENE := "res://ui/CitizenCard.tscn"

var _hud: HUDRoot = null
var _seen_actions: Array[StringName] = []
var _seen_targets: Array[Object] = []


# --- fakes ------------------------------------------------------------------

class FakeInspectable:
	extends RefCounted
	var kind := &"parcel"
	var title := "Test lot"
	var rows: Array = []
	var actions: Array = []

	func get_inspect_kind() -> StringName:
		return kind

	func get_inspect_title() -> String:
		return title

	func get_inspect_rows() -> Array:
		return rows

	func get_inspect_actions() -> Array:
		return actions


## A citizen-shaped inspectable (contract §7). No sentiment service is registered, so
## the card must fall back to the inspectable title and the neutral note — the path a
## real agent takes in a build without P4.3's service.
class FakeCitizen:
	extends RefCounted
	var agent_id := &"agent_7"
	var title := "Ada Chen"
	var rows: Array = [
		{"label": "Age", "value": "34", "tone": 0},
		{"label": "Mood", "value": "Content", "tone": 1},
	]

	func get_inspect_kind() -> StringName:
		return &"citizen"

	func get_inspect_title() -> String:
		return title

	func get_inspect_rows() -> Array:
		return rows

	func get_inspect_actions() -> Array:
		return []

	func get_agent_id() -> StringName:
		return agent_id


class FakeProvider:
	extends RefCounted
	var group: StringName
	var label: String
	var texture: Texture2D

	func _init(group_id: StringName, label_text: String, heatmap: Texture2D = null) -> void:
		group = group_id
		label = label_text
		texture = heatmap

	func get_overlay_group() -> StringName:
		return group

	func get_overlay_label() -> String:
		return label

	func get_heatmap() -> Texture2D:
		return texture


## Contract §5c allows a provider to draw its own canvas instead of answering a
## heatmap; the legend must treat that as live data, not as "no data".
class FakeDrawingProvider:
	extends RefCounted
	var group: StringName
	var label: String

	func _init(group_id: StringName, label_text: String) -> void:
		group = group_id
		label = label_text

	func get_overlay_group() -> StringName:
		return group

	func get_overlay_label() -> String:
		return label

	func draw_overlay(_canvas: CanvasItem) -> void:
		pass


class FakeParcelService:
	extends RefCounted
	var parcels: Array = []

	func get_parcels() -> Array:
		return parcels


# --- inspector: rows --------------------------------------------------------

func test_inspector_renders_zero_one_and_three_rows() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var card := InspectorCard.new()
	root.add_child(card)
	var target := FakeInspectable.new()

	check_true(card.show_target(target), "an inspectable with no rows still opens")
	check_eq(card.get_row_count(), 0, "zero rows")
	check_false(card.is_rows_visible(), "the row box collapses out of the layout")
	var zero_height := card.get_combined_minimum_size().y
	check_true(zero_height > 0.0, "the title keeps a real height with zero rows")

	target.rows = [{"label": "Zone", "value": "Park", "tone": 0}]
	check_true(card.show_target(target), "one-row target accepted")
	check_eq(card.get_row_count(), 1, "one row")
	check_true(card.is_rows_visible(), "the row box returns")
	var one_height := card.get_combined_minimum_size().y
	check_true(one_height > zero_height, "one row grows the card")

	target.rows = [
		{"label": "Zone", "value": "Park", "tone": 1},
		{"label": "Area", "value": "120 m²", "tone": 2},
		{"label": "Access", "value": "None", "tone": 3},
	]
	check_true(card.show_target(target), "three-row target accepted")
	check_eq(card.get_row_count(), 3, "three rows")
	var three_height := card.get_combined_minimum_size().y
	check_true(three_height > one_height, "three rows grow it again")
	check_eq(card.get_row_tone_color(0), Tokens.GREEN_500, "tone 1 is good")
	check_eq(card.get_row_tone_color(1), Tokens.GOLD_500, "tone 2 is a warning")
	check_eq(card.get_row_tone_color(2), Tokens.RED_500, "tone 3 is bad")
	check_true(three_height < 600.0, "three rows never fill the screen")

	card.layout_near(VIEWPORT, Vector2(5000, 5000))
	check_true(card.position.x + card.size.x <= VIEWPORT.x - InspectorCard.SCREEN_MARGIN + 0.01, "clamped on the right")
	check_true(card.position.y + card.size.y <= VIEWPORT.y - InspectorCard.SCREEN_MARGIN + 0.01, "clamped at the bottom")
	card.layout_near(VIEWPORT, Vector2(-5000, -5000))
	check_almost(card.position.x, InspectorCard.SCREEN_MARGIN, 0.01, "never off the left edge")
	check_almost(card.position.y, InspectorCard.SCREEN_MARGIN, 0.01, "never off the top edge")
	card.free()


# --- inspector: actions -----------------------------------------------------

func test_inspector_action_ids_round_trip() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var card := InspectorCard.new()
	root.add_child(card)
	var target := FakeInspectable.new()
	target.rows = [{"label": "Value", "value": "§ 12,000", "tone": 0}]
	target.actions = [
		{"id": &"upgrade", "label": "Upgrade", "schema": {"fields": []}},
		{"id": &"demolish", "label": "Demolish"},
	]
	_seen_actions.clear()
	_seen_targets.clear()
	EventBus.action_requested.connect(_record_action)

	check_true(card.show_target(target), "target shown")
	var ids: Array[StringName] = [&"upgrade", &"demolish"]
	check_eq(card.get_action_ids(), ids, "ids keep their declared order")
	var buttons := card.get_action_buttons()
	check_eq(buttons.size(), 2, "two buttons")
	check_eq(buttons[0].text, "Upgrade", "label from the target")
	check_eq(card.get_action_button(&"demolish"), buttons[1], "an id finds its button")
	check_false(card.get_action_schema(&"upgrade").is_empty(), "a schema is kept")
	check_true(card.get_action_schema(&"demolish").is_empty(), "a plain action has no schema")

	buttons[1].pressed.emit()
	var after_plain: Array[StringName] = [&"demolish"]
	check_eq(_seen_actions, after_plain, "a plain action reaches EventBus")
	check_true(_seen_targets[0] == target, "the target travels with the id")
	buttons[0].pressed.emit()
	var after_both: Array[StringName] = [&"demolish", &"upgrade"]
	check_eq(_seen_actions, after_both, "the second id is not renamed")
	check_eq(card.get_action_ids(), ids, "emitting never reorders the ids")

	EventBus.action_requested.disconnect(_record_action)
	card.free()


func test_building_card_offers_the_two_builder_defaults() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var card := InspectorCard.new()
	root.add_child(card)
	var target := FakeInspectable.new()
	target.kind = &"building"
	target.rows = [{"label": "Storeys", "value": "2", "tone": 0}]
	target.actions = [{"id": &"demolish", "label": "Demolish"}]
	card.show_target(target)
	var ids: Array[StringName] = [&"demolish", &"edit_shell", &"relocate"]
	check_eq(card.get_action_ids(), ids, "the two builder defaults follow the target's action")
	check_eq(card.get_action_button(&"edit_shell").text, "Edit Shell in Builder", "builder copy")
	check_eq(card.get_action_button(&"relocate").text, "Relocate", "relocate copy")
	check_eq(card.get_badge_text(), "BUILDING", "the kind badge still names the kind")

	# A real BuildingInstance already declares both; the card must not double them.
	target.actions = [
		{"id": &"edit_shell", "label": "Edit Shell in Builder"},
		{"id": &"relocate", "label": "Relocate"},
	]
	card.show_target(target)
	var declared: Array[StringName] = [&"edit_shell", &"relocate"]
	check_eq(card.get_action_ids(), declared, "no duplicate defaults")
	check_eq(card.get_action_buttons().size(), 2, "still two buttons")

	# A parcel keeps no builder defaults.
	target.kind = &"parcel"
	target.actions = []
	card.show_target(target)
	check_eq(card.get_action_buttons().size(), 0, "a parcel with no actions shows none")
	card.free()


func test_citizen_card_shows_the_follow_cam_placeholder() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var card := InspectorCard.new()
	root.add_child(card)
	var target := FakeInspectable.new()
	target.kind = &"citizen"
	target.title = "Ada Chen"
	target.rows = [{"label": "Home", "value": "12 Elm", "tone": 0}]
	target.actions = []
	check_true(card.show_target(target), "citizen shown")
	var ids: Array[StringName] = [&"follow_cam"]
	check_eq(card.get_action_ids(), ids, "the 0.3 follow-cam placeholder is the only action")
	var follow := card.get_action_button(&"follow_cam")
	check_true(follow != null, "the button exists")
	if follow == null:
		card.free()
		return
	check_true(follow.disabled, "it is disabled until 0.3")
	check_true(follow.toggle_mode, "it is a toggle, not a one-shot")
	check_true(follow.tooltip_text.contains("0.3"), "the tooltip says when")
	check_true(card.is_action_disabled(&"follow_cam"), "the card knows it is inert")
	_seen_actions.clear()
	EventBus.action_requested.connect(_record_action)
	follow.pressed.emit()
	check_eq(_seen_actions.size(), 0, "a disabled placeholder never reaches EventBus")
	EventBus.action_requested.disconnect(_record_action)
	card.free()


# --- inspector: fade and the HUD --------------------------------------------

func test_inspector_fades_over_120_ms() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var card := InspectorCard.new()
	root.add_child(card)
	card.visible = false
	var target := FakeInspectable.new()
	target.rows = [{"label": "Zone", "value": "Park", "tone": 0}]

	check_true(card.show_target(target), "target shown")
	check_true(card.visible, "the card is on screen at once")
	check_almost(card.get_fade_alpha(), 0.0, 0.001, "the fade starts transparent")
	check_almost(card.modulate.a, 0.0, 0.001, "modulate carries the fade")
	check_true(card.is_fading(), "the fade is running")
	card.advance_fade(0.06)
	check_almost(card.get_fade_alpha(), 0.5, 0.02, "half of 120 ms is half faded")
	card.advance_fade(0.07)
	check_almost(card.get_fade_alpha(), 1.0, 0.001, "the 120 ms fade lands exactly")
	check_false(card.is_fading(), "the fade ends")
	check_false(card.is_processing(), "a settled card does no per-frame work")

	card.hide_card()
	check_false(card.is_showing(), "a hidden card has no target")
	check_true(card.visible, "the node stays up for the fade-out")
	card.advance_fade(0.06)
	check_true(card.get_fade_alpha() > 0.01 and card.get_fade_alpha() < 0.99, "fading out")
	card.advance_fade(0.07)
	check_false(card.visible, "the node hides itself after 120 ms")
	check_almost(card.get_fade_alpha(), 0.0, 0.001, "alpha rests at zero")

	check_true(card.show_target(target), "the same target can come back")
	check_almost(card.get_fade_alpha(), 0.0, 0.001, "a hidden card fades in again")
	card.finish_fade()
	check_almost(card.get_fade_alpha(), 1.0, 0.001, "finish_fade lands at once")
	check_false(card.is_processing(), "and stops processing too")
	card.free()


func test_inspector_hides_when_cleared_before_the_fade_starts() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var card := InspectorCard.new()
	root.add_child(card)
	card.visible = false
	var target := FakeInspectable.new()
	target.rows = [{"label": "Zone", "value": "Park", "tone": 0}]
	check_true(card.show_target(target), "shown")
	check_almost(card.get_fade_alpha(), 0.0, 0.001, "the fade has not started")

	# A select-then-clear in one frame must not leave a transparent card with
	# MOUSE_FILTER_STOP swallowing HUD clicks until the next selection.
	card.hide_card()
	card.advance_fade(0.016)
	check_false(card.visible, "a card cleared at alpha 0 hides at once")
	check_false(card.is_fading(), "and nothing is left to animate")
	check_almost(card.get_fade_alpha(), 0.0, 0.001, "alpha stays at zero")
	card.free()


func test_hud_swaps_cards_and_hides_on_empty_selection() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var card := hud.get_inspector()
	check_true(card != null, "the HUD owns one inspector")
	if card == null:
		_free_hud()
		return
	var parcel := FakeInspectable.new()
	parcel.kind = &"parcel"
	parcel.title = "Park lot"
	parcel.rows = [{"label": "Zone", "value": "Park", "tone": 0}]

	SelectionService.set_selection(parcel)
	check_true(card.is_showing(), "a parcel shows the card")
	check_eq(card.get_title_text(), "Park lot", "the parcel title")
	check_eq(card.get_row_count(), 1, "the parcel row")
	check_true(card.position.x + card.size.x <= hud.size.x - InspectorCard.SCREEN_MARGIN + 0.01, "the card is on screen")

	var building := FakeInspectable.new()
	building.kind = &"building"
	building.title = "Corner shop"
	building.rows = [
		{"label": "Storeys", "value": "2", "tone": 0},
		{"label": "Roof", "value": "Gable", "tone": 0},
		{"label": "Shell cost", "value": "§ 12,000", "tone": 1},
	]
	building.actions = [{"id": &"edit_shell", "label": "Edit Shell in Builder"}]
	SelectionService.set_selection(building)
	check_eq(card.get_target(), building, "the card swaps to the building")
	check_eq(card.get_title_text(), "Corner shop", "the building title")
	check_eq(card.get_row_count(), 3, "the building rows replace the parcel row")
	check_eq(card.get_badge_text(), "BUILDING", "the badge follows the kind")
	check_true(card.get_action_button(&"relocate") != null, "the building keeps Relocate without a duplicate")

	SelectionService.clear_selection()
	check_false(card.is_showing(), "an empty selection hides the card")
	card.finish_fade()
	check_false(card.visible, "and the fade finishes off screen")
	_free_hud()


func test_data_tab_overlay_tiles_toggle_the_service() -> void:
	_clear_overlays()
	_register_fake(&"zoning", OverlayCatalog.GROUP_INFO, "Zoning", _make_texture())
	var tabs := FlyoutContent.data_tabs({"overlays": FlyoutContent.overlay_states()})
	check_eq(tabs.size(), 2, "Data has the overlay tab and the budget tab")
	check_eq(StringName(str(tabs[1].get("id", ""))), &"budget", "CR-042 puts the report on the second tab")
	var report_rows: Array = tabs[1].get("rows", []) as Array
	check_eq(report_rows.size(), 1, "one report row")
	if report_rows.size() == 1:
		check_eq(
			StringName(str((report_rows[0] as Dictionary).get("action", ""))),
			FlyoutContent.launch_action_id(&"economy_report"),
			"and it launches the economy report"
		)
	var zoning_row := _overlay_row(tabs, &"zoning")
	check_false(zoning_row.is_empty(), "the data tab offers zoning")
	check_eq(
		StringName(str(zoning_row.get("action", ""))),
		FlyoutContent.overlay_action_id(&"zoning"),
		"the tile names its action"
	)
	check_false(bool(zoning_row.get("active", true)), "and starts unpressed")

	OverlayService.set_overlay(&"zoning", true)
	var refreshed := FlyoutContent.data_tabs({"overlays": FlyoutContent.overlay_states()})
	check_true(bool(_overlay_row(refreshed, &"zoning").get("active", false)), "the tile follows the service")
	OverlayService.set_overlay(&"zoning", false)

	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	_register_fake(&"zoning", OverlayCatalog.GROUP_INFO, "Zoning", _make_texture())
	GameState.set_mode(GameState.Mode.DATA)
	hud.get_flyout().action_requested.emit(FlyoutContent.overlay_action_id(&"zoning"))
	check_true(OverlayService.is_active(&"zoning"), "a drawer tile switches the overlay on")
	hud.get_flyout().action_requested.emit(FlyoutContent.overlay_action_id(&"zoning"))
	check_false(OverlayService.is_active(&"zoning"), "a second press switches it off")
	_clear_overlays()
	_free_hud()


func test_hud_keeps_the_card_inside_the_hud_size() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var card := hud.get_inspector()
	check_true(card != null, "the HUD owns one inspector")
	if card == null:
		_free_hud()
		return
	var target := FakeInspectable.new()
	target.kind = &"building"
	target.rows = [
		{"label": "Storeys", "value": "4", "tone": 0},
		{"label": "Footprint", "value": "96 m²", "tone": 0},
		{"label": "Roof", "value": "Parapet", "tone": 0},
	]
	SelectionService.set_selection(target)
	check_true(card.is_showing(), "a selection shows the card")
	check_true(card.position.x >= InspectorCard.SCREEN_MARGIN, "inside the left edge")
	check_true(card.position.y >= InspectorCard.SCREEN_MARGIN, "inside the top edge")
	check_true(
		card.position.x + card.size.x <= hud.size.x - InspectorCard.SCREEN_MARGIN + 0.01,
		"inside the right edge"
	)
	check_true(card.size.y > 0.0, "the card has a real height")
	SelectionService.clear_selection()
	_free_hud()


func test_hud_shows_the_picker_only_in_data_mode() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var picker := hud.get_overlay_picker()
	check_true(picker != null, "the HUD owns one picker")
	if picker == null:
		_free_hud()
		return
	check_false(picker.visible, "community mode leaves the world clear")
	GameState.set_mode(GameState.Mode.DATA)
	check_true(picker.visible, "data mode shows the picker")
	hud.layout_for_size(VIEWPORT)
	var utility := hud.get_utility_bar()
	check_almost(picker.position.x + picker.size.x, VIEWPORT.x, 0.01, "docked to the right edge")
	check_almost(picker.position.y, utility.position.y + utility.size.y, 0.01, "hanging under the utility bar")
	check_true(picker.size.y > 0.0, "the picker has a real height")
	GameState.set_mode(GameState.Mode.BUILD)
	check_false(picker.visible, "build mode hides it again")
	_free_hud()


# --- overlays: picker, service, exclusivity ---------------------------------

func test_overlay_picker_marks_unregistered_overlays_as_no_data() -> void:
	_clear_overlays()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var picker := OverlayPicker.new()
	root.add_child(picker)
	check_eq(picker.get_chip_count(), OverlayCatalog.picker_ids().size(), "one chip per catalogue id")
	check_eq(picker.get_chip(&"noise").text, "Noise · no data yet", "an id with no provider says no data")
	check_true(picker.get_chip(&"noise").disabled, "and cannot be pressed")
	check_true(picker.get_chip(&"noise").tooltip_text.contains("coming in 0.2"), "the tooltip says when")
	check_true(picker.is_note_visible(), "the footnote explains the gap")
	check_true(picker.get_chip(&"zoning") != null, "zoning has a row even with no provider")
	check_eq(picker.get_chips().size(), picker.get_chip_count(), "every chip is reachable")
	picker.free()


func test_overlay_exclusivity_is_visible_in_the_picker() -> void:
	_clear_overlays()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var picker := OverlayPicker.new()
	root.add_child(picker)
	_register_fake(&"noise", OverlayCatalog.GROUP_INFO, "Noise")
	_register_fake(&"safety", OverlayCatalog.GROUP_INFO, "Safety")
	_register_fake(&"grids", OverlayCatalog.GROUP_GRIDS, "Grids")
	picker.refresh()
	var noise := picker.get_chip(&"noise")
	var safety := picker.get_chip(&"safety")
	var grids := picker.get_chip(&"grids")
	check_false(noise.disabled, "a registered provider enables its chip")
	check_eq(noise.text, "Noise", "the live label replaces the no-data text")

	noise.button_pressed = true
	check_true(OverlayService.is_active(&"noise"), "the chip switches the overlay on")
	check_true(noise.button_pressed, "and stays pressed")
	check_eq(noise.tooltip_text, "Hide Noise overlay", "the tooltip follows the state")

	safety.button_pressed = true
	check_true(OverlayService.is_active(&"safety"), "the peer switches on")
	check_false(OverlayService.is_active(&"noise"), "the service switched its group peer off")
	check_false(noise.button_pressed, "and the chip shows that")
	check_true(safety.button_pressed, "the new chip is pressed")

	grids.button_pressed = true
	check_true(OverlayService.is_active(&"safety"), "grids is another group")
	check_true(OverlayService.is_active(&"grids"), "both groups can be on together")

	safety.button_pressed = false
	check_false(OverlayService.is_active(&"safety"), "a second press switches it off")
	check_true(OverlayService.is_active(&"grids"), "the other group is untouched")

	_clear_overlays()
	picker.refresh()
	check_true(noise.disabled, "losing the provider returns the chip to no data")
	check_true(noise.text.ends_with("no data yet"), "and says so")
	picker.free()


func test_utility_bar_overlay_toggles_follow_the_service() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var bar := hud.get_utility_bar()
	check_eq(bar.get_overlay_buttons().size(), 6, "six top-right toggles")
	for id in OverlayCatalog.TOOLBAR_IDS:
		var button := bar.get_overlay_button(id)
		check_true(button != null, "%s has a toggle" % id)
		if button == null:
			continue
		check_true(button.disabled, "%s starts disabled" % id)
		check_true(button.tooltip_text.contains("coming in 0.2"), "%s says when it arrives" % id)

	_register_fake(&"noise", OverlayCatalog.GROUP_INFO, "Noise")
	_register_fake(&"safety", OverlayCatalog.GROUP_INFO, "Safety")
	_register_fake(&"grids", OverlayCatalog.GROUP_GRIDS, "Grids")
	bar.refresh_overlay_buttons()
	var noise := bar.get_overlay_button(&"noise")
	var safety := bar.get_overlay_button(&"safety")
	var grids := bar.get_overlay_button(&"grids")
	check_false(noise.disabled, "a provider lights its toggle")
	check_eq(noise.tooltip_text, "Show Noise overlay", "the tooltip is the action")

	noise.button_pressed = true
	check_true(OverlayService.is_active(&"noise"), "the toggle switches the overlay on")
	check_eq(noise.tooltip_text, "Hide Noise overlay", "and the tooltip flips")

	safety.button_pressed = true
	check_false(noise.button_pressed, "exclusivity unpresses the peer")
	check_false(OverlayService.is_active(&"noise"), "and the service is the same truth")
	check_true(OverlayService.is_active(&"safety"), "the pressed chip is active")
	# Bug B9: the peer was unpresssed with set_pressed_no_signal, so no toggled
	# signal fires; the tint has to come from button_pressed, not a cached colour.
	check_eq(noise.get_tint(), Tokens.INK_700, "a service-driven unpress restores the unpressed ink")
	check_eq(safety.get_tint(), Tokens.INK_900, "the pressed toggle paints the pressed ink")

	grids.button_pressed = true
	check_true(OverlayService.is_active(&"safety") and OverlayService.is_active(&"grids"), "two groups coexist")
	_clear_overlays()
	bar.refresh_overlay_buttons()
	check_true(noise.disabled, "an unregistered toggle goes back to disabled")
	check_false(OverlayService.is_active(&"safety"), "and active state is not kept after the provider goes")
	_free_hud()


func test_legend_chip_reflects_the_active_overlay() -> void:
	_clear_overlays()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var legend := OverlayLegendChip.new()
	root.add_child(legend)
	check_false(legend.visible, "no active overlay hides the legend")
	check_eq(legend.get_overlay_id(), &"", "and names nothing")

	var texture := _make_texture()
	_register_fake(&"zoning", OverlayCatalog.GROUP_INFO, "Zoning", texture)
	OverlayService.set_overlay(&"zoning", true)
	check_true(legend.visible, "an active overlay shows the chip")
	check_eq(legend.get_overlay_id(), &"zoning", "the chip names the active id")
	check_eq(legend.get_legend_text(), "Zoning", "and the provider's own label")
	check_eq(legend.get_swatch_texture(), texture, "the heatmap becomes the swatch")
	check_true(legend.is_showing_data(), "a heatmap is data")
	check_eq(legend.get_state_text(), "", "no no-data text when a heatmap exists")

	OverlayService.unregister_provider(&"zoning")
	check_false(legend.visible, "losing the provider hides the legend")

	_register_fake(&"noise", OverlayCatalog.GROUP_INFO, "Noise")
	OverlayService.set_overlay(&"noise", true)
	check_true(legend.visible, "a provider without a heatmap still shows")
	check_eq(legend.get_state_text(), "no data yet", "and says no data, not an error")
	check_false(legend.is_showing_data(), "no swatch for no data")
	check_eq(legend.get_swatch_texture(), null, "the swatch texture stays null")

	_clear_overlays()
	OverlayService.register_provider(
		&"traffic", FakeDrawingProvider.new(OverlayCatalog.GROUP_INFO, "Traffic")
	)
	OverlayService.set_overlay(&"traffic", true)
	check_true(legend.visible, "a provider that draws its own canvas shows a legend")
	check_eq(legend.get_state_text(), "", "a drawn overlay is data, not no data")
	check_true(legend.is_showing_data(), "contract §5c's draw_overlay counts as live")
	check_eq(legend.get_swatch_texture(), null, "but there is no heatmap swatch to show")

	_clear_overlays()
	check_false(legend.visible, "clearing every provider hides it again")
	legend.free()


func test_hud_mounts_one_legend_beside_the_minimap() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var module := hud.get_mini_map()
	check_true(module.get_legend_chip() != null, "the minimap module owns the legend")
	check_eq(hud.get_overlay_legend(), module.get_legend_chip(), "the HUD exposes the same chip")
	check_false(hud.get_overlay_legend().visible, "no overlay means no legend in the bar")
	_register_fake(&"noise", OverlayCatalog.GROUP_INFO, "Noise", _make_texture())
	OverlayService.set_overlay(&"noise", true)
	hud.layout_for_size(VIEWPORT)
	var legend := hud.get_overlay_legend()
	check_true(legend.visible, "an active overlay turns it on")
	check_true(legend.size.x > 0.0, "and it takes real width")
	check_true(
		legend.get_global_rect().end.x <= VIEWPORT.x + 0.01,
		"the bar never overflows the viewport at 1280"
	)
	_clear_overlays()
	_free_hud()


# --- minimap ----------------------------------------------------------------

func test_minimap_one_parcel_and_no_roads_draws_two_layers() -> void:
	var bounds := Rect2(-200.0, -200.0, 400.0, 400.0)
	var parcel := _make_parcel(&"lot_map", Rect2(0.0, 0.0, 10.0, 10.0))
	var snapshot := MiniMapSnapshot.build(bounds, [parcel], [], PackedVector2Array())
	check_eq(snapshot.get_parcel_count(), 1, "one parcel")
	check_eq(snapshot.get_road_count(), 0, "zero roads")
	var wanted_ids: Array[StringName] = [&"lot_map"]
	check_eq(snapshot.get_parcel_ids(), wanted_ids, "the parcel id is kept")

	var model := MiniMapRenderModel.build(snapshot, bounds, Vector2(76, 76), PackedVector2Array())
	var expected: Array[StringName] = [MiniMapRenderModel.LAYER_GRID, MiniMapRenderModel.LAYER_PARCELS]
	check_eq(model.layer_count(), 2, "exactly two layers")
	check_eq(model.layers, expected, "grid, then parcels")
	check_eq(model.road_line_count(), 0, "the road layer draws nothing")
	check_eq(model.parcels.size(), 1, "one mapped parcel")
	check_true(model.grid.size() > 0, "the grid always draws")
	check_false(model.has_layer(MiniMapRenderModel.LAYER_ROADS), "no empty road layer")


func test_minimap_layer_toggles_hide_a_layer() -> void:
	var bounds := Rect2(-200.0, -200.0, 400.0, 400.0)
	var parcel := _make_parcel(&"lot_layers", Rect2(-10.0, -10.0, 20.0, 20.0))
	var snapshot := MiniMapSnapshot.build(
		bounds, [parcel], [{"a": Vector2(-200, 0), "b": Vector2(200, 0)}], PackedVector2Array()
	)
	var roads_off := {MiniMapRenderModel.LAYER_ROADS: false}
	var two := MiniMapRenderModel.build(snapshot, bounds, Vector2(76, 76), PackedVector2Array(), roads_off)
	check_eq(two.layer_count(), 2, "grid + parcels, roads hidden")
	check_false(two.has_layer(MiniMapRenderModel.LAYER_ROADS), "the road layer is gone")
	check_eq(two.road_line_count(), 0, "and draws no line")

	var all_off := {
		MiniMapRenderModel.LAYER_PARCELS: false,
		MiniMapRenderModel.LAYER_ROADS: false,
	}
	var one := MiniMapRenderModel.build(snapshot, bounds, Vector2(76, 76), PackedVector2Array(), all_off)
	var grid_only: Array[StringName] = [MiniMapRenderModel.LAYER_GRID]
	check_eq(one.layers, grid_only, "the grid is the only layer left")
	check_true(one.hover_outline.is_empty(), "no parcel outline without the parcel layer")

	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var module := MiniMapModule.new()
	root.add_child(module)
	check_eq(module.get_layer_buttons().size(), 2, "two layer toggles")
	var parcsel := module.get_layer_button(MiniMapRenderModel.LAYER_PARCELS)
	var road := module.get_layer_button(MiniMapRenderModel.LAYER_ROADS)
	check_true(parcsel.button_pressed, "parcels start on")
	check_true(road.button_pressed, "roads start on")
	road.button_pressed = false
	check_false(module.get_view().is_layer_visible(MiniMapRenderModel.LAYER_ROADS), "the toggle hides roads")
	parcsel.button_pressed = false
	check_false(module.get_view().is_layer_visible(MiniMapRenderModel.LAYER_PARCELS), "and parcels")
	check_eq(module.get_view().get_drawn_layers(), grid_only, "the view now draws only the grid")
	parcsel.button_pressed = true
	road.button_pressed = true
	check_true(module.get_view().is_layer_visible(MiniMapRenderModel.LAYER_PARCELS), "toggling back restores parcels")
	check_true(module.get_view().is_layer_visible(MiniMapRenderModel.LAYER_ROADS), "and roads")
	module.free()


func test_minimap_hover_syncs_with_selection_service() -> void:
	SelectionService.clear_hover()
	SelectionService.clear_selection()
	WorldRefs.current = null
	var parcel := _make_parcel(&"lot_hover", Rect2(0.0, 0.0, 10.0, 10.0))
	var service := FakeParcelService.new()
	service.parcels = [parcel]
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.register(&"parcels", service)

	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		ServiceLocator.unregister(&"parcels", service)
		return
	var view := MiniMapView.new()
	root.add_child(view)
	view.size = Vector2(76, 76)
	view.refresh_world()
	var live_ids: Array[StringName] = [&"lot_hover"]
	check_eq(view.get_snapshot().get_parcel_ids(), live_ids, "the live service reaches the map")

	SelectionService.set_hover(parcel)
	check_eq(view.get_hovered_parcel_id(), &"lot_hover", "a 3D hover reaches the map")
	var model := view.build_render_model(Vector2(76, 76))
	check_eq(model.hover_outline.size(), 4, "the hovered lot draws its outline")
	check_true(model.has_layer(MiniMapRenderModel.LAYER_PARCELS), "the outline does not add a layer")

	SelectionService.set_selection(parcel)
	model = view.build_render_model(Vector2(76, 76))
	check_eq(model.selected_outline.size(), 4, "the selected lot draws its own outline")
	check_eq(view.get_selected_parcel_id(), &"lot_hover", "the selection id is shared")

	SelectionService.clear_hover()
	var inner := Rect2(Vector2.ZERO, Vector2(76, 76)).grow(-MiniMapView.INSET)
	var centre := MiniMapRenderModel.map_point(view.get_bounds(), inner, Vector2(5.0, 5.0))
	view.hover_at(centre)
	check_eq(SelectionService.get_hovered(), parcel, "hovering the map picks the parcel in the world")
	check_eq(view.get_hovered_parcel_id(), &"lot_hover", "and the map knows its own pick")

	view.hover_at(Vector2(8.0, 8.0))
	check_eq(SelectionService.get_hovered(), null, "open ground clears the hover")

	SelectionService.clear_hover()
	SelectionService.clear_selection()
	view.free()
	ServiceLocator.unregister(&"parcels", service)


func test_minimap_never_clears_a_hover_it_did_not_set() -> void:
	SelectionService.clear_hover()
	SelectionService.clear_selection()
	WorldRefs.current = null
	var parcel := _make_parcel(&"lot_owner", Rect2(0.0, 0.0, 10.0, 10.0))
	var service := FakeParcelService.new()
	service.parcels = [parcel]
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.register(&"parcels", service)

	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		ServiceLocator.unregister(&"parcels", service)
		return
	var view := MiniMapView.new()
	root.add_child(view)
	view.size = Vector2(76, 76)
	view.refresh_world()
	var inner := Rect2(Vector2.ZERO, Vector2(76, 76)).grow(-MiniMapView.INSET)
	var centre := MiniMapRenderModel.map_point(view.get_bounds(), inner, Vector2(5.0, 5.0))

	# The 3D pointer owns this lot already. Brushing the same lot on the minimap must
	# not take ownership, so leaving the minimap leaves the world hover alone (B5).
	SelectionService.set_hover(parcel)
	view.hover_at(centre)
	check_eq(SelectionService.get_hovered(), parcel, "the minimap agrees with the world hover")
	view.mouse_exited.emit()
	check_eq(SelectionService.get_hovered(), parcel, "leaving the map keeps a hover it never set")
	check_eq(view.get_hovered_parcel_id(), &"lot_owner", "and the outline stays in sync")

	# A hover the map did set is still cleared on exit.
	SelectionService.clear_hover()
	view.hover_at(centre)
	check_eq(SelectionService.get_hovered(), parcel, "the map picks the lot itself")
	view.mouse_exited.emit()
	check_eq(SelectionService.get_hovered(), null, "and clears only its own pick")
	check_eq(view.get_hovered_parcel_id(), &"", "the service is empty again")

	SelectionService.clear_hover()
	SelectionService.clear_selection()
	view.free()
	ServiceLocator.unregister(&"parcels", service)


func test_legend_poll_picks_up_a_heatmap_that_arrives_late() -> void:
	_clear_overlays()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var legend := OverlayLegendChip.new()
	root.add_child(legend)
	var provider := FakeProvider.new(OverlayCatalog.GROUP_INFO, "Noise")
	OverlayService.register_provider(&"noise", provider)
	OverlayService.set_overlay(&"noise", true)
	check_eq(legend.get_state_text(), "no data yet", "a provider with no heatmap says so")
	check_eq(legend.get_swatch_texture(), null, "and shows no swatch")

	# A Wave-3 field finishes computing after the overlay went on: no signal fires for
	# that, so the 2 Hz pulse is the only chance to pick it up (B10).
	provider.texture = _make_texture()
	check_eq(legend.get_state_text(), "no data yet", "nothing redraws before the pulse")
	legend.poll(OverlayCatalog.POLL_SECONDS)
	check_eq(legend.get_swatch_texture(), provider.texture, "the pulse picks the new heatmap up")
	check_eq(legend.get_state_text(), "", "and the no-data line goes")
	check_true(legend.is_showing_data(), "without toggling the overlay off and on")

	_clear_overlays()
	legend.free()


func test_data_tab_tile_renders_pressed_for_the_active_overlay() -> void:
	_reset_core()
	_register_fake(&"noise", OverlayCatalog.GROUP_INFO, "Noise", _make_texture())
	OverlayService.set_overlay(&"noise", true)
	var hud := _make_hud()
	if hud == null:
		_clear_overlays()
		return
	hud.get_flyout().open_with(&"data")
	var noise := _find_tile(hud.get_flyout(), &"noise")
	var safety := _find_tile(hud.get_flyout(), &"safety")
	check_true(noise != null, "the Noise Data tile renders")
	check_true(safety != null, "the Safety Data tile renders")
	if noise != null:
		check_true(noise.selected, "the active overlay's tile is pressed")
		check_eq(noise.get_background_color(), Tokens.INK_900, "and paints the ink fill")
	if safety != null:
		check_false(safety.selected, "a provider-less tile is not pressed")
		check_eq(safety.get_background_color(), Tokens.PEARL_100, "and keeps the pearl fill")
	_clear_overlays()
	_free_hud()


func test_provider_presence_poll_lights_the_surfaces_late() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var bar := hud.get_utility_bar()
	var noise := bar.get_overlay_button(&"noise")
	check_true(noise != null and noise.disabled, "no provider yet, the toggle is disabled")
	if noise == null:
		_clear_overlays()
		_free_hud()
		return
	_register_fake(&"noise", OverlayCatalog.GROUP_INFO, "Noise", _make_texture())
	check_true(noise.disabled, "a registration alone does not repaint the strip")
	bar.poll(OverlayCatalog.POLL_SECONDS)
	check_false(noise.disabled, "the 2 Hz pulse lights the toggle")
	check_eq(noise.tooltip_text, "Show Noise overlay", "with the live action")

	# The picker polls on the same beat, and only while it is on screen.
	GameState.set_mode(GameState.Mode.DATA)
	var picker := hud.get_overlay_picker()
	var safety := picker.get_chip(&"safety")
	check_true(picker.visible and safety != null, "the picker is on screen in Data mode")
	if safety == null:
		_clear_overlays()
		_free_hud()
		return
	check_true(safety.disabled, "Safety has no provider yet")
	_register_fake(&"safety", OverlayCatalog.GROUP_INFO, "Safety", _make_texture())
	check_true(safety.disabled, "the chip waits for the pulse")
	picker.poll(OverlayCatalog.POLL_SECONDS)
	check_false(safety.disabled, "the pulse enables the chip")
	check_eq(safety.text, "Safety", "and shows the provider's own label")

	_clear_overlays()
	_free_hud()


# --- citizen card (CR-037) --------------------------------------------------

## CR-037: lane S3 shipped `ui/CitizenCard.tscn`, but HUDRoot always built the generic
## InspectorCard, so the citizen surface never mounted. These four tests are the
## contract for the fix: a citizen mounts the dedicated card (built once and cached),
## a building keeps the generic card, both swap directions stay clean, and a missing
## scene is an honest fallback rather than a blank HUD.

func test_hud_mounts_the_citizen_card_for_a_citizen_selection() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	check_true(ResourceLoader.exists(CITIZEN_SCENE), "the citizen scene ships")
	check_true(hud.get_citizen_card() == null, "the card is not built until a citizen is selected")

	var citizen := FakeCitizen.new()
	SelectionService.set_selection(citizen)
	var card := hud.get_citizen_card()
	check_true(card != null, "a citizen selection mounts the dedicated card")
	if card == null:
		_free_hud()
		return
	check_true(card.visible, "the citizen card is on screen")
	check_eq(String(card.call("get_title_text")), "Ada Chen", "the card shows the inspectable title")
	check_eq(int(card.call("get_row_count")), 2, "the card renders the inspectable rows")
	check_eq(String(card.call("get_badge_text")), "CITIZEN", "the badge names the kind")
	check_false(hud.get_inspector().is_showing(), "the generic inspector steps aside")
	check_true(card.position.x >= 0.0 and card.position.y >= 0.0, "the card is laid out on screen")
	check_true(card.position.x + card.size.x <= hud.size.x + 0.01, "it stays inside the right edge")
	check_true(card.position.y + card.size.y <= hud.size.y + 0.01, "and the bottom edge")
	# A resize must re-lay the card: layout_for_size() re-runs the same clamp.
	hud.layout_for_size(Vector2(640, 480))
	check_true(card.position.x + card.size.x <= 640.0 + 0.01, "a smaller viewport keeps the right edge")
	check_true(card.position.y + card.size.y <= 480.0 + 0.01, "and the bottom edge")
	hud.layout_for_size(VIEWPORT)

	SelectionService.clear_selection()
	check_false(card.visible, "clearing the selection hides the citizen card")
	_free_hud()


func test_a_building_selection_keeps_the_generic_inspector() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var building := FakeInspectable.new()
	building.kind = &"building"
	building.title = "Corner shop"
	building.rows = [{"label": "Storeys", "value": "2", "tone": 0}]
	SelectionService.set_selection(building)
	check_true(hud.get_inspector().is_showing(), "a building shows the generic card")
	check_eq(hud.get_inspector().get_title_text(), "Corner shop", "with the building title")
	check_true(hud.get_citizen_card() == null, "and the citizen card is never built")
	_free_hud()


func test_switching_between_a_citizen_and_a_building_swaps_cards_both_ways() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var inspector := hud.get_inspector()
	var citizen := FakeCitizen.new()
	var building := FakeInspectable.new()
	building.kind = &"building"
	building.title = "Corner shop"

	SelectionService.set_selection(citizen)
	var card := hud.get_citizen_card()
	check_true(card != null and card.visible, "citizen first: the citizen card shows")
	check_false(inspector.is_showing(), "citizen first: the inspector is down")
	check_false(inspector.visible, "and it is off screen at once, not fading over the citizen")

	SelectionService.set_selection(building)
	check_true(inspector.is_showing(), "then the building: the generic card shows")
	check_eq(inspector.get_title_text(), "Corner shop", "with the building title")
	check_true(card != null and not card.visible, "and the citizen card goes away")

	SelectionService.set_selection(citizen)
	check_true(card != null and card.visible, "back to the citizen: the card returns")
	check_true(hud.get_citizen_card() == card, "the same instance is cached, not rebuilt")
	check_false(inspector.is_showing(), "and the inspector is down again")

	SelectionService.clear_selection()
	check_true(card != null and not card.visible, "a cleared selection hides the citizen card")
	check_false(inspector.is_showing(), "and shows no other card")
	_free_hud()


func test_a_missing_citizen_scene_falls_back_to_the_generic_card() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	hud.citizen_card_path = "res://ui/__no_such__/CitizenCard.tscn"
	var citizen := FakeCitizen.new()
	SelectionService.set_selection(citizen)
	check_true(hud.get_citizen_card() == null, "no card is mounted without a scene")
	var inspector := hud.get_inspector()
	check_true(inspector.is_showing(), "the generic card renders the citizen instead")
	check_eq(inspector.get_title_text(), "Ada Chen", "with the citizen's own title")
	check_eq(inspector.get_row_count(), 2, "and its rows")
	check_eq(inspector.get_badge_text(), "CITIZEN", "the kind badge still says citizen")

	# The scene back: the same guard, now satisfied. This is what proves the fallback
	# is the exists() check and not a deleted citizen branch.
	hud.citizen_card_path = CITIZEN_SCENE
	var second := FakeCitizen.new()
	second.title = "Bea Ortiz"
	SelectionService.set_selection(second)
	var mounted := hud.get_citizen_card()
	check_true(mounted != null, "the scene back: the citizen card mounts")
	if mounted != null:
		check_true(mounted.visible, "and it is on screen")
		check_eq(String(mounted.call("get_title_text")), "Bea Ortiz", "with the new citizen's title")
	check_false(inspector.is_showing(), "the generic card hands back over")
	_free_hud()


# --- helpers ----------------------------------------------------------------

func _find_tile(root: Node, tile_id: StringName) -> ToolTile:
	for child in root.get_children():
		var tile := child as ToolTile
		if tile != null and tile.id == tile_id:
			return tile
		var nested := _find_tile(child, tile_id)
		if nested != null:
			return nested
	return null


func _overlay_row(tabs: Array, id: StringName) -> Dictionary:
	if tabs.is_empty():
		return {}
	for row in tabs[0].get("rows", []):
		if row is Dictionary and StringName(str(row.get("id", ""))) == id:
			return row
	return {}


func _record_action(action_id: StringName, target: Object) -> void:
	_seen_actions.append(action_id)
	_seen_targets.append(target)


func _make_parcel(parcel_id: StringName, rect: Rect2) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = parcel_id
	parcel.zone = ZoneParcel.Zone.PARK
	parcel.assign_polygon(PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	]))
	return parcel


func _make_texture() -> Texture2D:
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.2, 0.6, 0.9, 1.0))
	return ImageTexture.create_from_image(image)


func _register_fake(
	id: StringName, group: StringName, label: String, heatmap: Texture2D = null
) -> void:
	OverlayService.register_provider(id, FakeProvider.new(group, label, heatmap))


func _clear_overlays() -> void:
	for id in OverlayCatalog.picker_ids():
		OverlayService.unregister_provider(id)


func _reset_core() -> void:
	_free_hud()
	CommandStack.clear()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameClock.reset(1)
	GridManager.reset()
	EconomyManager.reset()
	SelectionService.clear_hover()
	SelectionService.clear_selection()
	_clear_overlays()
	# A test fake in another file; a leftover registration would rename a citizen card.
	ServiceLocator.unregister(&"sentiment")


func _make_hud() -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		return null
	var packed := load(HUD_SCENE) as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return null
	var hud := packed.instantiate() as HUDRoot
	check_true(hud != null, "HUDRoot.tscn has the HUDRoot script")
	if hud == null:
		return null
	root.add_child(hud)
	hud.layout_for_size(VIEWPORT)
	_hud = hud
	return hud


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.free()
	_hud = null
