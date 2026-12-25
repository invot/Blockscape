class_name PlannerSelectionCard
extends GlassPanel
## The planner's selection card (CP3.5): `snapshot.selection` rendered as a title, its
## label/value rows and the context actions it publishes. It is a pure presenter: a
## button press reports `context_action` and nothing else.
##
## The card is not one of the HUD's docked panels (CP1.5's five-panel layout is
## unchanged); the HUD positions it above the bottom panel on the right edge.

signal intent(action: StringName, payload: Dictionary)

const WIDTH := 280.0
const EDGE := 12.0

var _key: StringName = &""
var _title: Label = null
var _kind: Label = null
var _rows_box: VBoxContainer = null
var _actions: HFlowContainer = null
var _buttons: Dictionary = {}
var _row_count := 0
var _signature := ""

## Fallback actions when the selection publishes none: the DESIGN.md §11 context ids.
const DEFAULT_ACTIONS: Array[Dictionary] = [
	{"id": &"merge", "label": "Merge lots"},
	{"id": &"split", "label": "Split lot"},
	{"id": &"pin", "label": "Pin"},
	{"id": &"unpin", "label": "Unpin"},
	{"id": &"reset", "label": "Reset"},
	{"id": &"make_gap", "label": "Make a gap"},
	{"id": &"toggle_alley", "label": "Rear alley"},
	{"id": &"delete", "label": "Delete"},
]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_corner_radius(Tokens.R_MD)
	visible = false
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 3)
	margin.add_child(box)

	_title = _label("", &"DisplayLabel", Tokens.FS_CAPTION)
	_title.name = "SelectionTitle"
	box.add_child(_title)
	_kind = _label("", &"NumericLabel", Tokens.FS_MICRO)
	_kind.name = "SelectionKind"
	box.add_child(_kind)
	_rows_box = VBoxContainer.new()
	_rows_box.name = "SelectionRows"
	_rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows_box.add_theme_constant_override("separation", 1)
	box.add_child(_rows_box)
	_actions = HFlowContainer.new()
	_actions.name = "SelectionActions"
	_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions.add_theme_constant_override("h_separation", 4)
	_actions.add_theme_constant_override("v_separation", 3)
	box.add_child(_actions)


## Render one selection. `{}` or a selection without a key hides the card.
func setup(selection: Dictionary) -> void:
	if _title == null:
		_ensure_built()
	_key = StringName(str(selection.get("key", &"")))
	if _key == &"":
		visible = false
		_signature = ""
		_clear()
		return
	var signature := "%s|%s|%s|%s" % [
		String(_key), str(selection.get("label", "")), str(selection.get("kind", "")),
		str(selection.get("rows", [])) + str(selection.get("actions", [])),
	]
	if signature == _signature:
		visible = true
		return
	_signature = signature
	_title.text = str(selection.get("label", _key))
	# A title that already says what it is needs no second line for it.
	_kind.text = str(selection.get("kind_label", str(selection.get("kind", "")).replace("_", " ").capitalize()))
	_kind.visible = not _kind.text.is_empty()
	_clear()
	var rows: Variant = selection.get("rows", [])
	if rows is Array:
		for entry in rows as Array:
			if entry is Dictionary:
				_add_row(entry)
	var actions: Variant = selection.get("actions", [])
	if not actions is Array or (actions as Array).is_empty():
		actions = DEFAULT_ACTIONS
	for entry in actions as Array:
		if entry is Dictionary:
			_add_action(entry)
	visible = true


func get_key() -> StringName:
	return _key


func get_title_text() -> String:
	return _title.text if _title != null else ""


func get_row_count() -> int:
	return _row_count


func get_action_button(action: StringName) -> Button:
	return _buttons.get(action) as Button


func get_action_count() -> int:
	return _buttons.size()


## Place the card above the bottom panel on the right edge.
func layout_for_size(viewport: Vector2, content_top: float) -> void:
	if not visible:
		return
	var width := minf(WIDTH, maxf(viewport.x - EDGE * 2.0, 120.0))
	var height := get_combined_minimum_size().y
	size = Vector2(width, height)
	var x := maxf(viewport.x - width - EDGE, 0.0)
	var y := clampf(content_top - height - 8.0, 0.0, maxf(content_top - height - 8.0, 0.0))
	position = Vector2(x, y)


func _ensure_built() -> void:
	if _title == null:
		_ready()


func _clear() -> void:
	_row_count = 0
	_buttons.clear()
	for box in [_rows_box, _actions]:
		if box == null:
			continue
		for child in box.get_children():
			box.remove_child(child)
			child.queue_free()


func _add_row(row: Dictionary) -> void:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 6)
	var label := _label(str(row.get("label", "")), &"NumericLabel", Tokens.FS_MICRO)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(label)
	var value := _label(str(row.get("value", "")), &"NumericLabel", Tokens.FS_MICRO)
	var tone := int(row.get("tone", 0))
	value.add_theme_color_override("font_color", _tone_color(tone))
	line.add_child(value)
	_rows_box.add_child(line)
	_row_count += 1


func _add_action(entry: Dictionary) -> void:
	var action := StringName(str(entry.get("id", &"")))
	if action == &"":
		return
	var button := Button.new()
	button.name = "CardAction_%s" % String(action)
	button.text = str(entry.get("label", action))
	button.theme_type_variation = &"PillButton"
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.tooltip_text = str(entry.get("hint", button.text))
	button.pressed.connect(_on_action.bind(action))
	_actions.add_child(button)
	_buttons[action] = button


func _on_action(action: StringName) -> void:
	if _key == &"":
		return
	intent.emit(&"context_action", {"action": action, "key": _key})


func _tone_color(tone: int) -> Color:
	match tone:
		1:
			return Tokens.GREEN_500
		2:
			return Tokens.TEXT_900
		3:
			return Tokens.RED_500
	return Tokens.TEXT_900


func _label(text: String, variation: StringName, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if variation != &"":
		label.theme_type_variation = variation
	label.add_theme_font_size_override("font_size", font_size)
	return label
