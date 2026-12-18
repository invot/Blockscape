class_name CreatorPanelControls
extends VBoxContainer
## BC4.5 — the strip under the catalog tabs: the active tool in one place.
##
## Row one is the selected tool's hint (wraps) and its state (words: "Ready",
## "Warning: …", "Blocked: …"). Row two is "Finish: …" swatches and the paint
## scopes. Row three is the tool's advanced controls. Every value the player
## changes leaves as `set_property`; this widget never touches a draft, a preview
## mesh or a price.
##
## The rows are grouped from non-wrapping children on purpose: a wrapped Label
## directly inside a flow reports a one-character-wide minimum, which once grew
## the whole catalog past its 340 px cap. A wrapped hint lives in the top HBox,
## where the container assigns it a real width.
##
## Data shapes, each tolerated when absent:
##   tool row   {id, label, hint, controls, swatches, swatch}
##   control    {id, label, kind: toggle|select|stepper|slider, unit, min, max,
##               step, default, options: Array|PackedStringArray}
##               `kind` may be absent: a published option list then means select.
##   swatch     {id, label, color} or a catalog row's `swatch` hex, with the row's
##               own id and label
##   state      {status: ready|ok|warning|blocked, reason}

signal property_changed(property: StringName, value: Variant)

## Darkened inks: the pure tokens drop below 4.5:1 as 11 px text on glass.
const READY_TEXT := Color("1c6b43")
const WARNING_TEXT := Color("8a6420")
const BLOCKED_TEXT := Color("a82336")

const SCOPE_IDS: Array[StringName] = [&"face", &"perimeter", &"story"]
const SCOPE_LABELS: Array[String] = ["Wall face", "Shell perimeter", "Whole story"]
const SCOPE_HINTS: Array[String] = [
	"Paint one wall face where you click",
	"Paint every outward face of the shell",
	"Paint both faces of the whole story",
]

var _top_row: HBoxContainer = null
var _hint: Label = null
var _state: Label = null
var _paint_row: HFlowContainer = null
var _swatch_caption: Label = null
var _swatch_row: HBoxContainer = null
var _scope_caption: Label = null
var _scope_row: HBoxContainer = null
var _controls_box: HFlowContainer = null
var _controls_caption: Label = null
var _swatch_buttons: Dictionary = {}
var _scope_buttons: Dictionary = {}
var _control_nodes: Dictionary = {}
var _tool: Dictionary = {}
var _entries: Array = []
var _tab_id: StringName = &""
var _state_row: Dictionary = {}
var _chosen: StringName = &""
var _paint_scope: StringName = &"face"
var _paint_signature := "<unset>"
var _control_signature := "<unset>"
var _built := false


func _enter_tree() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)


## One refresh from the HUD snapshot. `entries` is the whole active tab, so the
## swatch strip survives a family filter that hides the chosen finish's tile.
func apply(
	tool: Dictionary,
	entries: Array[Dictionary],
	tab_id: StringName,
	state: Dictionary,
	chosen: StringName,
	paint_scope: StringName
) -> void:
	_ensure_built()
	_tool = tool.duplicate(true)
	_entries = entries.duplicate(true)
	_tab_id = tab_id
	_state_row = state.duplicate(true)
	_chosen = chosen
	_paint_scope = paint_scope
	_sync_top()
	_sync_paint_row()
	_sync_controls()


func get_hint_text() -> String:
	_ensure_built()
	return _hint.text if _hint != null else ""


func get_state_text() -> String:
	_ensure_built()
	return _state.text if _state != null else ""


func get_swatch_caption_text() -> String:
	_ensure_built()
	if _swatch_caption == null or not is_instance_valid(_swatch_caption):
		return ""
	return _swatch_caption.text


func get_swatch_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in _swatch_rows():
		out.append(StringName(str(raw.get("id", &""))))
	return out


func get_swatch_button(id: StringName) -> Button:
	_ensure_built()
	return _swatch_buttons.get(id) as Button


func is_swatch_selected(id: StringName) -> bool:
	return id != &"" and id == _chosen


func get_scope_button(id: StringName) -> Button:
	_ensure_built()
	return _scope_buttons.get(id) as Button


func get_control_node(id: StringName) -> Control:
	_ensure_built()
	return _control_nodes.get(id) as Control


func is_control_visible() -> bool:
	_ensure_built()
	return _controls_box != null and _controls_box.visible


## Height for a laid-out strip at `width`, computed from the content model rather
## than the node tree, so the catalog panel can size itself in the same frame.
func get_preferred_height(width: float) -> float:
	_ensure_built()
	if not visible:
		return 0.0
	var height := 0.0
	var blocks := 0
	if _top_row.visible:
		height += maxf(_text_height(_hint, width), _text_height(_state, width))
		blocks += 1
	if _paint_row.visible:
		height += _flow_height(_paint_row, width)
		blocks += 1
	if _controls_box.visible:
		height += _flow_height(_controls_box, width)
		blocks += 1
	if blocks > 1:
		height += 6.0 * float(blocks - 1)
	return height


# --- sync -------------------------------------------------------------------

func _sync_top() -> void:
	_ensure_built()
	var tool_id := StringName(str(_tool.get("id", &"")))
	if tool_id == &"":
		_hint.text = "Pick a tool from the catalog to see its controls."
	else:
		var label := str(_tool.get("label", CreatorCatalog.humanize(tool_id))).strip_edges()
		var hint := str(_tool.get("hint", "")).strip_edges()
		_hint.text = "%s — %s" % [label, hint] if not hint.is_empty() else label
	_hint.visible = true
	_sync_state()


func _sync_state() -> void:
	_ensure_built()
	var status := StringName(str(_state_row.get("status", "")).to_lower())
	var reason := str(_state_row.get("reason", "")).strip_edges()
	var tool_id := StringName(str(_tool.get("id", &"")))
	match status:
		&"blocked":
			_state.text = "Blocked: %s" % (reason if not reason.is_empty() else "this tool cannot place here")
			_state.add_theme_color_override("font_color", BLOCKED_TEXT)
			_state.visible = true
		&"warning", &"advisory":
			_state.text = "Warning: %s" % (reason if not reason.is_empty() else "check the preview before you commit")
			_state.add_theme_color_override("font_color", WARNING_TEXT)
			_state.visible = true
		&"ready", &"ok":
			_state.text = "Ready"
			_state.add_theme_color_override("font_color", READY_TEXT)
			_state.visible = true
		_:
			if tool_id != &"":
				_state.text = "Ready"
				_state.add_theme_color_override("font_color", READY_TEXT)
				_state.visible = true
			else:
				_state.text = ""
				_state.visible = false
	_state.tooltip_text = _state.text


## The swatches for the strip: an explicit `swatches` array wins; otherwise each
## catalog row's `swatch` hex becomes one swatch named by that row.
func _swatch_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var explicit: Variant = _tool.get("swatches", [])
	if explicit is Array:
		for raw in explicit as Array:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			var swatch_id := StringName(str(row.get("id", &"")))
			if swatch_id == &"":
				continue
			out.append({
				"id": swatch_id,
				"label": str(row.get("label", CreatorCatalog.humanize(swatch_id))),
				"color": str(row.get("color", row.get("swatch", "#cccccc"))),
			})
	if not out.is_empty():
		return out
	for raw in _entries:
		var hex := str(raw.get("swatch", "")).strip_edges()
		if hex.is_empty():
			continue
		var row_id := StringName(str(raw.get("id", &"")))
		if row_id == &"":
			continue
		out.append({
			"id": row_id,
			"label": str(raw.get("label", CreatorCatalog.humanize(row_id))),
			"color": hex,
		})
	return out


## "Finish: …" swatches and "Paint scope" chips. Each group is one non-wrapping
## HBox inside the flow, so a narrow catalog wraps whole groups, never glyphs.
func _sync_paint_row() -> void:
	_ensure_built()
	var swatches := _swatch_rows()
	var show_scopes := _tab_id == &"finishes" and not swatches.is_empty()
	var show := not swatches.is_empty() or show_scopes
	_paint_row.visible = show
	if not show:
		_paint_signature = "<none>"
		_swatch_caption = null
		_swatch_row = null
		_scope_caption = null
		_scope_row = null
		_swatch_buttons.clear()
		_scope_buttons.clear()
		return
	# The chosen id and scope stay out of the signature: a press restyles the
	# existing buttons, so the pressed one keeps keyboard focus. Only a new tab or
	# a new swatch set rebuilds the row.
	var parts: Array[String] = [String(_tab_id)]
	for row in swatches:
		parts.append("%s|%s|%s" % [str(row["id"]), str(row["label"]), str(row["color"])])
	var signature := "\n".join(parts)
	if signature == _paint_signature:
		_sync_swatch_selection()
		_sync_scope_selection()
		return
	_paint_signature = signature
	for child in _paint_row.get_children():
		_paint_row.remove_child(child)
		child.queue_free()
	_swatch_buttons.clear()
	_scope_buttons.clear()
	_swatch_row = null
	_scope_row = null

	if not swatches.is_empty():
		_swatch_caption = _label("Finish: choose a swatch", Tokens.TEXT_900)
		_swatch_caption.custom_minimum_size.x = 96.0
		_paint_row.add_child(_swatch_caption)
		_swatch_row = HBoxContainer.new()
		_swatch_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_swatch_row.add_theme_constant_override("separation", 6)
		_swatch_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_paint_row.add_child(_swatch_row)
		for row in swatches:
			var swatch_id := StringName(str(row["id"]))
			var color := Color.from_string(str(row["color"]), Tokens.PEARL_200)
			var button := Button.new()
			button.name = "Swatch_%s" % str(swatch_id)
			button.text = ""
			button.custom_minimum_size = Vector2(26.0, 24.0)
			button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			button.focus_mode = Control.FOCUS_ALL
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			_apply_swatch_style(button, color, swatch_id == _chosen)
			button.pressed.connect(_on_swatch_pressed.bind(swatch_id))
			_swatch_row.add_child(button)
			_swatch_buttons[swatch_id] = button
	if show_scopes:
		_scope_caption = _label("Paint scope", Tokens.TEXT_900)
		_scope_caption.custom_minimum_size.x = 66.0
		_paint_row.add_child(_scope_caption)
		_scope_row = HBoxContainer.new()
		_scope_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_scope_row.add_theme_constant_override("separation", 6)
		_scope_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_paint_row.add_child(_scope_row)
		for index in SCOPE_IDS.size():
			var scope_id: StringName = SCOPE_IDS[index]
			var button := Button.new()
			button.name = "Scope_%s" % str(scope_id)
			button.text = SCOPE_LABELS[index]
			button.tooltip_text = SCOPE_HINTS[index]
			button.toggle_mode = true
			button.theme_type_variation = &"PillButton"
			button.custom_minimum_size.y = 24.0
			button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			button.focus_mode = Control.FOCUS_ALL
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
			button.pressed.connect(_on_scope_pressed.bind(scope_id))
			_scope_row.add_child(button)
			_scope_buttons[scope_id] = button
	_sync_swatch_selection()
	_sync_scope_selection()


func _sync_swatch_selection() -> void:
	var chosen_label := ""
	for raw in _swatch_rows():
		if StringName(str(raw.get("id", &""))) == _chosen:
			chosen_label = str(raw.get("label", ""))
			break
	if _swatch_caption != null and is_instance_valid(_swatch_caption):
		_swatch_caption.text = (
			"Finish: %s" % chosen_label if not chosen_label.is_empty() else "Finish: choose a swatch"
		)
	for raw in _swatch_rows():
		var swatch_id := StringName(str(raw.get("id", &"")))
		var button := _swatch_buttons.get(swatch_id) as Button
		if button == null:
			continue
		var color := Color.from_string(str(raw.get("color", "#cccccc")), Tokens.PEARL_200)
		_apply_swatch_style(button, color, swatch_id == _chosen)
		button.tooltip_text = "%s — %s" % [
			str(raw.get("label", "")),
			"the chosen finish" if swatch_id == _chosen else "select this finish",
		]


func _apply_swatch_style(button: Button, color: Color, selected: bool) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(6)
	box.set_border_width_all(3 if selected else 1)
	box.border_color = Tokens.INK_900 if selected else Tokens.LINE_STRONG
	button.add_theme_stylebox_override("normal", box)
	var hover := box.duplicate() as StyleBoxFlat
	hover.bg_color = color.lightened(0.06)
	button.add_theme_stylebox_override("hover", hover)
	var pressed := box.duplicate() as StyleBoxFlat
	pressed.bg_color = color.darkened(0.08)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", _focus_box())


func _sync_scope_selection() -> void:
	for scope_id in _scope_buttons:
		var button := _scope_buttons[scope_id] as Button
		if button != null:
			button.set_pressed_no_signal(StringName(scope_id) == _paint_scope)


## "TOOL CONTROLS" then each control as one compact non-wrapping group. Three
## controls stay on one row at 1280 x 720; a narrow catalog wraps the groups.
func _sync_controls() -> void:
	_ensure_built()
	var controls: Array = []
	var raw: Variant = _tool.get("controls", [])
	if raw is Array:
		controls = raw as Array
	# The finish strip owns these two: the swatches and the scope chips are the
	# same controls with a better surface. Keep them only if that row is absent.
	if _paint_row.visible:
		var kept: Array = []
		for control in controls:
			if control is Dictionary:
				var control_id := StringName(str((control as Dictionary).get("id", &"")))
				if control_id == &"finish" or control_id == &"paint_scope":
					continue
			kept.append(control)
		controls = kept
	var show := not controls.is_empty()
	_controls_box.visible = show
	var signature := _controls_signature(controls)
	if not show:
		_control_signature = signature
		_controls_caption = null
		_control_nodes.clear()
		return
	if signature == _control_signature:
		# Same controls, new session values: move the widgets without rebuilding,
		# or a live refresh would steal focus from the one the player is using.
		_sync_control_values(controls)
		return
	_control_signature = signature
	for child in _controls_box.get_children():
		_controls_box.remove_child(child)
		child.queue_free()
	_control_nodes.clear()
	_controls_caption = _label("TOOL CONTROLS", Tokens.TEXT_900)
	_controls_box.add_child(_controls_caption)
	for raw_control in controls:
		if raw_control is Dictionary:
			_build_control(raw_control as Dictionary)


## The control definitions, without their values: a value is session state, not a
## reason to rebuild the row.
func _controls_signature(controls: Array) -> String:
	var parts: Array[String] = [str(_tool.get("id", &""))]
	for raw in controls:
		if not (raw is Dictionary):
			continue
		var control: Dictionary = raw
		parts.append(
			"%s|%s|%s|%s|%s|%s|%s|%s" % [
				str(control.get("id", &"")),
				str(control.get("label", "")),
				str(control_kind(control)),
				str(control.get("unit", "")),
				str(control.get("min", "")),
				str(control.get("max", "")),
				str(control.get("step", "")),
				str(control.get("options", "")),
			]
		)
	return "\n".join(parts)


## Push the session's current values into the existing widgets without signals.
func _sync_control_values(controls: Array) -> void:
	for raw in controls:
		if not (raw is Dictionary):
			continue
		var control: Dictionary = raw
		var node := _control_nodes.get(StringName(str(control.get("id", &"")))) as Control
		if node == null:
			continue
		if node is CheckButton:
			(node as CheckButton).set_pressed_no_signal(
				bool(control.get("value", control.get("default", false)))
			)
		elif node is SpinBox:
			var spin := node as SpinBox
			spin.set_value_no_signal(
				clampf(float(control.get("value", control.get("default", spin.min_value))), spin.min_value, spin.max_value)
			)
		elif node is OptionButton:
			var option := node as OptionButton
			if option.item_count == 0:
				# Defensive: _build_control skips an empty select today, but a
				# future builder must never select an index on an empty list.
				continue
			var value := str(control.get("value", control.get("default", "")))
			for index in option.item_count:
				if option.get_item_text(index) == value:
					option.select(index)
					break


## Normalise an option list. The Wave 3 catalogs publish either a plain Array or
## a PackedStringArray; both become one list of display texts. Any other shape,
## including an absent list, is empty.
static func option_texts(raw: Variant) -> PackedStringArray:
	var out := PackedStringArray()
	if raw is PackedStringArray:
		return raw as PackedStringArray
	if raw is Array:
		for option in raw as Array:
			out.append(str(option))
	return out


## A control's effective kind. An explicit `kind` always wins, so a numeric
## stepper that publishes an option list stays a number. A descriptor with no
## kind but an option list is a select: the BC3.2 Door publishes Trim, Frame and
## Glass that way, and a SpinBox cannot show a named material. Anything else is
## a stepper. An empty option list still resolves to select, so it builds no row.
static func control_kind(control: Dictionary) -> StringName:
	var declared := StringName(str(control.get("kind", "")).strip_edges())
	if declared != &"":
		return declared
	var options: Variant = control.get("options", null)
	if options is Array or options is PackedStringArray:
		return &"select"
	return &"stepper"


func _build_control(control: Dictionary) -> void:
	var control_id := StringName(str(control.get("id", &"")))
	if control_id == &"":
		return
	var kind := control_kind(control)
	var label_text := str(control.get("label", CreatorCatalog.humanize(control_id)))
	var unit := str(control.get("unit", "")).strip_edges()
	# A select with no choices has nothing to show. Build no row: selecting an
	# index on an empty OptionButton is an engine error, and a blank button would
	# be a stray choice. A later non-empty list changes the signature and builds it.
	if kind == &"select" and option_texts(control.get("options", null)).is_empty():
		return
	if kind == &"toggle":
		var check := CheckButton.new()
		check.name = "Control_%s" % str(control_id)
		check.text = label_text
		check.tooltip_text = _control_tooltip(label_text, unit, control)
		check.focus_mode = Control.FOCUS_ALL
		check.add_theme_font_size_override("font_size", Tokens.FS_TINY)
		check.custom_minimum_size.y = 26.0
		check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		check.button_pressed = bool(control.get("value", control.get("default", false)))
		check.toggled.connect(_on_toggle_changed.bind(String(control_id)))
		_controls_box.add_child(check)
		_control_nodes[control_id] = check
		return
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	row.custom_minimum_size.y = 26.0
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_controls_box.add_child(row)
	var caption := Label.new()
	caption.text = label_text
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	caption.add_theme_color_override("font_color", Tokens.TEXT_900)
	row.add_child(caption)
	if kind == &"select":
		var option := OptionButton.new()
		option.name = "Control_%s" % str(control_id)
		option.focus_mode = Control.FOCUS_ALL
		option.custom_minimum_size.x = 92.0
		option.add_theme_font_size_override("font_size", Tokens.FS_TINY)
		var options := option_texts(control.get("options", null))
		var selected := 0
		var default_value := str(control.get("value", control.get("default", "")))
		for index in options.size():
			option.add_item(options[index])
			if options[index] == default_value:
				selected = index
		option.select(selected)
		option.tooltip_text = _control_tooltip(label_text, unit, control)
		option.item_selected.connect(_on_select_changed.bind(String(control_id), option))
		row.add_child(option)
		_control_nodes[control_id] = option
		return
	var spin := SpinBox.new()
	spin.name = "Control_%s" % str(control_id)
	spin.min_value = float(control.get("min", 0.0))
	spin.max_value = float(control.get("max", 1.0))
	spin.step = maxf(float(control.get("step", 1.0)), 0.001)
	spin.value = clampf(
		float(control.get("value", control.get("default", spin.min_value))),
		spin.min_value,
		spin.max_value
	)
	spin.suffix = _unit_suffix(unit)
	spin.custom_minimum_size.x = 92.0
	spin.update_on_text_changed = false
	spin.focus_mode = Control.FOCUS_ALL
	spin.tooltip_text = _control_tooltip(label_text, unit, control)
	spin.value_changed.connect(_on_number_changed.bind(String(control_id)))
	row.add_child(spin)
	_control_nodes[control_id] = spin


# --- handlers ---------------------------------------------------------------

func _on_swatch_pressed(swatch_id: StringName) -> void:
	_chosen = swatch_id
	_sync_swatch_selection()
	property_changed.emit(&"finish", swatch_id)


func _on_scope_pressed(scope_id: StringName) -> void:
	_paint_scope = scope_id
	_sync_scope_selection()
	property_changed.emit(&"paint_scope", scope_id)


func _on_number_changed(value: float, control_id: String) -> void:
	property_changed.emit(StringName(control_id), value)


func _on_toggle_changed(pressed: bool, control_id: String) -> void:
	property_changed.emit(StringName(control_id), pressed)


func _on_select_changed(index: int, control_id: String, option: OptionButton) -> void:
	if option == null or index < 0 or index >= option.item_count:
		return
	property_changed.emit(StringName(control_id), option.get_item_text(index))


# --- build ------------------------------------------------------------------

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_top_row = HBoxContainer.new()
	_top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_row.add_theme_constant_override("separation", 10)
	_top_row.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	add_child(_top_row)
	_hint = _wrapped_label("Pick a tool from the catalog to see its controls.", Tokens.TEXT_900)
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.custom_minimum_size.x = 220.0
	_top_row.add_child(_hint)
	# No clip and no fixed width: a blocked reason is ~330 px and must be read in
	# full beside the hint. The hint absorbs the squeeze by wrapping.
	_state = _label("", READY_TEXT)
	_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_top_row.add_child(_state)

	_paint_row = HFlowContainer.new()
	_paint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_paint_row.add_theme_constant_override("h_separation", 12)
	_paint_row.add_theme_constant_override("v_separation", 4)
	_paint_row.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_paint_row.visible = false
	add_child(_paint_row)

	_controls_box = HFlowContainer.new()
	_controls_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls_box.add_theme_constant_override("h_separation", 12)
	_controls_box.add_theme_constant_override("v_separation", 4)
	_controls_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_controls_box.visible = false
	add_child(_controls_box)


func _label(text: String, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	label.add_theme_color_override("font_color", color)
	return label


func _wrapped_label(text: String, color: Color) -> Label:
	var label := _label(text, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Seed a width so the first minimum-size pass does not count one line per
	# character; the HBox assigns the real width after layout.
	label.size = Vector2(240.0, 0.0)
	return label


func _focus_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(6)
	box.set_border_width_all(2)
	box.border_color = Tokens.BLUE_500
	box.bg_color = Color(1, 1, 1, 0)
	return box


## Rows a flow wraps to at `width`, as a height, including its own gaps.
func _flow_height(flow: HFlowContainer, width: float) -> float:
	var gap_h := float(flow.get_theme_constant("h_separation"))
	var gap_v := float(flow.get_theme_constant("v_separation"))
	var x := 0.0
	var row_height := 0.0
	var total := 0.0
	for child in flow.get_children():
		var control := child as Control
		if control == null or not control.visible:
			continue
		var child_size := control.get_combined_minimum_size()
		if x > 0.0 and x + child_size.x > width:
			total += row_height + gap_v
			x = 0.0
			row_height = 0.0
		x += child_size.x + gap_h
		row_height = maxf(row_height, child_size.y)
	return total + row_height


func _text_height(label: Label, width: float) -> float:
	if label == null or label.text.is_empty():
		return 0.0
	var font := label.get_theme_font("font")
	var font_size := label.get_theme_font_size("font_size")
	if font == null:
		return 0.0
	var line := font.get_height(font_size)
	var text_width := font.get_string_size(
		label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size
	).x
	return line * maxf(1.0, ceilf(text_width / maxf(width, 1.0)))


func _unit_suffix(unit: String) -> String:
	match unit:
		"m", "m²", "m2":
			return " " + ("m²" if unit == "m2" else unit)
		"stories", "count", "items":
			return " " + unit
		"":
			return ""
	return ""


func _control_tooltip(label_text: String, unit: String, control: Dictionary) -> String:
	var parts: Array[String] = [label_text]
	var kind := control_kind(control)
	if kind == &"select":
		var options := option_texts(control.get("options", null))
		if not options.is_empty():
			parts.append("choose one of %d" % options.size())
		return " — ".join(parts)
	if kind == &"toggle":
		parts.append("on or off")
		return " — ".join(parts)
	var low := float(control.get("min", 0.0))
	var high := float(control.get("max", 1.0))
	var suffix := _unit_suffix(unit)
	parts.append("range %.2f–%.2f%s" % [low, high, suffix])
	return " — ".join(parts)
