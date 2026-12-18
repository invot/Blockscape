class_name CatalogColumn
extends ScrollContainer
## HUD v2 (PROPOSAL §1, §8.3): one column of the Sims-style catalog. A vertical list of
## compact pill rows, one per entry; exactly one is selected. A disabled entry still
## selects (so the item area can say why) but reads dimmed and carries its reason as the
## tooltip. The drawer uses two (categories, sub-categories); the planner reuses it.

signal entry_selected(index: int, id: StringName)

const ROW_H := 19
const ROW_GAP := 1
const WIDTH := 128
const DISABLED_ALPHA := 0.45

var _entries: Array[Dictionary] = []
var _selected := -1
var _list: VBoxContainer = null


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	custom_minimum_size = Vector2(WIDTH, 0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", ROW_GAP)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_list)


## `entries`: `[{id, label, icon?, enabled?, reason?}]`. Keeps the selection by id when
## the same id is still present, else selects nothing (the owner calls `select`).
func set_entries(entries: Array) -> void:
	var keep := get_selected_id()
	_entries.clear()
	for raw in entries:
		if raw is Dictionary:
			_entries.append((raw as Dictionary).duplicate(true))
	for child in _list.get_children():
		child.free()
	for index in _entries.size():
		var row := _make_row(index)
		_list.add_child(row)
		_compact(row)
	_selected = -1
	for index in _entries.size():
		if StringName(str(_entries[index].get("id", &""))) == keep and keep != &"":
			_selected = index
	_sync()


func get_entry_count() -> int:
	return _entries.size()


func get_entry_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in _entries:
		out.append(StringName(str(entry.get("id", &""))))
	return out


func get_entry_labels() -> Array[String]:
	var out: Array[String] = []
	for entry in _entries:
		out.append(str(entry.get("label", "")))
	return out


func get_selected_index() -> int:
	return _selected


func get_selected_id() -> StringName:
	if _selected < 0 or _selected >= _entries.size():
		return &""
	return StringName(str(_entries[_selected].get("id", &"")))


func is_entry_enabled(index: int) -> bool:
	if index < 0 or index >= _entries.size():
		return false
	return bool(_entries[index].get("enabled", true))


func get_row(index: int) -> Button:
	if index < 0 or index >= _list.get_child_count():
		return null
	return _list.get_child(index) as Button


## Select without emitting (the owner drives the item area itself).
func select(index: int) -> void:
	_selected = clampi(index, -1, _entries.size() - 1)
	_sync()


## A player click: select and emit.
func press(index: int) -> void:
	if index < 0 or index >= _entries.size():
		return
	select(index)
	entry_selected.emit(index, get_selected_id())


func _make_row(index: int) -> Button:
	var entry := _entries[index]
	var row := Button.new()
	row.text = str(entry.get("label", ""))
	row.theme_type_variation = &"PillButton"
	row.toggle_mode = true
	row.focus_mode = Control.FOCUS_NONE
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.custom_minimum_size = Vector2(0, 33 if _entries.size() <= 4 else ROW_H)
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.clip_text = true
	var icon_name := StringName(str(entry.get("icon", "")))
	if icon_name != &"":
		row.icon = Icons.get_mask(icon_name)
		row.add_theme_color_override("icon_normal_color", Tokens.INK_900)
		row.add_theme_color_override("icon_hover_color", Tokens.INK_900)
		row.add_theme_color_override("icon_pressed_color", Color.WHITE)
		row.add_theme_color_override("icon_hover_pressed_color", Color.WHITE)
		row.expand_icon = false
		row.add_theme_constant_override("icon_max_width", 13)
	if not bool(entry.get("enabled", true)):
		row.modulate = Color(1, 1, 1, DISABLED_ALPHA)
		row.tooltip_text = str(entry.get("reason", ""))
	row.pressed.connect(press.bind(index))
	return row


func _notification(what: int) -> void:
	if _list == null:
		return
	if what == NOTIFICATION_THEME_CHANGED:
		_compact_all()
	elif what == NOTIFICATION_ENTER_TREE:
		# The column enters before its rows do: restyle once they are all in.
		_compact_all.call_deferred()


func _compact_all() -> void:
	if _list == null or not is_inside_tree():
		return
	for child in _list.get_children():
		_compact(child as Button)


## The pill theme pads a row to ~22 px; a column row keeps the pill look at ROW_H, so
## seven categories fit the 156 px bottom bar without a scroll.
func _compact(row: Button) -> void:
	if row == null or not row.is_inside_tree():
		return
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		# Re-read the theme each time: a column built off-tree (the planner's) only
		# finds the PillButton look once it enters the drawer.
		row.remove_theme_stylebox_override(state)
		var base := row.get_theme_stylebox(state, &"PillButton")
		if base == null:
			continue
		var box := base.duplicate() as StyleBox
		box.content_margin_top = 1.0
		box.content_margin_bottom = 1.0
		row.add_theme_stylebox_override(state, box)
	row.add_theme_font_size_override("font_size", Tokens.FS_LABEL if _entries.size() <= 4 else Tokens.FS_CAPTION)


func _sync() -> void:
	for index in _list.get_child_count():
		(_list.get_child(index) as Button).set_pressed_no_signal(index == _selected)
