class_name SaveListPanel
extends VBoxContainer
## Shared save list for the HUD Load modal and the title screen's Load… panel.
## Rows come straight from `SaveService.list_slots()` (newest first). The title is
## the row label; the district and local save time show only under the Autosave row,
## because a named row's label already carries them. Load and Delete per row; Delete
## asks first in the row because it cannot be undone. No service is read here.

signal load_requested(slot: StringName)
signal delete_requested(slot: StringName)

const EMPTY_TEXT := "No saved games yet."
const WIDTH_HINT := 420.0
const ROW_HEIGHT := 58.0
const MAX_LIST_HEIGHT := 280.0

var _rows: Array = []
var _pending_delete: StringName = &""
var _confirm_slot: StringName = &""
var _list: VBoxContainer = null
var _scroll: ScrollContainer = null
var _empty: Label = null
var _row_nodes: Dictionary = {}
var _confirm_button: Button = null
var _cancel_button: Button = null


func _ready() -> void:
	_ensure_built()
	_rebuild()


## Replace the list. Each row is the SaveService row shape: slot, label, district,
## modified_unix, autosave.
func setup(rows: Array) -> void:
	_ensure_built()
	_rows = _copy_rows(rows)
	_pending_delete = &""
	_confirm_slot = &""
	_confirm_button = null
	_cancel_button = null
	_rebuild()


func refresh(rows: Array) -> void:
	setup(rows)


func get_rows() -> Array:
	return _copy_rows(_rows)


func get_row_count() -> int:
	return _rows.size()


func get_slot_order() -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in _rows:
		if raw is Dictionary:
			out.append(StringName(str((raw as Dictionary).get("slot", ""))))
	return out


func get_row_label(slot: StringName) -> String:
	var row := _row_for(slot)
	var entry: Dictionary = _row_nodes.get(slot, {}) as Dictionary
	if entry.has("label"):
		var label := entry["label"] as Label
		if label != null and is_instance_valid(label):
			return label.text
	if not row.is_empty():
		return _title_text(row, slot)
	return ""


func get_row_detail(slot: StringName) -> String:
	if _confirm_slot == slot:
		return ""
	var entry: Dictionary = _row_nodes.get(slot, {}) as Dictionary
	if entry.has("detail"):
		var detail := entry["detail"] as Label
		if detail != null and is_instance_valid(detail):
			return detail.text
	var row := _row_for(slot)
	if row.is_empty():
		return ""
	return _detail_text(row)


func get_load_button(slot: StringName) -> Button:
	var entry: Dictionary = _row_nodes.get(slot, {}) as Dictionary
	return entry.get("load", null) as Button


func get_delete_button(slot: StringName) -> Button:
	var entry: Dictionary = _row_nodes.get(slot, {}) as Dictionary
	return entry.get("delete", null) as Button


func get_confirm_button() -> Button:
	if _confirm_button != null and is_instance_valid(_confirm_button):
		return _confirm_button
	return null


func get_cancel_button() -> Button:
	if _cancel_button != null and is_instance_valid(_cancel_button):
		return _cancel_button
	return null


func is_confirming() -> bool:
	return _confirm_slot != &""


func get_pending_delete() -> StringName:
	return _confirm_slot


func get_empty_text() -> String:
	return _empty.text if _empty != null else EMPTY_TEXT


func is_empty_state_visible() -> bool:
	return _empty != null and _empty.visible


## Local save time, matching SaveService's row label time. Shared here so the row's
## detail line and the title screen never format a time two different ways.
static func format_time(unix: int) -> String:
	if unix <= 0:
		return ""
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var text := Time.get_datetime_string_from_unix_time(unix + bias * 60, true)
	return text.substr(0, 16) if text.length() >= 16 else text


func _ensure_built() -> void:
	if _list != null:
		return
	_scroll = ScrollContainer.new()
	_scroll.name = "SaveScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(WIDTH_HINT, 0.0)
	add_child(_scroll)

	_list = VBoxContainer.new()
	_list.name = "SaveRows"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	_scroll.add_child(_list)

	_empty = Label.new()
	_empty.name = "EmptyText"
	_empty.text = EMPTY_TEXT
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_empty.add_theme_color_override("font_color", Tokens.TEXT_500)
	_empty.visible = false
	add_child(_empty)


func _rebuild() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_row_nodes.clear()
	_confirm_button = null
	_cancel_button = null

	var has_rows := _rows.size() > 0
	_scroll.visible = has_rows
	_empty.visible = not has_rows
	if not has_rows:
		_scroll.custom_minimum_size.y = 0.0
		return
	_scroll.custom_minimum_size.y = clampf(float(_rows.size()) * ROW_HEIGHT, ROW_HEIGHT, MAX_LIST_HEIGHT)

	for raw in _rows:
		if not raw is Dictionary:
			continue
		var row: Dictionary = raw
		var slot := StringName(str(row.get("slot", "")))
		if slot == &"":
			continue
		if _confirm_slot == slot:
			_list.add_child(_build_confirm_row(row, slot))
		else:
			_list.add_child(_build_row(row, slot))


func _build_row(row: Dictionary, slot: StringName) -> Control:
	var line := HBoxContainer.new()
	line.name = "SaveRow_%s" % String(slot)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_theme_constant_override("separation", 10)

	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_theme_constant_override("separation", 0)
	line.add_child(texts)

	var title := Label.new()
	title.name = "Label"
	title.text = _title_text(row, slot)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	title.add_theme_color_override("font_color", Tokens.TEXT_900)
	texts.add_child(title)

	var detail_text := _detail_text(row)
	var detail := Label.new()
	detail.name = "Detail"
	detail.text = detail_text
	detail.visible = not detail_text.is_empty()
	detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	detail.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	detail.add_theme_color_override("font_color", Tokens.TEXT_500)
	texts.add_child(detail)

	var load_button := Button.new()
	load_button.name = "Load"
	load_button.text = "Load"
	load_button.focus_mode = Control.FOCUS_NONE
	load_button.theme_type_variation = &"PrimaryButton"
	load_button.custom_minimum_size = Vector2(0.0, 28.0)
	load_button.pressed.connect(_on_load_pressed.bind(slot))
	line.add_child(load_button)

	var delete_button := Button.new()
	delete_button.name = "Delete"
	delete_button.text = "Delete"
	delete_button.focus_mode = Control.FOCUS_NONE
	delete_button.custom_minimum_size = Vector2(0.0, 28.0)
	delete_button.pressed.connect(_on_delete_pressed.bind(slot))
	line.add_child(delete_button)

	_row_nodes[slot] = {
		"row": row,
		"label": title,
		"detail": detail,
		"load": load_button,
		"delete": delete_button,
	}
	return line


## Delete asks first, inline, so the same row works inside the HUD modal and the
## title screen's panel without a second modal system.
func _build_confirm_row(row: Dictionary, slot: StringName) -> Control:
	var line := HBoxContainer.new()
	line.name = "DeleteConfirm_%s" % String(slot)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_theme_constant_override("separation", 10)

	var prompt := Label.new()
	prompt.name = "ConfirmText"
	prompt.text = "Delete \"%s\"? You cannot undo this." % _title_text(row, slot)
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prompt.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	prompt.add_theme_color_override("font_color", Tokens.TEXT_900)
	line.add_child(prompt)

	_cancel_button = Button.new()
	_cancel_button.name = "CancelDelete"
	_cancel_button.text = "Cancel"
	_cancel_button.focus_mode = Control.FOCUS_NONE
	_cancel_button.custom_minimum_size = Vector2(0.0, 28.0)
	_cancel_button.pressed.connect(_on_cancel_delete)
	line.add_child(_cancel_button)

	_confirm_button = Button.new()
	_confirm_button.name = "ConfirmDelete"
	_confirm_button.text = "Delete"
	_confirm_button.focus_mode = Control.FOCUS_NONE
	_confirm_button.custom_minimum_size = Vector2(0.0, 28.0)
	_confirm_button.pressed.connect(_on_confirm_delete.bind(slot))
	line.add_child(_confirm_button)

	_row_nodes[slot] = {"row": row}
	return line


func _on_load_pressed(slot: StringName) -> void:
	load_requested.emit(slot)


func _on_delete_pressed(slot: StringName) -> void:
	_confirm_slot = slot
	_pending_delete = slot
	_rebuild()


func _on_cancel_delete() -> void:
	_confirm_slot = &""
	_pending_delete = &""
	_rebuild()


func _on_confirm_delete(slot: StringName) -> void:
	_confirm_slot = &""
	_pending_delete = &""
	delete_requested.emit(slot)


## Only the Autosave row shows a detail line: a named row's label already carries
## its district and time, so repeating them would draw the same words twice.
func _detail_text(row: Dictionary) -> String:
	if not bool(row.get("autosave", false)):
		return ""
	var parts: Array[String] = []
	var district := str(row.get("district", ""))
	if not district.is_empty() and district != str(row.get("slot", "")):
		parts.append(district)
	var time_text := format_time(int(row.get("modified_unix", 0)))
	if not time_text.is_empty():
		parts.append(time_text)
	return " · ".join(parts)


## Player-facing row title: the list_slots() label, never the internal slot id.
func _title_text(row: Dictionary, slot: StringName) -> String:
	var text := str(row.get("label", "")).strip_edges()
	if not text.is_empty() and text != String(slot):
		return text
	return "Saved game"


func _row_for(slot: StringName) -> Dictionary:
	for raw in _rows:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("slot", ""))) == slot:
			return raw as Dictionary
	return {}


func _copy_rows(rows: Array) -> Array:
	var out: Array = []
	for raw in rows:
		if raw is Dictionary:
			out.append((raw as Dictionary).duplicate(true))
	return out
