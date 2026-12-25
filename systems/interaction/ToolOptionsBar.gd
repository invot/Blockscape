class_name ToolOptionsBar
extends Control
## The generic tool options bar (skills/11 §7, ADR-014). It renders whatever
## ToolService.get_option_specs() returns — toggle, slider, select, stepper, button —
## and pushes changes back through ToolService.set_option(). It knows no tool id and
## no tool type: adding a tool requires zero edits here.
##
## The cost rows come from the active tool's get_cost_preview(), the same function the
## command charges from, so the total the player reads is the number the command will
## take. `affordable == false` tints the total with the HUD's bad red.
##
## A tool with `get_chip_options()` shows those SELECT options as buttons, one click each,
## and its bar is open from the start (BM11.7).
##
## The scene lives in ui/ (lane I owns that file); the script stays in systems/ so no
## lane-bound script lands in the HUD lane's folder.
##
## The bar docks in the free band above the flyout drawer while the drawer is up, and
## above the bottom bar while it is closed. Both obstacles are read as global rects
## from the HUD by node name (P5.5): the drawer is full width and 250 px tall, so the
## old fixed "bottom bar + 12 px" slot sat inside it and hid the District/Zones tab
## row at every UI scale.

const BOTTOM_OFFSET := 112.0 ## fallback floor when the HUD has no BottomBar
const EDGE := 24.0
const DOCK_GAP := 10.0
const FLYOUT_NAME := &"FlyoutDrawer"
const BOTTOM_BAR_NAME := &"BottomBar"
const MIN_WIDTH := 280.0
const ROW_GAP := 14.0
## The bottom bar's minimap rises above the bar's top edge; the bar docks above it.
const MINI_MAP_NAME := "MiniMapView"
## Propagate-tool previews follow the pointer; no signal fires per motion, and one
## would rebuild the bar every frame. A 10 Hz poll of the preview text is the middle
## ground: the rows update when the lot, the count, the price or the validity changes.
const PREVIEW_POLL_SEC := 0.1
## HUD v2 (HV1.4): a host exposing this method gives the rect the bar docks above.
const ANCHOR_METHOD := &"get_tool_bar_anchor"
const BAD := Color("d1495b")
const GOOD := Color("2f9e63")
const TARGET := 44
const CHIP_GAP := 4.0
var _summary: Button
var _summary_home := Rect2() ## its slot, before a refusal makes it taller
var _expanded := false
var _summary_slot := Rect2()

var _panel: PanelContainer = null
var _title: Label = null
var _row: HFlowContainer = null
## The option rows live directly in the flow, between the title and the costs, so
## a narrow screen wraps them one by one.
var _option_rows: Array[Control] = []
var _cost_box: HBoxContainer = null
var _reason_host: VBoxContainer = null
var _built_signature := ""
var _controls: Dictionary = {} ## StringName -> Control (the editable one)
var _updating := false
var _total_cents := 0
var _total_red := false
var _total_label: Label = null
var _reason_label: Label = null
var _poll_accum := 0.0
var _preview_signature := ""
var _flyout: Control = null
var _bottom_bar: Control = null
var _last_anchor := Rect2()


func _ready() -> void:
	name = "ToolOptionsBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_layout()
	_connect_bus()
	_bind_host()
	refresh()
	_place.call_deferred()


func _exit_tree() -> void:
	var host := get_parent_control()
	if host != null and host.resized.is_connected(_place):
		host.resized.disconnect(_place)
	if _flyout != null and is_instance_valid(_flyout):
		if _flyout.visibility_changed.is_connected(_place):
			_flyout.visibility_changed.disconnect(_place)
	_flyout = null
	_bottom_bar = null
	_disconnect_bus()


# --- public surface ---------------------------------------------------------

## Rebuild and re-read everything. Called on every tool/option/funds change.
func refresh() -> void:
	var tool := ToolService.get_active_tool()
	if tool == null or not is_instance_valid(tool):
		_built_signature = ""
		_preview_signature = ""
		_controls.clear()
		visible = false
		_place.call_deferred()
		return
	visible = true
	if _title != null:
		_title.text = tool.display_name
	var specs := _with_road_plan_specs(ToolService.get_option_specs())
	var signature := _signature(specs)
	if signature != _built_signature:
		_build_rows(specs)
		_built_signature = signature
	_apply_values(specs)
	_update_cost(tool)
	_refresh_summary()
	_place.call_deferred()


func get_option_control(id: StringName) -> Control:
	return _controls.get(id) as Control


func get_total_cents() -> int:
	return _total_cents


func get_total_text() -> String:
	return _total_label.text if _total_label != null else ""


func is_total_red() -> bool:
	return _total_red


## The tool's own reason when the hovered spot is invalid ("That is on the road.").
func get_reason_text() -> String:
	return _reason_label.text if _reason_label != null else ""


func get_title_text() -> String:
	return _title.text if _title != null else ""


## The docked panel in global coordinates (tests: the overlap audit).
func get_bar_rect() -> Rect2:
	return _panel.get_global_rect() if _panel != null else Rect2()


# --- layout -----------------------------------------------------------------

## Follow the host's size and the drawer's visibility. Opening the drawer raises the
## bar; closing it drops the bar back over the bottom-bar slot.
func _bind_host() -> void:
	var host := get_parent_control()
	if host == null:
		return
	if not host.resized.is_connected(_place):
		host.resized.connect(_place)
	_flyout = _hud_panel(host, FLYOUT_NAME)
	if _flyout != null and not _flyout.visibility_changed.is_connected(_place):
		_flyout.visibility_changed.connect(_place)
	_bottom_bar = _hud_panel(host, BOTTOM_BAR_NAME)


func _build_layout() -> void:
	_summary = Button.new()
	_summary.name = "ToolSettings"
	_summary.custom_minimum_size = Vector2(156, TARGET)
	_summary.clip_text = true
	_summary.add_theme_font_size_override("font_size", 12)
	_summary.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_summary.pressed.connect(_toggle_options)
	add_child(_summary)
	_trim_summary()
	_panel = PanelContainer.new()
	_panel.name = "Panel"
	_panel.theme_type_variation = &"CardPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.custom_minimum_size = Vector2(MIN_WIDTH, 0.0)
	add_child(_panel)

	var margin := MarginContainer.new()
	# CardPanel already pads the content; the margin only evens out the edges.
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 2)
	margin.add_theme_constant_override("margin_top", 0)
	margin.add_theme_constant_override("margin_bottom", 0)
	_panel.add_child(margin)

	# One line (user decision 2026-12-10): title, each option as "label control",
	# then the costs and the total. It wraps only when the screen is too narrow.
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	margin.add_child(column)

	_row = HFlowContainer.new()
	_row.add_theme_constant_override("h_separation", ROW_GAP)
	_row.add_theme_constant_override("v_separation", 4)
	column.add_child(_row)

	_title = Label.new()
	_title.theme_type_variation = &"TrackedLabel"
	_title.add_theme_font_size_override("font_size", 12)
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row.add_child(_title)

	_cost_box = HBoxContainer.new()
	_cost_box.add_theme_constant_override("separation", 10)
	_cost_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row.add_child(_cost_box)

	_reason_host = VBoxContainer.new()
	column.add_child(_reason_host)
	_panel.minimum_size_changed.connect(_place, CONNECT_DEFERRED)


func _toggle_options() -> void:
	_expanded = not _expanded
	_refresh_summary()
	_place.call_deferred()


func _refresh_summary() -> void:
	var tool := ToolService.get_active_tool()
	if tool == null:
		return
	var preview := tool.get_cost_preview()
	var detail := get_reason_text()
	var items: Array = preview.get("items", [])
	if detail.is_empty() and not items.is_empty():
		detail = str(items[0].get("label", ""))
	if detail.is_empty():
		detail = tool.display_name
	var price := "   " + get_total_text() if _total_cents != 0 else ""
	var title := "Hide options" if _expanded else "Options"
	if _controls.is_empty():
		title = "Hide details" if _expanded else "Details"
	# The drawer's hint is about its own tiles, not about a tool from the strip.
	if _flyout != null and _flyout.visible and _flyout.has_method("get_tool_summary_slot") and _chip_ids(tool).is_empty():
		var hint := _flyout.call("get_tool_summary_slot") as Label
		if hint != null and not hint.text.is_empty() and _total_cents == 0 and get_reason_text().is_empty():
			detail = hint.text.get_slice("\n", 0)
	_summary.text = title + price + "\n" + detail
	_summary.tooltip_text = tool.display_name + " · " + detail + price
	_summary.add_theme_color_override("font_color", Color("a02836") if _total_red and not get_reason_text().is_empty() else Color("102b48"))
	_fit_summary()
	_panel.visible = _expanded


## Little air above and below, so that a detail that wraps stays in the slot.
func _trim_summary() -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		_summary.remove_theme_stylebox_override(state)
		var box := _summary.get_theme_stylebox(state).duplicate() as StyleBox
		box.content_margin_top = 1.0
		box.content_margin_bottom = 1.0
		box.content_margin_left = 6.0
		box.content_margin_right = 6.0
		_summary.add_theme_stylebox_override(state, box)


## Nothing on the button is cut short: a long line wraps, and the button grows upwards
## from its slot until all of it fits.
func _fit_summary() -> void:
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not _summary_home.has_area():
		return
	var box := _summary.get_theme_stylebox("normal").get_minimum_size()
	var tall := _summary.get_theme_font("font").get_multiline_string_size(_summary.text, HORIZONTAL_ALIGNMENT_CENTER,
		maxf(_summary_home.size.x - box.x, 40.0), _summary.get_theme_font_size("font_size"), -1,
		TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND).y
	_summary.size = Vector2(_summary_home.size.x, maxf(_summary_home.size.y, ceilf(tall + box.y)))
	_summary.global_position = _summary_home.position - Vector2(0.0, _summary.size.y - _summary_home.size.y)


func _place() -> void:
	if not is_inside_tree() or _panel == null:
		return
	var host := get_parent_control()
	var area := host.get_global_rect() if host != null else Rect2(Vector2.ZERO, get_viewport_rect().size)
	if area.size.x <= 0.0 or area.size.y <= 0.0:
		return
	# The root is a bare Control, so its own combined minimum size ignores its child
	# panel (a Control is not a container). Ask the PanelContainer instead, or the bar
	# is placed at zero height and its content draws off the bottom of the screen.
	# The flow row's minimum is its widest item, not the line it wants: ask for the
	# one-line width, cap it at the screen, then let the flow wrap inside that.
	var wanted := _panel.get_combined_minimum_size()
	if host != null and host.has_method(ANCHOR_METHOD):
		_place_on_anchor(host, wanted)
		return
	var width := minf(maxf(_natural_width(), MIN_WIDTH), maxf(area.size.x - EDGE * 2.0, MIN_WIDTH))
	# A wrap changes the flow's height a sort later; minimum_size_changed places
	# the bar again then (_build_layout).
	_fit_chips(width)
	var height := wanted.y
	_panel.size = Vector2(width, height)
	_panel.global_position = Vector2(area.position.x + EDGE, _dock_top(area, height))


## HUD v2: dock above the HUD's anchor (the catalog area while the drawer is open, the
## bottom panel's top edge while it is closed), spanning its width. The anchor is in the
## host's local space; the panel is placed in global space.
func _place_on_anchor(host: Control, wanted: Vector2) -> void:
	var anchor: Variant = host.call(ANCHOR_METHOD)
	if not (anchor is Rect2):
		return
	var rect: Rect2 = anchor
	_last_anchor = rect
	var origin := host.get_global_rect().position + rect.position
	var width := maxf(rect.size.x - DOCK_GAP * 2.0, MIN_WIDTH)
	_summary.size = Vector2(minf(width, 360.0), TARGET)
	_summary.global_position = Vector2(origin.x + (rect.size.x - _summary.size.x) * 0.5, origin.y + 6)
	if _flyout != null and _flyout.is_visible_in_tree() and _flyout.has_method("get_tool_summary_slot"):
		var slot: Control = _flyout.call("get_tool_summary_slot")
		if slot != null and slot.is_visible_in_tree():
			_summary.size = slot.size
			_summary.global_position = slot.global_position
		else:
			_summary.global_position.y = origin.y - DOCK_GAP - TARGET
			origin.y -= TARGET + 4
	_summary_home = Rect2(_summary.global_position, _summary.size)
	_fit_summary()
	_fit_chips(width)
	wanted.y = _panel.get_combined_minimum_size().y
	_panel.size = Vector2(width, wanted.y)
	_panel.global_position = Vector2(origin.x + DOCK_GAP, maxf(origin.y - DOCK_GAP - wanted.y, 0.0))


## The anchor moves without a signal (drawer open/close, relayout): a cheap per-frame
## compare re-docks the bar only when it changed, and only while the bar is shown.
func _follow_anchor() -> void:
	if not visible:
		return
	var host := get_parent_control()
	if host == null or not host.has_method(ANCHOR_METHOD):
		return
	var anchor: Variant = host.call(ANCHOR_METHOD)
	if _flyout != null and _flyout.has_method("get_tool_summary_slot"):
		var hint := _flyout.call("get_tool_summary_slot") as Control
		var slot := hint.get_global_rect() if hint != null and hint.is_visible_in_tree() else Rect2()
		if slot != _summary_slot:
			_summary_slot = slot
			_refresh_summary()
			_place()
			return
	if anchor is Rect2 and anchor != _last_anchor:
		_place()


## The panel's width with everything on one line.
func _natural_width() -> float:
	var total := 0.0
	var count := 0
	for child in _row.get_children():
		var control := child as Control
		if control == null or not control.visible:
			continue
		total += control.get_combined_minimum_size().x
		count += 1
	total += ROW_GAP * maxf(float(count - 1), 0.0)
	var chrome := _panel.get_combined_minimum_size().x - _row.get_combined_minimum_size().x
	return ceilf(total + chrome)


## The bar's top edge. While the drawer is visible its full-width rect is the ceiling,
## so the bar sits above the tab row instead of on it; when it is closed the bottom bar
## is the floor. Reading the real rects keeps the dock correct when lane H changes the
## drawer's height or the HUD relayouts at another UI scale.
func _dock_top(area: Rect2, height: float) -> float:
	var limit := area.end.y - BOTTOM_OFFSET
	if _bottom_bar != null and is_instance_valid(_bottom_bar) and _bottom_bar.is_visible_in_tree():
		limit = _bottom_bar.get_global_rect().position.y - DOCK_GAP
		var map := _bottom_bar.find_child(MINI_MAP_NAME, true, false) as Control
		if map != null and map.is_visible_in_tree():
			limit = minf(limit, map.get_global_rect().position.y - DOCK_GAP)
	if _flyout != null and is_instance_valid(_flyout) and _flyout.is_visible_in_tree():
		var flyout_rect := _flyout.get_global_rect()
		if flyout_rect.size.y > 0.0:
			limit = minf(limit, flyout_rect.position.y - DOCK_GAP)
	return maxf(limit - height, area.position.y)


## A HUD panel by name. No ui/ script is imported: lane H's scene is addressed by the
## node names it ships (direct children of HUDRoot), so the dependency stays a
## rectangle, not an API.
func _hud_panel(host: Control, node_name: StringName) -> Control:
	if host == null:
		return null
	return host.get_node_or_null(NodePath(String(node_name))) as Control


# --- rows -------------------------------------------------------------------

func _build_rows(specs: Array[ToolOption]) -> void:
	for child in _option_rows:
		if is_instance_valid(child):
			_row.remove_child(child)
			child.queue_free()
	_option_rows.clear()
	_controls.clear()
	var chips := _chip_ids(ToolService.get_active_tool())
	for spec in _in_chip_order(specs, chips):
		if spec == null:
			continue
		if chips.has(spec.id):
			var group := _build_chips(spec)
			_row.add_child(group)
			_row.move_child(group, _cost_box.get_index())
			_option_rows.append(group)
			_controls[spec.id] = group
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var label := Label.new()
		label.text = spec.label
		label.add_theme_font_size_override("font_size", 11)
		label.add_theme_color_override("font_color", Color("5b7290"))
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		# A button already says its label.
		label.visible = spec.kind != ToolOption.Kind.BUTTON
		row.add_child(label)
		var control := _build_control(spec)
		if control == null:
			row.queue_free()
			continue
		control.custom_minimum_size = control.custom_minimum_size.max(Vector2.ONE * TARGET)
		control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(control)
		row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_row.add_child(row)
		_row.move_child(row, _cost_box.get_index())
		_option_rows.append(row)
		_controls[spec.id] = control


func _chip_ids(tool: ToolBase) -> Array[StringName]:
	var out: Array[StringName] = []
	if tool != null and is_instance_valid(tool) and tool.has_method(&"get_chip_options"):
		out.assign(tool.call(&"get_chip_options"))
	return out


## The chip options first, in the order the tool names them.
static func _in_chip_order(specs: Array[ToolOption], chips: Array[StringName]) -> Array[ToolOption]:
	var out: Array[ToolOption] = []
	for id in chips:
		out.append_array(specs.filter(func(spec: ToolOption) -> bool: return spec != null and spec.id == id))
	out.append_array(specs.filter(func(spec: ToolOption) -> bool: return not out.has(spec)))
	return out


## On one line where the bar has room for it, else on several.
func _fit_chips(width: float) -> void:
	for box: Control in _option_rows:
		if box is HFlowContainer:
			var line := 0.0
			for chip in box.get_children():
				line += (chip as Control).get_combined_minimum_size().x + CHIP_GAP
			box.custom_minimum_size.x = minf(line, width - _panel_chrome())


func _panel_chrome() -> float:
	return _panel.get_combined_minimum_size().x - _row.get_combined_minimum_size().x


## Every choice of a SELECT option side by side, the current one pressed.
func _build_chips(spec: ToolOption) -> Control:
	var box := HFlowContainer.new()
	box.name = "Chips_%s" % spec.id
	box.add_theme_constant_override("h_separation", int(CHIP_GAP))
	box.add_theme_constant_override("v_separation", 4)
	var group := ButtonGroup.new()
	for index in spec.options.size():
		var chip := Button.new()
		chip.text = spec.options[index]
		chip.toggle_mode = true
		chip.button_group = group
		chip.theme_type_variation = &"PillButton"
		chip.custom_minimum_size = Vector2(TARGET, 32)
		chip.button_pressed = index == _selected_index(spec)
		chip.pressed.connect(func() -> void: _push(spec.id, index))
		box.add_child(chip)
	return box


func _build_control(spec: ToolOption) -> Control:
	match spec.kind:
		ToolOption.Kind.TOGGLE:
			var check := CheckButton.new()
			check.set_pressed_no_signal(bool(spec.value))
			check.toggled.connect(func(pressed: bool) -> void: _push(spec.id, pressed))
			return check
		ToolOption.Kind.SLIDER:
			return _build_slider(spec)
		ToolOption.Kind.SELECT:
			return _build_select(spec)
		ToolOption.Kind.STEPPER:
			return _build_stepper(spec)
		ToolOption.Kind.BUTTON:
			var button := Button.new()
			button.text = spec.label
			button.pressed.connect(func() -> void: _push(spec.id, true))
			return button
	return null


func _build_slider(spec: ToolOption) -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var slider := HSlider.new()
	slider.min_value = spec.min_value
	slider.max_value = spec.max_value
	slider.step = maxf(spec.step, 0.001)
	slider.value = clampf(float(spec.value), spec.min_value, spec.max_value)
	slider.custom_minimum_size = Vector2(116, TARGET)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(slider)
	var value := Label.new()
	value.theme_type_variation = &"NumericLabel"
	value.text = _format_number(float(spec.value), spec.unit)
	value.custom_minimum_size = Vector2(38, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(value)
	# Keep the wide drag track and offer one-click changes on either side of the value.
	for direction in [-1, 1]:
		var button := Button.new()
		button.custom_minimum_size = Vector2.ONE * TARGET
		button.text = "−" if direction < 0 else "+"
		button.tooltip_text = ("%s " % ("Decrease" if direction < 0 else "Increase")) + spec.label
		button.pressed.connect(func() -> void: slider.value += direction * slider.step)
		box.add_child(button)
		if direction < 0:
			box.move_child(button, 1)
	slider.value_changed.connect(func(number: float) -> void:
		value.text = _format_number(number, spec.unit)
		_push(spec.id, number)
	)
	box.set_meta(&"value_label", value)
	return box


func _build_select(spec: ToolOption) -> Control:
	var picker := OptionButton.new()
	for option in spec.options:
		picker.add_item(option)
	picker.selected = _selected_index(spec)
	picker.custom_minimum_size = Vector2(110, TARGET)
	picker.get_popup().add_theme_constant_override("v_separation", 26)
	var value_is_label := spec.value is String or spec.value is StringName
	picker.item_selected.connect(func(index: int) -> void:
		_push(spec.id, picker.get_item_text(index) if value_is_label else index)
	)
	return picker


func _build_stepper(spec: ToolOption) -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var minus := Button.new()
	minus.text = "−"
	minus.custom_minimum_size = Vector2.ONE * TARGET
	box.add_child(minus)
	var value := Label.new()
	value.theme_type_variation = &"NumericLabel"
	value.text = _format_number(float(spec.value), spec.unit)
	value.custom_minimum_size = Vector2(64, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(value)
	var plus := Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2.ONE * TARGET
	box.add_child(plus)
	box.set_meta(&"value_label", value)
	box.set_meta(&"minus", minus)
	box.set_meta(&"plus", plus)
	box.set_meta(&"step", maxf(spec.step, 0.001))
	box.set_meta(&"min", spec.min_value)
	box.set_meta(&"max", spec.max_value)
	box.set_meta(&"unit", spec.unit)
	box.set_meta(&"value", float(spec.value))
	minus.pressed.connect(func() -> void: _step(spec.id, -1.0))
	plus.pressed.connect(func() -> void: _step(spec.id, 1.0))
	_update_stepper_buttons(box)
	return box


func _step(id: StringName, direction: float) -> void:
	var box := _controls.get(id) as Control
	if box == null or _updating:
		return
	var step := float(box.get_meta(&"step", 1.0))
	var low := float(box.get_meta(&"min", 0.0))
	var high := float(box.get_meta(&"max", 0.0))
	var current := float(box.get_meta(&"value", 0.0))
	var next := clampf(current + step * direction, low, high)
	if is_equal_approx(next, current):
		return
	box.set_meta(&"value", next)
	_push(id, next)


func _update_stepper_buttons(box: Control) -> void:
	var current := float(box.get_meta(&"value", 0.0))
	var low := float(box.get_meta(&"min", 0.0))
	var high := float(box.get_meta(&"max", 0.0))
	var minus := box.get_meta(&"minus") as Button
	var plus := box.get_meta(&"plus") as Button
	if minus != null:
		minus.disabled = current <= low
	if plus != null:
		plus.disabled = current >= high


# --- values -----------------------------------------------------------------

func _apply_values(specs: Array[ToolOption]) -> void:
	_updating = true
	for spec in specs:
		if spec == null:
			continue
		var control := _controls.get(spec.id) as Control
		if control == null:
			continue
		match spec.kind:
			ToolOption.Kind.TOGGLE:
				var check := control as CheckButton
				if check != null:
					check.set_pressed_no_signal(bool(spec.value))
			ToolOption.Kind.SLIDER:
				var value_label := control.get_meta(&"value_label") as Label
				if value_label != null:
					value_label.text = _format_number(float(spec.value), spec.unit)
				var children := control.get_children()
				var slider := children[0] as HSlider if not children.is_empty() else null
				if slider != null:
					slider.set_value_no_signal(clampf(float(spec.value), spec.min_value, spec.max_value))
			ToolOption.Kind.SELECT:
				if control is HFlowContainer:
					(control.get_child(_selected_index(spec)) as Button).set_pressed_no_signal(true)
				var picker := control as OptionButton
				if picker != null:
					picker.selected = _selected_index(spec)
			ToolOption.Kind.STEPPER:
				control.set_meta(&"value", float(spec.value))
				control.set_meta(&"min", spec.min_value)
				control.set_meta(&"max", spec.max_value)
				control.set_meta(&"unit", spec.unit)
				var label := control.get_meta(&"value_label") as Label
				if label != null:
					label.text = _format_number(float(spec.value), spec.unit)
				_update_stepper_buttons(control)
	_updating = false


func _update_cost(tool: ToolBase) -> void:
	for child in _cost_box.get_children():
		_cost_box.remove_child(child)
		child.queue_free()
	for child in _reason_host.get_children():
		_reason_host.remove_child(child)
		child.queue_free()
	_total_label = null
	_reason_label = null
	_total_red = false
	_total_cents = 0
	var preview := tool.get_cost_preview()
	_preview_signature = _signature_of_preview(preview)
	var items: Variant = preview.get("items", [])
	if items is Array:
		for raw in items as Array:
			if not (raw is Dictionary):
				continue
			var item: Dictionary = raw
			var cents := int(item.get("cents", 0))
			_cost_box.add_child(_cost_row(str(item.get("label", "")), cents, 0))
	var valid := bool(preview.get("valid", true))
	var reason := str(preview.get("reason", ""))
	if not valid and not reason.is_empty():
		_reason_host.add_child(_reason_row(reason))
	_total_cents = int(preview.get("total_cents", 0))
	# An invalid spot is red even when it is affordable: the click will refuse it, so a
	# green total would be a lie the player only learns after pressing.
	_total_red = not bool(preview.get("affordable", true)) or not valid
	var total_row := HBoxContainer.new()
	total_row.add_theme_constant_override("separation", 4)
	var caption := Label.new()
	caption.text = "Total"
	caption.add_theme_font_size_override("font_size", 11)
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	total_row.add_child(caption)
	_total_label = Label.new()
	_total_label.theme_type_variation = &"NumericStrong"
	_total_label.text = EconomyManager.format_cents(_total_cents)
	_total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_total_label.add_theme_font_size_override("font_size", 14)
	_total_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_total_label.add_theme_color_override("font_color", BAD if _total_red else GOOD)
	total_row.add_child(_total_label)
	_cost_box.add_child(total_row)


## Why the spot is invalid, in the tool's own words (the same string its toast uses).
func _reason_row(text: String) -> Control:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 11)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", BAD)
	_reason_label = label
	return label


func _cost_row(label_text: String, cents: int, _tone: int) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var label := Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", Color("5b7290"))
	row.add_child(label)
	var money := Label.new()
	money.theme_type_variation = &"NumericLabel"
	money.text = EconomyManager.format_cents(cents)
	money.add_theme_font_size_override("font_size", 11)
	row.add_child(money)
	return row


# --- live preview -----------------------------------------------------------

func _process(delta: float) -> void:
	_follow_anchor()
	_poll_accum += delta
	if _poll_accum < PREVIEW_POLL_SEC:
		return
	_poll_accum = 0.0
	var tool := ToolService.get_active_tool()
	if tool == null or not is_instance_valid(tool):
		return
	if _signature_of_preview(tool.get_cost_preview()) != _preview_signature:
		refresh()


## Everything that changes what the bar shows. Compare-and-refresh, not rebuild: an
## unchanged preview costs one small Dictionary, not a row rebuild.
func _signature_of_preview(preview: Dictionary) -> String:
	var parts := PackedStringArray()
	var items: Variant = preview.get("items", [])
	if items is Array:
		for raw in items as Array:
			if not (raw is Dictionary):
				continue
			var item: Dictionary = raw
			parts.append("%s=%d" % [str(item.get("label", "")), int(item.get("cents", 0))])
	return "%s|%s|%d|%s|%s" % [
		str(bool(preview.get("valid", true))),
		str(bool(preview.get("affordable", true))),
		int(preview.get("total_cents", 0)),
		str(preview.get("reason", "")),
		",".join(parts),
	]


# --- bus --------------------------------------------------------------------

func _connect_bus() -> void:
	if not EventBus.tool_options_changed.is_connected(refresh):
		EventBus.tool_options_changed.connect(refresh)
	if not EventBus.tool_activated.is_connected(_on_tool_changed):
		EventBus.tool_activated.connect(_on_tool_changed)
	if not EventBus.tool_deactivated.is_connected(_on_tool_changed):
		EventBus.tool_deactivated.connect(_on_tool_changed)
	if not EventBus.funds_changed.is_connected(_on_funds_changed):
		EventBus.funds_changed.connect(_on_funds_changed)
	if not EventBus.command_committed.is_connected(_on_command_changed):
		EventBus.command_committed.connect(_on_command_changed)
	if not EventBus.command_undone.is_connected(_on_command_changed):
		EventBus.command_undone.connect(_on_command_changed)


func _disconnect_bus() -> void:
	if EventBus.tool_options_changed.is_connected(refresh):
		EventBus.tool_options_changed.disconnect(refresh)
	if EventBus.tool_activated.is_connected(_on_tool_changed):
		EventBus.tool_activated.disconnect(_on_tool_changed)
	if EventBus.tool_deactivated.is_connected(_on_tool_changed):
		EventBus.tool_deactivated.disconnect(_on_tool_changed)
	if EventBus.funds_changed.is_connected(_on_funds_changed):
		EventBus.funds_changed.disconnect(_on_funds_changed)
	if EventBus.command_committed.is_connected(_on_command_changed):
		EventBus.command_committed.disconnect(_on_command_changed)
	if EventBus.command_undone.is_connected(_on_command_changed):
		EventBus.command_undone.disconnect(_on_command_changed)


func _on_tool_changed(_tool_id: StringName) -> void:
	_expanded = not _chip_ids(ToolService.get_active_tool()).is_empty()
	refresh()


func _on_funds_changed(_balance_cents: int, _delta_cents: int) -> void:
	refresh()


func _on_command_changed(_command: EditorCommand) -> void:
	refresh()


# --- helpers ----------------------------------------------------------------

## Road plans expose Free draw and Guides as distinct switches beside Grid, Road magnets
## and Angle (RB3.3). The tool's own specs stay untouched; the extra toggles are added
## only while a road plan is active and send their value through ToolService.set_option().
func _with_road_plan_specs(base: Array[ToolOption]) -> Array[ToolOption]:
	var specs: Array[ToolOption] = []
	for spec in base:
		if spec != null:
			specs.append(spec)
	var snapshot := ToolService.road_plan_snapshot()
	if snapshot.is_empty() or not bool(snapshot.get("active", false)):
		return specs
	var have := {}
	for spec in specs:
		have[spec.id] = true
	if not have.has(&"free"):
		specs.append(_road_toggle(&"free", "Free draw", bool(snapshot.get("free", false))))
	if not have.has(&"guides"):
		specs.append(_road_toggle(&"guides", "Guides", bool(snapshot.get("guides", false))))
	return specs


func _road_toggle(id: StringName, label: String, value: bool) -> ToolOption:
	var option := ToolOption.new()
	option.id = id
	option.label = label
	option.kind = ToolOption.Kind.TOGGLE
	option.value = value
	option.live_preview = true
	return option


func _push(id: StringName, value: Variant) -> void:
	if _updating:
		return
	ToolService.set_option(id, value)


func _signature(specs: Array[ToolOption]) -> String:
	var parts := PackedStringArray()
	for spec in specs:
		if spec == null:
			continue
		parts.append("%s|%d|%s|%s" % [
			String(spec.id), int(spec.kind), spec.label, "§".join(spec.options)
		])
	return ";".join(parts)


func _selected_index(spec: ToolOption) -> int:
	if spec.value is int or spec.value is float:
		return clampi(int(spec.value), 0, maxi(spec.options.size() - 1, 0))
	var text := String(spec.value)
	var index := spec.options.find(text)
	return index if index >= 0 else 0


func _format_number(value: float, unit: String) -> String:
	var text := ""
	if is_equal_approx(value, roundf(value)):
		text = str(int(roundf(value)))
	else:
		text = "%.2f" % value
	if unit.is_empty():
		return text
	return "%s%s" % [text, unit]
