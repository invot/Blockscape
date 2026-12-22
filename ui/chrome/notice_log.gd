class_name NoticeLog
extends GlassPanel
## Notice history panel (UX1.3). Keeps the last 30 notices of the session, newest
## first, each with its local time and severity icon. Show me works from history;
## Undo does not because the command stack has moved on. Lives inside ToastStack's
## subtree and is docked to the same right edge, so the HUD root needs no change.

signal show_me_requested(focus: Vector3)

const MAX_ENTRIES := 30
const PAD := 10
const ROW_H := 32.0
const ROW_GAP := 4.0
const MAX_LIST_H := 240.0
const TITLE_H := 18.0
const TITLE_GAP := 6.0
const ICON_SIZE := 14.0
## Fixed panel chrome around the scrolling list: padding, title and the title gap.
const CHROME_H := PAD * 2.0 + TITLE_H + TITLE_GAP
## Minimum hit size for a row's Show me button (Tokens.TOP_BUTTON, 28 px).
const MIN_HIT := float(Tokens.HIT_SIZE)
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")

var _entries: Array[Dictionary] = []
var _built := false
var _open := false
var _title: Label = null
var _scroll: ScrollContainer = null
var _rows: VBoxContainer = null
var _empty: Label = null
var _show_buttons: Array = []
var _row_icons: Array[TextureRect] = []
## Maximum total panel height set by ToastStack (0 = no cap). When the window is
## short the scroll list shrinks so the panel stays below the top strip.
var _max_height := 0.0


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.R_MD)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()


## Add one notice (PLAN §3.1 dictionary) and keep only the last MAX_ENTRIES.
func record(notice: Dictionary, time_unix: int = 0) -> Dictionary:
	_build()
	var severity := clampi(int(notice.get("severity", 0)), 0, 2)
	var unix := time_unix if time_unix > 0 else int(Time.get_unix_time_from_system())
	var focus_value: Variant = notice.get("focus", null)
	var entry: Dictionary = {
		"text": str(notice.get("text", "")),
		"severity": severity,
		"focus": focus_value if focus_value is Vector3 else null,
		"time_unix": unix,
		"time": format_time(unix),
	}
	_entries.push_front(entry)
	while _entries.size() > MAX_ENTRIES:
		_entries.pop_back()
	if _open:
		_refresh_rows()
	return entry


## Newest first, at most MAX_ENTRIES rows.
func get_entries() -> Array[Dictionary]:
	return _entries.duplicate()


func get_count() -> int:
	return _entries.size()


func clear() -> void:
	_entries.clear()
	if _open:
		_refresh_rows()


func open() -> bool:
	_build()
	_open = true
	visible = true
	_refresh_rows()
	return _open


func close() -> void:
	_open = false
	visible = false


func toggle() -> bool:
	if _open:
		close()
		return false
	return open()


func is_open() -> bool:
	return _open


## Maximum panel height input from ToastStack. 0 removes the cap; values below
## min_height() are clamped to min_height() by _list_cap().
func set_max_height(pixels: float) -> void:
	var next := maxf(pixels, 0.0)
	if absf(next - _max_height) < 0.01:
		return
	_max_height = next
	if _built:
		_apply_list_height()


func get_max_height() -> float:
	return _max_height


## Smallest useful panel: chrome plus one scroll row.
func min_height() -> float:
	return CHROME_H + ROW_H


## Height the stack gives the panel when it is open. The list stops at MAX_LIST_H
## (or at the max-height input minus the chrome) and scrolls beyond that.
func desired_height() -> float:
	var count := _entries.size()
	var list_h := ROW_H
	if count > 0:
		list_h = minf(float(count) * ROW_H + float(count - 1) * ROW_GAP, _list_cap())
	return CHROME_H + list_h


## The Show me button of the row at `index` (newest first), or null when the notice
## has no focus point.
func get_show_me_button(index: int) -> Button:
	if index < 0 or index >= _show_buttons.size():
		return null
	return _show_buttons[index] as Button


## The severity icon of the row at `index` (newest first), or null out of range.
func get_row_icon(index: int) -> TextureRect:
	if index < 0 or index >= _row_icons.size():
		return null
	return _row_icons[index]


func get_rows_container() -> VBoxContainer:
	return _rows


func get_scroll() -> ScrollContainer:
	return _scroll


## History rows never carry Undo: the command stack has moved on. Walk the built
## rows and their descendants so the check follows what is actually rendered.
func has_undo_buttons() -> bool:
	if _rows == null or not is_instance_valid(_rows):
		return false
	return _contains_undo_button(_rows)


static func _contains_undo_button(node: Node) -> bool:
	for child in node.get_children():
		if child is Button:
			var button := child as Button
			var label := button.text.strip_edges().to_lower()
			var node_name := String(button.name).strip_edges().to_lower()
			var tip := button.tooltip_text.strip_edges().to_lower()
			if label == "undo" or node_name == "undo" or tip == "undo" or tip.begins_with("undo "):
				return true
		if _contains_undo_button(child):
			return true
	return false


func _list_cap() -> float:
	if _max_height > 0.0:
		return maxf(minf(_max_height - CHROME_H, MAX_LIST_H), ROW_H)
	return MAX_LIST_H


func _apply_list_height() -> void:
	if _scroll == null:
		return
	var count := _entries.size()
	var list_h := ROW_H
	if count > 0:
		list_h = minf(float(count) * ROW_H + float(count - 1) * ROW_GAP, _list_cap())
	_scroll.custom_minimum_size = Vector2(0.0, list_h)


static func format_time(unix: int) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var text := Time.get_datetime_string_from_unix_time(unix + bias * 60, true)
	return text.substr(11, 5) if text.length() >= 16 else text


func _build() -> void:
	if _built:
		return
	_built = true
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", PAD)
	margin.add_theme_constant_override("margin_right", PAD)
	margin.add_theme_constant_override("margin_top", PAD)
	margin.add_theme_constant_override("margin_bottom", PAD)
	add_child(margin)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", int(TITLE_GAP))
	margin.add_child(column)

	_title = Label.new()
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.text = "Recent notices"
	_title.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_title.add_theme_color_override("font_color", Tokens.TEXT_500)
	_title.custom_minimum_size.y = TITLE_H
	column.add_child(_title)

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(0.0, ROW_H)
	column.add_child(_scroll)

	_rows = VBoxContainer.new()
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", int(ROW_GAP))
	_scroll.add_child(_rows)

	_empty = Label.new()
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty.text = "No notices yet"
	_empty.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_empty.add_theme_color_override("font_color", Tokens.TEXT_500)
	_empty.visible = false
	column.add_child(_empty)


func _refresh_rows() -> void:
	if _rows == null:
		return
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_show_buttons.clear()
	_row_icons.clear()
	var count := _entries.size()
	_apply_list_height()
	_empty.visible = count == 0
	_rows.visible = count > 0
	for index in count:
		var entry: Dictionary = _entries[index]
		var row := HBoxContainer.new()
		row.name = "Notice_%d" % index
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 6)
		row.custom_minimum_size = Vector2(0.0, ROW_H)

		var severity := clampi(int(entry.get("severity", 0)), 0, 2)
		var icon := TextureRect.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var material := ShaderMaterial.new()
		material.shader = ICON_TINT
		material.set_shader_parameter("tint", ToastCard.TONE_COLORS[severity])
		icon.material = material
		icon.texture = Icons.get_icon(ToastCard.TONE_ICONS[severity])
		row.add_child(icon)
		_row_icons.append(icon)

		var text_column := VBoxContainer.new()
		text_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		text_column.add_theme_constant_override("separation", 0)
		row.add_child(text_column)

		var text_label := Label.new()
		text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_label.text = str(entry.get("text", ""))
		text_label.tooltip_text = text_label.text
		text_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text_label.clip_text = true
		text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		text_label.add_theme_color_override("font_color", Tokens.TEXT_900)
		text_column.add_child(text_label)

		var time_label := Label.new()
		time_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		time_label.text = str(entry.get("time", ""))
		time_label.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
		time_label.add_theme_color_override("font_color", Tokens.TEXT_500)
		text_column.add_child(time_label)

		var focus_value: Variant = entry.get("focus", null)
		if focus_value is Vector3:
			var point: Vector3 = focus_value
			var show := Button.new()
			show.name = "ShowMe"
			show.text = "Show me"
			show.theme_type_variation = &"PillButton"
			show.focus_mode = Control.FOCUS_NONE
			show.tooltip_text = "Frame where this happened"
			show.custom_minimum_size = Vector2(0.0, MIN_HIT)
			show.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			show.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			show.pressed.connect(func() -> void: show_me_requested.emit(point))
			row.add_child(show)
			_show_buttons.append(show)
		else:
			_show_buttons.append(null)
		_rows.add_child(row)
