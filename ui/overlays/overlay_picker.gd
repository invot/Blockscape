class_name OverlayPicker
extends GlassPanel
## The overlay picker (P2.3 item 2), opened from the view panel's overlay dropdown and
## docked under it (HUD v2 §8.2). A compact docked panel with one chip per overlay
## that has a registered provider, grouped the way `OverlayService` groups them:
## "info" overlays are exclusive with each other, the "grids" overlay is independent.
##
## UX2.5: an overlay whose provider is not registered is absent, not a disabled
## placeholder chip (PLAN §2, F13). A group with no live chip is hidden too.
##
## The picker is a pure consumer. Every click goes to `OverlayService.set_overlay()`;
## the pressed states are re-read from the service, so exclusivity is visible because
## the service made it true, not because this file guessed.
##
## Provider registration has no signal in OverlayService (CR-019), so a 2 Hz signature
## poll adds or removes a chip the moment a lane registers its provider. `refresh()`
## is public for the HUD and the tests; no test waits on wall-clock time.

const PANEL_WIDTH := 320.0
const PAD_H := 10
const PAD_V := 8
const CHIP_SEPARATION := 4
const EMPTY_NOTE := "No overlays yet."

var _chips: Dictionary = {}  ## StringName -> Button
var _group_flows: Dictionary = {}  ## StringName -> HFlowContainer
var _group_labels: Dictionary = {}  ## StringName -> Label
var _hint: Label = null
var _note: Label = null
var _built := false
var _poll_accumulator := 0.0
var _signature := ""


func _ready() -> void:
	super._ready()
	# Docked against the left edge under the view panel: round toward the world.
	set_corner_radii(0, 0, Tokens.DOCK_RADIUS, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.x = PANEL_WIDTH
	_build()
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	refresh()
	set_process(true)


func _exit_tree() -> void:
	if EventBus.overlay_toggled.is_connected(_on_overlay_toggled):
		EventBus.overlay_toggled.disconnect(_on_overlay_toggled)


func _process(delta: float) -> void:
	poll(delta)


## The 2 Hz provider-presence beat (CR-019). Only a visible picker polls, so a
## closed Data panel costs nothing; public for the tests, like refresh().
func poll(delta: float) -> void:
	if not visible:
		return
	_poll_accumulator += delta
	if _poll_accumulator < OverlayCatalog.POLL_SECONDS:
		return
	_poll_accumulator = 0.0
	if OverlayCatalog.provider_signature(OverlayCatalog.picker_ids()) != _signature:
		refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and visible and _built:
		refresh()


# --- public surface ---------------------------------------------------------

## Re-read the available overlays and every chip from OverlayService. Idempotent;
## safe to call per click.
func refresh() -> void:
	if not _built:
		return
	var signature := OverlayCatalog.provider_signature(OverlayCatalog.picker_ids())
	if signature != _signature:
		_rebuild_chips()
	var info_count := 0
	for id in _chips:
		var button := _chips[id] as Button
		if button == null:
			continue
		var state := OverlayCatalog.state(id)
		var active := bool(state.get("active", false))
		var overlay_label := String(state.get("label", String(id)))
		var group := StringName(state.get("group", OverlayCatalog.GROUP_INFO))
		if group == OverlayCatalog.GROUP_INFO:
			info_count += 1
		button.set_pressed_no_signal(active)
		button.text = overlay_label
		button.tooltip_text = _chip_tooltip(overlay_label, active)
		button.add_theme_color_override("font_color", Tokens.TEXT_900)
	if _hint != null:
		_hint.visible = info_count > 1
	if _note != null:
		_note.visible = _chips.is_empty()
		_note.text = EMPTY_NOTE
	_signature = signature


func get_chip(id: StringName) -> Button:
	return _chips.get(id) as Button


func get_chips() -> Array[Button]:
	var out: Array[Button] = []
	for id in _chips:
		var button := _chips[id] as Button
		if button != null:
			out.append(button)
	return out


func get_chip_count() -> int:
	return _chips.size()


func is_note_visible() -> bool:
	return _note != null and _note.visible


func get_note_text() -> String:
	return _note.text if _note != null else ""


# --- rendering --------------------------------------------------------------

func _build() -> void:
	if _built:
		return
	_built = true

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", PAD_H)
	margin.add_theme_constant_override("margin_right", PAD_H)
	margin.add_theme_constant_override("margin_top", PAD_V)
	margin.add_theme_constant_override("margin_bottom", PAD_V)
	add_child(margin)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 4)
	margin.add_child(column)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	column.add_child(head)

	var title := Label.new()
	title.text = "OVERLAYS"
	title.theme_type_variation = &"TrackedLabel"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	title.add_theme_color_override("font_color", Tokens.TEXT_500)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)

	_hint = Label.new()
	_hint.text = "info: one at a time"
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_hint.add_theme_color_override("font_color", Tokens.TEXT_400)
	_hint.visible = false
	head.add_child(_hint)

	_add_group(column, "Info", OverlayCatalog.GROUP_INFO)
	_add_group(column, "Grids", OverlayCatalog.GROUP_GRIDS)

	# A single clipped line, never an autowrap label: an autowrapping Label reports a
	# minimum width of 1 px and a huge minimum height, which would make the docked
	# panel as tall as the screen before its first layout.
	_note = Label.new()
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_note.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_note.add_theme_color_override("font_color", Tokens.TEXT_400)
	_note.custom_minimum_size.x = PANEL_WIDTH - PAD_H * 2
	_note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_note.clip_text = true
	column.add_child(_note)


func _add_group(parent: VBoxContainer, caption: String, group: StringName) -> void:
	var flow := HFlowContainer.new()
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flow.add_theme_constant_override("h_separation", CHIP_SEPARATION)
	flow.add_theme_constant_override("v_separation", CHIP_SEPARATION)
	flow.visible = false
	parent.add_child(flow)

	# The group caption leads its own chip line instead of taking a line above it.
	var label := Label.new()
	label.text = caption.to_upper()
	label.theme_type_variation = &"TrackedLabel"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(38, 24)
	label.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	label.add_theme_color_override("font_color", Tokens.TEXT_400)
	flow.add_child(label)
	_group_flows[group] = flow
	_group_labels[group] = label


## Rebuild the chip buttons from the overlays that have a provider right now. Every
## absent overlay is simply not a control; an empty group hides its caption line.
func _rebuild_chips() -> void:
	for id in _chips.keys():
		var old := _chips[id] as Button
		if old != null and is_instance_valid(old):
			var parent := old.get_parent()
			if parent != null:
				parent.remove_child(old)
			old.queue_free()
	_chips.clear()

	for group in _group_flows:
		var flow := _group_flows[group] as HFlowContainer
		if flow != null:
			for id in OverlayCatalog.ids_with_provider(OverlayCatalog.picker_ids()):
				var spec := OverlayCatalog.spec(id)
				if StringName(spec.get("group", OverlayCatalog.GROUP_INFO)) != group:
					continue
				var button := _make_chip(id)
				flow.add_child(button)
				_chips[id] = button

	for group in _group_flows:
		var flow := _group_flows[group] as HFlowContainer
		var has_chips := false
		if flow != null:
			has_chips = _chips.size() > 0 and _group_has_chip(flow)
			flow.visible = has_chips


func _group_has_chip(flow: HFlowContainer) -> bool:
	for child in flow.get_children():
		if child is Button:
			return true
	return false


func _make_chip(id: StringName) -> Button:
	var button := Button.new()
	button.name = "OverlayChip_%s" % String(id)
	button.theme_type_variation = &"PillButton"
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	button.toggled.connect(_on_chip_toggled.bind(id))
	return button


func _chip_tooltip(overlay_label: String, active: bool) -> String:
	if active:
		return "Hide %s overlay" % overlay_label
	return "Show %s overlay" % overlay_label


# --- intents ----------------------------------------------------------------

func _on_chip_toggled(pressed: bool, id: StringName) -> void:
	OverlayService.set_overlay(id, pressed)
	# Every accepted change emits overlay_toggled, which refreshes every chip (and a
	# group peer). Only a refusal needs this direct re-read.
	if OverlayService.is_active(id) != pressed:
		refresh()


func _on_overlay_toggled(_overlay_id: StringName, _enabled: bool) -> void:
	refresh()
